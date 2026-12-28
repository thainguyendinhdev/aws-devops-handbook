# Go-live, vận hành & chi phí

> **Mục tiêu:**
> - Có checklist go-live để không quên những thứ chỉ thấy khi đã có người dùng thật
> - Dựng bộ dashboard và alarm tối thiểu cho FE, API, worker, RDS, Valkey, OpenSearch, SQS
> - Biết tiền đi đâu ở từng môi trường và cắt chi phí dev mà không ảnh hưởng prd
> - Dỡ toàn bộ hệ thống đúng thứ tự khi không dùng nữa
>
> **Liên quan chứng chỉ:** SOA (Monitoring, Reliability), SAA (Cost-optimized), DOP (Incident response)
> **Chi phí lab:** Alarm 0.10 USD/alarm/tháng, dashboard 3 USD/tháng (3 cái đầu miễn phí), Logs ingest ~0.76 USD/GB ở Tokyo (cập nhật: 12/2026)

Kiến thức nền nằm ở [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md), [Backup & DR](../09-van-hanh-bao-mat/05-backup-dr.md), [Tối ưu chi phí](../10-nang-cao/04-toi-uu-chi-phi.md) và [Kiến trúc production](../10-nang-cao/05-kien-truc-production.md). Chương này áp dụng chúng vào đúng dự án của Phần XI.

## Nguyên tắc chung (mọi stack)

1. **Alarm theo triệu chứng người dùng thấy trước, nguyên nhân sau.** 5xx và độ trễ ở ALB là "khách đang đau". CPU của RDS là "có thể sắp đau". Alarm nào đánh thức người lúc 3 giờ sáng thì phải là loại thứ nhất.
2. **Mỗi alarm phải có hành động.** Nếu nhận alarm mà không biết làm gì, hãy viết runbook hoặc xoá alarm đó.
3. **Diễn tập trước khi cần.** Restore DB, rollback deploy, failover Valkey đều phải được làm thử ở stg ít nhất một lần.
4. **Tiền đi theo giờ, không theo traffic.** Ở dự án nhỏ, phần lớn hoá đơn là tài nguyên luôn bật (NAT, OpenSearch, RDS Multi-AZ), không phải Fargate.

## Checklist go-live

### T−2 tuần

- [ ] **Load test** ở stg với kịch bản gần thực tế (xem k6 bên dưới). Ghi lại số task API cần cho N request/giây, rồi đặt `max_capacity` của prd gấp khoảng 2 lần mức đó.
- [ ] **Quota** (Service Quotas): số vCPU Fargate On-Demand của region, số ALB, Elastic IP, kích thước subnet (mỗi task 1 IP; khi deploy rolling số task tạm thời gấp đôi).
- [ ] **Diễn tập backup**: restore snapshot RDS sang instance mới, chạy app trỏ vào đó, đo thời gian (RTO thật).
- [ ] **Diễn tập rollback**: dùng workflow Deploy với SHA cũ ([chương 05](05-cicd.md)).
- [ ] **Bảo mật**: chạy `trivy config infra/`, bật GuardDuty, Security Hub và CloudTrail cho mọi region ([09-04](../09-van-hanh-bao-mat/04-bao-mat.md)). Kiểm tra không SG nào mở 3306/6379/22 ra `0.0.0.0/0`.
- [ ] **WAF** ở chế độ **Count** 1 tuần trên stg/prd, đọc sampled requests để tìm request hợp lệ bị chặn nhầm (upload lớn, JSON lạ), rồi mới chuyển sang Block.

### T−3 ngày

