# Secrets, logging, ECS Exec, debug

> **Mục tiêu:**
> - Inject secret từ **Secrets Manager / SSM Parameter Store** vào container đúng cách
> - Thu log bằng **awslogs** và **FireLens (Fluent Bit)**, truy vấn bằng Logs Insights
> - Vào shell container đang chạy bằng **ECS Exec**
> - Cấu hình deploy an toàn: **circuit breaker**, rollback theo alarm, tắt gọn (graceful shutdown)
> - Tra cứu nhanh các lỗi ECS thường gặp
>
> **Liên quan chứng chỉ:** DVA, SOA, DOP, SCS
> **Chi phí lab:** Secrets Manager 0.40 USD/secret/tháng; Parameter Store Standard miễn phí; CloudWatch Logs ~0.76 USD/GB ingest (Tokyo); Container Insights tính phí metric

## Khái niệm

Chạy được container chỉ là một nửa. Nửa còn lại là vận hành: cấu hình bí mật, log, vào debug khi có sự cố, deploy mà không làm sập hệ thống.

| Vấn đề | Công cụ ECS |
|---|---|
| Mật khẩu DB, API key | `secrets` trong container definition (Secrets Manager / SSM) |
| Cấu hình thường | `environment` hoặc `environmentFiles` (file `.env` trên S3) |
| Log | Log driver `awslogs` hoặc `awsfirelens` |
| Metric | CloudWatch `AWS/ECS` (CPU/Memory cấp service) + **Container Insights** (cấp task/container) |
| Vào container | **ECS Exec** (dựa trên SSM Session Manager) |
| Deploy hỏng | **Deployment circuit breaker**, **CloudWatch alarm rollback** |
| Tắt gọn | SIGTERM + `stopTimeout` + deregistration delay của target group |

## Sơ đồ

```mermaid
flowchart LR
    subgraph Start["Lúc task khởi động (execution role)"]
        SM[("Secrets Manager<br/>demo/db")] -->|GetSecretValue| AG["ECS / Fargate agent"]
        PS[("SSM Parameter Store<br/>/demo/web/API_KEY")] -->|GetParameters| AG
        AG -->|"env DB_PASSWORD, API_KEY"| C["Container web"]
    end
    C -->|stdout/stderr| LD{"Log driver"}
    LD -->|awslogs| CWL[("CloudWatch Logs<br/>/ecs/demo-web")]
    LD -->|awsfirelens| FB["Sidecar Fluent Bit"] --> S3[("S3")] & OS[("OpenSearch / Datadog")] & CWL
    DEV([Bạn]) -->|"aws ecs execute-command"| SSM["SSM Session Manager"] -->|"ssmmessages (task role)"| C
```

## Thực hành

### 1. Secrets

**1a. Tạo secret**

```bash
export AWS_REGION=ap-northeast-1
# Secret dạng JSON (Secrets Manager)
aws secretsmanager create-secret --name demo/db \
  --secret-string '{"username":"app","password":"Ch4ng3-Me!","host":"demo-db.xxxx.ap-northeast-1.rds.amazonaws.com"}'

# Parameter Store SecureString
aws ssm put-parameter --name /demo/web/API_KEY --type SecureString --value 'sk-test-123'
```

**1b. Khai báo trong container definition**

```json
"secrets": [
  {
    "name": "DB_PASSWORD",
    "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:demo/db-AbCdEf:password::"
  },
  {
    "name": "DB_USER",
    "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:demo/db-AbCdEf:username::"
  },
  {
    "name": "API_KEY",
    "valueFrom": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/web/API_KEY"
  }
]
```

Cú pháp `valueFrom` của Secrets Manager: `<secret-arn>:<json-key>:<version-stage>:<version-id>`. Bỏ trống json-key để lấy toàn bộ chuỗi.

**1c. Cấp quyền cho execution role** (không phải task role!)

```bash
cat > exec-secrets.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["secretsmanager:GetSecretValue"],
      "Resource": "arn:aws:secretsmanager:ap-northeast-1:*:secret:demo/*"
    },
    {
      "Effect": "Allow",
      "Action": ["ssm:GetParameters"],
      "Resource": "arn:aws:ssm:ap-northeast-1:*:parameter/demo/*"
    },
    {
      "Effect": "Allow",
      "Action": ["kms:Decrypt"],
      "Resource": "*",
      "Condition": { "StringEquals": { "kms:ViaService": ["secretsmanager.ap-northeast-1.amazonaws.com", "ssm.ap-northeast-1.amazonaws.com"] } }
    }
  ]
}
EOF
aws iam put-role-policy --role-name demo-ecs-task-execution \
  --policy-name read-demo-secrets --policy-document file://exec-secrets.json
```

