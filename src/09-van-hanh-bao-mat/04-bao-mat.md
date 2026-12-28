# WAF, Shield, GuardDuty, CloudTrail

> **Mục tiêu:**
> - Biết mỗi dịch vụ bảo mật của AWS làm gì và **không** làm gì
> - Bật **CloudTrail, GuardDuty, Security Hub, Config, Inspector** cho tài khoản mới
> - Gắn **AWS WAF** với managed rules + rate limit cho ALB / CloudFront
> - Có checklist bảo mật nền tảng (baseline) cho một tài khoản AWS mới
>
> **Liên quan chứng chỉ:** CLF, SAA, SOA, SCS (cốt lõi)
> **Chi phí lab:** GuardDuty / Security Hub / Inspector có **30 ngày dùng thử**; WAF ~5 USD/web ACL + 1 USD/rule/tháng + 0.60 USD/triệu request; CloudTrail trail đầu tiên (management events) miễn phí (cập nhật: 12/2026)

## Khái niệm

### Bản đồ dịch vụ bảo mật

| Dịch vụ | Câu hỏi nó trả lời | Loại |
|---|---|---|
| **CloudTrail** | *Ai* đã gọi *API nào*, lúc nào, từ đâu? | Audit log |
| **AWS Config** | Cấu hình tài nguyên **đã thay đổi** thế nào? Có **tuân thủ** rule không? | Ghi cấu hình + compliance |
| **GuardDuty** | Có dấu hiệu **bị tấn công / bị chiếm quyền** không? (đào coin, gọi IP độc hại, credential bị dùng từ nơi lạ) | Phát hiện mối đe doạ (ML trên log) |
| **Inspector** | EC2, image ECR, Lambda có **lỗ hổng phần mềm (CVE)** không? | Quét lỗ hổng |
| **Macie** | S3 có chứa **dữ liệu nhạy cảm** (PII, thẻ tín dụng) không? | Phân loại dữ liệu |
| **Security Hub CSPM** | Tài khoản có đạt **chuẩn** (CIS, AWS FSBP, PCI DSS) không? Gom finding một chỗ | Posture management |
| **Security Hub** (bản mới, GA 12/2025) | Tương quan finding từ GuardDuty, Inspector, CSPM, Macie → đánh giá **rủi ro** và ưu tiên xử lý | Tương quan + phân tích rủi ro |
| **Detective** | Điều tra nguyên nhân gốc của một finding | Điều tra |
| **IAM Access Analyzer** | Tài nguyên nào **chia sẻ ra ngoài** account? Quyền nào **không dùng**? | Phân tích quyền |
| **AWS WAF** | Chặn request độc hại tầng 7 (SQLi, XSS, bot, rate limit) | Tường lửa web |
| **Shield Standard / Advanced** | Chống **DDoS** tầng 3/4 (Advanced: thêm tầng 7, đội DRT, bảo hiểm chi phí) | Anti-DDoS |
| **Firewall Manager** | Áp WAF/SG/Shield policy cho **nhiều account** trong Organization | Quản lý tập trung |
| **Network Firewall** | Tường lửa mức VPC (stateful, IDS/IPS) | Tường lửa mạng |

(Tên *Security Hub* / *Security Hub CSPM*: bản Security Hub cũ được đổi tên thành **Security Hub CSPM** khi bản mới GA ngày 02/12/2025; hai dịch vụ chạy song song được — cập nhật: 12/2026.)

### Shared Responsibility Model

```mermaid
flowchart TB
    subgraph KH["Khách hàng chịu trách nhiệm — bảo mật TRONG cloud"]
      A1[Dữ liệu, mã hoá]
      A2[IAM: user, role, quyền]
      A3[OS, patch, app trên EC2]
      A4[Security Group, NACL, cấu hình mạng]
      A5[Cấu hình dịch vụ: S3 public?, RDS public?]
    end
    subgraph AWS["AWS chịu trách nhiệm — bảo mật CỦA cloud"]
      B1[Data center, phần cứng]
      B2[Hypervisor, mạng toàn cầu]
      B3[Hạ tầng dịch vụ managed: RDS engine patch*, Lambda runtime, Fargate host]
    end
    KH --- AWS
```

