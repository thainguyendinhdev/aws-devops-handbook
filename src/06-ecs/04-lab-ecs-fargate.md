# Lab: Deploy web lên ECS Fargate (Console)

> **Mục tiêu:**
> - Deploy app mẫu [`examples/app`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/app) lên **ECS Fargate** sau **ALB**, 2 task ở 2 AZ
> - Viết task definition đầy đủ: health check, log, env, role
> - Thực hiện **rolling deploy** phiên bản mới và **rollback**
> - Làm lại toàn bộ bằng AWS CLI
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA, DOP
> **Chi phí lab (Tokyo, cập nhật: 12/2026):** 2 task × (0.25 vCPU + 0.5 GB) ≈ 0.031 USD/giờ + ALB ≈ 0.024 USD/giờ + IPv4 public ≈ 0.005 USD/giờ/IP → **~0.07 USD/giờ** (bản public subnet). Bản private subnet cộng thêm NAT Gateway ≈ 0.062 USD/giờ **mỗi NAT** + phí xử lý dữ liệu. Làm xong nhớ dọn dẹp.

## Khái niệm

Lab này dựng đúng kiến trúc ở [chương trước](03-ecs-khai-niem.md), bằng tay trên Console để bạn thấy từng mảnh ghép. Sau đó [Phần Terraform](../07-terraform/06-lab-ecs-full.md) sẽ tự động hoá toàn bộ và [Phần CI/CD](../08-cicd/02-pipeline-ecs.md) sẽ deploy mỗi lần push code.

### Hai phương án mạng

| | **A. Public subnet + public IP** (lab này) | **B. Private subnet + NAT / VPC endpoints** (production) |
|---|---|---|
| Task đặt ở | Public subnet của default VPC | Private subnet của VPC tự dựng |
| Task ra Internet (pull ECR, ghi log) | Qua IGW nhờ `assignPublicIp=ENABLED` | Qua NAT Gateway hoặc VPC endpoints |
| Ai truy cập được task | Chỉ ALB (SG của task chỉ nhận từ SG ALB) | Chỉ ALB |
| Chi phí thêm | IPv4 public mỗi task | NAT ~45 USD/tháng/AZ hoặc endpoints ~10 USD/tháng/endpoint/AZ |
| Bảo mật | Ổn nếu SG đúng, nhưng task có IP public | **Tốt nhất** — task không có đường vào trực tiếp |
| Dùng khi | Học, dev, chi phí thấp | Production, compliance |

> 💡 **Mẹo:** Với SG đúng (chỉ cho phép port 3000 từ SG của ALB), phương án A vẫn không ai truy cập trực tiếp task được. Nhưng đề thi và các audit bảo mật luôn kỳ vọng **phương án B**. Lab Terraform dựng phương án B.

## Sơ đồ

![Kiến trúc ECS Fargate](../images/06-ecs/ecs-fargate-architecture.svg)

*Sơ đồ trên là phương án B (production). Lab Console dưới đây dùng phương án A để tiết kiệm:*

```mermaid
flowchart LR
    U([Internet]) -->|HTTP :80| ALB
    subgraph VPC["Default VPC — ap-northeast-1"]
        ALB["ALB demo-alb<br/>SG demo-alb-sg"]
        subgraph A["Public subnet 1a"]
            T1["Fargate task<br/>web :3000<br/>public IP (chỉ để đi ra)"]
        end
        subgraph C["Public subnet 1c"]
            T2["Fargate task<br/>web :3000"]
        end
        ALB -->|TG demo-web-tg<br/>type ip :3000| T1
        ALB --> T2
    end
    T1 & T2 -.pull image.-> ECR[("ECR demo-web")]
    T1 & T2 -.stdout.-> CW["CloudWatch Logs<br/>/ecs/demo-web"]
```

## Thực hành

### Bước 0 — Chuẩn bị

```bash
export AWS_REGION=ap-northeast-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_REGISTRY=$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
```

Image `demo-web:v1` phải có trong ECR. Nếu chưa, làm theo [chương ECR](02-ecr.md):

