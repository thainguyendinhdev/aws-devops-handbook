# IAM — Identity and Access Management

> **Mục tiêu:**
> - Phân biệt user, group, role, policy và khi nào dùng cái nào
> - Đọc và viết IAM policy JSON, hiểu logic đánh giá quyền (explicit deny > allow > implicit deny)
> - Dùng role cho EC2/ECS/Lambda thay vì access key; assume role giữa các account
> - Biết permission boundary, SCP, Access Analyzer
>
> **Liên quan chứng chỉ:** CLF, SAA, DVA, SOA, DOP, SCS (rất nặng)
> **Chi phí lab:** 0 USD (IAM miễn phí)

## Khái niệm

IAM là dịch vụ **global** (không thuộc region) trả lời câu hỏi: **Ai (principal)** được làm **gì (action)** trên **tài nguyên nào (resource)** trong **điều kiện nào (condition)**.

| Thành phần | Là gì | Ví dụ |
|---|---|---|
| **IAM user** | Danh tính dài hạn cho một người/ứng dụng. Có mật khẩu Console và/hoặc access key | `thai-admin`, `legacy-ci` |
| **IAM group** | Tập hợp user để gán policy chung. Không lồng group, không phải principal | `Admins`, `Developers` |
| **IAM role** | Danh tính **không có credential dài hạn**. Ai được phép *assume* sẽ nhận credential tạm (STS) | `demo-ec2-role`, `GitHubActionsDeploy` |
| **Policy** | Tài liệu JSON mô tả quyền | `AmazonS3ReadOnlyAccess` |
| **STS** | Security Token Service — cấp credential tạm (AccessKeyId + SecretAccessKey + SessionToken) | `sts:AssumeRole` |

### Các loại policy

| Loại | Gắn vào | Tác dụng |
|---|---|---|
| **Identity-based** (AWS managed / customer managed / inline) | User, group, role | Cấp quyền cho danh tính đó |
| **Resource-based** | Tài nguyên: S3 bucket, SQS, KMS key, Lambda, ECR… | Cấp quyền cho principal (kể cả account khác) truy cập tài nguyên. Có trường `Principal` |
| **Trust policy** | Role (là một resource-based policy) | Ai được assume role |
| **Permission boundary** | User, role | **Giới hạn tối đa** quyền identity-based có thể cấp |
| **SCP** (Service Control Policy) | OU / account trong AWS Organizations | Giới hạn tối đa cho mọi principal trong account (kể cả root của member account) |
| **RCP** (Resource Control Policy) | OU / account | Giới hạn tối đa quyền trên tài nguyên (S3, STS, KMS, SQS, Secrets Manager…) |
| **Session policy** | Truyền vào khi `AssumeRole` | Thu hẹp quyền của phiên |

> 💡 **Mẹo:** Boundary, SCP, RCP, session policy **không bao giờ cấp quyền** — chúng chỉ đặt "trần". Quyền thực tế = giao của tất cả.

