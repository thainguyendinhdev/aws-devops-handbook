# Nhiều môi trường: dev / stg / prd

> **Mục tiêu:**
> - So sánh 3 cách tách môi trường: thư mục `envs/`, `terraform workspace`, Terragrunt
> - Tách state, biến, quyền theo môi trường
> - Quy trình đưa thay đổi từ dev → stg → prd an toàn
>
> **Liên quan chứng chỉ:** Terraform Associate (workspaces, variables); DOP-C02 (multi-environment, multi-account)
> **Chi phí lab:** 0 USD nếu chỉ `plan`; tạo thêm môi trường `stg` tốn như `dev`

## Khái niệm

Mỗi môi trường cần **tách riêng**:

| Thứ cần tách | Vì sao |
|---|---|
| State | `terraform destroy` ở dev không được đụng prd; lock riêng |
| Biến | Kích thước, số lượng, domain, CIDR khác nhau |
| Credential / quyền | Dev có thể apply tự do, prd cần review + role riêng |
| (Lý tưởng) AWS account | Giới hạn thiệt hại tối đa — xem [Multi-account](../10-nang-cao/02-multi-account.md) |

### So sánh 3 cách

```mermaid
flowchart TB
    subgraph A["① Thư mục envs/ (sách này dùng)"]
      a1[modules/] --> a2[envs/dev/main.tf]
      a1 --> a3[envs/prd/main.tf]
    end
    subgraph B["② terraform workspace"]
      b1["1 thư mục code"] --> b2["workspace dev → state env:/dev/..."]
      b1 --> b3["workspace prd → state env:/prd/..."]
    end
    subgraph C["③ Terragrunt"]
      c1["modules/"] --> c2["live/dev/terragrunt.hcl"]
      c1 --> c3["live/prd/terragrunt.hcl"]
      c4["root.hcl: backend, provider sinh tự động"] -.-> c2 & c3
    end
```

| Tiêu chí | ① Thư mục `envs/` | ② Workspace | ③ Terragrunt |
|---|---|---|---|
| Tách state | Mỗi thư mục backend `key` riêng | Tự động theo tên workspace | Tự sinh `key` theo đường dẫn |
| Khác biệt giữa env | Rõ ràng trong code từng thư mục | Phải dùng `terraform.workspace` + map lookup | Input riêng mỗi `terragrunt.hcl` |
| Khác account/backend mỗi env | ✅ Dễ | ❌ Cùng backend, khó dùng khác account | ✅ Dễ |
| Lặp code | Có (main.tf giống nhau) | Không | Ít nhất (DRY) |
| Rủi ro thao tác nhầm env | Thấp (phải `cd` đúng thư mục) | **Cao** (quên `workspace select`) | Thấp |
| Công cụ thêm | Không | Không | Cần cài Terragrunt |
| Hợp với | Đa số team, CI đơn giản | Môi trường tạm (feature branch, demo) giống hệt nhau | Nhiều account × nhiều region × nhiều stack |

> 💡 **Khuyến nghị:** Bắt đầu với **thư mục `envs/` + module dùng chung**. HashiCorp cũng khuyên không dùng CLI workspace để tách môi trường cần credential/quyền khác nhau.

## Thực hành

### Cách ① — Thư mục `envs/` (trong `examples/terraform/03-ecs-fargate`)

```text
envs/
├── dev/
│   ├── backend.tf      key = "03-ecs-fargate/dev/terraform.tfstate"
│   ├── main.tf         gọi ../../modules/*
│   ├── variables.tf    default cho dev (NAT off, Spot on, 1 task)
│   └── terraform.tfvars.example
└── prd/
    ├── backend.tf      key = "03-ecs-fargate/prd/terraform.tfstate"
    ├── main.tf         giống dev
    ├── variables.tf    default cho prd (NAT mỗi AZ, 2–6 task, Multi-AZ DB)
    └── terraform.tfvars.example
```

Tạo `stg` mới từ dev:

```bash
cd examples/terraform/03-ecs-fargate/envs
cp -r dev stg
sed -i '' 's#03-ecs-fargate/dev/#03-ecs-fargate/stg/#' stg/backend.tf   # Linux: sed -i (không có '')
sed -i '' 's/default = "dev"/default = "stg"/; s#10.20.0.0/16#10.25.0.0/16#' stg/variables.tf
cd stg && terraform init && terraform plan
```

Điểm quan trọng:

- **CIDR khác nhau** giữa môi trường (10.20 / 10.25 / 10.30) để sau này peering / Transit Gateway không trùng.
- Logic khác biệt dùng biến `env`, ví dụ trong `main.tf`:

```hcl
module "alb" {
  # ...
  deletion_protection = var.env == "prd"
}

module "rds" {
  # ...
  deletion_protection = var.env == "prd"
  skip_final_snapshot = var.env != "prd"
}
```

**Giảm lặp `main.tf`:** gói toàn bộ thành một module "stack" (`modules/app-stack`), mỗi `envs/<env>/main.tf` chỉ còn 1 khối `module "stack" { ... }` với các biến khác nhau.

### tfvars theo môi trường (biến thể của cách ①)

Một thư mục code, nhiều file biến + backend config:

```text
app/
├── main.tf
├── variables.tf
├── backend.tf          # backend "s3" {} rỗng (partial config)
└── env/
    ├── dev.tfvars
    ├── dev.backend.hcl
    ├── prd.tfvars
    └── prd.backend.hcl
```

```hcl
# env/prd.backend.hcl
bucket       = "demo-tfstate-123456789012-ap-northeast-1"
key          = "app/prd/terraform.tfstate"
region       = "ap-northeast-1"
use_lockfile = true
encrypt      = true
```

```bash
terraform init -reconfigure -backend-config=env/prd.backend.hcl
terraform plan -var-file=env/prd.tfvars
```

> ⚠️ Dễ nhầm: `init` với backend prd nhưng `plan` với `dev.tfvars`. Bọc bằng `Makefile`/script: `make plan ENV=prd`.

### Cách ② — `terraform workspace`

```bash
terraform workspace list          # * default
terraform workspace new dev
terraform workspace new prd
terraform workspace select dev
terraform workspace show          # dev
```

Với S3 backend, state của workspace khác `default` nằm ở `env:/<workspace>/<key>`.

```hcl
locals {
  settings = {
    dev = { instance_type = "t3.micro", count = 1 }
    prd = { instance_type = "m7i.large", count = 3 }
  }
  cfg = local.settings[terraform.workspace]
}

resource "aws_instance" "web" {
  count         = local.cfg.count
  instance_type = local.cfg.instance_type
  # ...
  tags = { Name = "web-${terraform.workspace}-${count.index}" }
}
```

Dùng tốt cho **môi trường tạm theo branch**: `terraform workspace new pr-123` → apply → test → `destroy` → `workspace delete pr-123`.

> 📝 **Thi:** Workspace của **CLI** (cùng code, khác state) khác với *workspace* của **HCP Terraform** (mỗi workspace là một đơn vị riêng có biến, quyền, lịch sử run — gần với "một thư mục `envs/<env>`").

### Cách ③ — Terragrunt (giới thiệu)

