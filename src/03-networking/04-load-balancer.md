# Load Balancer (ALB / NLB / GWLB)

> **Mục tiêu:**
> - Chọn đúng loại Elastic Load Balancing cho từng bài toán
> - Hiểu listener, rule, target group, health check
> - Tạo ALB có path/host-based routing, redirect HTTP→HTTPS
> - Biết sticky session, cross-zone, connection draining (deregistration delay)
>
> **Liên quan chứng chỉ:** SAA (nặng), SOA, DVA, DOP, ANS
> **Chi phí lab:** ALB ~0.0243 USD/giờ + LCU ~0.008 USD/LCU-giờ + 2 public IPv4 (cập nhật: 12/2026) → ~0.035 USD/giờ, xoá sau lab

## Khái niệm

### So sánh các loại load balancer

| | **ALB** (Application) | **NLB** (Network) | **GWLB** (Gateway) | CLB (Classic) |
|---|---|---|---|---|
| Tầng OSI | 7 (HTTP/HTTPS, gRPC, WebSocket) | 4 (TCP, UDP, TLS) | 3 (IP, GENEVE 6081) | 4/7 (cũ) |
| Routing | Path, host, header, query string, method, source IP | Port | Mọi gói tin → appliance | Cơ bản |
| IP tĩnh | Không (dùng DNS) | **Có** — 1 IP tĩnh/EIP mỗi AZ | — | Không |
| Hiệu năng | Cao | Rất cao, hàng triệu req/s, độ trễ cực thấp | — | — |
| Target | Instance, IP, **Lambda**, (ALB không) | Instance, IP, **ALB** | Instance, IP (appliance) | Instance |
| Security Group | Có | Có (từ 2023, tuỳ chọn) | Không | Có |
| TLS termination | Có (ACM, SNI nhiều cert) | Có (TLS listener) hoặc pass-through | — | Có |
| Xác thực người dùng | **Có** (Cognito, OIDC) | Không | — | Không |
| Dùng khi | Web, API, microservice, ECS | Game, IoT, TCP/UDP, cần IP tĩnh/whitelist, PrivateLink | Firewall/IDS bên thứ ba (Palo Alto, Fortinet) | **Không dùng cho hệ thống mới** |

> 📝 **Thi:** "Cần IP tĩnh để khách hàng whitelist" → **NLB** (hoặc Global Accelerator trước ALB). "Routing theo URL path" → **ALB**. "Chèn appliance bảo mật bên thứ ba vào luồng mạng" → **GWLB**. "Expose service qua PrivateLink" → **NLB** (giờ ALB cũng làm target của NLB được).

### Thành phần

```mermaid
flowchart LR
    C((Client)) --> L1[Listener HTTPS :443<br/>cert ACM]
    C --> L0[Listener HTTP :80]
    L0 -->|redirect 301| L1
    L1 --> R1{Rules theo priority}
    R1 -->|host = api.example.com| TG1[Target group api<br/>port 3000, /health]
    R1 -->|path = /static/*| TG2[Target group static]
    R1 -->|default| TG3[Target group web]
    TG1 --> T1[ECS task 10.0.10.21]
    TG1 --> T2[ECS task 10.0.11.33]
    TG3 --> E1[EC2 i-aaa]
    TG3 --> E2[EC2 i-bbb]
```

| Thành phần | Mô tả |
|---|---|
| **Listener** | Protocol + port ALB lắng nghe. Có *default action* |
| **Rule** | Điều kiện (host, path, header, method, query, source IP) → action (forward, redirect, fixed-response, authenticate). Priority 1–50000, số nhỏ xét trước |
| **Target group** | Nhóm đích + protocol/port + health check. Target type: `instance`, `ip` (bắt buộc cho **Fargate** `awsvpc`), `lambda`, `alb` |
| **Health check** | Path, interval (mặc định 30s), timeout, healthy/unhealthy threshold, mã thành công (`200-399`) |

### Tính năng quan trọng

