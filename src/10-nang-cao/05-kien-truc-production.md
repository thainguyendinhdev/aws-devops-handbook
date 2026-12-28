# Kiến trúc tham khảo production

> **Mục tiêu:**
> - Ghép mọi thứ trong sách thành **một kiến trúc production hoàn chỉnh** cho web app
> - Hiểu vai trò, lý do chọn và phương án thay thế của từng thành phần
> - Có **checklist go-live** để rà trước khi mở cho người dùng thật
>
> **Liên quan chứng chỉ:** SAA, SAP, DOP — dạng câu hỏi "thiết kế kiến trúc cho yêu cầu X"
> **Chi phí lab:** kiến trúc đầy đủ (2 AZ, NAT × 2, ALB, ECS × 2–6, Aurora/RDS Multi-AZ, ElastiCache, WAF, CloudFront) khoảng **250–500 USD/tháng** tuỳ tải — chỉ dựng đầy đủ khi có nhu cầu thật (cập nhật: 12/2026)

## Khái niệm

### Yêu cầu giả định

| Loại | Yêu cầu |
|---|---|
| Chức năng | Web app + API (container `demo-web`), upload file, gửi email, job nền |
| Tải | 50–500 req/s, đỉnh giờ trưa và tối |
| Khả dụng | 99.9% (~43 phút downtime/tháng), chịu được mất 1 AZ |
| Dữ liệu | RPO 5 phút, RTO 1 giờ cho sự cố region (Backup & Restore / Pilot Light) |
| Bảo mật | HTTPS mọi nơi, không credential dài hạn, audit đầy đủ, WAF |
| Vận hành | Deploy nhiều lần/ngày không downtime, rollback < 5 phút, cảnh báo < 5 phút |

### Thành phần và lý do

| Tầng | Lựa chọn | Vì sao | Thay thế |
|---|---|---|---|
| DNS | **Route 53** (alias record, health check) | Alias tới CloudFront/ALB miễn phí truy vấn, failover routing cho DR | DNS bên ngoài (Cloudflare…) |
| CDN + bảo vệ biên | **CloudFront** + **WAF** + **Shield Standard** | Cache static, giảm độ trễ, TLS ở biên, chặn tấn công trước khi tới VPC | Chỉ ALB + WAF (đơn giản hơn) |
| Chứng chỉ | **ACM** (us-east-1 cho CloudFront, region cho ALB) | Miễn phí, tự gia hạn | — |
| Static / upload | **S3** (private, Origin Access Control) | Rẻ, bền 11 số 9 | EFS (nếu cần filesystem) |
| Load balancer | **ALB** ở public subnet, 2+ AZ | Routing theo path/host, health check, tích hợp ECS, WAF | NLB (TCP/UDP, IP tĩnh) |
| Compute | **ECS Fargate** ở private subnet, 2+ AZ, Auto Scaling | Không quản lý server, scale theo CPU/request | ECS on EC2 (rẻ hơn khi lớn), EKS (cần Kubernetes), App Runner (đơn giản hơn), Lambda |
| Job nền | **SQS** + ECS service worker (Fargate Spot) hoặc Lambda; **EventBridge Scheduler** cho cron | Decouple, chịu tải đỉnh | Step Functions cho quy trình nhiều bước |
| Database | **Aurora PostgreSQL** (hoặc RDS Multi-AZ), private subnet | Multi-AZ tự failover, PITR, read replica | DynamoDB (key-value, serverless) |
| Cache / session | **ElastiCache (Valkey/Redis)** Multi-AZ | Giảm tải DB, lưu session để task stateless | DynamoDB, DAX |
| Email | **SES** | Gửi email giao dịch | Dịch vụ bên ngoài |
| Secret / config | **Secrets Manager** (DB, API key), **Parameter Store** (config) | Không hard-code, rotation | — |
| Mạng | VPC 3 tầng: public / private-app / private-data; **NAT Gateway** mỗi AZ; **VPC endpoints** (S3, ECR, Logs, Secrets) | Cô lập, giảm phí NAT | IPv6 egress-only |
| Container registry | **ECR** (immutable, scan, lifecycle) | Tích hợp IAM, gần ECS | — |
| CI/CD | **GitHub Actions + OIDC**, Terraform plan/apply có duyệt | Không access key, review hạ tầng như code | CodePipeline/CodeBuild |
| Observability | **CloudWatch** (logs, metrics, alarms, Container Insights), **X-Ray/ADOT**, Synthetics | Tích hợp sẵn | Datadog, Grafana, New Relic |
| Bảo mật | **CloudTrail, GuardDuty, Security Hub, Config, Inspector**, KMS | Phát hiện + audit | — |
| Backup / DR | **AWS Backup** cross-region + cross-account, Terraform tái tạo hạ tầng | Đạt RPO/RTO yêu cầu | Aurora Global Database (RPO giây) |
| Tài khoản | **Organizations**: dev / stg / prd / log-archive / security, **Identity Center** | Cô lập, quản trị tập trung | — |