- [ ] **Hạ TTL DNS** của bản ghi đang dùng (nếu chuyển từ hệ thống cũ) xuống 60 giây, để lúc cắt chuyển và rollback DNS có hiệu lực nhanh.
- [ ] **Chứng chỉ**: ACM ở `ap-northeast-1` cho ALB, ACM ở **`us-east-1`** cho CloudFront. Cả hai validate bằng DNS để tự gia hạn.
- [ ] **Alarm + SNS** đã gửi thử được tới email/Slack/PagerDuty của người trực.
- [ ] **Runbook** cho 5 sự cố hay gặp nhất (mẫu bên dưới), để ở nơi ai cũng tìm được.
- [ ] `APP_DEBUG=false`, `LOG_LEVEL=info`, `TRUSTED_PROXIES` đúng, session cookie `secure`.
- [ ] **Deletion protection**: RDS, ALB (`protect_data = true`), và `prevent_destroy` cho tài nguyên chứa dữ liệu nếu muốn chắc chắn hơn.

### Ngày G

- [ ] Freeze merge vào `main` trong cửa sổ go-live.
- [ ] Deploy prd bằng pipeline (không thao tác tay), xem summary và dashboard.
- [ ] Đổi DNS, theo dõi 5xx / p95 / task count trong 1–2 giờ.
- [ ] Giữ nguyên hệ thống cũ (nếu có) ít nhất 1 tuần để rollback DNS.

### T+1 tuần

- [ ] Tăng lại TTL DNS (300–3600 giây).
- [ ] Xem Cost Explorer theo tag `Environment=prd`, đặt **AWS Budgets** cảnh báo khi vượt 120% dự kiến.
- [ ] Sửa ngưỡng alarm dựa trên số liệu thật (alarm kêu quá nhiều sẽ bị phớt lờ).

### Load test với k6

```javascript
// loadtest.js — chạy: k6 run -e BASE=https://app.stg.example.com -e API=https://api.stg.example.com loadtest.js
import http from 'k6/http';
import { check, sleep } from 'k6';

export const options = {
  stages: [
    { duration: '2m', target: 50 },   // tăng dần lên 50 user ảo
    { duration: '5m', target: 50 },   // giữ
    { duration: '2m', target: 200 },  // thử đỉnh -> quan sát auto scaling
    { duration: '3m', target: 200 },
    { duration: '1m', target: 0 },
  ],
  thresholds: {
    http_req_failed: ['rate<0.01'],     // < 1% lỗi
    http_req_duration: ['p(95)<800'],   // p95 < 800 ms
  },
};

export default function () {
  const home = http.get(`${__ENV.BASE}/`);
  check(home, { 'home 200': (r) => r.status === 200 });

  const search = http.get(`${__ENV.API}/api/products?q=shirt`);
  check(search, { 'search 200': (r) => r.status === 200 });

  sleep(1);
}
```

> ⚠️ **Cảnh báo:** Load test có thể bị WAF rate limit chặn (mặc định 2.000 request / 5 phút / IP). Hãy tạm nâng ngưỡng ở stg, hoặc thêm IP máy test vào allow list. Không load test prd khi chưa báo team. Load test vượt mức thông thường trên AWS không cần xin phép, nhưng DDoS simulation thì phải tuân theo chính sách *DDoS Simulation Testing*.

## Observability

### Log: mọi container ghi ra stdout/stderr

| Service | Log group | Nội dung |
|---|---|---|
| fe | `/ecs/demo-<env>-fe` | log của Next.js server |
| api | `/ecs/demo-<env>-api` (stream `nginx/...` và `php/...`) | access log nginx + log Laravel (`LOG_CHANNEL=stderr`) |
| worker / scheduler | `/ecs/demo-<env>-worker`, `-scheduler` | job đã xử lý / lỗi |
| migrate | `/ecs/demo-<env>-api-oneoff` | output `artisan migrate` |
| RDS | `/aws/rds/instance/demo-<env>-mysql/slowquery`, `/error` | query > 1 giây |

Truy vấn Logs Insights hay dùng:

```sql
-- Lỗi Laravel trong 1 giờ qua (log group /ecs/demo-prd-api, stream php)
fields @timestamp, @message
| filter @logStream like /^php/ and (@message like /production.ERROR/ or @message like /Exception/)
| sort @timestamp desc
| limit 100

-- Request chậm nhất qua nginx (cần log_format có $request_time)
fields @timestamp, @message
| filter @logStream like /^nginx/
| parse @message '"* * *" * * * "*" "*" *' as method, path, proto, status, bytes, ref, ua, xff, rt
| sort rt desc
| limit 20

-- Job lỗi của worker, gom theo tên job
fields @message
| filter @message like /FAILED/
| parse @message /(?<job>App\\Jobs\\[A-Za-z]+)/
| stats count(*) as fails by job
| sort fails desc
```

> 💡 **Mẹo:** Cấu hình Laravel ghi log dạng **JSON** (`'formatter' => Monolog\Formatter\JsonFormatter::class` trong channel `stderr`). Logs Insights tự tách field, nên truy vấn được `fields level, message, context.user_id` mà không cần `parse`.

### Dashboard

Mỗi môi trường một dashboard `demo-<env>`, gồm 4 hàng:

| Hàng | Widget |
|---|---|
| **Người dùng** | ALB request count; 4xx/5xx (`HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`); `TargetResponseTime` p50/p95/p99 tách theo target group fe/api |
| **Compute** | `CPUUtilization` / `MemoryUtilization` của 4 service; `RunningTaskCount` (Container Insights); `HealthyHostCount` theo target group |
| **Dữ liệu** | RDS: CPU, `DatabaseConnections`, `FreeStorageSpace`, `ReadLatency`/`WriteLatency` · Valkey: `EngineCPUUtilization`, `DatabaseMemoryUsagePercentage`, `Evictions` · OpenSearch: `ClusterStatus`, `JVMMemoryPressure`, `SearchLatency` |
| **Bất đồng bộ** | SQS `ApproximateNumberOfMessagesVisible`, `ApproximateAgeOfOldestMessage`, DLQ visible |

### Bộ alarm tối thiểu

| # | Alarm | Metric (namespace) | Ngưỡng gợi ý | Mức | Việc đầu tiên khi kêu |
|---|---|---|---|---|---|
| 1 | API 5xx | `HTTPCode_Target_5XX_Count` (AWS/ApplicationELB, TG api) | > 1% số request trong 5 phút (metric math) | 🔴 page | Xem log php; deploy gần nhất? → rollback |
| 2 | ALB 5xx | `HTTPCode_ELB_5XX_Count` | ≥ 10 / 5 phút | 🔴 page | Không có target healthy? → xem `HealthyHostCount`, sự kiện ECS |
| 3 | Độ trễ API | `TargetResponseTime` p95 (TG api) | > 1 giây trong 3 / 5 phút | 🟠 | DB chậm? Valkey eviction? Scale chưa kịp? |
| 4 | Target unhealthy | `UnHealthyHostCount` (từng TG) | ≥ 1 trong 5 phút | 🟠 | `aws ecs describe-services` → `events` |
| 5 | ECS CPU / Memory | `CPUUtilization`, `MemoryUtilization` (AWS/ECS) | > 85% trong 10 phút | 🟡 | Auto scaling đã chạm `max`? Memory leak? (exit 137) |
| 6 | RDS CPU | `CPUUtilization` (AWS/RDS) | > 80% trong 15 phút | 🟠 | Slow query log, Performance/Database Insights |
| 7 | RDS kết nối | `DatabaseConnections` | > 80% `max_connections` | 🟠 | Số task × pool vượt giới hạn? (xem [chương 03](03-du-lieu-cache-search.md)) |
| 8 | RDS ổ đĩa | `FreeStorageSpace` | < 10% dung lượng | 🔴 | Storage autoscaling đã chạm `max_allocated_storage`? |
| 9 | Valkey memory | `DatabaseMemoryUsagePercentage` (AWS/ElastiCache) | > 80% | 🟡 | Key không có TTL? Tăng node type |
| 10 | Valkey eviction | `Evictions` | > 0 liên tục 15 phút | 🟡 | Session bị đẩy ra → người dùng bị logout |
| 11 | OpenSearch red | `ClusterStatus.red` (AWS/ES) | max ≥ 1 trong 1 phút | 🔴 page | Shard primary mất → search lỗi; xem `_cluster/health` |
| 12 | OpenSearch yellow | `ClusterStatus.yellow` | max ≥ 1 trong 15 phút (chỉ với ≥ 2 node) | 🟡 | Replica chưa phân bổ |
| 13 | OpenSearch JVM | `JVMMemoryPressure` | max ≥ 85% trong 15 phút | 🟠 | Query/aggregation nặng; tăng instance |
| 14 | OpenSearch ổ đĩa | `FreeStorageSpace` | < 25% dung lượng (tính theo MB) | 🟠 | Dưới ~5% thì domain **chặn ghi** (`ClusterIndexWritesBlocked`) |
| 15 | SQS tồn đọng | `ApproximateAgeOfOldestMessage` (AWS/SQS) | > 300 giây | 🟠 | Worker chết / thiếu task → scale worker |
| 16 | DLQ có message | `ApproximateNumberOfMessagesVisible` (DLQ) | > 0 | 🟡 | Job lỗi quá `maxReceiveCount` → đọc log, sửa, redrive |

