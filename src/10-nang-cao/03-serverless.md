# Serverless: Lambda, API Gateway, SQS/SNS/EventBridge

> **Mục tiêu:**
> - Hiểu sâu **Lambda**: runtime, execution environment, cold start, concurrency, layers, SnapStart
> - Chọn đúng **API Gateway REST vs HTTP API**, **SQS Standard vs FIFO**, **SNS**, **EventBridge**, **Step Functions**
> - Lab: API serverless **HTTP API → Lambda → DynamoDB** + xử lý bất đồng bộ qua **SQS**, dựng bằng Terraform
> - Biết khi nào serverless tốt hơn ECS và ngược lại
>
> **Liên quan chứng chỉ:** DVA (rất nhiều), SAA, DOP, SAP
> **Chi phí lab:** gần như 0 — Lambda 1 triệu request + 400,000 GB-giây/tháng miễn phí, DynamoDB on-demand, SQS 1 triệu request miễn phí (cập nhật: 12/2026)

## Khái niệm

### Lambda hoạt động thế nào

```mermaid
sequenceDiagram
    participant E as Event source<br/>(API GW, SQS, S3, EventBridge)
    participant L as Lambda service
    participant X as Execution environment<br/>(micro-VM Firecracker)
    E->>L: Invoke
    alt Không có môi trường rảnh → COLD START
        L->>X: Tạo micro-VM, tải code/layer
        X->>X: Init runtime + chạy code NGOÀI handler<br/>(import SDK, tạo DB client)
    end
    L->>X: Gọi handler(event, context)
    X-->>L: Kết quả
    Note over X: Môi trường được giữ lại một thời gian<br/>→ lần gọi sau là WARM START (không init lại)
```

| Khái niệm | Giá trị / ghi chú |
|---|---|
| Runtime | Node.js 22/24, Python 3.12/3.13, Java 21, .NET 8, Ruby, `provided.al2023` (Go/Rust/custom), hoặc **container image** (≤ 10 GB) (cập nhật: 12/2026) |
| Memory | 128 MB – 10,240 MB; **CPU tỷ lệ thuận với memory** (1,769 MB ≈ 1 vCPU) |
| Timeout | Tối đa **15 phút** |
| `/tmp` | 512 MB – 10 GB |
| Package | Zip ≤ 50 MB (upload trực tiếp), 250 MB giải nén (kể cả layer) |
| Kiến trúc | `x86_64` hoặc `arm64` (Graviton — rẻ hơn ~20%) |
| Giá | Theo số request + GB-giây (làm tròn tới 1 ms) |

### Cách gọi Lambda

| Kiểu | Ví dụ nguồn | Retry | Ghi chú |
|---|---|---|---|
| **Synchronous** | API Gateway, ALB, SDK `Invoke` | Không (client tự retry) | Lỗi trả thẳng về client |
| **Asynchronous** | S3, SNS, EventBridge | Lambda tự retry 2 lần | Cấu hình **on-failure destination** / DLQ |
| **Event source mapping** (poll) | SQS, Kinesis, DynamoDB Streams, Kafka | Theo batch, tới khi message hết hạn / maxReceiveCount | **Partial batch response** để chỉ retry message lỗi |

### Concurrency

- **Concurrency** = số request đang xử lý **cùng lúc**. Ước tính: `requests/giây × thời gian chạy trung bình (giây)`. Ví dụ 100 req/s × 0.2 s = 20.
- Quota mặc định **1,000 / region / account** (xin tăng được) — chia sẻ cho **mọi** function.
- **Reserved concurrency** — dành riêng N cho một function **và** giới hạn tối đa N (dùng để bảo vệ DB phía sau khỏi bị quá tải). Đặt = 0 để "tắt" function.
- **Provisioned concurrency** — giữ sẵn N môi trường đã init → **không cold start**, tính phí theo giờ.
- Vượt giới hạn → **throttle** (`429` với sync; async/SQS thì tự retry).

### Giảm cold start

| Cách | Hiệu quả |
|---|---|
| Khởi tạo client/kết nối **ngoài handler** | Dùng lại qua các lần gọi warm |
| Package nhỏ, bundle (esbuild), chỉ import SDK v3 module cần dùng | Init nhanh hơn |
| Tăng memory (thêm CPU) | Init + chạy nhanh hơn, có khi còn rẻ hơn |
| **SnapStart** (Java, Python, .NET) | Chụp snapshot môi trường sau init, khôi phục thay vì init lại |
| **Provisioned concurrency** | Loại bỏ cold start cho N môi trường |
| Tránh đặt Lambda trong VPC nếu không cần | (Hiện nay ảnh hưởng nhỏ nhờ Hyperplane ENI, nhưng cần NAT/VPC endpoint để ra ngoài) |

