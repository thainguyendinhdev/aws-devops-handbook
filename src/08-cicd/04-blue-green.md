# Blue/Green deployment

> **Mục tiêu:**
> - Phân biệt rolling update, blue/green, canary, linear trên ECS
> - Cấu hình **ECS built-in blue/green** (có từ 07/2025) với 2 target group + test listener + lifecycle hook
> - Hiểu cách làm cũ với **CodeDeploy** (appspec, hooks) — vẫn rất hay ra trong đề thi
> - Biết chọn chiến lược nào cho tình huống nào
>
> **Liên quan chứng chỉ:** DVA, DOP, SAP
> **Chi phí lab:** trong lúc deploy, blue và green chạy song song → **gấp đôi số task** vài phút; thêm 1 target group + listener rule (không tính phí riêng ngoài ALB)

## Khái niệm

### Bốn chiến lược

| Chiến lược | Cách làm | Rollback | Chi phí tạm thời | Rủi ro |
|---|---|---|---|---|
| **Rolling** (mặc định ECS) | Thay task cũ bằng task mới từng đợt theo `minimumHealthyPercent`/`maximumPercent` | Deploy lại revision cũ (vài phút) | Thấp | Trong lúc deploy, 2 phiên bản cùng nhận traffic |
| **Blue/Green** | Dựng đủ môi trường mới (green), test qua *test listener*, rồi chuyển **100% traffic** một lần | Chuyển listener về blue — **vài giây** | Gấp đôi trong lúc deploy | Toàn bộ user gặp bản mới cùng lúc |
| **Canary** | Chuyển một phần nhỏ (ví dụ 10%) sang green, chờ (bake), rồi chuyển phần còn lại | Chuyển về blue | Gấp đôi | Chỉ 10% user bị ảnh hưởng nếu lỗi |
| **Linear** | Chuyển đều từng bước (ví dụ 10% mỗi 3 phút) | Chuyển về blue | Gấp đôi | Lộ dần, phát hiện lỗi theo metric |

Các khái niệm đi kèm:

- **Blue** = phiên bản đang chạy production. **Green** = phiên bản mới.
- **Production listener** (ví dụ `:443`) — user thật đi vào đây.
- **Test listener** (ví dụ `:8443` hoặc rule theo header) — chỉ đội QA/test tự động đi vào, trỏ tới green trước khi chuyển traffic thật.
- **Bake time** — thời gian giữ cả blue lẫn green sau khi chuyển traffic, để rollback tức thì nếu alarm kêu.
- **Lifecycle hook** — điểm dừng để chạy Lambda kiểm tra (smoke test, so sánh metric…) trước khi đi tiếp.

### Hai cách làm blue/green trên ECS

| | **ECS built-in** (`deploymentController = ECS`, `strategy = BLUE_GREEN / CANARY / LINEAR`) | **CodeDeploy** (`deploymentController = CODE_DEPLOY`) |
|---|---|---|
| Ra mắt | Blue/green 07/2025; canary + linear 10/2025; NLB cho canary/linear 02/2026 (cập nhật: 12/2026) | Từ 2019 |
| Cấu hình | Ngay trên ECS service | Thêm CodeDeploy application + deployment group |
| Deploy bằng | `UpdateService` như rolling (GitHub Action `amazon-ecs-deploy-task-definition` dùng được bình thường) | `CreateDeployment` với `appspec.yaml` |
| Hook | Lambda hook hoặc pause hook ở các stage `PRE_SCALE_UP`, `POST_SCALE_UP`, `TEST_TRAFFIC_SHIFT`, `POST_TEST_TRAFFIC_SHIFT`, `PRODUCTION_TRAFFIC_SHIFT`, `POST_PRODUCTION_TRAFFIC_SHIFT` | Lambda hook `BeforeInstall`, `AfterInstall`, `AfterAllowTestTraffic`, `BeforeAllowTraffic`, `AfterAllowTraffic` |
| Hỗ trợ | ALB, NLB, Service Connect | ALB, NLB |
| Circuit breaker / alarm rollback | Có | Có (CloudWatch alarm trong deployment group) |
| Khuyến nghị | **Dự án mới** | Hệ thống cũ đã dùng; đề thi DVA/DOP vẫn hỏi nhiều |

## Sơ đồ