(Ngưỡng là điểm khởi đầu, chỉnh lại sau 1–2 tuần chạy thật. 🔴 = gọi người trực ngay, 🟠 = trong giờ làm việc, 🟡 = xem hằng ngày.)

Ví dụ Terraform cho alarm 1 (5xx theo tỉ lệ) và alarm 16:

```hcl
resource "aws_sns_topic" "alerts" {
  name = "demo-prd-alerts"
}

resource "aws_cloudwatch_metric_alarm" "api_5xx_rate" {
  alarm_name          = "demo-prd-api-5xx-rate"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 1 # %
  evaluation_periods  = 3
  datapoints_to_alarm = 2
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "rate"
    expression  = "IF(req > 50, 100 * err / req, 0)" # bỏ qua khi traffic quá thấp
    label       = "5xx %"
    return_data = true
  }

  metric_query {
    id = "err"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = module.stack.alb_arn_suffix   # output có sẵn của stack
        TargetGroup  = module.stack.api_target_group_arn_suffix
      }
    }
  }

  metric_query {
    id = "req"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      period      = 300
      stat        = "Sum"
      dimensions = {
        LoadBalancer = module.stack.alb_arn_suffix
        TargetGroup  = module.stack.api_target_group_arn_suffix
      }
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "dlq_not_empty" {
  alarm_name          = "demo-prd-jobs-dlq-not-empty"
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = "demo-prd-jobs-dlq" }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = [aws_sns_topic.alerts.arn]
}
```

Đoạn trên đặt trong `envs/prd/` (dùng output `alb_arn_suffix`, `api_target_group_arn_suffix` của `stack`). Nếu muốn mọi môi trường đều có alarm, chuyển nó vào `stack/alarms.tf` và thay `module.stack.` bằng `module.alb.`.

> 💡 **Mẹo:** Muốn gom các alarm "đau" thành một cảnh báo duy nhất, dùng **Composite alarm** (`ALARM(api_5xx_rate) OR ALARM(alb_5xx)`), để người trực không bị gọi 5 lần cho cùng một sự cố. Còn alarm 5xx/latency có thể nối vào `deploymentAlarms` của ECS service để rollback tự động khi deploy làm tăng lỗi.

### Runbook mẫu

```markdown
## API 5xx tăng (alarm demo-prd-api-5xx-rate)

1. Có deploy trong 30 phút gần đây? (GitHub Actions → Deploy)
   → Có: rollback ngay (Run workflow, sha trước, run_migration=false). Điều tra sau.
2. Logs Insights /ecs/demo-prd-api: lỗi gì nhiều nhất?
   - SQLSTATE[HY000] [1040] Too many connections → alarm RDS connections; giảm pool / tăng instance
   - Connection refused tới Valkey/OpenSearch → kiểm tra trạng thái dịch vụ, SG
3. ECS service events: task bị kill (exit 137 = hết memory)? → tăng memory, xem memory leak
4. Ghi lại timeline vào kênh #incident; viết postmortem trong 48h.
```