### Những thứ mới đáng biết (cập nhật: 12/2026)

- **Lambda durable functions** (re:Invent 2025): viết workflow nhiều bước có checkpoint ngay trong Lambda, có thể chờ tới 1 năm không tính phí — thay thế một phần Step Functions cho luồng đơn giản.
- **Lambda Managed Instances** (re:Invent 2025): chạy function trên EC2 do AWS quản lý, chọn instance family — cho tải ổn định, khối lượng lớn, cần giá dự đoán được.

### API Gateway: REST vs HTTP API

| | **HTTP API** | **REST API** |
|---|---|---|
| Giá | Rẻ hơn ~70% | Đắt hơn |
| Độ trễ | Thấp hơn | Cao hơn |
| Auth | JWT (Cognito, Auth0…), IAM, Lambda authorizer | IAM, Cognito, Lambda authorizer, **API key + usage plan** |
| Tính năng nâng cao | — | Request validation, transform (VTL), caching, **WAF**, private endpoint, canary stage, X-Ray, mock |
| Chọn khi | API proxy đơn giản tới Lambda/HTTP | Cần usage plan, WAF, caching, private API |

(Còn **WebSocket API** cho kết nối 2 chiều realtime.) Giới hạn cần nhớ: timeout tích hợp mặc định **29 giây** (REST API có thể xin tăng cho regional/private), payload 10 MB.

### Messaging: SQS, SNS, EventBridge

| | **SQS** | **SNS** | **EventBridge** |
|---|---|---|---|
| Mô hình | Queue (pull), 1 consumer group | Pub/sub (push), fan-out | Event bus + rule lọc theo nội dung |
| Lưu trữ | Tới 14 ngày | Không lưu (retry rồi DLQ) | Không lưu (có archive & replay) |
| Thứ tự | FIFO queue | FIFO topic | Không đảm bảo |
| Đích | Consumer tự poll | SQS, Lambda, HTTP, email, SMS | 20+ dịch vụ AWS, API destination (HTTP ngoài), bus khác account |
| Dùng khi | Đệm tải, xử lý nền, decouple | Fan-out 1 → nhiều | Sự kiện từ dịch vụ AWS / SaaS, định tuyến theo nội dung, **Scheduler** (cron) |

**SQS Standard vs FIFO:**

| | Standard | FIFO |
|---|---|---|
| Thông lượng | Gần như không giới hạn | 300 msg/s (3,000 với batch; cao hơn nhiều với *high throughput mode*) |
| Thứ tự | Best-effort | Đúng thứ tự trong **message group** |
| Trùng lặp | **At-least-once** (có thể nhận 2 lần → xử lý phải idempotent) | **Exactly-once processing** (dedup 5 phút) |

Khái niệm SQS phải biết: **visibility timeout** (≥ 6 lần timeout của Lambda consumer), **DLQ + maxReceiveCount**, **long polling** (`WaitTimeSeconds` = 20), **delay queue**.

Mẫu **fan-out**: SNS topic → nhiều SQS queue (mỗi hệ thống một queue) → mỗi queue một consumer.

### Step Functions

Điều phối nhiều bước (Lambda, ECS task, gọi trực tiếp 200+ dịch vụ AWS SDK) bằng state machine: retry/catch, chạy song song, `Map` xử lý hàng loạt, chờ người duyệt (`waitForTaskToken`).

| | Standard | Express |
|---|---|---|
| Thời gian tối đa | 1 năm | 5 phút |
| Ngữ nghĩa | Exactly-once | At-least-once |
| Giá | Theo số state transition | Theo số lần chạy + thời gian |
| Dùng khi | Quy trình dài, cần audit | Khối lượng lớn, ngắn (xử lý event IoT, streaming) |

## Sơ đồ

Kiến trúc của lab:

```mermaid
flowchart LR
    C[Client] -->|POST /orders<br/>GET /orders/id| API[API Gateway<br/>HTTP API]
    API --> FN1[Lambda<br/>demo-orders-api]
    FN1 -->|PutItem / GetItem| DDB[(DynamoDB<br/>demo-orders)]
    FN1 -->|SendMessage| Q[SQS<br/>demo-orders-queue]
    Q -->|event source mapping<br/>batch 10| FN2[Lambda<br/>demo-orders-worker]
    FN2 -->|UpdateItem status=PROCESSED| DDB
    Q -.3 lần lỗi.-> DLQ[SQS DLQ<br/>demo-orders-dlq]
    FN1 & FN2 -.logs.-> CW[CloudWatch Logs]
```