### Giải phẫu một policy

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadOwnPrefix",
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject"],
      "Resource": "arn:aws:s3:::demo-assets-123456789012/uploads/${aws:username}/*",
      "Condition": {
        "Bool": { "aws:SecureTransport": "true" },
        "IpAddress": { "aws:SourceIp": "203.0.113.0/24" }
      }
    },
    {
      "Sid": "ListOnlyOwnPrefix",
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::demo-assets-123456789012",
      "Condition": { "StringLike": { "s3:prefix": "uploads/${aws:username}/*" } }
    }
  ]
}
```

| Trường | Bắt buộc | Ghi chú |
|---|---|---|
| `Version` | Nên có | Luôn là `"2012-10-17"` (để dùng được biến như `${aws:username}`) |
| `Statement` | Có | Mảng các statement |
| `Sid` | Không | Tên gợi nhớ |
| `Effect` | Có | `Allow` hoặc `Deny` |
| `Action` / `NotAction` | Có | `service:Operation`, hỗ trợ wildcard `s3:Get*` |
| `Resource` / `NotResource` | Có (identity-based) | ARN; `"*"` = tất cả |
| `Principal` | Chỉ trong resource-based / trust policy | `{"AWS": "arn:aws:iam::111122223333:root"}`, `{"Service": "ec2.amazonaws.com"}` |
| `Condition` | Không | Operator + key + value |

Định dạng ARN: `arn:partition:service:region:account-id:resource`. Ví dụ:

```text
arn:aws:iam::123456789012:role/demo-ec2-role        # IAM là global → region trống
arn:aws:s3:::demo-bucket/path/file.txt              # S3 bucket → region & account trống
arn:aws:ecs:ap-northeast-1:123456789012:service/demo-cluster/demo-web
```

Condition key hay dùng:

| Key | Dùng để |
|---|---|
| `aws:SourceIp` | Giới hạn IP (chỉ đúng khi gọi qua Internet, không qua VPC endpoint) |
| `aws:SourceVpce` / `aws:SourceVpc` | Chỉ cho truy cập qua VPC endpoint / VPC cụ thể |
| `aws:MultiFactorAuthPresent` | Bắt buộc MFA |
| `aws:RequestedRegion` | Chặn region không dùng |
| `aws:PrincipalTag/…`, `aws:ResourceTag/…` | ABAC (phân quyền theo tag) |
| `aws:PrincipalOrgID` | Chỉ principal thuộc Organization của bạn |
| `aws:SecureTransport` | Bắt buộc HTTPS |

## Sơ đồ

### Logic đánh giá quyền (trong một account)

```mermaid
flowchart TD
    R([Request]) --> D1{Có explicit Deny<br/>ở bất kỳ policy nào?}
    D1 -->|Có| DENY[❌ DENY]
    D1 -->|Không| S{SCP / RCP<br/>cho phép?}
    S -->|Không| DENY
    S -->|Có| RB{Resource-based policy<br/>cho phép principal?}
    RB -->|Có| ALLOW[✅ ALLOW]
    RB -->|Không| IB{Identity-based policy<br/>cho phép?}
    IB -->|Không| DENY2[❌ DENY<br/>implicit deny]
    IB -->|Có| PB{Permission boundary<br/>cho phép?}
    PB -->|Không| DENY2
    PB -->|Có| SP{Session policy<br/>cho phép? nếu có}
    SP -->|Không| DENY2
    SP -->|Có| ALLOW
```

> 📝 **Thi:** Ba quy tắc vàng: (1) mặc định là **implicit deny**; (2) một `Allow` ghi đè implicit deny; (3) một **explicit `Deny` thắng tất cả**.
> Truy cập **cross-account**: cần **cả** identity-based policy ở account gọi **và** resource-based policy (hoặc trust policy của role) ở account đích cho phép.

### Role cho EC2 hoạt động thế nào

```mermaid
sequenceDiagram
    participant App as App trên EC2
    participant IMDS as Instance Metadata<br/>169.254.169.254
    participant STS as AWS STS
    participant S3 as Amazon S3
    Note over IMDS,STS: Instance profile gắn role demo-ec2-role
    App->>IMDS: PUT /latest/api/token (IMDSv2)
    IMDS-->>App: token
    App->>IMDS: GET /latest/meta-data/iam/security-credentials/demo-ec2-role
    IMDS-->>App: AccessKeyId, SecretAccessKey, Token (hết hạn ~6h, tự xoay)
    App->>S3: GetObject (ký SigV4 bằng credential tạm)
    S3-->>App: 200 OK
```

SDK/CLI tự làm tất cả việc trên — code không cần chứa key.

## Thực hành

### Lab 1 — Group + user chỉ đọc (Console)

1. **IAM → User groups → Create group** → `demo-readonly` → gắn `ReadOnlyAccess` → Create.
2. **Users → Create user** → `demo-intern` → cho phép Console → thêm vào group `demo-readonly`.
3. Đăng nhập bằng `demo-intern` (cửa sổ ẩn danh) → thử tạo S3 bucket → thấy lỗi `AccessDenied`.

### Lab 2 — Role cho EC2 đọc S3 (CLI)

```bash
# 1. Trust policy: cho phép dịch vụ EC2 assume role
cat > ec2-trust.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ec2.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
EOF

