# Auto Scaling Group + ALB

> **Mục tiêu:**
> - Dựng kiến trúc web **high availability**: ALB → Auto Scaling Group trải 2 AZ
> - Cấu hình **target tracking** theo CPU, health check kiểu **ELB**
> - Deploy phiên bản mới không downtime bằng **Instance Refresh**
> - Hiểu lifecycle hooks, warm pool, các loại scaling policy
>
> **Liên quan chứng chỉ:** SAA, SOA, DOP
> **Chi phí lab:** ALB ~0.0243 USD/giờ + LCU, 2× `t3.micro` (Free Tier chỉ đủ 750 giờ/tháng cho **tổng** các instance) — khoảng **0.05 USD/giờ**. Xoá ngay sau khi học.

## Khái niệm

**Auto Scaling Group (ASG)** giữ số lượng EC2 trong khoảng `min ≤ desired ≤ max`, tự thay instance hỏng và tự thêm/bớt instance theo tải. Kết hợp **Application Load Balancer (ALB)** để chia traffic và loại instance không khoẻ.

| Khái niệm | Ý nghĩa |
|---|---|
| **Min / Desired / Max capacity** | Desired là số đang muốn; scaling policy chỉ chỉnh desired trong khoảng [min, max] |
| **Launch Template** | Bản thiết kế instance ([chương trước](03-ami-launch-template.md)) |
| **Health check type** | `EC2` (chỉ kiểm tra status check của máy) hoặc **`ELB`** (thêm health check `/health` của target group) |
| **Health check grace period** | Thời gian chờ sau khi instance launch rồi mới bắt đầu đánh giá health (mặc định 300s) |
| **Default instance warmup** | Thời gian instance mới chưa được tính vào metric trung bình khi scale |
| **Cooldown** | Thời gian chờ sau một hoạt động scaling (dùng cho simple scaling) |
| **Termination policy** | Khi scale-in, xoá instance nào trước (mặc định: cân bằng AZ → launch template cũ nhất → gần giờ tính tiền) |

### Các loại scaling

| Loại | Cách hoạt động | Ví dụ | Khi nào dùng |
|---|---|---|---|
| **Target tracking** | Giữ một metric quanh giá trị mục tiêu (như bộ điều hoà) | CPU trung bình = 50%; `ALBRequestCountPerTarget` = 1000 | **Mặc định nên dùng** |
| **Step scaling** | Thêm/bớt theo bậc dựa vào mức vượt ngưỡng alarm | CPU 60–80% +1, >80% +3 | Cần phản ứng khác nhau theo mức độ |
| **Simple scaling** | 1 alarm → 1 hành động, rồi chờ cooldown | CPU > 70% → +1 | Legacy, ít dùng |
| **Scheduled** | Theo lịch cron | 8:00 thứ 2–6 desired=6, 20:00 desired=2 | Tải có quy luật biết trước |
| **Predictive** | ML dự đoán từ 14 ngày lịch sử, scale trước | Traffic tăng mỗi sáng | Tải lặp theo chu kỳ, boot chậm |

## Sơ đồ

```mermaid
flowchart TB
    U([Internet]) --> ALB
    subgraph VPC["VPC (default) — ap-northeast-1"]
        ALB["Application Load Balancer<br/>demo-ec2-alb<br/>SG: demo-alb-sg (80 từ 0.0.0.0/0)"]
        TG["Target Group demo-ec2-tg<br/>type: instance · HC: GET /health"]
        ALB -->|Listener :80| TG
        subgraph AZa["AZ ap-northeast-1a"]
            E1["EC2 #1<br/>SG: demo-asg-web-sg<br/>(80 chỉ từ demo-alb-sg)"]
        end
        subgraph AZc["AZ ap-northeast-1c"]
            E2["EC2 #2"]
        end
        TG --> E1
        TG --> E2
        ASG["Auto Scaling Group demo-web-asg<br/>min 2 · desired 2 · max 4<br/>Launch Template demo-web-lt"] -.quản lý.-> E1
        ASG -.quản lý.-> E2
    end
    CW["CloudWatch<br/>CPUUtilization (avg)"] -->|target tracking 50%| ASG
```

### Luồng scale-out và thay instance hỏng

