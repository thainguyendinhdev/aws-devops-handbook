# Batch & job định kỳ

> **Mục tiêu:**
> - Chọn đúng công cụ cho job định kỳ / batch: **EventBridge Scheduler + ECS RunTask**, Lambda, **AWS Batch**, **Step Functions**
> - Chạy lại chính image của app như một job (chỉ đổi `command`), đúng network và quyền
> - Chống chạy chồng (overlap), viết job **idempotent**, cảnh báo khi job **exit code ≠ 0**
> - Dựng hoàn chỉnh bằng Terraform: schedule + IAM + DLQ + cảnh báo lỗi
>
> **Liên quan chứng chỉ:** SOA, DOP, DVA, SAA
> **Chi phí lab:** EventBridge Scheduler ~1 USD / 1 triệu lần gọi (14 triệu lần/tháng đầu miễn phí); Fargate tính theo giây chạy thực tế (~0.0127 USD cho 0.25 vCPU/0.5 GB × 10 phút, Tokyo) (cập nhật: 12/2026)

Gần như hệ thống nào cũng có job chạy ngầm: gửi mail tổng hợp lúc 7h sáng, tính báo cáo cuối ngày, đồng bộ dữ liệu từ đối tác, dọn file tạm, crawl dữ liệu. Trên server truyền thống người ta dùng `crontab`. Trên AWS, crontab trong một EC2 là **điểm chết đơn lẻ** (EC2 chết = job không chạy, không ai biết). Chương này trình bày cách làm "cloud-native" cho job.

## Khái niệm

### Bản đồ lựa chọn

| Công cụ | Thời gian chạy tối đa | Hợp với | Không hợp với |
|---|---|---|---|
| **EventBridge Scheduler → Lambda** | 15 phút | Job nhẹ, ngắn (gọi API, dọn dẹp, gửi thông báo) | Job dài, cần thư viện nặng / binary riêng |
| **EventBridge Scheduler → ECS RunTask (Fargate)** | Không giới hạn | Job dùng **chung code/image với app** (Laravel `artisan`, Node script), chạy vài phút → vài giờ | Hàng nghìn job song song cần xếp hàng, ưu tiên |
| **AWS Batch** (Fargate / EC2 / Spot) | Không giới hạn (có timeout tuỳ chọn) | Xử lý **hàng loạt** lớn: array job, job phụ thuộc nhau, hàng đợi ưu tiên, GPU | Job đơn giản 1 lần/ngày (quá phức tạp) |
| **Step Functions** | 1 năm (Standard) | **Chuỗi nhiều bước**: A xong → B, chạy song song Map, retry/catch từng bước, chờ người duyệt | Một lệnh đơn lẻ |
| EventBridge **rule** (schedule) | — | Hệ thống cũ đã dùng | Dự án mới (dùng Scheduler thay thế) |
| `cron` trong EC2 | — | Không khuyến nghị | Production |

```mermaid
flowchart TD
    S([Cần chạy job]) --> Q1{Chạy dưới 15 phút<br/>và code nhỏ?}
    Q1 -->|Có| L[Scheduler → Lambda]
    Q1 -->|Không| Q2{Nhiều bước phụ thuộc,<br/>cần retry từng bước?}
    Q2 -->|Có| SF[Scheduler → Step Functions<br/>→ ECS RunTask .sync / Lambda]
    Q2 -->|Không| Q3{Hàng trăm/nghìn job,<br/>array job, hàng đợi ưu tiên,<br/>GPU / Spot?}
    Q3 -->|Có| B[AWS Batch]
    Q3 -->|Không| E[Scheduler → ECS RunTask<br/>Fargate]
```

> 💡 **Mẹo:** Với web app chạy trên ECS (như [Phần XI](../11-du-an-thuc-chien/README.md)), lựa chọn mặc định hợp lý nhất là **Scheduler → ECS RunTask**: tái sử dụng image app, cùng biến môi trường, cùng quyền DB — chỉ khác `command` (`php artisan report:daily`, `node scripts/sync.js`).

### EventBridge Scheduler

