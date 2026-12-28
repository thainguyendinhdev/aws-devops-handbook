# Tổng quan dự án & kiến trúc

> **Mục tiêu:**
> - Nhìn được toàn cảnh một web full-stack chuẩn production trên AWS: FE, BE, DB, cache, search, queue, file
> - Biết mỗi thành phần chạy trên dịch vụ AWS nào, vì sao chọn, và khi nào chọn cái khác
> - Hiểu dev / stg / prd khác nhau ở đâu và tốn khoảng bao nhiêu tiền
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA, DOP (các câu hỏi dạng "thiết kế kiến trúc cho ứng dụng web 3 tầng")
> **Chi phí lab:** Dựng đủ môi trường dev ≈ 5–8 USD/ngày. Học xong nhớ `terraform destroy` (cập nhật: 12/2026)

Phần XI ghép mọi thứ của Phần II–X lại thành **một dự án thật**. Stack ví dụ:

| Tầng | Công nghệ trong ví dụ | Stack khác áp dụng tương tự |
|---|---|---|
| Frontend | **Next.js** (SSR, `output: "standalone"`) | Nuxt, Remix, SvelteKit; SPA thuần (React/Vue build tĩnh) |
| Backend API | **Laravel 12 / PHP 8.4** (nginx + php-fpm) | NestJS/Express, Django/FastAPI, Spring Boot, Go |
| Database | **MySQL 8.4** | PostgreSQL |
| Cache + session | **Redis / Valkey** | Memcached |
| Tìm kiếm | **OpenSearch** (tương thích Elasticsearch 7.10 API) | Elasticsearch Cloud, Meilisearch, Algolia |
| Hàng đợi job | **SQS** | Redis queue, RabbitMQ (Amazon MQ) |
| File upload | **S3** | — |

> 💡 **Mẹo:** Cả phần này viết theo kiểu *nguyên tắc chung trước, ví dụ Laravel/Next.js sau, bảng đối chiếu stack khác cuối*. Dù bạn dùng Node, Python, Java hay Go, kiến trúc AWS gần như giữ nguyên. Thứ thay đổi chủ yếu là Dockerfile, process model và tên biến môi trường.

## Kiến trúc tổng thể

```mermaid
flowchart TB
    U([Người dùng]) --> R53[Route 53<br/>app.example.com · api.example.com]
    R53 --> CF[CloudFront<br/>app.example.com<br/>cache /_next/static]
    R53 --> ALB

    subgraph VPC["VPC 10.0.0.0/16 — 2 AZ"]
      subgraph PUB["Public subnets"]
        ALB[ALB + WAF<br/>host rule: app.* → fe<br/>api.* → api]
        NAT[NAT Gateway]
      end
      subgraph APP["Private-app subnets"]
        FE[ECS service fe<br/>Next.js :3000]
        API[ECS service api<br/>nginx :8080 + php-fpm :9000]
        WK[ECS service worker<br/>queue:work sqs]
        SCH[ECS service scheduler<br/>schedule:work ×1]
      end
      subgraph DATA["Private-data subnets"]
        RDS[(RDS MySQL 8.4<br/>Multi-AZ ở prd)]
        RED[(ElastiCache Valkey<br/>TLS)]
        OS[(OpenSearch domain<br/>VPC access)]
      end
    end

    CF --> ALB
    ALB --> FE
    ALB --> API
    FE -- SSR gọi API --> API
    API --> RDS
    API --> RED
    API --> OS
    WK --> RDS
    WK --> OS
    API -- dispatch job --> SQS[[SQS demo-env-jobs<br/>+ DLQ]]
    SQS --> WK
    API -- presigned URL --> S3[(S3 demo-env-uploads)]
    APP -. pull image, ghi log, đọc secret .-> EP[ECR · CloudWatch Logs<br/>Secrets Manager · Parameter Store]
```

Ba điều cần nhớ:

1. **Chỉ ALB và NAT nằm ở public subnet.** Container và dữ liệu đều ở private subnet, không có IP public.
2. **Mọi kết nối giữa các tầng được kiểm soát bằng Security Group tham chiếu lẫn nhau** (ví dụ rds-sg chỉ cho api-sg và worker-sg vào cổng 3306). Chi tiết ở [chương 01](01-mang-va-cong.md).
3. **Một image backend, bốn vai trò:** `api`, `worker`, `scheduler` và `migrate` dùng chung image `demo-api-php`, chỉ khác `command`.

### Vì sao FE cũng đi qua ALB?