```bash
aws ecr create-repository --repository-name demo-web --image-tag-mutability IMMUTABLE \
  --image-scanning-configuration scanOnPush=true 2>/dev/null || true
aws ecr get-login-password | docker login --username AWS --password-stdin $ECR_REGISTRY
cd examples/app
docker buildx build --platform linux/amd64 -t $ECR_REGISTRY/demo-web:v1 --push .
```

### Bước 1 — IAM roles

**1a. Task execution role** `demo-ecs-task-execution`

**Console:** IAM → **Roles** → **Create role**
- Trusted entity: **AWS service** → Service: **Elastic Container Service** → Use case: **Elastic Container Service Task** → Next
- Permissions: tick **AmazonECSTaskExecutionRolePolicy** → Next
- Role name: `demo-ecs-task-execution` → **Create role**

**1b. Task role** `demo-ecs-task` — làm giống hệt nhưng **không gắn policy nào** (app mẫu không gọi AWS API). Sau này app cần S3/SQS thì thêm vào role này. ECS Exec cũng cần quyền ở role này ([chương vận hành](06-ecs-van-hanh.md)).

```bash
cat > ecs-trust.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ecs-tasks.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
EOF
aws iam create-role --role-name demo-ecs-task-execution --assume-role-policy-document file://ecs-trust.json
aws iam attach-role-policy --role-name demo-ecs-task-execution \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
aws iam create-role --role-name demo-ecs-task --assume-role-policy-document file://ecs-trust.json
```

### Bước 2 — CloudWatch log group

**Console:** CloudWatch → *Logs* → **Log groups** → **Create log group** → name `/ecs/demo-web`, retention **7 days**.

```bash
aws logs create-log-group --log-group-name /ecs/demo-web
aws logs put-retention-policy --log-group-name /ecs/demo-web --retention-in-days 7
```

> ⚠️ **Cảnh báo:** `AmazonECSTaskExecutionRolePolicy` **không có** quyền `logs:CreateLogGroup`. Nếu không tạo trước log group (hoặc không thêm quyền đó), task sẽ fail với `ResourceInitializationError ... log group does not exist`.

### Bước 3 — Security Groups

| SG | Inbound | Gắn vào |
|---|---|---|
| `demo-alb-sg` | TCP 80 từ `0.0.0.0/0` (thêm 443 nếu bật HTTPS) | ALB |
| `demo-web-task-sg` | TCP **3000** từ **SG `demo-alb-sg`** | Task |

**Console:** EC2 → **Security Groups** → **Create security group** (VPC: default) — tạo lần lượt hai SG theo bảng. Với `demo-web-task-sg`, ở *Source* chọn *Custom* và gõ `demo-alb-sg` để chọn SG.

```bash
VPC_ID=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
SUBNETS=$(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC_ID Name=default-for-az,Values=true \
  --query 'Subnets[].SubnetId' --output text)
SUBNETS_CSV=$(echo $SUBNETS | tr ' ' ',')

ALB_SG=$(aws ec2 create-security-group --group-name demo-alb-sg --description "demo ALB" \
  --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0

TASK_SG=$(aws ec2 create-security-group --group-name demo-web-task-sg --description "demo-web tasks" \
  --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $TASK_SG --protocol tcp --port 3000 --source-group $ALB_SG
```

(Nếu còn `demo-alb-sg` từ [lab ASG](../04-ec2/04-auto-scaling.md), xoá hoặc đổi tên.)

### Bước 4 — Target group (type IP)

**Console:** EC2 → **Target Groups** → **Create target group**

| Trường | Giá trị |
|---|---|
| Choose a target type | **IP addresses** ⚠️ (không phải Instances) |
| Target group name | `demo-web-tg` |
| Protocol : Port | HTTP : **3000** |
| VPC | default |
| Health check path | `/health` |
| Advanced: Healthy / Unhealthy threshold | 2 / 3 |
| Interval / Timeout | 15s / 5s |

→ Next → **không** thêm IP nào (ECS sẽ tự đăng ký) → **Create target group**. Vào tab *Attributes* → **Deregistration delay** = `30` giây.

