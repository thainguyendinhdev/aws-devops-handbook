# DynamoDB & ElastiCache

> **Mục tiêu:**
> - Thiết kế bảng DynamoDB: partition key, sort key, GSI/LSI, tránh hot partition
> - Chọn capacity mode (on-demand vs provisioned), hiểu RCU/WCU
> - Dùng TTL, Streams, transaction, DAX, Global Tables
> - Dùng ElastiCache (Valkey/Redis OSS/Memcached) với các pattern cache: lazy loading, write-through, session store
>
> **Liên quan chứng chỉ:** SAA, DVA (rất nặng — đặc biệt DynamoDB), SOA
> **Chi phí lab:** DynamoDB on-demand + Always Free 25 GB → gần 0. ElastiCache Serverless Valkey tối thiểu ~0.0837 USD/giờ; `cache.t4g.micro` ~0.02 USD/giờ (cập nhật: 12/2026) → xoá ngay sau lab

## Khái niệm — DynamoDB

**DynamoDB** là NoSQL key-value/document **serverless**: không có server, scale gần như vô hạn, độ trễ một chữ số ms, nhân bản sẵn qua 3 AZ.

| Khái niệm | Ý nghĩa |
|---|---|
| **Table** | Tập item; không cần khai báo schema ngoài key |
| **Item** | Một bản ghi, tối đa **400 KB** |
| **Partition key (PK)** | Bắt buộc; hash quyết định partition lưu item |
| **Sort key (SK)** | Tuỳ chọn; PK + SK = khoá chính duy nhất; cho phép query theo khoảng (`begins_with`, `between`) |
| **GSI** (Global Secondary Index) | PK/SK khác hoàn toàn, tạo **bất kỳ lúc nào**, capacity riêng, chỉ **eventually consistent**. Tối đa 20/bảng |
| **LSI** (Local Secondary Index) | Cùng PK, SK khác, **chỉ tạo khi tạo bảng**, hỗ trợ strongly consistent, giới hạn 10 GB/partition key. Tối đa 5 |
| **Query** | Lấy theo PK (và điều kiện SK) — **hiệu quả** |
| **Scan** | Đọc toàn bảng — **tốn kém**, tránh trong đường dẫn chính |

### Capacity mode

| | **On-demand** | **Provisioned** (+ Auto Scaling) |
|---|---|---|
| Trả tiền | Theo request (giá on-demand đã giảm 50% từ 11/2024) | Theo RCU/WCU cấp phát mỗi giờ |
| Dùng khi | Tải không đoán trước, mới bắt đầu, **mặc định khuyến nghị** | Tải ổn định, dự đoán được, muốn tối ưu chi phí (có Reserved Capacity) |
| Throttling | Hiếm (có giới hạn tăng tốc đột ngột) | Khi vượt capacity → `ProvisionedThroughputExceededException` |

**Tính RCU/WCU** (provisioned):

| Đơn vị | Định nghĩa |
|---|---|
| **1 WCU** | 1 lần ghi/giây cho item ≤ **1 KB** (làm tròn lên theo KB). Transactional: ×2 |
| **1 RCU** | 1 lần đọc **strongly consistent**/giây hoặc **2** lần đọc **eventually consistent**/giây cho item ≤ **4 KB**. Transactional: ×2 |

> 📝 **Thi — ví dụ:** Đọc 10 item/giây, mỗi item 6 KB, strongly consistent → 6 KB làm tròn 8 KB = 2 RCU/lần → **20 RCU**. Nếu eventually consistent → **10 RCU**. Ghi 5 item/giây, mỗi item 2.5 KB → 3 WCU/lần → **15 WCU**.

### Thiết kế key

- PK cần **cardinality cao, phân bố đều** (userId, orderId). Tránh PK như `status`, `date` → **hot partition**.
- Mỗi partition: tối đa 3.000 RCU / 1.000 WCU. **Adaptive capacity** giúp nhưng không cứu được thiết kế tồi.
- Thiết kế **theo access pattern** (liệt kê câu hỏi ứng dụng sẽ hỏi trước), thường dùng *single-table design*.
- Ghi đột biến vào một key → **write sharding** (thêm hậu tố ngẫu nhiên `#0..#9`).

Ví dụ bảng `demo-orders`:

| PK | SK | Thuộc tính | Access pattern |
|---|---|---|---|
| `USER#u123` | `PROFILE` | name, email | Lấy hồ sơ user |
| `USER#u123` | `ORDER#2026-12-28#o987` | total, status | Đơn của user theo thời gian (`begins_with(SK,'ORDER#2026-12')`) |
| GSI1: `status` + `createdAt` | | | Đơn theo trạng thái (cẩn thận hot key nếu ít giá trị) |

### Tính năng