Next.js SSR cần một server Node chạy liên tục, nên nó là một ECS service giống API. CloudFront đứng trước để:

- cache file tĩnh `/_next/static/*` (tên có hash → cache 1 năm),
- kết thúc TLS gần người dùng, giảm độ trễ,
- gắn WAF / chặn truy cập trực tiếp vào ALB (chỉ nhận traffic từ CloudFront cho host `app.`).

**Biến thể:** nếu FE là SPA hoặc Next.js `output: "export"` (không SSR), bỏ service `fe`, build ra file tĩnh rồi đẩy lên **S3 + CloudFront OAC** như [lab static website](../05-storage-database/02-lab-static-website.md). Rẻ hơn và đơn giản hơn nhiều.

| | Next.js SSR trên ECS | Static export trên S3 + CloudFront |
|---|---|---|
| Dùng khi | Cần SSR/ISR, middleware, API route, SEO động | SPA, landing page, dashboard sau đăng nhập |
| Chi phí | Fargate chạy 24/7 | Gần như chỉ tiền CloudFront + S3 |
| Deploy | Build image → ECS rolling | `aws s3 sync` + CloudFront invalidation |
| Scale | Service Auto Scaling | CloudFront tự scale |

## Thành phần → dịch vụ AWS

| Thành phần | Dịch vụ chọn | Vì sao | Lựa chọn khác & khi nào |
|---|---|---|---|
| DNS | Route 53 | Alias record tới CloudFront/ALB, health check | DNS ngoài (Cloudflare): vẫn được, nhưng mất alias ở zone apex |
| CDN + TLS cho FE | CloudFront + ACM (us-east-1) | Cache static, edge TLS, giấu ALB | Bỏ CloudFront nếu traffic nhỏ, nội bộ |
| Load balancer | ALB (1 cái, routing theo host) | HTTP/2, host/path routing, tích hợp ECS, WAF | NLB khi cần TCP/gRPC không qua HTTP, IP tĩnh |
| Tường lửa ứng dụng | AWS WAF trên ALB (và CloudFront) | Managed rules chặn SQLi/XSS, rate limit | — |
| Chạy container | ECS Fargate | Không quản lý server, mỗi task có ENI + SG riêng | ECS on EC2 (rẻ hơn khi tải ổn định lớn), EKS (đã có team K8s) — xem [so sánh](../06-ecs/07-so-sanh.md) |
| Image | ECR (3 repo: demo-fe, demo-api-php, demo-api-nginx) | Pull qua IAM, scan, lifecycle | — |
| Database | RDS MySQL 8.4 | Managed backup, Multi-AZ, PITR | Aurora MySQL khi cần read replica nhanh, storage tự tăng, failover < 30s |
| Cache + session | ElastiCache Valkey 8 | Tương thích Redis OSS, rẻ hơn Redis ~20% | ElastiCache Serverless (không phải chọn node size), MemoryDB (cần bền vững) |
| Search | OpenSearch Service (domain trong VPC) | Fork của Elasticsearch, managed, IAM auth | OpenSearch Serverless (tải thất thường), Elastic Cloud trên AWS Marketplace |
| Queue | SQS Standard + DLQ | Không cần vận hành, Laravel hỗ trợ sẵn | Redis queue (đơn giản, nhưng mất job nếu Redis restart), SQS FIFO (cần thứ tự) |
| File | S3 + presigned URL | Browser upload thẳng lên S3, API không phải chuyển file | EFS chỉ khi app bắt buộc dùng filesystem chung |
| Cấu hình | Parameter Store | Miễn phí, phân cấp theo path `/demo/<env>/...` | AppConfig cho feature flag |
| Secret | Secrets Manager | Rotation, RDS tự quản lý mật khẩu | — |
| Log, metric | CloudWatch Logs + Container Insights | Không phải dựng thêm gì | Datadog, Grafana Cloud |
| CI/CD | GitHub Actions + OIDC | Không lưu access key, quen thuộc | CodePipeline/CodeBuild |
| IaC | Terraform | Đa môi trường, module hoá | CDK, CloudFormation |

## Luồng một request

Người dùng mở trang tìm kiếm sản phẩm `https://app.example.com/search?q=giay`:

```mermaid
sequenceDiagram
    autonumber
    actor U as Người dùng
    participant CF as CloudFront
    participant ALB as ALB (+WAF)
    participant FE as fe (Next.js)
    participant API as api (nginx → php-fpm)
    participant R as Valkey
    participant OS as OpenSearch
    participant DB as MySQL

    U->>CF: GET app.example.com/search?q=giay
    CF->>ALB: cache miss (HTML động) → forward, Host: app.example.com
    ALB->>FE: rule host app.* → target group fe :3000
    FE->>API: SSR: GET https://api.example.com/v1/search?q=giay
    API->>R: GET cache:search:giay
    alt cache hit
        R-->>API: kết quả JSON
    else cache miss
        API->>OS: POST /products/_search (ký SigV4)
        OS-->>API: danh sách id + highlight
        API->>DB: SELECT ... WHERE id IN (...)
        DB-->>API: chi tiết sản phẩm
        API->>R: SET cache:search:giay EX 300
    end
    API-->>FE: JSON
    FE-->>ALB: HTML đã render
    ALB-->>CF: HTML
    CF-->>U: HTML (file /_next/static/* lấy từ cache edge)
```

> 💡 **Mẹo:** Ở bước 4, FE gọi API qua domain public `api.example.com`, đi ra internet qua NAT rồi vòng lại ALB. Cách này đơn giản, nhưng tốn tiền NAT và thêm độ trễ. Khi traffic lớn, cho FE gọi API qua **ECS Service Connect** hoặc một **internal ALB** (biến `API_INTERNAL_URL`), còn trình duyệt vẫn dùng `NEXT_PUBLIC_API_URL`.

## Khác nhau giữa dev / stg / prd

| | dev | stg | prd |
|---|---|---|---|
| Mục đích | Dev tự test, deploy mỗi lần merge | Giống prd để QA, kiểm tra migration | Người dùng thật |
| AZ | 2 (ALB bắt buộc ≥ 2 subnet) | 2 | 2–3 |
| NAT Gateway | 0 (task ở public subnet + public IP) hoặc 1 | 1 | 1 mỗi AZ |
| fe | 1 task · 0.25 vCPU / 0.5 GB | 1 task · 0.5 / 1 GB | 2–6 task · 0.5 / 1 GB |
| api | 1 task · 0.5 / 1 GB | 2 task · 0.5 / 1 GB | 2–10 task · 1 / 2 GB |
| worker | 1 task · Fargate Spot | 1 task | 2–N task (scale theo độ dài queue) |
| scheduler | 1 task | 1 task | 1 task (đúng 1, không scale) |
| RDS | db.t4g.micro, Single-AZ | db.t4g.small, Single-AZ | db.m7g.large, **Multi-AZ** |
| Valkey | cache.t4g.micro, 1 node | cache.t4g.small, 1 node | cache.m7g.large, 1 primary + 1 replica, Multi-AZ |
| OpenSearch | t3.small.search × 1 | t3.medium.search × 1 | m7g.large.search × 2–3 (Multi-AZ), 3 dedicated master khi cluster lớn |
| Backup | 1 ngày | 7 ngày | 14–35 ngày + AWS Backup cross-region |
| WAF | Không / bật rule cơ bản | Như prd | Managed rules + rate limit |
| Chi phí ước tính | ~150–250 USD/tháng | ~300–450 USD/tháng | ~900–1.500 USD/tháng |

