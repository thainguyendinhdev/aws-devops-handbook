# Lab: ECS Fargate + ALB + RDS bằng Terraform

> **Mục tiêu:**
> - Dựng hạ tầng gần production cho web app: VPC, ALB, ECS Fargate, RDS PostgreSQL, ECR, Secrets Manager, CloudWatch Logs, Auto Scaling
> - Hiểu từng module trong [`examples/terraform/03-ecs-fargate`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/03-ecs-fargate)
> - Push image đầu tiên, kiểm tra, debug bằng ECS Exec, deploy phiên bản mới, dọn dẹp
>
> **Liên quan chứng chỉ:** SAA-C03, DVA-C02, DOP-C02 (ECS, ALB, RDS, Secrets Manager); Terraform Associate
> **Chi phí lab:** môi trường `dev` ≈ **0.07 USD/giờ** (~1.7 USD/ngày). Destroy ngay khi học xong.

Yêu cầu trước: đã đọc [ECS: cluster, task, service](../06-ecs/03-ecs-khai-niem.md), có bucket state từ [chương State](03-state-backend.md), có Docker.

## Khái niệm: kiến trúc

```mermaid
flowchart TB
    U((Internet)) -->|":80 / :443"| ALB
    subgraph VPC["VPC 10.20.0.0/16 (dev)"]
      subgraph PUB["Public subnets · 10.20.0.0/24, 10.20.1.0/24"]
        ALB["ALB<br/>SG: 80,443 ← 0.0.0.0/0"]
        T1["Fargate task (web)<br/>SG: 3000 ← ALB SG"]
        T2["Fargate task (web)"]
      end
      subgraph PRIV["Private subnets · 10.20.10.0/24, 10.20.11.0/24"]
        RDS[("RDS PostgreSQL<br/>SG: 5432 ← task SG")]
      end
    end
    ALB -->|target type ip :3000| T1 & T2
    T1 & T2 --> RDS
    ECR[("ECR demo-web")] -. pull image .-> T1 & T2
    SM["Secrets Manager<br/>rds!db-… {username,password}"] -. inject env lúc start .-> T1 & T2
    T1 & T2 -. awslogs .-> CW["CloudWatch Logs<br/>/ecs/demo-dev-web"]
    AS["App Auto Scaling<br/>CPU 60%"] -. desired count .-> T1 & T2
```

Ở **dev**, task chạy trong public subnet với public IP để kéo image từ ECR mà **không cần NAT Gateway** (tiết kiệm ~45 USD/tháng). SG vẫn chỉ nhận traffic từ ALB. Ở **prd**, task chạy trong private subnet, đi ra qua NAT Gateway mỗi AZ.

```mermaid
flowchart LR
    subgraph dev
      direction TB
      d1[Task: public subnet + public IP] --> d2[IGW] --> d3[ECR / Logs / Secrets]
    end
    subgraph prd
      direction TB
      p1[Task: private subnet] --> p2[NAT GW mỗi AZ] --> p3[IGW] --> p4[ECR / Logs / Secrets]
    end
```

> 💡 **Mẹo:** Phương án thứ ba cho private subnet không cần NAT: **VPC Endpoints** (`ecr.api`, `ecr.dkr`, `logs`, `secretsmanager` dạng Interface + `s3` dạng Gateway). Mỗi Interface endpoint ~0.014 USD/giờ/AZ — với 4 endpoint × 2 AZ còn đắt hơn 1 NAT, nhưng an toàn hơn và không tốn phí xử lý dữ liệu NAT.

## Sơ đồ: phụ thuộc giữa các module

```mermaid
flowchart LR
    N[network] -->|vpc_id, public_subnet_ids| A[alb]
    N -->|subnet_ids| S[ecs_service]
    N -->|private_subnet_ids| R[rds]
    E[ecr] -->|repository_url| S
    A -->|target_group_arn, security_group_id| S
    S -->|security_group_id| R
    R -->|address, secret_arn| S
```

`ecs_service` ↔ `rds` tham chiếu lẫn nhau nhưng **không tạo vòng lặp**: Terraform tính phụ thuộc ở mức từng resource (SG của service → rule của DB SG; DB → task definition), không phải cả module.

## Thực hành

### Đọc code từng module

#### Module `network`

