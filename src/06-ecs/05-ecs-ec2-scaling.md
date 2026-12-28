# ECS on EC2, Capacity Provider, Auto Scaling

> **Mục tiêu:**
> - Chạy ECS trên EC2: ECS-optimized AMI, container instance, ASG capacity provider với **managed scaling**
> - Dùng **Fargate Spot** để giảm chi phí an toàn
> - Cấu hình **Service Auto Scaling**: target tracking theo CPU và theo số request ALB
> - Hiểu task placement strategy/constraint (chỉ có ở EC2)
>
> **Liên quan chứng chỉ:** SAA, SOA, DOP
> **Chi phí lab:** ASG 1–2 × `t3.small` ≈ 0.03–0.06 USD/giờ + ALB (nếu dùng lại từ lab trước). Fargate Spot rẻ hơn Fargate tới ~70%.

## Khái niệm

### Khi nào chọn EC2 thay vì Fargate?

| Lý do | Giải thích |
|---|---|
| Chi phí ở quy mô lớn | Tải ổn định, nhiều task: binpack lên instance lớn + Savings Plans/Spot thường rẻ hơn Fargate |
| GPU / instance đặc thù | Fargate không có GPU, không chọn được instance family |
| Cần truy cập host | Daemon (agent bảo mật, log), kernel tuning, Docker socket |
| Task rất lớn hoặc cần ổ local nhanh | Instance store NVMe, RAM lớn |

Đánh đổi: bạn tự lo AMI, vá OS, scale số instance, bin-packing. Capacity provider + managed scaling giảm phần lớn công việc này.

> 💡 **Mẹo:** Từ cuối 2025 AWS có thêm **Amazon ECS Managed Instances** — AWS tự chọn, vá và scale EC2 cho bạn nhưng vẫn cho chọn instance type/GPU (nằm giữa Fargate và EC2 tự quản). Kiểm tra tài liệu mới nhất trước khi dùng cho production.

### Các thành phần của ECS on EC2

| Thành phần | Vai trò |
|---|---|
| **ECS-optimized AMI** | AMI có sẵn Docker/containerd + **ECS agent**. Lấy ID qua SSM parameter `/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id` |
| **Container instance** | EC2 đã đăng ký vào cluster (agent đọc `ECS_CLUSTER` trong `/etc/ecs/ecs.config`) |
| **Instance role** | `AmazonEC2ContainerServiceforEC2Role` — cho agent đăng ký, nhận lệnh |
| **ASG capacity provider** | Gắn ASG vào cluster; **managed scaling** tự tăng/giảm số instance theo nhu cầu task |
| **Managed termination protection** | Không scale-in instance đang chạy task |
| **Managed instance draining** | Khi instance sắp bị terminate, ECS dời task đi trước |

### Capacity provider & managed scaling

```mermaid
flowchart TB
    SVC["Service demo-web<br/>desired 6 task"] --> STRAT{"Capacity provider strategy"}
    STRAT -->|"base 2, weight 1"| CP1["Capacity provider: demo-ec2-cp<br/>(ASG demo-ecs-asg)<br/>managed scaling target 100%"]
    STRAT -->|"weight 2"| CP2["FARGATE_SPOT"]
    CP1 --> ASG["Auto Scaling Group<br/>ECS-optimized AMI"]
    ASG --> I1["EC2 #1<br/>task · task"]
    ASG --> I2["EC2 #2<br/>task"]
    CP2 --> F1["Fargate Spot task"]
    CP2 --> F2["Fargate Spot task"]
    CW["Metric CapacityProviderReservation<br/>= capacity cần / capacity đang có"] --> ASG
```

**Managed scaling** tính metric `CapacityProviderReservation`:

```
CapacityProviderReservation = (số instance cần để chạy mọi task, kể cả task đang chờ) / (số instance đang chạy) × 100
```

ECS tạo một target tracking policy giữ metric này bằng **target capacity** (ví dụ 100% = không dư instance nào; 80% = giữ 20% dư để task mới chạy ngay). Task không đủ chỗ sẽ ở trạng thái `PROVISIONING` chờ instance mới — thay vì fail.

### Fargate Spot

- Chạy trên capacity dư của AWS, giảm tới ~70% so với Fargate.
- Khi AWS cần thu hồi: task nhận **SIGTERM** và có **2 phút** trước khi bị dừng; sự kiện *ECS Task State Change* với `stopCode: SpotInterruption` qua EventBridge.
- Service tự khởi động task thay thế (có thể không có capacity Spot ngay).
- Không hỗ trợ Windows; ARM64 hỗ trợ ở nhiều region (kiểm tra tài liệu).
- Chiến lược an toàn: **base** trên `FARGATE` cho phần tối thiểu, phần mở rộng trên `FARGATE_SPOT`.

