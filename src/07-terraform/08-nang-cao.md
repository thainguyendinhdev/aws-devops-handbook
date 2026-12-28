# Nâng cao: import, moved, for_each, testing, lint

> **Mục tiêu:**
> - Đưa tài nguyên tạo bằng Console vào Terraform (`import` block, sinh code tự động)
> - Refactor không phá hạ tầng: `moved`, `removed`
> - Viết code linh hoạt: `for_each` với map object, `dynamic`, provider alias đa region
> - Giữ secret ra khỏi state: ephemeral resource, write-only argument
> - Kiểm thử và kiểm soát chất lượng: `terraform test`, tflint, Trivy/Checkov, pre-commit, phát hiện drift
>
> **Liên quan chứng chỉ:** Terraform Associate (import, state, workflow); DOP-C02 (IaC testing, drift)
> **Chi phí lab:** ~0 USD (vài SG / S3 bucket)

## Khái niệm

```mermaid
flowchart LR
    subgraph Brownfield["Hạ tầng có sẵn"]
      C[Tạo bằng Console] -->|import block| S[(State)]
    end
    subgraph Refactor["Sửa cấu trúc code"]
      R1[Đổi tên / chuyển vào module] -->|moved block| S
      R2[Bỏ quản lý, giữ tài nguyên] -->|removed block| S
    end
    subgraph Quality["Chất lượng"]
      Q1[fmt · validate] --> Q2[tflint] --> Q3[trivy / checkov] --> Q4[terraform test] --> Q5[plan trong PR]
    end
    S --> D[Drift detection<br/>plan định kỳ]
```

## Thực hành

### 1. Import tài nguyên có sẵn (Terraform ≥ 1.5)

Giả sử có SG `sg-0abc123` tạo bằng Console. Cách cũ (`terraform import` CLI) phải tự viết code trước và không review được. Cách mới dùng **`import` block** + sinh code:

```hcl
# import.tf
import {
  to = aws_security_group.legacy_web
  id = "sg-0abc123"
}
```

```bash
terraform plan -generate-config-out=generated.tf
```

```text
aws_security_group.legacy_web: Preparing import... [id=sg-0abc123]
aws_security_group.legacy_web: Refreshing state... [id=sg-0abc123]

Plan: 1 to import, 0 to add, 0 to change, 0 to destroy.
```

`generated.tf` chứa code mô tả đúng SG hiện tại. Dọn lại cho gọn (bỏ thuộc tính mặc định, thay ID cứng bằng tham chiếu), chạy `plan` đến khi chỉ còn `1 to import, 0 to change`, rồi `apply`. Sau đó có thể xoá khối `import`.

Import nhiều tài nguyên bằng `for_each` (Terraform ≥ 1.7):

```hcl
locals {
  buckets = {
    logs   = "demo-logs-123456789012"
    assets = "demo-assets-123456789012"
  }
}

import {
  for_each = local.buckets
  to       = aws_s3_bucket.this[each.key]
  id       = each.value
}

resource "aws_s3_bucket" "this" {
  for_each = local.buckets
  bucket   = each.value
}
```

> 💡 Mỗi resource có định dạng `id` import riêng — xem mục *Import* cuối trang tài liệu resource trên registry (ví dụ `aws_vpc_security_group_ingress_rule` dùng `sgr-xxxx`, `aws_iam_role_policy_attachment` dùng `role-name/policy-arn`).

### 2. `moved` — đổi tên, chuyển vào module mà không tạo lại

Đổi `aws_instance.web` thành `aws_instance.app`: nếu chỉ đổi tên, plan sẽ **xoá máy cũ, tạo máy mới**. Thêm:

```hcl
moved {
  from = aws_instance.web
  to   = aws_instance.app
}
```

```text
  # aws_instance.web has moved to aws_instance.app
Plan: 0 to add, 0 to change, 0 to destroy.
```

Chuyển tài nguyên vào module:

```hcl
moved {
  from = aws_vpc.this
  to   = module.network.aws_vpc.this
}

# count -> for_each
moved {
  from = aws_subnet.public[0]
  to   = aws_subnet.public["ap-northeast-1a"]
}
```

So với `terraform state mv`: `moved` nằm trong code, được review qua PR và tự áp dụng cho **mọi** môi trường (dev, prd…) khi apply. Giữ `moved` một thời gian (hoặc mãi mãi trong module dùng chung) để các state chưa apply vẫn nâng cấp được.