**Console:** Task definition → *Create new revision* → container `web` → **Environment variables** → *Add environment variable* → Key `DB_PASSWORD`, Value type **ValueFrom**, Value = ARN như trên.

> ⚠️ **Cảnh báo:** Secret chỉ được đọc **lúc task khởi động**. Sau khi rotate mật khẩu, phải `aws ecs update-service --force-new-deployment` để task nạp giá trị mới. Muốn đọc động (không restart) thì app tự gọi SDK Secrets Manager bằng **task role** và cache.

| Cách | Ưu | Nhược |
|---|---|---|
| `environment` (plain) | Đơn giản | Lộ trong task definition, Console, API `DescribeTaskDefinition` — **không dùng cho secret** |
| `secrets` (Secrets Manager / SSM) | Không lộ giá trị trong task def, audit qua CloudTrail | Cần restart task khi đổi |
| App tự gọi SDK | Đọc động, hỗ trợ rotation không downtime | Phải viết code, cần task role |
| `environmentFiles` (S3) | Nhiều biến cấu hình | Không phải cho secret |

### 2. Logging

**2a. awslogs** (đã dùng ở lab):

```json
"logConfiguration": {
  "logDriver": "awslogs",
  "options": {
    "awslogs-group": "/ecs/demo-web",
    "awslogs-region": "ap-northeast-1",
    "awslogs-stream-prefix": "web",
    "mode": "non-blocking",
    "max-buffer-size": "25m"
  }
}
```

Log stream có dạng `web/web/<task-id>` → dễ tìm theo task.

```bash
aws logs tail /ecs/demo-web --follow --since 15m
aws logs tail /ecs/demo-web --filter-pattern '{ $.level = "error" }'
```

**CloudWatch Logs Insights** (CloudWatch → *Logs Insights* → chọn `/ecs/demo-web`):

```sql
fields @timestamp, @logStream, level, msg
| filter level = "error"
| sort @timestamp desc
| limit 50
```

```sql
-- Đếm log theo task trong 5 phút
stats count(*) as lines by @logStream, bin(5m)
| sort lines desc
```

> 💡 **Mẹo:** Ghi log dạng **JSON một dòng** (như app mẫu) → Logs Insights tự tách field (`level`, `msg`), filter pattern dạng `{ $.level = "error" }` hoạt động.

**2b. FireLens (Fluent Bit sidecar)** — khi cần đẩy log đi nhiều nơi, lọc/biến đổi log, hoặc gửi tới S3/OpenSearch/Datadog/New Relic:

```json
"containerDefinitions": [
  {
    "name": "log_router",
    "image": "public.ecr.aws/aws-observability/aws-for-fluent-bit:stable",
    "essential": true,
    "firelensConfiguration": { "type": "fluentbit" },
    "memoryReservation": 50,
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/demo-web-firelens",
        "awslogs-region": "ap-northeast-1",
        "awslogs-stream-prefix": "firelens"
      }
    }
  },
  {
    "name": "web",
    "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1",
    "essential": true,
    "logConfiguration": {
      "logDriver": "awsfirelens",
      "options": {
        "Name": "s3",
        "region": "ap-northeast-1",
        "bucket": "demo-web-logs-123456789012",
        "total_file_size": "10M",
        "upload_timeout": "1m",
        "s3_key_format": "/demo-web/%Y/%m/%d/$TAG/%H-%M-%S"
      }
    }
  }
]
```

Khi dùng FireLens đẩy lên S3, **task role** cần `s3:PutObject` trên bucket (Fluent Bit chạy như một phần của app).

### 3. ECS Exec — vào shell container

Điều kiện:

1. Service/task bật `enableExecuteCommand` (`--enable-execute-command`).
2. **Task role** có quyền `ssmmessages:*Channel`.
3. Task ra được endpoint `ssmmessages` (Internet/NAT hoặc VPC endpoint).
4. Máy bạn cài **Session Manager plugin**.
5. Container **không** đặt `readonlyRootFilesystem: true`.

