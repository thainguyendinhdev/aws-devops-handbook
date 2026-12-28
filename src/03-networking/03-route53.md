# Route 53 & DNS

> **Mục tiêu:**
> - Hiểu DNS, hosted zone, các loại record và **Alias record**
> - Mua domain hoặc trỏ domain mua ở nơi khác về Route 53
> - Biết các routing policy, health check và failover
>
> **Liên quan chứng chỉ:** SAA (nặng), SOA, ANS
> **Chi phí lab:** Hosted zone **0.50 USD/tháng** (xoá trong 12 giờ đầu thì không tính); domain `.com` ~15 USD/năm; query 0.40 USD/triệu (Alias tới tài nguyên AWS miễn phí) (cập nhật: 12/2026)

## Khái niệm

### DNS hoạt động thế nào

```mermaid
sequenceDiagram
    participant B as Trình duyệt
    participant R as Recursive resolver<br/>(ISP / 8.8.8.8)
    participant Root as Root server (.)
    participant TLD as TLD server (.com)
    participant NS as Route 53<br/>authoritative NS
    B->>R: app.example.com?
    R->>Root: app.example.com?
    Root-->>R: hỏi NS của .com
    R->>TLD: app.example.com?
    TLD-->>R: NS = ns-123.awsdns-45.com ...
    R->>NS: app.example.com?
    NS-->>R: A 203.0.113.10 (TTL 300)
    R-->>B: 203.0.113.10 (cache theo TTL)
```

### Thành phần Route 53

| Thành phần | Ý nghĩa |
|---|---|
| **Domain registration** | Route 53 là một registrar: mua/gia hạn domain |
| **Public hosted zone** | Tập record cho một domain, trả lời truy vấn từ Internet. Có 4 name server (NS) `awsdns` |
| **Private hosted zone** | Record chỉ phân giải bên trong VPC được gắn (ví dụ `db.internal.demo`) |
| **Record** | Name + Type + Value + TTL |
| **Health check** | Kiểm tra endpoint HTTP/HTTPS/TCP từ nhiều nơi trên thế giới, hoặc theo CloudWatch alarm |
| **Route 53 Resolver** | DNS trong VPC (địa chỉ `.2`), Resolver endpoint inbound/outbound cho hybrid DNS với on-prem, DNS Firewall |

### Loại record

| Type | Dùng để | Ví dụ |
|---|---|---|
| `A` | Tên → IPv4 | `app.example.com → 203.0.113.10` |
| `AAAA` | Tên → IPv6 | |
| `CNAME` | Tên → tên khác. **Không** dùng được ở zone apex (`example.com`) | `www.example.com → example.com` |
| **Alias** (A/AAAA) | Mở rộng của Route 53: trỏ tới tài nguyên AWS (ALB, NLB, CloudFront, S3 website, API Gateway, VPC endpoint, record khác cùng zone). **Dùng được ở apex**, query miễn phí, tự cập nhật IP | `example.com → dualstack.demo-alb-123.ap-northeast-1.elb.amazonaws.com` |
| `MX` | Mail server | `10 inbound-smtp.ap-northeast-1.amazonaws.com` |
| `TXT` | Xác minh domain, SPF, DKIM | `"v=spf1 include:amazonses.com ~all"` |
| `NS` | Name server của zone/subdomain | |
| `SOA` | Thông tin zone (tự tạo) | |
| `CAA` | CA nào được phép cấp cert | `0 issue "amazon.com"` |
| `SRV`, `PTR`, `HTTPS`, `SVCB` | Ít gặp hơn | |

> 📝 **Thi:** Trỏ **domain gốc** (`example.com`) tới ALB/CloudFront → dùng **Alias record**, không dùng CNAME. Alias **không có TTL tuỳ chỉnh** (dùng TTL của đích) và **không trỏ được** tới tên DNS của EC2.

### Routing policy

| Policy | Hành vi | Ví dụ dùng |
|---|---|---|
| **Simple** | Một record, có thể nhiều giá trị (client chọn ngẫu nhiên), không health check | Website đơn giản |
| **Weighted** | Chia traffic theo trọng số | Canary 90/10, A/B testing |
| **Latency-based** | Trả về region có độ trễ thấp nhất với người dùng | App multi-region |
| **Failover** | Primary/secondary dựa trên health check | DR active-passive |
| **Geolocation** | Theo vị trí người dùng (châu lục/quốc gia/bang); nên có record *Default* | Nội dung theo quốc gia, bản quyền |
| **Geoproximity** | Theo khoảng cách địa lý, có **bias** để mở rộng/thu hẹp vùng | Dồn traffic sang region mới |
| **IP-based** | Theo dải CIDR của người dùng (CIDR collection) | Định tuyến theo ISP |
| **Multivalue answer** | Trả tối đa 8 record **khoẻ** ngẫu nhiên | "Load balancing" phía client đơn giản có health check |

