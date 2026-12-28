# KMS & mã hoá

> **Mục tiêu:**
> - Phân biệt **AWS owned / AWS managed / customer managed key**
> - Hiểu **envelope encryption** — vì sao KMS không mã hoá trực tiếp file lớn
> - Đọc và viết **key policy**; hiểu quan hệ key policy ↔ IAM policy
> - Bật mã hoá at rest / in transit cho S3, EBS, RDS, và những bẫy hay gặp
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA, SCS (rất nhiều)
> **Chi phí lab:** customer managed key 1 USD/key/tháng (tính theo giờ) + 0.03 USD/10,000 request; AWS managed key không tốn phí lưu trữ (cập nhật: 12/2026)

## Khái niệm

### KMS là gì

**AWS KMS (Key Management Service)** quản lý khoá mã hoá trong HSM (thiết bị phần cứng chuyên dụng, FIPS 140-3). Khoá gốc **không bao giờ rời KMS** — bạn chỉ gửi yêu cầu `Encrypt`, `Decrypt`, `GenerateDataKey` và KMS trả kết quả. Mọi lần dùng khoá đều ghi vào **CloudTrail**.

### Ba loại khoá

| Loại | Ví dụ alias | Ai quản lý | Xem được trong account? | Sửa key policy? | Rotation | Phí lưu trữ |
|---|---|---|---|---|---|---|
| **AWS owned key** | (không có) | AWS, dùng chung nhiều account | ❌ | ❌ | AWS lo | Miễn phí |
| **AWS managed key** | `aws/s3`, `aws/ebs`, `aws/rds` | AWS tạo trong account của bạn | ✅ | ❌ | Tự động mỗi năm | Miễn phí |
| **Customer managed key (CMK)** | `alias/demo-prd-data` | Bạn | ✅ | ✅ | Tuỳ chọn (90–2560 ngày, mặc định 1 năm) | 1 USD/tháng |

**Khi nào cần CMK?**

- Cần **chia sẻ cross-account** (ví dụ copy snapshot RDS mã hoá sang account backup) — AWS managed key không chia sẻ được.
- Cần kiểm soát ai được dùng key (key policy), tách quyền admin key / dùng key.
- Cần tắt (disable) / xoá key để "tiêu huỷ" dữ liệu (crypto-shredding).
- Yêu cầu tuân thủ: tự import key material (BYOK), hoặc **custom key store** (CloudHSM / external key store).

### Loại khoá theo thuật toán

- **Symmetric** (AES-256-GCM) — mặc định, dùng cho hầu hết dịch vụ AWS.
- **Asymmetric** (RSA, ECC) — ký số / xác minh, mã hoá ngoài AWS bằng public key.
- **HMAC** — tạo/kiểm tra MAC.
- **Multi-Region keys** — cùng key material ở nhiều region, giải mã ở region khác không cần gọi chéo.

### Envelope encryption

KMS `Encrypt` chỉ nhận tối đa **4 KB**. Để mã hoá dữ liệu lớn, dùng **data key**:

1. Gọi `GenerateDataKey` → KMS trả **data key dạng rõ** + **data key đã mã hoá bằng KMS key**.
2. Dùng data key dạng rõ mã hoá dữ liệu **tại chỗ** (AES), rồi xoá nó khỏi bộ nhớ.
3. Lưu dữ liệu mã hoá **kèm** data key đã mã hoá.
4. Khi giải mã: gửi data key đã mã hoá cho KMS `Decrypt` → nhận data key rõ → giải mã dữ liệu.

Lợi ích: dữ liệu không phải gửi qua mạng tới KMS; mỗi object một data key; rotate KMS key không cần mã hoá lại dữ liệu cũ.

## Sơ đồ

```mermaid
sequenceDiagram
    autonumber
    participant App
    participant KMS as KMS<br/>(KMS key không rời HSM)
    participant S as Storage (S3/EBS/file)

    rect rgb(235,245,255)
    Note over App,S: Mã hoá
    App->>KMS: GenerateDataKey(KeyId=alias/demo-prd-data)
    KMS-->>App: plaintext data key + encrypted data key
    App->>App: AES-256 mã hoá dữ liệu bằng plaintext key, xoá key khỏi RAM
    App->>S: Lưu ciphertext + encrypted data key
    end

    rect rgb(240,255,240)
    Note over App,S: Giải mã
    App->>S: Đọc ciphertext + encrypted data key
    App->>KMS: Decrypt(encrypted data key)
    KMS-->>App: plaintext data key (nếu IAM + key policy cho phép)
    App->>App: Giải mã dữ liệu
    end
```

```mermaid
flowchart TD
    REQ[Request kms:Decrypt<br/>từ role X] --> KP{Key policy cho phép<br/>account hoặc role X?}
    KP -->|Không| DENY[❌ Deny]
    KP -->|Cho phép trực tiếp role X| ALLOW[✅ Allow]
    KP -->|Cho phép account root<br/>= uỷ quyền cho IAM| IAM{IAM policy của role X<br/>cho phép kms:Decrypt?}
    IAM -->|Có| ALLOW
    IAM -->|Không| DENY
```

