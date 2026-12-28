# Billing & kiểm soát chi phí

> **Mục tiêu:**
> - Hiểu các mô hình giá: On-Demand, Savings Plans, Reserved, Spot
> - Dùng Cost Explorer, Budgets, cost allocation tags, Pricing Calculator
> - Nhận diện các "bẫy hoá đơn" phổ biến khi học lab và khi chạy production
>
> **Liên quan chứng chỉ:** CLF (nặng), SAA, SOA
> **Chi phí lab:** 0 USD

## Khái niệm

### Ba nguyên tắc tính tiền của AWS

1. **Compute** — trả theo thời gian chạy (giây/giờ) hoặc số request.
2. **Storage** — trả theo GB-tháng.
3. **Data transfer** — **vào** AWS (ingress) miễn phí; **ra** Internet (egress) tính tiền; giữa AZ/region tính tiền.

### Mô hình giá compute

| Mô hình | Giảm so với On-Demand | Cam kết | Phù hợp |
|---|---|---|---|
| **On-Demand** | 0% | Không | Lab, workload ngắn, không đoán trước |
| **Compute Savings Plans** | tới ~66% | 1 hoặc 3 năm, cam kết **USD/giờ** | Linh hoạt: áp dụng cho EC2 (mọi family/region/OS), **Fargate**, **Lambda** |
| **EC2 Instance Savings Plans** | tới ~72% | 1/3 năm, cố định family + region | Workload ổn định, biết chắc family |
| **Reserved Instances (RI)** | tới ~72% | 1/3 năm, instance type/region | Vẫn là lựa chọn chính cho **RDS, ElastiCache, OpenSearch, Redshift**. Cuối 2025 AWS ra thêm **Database Savings Plans** — kiểm tra phạm vi engine/mức giảm hiện hành trước khi mua |
| **Spot Instances** | tới ~90% | Không, nhưng AWS có thể thu hồi với cảnh báo **2 phút** | Batch, CI runner, xử lý ảnh, ECS/EKS worker chịu được gián đoạn |
| **Dedicated Host / Instance** | Đắt hơn | Tuỳ | License theo socket/core (BYOL), compliance |

Thanh toán RI/Savings Plans: **All Upfront** (rẻ nhất) > **Partial Upfront** > **No Upfront**.

### Công cụ quản lý chi phí

| Công cụ | Dùng để |
|---|---|
| **Billing Dashboard** | Tổng quan hoá đơn tháng này, dự báo |
| **Cost Explorer** | Biểu đồ chi phí theo dịch vụ/tag/account/region, dự báo 12 tháng, gợi ý RI/Savings Plans, right-sizing |
| **AWS Budgets** | Ngưỡng cảnh báo (cost, usage, RI/SP coverage & utilization), Budget Actions |
| **Cost Anomaly Detection** | ML phát hiện chi phí bất thường (miễn phí), gửi email/SNS |
| **Cost and Usage Report (CUR 2.0) / Data Exports** | Dữ liệu chi tiết từng dòng → S3 → Athena/QuickSight |
| **Cost allocation tags** | Gắn chi phí theo `Project`, `Env`, `Owner` |
| **Cost Categories** | Gom chi phí theo quy tắc (ví dụ team A = account 1,2 + tag X) |
| **Pricing Calculator** | Ước tính trước khi xây: <https://calculator.aws> |
| **Compute Optimizer** | Gợi ý right-size EC2, EBS, Lambda, ECS on Fargate |
| **Trusted Advisor** | Kiểm tra chi phí, bảo mật, hiệu năng, giới hạn (đầy đủ check với Business support trở lên) |
| **Billing Conductor** | Tuỳ biến bảng giá/hoá đơn cho reseller hoặc chargeback nội bộ |

## Sơ đồ

```mermaid
flowchart LR
    T[Gắn tag<br/>Project / Env / Owner] --> A[Activate tag trong<br/>Cost allocation tags]
    A --> CE[Cost Explorer<br/>group by tag]
    B[Budgets<br/>ngưỡng + dự báo] --> SNS[Email / SNS / Chatbot]
    B --> BA[Budget Actions<br/>áp SCP / dừng EC2]
    AD[Cost Anomaly Detection] --> SNS
    CUR[Data Exports CUR 2.0] --> S3[(S3)] --> ATH[Athena / QuickSight]
```

