# Tối ưu chi phí

> **Mục tiêu:**
> - Biết chi phí AWS đến từ đâu và cách **nhìn thấy** nó (Cost Explorer, tag, CUR)
> - Áp dụng các đòn bẩy lớn: **rightsizing, Savings Plans/RI, Spot, Graviton, tắt tài nguyên ngoài giờ**
> - Giảm các khoản "ẩn": **NAT Gateway, data transfer, log, snapshot, EBS mồ côi**
> - Có checklist tối ưu chi phí cho stack ECS trong sách
>
> **Liên quan chứng chỉ:** CLF, SAA (rất nhiều), SOA, SAP
> **Chi phí lab:** 0 USD (Cost Explorer giao diện miễn phí, API 0.01 USD/request) (cập nhật: 12/2026)

## Khái niệm

### Ba yếu tố cơ bản của giá

1. **Compute** — theo giờ/giây (EC2, Fargate, RDS) hoặc theo request/thời gian chạy (Lambda).
2. **Storage** — theo GB-tháng (S3, EBS, snapshot, backup, log).
3. **Data transfer** — **vào AWS miễn phí**; ra internet tính phí; giữa AZ, giữa region cũng tính phí.

### Bức tranh chi phí điển hình của stack web nhỏ (ước lượng, Tokyo)

| Tài nguyên | Ước tính / tháng | Ghi chú |
|---|---|---|
| NAT Gateway × 2 (prd, mỗi AZ 1 cái) | ~90 USD + phí xử lý data | Thường là **khoản bất ngờ lớn nhất** |
| ALB | ~20–25 USD + LCU | |
| ECS Fargate 2 task 0.5 vCPU / 1 GB | ~35 USD | Graviton/Spot giảm đáng kể |
| RDS `db.t4g.small` Multi-AZ | ~60 USD + storage | Multi-AZ = gấp đôi |
| CloudWatch Logs | Vài USD → hàng trăm nếu log debug không retention | |
| Public IPv4 | 0.005 USD/giờ/IP (~3.6 USD/tháng mỗi IP) | Tính từ 02/2024 |

(Con số chỉ để hình dung thứ tự lớn nhỏ — luôn kiểm tra bằng **AWS Pricing Calculator**.)

### Các mô hình mua compute

| Mô hình | Giảm so với On-Demand | Cam kết | Dùng cho |
|---|---|---|---|
| **On-Demand** | 0% | Không | Tải mới, chưa rõ, ngắn hạn |
| **Compute Savings Plans** | tới ~66% | 1 hoặc 3 năm, USD/giờ | EC2 mọi family/region, **Fargate, Lambda** — linh hoạt nhất |
| **EC2 Instance Savings Plans** | tới ~72% | 1/3 năm, theo family + region | Tải EC2 ổn định, biết rõ family |
| **Reserved Instances** | tới ~72% | 1/3 năm | RDS, ElastiCache, OpenSearch, Redshift |
| **Spot** | tới ~90% | Không, AWS có thể thu hồi với báo trước **2 phút** | Batch, CI, worker chịu gián đoạn, ECS Fargate Spot cho dev |
| **Database Savings Plans** (12/2025) | tới ~35% (instance provisioned ~20%) | 1 năm, USD/giờ | Aurora, RDS, DynamoDB, ElastiCache, DocumentDB, Neptune… — đổi instance/region/engine vẫn giữ giảm giá (cập nhật: 12/2026) |

Thanh toán Savings Plans/RI: *No upfront* < *Partial upfront* < *All upfront* (giảm nhiều nhất).

## Sơ đồ

Vòng lặp FinOps:

```mermaid
flowchart LR
    I[👀 Inform<br/>Tag, Cost Explorer,<br/>CUR, Budgets] --> O[⚙️ Optimize<br/>Rightsizing, SP/RI,<br/>Spot, Graviton,<br/>xoá tài nguyên thừa]
    O --> OP[🔁 Operate<br/>Budget alert, anomaly,<br/>review hằng tháng,<br/>policy trong IaC]
    OP --> I
```

Nơi tiền "rò rỉ" trong kiến trúc VPC:

```mermaid
flowchart LR
    subgraph VPC
      T[ECS task<br/>private subnet] -->|0.062 USD/GB<br/>xử lý qua NAT| NAT[NAT Gateway]
      T -->|miễn phí| GWE[Gateway endpoint<br/>S3, DynamoDB]
      T -->|~0.01 USD/GB + phí giờ| IFE[Interface endpoint<br/>ECR, Logs, Secrets]
    end
    NAT --> INT[Internet / ECR / S3 public endpoint]
    GWE --> S3[(S3)]
    IFE --> ECR[(ECR API/DKR)]
```