| Khái niệm | Giải thích |
|---|---|
| **Schedule expression** | `cron(phút giờ ngày tháng thứ năm)`, `rate(5 minutes)`, `at(2027-01-01T09:00:00)` (chạy 1 lần) |
| **Time zone** | `schedule_expression_timezone = "Asia/Tokyo"` — không phải tự quy đổi UTC, tự xử lý giờ mùa hè |
| **Flexible time window** | Cho phép chạy lệch trong khoảng N phút để AWS rải tải. Job cần đúng giờ → `OFF` |
| **Target** | ~270 dịch vụ: *templated target* (Lambda, ECS, SQS, Step Functions…) hoặc *universal target* gọi bất kỳ API nào (`arn:aws:scheduler:::aws-sdk:<service>:<action>`) |
| **Retry policy** | Thử lại khi *gọi target* thất bại (tối đa 185 lần, tối đa 24 giờ) |
| **Dead-letter queue** | SQS nhận sự kiện không gọi được target sau hết lượt retry |
| **Schedule group** | Gom nhóm schedule để gắn tag / phân quyền |
| **Execution role** | Role mà Scheduler assume để gọi target (`ecs:RunTask`, `iam:PassRole`, `sqs:SendMessage` cho DLQ) |

Cú pháp cron của AWS có **6 trường** và **phải có `?`** ở trường ngày-trong-tháng hoặc ngày-trong-tuần:

| Biểu thức | Ý nghĩa |
|---|---|
| `cron(0 2 * * ? *)` | 02:00 mỗi ngày |
| `cron(0/15 9-18 ? * MON-FRI *)` | Mỗi 15 phút, 9h–18h, thứ 2–6 |
| `cron(0 7 1 * ? *)` | 07:00 ngày 1 hằng tháng |
| `cron(0 23 L * ? *)` | 23:00 ngày cuối tháng |
| `rate(1 hour)` | Mỗi giờ (tính từ lúc tạo schedule) |

> ⚠️ **Cảnh báo:** Retry của Scheduler chỉ áp dụng khi **gọi `RunTask` thất bại** (thiếu quyền, hết capacity Fargate, subnet sai). Nếu task **đã chạy** rồi exit code 1, Scheduler coi là thành công — bạn phải tự bắt lỗi bằng EventBridge rule `ECS Task State Change` (mục 4).

### Scheduler vs EventBridge rule (schedule)

| | **EventBridge Scheduler** | EventBridge rule (schedule) |
|---|---|---|
| Múi giờ | ✅ | ❌ chỉ UTC |
| Chạy 1 lần (`at()`) | ✅ | ❌ |
| Số lượng | Hàng triệu schedule / account | 300 rule / event bus (mặc định) |
| Retry + DLQ cho từng schedule | ✅ | Có (ở target) |
| Flexible window | ✅ | ❌ |
| Khuyến nghị | **Dùng cho dự án mới** | Hệ thống cũ |

> 📝 **Thi:** "Chạy job theo giờ địa phương", "tạo hàng triệu lịch hẹn một lần cho người dùng (nhắc lịch, hết hạn dùng thử)" → **EventBridge Scheduler**.

### AWS Batch

```mermaid
flowchart LR
    JD[Job definition<br/>image, vCPU, memory,<br/>command, retry, timeout] --> SUB[Submit job<br/>đơn lẻ / array 1000 phần tử<br/>dependsOn]
    SUB --> JQ1[Job queue: high<br/>priority 100]
    SUB --> JQ2[Job queue: low<br/>priority 1]
    JQ1 --> CE1[Compute env<br/>Fargate]
    JQ2 --> CE2[Compute env<br/>EC2 Spot, scale 0→256 vCPU]
    CE1 --> RUN[Container chạy job]
    CE2 --> RUN
```