### 3. `removed` — ngừng quản lý nhưng giữ tài nguyên (Terraform ≥ 1.7)

```hcl
# Xoá khối resource "aws_s3_bucket" "old_logs" và thêm:
removed {
  from = aws_s3_bucket.old_logs

  lifecycle {
    destroy = false     # chỉ xoá khỏi state, bucket vẫn còn trên AWS
  }
}
```

Tương đương `terraform state rm` nhưng an toàn và review được.

### 4. `for_each` với map object

Quản lý nhiều SG rule/ECR repo/user từ một cấu trúc dữ liệu:

```hcl
variable "services" {
  type = map(object({
    port          = number
    cpu           = optional(number, 256)
    memory        = optional(number, 512)
    desired_count = optional(number, 1)
    public        = optional(bool, false)
  }))
  default = {
    web    = { port = 3000, public = true }
    api    = { port = 8080, cpu = 512, memory = 1024 }
    worker = { port = 9000, desired_count = 2 }
  }
}

resource "aws_ecr_repository" "svc" {
  for_each = var.services
  name     = "demo-${each.key}"
}

module "svc" {
  source   = "../../modules/ecs-service"
  for_each = var.services

  name           = "demo-dev"
  service_name   = each.key
  image          = "${aws_ecr_repository.svc[each.key].repository_url}:v1"
  container_port = each.value.port
  cpu            = each.value.cpu
  memory         = each.value.memory
  desired_count  = each.value.desired_count
  # ...
}

output "service_names" {
  value = { for k, m in module.svc : k => m.service_name }
}
```

Làm phẳng cấu trúc lồng nhau bằng `flatten` khi cần tạo tài nguyên cho từng cặp (ví dụ mỗi service × mỗi port):

```hcl
locals {
  rules = flatten([
    for svc, cfg in var.services : [
      for cidr in var.allowed_cidrs : {
        key  = "${svc}-${cidr}"
        port = cfg.port
        cidr = cidr
      }
    ]
  ])
}

resource "aws_vpc_security_group_ingress_rule" "this" {
  for_each          = { for r in local.rules : r.key => r }
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = each.value.cidr
  from_port         = each.value.port
  to_port           = each.value.port
  ip_protocol       = "tcp"
}
```

### 5. `dynamic` block — sinh khối lồng nhau

```hcl
variable "ingress" {
  type = list(object({ port = number, cidr = string }))
  default = [
    { port = 80,  cidr = "0.0.0.0/0" },
    { port = 443, cidr = "0.0.0.0/0" },
  ]
}

resource "aws_security_group" "web" {
  name   = "demo-web"
  vpc_id = var.vpc_id

  dynamic "ingress" {
    for_each = var.ingress
    content {
      from_port   = ingress.value.port
      to_port     = ingress.value.port
      protocol    = "tcp"
      cidr_blocks = [ingress.value.cidr]
    }
  }
}
```

Bật/tắt một khối: `for_each = var.enabled ? [1] : []` (như listener redirect trong module `alb`).

> ⚠️ Đừng lạm dụng `dynamic` — code khó đọc. Ưu tiên resource riêng (`aws_vpc_security_group_ingress_rule` + `for_each`) khi provider hỗ trợ.

### 6. Provider alias — nhiều region / nhiều account

```hcl
provider "aws" {
  region = "ap-northeast-1"
}

provider "aws" {
  alias  = "virginia"
  region = "us-east-1"
}

provider "aws" {
  alias  = "prd"
  region = "ap-northeast-1"
  assume_role {
    role_arn = "arn:aws:iam::222222222222:role/terraform"
  }
}

# Chứng chỉ cho CloudFront phải ở us-east-1
resource "aws_acm_certificate" "cdn" {
  provider          = aws.virginia
  domain_name       = "www.example.com"
  validation_method = "DNS"
}
```

Từ AWS provider v6, nhiều resource còn hỗ trợ thuộc tính **`region`** ở mức resource, giảm nhu cầu tạo alias chỉ để đổi region:

```hcl
resource "aws_s3_bucket" "replica" {
  region = "ap-southeast-1"
  bucket = "demo-replica-123456789012"
}
```

### 7. Giữ secret khỏi state: ephemeral & write-only

**Ephemeral resource** (Terraform ≥ 1.10): giá trị chỉ tồn tại trong lúc chạy, **không ghi vào plan/state**.

