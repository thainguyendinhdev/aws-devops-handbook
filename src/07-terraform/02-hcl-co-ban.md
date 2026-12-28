# HCL: provider, resource, variable, output

> **Mục tiêu:**
> - Đọc và viết được mọi khối cơ bản của HCL: `terraform`, `provider`, `resource`, `data`, `variable`, `locals`, `output`
> - Dùng đúng `count` vs `for_each`, `depends_on`, `lifecycle`
> - Biết các hàm và biểu thức hay dùng (`for`, điều kiện, `cidrsubnet`, `templatefile`, `jsonencode`…)
>
> **Liên quan chứng chỉ:** Terraform Associate (Objectives: Terraform basics, configuration)
> **Chi phí lab:** 0 USD (chỉ chạy `terraform console` / `plan`)

## Khái niệm

### Cấu trúc file trong một thư mục

Terraform đọc **tất cả** file `*.tf` trong thư mục hiện tại như một khối (root module). Tên file chỉ để con người dễ đọc; quy ước phổ biến:

```text
.
├── versions.tf     # terraform {} + required_providers + provider {}
├── main.tf         # resource, data, module
├── variables.tf    # variable {}
├── outputs.tf      # output {}
├── locals.tf       # (tuỳ chọn) locals {}
└── terraform.tfvars  # giá trị cho variable
```

### Cú pháp chung

```hcl
<BLOCK_TYPE> "<LABEL_1>" "<LABEL_2>" {
  argument = value          # gán giá trị
  nested_block {            # khối con
    key = "value"
  }
}
# comment 1 dòng (cũng có thể dùng //)
/* comment nhiều dòng */
```

Kiểu dữ liệu: `string`, `number`, `bool`, `list(...)`, `set(...)`, `map(...)`, `object({...})`, `tuple([...])`, `any`, giá trị `null`.

## Sơ đồ: các khối liên kết với nhau thế nào

```mermaid
flowchart LR
    V[variable<br/>đầu vào] --> L[locals<br/>giá trị tính toán]
    V --> R
    L --> R[resource<br/>tạo/quản lý]
    D[data<br/>đọc tài nguyên có sẵn] --> R
    R --> R2[resource khác<br/>tham chiếu thuộc tính]
    R --> O[output<br/>đầu ra]
    P[provider<br/>cấu hình kết nối] -.-> R & D
```

## Thực hành

### 1. `terraform` và `provider`

```hcl
terraform {
  required_version = ">= 1.10"           # version Terraform CLI

  required_providers {
    aws = {
      source  = "hashicorp/aws"          # <namespace>/<tên> trên registry.terraform.io
      version = "~> 6.0"                 # >= 6.0, < 7.0
    }
  }
}

provider "aws" {
  region = "ap-northeast-1"

  # Gắn tag cho MỌI tài nguyên provider này tạo ra
  default_tags {
    tags = {
      Project   = "demo"
      ManagedBy = "terraform"
    }
  }
}
```

Toán tử version:

| Ràng buộc | Nghĩa |
|---|---|
| `= 6.2.0` | Đúng bản này |
| `>= 6.0` | Từ 6.0 trở lên (kể cả 7.x — nguy hiểm) |
| `~> 6.0` | `>= 6.0, < 7.0` — **khuyến nghị** |
| `~> 6.2.0` | `>= 6.2.0, < 6.3.0` |

### 2. `resource` — tài nguyên Terraform quản lý

```hcl
resource "aws_security_group" "web" {   # kiểu "aws_security_group", tên local "web"
  name   = "demo-web-sg"
  vpc_id = data.aws_vpc.default.id
}

resource "aws_vpc_security_group_ingress_rule" "http" {
  security_group_id = aws_security_group.web.id   # tham chiếu: <kiểu>.<tên>.<thuộc tính>
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}
```

Tham chiếu `aws_security_group.web.id` tạo ra **phụ thuộc ngầm**: Terraform tạo SG trước rồi mới tạo rule.

