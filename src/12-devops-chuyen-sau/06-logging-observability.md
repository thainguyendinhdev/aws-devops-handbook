# Logging tập trung & Observability

> **Mục tiêu:**
> - Thiết kế **logging tập trung**: log ứng dụng, log hạ tầng (ALB, CloudFront, VPC Flow Logs, WAF), log nhiều account
> - Truy vấn log trên S3 bằng **Athena** (partition projection) và trong CloudWatch bằng **Logs Insights**
> - Hiểu đủ 3 trụ cột **logs – metrics – traces**: EMF, OpenTelemetry (ADOT), X-Ray, Managed Prometheus, Managed Grafana, Application Signals
> - Đặt **SLI/SLO/error budget** và tránh các bẫy chi phí observability
>
> **Liên quan chứng chỉ:** SOA, DOP, SAA, ANS
> **Chi phí lab:** CloudWatch Logs ingest ~0.76 USD/GB Standard, ~0.38 USD/GB Infrequent Access (Tokyo); Athena 5 USD/TB dữ liệu quét; S3 Standard ~0.025 USD/GB-tháng (cập nhật: 12/2026)

Chương [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md) đã đi qua metric, alarm, Logs Insights, dashboard cho **một** ứng dụng. Chương này nhìn ở mức **hệ thống / công ty**: log đổ về đâu, giữ bao lâu, truy vấn thế nào khi có sự cố lúc 2 giờ sáng, và chi bao nhiêu tiền cho nó là hợp lý.

## Khái niệm

### Ba trụ cột observability

```mermaid
flowchart LR
    subgraph APP[Ứng dụng & hạ tầng]
      A1[ECS / EC2 / Lambda]
      A2[ALB / CloudFront / WAF]
      A3[VPC / RDS]
    end
    subgraph P[3 trụ cột]
      L[📜 Logs<br/>chuyện gì đã xảy ra<br/>chi tiết từng sự kiện]
      M[📈 Metrics<br/>bao nhiêu, nhanh hay chậm<br/>số tổng hợp theo thời gian]
      T[🧵 Traces<br/>request đi qua đâu<br/>chậm ở bước nào]
    end
    A1 --> L
    A1 --> M
    A1 --> T
    A2 --> L
    A2 --> M
    A3 --> L
    A3 --> M
    L --> Q[Điều tra sự cố]
    M --> AL[Alarm / SLO]
    T --> Q
    AL --> Q
```

| Trụ cột | Câu hỏi trả lời | Dịch vụ AWS | Chuẩn mở |
|---|---|---|---|
| **Logs** | "Request `abc123` lỗi gì?" | CloudWatch Logs, S3 + Athena, OpenSearch | — |
| **Metrics** | "Tỉ lệ 5xx 5 phút qua bao nhiêu? p95 latency?" | CloudWatch Metrics, Amazon Managed Service for Prometheus (AMP) | Prometheus, OpenTelemetry |
| **Traces** | "Vì sao API này chậm 3 giây — DB hay service ngoài?" | AWS X-Ray, CloudWatch Application Signals | OpenTelemetry |
| *(Dashboard)* | Nhìn tất cả ở một chỗ | CloudWatch Dashboards, Amazon Managed Grafana | Grafana |

> 💡 **Mẹo:** Ba trụ cột chỉ phát huy khi **nối được với nhau**: log có `trace_id`, metric có cùng dimension `service`/`env` với log, alarm dẫn link tới dashboard và query log. Đặt quy ước này ngay từ đầu dự án.

### Các nguồn log và đích nên dùng