## Thực hành

### Lab: Orders API serverless bằng Terraform

Cấu trúc thư mục:

```
serverless-lab/
├── main.tf
└── src/
    ├── api.mjs
    └── worker.mjs
```

**`src/api.mjs`**

```javascript
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, PutCommand, GetCommand } from "@aws-sdk/lib-dynamodb";
import { SQSClient, SendMessageCommand } from "@aws-sdk/client-sqs";
import { randomUUID } from "node:crypto";

// Khởi tạo ngoài handler → dùng lại khi warm start
const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const sqs = new SQSClient({});
const TABLE = process.env.TABLE_NAME;
const QUEUE_URL = process.env.QUEUE_URL;

const json = (statusCode, body) => ({
  statusCode,
  headers: { "content-type": "application/json" },
  body: JSON.stringify(body),
});

export const handler = async (event) => {
  const route = event.routeKey; // "POST /orders" | "GET /orders/{id}"

  if (route === "POST /orders") {
    const input = JSON.parse(event.body || "{}");
    if (!input.item || !input.quantity) return json(400, { error: "item and quantity are required" });

    const order = {
      id: randomUUID(),
      item: input.item,
      quantity: Number(input.quantity),
      status: "PENDING",
      createdAt: new Date().toISOString(),
    };
    await ddb.send(new PutCommand({ TableName: TABLE, Item: order }));
    await sqs.send(new SendMessageCommand({ QueueUrl: QUEUE_URL, MessageBody: JSON.stringify({ id: order.id }) }));
    return json(201, order);
  }

  if (route === "GET /orders/{id}") {
    const { Item } = await ddb.send(new GetCommand({ TableName: TABLE, Key: { id: event.pathParameters.id } }));
    return Item ? json(200, Item) : json(404, { error: "not found" });
  }

  return json(404, { error: "route not found" });
};
```

**`src/worker.mjs`** — dùng **partial batch response**: chỉ message lỗi quay lại queue.

```javascript
import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, UpdateCommand } from "@aws-sdk/lib-dynamodb";

const ddb = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const TABLE = process.env.TABLE_NAME;

export const handler = async (event) => {
  const batchItemFailures = [];

  for (const record of event.Records) {
    try {
      const { id } = JSON.parse(record.body);
      // Idempotent: chỉ cập nhật nếu vẫn PENDING (SQS standard có thể giao trùng)
      await ddb.send(new UpdateCommand({
        TableName: TABLE,
        Key: { id },
        UpdateExpression: "SET #s = :done, processedAt = :now",
        ConditionExpression: "#s = :pending",
        ExpressionAttributeNames: { "#s": "status" },
        ExpressionAttributeValues: { ":done": "PROCESSED", ":pending": "PENDING", ":now": new Date().toISOString() },
      }));
    } catch (err) {
      if (err.name === "ConditionalCheckFailedException") continue; // đã xử lý rồi
      console.error("Failed", record.messageId, err);
      batchItemFailures.push({ itemIdentifier: record.messageId });
    }
  }

  return { batchItemFailures };
};
```

(Runtime Node.js của Lambda có sẵn AWS SDK v3 → không cần `npm install` cho lab này.)

**`main.tf`**

