# CloudWatch: logs, metrics, alarms

> **Mục tiêu:**
> - Nắm 4 trụ quan sát hệ thống trên AWS: **metrics, logs, traces, alarms**
> - Đẩy custom metric, viết truy vấn **Logs Insights** cho ECS và ALB
> - Tạo alarm ALB 5xx → SNS → email / Slack (Amazon Q Developer in chat applications)
> - Bật Container Insights, dựng dashboard, biết khi nào dùng X-Ray / ADOT
>
> **Liên quan chứng chỉ:** SOA (rất nhiều), DVA, DOP, SAA
> **Chi phí lab:** gần như 0 trong Free Tier (10 custom metric, 10 alarm, 5 GB log ingest/tháng); Container Insights tính phí theo metric (cập nhật: 12/2026)

## Khái niệm

### Bản đồ dịch vụ

| Thành phần | Dùng để | Ví dụ |
|---|---|---|
| **Metrics** | Chuỗi số theo thời gian | `CPUUtilization`, `HTTPCode_Target_5XX_Count`, `RequestCount` |
| **Logs** (Log group → Log stream → Log event) | Lưu, tìm kiếm log | `/ecs/demo-prd-web`, `/aws/lambda/xxx` |
| **Logs Insights** | Truy vấn log bằng ngôn ngữ riêng | Top 10 URL lỗi 5xx |
| **Metric filter** | Biến log thành metric | Đếm dòng `ERROR` → metric `AppErrors` |
| **Alarms** | So sánh metric với ngưỡng → hành động | 5xx > 10 trong 5 phút → SNS |
| **Dashboards** | Biểu đồ tổng hợp | Màn hình trực ca |
| **Container Insights** | Metric chi tiết cho ECS/EKS (task, container) | CPU/memory theo task |
| **Application Signals / X-Ray** | Trace phân tán, SLO | Request chậm ở service nào |
| **Synthetics** (canary) | Script giả lập user kiểm tra endpoint định kỳ | Login mỗi 5 phút |
| **RUM** | Đo trải nghiệm trên trình duyệt thật | Thời gian tải trang |

### Metric: namespace, dimension, period, statistic

- **Namespace:** nhóm metric — `AWS/EC2`, `AWS/ApplicationELB`, `AWS/ECS`, hoặc tự đặt `Demo/App`.
- **Dimension:** cặp key=value xác định chuỗi số — `LoadBalancer=app/demo-prd-alb/abc123`, `ServiceName=demo-prd-web`.
- **Period:** khoảng gom dữ liệu (60s, 300s…). EC2 *basic monitoring* = 5 phút; *detailed monitoring* = 1 phút (tính phí).
- **Statistic:** `Average`, `Sum`, `Minimum`, `Maximum`, `SampleCount`, percentile `p99`.
- **High-resolution metric:** tới 1 giây (chỉ custom metric).
- **Retention:** dữ liệu 1 phút giữ 15 ngày, 5 phút giữ 63 ngày, 1 giờ giữ 15 tháng.

> 📝 **Thi:** EC2 **không** có sẵn metric **memory** và **disk usage** — phải cài **CloudWatch Agent**. Đây là câu hỏi kinh điển của SOA/SAA.

### Metric quan trọng theo dịch vụ