### Service Auto Scaling

ECS service scale số task qua **Application Auto Scaling** (khác với EC2 Auto Scaling).

| Policy | Metric | Ví dụ |
|---|---|---|
| **Target tracking** | `ECSServiceAverageCPUUtilization`, `ECSServiceAverageMemoryUtilization`, `ALBRequestCountPerTarget`, hoặc custom metric | CPU 60%; 500 request/target/phút |
| **Step scaling** | CloudWatch alarm bất kỳ | Độ dài SQS queue > 1000 → +5 task |
| **Scheduled** | Cron | 9:00 min=4, 22:00 min=1 |
| **Predictive** | Dựa vào lịch sử (hỗ trợ cho ECS từ 2024) | Traffic theo chu kỳ ngày |

```mermaid
flowchart LR
    T["Traffic tăng"] --> M["CloudWatch<br/>CPU avg / RequestCountPerTarget"]
    M -->|vượt target| AAS["Application Auto Scaling"]
    AAS -->|"desiredCount 2 → 5"| SVC["ECS Service"]
    SVC -->|Fargate| F["Thêm task ngay"]
    SVC -->|EC2| P["Task PROVISIONING"] --> CP["Capacity provider<br/>managed scaling"] --> ASG["ASG thêm EC2"] --> P2["Task RUNNING"]
```

Trên EC2 có **hai tầng scaling**: tầng task (Application Auto Scaling) và tầng instance (capacity provider managed scaling).

### Task placement (chỉ ECS on EC2)

| Loại | Giá trị | Ý nghĩa |
|---|---|---|
| Strategy `binpack` | `field: memory` hoặc `cpu` | Dồn task vào ít instance nhất → tiết kiệm |
| Strategy `spread` | `field: attribute:ecs.availability-zone` hoặc `instanceId` | Trải đều → HA |
| Strategy `random` | — | Ngẫu nhiên |
| Constraint `distinctInstance` | — | Mỗi task một instance khác nhau |
| Constraint `memberOf` | biểu thức Cluster Query Language | Ví dụ `attribute:ecs.instance-type =~ g5.*` |

Kết hợp phổ biến: spread theo AZ rồi binpack theo memory:

```json
"placementStrategy": [
  { "type": "spread",  "field": "attribute:ecs.availability-zone" },
  { "type": "binpack", "field": "memory" }
]
```

### Network mode trên EC2

- **awsvpc**: mỗi task một ENI — số ENI của instance giới hạn số task. Bật **ENI trunking** (`awsvpcTrunking`) để tăng mật độ trên instance hỗ trợ.
- **bridge** + **dynamic host port** (`hostPort: 0`): nhiều task cùng container port 3000 trên một instance, ALB target group type `instance` đăng ký `instance:port ngẫu nhiên`. SG của instance phải mở dải ephemeral 32768–65535 từ SG của ALB.

## Thực hành

### Phần 1 — Fargate Spot cho service có sẵn

Dùng service `demo-web` từ [lab trước](04-lab-ecs-fargate.md):

```bash
export AWS_REGION=ap-northeast-1
aws ecs put-cluster-capacity-providers --cluster demo-cluster \
  --capacity-providers FARGATE FARGATE_SPOT \
  --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1

aws ecs update-service --cluster demo-cluster --service demo-web \
  --capacity-provider-strategy capacityProvider=FARGATE,base=1,weight=1 capacityProvider=FARGATE_SPOT,weight=3 \
  --force-new-deployment

aws ecs describe-tasks --cluster demo-cluster \
  --tasks $(aws ecs list-tasks --cluster demo-cluster --service-name demo-web --query 'taskArns' --output text) \
  --query 'tasks[].[capacityProviderName,lastStatus]' --output table
```

**Console:** Service `demo-web` → **Update service** → *Compute configuration* → *Capacity provider strategy* → thêm `FARGATE` (base 1, weight 1) và `FARGATE_SPOT` (weight 3) → bật *Force new deployment* → Update.

Bắt sự kiện Spot interruption bằng EventBridge rule:

```json
{
  "source": ["aws.ecs"],
  "detail-type": ["ECS Task State Change"],
  "detail": {
    "clusterArn": [{ "suffix": "/demo-cluster" }],
    "stopCode": ["SpotInterruption"]
  }
}
```

### Phần 2 — Service Auto Scaling

**Console:** Service `demo-web` → **Update service** → mục **Service auto scaling** → ✅ *Use service auto scaling*
- Minimum tasks `2`, Maximum tasks `6`
- *Add scaling policy* → **Target tracking** → Policy name `cpu60` → Metric `ECSServiceAverageCPUUtilization` → Target `60` → Scale-out cooldown `60`, Scale-in cooldown `300`
- Thêm policy thứ hai `req500`: metric `ALBRequestCountPerTarget`, chọn target group `demo-web-tg`, target `500`
- → Update

**CLI:**

```bash
RESOURCE_ID=service/demo-cluster/demo-web

aws application-autoscaling register-scalable-target \
  --service-namespace ecs --resource-id $RESOURCE_ID \
  --scalable-dimension ecs:service:DesiredCount \
  --min-capacity 2 --max-capacity 6

cat > cpu60.json <<'EOF'
{
  "TargetValue": 60.0,
  "PredefinedMetricSpecification": { "PredefinedMetricType": "ECSServiceAverageCPUUtilization" },
  "ScaleOutCooldown": 60,
  "ScaleInCooldown": 300
}
EOF
aws application-autoscaling put-scaling-policy \
  --service-namespace ecs --resource-id $RESOURCE_ID \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name cpu60 --policy-type TargetTrackingScaling \
  --target-tracking-scaling-policy-configuration file://cpu60.json

# Theo request: ResourceLabel = app/<alb-name>/<alb-id>/targetgroup/<tg-name>/<tg-id>
ALB_ARN=$(aws elbv2 describe-load-balancers --names demo-alb --query 'LoadBalancers[0].LoadBalancerArn' --output text)
TG_ARN=$(aws elbv2 describe-target-groups --names demo-web-tg --query 'TargetGroups[0].TargetGroupArn' --output text)
LABEL="$(echo $ALB_ARN | cut -d/ -f2-)/$(echo $TG_ARN | cut -d: -f6)"
cat > req500.json <<EOF
{
  "TargetValue": 500.0,
  "PredefinedMetricSpecification": {
    "PredefinedMetricType": "ALBRequestCountPerTarget",
    "ResourceLabel": "$LABEL"
  }
}
EOF
aws application-autoscaling put-scaling-policy \
  --service-namespace ecs --resource-id $RESOURCE_ID \
  --scalable-dimension ecs:service:DesiredCount \
  --policy-name req500 --policy-type TargetTrackingScaling \
  --target-tracking-scaling-policy-configuration file://req500.json

# Scheduled: giờ hành chính tối thiểu 4 task
aws application-autoscaling put-scheduled-action \
  --service-namespace ecs --resource-id $RESOURCE_ID \
  --scalable-dimension ecs:service:DesiredCount \
  --scheduled-action-name business-hours \
  --schedule "cron(0 9 ? * MON-FRI *)" --timezone "Asia/Tokyo" \
  --scalable-target-action MinCapacity=4,MaxCapacity=10
```

Khi có nhiều target tracking policy, ECS **scale-out nếu bất kỳ policy nào** yêu cầu, chỉ **scale-in khi tất cả** đồng ý.

Tạo tải để thử (từ máy bạn hoặc CloudShell):

```bash
# hey: https://github.com/rakyll/hey  (brew install hey)
hey -z 5m -c 50 http://<ALB_DNS>/
aws application-autoscaling describe-scaling-activities --service-namespace ecs \
  --resource-id $RESOURCE_ID --max-items 5 --query 'ScalingActivities[].[StatusCode,Description]'
```

Terraform:

```hcl
resource "aws_appautoscaling_target" "web" {
  service_namespace  = "ecs"
  resource_id        = "service/${aws_ecs_cluster.main.name}/${aws_ecs_service.web.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = 2
  max_capacity       = 6
}

resource "aws_appautoscaling_policy" "cpu" {
  name               = "cpu60"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.web.service_namespace
  resource_id        = aws_appautoscaling_target.web.resource_id
  scalable_dimension = aws_appautoscaling_target.web.scalable_dimension

  target_tracking_scaling_policy_configuration {
    target_value       = 60
    scale_out_cooldown = 60
    scale_in_cooldown  = 300
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
  }
}

resource "aws_appautoscaling_policy" "requests" {
  name               = "req500"
  policy_type        = "TargetTrackingScaling"
  service_namespace  = aws_appautoscaling_target.web.service_namespace
  resource_id        = aws_appautoscaling_target.web.resource_id
  scalable_dimension = aws_appautoscaling_target.web.scalable_dimension

  target_tracking_scaling_policy_configuration {
    target_value = 500
    predefined_metric_specification {
      predefined_metric_type = "ALBRequestCountPerTarget"
      resource_label         = "${aws_lb.main.arn_suffix}/${aws_lb_target_group.web.arn_suffix}"
    }
  }
}
```

