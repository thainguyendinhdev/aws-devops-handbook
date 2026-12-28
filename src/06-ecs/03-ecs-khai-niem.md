# ECS: cluster, task, service

> **Mục tiêu:**
> - Nắm chắc các khái niệm: **cluster, task definition, task, service, container definition**
> - Phân biệt **Fargate / EC2 / ECS Anywhere** và **capacity provider**
> - Hiểu network mode **awsvpc** và cách task nhận traffic từ ALB
> - Không bao giờ nhầm **task role** với **task execution role**
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA, DOP
> **Chi phí lab:** 0 USD (chương lý thuyết — lab ở [chương sau](04-lab-ecs-fargate.md))

## Khái niệm

**Amazon ECS (Elastic Container Service)** là dịch vụ điều phối container (*container orchestration*) của AWS: bạn mô tả "chạy image X, 2 bản, sau ALB, mỗi bản 0.5 vCPU / 1 GB", ECS lo đặt container lên hạ tầng, thay container chết, rolling deploy, scale.

Control plane của ECS **miễn phí** — bạn chỉ trả tiền cho tài nguyên chạy container (Fargate hoặc EC2).

### Các khái niệm cốt lõi

```mermaid
flowchart TB
    subgraph Cluster["Cluster: demo-cluster (nhóm logic)"]
        subgraph Service["Service: demo-web<br/>desired count = 2 · gắn ALB · rolling deploy"]
            T1["Task #1<br/>(đang chạy từ demo-web:3)"]
            T2["Task #2<br/>(đang chạy từ demo-web:3)"]
        end
        T3["Task chạy lẻ (standalone)<br/>ví dụ: migrate DB, batch job"]
    end
    TD["Task Definition: demo-web<br/>revision 1, 2, <b>3</b><br/>(bản thiết kế, bất biến)"]
    TD -->|tạo ra| T1
    TD -->|tạo ra| T2
    TD2["Task Definition: demo-migrate:1"] --> T3
    subgraph TaskDetail["Bên trong Task #1"]
        C1["Container 'web'<br/>image: demo-web:3f2a1c9<br/>port 3000"]
        C2["Container sidecar (tuỳ chọn)<br/>log router / proxy"]
    end
    T1 -.gồm.-> TaskDetail
```

| Khái niệm | Là gì | Tương đương ở thế giới EC2 |
|---|---|---|
| **Cluster** | Nhóm logic chứa service/task, gắn capacity provider | Một "môi trường" (dev / prd) |
| **Task Definition** | JSON mô tả 1+ container: image, CPU/RAM, port, env, secret, log, role. Mỗi lần sửa tạo **revision** mới (`demo-web:1`, `demo-web:2`…) | Launch Template |
| **Container definition** | Phần mô tả từng container trong task definition | — |
| **Task** | Một bản đang chạy của task definition (1+ container chạy chung, share network) | Một instance |
| **Service** | Giữ đúng *desired count* task, thay task chết, gắn load balancer, rolling deploy, auto scaling | Auto Scaling Group + ALB attachment |
| **Standalone task** | Task chạy một lần rồi dừng (`RunTask`), không có service quản lý | Chạy script tay / cron |
| **Scheduled task** | Task chạy theo lịch qua **EventBridge Scheduler** | Cron |

> 💡 **Mẹo:** Một task có thể chứa nhiều container (ví dụ app + sidecar log router). Các container trong cùng task **luôn được đặt cùng nhau**, cùng network namespace (gọi nhau qua `localhost`), có thể chia sẻ volume. Nếu hai thành phần scale độc lập → tách thành **hai service**.

### Launch type & capacity provider

| | **Fargate** | **EC2 launch type** | **ECS Anywhere (External)** |
|---|---|---|---|
| Ai quản lý server | AWS (serverless) | Bạn (ASG chạy ECS-optimized AMI) | Bạn (máy on-prem/cloud khác) |
| Tính tiền | vCPU + RAM theo giây của task | Theo EC2 instance | Phí theo giờ mỗi máy đăng ký |
| Vá OS, scale máy | Không cần | Bạn tự làm (hoặc dùng capacity provider + managed scaling) | Bạn |
| GPU, instance đặc thù, daemon | Không (Fargate không có GPU) | **Có** | Có |
| Network mode | Chỉ `awsvpc` | `awsvpc`, `bridge`, `host`, `none` | `bridge`, `host`, `none` |
| Hợp với | Đa số web/API, team nhỏ, không muốn quản lý server | Tải lớn ổn định (tối ưu chi phí), cần GPU, cần tuỳ biến host | Hybrid, dữ liệu phải ở on-prem |

