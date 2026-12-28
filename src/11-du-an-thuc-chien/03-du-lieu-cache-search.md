# Database, Redis, OpenSearch, S3, SQS

> **Mục tiêu:**
> - Cấu hình RDS MySQL, ElastiCache Valkey, OpenSearch, SQS, S3 cho một web app thật
> - Kết nối Laravel tới từng dịch vụ (TLS, IAM, không có access key) và biết key tương ứng ở stack khác
> - Tránh các lỗi kinh điển: hết connection DB, mất session, job chạy trùng, reindex làm sập search
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA, DEA (OpenSearch)
> **Chi phí lab:** dev ≈ RDS t4g.micro 20 + Valkey t4g.micro 15 + OpenSearch t3.small 40 USD/tháng; SQS/S3 gần như 0 (cập nhật: 12/2026)

Kiến thức dịch vụ ở [RDS & Aurora](../05-storage-database/04-rds-aurora.md), [DynamoDB & ElastiCache](../05-storage-database/05-dynamodb-elasticache.md), [S3](../05-storage-database/01-s3.md), [Serverless: SQS/SNS](../10-nang-cao/03-serverless.md). Cách đưa endpoint/mật khẩu vào app: [Quản lý cấu hình & biến môi trường](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md).

## Nguyên tắc chung

| Nguyên tắc | Áp dụng |
|---|---|
| **Không có access key trong app** | SQS, S3, OpenSearch dùng credential của **task role** (AWS SDK tự lấy). Chỉ DB và Redis dùng mật khẩu/token, lấy từ Secrets Manager |
| **Mã hoá cả khi lưu và khi truyền** | RDS/ElastiCache/OpenSearch bật encryption at rest (KMS); TLS khi kết nối |
| **Tầng dữ liệu private** | `publicly_accessible = false`, SG chỉ cho api-sg/worker-sg (xem [chương 01](01-mang-va-cong.md)) |
| **Tính trước số kết nối** | Mỗi task, mỗi process đều mở kết nối; scale task = nhân số kết nối |
| **Dữ liệu tìm kiếm là bản sao** | Nguồn sự thật là MySQL; OpenSearch luôn có thể build lại từ DB |

```mermaid
flowchart LR
    API[api task<br/>task role: demo-env-api-task] -->|3306 TLS<br/>user/pass từ Secrets Manager| RDS[(RDS MySQL)]
    API -->|6379 TLS| RED[(Valkey)]
    API -->|443 HTTPS + SigV4| OS[(OpenSearch)]
    API -->|SendMessage| SQS[[SQS demo-env-jobs]]
    API -->|presign PUT/GET| S3[(S3 demo-env-uploads)]
    SQS --> WK[worker task]
    SQS -. quá maxReceiveCount .-> DLQ[[demo-env-jobs-dlq]]
    WK --> RDS & RED & OS
```

## RDS MySQL 8.4

### Parameter group

Tạo **custom parameter group** ngay từ đầu (đổi parameter group sau này cần reboot):

| Parameter | Giá trị | Vì sao |
|---|---|---|
| `character_set_server` | `utf8mb4` | Tiếng Việt, tiếng Nhật, emoji |
| `collation_server` | `utf8mb4_0900_ai_ci` | Collation mặc định của MySQL 8 |
| `time_zone` | `UTC` (để mặc định) | App tự đổi múi giờ khi hiển thị. Đừng đặt `Asia/Tokyo` ở DB rồi lại đặt `APP_TIMEZONE` khác |
| `slow_query_log` | `1` | Bắt query chậm |
| `long_query_time` | `1` | Ghi query > 1 giây |
| `log_output` | `FILE` | Để export sang CloudWatch Logs (`enabled_cloudwatch_logs_exports = ["error", "slowquery"]`) |
| `require_secure_transport` | `1` (stg/prd) | Bắt buộc TLS |
| `max_connections` | mặc định theo RAM (có thể đặt cụ thể) | Xem phần tính kết nối dưới đây |