aws iam create-role \
  --role-name demo-ec2-role \
  --assume-role-policy-document file://ec2-trust.json

# 2. Gắn quyền: đọc S3 + cho phép quản lý qua SSM Session Manager
aws iam attach-role-policy --role-name demo-ec2-role \
  --policy-arn arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess
aws iam attach-role-policy --role-name demo-ec2-role \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore

# 3. EC2 không gắn role trực tiếp mà qua "instance profile"
aws iam create-instance-profile --instance-profile-name demo-ec2-profile
aws iam add-role-to-instance-profile \
  --instance-profile-name demo-ec2-profile --role-name demo-ec2-role

# 4. Gắn vào instance đang chạy
aws ec2 associate-iam-instance-profile \
  --instance-id i-0123456789abcdef0 \
  --iam-instance-profile Name=demo-ec2-profile
```

> 💡 **Mẹo:** Khi tạo role trong Console với *Trusted entity = EC2*, Console tự tạo instance profile cùng tên. CLI/Terraform thì phải tạo riêng.

Terraform tương đương:

```hcl
data "aws_iam_policy_document" "ec2_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "demo-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_trust.json
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  name = "demo-ec2-profile"
  role = aws_iam_role.ec2.name
}
```

### Lab 3 — Customer managed policy theo least privilege

Ứng dụng chỉ cần đọc/ghi một prefix trong một bucket:

```bash
cat > app-s3-policy.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"],
      "Resource": "arn:aws:s3:::demo-assets-123456789012/app/*"
    },
    {
      "Effect": "Allow",
      "Action": "s3:ListBucket",
      "Resource": "arn:aws:s3:::demo-assets-123456789012",
      "Condition": { "StringLike": { "s3:prefix": ["app/*"] } }
    }
  ]
}
EOF

aws iam create-policy --policy-name demo-app-s3 \
  --policy-document file://app-s3-policy.json

aws iam attach-role-policy --role-name demo-ec2-role \
  --policy-arn arn:aws:iam::$(aws sts get-caller-identity --query Account --output text):policy/demo-app-s3