## Sơ đồ

Failover active-passive giữa Tokyo và trang bảo trì:

```mermaid
flowchart TB
    U((Người dùng)) --> R53{Route 53<br/>app.example.com<br/>Failover policy}
    HC[Health check<br/>HTTPS /health] -. kiểm tra .-> P
    R53 -->|PRIMARY<br/>khi healthy| P[ALB Tokyo<br/>ap-northeast-1]
    R53 -->|SECONDARY<br/>khi primary unhealthy| S[ALB Osaka ap-northeast-3<br/>hoặc trang bảo trì S3 + CloudFront]
```

## Thực hành

### Bước 1 — Có một domain

**Cách A: mua ở Route 53**

1. Console → **Route 53** → **Domains → Registered domains** → **Register domains**.
2. Tìm tên, chọn TLD (`.com` ~15 USD/năm; `.click`, `.link` rẻ hơn — hợp để học) → *Proceed to checkout*.
3. Bật/tắt *Auto-renew*; *Privacy protection* bật mặc định.
4. Điền contact → **xác minh email** (bắt buộc trong 15 ngày, nếu không domain bị treo).
5. Route 53 **tự tạo public hosted zone** cùng tên.

**Cách B: domain đã mua ở nơi khác (Namecheap, GoDaddy, Mắt Bão, P.A Việt Nam…)**

```bash
aws route53 create-hosted-zone --name example.com \
  --caller-reference "$(date +%s)" \
  --query 'DelegationSet.NameServers'
# [ "ns-123.awsdns-45.com", "ns-678.awsdns-12.net", "ns-901.awsdns-34.org", "ns-2345.awsdns-56.co.uk" ]
```

Vào trang quản lý domain ở nhà cung cấp → **Nameservers → Custom DNS** → nhập 4 NS trên. Lan truyền mất vài phút tới 48 giờ.

> 💡 **Mẹo:** Chỉ muốn chuyển **một subdomain** (ví dụ `aws.example.com`) sang Route 53 mà giữ DNS chính ở nơi cũ: tạo hosted zone `aws.example.com`, rồi ở DNS cũ thêm record `NS` cho `aws` trỏ về 4 name server của Route 53.

Kiểm tra:

```bash
dig NS example.com +short
dig app.example.com +short
dig @ns-123.awsdns-45.com app.example.com   # hỏi thẳng Route 53, bỏ qua cache
```

### Bước 2 — Tạo record

**Console:** Hosted zones → `example.com` → **Create record**:

- *Record name*: `app`; *Record type*: **A**; bật **Alias**.
- *Route traffic to*: **Alias to Application and Classic Load Balancer** → region `ap-northeast-1` → chọn ALB.
- *Routing policy*: Simple → **Create records**.

**CLI** (alias tới ALB):

```bash
ZONE_ID=$(aws route53 list-hosted-zones-by-name --dns-name example.com \
  --query 'HostedZones[0].Id' --output text | cut -d/ -f3)

read ALB_DNS ALB_ZONE < <(aws elbv2 describe-load-balancers --names demo-alb \
  --query 'LoadBalancers[0].[DNSName,CanonicalHostedZoneId]' --output text)

cat > change.json <<EOF
{
  "Comment": "app -> ALB",
  "Changes": [{
    "Action": "UPSERT",
    "ResourceRecordSet": {
      "Name": "app.example.com",
      "Type": "A",
      "AliasTarget": {
        "HostedZoneId": "$ALB_ZONE",
        "DNSName": "dualstack.$ALB_DNS",
        "EvaluateTargetHealth": true
      }
    }
  }]
}
EOF
aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch file://change.json
```

> 📝 Trong `AliasTarget`, `HostedZoneId` là **zone ID của ALB** (`CanonicalHostedZoneId`), **không phải** zone ID của domain bạn.

**Terraform:**

```hcl
data "aws_route53_zone" "main" {
  name = "example.com"
}

resource "aws_route53_record" "app" {
  zone_id = data.aws_route53_zone.main.zone_id
  name    = "app.example.com"
  type    = "A"

  alias {
    name                   = aws_lb.web.dns_name
    zone_id                = aws_lb.web.zone_id
    evaluate_target_health = true
  }
}
```

### Bước 3 — Health check + failover

```bash
HC_ID=$(aws route53 create-health-check --caller-reference "hc-$(date +%s)" \
  --health-check-config '{
    "Type": "HTTPS",
    "FullyQualifiedDomainName": "tokyo.app.example.com",
    "ResourcePath": "/health",
    "Port": 443,
    "RequestInterval": 30,
    "FailureThreshold": 3
  }' --query HealthCheck.Id --output text)
```

Record failover (Terraform):