### Tính số kết nối (rất hay bị bỏ qua)

php-fpm mở **một kết nối DB cho mỗi worker process** đang xử lý request:

```
Kết nối tối đa ≈ (số task api × pm.max_children) + (số task worker × số process queue:work) + scheduler + migration + dự phòng
Ví dụ prd:   10 task × 20 children = 200  +  4 worker × 1 = 4  +  ~10  ≈ 215
```

Với `db.t4g.micro` (1 GB RAM), `max_connections` mặc định chỉ khoảng 60–90. Scale API lên 10 task là DB từ chối kết nối (`SQLSTATE[HY000] [1040] Too many connections`).

Cách xử lý, theo thứ tự ưu tiên:

1. Giảm `pm.max_children` cho vừa CPU của task (0.5 vCPU thường chỉ cần 8–12).
2. Chọn instance DB đủ lớn cho prd.
3. Dùng **RDS Proxy**: gộp kết nối (connection pooling), failover Multi-AZ nhanh hơn (app không phải chờ DNS đổi), bắt buộc IAM/Secrets Manager. Đáng dùng khi: nhiều task, có Lambda, hoặc cần failover < vài giây. Giá tính theo vCPU của DB (~0.015 USD/vCPU/giờ, cập nhật: 12/2026).

| Stack | Ai mở kết nối | Cấu hình pool |
|---|---|---|
| Laravel (php-fpm) | Mỗi worker php-fpm 1 kết nối, đóng cuối request (không pool) | `pm.max_children` |
| Laravel Octane / FrankenPHP | Mỗi worker giữ kết nối lâu dài | Số worker Octane |
| Node (Prisma/TypeORM/knex) | Pool trong process | `connection_limit` / `pool.max` (mặc định ~10) |
| Django | Mỗi gunicorn worker 1 kết nối, `CONN_MAX_AGE` giữ lại | Số worker × 1 |
| Spring Boot (HikariCP) | Pool trong JVM | `spring.datasource.hikari.maximum-pool-size` (mặc định 10) |
| Go (`database/sql`) | Pool trong process | `SetMaxOpenConns` |

### Kết nối từ Laravel

```dotenv
DB_CONNECTION=mysql
DB_HOST=demo-prd-mysql.xxxx.ap-northeast-1.rds.amazonaws.com   # Parameter Store /demo/prd/api/DB_HOST
DB_PORT=3306
DB_DATABASE=app
DB_USERNAME=...   # secret RDS managed :username::
DB_PASSWORD=...   # secret RDS managed :password::
MYSQL_ATTR_SSL_CA=/etc/ssl/certs/rds-global-bundle.pem          # khi require_secure_transport=1
```

Muốn dùng TLS, tải [bundle chứng chỉ RDS](https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem) vào image php (`ADD https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem /etc/ssl/certs/rds-global-bundle.pem`). Laravel đọc `MYSQL_ATTR_SSL_CA` trong `config/database.php` có sẵn.

> 💡 **Mẹo:** RDS **managed master password** (`manage_master_user_password = true`) do RDS tự tạo và tự rotate trong Secrets Manager. ECS chỉ inject lúc task khởi động, nên sau khi rotate, task cũ vẫn dùng mật khẩu cũ cho đến khi bị thay. Với prd, tạo **user riêng cho app** (không dùng master), quyền giới hạn ở schema `app`; master user chỉ dùng cho migration/quản trị.

## ElastiCache Valkey 8

### Chọn chế độ

| | Cluster mode **disabled** | Cluster mode **enabled** | **Serverless** |
|---|---|---|---|
| Shard | 1 (1 primary + tối đa 5 replica) | Nhiều shard, dữ liệu chia theo slot | Tự động |
| Dung lượng | Giới hạn bởi 1 node | Mở rộng ngang | Tự động |
| Nhiều database (`SELECT 1`) | ✅ | ❌ (chỉ DB 0) | ❌ |
| Laravel | `phpredis` bình thường | Cấu hình `clusters` trong `config/database.php` | Như cluster mode |
| Dùng khi | **Hầu hết web app** | Dataset > RAM 1 node, ghi rất nhiều | Không muốn chọn node size, tải thất thường |