| Tính năng | Dùng để |
|---|---|
| **TTL** | Tự xoá item hết hạn (thuộc tính epoch giây), **miễn phí** — session, OTP, cache |
| **Streams** | Thay đổi item (24 giờ) → **Lambda** trigger, replication, audit, event-driven |
| **Kinesis Data Streams for DynamoDB** | Thay thế Streams khi cần giữ lâu hơn/nhiều consumer |
| **Transactions** | `TransactWriteItems`/`TransactGetItems` ACID tới 100 item |
| **Conditional write** | `ConditionExpression` — optimistic locking với thuộc tính `version` |
| **DAX** | Cache in-memory chuyên cho DynamoDB, **microsecond**, API tương thích — chỉ cần đổi client |
| **Global Tables** | Multi-region, multi-active (eventual hoặc *multi-region strong consistency*) |
| **PITR** | Khôi phục tới bất kỳ giây nào trong 35 ngày (có thể cấu hình 1–35) |
| **Export/Import S3** | Phân tích với Athena không ảnh hưởng bảng |
| **Zero-ETL** | Sang OpenSearch, Redshift |
| **Gateway VPC endpoint** | Truy cập từ private subnet không qua NAT (miễn phí) |

## Khái niệm — ElastiCache

| Engine | Đặc điểm | Dùng khi |
|---|---|---|
| **Valkey** | Fork open source của Redis (Linux Foundation), tương thích Redis OSS 7.2; **rẻ hơn** Redis OSS ~20% (node) / ~33% (serverless) trên ElastiCache | **Mặc định khuyến nghị** cho dự án mới |
| **Redis OSS** | Cấu trúc dữ liệu phong phú, replication, Multi-AZ auto failover, backup, pub/sub, Lua | Hệ thống đang dùng Redis |
| **Memcached** | Đơn giản, đa luồng, **không** replication/persistence | Cache thuần, scale ngang đơn giản |

| Tiêu chí | Valkey / Redis OSS | Memcached |
|---|---|---|
| Kiểu dữ liệu | String, hash, list, set, sorted set, stream, geo, JSON… | String |
| Multi-AZ + failover | Có | Không |
| Persistence / backup | Có | Không |
| Pub/Sub, Lua | Có | Không |
| Đa luồng | Valkey có cải thiện I/O threads | Có |

Triển khai: **Serverless** (không chọn node, tự scale, đơn giản nhất) hoặc **node-based cluster** (chọn node type, shards, replicas — rẻ hơn với tải ổn định).

### Pattern cache

| Pattern | Cách làm | Ưu | Nhược |
|---|---|---|---|
| **Lazy loading (cache-aside)** | Đọc cache → miss thì đọc DB rồi ghi cache (có TTL) | Chỉ cache cái được dùng; cache chết app vẫn chạy | Miss đầu tiên chậm (3 round-trip); dữ liệu có thể cũ |
| **Write-through** | Ghi DB đồng thời ghi cache | Cache luôn mới | Cache chứa cả dữ liệu không ai đọc; ghi chậm hơn |
| **TTL** | Kết hợp cả hai, đặt hạn sống | Giới hạn dữ liệu cũ | — |
| **Session store** | Lưu session web vào Valkey thay vì RAM server | App **stateless**, bỏ sticky session | — |

## Sơ đồ

```mermaid
flowchart LR
    APP[App ECS/Lambda] -->|1. GET product:42| C[(ElastiCache<br/>Valkey)]
    C -->|hit| APP
    APP -->|2. miss → SELECT| DB[(RDS / DynamoDB)]
    APP -->|3. SET product:42 EX 300| C
    DDB[(DynamoDB<br/>demo-orders)] -->|Streams| L[Lambda<br/>gửi email / cập nhật search]
    DDB -. TTL tự xoá .-> T[item hết hạn]
```

## Thực hành

### DynamoDB — CLI