| Tính năng | Ý nghĩa | Mặc định |
|---|---|---|
| **Cross-zone load balancing** | Chia đều cho **mọi target** ở mọi AZ, thay vì chia đều theo AZ | ALB: **bật** (miễn phí). NLB/GWLB: **tắt** (bật thì tính phí data cross-AZ) |
| **Deregistration delay** (connection draining) | Thời gian chờ request đang chạy hoàn tất trước khi gỡ target | 300 giây — nên giảm còn 30–60s cho deploy nhanh |
| **Sticky sessions** | Gắn client với 1 target bằng cookie (`AWSALB` do ALB tạo hoặc cookie của app) | Tắt |
| **Slow start** | Tăng dần traffic cho target mới | Tắt |
| **Algorithm** | `round_robin`, `least_outstanding_requests`, `weighted_random` (+ Automatic Target Weights) | round_robin |
| **Weighted target groups** | Một rule forward tới nhiều TG theo trọng số → blue/green, canary | — |
| **Access logs** | Ghi mọi request vào S3 | Tắt |
| **X-Forwarded-For** | Header chứa IP thật của client (vì app thấy IP của ALB) | Có |

> 💡 **Mẹo:** Ứng dụng sau ALB phải đọc IP client từ header `X-Forwarded-For`, scheme từ `X-Forwarded-Proto` (để biết request gốc là HTTPS). Express: `app.set('trust proxy', true)`; Laravel: cấu hình `TrustProxies`.

## Thực hành

Yêu cầu: VPC từ [chương VPC](01-vpc.md), SG `demo-alb-sg`/`demo-app-sg` từ [chương SG](02-security-group-nacl.md), 2 EC2 chạy app port 3000 ([Lab EC2](../04-ec2/02-lab-deploy-web-ec2.md)).

### Console

1. **EC2 → Target Groups → Create target group**:
   - Target type **Instances**; Name `demo-web-tg`; Protocol **HTTP**, Port **3000**; VPC `demo-vpc`.
   - Health check path `/health`; *Advanced*: Healthy threshold 2, Interval 15s.
   - Next → chọn 2 instance → **Include as pending below** → Create.
2. **EC2 → Load Balancers → Create load balancer → Application Load Balancer**:
   - Name `demo-alb`; Scheme **Internet-facing**; IP type IPv4.
   - Network mapping: VPC `demo-vpc`, tick 2 AZ, chọn **2 public subnet**.
   - Security groups: bỏ `default`, chọn `demo-alb-sg`.
   - Listener HTTP:80 → Forward to `demo-web-tg` → **Create load balancer**.
3. Chờ trạng thái **Active** (~2–3 phút) → copy **DNS name** → mở trình duyệt.

### CLI

```bash
VPC_ID=vpc-xxxx; PUB1=subnet-aaaa; PUB2=subnet-bbbb; ALB_SG=sg-xxxx

TG_ARN=$(aws elbv2 create-target-group --name demo-web-tg \
  --protocol HTTP --port 3000 --vpc-id "$VPC_ID" --target-type instance \
  --health-check-path /health --health-check-interval-seconds 15 \
  --healthy-threshold-count 2 --unhealthy-threshold-count 3 \
  --query 'TargetGroups[0].TargetGroupArn' --output text)

aws elbv2 modify-target-group-attributes --target-group-arn "$TG_ARN" \
  --attributes Key=deregistration_delay.timeout_seconds,Value=30

aws elbv2 register-targets --target-group-arn "$TG_ARN" \
  --targets Id=i-0aaaaaaaaaaaaaaaa Id=i-0bbbbbbbbbbbbbbbb

ALB_ARN=$(aws elbv2 create-load-balancer --name demo-alb --type application \
  --scheme internet-facing --subnets "$PUB1" "$PUB2" --security-groups "$ALB_SG" \
  --query 'LoadBalancers[0].LoadBalancerArn' --output text)

aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" \
  --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn="$TG_ARN"

aws elbv2 wait load-balancer-available --load-balancer-arns "$ALB_ARN"
aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" --query 'LoadBalancers[0].DNSName' --output text
```

### HTTPS + redirect HTTP → HTTPS