```hcl
locals {
  azs       = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  nat_count = var.enable_nat_gateway ? (var.single_nat_gateway ? 1 : length(local.azs)) : 0
}

resource "aws_subnet" "public" {
  count                   = length(local.azs)
  cidr_block              = cidrsubnet(var.vpc_cidr, 8, count.index)        # x.x.0.0/24, x.x.1.0/24
  map_public_ip_on_launch = true
  # ...
}

resource "aws_subnet" "private" {
  count      = length(local.azs)
  cidr_block = cidrsubnet(var.vpc_cidr, 8, count.index + 10)                # x.x.10.0/24, x.x.11.0/24
  # ...
}

# Mỗi AZ một route table private để trỏ về NAT cùng AZ (khi single_nat_gateway = false)
resource "aws_route" "private_nat" {
  count          = local.nat_count > 0 ? length(local.azs) : 0
  route_table_id = aws_route_table.private[count.index].id
  nat_gateway_id = aws_nat_gateway.this[var.single_nat_gateway ? 0 : count.index].id
  destination_cidr_block = "0.0.0.0/0"
}
```

Ba chế độ chỉ bằng 2 biến: không NAT (dev) · 1 NAT dùng chung (stg) · 1 NAT mỗi AZ (prd, chịu được mất 1 AZ).

#### Module `alb`

```hcl
# Fargate dùng network mode awsvpc -> mỗi task có ENI/IP riêng -> target_type = "ip"
resource "aws_lb_target_group" "app" {
  port                 = var.target_port      # 3000
  protocol             = "HTTP"
  target_type          = "ip"
  deregistration_delay = 30                   # mặc định 300s làm deploy chậm
  health_check {
    path    = "/health"
    matcher = "200"
  }
}

# Có certificate_arn -> 80 redirect sang 443; không có -> 80 forward thẳng
resource "aws_lb_listener" "http" {
  port     = 80
  protocol = "HTTP"
  default_action {
    type             = local.https ? "redirect" : "forward"
    target_group_arn = local.https ? null : aws_lb_target_group.app.arn
    dynamic "redirect" {
      for_each = local.https ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}
```

#### Module `ecr`

- `image_tag_mutability = "IMMUTABLE"`: không ghi đè được tag `v1` — mỗi bản build một tag mới (thường là Git SHA), rollback chắc chắn đúng image.
- `scan_on_push = true`: quét lỗ hổng cơ bản.
- Lifecycle policy: xoá image untagged sau 7 ngày, giữ 30 image mới nhất.
- `create = false` (prd cùng account): dùng `data "aws_ecr_repository"` đọc repo do dev tạo.

#### Module `rds`

```hcl
resource "aws_db_instance" "this" {
  engine                      = "postgres"
  engine_version              = var.engine_version          # "16"
  instance_class              = var.instance_class          # db.t4g.micro
  username                    = var.username
  manage_master_user_password = true    # RDS tự sinh mật khẩu, lưu Secrets Manager, tự xoay vòng
  storage_encrypted           = true
  publicly_accessible         = false
  db_subnet_group_name        = aws_db_subnet_group.this.name   # private subnets
  vpc_security_group_ids      = [aws_security_group.db.id]
  multi_az                    = var.multi_az
  deletion_protection         = var.deletion_protection
  skip_final_snapshot         = var.skip_final_snapshot
}

output "master_user_secret_arn" {
  value = aws_db_instance.this.master_user_secret[0].secret_arn
}
```

`manage_master_user_password = true` nghĩa là **mật khẩu không bao giờ xuất hiện trong code hay state** — chỉ ARN của secret.

#### Module `ecs-service`

**Hai IAM role — điểm hay thi:**

```mermaid
flowchart LR
    subgraph ER["Execution role (ECS agent dùng)"]
      e1[Pull image từ ECR]
      e2[Ghi log CloudWatch]
      e3[Đọc Secrets Manager<br/>lúc khởi động task]
    end
    subgraph TR["Task role (code của bạn dùng)"]
      t1[Gọi S3, SQS, DynamoDB…]
      t2[ssmmessages:* cho ECS Exec]
    end
```

```hcl
resource "aws_iam_role_policy_attachment" "execution_managed" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "execution_secrets" {   # chỉ đúng secret cần đọc
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution_secrets[0].json  # secretsmanager:GetSecretValue
}
```

**Task definition** — `container_definitions` là JSON, sinh bằng `jsonencode`:

```hcl
resource "aws_ecs_task_definition" "this" {
  family                   = local.service_name        # demo-dev-web
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu                   # 256 = 0.25 vCPU
  memory                   = var.memory                # 512 MiB
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([{
    name         = "web"
    image        = var.image                           # <ecr>/demo-web:v1
    portMappings = [{ containerPort = 3000 }]
    environment  = [for k, v in merge({ PORT = "3000" }, var.environment) : { name = k, value = v }]
    secrets      = [for k, v in var.secrets : { name = k, valueFrom = v }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = "/ecs/demo-dev-web"
        awslogs-region        = var.region
        awslogs-stream-prefix = "web"
      }
    }
  }])
}
```

Ở `envs/dev/main.tf`, secret của RDS được tách từng key JSON:

```hcl
secrets = {
  DB_USER     = "${module.rds[0].master_user_secret_arn}:username::"
  DB_PASSWORD = "${module.rds[0].master_user_secret_arn}:password::"
}
```

Cú pháp `valueFrom`: `<secret-arn>:<json-key>:<version-stage>:<version-id>`. Container nhận biến môi trường `DB_PASSWORD` đã giải mã; giá trị không hiện trong Console task definition.

**Service** — rolling update an toàn + tự rollback:

```hcl
resource "aws_ecs_service" "this" {
  desired_count          = var.desired_count
  enable_execute_command = true                    # cho phép "ssh" vào container qua ECS Exec

  deployment_minimum_healthy_percent = 100         # không giảm task cũ trước khi task mới healthy
  deployment_maximum_percent         = 200
  health_check_grace_period_seconds  = 30

  deployment_circuit_breaker {
    enable   = true
    rollback = true                                # task mới liên tục fail -> tự quay về revision cũ
  }

  capacity_provider_strategy {
    capacity_provider = var.use_fargate_spot ? "FARGATE_SPOT" : "FARGATE"
    weight            = 1
  }

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = [aws_security_group.service.id]
    assign_public_ip = var.assign_public_ip
  }

  load_balancer {
    target_group_arn = var.target_group_arn
    container_name   = "web"
    container_port   = 3000
  }

  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }
}
```

**Vì sao `ignore_changes = [task_definition]`?** Có hai "chủ" cùng sửa service:

| Ai | Sửa gì |
|---|---|
| Terraform | Hạ tầng: CPU, memory, env, secret, network… |
| CI/CD (chương 08) | Image tag mới mỗi lần merge code |

Nếu không ignore, sau khi CI deploy image `abc123`, lần `terraform apply` tiếp theo sẽ đưa service về revision Terraform biết (image `v1`) — **rollback ngoài ý muốn**. Đánh đổi: thay đổi cấu hình trong Terraform tạo revision mới nhưng chỉ có hiệu lực ở lần deploy tiếp theo (CI dựa trên revision mới nhất của family).

**Auto Scaling** theo CPU:

```hcl
resource "aws_appautoscaling_target" "this" {
  service_namespace  = "ecs"
  scalable_dimension = "ecs:service:DesiredCount"
  resource_id        = "service/${aws_ecs_cluster.this.name}/${aws_ecs_service.this.name}"
  min_capacity       = var.min_capacity
  max_capacity       = var.max_capacity
}

resource "aws_appautoscaling_policy" "cpu" {
  policy_type = "TargetTrackingScaling"
  # ...
  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value = 60
  }
}
```

### Bước 1 — Cấu hình backend

```bash
cd examples/terraform/03-ecs-fargate/envs/dev
```

Sửa `backend.tf`, thay `<ACCOUNT_ID>`:

```hcl
terraform {
  backend "s3" {
    bucket       = "demo-tfstate-123456789012-ap-northeast-1"
    key          = "03-ecs-fargate/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
```

Tuỳ chọn: `cp terraform.tfvars.example terraform.tfvars` và sửa.

```bash
terraform init
```

### Bước 2 — Tạo ECR trước

Service cần image tồn tại. Dùng `-target` để tạo riêng ECR:

```bash
terraform apply -target=module.ecr
```

```text
Warning: Resource targeting is in effect
...
Apply complete! Resources: 2 added, 0 changed, 0 destroyed.
```

> ⚠️ `-target` chỉ dùng cho tình huống đặc biệt như bootstrap; đừng dùng thường xuyên vì dễ làm state lệch với code.

### Bước 3 — Build & push image `v1`

```bash
REPO=$(terraform output -raw ecr_repository_url)
# 123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web

aws ecr get-login-password --region ap-northeast-1 \
  | docker login --username AWS --password-stdin "${REPO%%/*}"

# Mac Apple Silicon: bắt buộc --platform linux/amd64 vì task chạy X86_64
docker build --platform linux/amd64 -t "$REPO:v1" ../../../../app
docker push "$REPO:v1"
```

