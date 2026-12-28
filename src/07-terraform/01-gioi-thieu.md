# Terraform là gì, cài đặt

> **Mục tiêu:**
> - Hiểu Infrastructure as Code (IaC) giải quyết vấn đề gì
> - So sánh Terraform với CloudFormation, CDK, Pulumi, OpenTofu để chọn đúng công cụ
> - Cài Terraform, cấu hình credential AWS và chạy vòng đời `init → plan → apply → destroy`
>
> **Liên quan chứng chỉ:** HashiCorp Terraform Associate (004), DOP-C02 (IaC), SAA-C03 (CloudFormation ở mức khái niệm)
> **Chi phí lab:** 0 USD (chỉ tạo 1 S3 bucket rỗng)

## Khái niệm

### Vấn đề của "click Console"

Khi tạo hạ tầng bằng Console bạn gặp các vấn đề:

| Vấn đề | Hậu quả |
|---|---|
| Không có lịch sử | Không ai biết ai đã mở port 22 cho `0.0.0.0/0`, khi nào, vì sao |
| Không lặp lại được | Dựng môi trường `stg` giống `prd` mất cả ngày và vẫn lệch |
| Không review được | Thay đổi hạ tầng không đi qua Pull Request |
| Khó dọn dẹp | Quên xoá NAT Gateway → hoá đơn cuối tháng |

**Infrastructure as Code (IaC)**: mô tả hạ tầng bằng file text, lưu trong Git, review qua PR và để công cụ tự tạo/sửa/xoá tài nguyên cho khớp với mô tả.

### Declarative vs Imperative

- **Imperative** (mệnh lệnh): *"tạo 1 EC2, rồi gắn SG, rồi …"* — script `aws cli`, bash.
- **Declarative** (khai báo): *"tôi muốn trạng thái cuối cùng có 2 EC2 với SG này"* — công cụ tự tính phải làm gì. Terraform, CloudFormation là declarative.

Lợi ích của declarative: chạy lại nhiều lần cho cùng một kết quả (**idempotent**). Nếu bạn sửa `instance_count = 2` thành `3`, Terraform chỉ tạo thêm 1 máy.

### Terraform hoạt động thế nào

```mermaid
flowchart LR
    subgraph Local["Máy bạn / CI"]
        HCL[File .tf<br/>trạng thái mong muốn]
        CORE[Terraform Core]
        STATE[(State<br/>trạng thái đã biết)]
    end
    PROV[Provider AWS<br/>plugin]
    API[AWS API]
    HCL --> CORE
    STATE <--> CORE
    CORE <--> PROV <--> API
```

1. **Terraform Core** đọc file `.tf` (desired state) và file **state** (những gì Terraform đã tạo).
2. **Provider** (plugin `hashicorp/aws`) gọi AWS API để đọc trạng thái thật (refresh).
3. Core so sánh 3 thứ trên và lập **plan**: tạo `+`, sửa `~`, xoá `-`, thay thế `-/+`.
4. `apply` thực thi plan theo thứ tự phụ thuộc (dependency graph), song song khi có thể.

### So sánh công cụ IaC

| Tiêu chí | Terraform | OpenTofu | CloudFormation | AWS CDK | Pulumi |
|---|---|---|---|---|---|
| Ngôn ngữ | HCL | HCL (tương thích Terraform) | YAML/JSON | TypeScript, Python, Java, Go, C# | TypeScript, Python, Go, C#, Java, YAML |
| Đa cloud | ✅ (AWS, GCP, Azure, Cloudflare, GitHub, Datadog…) | ✅ | ❌ chỉ AWS | ❌ chỉ AWS (sinh ra CloudFormation) | ✅ |
| State | File state (S3, HCP Terraform…) | Giống Terraform, có mã hoá state built-in | AWS tự quản lý | AWS tự quản lý (qua CloudFormation) | Pulumi Cloud hoặc S3 |
| License | **BSL 1.1** (từ 08/2023, không còn open source theo OSI) | **MPL 2.0** (fork mã nguồn mở, Linux Foundation) | Dịch vụ AWS | Apache 2.0 | Apache 2.0 |
| Rollback khi lỗi | Không tự rollback, dừng ở trạng thái dở dang | Giống Terraform | ✅ tự rollback stack | ✅ (qua CloudFormation) | Không tự rollback |
| Hỗ trợ tài nguyên mới | Rất nhanh (provider cập nhật hằng tuần) | Dùng chung provider | Đôi khi chậm hơn | Theo CloudFormation | Nhanh (bridge từ Terraform provider) |
| Phổ biến khi tuyển dụng | ⭐⭐⭐⭐⭐ | ⭐⭐ | ⭐⭐⭐⭐ | ⭐⭐⭐ | ⭐⭐ |