## Thực hành

### 1. Ước tính chi phí trước khi làm lab (Pricing Calculator)

Ví dụ ước tính kiến trúc "ECS Fargate + ALB + RDS" trong [Lab Terraform ECS](../07-terraform/06-lab-ecs-full.md), region Tokyo, 730 giờ/tháng (cập nhật: 12/2026, giá tham khảo — luôn kiểm tra lại trên calculator):

| Thành phần | Cấu hình | ~USD/tháng |
|---|---|---|
| ECS Fargate | 2 task × 0.25 vCPU × 0.5 GB, Linux/x86 | ~18 |
| ALB | 1 ALB, ít traffic (~1 LCU) | ~24 |
| NAT Gateway | 1 NAT, 10 GB xử lý | ~46 |
| RDS MySQL | db.t4g.micro, Single-AZ, 20 GB gp3 | ~20 |
| Public IPv4 | 2 IP của ALB + 1 IP của NAT | ~11 |
| CloudWatch Logs | 2 GB ingest | ~2 |
| **Tổng** | | **~120** |

→ Một ngày chạy lab ≈ 4 USD; quên xoá một tháng ≈ 120 USD. Đây là lý do mỗi lab có phần **Dọn dẹp**.

Các bước trên calculator: **Create estimate** → *Add service* → tìm "Amazon ECS" → chọn region *Asia Pacific (Tokyo)* → nhập số task, vCPU, memory → *Save and add service* → lặp lại → **Share** để lấy link lưu lại.

### 2. Gắn tag và bật cost allocation tags

Quy ước tag cho cả sách:

| Key | Ví dụ giá trị |
|---|---|
| `Project` | `aws-handbook` |
| `Env` | `dev`, `stg`, `prd` |
| `Owner` | `thai` |
| `ManagedBy` | `terraform`, `console` |

Terraform gắn tag tự động cho mọi resource bằng `default_tags`:

```hcl
provider "aws" {
  region = "ap-northeast-1"
  default_tags {
    tags = {
      Project   = "aws-handbook"
      Env       = "dev"
      Owner     = "thai"
      ManagedBy = "terraform"
    }
  }
}
```

Bật tag để dùng trong billing (chỉ thấy tag sau khi đã gắn lên ít nhất 1 tài nguyên, có độ trễ tới 24h):

**Console:** Billing and Cost Management → **Cost allocation tags** → tab *User-defined cost allocation tags* → tick `Project`, `Env` → **Activate**.

```bash
aws ce update-cost-allocation-tags-status \
  --cost-allocation-tags-status TagKey=Project,Status=Active TagKey=Env,Status=Active
```

> 📝 **Thi:** Tag chỉ xuất hiện trong Cost Explorer **sau khi activate**, và **không áp dụng hồi tố** cho dữ liệu trước thời điểm activate (ngoài khả năng backfill có giới hạn).

### 3. Cost Explorer

1. Billing and Cost Management → **Cost Explorer**.
2. *Date range*: Last 3 months; *Granularity*: Daily.
3. *Group by*: **Service** → biết dịch vụ nào tốn nhất.
4. Đổi *Group by* thành **Usage type** → biết chính xác dòng nào (ví dụ `APN1-NatGateway-Hours`, `APN1-PublicIPv4:InUseAddress`).
5. *Filters* → Tag `Project = aws-handbook`.

CLI:

```bash
# Chi phí tháng này theo dịch vụ
aws ce get-cost-and-usage \
  --time-period Start=$(date +%Y-%m-01),End=$(date -v+1d +%Y-%m-%d 2>/dev/null || date -d tomorrow +%Y-%m-%d) \
  --granularity MONTHLY \
  --metrics UnblendedCost \
  --group-by Type=DIMENSION,Key=SERVICE \
  --query 'ResultsByTime[0].Groups[?Metrics.UnblendedCost.Amount>`0.01`].[Keys[0],Metrics.UnblendedCost.Amount]' \
  --output table
```

> ⚠️ **Cảnh báo:** Mỗi request Cost Explorer API tốn **0.01 USD**. Đừng gọi trong vòng lặp hay cron mỗi phút.