Cần certificate ACM ở **cùng region với ALB** (xem [chương CloudFront & ACM](05-cloudfront-acm.md)).

```bash
CERT_ARN=arn:aws:acm:ap-northeast-1:123456789012:certificate/xxxx

HTTPS_LISTENER=$(aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" \
  --protocol HTTPS --port 443 --certificates CertificateArn="$CERT_ARN" \
  --ssl-policy ELBSecurityPolicy-TLS13-1-2-2021-06 \
  --default-actions Type=forward,TargetGroupArn="$TG_ARN" \
  --query 'Listeners[0].ListenerArn' --output text)

HTTP_LISTENER=$(aws elbv2 describe-listeners --load-balancer-arn "$ALB_ARN" \
  --query 'Listeners[?Port==`80`].ListenerArn' --output text)

aws elbv2 modify-listener --listener-arn "$HTTP_LISTENER" \
  --default-actions '[{"Type":"redirect","RedirectConfig":{"Protocol":"HTTPS","Port":"443","StatusCode":"HTTP_301"}}]'
```

### Path-based và host-based routing

```bash
# /api/* → target group api (priority 10)
aws elbv2 create-rule --listener-arn "$HTTPS_LISTENER" --priority 10 \
  --conditions Field=path-pattern,Values='/api/*' \
  --actions Type=forward,TargetGroupArn="$API_TG_ARN"

# admin.example.com → target group admin (priority 20)
aws elbv2 create-rule --listener-arn "$HTTPS_LISTENER" --priority 20 \
  --conditions Field=host-header,Values=admin.example.com \
  --actions Type=forward,TargetGroupArn="$ADMIN_TG_ARN"

# Trang bảo trì trả thẳng từ ALB (priority 1, bật khi cần)
aws elbv2 create-rule --listener-arn "$HTTPS_LISTENER" --priority 1 \
  --conditions Field=path-pattern,Values='/*' \
  --actions '[{"Type":"fixed-response","FixedResponseConfig":{"StatusCode":"503","ContentType":"text/html","MessageBody":"<h1>Đang bảo trì</h1>"}}]'
```

### Terraform

```hcl
resource "aws_lb" "web" {
  name               = "demo-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.alb.id]
  subnets            = module.vpc.public_subnets

  drop_invalid_header_fields = true
}

resource "aws_lb_target_group" "web" {
  name                 = "demo-web-tg"
  port                 = 3000
  protocol             = "HTTP"
  target_type          = "ip"            # "ip" cho ECS Fargate, "instance" cho EC2
  vpc_id               = module.vpc.vpc_id
  deregistration_delay = 30

  health_check {
    path                = "/health"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.web.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"
    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.web.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate_validation.app.certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.web.arn
  }
}

resource "aws_lb_listener_rule" "api" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 10

  condition {
    path_pattern {
      values = ["/api/*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}
```

### Sticky session và access log

```bash
aws elbv2 modify-target-group-attributes --target-group-arn "$TG_ARN" --attributes \
  Key=stickiness.enabled,Value=true \
  Key=stickiness.type,Value=lb_cookie \
  Key=stickiness.lb_cookie.duration_seconds,Value=3600
```

> ⚠️ Sticky session làm tải không đều và mất session khi target chết. Tốt hơn: lưu session ở **ElastiCache/DynamoDB** để app stateless.

Access log vào S3 (bucket policy phải cho phép ELB ghi — xem [tài liệu](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/enable-access-logging.html)):

```bash
aws elbv2 modify-load-balancer-attributes --load-balancer-arn "$ALB_ARN" --attributes \
  Key=access_logs.s3.enabled,Value=true Key=access_logs.s3.bucket,Value=demo-alb-logs-123456789012
```

### NLB nhanh (TCP, IP tĩnh)

```bash
EIP1=$(aws ec2 allocate-address --query AllocationId --output text)
EIP2=$(aws ec2 allocate-address --query AllocationId --output text)
aws elbv2 create-load-balancer --name demo-nlb --type network --scheme internet-facing \
  --subnet-mappings SubnetId=$PUB1,AllocationId=$EIP1 SubnetId=$PUB2,AllocationId=$EIP2
```

