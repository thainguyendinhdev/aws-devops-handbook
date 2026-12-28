# Cheat sheet Terraform

> Tra cứu nhanh lệnh, cú pháp HCL, thao tác state và lỗi hay gặp. Phiên bản: Terraform `>= 1.10`, AWS provider `~> 6.0`.
> Học bài bản: [Phần VII — Terraform](../07-terraform/01-gioi-thieu.md).

## 1. Lệnh cơ bản

| Lệnh | Tác dụng |
|---|---|
| `terraform init` | Tải provider/module, cấu hình backend |
| `terraform init -upgrade` | Nâng provider/module lên bản mới nhất thoả constraint |
| `terraform init -reconfigure` | Cấu hình lại backend (bỏ cấu hình cũ) |
| `terraform init -migrate-state` | Chuyển state sang backend mới |
| `terraform fmt -recursive` | Format code |
| `terraform validate` | Kiểm tra cú pháp & tham chiếu |
| `terraform plan -out=tfplan` | Xem thay đổi, lưu plan ra file |
| `terraform apply tfplan` | Áp dụng đúng plan đã lưu |
| `terraform apply -auto-approve` | Áp dụng không hỏi (chỉ dùng trong CI) |
| `terraform destroy` | Xoá toàn bộ tài nguyên của state |
| `terraform plan -destroy` | Xem trước những gì sẽ bị xoá |
| `terraform plan -target=module.vpc` | Chỉ plan 1 phần (dùng khi khẩn cấp, không lạm dụng) |
| `terraform apply -replace=aws_instance.web` | Buộc tạo lại 1 resource (thay `taint` cũ) |
| `terraform plan -refresh-only` | Chỉ cập nhật state theo thực tế, không đổi hạ tầng |
| `terraform output` / `terraform output -raw alb_dns` | Xem output |
| `terraform console` | REPL thử biểu thức, function |
| `terraform graph \| dot -Tsvg > graph.svg` | Vẽ đồ thị phụ thuộc |
| `terraform providers lock -platform=linux_amd64 -platform=darwin_arm64` | Ghi hash provider cho nhiều OS vào `.terraform.lock.hcl` |
| `terraform test` | Chạy file `*.tftest.hcl` |
| `terraform workspace list/new/select` | Quản lý workspace |

Biến môi trường hữu ích:

```bash
export TF_LOG=DEBUG            # TRACE | DEBUG | INFO | WARN | ERROR
export TF_LOG_PATH=./tf.log
export TF_VAR_db_password=...  # truyền giá trị cho variable "db_password"
export TF_CLI_ARGS_plan="-parallelism=20"
export TF_PLUGIN_CACHE_DIR="$HOME/.terraform.d/plugin-cache"   # dùng chung provider giữa các dự án
```

## 2. Khung dự án

```hcl
# versions.tf
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
  backend "s3" {
    bucket       = "demo-tfstate-111122223333"
    key          = "envs/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true   # S3 native locking (Terraform >= 1.10), không cần DynamoDB
  }
}

# providers.tf
provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "handbook"
      Env       = var.env
      ManagedBy = "terraform"
    }
  }
}

provider "aws" {               # provider alias cho region khác (ví dụ ACM cho CloudFront)
  alias  = "us_east_1"
  region = "us-east-1"
}
```

## 3. HCL hay dùng

### Variable, local, output

```hcl
variable "env" {
  type        = string
  description = "Tên môi trường"
  validation {
    condition     = contains(["dev", "stg", "prd"], var.env)
    error_message = "env phải là dev, stg hoặc prd."
  }
}

variable "db_password" {
  type      = string
  sensitive = true
}

variable "subnets" {
  type = map(object({
    cidr = string
    az   = string
  }))
}

locals {
  name   = "demo-${var.env}"
  is_prd = var.env == "prd"
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}
```

### Data source

```hcl
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_availability_zones" "available" { state = "available" }

data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
# dùng: ami = data.aws_ssm_parameter.al2023.value
```

### count, for_each, conditional

```hcl
resource "aws_subnet" "public" {
  for_each          = var.subnets            # map → key ổn định, khuyến nghị hơn count
  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az
  tags              = { Name = "${local.name}-public-${each.key}" }
}

resource "aws_nat_gateway" "this" {
  count         = local.is_prd ? 2 : 1        # prd: NAT mỗi AZ, dev: 1 NAT
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = values(aws_subnet.public)[count.index].id
}

resource "aws_cloudwatch_metric_alarm" "cpu" {
  count = var.enable_alarm ? 1 : 0           # bật/tắt resource
  # ...
}
```

### for expression & function hay dùng

```hcl
locals {
  public_subnet_ids = [for s in aws_subnet.public : s.id]
  az_to_subnet      = { for k, s in aws_subnet.public : s.availability_zone => s.id }
  upper_names       = [for n in var.names : upper(n) if n != ""]

  cidrs = [for i in range(3) : cidrsubnet("10.0.0.0/16", 8, i)]   # 10.0.0.0/24, 10.0.1.0/24, 10.0.2.0/24
}
```

| Function | Ví dụ |
|---|---|
| `cidrsubnet(prefix, newbits, netnum)` | `cidrsubnet("10.0.0.0/16", 8, 2)` → `10.0.2.0/24` |
| `merge(map1, map2)` | Gộp tag |
| `lookup(map, key, default)` | Lấy giá trị có mặc định |
| `try(expr, fallback)` | Tránh lỗi khi attribute không tồn tại |
| `coalesce(a, b)` | Giá trị không rỗng đầu tiên |
| `jsonencode(obj)` | Viết IAM policy / container definitions |
| `templatefile(path, vars)` | Render user data |
| `file(path)` / `filebase64(path)` | Đọc file |
| `toset(list)` | Dùng list với `for_each` |
| `flatten(list)` | Làm phẳng list lồng nhau |
| `format("%s-%03d", a, n)` | Định dạng chuỗi |