```mermaid
sequenceDiagram
    participant CW as CloudWatch
    participant ASG as Auto Scaling
    participant EC2 as EC2 mới
    participant TG as Target Group
    CW->>ASG: CPU avg 75% > target 50% (alarm)
    ASG->>EC2: Launch từ Launch Template (desired 2 → 3)
    EC2->>EC2: Boot + user data
    ASG->>TG: Register target
    TG->>EC2: GET /health (healthy threshold lần liên tiếp)
    TG-->>ASG: healthy → nhận traffic
    Note over TG,ASG: Nếu /health fail và health check type = ELB
    TG-->>ASG: unhealthy
    ASG->>EC2: Terminate + launch instance thay thế
```

## Thực hành

Chuẩn bị: Launch Template `demo-web-lt` và role `demo-ec2-role` từ [chương trước](03-ami-launch-template.md).

### Bước 1 — Security Groups

| SG | Inbound | Gắn vào |
|---|---|---|
| `demo-alb-sg` | HTTP 80 từ `0.0.0.0/0` | ALB |
| `demo-asg-web-sg` | HTTP 80 **từ SG `demo-alb-sg`** (chọn source là security group, không phải CIDR) | EC2 trong ASG |

```bash
export AWS_REGION=ap-northeast-1
VPC_ID=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true --query 'Vpcs[0].VpcId' --output text)
SUBNETS=$(aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC_ID Name=default-for-az,Values=true \
  --query 'Subnets[].SubnetId' --output text | tr '\t' ',')

ALB_SG=$(aws ec2 create-security-group --group-name demo-alb-sg --description "ALB" \
  --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $ALB_SG --protocol tcp --port 80 --cidr 0.0.0.0/0

WEB_SG=$(aws ec2 create-security-group --group-name demo-asg-web-sg --description "Web in ASG" \
  --vpc-id $VPC_ID --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id $WEB_SG --protocol tcp --port 80 --source-group $ALB_SG
```

Tạo version mới của Launch Template dùng `demo-asg-web-sg`:

```bash
aws ec2 create-launch-template-version --launch-template-name demo-web-lt \
  --source-version '$Latest' --version-description "asg sg" \
  --launch-template-data "{\"SecurityGroupIds\":[\"$WEB_SG\"]}"
aws ec2 modify-launch-template --launch-template-name demo-web-lt --default-version '$Latest'
```

### Bước 2 — Target Group

**Console:** EC2 → *Load Balancing* → **Target Groups** → **Create target group**

| Trường | Giá trị |
|---|---|
| Target type | **Instances** |
| Name | `demo-ec2-tg` |
| Protocol : Port | HTTP : 80 |
| VPC | default |
| Health check path | `/health` |
| Advanced → Healthy threshold | 2 |
| Unhealthy threshold | 2 |
| Interval | 10 giây |
| Success codes | 200 |

→ Next → **không** register target nào (ASG sẽ tự đăng ký) → **Create**.

Sau khi tạo: tab *Attributes* → **Deregistration delay** đổi 300 → **30 giây** (để deploy nhanh hơn trong lab).

```bash
TG_ARN=$(aws elbv2 create-target-group --name demo-ec2-tg --protocol HTTP --port 80 \
  --vpc-id $VPC_ID --target-type instance \
  --health-check-path /health --health-check-interval-seconds 10 \
  --healthy-threshold-count 2 --unhealthy-threshold-count 2 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 modify-target-group-attributes --target-group-arn $TG_ARN \
  --attributes Key=deregistration_delay.timeout_seconds,Value=30
```

### Bước 3 — Application Load Balancer

**Console:** EC2 → **Load Balancers** → **Create load balancer** → **Application Load Balancer** → *Create*

| Trường | Giá trị |
|---|---|
| Name | `demo-ec2-alb` |
| Scheme | Internet-facing |
| IP address type | IPv4 |
| Network mapping | VPC default, tick **ít nhất 2 AZ** (1a, 1c) |
| Security groups | bỏ `default`, chọn `demo-alb-sg` |
| Listeners | HTTP:80 → Forward to `demo-ec2-tg` |

→ **Create load balancer**. Chờ *State* = `Active`, copy **DNS name** (`demo-ec2-alb-123456.ap-northeast-1.elb.amazonaws.com`).

```bash
ALB_ARN=$(aws elbv2 create-load-balancer --name demo-ec2-alb --type application \
  --scheme internet-facing --security-groups $ALB_SG \
  --subnets $(echo $SUBNETS | tr ',' ' ') \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)
aws elbv2 create-listener --load-balancer-arn $ALB_ARN --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn=$TG_ARN
ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns $ALB_ARN \
  --query 'LoadBalancers[0].DNSName' --output text)
```

### Bước 4 — Auto Scaling Group

**Console:** EC2 → *Auto Scaling* → **Auto Scaling Groups** → **Create Auto Scaling group**