**Capacity provider** = cách cluster lấy capacity. Service dùng *capacity provider strategy* thay vì chỉ định launch type cứng:

```json
"capacityProviderStrategy": [
  { "capacityProvider": "FARGATE",      "base": 1, "weight": 1 },
  { "capacityProvider": "FARGATE_SPOT", "base": 0, "weight": 3 }
]
```

→ Task đầu tiên luôn chạy Fargate thường (`base: 1`), các task sau chia 1 Fargate : 3 Fargate Spot. Chi tiết ở [ECS on EC2, Capacity Provider, Auto Scaling](05-ecs-ec2-scaling.md).

### Fargate: CPU và memory hợp lệ

| CPU (units) | vCPU | Memory hợp lệ |
|---|---|---|
| 256 | 0.25 | 512 MB, 1 GB, 2 GB |
| 512 | 0.5 | 1–4 GB (bước 1 GB) |
| 1024 | 1 | 2–8 GB (bước 1 GB) |
| 2048 | 2 | 4–16 GB (bước 1 GB) |
| 4096 | 4 | 8–30 GB (bước 1 GB) |
| 8192 | 8 | 16–60 GB (bước 4 GB) |
| 16384 | 16 | 32–120 GB (bước 8 GB) |

Mỗi task Fargate có **20 GiB ephemeral storage** mặc định, tăng được tới 200 GiB. Kiến trúc: `X86_64` hoặc `ARM64` (Graviton, rẻ hơn ~20%).

### Networking: chế độ awsvpc

Với `awsvpc` (bắt buộc cho Fargate, khuyên dùng cho EC2), **mỗi task có một ENI riêng** → có private IP riêng trong subnet và **Security Group riêng**, giống hệt một EC2 nhỏ.

![Kiến trúc ECS Fargate](../images/06-ecs/ecs-fargate-architecture.svg)

| Network mode | Mô tả | Khi nào |
|---|---|---|
| **awsvpc** | Mỗi task 1 ENI, 1 IP, 1 SG | Fargate; mặc định khuyên dùng |
| **bridge** | Docker bridge trên host EC2, map port động (`hostPort: 0`) | ECS on EC2 cần nhiều task/instance mà ENI có hạn |
| **host** | Container dùng thẳng network của host | Hiệu năng mạng cao, mỗi port chỉ 1 task/host |
| **none** | Không mạng | Job xử lý thuần |

Hệ quả quan trọng:

- **Target group phải có `target type = ip`** (đăng ký IP của task, không phải instance ID).
- SG của task chỉ cho phép port 3000 **từ SG của ALB**.
- Task trong **private subnet** muốn pull image từ ECR / đẩy log → cần **NAT Gateway** hoặc **VPC endpoints**. Task trong **public subnet** cần `assignPublicIp = ENABLED` (nếu không sẽ không pull được image).

```mermaid
flowchart LR
    ALB["ALB<br/>SG: demo-alb-sg<br/>in: 443/80 từ 0.0.0.0/0"] -->|"đăng ký IP task<br/>(target type: ip)<br/>port 3000"| ENI1
    subgraph Task["Fargate task"]
        ENI1["ENI 10.0.10.25<br/>SG: demo-web-task-sg<br/>in: 3000 từ demo-alb-sg"] --- C["container web :3000"]
    end
    C -->|"3306<br/>(RDS SG: in từ demo-web-task-sg)"| RDS[("RDS")]
    C -->|443 qua NAT / VPC endpoint| AWS["ECR · CloudWatch Logs · Secrets Manager"]
```

### Task role vs Task execution role

Đây là câu hỏi thi kinh điển:

| | **Task execution role** (`demo-ecs-task-execution`) | **Task role** (`demo-ecs-task`) |
|---|---|---|
| Ai dùng | **ECS agent / Fargate** (hạ tầng) | **Code app** bên trong container |
| Dùng để | Pull image từ ECR, ghi log vào CloudWatch, đọc secret từ Secrets Manager/SSM để inject vào env | Gọi AWS API từ app: đọc S3, ghi DynamoDB, gửi SQS, ECS Exec (ssmmessages) |
| Thời điểm | Trước và lúc khởi động container | Trong suốt thời gian container chạy |
| Policy điển hình | `AmazonECSTaskExecutionRolePolicy` + `secretsmanager:GetSecretValue` cho secret cụ thể | Policy tự viết, least privilege theo app |
| Trường trong task def | `executionRoleArn` | `taskRoleArn` |
| Trust principal | `ecs-tasks.amazonaws.com` | `ecs-tasks.amazonaws.com` |