\*Với dịch vụ managed, AWS lo nhiều hơn (patch OS của RDS, host Fargate), nhưng bạn vẫn chịu trách nhiệm cấu hình, dữ liệu, quyền truy cập.

## Sơ đồ

Luồng phát hiện và phản ứng:

```mermaid
flowchart LR
    CT[CloudTrail] --> GD[GuardDuty]
    VPC[VPC Flow Logs] --> GD
    DNS[DNS logs] --> GD
    EKS[EKS / ECS runtime] --> GD
    GD --> SH[Security Hub]
    INS[Inspector<br/>CVE: EC2, ECR, Lambda] --> SH
    MAC[Macie<br/>S3 PII] --> SH
    CFG[AWS Config rules] --> CSPM[Security Hub CSPM<br/>CIS / FSBP] --> SH
    SH --> EB[EventBridge rule<br/>severity HIGH/CRITICAL]
    EB --> SNS[SNS → Slack / email]
    EB --> L[Lambda / SSM Automation<br/>tự khắc phục: cô lập EC2, xoá key lộ]
```

Vị trí của WAF và Shield:

```mermaid
flowchart LR
    U[Internet] --> SHD[Shield Standard<br/>tự động, miễn phí<br/>L3/L4 DDoS]
    SHD --> CF[CloudFront<br/>+ WAF web ACL scope CLOUDFRONT]
    CF --> ALB[ALB<br/>+ WAF web ACL scope REGIONAL]
    ALB --> ECS[ECS tasks]
```

## Thực hành

### 1. CloudTrail — trail cho mọi region, lưu S3 lâu dài

**Event history** (90 ngày, management events) có sẵn không cần cấu hình. Để lưu lâu và phân tích, tạo **trail**:

```hcl
resource "aws_cloudtrail" "main" {
  name                          = "demo-org-trail"
  s3_bucket_name                = aws_s3_bucket.trail.id
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true # phát hiện log bị sửa/xoá
  kms_key_id                    = aws_kms_key.trail.arn
  cloud_watch_logs_group_arn    = "${aws_cloudwatch_log_group.trail.arn}:*"
  cloud_watch_logs_role_arn     = aws_iam_role.trail_to_cwl.arn
  # is_organization_trail = true  # nếu chạy ở management account của Organization
}
```

| Loại event | Ví dụ | Mặc định |
|---|---|---|
| Management events | `CreateUser`, `RunInstances`, `ConsoleLogin` | Bật |
| Data events | `s3:GetObject`, `lambda:Invoke` | Tắt (tốn phí, khối lượng lớn) |
| Insights events | Số lượng API bất thường | Tắt |

Alarm khi có người đăng nhập bằng **root**:

```bash
aws logs put-metric-filter --log-group-name /aws/cloudtrail/demo \
  --filter-name root-login \
  --filter-pattern '{ $.userIdentity.type = "Root" && $.userIdentity.invokedBy NOT EXISTS && $.eventType != "AwsServiceEvent" }' \
  --metric-transformations metricName=RootUsage,metricNamespace=Security,metricValue=1
```

### 2. GuardDuty

**Console:** **GuardDuty → Get started → Enable GuardDuty**. Một click — GuardDuty tự đọc CloudTrail, VPC Flow Logs, DNS logs (không cần bật các log này riêng). Bật thêm *protection plans* tuỳ nhu cầu: S3 Protection, Malware Protection (EC2/S3), RDS Protection, Runtime Monitoring (ECS/EKS/EC2), Lambda Protection.

```hcl
resource "aws_guardduty_detector" "main" {
  enable = true
}

resource "aws_guardduty_detector_feature" "runtime" {
  detector_id = aws_guardduty_detector.main.id
  name        = "RUNTIME_MONITORING"
  status      = "ENABLED"
  additional_configuration {
    name   = "ECS_FARGATE_AGENT_MANAGEMENT"
    status = "ENABLED"
  }
}
```

Tạo finding mẫu để thử luồng cảnh báo:

```bash
DET=$(aws guardduty list-detectors --query 'DetectorIds[0]' --output text)
aws guardduty create-sample-findings --detector-id "$DET"
```