> 💡 Muốn dùng Graviton (rẻ hơn ~20%): build `--platform linux/arm64` và đặt `cpu_architecture = "ARM64"` cho module `ecs-service`.

### Bước 4 — Apply toàn bộ

```bash
terraform plan -out tfplan
```

```text
  # module.alb.aws_lb.this will be created
  # module.ecs_service.aws_ecs_cluster.this will be created
  # module.ecs_service.aws_ecs_service.this will be created
  # module.ecs_service.aws_ecs_task_definition.this will be created
  # module.network.aws_vpc.this will be created
  # module.rds[0].aws_db_instance.this will be created
  ...
Plan: 39 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + alb_dns_name           = (known after apply)
  + ecs_cluster_name       = "demo-dev-cluster"
  + ecs_service_name       = "demo-dev-web"
  + task_definition_family = "demo-dev-web"
```

```bash
terraform apply tfplan     # 10–15 phút, RDS mất nhiều thời gian nhất
```

### Bước 5 — Kiểm tra kết quả

```bash
URL=$(terraform output -raw app_url)
curl "$URL/health"
curl -s "$URL" | head

CLUSTER=$(terraform output -raw ecs_cluster_name)
SERVICE=$(terraform output -raw ecs_service_name)

aws ecs describe-services --cluster $CLUSTER --services $SERVICE \
  --query 'services[0].{running:runningCount,desired:desiredCount,status:deployments[0].rolloutState}'
# { "running": 1, "desired": 1, "status": "COMPLETED" }

# Log của container
aws logs tail "$(terraform output -raw log_group_name)" --follow
```

**ECS Exec** — vào shell trong container (cần [Session Manager plugin](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)):

```bash
TASK=$(aws ecs list-tasks --cluster $CLUSTER --service-name $SERVICE --query 'taskArns[0]' --output text)
aws ecs execute-command --cluster $CLUSTER --task $TASK --container web --interactive --command "/bin/sh"
# trong container:
env | grep DB_          # DB_HOST, DB_NAME, DB_USER, DB_PASSWORD đã được inject
```

Trong Console: **ECS → Clusters → demo-dev-cluster → Services → demo-dev-web** — xem tab *Deployments*, *Tasks*, *Logs*, *Health and metrics*.

### Bước 6 — Deploy phiên bản mới (thủ công)

Chương [CI/CD](../08-cicd/02-pipeline-ecs.md) tự động hoá bước này. Làm tay để hiểu:

```bash
docker build --platform linux/amd64 -t "$REPO:v2" ../../../../app
docker push "$REPO:v2"

# Lấy task definition hiện tại, đổi image, đăng ký revision mới
aws ecs describe-task-definition --task-definition demo-dev-web \
  --query 'taskDefinition' > td.json
jq --arg IMG "$REPO:v2" '.containerDefinitions[0].image = $IMG
  | del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities, .registeredAt, .registeredBy)' \
  td.json > td-v2.json
aws ecs register-task-definition --cli-input-json file://td-v2.json

# Cập nhật service sang revision mới nhất của family
aws ecs update-service --cluster $CLUSTER --service $SERVICE --task-definition demo-dev-web
aws ecs wait services-stable --cluster $CLUSTER --services $SERVICE
```

Quan sát rolling update:

```mermaid
sequenceDiagram
    participant ECS
    participant New as Task v2
    participant ALB
    participant Old as Task v1
    ECS->>New: khởi động (max 200%)
    New-->>ALB: đăng ký target, health check /health
    ALB-->>ECS: v2 healthy
    ECS->>ALB: deregister v1 (draining 30s)
    ECS->>Old: stop
    Note over ECS: circuit breaker: nếu v2 fail liên tục -> rollback về v1
```

**Thử circuit breaker:** push một image lỗi (ví dụ sửa app để `/health` trả 500) → deploy → sau vài lần task fail, deployment chuyển `FAILED` và service tự quay về revision trước.

### Bước 7 — Thử Auto Scaling (tuỳ chọn)

```bash
# Tạo tải ~3 phút (cài hey: brew install hey)
hey -z 3m -c 50 "$URL/"
watch -n 10 "aws ecs describe-services --cluster $CLUSTER --services $SERVICE --query 'services[0].desiredCount'"
```

CPU vượt 60% → desired count tăng (tối đa 2 ở dev). Hết tải ~ vài phút sau giảm về 1.

## Chi phí ước tính (ap-northeast-1, cập nhật: 12/2026)