## Sơ đồ

### Toàn cảnh

```mermaid
flowchart TB
    U([👤 Users]) --> R53[Route 53<br/>www.example.com]
    R53 --> CF[CloudFront<br/>+ WAF + Shield<br/>ACM cert us-east-1]
    CF -->|/static/*, /uploads/*| S3[(S3 private<br/>OAC)]
    CF -->|/* dynamic| ALB

    subgraph REGION["Region ap-northeast-1 — account demo-prd"]
      subgraph VPC["VPC 10.0.0.0/16"]
        subgraph AZA["AZ a"]
          PUBA[Public subnet<br/>ALB node · NAT GW]
          APPA[Private app subnet<br/>ECS task web ×N<br/>ECS task worker]
          DATAA[Private data subnet<br/>Aurora writer · Valkey primary]
        end
        subgraph AZC["AZ c"]
          PUBC[Public subnet<br/>ALB node · NAT GW]
          APPC[Private app subnet<br/>ECS task web ×N<br/>ECS task worker]
          DATAC[Private data subnet<br/>Aurora reader · Valkey replica]
        end
        ALB[ALB :443<br/>ACM cert] --- PUBA & PUBC
        ALB --> APPA & APPC
        APPA & APPC --> DATAA
        APPA & APPC -.read.-> DATAC
        VPCE[VPC endpoints<br/>S3 · ECR · Logs · Secrets · SQS]
        APPA & APPC --> VPCE
      end
      SQS[[SQS + DLQ]] 
      SM[Secrets Manager<br/>Parameter Store]
      ECR[(ECR demo-web)]
      CW[CloudWatch<br/>Logs · Metrics · Alarms]
      SES[SES]
      APPA & APPC --> SQS
      APPA & APPC --> SES
      SM -.inject.-> APPA & APPC
      ECR -.pull.-> APPA & APPC
      APPA & APPC -.logs/metrics.-> CW
    end

    CW --> SNS[SNS] --> CHAT[Slack / Email]
    GH[GitHub Actions<br/>OIDC role] -->|push image| ECR
    GH -->|deploy| APPA
    TF[Terraform<br/>S3 state] -.manage.-> VPC
    BK[AWS Backup] -.copy.-> DRR[(Vault ở region DR<br/>+ account backup)]
    DATAA -.snapshot.-> BK
```

### Luồng một request

```mermaid
sequenceDiagram
    participant U as Browser
    participant CF as CloudFront + WAF
    participant ALB
    participant ECS as ECS task (web)
    participant C as Valkey
    participant DB as Aurora
    U->>CF: GET https://www.example.com/products/42
    CF->>CF: WAF kiểm tra (rate limit, SQLi, IP reputation)
    CF->>ALB: Forward (cache miss, path động)
    ALB->>ECS: Chọn task healthy (round robin / least outstanding)
    ECS->>C: GET product:42
    alt cache hit
        C-->>ECS: dữ liệu
    else cache miss
        ECS->>DB: SELECT ... (reader endpoint)
        DB-->>ECS: row
        ECS->>C: SET product:42 TTL 300
    end
    ECS-->>ALB: 200 HTML
    ALB-->>CF: 200
    CF-->>U: 200 (static asset sau đó lấy từ cache biên)
```