### 4. Cost Anomaly Detection

Billing and Cost Management → **Cost Anomaly Detection** → **Create monitor** → *AWS services* → tạo *alert subscription*: Individual alerts, ngưỡng *Absolute ≥ 5 USD* → email.

### 5. Tìm tài nguyên quên xoá

```bash
# Tất cả tài nguyên có tag Project (mọi dịch vụ) trong region
aws resourcegroupstaggingapi get-resources \
  --tag-filters Key=Project,Values=aws-handbook \
  --query 'ResourceTagMappingList[].ResourceARN' --output text | tr '\t' '\n'

# Các thủ phạm hay gặp, mỗi region:
aws ec2 describe-nat-gateways --filter Name=state,Values=available --query 'NatGateways[].NatGatewayId'
aws elbv2 describe-load-balancers --query 'LoadBalancers[].LoadBalancerName'
aws ec2 describe-addresses --query 'Addresses[?AssociationId==null].PublicIp'      # EIP không gắn
aws ec2 describe-volumes --filters Name=status,Values=available --query 'Volumes[].VolumeId'   # EBS không gắn
aws rds describe-db-instances --query 'DBInstances[].DBInstanceIdentifier'
aws ec2 describe-instances --filters Name=instance-state-name,Values=running,stopped --query 'Reservations[].Instances[].InstanceId'

# Quét mọi region đang bật
for r in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do
  n=$(aws ec2 describe-instances --region $r --query 'length(Reservations[].Instances[])' --output text)
  [ "$n" != "0" ] && echo "$r: $n instance(s)"
done
```

Hoặc dùng **AWS Resource Explorer** (Console → Resource Explorer → bật *aggregator index*) để tìm kiếm tài nguyên mọi region từ một ô search.

### 6. Các "bẫy hoá đơn" phổ biến (cập nhật: 12/2026, giá Tokyo, tham khảo)

| Thủ phạm | Giá | Vì sao hay bị quên | Cách tránh |
|---|---|---|---|
| **NAT Gateway** | ~0.062 USD/giờ (~45 USD/tháng) **+ 0.062 USD/GB** xử lý | Tạo kèm VPC wizard, chạy cả khi không có traffic | Lab: dùng public subnet hoặc **VPC endpoint**; xoá ngay sau lab; dev: 1 NAT thay vì mỗi AZ một |
| **Public IPv4** | **0.005 USD/giờ/IP** (~3.6 USD/tháng) — áp dụng từ **01/02/2024** cho **mọi** public IPv4 (EIP, IP tự gán của EC2, ALB, NAT, RDS public…) | Trước 2024 IP đang dùng miễn phí | Tắt *auto-assign public IP*, dùng SSM thay SSH, xem **VPC IPAM → Public IP insights** |
| **ALB / NLB** | ~0.0243 USD/giờ + LCU | Tồn tại sau khi xoá ECS service | `aws elbv2 describe-load-balancers` sau mỗi lab |
| **RDS / Aurora** | Từ ~0.02 USD/giờ, Multi-AZ x2 | *Stop* chỉ được 7 ngày rồi **tự start lại** | Xoá (tạo snapshot cuối nếu cần) |
| **EBS & snapshot** | gp3 ~0.096 USD/GB-tháng | Volume `available` sau khi terminate EC2 (nếu tắt *Delete on termination*), snapshot cũ | Lifecycle policy (DLM), xoá volume rời |
| **Data transfer ra Internet** | ~0.114 USD/GB (sau 100 GB miễn phí/tháng toàn account) | File lớn, video, log gửi ra ngoài | CloudFront (egress từ CloudFront rẻ hơn, 1 TB/tháng miễn phí) |
| **Cross-AZ traffic** | 0.01 USD/GB mỗi chiều | App và DB khác AZ, NAT khác AZ | Đặt NAT mỗi AZ khi traffic lớn |
| **CloudWatch Logs** | ~0.76 USD/GB ingest + lưu trữ | Log level DEBUG, retention *Never expire* | Đặt retention (7–30 ngày), log class *Infrequent Access* |
| **Interface VPC Endpoint** | ~0.014 USD/giờ/AZ/endpoint | Tạo 5–6 endpoint × 3 AZ cho ECS private | Chỉ dùng khi cần, gateway endpoint S3/DynamoDB là **miễn phí** |
| **KMS customer managed key** | 1 USD/key/tháng | Lab tạo nhiều key | Dùng AWS managed key khi học; key xoá có lịch chờ 7–30 ngày |
| **Secrets Manager** | 0.40 USD/secret/tháng | Nhiều secret test | Parameter Store SecureString (standard: miễn phí) |
| **EKS control plane** | 0.10 USD/giờ (~73 USD/tháng) | Quên xoá cluster | Học ECS trước |

