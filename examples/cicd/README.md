# Workflow GitHub Actions mẫu

| File | Việc | Chương |
|---|---|---|
| `deploy-ecs.yml` | test → build image → push ECR → deploy dev → (duyệt) → deploy prd | [8.2](../../src/08-cicd/02-pipeline-ecs.md) |
| `deploy-ecs-reusable.yml` | Job deploy dùng lại cho mỗi environment (gọi từ `deploy-ecs.yml`) | [8.2](../../src/08-cicd/02-pipeline-ecs.md) |
| `terraform.yml` | fmt/validate/tflint/trivy → plan + comment trên PR → apply khi merge (duyệt) | [8.3](../../src/08-cicd/03-terraform-ci.md) |

## 1. Chuẩn bị AWS

1. Dựng hạ tầng ECS: [`examples/terraform/03-ecs-fargate`](../terraform/03-ecs-fargate) theo thứ tự `terraform apply -target=module.ecr` → push image tag `v1` → `terraform apply` (xem README của thư mục đó). Ghi lại output `ecr_repository_url`, `ecs_cluster_name`, `ecs_service_name`, `task_definition_family`, `app_url`.

> Terraform chỉ tạo revision task definition **đầu tiên** (`ignore_changes = [task_definition, desired_count]`). Workflow lấy revision mới nhất của family, chỉ thay image rồi deploy — không cần commit file task definition JSON. ECR là `IMMUTABLE`: image do CI build luôn tag bằng git SHA.
2. Tạo role OIDC: [`examples/terraform/04-github-oidc`](../terraform/04-github-oidc) → ghi lại `deploy_role_arn` (và `terraform_*_role_arn` nếu bật).

## 2. Copy workflow vào repo app

```bash
mkdir -p .github/workflows
cp examples/cicd/deploy-ecs.yml examples/cicd/deploy-ecs-reusable.yml .github/workflows/
cp examples/cicd/terraform.yml .github/workflows/          # nếu Terraform nằm cùng repo
```

## 3. Khai báo biến trên GitHub

**Settings → Secrets and variables → Actions → Variables** (không cần *Secrets* vì không có access key):

### Repository variables

| Tên | Ví dụ | Ghi chú |
|---|---|---|
| `AWS_REGION` | `ap-northeast-1` | |
| `AWS_ROLE_ARN` | `arn:aws:iam::123456789012:role/demo-github-actions` | output `deploy_role_arn` |
| `ECR_REPOSITORY` | `demo-web` | tên repo, không phải URL |
| `CONTAINER_NAME` | `web` | trùng `name` trong container definition |
| `APP_DIR` | `.` | thư mục chứa `Dockerfile`; trong repo ebook là `examples/app` |
| `TF_DIR` | `terraform/envs/prd` | thư mục Terraform root cần plan/apply |
| `TF_PLAN_ROLE_ARN` | `arn:aws:iam::…:role/demo-github-terraform-plan` | |

### Environment variables

**Settings → Environments → New environment**: tạo `dev` và `prd`.

| Biến (mỗi environment) | dev | prd |
|---|---|---|
| `ECS_CLUSTER` | `demo-dev-cluster` (output `ecs_cluster_name`) | `demo-prd-cluster` |
| `ECS_SERVICE` | `demo-dev-web` (output `ecs_service_name`) | `demo-prd-web` |
| `TASK_DEFINITION_FAMILY` | `demo-dev-web` (output `task_definition_family`) | `demo-prd-web` |
| `APP_URL` | `http://<alb_dns_name>` | `https://www.example.com` |
| `TF_APPLY_ROLE_ARN` | — | output `terraform_apply_role_arn` |

Với `prd`: bật **Required reviewers** (chọn người duyệt) và **Deployment branches → Selected branches → `main`**.

## 4. Chạy

- Push lên `main` → tự deploy dev, dừng chờ duyệt ở prd.
- Rollback prd: **Actions → Deploy to ECS → Run workflow**, nhập `image_tag` = SHA của bản cũ (12 ký tự đầu).