## Thực hành

### 1. Nhìn thấy chi phí

**Bật cost allocation tags:** **Billing → Cost allocation tags** → kích hoạt `Project`, `Env`, `ManagedBy` (tag do `default_tags` của Terraform gắn). Có hiệu lực cho dữ liệu từ lúc bật (tối đa ~24h để xuất hiện).

**Cost Explorer:** **Billing → Cost Explorer** → *Group by* `Service`, rồi `Tag: Env`, `Usage type` → tìm dòng lớn bất thường (ví dụ `APN1-NatGateway-Bytes`, `APN1-DataTransfer-Regional-Bytes`).

```bash
# Chi phí theo dịch vụ tháng này
aws ce get-cost-and-usage \
  --time-period Start=2026-12-01,End=2026-12-28 \
  --granularity MONTHLY --metrics UnblendedCost \
  --group-by Type=DIMENSION,Key=SERVICE \
  --query 'ResultsByTime[0].Groups[].{svc:Keys[0],usd:Metrics.UnblendedCost.Amount}' --output table
```

**Budgets + Cost Anomaly Detection** (nếu chưa làm ở [chương 2.5](../02-nen-tang/05-billing.md)):

```hcl
resource "aws_budgets_budget" "monthly" {
  name         = "demo-monthly"
  budget_type  = "COST"
  limit_amount = "50"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}

resource "aws_ce_anomaly_monitor" "services" {
  name              = "demo-services"
  monitor_type      = "DIMENSIONAL"
  monitor_dimension = "SERVICE"
}

resource "aws_ce_anomaly_subscription" "email" {
  name             = "demo-anomaly"
  frequency        = "DAILY"
  monitor_arn_list = [aws_ce_anomaly_monitor.services.arn]
  subscriber {
    type    = "EMAIL"
    address = var.alert_email
  }
  threshold_expression {
    dimension {
      key           = "ANOMALY_TOTAL_IMPACT_ABSOLUTE"
      values        = ["10"]
      match_options = ["GREATER_THAN_OR_EQUAL"]
    }
  }
}
```

Phân tích sâu: **CUR 2.0 / Data Exports** → S3 → Athena / QuickSight (dashboard CUDOS của AWS).

### 2. Rightsizing

- **AWS Compute Optimizer** (bật miễn phí): gợi ý size cho EC2, ASG, EBS, Lambda, **ECS on Fargate**, RDS dựa trên 14 ngày metric (hoặc 93 ngày với enhanced).
- **Cost Optimization Hub**: gom mọi khuyến nghị (rightsizing, Graviton, SP, idle) và ước tính tiền tiết kiệm.
- Với ECS: xem Container Insights — task dùng CPU trung bình 10% với 1 vCPU → giảm xuống 0.5 vCPU, tăng số task nếu cần.

```bash
aws compute-optimizer update-enrollment-status --status Active
aws compute-optimizer get-ecs-service-recommendations \
  --query 'ecsServiceRecommendations[].{svc:serviceArn,finding:finding,cpu:currentServiceConfiguration.cpu}'
```

### 3. Graviton (ARM64)

Giá rẻ hơn ~20% và thường nhanh hơn với cùng size. App Node.js/Python/Java/Go thường chạy được ngay — chỉ cần image multi-arch.

```hcl
resource "aws_ecs_task_definition" "web" {
  # ...
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }
}
```

Và trong pipeline ([chương 8.2](../08-cicd/02-pipeline-ecs.md)): `platforms: linux/arm64` (hoặc `linux/amd64,linux/arm64` để build cả hai). RDS/ElastiCache: dùng class `t4g`, `m7g`, `r7g`…

### 4. Spot và Fargate Spot

```hcl
resource "aws_ecs_service" "worker" {
  # ...
  capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = 1 # luôn có 1 task on-demand
    weight            = 1
  }
  capacity_provider_strategy {
    capacity_provider = "FARGATE_SPOT"
    weight            = 3 # 75% task còn lại chạy Spot
  }
}
```

App phải chịu được việc task bị dừng (nhận `SIGTERM`, có 2 phút để xử lý xong). Hợp: dev/stg, worker xử lý queue, batch. Production web: dùng `base` on-demand + một phần Spot.

### 5. Tắt môi trường dev ngoài giờ

Dev chỉ cần chạy 10h × 5 ngày = 50h/tuần thay vì 168h → **tiết kiệm ~70%** compute.