```mermaid
sequenceDiagram
    participant ECS as ECS / Fargate agent
    participant ER as Execution role
    participant ECR as ECR
    participant SM as Secrets Manager
    participant C as Container app
    participant TR as Task role
    participant S3 as S3
    ECS->>ER: assume
    ER->>ECR: pull image
    ER->>SM: GetSecretValue (DB_PASSWORD)
    ECS->>C: start container, inject env + secret
    C->>TR: SDK lấy credentials (container credentials endpoint)
    TR->>S3: PutObject
```

> 📝 **Thi:** "Task không pull được image / không ghi log / không lấy được secret lúc start" → sửa **execution role**. "App trong container bị `AccessDenied` khi gọi S3" → sửa **task role**. Không bao giờ để access key trong env.

### Service: deployment & load balancing

| Thuộc tính service | Ý nghĩa |
|---|---|
| `desiredCount` | Số task muốn chạy |
| `minimumHealthyPercent` / `maximumPercent` | Rolling deploy: ví dụ 100/200 = khởi động task mới trước rồi mới dừng task cũ |
| `deploymentCircuitBreaker` | Tự dừng + **rollback** khi task mới liên tục fail |
| `healthCheckGracePeriodSeconds` | Bỏ qua health check ALB trong N giây đầu khi task khởi động |
| `loadBalancers` | Target group + container name + container port |
| `serviceConnectConfiguration` / `serviceRegistries` | Service-to-service: **Service Connect** (khuyên dùng) hoặc Cloud Map DNS |
| `deploymentController` | `ECS` (rolling, và các chiến lược blue/green, linear, canary native), `CODE_DEPLOY` (blue/green qua CodeDeploy), `EXTERNAL` |

> 💡 **Mẹo:** Từ 2025 ECS hỗ trợ **blue/green native** (không cần CodeDeploy), sau đó thêm canary và linear. Xem [Blue/Green deployment](../08-cicd/04-blue-green.md). Kiểm tra tài liệu mới nhất vì đề thi có thể vẫn hỏi theo cách CodeDeploy.

### Task definition mẫu (rút gọn)

```json
{
  "family": "demo-web",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "runtimePlatform": { "cpuArchitecture": "X86_64", "operatingSystemFamily": "LINUX" },
  "executionRoleArn": "arn:aws:iam::123456789012:role/demo-ecs-task-execution",
  "taskRoleArn": "arn:aws:iam::123456789012:role/demo-ecs-task",
  "containerDefinitions": [
    {
      "name": "web",
      "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1",
      "essential": true,
      "portMappings": [{ "containerPort": 3000, "protocol": "tcp" }],
      "environment": [{ "name": "APP_ENV", "value": "dev" }],
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/demo-web",
          "awslogs-region": "ap-northeast-1",
          "awslogs-stream-prefix": "web"
        }
      }
    }
  ]
}
```

Bản đầy đủ (health check, secrets, stopTimeout…) ở [Lab ECS Fargate](04-lab-ecs-fargate.md).

## Sơ đồ

Vòng đời một task:

```mermaid
stateDiagram-v2
    [*] --> PROVISIONING: RunTask / Service tạo task
    PROVISIONING --> PENDING: ENI gắn xong
    PENDING --> ACTIVATING: pull image, lấy secret
    ACTIVATING --> RUNNING: container start, đăng ký target group
    RUNNING --> DEACTIVATING: Stop / scale-in / deploy mới
    DEACTIVATING --> STOPPING: deregister target (chờ deregistration delay)
    STOPPING --> DEPROVISIONING: SIGTERM → chờ stopTimeout → SIGKILL
    DEPROVISIONING --> STOPPED: gỡ ENI
    STOPPED --> [*]
```

Luồng rolling deploy (`minimumHealthyPercent=100`, `maximumPercent=200`, desired = 2):

```mermaid
sequenceDiagram
    participant S as ECS Service
    participant TG as Target group
    participant Old as Task v1 (×2)
    participant New as Task v2 (×2)
    S->>New: Start 2 task v2 (tổng 4 ≤ 200%)
    New->>TG: Register, health check /health
    TG-->>S: v2 healthy
    S->>TG: Deregister v1
    TG-->>Old: draining (deregistration delay)
    S->>Old: SIGTERM → stop
    Note over S: Nếu v2 fail liên tục → circuit breaker rollback về v1
```

## Thực hành

Các lệnh khám phá (dùng sau khi làm [lab](04-lab-ecs-fargate.md)):