| Khái niệm | Giải thích |
|---|---|
| **Compute environment** | Nơi chạy: Fargate, Fargate Spot, EC2 On-Demand, EC2 Spot (min vCPU = 0 → không job thì không tốn tiền), hoặc EKS |
| **Job queue** | Hàng đợi có priority, gắn với 1 hoặc nhiều compute env |
| **Job definition** | Giống task definition: image, tài nguyên, command, retry strategy, timeout |
| **Array job** | 1 lần submit → N job con, mỗi job nhận `AWS_BATCH_JOB_ARRAY_INDEX` (0..N-1) để xử lý phần dữ liệu của mình |
| **Job dependencies** | Job B chỉ chạy khi job A `SUCCEEDED` (`N_TO_N` cho array job) |
| **Fair-share scheduling** | Chia tài nguyên công bằng giữa nhiều team / người dùng |

```bash
# Xử lý 1000 file: mỗi job con lấy file thứ AWS_BATCH_JOB_ARRAY_INDEX
aws batch submit-job --job-name resize-images \
  --job-queue demo-low --job-definition demo-resize:3 \
  --array-properties size=1000 \
  --retry-strategy attempts=3
```

> 📝 **Thi:** "Xử lý hàng loạt lớn, chi phí thấp nhất, chịu được gián đoạn" → **AWS Batch + EC2 Spot**. "Không muốn quản lý cluster cho job HPC/ML" → AWS Batch (managed compute environment).

### Step Functions để điều phối nhiều bước

Khi job là **chuỗi bước**: export dữ liệu → xử lý song song từng phần → tổng hợp → gửi mail, đừng nhét hết vào một script dài. Step Functions cho bạn retry/catch từng bước, nhìn được bước nào lỗi trên giao diện.

```json
{
  "Comment": "Báo cáo cuối ngày",
  "StartAt": "Export",
  "States": {
    "Export": {
      "Type": "Task",
      "Resource": "arn:aws:states:::ecs:runTask.sync",
      "Parameters": {
        "Cluster": "arn:aws:ecs:ap-northeast-1:123456789012:cluster/demo-prd-cluster",
        "TaskDefinition": "demo-prd-api-oneoff",
        "LaunchType": "FARGATE",
        "NetworkConfiguration": {
          "AwsvpcConfiguration": {
            "Subnets": ["subnet-aaa", "subnet-bbb"],
            "SecurityGroups": ["sg-worker"],
            "AssignPublicIp": "DISABLED"
          }
        },
        "Overrides": {
          "ContainerOverrides": [
            { "Name": "php", "Command": ["php", "artisan", "report:export", "--date=yesterday"] }
          ]
        }
      },
      "Retry": [
        { "ErrorEquals": ["States.TaskFailed"], "IntervalSeconds": 60, "MaxAttempts": 2, "BackoffRate": 2 }
      ],
      "Catch": [{ "ErrorEquals": ["States.ALL"], "Next": "NotifyFailure" }],
      "Next": "ProcessShops"
    },
    "ProcessShops": {
      "Type": "Map",
      "ItemsPath": "$.shops",
      "MaxConcurrency": 10,
      "ItemProcessor": {
        "ProcessorConfig": { "Mode": "INLINE" },
        "StartAt": "ProcessOne",
        "States": {
          "ProcessOne": { "Type": "Task", "Resource": "arn:aws:states:::lambda:invoke", "Parameters": { "FunctionName": "demo-prd-process-shop", "Payload.$": "$" }, "End": true }
        }
      },
      "Next": "NotifySuccess"
    },
    "NotifySuccess": { "Type": "Task", "Resource": "arn:aws:states:::sns:publish", "Parameters": { "TopicArn": "arn:aws:sns:ap-northeast-1:123456789012:demo-prd-alerts", "Message": "Report OK" }, "End": true },
    "NotifyFailure": { "Type": "Task", "Resource": "arn:aws:states:::sns:publish", "Parameters": { "TopicArn": "arn:aws:sns:ap-northeast-1:123456789012:demo-prd-alerts", "Message.$": "States.Format('Report FAILED: {}', $.Cause)" }, "Next": "Fail" },
    "Fail": { "Type": "Fail" }
  }
}
```

(Ví dụ minh hoạ: bước `Export` cần trả danh sách `shops` vào output — trong thực tế bước này thường là Lambda đọc kết quả export từ S3.)