[Terragrunt](https://terragrunt.gruntwork.io/) là wrapper giúp DRY cấu hình backend/provider:

```hcl
# live/root.hcl
remote_state {
  backend = "s3"
  generate = { path = "backend.tf", if_exists = "overwrite" }
  config = {
    bucket       = "demo-tfstate-123456789012-ap-northeast-1"
    key          = "${path_relative_to_include()}/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

```hcl
# live/prd/ecs/terragrunt.hcl
include "root" { path = find_in_parent_folders("root.hcl") }

terraform {
  source = "../../../modules//app-stack"
}

inputs = {
  env           = "prd"
  desired_count = 2
}
```

```bash
cd live/prd/ecs && terragrunt plan
cd live && terragrunt run --all plan    # plan mọi stack, theo thứ tự dependency
```

### Quy trình đưa thay đổi lên production

```mermaid
flowchart LR
    PR[Pull Request<br/>sửa modules/] --> CI1[CI: fmt, validate,<br/>tflint, trivy,<br/>plan dev + plan prd]
    CI1 --> RV[Review plan<br/>trong comment PR]
    RV --> M[Merge main]
    M --> AD[Auto apply dev]
    AD --> T[Smoke test dev]
    T --> AS[Apply stg]
    AS --> AP{Approve<br/>GitHub Environment<br/>protection}
    AP -->|Approved| APRD[Apply prd]
```

Nguyên tắc:

1. **Cùng module, khác biến** — prd chạy đúng code đã chạy ở dev.
2. **Plan của mọi môi trường bị ảnh hưởng** phải hiện trong PR (chi tiết ở [Terraform trong CI](../08-cicd/03-terraform-ci.md)).
3. **prd apply cần phê duyệt** và dùng role IAM riêng (chỉ CI ở branch `main` assume được).
4. Khi module dùng chung nhiều repo: **ghim version** module (`?ref=v1.3.0`); dev dùng `v1.4.0` trước, ổn định rồi mới nâng prd.
5. Không ai `apply` prd từ laptop — chỉ CI.

## Kiểm tra kết quả

```bash
cd examples/terraform/03-ecs-fargate/envs/dev && terraform init -backend=false && terraform validate
cd ../prd && terraform init -backend=false && terraform validate

# So sánh khác biệt giữa 2 môi trường
diff ../dev/variables.tf ../prd/variables.tf
diff ../dev/backend.tf ../prd/backend.tf
```

`diff` của `main.tf` phải trống — khác biệt chỉ nằm ở biến và backend.

## Dọn dẹp tài nguyên

Nếu đã tạo `stg` để thử: `cd envs/stg && terraform destroy`, sau đó xoá thư mục `stg`.

## Ghi nhớ cho kỳ thi Terraform Associate

- `terraform workspace new|select|list|show|delete`; workspace mặc định tên `default`, không xoá được.
- `terraform.workspace` trả về tên workspace hiện tại.
- Mỗi workspace một state riêng, **cùng backend và cùng code**.
- Không xoá được workspace đang chọn; workspace còn tài nguyên cần `-force`.
- `-var-file` để chọn file biến theo môi trường; `-backend-config` cho partial backend.
- HCP Terraform workspace ≠ CLI workspace.

## Câu hỏi ôn tập

1. Team dùng 2 AWS account riêng cho dev và prd. Nên dùng CLI workspace hay thư mục `envs/`? Vì sao?
2. Với S3 backend `key = "app/terraform.tfstate"`, state của workspace `prd` nằm ở đâu?
3. Viết biểu thức chọn `instance_type` theo workspace từ map `local.types`.
4. Vì sao CIDR VPC các môi trường nên khác nhau?
5. Nêu 2 biện pháp tránh `apply` nhầm vào prd.

<details>
<summary>Đáp án</summary>

1. Thư mục `envs/`: mỗi môi trường có backend/provider/credential riêng. CLI workspace dùng chung backend và cấu hình provider nên khó tách account.
2. `env:/prd/app/terraform.tfstate` (prefix mặc định `env:` có thể đổi bằng `workspace_key_prefix`).
3. `local.types[terraform.workspace]` hoặc `lookup(local.types, terraform.workspace, "t3.micro")`.
4. Để có thể kết nối các VPC (peering, Transit Gateway, VPN) mà không trùng dải IP.
5. Chỉ CI được apply prd (role IAM prd chỉ tin OIDC từ branch `main`) + GitHub Environment yêu cầu phê duyệt; tách prd sang account riêng; thêm `prevent_destroy`/`deletion_protection` cho tài nguyên quan trọng.

</details>