```hcl
# Scale ECS service dev về 0 lúc 20:00 JST, lên 1 lúc 08:00 JST các ngày thường
resource "aws_appautoscaling_scheduled_action" "dev_stop" {
  name               = "demo-dev-stop"
  service_namespace  = "ecs"
  resource_id        = "service/demo-dev-cluster/demo-dev-web"
  scalable_dimension = "ecs:service:DesiredCount"
  schedule           = "cron(0 20 ? * MON-FRI *)"
  timezone           = "Asia/Tokyo"
  scalable_target_action {
    min_capacity = 0
    max_capacity = 0
  }
}

resource "aws_appautoscaling_scheduled_action" "dev_start" {
  name               = "demo-dev-start"
  service_namespace  = "ecs"
  resource_id        = "service/demo-dev-cluster/demo-dev-web"
  scalable_dimension = "ecs:service:DesiredCount"
  schedule           = "cron(0 8 ? * MON-FRI *)"
  timezone           = "Asia/Tokyo"
  scalable_target_action {
    min_capacity = 1
    max_capacity = 2
  }
}
```

RDS dev: dừng bằng EventBridge Scheduler gọi `rds:StopDBInstance` (RDS tự bật lại sau **7 ngày** dừng — cần lịch dừng lặp lại), hoặc dùng **Aurora Serverless v2** có thể scale về 0 ACU khi không dùng.

### 6. Giảm NAT Gateway và data transfer

| Cách | Tiết kiệm |
|---|---|
| **S3 / DynamoDB gateway endpoint** (miễn phí) | Bỏ phí NAT cho traffic S3 — bao gồm cả các layer image ECR (lưu trên S3) |
| **Interface endpoint** cho ECR (`ecr.api`, `ecr.dkr`), CloudWatch Logs, Secrets Manager, STS | Khi lưu lượng lớn, rẻ hơn NAT; bắt buộc nếu subnet không có NAT |
| Dev: task ở public subnet + public IP, **không NAT** (như module chương 7.6) | ~45 USD/tháng/NAT |
| Prd nhỏ: 1 NAT thay vì mỗi AZ một NAT | Giảm tiền, đổi lại mất HA khi AZ chứa NAT chết — cân nhắc |
| **CloudFront** trước ALB/S3 | Data transfer ra internet qua CloudFront rẻ hơn, có free tier 1 TB/tháng; cache giảm tải origin |
| Giữ traffic **trong cùng AZ** khi có thể | Traffic cross-AZ ~0.01 USD/GB mỗi chiều |
| IPv6 / bỏ public IPv4 không cần thiết | 3.6 USD/tháng/IP |

```hcl
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = module.network.vpc_id
  service_name      = "com.amazonaws.ap-northeast-1.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = module.network.private_route_table_ids
}
```

### 7. Storage

- **S3 Intelligent-Tiering** cho dữ liệu không rõ tần suất truy cập; **lifecycle** chuyển log cũ sang Glacier, xoá version cũ, huỷ multipart upload dở dang.

```hcl
resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id
  rule {
    id     = "logs"
    status = "Enabled"
    filter {}
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    transition {
      days          = 90
      storage_class = "GLACIER_IR"
    }
    expiration {
      days = 365
    }
    noncurrent_version_expiration {
      noncurrent_days = 30
    }
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}
```

- **EBS gp3** thay gp2 (rẻ hơn ~20%, IOPS độc lập dung lượng); xoá volume `available` (không gắn vào đâu), snapshot cũ, AMI không dùng.
- **ECR lifecycle policy** giữ N image gần nhất.
- **CloudWatch Logs retention** cho mọi log group; log debug chỉ bật khi cần; cân nhắc log class *Infrequent Access*.

```bash
# Tìm tài nguyên mồ côi
aws ec2 describe-volumes --filters Name=status,Values=available \
  --query 'Volumes[].{id:VolumeId,gb:Size,created:CreateTime}' --output table
aws ec2 describe-addresses --query 'Addresses[?AssociationId==null].PublicIp'
aws logs describe-log-groups --query 'logGroups[?retentionInDays==null].logGroupName'
```

### 8. Trusted Advisor

**Trusted Advisor → Cost optimization**: instance idle, EBS không gắn, Elastic IP không dùng, RDS idle, Savings Plans gợi ý. Bản đầy đủ các check cần gói **Business Support** trở lên.

### Checklist chi phí cho stack của sách

| # | Việc | Ước tính tiết kiệm |
|---|---|---|
| 1 | Budget + anomaly detection + cost allocation tags | Phát hiện sớm |
| 2 | Dev: không NAT, Fargate Spot, tắt ngoài giờ | 60–80% chi phí dev |
| 3 | S3 gateway endpoint ở mọi VPC có NAT | Phí NAT data |
| 4 | Graviton cho Fargate, RDS, ElastiCache | ~20% |
| 5 | Rightsizing theo Compute Optimizer sau 2–4 tuần chạy thật | 10–40% |
| 6 | Compute Savings Plans cho phần nền ổn định (sau khi rightsizing!) | ~20–50% |
| 7 | Log retention, ECR/S3 lifecycle, gp3, xoá snapshot/EIP thừa | Nhỏ nhưng cộng dồn |
| 8 | CloudFront cho static + cache | Data transfer + tải ALB/ECS |
| 9 | Review Cost Explorer hằng tháng, gắn chủ sở hữu cho mỗi dòng chi phí lớn | Văn hoá |