```hcl
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 6.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
}

provider "aws" {
  region = "ap-northeast-1"
  default_tags {
    tags = { Project = "demo-serverless" }
  }
}

# ---------- Data ----------
resource "aws_dynamodb_table" "orders" {
  name         = "demo-orders"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "id"
  attribute {
    name = "id"
    type = "S"
  }
  point_in_time_recovery {
    enabled = true
  }
}

resource "aws_sqs_queue" "dlq" {
  name                      = "demo-orders-dlq"
  message_retention_seconds = 1209600 # 14 ngày
}

resource "aws_sqs_queue" "orders" {
  name                       = "demo-orders-queue"
  visibility_timeout_seconds = 180 # >= 6 x timeout của worker (30s)
  receive_wait_time_seconds  = 20  # long polling
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
}

# ---------- IAM ----------
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "api" {
  name               = "demo-orders-api"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role" "worker" {
  name               = "demo-orders-worker"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

resource "aws_iam_role_policy_attachment" "api_logs" {
  role       = aws_iam_role.api.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "worker_sqs" {
  role       = aws_iam_role.worker.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaSQSQueueExecutionRole"
}

resource "aws_iam_role_policy" "api" {
  role = aws_iam_role.api.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:PutItem", "dynamodb:GetItem"], Resource = aws_dynamodb_table.orders.arn },
      { Effect = "Allow", Action = ["sqs:SendMessage"], Resource = aws_sqs_queue.orders.arn },
    ]
  })
}

resource "aws_iam_role_policy" "worker" {
  role = aws_iam_role.worker.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = ["dynamodb:UpdateItem"], Resource = aws_dynamodb_table.orders.arn },
    ]
  })
}

# ---------- Lambda ----------
data "archive_file" "api" {
  type        = "zip"
  source_file = "${path.module}/src/api.mjs"
  output_path = "${path.module}/build/api.zip"
}

data "archive_file" "worker" {
  type        = "zip"
  source_file = "${path.module}/src/worker.mjs"
  output_path = "${path.module}/build/worker.zip"
}

resource "aws_cloudwatch_log_group" "api" {
  name              = "/aws/lambda/demo-orders-api"
  retention_in_days = 14
}

resource "aws_cloudwatch_log_group" "worker" {
  name              = "/aws/lambda/demo-orders-worker"
  retention_in_days = 14
}

resource "aws_lambda_function" "api" {
  function_name    = "demo-orders-api"
  role             = aws_iam_role.api.arn
  runtime          = "nodejs22.x"
  architectures    = ["arm64"]
  handler          = "api.handler"
  filename         = data.archive_file.api.output_path
  source_code_hash = data.archive_file.api.output_base64sha256
  memory_size      = 512
  timeout          = 10
  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.orders.name
      QUEUE_URL  = aws_sqs_queue.orders.url
    }
  }
  depends_on = [aws_cloudwatch_log_group.api]
}

resource "aws_lambda_function" "worker" {
  function_name                  = "demo-orders-worker"
  role                           = aws_iam_role.worker.arn
  runtime                        = "nodejs22.x"
  architectures                  = ["arm64"]
  handler                        = "worker.handler"
  filename                       = data.archive_file.worker.output_path
  source_code_hash               = data.archive_file.worker.output_base64sha256
  memory_size                    = 256
  timeout                        = 30
  reserved_concurrent_executions = 5 # giới hạn để không dồn tải vào hệ thống phía sau
  environment {
    variables = { TABLE_NAME = aws_dynamodb_table.orders.name }
  }
  depends_on = [aws_cloudwatch_log_group.worker]
}

resource "aws_lambda_event_source_mapping" "worker" {
  event_source_arn                   = aws_sqs_queue.orders.arn
  function_name                      = aws_lambda_function.worker.arn
  batch_size                         = 10
  maximum_batching_window_in_seconds = 5
  function_response_types            = ["ReportBatchItemFailures"]
}

# ---------- API Gateway HTTP API ----------
resource "aws_apigatewayv2_api" "http" {
  name          = "demo-orders"
  protocol_type = "HTTP"
}

resource "aws_apigatewayv2_integration" "api" {
  api_id                 = aws_apigatewayv2_api.http.id
  integration_type       = "AWS_PROXY"
  integration_uri        = aws_lambda_function.api.invoke_arn
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "create" {
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "POST /orders"
  target    = "integrations/${aws_apigatewayv2_integration.api.id}"
}

resource "aws_apigatewayv2_route" "get" {
  api_id    = aws_apigatewayv2_api.http.id
  route_key = "GET /orders/{id}"
  target    = "integrations/${aws_apigatewayv2_integration.api.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = aws_apigatewayv2_api.http.id
  name        = "$default"
  auto_deploy = true
  default_route_settings {
    throttling_burst_limit = 50
    throttling_rate_limit  = 20
  }
}

resource "aws_lambda_permission" "apigw" {
  statement_id  = "AllowApiGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.api.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.http.execution_arn}/*/*"
}

output "api_url" {
  value = aws_apigatewayv2_api.http.api_endpoint
}
```

Chạy:

```bash
cd serverless-lab
terraform init
terraform apply
API=$(terraform output -raw api_url)
```

> 💡 **Mẹo:** Cùng kiến trúc này viết bằng **AWS SAM** (`template.yaml` + `sam build && sam deploy --guided`) ngắn hơn nhiều và có `sam local invoke` để chạy thử trên máy. Đề DVA hỏi SAM khá nhiều: `Transform: AWS::Serverless-2016-10-31`, `AWS::Serverless::Function`, `sam deploy` tạo CloudFormation stack.

## Kiểm tra kết quả