Ví dụ finding hay gặp: `CryptoCurrency:EC2/BitcoinTool.B!DNS`, `UnauthorizedAccess:IAMUser/InstanceCredentialExfiltration.OutsideAWS`, `Recon:EC2/PortProbeUnprotectedPort`.

### 3. Security Hub CSPM + AWS Config

Security Hub CSPM dùng **AWS Config** để đánh giá control → bật Config trước (ghi mọi tài nguyên, hoặc chỉ loại cần thiết để tiết kiệm).

```bash
aws securityhub enable-security-hub --enable-default-standards
# Mặc định bật: AWS Foundational Security Best Practices (FSBP) + CIS AWS Foundations
```

Ví dụ control: `S3.1 S3 Block Public Access should be enabled`, `EC2.19 Security groups should not allow unrestricted access to ports with high risk`, `RDS.3 RDS DB instances should have encryption at-rest enabled`, `IAM.6 Hardware MFA should be enabled for the root user`.

AWS Config rule tự sửa (auto remediation) bằng SSM Automation:

```hcl
resource "aws_config_config_rule" "s3_public_read" {
  name = "s3-bucket-public-read-prohibited"
  source {
    owner             = "AWS"
    source_identifier = "S3_BUCKET_PUBLIC_READ_PROHIBITED"
  }
}

resource "aws_config_remediation_configuration" "s3_public_read" {
  config_rule_name = aws_config_config_rule.s3_public_read.name
  target_type      = "SSM_DOCUMENT"
  target_id        = "AWS-DisableS3BucketPublicReadWrite"
  automatic        = true
  maximum_automatic_attempts = 3
  retry_attempt_seconds      = 60
  parameter {
    name           = "S3BucketName"
    resource_value = "RESOURCE_ID"
  }
  parameter {
    name         = "AutomationAssumeRole"
    static_value = aws_iam_role.config_remediation.arn
  }
}
```

### 4. Inspector — quét CVE cho image ECR và EC2

```bash
aws inspector2 enable --resource-types EC2 ECR LAMBDA
aws inspector2 list-findings --filter-criteria '{"severity":[{"comparison":"EQUALS","value":"CRITICAL"}]}' \
  --query 'findings[].{title:title,resource:resources[0].id}' --output table
```

Inspector *enhanced scanning* quét image ECR liên tục (cả image cũ khi có CVE mới), thay cho *basic scanning* (`scan_on_push`).

### 5. AWS WAF cho ALB

**Console:** **WAF & Shield → Web ACLs → Create web ACL** → Resource type *Regional* (ALB) → region `ap-northeast-1` → **Add AWS resources**: chọn `demo-prd-alb` → **Add rules → Add managed rule groups** → chọn các rule bên dưới → **Default action: Allow** → Create.

**Terraform:**

```hcl
resource "aws_wafv2_web_acl" "alb" {
  name  = "demo-prd-alb"
  scope = "REGIONAL" # CloudFront: "CLOUDFRONT" và phải tạo ở us-east-1

  default_action {
    allow {}
  }

  # Bộ rule phổ biến: OWASP top 10 cơ bản
  rule {
    name     = "AWSManagedRulesCommonRuleSet"
    priority = 10
    override_action {
      none {} # count {} để chạy thử, chỉ đếm không chặn
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesCommonRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "common"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 20
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "bad-inputs"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "AWSManagedRulesAmazonIpReputationList"
    priority = 30
    override_action {
      none {}
    }
    statement {
      managed_rule_group_statement {
        vendor_name = "AWS"
        name        = "AWSManagedRulesAmazonIpReputationList"
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "ip-reputation"
      sampled_requests_enabled   = true
    }
  }

  # Giới hạn 1,000 request / 5 phút / IP cho trang login
  rule {
    name     = "rate-limit-login"
    priority = 40
    action {
      block {}
    }
    statement {
      rate_based_statement {
        limit              = 1000
        aggregate_key_type = "IP"
        scope_down_statement {
          byte_match_statement {
            search_string         = "/login"
            positional_constraint = "STARTS_WITH"
            field_to_match {
              uri_path {}
            }
            text_transformation {
              priority = 0
              type     = "LOWERCASE"
            }
          }
        }
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit-login"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "demo-prd-alb"
    sampled_requests_enabled   = true
  }
}

resource "aws_wafv2_web_acl_association" "alb" {
  resource_arn = aws_lb.this.arn
  web_acl_arn  = aws_wafv2_web_acl.alb.arn
}
```