> 💡 **Mẹo:** Với provider AWS v5+, viết rule SG bằng resource riêng `aws_vpc_security_group_ingress_rule` / `egress_rule` thay vì khối `ingress {}` lồng trong `aws_security_group` — dễ thêm/bớt rule mà không thay thế cả SG.

### 3. `data` — đọc tài nguyên có sẵn (không tạo)

```hcl
data "aws_vpc" "default" {
  default = true
}

# AMI Amazon Linux 2023 mới nhất từ SSM Parameter public
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

data "aws_availability_zones" "available" {
  state = "available"
}

data "aws_caller_identity" "current" {}
```

Dùng: `data.aws_vpc.default.id`, `data.aws_ssm_parameter.al2023.value`, `data.aws_caller_identity.current.account_id`.

### 4. `variable` — đầu vào

```hcl
variable "instance_type" {
  description = "Loại EC2"
  type        = string
  default     = "t3.micro"
}

variable "env" {
  type = string
  validation {
    condition     = contains(["dev", "stg", "prd"], var.env)
    error_message = "env phải là dev, stg hoặc prd."
  }
}

variable "db_password" {
  type      = string
  sensitive = true          # ẩn trong output plan/apply (nhưng VẪN nằm trong state!)
}

variable "subnets" {
  type = map(object({
    cidr = string
    az   = string
    public = optional(bool, false)   # thuộc tính tuỳ chọn có giá trị mặc định
  }))
}
```

Thứ tự ưu tiên giá trị (sau thắng trước):

```mermaid
flowchart LR
    A[default trong variable] --> B[biến môi trường<br/>TF_VAR_env=dev]
    B --> C[terraform.tfvars]
    C --> D[*.auto.tfvars<br/>theo thứ tự tên]
    D --> E["-var-file=prd.tfvars"]
    E --> F["-var env=prd<br/>(ưu tiên cao nhất)"]
```

Từ Terraform 1.9, `validation` được tham chiếu tới **biến khác**:

```hcl
variable "tasks_in_public_subnets" {
  type = bool
  validation {
    condition     = var.tasks_in_public_subnets || var.enable_nat_gateway
    error_message = "Task ở private subnet cần NAT Gateway."
  }
}
```

### 5. `locals` — giá trị trung gian

```hcl
locals {
  name = "${var.project}-${var.env}"         # demo-dev
  common_tags = {
    Project = var.project
    Env     = var.env
  }
  azs = slice(data.aws_availability_zones.available.names, 0, 2)
}

resource "aws_vpc" "this" {
  cidr_block = "10.0.0.0/16"
  tags       = merge(local.common_tags, { Name = local.name })
}
```

### 6. `output` — đầu ra

```hcl
output "alb_dns_name" {
  description = "DNS của ALB"
  value       = aws_lb.this.dns_name
}

output "db_password" {
  value     = random_password.db.result
  sensitive = true
}
```

```bash
terraform output                    # in tất cả
terraform output -raw alb_dns_name  # in giá trị thô, dùng trong script
terraform output -json              # cho CI đọc bằng jq
```

### 7. `count` vs `for_each`

```hcl
# count: tạo N bản giống nhau, đánh số 0..N-1
resource "aws_subnet" "public" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = cidrsubnet("10.0.0.0/16", 8, count.index)   # 10.0.0.0/24, 10.0.1.0/24
  availability_zone = local.azs[count.index]
}
# tham chiếu: aws_subnet.public[0].id, aws_subnet.public[*].id (splat -> list)

# for_each: mỗi phần tử map/set một bản, định danh bằng key
resource "aws_iam_user" "dev" {
  for_each = toset(["alice", "bob"])
  name     = each.value
}
# tham chiếu: aws_iam_user.dev["alice"].arn

# điều kiện bật/tắt tài nguyên
resource "aws_nat_gateway" "this" {
  count = var.enable_nat_gateway ? 1 : 0
  # ...
}
```