| Dịch vụ | Metric nên alarm |
|---|---|
| ALB | `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `TargetResponseTime` (p95/p99), `UnHealthyHostCount` |
| ECS service | `CPUUtilization`, `MemoryUtilization`, `RunningTaskCount` (Container Insights) |
| RDS | `CPUUtilization`, `FreeStorageSpace`, `DatabaseConnections`, `FreeableMemory`, `ReplicaLag` |
| EC2 | `StatusCheckFailed`, `CPUUtilization`, (agent) `mem_used_percent`, `disk_used_percent` |
| Lambda | `Errors`, `Throttles`, `Duration`, `ConcurrentExecutions` |
| SQS | `ApproximateAgeOfOldestMessage`, `ApproximateNumberOfMessagesVisible` |

### Alarm

- Trạng thái: `OK`, `ALARM`, `INSUFFICIENT_DATA`.
- **Evaluation:** `M of N` datapoints vượt ngưỡng (ví dụ 3 trong 5 phút) — giảm báo động giả.
- **Treat missing data:** `notBreaching` / `breaching` / `ignore` / `missing` — quan trọng với metric chỉ có khi có lỗi (5xx).
- **Action:** SNS, Auto Scaling, EC2 action (stop/reboot/recover), Systems Manager OpsItem/Incident.
- **Composite alarm:** kết hợp nhiều alarm bằng AND/OR — giảm "bão" thông báo.
- **Anomaly detection:** ngưỡng động học từ lịch sử.

## Sơ đồ

```mermaid
flowchart LR
    subgraph Sources
      ALB[ALB] -->|metrics| CW
      ECS[ECS tasks<br/>awslogs driver] -->|logs| LG[(Log group<br/>/ecs/demo-prd-web)]
      APP[App code<br/>EMF / PutMetricData] -->|custom metrics| CW
      EC2[EC2 + CloudWatch Agent] -->|mem, disk, logs| CW
    end
    LG -->|metric filter| CW[(CloudWatch Metrics)]
    LG --> LI[Logs Insights]
    CW --> AL{Alarm}
    AL -->|ALARM / OK| SNS[SNS topic<br/>demo-prd-alerts]
    SNS --> MAIL[Email]
    SNS --> QD[Amazon Q Developer<br/>in chat apps] --> SL[Slack / Teams]
    AL --> ASG[Auto Scaling]
    CW --> DB[Dashboard]
```

## Thực hành

### 1. Log của ECS

Task definition (đã có ở chương 6) gửi stdout/stderr lên CloudWatch Logs bằng driver `awslogs`:

```json
"logConfiguration": {
  "logDriver": "awslogs",
  "options": {
    "awslogs-group": "/ecs/demo-prd-web",
    "awslogs-region": "ap-northeast-1",
    "awslogs-stream-prefix": "web",
    "mode": "non-blocking",
    "max-buffer-size": "25m"
  }
}
```

> 💡 **Mẹo:** App nên log dạng **JSON một dòng** — Logs Insights tự tách field, truy vấn dễ hơn nhiều:
> ```json
> {"level":"error","msg":"db timeout","path":"/orders","status":500,"duration_ms":3012,"request_id":"abc"}
> ```

Đặt **retention** cho log group (mặc định là *Never expire* → tiền tăng mãi):

```bash
aws logs put-retention-policy --log-group-name /ecs/demo-prd-web --retention-in-days 30
```

Xem log realtime từ terminal:

```bash
aws logs tail /ecs/demo-prd-web --follow --since 10m
aws logs tail /ecs/demo-prd-web --follow --filter-pattern '{ $.level = "error" }'
```

### 2. Logs Insights — truy vấn mẫu

Console → **CloudWatch → Logs → Logs Insights** → chọn log group → dán truy vấn.

**Lỗi gần nhất của app (log JSON):**

```
fields @timestamp, level, msg, path, status, request_id
| filter level = "error"
| sort @timestamp desc
| limit 50
```

**Số lỗi theo 5 phút:**

```
filter level = "error"
| stats count(*) as errors by bin(5m)
```

**Endpoint chậm nhất (p95):**

```
filter ispresent(duration_ms)
| stats count(*) as req, avg(duration_ms) as avg_ms, pct(duration_ms, 95) as p95_ms by path
| sort p95_ms desc
| limit 10
```

**Task ECS bị dừng / crash (log không phải JSON):**

```
fields @timestamp, @logStream, @message
| filter @message like /(?i)(exception|fatal|unhandled|out of memory)/
| sort @timestamp desc
```

**ALB access log** được ghi ra **S3** (bật trong *Load balancer → Attributes → Access logs*), không vào CloudWatch Logs. Truy vấn bằng **Athena** (tạo bảng `alb_logs` theo mẫu trong tài liệu ALB):

```sql
SELECT elb_status_code, request_url, count(*) AS cnt
FROM alb_logs
WHERE day = '2026/12/28' AND elb_status_code >= 500
GROUP BY 1, 2
ORDER BY cnt DESC
LIMIT 20;
```

> 💡 **Mẹo:** Lưu truy vấn hay dùng bằng **Save** → có trong *Queries* cho cả team. Logs Insights hiện hỗ trợ cả ngôn ngữ **OpenSearch PPL** và **SQL** bên cạnh cú pháp gốc (cập nhật: 12/2026).

### 3. Custom metric

**Cách 1 — CLI / SDK `PutMetricData`:**

```bash
aws cloudwatch put-metric-data \
  --namespace Demo/App \
  --metric-name OrdersCreated \
  --dimensions Env=prd \
  --value 1 --unit Count