Managed rule group hay dùng:

| Rule group | Chặn |
|---|---|
| `AWSManagedRulesCommonRuleSet` | Lỗ hổng phổ biến (OWASP), body quá lớn, user-agent rỗng |
| `AWSManagedRulesKnownBadInputsRuleSet` | Pattern khai thác đã biết (Log4j…) |
| `AWSManagedRulesSQLiRuleSet` | SQL injection |
| `AWSManagedRulesAmazonIpReputationList` | IP có danh tiếng xấu |
| `AWSManagedRulesAnonymousIpList` | VPN/Tor/proxy ẩn danh |
| `AWSManagedRulesBotControlRuleSet` | Bot (tính phí thêm) |
| `AWSManagedRulesATPRuleSet` | Chiếm đoạt tài khoản (credential stuffing) — tính phí thêm |

> 💡 **Mẹo:** Luôn bắt đầu bằng `count {}` 1–2 tuần, xem **Sampled requests** và log WAF để tránh chặn nhầm user thật, rồi mới chuyển sang chặn. Ghi log WAF ra CloudWatch Logs (tên log group bắt buộc bắt đầu bằng `aws-waf-logs-`).

### 6. Shield

- **Shield Standard:** tự động, miễn phí cho mọi khách hàng — chống SYN flood, UDP reflection… ở tầng 3/4 trên CloudFront, Route 53, Global Accelerator, ELB.
- **Shield Advanced:** ~3,000 USD/tháng/Organization + phí data (cam kết 1 năm): bảo vệ tầng 7 tự động (tạo rule WAF), **Shield Response Team** 24/7, **bảo hiểm chi phí** tăng đột biến do DDoS, health-based detection. Dùng khi doanh nghiệp lớn, hay bị tấn công.

### 7. Checklist bảo mật cho tài khoản mới

| # | Việc | Ghi chú |
|---|---|---|
| 1 | MFA cho **root**, xoá access key của root, không dùng root hằng ngày | [chương 2.1](../02-nen-tang/01-tai-khoan.md) |
| 2 | Người dùng đăng nhập qua **IAM Identity Center** (SSO), không tạo IAM user có access key | [chương 10.2](../10-nang-cao/02-multi-account.md) |
| 3 | Bật **CloudTrail** multi-region, log file validation, lưu S3 có mã hoá + Object Lock | |
| 4 | Bật **GuardDuty** ở mọi region đang dùng (và cả region không dùng — kẻ tấn công thích region bạn không để ý) | |
| 5 | Bật **AWS Config** + **Security Hub CSPM** (FSBP, CIS) | |
| 6 | **S3 Block Public Access** cấp account | `aws s3control put-public-access-block` |
| 7 | **EBS encryption by default** | |
| 8 | **IAM Access Analyzer** (external access + unused access) | |
| 9 | Password policy, cảnh báo root login, cảnh báo thay đổi IAM / SG qua EventBridge | |
| 10 | **Budgets** + **Cost Anomaly Detection** — tiền tăng đột biến thường là dấu hiệu bị chiếm tài khoản | [chương 2.5](../02-nen-tang/05-billing.md) |
| 11 | Xoá default VPC ở region không dùng (tuỳ chọn), không mở SSH/RDP ra `0.0.0.0/0` — dùng SSM Session Manager | [chương 4.5](../04-ec2/05-ssm.md) |
| 12 | Thông tin liên hệ bảo mật (**Alternate contacts → Security**) để nhận email cảnh báo từ AWS | |
| 13 | Inspector cho ECR/EC2, WAF trước ứng dụng public | |
| 14 | Kế hoạch xử lý sự cố: ai làm gì khi lộ key, khi GuardDuty báo HIGH | |

## Kiểm tra kết quả