| | `count` | `for_each` |
|---|---|---|
| Định danh | Số thứ tự `[0]`, `[1]` | Key `["alice"]` |
| Xoá phần tử giữa danh sách | ❌ Các phần tử sau bị **đánh số lại → bị thay thế** | ✅ Chỉ xoá đúng phần tử đó |
| Dùng khi | Các bản giống hệt, hoặc bật/tắt `0/1` | Mỗi bản có cấu hình riêng, danh sách hay thay đổi |

> ⚠️ **Cảnh báo:** `count = length(var.users)` rồi xoá user ở đầu danh sách → Terraform xoá và tạo lại tất cả user phía sau. Dùng `for_each` cho danh sách có thể thay đổi.

### 8. Biểu thức hay dùng

```hcl
# Điều kiện
instance_type = var.env == "prd" ? "m7g.large" : "t4g.micro"

# for -> list
upper_names = [for n in var.names : upper(n)]

# for -> map, có lọc
public_subnets = { for k, s in var.subnets : k => s if s.public }

# splat
subnet_ids = aws_subnet.public[*].id

# chuỗi nhiều dòng (heredoc), <<- cho phép thụt lề
user_data = <<-EOT
  #!/bin/bash
  echo "env=${var.env}" > /etc/app.env
EOT

# Directive trong chuỗi
greeting = "Hello, %{ if var.name != "" }${var.name}%{ else }guest%{ endif }!"
```

### 9. Hàm hay dùng

| Hàm | Ví dụ | Kết quả |
|---|---|---|
| `cidrsubnet(prefix, newbits, netnum)` | `cidrsubnet("10.0.0.0/16", 8, 2)` | `"10.0.2.0/24"` |
| `merge(map...)` | `merge({a=1}, {b=2})` | `{a=1, b=2}` |
| `lookup(map, key, default)` | `lookup(var.sizes, "prd", "t3.micro")` | |
| `try(expr, fallback)` | `try(var.cfg.port, 80)` | |
| `coalesce(a, b, ...)` | `coalesce(var.name, "default")` | Giá trị khác null/"" đầu tiên |
| `length`, `slice`, `concat`, `flatten`, `distinct` | `slice(azs, 0, 2)` | |
| `toset`, `tolist`, `tomap`, `tostring`, `tonumber` | | Chuyển kiểu |
| `jsonencode` / `jsondecode` | IAM policy, ECS container definitions | |
| `templatefile(path, vars)` | `templatefile("user_data.sh.tftpl", { env = "dev" })` | Render file mẫu |
| `file(path)` | `file("${path.module}/policy.json")` | Đọc file |
| `base64encode` | user_data cho Launch Template | |
| `format`, `join`, `split`, `replace`, `lower` | `join(",", ["a","b"])` | `"a,b"` |

Thử ngay không cần AWS:

```bash
terraform console
> cidrsubnet("10.20.0.0/16", 8, 10)
"10.20.10.0/24"
> [for i in range(3) : "subnet-${i}"]
[ "subnet-0", "subnet-1", "subnet-2" ]
> merge({ a = 1 }, { a = 2, b = 3 })
{ "a" = 2, "b" = 3 }
```

### 10. `depends_on` — phụ thuộc tường minh

Chỉ dùng khi phụ thuộc **không thể hiện qua tham chiếu**:

```hcl
resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  # NAT cần IGW đã gắn vào VPC, nhưng không có thuộc tính nào tham chiếu IGW
  depends_on = [aws_internet_gateway.this]
}
```

### 11. `lifecycle`