```bash
cat > ecs-exec.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": [
      "ssmmessages:CreateControlChannel",
      "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel",
      "ssmmessages:OpenDataChannel"
    ],
    "Resource": "*"
  }]
}
EOF
aws iam put-role-policy --role-name demo-ecs-task --policy-name ecs-exec --policy-document file://ecs-exec.json

# Bật cho service (nếu chưa bật) và tạo lại task để có SSM agent
aws ecs update-service --cluster demo-cluster --service demo-web \
  --enable-execute-command --force-new-deployment
aws ecs wait services-stable --cluster demo-cluster --services demo-web

TASK=$(aws ecs list-tasks --cluster demo-cluster --service-name demo-web --query 'taskArns[0]' --output text)
aws ecs describe-tasks --cluster demo-cluster --tasks $TASK \
  --query 'tasks[0].containers[0].managedAgents'      # ExecuteCommandAgent: RUNNING

aws ecs execute-command --cluster demo-cluster --task $TASK --container web \
  --interactive --command "/bin/sh"
# Trong container:
#   env | sort
#   wget -qO- localhost:3000/health
#   cat /etc/os-release
```

Không vào được? Dùng script kiểm tra chính thức của AWS:

```bash
curl -sO https://raw.githubusercontent.com/aws-containers/amazon-ecs-exec-checker/main/check-ecs-exec.sh
chmod +x check-ecs-exec.sh
./check-ecs-exec.sh demo-cluster $TASK
```

Audit và kiểm soát:

- Cấu hình ở cluster: `executeCommandConfiguration` → log toàn bộ phiên vào CloudWatch Logs/S3, mã hoá bằng KMS.
- Hạn chế ai được exec bằng IAM `ecs:ExecuteCommand`, có thể theo tag cluster/container:

```json
{
  "Effect": "Allow",
  "Action": "ecs:ExecuteCommand",
  "Resource": "arn:aws:ecs:ap-northeast-1:123456789012:task/demo-cluster/*",
  "Condition": { "StringEquals": { "ecs:container-name": "web" } }
}
```

### 4. Deploy an toàn

**Circuit breaker + alarm rollback:**

```bash
aws ecs update-service --cluster demo-cluster --service demo-web \
  --deployment-configuration '{
    "minimumHealthyPercent": 100,
    "maximumPercent": 200,
    "deploymentCircuitBreaker": { "enable": true, "rollback": true },
    "alarms": { "alarmNames": ["demo-web-5xx-high"], "enable": true, "rollback": true }
  }'
```

Alarm ví dụ: ALB `HTTPCode_Target_5XX_Count` > 10 trong 1 phút ([CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md)). Trong lúc deploy, nếu alarm chuyển `ALARM` → ECS tự rollback.

**Graceful shutdown — các mốc thời gian phải khớp nhau:**

```mermaid
sequenceDiagram
    participant ECS
    participant ALB as Target group
    participant C as Container
    ECS->>ALB: Deregister target
    Note over ALB: deregistration_delay (30s):<br/>không gửi request mới,<br/>chờ request đang chạy xong
    ECS->>C: SIGTERM
    Note over C: app ngừng nhận kết nối,<br/>xử lý nốt, đóng DB pool
    Note over ECS,C: chờ tối đa stopTimeout (30s, Fargate max 120s)
    ECS->>C: SIGKILL (nếu chưa thoát)
```

Quy tắc: app tắt xong < `stopTimeout`; request dài nhất < `deregistration_delay`.

### 5. Metric & Container Insights

```bash
# Bật Container Insights (enhanced observability) cho cluster
aws ecs update-cluster-settings --cluster demo-cluster \
  --settings name=containerInsights,value=enhanced
```

| Metric | Namespace | Dùng để |
|---|---|---|
| `CPUUtilization`, `MemoryUtilization` (service) | `AWS/ECS` | Auto scaling, alarm |
| `RunningTaskCount`, task/container CPU, memory, network, restart | `ECS/ContainerInsights` | Debug từng task |
| `HTTPCode_Target_5XX_Count`, `TargetResponseTime`, `UnHealthyHostCount` | `AWS/ApplicationELB` | Sức khoẻ phía người dùng |

### 6. Bảng lỗi thường gặp

Đầu tiên luôn xem: ECS → service → **Events**, và task đã dừng → **Stopped reason** + **Container exit code**.

