# examples/batch — Job định kỳ: EventBridge Scheduler → ECS Fargate

Chạy một job theo lịch (mặc định 02:00 giờ Tokyo mỗi ngày) bằng **EventBridge Scheduler → ECS RunTask (Fargate)**, có DLQ và cảnh báo khi job lỗi.

Đi kèm chương [Batch & job định kỳ](../../src/12-devops-chuyen-sau/05-batch-job.md).

## Tạo ra những gì

| Tài nguyên | Tên (mặc định `name = demo-dev-nightly-report`) | Vai trò |
|---|---|---|
| ECS task definition | `demo-dev-nightly-report` | Image của app + `command` của job |
| IAM role | `…-execution`, `…-task` | Pull image / ghi log; quyền của code trong job |
| CloudWatch log group | `/ecs/demo-dev-nightly-report` | Log từng lần chạy (stream `job/job/<task-id>`) |
| EventBridge Scheduler schedule | `demo-dev-nightly-report` | `cron(0 2 * * ? *)`, `Asia/Tokyo`, retry 3 lần, DLQ |
| IAM role | `…-scheduler` | `ecs:RunTask` chỉ trên family này + cluster này, `iam:PassRole` 2 role của job |
| SQS | `…-scheduler-dlq` | Sự kiện không gọi được RunTask |
| EventBridge rule | `…-failed` | Task `STOPPED` với exit code ≠ 0 hoặc `TaskFailedToStart` → SNS |
| CloudWatch alarm | `…-scheduler-dlq` | DLQ có message → SNS |
| SNS topic | `…-alerts` | Email cảnh báo (nếu đặt `alert_email`) |

## Yêu cầu

- ECS cluster có sẵn (ví dụ `demo-dev-cluster` từ `examples/terraform/03-ecs-fargate`).
- Subnet + security group cho task (chỉ cần outbound). Subnet public không có NAT → `assign_public_ip = true`.
- Image trong ECR (ví dụ `demo-web:<git-sha>` từ `examples/app`).

## Chạy

```bash
cp terraform.tfvars.example terraform.tfvars   # sửa subnet, SG, image, email
terraform init
terraform apply
```

Xác nhận email subscription của SNS. Chạy thử ngay không cần chờ lịch:

```bash
aws ecs run-task --cluster demo-dev-cluster --task-definition demo-dev-nightly-report \
  --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[subnet-xxx],securityGroups=[sg-xxx],assignPublicIp=ENABLED}"
aws logs tail /ecs/demo-dev-nightly-report --follow
```

Thử cảnh báo: đặt `command = ["sh", "-c", "echo boom; exit 1"]`, `terraform apply`, chạy tay lại → nhận email `job FAILED ... exitCode=1`.

## Ghi chú thiết kế

- Schedule trỏ vào task definition **không kèm revision** → luôn chạy revision mới nhất. CI chỉ cần đăng ký revision mới với image mới.
- Retry/DLQ của Scheduler chỉ bắt lỗi **gọi RunTask**. Lỗi bên trong job được bắt bởi EventBridge rule `ECS Task State Change`.
- ECS RunTask không có timeout: tự đặt timeout trong code, hoặc chạy qua Step Functions / AWS Batch.

## Dọn dẹp

```bash
terraform destroy
```

Chi phí khi không chạy gần như bằng 0 (Scheduler miễn phí 14 triệu lần gọi/tháng; Fargate tính theo giây chạy; SNS/SQS/EventBridge rule không tốn tiền khi không có sự kiện) — cập nhật: 12/2026.