```bash
TG_ARN=$(aws elbv2 create-target-group --name demo-web-tg --protocol HTTP --port 3000 \
  --vpc-id $VPC_ID --target-type ip --health-check-path /health \
  --health-check-interval-seconds 15 --healthy-threshold-count 2 --unhealthy-threshold-count 3 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 modify-target-group-attributes --target-group-arn $TG_ARN \
  --attributes Key=deregistration_delay.timeout_seconds,Value=30
```

### Bước 5 — Application Load Balancer

**Console:** EC2 → **Load Balancers** → **Create load balancer** → *Application Load Balancer*

| Trường | Giá trị |
|---|---|
| Name | `demo-alb` |
| Scheme | Internet-facing |
| Network mapping | default VPC, tick tất cả AZ có subnet (ít nhất 2) |
| Security groups | chỉ `demo-alb-sg` |
| Listener | HTTP : 80 → Forward to `demo-web-tg` |

→ **Create load balancer**. Copy **DNS name**.

```bash
ALB_ARN=$(aws elbv2 create-load-balancer --name demo-alb --type application --scheme internet-facing \
  --security-groups $ALB_SG --subnets $SUBNETS \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
aws elbv2 create-listener --load-balancer-arn $ALB_ARN --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn=$TG_ARN
ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns $ALB_ARN \
  --query 'LoadBalancers[0].DNSName' --output text)
echo $ALB_DNS
```

> 💡 **Mẹo:** Có domain + chứng chỉ ACM? Thêm listener HTTPS:443 với certificate, và listener 80 chuyển thành *Redirect to HTTPS*. Xem [CloudFront & ACM](../03-networking/05-cloudfront-acm.md).

### Bước 6 — Tạo cluster

**Console:** Amazon Elastic Container Service → **Clusters** → **Create cluster**

- Cluster name: `demo-cluster`
- Infrastructure: ✅ **AWS Fargate (serverless)** (bỏ tick Amazon EC2 instances)
- Monitoring: (tuỳ chọn) bật **Container Insights** — có tính phí CloudWatch
- → **Create**

```bash
aws ecs create-cluster --cluster-name demo-cluster \
  --capacity-providers FARGATE FARGATE_SPOT \
  --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1
```

### Bước 7 — Task definition

Toàn bộ task definition (lưu thành `taskdef.json`, thay `123456789012` bằng account ID của bạn):

```json
{
  "family": "demo-web",
  "networkMode": "awsvpc",
  "requiresCompatibilities": ["FARGATE"],
  "cpu": "256",
  "memory": "512",
  "runtimePlatform": {
    "cpuArchitecture": "X86_64",
    "operatingSystemFamily": "LINUX"
  },
  "executionRoleArn": "arn:aws:iam::123456789012:role/demo-ecs-task-execution",
  "taskRoleArn": "arn:aws:iam::123456789012:role/demo-ecs-task",
  "containerDefinitions": [
    {
      "name": "web",
      "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1",
      "essential": true,
      "portMappings": [
        { "name": "web-3000", "containerPort": 3000, "protocol": "tcp", "appProtocol": "http" }
      ],
      "environment": [
        { "name": "APP_ENV", "value": "ecs-dev" },
        { "name": "APP_VERSION", "value": "v1" },
        { "name": "PORT", "value": "3000" }
      ],
      "healthCheck": {
        "command": ["CMD-SHELL", "wget -qO- http://127.0.0.1:3000/health || exit 1"],
        "interval": 30,
        "timeout": 5,
        "retries": 3,
        "startPeriod": 10
      },
      "logConfiguration": {
        "logDriver": "awslogs",
        "options": {
          "awslogs-group": "/ecs/demo-web",
          "awslogs-region": "ap-northeast-1",
          "awslogs-stream-prefix": "web",
          "mode": "non-blocking",
          "max-buffer-size": "25m"
        }
      },
      "stopTimeout": 30,
      "readonlyRootFilesystem": false,
      "linuxParameters": { "initProcessEnabled": true }
    }
  ]
}
```