```hcl
resource "aws_route53_health_check" "tokyo" {
  fqdn              = "tokyo.app.example.com"
  type              = "HTTPS"
  port              = 443
  resource_path     = "/health"
  request_interval  = 30
  failure_threshold = 3
}

resource "aws_route53_record" "primary" {
  zone_id         = data.aws_route53_zone.main.zone_id
  name            = "app.example.com"
  type            = "A"
  set_identifier  = "tokyo"
  health_check_id = aws_route53_health_check.tokyo.id

  failover_routing_policy {
    type = "PRIMARY"
  }

  alias {
    name                   = aws_lb.tokyo.dns_name
    zone_id                = aws_lb.tokyo.zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "secondary" {
  zone_id        = data.aws_route53_zone.main.zone_id
  name           = "app.example.com"
  type           = "A"
  set_identifier = "maintenance"

  failover_routing_policy {
    type = "SECONDARY"
  }

  alias {
    name                   = aws_cloudfront_distribution.maintenance.domain_name
    zone_id                = aws_cloudfront_distribution.maintenance.hosted_zone_id
    evaluate_target_health = false
  }
}
```

Weighted (canary 90/10) chỉ khác ở block:

```hcl
  set_identifier = "v2"
  weighted_routing_policy {
    weight = 10
  }
```

### Private hosted zone

```bash
aws route53 create-hosted-zone --name internal.demo \
  --vpc VPCRegion=ap-northeast-1,VPCId=$VPC_ID \
  --caller-reference "phz-$(date +%s)" \
  --hosted-zone-config PrivateZone=true,Comment="DNS noi bo"
# Thêm CNAME db.internal.demo → <rds-endpoint> để app dùng một tên cố định
```

Yêu cầu: VPC bật `enableDnsSupport` và `enableDnsHostnames`.

## Kiểm tra kết quả

```bash
dig app.example.com +short                 # trả về IP của ALB (thay đổi theo thời gian)
curl -I http://app.example.com
aws route53 get-health-check-status --health-check-id "$HC_ID" \
  --query 'HealthCheckObservations[].[Region,StatusReport.Status]' --output table
```

## Dọn dẹp tài nguyên

```bash
# Liệt kê record trừ NS và SOA, xoá từng cái (change batch với "Action": "DELETE"), rồi xoá zone
aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" \
  --query "ResourceRecordSets[?Type!='NS' && Type!='SOA']"
aws route53 delete-health-check --health-check-id "$HC_ID"
aws route53 delete-hosted-zone --id "$ZONE_ID"     # chỉ khi không còn dùng domain với Route 53
```

> ⚠️ **Cảnh báo:** Nếu domain đang trỏ NS về Route 53 mà xoá hosted zone, website/email chết. Muốn giữ domain dùng lâu dài thì **giữ hosted zone** (0.50 USD/tháng). Health check cho endpoint AWS ~0.50 USD/tháng, endpoint ngoài AWS ~0.75 USD/tháng.

## Ghi nhớ cho kỳ thi

- **Alias** vs **CNAME**: Alias dùng được ở apex, query miễn phí, chỉ trỏ tài nguyên AWS (và record cùng zone).
- Chọn routing policy theo từ khoá đề: *chia phần trăm* → Weighted; *độ trễ thấp nhất* → Latency; *DR active-passive* → Failover; *luật/quốc gia* → Geolocation; *dồn traffic theo bias* → Geoproximity; *trả nhiều IP khoẻ* → Multivalue.
- Health check giám sát **endpoint**, **health check khác** (calculated), hoặc **CloudWatch alarm** (cho tài nguyên private — health checker Route 53 nằm ngoài VPC).
- TTL dài → ít query, rẻ, nhưng đổi IP chậm. Trước khi migrate, **hạ TTL** trước vài giờ.
- Hybrid DNS: **Resolver inbound endpoint** (on-prem hỏi tên trong AWS), **outbound endpoint + forwarding rule** (VPC hỏi tên on-prem).

## Câu hỏi ôn tập

**1.** Cần trỏ `example.com` (không có www) tới CloudFront distribution. Loại record nào?

<details><summary>Đáp án</summary>

**A record với Alias** tới CloudFront. CNAME không dùng được ở zone apex.
</details>

**2.** Muốn chuyển dần 5% traffic sang phiên bản mới chạy trên ALB khác. Routing policy nào?

<details><summary>Đáp án</summary>

**Weighted** (95/5).
</details>

**3.** Health check Route 53 cần giám sát một EC2 chỉ có private IP. Làm sao?

<details><summary>Đáp án</summary>

Tạo **CloudWatch alarm** cho metric của instance/ứng dụng, rồi tạo **health check dựa trên CloudWatch alarm**.
</details>

**4.** Nội dung phải hiển thị khác nhau cho người dùng ở Nhật và Việt Nam vì lý do bản quyền. Routing policy nào?

<details><summary>Đáp án</summary>

**Geolocation** (kèm record Default cho các quốc gia còn lại).
</details>