**Write-only argument** (Terraform ≥ 1.11): thuộc tính chỉ gửi lên API, không lưu lại. Kết hợp:

```hcl
ephemeral "random_password" "db" {
  length  = 24
  special = false
}

resource "aws_secretsmanager_secret" "db" {
  name = "demo/dev/db-password"
}

resource "aws_secretsmanager_secret_version" "db" {
  secret_id                = aws_secretsmanager_secret.db.id
  secret_string_wo         = ephemeral.random_password.db.result
  secret_string_wo_version = 1            # tăng số này để xoay mật khẩu
}

resource "aws_db_instance" "this" {
  # ...
  password_wo         = ephemeral.random_password.db.result
  password_wo_version = 1
}
```

Đọc secret có sẵn mà không lưu vào state:

```hcl
ephemeral "aws_secretsmanager_secret_version" "api_key" {
  secret_id = "demo/dev/api-key"
}
```

> 💡 Với RDS, cách đơn giản nhất vẫn là `manage_master_user_password = true` (dùng trong lab). Ephemeral/write-only hữu ích cho các trường hợp khác: mật khẩu Redis AUTH, token bên thứ ba… Kiểm tra resource nào hỗ trợ thuộc tính `*_wo` trong tài liệu provider.

### 8. `terraform test` (Terraform ≥ 1.6)

File `*.tftest.hcl` trong thư mục `tests/` của module — bản đầy đủ: [`modules/network/tests/network.tftest.hcl`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/terraform/03-ecs-fargate/modules/network/tests/network.tftest.hcl) (rút gọn bên dưới):

```hcl
# modules/network/tests/network.tftest.hcl
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
    }
  }
}

variables {
  name     = "test"
  vpc_cidr = "10.99.0.0/16"
}

run "no_nat_by_default" {
  command = plan

  assert {
    condition     = length(aws_nat_gateway.this) == 0
    error_message = "Mặc định không được tạo NAT Gateway."
  }

  assert {
    condition     = aws_subnet.private[0].cidr_block == "10.99.10.0/24"
    error_message = "Private subnet đầu tiên phải là 10.99.10.0/24."
  }
}

run "nat_per_az" {
  command = plan

  variables {
    enable_nat_gateway = true
    single_nat_gateway = false
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 2
    error_message = "Phải có 1 NAT mỗi AZ."
  }
}
```

```bash
cd examples/terraform/03-ecs-fargate/modules/network
terraform init
terraform test
# tests/network.tftest.hcl... in progress
#   run "no_nat_by_default"... pass
#   run "single_nat"... pass
#   run "nat_per_az"... pass
# Success! 3 passed, 0 failed.
```

- `command = plan` + `mock_provider` (≥ 1.7): không cần AWS credential, chạy trong vài giây — hợp cho CI mỗi PR.
- `command = apply` (mặc định): tạo tài nguyên thật rồi tự destroy — integration test, chạy hằng đêm.

### 9. Lint & quét bảo mật

**tflint** — bắt lỗi provider-specific mà `validate` bỏ qua (instance type không tồn tại, biến không dùng…):

```hcl
# .tflint.hcl
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "aws" {
  enabled = true
  version = "0.40.0"     # kiểm tra bản mới nhất trên GitHub terraform-linters/tflint-ruleset-aws
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}
```

```bash
brew install tflint
tflint --init
tflint --recursive
```

**Trivy** (thay thế tfsec) và **Checkov** — quét cấu hình sai về bảo mật:

```bash
brew install trivy
trivy config examples/terraform/
# AVD-AWS-0107 (HIGH): Security group rule allows ingress from public internet.
# AVD-AWS-0053 (HIGH): Load balancer is exposed publicly.   <- chấp nhận được với ALB public

pip install checkov
checkov -d examples/terraform/03-ecs-fargate --compact
```

Bỏ qua cảnh báo có chủ đích bằng comment, luôn kèm lý do:

```hcl
#trivy:ignore:AVD-AWS-0053  ALB public là thiết kế, phía sau có WAF
resource "aws_lb" "this" {
  # ...
}
```

### 10. pre-commit-terraform

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/antonbabenko/pre-commit-terraform
    rev: v1.99.0          # kiểm tra tag mới nhất
    hooks:
      - id: terraform_fmt
      - id: terraform_validate
      - id: terraform_tflint
      - id: terraform_trivy
      - id: terraform_docs