```

**Cách 2 — Embedded Metric Format (EMF):** chỉ cần in một dòng JSON ra stdout, CloudWatch tự tạo metric từ log — không tốn API call, rất hợp với ECS/Lambda:

```javascript
function emitMetric(name, value, unit = "Count") {
  console.log(JSON.stringify({
    _aws: {
      Timestamp: Date.now(),
      CloudWatchMetrics: [{
        Namespace: "Demo/App",
        Dimensions: [["Env"]],
        Metrics: [{ Name: name, Unit: unit }],
      }],
    },
    Env: process.env.APP_ENV || "dev",
    [name]: value,
  }));
}

emitMetric("OrdersCreated", 1);
emitMetric("CheckoutLatency", 245, "Milliseconds");
```

**Cách 3 — Metric filter** từ log có sẵn:

```bash
aws logs put-metric-filter \
  --log-group-name /ecs/demo-prd-web \
  --filter-name app-errors \
  --filter-pattern '{ $.level = "error" }' \
  --metric-transformations metricName=AppErrors,metricNamespace=Demo/App,metricValue=1,defaultValue=0
```

### 4. Alarm ALB 5xx → SNS → Email / Slack

**Console:**

1. **SNS → Topics → Create topic** → Standard → tên `demo-prd-alerts`.
2. **Create subscription** → Protocol `Email` → nhập email → mở mail bấm **Confirm subscription**.
3. **CloudWatch → Alarms → Create alarm → Select metric** → `ApplicationELB → Per AppELB Metrics` → chọn `HTTPCode_Target_5XX_Count` của `demo-prd-alb`.
4. Statistic `Sum`, Period `1 minute`; Threshold `Greater than 10`; **Datapoints to alarm** `3 out of 5`; **Missing data** `Treat as good (not breaching)`.
5. Notification: *In alarm* → `demo-prd-alerts`; thêm *OK* → cùng topic (để biết khi đã hồi phục).
6. Tên `demo-prd-alb-5xx` → **Create alarm**.

**Terraform:**

```hcl
resource "aws_sns_topic" "alerts" {
  name = "demo-prd-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email # cần bấm xác nhận trong email
}

resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  alarm_name          = "demo-prd-alb-5xx"
  alarm_description   = "Target trả về >10 lỗi 5xx/phút trong 3/5 phút"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "HTTPCode_Target_5XX_Count"
  dimensions          = { LoadBalancer = aws_lb.this.arn_suffix }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  threshold           = 10
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]
  ok_actions          = [aws_sns_topic.alerts.arn]
}

# Tỷ lệ lỗi thay vì số tuyệt đối: metric math
resource "aws_cloudwatch_metric_alarm" "alb_5xx_rate" {
  alarm_name          = "demo-prd-alb-5xx-rate"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 5 # %
  evaluation_periods  = 5
  datapoints_to_alarm = 3
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alerts.arn]

  metric_query {
    id          = "rate"
    expression  = "IF(req > 0, 100 * err / req, 0)"
    label       = "5xx %"
    return_data = true
  }
  metric_query {
    id = "err"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = aws_lb.this.arn_suffix }
      stat        = "Sum"
      period      = 60
    }
  }
  metric_query {
    id = "req"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "RequestCount"
      dimensions  = { LoadBalancer = aws_lb.this.arn_suffix }
      stat        = "Sum"
      period      = 60
    }
  }
}
```

**Đẩy sang Slack:** dùng **Amazon Q Developer in chat applications** (tên cũ: *AWS Chatbot*, đổi tên 02/2025):

1. Console → **Amazon Q Developer in chat applications** → **Configure new client** → **Slack** → đăng nhập workspace, cho phép.
2. **Configure new channel** → chọn channel `#alerts` (channel private phải `/invite @Amazon Q` trước).
3. **Channel role:** tạo role mới với policy *Notification permissions* (chỉ đọc).
4. **Notifications → SNS topics:** chọn `demo-prd-alerts` → **Save**.
5. Test: `aws cloudwatch set-alarm-state --alarm-name demo-prd-alb-5xx --state-value ALARM --state-reason "test"`.

