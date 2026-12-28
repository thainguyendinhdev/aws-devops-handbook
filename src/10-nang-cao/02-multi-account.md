# Multi-account: Organizations, Identity Center

> **Mục tiêu:**
> - Hiểu vì sao production nên tách thành **nhiều AWS account**
> - Dựng **AWS Organizations** với OU, viết **SCP** chặn các hành vi nguy hiểm
> - Đăng nhập một chỗ vào mọi account bằng **IAM Identity Center** (SSO), CLI dùng `aws sso login`
> - Biết **Control Tower** / landing zone là gì và cấu trúc account đề xuất cho công ty nhỏ
>
> **Liên quan chứng chỉ:** SAA, SOA, SAP (cốt lõi), DOP, SCS
> **Chi phí lab:** Organizations, Identity Center, SCP miễn phí; Control Tower miễn phí nhưng bật Config/CloudTrail ở mọi account (vài USD/tháng/account) (cập nhật: 12/2026)

## Khái niệm

### Vì sao nhiều account?

Account là **ranh giới cô lập mạnh nhất** trên AWS: quyền, quota, chi phí, sự cố đều tách rời.

| Một account cho tất cả | Nhiều account |
|---|---|
| Dev có quyền sửa nhầm tài nguyên prd | Dev **không thể** chạm vào prd (khác account) |
| Quota (số vCPU, Lambda concurrency…) dùng chung | Quota riêng mỗi account |
| Hoá đơn lẫn lộn, phải tag rất kỹ | Mỗi account một dòng chi phí |
| Bị chiếm quyền → mất tất cả | Thiệt hại khoanh vùng trong 1 account |
| IAM policy phức tạp (điều kiện theo tag/tên) | Policy đơn giản hơn trong mỗi account |

### Thành phần

| Thành phần | Vai trò |
|---|---|
| **AWS Organizations** | Gom nhiều account; **consolidated billing** (1 hoá đơn, gộp mức giảm giá theo khối lượng, chia sẻ Savings Plans/RI) |
| **Management account** | Account tạo Organization, trả tiền. **Không chạy workload ở đây**, hạn chế người truy cập |
| **OU (Organizational Unit)** | Thư mục nhóm account (Security, Workloads/Prod, Workloads/NonProd, Sandbox…) |
| **SCP (Service Control Policy)** | "Hàng rào" quyền tối đa cho account/OU. **Không cấp quyền**, chỉ giới hạn — kể cả root của account con |
| **RCP (Resource Control Policy)** | Hàng rào áp lên **tài nguyên** (S3, KMS, SQS, Secrets Manager, STS…) — ví dụ chặn principal ngoài Organization truy cập |
| **Declarative policies** | Ép cấu hình dịch vụ trên toàn tổ chức (ví dụ chặn AMI public, bắt IMDSv2) |
| **IAM Identity Center** | SSO: user/group (tự quản hoặc từ Google Workspace, Entra ID, Okta) → **permission set** → gán vào account |
| **Control Tower** | Dựng **landing zone** chuẩn tự động: Organizations + OU + account Log Archive/Audit + controls (SCP, Config rules) + Account Factory |
| **Delegated administrator** | Cho account khác (ví dụ Security) quản trị GuardDuty/Security Hub/Config cho cả tổ chức thay vì dùng management account |

### Cách SCP tính quyền

Quyền hiệu lực = **giao** của SCP (mọi cấp từ root → OU → account) ∩ RCP ∩ IAM policy (∩ permissions boundary ∩ session policy), và **Deny tường minh** ở bất kỳ đâu đều thắng.

```mermaid
flowchart LR
    SCP[SCP cho phép?] -->|Không| D[❌ Deny]
    SCP -->|Có| RCP[RCP trên tài nguyên cho phép?]
    RCP -->|Không| D
    RCP -->|Có| IAM[IAM policy / resource policy cho phép?]
    IAM -->|Không| D
    IAM -->|Có| PB[Permissions boundary cho phép?]
    PB -->|Không| D
    PB -->|Có| A[✅ Allow]
```