| Trường | Ý nghĩa |
|---|---|
| `cpu` / `memory` | Cấp task: 0.25 vCPU / 512 MB (tổ hợp hợp lệ của Fargate) |
| `runtimePlatform` | Phải khớp kiến trúc image (`X86_64` hoặc `ARM64`) |
| `essential: true` | Container này chết → cả task dừng |
| `portMappings.containerPort` | Port app lắng nghe; ALB target group trỏ vào đây |
| `healthCheck` | Health check cấp container (khác với health check của ALB) |
| `logConfiguration` | Driver `awslogs` đẩy stdout/stderr lên CloudWatch; `non-blocking` để app không treo nếu CloudWatch chậm |
| `stopTimeout` | Thời gian chờ sau SIGTERM trước SIGKILL (tối đa 120s trên Fargate) |
| `readonlyRootFilesystem` | `true` = container không ghi được vào filesystem, an toàn hơn. Lab để `false` vì **ECS Exec không hoạt động với root filesystem read-only** (SSM agent cần ghi file). Production không cần Exec thì bật `true` |
| `initProcessEnabled` | Chạy init process nhỏ làm PID 1 để chuyển tín hiệu và dọn zombie; cần cho ECS Exec ổn định |

**Console:** ECS → **Task definitions** → **Create new task definition** → **Create new task definition with JSON** → dán JSON → **Create**.

(Hoặc dùng form: *Launch type* AWS Fargate, OS/Architecture Linux/X86_64, CPU .25 vCPU, Memory .5 GB, Task role `demo-ecs-task`, Task execution role `demo-ecs-task-execution`, Container name `web`, Image URI ECR, Container port 3000, thêm env, Health check…)

```bash
sed -i.bak "s/123456789012/$ACCOUNT_ID/g" taskdef.json
aws ecs register-task-definition --cli-input-json file://taskdef.json \
  --query 'taskDefinition.[family,revision]'
```

### Bước 8 — Tạo service

**Console:** ECS → Clusters → `demo-cluster` → tab **Services** → **Create**

1. **Compute configuration**: *Capacity provider strategy* → *Use custom* → `FARGATE`, base 0, weight 1 (hoặc *Launch type: FARGATE*). Platform version: `LATEST`
2. **Deployment configuration**:
   - Application type: **Service**
   - Task definition family: `demo-web`, Revision: mới nhất
   - Service name: `demo-web`
   - Desired tasks: `2`
   - *Deployment options*: Rolling update, Min running tasks **100%**, Max running tasks **200%**
   - *Deployment failure detection*: ✅ **Use the Amazon ECS deployment circuit breaker** + ✅ **Rollback on failures**
3. **Networking**:
   - VPC: default · Subnets: chọn các subnet ở ≥ 2 AZ
   - Security group: *Use an existing security group* → chỉ `demo-web-task-sg` (bỏ `default`)
   - **Public IP: Turned on** ⚠️ (phương án A — nếu tắt, task không pull được image)
4. **Load balancing**:
   - Load balancer type: **Application Load Balancer** → *Use an existing load balancer* → `demo-alb`
   - Container to load balance: `web 3000:3000`
   - Listener: *Use an existing listener* → `80:HTTP`
   - Target group: *Use an existing target group* → `demo-web-tg`
   - Health check grace period: `30` giây
5. → **Create**

```bash
aws ecs create-service \
  --cluster demo-cluster \
  --service-name demo-web \
  --task-definition demo-web \
  --desired-count 2 \
  --capacity-provider-strategy capacityProvider=FARGATE,weight=1 \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS_CSV],securityGroups=[$TASK_SG],assignPublicIp=ENABLED}" \
  --load-balancers "targetGroupArn=$TG_ARN,containerName=web,containerPort=3000" \
  --health-check-grace-period-seconds 30 \
  --deployment-configuration "minimumHealthyPercent=100,maximumPercent=200,deploymentCircuitBreaker={enable=true,rollback=true}" \
  --enable-execute-command \
  --propagate-tags SERVICE

aws ecs wait services-stable --cluster demo-cluster --services demo-web
```