> 📝 **Thi:** Khác với hầu hết dịch vụ, **key policy là bắt buộc và là nguồn quyền chính**. IAM policy chỉ có tác dụng nếu key policy có statement cho phép account (`arn:aws:iam::<account>:root`) — "enable IAM policies".

## Thực hành

### 1. Tạo customer managed key

**Console:** **KMS → Customer managed keys → Create key** → *Symmetric*, *Encrypt and decrypt* → alias `demo-prd-data` → chọn **Key administrators** (người quản lý key, không được dùng key) → chọn **Key users** (role được Encrypt/Decrypt) → **Finish**. Sau đó tab **Key rotation** → bật *Automatically rotate*.

**Terraform:**

```hcl
data "aws_caller_identity" "current" {}

resource "aws_kms_key" "data" {
  description             = "demo prd data (S3, RDS, Secrets)"
  enable_key_rotation     = true
  rotation_period_in_days = 365
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "EnableIAMPolicies"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowEcsTaskRoleUse"
        Effect    = "Allow"
        Principal = { AWS = aws_iam_role.task.arn }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource  = "*"
      },
      {
        Sid       = "AllowUseOnlyViaS3"
        Effect    = "Allow"
        Principal = { AWS = aws_iam_role.app.arn }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey"]
        Resource  = "*"
        Condition = {
          StringEquals = { "kms:ViaService" = "s3.ap-northeast-1.amazonaws.com" }
        }
      }
    ]
  })
}

resource "aws_kms_alias" "data" {
  name          = "alias/demo-prd-data"
  target_key_id = aws_kms_key.data.key_id
}
```

Điều kiện hay dùng trong key policy:

| Condition key | Ý nghĩa |
|---|---|
| `kms:ViaService` | Chỉ được dùng key **thông qua** dịch vụ (S3, RDS, Secrets Manager…), không gọi KMS trực tiếp |
| `kms:CallerAccount` | Giới hạn account gọi |
| `kms:EncryptionContext:<key>` | Bắt buộc encryption context (ví dụ `aws:s3:arn`) |
| `aws:PrincipalOrgID` | Chỉ principal trong AWS Organization của bạn |

### 2. Thử envelope encryption bằng CLI

```bash
# Mã hoá chuỗi nhỏ trực tiếp (< 4 KB)
aws kms encrypt --key-id alias/demo-prd-data --plaintext fileb://<(echo -n "hello") \
  --query CiphertextBlob --output text > secret.b64
base64 -d secret.b64 > secret.bin
aws kms decrypt --ciphertext-blob fileb://secret.bin --query Plaintext --output text | base64 -d

# Data key cho envelope encryption
aws kms generate-data-key --key-id alias/demo-prd-data --key-spec AES_256
# → Plaintext (dùng xong xoá) + CiphertextBlob (lưu kèm dữ liệu)
```

Trong code thật, dùng **AWS Encryption SDK** — nó làm envelope encryption, cache data key, và định dạng message chuẩn.

### 3. Mã hoá theo dịch vụ

**S3**

- Từ 01/2023 mọi object mới **mặc định mã hoá SSE-S3** (AES-256, key do S3 quản lý).
- Các lựa chọn: **SSE-S3**, **SSE-KMS** (dùng KMS key, có audit CloudTrail), **DSSE-KMS** (2 lớp), **SSE-C** (khách hàng tự gửi key mỗi request), và mã hoá phía client.
- Bật **S3 Bucket Key** khi dùng SSE-KMS → giảm request tới KMS tới ~99% (giảm phí, tránh throttling).

```hcl
resource "aws_s3_bucket_server_side_encryption_configuration" "data" {
  bucket = aws_s3_bucket.data.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.data.arn
    }
    bucket_key_enabled = true
  }
}

# Bắt buộc HTTPS (encryption in transit)
data "aws_iam_policy_document" "tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    resources = [aws_s3_bucket.data.arn, "${aws_s3_bucket.data.arn}/*"]
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}
```

**EBS**

```bash
# Bật mã hoá mặc định cho mọi volume mới trong region
aws ec2 enable-ebs-encryption-by-default
aws ec2 modify-ebs-default-kms-key-id --kms-key-id alias/demo-prd-data   # tuỳ chọn
```

Volume chưa mã hoá **không thể** bật mã hoá tại chỗ: snapshot → copy snapshot có mã hoá → tạo volume mới từ snapshot → thay volume.

**RDS / Aurora**

- Bật `storage_encrypted = true` (+ `kms_key_id`) **lúc tạo**. DB không mã hoá → snapshot → copy snapshot có mã hoá → restore thành DB mới.
- Read replica cùng trạng thái mã hoá với primary; replica cross-region dùng key ở region đích.
- In transit: bắt buộc SSL (PostgreSQL `rds.force_ssl = 1`; MySQL `require_secure_transport = ON`).