> 💡 **Mẹo:** License BSL chỉ cấm *bán sản phẩm cạnh tranh với HashiCorp*. Công ty dùng Terraform để quản lý hạ tầng của chính mình vẫn dùng miễn phí bình thường. Sách này dùng Terraform; mọi ví dụ chạy được với OpenTofu (`tofu` thay cho `terraform`).

> 📝 **Thi:** Đề AWS (SAA, DOP) hỏi về **CloudFormation** (StackSets, Change Sets, DeletionPolicy, cfn-init, drift detection), không hỏi Terraform. Khái niệm tương đương: Change Set ≈ `terraform plan`, Stack ≈ một root module + state.

## Sơ đồ: vòng đời làm việc

```mermaid
flowchart TD
    W[Viết / sửa .tf] --> F[terraform fmt<br/>terraform validate]
    F --> I[terraform init<br/>tải provider, module, cấu hình backend]
    I --> P[terraform plan<br/>xem trước thay đổi]
    P -->|OK| A[terraform apply<br/>tạo / sửa tài nguyên]
    P -->|Sai| W
    A --> S[(State được cập nhật)]
    S --> W
    A -.->|Hết dùng| D[terraform destroy<br/>xoá toàn bộ]
```

| Lệnh | Khi nào chạy | Có gọi AWS? |
|---|---|---|
| `terraform init` | Lần đầu, khi thêm provider/module, khi đổi backend | Chỉ tải plugin + kết nối backend |
| `terraform fmt` | Trước mỗi commit | Không |
| `terraform validate` | Kiểm tra cú pháp, kiểu dữ liệu | Không |
| `terraform plan` | Trước mỗi apply, trong PR | Có (đọc) |
| `terraform apply` | Áp dụng thay đổi | Có (ghi) |
| `terraform destroy` | Xoá toàn bộ tài nguyên của root module | Có (xoá) |

## Thực hành

### Bước 1 — Cài Terraform

**macOS (Homebrew):**

```bash
brew tap hashicorp/tap
brew install hashicorp/tap/terraform
terraform version
# Terraform v1.1x.x on darwin_arm64
```

**Ubuntu / WSL2:**

```bash
wget -O - https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list
sudo apt update && sudo apt install terraform
```

**Quản lý nhiều phiên bản** (mỗi dự án một version) — dùng `tfenv` hoặc `tfswitch`:

```bash
# tfenv
brew install tfenv
tfenv install 1.10.5
tfenv use 1.10.5
echo "1.10.5" > .terraform-version     # tfenv tự chọn version theo thư mục

# hoặc tfswitch: đọc required_version trong versions.tf và tự cài
brew install warrensbox/tap/tfswitch
tfswitch
```

**Không muốn cài?** Chạy bằng Docker:

```bash
docker run --rm -it -v "$PWD":/w -w /w \
  -v ~/.aws:/root/.aws:ro -e AWS_PROFILE \
  hashicorp/terraform:1.10 plan
```

**VS Code:** cài extension *HashiCorp Terraform* (syntax highlight, autocomplete, format on save).

### Bước 2 — Credential AWS

Terraform dùng chung cơ chế credential với AWS CLI (xem chương [AWS CLI & SDK](../02-nen-tang/03-aws-cli.md)). Khuyến nghị dùng IAM Identity Center (SSO):

```bash
aws configure sso --profile demo
aws sso login --profile demo
export AWS_PROFILE=demo
aws sts get-caller-identity     # phải in ra account của bạn
```

> ⚠️ **Cảnh báo:** Không viết `access_key`/`secret_key` vào file `.tf`. File `.tf` được commit lên Git.

### Bước 3 — Dự án Terraform đầu tiên

```bash
mkdir -p ~/tf-hello && cd ~/tf-hello
```