| Hậu tố integration | Hành vi |
|---|---|
| `ecs:runTask` | Gọi RunTask xong đi tiếp ngay (fire-and-forget) |
| `ecs:runTask.sync` | **Chờ task dừng**, exit code ≠ 0 → bước lỗi → kích hoạt `Retry` / `Catch` |
| `ecs:runTask.waitForTaskToken` | Chờ container gọi `SendTaskSuccess` với token (job tự báo kết quả) |

> 💡 **Mẹo:** Step Functions Standard workflow chỉ cho phép **một execution cùng tên** → đặt tên execution theo ngày (`report-2026-12-28`) là cách chống chạy trùng miễn phí.

Lambda, API Gateway, SQS, Step Functions cơ bản có ở chương [Serverless](../10-nang-cao/03-serverless.md).

### Thiết kế job cho đúng

**1. Idempotent** — chạy 2 lần cho cùng kết quả với chạy 1 lần. Scheduler có thể gọi lại (retry), bạn cũng sẽ chạy lại tay khi sửa lỗi.

| Không idempotent | Idempotent |
|---|---|
| `INSERT` báo cáo mỗi lần chạy | `INSERT ... ON DUPLICATE KEY UPDATE` theo `(report_date)` |
| Gửi mail cho mọi đơn "chưa xử lý" | Đánh dấu `notified_at` trong cùng transaction, chỉ gửi đơn chưa đánh dấu |
| Xử lý "dữ liệu từ lần chạy trước tới giờ" | Xử lý theo **khoảng thời gian cố định** truyền vào (`--date=2026-12-27`) |

**2. Chống chạy chồng (overlap)** — job 1h chưa xong, lượt 2h đã bắt đầu.

| Cách | Cách làm |
|---|---|
| **DynamoDB conditional write** | `PutItem` khoá `job=report` với `ConditionExpression: attribute_not_exists(job) OR expires_at < :now`; xong thì `DeleteItem`. TTL làm lưới an toàn khi task bị kill |
| **Redis** | `SET lock:report <task-id> NX EX 3600` — Laravel: `Cache::lock('report', 3600)->get(...)`, scheduler: `->withoutOverlapping()->onOneServer()` |
| **MySQL** | `SELECT GET_LOCK('report', 0)` (khoá theo connection) |
| **Step Functions** | Tên execution duy nhất theo kỳ chạy |
| Kiểm tra trước khi chạy | `aws ecs list-tasks --family demo-prd-report --desired-status RUNNING` (có race condition, chỉ là lớp phụ) |

**3. Exit code có nghĩa** — `0` = thành công, khác `0` = thất bại. Đừng `catch` lỗi rồi `exit 0`.

```php
// Laravel command
public function handle(): int
{
    try {
        $this->reports->buildFor($this->option('date'));
        return self::SUCCESS;   // 0
    } catch (\Throwable $e) {
        report($e);             // gửi Sentry / log
        return self::FAILURE;   // 1 → EventBridge rule bắt được
    }
}
```

**4. Log có ngữ cảnh** — in `job`, `run_id` (task ID), khoảng dữ liệu, số bản ghi xử lý, thời gian chạy ở dạng JSON một dòng để query bằng Logs Insights. Mỗi task có log stream riêng `job/job/<task-id>`.

**5. Timeout** — ECS RunTask không có timeout sẵn. Tự đặt trong code, hoặc chạy qua Step Functions (`TimeoutSeconds`), hoặc AWS Batch (`timeout.attemptDurationSeconds`).

**6. Graceful shutdown** — Fargate Spot / deploy có thể gửi `SIGTERM`, sau `stopTimeout` (mặc định 30s, tối đa 120s) mới `SIGKILL`. Job dài nên xử lý theo lô nhỏ và lưu checkpoint.

## Sơ đồ

Kiến trúc lab:

