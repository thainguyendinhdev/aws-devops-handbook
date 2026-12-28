# Module & cấu trúc dự án

> **Mục tiêu:**
> - Viết module tái sử dụng với input (variable) và output rõ ràng
> - Gọi module từ local path, Git, Terraform Registry; khoá version đúng cách
> - Biết khi nào dùng module cộng đồng (`terraform-aws-modules`) và khi nào tự viết
> - Tổ chức repo hạ tầng cho nhiều stack, nhiều môi trường
>
> **Liên quan chứng chỉ:** Terraform Associate (Objectives: modules)
> **Chi phí lab:** 0 USD (chỉ `plan`)

## Khái niệm

**Module** = một thư mục chứa file `.tf`. Mọi thư mục bạn chạy `terraform` đều là **root module**; thư mục được gọi bằng khối `module {}` là **child module**.

```mermaid
flowchart TB
    subgraph ROOT["Root module: envs/dev"]
      M1["module network"]
      M2["module alb"]
      M3["module ecs_service"]
      M4["module rds"]
    end
    M1 -- vpc_id, subnet_ids --> M2
    M1 -- vpc_id, subnet_ids --> M3
    M1 -- private_subnet_ids --> M4
    M2 -- target_group_arn, alb_sg_id --> M3
    M3 -- service_sg_id --> M4
    M4 -- secret_arn, address --> M3
```

Module giống một **hàm**:

| Hàm | Module |
|---|---|
| Tham số | `variable` |
| Biến cục bộ | `locals`, `resource` bên trong |
| Giá trị trả về | `output` |
| Gọi hàm | `module "x" { source = "..." ... }` |

Root module **không** thấy tài nguyên bên trong child module — chỉ thấy `output` mà module xuất ra.

## Sơ đồ: cấu trúc repo khuyến nghị

```mermaid
flowchart LR
    R[infra/] --> MOD[modules/]
    R --> ENV[envs/]
    MOD --> N[network/]
    MOD --> A[alb/]
    MOD --> E[ecs-service/]
    MOD --> D[rds/]
    MOD --> C[ecr/]
    ENV --> DEV["dev/<br/>main.tf · variables.tf<br/>backend.tf (key=dev/...)"]
    ENV --> STG["stg/"]
    ENV --> PRD["prd/<br/>backend.tf (key=prd/...)"]
```

```text
examples/terraform/03-ecs-fargate/
├── modules/
│   ├── network/        # VPC, subnet, IGW, NAT, route table
│   │   ├── versions.tf
│   │   ├── variables.tf
│   │   ├── main.tf
│   │   └── outputs.tf
│   ├── alb/
│   ├── ecr/
│   ├── ecs-service/
│   └── rds/
└── envs/
    ├── dev/            # root module, state riêng
    │   ├── backend.tf
    │   ├── versions.tf   # provider {} chỉ khai báo ở root
    │   ├── main.tf       # gọi các module
    │   ├── variables.tf
    │   ├── outputs.tf
    │   └── terraform.tfvars.example
    └── prd/
```

## Thực hành

### 1. Viết một module

`modules/ecr/variables.tf`:

```hcl
variable "name" {
  description = "Tên repository, vd demo-web"
  type        = string
}

variable "create" {
  description = "true = tạo repo; false = dùng repo đã có"
  type        = bool
  default     = true
}
```

`modules/ecr/main.tf` (rút gọn):

```hcl
resource "aws_ecr_repository" "this" {
  count                = var.create ? 1 : 0
  name                 = var.name
  image_tag_mutability = "IMMUTABLE"
  image_scanning_configuration { scan_on_push = true }
}

data "aws_ecr_repository" "existing" {
  count = var.create ? 0 : 1
  name  = var.name
}
```

`modules/ecr/outputs.tf`:

```hcl
output "repository_url" {
  value = var.create ? aws_ecr_repository.this[0].repository_url : data.aws_ecr_repository.existing[0].repository_url
}
```

`modules/ecr/versions.tf` — module chỉ khai báo **ràng buộc** provider, không có khối `provider {}`:

```hcl
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}
```

> ⚠️ **Cảnh báo:** Không đặt `provider "aws" { region = ... }` trong child module. Module có provider riêng không dùng được `count`/`for_each`/`depends_on` và rất khó xoá. Provider chỉ cấu hình ở root, child module kế thừa (hoặc nhận qua `providers = {}`).

### 2. Gọi module

```hcl
module "ecr" {
  source = "../../modules/ecr"   # local path: không cần version
  name   = "demo-web"
}

module "ecs_service" {
  source = "../../modules/ecs-service"
  image  = "${module.ecr.repository_url}:${var.image_tag}"   # dùng output của module khác
  # ...
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}
```

Mỗi lần thêm/đổi `source` phải chạy lại `terraform init`.

### 3. Các loại `source`

| Nguồn | Ví dụ | Version |
|---|---|---|
| Local path | `source = "../modules/vpc"` | Không có (theo code cùng repo) |
| Terraform Registry | `source = "terraform-aws-modules/vpc/aws"` | `version = "~> 6.0"` |
| GitHub | `source = "github.com/my-org/tf-modules//vpc?ref=v1.4.0"` | Qua `?ref=` (tag/commit) |
| Git SSH | `source = "git::ssh://git@github.com/my-org/tf-modules.git//vpc?ref=v1.4.0"` | Qua `?ref=` |
| S3 | `source = "s3::https://s3-ap-northeast-1.amazonaws.com/bucket/vpc.zip"` | Theo tên file |
| HCP Terraform private registry | `source = "app.terraform.io/my-org/vpc/aws"` | `version = "..."` |