> 📝 **Thi:** SCP **không ảnh hưởng management account** và **không ảnh hưởng service-linked role**. SCP `FullAWSAccess` gắn mặc định — gỡ nó mà không thêm Allow khác thì account bị chặn hết.

## Sơ đồ

Landing zone đề xuất cho công ty nhỏ / vừa:

```mermaid
flowchart TB
    ROOT[Root] --> MGMT[🏦 Management account<br/>billing, Organizations]
    ROOT --> SEC[OU: Security]
    ROOT --> INFRA[OU: Infrastructure]
    ROOT --> WL[OU: Workloads]
    ROOT --> SB[OU: Sandbox]
    ROOT --> SUS[OU: Suspended]

    SEC --> LOG[📜 log-archive<br/>CloudTrail org trail, Config,<br/>S3 Object Lock]
    SEC --> AUD[🔍 security-tooling<br/>GuardDuty, Security Hub,<br/>delegated admin]
    INFRA --> NET[🌐 network<br/>Transit Gateway, Route 53,<br/>egress / VPN]
    INFRA --> SHR[🧰 shared-services<br/>ECR, CI, backup vault]
    WL --> NP[OU: NonProd]
    WL --> PR[OU: Prod]
    NP --> DEV[demo-dev]
    NP --> STG[demo-stg]
    PR --> PRD[demo-prd]
    SB --> S1[sandbox-ca-nhan<br/>budget 20 USD]
```

**Bắt đầu nhỏ:** công ty 5–20 người có thể chỉ cần `management` + `log-archive` + `security` + `dev` + `prd` (+ `sandbox`). Thêm `network`, `shared-services` khi có nhiều VPC/hệ thống.

Đăng nhập qua Identity Center:

```mermaid
sequenceDiagram
    participant U as Developer
    participant IC as IAM Identity Center<br/>(access portal)
    participant IDP as Google Workspace / Entra ID (tuỳ chọn)
    participant ACC as Account demo-dev
    U->>IC: Mở https://d-xxxx.awsapps.com/start
    IC->>IDP: SAML (user đồng bộ bằng SCIM)
    IDP-->>IC: Xác thực + MFA
    IC-->>U: Danh sách account + permission set được gán
    U->>ACC: Chọn demo-dev / DeveloperAccess → credential tạm (1–12h)
```

## Thực hành

### 1. Tạo Organization và account

> ⚠️ **Cảnh báo:** Account dùng để tạo Organization trở thành **management account**. Nên dùng một account mới, sạch — không phải account đang chạy workload.

**Console:** **AWS Organizations → Create an organization** (*All features*). Sau đó **Add an AWS account → Create an AWS account**: tên `demo-dev`, email `you+demo-dev@example.com` (mỗi account cần email riêng; Gmail hỗ trợ dấu `+`). Organizations tự tạo role `OrganizationAccountAccessRole` trong account con để management account assume vào.

**CLI:**

```bash
aws organizations create-organization --feature-set ALL
ROOT_ID=$(aws organizations list-roots --query 'Roots[0].Id' --output text)

aws organizations create-organizational-unit --parent-id "$ROOT_ID" --name Workloads
aws organizations create-account --email "you+demo-dev@example.com" --account-name demo-dev
aws organizations list-create-account-status --states IN_PROGRESS SUCCEEDED
```

**Terraform** (chạy trong management account):