```mermaid
flowchart LR
    SCH[EventBridge Scheduler<br/>cron 0 2 * * ? *<br/>Asia/Tokyo] -->|assume role<br/>ecs:RunTask| ECS[ECS cluster<br/>demo-dev-cluster]
    SCH -.gọi thất bại sau retry.-> DLQ[(SQS DLQ)]
    DLQ --> AL[CloudWatch alarm<br/>messages > 0]
    ECS --> T[Fargate task<br/>demo-dev-nightly-report<br/>image app + command job]
    T --> LOG[CloudWatch Logs<br/>/ecs/demo-dev-nightly-report]
    T -->|STOPPED| EB[EventBridge rule<br/>ECS Task State Change<br/>exitCode ≠ 0 hoặc<br/>TaskFailedToStart]
    EB --> SNS[SNS topic]
    AL --> SNS
    SNS --> MAIL[Email / Slack]
```

## Thực hành

Yêu cầu: đã có ECS cluster và subnet (từ [lab ECS Fargate](../06-ecs/04-lab-ecs-fargate.md) hoặc [lab Terraform](../07-terraform/06-lab-ecs-full.md)), có image trong ECR.

### 1. Chạy thử job bằng tay (CLI)

Luôn chạy tay được trước khi lên lịch:

```bash
CLUSTER=demo-dev-cluster
SUBNETS=subnet-0aaa1111bbbb22223,subnet-0ccc3333dddd44445
SG=sg-0123456789abcdef0

TASK_ARN=$(aws ecs run-task \
  --cluster $CLUSTER \
  --task-definition demo-dev-web \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS],securityGroups=[$SG],assignPublicIp=ENABLED}" \
  --overrides '{"containerOverrides":[{"name":"web","command":["node","-e","console.log(\"job ok\")"]}]}' \
  --started-by manual-test \
  --query 'tasks[0].taskArn' --output text)

aws ecs wait tasks-stopped --cluster $CLUSTER --tasks $TASK_ARN
aws ecs describe-tasks --cluster $CLUSTER --tasks $TASK_ARN \
  --query 'tasks[0].{stopCode:stopCode,reason:stoppedReason,exit:containers[0].exitCode}'
```

`assignPublicIp=ENABLED` chỉ dùng khi subnet là public và không có NAT (lab tiết kiệm). Ở private subnet dùng `DISABLED` và cần NAT hoặc VPC endpoints để pull image — xem [Mạng, Security Group & mở cổng](../11-du-an-thuc-chien/01-mang-va-cong.md).

### 2. Tạo schedule trên Console

1. **Amazon EventBridge → Scheduler → Schedules → Create schedule**.
2. **Schedule name:** `demo-dev-nightly-report`. **Occurrence:** *Recurring schedule* → *Cron-based*: `0 2 * * ? *`. **Time zone:** `(UTC+09:00) Asia/Tokyo`. **Flexible time window:** *Off* → **Next**.
3. **Target:** *Templated targets* → **Amazon ECS RunTask**. Chọn cluster `demo-dev-cluster`, task definition `demo-dev-web` (bỏ trống revision = luôn dùng bản mới nhất), **Task count** 1, **Launch type** FARGATE, chọn subnet + security group, *Auto-assign public IP* theo subnet.
4. Phần **Additional settings → Overrides** (nếu Console hiển thị) hoặc tạo task definition riêng cho job có sẵn `command` (khuyến nghị — xem mục 4).
5. **Settings:** *Retry policy* bật, **Maximum age of event** 1 giờ, **Retry attempts** 3. **Dead-letter queue:** chọn/tạo SQS `demo-dev-nightly-report-scheduler-dlq`. **Permissions:** *Create new role for this schedule* → **Create schedule**.

Kiểm tra nhanh: tạm sửa cron thành 2 phút sau giờ hiện tại, xem tab **Tasks** của cluster có task mới của family đó và log trong CloudWatch.

### 3. CLI tương đương

