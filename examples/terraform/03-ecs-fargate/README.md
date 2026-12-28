# 03-ecs-fargate

Hạ tầng gần production cho app [`examples/app`](../../app): **VPC + ALB + ECS Fargate + RDS PostgreSQL + ECR**, chia module và tách môi trường `dev` / `prd`.

Hướng dẫn chi tiết: chương [Lab: ECS Fargate + ALB + RDS bằng Terraform](../../../src/07-terraform/06-lab-ecs-full.md).

```mermaid
flowchart TB
    U((User)) -->|HTTP/HTTPS| ALB
    subgraph VPC
      subgraph PUB[Public subnets]
        ALB[ALB]
        NAT[NAT GW<br/>prd]
        TASKDEV[Fargate tasks<br/>dev: public IP]
      end
      subgraph PRIV[Private subnets]
        TASKPRD[Fargate tasks<br/>prd]
        RDS[(RDS PostgreSQL)]
      end
    end
    ALB --> TASKDEV & TASKPRD
    TASKDEV & TASKPRD --> RDS
    ECR[(ECR demo-web)] -.pull.-> TASKDEV & TASKPRD
    SM[Secrets Manager<br/>DB password] -.inject.-> TASKDEV & TASKPRD
    TASKDEV & TASKPRD -.logs.-> CW[CloudWatch Logs]
```

## Quy ước đặt tên

`<project>-<env>-<thành phần>`, với `project = "demo"`:

| Tài nguyên | dev | prd |
|---|---|---|
| ECR repository (dùng chung) | `demo-web` | `demo-web` |
| ECS cluster | `demo-dev-cluster` | `demo-prd-cluster` |
| ECS service | `demo-dev-web` | `demo-prd-web` |
| Task definition family | `demo-dev-web` | `demo-prd-web` |
| Container name | `web` | `web` |
| Log group | `/ecs/demo-dev-web` | `/ecs/demo-prd-web` |
| ALB | `demo-dev-alb` | `demo-prd-alb` |
| RDS | `demo-dev-db` | `demo-prd-db` |
| State key | `03-ecs-fargate/dev/terraform.tfstate` | `03-ecs-fargate/prd/terraform.tfstate` |

## Khác biệt dev / prd (giá trị mặc định trong `variables.tf`)

| Biến | dev | prd |
|---|---|---|
| `enable_nat_gateway` / `single_nat_gateway` | `false` | `true` / `false` (1 NAT mỗi AZ) |
| `tasks_in_public_subnets` | `true` (public IP, không cần NAT) | `false` |
| `use_fargate_spot` | `true` | `false` |
| `task_cpu` / `task_memory` | 256 / 512 | 512 / 1024 |
| `desired_count` / `min` / `max` | 1 / 1 / 2 | 2 / 2 / 6 |
| `create_ecr` | `true` | `false` (dùng repo do dev tạo — cùng account) |
| RDS | `db.t4g.micro`, single-AZ, backup 1 ngày | `db.t4g.small`, Multi-AZ, backup 7 ngày, deletion protection, final snapshot |
| ALB deletion protection | tắt | bật |

## Cấu hình app qua Parameter Store

Mọi parameter dưới `/<project>/<env>/web/` (ví dụ `/demo/dev/web/LOG_LEVEL`) tự thành biến môi trường của container `web` (khối `secrets` trong task definition). Execution role được cấp `ssm:GetParameters` trên path đó.

```bash
aws ssm put-parameter --name /demo/dev/web/LOG_LEVEL --type String --value debug
terraform apply   # thêm biến MỚI → tạo revision task definition mới
# Chỉ đổi GIÁ TRỊ biến đã có → không cần apply, chỉ cần:
aws ecs update-service --cluster demo-dev-cluster --service demo-dev-web --force-new-deployment
```

Chi tiết: chương *Quản lý cấu hình & biến môi trường* (`src/09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md`).

## Outputs (CI/CD dùng)

| Output | Ví dụ |
|---|---|
| `alb_dns_name` | `demo-dev-alb-123456.ap-northeast-1.elb.amazonaws.com` |
| `app_url` | `http://demo-dev-alb-...` |
| `ecr_repository_url` | `123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web` |
| `ecs_cluster_name` | `demo-dev-cluster` |
| `ecs_service_name` | `demo-dev-web` |
| `task_definition_family` | `demo-dev-web` |
| `container_name` | `web` |
| `log_group_name` | `/ecs/demo-dev-web` |
| `execution_role_arn`, `task_role_arn` | cho `iam:PassRole` của CI |
| `db_endpoint`, `db_secret_arn` | |

## Chạy lần đầu (dev)

```bash
cd envs/dev
# 1. Sửa bucket trong backend.tf (lấy từ 00-bootstrap-backend)
terraform init

# 2. Tạo ECR trước để có chỗ push image
terraform apply -target=module.ecr

# 3. Build & push image tag v1 (Fargate mặc định X86_64)
REPO=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build --platform linux/amd64 -t "$REPO:v1" ../../../../app
docker push "$REPO:v1"

# 4. Tạo phần còn lại (~10–15 phút, RDS lâu nhất)
terraform apply
curl "$(terraform output -raw app_url)/health"
```

## Ai quản lý image đang chạy?

`aws_ecs_service` có `lifecycle { ignore_changes = [desired_count, task_definition] }`:

- **Terraform** tạo task definition revision đầu tiên (image `:${var.image_tag}`) và quản lý mọi thứ khác.
- **CI/CD** (chương 08) đăng ký revision mới với image tag mới và cập nhật service. `terraform apply` sau đó **không** kéo service về image cũ.
- Hệ quả: sửa env var / CPU trong Terraform tạo revision mới nhưng service chưa dùng ngay — deploy tiếp theo của CI (hoặc `aws ecs update-service --task-definition demo-dev-web`) sẽ áp dụng.

## Dọn dẹp

```bash
cd envs/dev && terraform destroy
# prd: deletion_protection của ALB/RDS bật -> đặt env khác "prd" hoặc tắt protection trước khi destroy
```

> ⚠️ dev ≈ 0.07 USD/giờ (~50 USD/tháng) nếu để chạy liên tục; prd (2 NAT, RDS Multi-AZ) ≈ 250 USD/tháng. Destroy ngay sau khi học.