> ⚠️ **Cảnh báo:** Với Terraform, thêm `lifecycle { ignore_changes = [desired_count] }` vào `aws_ecs_service`, nếu không mỗi lần `apply` Terraform sẽ kéo desired count về giá trị trong code, phá kết quả auto scaling.

### Phần 3 — ECS on EC2 với ASG capacity provider

Các biến dùng trong phần này (đặt lại nếu mở terminal mới):

```bash
export AWS_REGION=ap-northeast-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_REGISTRY=$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
VPC_ID=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
SUBNETS_CSV=$(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC_ID Name=default-for-az,Values=true \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')
```

**Bước 3.1 — Instance role**

```bash
cat > trust-ec2.json <<'EOF'
{"Version":"2012-10-17","Statement":[{"Effect":"Allow","Principal":{"Service":"ec2.amazonaws.com"},"Action":"sts:AssumeRole"}]}
EOF
aws iam create-role --role-name demo-ecs-instance-role --assume-role-policy-document file://trust-ec2.json
aws iam attach-role-policy --role-name demo-ecs-instance-role \
  --policy-arn arn:aws:iam::aws:policy/service-role/AmazonEC2ContainerServiceforEC2Role
aws iam attach-role-policy --role-name demo-ecs-instance-role \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name demo-ecs-instance-role
aws iam add-role-to-instance-profile --instance-profile-name demo-ecs-instance-role --role-name demo-ecs-instance-role
```

**Bước 3.2 — Launch template với ECS-optimized AMI**

```bash
ECS_AMI=$(aws ssm get-parameter \
  --name /aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id \
  --query Parameter.Value --output text)

cat > ecs-userdata.sh <<'EOF'
#!/bin/bash
cat >> /etc/ecs/ecs.config <<CFG
ECS_CLUSTER=demo-cluster
ECS_ENABLE_CONTAINER_METADATA=true
ECS_ENABLE_SPOT_INSTANCE_DRAINING=true
ECS_CONTAINER_STOP_TIMEOUT=30s
CFG
EOF

INSTANCE_SG=$(aws ec2 create-security-group --group-name demo-ecs-instance-sg \
  --description "ECS container instances" --vpc-id $VPC_ID --query GroupId --output text)
# Instance chỉ cần outbound (bridge mode: muốn gắn ALB thì mở 32768-65535 từ SG của ALB).

aws ec2 create-launch-template --launch-template-name demo-ecs-lt --launch-template-data "{
  \"ImageId\": \"$ECS_AMI\",
  \"InstanceType\": \"t3.small\",
  \"IamInstanceProfile\": {\"Name\": \"demo-ecs-instance-role\"},
  \"SecurityGroupIds\": [\"$INSTANCE_SG\"],
  \"MetadataOptions\": {\"HttpTokens\": \"required\", \"HttpPutResponseHopLimit\": 2},
  \"UserData\": \"$(base64 < ecs-userdata.sh | tr -d '\n')\"
}"
```

**Bước 3.3 — ASG (bắt đầu từ 0 instance) và capacity provider**

```bash
aws autoscaling create-auto-scaling-group --auto-scaling-group-name demo-ecs-asg \
  --launch-template 'LaunchTemplateName=demo-ecs-lt,Version=$Latest' \
  --min-size 0 --max-size 3 --desired-capacity 0 \
  --vpc-zone-identifier "$SUBNETS_CSV" \
  --new-instances-protected-from-scale-in \
  --tags Key=AmazonECSManaged,Value=true,PropagateAtLaunch=true

ASG_ARN=$(aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names demo-ecs-asg \
  --query 'AutoScalingGroups[0].AutoScalingGroupARN' --output text)

aws ecs create-capacity-provider --name demo-ec2-cp \
  --auto-scaling-group-provider "autoScalingGroupArn=$ASG_ARN,managedScaling={status=ENABLED,targetCapacity=100,minimumScalingStepSize=1,maximumScalingStepSize=2},managedTerminationProtection=ENABLED,managedDraining=ENABLED"

aws ecs put-cluster-capacity-providers --cluster demo-cluster \
  --capacity-providers FARGATE FARGATE_SPOT demo-ec2-cp \
  --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1
```

