# State & remote backend (S3)

> **Mục tiêu:**
> - Hiểu state là gì, vì sao không được mất và không được commit
> - Dựng S3 backend có versioning + mã hoá + **S3 native locking** (`use_lockfile`)
> - Dùng thành thạo các lệnh `terraform state …`, `import`, `-refresh-only`
>
> **Liên quan chứng chỉ:** Terraform Associate (Objectives: state management, backends)
> **Chi phí lab:** < 0.01 USD/tháng (1 S3 bucket chứa vài KB)

## Khái niệm

### State là gì

`terraform.tfstate` là file JSON ánh xạ **tên trong code** ↔ **ID tài nguyên thật**:

```json
{
  "version": 4,
  "terraform_version": "1.10.5",
  "serial": 12,
  "lineage": "3f1c…",
  "resources": [
    {
      "mode": "managed",
      "type": "aws_instance",
      "name": "web",
      "instances": [
        { "attributes": { "id": "i-0abc123…", "instance_type": "t3.micro", "public_ip": "54.x.x.x" } }
      ]
    }
  ]
}
```

Terraform cần state để:

1. **Biết tài nguyên nào do mình quản lý** — xoá dòng `resource` trong code ⇒ Terraform biết phải xoá `i-0abc123`.
2. **Theo dõi metadata & phụ thuộc** — thứ tự xoá đúng ngay cả khi code đã bị xoá.
3. **Hiệu năng** — cache thuộc tính, không phải gọi API cho mọi thứ.

### Vì sao không dùng state local

| Vấn đề với state local | Remote backend giải quyết |
|---|---|
| Mất laptop = mất state ⇒ Terraform "quên" toàn bộ hạ tầng | Lưu trên S3, versioning khôi phục được |
| 2 người cùng `apply` ⇒ ghi đè state, hỏng hạ tầng | **Locking**: người thứ hai phải chờ |
| Commit lên Git ⇒ lộ secret (mật khẩu DB nằm plaintext trong state) | Bucket private, mã hoá, giới hạn IAM |
| CI/CD không đọc được | CI dùng chung backend |

> ⚠️ **Cảnh báo:** State chứa **giá trị nhạy cảm dạng plaintext**: mật khẩu `aws_db_instance.password`, `random_password.result`, private key `tls_private_key`… `sensitive = true` chỉ ẩn trên màn hình. Hãy coi bucket state như kho secret: chặn public, mã hoá, chỉ vài role được đọc.
> Cách giảm rủi ro: để AWS tự sinh secret (`manage_master_user_password = true` cho RDS), hoặc dùng **ephemeral resource / write-only argument** (Terraform ≥ 1.10/1.11, xem [chương Nâng cao](08-nang-cao.md)).

### Locking: DynamoDB đã lỗi thời

Trước đây S3 backend cần thêm **DynamoDB table** để lock. Từ **Terraform 1.10**, S3 backend hỗ trợ lock trực tiếp bằng file `<key>.tflock` (dùng tính năng *conditional write* của S3):

```hcl
backend "s3" {
  bucket       = "demo-tfstate-123456789012-ap-northeast-1"
  key          = "03-ecs-fargate/dev/terraform.tfstate"
  region       = "ap-northeast-1"
  encrypt      = true
  use_lockfile = true     # ✅ mới — không cần DynamoDB
  # dynamodb_table = "tf-lock"   # ❌ cũ — đã deprecated, sẽ bị bỏ ở bản tương lai
}
```

## Sơ đồ

```mermaid
sequenceDiagram
    participant A as Dev A
    participant B as Dev B
    participant S3 as S3 bucket
    A->>S3: tạo dev/terraform.tfstate.tflock (If-None-Match)
    S3-->>A: OK — A giữ lock
    B->>S3: tạo dev/terraform.tfstate.tflock
    S3-->>B: 412 PreconditionFailed
    Note over B: Error acquiring the state lock<br/>(B phải chờ)
    A->>S3: đọc state, apply, ghi state mới (version mới)
    A->>S3: xoá .tflock
    B->>S3: thử lại — OK
```

### Bài toán con gà – quả trứng

Bucket chứa state cũng là tài nguyên cần tạo. Cách phổ biến:

```mermaid
flowchart LR
    A["00-bootstrap-backend<br/>(state LOCAL)"] -->|tạo| B[(S3 bucket<br/>demo-tfstate-…)]
    B -->|lưu state cho| C[01-ec2-basic]
    B -->|lưu state cho| D[02-vpc-ec2]
    B -->|lưu state cho| E[03-ecs-fargate/dev]
    B -->|lưu state cho| F[03-ecs-fargate/prd]
```

Module bootstrap dùng state local (file nhỏ, không chứa secret, có thể lưu riêng). Phương án khác: tạo bucket bằng CLI/CloudFormation một lần, hoặc bootstrap local rồi `terraform init -migrate-state` chuyển chính nó lên S3.

## Thực hành

### Bước 1 — Tạo bucket chứa state

Code đầy đủ: [`examples/terraform/00-bootstrap-backend`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/00-bootstrap-backend).

Phần quan trọng:

```hcl
resource "aws_s3_bucket" "state" {
  bucket = "${var.bucket_prefix}-${data.aws_caller_identity.current.account_id}-${var.region}"
}

resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id
  versioning_configuration { status = "Enabled" }   # khôi phục state cũ khi hỏng
}

resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id
  rule {
    apply_server_side_encryption_by_default { sse_algorithm = "AES256" }
  }
}

resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
```

```bash
cd examples/terraform/00-bootstrap-backend
terraform init
terraform apply
terraform output bucket_name
# "demo-tfstate-123456789012-ap-northeast-1"
```

### Bước 2 — Khai báo backend ở module khác