### dynamic block

```hcl
resource "aws_security_group" "web" {
  name   = "${local.name}-web"
  vpc_id = aws_vpc.this.id

  dynamic "ingress" {
    for_each = var.ingress_ports
    content {
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = ["0.0.0.0/0"]
    }
  }
}
```

### lifecycle

```hcl
resource "aws_ecs_service" "web" {
  # ...
  lifecycle {
    ignore_changes        = [task_definition, desired_count]   # để CI/CD và auto scaling quản lý
    create_before_destroy = true
    prevent_destroy       = false   # true cho DB production
  }
}
```

### Module

```hcl
module "vpc" {
  source = "./modules/vpc"            # local
  # source  = "terraform-aws-modules/vpc/aws"   # registry
  # version = "~> 6.0"
  name = local.name
  cidr = "10.0.0.0/16"
}

# dùng output của module
resource "aws_lb" "this" {
  subnets = module.vpc.public_subnet_ids
}
```

## 4. Thao tác state

| Lệnh | Khi nào dùng |
|---|---|
| `terraform state list` | Liệt kê resource trong state |
| `terraform state show aws_instance.web` | Xem chi tiết 1 resource |
| `terraform state mv aws_instance.a aws_instance.b` | Đổi tên (nên dùng block `moved`) |
| `terraform state rm aws_s3_bucket.logs` | Bỏ quản lý resource mà **không xoá** trên AWS (nên dùng block `removed`) |
| `terraform state pull > backup.tfstate` | Tải state về (backup) |
| `terraform force-unlock <LOCK_ID>` | Gỡ lock bị kẹt (chắc chắn không ai đang chạy) |
| `terraform import aws_s3_bucket.logs my-bucket` | Import kiểu cũ (nên dùng block `import`) |

Cách làm khai báo (declarative), có plan rõ ràng — khuyến nghị:

```hcl
# Import tài nguyên tạo tay vào Terraform
import {
  to = aws_s3_bucket.logs
  id = "demo-logs-bucket"
}
# terraform plan -generate-config-out=generated.tf  → tự sinh code resource

# Đổi tên / chuyển vào module mà không tạo lại
moved {
  from = aws_instance.web
  to   = module.web.aws_instance.this
}

# Bỏ khỏi state nhưng giữ tài nguyên
removed {
  from = aws_s3_bucket.legacy
  lifecycle { destroy = false }
}
```

## 5. Lỗi hay gặp

| Lỗi | Nguyên nhân | Cách xử lý |
|---|---|---|
| `Error acquiring the state lock` | Có người/CI đang chạy, hoặc lần trước bị ngắt | Chờ; nếu chắc chắn kẹt → `terraform force-unlock <ID>` |
| `Backend configuration changed` | Sửa block `backend` | `terraform init -reconfigure` hoặc `-migrate-state` |
| `Inconsistent dependency lock file` | Provider version đổi | `terraform init -upgrade`, commit `.terraform.lock.hcl` |
| `No valid credential sources found` | Chưa đăng nhập / sai profile | `aws sso login --profile dev`, `export AWS_PROFILE=dev` |
| `The "for_each" value depends on resource attributes that cannot be determined until apply` | Key của `for_each` phụ thuộc giá trị chưa biết | Dùng key tĩnh (tên/biến), không dùng ID sinh ra lúc apply |
| `Cycle: ...` | Hai resource tham chiếu lẫn nhau (thường SG ↔ SG) | Tách rule ra `aws_vpc_security_group_ingress_rule` |
| `BucketAlreadyExists` | Tên S3 bucket phải unique toàn cầu | Thêm account ID / hậu tố ngẫu nhiên |
| `DependencyViolation` khi destroy | Còn ENI/tài nguyên tạo ngoài Terraform dùng SG/subnet | Xoá tài nguyên ngoài Terraform trước, rồi destroy lại |
| Plan luôn báo thay đổi (perpetual diff) | Giá trị bị AWS chuẩn hoá (JSON policy, tag) hoặc thay đổi bởi hệ thống khác | `jsonencode()`, `ignore_changes`, sửa đúng định dạng |
| `Error: creating ECS Service: InvalidParameterException: The target group ... does not have an associated load balancer` | Tạo service trước khi listener gắn target group | `depends_on = [aws_lb_listener.http]` |

## 6. `.gitignore` cho Terraform

```gitignore
**/.terraform/*
*.tfstate
*.tfstate.*
*.tfplan
crash.log
*.auto.tfvars
override.tf
override.tf.json
# KHÔNG ignore .terraform.lock.hcl — phải commit
```

## 7. Công cụ đi kèm

| Công cụ | Dùng để |
|---|---|
| `tflint` (+ ruleset AWS) | Lint: instance type sai, thiếu tag, cú pháp lỗi thời |
| `trivy config .` / `checkov -d .` | Quét bảo mật cấu hình (SG mở 0.0.0.0/0, S3 không mã hoá…) |
| `terraform-docs markdown table .` | Sinh README cho module |
| `infracost breakdown --path .` | Ước tính chi phí từ code |
| `pre-commit` (antonbabenko/pre-commit-terraform) | Chạy fmt/validate/tflint/docs trước mỗi commit |
| `tfenv` / `mise` | Quản lý nhiều phiên bản Terraform |