**Console:** ECS → `demo-cluster` → tab **Infrastructure** → **Capacity providers** → *Create* → chọn ASG `demo-ecs-asg`, bật *Managed scaling* (target capacity 100%) và *Managed termination protection*.

**Bước 3.4 — Chạy service trên EC2 (bridge mode)**

Default VPC chỉ có public subnet, mà task `awsvpc` trên EC2 **không được cấp public IP** → không pull được ECR. Vì vậy lab này dùng **bridge mode** (container dùng mạng của instance, instance có public IP nên đi ra ECR được). Task definition riêng `demo-web-ec2`:

```bash
cat > taskdef-ec2.json <<EOF
{
  "family": "demo-web-ec2",
  "networkMode": "bridge",
  "requiresCompatibilities": ["EC2"],
  "executionRoleArn": "arn:aws:iam::$ACCOUNT_ID:role/demo-ecs-task-execution",
  "containerDefinitions": [{
    "name": "web",
    "image": "$ECR_REGISTRY/demo-web:v1",
    "essential": true,
    "cpu": 256,
    "memory": 256,
    "portMappings": [{ "containerPort": 3000, "hostPort": 0, "protocol": "tcp" }],
    "environment": [{ "name": "APP_ENV", "value": "ecs-ec2" }],
    "logConfiguration": {
      "logDriver": "awslogs",
      "options": {
        "awslogs-group": "/ecs/demo-web",
        "awslogs-region": "$AWS_REGION",
        "awslogs-stream-prefix": "ec2"
      }
    }
  }]
}
EOF
aws ecs register-task-definition --cli-input-json file://taskdef-ec2.json > /dev/null

aws ecs create-service --cluster demo-cluster --service-name demo-web-ec2 \
  --task-definition demo-web-ec2 --desired-count 2 \
  --capacity-provider-strategy capacityProvider=demo-ec2-cp,weight=1 \
  --placement-strategy type=spread,field=attribute:ecs.availability-zone type=binpack,field=memory
```

`hostPort: 0` = **dynamic port mapping**: mỗi container được map vào một port ngẫu nhiên (32768–65535) của instance, nhờ vậy 2 task cùng port 3000 vẫn chạy chung một instance. Nếu gắn ALB, dùng target group type **instance**, và SG instance phải mở dải port đó từ SG của ALB.

Quan sát: task ở `PROVISIONING` → metric `CapacityProviderReservation` > 100 → ASG tăng từ 0 lên 1–2 instance → task `RUNNING`.

```bash
# Xem port động đã map
aws ecs describe-tasks --cluster demo-cluster \
  --tasks $(aws ecs list-tasks --cluster demo-cluster --service-name demo-web-ec2 --query 'taskArns' --output text) \
  --query 'tasks[].[containerInstanceArn,containers[0].networkBindings[0].hostPort,lastStatus]' --output table

# Vào instance bằng Session Manager và gọi thử
aws ssm start-session --target <instance-id>
curl -s localhost:<hostPort>/health
```

Giảm service về 0 → sau ~15 phút ASG scale-in về 0 instance.

> 💡 **Mẹo:** Production trên EC2 thường dùng **awsvpc + private subnet + NAT/VPC endpoints** (mỗi task một SG, target group type ip) — dùng lại VPC trong [lab Terraform](../07-terraform/06-lab-ecs-full.md). Bật **ENI trunking** để không bị giới hạn số ENI mỗi instance.

## Kiểm tra kết quả

```bash
aws ecs describe-capacity-providers --capacity-providers demo-ec2-cp \
  --query 'capacityProviders[0].[status,autoScalingGroupProvider.managedScaling]'
aws ecs list-container-instances --cluster demo-cluster
aws application-autoscaling describe-scalable-targets --service-namespace ecs \
  --query 'ScalableTargets[].[ResourceId,MinCapacity,MaxCapacity]' --output table
```

CloudWatch → Metrics → `AWS/ECS/ManagedScaling` → `CapacityProviderReservation` để xem managed scaling hoạt động.

## Dọn dẹp tài nguyên