```bash
aws dynamodb create-table --table-name demo-orders \
  --attribute-definitions AttributeName=PK,AttributeType=S AttributeName=SK,AttributeType=S \
                          AttributeName=status,AttributeType=S AttributeName=createdAt,AttributeType=S \
  --key-schema AttributeName=PK,KeyType=HASH AttributeName=SK,KeyType=RANGE \
  --billing-mode PAY_PER_REQUEST \
  --global-secondary-indexes '[{
    "IndexName": "GSI1-status-createdAt",
    "KeySchema": [{"AttributeName":"status","KeyType":"HASH"},{"AttributeName":"createdAt","KeyType":"RANGE"}],
    "Projection": {"ProjectionType":"ALL"}
  }]' \
  --stream-specification StreamEnabled=true,StreamViewType=NEW_AND_OLD_IMAGES \
  --tags Key=Project,Value=aws-handbook
aws dynamodb wait table-exists --table-name demo-orders

aws dynamodb update-time-to-live --table-name demo-orders \
  --time-to-live-specification Enabled=true,AttributeName=expiresAt
aws dynamodb update-continuous-backups --table-name demo-orders \
  --point-in-time-recovery-specification PointInTimeRecoveryEnabled=true

# Ghi
aws dynamodb put-item --table-name demo-orders --item '{
  "PK": {"S": "USER#u123"}, "SK": {"S": "ORDER#2026-12-28#o987"},
  "status": {"S": "PAID"}, "createdAt": {"S": "2026-12-28T10:00:00Z"},
  "total": {"N": "1500"}, "version": {"N": "1"}
}'

# Query đơn tháng 12 của user
aws dynamodb query --table-name demo-orders \
  --key-condition-expression "PK = :pk AND begins_with(SK, :p)" \
  --expression-attribute-values '{":pk":{"S":"USER#u123"},":p":{"S":"ORDER#2026-12"}}'

# Query qua GSI
aws dynamodb query --table-name demo-orders --index-name GSI1-status-createdAt \
  --key-condition-expression "#s = :s" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":s":{"S":"PAID"}}'

# Optimistic locking: chỉ cập nhật nếu version còn = 1
aws dynamodb update-item --table-name demo-orders \
  --key '{"PK":{"S":"USER#u123"},"SK":{"S":"ORDER#2026-12-28#o987"}}' \
  --update-expression "SET #s = :new, version = version + :one" \
  --condition-expression "version = :v" \
  --expression-attribute-names '{"#s":"status"}' \
  --expression-attribute-values '{":new":{"S":"SHIPPED"},":one":{"N":"1"},":v":{"N":"1"}}'
# Chạy lần 2 → ConditionalCheckFailedException
```

### DynamoDB — Node.js (Document Client)

```javascript
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, PutCommand, QueryCommand } from "@aws-sdk/lib-dynamodb";

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({ region: "ap-northeast-1" }));
const TABLE = "demo-orders";

export async function createSession(sessionId, userId) {
  await ddb.send(new PutCommand({
    TableName: TABLE,
    Item: {
      PK: `SESSION#${sessionId}`,
      SK: "META",
      userId,
      expiresAt: Math.floor(Date.now() / 1000) + 3600, // TTL: 1 giờ
    },
    ConditionExpression: "attribute_not_exists(PK)",
  }));
}