> 💡 **Mẹo:** `--enable-execute-command` bật sẵn ECS Exec để vào shell container (cần thêm quyền cho task role — xem [chương vận hành](06-ecs-van-hanh.md)).

### Bước 9 — Kiểm tra

```bash
curl -s http://$ALB_DNS/health        # {"status":"ok"}
for i in {1..6}; do curl -s http://$ALB_DNS/ | grep -oE 'ip-[0-9-]+[^<]*|v[0-9]+' | head -2 | tr '\n' ' '; echo; done
```

Hostname đổi qua lại giữa 2 task → ALB đang cân bằng tải. Trên Console:

- ECS → `demo-cluster` → `demo-web` → tab **Tasks**: 2 task `Running`, *Health status* `Healthy`
- Tab **Deployments** / **Events**: `service demo-web has reached a steady state.`
- Tab **Logs**: dòng `{"level":"info","msg":"server started",...}`
- EC2 → Target Groups → `demo-web-tg` → **Targets**: 2 IP `healthy`

### Bước 10 — Rolling deploy phiên bản mới

Build image mới `v2` (ví dụ sửa tiêu đề trong `src/server.js`):

```bash
cd examples/app
docker buildx build --platform linux/amd64 -t $ECR_REGISTRY/demo-web:v2 --push .
```

Tạo revision mới của task definition với image `v2`:

**Console:** Task definitions → `demo-web` → chọn revision mới nhất → **Create new revision** → sửa *Image URI* thành `...demo-web:v2` và env `APP_VERSION=v2` → **Create**. Rồi Clusters → `demo-cluster` → Services → `demo-web` → **Update service** → Revision: mới nhất → **Update**.

```bash
# Lấy task def hiện tại, đổi image + APP_VERSION, bỏ các trường chỉ-đọc, đăng ký revision mới
aws ecs describe-task-definition --task-definition demo-web --query taskDefinition \
| jq --arg IMG "$ECR_REGISTRY/demo-web:v2" '
    .containerDefinitions[0].image = $IMG
  | .containerDefinitions[0].environment |= map(if .name=="APP_VERSION" then .value="v2" else . end)
  | del(.taskDefinitionArn,.revision,.status,.requiresAttributes,.compatibilities,.registeredAt,.registeredBy)' \
> taskdef-v2.json

NEW_TD=$(aws ecs register-task-definition --cli-input-json file://taskdef-v2.json \
  --query 'taskDefinition.taskDefinitionArn' --output text)
aws ecs update-service --cluster demo-cluster --service demo-web --task-definition $NEW_TD
```

Mở terminal khác theo dõi — không có lỗi, v1 và v2 xen kẽ rồi chỉ còn v2:

```bash
while true; do curl -s -o /dev/null -w "%{http_code} " http://$ALB_DNS/; \
  curl -s http://$ALB_DNS/ | grep -oE '<td>v[0-9]+</td>'; sleep 1; done
```

```mermaid
gantt
    title Rolling deploy (desired 2, min 100%, max 200%)
    dateFormat  mm:ss
    axisFormat  %M:%S
    section Task v1
    Running v1             :done, a1, 00:00, 02:00
    Draining + stop        :crit, a2, 02:00, 02:30
    section Task v2
    Provisioning + pull    :b1, 00:10, 00:50
    Health check           :b2, 00:50, 01:30
    Running v2             :active, b3, 01:30, 04:30
```

### Bước 11 — Thử circuit breaker và rollback

Deploy một revision hỏng (ví dụ image tag không tồn tại `demo-web:broken`, hoặc đổi `PORT` thành `4000` để health check fail):

```bash
aws ecs describe-task-definition --task-definition demo-web --query taskDefinition \
| jq '.containerDefinitions[0].environment |= map(if .name=="PORT" then .value="4000" else . end)
      | del(.taskDefinitionArn,.revision,.status,.requiresAttributes,.compatibilities,.registeredAt,.registeredBy)' \
> taskdef-broken.json
BROKEN_TD=$(aws ecs register-task-definition --cli-input-json file://taskdef-broken.json \
  --query 'taskDefinition.taskDefinitionArn' --output text)
aws ecs update-service --cluster demo-cluster --service demo-web --task-definition $BROKEN_TD

# Theo dõi: rolloutState IN_PROGRESS → FAILED, ECS tự quay về revision tốt
watch -n 10 "aws ecs describe-services --cluster demo-cluster --services demo-web \
  --query 'services[0].deployments[].[status,taskDefinition,rolloutState,failedTasks]' --output table"
```