Dự án ví dụ dùng **cluster mode disabled**, prd có 1 primary + 1 replica, Multi-AZ, automatic failover. App kết nối **primary endpoint** (`master.demo-prd-valkey.xxxx.apne1.cache.amazonaws.com`); endpoint này tự trỏ sang node mới khi failover.

### TLS và xác thực

Bật **in-transit encryption** thì client **bắt buộc** nói TLS. Kết nối bằng `tcp` sẽ thấy treo hoặc `read error on connection`.

Laravel không có key `scheme` trong config Redis mặc định, nên thêm vào `config/database.php`:

```php
'redis' => [
    'client' => env('REDIS_CLIENT', 'phpredis'),

    'default' => [
        'scheme'   => env('REDIS_SCHEME', 'tcp'),   // 'tls' trên AWS
        'host'     => env('REDIS_HOST', '127.0.0.1'),
        'username' => env('REDIS_USERNAME'),
        'password' => env('REDIS_PASSWORD'),
        'port'     => env('REDIS_PORT', '6379'),
        'database' => env('REDIS_DB', '0'),
    ],

    'cache' => [
        'scheme'   => env('REDIS_SCHEME', 'tcp'),
        'host'     => env('REDIS_HOST', '127.0.0.1'),
        'username' => env('REDIS_USERNAME'),
        'password' => env('REDIS_PASSWORD'),
        'port'     => env('REDIS_PORT', '6379'),
        'database' => env('REDIS_CACHE_DB', '1'),
    ],
],
```

Hoặc gọn hơn: `REDIS_URL=tls://master.demo-prd-valkey.xxxx.apne1.cache.amazonaws.com:6379`.

Xác thực: bật **AUTH token** hoặc **RBAC user group** (Valkey/Redis 6+). Lưu token trong Secrets Manager và inject vào `REDIS_PASSWORD`. SG đã giới hạn nguồn, AUTH là lớp bảo vệ thứ hai.

### Session, cache, lock

```dotenv
CACHE_STORE=redis        # DB 1
SESSION_DRIVER=redis     # DB 0 (connection default)
```

| Tình huống | Lưu ý |
|---|---|
| Cache và session chung một cluster | Đặt `maxmemory-policy = volatile-lru` (mặc định của ElastiCache): chỉ xoá key có TTL. Session và cache Laravel đều có TTL |
| Chỉ dùng làm cache | `allkeys-lru` |
| Lock (`Cache::lock`, `onOneServer()`, `WithoutOverlapping`) | Cần store dùng chung như Redis; không dùng `file`/`array` khi có nhiều task |
| Hết bộ nhớ | Alarm metric `DatabaseMemoryUsagePercentage` > 80%, `Evictions` tăng đột ngột |

## Amazon OpenSearch Service

### Dựng domain

| Cấu hình | dev | prd | Ghi chú |
|---|---|---|---|
| Engine | OpenSearch 2.x (bản mới nhất được hỗ trợ) | như dev | API tương thích Elasticsearch 7.10; client ES 8.x **không** tương thích |
| Data node | 1 × `t3.small.search` | 2–3 × `m7g.large.search`, Multi-AZ | Instance `t3` không hợp cho tải thật (CPU credit) |
| Dedicated master | Không | 3 node khi cluster ≥ 3 data node hoặc quan trọng | Giúp cluster ổn định |
| Storage | EBS gp3 10 GB | gp3 theo dữ liệu × (1 + số replica) × 1.25 | Để dư ≥ 25% |
| Network | **VPC access**, subnet data, SG `os-sg` | như dev | **Không đổi được** từ public sang VPC sau khi tạo |
| Mã hoá | at rest + node-to-node + HTTPS bắt buộc | như dev | |
| Truy cập | Access policy cho phép **task role** | IAM hoặc fine-grained access control | Xem dưới |