Tạo `main.tf`:

```hcl
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = "ap-northeast-1"
}

data "aws_caller_identity" "me" {}

resource "aws_s3_bucket" "hello" {
  bucket = "demo-hello-${data.aws_caller_identity.me.account_id}"
}

output "bucket_name" {
  value = aws_s3_bucket.hello.bucket
}
```

Chạy:

```bash
terraform init
```

```text
Initializing provider plugins...
- Finding hashicorp/aws versions matching "~> 6.0"...
- Installing hashicorp/aws v6.x.x...
Terraform has created a lock file .terraform.lock.hcl ...
Terraform has been successfully initialized!
```

```bash
terraform plan
```

```text
Terraform will perform the following actions:

  # aws_s3_bucket.hello will be created
  + resource "aws_s3_bucket" "hello" {
      + arn    = (known after apply)
      + bucket = "demo-hello-123456789012"
      ...
    }

Plan: 1 to add, 0 to change, 0 to destroy.
```

```bash
terraform apply      # gõ "yes" để xác nhận
```

Sau khi chạy, thư mục có:

```text
.
├── .terraform/              # provider đã tải (KHÔNG commit)
├── .terraform.lock.hcl      # khoá version provider (NÊN commit)
├── main.tf
└── terraform.tfstate        # state local (KHÔNG commit — chương sau chuyển lên S3)
```

## Kiểm tra kết quả

```bash
terraform output bucket_name
aws s3 ls | grep demo-hello
terraform state list
# data.aws_caller_identity.me
# aws_s3_bucket.hello
```

Thử sửa và quan sát plan: thêm `tags = { Env = "lab" }` vào bucket rồi `terraform plan` — bạn sẽ thấy `~ update in-place`. Đổi tên `bucket` — bạn sẽ thấy `-/+ must be replaced` (tên bucket không đổi được, phải xoá tạo lại).

## Dọn dẹp tài nguyên

```bash
terraform destroy    # gõ "yes"
```

## Ghi nhớ cho kỳ thi Terraform Associate

- Terraform là **declarative**, dùng **HCL**; provider là plugin giao tiếp với API.
- Thứ tự cơ bản: `init` → `plan` → `apply` → `destroy`. `init` an toàn khi chạy lại nhiều lần.
- `.terraform.lock.hcl` khoá **phiên bản provider** (commit vào Git); `terraform init -upgrade` để nâng.
- `terraform fmt` format code; `terraform validate` kiểm tra cú pháp, **không** gọi API.
- `terraform apply` không tham số = tự chạy plan rồi hỏi xác nhận; `-auto-approve` bỏ bước hỏi.
- `terraform destroy` ≈ `terraform apply -destroy`.
- HCP Terraform (tên mới của Terraform Cloud) cung cấp remote state, remote run, policy (Sentinel/OPA), private registry.

## Câu hỏi ôn tập

1. Lệnh nào tải provider plugin về máy?
2. File nào nên commit vào Git: `.terraform/`, `.terraform.lock.hcl`, `terraform.tfstate`?
3. Khác biệt chính giữa Terraform và CloudFormation về rollback khi apply lỗi giữa chừng?
4. Một đồng nghiệp hỏi: "Công ty mình dùng Terraform có vi phạm license BSL không?" Bạn trả lời thế nào?
5. Plan hiển thị `-/+` nghĩa là gì?

<details>
<summary>Đáp án</summary>

1. `terraform init`.
2. Chỉ `.terraform.lock.hcl`. `.terraform/` là cache plugin; `terraform.tfstate` có thể chứa dữ liệu nhạy cảm và phải lưu ở remote backend.
3. CloudFormation tự rollback stack về trạng thái trước; Terraform dừng lại, những tài nguyên đã tạo vẫn nằm trong state — bạn sửa code và apply lại.
4. Không vi phạm. BSL chỉ hạn chế việc cung cấp sản phẩm thương mại cạnh tranh với HashiCorp; dùng để quản lý hạ tầng nội bộ là được phép. Nếu cần license OSI thì dùng OpenTofu.
5. Tài nguyên phải **xoá rồi tạo lại** (replace) vì thuộc tính thay đổi không sửa tại chỗ được (ví dụ tên S3 bucket, AMI của EC2).

</details>