Terraform tương ứng dùng resource `aws_chatbot_slack_channel_configuration` (tên resource vẫn giữ chữ *chatbot*).

### 5. Container Insights cho ECS

```hcl
resource "aws_ecs_cluster" "this" {
  name = "demo-prd-cluster"
  setting {
    name  = "containerInsights"
    value = "enhanced" # "enabled" = bản thường; "enhanced" = thêm metric mức task/container
  }
}
```

Sau vài phút: **CloudWatch → Insights → Container Insights** → xem CPU/memory theo cluster, service, task; số task restart; network.

### 6. Dashboard

```hcl
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "demo-prd"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric", x = 0, y = 0, width = 12, height = 6
        properties = {
          title  = "ALB requests & 5xx"
          region = "ap-northeast-1"
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", aws_lb.this.arn_suffix],
            [".", "HTTPCode_Target_5XX_Count", ".", "."],
          ]
        }
      },
      {
        type = "metric", x = 12, y = 0, width = 12, height = 6
        properties = {
          title  = "ECS CPU / Memory"
          region = "ap-northeast-1"
          stat   = "Average"
          period = 60
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ClusterName", "demo-prd-cluster", "ServiceName", "demo-prd-web"],
            [".", "MemoryUtilization", ".", ".", ".", "."],
          ]
        }
      },
      {
        type = "alarm", x = 0, y = 6, width = 24, height = 3
        properties = {
          title  = "Alarms"
          alarms = [aws_cloudwatch_metric_alarm.alb_5xx.arn]
        }
      }
    ]
  })
}
```

### 7. CloudWatch Agent trên EC2 (memory, disk, log file)

```bash
sudo dnf install -y amazon-cloudwatch-agent
sudo tee /opt/aws/amazon-cloudwatch-agent/etc/config.json >/dev/null <<'JSON'
{
  "metrics": {
    "namespace": "CWAgent",
    "append_dimensions": { "InstanceId": "${aws:InstanceId}" },
    "metrics_collected": {
      "mem":  { "measurement": ["mem_used_percent"] },
      "disk": { "measurement": ["used_percent"], "resources": ["/"] }
    }
  },
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          { "file_path": "/var/log/nginx/error.log", "log_group_name": "/ec2/demo-web/nginx-error", "retention_in_days": 30 }
        ]
      }
    }
  }
}
JSON
sudo /opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -s -c file:/opt/aws/amazon-cloudwatch-agent/etc/config.json
```

Instance role cần managed policy `CloudWatchAgentServerPolicy`. Với nhiều máy, lưu config trong **SSM Parameter Store** và cài hàng loạt qua **Systems Manager Run Command** ([chương 4.5](../04-ec2/05-ssm.md)).

### 8. Tracing: X-Ray, ADOT, Application Signals

- **X-Ray:** theo dõi một request đi qua ALB → ECS → RDS/DynamoDB/HTTP ngoài, hiển thị *service map* và thời gian từng đoạn.
- **ADOT (AWS Distro for OpenTelemetry):** SDK/collector chuẩn OpenTelemetry, gửi trace tới X-Ray (hoặc nơi khác). Hướng mới nên dùng OpenTelemetry thay vì X-Ray SDK cũ.
- **Application Signals:** tự dựng dashboard RED (Rate/Error/Duration) và **SLO** cho service từ dữ liệu OpenTelemetry.

Trên ECS: thêm sidecar container `aws-otel-collector` (hoặc CloudWatch Agent) trong task definition, app dùng OpenTelemetry SDK auto-instrumentation cho Node.js:

```bash
npm install @opentelemetry/auto-instrumentations-node
# chạy app
node --require @opentelemetry/auto-instrumentations-node/register server.js
```

## Kiểm tra kết quả