```bash
aws scheduler create-schedule \
  --name demo-dev-nightly-report \
  --schedule-expression 'cron(0 2 * * ? *)' \
  --schedule-expression-timezone Asia/Tokyo \
  --flexible-time-window Mode=OFF \
  --target '{
    "Arn": "arn:aws:ecs:ap-northeast-1:123456789012:cluster/demo-dev-cluster",
    "RoleArn": "arn:aws:iam::123456789012:role/demo-dev-nightly-report-scheduler",
    "EcsParameters": {
      "TaskDefinitionArn": "arn:aws:ecs:ap-northeast-1:123456789012:task-definition/demo-dev-nightly-report",
      "LaunchType": "FARGATE",
      "TaskCount": 1,
      "NetworkConfiguration": {
        "awsvpcConfiguration": {
          "Subnets": ["subnet-0aaa1111bbbb22223"],
          "SecurityGroups": ["sg-0123456789abcdef0"],
          "AssignPublicIp": "ENABLED"
        }
      }
    },
    "RetryPolicy": { "MaximumEventAgeInSeconds": 3600, "MaximumRetryAttempts": 3 },
    "DeadLetterConfig": { "Arn": "arn:aws:sqs:ap-northeast-1:123456789012:demo-dev-nightly-report-scheduler-dlq" }
  }'

aws scheduler list-schedules --name-prefix demo-
aws scheduler update-schedule ... --state DISABLED   # tạm dừng (update cần truyền đủ tham số)
```

**Cần override command mà không tạo task definition riêng?** Dùng *universal target* — `Input` chính là request body của API `RunTask`:

```json
{
  "Arn": "arn:aws:scheduler:::aws-sdk:ecs:runTask",
  "RoleArn": "arn:aws:iam::123456789012:role/demo-dev-nightly-report-scheduler",
  "Input": "{\"Cluster\":\"demo-dev-cluster\",\"TaskDefinition\":\"demo-dev-api-oneoff\",\"LaunchType\":\"FARGATE\",\"NetworkConfiguration\":{\"AwsvpcConfiguration\":{\"Subnets\":[\"subnet-aaa\"],\"SecurityGroups\":[\"sg-worker\"],\"AssignPublicIp\":\"DISABLED\"}},\"Overrides\":{\"ContainerOverrides\":[{\"Name\":\"php\",\"Command\":[\"php\",\"artisan\",\"report:daily\"]}]}}"
}
```

### 4. Terraform: schedule + IAM + DLQ + cảnh báo lỗi

Code đầy đủ: [`examples/batch`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/batch). Thiết kế:

- **Task definition riêng cho job** (`family = demo-dev-nightly-report`), cùng image với app, `command` cố định → schedule không cần override, dễ chạy tay, quyền tách khỏi web.
- Scheduler trỏ vào `arn_without_revision` → mỗi lần chạy dùng **revision mới nhất** (CI deploy image mới cho job bằng cách đăng ký revision mới).
- IAM tối thiểu cho scheduler: `ecs:RunTask` chỉ trên family đó và chỉ trong cluster đó, `iam:PassRole` chỉ 2 role của job.

Đoạn chính:

```hcl
resource "aws_scheduler_schedule" "job" {
  name                         = var.name
  schedule_expression          = "cron(0 2 * * ? *)"
  schedule_expression_timezone = "Asia/Tokyo"
  state                        = var.enabled ? "ENABLED" : "DISABLED"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = data.aws_ecs_cluster.this.arn
    role_arn = aws_iam_role.scheduler.arn

    ecs_parameters {
      task_definition_arn = aws_ecs_task_definition.job.arn_without_revision
      launch_type         = "FARGATE"
      task_count          = 1

      network_configuration {
        subnets          = var.subnet_ids
        security_groups  = var.security_group_ids
        assign_public_ip = var.assign_public_ip
      }
    }

    retry_policy {
      maximum_event_age_in_seconds = 3600
      maximum_retry_attempts       = 3
    }

    dead_letter_config {
      arn = aws_sqs_queue.dlq.arn
    }
  }
}
```

Bắt **task dừng với exit code ≠ 0** hoặc **không khởi động được** (pull image lỗi, hết IP trong subnet…):