**Shard:** mục tiêu mỗi shard 10–50 GB. Index 5 GB thì dùng 1 primary shard + 1 replica là đủ. Quá nhiều shard nhỏ làm tốn heap của cluster.

### Xác thực: IAM SigV4 (khuyến nghị) hay master user

| | IAM + SigV4 | Fine-grained access control (FGAC) + master user |
|---|---|---|
| App xác thực bằng | Credential của task role, mỗi request được **ký SigV4** | Username/password (basic auth) hoặc IAM được map sang role nội bộ |
| Secret phải quản lý | Không | Mật khẩu master user |
| Phân quyền | Theo index trong access policy / IAM policy | Chi tiết tới index, document, field; có OpenSearch Dashboards với user riêng |
| Dùng khi | App backend gọi vào (trường hợp của chúng ta) | Nhiều team dùng Dashboards, cần phân quyền theo field |

Access policy của domain (IAM):

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "AWS": [
      "arn:aws:iam::<ACCOUNT_ID>:role/demo-prd-api-task",
      "arn:aws:iam::<ACCOUNT_ID>:role/demo-prd-worker-task"
    ]},
    "Action": ["es:ESHttpGet", "es:ESHttpPost", "es:ESHttpPut", "es:ESHttpDelete", "es:ESHttpHead"],
    "Resource": "arn:aws:es:ap-northeast-1:<ACCOUNT_ID>:domain/demo-prd-search/*"
  }]
}
```

Có thể dùng FGAC và IAM cùng lúc: bật FGAC, chọn IAM ARN làm master user, rồi map task role vào backend role với quyền theo index.

### Kết nối từ Laravel (opensearch-php + SigV4)

```bash
composer require opensearch-project/opensearch-php aws/aws-sdk-php
```

```php
// app/Providers/AppServiceProvider.php
use OpenSearch\Client;
use OpenSearch\ClientBuilder;

public function register(): void
{
    $this->app->singleton(Client::class, function () {
        $builder = ClientBuilder::create()
            ->setHosts([config('services.opensearch.host')]);

        if (config('services.opensearch.auth') === 'sigv4') {
            // Ký request bằng credential của task role (AWS SDK default provider chain)
            $builder->setSigV4Region(config('services.opensearch.region'))
                    ->setSigV4Service('es')          // 'aoss' cho OpenSearch Serverless
                    ->setSigV4CredentialProvider(true);
        }

        return $builder->build();
    });
}
```

```php
// config/services.php
'opensearch' => [
    'host'   => env('OPENSEARCH_HOST', 'http://localhost:9200'),
    'auth'   => env('OPENSEARCH_AUTH', 'none'),      // none | sigv4
    'region' => env('AWS_DEFAULT_REGION', 'ap-northeast-1'),
    'prefix' => env('OPENSEARCH_INDEX_PREFIX', ''),
],
```

> ⚠️ **Cảnh báo:** Các bản `opensearch-php` mới (2.4+) chuyển sang tạo client qua factory (PSR-18, Guzzle/Symfony HTTP client). `ClientBuilder` vẫn chạy nhưng có cảnh báo deprecated. Xem README của thư viện cho phiên bản bạn cài (cập nhật: 12/2026).

Laravel Scout không có driver OpenSearch chính thức. Bạn có thể dùng package cộng đồng, hoặc tự viết service gọi client như trên (thường rõ ràng hơn cho tìm kiếm phức tạp).

### Index alias: reindex không downtime

Không bao giờ để app trỏ thẳng vào tên index thật. Dùng **alias**:

```mermaid
flowchart LR
    APP[App đọc/ghi alias<br/>prd_products] --> AL{{alias}}
    AL -->|trước| V1[(prd_products_v1)]
    AL -.->|sau khi swap| V2[(prd_products_v2<br/>mapping mới)]