| Thành phần | dev | prd |
|---|---|---|
| ALB | ~18 USD/tháng + LCU | ~18 USD + LCU |
| Fargate (0.25 vCPU/0.5 GB × 1, Spot) | ~4 USD | 0.5 vCPU/1 GB × 2 on-demand ≈ 45 USD |
| NAT Gateway | 0 | 2 × ~45 USD + data |
| RDS PostgreSQL | db.t4g.micro single-AZ ≈ 19 USD + 20 GB | db.t4g.small Multi-AZ ≈ 75 USD + storage |
| Public IPv4 (0.005 USD/giờ/IP) | ALB 2 IP + task 1 IP ≈ 11 USD | ALB 2 IP + NAT 2 IP ≈ 15 USD |
| Secrets Manager, CloudWatch Logs, ECR | ~1–2 USD | ~5 USD |
| **Tổng** | **~50 USD/tháng (~0.07 USD/giờ)** | **~250 USD/tháng** |

Giá thay đổi theo thời gian — kiểm tra bằng [AWS Pricing Calculator](https://calculator.aws/) hoặc [Infracost](https://www.infracost.io/) (`infracost breakdown --path .`).

## Dọn dẹp tài nguyên

```bash
cd examples/terraform/03-ecs-fargate/envs/dev
terraform destroy
```

- ECR (`force_delete = true` ở dev) bị xoá cùng toàn bộ image.
- RDS dev xoá không tạo snapshot (`skip_final_snapshot = true`).
- Secret do RDS quản lý bị xoá theo DB.
- **prd**: ALB và RDS có `deletion_protection` → phải tắt trước (`aws rds modify-db-instance --no-deletion-protection …`, hoặc sửa code) rồi mới destroy được; RDS tạo final snapshot `demo-prd-db-final` (tính phí lưu trữ — xoá thủ công nếu không cần).

Kiểm tra lại: Console → **VPC** (không còn `demo-dev`), **EC2 → Load Balancers**, **RDS**, **Elastic IPs**.

## Ghi nhớ cho kỳ thi

- 📝 **Execution role** (pull image, logs, secrets lúc start) ≠ **Task role** (quyền của ứng dụng). Đề DVA/SAA hay hỏi "container không đọc được S3" → task role; "task không start được vì không pull image / đọc secret" → execution role.
- 📝 Fargate + ALB → target group `ip`; EC2 launch type bridge mode → `instance` + dynamic port mapping.
- 📝 Secret inject qua `secrets` (`valueFrom` = ARN Secrets Manager hoặc SSM Parameter); đổi secret cần **deploy lại task** để nhận giá trị mới.
- 📝 Deployment circuit breaker tự rollback rolling update lỗi; blue/green dùng CodeDeploy hoặc ECS native blue/green.
- 📝 Task ở public subnet cần `assignPublicIp = ENABLED` để kéo image khi không có NAT/VPC endpoint.
- Terraform: `-target` cho bootstrap, `ignore_changes` khi tài nguyên có "chủ" khác (CI, autoscaling).

## Câu hỏi ôn tập

1. Task Fargate trong private subnet báo `CannotPullContainerError ... i/o timeout`. Nêu 2 cách khắc phục.
2. App trong container gọi S3 bị `AccessDenied`. Thêm quyền vào role nào?
3. Vì sao target group cho Fargate phải là `target_type = "ip"`?
4. Sau khi CI deploy image mới, đồng nghiệp chạy `terraform apply` và service quay về image cũ. Thiếu cấu hình gì?
5. Mật khẩu DB trong lab này nằm ở đâu, có trong Terraform state không?

<details>
<summary>Đáp án</summary>

1. (a) Thêm NAT Gateway và route `0.0.0.0/0` của private subnet trỏ về NAT; (b) tạo VPC endpoints `ecr.api`, `ecr.dkr`, `logs` (Interface) + `s3` (Gateway). Cách tạm cho dev: chạy task ở public subnet với `assign_public_ip = true`.
2. **Task role** (`task_role_arn`).
3. Fargate dùng network mode `awsvpc`, mỗi task có ENI và IP riêng, không gắn với EC2 instance nào.
4. `lifecycle { ignore_changes = [task_definition] }` trên `aws_ecs_service` (hoặc CI phải cập nhật biến image tag của Terraform).
5. Trong Secrets Manager (secret do RDS tạo nhờ `manage_master_user_password = true`). State chỉ chứa ARN của secret, không có mật khẩu.

</details>