| Nguồn | Đích gửi được | Đích khuyến nghị | Ghi chú |
|---|---|---|---|
| App trên ECS (`awslogs`) | CloudWatch Logs | CloudWatch Logs (Standard, retention 30–90 ngày) | FireLens/Fluent Bit nếu cần gửi nhiều nơi — xem [ECS vận hành](../06-ecs/06-ecs-van-hanh.md) |
| Lambda | CloudWatch Logs (có thể chọn S3/Firehose cho Lambda) | CloudWatch Logs, JSON log format | |
| **ALB access log** | **S3** (bucket cùng region), *connection log* | S3 + Athena | Không gửi thẳng vào CloudWatch |
| **CloudFront** standard log | S3, CloudWatch Logs, Firehose (bản v2) | S3 + Athena | Real-time log → Kinesis Data Streams |
| **VPC Flow Logs** | CloudWatch Logs, S3, Firehose | S3 (Parquet, partition theo giờ) + Athena | Gửi CloudWatch rất đắt nếu traffic lớn |
| **WAF** | CloudWatch Logs, S3, Firehose | S3 + Athena; CloudWatch nếu cần alarm nhanh | Tên log group/bucket **phải bắt đầu bằng `aws-waf-logs-`** |
| CloudTrail | S3, CloudWatch Logs | S3 (organization trail) + CloudTrail Lake / Athena | Xem [Bảo mật](../09-van-hanh-bao-mat/04-bao-mat.md) |
| RDS (error, slow query) | CloudWatch Logs | CloudWatch Logs, class Infrequent Access | |

Nguyên tắc chung: **log cần alarm/tail theo thời gian thực → CloudWatch Logs; log khối lượng lớn chỉ cần điều tra / audit → S3 + Athena.**

### CloudWatch Logs: các núm cần chỉnh

| Tính năng | Ý nghĩa | Khuyến nghị |
|---|---|---|
| **Retention** | Mặc định **Never expire** → tiền lưu trữ tăng mãi | Đặt cho **mọi** log group (dev 7–14 ngày, prd 30–90 ngày; audit đưa sang S3) |
| **Log class** | **Standard**: đủ tính năng. **Infrequent Access**: giá ingest ~50% Standard, hỗ trợ Logs Insights nhưng thiếu một số tính năng thời gian thực (metric filter, subscription filter, Live Tail…) | Log hiếm khi tra (RDS, debug) → Infrequent Access. **Class chọn lúc tạo log group, không đổi được** |
| **Logs Insights** | Ngôn ngữ truy vấn riêng, hỗ trợ thêm OpenSearch PPL/SQL; tính theo GB quét | Thu hẹp khoảng thời gian, chọn đúng log group |
| **Live Tail** | Xem log thời gian thực, có filter | Debug khi deploy |
| **Metric filter** | Biến pattern log thành metric (đếm `ERROR`) | Alarm từ log mà không đổi code |
| **Subscription filter** | Stream log sang Lambda / Firehose / Kinesis / OpenSearch, kể cả **cross-account** | Gom log nhiều account |
| **Data protection** | Tự che dữ liệu nhạy cảm (email, số thẻ) | Bật cho log có PII |
| **Field indexes / log transformation** | Tăng tốc query, chuẩn hoá log lúc ingest | Log group lớn, query nhiều |

(Danh sách tính năng theo log class thay đổi liên tục — xem [Log classes](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/CloudWatch_Logs_Log_Classes.html), cập nhật: 12/2026.)

### Kiến trúc logging tập trung nhiều account

```mermaid
flowchart LR
    subgraph WL1[Account workload prd]
      APP1[ECS / Lambda] --> CWL1[CloudWatch Logs]
      ALB1[ALB / CloudFront / WAF<br/>Flow Logs]
    end
    subgraph WL2[Account workload dev/stg]
      APP2[ECS / Lambda] --> CWL2[CloudWatch Logs]
    end
    subgraph LOG[Account Log Archive]
      DEST[CloudWatch Logs<br/>destination] --> FH[Firehose]
      FH --> S3C[(S3 central-logs<br/>Object Lock, lifecycle<br/>→ Glacier)]
      FH -.tuỳ chọn.-> OS[(OpenSearch<br/>tìm kiếm nhanh 14 ngày)]
      S3C --> GL[Glue Data Catalog]
      GL --> ATH[Athena]
    end
    CWL1 -->|subscription filter| DEST
    CWL2 -->|subscription filter| DEST
    ALB1 -->|ghi trực tiếp<br/>bucket policy cho phép| S3C
    TRAIL[Organization CloudTrail] --> S3C
```