```

```bash
# 1. Tạo index mới với mapping mới
PUT /prd_products_v2   { "settings": {...}, "mappings": {...} }

# 2. Đổ dữ liệu (từ DB bằng job artisan, hoặc _reindex từ v1)
POST /_reindex  { "source": {"index": "prd_products_v1"}, "dest": {"index": "prd_products_v2"} }

# 3. Đổi alias nguyên tử (atomic): cả 2 action trong một request
POST /_aliases
{ "actions": [
    { "remove": { "index": "prd_products_v1", "alias": "prd_products" } },
    { "add":    { "index": "prd_products_v2", "alias": "prd_products" } }
] }

# 4. Kiểm tra ổn định rồi xoá v1
DELETE /prd_products_v1
```

Trong lúc reindex, job ghi mới phải ghi vào **cả hai** index (hoặc ghi lại phần chênh lệch sau khi swap).

### Khi nào dùng OpenSearch Serverless?

| | Domain (managed cluster) | Serverless |
|---|---|---|
| Quản lý | Chọn instance, shard, version | Không có cluster, tự scale theo OCU |
| Chi phí tối thiểu | Từ 1 node t3.small (~40 USD/tháng) | Có mức OCU tối thiểu, thường **đắt hơn** domain nhỏ cho dev |
| Hợp với | Tải ổn định, cần tinh chỉnh | Tải thất thường, log/time-series, không muốn vận hành |
| Ký SigV4 với service | `es` | `aoss` |

## SQS cho Laravel queue

### Tạo queue

| Thuộc tính | Giá trị | Vì sao |
|---|---|---|
| Loại | Standard | Thông lượng không giới hạn, at-least-once. FIFO khi cần thứ tự/không trùng |
| `VisibilityTimeout` | **120 giây** | Phải **lớn hơn** `--timeout` của worker (90s) |
| `ReceiveMessageWaitTimeSeconds` | 20 | Long polling, giảm số request rỗng → giảm tiền |
| `MessageRetentionPeriod` | 4 ngày (mặc định) – 14 ngày | |
| Redrive policy | DLQ `demo-<env>-jobs-dlq`, `maxReceiveCount = 5` | Message lỗi lặp lại sẽ sang DLQ thay vì quay vòng mãi |
| Mã hoá | SSE-SQS | |

```mermaid
sequenceDiagram
    participant API as api
    participant Q as SQS demo-env-jobs
    participant W as worker (queue:work --timeout=90)
    participant D as DLQ
    API->>Q: SendMessage (job SendOrderMail)
    W->>Q: ReceiveMessage (long poll 20s)
    Q-->>W: message, ẩn trong 120s (visibility timeout)
    alt job thành công
        W->>Q: DeleteMessage
    else job lỗi / worker chết
        Note over Q: hết 120s → message hiện lại, ReceiveCount + 1
        Q-->>W: nhận lại
        Q->>D: ReceiveCount > 5 → chuyển sang DLQ
    end