```hcl
resource "aws_organizations_organization" "this" {
  feature_set = "ALL"
  aws_service_access_principals = [
    "sso.amazonaws.com",
    "cloudtrail.amazonaws.com",
    "config.amazonaws.com",
    "guardduty.amazonaws.com",
    "securityhub.amazonaws.com",
    "backup.amazonaws.com",
  ]
  enabled_policy_types = ["SERVICE_CONTROL_POLICY", "RESOURCE_CONTROL_POLICY", "TAG_POLICY", "BACKUP_POLICY"]
}

resource "aws_organizations_organizational_unit" "workloads" {
  name      = "Workloads"
  parent_id = aws_organizations_organization.this.roots[0].id
}

resource "aws_organizations_organizational_unit" "prod" {
  name      = "Prod"
  parent_id = aws_organizations_organizational_unit.workloads.id
}

resource "aws_organizations_account" "prd" {
  name              = "demo-prd"
  email             = "you+demo-prd@example.com"
  parent_id         = aws_organizations_organizational_unit.prod.id
  close_on_deletion = false
  lifecycle {
    ignore_changes = [role_name]
  }
}
```

### 2. SCP mẫu

**Chặn rời Organization, tắt dịch vụ bảo mật, dùng root:**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "DenyLeaveOrg",
      "Effect": "Deny",
      "Action": "organizations:LeaveOrganization",
      "Resource": "*"
    },
    {
      "Sid": "ProtectSecurityServices",
      "Effect": "Deny",
      "Action": [
        "cloudtrail:StopLogging",
        "cloudtrail:DeleteTrail",
        "guardduty:DeleteDetector",
        "guardduty:DisassociateFromMasterAccount",
        "config:StopConfigurationRecorder",
        "config:DeleteConfigurationRecorder"
      ],
      "Resource": "*"
    },
    {
      "Sid": "DenyRootUser",
      "Effect": "Deny",
      "Action": "*",
      "Resource": "*",
      "Condition": {
        "StringLike": { "aws:PrincipalArn": "arn:aws:iam::*:root" }
      }
    }
  ]
}
```

**Chỉ cho dùng region được phép** (trừ dịch vụ global):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "DenyOutsideAllowedRegions",
      "Effect": "Deny",
      "NotAction": [
        "iam:*", "organizations:*", "sts:*", "support:*", "budgets:*",
        "cloudfront:*", "route53:*", "route53domains:*", "wafv2:*",
        "shield:*", "acm:*", "health:*", "trustedadvisor:*", "ce:*", "cur:*",
        "sso:*", "identitystore:*", "account:*", "pricing:*"
      ],
      "Resource": "*",
      "Condition": {
        "StringNotEquals": {
          "aws:RequestedRegion": ["ap-northeast-1", "ap-southeast-1", "us-east-1"]
        },
        "ArnNotLike": {
          "aws:PrincipalArn": "arn:aws:iam::*:role/OrganizationAccountAccessRole"
        }
      }
    }
  ]
}
```

**Sandbox: chỉ cho loại instance nhỏ:**

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "OnlySmallInstances",
      "Effect": "Deny",
      "Action": "ec2:RunInstances",
      "Resource": "arn:aws:ec2:*:*:instance/*",
      "Condition": {
        "StringNotLike": {
          "ec2:InstanceType": ["t3.*", "t4g.*"]
        }
      }
    }
  ]
}
```

Gắn SCP bằng Terraform:

```hcl
resource "aws_organizations_policy" "baseline" {
  name    = "baseline-guardrails"
  type    = "SERVICE_CONTROL_POLICY"
  content = file("${path.module}/scp/baseline.json")
}