1. **Name**: `demo-web-asg` · Launch template: `demo-web-lt` · Version: **Latest**
2. **Network**: VPC default, Availability Zones and subnets: chọn **2 subnet ở 2 AZ** khác nhau
3. **Load balancing**: *Attach to an existing load balancer* → *Choose from your load balancer target groups* → `demo-ec2-tg`
   - **Health checks**: ✅ *Turn on Elastic Load Balancing health checks*
   - Health check grace period: `120` giây
4. **Group size**: Desired `2`, Min `2`, Max `4`
5. **Scaling policies**: **Target tracking scaling policy**
   - Metric type: *Average CPU utilization* · Target value: `50`
   - Instance warmup: `120` giây
6. **Instance maintenance policy**: *Launch before terminating* (giữ capacity khi thay instance)
7. Tags: `Name = demo-web-asg` (tick *Tag new instances*) → **Create Auto Scaling group**

```bash
aws autoscaling create-auto-scaling-group \
  --auto-scaling-group-name demo-web-asg \
  --launch-template 'LaunchTemplateName=demo-web-lt,Version=$Latest' \
  --min-size 2 --max-size 4 --desired-capacity 2 \
  --vpc-zone-identifier "$SUBNETS" \
  --target-group-arns $TG_ARN \
  --health-check-type ELB --health-check-grace-period 120 \
  --default-instance-warmup 120 \
  --instance-maintenance-policy '{"MinHealthyPercentage":100,"MaxHealthyPercentage":200}' \
  --tags Key=Name,Value=demo-web-asg,PropagateAtLaunch=true

cat > tt-cpu.json <<'EOF'
{
  "PredefinedMetricSpecification": { "PredefinedMetricType": "ASGAverageCPUUtilization" },
  "TargetValue": 50.0
}
EOF
aws autoscaling put-scaling-policy --auto-scaling-group-name demo-web-asg \
  --policy-name cpu50 --policy-type TargetTrackingScaling \
  --target-tracking-configuration file://tt-cpu.json
```

Target tracking theo số request mỗi target (thường hợp với web hơn CPU):

```bash
TG_SUFFIX=$(echo $TG_ARN | sed 's/.*:\(targetgroup\/.*\)/\1/')
ALB_SUFFIX=$(echo $ALB_ARN | sed 's/.*:loadbalancer\/\(.*\)/\1/')
cat > tt-req.json <<EOF
{
  "PredefinedMetricSpecification": {
    "PredefinedMetricType": "ALBRequestCountPerTarget",
    "ResourceLabel": "$ALB_SUFFIX/$TG_SUFFIX"
  },
  "TargetValue": 1000.0
}
EOF
aws autoscaling put-scaling-policy --auto-scaling-group-name demo-web-asg \
  --policy-name req1000 --policy-type TargetTrackingScaling \
  --target-tracking-configuration file://tt-req.json
```

Scheduled scaling ví dụ (giờ UTC hoặc chỉ định time zone):

```bash
aws autoscaling put-scheduled-update-group-action --auto-scaling-group-name demo-web-asg \
  --scheduled-action-name business-hours --recurrence "0 8 * * 1-5" \
  --time-zone "Asia/Tokyo" --min-size 2 --desired-capacity 3
```

### Bước 5 — Thử tự phục hồi và scale

```bash
# 1. Load balancing: hostname đổi qua lại giữa 2 instance
for i in {1..6}; do curl -s http://$ALB_DNS/ | grep -o 'ip-[0-9-]*' ; done

# 2. Tự phục hồi: terminate một instance, ASG tự launch cái mới
aws autoscaling describe-auto-scaling-instances \
  --query 'AutoScalingInstances[?AutoScalingGroupName==`demo-web-asg`].[InstanceId,AvailabilityZone,HealthStatus]' --output table
aws ec2 terminate-instances --instance-ids <một-instance-id>
aws autoscaling describe-scaling-activities --auto-scaling-group-name demo-web-asg --max-items 3

# 3. Scale-out: tạo tải CPU trên instance (qua SSM Session Manager)
#    stress-ng có trong repo AL2023
sudo dnf install -y stress-ng && stress-ng --cpu 2 --timeout 600s
#    Sau 3–5 phút: desired tăng lên 3–4. Ngừng tải → ~15 phút sau scale-in về 2.
```

### Bước 6 — Deploy phiên bản mới bằng Instance Refresh

Ví dụ: đổi `APP_VERSION="v2"` trong `userdata.sh`, tạo version template mới, rồi refresh:

```bash
aws ec2 create-launch-template-version --launch-template-name demo-web-lt \
  --source-version '$Latest' --version-description "app v2" \
  --launch-template-data "{\"UserData\":\"$(base64 < userdata.sh | tr -d '\n')\"}"

aws autoscaling start-instance-refresh --auto-scaling-group-name demo-web-asg \
  --preferences '{"MinHealthyPercentage":100,"MaxHealthyPercentage":200,"InstanceWarmup":120,"SkipMatching":true,"AutoRollback":true}'

aws autoscaling describe-instance-refreshes --auto-scaling-group-name demo-web-asg \
  --query 'InstanceRefreshes[0].[Status,PercentageComplete]'
```

Trong lúc refresh, chạy vòng lặp `curl` — bạn thấy v1 và v2 xen kẽ, **không có lỗi 5xx**. `AutoRollback=true` tự quay về cấu hình cũ nếu refresh thất bại (có thể gắn CloudWatch alarm làm điều kiện rollback).

### Lifecycle hooks

Cho phép chạy việc tuỳ ý **trước khi** instance vào service hoặc **trước khi** bị terminate:

```mermaid
stateDiagram-v2
    [*] --> Pending
    Pending --> Pending_Wait: hook autoscaling:EC2_INSTANCE_LAUNCHING
    Pending_Wait --> Pending_Proceed: complete-lifecycle-action CONTINUE
    Pending_Proceed --> InService
    InService --> Terminating
    Terminating --> Terminating_Wait: hook autoscaling:EC2_INSTANCE_TERMINATING
    Terminating_Wait --> Terminating_Proceed: xong (đẩy log, drain job…)
    Terminating_Proceed --> Terminated
    Terminated --> [*]
```

```bash
aws autoscaling put-lifecycle-hook --auto-scaling-group-name demo-web-asg \
  --lifecycle-hook-name drain-logs \
  --lifecycle-transition autoscaling:EC2_INSTANCE_TERMINATING \
  --heartbeat-timeout 300 --default-result CONTINUE
# Sự kiện hook đi qua EventBridge → Lambda / SSM Automation xử lý, rồi gọi:
aws autoscaling complete-lifecycle-action --auto-scaling-group-name demo-web-asg \
  --lifecycle-hook-name drain-logs --instance-id i-xxx --lifecycle-action-result CONTINUE
```

Ví dụ dùng: đẩy log còn lại lên S3 trước khi terminate, chờ worker xử lý xong job, đăng ký vào hệ thống monitoring bên ngoài.

Các tính năng liên quan:

| Tính năng | Tác dụng |
|---|---|
| **Warm pool** | Giữ sẵn instance đã khởi tạo (stopped/hibernated) để scale-out nhanh |
| **Scale-in protection** | Đánh dấu instance không bị xoá khi scale-in (đang chạy job dài) |
| **Standby** | Tạm rút instance khỏi service để debug/patch mà ASG không thay |
| **Suspend processes** | Tạm dừng `HealthCheck`, `ReplaceUnhealthy`, `AZRebalance`… khi bảo trì |
| **Mixed instances policy** | Trộn On-Demand + Spot, nhiều instance type trong một ASG |

### Terraform: ASG + target tracking

```hcl
resource "aws_autoscaling_group" "web" {
  name                      = "demo-web-asg"
  min_size                  = 2
  max_size                  = 4
  desired_capacity          = 2
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = [aws_lb_target_group.web.arn]
  health_check_type         = "ELB"
  health_check_grace_period = 120
  default_instance_warmup   = 120

  launch_template {
    id      = aws_launch_template.web.id
    version = aws_launch_template.web.latest_version
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 100
      max_healthy_percentage = 200
      auto_rollback          = true
    }
  }

  tag {
    key                 = "Name"
    value               = "demo-web-asg"
    propagate_at_launch = true
  }
}

resource "aws_autoscaling_policy" "cpu" {
  name                   = "cpu50"
  autoscaling_group_name = aws_autoscaling_group.web.name
  policy_type            = "TargetTrackingScaling"

  target_tracking_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ASGAverageCPUUtilization"
    }
    target_value = 50
  }
}
```

Khi `launch_template.version` đổi, block `instance_refresh` khiến Terraform tự khởi động instance refresh.

## Kiểm tra kết quả

```bash
curl -s -o /dev/null -w "%{http_code}\n" http://$ALB_DNS/health    # 200
aws elbv2 describe-target-health --target-group-arn $TG_ARN \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output table
aws autoscaling describe-auto-scaling-groups --auto-scaling-group-names demo-web-asg \
  --query 'AutoScalingGroups[0].[MinSize,DesiredCapacity,MaxSize,length(Instances)]'
```