### Môi trường và tài khoản

```mermaid
flowchart LR
    subgraph ORG[AWS Organizations]
      MG[management<br/>billing, Identity Center]
      LA[log-archive<br/>org CloudTrail]
      SC[security<br/>GuardDuty, Security Hub admin]
      DV[demo-dev<br/>1 task, Fargate Spot,<br/>không NAT, tắt ngoài giờ]
      ST[demo-stg<br/>giống prd, nhỏ hơn]
      PR[demo-prd<br/>đầy đủ, Multi-AZ]
      BKA[backup<br/>vault lock]
    end
    GIT[GitHub main] -->|auto| DV
    DV -->|auto sau test| ST
    ST -->|manual approval| PR
```

## Thực hành

### Lộ trình dựng từng bước (map với các chương)

| Bước | Việc | Chương | Code |
|---|---|---|---|
| 1 | Account, MFA root, Budget, Identity Center | [2.1](../02-nen-tang/01-tai-khoan.md), [10.2](02-multi-account.md) | — |
| 2 | Terraform backend (S3 state) | [7.3](../07-terraform/03-state-backend.md) | `examples/terraform/00-bootstrap-backend` |
| 3 | VPC 2 AZ, ALB, ECS Fargate, RDS, ECR | [7.6](../07-terraform/06-lab-ecs-full.md) | `examples/terraform/03-ecs-fargate` |
| 4 | Domain Route 53 + ACM + HTTPS trên ALB | [3.3](../03-networking/03-route53.md), [3.5](../03-networking/05-cloudfront-acm.md) | biến `certificate_arn` |
| 5 | OIDC role + pipeline deploy dev → prd | [8.1](../08-cicd/01-github-actions-oidc.md), [8.2](../08-cicd/02-pipeline-ecs.md) | `examples/terraform/04-github-oidc`, `examples/cicd` |
| 6 | Terraform CI (plan trên PR, apply có duyệt) | [8.3](../08-cicd/03-terraform-ci.md) | `examples/cicd/terraform.yml` |
| 7 | Secrets Manager / Parameter Store cho cấu hình | [9.2](../09-van-hanh-bao-mat/02-secrets.md) | |
| 8 | Alarm + dashboard + Slack | [9.1](../09-van-hanh-bao-mat/01-cloudwatch.md) | |
| 9 | CloudTrail, GuardDuty, Security Hub, WAF | [9.4](../09-van-hanh-bao-mat/04-bao-mat.md) | |
| 10 | AWS Backup cross-region, thử restore | [9.5](../09-van-hanh-bao-mat/05-backup-dr.md) | |
| 11 | CloudFront + S3 cho static | [3.5](../03-networking/05-cloudfront-acm.md), [5.2](../05-storage-database/02-lab-static-website.md) | |
| 12 | Tối ưu chi phí, Graviton, Savings Plans | [10.4](04-toi-uu-chi-phi.md) | |
| 13 | Well-Architected review, game day | [10.1](01-well-architected.md), [9.5](../09-van-hanh-bao-mat/05-backup-dr.md) | |

### Cấu hình theo môi trường

| Cấu hình | dev | stg | prd |
|---|---|---|---|
| ECS task | 0.25 vCPU / 512 MB, 1 task | 0.5 / 1 GB, 2 task | 0.5–1 vCPU / 1–2 GB, 2–10 task |
| Auto Scaling | tắt hoặc max 2 | target CPU 60% | target CPU 60% + ALB `RequestCountPerTarget`, scheduled scale-up giờ cao điểm |
| Capacity | FARGATE_SPOT | FARGATE + SPOT | FARGATE (base) + một phần SPOT |
| NAT | không (task public IP) | 1 NAT | 1 NAT mỗi AZ |
| DB | `db.t4g.micro` single-AZ | nhỏ, Multi-AZ tuỳ chọn | Aurora/RDS Multi-AZ, deletion protection, backup 7–35 ngày |
| Log retention | 7 ngày | 14 ngày | 30–90 ngày (+ archive S3) |
| WAF | count mode | block | block + rate limit |
| Deploy | tự động | tự động | duyệt thủ công, blue/green hoặc rolling + circuit breaker |