`//` tách repo và thư mục con. Luôn **ghim version** (tag hoặc commit SHA) cho module từ xa.

### 4. Module cộng đồng: `terraform-aws-modules`

```hcl
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "demo-dev"
  cidr = "10.20.0.0/16"

  azs             = ["ap-northeast-1a", "ap-northeast-1c"]
  public_subnets  = ["10.20.0.0/24", "10.20.1.0/24"]
  private_subnets = ["10.20.10.0/24", "10.20.11.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = true
}

# module.vpc.vpc_id, module.vpc.private_subnets ...
```

> 💡 Kiểm tra version mới nhất của module trên [registry.terraform.io](https://registry.terraform.io/modules/terraform-aws-modules/vpc/aws) trước khi dùng — major version mới thường đi kèm provider major mới.

| | Module cộng đồng | Tự viết |
|---|---|---|
| Ưu | Nhanh, nhiều tính năng (flow logs, IPv6, endpoints…), được hàng nghìn công ty dùng | Hiểu từng dòng, ít biến, đúng nhu cầu, dễ debug |
| Nhược | Hàng trăm biến, upgrade major có breaking change, khó đọc khi lỗi | Tốn thời gian, tự lo best practice |
| Hợp khi | VPC, EKS, RDS chuẩn; team nhỏ cần nhanh | Logic đặc thù công ty; khi học (sách này tự viết để bạn hiểu) |

Phương án lai phổ biến: **module nội bộ bọc module cộng đồng**, chỉ lộ vài biến theo chuẩn công ty.

### 5. Truyền provider vào module (multi-region)

```hcl
provider "aws" {
  region = "ap-northeast-1"
}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"          # CloudFront chỉ nhận chứng chỉ ACM ở us-east-1
}

module "cdn_cert" {
  source    = "../../modules/acm-cert"
  providers = { aws = aws.us_east_1 }
  domain    = "www.example.com"
}
```

### 6. Nguyên tắc thiết kế module

1. **Một mục đích**: `network`, `alb`, `ecs-service` — không làm module "everything".
2. **Ít input, có default hợp lý**; chỉ bắt buộc những gì thật sự khác nhau giữa môi trường.
3. **Output đủ dùng**: ID, ARN, tên, security group ID để module khác nối vào.
4. **Không hard-code** region, account ID — dùng `data "aws_region"`, `data "aws_caller_identity"`.
5. **`validation`** cho input dễ sai.
6. **README** cho mỗi module (có thể sinh bằng [`terraform-docs`](https://terraform-docs.io/)):

```bash
brew install terraform-docs
terraform-docs markdown table ./modules/ecs-service > ./modules/ecs-service/README.md
```

7. Module dùng chung nhiều repo: tách repo riêng, release theo **semantic versioning** (`v1.2.0`), ghi CHANGELOG.

## Kiểm tra kết quả

```bash
cd examples/terraform/03-ecs-fargate/envs/dev
terraform init -backend=false
terraform validate
# Success! The configuration is valid.

terraform providers           # cây provider của root + các module
terraform graph | head -20    # đồ thị phụ thuộc (dán vào https://dreampuf.github.io/GraphvizOnline)
```

Sau khi `init`, Terraform ghi danh sách module vào `.terraform/modules/modules.json`.

## Dọn dẹp tài nguyên

Không tạo tài nguyên. Xoá `.terraform/` nếu muốn.

## Ghi nhớ cho kỳ thi Terraform Associate

- Root module = thư mục chạy lệnh; child module = được gọi qua `module {}`.
- Truy cập giá trị module: `module.<tên>.<output>`; không truy cập trực tiếp resource bên trong.
- `version` chỉ dùng cho module từ **registry**; Git dùng `?ref=`.
- Đổi `source`/`version` ⇒ `terraform init` (hoặc `init -upgrade`).
- Module từ registry công khai có dạng `<namespace>/<name>/<provider>`.
- Module có thể dùng `count`, `for_each`, `depends_on` (Terraform ≥ 0.13).
- `providers = { aws = aws.alias }` để truyền provider alias vào module.

## Câu hỏi ôn tập

1. Root module muốn dùng `aws_lb.this.dns_name` nằm trong module `alb`. Cần làm gì?
2. Viết `source` cho module VPC trên GitHub repo `my-org/tf-modules`, thư mục `vpc`, tag `v2.1.0`.
3. Vì sao không nên khai báo khối `provider` trong child module?
4. Khi nào dùng `terraform-aws-modules/vpc/aws` thay vì tự viết?
5. Thuộc tính `version` có dùng được với `source = "../modules/vpc"` không?

<details>
<summary>Đáp án</summary>

1. Trong module `alb` thêm `output "alb_dns_name" { value = aws_lb.this.dns_name }`, rồi ở root dùng `module.alb.alb_dns_name`.
2. `source = "github.com/my-org/tf-modules//vpc?ref=v2.1.0"`.
3. Module chứa provider không dùng được với `count`/`for_each`/`depends_on`, và khi xoá module khỏi code Terraform không còn provider để xoá tài nguyên. Provider nên cấu hình ở root.
4. Khi cần dựng nhanh một VPC chuẩn với nhiều tính năng và team chấp nhận theo cách module đó thiết kế; tự viết khi cần kiểm soát hoàn toàn hoặc để học.
5. Không — `version` chỉ áp dụng cho module từ registry.

</details>