```

### Cấu hình Laravel

```dotenv
QUEUE_CONNECTION=sqs
SQS_PREFIX=https://sqs.ap-northeast-1.amazonaws.com/<ACCOUNT_ID>
SQS_QUEUE=demo-prd-jobs
AWS_DEFAULT_REGION=ap-northeast-1
# KHÔNG đặt AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY:
# key/secret để trống → Laravel để AWS SDK tự dùng credential của task role
```

Worker: `php artisan queue:work sqs --tries=3 --timeout=90 --max-time=3600`.

| Cấu hình | Quan hệ |
|---|---|
| `--timeout` (90) < `VisibilityTimeout` (120) | Nếu ngược lại, job chưa xong đã hiện lại và worker khác chạy trùng |
| `--tries` (3) ≤ `maxReceiveCount` (5) | Laravel tự đánh dấu job thất bại (bảng `failed_jobs`) sau 3 lần; DLQ bắt các trường hợp worker chết giữa chừng |
| `--max-time=3600` | Worker tự thoát sau 1 giờ để giải phóng bộ nhớ; ECS khởi động lại task |
| Job idempotent | SQS Standard có thể giao **trùng**; job phải chạy 2 lần vẫn đúng (kiểm tra trạng thái trước khi gửi mail, dùng khoá unique…) |

**Scale worker theo queue:** target tracking trên metric tính toán *backlog per task* = `ApproximateNumberOfMessagesVisible` / số task đang chạy. Alarm cho `ApproximateNumberOfMessagesVisible` của **DLQ > 0**.

### Quyền IAM (task role)

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Sid": "ApiSend", "Effect": "Allow",
      "Action": ["sqs:SendMessage", "sqs:GetQueueAttributes", "sqs:GetQueueUrl"],
      "Resource": "arn:aws:sqs:ap-northeast-1:<ACCOUNT_ID>:demo-prd-jobs" },
    { "Sid": "WorkerConsume", "Effect": "Allow",
      "Action": ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:ChangeMessageVisibility", "sqs:GetQueueAttributes", "sqs:GetQueueUrl"],
      "Resource": "arn:aws:sqs:ap-northeast-1:<ACCOUNT_ID>:demo-prd-jobs" }
  ]
}
```

Statement `ApiSend` gắn vào role của api, `WorkerConsume` gắn vào role của worker. Trên thực tế api cũng hay cần cả hai (khi chạy job `sync` để test), nên cân nhắc.

## S3 cho file upload

### Cấu hình bucket

- **Block Public Access: bật hết.** File công khai (ảnh sản phẩm) phục vụ qua CloudFront + OAC, không public bucket.
- Versioning bật ở prd; lifecycle xoá version cũ sau 30 ngày, xoá `tmp/` sau 1 ngày.
- CORS cho phép trình duyệt `PUT` trực tiếp:

```json
[{
  "AllowedOrigins": ["https://app.example.com"],
  "AllowedMethods": ["PUT", "GET"],
  "AllowedHeaders": ["*"],
  "ExposeHeaders": ["ETag"],
  "MaxAgeSeconds": 3000
}]
```

### Laravel + presigned URL

```bash
composer require league/flysystem-aws-s3-v3 "^3.0"
```

```dotenv
FILESYSTEM_DISK=s3
AWS_BUCKET=demo-prd-uploads
AWS_DEFAULT_REGION=ap-northeast-1
# Không có AWS_ACCESS_KEY_ID: dùng task role
```

```php
// Trả URL để trình duyệt upload thẳng lên S3 (API không phải nhận file)
public function presign(Request $request)
{
    $path = 'uploads/'.Str::uuid().'.'.$request->string('ext');

    ['url' => $url, 'headers' => $headers] = Storage::disk('s3')
        ->temporaryUploadUrl($path, now()->addMinutes(5));

    return ['url' => $url, 'headers' => $headers, 'path' => $path];
}

// URL xem file private có hạn
$viewUrl = Storage::disk('s3')->temporaryUrl($path, now()->addMinutes(10));
```

```mermaid
sequenceDiagram
    actor B as Trình duyệt
    participant API as api
    participant S3 as S3
    B->>API: POST /uploads/presign {ext: "jpg"}
    API-->>B: { url (ký sẵn, hết hạn 5 phút), path }
    B->>S3: PUT url (file 10 MB)
    S3-->>B: 200
    B->>API: POST /products {image_path: path}
```

Task role cần `s3:PutObject`, `s3:GetObject` (và `s3:DeleteObject` nếu có xoá) trên `arn:aws:s3:::demo-prd-uploads/*`. URL ký sẵn mang quyền của **người ký** (task role).

## Key cấu hình theo stack

Cùng một thông tin, mỗi framework đặt tên khác nhau:

| Thông tin | Laravel `.env` | Node (Prisma, ioredis, AWS SDK v3) | Django `settings.py` (thường đọc env) | Spring Boot `application.yml` |
|---|---|---|---|---|
| DB | `DB_HOST`, `DB_PORT`, `DB_DATABASE`, `DB_USERNAME`, `DB_PASSWORD` | `DATABASE_URL=mysql://user:pass@host:3306/app?sslaccept=strict` | `DATABASES['default']` từ `DB_HOST`… hoặc `DATABASE_URL` (dj-database-url) | `spring.datasource.url=jdbc:mysql://host:3306/app?sslMode=VERIFY_IDENTITY`, `.username`, `.password` |
| Redis | `REDIS_HOST`, `REDIS_PORT`, `REDIS_SCHEME=tls`, `REDIS_PASSWORD` | `REDIS_URL=rediss://:token@host:6379` (`rediss` = TLS) | `CACHES` với `LOCATION="rediss://host:6379/1"` | `spring.data.redis.host`, `.port`, `.ssl.enabled=true`, `.password` |
| OpenSearch | `OPENSEARCH_HOST`, `OPENSEARCH_AUTH=sigv4` | `@opensearch-project/opensearch` + `AwsSigv4Signer` | `opensearch-py` + `AWSV4SignerAuth` | `opensearch-java` + `AwsSdk2Transport` |
| Queue | `QUEUE_CONNECTION=sqs`, `SQS_PREFIX`, `SQS_QUEUE` | `JOBS_QUEUE_URL` (`@aws-sdk/client-sqs`) | Celery `broker_url="sqs://"` + `broker_transport_options` | `spring.cloud.aws.sqs.*`, `@SqsListener("demo-prd-jobs")` |
| File | `FILESYSTEM_DISK=s3`, `AWS_BUCKET` | `UPLOAD_BUCKET` (`@aws-sdk/client-s3`, `s3-request-presigner`) | `django-storages`: `AWS_STORAGE_BUCKET_NAME` | `spring.cloud.aws.s3.*` |
| Region | `AWS_DEFAULT_REGION` | `AWS_REGION` | `AWS_DEFAULT_REGION` | `spring.cloud.aws.region.static` |
| Credential | Không đặt → task role | Không đặt → task role | Không đặt → task role | Không đặt → task role |

> 💡 **Mẹo:** Spring Boot tự map biến môi trường sang property: `SPRING_DATASOURCE_URL` → `spring.datasource.url`. Vì vậy trong task definition bạn vẫn chỉ cần khai báo biến môi trường, giống mọi stack khác.

## Kiểm tra kết quả

Từ container php của task api (`aws ecs execute-command ... --container php`):

```bash
php artisan tinker --execute="dump(DB::select('select version() v, @@character_set_server cs'));"
php artisan tinker --execute="Cache::put('ping','pong',60); dump(Cache::get('ping'));"
php artisan tinker --execute="dump(app(OpenSearch\Client::class)->info()['version']['number']);"
php artisan tinker --execute="dispatch(fn () => logger('hello from queue'));"   # xem log worker
php artisan tinker --execute="dump(Storage::put('healthcheck.txt','ok'));"
```

```bash
# Số message đang chờ và trong DLQ
aws sqs get-queue-attributes --queue-url "$SQS_PREFIX/demo-dev-jobs" \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
aws sqs get-queue-attributes --queue-url "$SQS_PREFIX/demo-dev-jobs-dlq" \
  --attribute-names ApproximateNumberOfMessages
```

## Dọn dẹp tài nguyên

Tạo bằng Terraform thì `terraform destroy` ở [chương 04](04-terraform.md). Lưu ý:

- RDS: `skip_final_snapshot = true` ở dev; prd giữ final snapshot (tốn tiền lưu trữ, nhớ xoá khi không cần).
- S3: bucket phải rỗng (kể cả mọi version) mới xoá được; dev đặt `force_destroy = true`.
- OpenSearch: xoá domain mất 10–20 phút; snapshot tự động bị xoá theo.
- Secrets Manager: secret xoá có thời gian chờ 7–30 ngày (dev đặt `recovery_window_in_days = 0`).