```hcl
resource "aws_ecs_service" "web" {
  # ...
  lifecycle {
    create_before_destroy = true          # tạo bản mới trước rồi mới xoá bản cũ
    prevent_destroy       = true          # terraform destroy/replace sẽ báo lỗi
    ignore_changes        = [desired_count, task_definition]  # bỏ qua thay đổi từ bên ngoài
    replace_triggered_by  = [aws_launch_template.app.id]      # thay thế khi tài nguyên khác đổi
  }
}

resource "aws_instance" "web" {
  # ...
  lifecycle {
    precondition {
      condition     = data.aws_ec2_instance_type.this.free_tier_eligible
      error_message = "Chỉ dùng loại instance Free Tier."
    }
    postcondition {
      condition     = self.public_ip != ""
      error_message = "Instance phải có public IP."
    }
  }
}
```

> 💡 **Mẹo:** `ignore_changes = [desired_count]` là bắt buộc khi ECS/ASG có Auto Scaling — nếu không, mỗi lần `apply` Terraform sẽ kéo số task về giá trị cứng trong code.

## Kiểm tra kết quả

Tạo thư mục thử, dán đoạn sau và chạy `terraform init && terraform plan`:

```hcl
variable "users" {
  type    = map(object({ team = string }))
  default = {
    alice = { team = "backend" }
    bob   = { team = "frontend" }
  }
}

locals {
  backend_users = [for name, u in var.users : name if u.team == "backend"]
}

output "backend_users" {
  value = local.backend_users     # ["alice"]
}
```

`plan` phải hiển thị `Changes to Outputs: + backend_users = ["alice"]` và không tạo tài nguyên nào.

## Dọn dẹp tài nguyên

Không tạo tài nguyên AWS — chỉ cần xoá thư mục thử.

## Ghi nhớ cho kỳ thi Terraform Associate

- Tham chiếu: `var.x`, `local.x`, `<type>.<name>.<attr>`, `data.<type>.<name>.<attr>`, `module.<name>.<output>`.
- Thứ tự ưu tiên biến: `-var` / `-var-file` > `*.auto.tfvars` > `terraform.tfvars` > `TF_VAR_*` > `default`.
- `sensitive = true` chỉ ẩn trên màn hình, **không** mã hoá trong state.
- `count.index` vs `each.key` / `each.value`; không dùng `count` và `for_each` cùng lúc trên một resource.
- `for_each` chỉ nhận `map` hoặc `set(string)` — list phải `toset()`.
- `depends_on` cho phụ thuộc ẩn; phụ thuộc ngầm qua tham chiếu là cách ưu tiên.
- `lifecycle`: `create_before_destroy`, `prevent_destroy`, `ignore_changes`, `replace_triggered_by`, `precondition/postcondition`.
- `terraform console` để thử biểu thức.

## Câu hỏi ôn tập

1. Bạn có `count = length(var.azs)` với `["a","b","c"]`. Xoá `"a"` thì chuyện gì xảy ra?
2. Biến được truyền bằng cả `TF_VAR_region=us-east-1` và `terraform.tfvars` (`region = "ap-northeast-1"`). Giá trị cuối cùng là gì?
3. Một output chứa mật khẩu bị Terraform báo lỗi khi plan. Cách sửa?
4. Khi nào cần `depends_on`?
5. Viết biểu thức lấy list ID của tất cả subnet tạo bằng `count` tên `aws_subnet.private`.

<details>
<summary>Đáp án</summary>

1. `"b"` từ index 1 về 0, `"c"` từ 2 về 1 → Terraform thay thế subnet `[0]`, `[1]` và xoá `[2]`. Dùng `for_each = toset(var.azs)` để tránh.
2. `ap-northeast-1` — `terraform.tfvars` ưu tiên hơn biến môi trường.
3. Thêm `sensitive = true` vào output (Terraform yêu cầu khi giá trị có nguồn gốc sensitive).
4. Khi có phụ thuộc mà Terraform không suy ra được từ tham chiếu (ví dụ NAT Gateway cần IGW, IAM policy phải gắn xong trước khi Lambda chạy).
5. `aws_subnet.private[*].id`.

</details>