| Thành phần | Vai trò |
|---|---|
| **Account Log Archive** riêng | Người vận hành workload không xoá/sửa được log (yêu cầu audit). Xem [Multi-account](../10-nang-cao/02-multi-account.md) |
| **Subscription filter → destination → Firehose** | Đẩy log từ nhiều account về một nơi |
| **CloudWatch cross-account observability** (OAM) | Không copy log: account "monitoring" xem log/metric/trace của các account khác ngay trên Console |
| **Firehose** | Gom, nén (GZIP), chuyển Parquet, phân vùng động theo `account/service/date` rồi ghi S3 / OpenSearch / Splunk / HTTP endpoint |
| **S3 + Object Lock + lifecycle** | Rẻ, bền, không xoá được trong thời hạn compliance; tự chuyển Glacier sau 90 ngày |
| **Athena** | SQL trên S3, trả tiền theo dữ liệu quét |

### Metrics: EMF, Prometheus, Container Insights

**Embedded Metric Format (EMF)** — in một dòng log JSON có khối `_aws`, CloudWatch tự trích ra metric. Không cần gọi API `PutMetricData` (tránh độ trễ và giới hạn TPS), log và metric đi chung.

```json
{
  "_aws": {
    "Timestamp": 1767052800000,
    "CloudWatchMetrics": [{
      "Namespace": "Demo/Orders",
      "Dimensions": [["Service", "Env"]],
      "Metrics": [{ "Name": "OrderCreated", "Unit": "Count" }, { "Name": "CheckoutLatency", "Unit": "Milliseconds" }]
    }]
  },
  "Service": "api",
  "Env": "prd",
  "OrderCreated": 1,
  "CheckoutLatency": 182,
  "orderId": "o-7781",
  "traceId": "1-6770f1a2-3b9c..."
}
```

`orderId`, `traceId` không nằm trong `Dimensions` → chỉ là field log, **không** tạo metric mới (không tốn tiền metric). Thư viện: `aws-embedded-metrics` (Node, Python, Java), Lambda Powertools Metrics.

| Lựa chọn metric | Khi nào |
|---|---|
| CloudWatch metrics (mặc định của dịch vụ AWS + EMF) | Đa số ứng dụng trên ECS/Lambda |
| **Container Insights** (ECS/EKS) | CPU/memory theo task/container; bản *enhanced observability* chi tiết tới container, tính phí theo observation |
| **Amazon Managed Service for Prometheus (AMP)** | Đội đã quen Prometheus/PromQL, chạy EKS, hoặc cần metric high-cardinality với chi phí kiểm soát được |
| **Amazon Managed Grafana (AMG)** | Dashboard chung cho CloudWatch + AMP + X-Ray + OpenSearch + Athena, đăng nhập bằng IAM Identity Center |

> ⚠️ **Cảnh báo — high cardinality:** Mỗi tổ hợp giá trị dimension là **một metric riêng** (~0.30 USD/metric/tháng). Đặt `userId` hay `orderId` làm dimension = hàng trăm nghìn metric = hoá đơn vài chục nghìn USD. Dimension chỉ nên là thứ có ít giá trị: `Service`, `Env`, `Endpoint` (đã chuẩn hoá `/orders/:id`), `StatusClass`.

### Traces: X-Ray, OpenTelemetry, Application Signals

```mermaid
sequenceDiagram
    participant U as User
    participant ALB
    participant FE as fe (Next.js)
    participant API as api (Laravel)
    participant R as Valkey
    participant DB as RDS
    U->>ALB: GET /orders/42
    Note over ALB: thêm header X-Amzn-Trace-Id
    ALB->>FE: trace_id=1-6770...
    FE->>API: span "GET /api/orders/42"
    API->>R: span "redis GET order:42" (miss, 2ms)
    API->>DB: span "SELECT orders" (2.8s ⚠️)
    DB-->>API: rows
    API-->>FE: 200 (2.9s)
    FE-->>U: HTML
    Note over FE,DB: Mọi span gửi tới collector → X-Ray<br/>Log của từng service in kèm trace_id
```

| Thành phần | Trạng thái (cập nhật: 12/2026) |
|---|---|
| **AWS X-Ray** (dịch vụ lưu & hiển thị trace) | Vẫn hỗ trợ đầy đủ |
| **X-Ray SDK & X-Ray daemon** | **Maintenance mode từ 25/02/2026, hết hỗ trợ 25/02/2027** → dự án mới **không** dùng |
| **OpenTelemetry SDK** + **ADOT Collector** (AWS Distro for OpenTelemetry) hoặc CloudWatch Agent | **Cách được khuyến nghị**: chuẩn mở, gửi trace tới X-Ray, metric tới CloudWatch/AMP |
| **CloudWatch Application Signals** | APM dựng sẵn trên OpenTelemetry: tự động có latency/error/throughput theo service & operation, service map, SLO |