> 💡 **Mẹo:** Đặt nhắc lịch: "Mỗi Chủ nhật mở Cost Explorer, group by Usage type, 7 ngày gần nhất". 5 phút mỗi tuần tránh được hoá đơn bất ngờ.

### 7. Nếu lỡ bị tính tiền lớn

1. Xác định và xoá tài nguyên ngay (Cost Explorer → Usage type → Resource).
2. Nếu nghi lộ access key: **deactivate key**, đổi mật khẩu root, kiểm tra CloudTrail, xoá tài nguyên lạ ở **mọi region**.
3. Mở case **Account and billing** tại **Support Center** (miễn phí với Basic support) giải thích tình huống — AWS thường xem xét hoàn tiền cho lần đầu, đặc biệt với tài khoản học tập.

## Kiểm tra kết quả

- [ ] Có budget hằng tháng + Zero spend budget.
- [ ] Cost Anomaly Detection có monitor.
- [ ] Tag `Project`, `Env` đã activate.
- [ ] Biết chạy lệnh tìm NAT, ALB, EIP, EBS rời.

## Dọn dẹp tài nguyên

Không tạo tài nguyên tính phí (trừ request Cost Explorer API 0.01 USD/lần).

## Ghi nhớ cho kỳ thi

- **Savings Plans** linh hoạt hơn RI; **Compute Savings Plans** bao cả **Fargate và Lambda**.
- **Spot**: rẻ nhất, bị thu hồi với cảnh báo 2 phút → workload **stateless, chịu lỗi, linh hoạt thời gian**.
- **Consolidated billing** (Organizations): một hoá đơn, **gộp usage để hưởng giá bậc thang** và chia sẻ RI/Savings Plans giữa các account.
- Cost Explorer = phân tích & dự báo; Budgets = cảnh báo & hành động; CUR = dữ liệu chi tiết nhất; Pricing Calculator = ước tính trước khi xây.
- **Trusted Advisor** có check *Cost optimization* (EC2 idle, EBS chưa gắn, EIP rời…).
- Data transfer **vào** AWS miễn phí; cùng AZ qua private IP miễn phí; giữa AZ và ra Internet tính phí.
- Support plan **Business** trở lên mới có đầy đủ Trusted Advisor checks và hỗ trợ 24/7 qua phone/chat.

## Câu hỏi ôn tập

**1.** Công ty chạy hỗn hợp EC2 (nhiều family, đổi thường xuyên), Fargate và Lambda, tải ổn định 24/7. Mô hình mua nào tiết kiệm mà linh hoạt nhất?

<details><summary>Đáp án</summary>

**Compute Savings Plans** — áp dụng cho mọi EC2 family/region, Fargate và Lambda.
</details>

**2.** Job xử lý video ban đêm, có checkpoint, chạy lại được nếu bị dừng. Lựa chọn compute rẻ nhất?

<details><summary>Đáp án</summary>

**EC2 Spot Instances** (hoặc Fargate Spot / AWS Batch với Spot).
</details>

**3.** Kế toán muốn xem chi phí theo từng dự án. Cần làm gì?

<details><summary>Đáp án</summary>

Gắn tag `Project` lên tài nguyên → **activate** tag trong *Cost allocation tags* → dùng Cost Explorer group by tag (hoặc Cost Categories).
</details>

**4.** Hoá đơn lab tăng ~1 USD/ngày dù đã terminate hết EC2. Kiểm tra gì đầu tiên?

<details><summary>Đáp án</summary>

Cost Explorer group by **Usage type**: thường là **NAT Gateway**, **Elastic IP / public IPv4** còn giữ, **ALB**, **EBS volume rời** hoặc RDS bị tự start lại sau 7 ngày stop.
</details>