## Kiểm tra kết quả

```bash
aws elbv2 describe-target-health --target-group-arn "$TG_ARN" \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State,TargetHealth.Reason]' --output table

ALB_DNS=$(aws elbv2 describe-load-balancers --names demo-alb --query 'LoadBalancers[0].DNSName' --output text)
for i in $(seq 1 6); do curl -s "http://$ALB_DNS/" | grep -o 'ip-[0-9-]*' ; done   # thấy luân phiên 2 hostname
```

Lỗi hay gặp:

| Triệu chứng | Nguyên nhân thường gặp |
|---|---|
| Target `unhealthy` – *Health checks failed* | SG app không cho phép từ SG ALB; app không listen `0.0.0.0`; path `/health` trả 404/302 |
| `unhealthy` – *Request timed out* | Sai port; NACL; app khởi động chậm (tăng health check grace period ở ASG/ECS) |
| **502 Bad Gateway** | Target đóng kết nối, app crash, keep-alive timeout của app < idle timeout ALB (60s) |
| **503 Service Unavailable** | Target group **không có target healthy** nào |
| **504 Gateway Timeout** | App xử lý lâu hơn idle timeout (mặc định 60s) |
| 460 | Client đóng kết nối trước khi ALB trả lời |

> 💡 **Mẹo Node.js:** đặt `server.keepAliveTimeout = 65000` (lớn hơn idle timeout 60s của ALB) để tránh 502 lẻ tẻ.

## Dọn dẹp tài nguyên

```bash
aws elbv2 delete-load-balancer --load-balancer-arn "$ALB_ARN"
aws elbv2 wait load-balancers-deleted --load-balancer-arns "$ALB_ARN"
aws elbv2 delete-target-group --target-group-arn "$TG_ARN"
# Nếu đã tạo NLB với EIP: xoá NLB rồi release-address hai EIP
```

## Ghi nhớ cho kỳ thi

- ALB = L7 (path/host/header routing, Lambda target, auth OIDC/Cognito, WAF). NLB = L4 (IP tĩnh, cực nhanh, UDP, PrivateLink). GWLB = appliance.
- **ECS Fargate** dùng target type **`ip`**.
- 503 = không có target healthy; 504 = timeout; 502 = target trả lỗi/đóng kết nối.
- Health check của **ASG** nên dùng **ELB health check** (không chỉ EC2 status) để thay instance mà app chết.
- **SNI**: một listener HTTPS gắn nhiều certificate cho nhiều domain.
- WAF gắn được vào **ALB** (và CloudFront, API Gateway, AppSync, Cognito, App Runner, Verified Access) — **không** gắn vào NLB.
- Chỉ cho CloudFront truy cập ALB: SG của ALB dùng **prefix list CloudFront** + custom header bí mật kiểm tra bằng listener rule (hoặc **CloudFront VPC origin** với ALB internal).

## Câu hỏi ôn tập

**1.** Một ALB phục vụ `/api/*` cho service A và `/images/*` cho service B. Cấu hình thế nào?

<details><summary>Đáp án</summary>

Hai target group, hai **listener rule** với điều kiện **path-pattern** forward tới từng target group.
</details>

**2.** Khách hàng doanh nghiệp yêu cầu whitelist IP cố định của dịch vụ. Load balancer nào?

<details><summary>Đáp án</summary>

**NLB** gắn Elastic IP mỗi AZ (hoặc Global Accelerator với 2 anycast IP tĩnh phía trước ALB nếu cần tính năng L7).
</details>

**3.** Người dùng báo lỗi 503 từ ALB sau khi deploy. Kiểm tra gì?

<details><summary>Đáp án</summary>

Target group **không có target healthy**: xem `describe-target-health`, kiểm tra health check path, SG, app có khởi động được không.
</details>

**4.** Khi scale-in, request đang xử lý bị cắt ngang. Thiết lập nào giúp?

<details><summary>Đáp án</summary>

**Deregistration delay** (connection draining) đủ lớn để request hoàn tất; kết hợp lifecycle hook của ASG nếu cần.
</details>