Mô hình chạy collector làm **sidecar** trong task ECS:

```json
{
  "containerDefinitions": [
    {
      "name": "api",
      "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-api-php:abc123",
      "environment": [
        { "name": "OTEL_SERVICE_NAME", "value": "demo-prd-api" },
        { "name": "OTEL_EXPORTER_OTLP_ENDPOINT", "value": "http://localhost:4318" },
        { "name": "OTEL_RESOURCE_ATTRIBUTES", "value": "deployment.environment=prd" }
      ]
    },
    {
      "name": "aws-otel-collector",
      "image": "public.ecr.aws/aws-observability/aws-otel-collector:latest",
      "essential": false,
      "command": ["--config=/etc/ecs/ecs-default-config.yaml"],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": { "awslogs-group": "/ecs/demo-prd-otel", "awslogs-region": "ap-northeast-1", "awslogs-stream-prefix": "otel" }
      }
    }
  ]
}
```

Task role cần `AWSXRayDaemonWriteAccess` và quyền `cloudwatch:PutMetricData` / `logs:PutLogEvents` (theo cấu hình collector). Pin tag image cụ thể thay vì `latest` ở prd.

| Stack | Instrument tự động |
|---|---|
| Node.js | `@opentelemetry/auto-instrumentations-node` (`node --require @opentelemetry/auto-instrumentations-node/register`) |
| PHP / Laravel | Extension `opentelemetry` (PECL) + package `open-telemetry/opentelemetry-auto-laravel` |
| Python | `opentelemetry-instrument python app.py` / ADOT Python |
| Java | Java agent (`-javaagent:aws-opentelemetry-agent.jar`) — Application Signals hỗ trợ tốt nhất |
| Go | Instrument thủ công / thư viện contrib (không có agent tự động kiểu JVM) |

### SLI, SLO, error budget

| Khái niệm | Ví dụ |
|---|---|
| **SLI** (chỉ số) | Tỉ lệ request `/api/*` trả về < 500 **và** nhanh hơn 1 giây |
| **SLO** (mục tiêu) | SLI ≥ **99.5%** trong cửa sổ 28 ngày |
| **Error budget** | 0.5% × 28 ngày ≈ **3 giờ 21 phút** "được phép lỗi" |
| **Burn rate** | Tốc độ tiêu budget. Burn rate 14 trong 1 giờ = sẽ hết budget 28 ngày trong 2 ngày → **page ngay** |

Thực hành: CloudWatch **Application Signals → SLOs** tạo SLO từ latency/availability của service hoặc từ một metric bất kỳ, có sẵn alarm theo burn rate. Khi hết error budget: dừng deploy tính năng mới, ưu tiên sửa độ ổn định.

### Synthetics canary

**CloudWatch Synthetics** chạy script (Node.js Puppeteer/Playwright hoặc Python Selenium) theo lịch, từ bên ngoài, giả lập người dùng: mở trang chủ, đăng nhập, thêm vào giỏ hàng. Bắt được lỗi mà metric bên trong không thấy (DNS sai, cert hết hạn, CloudFront cấu hình nhầm).

## Sơ đồ

Tổng thể observability cho dự án [Phần XI](../11-du-an-thuc-chien/README.md):

```mermaid
flowchart TB
    subgraph Sources
      ECS[ECS tasks fe / api / worker<br/>+ OTel collector sidecar]
      ALB[ALB]
      CF[CloudFront + WAF]
      VPC[VPC Flow Logs]
      DB[(RDS / Valkey / OpenSearch)]
    end
    ECS -->|stdout JSON + EMF| CWL[CloudWatch Logs]
    ECS -->|OTLP traces| XR[X-Ray / Application Signals]
    ECS -->|metrics| CWM[CloudWatch Metrics]
    DB --> CWM
    ALB --> CWM
    ALB -->|access log| S3[(S3 logs bucket)]
    CF -->|standard log| S3
    VPC -->|Parquet| S3
    S3 --> ATH[Athena]
    CWM --> ALM[Alarms / SLO burn rate]
    XR --> ALM
    ALM --> SNS[SNS → Slack / PagerDuty]
    CWL --> DASH[Dashboard / Managed Grafana]
    CWM --> DASH
    XR --> DASH
    ATH --> DASH
    SYN[Synthetics canary] --> CWM
```