```hcl
resource "aws_cloudwatch_event_rule" "job_failed" {
  name = "${var.name}-failed"

  event_pattern = jsonencode({
    source        = ["aws.ecs"]
    "detail-type" = ["ECS Task State Change"]
    detail = {
      clusterArn = [data.aws_ecs_cluster.this.arn]
      lastStatus = ["STOPPED"]
      group      = ["family:${var.name}"]   # RunTask mặc định group = family:<tên family>
      "$or" = [
        { containers = { exitCode = [{ "anything-but" = 0 }] } },
        { stopCode = ["TaskFailedToStart"] }
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "job_failed_sns" {
  rule = aws_cloudwatch_event_rule.job_failed.name
  arn  = aws_sns_topic.alerts.arn

  input_transformer {
    input_paths = {
      task     = "$.detail.taskArn"
      reason   = "$.detail.stoppedReason"
      stopCode = "$.detail.stopCode"
      exitCode = "$.detail.containers[0].exitCode"
    }
    input_template = "\"[${var.name}] job FAILED. stopCode=<stopCode> exitCode=<exitCode> reason=<reason> task=<task>\""
  }
}
```

Chạy:

```bash
cd examples/batch
cp terraform.tfvars.example terraform.tfvars   # sửa subnet, SG, image, email
terraform init
terraform apply
# Xác nhận email subscription SNS trong hộp thư
```

> 💡 **Mẹo:** Muốn biết job có **chạy hay không** (không chỉ có lỗi hay không), thêm alarm "heartbeat": job ghi custom metric `JobSucceeded=1` khi xong; alarm khi metric thiếu dữ liệu trong 25 giờ (`treat_missing_data = "breaching"`). Đây là cách bắt trường hợp schedule bị tắt nhầm.

### 5. Job theo framework

| Stack | Lệnh job | Ghi chú |
|---|---|---|
| **Laravel** | `php artisan report:daily` | Hai cách: (a) mỗi job một schedule EventBridge → task one-off; (b) một service `scheduler` chạy `php artisan schedule:work` (desired 1) giữ nguyên `app/Console/Kernel` / `routes/console.php`. (b) dễ chuyển từ crontab cũ; (a) quan sát / cảnh báo từng job tốt hơn |
| **Node.js** | `node dist/jobs/sync.js` | Thoát process rõ ràng: `process.exit(code)` sau khi đóng DB pool |
| **Django** | `python manage.py clearsessions` | Tránh Celery beat chạy trên nhiều task (dùng 1 task hoặc chuyển sang Scheduler) |
| **Spring Boot** | `java -jar app.jar --spring.batch.job.name=report` | Spring Batch + job repository để chạy lại từ bước lỗi |
| **Go** | `/app/worker report` | Binary nhỏ, khởi động nhanh, hợp với job ngắn |

## Kiểm tra kết quả

```bash
# Lần chạy gần nhất của job
aws ecs list-tasks --cluster demo-dev-cluster --family demo-dev-nightly-report --desired-status STOPPED
aws ecs describe-tasks --cluster demo-dev-cluster --tasks <task-arn> \
  --query 'tasks[0].[startedAt,stoppedAt,stopCode,containers[0].exitCode]'

# Log của job
aws logs tail /ecs/demo-dev-nightly-report --since 1d

# DLQ phải rỗng
aws sqs get-queue-attributes --queue-url <dlq-url> --attribute-names ApproximateNumberOfMessages
```

Thử cảnh báo: đổi `command` thành `["sh","-c","echo boom; exit 1"]`, `terraform apply`, chạy tay bằng `run-task --task-definition demo-dev-nightly-report` → trong 1–2 phút phải nhận email `job FAILED ... exitCode=1`.

## Dọn dẹp tài nguyên

```bash
cd examples/batch && terraform destroy
# Nếu tạo bằng Console/CLI:
aws scheduler delete-schedule --name demo-dev-nightly-report
aws sqs delete-queue --queue-url <dlq-url>
aws events remove-targets --rule demo-dev-nightly-report-failed --ids <target-id>
aws events delete-rule --name demo-dev-nightly-report-failed
```

Task definition chỉ *deregister* được (không tốn tiền). Log group giữ theo `retention`.

