# infra/: Terraform cho dự án full-stack (Next.js + Laravel)

Đi kèm [chương 11-04: Hạ tầng bằng Terraform](../../../src/11-du-an-thuc-chien/04-terraform.md).

> ⚠️ **Chi phí:** dev khoảng 6–9 USD/ngày, chủ yếu do OpenSearch, RDS, Valkey và ALB. prd khoảng 1.000 USD/tháng. Học xong nhớ chạy `terraform destroy` (cập nhật: 12/2026).

## Cấu trúc

```
infra/
├── modules/                 # module mới cho dự án này
│   ├── alb/                 # 1 ALB, 2 target group (fe :3000, api :8080), host + path rule, header CloudFront
│   ├── waf/                 # WAFv2 REGIONAL: managed rules + rate limit, gắn vào ALB
│   ├── ecs-cluster/
│   ├── ecs-service/         # service tổng quát: nhiều container, có/không ALB, auto scaling
│   ├── rds-mysql/           # MySQL 8.4, mật khẩu do RDS quản lý (Secrets Manager)
│   ├── elasticache/         # Valkey 8, TLS, có replica khi cần
│   ├── opensearch/          # domain trong VPC, quyền truy cập bằng IAM (SigV4)
│   ├── sqs/                 # queue jobs + DLQ
│   ├── s3-uploads/          # bucket private, CORS cho presigned upload
│   └── cloudfront/          # (tuỳ chọn) CloudFront trước FE
├── stack/                   # ghép toàn bộ module: 1 "khuôn" dùng cho mọi môi trường
│   ├── main.tf              # network, ecr, alb, waf, cluster
│   ├── security.tf          # MA TRẬN CỔNG: SG fe/api/worker
│   ├── data.tf              # RDS, Valkey, OpenSearch, SQS, S3, secret, Parameter Store
│   ├── services.tf          # fe, api (nginx+php), worker, scheduler, api-oneoff
│   ├── cloudfront.tf
│   ├── ci.tf                # quyền bổ sung cho role GitHub Actions
│   └── outputs.tf
└── envs/
    ├── dev/                 # rẻ: không NAT, Fargate Spot, 1 node, chưa cần domain
    ├── stg/                 # giống prd về kiến trúc, nhỏ hơn
    └── prd/                 # Multi-AZ, CloudFront + WAF, auto scaling
```

Hai module **dùng lại** từ `examples/terraform/03-ecs-fargate/modules`, gọi bằng đường dẫn tương đối:

- `network`: VPC, public/private subnet, NAT tuỳ chọn
- `ecr`: repository IMMUTABLE + lifecycle policy

Khi tách `infra/` ra repo riêng, hãy copy hai module này vào `infra/modules/` rồi sửa `source` trong `stack/main.tf`.

## Task definition được tạo

| Family | Container | Dùng cho |
|---|---|---|
| `demo-<env>-fe` | `fe` (3000) | service fe |
| `demo-<env>-api` | `nginx` (8080) + `php` (php-fpm 9000) | service api, khuôn **web** |
| `demo-<env>-worker` | `php`, command `queue:work sqs` | service worker |
| `demo-<env>-scheduler` | `php`, command `schedule:work` | service scheduler (đúng 1 task) |
| `demo-<env>-api-oneoff` | `php` | **không có service**: `run-task` cho migrate / artisan, khuôn **cli** |

Terraform chỉ tạo revision **đầu tiên**. Mỗi lần deploy, CI lấy revision mới nhất, thay image rồi đăng ký revision mới (`ignore_changes = [task_definition]` trên service).

## Chạy lần đầu (dev)

```bash
# 0. Một lần cho mỗi account
#    - S3 bucket chứa state:      examples/terraform/00-bootstrap-backend
#    - Role OIDC cho GitHub:      examples/terraform/04-github-oidc
#        ecr_repository_names = ["demo-fe", "demo-api-php", "demo-api-nginx"]
#        deploy_subjects      = ["ref:refs/heads/main", "environment:dev", "environment:stg", "environment:prd"]
#    - Service-linked role OpenSearch (bỏ qua lỗi nếu đã có):
aws iam create-service-linked-role --aws-service-name opensearchservice.amazonaws.com

cd infra/envs/dev
sed -i '' 's/<ACCOUNT_ID>/123456789012/' backend.tf      # Linux: sed -i
terraform init

# 1. Tạo ECR trước
terraform apply -target='module.stack.module.ecr'

# 2. Push image tag "bootstrap" (hoặc chạy workflow deploy một lần)
#    xem chương 11-04, mục "Thứ tự apply"

# 3. Tạo toàn bộ
terraform apply

# 4. Đặt APP_KEY (Terraform chỉ tạo vỏ secret)
aws secretsmanager put-secret-value --secret-id demo/dev/api/app-key \
  --secret-string "base64:$(openssl rand -base64 32)"

# 5. Chép output sang GitHub Environment "dev" > Variables
terraform output -json github_environment_variables

# 6. Chạy workflow Deploy (CI migrate rồi deploy)
```

## Kiểm tra cú pháp không cần AWS

```bash
# từ thư mục gốc repo ebook
for env in dev stg prd; do
  docker run --rm -v "$PWD":/w -w /w/examples/fullstack/infra/envs/$env \
    hashicorp/terraform:1.10 init -backend=false
  docker run --rm -v "$PWD":/w -w /w/examples/fullstack/infra/envs/$env \
    hashicorp/terraform:1.10 validate
done
```

## Dọn dẹp

```bash
cd infra/envs/dev && terraform destroy
```

stg/prd bật `protect_data = true`: deletion protection trên ALB/RDS, final snapshot, secret có 30 ngày chờ xoá. Muốn xoá hẳn thì đổi `protect_data = false`, chạy `apply`, rồi mới `destroy`. ECR do dev tạo, vì vậy destroy dev **sau cùng**.