```bash
# Alarm đang ở trạng thái nào
aws cloudwatch describe-alarms --alarm-name-prefix demo-prd \
  --query 'MetricAlarms[].{name:AlarmName,state:StateValue}' --output table

# Giả lập alarm để kiểm tra luồng thông báo
aws cloudwatch set-alarm-state --alarm-name demo-prd-alb-5xx \
  --state-value ALARM --state-reason "Test notification"

# Lấy số liệu metric
aws cloudwatch get-metric-statistics --namespace AWS/ApplicationELB \
  --metric-name RequestCount --dimensions Name=LoadBalancer,Value=app/demo-prd-alb/abc123 \
  --start-time "$(date -u -v-1H +%FT%TZ)" --end-time "$(date -u +%FT%TZ)" \
  --period 300 --statistics Sum
```

Email và Slack nhận thông báo `ALARM`, vài phút sau nhận `OK` (alarm tự đánh giá lại).

## Dọn dẹp tài nguyên

- Xoá alarm, dashboard, SNS topic (hoặc `terraform destroy`).
- Xoá log group không dùng; đặt retention cho log group còn lại.
- Tắt Container Insights nếu không cần: `aws ecs update-cluster-settings --cluster demo-prd-cluster --settings name=containerInsights,value=disabled`.

## Ghi nhớ cho kỳ thi

- Memory/disk của EC2 → **CloudWatch Agent**. Log file trên EC2 → **CloudWatch Agent** (agent cũ *awslogs* đã lỗi thời).
- Log → metric: **metric filter**. Log realtime sang nơi khác: **subscription filter** → Kinesis Data Streams / Firehose / Lambda / OpenSearch.
- Xuất log sang S3: `CreateExportTask` (không realtime) hoặc subscription → Firehose → S3.
- **CloudTrail** = ai gọi API gì (audit); **CloudWatch** = hiệu năng/log ứng dụng; **Config** = cấu hình tài nguyên thay đổi ra sao.
- EC2 tự hồi phục khi lỗi phần cứng: alarm `StatusCheckFailed_System` + action **recover**.
- Giảm báo động giả: `M out of N`, composite alarm, anomaly detection.
- Log nhạy cảm: mã hoá log group bằng **KMS**, *data protection policy* để che dữ liệu cá nhân trong log.
- Cross-account observability: CloudWatch **cross-account observability** (monitoring account / source accounts).

## Câu hỏi ôn tập

**1.** Cần cảnh báo khi RAM của EC2 vượt 85%. Metric `MemoryUtilization` không có trong `AWS/EC2`. Làm gì?

<details><summary>Đáp án</summary>

Cài CloudWatch Agent (cấu hình `mem_used_percent`), gắn role có `CloudWatchAgentServerPolicy`, rồi tạo alarm trên metric trong namespace `CWAgent`.
</details>

**2.** Ứng dụng ghi log chứa chữ `PaymentFailed`. Muốn alarm khi có hơn 5 lần trong 5 phút. Cách ít công nhất?

<details><summary>Đáp án</summary>

Tạo **metric filter** trên log group với pattern `PaymentFailed`, sinh metric custom, rồi tạo CloudWatch alarm trên metric đó (Sum, period 5 phút, threshold 5).
</details>

**3.** Alarm 5xx liên tục ở trạng thái `INSUFFICIENT_DATA` vào ban đêm khi không có lỗi. Sửa thế nào?

<details><summary>Đáp án</summary>

Metric 5xx không có datapoint khi không có lỗi. Đặt `treat_missing_data = notBreaching` để coi thiếu dữ liệu là bình thường.
</details>

**4.** Team muốn nhận cảnh báo CloudWatch trong Slack và chạy vài lệnh đọc trạng thái ngay trong channel. Dùng dịch vụ nào?

<details><summary>Đáp án</summary>

Alarm → SNS topic → **Amazon Q Developer in chat applications** (trước đây là AWS Chatbot) cấu hình Slack channel với role chỉ đọc.
</details>

**5.** Cần gửi toàn bộ log ứng dụng realtime sang OpenSearch để tìm kiếm. Dùng gì?

<details><summary>Đáp án</summary>

**Subscription filter** trên log group → Amazon OpenSearch Service (trực tiếp hoặc qua Kinesis Data Firehose).
</details>