```mermaid
flowchart LR
    U[User] --> PL[ALB listener :443<br/>production]
    QA[QA / test tự động] --> TL[ALB listener rule<br/>test: header X-Env=green]
    PL -->|100% → 0%| TGB[Target group BLUE]
    PL -.0% → 100%.-> TGG[Target group GREEN]
    TL --> TGG
    TGB --> TB[Tasks revision 41]
    TGG --> TN[Tasks revision 42]
```

Các stage của ECS built-in blue/green:

```mermaid
sequenceDiagram
    participant ECS
    participant G as Green tasks (rev 42)
    participant TL as Test listener rule
    participant PL as Production listener
    participant B as Blue tasks (rev 41)

    ECS->>ECS: RECONCILE_SERVICE
    Note over ECS: 🪝 PRE_SCALE_UP
    ECS->>G: Scale up green = 100% số task
    Note over ECS: 🪝 POST_SCALE_UP
    ECS->>TL: Trỏ test traffic sang green
    Note over ECS: 🪝 TEST_TRAFFIC_SHIFT / POST_TEST_TRAFFIC_SHIFT<br/>(Lambda smoke test qua test rule)
    ECS->>PL: Chuyển production traffic sang green
    Note over ECS: 🪝 PRODUCTION_TRAFFIC_SHIFT / POST_PRODUCTION_TRAFFIC_SHIFT
    Note over ECS,B: Bake time: giữ blue để rollback tức thì
    ECS->>B: Hết bake time → scale down blue
```

## Thực hành

### A. ECS built-in blue/green bằng Terraform

Cần thêm vào hạ tầng ở [chương 7.6](../07-terraform/06-lab-ecs-full.md):

1. Target group thứ hai (`green`).
2. Listener rule cho production và test.
3. IAM role cho ECS điều khiển ALB (managed policy `AmazonECSInfrastructureRolePolicyForLoadBalancers`).
4. `deployment_configuration.strategy = "BLUE_GREEN"` và `advanced_configuration` trong block `load_balancer`.

```hcl
resource "aws_lb_target_group" "blue" {
  name        = "demo-prd-web-blue"
  port        = 3000
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = var.vpc_id
  health_check {
    path    = "/health"
    matcher = "200"
  }
}

resource "aws_lb_target_group" "green" {
  name        = "demo-prd-web-green"
  port        = 3000
  protocol    = "HTTP"
  target_type = "ip"
  vpc_id      = var.vpc_id
  health_check {
    path    = "/health"
    matcher = "200"
  }
}

# Production: mọi request
resource "aws_lb_listener_rule" "prod" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 100
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.blue.arn
  }
  condition {
    path_pattern { values = ["/*"] }
  }
  lifecycle { ignore_changes = [action] } # ECS sẽ đổi trọng số khi deploy
}

# Test: chỉ request có header X-Env: green
resource "aws_lb_listener_rule" "test" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 10
  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.blue.arn
  }
  condition {
    http_header {
      http_header_name = "X-Env"
      values           = ["green"]
    }
  }
  lifecycle { ignore_changes = [action] }
}

resource "aws_iam_role" "ecs_infra_lb" {
  name = "demo-prd-ecs-infra-lb"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ecs.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_infra_lb" {
  role       = aws_iam_role.ecs_infra_lb.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonECSInfrastructureRolePolicyForLoadBalancers"
}

resource "aws_ecs_service" "web" {
  name            = "demo-prd-web"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.web.arn
  desired_count   = 2
  launch_type     = "FARGATE"

  deployment_controller {
    type = "ECS"
  }

  deployment_configuration {
    strategy             = "BLUE_GREEN"
    bake_time_in_minutes = 10

    # Tuỳ chọn: Lambda chạy smoke test sau khi test traffic đã trỏ sang green
    lifecycle_hook {
      hook_target_arn  = aws_lambda_function.smoke_test.arn
      role_arn         = aws_iam_role.ecs_hook.arn
      lifecycle_stages = ["POST_TEST_TRAFFIC_SHIFT"]
    }
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.blue.arn
    container_name   = "web"
    container_port   = 3000

    advanced_configuration {
      alternate_target_group_arn = aws_lb_target_group.green.arn
      production_listener_rule   = aws_lb_listener_rule.prod.arn
      test_listener_rule         = aws_lb_listener_rule.test.arn
      role_arn                   = aws_iam_role.ecs_infra_lb.arn
    }
  }

  network_configuration {
    subnets         = var.private_subnet_ids
    security_groups = [aws_security_group.task.id]
  }

  lifecycle {
    ignore_changes = [task_definition, desired_count]
  }
}
```