Kỳ vọng: 2 target `healthy` ở 2 AZ khác nhau; truy cập EC2 trực tiếp qua public IP cổng 80 bị chặn (chỉ ALB vào được).

## Dọn dẹp tài nguyên

Thứ tự quan trọng (ASG trước, nếu không nó sẽ launch lại instance):

```bash
aws autoscaling delete-auto-scaling-group --auto-scaling-group-name demo-web-asg --force-delete
aws elbv2 delete-load-balancer --load-balancer-arn $ALB_ARN
aws elbv2 wait load-balancers-deleted --load-balancer-arns $ALB_ARN
aws elbv2 delete-target-group --target-group-arn $TG_ARN
sleep 60   # chờ ENI của ALB và instance được giải phóng
aws ec2 delete-security-group --group-id $WEB_SG
aws ec2 delete-security-group --group-id $ALB_SG
aws ec2 delete-launch-template --launch-template-name demo-web-lt
```

**Console:** xoá theo thứ tự Auto Scaling Group → Load Balancer → Target Group → Security Groups → Launch Template.

## Ghi nhớ cho kỳ thi

- 📝 ASG mặc định chỉ dùng health check **EC2**. Muốn thay instance khi app chết (`/health` fail) → bật health check type **ELB**.
- 📝 ASG phải trải **nhiều AZ** để HA; scale-in mặc định cân bằng số instance giữa các AZ trước.
- 📝 SG của EC2 nên chỉ nhận traffic **từ SG của ALB** (security group referencing), không mở `0.0.0.0/0`.
- 📝 Scale theo request → `ALBRequestCountPerTarget`; tải theo lịch → scheduled; tải chu kỳ boot chậm → predictive + warm pool.
- 📝 Instance refresh = rolling replace theo launch template mới; có `MinHealthyPercentage`, checkpoint, auto rollback.
- 📝 Lifecycle hook: `EC2_INSTANCE_LAUNCHING` / `EC2_INSTANCE_TERMINATING`, mặc định timeout 1 giờ, kết hợp EventBridge + Lambda/SSM.
- 📝 Instance bị ASG terminate liên tục ngay sau launch → grace period quá ngắn hoặc health check path sai.

## Câu hỏi ôn tập

**1.** Ứng dụng trên một instance bị treo (process còn nhưng không trả lời HTTP), nhưng ASG không thay instance. Vì sao?

<details><summary>Đáp án</summary>

Health check type đang là **EC2** — chỉ kiểm tra status check phần cứng/OS, vốn vẫn OK. Đổi sang **ELB** để ASG dựa vào kết quả health check `/health` của target group.
</details>

**2.** Một trang thương mại điện tử biết trước traffic tăng mạnh lúc 20:00 mỗi tối thứ 6. Instance mất 5 phút để sẵn sàng. Giải pháp?

<details><summary>Đáp án</summary>

**Scheduled scaling** tăng desired trước 19:45 thứ 6 (hoặc **predictive scaling** nếu đã có lịch sử). Bổ sung golden AMI / warm pool để rút ngắn thời gian khởi động, giữ target tracking để xử lý phần phát sinh.
</details>

**3.** Trước khi instance bị scale-in, cần đẩy file log cục bộ lên S3. Dùng tính năng nào?

<details><summary>Đáp án</summary>

**Lifecycle hook** `autoscaling:EC2_INSTANCE_TERMINATING` → EventBridge → Lambda/SSM Run Command đẩy log → `complete-lifecycle-action`. (Tốt hơn nữa: dùng CloudWatch Agent đẩy log liên tục.)
</details>

**4.** Cần thay toàn bộ instance sang AMI mới mà không giảm capacity. Làm thế nào?

<details><summary>Đáp án</summary>

Tạo Launch Template version mới với AMI mới → **Instance Refresh** với `MinHealthyPercentage=100` và `MaxHealthyPercentage=200` (launch trước, terminate sau), bật auto rollback.
</details>

**5.** Target tracking CPU 50% đang có 2 instance ở 90% CPU. ASG có thể scale tới mấy instance nếu max = 4?

<details><summary>Đáp án</summary>

Ước tính tổng tải = 2 × 90% = 180% → cần 180/50 ≈ 3.6 → **4 instance** (bị chặn bởi max = 4). Target tracking tính desired tỉ lệ với độ lệch metric so với target.
</details>