> 💡 **Mẹo:** Thứ tự đúng: **xoá thứ thừa → rightsizing → mua Savings Plans**. Mua cam kết trước khi rightsizing = cam kết trả tiền cho tài nguyên thừa.

## Kiểm tra kết quả

- Cost Explorer lọc `Tag: Env = dev` thấy chi phí giảm sau khi bật lịch tắt.
- `aws ec2 describe-volumes --filters Name=status,Values=available` trả về rỗng.
- Compute Optimizer không còn finding *Over-provisioned* cho service chính.

## Dọn dẹp tài nguyên

Không có tài nguyên tốn phí mới trong chương này (budget/anomaly monitor miễn phí). Gỡ scheduled action nếu không còn dùng dev.

## Ghi nhớ cho kỳ thi

- Tải ổn định 24/7 → **Savings Plans / Reserved**; tải chịu gián đoạn → **Spot**; tải thất thường → **On-Demand / serverless**.
- Compute Savings Plans áp dụng cho **EC2 + Fargate + Lambda**; EC2 Instance SP chỉ EC2 (family/region cố định).
- RDS, ElastiCache, Redshift, OpenSearch → **Reserved Instances**; từ 12/2025 có thêm **Database Savings Plans** (1 năm, linh hoạt giữa Aurora/RDS/DynamoDB/ElastiCache…) — không cộng dồn với RI trên cùng workload.
- Spot: báo trước 2 phút; **Spot Fleet / EC2 Fleet / ASG mixed instances** để đa dạng loại instance; *capacity-optimized* allocation.
- S3: Standard → Standard-IA (≥ 30 ngày, phí truy xuất) → One Zone-IA → Glacier Instant/Flexible/Deep Archive; **Intelligent-Tiering** khi không biết pattern.
- Giảm data transfer: CloudFront, VPC endpoint, cùng AZ; truyền dữ liệu lớn một lần: **Snowball**.
- Công cụ: **Cost Explorer** (phân tích, dự báo), **Budgets** (ngưỡng + action), **Cost Anomaly Detection**, **CUR/Data Exports** (chi tiết nhất), **Compute Optimizer** (rightsizing), **Trusted Advisor**, **Pricing Calculator** (ước tính trước).
- Hoá đơn gộp + chia sẻ giảm giá: **Organizations consolidated billing**.

## Câu hỏi ôn tập

**1.** Batch xử lý ảnh chạy mỗi đêm 3 giờ, có thể chạy lại nếu bị ngắt. Cách rẻ nhất?

<details><summary>Đáp án</summary>

**Spot** (EC2 Spot, Fargate Spot hoặc AWS Batch với Spot), có checkpoint/retry.
</details>

**2.** Hoá đơn có khoản `NatGateway-Bytes` lớn; phần lớn là ECS task tải image từ ECR và đọc S3. Giảm thế nào?

<details><summary>Đáp án</summary>

Tạo **S3 gateway endpoint** (miễn phí — layer image ECR cũng lưu trên S3) và **interface endpoint** `ecr.api`, `ecr.dkr` (+ `logs`); traffic không còn đi qua NAT.
</details>

**3.** Công ty chạy EC2, Fargate và Lambda với mức sử dụng nền ổn định, có thể đổi instance family trong năm tới. Mua gì?

<details><summary>Đáp án</summary>

**Compute Savings Plans** (1 năm hoặc 3 năm) — áp dụng linh hoạt cho EC2 mọi family/region, Fargate và Lambda.
</details>

**4.** Dữ liệu log trên S3 được truy cập nhiều trong 30 ngày đầu, hiếm khi sau đó, phải giữ 7 năm. Thiết kế lưu trữ tối ưu?

<details><summary>Đáp án</summary>

Lifecycle: Standard → Standard-IA sau 30 ngày → Glacier Flexible Retrieval / Deep Archive sau 90–180 ngày → expire sau 7 năm. Có thể dùng Object Lock nếu yêu cầu không được xoá.
</details>

**5.** Làm sao được cảnh báo khi chi phí một dịch vụ tăng bất thường dù chưa vượt budget tháng?

<details><summary>Đáp án</summary>

**AWS Cost Anomaly Detection** với monitor theo dịch vụ và subscription email/SNS.
</details>