> ⚠️ **Cảnh báo:** Tên argument (`strategy`, `bake_time_in_minutes`, `lifecycle_hook`, `advanced_configuration`, và `canary_configuration` / `linear_configuration` cho canary/linear) có trong AWS provider 6.x nhưng tính năng còn mới — kiểm tra trang `aws_ecs_service` của phiên bản provider bạn đang dùng (cập nhật: 12/2026).

**Lambda smoke test hook** (Node.js) — trả về `SUCCEEDED`, `FAILED` hoặc `IN_PROGRESS` (ECS gọi lại sau):

```javascript
// ECS truyền vào executionDetails (testTrafficWeights, productionTrafficWeights, ...)
export const handler = async (event) => {
  const url = process.env.TEST_URL; // https://www.example.com/health
  try {
    const res = await fetch(url, { headers: { "X-Env": "green" } });
    if (res.ok) return { hookStatus: "SUCCEEDED" };
    console.error("Smoke test failed", res.status);
    return { hookStatus: "FAILED" };
  } catch (e) {
    console.error(e);
    return { hookStatus: "FAILED" };
  }
};
```

Role `aws_iam_role.ecs_hook` cần trust `ecs.amazonaws.com` và quyền `lambda:InvokeFunction` cho function này.

**Deploy** — không cần sửa pipeline ở [chương 8.2](02-pipeline-ecs.md): `UpdateService` với revision mới sẽ tự chạy theo chiến lược blue/green. Theo dõi:

```bash
aws ecs list-service-deployments --cluster demo-prd-cluster --service demo-prd-web
aws ecs describe-service-deployments \
  --service-deployment-arns <arn> \
  --query 'serviceDeployments[0].{status:status,stage:lifecycleStage}'

# Rollback thủ công trong lúc bake time
aws ecs stop-service-deployment --service-deployment-arn <arn> --stop-type ROLLBACK
```

Console: **ECS → Clusters → demo-prd-cluster → Services → demo-prd-web → Deployments** hiển thị stage hiện tại và nút **Roll back**.

**Canary / Linear** — đổi `strategy`:

```hcl
  deployment_configuration {
    strategy             = "CANARY"
    bake_time_in_minutes = 10
    canary_configuration {
      canary_percent              = 10   # 10% traffic sang green
      canary_bake_time_in_minutes = 5    # giữ 5 phút rồi chuyển 90% còn lại
    }
  }
```

### B. CodeDeploy blue/green (cách truyền thống)

Các thành phần:

```mermaid
flowchart LR
    CP[CodePipeline / CLI] -->|CreateDeployment<br/>appspec.yaml| CD[CodeDeploy<br/>Deployment group]
    CD --> SVC[ECS service<br/>deploymentController = CODE_DEPLOY]
    CD --> L1[Prod listener :443]
    CD --> L2[Test listener :8443]
    CD --> TG1[TG blue]
    CD --> TG2[TG green]
    CD -.alarm.-> CW[CloudWatch alarm<br/>5xx tăng → rollback]
```

ECS service:

```hcl
resource "aws_ecs_service" "web" {
  # ...
  deployment_controller {
    type = "CODE_DEPLOY"
  }
  load_balancer {
    target_group_arn = aws_lb_target_group.blue.arn
    container_name   = "web"
    container_port   = 3000
  }
  lifecycle {
    ignore_changes = [task_definition, load_balancer, desired_count]
  }
}
```

CodeDeploy:

```hcl
resource "aws_codedeploy_app" "web" {
  name             = "demo-prd-web"
  compute_platform = "ECS"
}

resource "aws_codedeploy_deployment_group" "web" {
  app_name               = aws_codedeploy_app.web.name
  deployment_group_name  = "demo-prd-web"
  service_role_arn       = aws_iam_role.codedeploy.arn # policy AWSCodeDeployRoleForECS
  deployment_config_name = "CodeDeployDefault.ECSCanary10Percent5Minutes"

  deployment_style {
    deployment_type   = "BLUE_GREEN"
    deployment_option = "WITH_TRAFFIC_CONTROL"
  }

  blue_green_deployment_config {
    deployment_ready_option {
      action_on_timeout = "CONTINUE_DEPLOYMENT"
    }
    terminate_blue_instances_on_deployment_success {
      action                           = "TERMINATE"
      termination_wait_time_in_minutes = 10
    }
  }

  auto_rollback_configuration {
    enabled = true
    events  = ["DEPLOYMENT_FAILURE", "DEPLOYMENT_STOP_ON_ALARM"]
  }

  alarm_configuration {
    enabled = true
    alarms  = [aws_cloudwatch_metric_alarm.alb_5xx.alarm_name]
  }

  ecs_service {
    cluster_name = aws_ecs_cluster.this.name
    service_name = aws_ecs_service.web.name
  }

  load_balancer_info {
    target_group_pair_info {
      prod_traffic_route { listener_arns = [aws_lb_listener.https.arn] }
      test_traffic_route { listener_arns = [aws_lb_listener.test.arn] }
      target_group { name = aws_lb_target_group.blue.name }
      target_group { name = aws_lb_target_group.green.name }
    }
  }
}
```

`appspec.yaml`:

```yaml
version: 0.0
Resources:
  - TargetService:
      Type: AWS::ECS::Service
      Properties:
        TaskDefinition: <TASK_DEFINITION>   # được thay bằng ARN revision mới
        LoadBalancerInfo:
          ContainerName: web
          ContainerPort: 3000
Hooks:
  - BeforeInstall: demo-hook-before-install
  - AfterInstall: demo-hook-after-install
  - AfterAllowTestTraffic: demo-hook-smoke-test     # test qua listener :8443
  - BeforeAllowTraffic: demo-hook-before-traffic
  - AfterAllowTraffic: demo-hook-after-traffic
```

Lambda hook phải tự báo kết quả về CodeDeploy:

```javascript
import { CodeDeployClient, PutLifecycleEventHookExecutionStatusCommand } from "@aws-sdk/client-codedeploy";
const cd = new CodeDeployClient({});

export const handler = async (event) => {
  let status = "Succeeded";
  try {
    const res = await fetch(process.env.TEST_LISTENER_URL + "/health");
    if (!res.ok) status = "Failed";
  } catch {
    status = "Failed";
  }
  await cd.send(new PutLifecycleEventHookExecutionStatusCommand({
    deploymentId: event.DeploymentId,
    lifecycleEventHookExecutionId: event.LifecycleEventHookExecutionId,
    status,
  }));
};
```

Deploy từ GitHub Actions: action `amazon-ecs-deploy-task-definition@v2` hỗ trợ CodeDeploy qua các input `codedeploy-appspec`, `codedeploy-application`, `codedeploy-deployment-group`.

Các deployment config có sẵn cho ECS:

| Tên | Hành vi |
|---|---|
| `CodeDeployDefault.ECSAllAtOnce` | Chuyển 100% ngay (blue/green thuần) |
| `CodeDeployDefault.ECSCanary10Percent5Minutes` | 10% → chờ 5 phút → 90% |
| `CodeDeployDefault.ECSCanary10Percent15Minutes` | 10% → chờ 15 phút → 90% |
| `CodeDeployDefault.ECSLinear10PercentEvery1Minutes` | +10% mỗi phút |
| `CodeDeployDefault.ECSLinear10PercentEvery3Minutes` | +10% mỗi 3 phút |

### C. Chọn chiến lược nào?

```mermaid
flowchart TD
    Q1{Cần rollback<br/>trong vài giây?} -->|Không| R[Rolling + circuit breaker<br/>đơn giản, rẻ]
    Q1 -->|Có| Q2{Muốn thử trên<br/>một phần nhỏ user?}
    Q2 -->|Không| BG[Blue/Green<br/>test qua test listener rồi cắt 100%]
    Q2 -->|Có| Q3{Có metric/alarm<br/>tốt để quyết định?}
    Q3 -->|Có, muốn nhanh| CA[Canary 10% → 100%]
    Q3 -->|Có, muốn từ từ| LI[Linear 10%/bước]
    Q3 -->|Chưa| BG
```

## Kiểm tra kết quả