```

> 📝 **Thi:** `s3:ListBucket` áp dụng lên **bucket ARN** (`arn:aws:s3:::bucket`), còn `s3:GetObject` lên **object ARN** (`arn:aws:s3:::bucket/*`). Lỗi trộn hai ARN này rất hay gặp.

Kiểm tra policy trước khi gắn bằng **Policy Simulator** (<https://policysim.aws.amazon.com>) hoặc CLI:

```bash
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::123456789012:role/demo-ec2-role \
  --action-names s3:GetObject s3:DeleteBucket \
  --resource-arns arn:aws:s3:::demo-assets-123456789012/app/a.txt \
  --query 'EvaluationResults[].[EvalActionName,EvalDecision]' --output table
```

### Lab 4 — Assume role (cross-account hoặc nâng quyền tạm)

Account A (`111111111111`) muốn cho user ở account B (`222222222222`) vào đọc:

**Ở account A** — tạo role với trust policy:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::222222222222:root" },
    "Action": "sts:AssumeRole",
    "Condition": { "Bool": { "aws:MultiFactorAuthPresent": "true" } }
  }]
}
```

(`:root` ở đây nghĩa là "account B", việc ai trong B được assume do B quyết định bằng identity policy.)

**Ở account B** — gắn cho user:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "sts:AssumeRole",
    "Resource": "arn:aws:iam::111111111111:role/demo-readonly-cross"
  }]
}
```

**Assume bằng CLI:**

```bash
aws sts assume-role \
  --role-arn arn:aws:iam::111111111111:role/demo-readonly-cross \
  --role-session-name thai-test \
  --serial-number arn:aws:iam::222222222222:mfa/thai-mfa \
  --token-code 123456

# Hoặc khai báo profile để CLI tự assume:
cat >> ~/.aws/config <<'EOF'
[profile account-a-readonly]
role_arn = arn:aws:iam::111111111111:role/demo-readonly-cross
source_profile = default
mfa_serial = arn:aws:iam::222222222222:mfa/thai-mfa
region = ap-northeast-1
EOF

aws s3 ls --profile account-a-readonly
```

> ⚠️ **Cảnh báo:** Khi cho **bên thứ ba** (SaaS, vendor) assume role vào account của bạn, luôn yêu cầu `sts:ExternalId` trong trust policy để tránh lỗi *confused deputy*.

### Permission boundary — cho dev tự tạo role mà không leo quyền

Bài toán: developer được phép tạo role cho Lambda của họ, nhưng không được tạo role có quyền Admin.

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "AllowCreateRoleOnlyWithBoundary",
      "Effect": "Allow",
      "Action": ["iam:CreateRole", "iam:PutRolePolicy", "iam:AttachRolePolicy"],
      "Resource": "arn:aws:iam::123456789012:role/app-*",
      "Condition": {
        "StringEquals": {
          "iam:PermissionsBoundary": "arn:aws:iam::123456789012:policy/DevBoundary"
        }
      }
    }
  ]
}
```

Mọi role dev tạo ra **bắt buộc** gắn boundary `DevBoundary` (ví dụ chỉ cho S3, DynamoDB, CloudWatch Logs) → dù gắn `AdministratorAccess` vào role đó, quyền thực tế vẫn bị giới hạn trong boundary.

### SCP — rào chắn ở cấp Organization (giới thiệu)

Ví dụ: chặn mọi region ngoài Tokyo và Osaka (trừ dịch vụ global):

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "DenyOtherRegions",
    "Effect": "Deny",
    "NotAction": [
      "iam:*", "organizations:*", "sts:*", "route53:*", "cloudfront:*",
      "support:*", "budgets:*", "ce:*", "waf:*", "wafv2:*", "acm:*"
    ],
    "Resource": "*",
    "Condition": {
      "StringNotEquals": { "aws:RequestedRegion": ["ap-northeast-1", "ap-northeast-3"] }
    }
  }]
}
```

Chi tiết ở [chương Multi-account](../10-nang-cao/02-multi-account.md).

### IAM Access Analyzer

| Tính năng | Làm gì |
|---|---|
| **External access** | Tìm tài nguyên (S3, KMS, role, SQS, Lambda…) đang chia sẻ ra ngoài account/Organization |
| **Unused access** (trả phí) | Tìm role, access key, permission không dùng |
| **Policy validation** | Kiểm tra cú pháp và best practice khi viết policy (Console tự chạy) |
| **Policy generation** | Sinh policy least-privilege dựa trên CloudTrail log của role |
| **Custom policy checks** | `check-no-new-access`, `check-access-not-granted` — dùng trong CI |

```bash
aws accessanalyzer create-analyzer --analyzer-name demo-account-analyzer --type ACCOUNT
aws accessanalyzer list-findings-v2 \
  --analyzer-arn arn:aws:access-analyzer:ap-northeast-1:123456789012:analyzer/demo-account-analyzer

# Chặn policy cấp quyền nguy hiểm ngay trong CI:
aws accessanalyzer check-access-not-granted \
  --policy-document file://app-s3-policy.json \
  --access '[{"actions":["s3:DeleteBucket","iam:PassRole"]}]' \
  --policy-type IDENTITY_POLICY
```

### Công cụ kiểm tra khác

- **Credential report** (IAM → Credential report): CSV toàn bộ user, tuổi mật khẩu, access key, MFA.
- **Last accessed** (tab *Last Accessed* của user/role): dịch vụ nào đã dùng → cắt bớt quyền thừa.
- `aws iam generate-credential-report && aws iam get-credential-report --query Content --output text | base64 -d`.

## Kiểm tra kết quả

```bash
aws iam get-role --role-name demo-ec2-role --query 'Role.AssumeRolePolicyDocument'
aws iam list-attached-role-policies --role-name demo-ec2-role
aws iam get-instance-profile --instance-profile-name demo-ec2-profile \
  --query 'InstanceProfile.Roles[].RoleName'
```

Trên EC2 đã gắn profile:

```bash
aws sts get-caller-identity   # Arn: ...assumed-role/demo-ec2-role/i-0123...
aws s3 ls                      # OK
aws s3 mb s3://should-fail-xyz # AccessDenied
```

## Dọn dẹp tài nguyên

```bash
aws iam remove-role-from-instance-profile --instance-profile-name demo-ec2-profile --role-name demo-ec2-role
aws iam delete-instance-profile --instance-profile-name demo-ec2-profile
for p in $(aws iam list-attached-role-policies --role-name demo-ec2-role --query 'AttachedPolicies[].PolicyArn' --output text); do
  aws iam detach-role-policy --role-name demo-ec2-role --policy-arn "$p"
done
aws iam delete-role --role-name demo-ec2-role
aws iam delete-policy --policy-arn arn:aws:iam::$(aws sts get-caller-identity --query Account --output text):policy/demo-app-s3
# Xoá user demo-intern và group demo-readonly trong Console (IAM → Users / User groups → Delete)
```

## Ghi nhớ cho kỳ thi

- **Role > access key** ở mọi nơi có thể: EC2 (instance profile), ECS (task role), Lambda (execution role), GitHub Actions (OIDC).
- ECS có **2 role**: *task execution role* (agent kéo image ECR, ghi log, đọc secret) và *task role* (quyền của code trong container).
- Explicit Deny luôn thắng; SCP/boundary chỉ giới hạn, không cấp.
- Cross-account: identity policy bên gọi **và** trust/resource policy bên đích.
- `iam:PassRole`: quyền "trao" một role cho dịch vụ (ví dụ khi tạo EC2 kèm instance profile). Thiếu quyền này → lỗi khi launch EC2/ECS task với role.
- ABAC: phân quyền theo tag (`aws:PrincipalTag/team` == `aws:ResourceTag/team`) — mở rộng tốt khi số team tăng.
- Federation: SAML 2.0 / OIDC → `AssumeRoleWithSAML` / `AssumeRoleWithWebIdentity`. Ứng dụng mobile/web dùng **Cognito**.
- IAM là global, eventually consistent — thay đổi có thể mất vài giây mới có hiệu lực.

## Câu hỏi ôn tập

**1.** Ứng dụng chạy trên EC2 cần ghi vào DynamoDB. Cách an toàn nhất?

<details><summary>Đáp án</summary>

Tạo **IAM role** có quyền DynamoDB tối thiểu, gắn vào EC2 qua **instance profile**. Không lưu access key trong code/biến môi trường/AMI.
</details>

**2.** User có policy `Allow s3:*` trên `*`, nhưng group của user có policy `Deny s3:DeleteObject`. User xoá object được không?

<details><summary>Đáp án</summary>

**Không.** Explicit Deny thắng mọi Allow.
</details>

**3.** Account A có S3 bucket. User ở account B có identity policy `Allow s3:GetObject` lên bucket đó. Bucket policy không nhắc đến account B. User B đọc được không?

<details><summary>Đáp án</summary>

**Không.** Cross-account cần cả bucket policy (resource-based) ở A cho phép principal của B. (Hoặc B assume một role trong A.)
</details>

**4.** Admin muốn developer tự tạo IAM role cho Lambda nhưng role đó không bao giờ có quyền vượt quá S3 + DynamoDB. Dùng gì?

<details><summary>Đáp án</summary>

**Permission boundary**, kèm condition `iam:PermissionsBoundary` trong policy cho phép `iam:CreateRole`.
</details>

**5.** Cần tìm tất cả S3 bucket và KMS key đang cho phép truy cập từ ngoài Organization. Dịch vụ nào?

<details><summary>Đáp án</summary>

**IAM Access Analyzer** (external access analyzer với zone of trust = Organization).
</details>