```bash
aws ecs list-tasks --cluster demo-cluster --service-name demo-web --desired-status STOPPED
aws ecs describe-tasks --cluster demo-cluster --tasks <task-arn> \
  --query 'tasks[0].[stopCode,stoppedReason,containers[].[name,exitCode,reason]]'
```

| Lỗi / triệu chứng | Nguyên nhân | Cách sửa |
|---|---|---|
| `CannotPullContainerError: ... i/o timeout` | Task không ra Internet: public subnet nhưng tắt public IP; private subnet thiếu NAT/endpoint | Bật `assignPublicIp`, thêm NAT hoặc endpoint `ecr.api`, `ecr.dkr`, S3 gateway |
| `CannotPullContainerError: ... not found` / `manifest unknown` | Sai tag/URI, image chưa push, sai region | `aws ecr describe-images`, kiểm tra URI |
| `CannotPullContainerError: ... AccessDenied` | Execution role thiếu quyền ECR, hoặc repo cross-account chưa có repository policy | Gắn `AmazonECSTaskExecutionRolePolicy`, sửa repo policy |
| `ResourceInitializationError: unable to pull secrets or registry auth` | Execution role thiếu `secretsmanager:GetSecretValue`/`ssm:GetParameters`/`kms:Decrypt`, hoặc không tới được endpoint Secrets Manager/SSM | Thêm quyền; thêm VPC endpoint `secretsmanager`/`ssm` |
| `ResourceInitializationError: ... log group does not exist` | Chưa tạo log group | Tạo log group hoặc cho quyền `logs:CreateLogGroup` + `awslogs-create-group: true` |
| `exec format error` | Kiến trúc image ≠ `runtimePlatform` | Build `--platform linux/amd64` hoặc chọn ARM64 |
| `Essential container in task exited` + exit code **1** | App crash khi khởi động (thiếu env, lỗi code, không kết nối DB) | Xem log CloudWatch của task |
| Exit code **137** | Bị SIGKILL: vượt **memory** limit (OOM) hoặc không thoát kịp sau SIGTERM | Tăng memory, sửa leak; xử lý SIGTERM, tăng `stopTimeout` |
| Exit code **139** | Segmentation fault | Lỗi native module/binary |
| Exit code **143** | Thoát sau SIGTERM (bình thường khi stop/deploy) | Không cần sửa |
| `Task failed ELB health checks in (target-group ...)` | Sai path/port health check, SG không cho ALB vào, app lắng nghe `127.0.0.1`, khởi động chậm | Sửa TG health check, SG task nhận từ SG ALB, listen `0.0.0.0`, tăng grace period |
| `Task failed container health checks` | Lệnh `healthCheck` trong container fail (thiếu `curl` trong image…) | Dùng công cụ có trong image (`wget` với alpine), tăng `startPeriod` |
| `service ... was unable to place a task because no container instance met all of its requirements` | ECS on EC2 thiếu CPU/RAM/ENI/port | Capacity provider managed scaling, instance lớn hơn, ENI trunking, dynamic port |
| `unable to place a task ... RESOURCE:ENI` / subnet hết IP | Subnet hết địa chỉ IP | Subnet lớn hơn (/20), thêm subnet |
| Deploy treo `IN_PROGRESS` rất lâu | Task mới không bao giờ healthy, không bật circuit breaker | Bật circuit breaker + rollback, xem Events |
| `AccessDenied` khi app gọi AWS API | Task role thiếu quyền (không phải execution role) | Thêm policy vào task role |
| ECS Exec: `TargetNotConnectedException` | Thiếu quyền `ssmmessages` ở task role, chưa bật exec khi task tạo, không có đường tới ssmmessages | Thêm quyền, `--force-new-deployment`, endpoint `ssmmessages` |

```mermaid
flowchart TD
    A[Task không chạy / bị dừng] --> B{Stopped reason?}
    B -->|CannotPullContainerError| N[Kiểm tra mạng ra ECR<br/>+ execution role + URI]
    B -->|ResourceInitializationError| S[Execution role: secrets, logs<br/>+ endpoint Secrets Manager/SSM]
    B -->|Essential container exited| E{Exit code?}
    E -->|1| L[Xem log CloudWatch:<br/>lỗi app, thiếu env]
    E -->|137| M[OOM: tăng memory<br/>hoặc xử lý SIGTERM]
    E -->|exec format error| R[Sai kiến trúc CPU]
    B -->|ELB health checks| H[Path/port TG, SG ALB→task,<br/>listen 0.0.0.0, grace period]
```