```

```bash
brew install pre-commit
pre-commit install
pre-commit run --all-files
```

### 11. Phát hiện drift

Drift = hạ tầng thật khác code (ai đó sửa bằng Console). Chạy `plan` định kỳ:

```bash
terraform plan -detailed-exitcode -lock=false
# exit 0: không thay đổi | exit 1: lỗi | exit 2: có drift/thay đổi
```

GitHub Actions chạy hằng ngày (dùng OIDC — xem [chương CI/CD](../08-cicd/01-github-actions-oidc.md)):

```yaml
on:
  schedule:
    - cron: "0 0 * * *"    # 09:00 JST
jobs:
  drift:
    runs-on: ubuntu-latest
    permissions: { id-token: write, contents: read }
    steps:
      - uses: actions/checkout@v4
      - uses: hashicorp/setup-terraform@v3
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ secrets.AWS_PLAN_ROLE_ARN }}
          aws-region: ap-northeast-1
      - working-directory: examples/terraform/03-ecs-fargate/envs/prd
        run: |
          terraform init -input=false
          set +e
          terraform plan -detailed-exitcode -lock=false -input=false
          code=$?
          if [ $code -eq 2 ]; then echo "::error::Drift detected"; exit 1; fi
          exit $code
```

Xử lý drift: (a) thay đổi đúng → cập nhật code cho khớp; (b) thay đổi sai → `terraform apply` để đưa về như code. Phòng ngừa: chỉ cho người dùng quyền **ReadOnly** trên Console ở prd.

## Kiểm tra kết quả

Bài tập tổng hợp:

1. Tạo 1 SG bằng Console tên `demo-legacy-sg` → import bằng `import` block + `-generate-config-out`.
2. Đổi tên resource vừa import, thêm `moved` → plan `0 to change`.
3. Thêm `removed { lifecycle { destroy = false } }` → apply → SG vẫn còn trên Console nhưng `terraform state list` không còn.
4. Viết 1 test `command = plan` cho module `alb` kiểm tra: không có `certificate_arn` thì không tạo listener 443.

## Dọn dẹp tài nguyên

Xoá SG `demo-legacy-sg` bằng Console (sau bước 3 Terraform không còn quản lý nó).

## Ghi nhớ cho kỳ thi Terraform Associate

- `import` block (≥ 1.5) + `terraform plan -generate-config-out=file.tf`; CLI `terraform import ADDR ID` vẫn tồn tại nhưng không sinh code.
- `moved` (≥ 1.1) thay `terraform state mv`; `removed` (≥ 1.7) thay `terraform state rm`.
- `dynamic "block" { for_each = ... content { ... } }`; biến lặp mặc định là tên block (`ingress.value`).
- Provider alias: `provider = aws.alias` trong resource; `providers = { aws = aws.alias }` cho module.
- Ephemeral (≥ 1.10) & write-only `*_wo` (≥ 1.11) giữ secret khỏi state.
- `terraform test` dùng `*.tftest.hcl`, khối `run`, `assert`, `command = plan|apply`, `mock_provider`.
- `terraform plan -detailed-exitcode`: 0 / 1 / 2.
- Sentinel / OPA là policy-as-code trong HCP Terraform.

## Câu hỏi ôn tập

1. Bạn đổi `count` sang `for_each` cho `aws_subnet.private`. Làm sao tránh Terraform tạo lại subnet?
2. Khác biệt giữa `terraform import` CLI và `import` block?
3. Muốn Terraform ngừng quản lý một S3 bucket chứa dữ liệu quan trọng, qua PR review. Viết khối cần thiết.
4. `terraform test` với `command = plan` + `mock_provider` có cần AWS credential không?
5. Exit code nào của `terraform plan -detailed-exitcode` báo có drift?

<details>
<summary>Đáp án</summary>

1. Thêm `moved { from = aws_subnet.private[0] to = aws_subnet.private["ap-northeast-1a"] }` cho từng phần tử.
2. CLI import chỉ ghi vào state ngay lập tức, cần viết code trước, không xem trước được; `import` block nằm trong code, hiện trong plan, review qua PR, có thể sinh code bằng `-generate-config-out`, hỗ trợ `for_each`.
3. Xoá khối `resource` và thêm `removed { from = aws_s3_bucket.data  lifecycle { destroy = false } }`.
4. Không — provider được mock, không gọi API.
5. Exit code `2`.

</details>