## Thực hành

### 1. Bật ALB access log vào S3

Bucket policy cho phép dịch vụ ghi log của ELB (các region mới dùng service principal; region cũ dùng account ID của ELB theo region — Tokyo `582318560864`):

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": { "Service": "logdelivery.elasticloadbalancing.amazonaws.com" },
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::demo-prd-alb-logs/AWSLogs/123456789012/*"
    },
    {
      "Effect": "Allow",
      "Principal": { "AWS": "arn:aws:iam::582318560864:root" },
      "Action": "s3:PutObject",
      "Resource": "arn:aws:s3:::demo-prd-alb-logs/AWSLogs/123456789012/*"
    }
  ]
}
```

(Đối chiếu principal mới nhất cho region của bạn trong [tài liệu ALB access logs](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/enable-access-logging.html) — cập nhật: 12/2026.)

```bash
aws elbv2 modify-load-balancer-attributes --load-balancer-arn <alb-arn> --attributes \
  Key=access_logs.s3.enabled,Value=true \
  Key=access_logs.s3.bucket,Value=demo-prd-alb-logs
```

Terraform:

```hcl
resource "aws_lb" "this" {
  # ...
  access_logs {
    bucket  = aws_s3_bucket.alb_logs.id
    enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "alb_logs" {
  bucket = aws_s3_bucket.alb_logs.id
  rule {
    id     = "expire"
    status = "Enabled"
    filter {}
    transition {
      days          = 30
      storage_class = "STANDARD_IA"
    }
    expiration {
      days = 365
    }
  }
}
```

> ⚠️ **Cảnh báo:** Bucket log ALB chỉ hỗ trợ mã hoá **SSE-S3** (không dùng SSE-KMS). Log tới chậm khoảng 5 phút.

### 2. Bảng Athena cho ALB log với partition projection

**Partition projection** để Athena tự suy ra partition theo ngày từ đường dẫn S3 — không cần chạy `MSCK REPAIR TABLE` hay Glue crawler, và query có `WHERE day = ...` chỉ quét đúng thư mục ngày đó (rẻ, nhanh).

Mở **Athena → Query editor**, chọn workgroup có output location trên S3, chạy (thay bucket/account/region):

```sql
CREATE EXTERNAL TABLE IF NOT EXISTS alb_logs (
  type string,
  time string,
  elb string,
  client_ip string,
  client_port int,
  target_ip string,
  target_port int,
  request_processing_time double,
  target_processing_time double,
  response_processing_time double,
  elb_status_code int,
  target_status_code string,
  received_bytes bigint,
  sent_bytes bigint,
  request_verb string,
  request_url string,
  request_proto string,
  user_agent string,
  ssl_cipher string,
  ssl_protocol string,
  target_group_arn string,
  trace_id string,
  domain_name string,
  chosen_cert_arn string,
  matched_rule_priority string,
  request_creation_time string,
  actions_executed string,
  redirect_url string,
  lambda_error_reason string,
  target_port_list string,
  target_status_code_list string,
  classification string,
  classification_reason string,
  conn_trace_id string
)
PARTITIONED BY (day string)
ROW FORMAT SERDE 'org.apache.hadoop.hive.serde2.RegexSerDe'
WITH SERDEPROPERTIES (
  'serialization.format' = '1',
  'input.regex' = '([^ ]*) ([^ ]*) ([^ ]*) ([^ ]*):([0-9]*) ([^ ]*)[:-]([0-9]*) ([-.0-9]*) ([-.0-9]*) ([-.0-9]*) (|[-0-9]*) (-|[-0-9]*) ([-0-9]*) ([-0-9]*) \"([^ ]*) (.*) (- |[^ ]*)\" \"([^\"]*)\" ([A-Z0-9-_]+) ([A-Za-z0-9.-]*) ([^ ]*) \"([^\"]*)\" \"([^\"]*)\" \"([^\"]*)\" ([-.0-9]*) ([^ ]*) \"([^\"]*)\" \"([^\"]*)\" \"([^ ]*)\" \"([^\\s]+?)\" \"([^\\s]+)\" \"([^ ]*)\" \"([^ ]*)\" ?([^ ]*)? ?( .*)?'
)
LOCATION 's3://demo-prd-alb-logs/AWSLogs/123456789012/elasticloadbalancing/ap-northeast-1/'
TBLPROPERTIES (
  'projection.enabled' = 'true',
  'projection.day.type' = 'date',
  'projection.day.range' = '2026/01/01,NOW',
  'projection.day.format' = 'yyyy/MM/dd',
  'projection.day.interval' = '1',
  'projection.day.interval.unit' = 'DAYS',
  'storage.location.template' = 's3://demo-prd-alb-logs/AWSLogs/123456789012/elasticloadbalancing/ap-northeast-1/${day}'
);
```

> 💡 **Mẹo:** ALB thỉnh thoảng thêm field mới vào cuối dòng log. Nếu cột cuối toàn `NULL` hoặc query trả về dòng rỗng, lấy lại câu `CREATE TABLE` mới nhất trong [tài liệu Athena — ALB logs](https://docs.aws.amazon.com/athena/latest/ug/application-load-balancer-logs.html). Regex ở trên khớp định dạng có `conn_trace_id` (cập nhật: 12/2026).

### 3. Các truy vấn hay dùng khi điều tra sự cố

**Top path trả về 5xx hôm nay:**

```sql
SELECT elb_status_code,
       regexp_replace(url_extract_path(request_url), '[0-9]+', ':id') AS path,
       count(*) AS hits
FROM alb_logs
WHERE day = date_format(current_date, '%Y/%m/%d')
  AND elb_status_code >= 500
GROUP BY 1, 2
ORDER BY hits DESC
LIMIT 20;
```

**Request chậm nhất — p50 / p95 / p99 theo path:**

```sql
SELECT regexp_replace(url_extract_path(request_url), '[0-9]+', ':id') AS path,
       count(*) AS requests,
       approx_percentile(target_processing_time, 0.50) AS p50,
       approx_percentile(target_processing_time, 0.95) AS p95,
       approx_percentile(target_processing_time, 0.99) AS p99
FROM alb_logs
WHERE day BETWEEN '2026/12/20' AND '2026/12/28'
  AND target_processing_time >= 0        -- -1 = không tới được target
GROUP BY 1
HAVING count(*) > 100
ORDER BY p99 DESC
LIMIT 20;
```

**502/504 do target (target_status_code = '-' nghĩa là target không phản hồi):**

```sql
SELECT time, client_ip, request_verb, request_url, elb_status_code, target_status_code,
       target_ip, target_processing_time, actions_executed
FROM alb_logs
WHERE day = '2026/12/28' AND elb_status_code IN (502, 503, 504)
ORDER BY time DESC
LIMIT 100;
```

**IP gọi nhiều nhất (nghi ngờ bot / tấn công):**

```sql
SELECT client_ip, count(*) AS hits, count_if(elb_status_code = 429 OR elb_status_code = 403) AS blocked
FROM alb_logs
WHERE day = '2026/12/28'
GROUP BY client_ip
ORDER BY hits DESC
LIMIT 20;
```

**Nối với log ứng dụng:** cột `trace_id` (`Root=1-...`) chính là header `X-Amzn-Trace-Id` — nếu app in header này vào log, bạn tìm được dòng log ứng dụng của đúng request đó trong Logs Insights:

```
fields @timestamp, level, message, trace_id
| filter trace_id like /1-6770f1a2-3b9c/
| sort @timestamp asc
```

Logs Insights mẫu cho ECS (lỗi theo phút, latency theo endpoint) có ở chương [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md#2-logs-insights--truy-vấn-mẫu).

> ⚠️ **Cảnh báo — chi phí Athena:** Luôn có `WHERE day = ...` (hoặc khoảng ngày). Query không lọc partition sẽ quét **toàn bộ** log nhiều năm. Đặt **giới hạn dữ liệu quét** cho workgroup (`bytes scanned cutoff per query`, ví dụ 10 GB).

### 4. VPC Flow Logs vào S3 dạng Parquet

```bash
aws ec2 create-flow-logs \
  --resource-type VPC --resource-ids vpc-0123456789abcdef0 \
  --traffic-type ALL \
  --log-destination-type s3 \
  --log-destination arn:aws:s3:::demo-prd-flow-logs/ \
  --destination-options FileFormat=parquet,HiveCompatiblePartitions=true,PerHourPartition=true \
  --max-aggregation-interval 600
```

Parquet + phân vùng Hive giúp Athena quét ít dữ liệu hơn nhiều so với text. Câu hỏi hay gặp khi điều tra: "Task ECS không kết nối được RDS" → lọc flow log `dstport = 3306 AND action = 'REJECT'` → biết bị chặn ở SG/NACL nào. Tài liệu Athena có sẵn câu `CREATE TABLE` cho flow logs.

### 5. Firehose: CloudWatch Logs → S3 (và OpenSearch)

```mermaid
flowchart LR
    LG[Log group<br/>/ecs/demo-prd-api] -->|subscription filter<br/>pattern: level = ERROR hoặc tất cả| FH[Firehose stream]
    FH -->|buffer 5 MB / 300s<br/>GZIP, dynamic partitioning| S3[(s3://central-logs/<br/>service=api/date=2026-12-28/)]
    FH -->|tuỳ chọn| OS[(OpenSearch)]
    FH -.lỗi.-> ERR[(S3 error prefix)]
```

```bash
aws logs put-subscription-filter \
  --log-group-name /ecs/demo-prd-api \
  --filter-name to-central \
  --filter-pattern '' \
  --destination-arn arn:aws:firehose:ap-northeast-1:123456789012:deliverystream/demo-central-logs \
  --role-arn arn:aws:iam::123456789012:role/demo-cwl-to-firehose
```

Mỗi log group có tối đa **2 subscription filter**. Dữ liệu CloudWatch gửi qua subscription được **nén GZIP và đóng gói theo lô** — Firehose cần bật *decompression* (hoặc Lambda transform) nếu muốn ghi ra từng dòng JSON.

### 6. Managed Grafana (tuỳ chọn)

1. **Amazon Managed Grafana → Create workspace** → Authentication: **IAM Identity Center** → Permission type: *Service managed* → chọn data source: CloudWatch, X-Ray, Amazon Managed Service for Prometheus, Athena.
2. Gán user/group Identity Center vai trò Admin / Editor / Viewer.
3. Mở workspace URL → **Dashboards → Import** dashboard dựng sẵn cho ECS/ALB/RDS hoặc tự tạo panel từ CloudWatch metric và Athena query.

## Kiểm tra kết quả

- ALB log xuất hiện trong `s3://demo-prd-alb-logs/AWSLogs/<account>/elasticloadbalancing/ap-northeast-1/YYYY/MM/DD/` sau ~5 phút.
- `SELECT count(*) FROM alb_logs WHERE day = date_format(current_date, '%Y/%m/%d')` trả về số > 0; tab *Query stats* cho thấy dữ liệu quét chỉ vài MB.
- Mọi log group có retention:

```bash
aws logs describe-log-groups \
  --query 'logGroups[?retentionInDays==`null`].logGroupName' --output table
```

- X-Ray / Application Signals hiển thị service map `fe → api → RDS/Valkey` (nếu đã bật OTel).

## Dọn dẹp tài nguyên

```bash
aws elbv2 modify-load-balancer-attributes --load-balancer-arn <alb-arn> \
  --attributes Key=access_logs.s3.enabled,Value=false
aws ec2 delete-flow-logs --flow-log-ids <fl-id>
aws logs delete-subscription-filter --log-group-name /ecs/demo-prd-api --filter-name to-central
aws firehose delete-delivery-stream --delivery-stream-name demo-central-logs
# Athena: DROP TABLE alb_logs;  (chỉ xoá metadata, không xoá dữ liệu S3)
aws s3 rm s3://demo-prd-alb-logs --recursive && aws s3 rb s3://demo-prd-alb-logs
```

Managed Grafana tính phí theo user hoạt động/tháng — xoá workspace nếu chỉ thử.

## Ghi nhớ cho kỳ thi

- ALB access log chỉ ghi vào **S3** (SSE-S3); phân tích bằng **Athena**. CloudFront standard log, VPC Flow Logs, WAF log cũng thường đưa vào S3 + Athena.
- **Partition projection** = Athena tự tính partition, không cần crawler / `MSCK REPAIR`.
- Gom log nhiều account: **subscription filter → destination (cross-account) → Firehose → S3** trong account Log Archive; hoặc **CloudWatch cross-account observability** để xem mà không copy.
- Log group mặc định **không bao giờ hết hạn** → đặt retention. Log ít tra → **Infrequent Access** (rẻ ~50% ingest, ít tính năng realtime).
- Metric tuỳ chỉnh từ log, không gọi API → **EMF**. Đếm pattern trong log → **metric filter**.
- Trace: dùng **OpenTelemetry / ADOT**; X-Ray SDK & daemon đang ngừng hỗ trợ (EOS 02/2027). APM có sẵn SLO → **Application Signals**.
- Prometheus/PromQL không tự vận hành → **Amazon Managed Service for Prometheus**; dashboard Grafana → **Amazon Managed Grafana**.
- Kiểm tra trải nghiệm người dùng từ bên ngoài theo lịch → **CloudWatch Synthetics canary**.
- WAF log: tên đích phải bắt đầu bằng `aws-waf-logs-`.

## Câu hỏi ôn tập

**1.** Đội vận hành muốn tìm 20 URL có p99 latency cao nhất trong 7 ngày qua từ ALB, chi phí thấp, không dựng thêm hạ tầng. Làm thế nào?

<details><summary>Đáp án</summary>

Bật **ALB access log vào S3**, tạo bảng **Athena** (có partition projection theo ngày) và query `approx_percentile(target_processing_time, 0.99)` với `WHERE day BETWEEN ...`. Athena serverless, trả tiền theo dữ liệu quét.
</details>

**2.** Công ty có 30 account. Bộ phận audit yêu cầu log ứng dụng của mọi account được lưu tập trung, người vận hành account workload không xoá được, giữ 7 năm. Kiến trúc nào?

<details><summary>Đáp án</summary>

Trong mỗi account: **subscription filter** gửi log tới **CloudWatch Logs destination** ở account **Log Archive** → **Firehose** → **S3** với **Object Lock** (compliance mode) + lifecycle sang Glacier Deep Archive. Kết hợp SCP cấm tắt/xoá các thành phần này.
</details>

**3.** Hoá đơn CloudWatch tăng đột biến sau khi dev thêm custom metric `RequestLatency` với dimension `UserId`. Vì sao và sửa thế nào?

<details><summary>Đáp án</summary>

Mỗi giá trị `UserId` tạo một metric riêng (**high cardinality**) → hàng trăm nghìn metric bị tính phí. Bỏ `UserId` khỏi dimension; dùng **EMF** để `UserId` chỉ là field log (query bằng Logs Insights khi cần), dimension giữ ở mức `Service`, `Endpoint`, `Env`.
</details>

**4.** Một ứng dụng mới cần distributed tracing qua ECS → Lambda → DynamoDB, gửi trace về X-Ray. Nên dùng X-Ray SDK hay OpenTelemetry?

<details><summary>Đáp án</summary>

**OpenTelemetry SDK + ADOT Collector** (hoặc CloudWatch Agent / Application Signals). X-Ray SDK và daemon đã vào maintenance mode (02/2026) và hết hỗ trợ 02/2027; dịch vụ X-Ray vẫn nhận trace từ OpenTelemetry.
</details>

**5.** Metric nội bộ của ứng dụng đều bình thường nhưng khách hàng báo không vào được trang web vì chứng chỉ hết hạn. Dịch vụ nào phát hiện sớm loại lỗi này?

<details><summary>Đáp án</summary>

**CloudWatch Synthetics canary** chạy từ bên ngoài theo lịch, kiểm tra trang chủ/luồng đăng nhập, alarm khi thất bại. (Thêm: ACM gửi sự kiện `ACM Certificate Approaching Expiration` qua EventBridge cho cert import; AWS Config rule `acm-certificate-expiration-check`.)
</details>