## Kiểm tra kết quả

- `aws ecs execute-command ... --command "env"` thấy `DB_PASSWORD` có giá trị (và **không** thấy giá trị này trong `aws ecs describe-task-definition`).
- Logs Insights trả về log JSON có field `level`, `msg`.
- Deploy revision hỏng → `rolloutState: FAILED` và service tự quay về revision cũ.

## Dọn dẹp tài nguyên

```bash
aws secretsmanager delete-secret --secret-id demo/db --force-delete-without-recovery
aws ssm delete-parameter --name /demo/web/API_KEY
aws iam delete-role-policy --role-name demo-ecs-task-execution --policy-name read-demo-secrets
aws iam delete-role-policy --role-name demo-ecs-task --policy-name ecs-exec
aws ecs update-cluster-settings --cluster demo-cluster --settings name=containerInsights,value=disabled
```

## Ghi nhớ cho kỳ thi

- 📝 Secret trong ECS: trường **`secrets`** + `valueFrom` (Secrets Manager hoặc SSM), quyền đọc nằm ở **execution role**. Không đặt secret trong `environment`.
- 📝 Secret được inject lúc start — rotate xong cần **force new deployment**.
- 📝 Log: `awslogs` → CloudWatch; cần định tuyến nhiều đích / biến đổi → **FireLens** (Fluent Bit/Fluentd).
- 📝 Vào container đang chạy: **ECS Exec** (`aws ecs execute-command`), cần task role `ssmmessages`, audit qua CloudTrail + log phiên.
- 📝 Exit code 137 = SIGKILL (thường OOM); 143 = SIGTERM bình thường.
- 📝 Deploy tự rollback: **circuit breaker** (task không ổn định) hoặc **CloudWatch alarms** trong deployment configuration.
- 📝 Metric chi tiết từng task/container → **Container Insights**.

## Câu hỏi ôn tập

**1.** Task dừng với `ResourceInitializationError: unable to pull secrets or registry auth: ... AccessDeniedException ... secretsmanager:GetSecretValue`. Sửa thế nào?

<details><summary>Đáp án</summary>

Thêm quyền `secretsmanager:GetSecretValue` cho secret đó (và `kms:Decrypt` nếu secret dùng CMK) vào **task execution role**. Task role không liên quan vì secret được agent lấy trước khi container chạy.
</details>

**2.** Đội bảo mật đã rotate mật khẩu DB trong Secrets Manager, nhưng app vẫn dùng mật khẩu cũ và bắt đầu lỗi kết nối. Vì sao và xử lý?

<details><summary>Đáp án</summary>

Giá trị secret được inject vào biến môi trường **chỉ lúc task khởi động**. Cần `update-service --force-new-deployment` để task mới đọc giá trị mới. Lâu dài: app tự lấy secret qua SDK (task role) có cache/refresh, hoặc dùng RDS Proxy / IAM authentication.
</details>

**3.** Container bị dừng liên tục với exit code 137 vào giờ cao điểm. Nguyên nhân khả dĩ nhất?

<details><summary>Đáp án</summary>

Container bị **OOM kill** do vượt memory limit của task/container khi tải cao. Tăng `memory`, kiểm tra memory leak, xem `MemoryUtilization` trong Container Insights; cân nhắc scale theo memory.
</details>

**4.** Cần lưu log container vào S3 để lưu trữ lâu dài và đồng thời gửi lỗi sang Datadog. Giải pháp?

<details><summary>Đáp án</summary>

Dùng **FireLens** với sidecar **Fluent Bit** (`aws-for-fluent-bit`), cấu hình nhiều output (S3 + Datadog). Task role cần quyền `s3:PutObject`. (Phương án khác: awslogs → CloudWatch → subscription filter tới Firehose → S3.)
</details>

**5.** Developer muốn chạy lệnh debug bên trong container Fargate đang chạy. Không có SSH. Làm thế nào?

<details><summary>Đáp án</summary>

**ECS Exec**: bật `enableExecuteCommand` cho service, thêm quyền `ssmmessages:*` vào task role, cài Session Manager plugin, rồi `aws ecs execute-command --cluster ... --task ... --container web --interactive --command "/bin/sh"`.
</details>