## Ghi nhớ cho kỳ thi

- Job định kỳ theo giờ địa phương, chạy 1 lần, quy mô lớn → **EventBridge Scheduler** (thay cho scheduled rule).
- Lambda tối đa **15 phút**; job dài hơn → **ECS RunTask (Fargate)** hoặc **AWS Batch**.
- Batch hàng loạt, Spot, array job, job phụ thuộc, hàng đợi ưu tiên → **AWS Batch**.
- Nhiều bước, retry/catch từng bước, chạy song song, chờ duyệt → **Step Functions** (`.sync` để chờ ECS/Batch xong).
- Phát hiện task ECS lỗi → EventBridge rule **`ECS Task State Change`** (`lastStatus = STOPPED`, exit code) → SNS.
- Retry/DLQ của Scheduler chỉ bao lỗi **gọi target**, không bao lỗi trong job.
- Cron của AWS có 6 trường, cần `?` ở ngày-tháng hoặc ngày-tuần.
- Job phải **idempotent**; chống chạy chồng bằng lock (DynamoDB conditional write / Redis `NX`).

## Câu hỏi ôn tập

**1.** Một job tổng hợp dữ liệu chạy 40 phút mỗi đêm lúc 01:00 giờ Tokyo, dùng chung code với app đang chạy trên ECS Fargate. Cách ít vận hành nhất?

<details><summary>Đáp án</summary>

**EventBridge Scheduler** (cron với time zone `Asia/Tokyo`) → target **ECS RunTask** trên Fargate dùng image của app với command của job. Lambda không được vì quá 15 phút; cron trên EC2 tạo điểm chết đơn lẻ và tốn công vận hành.
</details>

**2.** Schedule chạy đúng giờ, nhưng task thỉnh thoảng thoát với exit code 1 mà không ai biết. DLQ của schedule vẫn rỗng. Vì sao và sửa thế nào?

<details><summary>Đáp án</summary>

DLQ/retry của Scheduler chỉ bắt lỗi **khi gọi RunTask**. Task đã chạy rồi lỗi thì Scheduler coi là thành công. Cần EventBridge rule bắt `ECS Task State Change` với `lastStatus = STOPPED` và `exitCode` khác 0 (hoặc `stopCode = TaskFailedToStart`) → SNS. Hoặc chạy qua Step Functions `ecs:runTask.sync` để có Retry/Catch.
</details>

**3.** Cần xử lý 50.000 ảnh mỗi tuần, mỗi ảnh vài giây, chi phí thấp nhất, chấp nhận bị gián đoạn. Giải pháp?

<details><summary>Đáp án</summary>

**AWS Batch** với compute environment **EC2 Spot** (hoặc Fargate Spot), dùng **array job** để chia dữ liệu theo `AWS_BATCH_JOB_ARRAY_INDEX`, retry strategy cho job bị thu hồi Spot.
</details>

**4.** Job báo cáo lúc 02:00 đôi khi chạy quá 1 giờ, trong khi có thêm lượt chạy tay lúc 02:30 làm dữ liệu bị nhân đôi. Hai cải tiến nên làm?

<details><summary>Đáp án</summary>

(1) **Lock chống chạy chồng** — DynamoDB conditional `PutItem` có TTL, hoặc Redis `SET NX EX`. (2) Viết job **idempotent** — ghi theo khoá kỳ báo cáo (`upsert`), xử lý theo khoảng thời gian truyền vào thay vì "từ lần chạy trước".
</details>

**5.** Quy trình: export dữ liệu (ECS task 20 phút) → xử lý song song 200 cửa hàng (Lambda) → gửi mail tổng hợp. Mỗi bước cần retry riêng và báo lỗi bước nào hỏng. Dịch vụ điều phối?

<details><summary>Đáp án</summary>

**AWS Step Functions**: bước 1 `arn:aws:states:::ecs:runTask.sync`, bước 2 **Map state** với `MaxConcurrency`, bước 3 SNS publish; `Retry`/`Catch` trên từng bước. Kích hoạt bằng EventBridge Scheduler.
</details>