```bash
aws ecs update-service --cluster demo-cluster --service demo-web-ec2 --desired-count 0
aws ecs delete-service --cluster demo-cluster --service demo-web-ec2 --force
aws ecs deregister-task-definition --task-definition demo-web-ec2:1 > /dev/null
aws ecs put-cluster-capacity-providers --cluster demo-cluster \
  --capacity-providers FARGATE FARGATE_SPOT --default-capacity-provider-strategy capacityProvider=FARGATE,weight=1
aws ecs delete-capacity-provider --capacity-provider demo-ec2-cp
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name demo-ecs-asg --force-delete
aws ec2 delete-launch-template --launch-template-name demo-ecs-lt
aws application-autoscaling deregister-scalable-target --service-namespace ecs \
  --resource-id service/demo-cluster/demo-web --scalable-dimension ecs:service:DesiredCount
sleep 60 && aws ec2 delete-security-group --group-id $INSTANCE_SG
aws iam remove-role-from-instance-profile --instance-profile-name demo-ecs-instance-role --role-name demo-ecs-instance-role
aws iam delete-instance-profile --instance-profile-name demo-ecs-instance-role
for p in service-role/AmazonEC2ContainerServiceforEC2Role AmazonSSMManagedInstanceCore; do
  aws iam detach-role-policy --role-name demo-ecs-instance-role --policy-arn arn:aws:iam::aws:policy/$p
done
aws iam delete-role --role-name demo-ecs-instance-role
```

Sau đó dọn phần còn lại theo [lab Fargate](04-lab-ecs-fargate.md#dọn-dẹp-tài-nguyên).

## Ghi nhớ cho kỳ thi

- 📝 ECS on EC2: instance cần **ECS agent** (ECS-optimized AMI), `ECS_CLUSTER` trong `/etc/ecs/ecs.config`, role `AmazonEC2ContainerServiceforEC2Role`.
- 📝 Hai tầng scaling: **Service Auto Scaling** (task, qua Application Auto Scaling) và **capacity provider managed scaling** (instance, qua ASG).
- 📝 Placement strategy: `binpack` = tiết kiệm, `spread` = HA, `random`. Constraint: `distinctInstance`, `memberOf`. **Không áp dụng cho Fargate.**
- 📝 Dynamic port mapping (bridge, `hostPort: 0`) cho phép nhiều task cùng port trên một instance với ALB.
- 📝 Fargate Spot: cảnh báo **2 phút** bằng SIGTERM; dùng `base` trên FARGATE cho phần tối thiểu.
- 📝 Scale ECS theo độ dài hàng đợi SQS → step scaling hoặc target tracking với custom metric *backlog per task*.
- 📝 Terraform: `ignore_changes = [desired_count]` khi bật auto scaling.

## Câu hỏi ôn tập

**1.** Service ECS on EC2 tăng desired count nhưng task mới đứng ở `PROVISIONING` mãi. Cluster dùng ASG thường (không capacity provider). Vì sao và sửa thế nào?

<details><summary>Đáp án</summary>

Không đủ CPU/RAM/ENI trên các instance hiện có, và ASG không biết cần thêm instance vì không có tín hiệu từ ECS. Gắn ASG vào **capacity provider với managed scaling** để ECS tự tăng số instance theo nhu cầu task (hoặc tự cấu hình scaling ASG theo metric reservation).
</details>

**2.** Một service cần tiết kiệm chi phí nhưng phải luôn có ít nhất 2 task không bị gián đoạn. Cấu hình capacity provider strategy?

<details><summary>Đáp án</summary>

`FARGATE` với `base: 2, weight: 1` và `FARGATE_SPOT` với `weight: 3` (hoặc tỉ lệ khác). Hai task đầu luôn trên Fargate On-Demand, phần mở rộng chủ yếu trên Spot.
</details>

**3.** Ứng dụng web cần scale theo lưu lượng thực tế thay vì CPU (CPU thấp nhưng latency tăng khi nhiều request). Dùng metric nào?

<details><summary>Đáp án</summary>

Target tracking với **`ALBRequestCountPerTarget`** — giữ số request trên mỗi task quanh mục tiêu. Có thể thêm custom metric như `TargetResponseTime` qua step scaling.
</details>

**4.** Đội ops muốn các task trải đều các AZ nhưng tận dụng tối đa từng instance. Placement strategy nào?

<details><summary>Đáp án</summary>

`spread` theo `attribute:ecs.availability-zone` trước, sau đó `binpack` theo `memory` (hoặc `cpu`). Strategy được áp dụng theo thứ tự khai báo.
</details>