```bash
aws ecs list-clusters
aws ecs describe-clusters --clusters demo-cluster --include STATISTICS
aws ecs list-services --cluster demo-cluster
aws ecs describe-services --cluster demo-cluster --services demo-web \
  --query 'services[0].[status,desiredCount,runningCount,taskDefinition,deployments[].rolloutState]'
aws ecs list-task-definitions --family-prefix demo-web
aws ecs list-tasks --cluster demo-cluster --service-name demo-web
aws ecs describe-tasks --cluster demo-cluster --tasks <task-arn> \
  --query 'tasks[0].[lastStatus,healthStatus,stoppedReason,attachments[0].details]'
```

Terraform tối thiểu của cluster:

```hcl
resource "aws_ecs_cluster" "main" {
  name = "demo-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = ["FARGATE", "FARGATE_SPOT"]

  default_capacity_provider_strategy {
    capacity_provider = "FARGATE"
    base              = 1
    weight            = 1
  }
}
```

Dự án Terraform đầy đủ: [Lab ECS Fargate + ALB + RDS bằng Terraform](../07-terraform/06-lab-ecs-full.md).

## Kiểm tra kết quả

Tự trả lời được các câu sau là bạn đã nắm chương này:

- Sửa biến môi trường trong task definition thì task đang chạy có tự đổi không? (*Không — phải tạo revision mới và update service.*)
- Target group cho Fargate dùng target type gì? (*ip*)
- App cần đọc S3: gắn quyền vào role nào? (*task role*)

## Dọn dẹp tài nguyên

Chương lý thuyết, không tạo tài nguyên.

## Ghi nhớ cho kỳ thi

- 📝 **Task definition** = bản thiết kế có revision; **service** = giữ desired count + LB + deploy; **task** = bản chạy.
- 📝 Fargate: không quản lý server, chỉ `awsvpc`, không GPU; trả theo vCPU/GB-giờ (tính theo giây, tối thiểu 1 phút).
- 📝 **Execution role** = hạ tầng (ECR, logs, secrets lúc start). **Task role** = quyền của app.
- 📝 ALB + awsvpc → target type **ip**. Dynamic port mapping (`hostPort: 0`) chỉ dùng với **bridge** mode trên EC2.
- 📝 Fargate Spot: giảm tới ~70%, bị thu hồi với cảnh báo 2 phút (task nhận SIGTERM).
- 📝 Service-to-service discovery: **Service Connect** / Cloud Map.
- 📝 Chạy task theo lịch: **EventBridge Scheduler** → `RunTask`.
- 📝 Cần Kubernetes API / hệ sinh thái K8s → EKS; không cần → ECS đơn giản hơn ([so sánh](07-so-sanh.md)).

## Câu hỏi ôn tập

**1.** Container trên Fargate gọi `s3:GetObject` bị `AccessDenied`, trong khi task vẫn khởi động và ghi log bình thường. Sửa role nào?

<details><summary>Đáp án</summary>

**Task role** (`taskRoleArn`) — quyền dành cho code app. Execution role chỉ phục vụ pull image, ghi log, lấy secret lúc start, và việc task khởi động bình thường cho thấy execution role đã đúng.
</details>

**2.** Bạn tạo target group type `instance` cho ECS service Fargate. Chuyện gì xảy ra?

<details><summary>Đáp án</summary>

Không tạo/cập nhật service được: với network mode `awsvpc` (bắt buộc cho Fargate), target group phải có **target type `ip`**, vì ECS đăng ký IP của ENI từng task.
</details>

**3.** Một job xử lý ảnh cần GPU, chạy dạng container. Dùng Fargate được không?

<details><summary>Đáp án</summary>

Không — Fargate không hỗ trợ GPU. Dùng **ECS on EC2** với instance GPU (`g5`, `g6`…) và ECS GPU-optimized AMI, hoặc AWS Batch / EKS.
</details>

**4.** Muốn service luôn có ít nhất 2 task On-Demand, phần mở rộng thêm thì chạy trên Spot để tiết kiệm. Cấu hình?

<details><summary>Đáp án</summary>

Capacity provider strategy: `FARGATE` với `base: 2, weight: 1` và `FARGATE_SPOT` với `base: 0, weight: N` (ví dụ 3). Base đảm bảo 2 task đầu trên Fargate thường; các task sau chia theo weight.
</details>

**5.** Hai container cần giao tiếp qua `localhost` và luôn chạy cùng nhau. Đặt chúng thế nào?

<details><summary>Đáp án</summary>

Đặt trong **cùng một task definition** (hai container definition). Các container trong một task dùng chung network namespace (awsvpc) nên gọi nhau qua `localhost`, và luôn được schedule cùng nhau.
</details>