```bash
# Tạo đơn
curl -s -X POST "$API/orders" -H 'content-type: application/json' \
  -d '{"item":"keyboard","quantity":2}' | tee /tmp/order.json
ID=$(jq -r .id /tmp/order.json)

# Vài giây sau worker đã xử lý
sleep 5
curl -s "$API/orders/$ID"
# {"id":"...","status":"PROCESSED","processedAt":"..."}

# Log
aws logs tail /aws/lambda/demo-orders-worker --since 5m

# Thử tải
for i in $(seq 1 50); do
  curl -s -o /dev/null -X POST "$API/orders" -d '{"item":"x","quantity":1}' &
done; wait
aws sqs get-queue-attributes --queue-url "$(aws sqs get-queue-url --queue-name demo-orders-queue --query QueueUrl --output text)" \
  --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible
```

Xem cold start: trong log có dòng `REPORT ... Init Duration: 180.12 ms` chỉ ở lần gọi đầu của mỗi execution environment.

## Dọn dẹp tài nguyên

```bash
terraform destroy
rm -rf build
```

## Ghi nhớ cho kỳ thi

- Code/khởi tạo **ngoài handler** được tái sử dụng; biến môi trường mã hoá bằng KMS; secret lấy từ Secrets Manager/Parameter Store (có extension cache).
- **Versions** (bất biến) + **aliases** (con trỏ, có trọng số → canary). CodeDeploy dịch chuyển traffic giữa version qua alias.
- **Layers** (tối đa 5) chia sẻ thư viện; **container image** khi package lớn (≤ 10 GB).
- Throttle `429` → reserved concurrency đang giới hạn hoặc hết quota account; cold start → provisioned concurrency / SnapStart.
- Lambda xử lý SQS: visibility timeout ≥ 6 × function timeout; DLQ đặt ở **queue** (với event source mapping), còn async invoke dùng **destination** hoặc DLQ của function.
- Lambda truy cập RDS: dùng **RDS Proxy** để gom kết nối.
- Tác vụ > 15 phút → ECS/Fargate, Batch, hoặc Step Functions chia nhỏ.
- API Gateway: **usage plan + API key** (giới hạn theo khách hàng), **stage variables**, **caching** (REST), lỗi `504` = integration timeout 29 s, `429` = throttling.
- Decouple + đệm tải → SQS; fan-out → SNS + SQS; định tuyến sự kiện từ dịch vụ AWS/SaaS, cron → EventBridge (Scheduler); điều phối nhiều bước, chờ người duyệt → Step Functions.

## Câu hỏi ôn tập

**1.** API trên Lambda có độ trễ cao ở request đầu sau thời gian ít truy cập, Java runtime. Hai cách giảm?

<details><summary>Đáp án</summary>

Bật **SnapStart** (Java/Python/.NET) hoặc **provisioned concurrency**; ngoài ra tối ưu init (giảm dependency, tăng memory).
</details>

**2.** Lambda đọc SQS, một message lỗi khiến cả batch 10 message bị xử lý lại nhiều lần. Sửa thế nào?

<details><summary>Đáp án</summary>

Bật `ReportBatchItemFailures` và trả về `batchItemFailures` chỉ chứa message lỗi; cấu hình DLQ với `maxReceiveCount`; xử lý idempotent.
</details>

**3.** Lambda ghi vào RDS bị lỗi "too many connections" khi tải tăng. Giải pháp?

<details><summary>Đáp án</summary>

Dùng **RDS Proxy** (connection pooling); có thể kết hợp reserved concurrency để giới hạn số Lambda đồng thời.
</details>

**4.** Đơn hàng phải được xử lý đúng thứ tự cho từng khách hàng, không trùng lặp. Chọn queue nào và cấu hình gì?

<details><summary>Đáp án</summary>

**SQS FIFO**, `MessageGroupId` = customer ID (đúng thứ tự trong từng khách hàng, song song giữa các khách hàng), bật content-based deduplication hoặc gửi `MessageDeduplicationId`.
</details>

**5.** Cần bán API cho đối tác, mỗi đối tác giới hạn 1,000 request/ngày. Dùng gì?

<details><summary>Đáp án</summary>

API Gateway **REST API** với **API key + usage plan** (quota/ngày, throttle) cho từng đối tác.
</details>

**6.** Khi nào nên chọn ECS Fargate thay vì Lambda cho web API?

<details><summary>Đáp án</summary>

Tải cao và ổn định (Lambda đắt hơn khi chạy liên tục), request dài > 15 phút hoặc cần kết nối lâu (WebSocket nặng, streaming), cần framework/binary đặc thù, muốn tránh cold start hoàn toàn, hoặc đã có container sẵn. Lambda hợp với tải thất thường, sự kiện, glue code, chi phí theo dùng.
</details>