```hcl
# backend.tf
terraform {
  backend "s3" {
    bucket       = "demo-tfstate-123456789012-ap-northeast-1"
    key          = "01-ec2-basic/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

> 📝 **Thi:** Khối `backend` **không được dùng biến** (`var.x`). Muốn tham số hoá, dùng *partial configuration*:
>
> ```bash
> terraform init -backend-config="bucket=demo-tfstate-123..." -backend-config=backend-dev.hcl
> ```

### Bước 3 — Chuyển state local hiện có lên S3

Nếu đã `apply` bằng state local rồi mới thêm `backend`:

```bash
terraform init -migrate-state
```

```text
Do you want to copy existing state to the new backend?
  Enter a value: yes
Successfully configured the backend "s3"!
```

Sau đó xoá `terraform.tfstate*` local.

### Bước 4 — Quyền IAM tối thiểu cho backend

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::demo-tfstate-123456789012-ap-northeast-1"
    },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::demo-tfstate-123456789012-ap-northeast-1/03-ecs-fargate/dev/*"
    }
  ]
}
```

`DeleteObject` cần cho việc xoá file `.tflock`. Giới hạn theo prefix để role của `dev` không đọc được state `prd`.

### Bước 5 — Các lệnh state

```bash
terraform state list                         # liệt kê tài nguyên trong state
terraform state show aws_instance.web        # xem chi tiết 1 tài nguyên
terraform state mv aws_instance.web aws_instance.app   # đổi tên (nên dùng block moved, xem chương Nâng cao)
terraform state rm aws_instance.web          # "quên" tài nguyên (KHÔNG xoá trên AWS)
terraform state pull > backup.tfstate        # tải state về
terraform state push backup.tfstate          # ghi đè state (cẩn thận!)
terraform force-unlock <LOCK_ID>             # gỡ lock bị kẹt (khi apply bị kill giữa chừng)

terraform plan -refresh-only                 # xem drift: hạ tầng thật khác state ở đâu
terraform apply -refresh-only                # cập nhật state theo hạ tầng thật, không đổi hạ tầng
terraform apply -replace=aws_instance.web    # ép tạo lại 1 tài nguyên (thay cho taint cũ)
```

### Khôi phục state bị hỏng

```bash
aws s3api list-object-versions \
  --bucket demo-tfstate-123456789012-ap-northeast-1 \
  --prefix 01-ec2-basic/terraform.tfstate \
  --query 'Versions[].{v:VersionId,t:LastModified}' --output table

aws s3api get-object \
  --bucket demo-tfstate-123456789012-ap-northeast-1 \
  --key 01-ec2-basic/terraform.tfstate \
  --version-id <VERSION_ID> restored.tfstate

terraform state push restored.tfstate
```

## Kiểm tra kết quả

```bash
aws s3 ls s3://demo-tfstate-123456789012-ap-northeast-1 --recursive
# 2026-12-28 10:00:00   4321 01-ec2-basic/terraform.tfstate
```

Thử lock: mở 2 terminal, cùng chạy `terraform apply` trong cùng thư mục. Terminal thứ hai báo:

```text
Error: Error acquiring the state lock
Lock Info:
  ID:        8c1f…
  Path:      demo-tfstate-…/01-ec2-basic/terraform.tfstate
  Operation: OperationTypeApply
  Who:       user@macbook
```

## Dọn dẹp tài nguyên

Giữ bucket nếu tiếp tục học các chương sau. Khi học xong và **đã destroy hết các stack khác**:

```bash
cd examples/terraform/00-bootstrap-backend
terraform apply -var force_destroy=true
terraform destroy -var force_destroy=true
```

## Ghi nhớ cho kỳ thi Terraform Associate

- State ánh xạ code ↔ tài nguyên thật; mặc định lưu local `terraform.tfstate`.
- Backend quyết định **nơi lưu state** và **có lock hay không**. S3 (`use_lockfile`), HCP Terraform, `azurerm`, `gcs`… đều hỗ trợ lock.
- Khối `backend` không nhận biến; dùng `-backend-config` (partial configuration).
- Đổi backend ⇒ `terraform init -migrate-state` (hoặc `-reconfigure` để bỏ qua state cũ).
- `terraform state rm` chỉ xoá khỏi state, không xoá tài nguyên. `terraform taint` đã thay bằng `apply -replace`. `terraform refresh` đã thay bằng `apply -refresh-only`.
- `terraform force-unlock` khi lock bị kẹt.
- Dữ liệu sensitive **vẫn plaintext** trong state.
- Đọc output của stack khác: data source `terraform_remote_state`.

## Câu hỏi ôn tập

1. Vì sao không commit `terraform.tfstate` lên Git?
2. Terraform ≥ 1.10 lock state trên S3 bằng cách nào? Còn cần DynamoDB không?
3. Bạn muốn Terraform ngừng quản lý một EC2 nhưng **không** xoá nó. Lệnh nào?
4. Đồng nghiệp sửa SG bằng Console. Làm sao xem khác biệt mà không thay đổi hạ tầng?
5. Có thể viết `bucket = var.state_bucket` trong khối `backend "s3"` không?

<details>
<summary>Đáp án</summary>

1. State có thể chứa secret dạng plaintext và Git không có locking — hai người sửa cùng lúc sẽ hỏng state.
2. Bằng file `<key>.tflock` tạo qua conditional write của S3 (`use_lockfile = true`). Không cần DynamoDB; tham số `dynamodb_table` đã deprecated.
3. `terraform state rm aws_instance.web` (hoặc block `removed { lifecycle { destroy = false } }`).
4. `terraform plan -refresh-only`.
5. Không. Dùng `terraform init -backend-config="bucket=..."`.

</details>