```bash
aws cloudtrail get-trail-status --name demo-org-trail --query IsLogging
aws guardduty list-detectors
aws securityhub get-enabled-standards --query 'StandardsSubscriptions[].StandardsArn'
aws s3control get-public-access-block --account-id "$(aws sts get-caller-identity --query Account --output text)"

# Thử WAF: request có SQLi pattern phải bị 403 (nếu bật SQLi rule)
curl -i "http://<alb_dns_name>/?id=1%20OR%201=1"
# Thử rate limit
for i in $(seq 1 1200); do curl -s -o /dev/null -w "%{http_code}\n" "http://<alb_dns_name>/login"; done | sort | uniq -c
```

## Dọn dẹp tài nguyên

- WAF: gỡ association rồi xoá web ACL (5 USD/tháng nếu để lại).
- GuardDuty / Security Hub / Inspector / Config: nếu chỉ học, **disable** trước khi hết 30 ngày dùng thử. Ở tài khoản thật thì **giữ bật**.
- CloudTrail: giữ trail; đặt lifecycle cho bucket log (chuyển Glacier sau 90 ngày).

## Ghi nhớ cho kỳ thi

- "Ai xoá EC2 hôm qua?" → **CloudTrail**. "Security group này trước đây cấu hình thế nào?" → **Config**. "EC2 đang gọi tới server đào coin" → **GuardDuty**. "Image có CVE" → **Inspector**. "S3 có số thẻ tín dụng" → **Macie**.
- WAF gắn được với: **CloudFront, ALB, API Gateway (REST), AppSync, Cognito user pool, App Runner, Verified Access**. **Không** gắn với NLB (dùng Network Firewall / SG).
- WAF cho CloudFront: web ACL tạo ở **us-east-1** với scope `CLOUDFRONT`.
- Chặn theo quốc gia: WAF **geo match** (hoặc CloudFront geo restriction).
- DDoS: Shield Standard (miễn phí, tự động) — Advanced (DRT, cost protection). Kiến trúc chống DDoS: CloudFront + Route 53 + ALB + Auto Scaling + WAF rate-based rule.
- CloudTrail **log file integrity validation** để chứng minh log không bị sửa; lưu ở account log riêng với S3 Object Lock.
- Tự động phản ứng: GuardDuty/Security Hub → **EventBridge** → Lambda / SSM Automation.

## Câu hỏi ôn tập

**1.** Ứng dụng sau ALB bị tấn công credential stuffing vào `/login` từ hàng nghìn IP. Giải pháp nhanh nhất?

<details><summary>Đáp án</summary>

Gắn **AWS WAF** vào ALB với **rate-based rule** scope-down `/login`, thêm managed rule `AWSManagedRulesAmazonIpReputationList` / `AnonymousIpList`, và nếu cần `AWSManagedRulesATPRuleSet` (Account Takeover Prevention).
</details>

**2.** Cần biết ngay khi có EC2 liên lạc với địa chỉ IP điều khiển botnet, không cài agent. Dịch vụ nào?

<details><summary>Đáp án</summary>

**Amazon GuardDuty** (phân tích VPC Flow Logs, DNS logs, CloudTrail) → EventBridge → SNS.
</details>

**3.** Kiểm toán yêu cầu chứng minh log API không bị sửa sau khi ghi. Cấu hình gì?

<details><summary>Đáp án</summary>

CloudTrail bật **log file integrity validation** (file digest ký số), lưu vào S3 bucket ở account log riêng với **Object Lock** (compliance mode) và MFA delete / bucket policy chặn xoá.
</details>

**4.** Muốn tự động khắc phục khi có S3 bucket bị mở public. Cách làm?

<details><summary>Đáp án</summary>

AWS Config managed rule `s3-bucket-public-read-prohibited` + **auto remediation** bằng SSM Automation `AWS-DisableS3BucketPublicReadWrite`; tốt hơn nữa là bật **S3 Block Public Access cấp account** (và SCP chặn tắt nó).
</details>

**5.** Một công ty có 30 account, muốn áp cùng một bộ WAF rule cho mọi ALB, kể cả ALB tạo sau này. Dùng gì?

<details><summary>Đáp án</summary>

**AWS Firewall Manager** (yêu cầu AWS Organizations + Config) với WAF policy tự áp cho tài nguyên trong phạm vi OU/account.
</details>