Trong lúc đó, web **vẫn chạy bình thường** bằng task cũ (vì min healthy 100%). Rollback thủ công bất cứ lúc nào:

```bash
aws ecs update-service --cluster demo-cluster --service demo-web --task-definition demo-web:2
```

### Bước 12 — Scale thủ công

```bash
aws ecs update-service --cluster demo-cluster --service demo-web --desired-count 4
aws ecs update-service --cluster demo-cluster --service demo-web --desired-count 2
```

Auto scaling theo CPU / request: [chương tiếp theo](05-ecs-ec2-scaling.md).

### Phương án B: private subnet (tóm tắt)

1. Tạo VPC có 2 public + 2 private subnet ([VPC cơ bản](../03-networking/01-vpc.md)); ALB đặt ở public subnet.
2. Cho private subnet đi ra ngoài bằng **một trong hai** cách:
   - **NAT Gateway** ở public subnet + route `0.0.0.0/0 → nat-` trong route table private (đơn giản, tốn tiền theo giờ + GB).
   - **VPC endpoints**: interface `ecr.api`, `ecr.dkr`, `logs`, (`secretsmanager`, `ssm`, `ssmmessages` nếu dùng) + **gateway endpoint S3** (miễn phí). Không cần NAT nếu app không gọi Internet.
3. Service: chọn **private subnets**, **Public IP: Turned off**.

Toàn bộ phương án B bằng Terraform: [Lab ECS Fargate + ALB + RDS](../07-terraform/06-lab-ecs-full.md).

### Toàn bộ lab bằng một script CLI

Các lệnh ở bước 0–8 có thể ghép thành `deploy.sh`. Thứ tự phụ thuộc:

```mermaid
flowchart LR
    R[IAM roles] --> TD[Task definition]
    L[Log group] --> TD
    ECR[ECR image] --> TD
    SG[Security groups] --> ALB
    SG --> SVC
    TG[Target group] --> ALB[ALB + listener]
    C[Cluster] --> SVC[Service]
    TD --> SVC
    ALB --> SVC
```

## Kiểm tra kết quả

```bash
aws ecs describe-services --cluster demo-cluster --services demo-web \
  --query 'services[0].[status,desiredCount,runningCount,deployments[0].rolloutState]'
# ["ACTIVE", 2, 2, "COMPLETED"]

aws elbv2 describe-target-health --target-group-arn $TG_ARN \
  --query 'TargetHealthDescriptions[].[Target.Id,Target.AvailabilityZone,TargetHealth.State]' --output table

aws logs tail /ecs/demo-web --since 10m --follow
```

Thử "giết" một task — service tự tạo task thay thế:

```bash
TASK=$(aws ecs list-tasks --cluster demo-cluster --service-name demo-web --query 'taskArns[0]' --output text)
aws ecs stop-task --cluster demo-cluster --task $TASK --reason "chaos test"
aws ecs describe-services --cluster demo-cluster --services demo-web --query 'services[0].events[:3].message'
```

## Dọn dẹp tài nguyên

Thứ tự: service → cluster → ALB → target group → SG → task definitions → log group → roles → ECR.