### Auto Scaling cho ECS service (prd)

```hcl
resource "aws_appautoscaling_target" "web" {
  service_namespace  = "ecs"
  resource_id        = "service/demo-prd-cluster/demo-prd-web"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = 2
  max_capacity       = 10
}

# Giữ CPU trung bình ~60%
resource "aws_appautoscaling_policy" "cpu" {
  name               = "demo-prd-web-cpu"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.web.service_namespace
  resource_id        = aws_appautoscaling_target.web.resource_id
  scalable_dimension = aws_appautoscaling_target.web.scalable_dimension
  target_tracking_scaling_policy_configuration {
    target_value       = 60
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}

# Giữ ~500 request/phút mỗi task
resource "aws_appautoscaling_policy" "requests" {
  name               = "demo-prd-web-requests"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.web.service_namespace
  resource_id        = aws_appautoscaling_target.web.resource_id
  scalable_dimension = aws_appautoscaling_target.web.scalable_dimension
  target_tracking_scaling_policy_configuration {
    target_value = 500
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.this.arn_suffix}/${aws_lb_target_group.web.arn_suffix}"
    }
  }
}
```

### Ứng dụng phải "cloud-ready"

Kiến trúc chỉ tốt khi app tuân thủ vài nguyên tắc (tinh thần [12-Factor App](https://12factor.net/)):

| Nguyên tắc | Cụ thể |
|---|---|
| **Stateless** | Không lưu session/file trên đĩa task → session vào Valkey/DynamoDB, file vào S3 |
| Cấu hình qua **biến môi trường** | `DB_HOST`, `APP_ENV`… inject từ task definition / Secrets Manager |
| **Health check** đúng nghĩa | `/health` nhẹ, phản ánh app sẵn sàng (có thể kiểm tra kết nối DB ở endpoint riêng `/ready`) |
| **Graceful shutdown** | Bắt `SIGTERM`, ngừng nhận request mới, xử lý xong request đang chạy trong `stopTimeout` (mặc định 30s); ALB deregistration delay khớp |
| Log ra **stdout** dạng JSON | CloudWatch Logs gom, Logs Insights truy vấn |
| Migration DB tách khỏi khởi động app | Chạy migration bằng ECS task riêng (`aws ecs run-task`) trong pipeline, kiểu expand/contract |
| Idempotent | Job nền/SQS có thể nhận trùng |
| Timeout + retry có backoff | Gọi DB/API ngoài không treo vô hạn |

```javascript
// Graceful shutdown cho Node.js
const server = app.listen(process.env.PORT || 3000);
process.on("SIGTERM", () => {
  console.log(JSON.stringify({ level: "info", msg: "SIGTERM received, draining" }));
  server.close(() => process.exit(0));          // ngừng nhận kết nối mới, chờ request đang xử lý
  setTimeout(() => process.exit(1), 25_000).unref(); // ép thoát trước stopTimeout 30s
});
```

## Checklist go-live

### Bảo mật

- [ ] Root có MFA, không access key; người dùng đăng nhập qua Identity Center
- [ ] Không còn access key dài hạn cho CI (OIDC); không secret trong Git / image / task definition `environment`
- [ ] Security group: chỉ ALB mở 443 ra internet; task chỉ nhận từ SG của ALB; DB chỉ nhận từ SG của task
- [ ] Không có SSH mở ra `0.0.0.0/0` (dùng SSM Session Manager / ECS Exec)
- [ ] HTTPS bắt buộc (HTTP → 301 HTTPS), TLS policy hiện đại trên ALB/CloudFront
- [ ] WAF bật managed rules + rate limit, đã chạy count mode ≥ 1 tuần
- [ ] Mã hoá at rest: RDS/Aurora, S3, EBS, Secrets, log group nhạy cảm (KMS)
- [ ] S3 Block Public Access; bucket static chỉ cho CloudFront đọc (OAC)
- [ ] CloudTrail, GuardDuty, Security Hub, Config, Inspector (ECR) đã bật; finding HIGH được gửi về kênh trực
- [ ] IAM least privilege: task role chỉ có quyền cần thiết; Access Analyzer không báo truy cập ngoài ý muốn

### Độ tin cậy

- [ ] ALB, ECS, DB trải ≥ 2 AZ; `desired_count` ≥ 2
- [ ] Health check ALB + container; `health_check_grace_period` hợp lý
- [ ] Deployment circuit breaker bật, rollback đã thử
- [ ] Auto Scaling đã load test (k6 / Locust / Artillery) tới 2× tải đỉnh dự kiến
- [ ] DB: Multi-AZ, PITR, deletion protection, final snapshot; connection pool / RDS Proxy
- [ ] AWS Backup chạy, copy cross-region/account, **đã restore thử** và đo thời gian
- [ ] Service quotas đủ (Fargate vCPU, ALB, EIP…) cho lúc scale tối đa
- [ ] Runbook: rollback app, restore DB, failover, liên hệ AWS Support

### Vận hành

- [ ] Hạ tầng 100% Terraform, state trên S3 có version + lock; không sửa tay trên Console
- [ ] Pipeline: test → build → dev → (duyệt) → prd; rollback bằng 1 thao tác
- [ ] Alarm: ALB 5xx (tỷ lệ), latency p95/p99, unhealthy host, ECS CPU/memory, task restart, RDS CPU/storage/connections, SQS DLQ > 0, chi phí bất thường
- [ ] Dashboard cho ca trực; cảnh báo vào Slack + email; có người nhận và quy trình escalation
- [ ] Log retention đặt cho mọi log group; log JSON có `request_id`
- [ ] Synthetics canary kiểm tra trang chủ / login mỗi 5 phút từ bên ngoài
- [ ] Tài liệu kiến trúc + sơ đồ cập nhật (ebook này!)

### Hiệu năng & chi phí

- [ ] CloudFront cache static với cache-control hợp lý; nén gzip/brotli
- [ ] Cache tầng app (Valkey) cho truy vấn nặng; index DB đã review (slow query log, Performance Insights / Database Insights)
- [ ] Budget + Cost Anomaly Detection; tag `Project`/`Env` trên mọi tài nguyên
- [ ] VPC endpoint S3 (gateway) + endpoint ECR/Logs nếu lưu lượng lớn
- [ ] Graviton nếu app tương thích; kế hoạch Savings Plans sau 1–2 tháng chạy thật

## Kiểm tra kết quả

Một số lệnh "khám sức khoẻ" nhanh cho prd:

```bash
# Service ổn định, đủ task, không có deployment treo
aws ecs describe-services --cluster demo-prd-cluster --services demo-prd-web \
  --query 'services[0].{running:runningCount,desired:desiredCount,deployments:length(deployments)}'

# Target healthy
TG=$(aws elbv2 describe-target-groups --names demo-prd-tg --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn "$TG" \
  --query 'TargetHealthDescriptions[].TargetHealth.State'

# Alarm nào đang kêu
aws cloudwatch describe-alarms --state-value ALARM --query 'MetricAlarms[].AlarmName'

# Security Hub: finding nghiêm trọng còn mở
aws securityhub get-findings --filters '{"SeverityLabel":[{"Value":"CRITICAL","Comparison":"EQUALS"}],"RecordState":[{"Value":"ACTIVE","Comparison":"EQUALS"}]}' \
  --query 'length(Findings)'

# Load test (k6)
k6 run -e BASE_URL=https://www.example.com --vus 100 --duration 5m loadtest.js
```

(Module `alb` ở chương 7.6 đặt tên target group là `<project>-<env>-tg`.)

## Dọn dẹp tài nguyên

Kiến trúc này **tốn tiền theo giờ** (NAT, ALB, Aurora/RDS, ElastiCache, WAF). Khi chỉ học:

```bash
# Theo thứ tự ngược với lúc dựng
cd examples/terraform/03-ecs-fargate/envs/prd && terraform destroy   # tắt deletion protection trước nếu bật
cd ../dev && terraform destroy
```

Kiểm tra lại bằng **Cost Explorer** (lọc `Tag: Project`) và **Resource Explorer** / **Tag Editor** xem còn tài nguyên `demo-` nào sót: snapshot, EIP, log group, ECR image, S3 bucket, secret đang chờ xoá.

## Ghi nhớ cho kỳ thi

- Mẫu kinh điển SAA: **Route 53 → CloudFront → ALB → Auto Scaling (EC2/ECS) multi-AZ → RDS Multi-AZ + ElastiCache, S3 cho static** — thuộc lòng vai trò từng khối.
- Stateless app + session ngoài (ElastiCache/DynamoDB) là điều kiện để scale ngang; **sticky session** chỉ là giải pháp tạm.
- "Ít vận hành nhất" → Fargate/Lambda/Aurora Serverless/DynamoDB; "kiểm soát tối đa/chi phí thấp khi tải lớn ổn định" → EC2 + Savings Plans.
- Tách đọc/ghi: Aurora reader endpoint / RDS read replica; cache trước DB.
- Tải đột biến ghi → đặt **SQS** làm bộ đệm trước worker/DB.
- Người dùng toàn cầu → CloudFront, **Global Accelerator** (TCP/UDP, IP tĩnh anycast), multi-region với Route 53 latency routing + Aurora Global DB / DynamoDB Global Tables.
- Bảo mật nhiều lớp (defense in depth): WAF → SG → NACL → IAM → mã hoá → audit.

## Câu hỏi ôn tập

**1.** Ứng dụng web trên ECS mất session người dùng mỗi khi scale in/out. Sửa thế nào mà không dùng sticky session?

<details><summary>Đáp án</summary>

Đưa session ra ngoài task: **ElastiCache (Redis/Valkey)** hoặc **DynamoDB**; app trở thành stateless, mọi task phục vụ được mọi request.
</details>

**2.** Lượng đơn hàng tăng đột biến 10× vào giờ khuyến mãi làm DB quá tải ghi. Thay đổi kiến trúc nào ít rủi ro nhất?

<details><summary>Đáp án</summary>

Đặt **SQS** giữa API và phần ghi DB: API ghi nhận đơn vào queue, worker xử lý với tốc độ DB chịu được (giới hạn concurrency); kết hợp Auto Scaling worker theo độ dài queue. Có thể thêm cache cho phần đọc.
</details>

**3.** Ảnh và CSS/JS tải chậm với người dùng ở xa Tokyo, ALB tốn nhiều băng thông. Giải pháp?

<details><summary>Đáp án</summary>

Đưa static lên **S3**, phân phối qua **CloudFront** (OAC, cache-control dài, versioned filename); CloudFront cũng đứng trước ALB cho nội dung động để tận dụng mạng AWS và TLS ở biên.
</details>

**4.** Yêu cầu: chịu được mất một AZ mà không giảm năng lực phục vụ. Cấu hình ECS và DB thế nào?

<details><summary>Đáp án</summary>

ECS service trải ≥ 2 AZ (tốt hơn 3) với số task sao cho khi mất 1 AZ phần còn lại vẫn đủ tải (ví dụ cần 4 task → chạy 6 trên 3 AZ, hoặc Auto Scaling đủ nhanh và quota đủ); ALB bật trên mọi AZ đó; DB **Multi-AZ** (Aurora có reader ở AZ khác để failover nhanh); NAT Gateway mỗi AZ.
</details>

**5.** Đội vận hành muốn biết trang login bị lỗi trước khi người dùng phàn nàn, kể cả lúc nửa đêm không có traffic. Dùng gì?

<details><summary>Đáp án</summary>

**CloudWatch Synthetics canary** chạy script đăng nhập định kỳ (ví dụ mỗi 5 phút) từ bên ngoài, alarm khi thất bại → SNS → Slack/on-call.
</details>