## Ghi nhớ cho kỳ thi

- **RDS Proxy**: connection pooling, failover nhanh hơn, dùng IAM/Secrets Manager; hợp với Lambda và app nhiều kết nối.
- **Multi-AZ** = HA (standby đồng bộ, không đọc được với RDS thường); **Read Replica** = scale đọc (bất đồng bộ).
- ElastiCache: **Redis/Valkey** có replication, persistence, pub/sub, sorted set; **Memcached** đa luồng, không replication. Lưu session để app stateless.
- SQS: **visibility timeout** > thời gian xử lý; **long polling** giảm chi phí; **DLQ** cho message lỗi; FIFO cho thứ tự + exactly-once processing (300 TPS/3.000 với batching, cao hơn với high-throughput mode).
- OpenSearch: domain trong VPC không đổi sang public được; xác thực bằng IAM/SigV4 hoặc FGAC; dùng alias để reindex.
- S3 upload lớn từ client → **presigned URL**; file > 100 MB → **multipart upload**.

## Câu hỏi ôn tập

**1.** Sau khi tăng service api từ 4 lên 12 task trong đợt sale, log đầy lỗi `Too many connections`. Nêu 3 cách xử lý.

<details>
<summary>Đáp án</summary>

(1) Giảm `pm.max_children` của php-fpm cho phù hợp CPU của task; (2) nâng instance class của RDS (max_connections tăng theo RAM) hoặc đặt `max_connections` cao hơn trong parameter group; (3) đặt **RDS Proxy** giữa app và DB để gộp kết nối. Đồng thời đặt Auto Scaling `max_capacity` dựa trên số kết nối DB chịu được.
</details>

**2.** Bật in-transit encryption cho ElastiCache xong, Laravel báo `read error on connection`. Sửa gì?

<details>
<summary>Đáp án</summary>

Client vẫn kết nối bằng TCP thường trong khi server yêu cầu TLS. Đặt `REDIS_SCHEME=tls` (và thêm key `scheme` vào `config/database.php`) hoặc `REDIS_URL=tls://host:6379`. Nếu bật AUTH thì thêm `REDIS_PASSWORD`.
</details>

**3.** Job tạo báo cáo mất ~3 phút. Thỉnh thoảng báo cáo bị tạo 2 lần. Queue SQS có visibility timeout 30 giây. Giải thích và sửa.

<details>
<summary>Đáp án</summary>

Sau 30 giây message hiện lại trong queue khi job chưa xong, nên worker khác nhận và chạy lại. Đặt visibility timeout > thời gian chạy tối đa (vd 300s) và `--timeout` của worker nhỏ hơn nó. Đồng thời làm job idempotent. Lưu ý Fargate chỉ cho `stopTimeout` tối đa 120s, nên job dài có thể bị cắt khi deploy; cân nhắc chia nhỏ job.
</details>

**4.** Cần đổi mapping của index `products` (thêm analyzer tiếng Việt) mà search không được gián đoạn. Các bước?

<details>
<summary>Đáp án</summary>

App luôn dùng alias `prd_products`. Tạo `prd_products_v2` với mapping mới → đổ dữ liệu (reindex từ v1 hoặc từ DB) → trong lúc đó ghi song song vào cả hai → dùng `POST /_aliases` để remove v1 và add v2 trong **một** request (atomic) → theo dõi → xoá v1.
</details>

**5.** Đồng nghiệp đề xuất lưu `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` của một IAM user trong Parameter Store để Laravel upload S3. Bạn phản biện thế nào?

<details>
<summary>Đáp án</summary>

Không cần key dài hạn: gắn quyền S3 vào **task role**, AWS SDK tự lấy credential tạm thời (tự xoay vòng) từ endpoint metadata của ECS. Để trống key/secret trong config Laravel. Key dài hạn có thể lộ, phải tự rotate và khó giới hạn theo service.
</details>