(Giá Tokyo, ước tính thô; cập nhật: 12/2026. Hãy dùng [AWS Pricing Calculator](https://calculator.aws/) cho con số của bạn.)

> ⚠️ **Cảnh báo:** OpenSearch, RDS, ElastiCache, NAT và ALB **tính tiền theo giờ dù không có traffic**. Môi trường dev nên có lịch tắt ban đêm, hoặc chỉ dựng khi cần (`terraform apply` → học → `terraform destroy`).

## Lộ trình Phần XI

| Chương | Nội dung | Dựa trên |
|---|---|---|
| [01 — Mạng, Security Group & mở cổng](01-mang-va-cong.md) | 3 tầng subnet, bảng cổng, VPC endpoint, DNS, chứng chỉ, debug kết nối | [VPC](../03-networking/01-vpc.md), [SG](../03-networking/02-security-group-nacl.md) |
| [02 — Đóng gói ứng dụng](02-dong-goi-ung-dung.md) | Dockerfile Laravel/Next.js, task 2 container, so sánh stack | [Docker](../06-ecs/01-docker.md), [ECS](../06-ecs/03-ecs-khai-niem.md) |
| [03 — Database, Redis, OpenSearch, S3, SQS](03-du-lieu-cache-search.md) | Cấu hình từng dịch vụ dữ liệu + key `.env` theo stack | [RDS](../05-storage-database/04-rds-aurora.md), [ElastiCache](../05-storage-database/05-dynamodb-elasticache.md) |
| [04 — Hạ tầng bằng Terraform](04-terraform.md) | Module hoá toàn bộ, 3 môi trường | [Terraform](../07-terraform/06-lab-ecs-full.md) |
| [05 — CI/CD chuẩn cho monorepo](05-cicd.md) | Path filter, test, build, migration, deploy, duyệt prd, rollback | [Pipeline ECS](../08-cicd/02-pipeline-ecs.md) |
| [06 — Go-live, vận hành & chi phí](06-go-live.md) | Checklist go-live, alarm, backup, tối ưu chi phí | [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md), [DR](../09-van-hanh-bao-mat/05-backup-dr.md) |

Khung code (Dockerfile, nginx, docker compose, task definition) nằm ở [`examples/fullstack`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/fullstack).

## Ghi nhớ cho kỳ thi

- Ứng dụng web 3 tầng chuẩn: **ALB ở public subnet, app và DB ở private subnet, SG tham chiếu SG**.
- "Least operational overhead" cho container → **Fargate**; cho cache tương thích Redis → **ElastiCache**; cho search → **OpenSearch Service**.
- Tách xử lý nặng ra khỏi request bằng **SQS + worker** là đáp án phổ biến cho câu hỏi "decouple", "spiky workload".
- Session không lưu trên server (stateless) → lưu ở **ElastiCache/DynamoDB**, để Auto Scaling thêm bớt task thoải mái.
- File người dùng upload → **S3 + presigned URL**, không lưu trên đĩa container.
- Nội dung tĩnh, người dùng toàn cầu → **CloudFront**.

## Câu hỏi ôn tập

**1.** Một app Laravel chạy trên 4 task ECS sau ALB. Người dùng bị đăng xuất ngẫu nhiên sau khi deploy hoặc khi scale. Nguyên nhân và cách sửa?

<details>
<summary>Đáp án</summary>

Session đang lưu ở `file` (đĩa của từng task). Request tiếp theo rơi vào task khác hoặc task mới không có session đó. Sửa: `SESSION_DRIVER=redis` (ElastiCache) hoặc `database`/DynamoDB. Sticky session trên ALB chỉ che lỗi, không giải quyết khi task bị thay.
</details>

**2.** Vì sao không chạy `php artisan migrate` trong entrypoint của service api?

<details>
<summary>Đáp án</summary>

Service có nhiều task khởi động cùng lúc nên migration sẽ chạy song song và có thể xung đột. Ngoài ra, nếu migration lỗi, task bị restart liên tục. Migration phải chạy **đúng một lần** trước khi deploy, bằng `aws ecs run-task` với command override, và pipeline dừng lại nếu nó thất bại.
</details>

**3.** Môi trường dev cần rẻ nhất có thể nhưng vẫn giữ kiến trúc giống prd. Bạn cắt những gì?

<details>
<summary>Đáp án</summary>

Bỏ NAT Gateway (task ở public subnet có public IP, SG vẫn chỉ cho ALB vào) hoặc dùng VPC endpoints; RDS/Valkey/OpenSearch cỡ nhỏ nhất, Single-AZ; worker chạy Fargate Spot; 1 task mỗi service; log retention ngắn; tắt môi trường ngoài giờ làm việc. Giữ nguyên: số service, SG, cách cấu hình, pipeline.
</details>

**4.** Khi nào nên bỏ service `fe` trên ECS và chuyển sang S3 + CloudFront?

<details>
<summary>Đáp án</summary>

Khi frontend không cần render phía server: SPA, trang sau đăng nhập không cần SEO, hoặc Next.js `output: "export"`. Lúc đó không còn container Node chạy 24/7, deploy chỉ là `s3 sync` + invalidation, chi phí và vận hành đều giảm.
</details>

**5.** Worker xử lý job gửi email bị chạy trùng 2 lần. Cấu hình nào của SQS cần kiểm tra?

<details>
<summary>Đáp án</summary>

**Visibility timeout** phải lớn hơn thời gian tối đa một job chạy (`--timeout` của `queue:work`). Nếu nhỏ hơn, message hiện lại trong queue khi job chưa xong và worker khác nhận tiếp. Ngoài ra SQS Standard là *at-least-once*, nên job cần idempotent. Xem [chương 03](03-du-lieu-cache-search.md#sqs-cho-laravel-queue).
</details>