resource "aws_organizations_policy_attachment" "workloads" {
  policy_id = aws_organizations_policy.baseline.id
  target_id = aws_organizations_organizational_unit.workloads.id
}
```

> 💡 **Mẹo:** Thử SCP trên OU Sandbox trước. SCP sai có thể khoá cả đội khỏi production. Luôn chừa ngoại lệ cho role "break-glass".

### 3. IAM Identity Center

1. Console (management account) → **IAM Identity Center → Enable** (chọn *organization instance*).
2. **Settings → Identity source:** giữ *Identity Center directory* (tự tạo user) hoặc nối **external IdP** (Google Workspace / Entra ID qua SAML + SCIM tự đồng bộ user).
3. **Users → Add user**; **Groups:** `Developers`, `Admins`, `ReadOnly`.
4. **Permission sets → Create:** `AdministratorAccess` (session 1h), `DeveloperAccess` (PowerUserAccess hoặc custom), `ReadOnlyAccess`.
5. **AWS accounts →** chọn `demo-dev` → **Assign users or groups** → `Developers` + `DeveloperAccess`. Với `demo-prd`: `Developers` chỉ có `ReadOnlyAccess`, `Admins` có `AdministratorAccess`.
6. Bật **MFA** bắt buộc: **Settings → Authentication → MFA**.

**CLI với SSO** — không còn access key trên máy:

```bash
aws configure sso
# SSO session name: demo
# SSO start URL: https://d-xxxxxxxxxx.awsapps.com/start
# SSO region: ap-northeast-1
# → trình duyệt mở ra để đăng nhập → chọn account demo-dev, role DeveloperAccess
# CLI profile name: demo-dev

aws sso login --sso-session demo
aws sts get-caller-identity --profile demo-dev
export AWS_PROFILE=demo-dev   # Terraform và SDK cũng dùng được profile này
```

`~/.aws/config` sinh ra:

```ini
[sso-session demo]
sso_start_url = https://d-xxxxxxxxxx.awsapps.com/start
sso_region = ap-northeast-1
sso_registration_scopes = sso:account:access

[profile demo-dev]
sso_session = demo
sso_account_id = 111111111111
sso_role_name = DeveloperAccess
region = ap-northeast-1

[profile demo-prd-readonly]
sso_session = demo
sso_account_id = 222222222222
sso_role_name = ReadOnlyAccess
region = ap-northeast-1
```

**Terraform** cho permission set:

```hcl
data "aws_ssoadmin_instances" "this" {}

resource "aws_ssoadmin_permission_set" "developer" {
  name             = "DeveloperAccess"
  instance_arn     = tolist(data.aws_ssoadmin_instances.this.arns)[0]
  session_duration = "PT8H"
}

resource "aws_ssoadmin_managed_policy_attachment" "developer" {
  instance_arn       = aws_ssoadmin_permission_set.developer.instance_arn
  permission_set_arn = aws_ssoadmin_permission_set.developer.arn
  managed_policy_arn = "arn:aws:iam::aws:policy/PowerUserAccess"
}
```

### 4. Control Tower (khi nào dùng)

**Control Tower** dựng sẵn mọi thứ ở trên: OU Security với account **Log Archive** và **Audit**, org CloudTrail, Config, Identity Center, **controls** (*preventive* = SCP/RCP, *detective* = Config rules, *proactive* = CloudFormation hooks), **Account Factory** (tạo account theo chuẩn; *Account Factory for Terraform — AFT* để tạo bằng GitOps).

| Tự dựng (Organizations + Terraform) | Control Tower |
|---|---|
| Linh hoạt, hiểu từng mảnh | Nhanh, chuẩn AWS, có dashboard compliance |
| Phải tự duy trì | Có ràng buộc (region, cấu trúc OU), cập nhật landing zone theo version |
| Hợp: 3–5 account, team nắm IaC | Hợp: nhiều account, cần governance, audit |

### 5. Làm việc cross-account

- **Assume role:** CI ở account `shared-services` assume role `deployer` ở `demo-prd` (trust policy cho phép account kia), hoặc mỗi account có role OIDC riêng ([chương 8.1](../08-cicd/01-github-actions-oidc.md)).
- **ECR dùng chung:** repository policy cho phép account dev/prd pull image từ `shared-services`, hoặc bật **ECR replication** cross-account.
- **Mạng:** **Transit Gateway** nối VPC của nhiều account; **AWS RAM** chia sẻ subnet (VPC sharing), Transit Gateway, Route 53 Resolver rules.
- **Log tập trung:** org trail → bucket ở `log-archive`; CloudWatch cross-account observability → account `monitoring`.

## Kiểm tra kết quả

```bash
aws organizations list-accounts --query 'Accounts[].{name:Name,id:Id,status:Status}' --output table
aws organizations list-policies-for-target --target-id <ou-id> --filter SERVICE_CONTROL_POLICY

