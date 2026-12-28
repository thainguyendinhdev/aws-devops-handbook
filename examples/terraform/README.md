# examples/terraform

Code Terraform chạy được cho Phần VII của sách. Mỗi thư mục là một **root module** độc lập (state riêng).

| Thư mục | Nội dung | Chương | Chi phí khi chạy (Tokyo, ước tính) |
|---|---|---|---|
| [`00-bootstrap-backend`](00-bootstrap-backend) | S3 bucket chứa state (versioning, mã hoá, native lock) | [State & backend](../../src/07-terraform/03-state-backend.md) | ~0 USD |
| [`01-ec2-basic`](01-ec2-basic) | 1 EC2 + SG trong default VPC, Nginx → Node.js | [Lab VPC + EC2](../../src/07-terraform/04-lab-vpc-ec2.md) | Free Tier / ~0.02 USD/giờ |
| [`02-vpc-ec2`](02-vpc-ec2) | VPC 2 AZ, ALB, ASG + Launch Template, NAT tuỳ chọn | [Lab VPC + EC2](../../src/07-terraform/04-lab-vpc-ec2.md) | ~0.05 USD/giờ (+0.062 nếu NAT) |
| [`03-ecs-fargate`](03-ecs-fargate) | Modules network/alb/ecr/ecs-service/rds; envs dev & prd | [Lab ECS full](../../src/07-terraform/06-lab-ecs-full.md) | dev ~0.07 USD/giờ |
| [`04-github-oidc`](04-github-oidc) | IAM role cho GitHub Actions (OIDC) | [Phần VIII](../../src/08-cicd/01-github-actions-oidc.md) | 0 USD |

## Yêu cầu

- Terraform `>= 1.10` (hoặc OpenTofu `>= 1.10`), AWS provider `~> 6.0`
- AWS CLI v2 đã đăng nhập: `aws sts get-caller-identity`
- Docker (để build image cho `03-ecs-fargate`)
- Region mặc định `ap-northeast-1` — đổi qua biến `region`

## Thứ tự khuyến nghị

```mermaid
flowchart LR
    B[00-bootstrap-backend] --> E1[01-ec2-basic] --> E2[02-vpc-ec2] --> E3[03-ecs-fargate/envs/dev] --> O[04-github-oidc] --> P[03-ecs-fargate/envs/prd]
```

Sau khi có bucket state, bỏ comment khối `backend "s3"` (01, 02) hoặc sửa `backend.tf` (03) với tên bucket của bạn.

## Kiểm tra code không cần AWS

```bash
terraform fmt -check -recursive
cd 03-ecs-fargate/envs/dev && terraform init -backend=false && terraform validate
```

Không cài Terraform? Dùng Docker:

```bash
docker run --rm -v "$PWD":/w -w /w/03-ecs-fargate/envs/dev hashicorp/terraform:1.10 init -backend=false
docker run --rm -v "$PWD":/w -w /w/03-ecs-fargate/envs/dev hashicorp/terraform:1.10 validate
```

> ⚠️ **Chi phí:** ALB, NAT Gateway, RDS, public IPv4 tính tiền theo giờ dù không có traffic. Luôn `terraform destroy` khi học xong và kiểm tra **Billing → Bills** hôm sau.