**Encryption in transit — tổng hợp**

| Chặng | Cách |
|---|---|
| User → CloudFront / ALB | HTTPS với chứng chỉ **ACM** (miễn phí) |
| ALB → ECS task | HTTP trong VPC (thường chấp nhận) hoặc HTTPS nếu yêu cầu end-to-end |
| App → RDS | TLS, kiểm tra CA bundle của RDS |
| App → S3/DynamoDB/SQS | SDK mặc định dùng HTTPS; ép bằng policy `aws:SecureTransport` |
| Giữa các VPC / on-prem | Site-to-Site VPN (IPsec), Direct Connect + MACsec |

## Kiểm tra kết quả

```bash
aws kms describe-key --key-id alias/demo-prd-data \
  --query 'KeyMetadata.{state:KeyState,manager:KeyManager,spec:KeySpec}'
aws kms get-key-rotation-status --key-id alias/demo-prd-data
aws ec2 get-ebs-encryption-by-default
aws s3api get-bucket-encryption --bucket <bucket>

# Ai dùng key gần đây
aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=<key-arn> --max-results 10
```

Thử với một role **không** có trong key policy: `aws kms decrypt` → `AccessDeniedException`.

## Dọn dẹp tài nguyên

```bash
# Key không xoá ngay: lên lịch xoá sau 7–30 ngày (huỷ được trong thời gian này)
aws kms schedule-key-deletion --key-id <key-id> --pending-window-in-days 7
aws kms delete-alias --alias-name alias/demo-prd-data
```

> ⚠️ **Cảnh báo:** Xoá key = **mọi dữ liệu mã hoá bằng nó không bao giờ giải mã được nữa**. Nếu chưa chắc, chỉ **Disable** key, theo dõi CloudTrail xem có ai còn dùng không. Có thể tạo CloudWatch alarm cho sự kiện dùng key đang chờ xoá.

## Ghi nhớ cho kỳ thi

- Copy snapshot/AMI mã hoá **sang account khác** → phải dùng **CMK** và share key (key policy cho account đích). AWS managed key không share được.
- Copy snapshot **sang region khác** → chỉ định key ở region đích (KMS key là tài nguyên theo region, trừ multi-Region key).
- KMS throttling (`ThrottlingException`) với S3 SSE-KMS nhiều request → bật **S3 Bucket Key** hoặc xin tăng quota.
- **CloudHSM**: HSM single-tenant, bạn toàn quyền quản lý key (FIPS 140-3 Level 3), AWS không truy cập được key — dùng khi yêu cầu tuân thủ khắt khe hoặc cần SSL offload/Oracle TDE.
- **Grants**: cấp quyền dùng key tạm thời, lập trình được (dịch vụ AWS như EBS dùng grant khi gắn volume).
- Encryption context = dữ liệu phụ (không bí mật) gắn vào phép mã hoá, phải khớp khi giải mã, ghi vào CloudTrail.
- Không thể đổi trạng thái mã hoá của EBS/RDS tại chỗ → đi đường snapshot → copy (encrypt) → restore.

## Câu hỏi ôn tập

**1.** Cần chia sẻ snapshot RDS mã hoá bằng `aws/rds` cho account khác. Vì sao không được và làm sao?

<details><summary>Đáp án</summary>

AWS managed key không thể chia sẻ cross-account. Copy snapshot, mã hoá lại bằng **customer managed key**, thêm account đích vào key policy, rồi share snapshot.
</details>

**2.** Ứng dụng upload hàng nghìn object/giây vào S3 với SSE-KMS bị lỗi throttling. Cách khắc phục chi phí thấp?

<details><summary>Đáp án</summary>

Bật **S3 Bucket Key** — S3 dùng một data key cấp bucket trong thời gian ngắn, giảm số lần gọi KMS rất nhiều.
</details>

**3.** EC2 có volume EBS chưa mã hoá chứa dữ liệu. Làm sao mã hoá?

<details><summary>Đáp án</summary>

Tạo snapshot → copy snapshot với tuỳ chọn encrypt (chọn KMS key) → tạo volume từ snapshot đã mã hoá → dừng instance, tháo volume cũ, gắn volume mới. Bật *EBS encryption by default* để tránh lặp lại.
</details>

**4.** IAM policy của role đã cho `kms:Decrypt` trên key, nhưng vẫn `AccessDenied`. Kiểm tra gì đầu tiên?

<details><summary>Đáp án</summary>

**Key policy**: phải có statement cho phép account root (bật IAM policies) hoặc cho phép trực tiếp role. Không có thì IAM policy vô hiệu. Kiểm tra thêm điều kiện như `kms:ViaService`, encryption context, và SCP.
</details>

**5.** Yêu cầu: khoá mã hoá trong HSM single-tenant, AWS không có quyền truy cập key. Dịch vụ?

<details><summary>Đáp án</summary>

**AWS CloudHSM** (có thể dùng làm custom key store cho KMS để dịch vụ AWS tích hợp được).
</details>