# Thử SCP region: tạo bucket ở region bị cấm → "explicit deny in a service control policy"
aws s3api create-bucket --bucket demo-scp-test-$RANDOM --region eu-west-1 \
  --create-bucket-configuration LocationConstraint=eu-west-1 --profile demo-dev
```

## Dọn dẹp tài nguyên

- Đóng account con: **Organizations → chọn account → Close** (account chuyển *SUSPENDED* 90 ngày rồi đóng hẳn; có giới hạn số account đóng mỗi 30 ngày).
- Gỡ SCP thử nghiệm; xoá permission set, user nếu chỉ học.
- Không xoá được Organization khi còn account con.

## Ghi nhớ cho kỳ thi

- **Consolidated billing**: gộp hoá đơn, chia sẻ giảm giá khối lượng + Savings Plans/RI giữa các account (có thể tắt chia sẻ cho từng account).
- SCP = guardrail, **không cấp quyền**; áp cho cả root của account con; không áp cho management account.
- Bắt buộc tag: **Tag policies** (chuẩn hoá giá trị) + SCP `Deny` khi thiếu `aws:RequestTag/...`.
- Chặn truy cập dữ liệu từ ngoài tổ chức: điều kiện `aws:PrincipalOrgID` / `aws:ResourceOrgID`, hoặc **RCP**.
- SSO cho nhiều account → **IAM Identity Center** (tên cũ *AWS SSO*); nối AD on-premise qua **AWS Directory Service (AD Connector)** hoặc IdP SAML.
- Landing zone chuẩn, guardrail, account factory → **Control Tower**.
- Chia sẻ tài nguyên giữa account (subnet, TGW, Resolver rules, License Manager) → **AWS RAM**.
- Áp WAF/SG policy đồng loạt → **Firewall Manager**; backup đồng loạt → **Backup policies** trong Organizations.

## Câu hỏi ôn tập

**1.** Công ty muốn đảm bảo không account nào (kể cả admin của account đó) tắt được CloudTrail. Giải pháp?

<details><summary>Đáp án</summary>

Gắn **SCP** Deny `cloudtrail:StopLogging`, `cloudtrail:DeleteTrail`, `cloudtrail:UpdateTrail` vào OU chứa các account; dùng **organization trail** từ management account (account con không sửa được).
</details>

**2.** 50 nhân viên cần đăng nhập vào 12 account với quyền khác nhau, dùng tài khoản Google Workspace sẵn có. Dịch vụ?

<details><summary>Đáp án</summary>

**IAM Identity Center** với Google Workspace làm external identity provider (SAML + SCIM), tạo permission set và gán group cho từng account.
</details>

**3.** Developer có `AdministratorAccess` trong account sandbox nhưng không tạo được EC2 ở `eu-west-1`. Nguyên nhân khả dĩ?

<details><summary>Đáp án</summary>

SCP ở OU/root chặn region ngoài danh sách cho phép (`aws:RequestedRegion`). SCP giới hạn quyền tối đa bất kể IAM policy.
</details>

**4.** Cần nhanh chóng dựng môi trường nhiều account theo best practice với log tập trung, guardrail và quy trình tạo account chuẩn. Chọn gì?

<details><summary>Đáp án</summary>

**AWS Control Tower** (landing zone + controls + Account Factory / AFT).
</details>

**5.** Account A cần dùng chung subnet của VPC ở account network để giảm số VPC và NAT. Dùng gì?

<details><summary>Đáp án</summary>

**VPC sharing** qua **AWS RAM**: chia sẻ subnet cho account A trong cùng Organization; account A tạo tài nguyên trong subnet đó, account network quản lý mạng.
</details>