## Chi phí theo môi trường

Ước tính cho Tokyo, chạy 24/7, traffic nhỏ đến trung bình (cập nhật: 12/2026). Dùng [AWS Pricing Calculator](https://calculator.aws/) để có số cho trường hợp của bạn.

| Hạng mục | dev | stg | prd |
|---|---|---|---|
| Fargate | ~25 (Spot cho fe/api/worker) | ~80 | ~190 (baseline 2 task mỗi service) – 450 khi scale |
| ALB (+ LCU) | ~22 | ~25 | ~35 |
| NAT Gateway (+ data) | 0 | ~50 (1 NAT) | ~120 (2 NAT) |
| Public IPv4 (task, ALB) | ~22 (task có IP public) | ~8 | ~12 |
| RDS MySQL | ~23 (t4g.micro) | ~45 (t4g.small) | ~360 (m7g.large **Multi-AZ** + 100 GB) |
| ElastiCache Valkey | ~12 | ~24 | ~235 (m7g.large × 2) |
| OpenSearch | ~43 (t3.small) | ~85 (t3.medium) | ~305 (m7g.large × 2 + 100 GB) |
| WAF + CloudFront | 0 | ~12 | ~40 |
| CloudWatch (log, alarm, Container Insights) | ~5 | ~10 | ~40 |
| Secrets, KMS, SQS, S3, ECR | ~3 | ~5 | ~15 |
| **Tổng / tháng (USD)** | **~155** (≈ 5/ngày) | **~345** | **~1.350** |

Ba khoản lớn nhất và cách giảm:

| Khoản | Vì sao đắt | Cách giảm |
|---|---|---|
| **RDS Multi-AZ** | Trả tiền 2 instance, standby không phục vụ đọc | Đây là cái giá của HA, nên giữ ở prd. Giảm bằng **Reserved Instance 1 năm** (~30–40%) hoặc Database Savings Plans; chọn Graviton (`m7g`) |
| **OpenSearch** | Bật 24/7, tối thiểu 2 node ở prd, không tắt tạm được | Reserved Instance; xem lại có thật cần không (search đơn giản thì MySQL `FULLTEXT` có thể đủ); **OpenSearch Serverless** chỉ rẻ hơn khi workload rất thất thường (có mức OCU tối thiểu) |
| **NAT Gateway** | 0.062 USD/giờ mỗi cái + 0.062 USD/GB dữ liệu đi qua | **VPC endpoints**: Gateway endpoint cho S3 (miễn phí); interface endpoint cho ECR, Logs, Secrets Manager, SQS (~8 USD/tháng/AZ mỗi endpoint, chỉ đáng khi lượng data qua NAT lớn) |

> 💡 **Mẹo:** Gắn tag `Environment` cho mọi tài nguyên (provider `default_tags` đã làm). Sau đó vào **Billing → Cost allocation tags** để kích hoạt tag này, rồi xem Cost Explorer group by `Environment`. Tag chỉ xuất hiện trong báo cáo kể từ lúc kích hoạt, không áp dụng ngược về trước.

### Cắt chi phí dev

| Cách | Tiết kiệm | Làm thế nào |
|---|---|---|
| Không NAT (đã làm) | ~45 USD/tháng | `enable_nat_gateway = false`, task ở public subnet |
| Fargate Spot (đã làm) | ~70% Fargate | `use_fargate_spot = true` (scheduler vẫn On-Demand) |
| Tắt ECS ngoài giờ | ~65% Fargate còn lại | EventBridge Scheduler: 20:00 đặt `desiredCount=0`, 08:00 đặt lại 1 (ví dụ bên dưới) |
| Dừng RDS ngoài giờ | ~65% tiền instance | Scheduler gọi `rds:stopDBInstance` / `startDBInstance`. ⚠️ RDS tự bật lại sau 7 ngày |
| Graviton | ~20% | `cpu_architecture = "ARM64"`, build image `linux/arm64`, dùng `t4g`/`m7g` |
| Dựng khi cần | 100% ngoài giờ học | `terraform apply` → học → `terraform destroy`. OpenSearch không dừng được, đây là cách duy nhất để không trả tiền nó |

```hcl
# Tắt 4 service dev lúc 20:00 JST, bật lại 08:00 JST các ngày trong tuần
data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "scheduler" {
  name               = "demo-dev-office-hours"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
}

resource "aws_iam_role_policy" "scheduler" {
  role = aws_iam_role.scheduler.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["ecs:UpdateService"]
      Resource = "arn:aws:ecs:ap-northeast-1:*:service/demo-dev-cluster/*"
    }]
  })
}

locals {
  dev_services = ["demo-dev-fe", "demo-dev-api", "demo-dev-worker", "demo-dev-scheduler"]
  office_hours = {
    stop  = { cron = "cron(0 20 ? * MON-FRI *)", count = 0 }
    start = { cron = "cron(0 8 ? * MON-FRI *)", count = 1 }
  }
}

resource "aws_scheduler_schedule" "ecs" {
  for_each = {
    for pair in setproduct(local.dev_services, keys(local.office_hours)) :
    "${pair[0]}-${pair[1]}" => { service = pair[0], action = pair[1] }
  }

  name                         = each.key
  schedule_expression          = local.office_hours[each.value.action].cron
  schedule_expression_timezone = "Asia/Tokyo"
  flexible_time_window {
    mode = "OFF"
  }

  # "Universal target": gọi thẳng API ECS UpdateService, không cần Lambda
  target {
    arn      = "arn:aws:scheduler:::aws-sdk:ecs:updateService"
    role_arn = aws_iam_role.scheduler.arn
    input = jsonencode({
      Cluster      = "demo-dev-cluster"
      Service      = each.value.service
      DesiredCount = local.office_hours[each.value.action].count
    })
  }
}
```

Service có `ignore_changes = [desired_count]` nên lịch này không làm `terraform plan` báo thay đổi.

## Dỡ hệ thống

Với Terraform: `terraform destroy` theo thứ tự **prd → stg → dev** (dev giữ ECR dùng chung). Với stg/prd, trước tiên đặt `protect_data = false` rồi `apply`.

Nếu phải xoá tay (hoặc Terraform kẹt giữa chừng), làm theo thứ tự này để tránh lỗi phụ thuộc:

```mermaid
flowchart TB
    A[1. ECS services<br/>desired 0 → delete] --> B[2. Task definitions<br/>deregister]
    B --> C[3. CloudFront<br/>disable → chờ → delete]
    C --> D[4. WAF association → Web ACL]
    D --> E[5. ALB → target groups]
    E --> F[6. RDS: final snapshot?<br/>ElastiCache · OpenSearch]
    F --> G[7. SQS · S3 uploads<br/>xoá object + version trước]
    G --> H[8. VPC endpoints → NAT Gateway<br/>→ release Elastic IP]
    H --> I[9. Security groups → subnets → IGW → VPC]
    I --> J[10. ECR · Secrets Manager<br/>--force-delete-without-recovery · SSM parameters<br/>· log groups · SNS · state bucket sau cùng]
```

Sau khi xoá, kiểm tra 3 thứ:

- **Cost Explorer** ngày hôm sau: chi phí theo tag `Project=demo` phải về 0.
- **Elastic IP** chưa gắn vào đâu: vẫn bị tính tiền IPv4.
- **Snapshot** RDS / OpenSearch thủ công: tính tiền lưu trữ đến khi bị xoá.

## Ghi nhớ cho kỳ thi

- Alarm trên `ApproximateAgeOfOldestMessage` hoặc độ sâu queue → scale worker (target tracking theo *backlog per task*). DLQ > 0 → điều tra, rồi dùng **redrive** để đưa message về queue nguồn.
- OpenSearch: `ClusterStatus.red` nghĩa là mất primary shard. `JVMMemoryPressure` cao kéo dài nghĩa là cần instance lớn hơn. Ổ đĩa sắp đầy thì domain **chặn ghi**.
- RDS `stop` tối đa 7 ngày rồi tự bật lại. OpenSearch domain không stop được.
- **Composite alarm** giảm nhiễu. `treat_missing_data = notBreaching` cho các metric thưa (5xx).
- Chi phí: Savings Plans / Reserved Instance cho phần chạy 24/7, Spot cho phần chịu được gián đoạn, VPC endpoint thay NAT cho S3 và DynamoDB (gateway endpoint miễn phí).

## Câu hỏi ôn tập

**1.** Alarm `ApproximateAgeOfOldestMessage > 300s` của `demo-prd-jobs` đang kêu, nhưng CPU của worker chỉ 10%. Nguyên nhân có thể là gì?

<details><summary>Đáp án</summary>

CPU thấp mà queue tồn đọng nghĩa là worker **không lấy** được job, không phải xử lý chậm. Kiểm tra theo thứ tự:

1. Task worker có đang chạy không (`runningCount`)? Có bị crash loop không?
2. Worker có lắng nghe đúng queue không (`SQS_QUEUE`, `SQS_PREFIX` trong Parameter Store)?
3. Task role có quyền `sqs:ReceiveMessage` không?
4. Job có bị treo do chờ I/O (API ngoài timeout, lock DB)?

Không nên scale theo CPU cho worker. Hãy scale theo **backlog per task** (`ApproximateNumberOfMessagesVisible / RunningTaskCount`).
</details>

**2.** Hoá đơn dev vẫn khoảng 3 USD/ngày dù đã đặt mọi ECS service về 0 vào ban đêm và dừng RDS. Khoản nào còn lại?

<details><summary>Đáp án</summary>

Các tài nguyên tính theo giờ không phụ thuộc task:

- **OpenSearch** (~1,4 USD/ngày với t3.small, không dừng được)
- **ElastiCache** (~0,4)
- **ALB** (~0,6)
- **Public IPv4** của ALB
- Storage của RDS (vẫn tính khi đã stop)

Muốn về gần 0 thì phải `terraform destroy` (hoặc destroy riêng các module đó) khi không dùng.
</details>

**3.** Vì sao alarm 5xx nên tính theo **tỉ lệ** (metric math) thay vì số tuyệt đối, và vì sao có điều kiện `req > 50`?

<details><summary>Đáp án</summary>

Số tuyệt đối thay đổi theo traffic. 20 lỗi trong 5 phút là thảm hoạ nếu chỉ có 25 request, nhưng chỉ là nhiễu khi có 200.000 request. Tỉ lệ phản ánh đúng trải nghiệm người dùng. Điều kiện `req > 50` tránh báo động giả lúc nửa đêm: 1 lỗi trên 2 request đã là 50%.
</details>

**4.** Sau go-live, `Evictions` của Valkey tăng đều và người dùng phàn nàn hay bị đăng xuất. Giải thích mối liên hệ và nêu 2 cách xử lý.

<details><summary>Đáp án</summary>

Session lưu trong Valkey (`SESSION_DRIVER=redis`). Khi hết bộ nhớ, Valkey đẩy key ra theo `maxmemory-policy`, kể cả key session, nên người dùng mất session và bị logout.

Cách xử lý:

1. Tăng node type, hoặc bật cluster mode để chia dữ liệu.
2. Đặt TTL hợp lý cho cache.
3. Tách cache và session ra 2 database / 2 cluster, để cache có thể bị đẩy ra mà không ảnh hưởng session.
4. Kiểm tra code có ghi key không TTL không.
</details>