export async function listOrders(userId, month) {
  const { Items } = await ddb.send(new QueryCommand({
    TableName: TABLE,
    KeyConditionExpression: "PK = :pk AND begins_with(SK, :prefix)",
    ExpressionAttributeValues: { ":pk": `USER#${userId}`, ":prefix": `ORDER#${month}` },
    ScanIndexForward: false, // mới nhất trước
  }));
  return Items;
}
```

### DynamoDB — Terraform

```hcl
resource "aws_dynamodb_table" "orders" {
  name         = "demo-orders"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "PK"
  range_key    = "SK"

  attribute {
    name = "PK"
    type = "S"
  }
  attribute {
    name = "SK"
    type = "S"
  }
  attribute {
    name = "status"
    type = "S"
  }
  attribute {
    name = "createdAt"
    type = "S"
  }

  global_secondary_index {
    name            = "GSI1-status-createdAt"
    hash_key        = "status"
    range_key       = "createdAt"
    projection_type = "ALL"
  }

  ttl {
    attribute_name = "expiresAt"
    enabled        = true
  }

  point_in_time_recovery {
    enabled = true
  }

  stream_enabled   = true
  stream_view_type = "NEW_AND_OLD_IMAGES"
}
```

### ElastiCache Serverless (Valkey) — CLI

```bash
CACHE_SG=$(aws ec2 create-security-group --group-name demo-cache-sg --description "cache" \
  --vpc-id "$VPC_ID" --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$CACHE_SG" --protocol tcp --port 6379 --source-group "$APP_SG"

aws elasticache create-serverless-cache --serverless-cache-name demo-cache \
  --engine valkey --subnet-ids "$APP1" "$APP2" --security-group-ids "$CACHE_SG" \
  --cache-usage-limits 'DataStorage={Maximum=1,Unit=GB},ECPUPerSecond={Maximum=5000}'

# Chờ status available rồi lấy endpoint
aws elasticache describe-serverless-caches --serverless-cache-name demo-cache \
  --query 'ServerlessCaches[0].[Status,Endpoint.Address,Endpoint.Port]' --output text
```

Node-based (rẻ hơn cho lab ngắn, Terraform):

```hcl
resource "aws_elasticache_subnet_group" "main" {
  name       = "demo-cache-subnets"
  subnet_ids = module.vpc.private_subnets
}

resource "aws_elasticache_replication_group" "main" {
  replication_group_id       = "demo-valkey"
  description                = "demo cache"
  engine                     = "valkey"
  engine_version             = "8.0"
  node_type                  = "cache.t4g.micro"
  num_cache_clusters         = 2      # 1 primary + 1 replica
  automatic_failover_enabled = true
  multi_az_enabled           = true
  subnet_group_name          = aws_elasticache_subnet_group.main.name
  security_group_ids         = [aws_security_group.cache.id]
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
}
```

Kiểm tra từ EC2 (serverless cache **bắt buộc TLS**):

```bash
sudo dnf install -y valkey 2>/dev/null || sudo dnf install -y redis6
valkey-cli -h demo-cache-xxxx.serverless.apne1.cache.amazonaws.com -p 6379 --tls PING   # PONG
```

### Cache-aside trong Node.js

```javascript
import { createClient } from "redis"; // client Redis dùng được cho Valkey

const cache = createClient({ url: `rediss://${process.env.CACHE_HOST}:6379` });
await cache.connect();

export async function getProduct(id, db) {
  const key = `product:${id}`;
  const hit = await cache.get(key);
  if (hit) return JSON.parse(hit);                       // cache hit

  const [rows] = await db.query("SELECT * FROM products WHERE id = ?", [id]); // miss
  const product = rows[0] ?? null;
  if (product) await cache.set(key, JSON.stringify(product), { EX: 300 });    // TTL 5 phút
  return product;
}

export async function updateProduct(id, data, db) {
  await db.query("UPDATE products SET ? WHERE id = ?", [data, id]);
  await cache.del(`product:${id}`);                     // invalidate
}
```

## Kiểm tra kết quả

```bash
aws dynamodb describe-table --table-name demo-orders \
  --query 'Table.{Status:TableStatus,Mode:BillingModeSummary.BillingMode,Items:ItemCount,Stream:StreamSpecification}'
aws dynamodb describe-time-to-live --table-name demo-orders
```

## Dọn dẹp tài nguyên

```bash
aws dynamodb delete-table --table-name demo-orders
aws elasticache delete-serverless-cache --serverless-cache-name demo-cache
# hoặc: terraform destroy
# sau khi cache xoá xong:
aws ec2 delete-security-group --group-id "$CACHE_SG"
```

## Ghi nhớ cho kỳ thi

- Item ≤ 400 KB; dữ liệu lớn → lưu S3, DynamoDB giữ con trỏ.
- **Query > Scan**. Scan lớn → `Limit`, **parallel scan**, hoặc export S3.
- GSI: tạo bất kỳ lúc nào, eventual consistency, capacity riêng (GSI bị throttle có thể **throttle cả ghi vào bảng chính**). LSI: chỉ lúc tạo bảng, cùng PK.
- Throttling → kiểm tra hot partition, exponential backoff, on-demand, DAX cho đọc.
- **DAX** = cache microsecond cho DynamoDB; **ElastiCache** = cache tổng quát cho mọi DB.
- **DynamoDB Streams + Lambda** = xử lý thay đổi theo sự kiện.
- **Global Tables** = multi-region active-active.
- Session store cho app stateless → **ElastiCache** hoặc **DynamoDB (TTL)**.
- Cần cấu trúc dữ liệu phức tạp, HA, persistence → **Valkey/Redis OSS**; cache đơn giản đa luồng → **Memcached**.
- Bảng xếp hạng (leaderboard) → **sorted set** của Redis/Valkey.

## Câu hỏi ôn tập

**1.** Ứng dụng cần đọc 20 item/giây, mỗi item 3 KB, eventually consistent. Cần bao nhiêu RCU?

<details><summary>Đáp án</summary>

3 KB → làm tròn 4 KB = 1 RCU cho strong; eventual = 0.5 RCU/lần → 20 × 0.5 = **10 RCU**.
</details>

**2.** Bảng dùng `date` (YYYY-MM-DD) làm partition key, bị throttle mỗi ngày. Nguyên nhân và cách sửa?

<details><summary>Đáp án</summary>

**Hot partition**: mọi ghi trong ngày dồn vào một key. Chọn PK có cardinality cao (userId/orderId) hoặc **write sharding** (`2026-12-28#7`).
</details>

**3.** Cần tự động xoá session hết hạn trong DynamoDB mà không tốn WCU. Tính năng nào?

<details><summary>Đáp án</summary>

**TTL** (Time To Live).
</details>

**4.** Ứng dụng đọc DynamoDB rất nhiều, cần giảm độ trễ xuống microsecond mà sửa code ít nhất. Giải pháp?

<details><summary>Đáp án</summary>

**DAX** (API tương thích DynamoDB, chỉ đổi client/endpoint).
</details>

**5.** Web chạy sau ALB trên nhiều EC2 bị mất đăng nhập khi request rơi vào instance khác. Giải pháp không dùng sticky session?

<details><summary>Đáp án</summary>

Lưu session ở **ElastiCache (Valkey/Redis)** hoặc **DynamoDB** → app stateless.
</details>