1. Deploy revision mới; trong Console thấy deployment đi qua các stage.
2. Trong lúc ở stage test: `curl -H "X-Env: green" https://<domain>/` trả về phiên bản mới, `curl https://<domain>/` vẫn là bản cũ.
3. Sau khi chuyển production traffic, trong bake time: bấm **Roll back** → traffic về blue gần như tức thì.
4. Cố tình làm Lambda hook trả `FAILED` → deployment rollback, blue không bị ảnh hưởng.

## Dọn dẹp tài nguyên

- Quay về rolling nếu không cần: `strategy = "ROLLING"` (built-in). Với CodeDeploy: đổi controller về `ECS` khi không có deployment đang chạy (xem tài liệu *Migrate CodeDeploy blue/green to Amazon ECS*), rồi xoá CodeDeploy app.
- `terraform destroy` toàn bộ stack khi học xong; xoá Lambda hook, CodeDeploy app, target group green.

## Ghi nhớ cho kỳ thi

- CodeDeploy cho **ECS** và **Lambda** chỉ hỗ trợ blue/green (traffic shifting); cho **EC2/on-premise** có **in-place** và **blue/green**.
- Thứ tự hook ECS trong appspec: `BeforeInstall → AfterInstall → AfterAllowTestTraffic → BeforeAllowTraffic → AfterAllowTraffic`.
- Lambda deployment dùng **alias** + trọng số version (`LambdaCanary10Percent5Minutes`, `LambdaLinear10PercentEvery1Minute`…).
- Rollback tự động: bật `auto_rollback_configuration` + gắn **CloudWatch alarm** (5xx, latency).
- Blue/green ở mức DNS: **Route 53 weighted routing** (chậm hơn vì TTL/caching) — đề SAP hay so sánh với chuyển ở ALB.
- API Gateway có **canary release** trên stage; CloudFront có **continuous deployment** (staging distribution).
- Elastic Beanstalk: *All at once, Rolling, Rolling with additional batch, Immutable, Traffic splitting*, và blue/green bằng **swap environment URL**.

## Câu hỏi ôn tập

**1.** Ứng dụng ECS cần chuyển 10% traffic sang phiên bản mới trong 15 phút, tự rollback nếu tỷ lệ lỗi tăng. Cấu hình nào?

<details><summary>Đáp án</summary>

Canary: ECS built-in `strategy = CANARY` (10%, bake 15 phút) kèm circuit breaker/alarm; hoặc CodeDeploy deployment config `ECSCanary10Percent15Minutes` + CloudWatch alarm trên 5xx + `auto_rollback` khi `DEPLOYMENT_STOP_ON_ALARM`.
</details>

**2.** Đội QA muốn chạy test tự động trên phiên bản mới **trước** khi user thật thấy nó, mà không cần môi trường riêng. Dùng gì?

<details><summary>Đáp án</summary>

Blue/green với **test listener** (hoặc test listener rule) trỏ vào green; chạy test trong hook `AfterAllowTestTraffic` (CodeDeploy) hoặc `POST_TEST_TRAFFIC_SHIFT` (ECS built-in). Hook fail → không chuyển production traffic.
</details>

**3.** Vì sao blue/green qua ALB rollback nhanh hơn blue/green qua Route 53?

<details><summary>Đáp án</summary>

ALB đổi listener/trọng số target group có hiệu lực gần như tức thì. Route 53 phụ thuộc TTL và cache DNS ở client/resolver — một số client vẫn trỏ tới môi trường cũ/mới trong nhiều phút.
</details>

**4.** Một ECS service đang dùng CodeDeploy blue/green. Team muốn bỏ CodeDeploy nhưng vẫn giữ blue/green. Làm gì?

<details><summary>Đáp án</summary>

Chuyển deployment controller của service về `ECS` bằng `UpdateService --deployment-controller type=ECS` (khi không có deployment đang chạy và chỉ còn một task set), rồi đặt `deploymentConfiguration.strategy = BLUE_GREEN` (hoặc `CANARY`/`LINEAR`) kèm `advanced_configuration` cho load balancer. Trước 2025, deployment controller chỉ chọn được lúc tạo service; hiện AWS đã cho đổi trên service có sẵn theo một số quy tắc chuyển đổi (cập nhật: 12/2026).
</details>