```bash
aws ecs update-service --cluster demo-cluster --service demo-web --desired-count 0
aws ecs delete-service --cluster demo-cluster --service demo-web --force
aws ecs wait services-inactive --cluster demo-cluster --services demo-web
aws ecs delete-cluster --cluster demo-cluster

aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN
aws elbv2 wait load-balancers-deleted --load-balancer-arns $ALB_ARN
aws elbv2 delete-target-group --target-group-arn $TG_ARN
sleep 30
aws ec2 delete-security-group --group-id $TASK_SG
aws ec2 delete-security-group --group-id $ALB_SG

# Deregister rồi delete mọi revision task definition
for td in $(aws ecs list-task-definitions --family-prefix demo-web --query 'taskDefinitionArns[]' --output text); do
  aws ecs deregister-task-definition --task-definition $td > /dev/null
done
aws ecs delete-task-definitions --task-definitions $(aws ecs list-task-definitions --family-prefix demo-web \
  --status INACTIVE --query 'taskDefinitionArns[]' --output text) > /dev/null

aws logs delete-log-group --log-group-name /ecs/demo-web
aws iam detach-role-policy --role-name demo-ecs-task-execution \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy
aws iam delete-role --role-name demo-ecs-task-execution
aws iam delete-role --role-name demo-ecs-task
aws ecr delete-repository --repository-name demo-web --force
```

**Console:** ECS → service `demo-web` → *Delete service* (tick *Force delete*) → cluster → *Delete cluster*; EC2 → Load Balancers / Target Groups / Security Groups; CloudWatch log group; IAM roles; ECR repository.

## Ghi nhớ cho kỳ thi

- 📝 Fargate + ALB: target group **type ip**, SG của task chỉ nhận từ SG của ALB.
- 📝 Task ở public subnet phải `assignPublicIp=ENABLED`; ở private subnet cần **NAT** hoặc **VPC endpoints** (`ecr.api`, `ecr.dkr`, S3 gateway, `logs`).
- 📝 Đổi image/env = **task definition revision mới** + `update-service`. `--force-new-deployment` khởi động lại task với cùng revision (ví dụ để kéo lại tag `latest` — không nên dùng tag mutable).
- 📝 **Deployment circuit breaker** + rollback: tự quay về revision ổn định khi task mới không đạt steady state.
- 📝 `minimumHealthyPercent=100, maximumPercent=200` = deploy không giảm capacity (cần đủ capacity cho gấp đôi task).
- 📝 Health check grace period tránh việc ALB đánh dấu unhealthy khi app chưa khởi động xong.
- 📝 Log `awslogs`: execution role cần quyền ghi; log group phải tồn tại (hoặc cấp `logs:CreateLogGroup` + `awslogs-create-group=true`).

## Câu hỏi ôn tập

**1.** Service tạo task liên tục rồi task dừng với `CannotPullContainerError: ... i/o timeout`. Task đặt ở public subnet. Nguyên nhân khả dĩ nhất?

<details><summary>Đáp án</summary>

`assignPublicIp` đang **DISABLED** — task ở public subnet không có IP public thì không ra được Internet qua IGW để tới ECR. Bật public IP, hoặc chuyển sang private subnet có NAT/VPC endpoints.
</details>

**2.** Sau khi deploy revision mới, ALB trả 503 trong vài phút. Cấu hình service đang là `minimumHealthyPercent=0, maximumPercent=100`. Giải thích và sửa.

<details><summary>Đáp án</summary>

Với min 0% / max 100%, ECS **dừng hết task cũ trước** rồi mới chạy task mới → có khoảng không còn target nào → 503. Đổi thành `minimumHealthyPercent=100, maximumPercent=200` để task mới healthy rồi mới dừng task cũ.
</details>

**3.** Task chạy nhưng target trong target group luôn `unhealthy`, task bị thay liên tục. Ba thứ cần kiểm tra?

<details><summary>Đáp án</summary>

(1) Health check path/port của target group đúng (`/health`, port 3000) và app trả 200; (2) SG của task cho phép port 3000 **từ SG của ALB**; (3) health check grace period đủ cho app khởi động. Ngoài ra kiểm tra app lắng nghe `0.0.0.0` chứ không phải `127.0.0.1`.
</details>

**4.** Đội dev muốn mỗi lần deploy hỏng được tự động quay về bản cũ mà không cần CodeDeploy. Bật gì?

<details><summary>Đáp án</summary>

**ECS deployment circuit breaker** với `rollback=true` (có thể kết hợp CloudWatch alarms trong `deploymentConfiguration.alarms` để rollback khi metric xấu).
</details>
