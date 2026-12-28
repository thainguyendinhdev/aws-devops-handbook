# Mạng, Security Group & mở cổng

> **Mục tiêu:**
> - Chia VPC thành 3 tầng subnet và biết mỗi thành phần nằm ở đâu
> - Lập được **bảng cổng** (ai được gọi vào ai, cổng nào) và viết thành Security Group bằng Terraform
> - Quyết định giữa NAT Gateway và VPC endpoints; cấu hình DNS + chứng chỉ HTTPS
> - Debug được lỗi "không kết nối được" một cách có hệ thống
>
> **Liên quan chứng chỉ:** SAA, SOA, ANS, SCS
> **Chi phí lab:** NAT Gateway ~45 USD/tháng/cái + data; mỗi interface endpoint ~8 USD/tháng/AZ (cập nhật: 12/2026)

Kiến thức nền ở [VPC](../03-networking/01-vpc.md), [Security Group & NACL](../03-networking/02-security-group-nacl.md), [Route 53](../03-networking/03-route53.md), [Load Balancer](../03-networking/04-load-balancer.md) và [CloudFront & ACM](../03-networking/05-cloudfront-acm.md). Chương này áp dụng chúng cho dự án full-stack.

## Nguyên tắc chung (mọi stack)

1. **Chỉ mở những gì cần, cho đúng nguồn cần.** Nguồn là *security group khác*, không phải dải IP, trừ ALB public.
2. **Không có cổng 22.** Vào container bằng ECS Exec, vào DB bằng SSM port forwarding. Không có bastion, không có key SSH.
3. **Dữ liệu không bao giờ có đường ra internet trực tiếp.** RDS, Valkey, OpenSearch nằm ở subnet không có route tới IGW, `publicly_accessible = false`.
4. **Mã hoá trên đường truyền:** HTTPS ở ALB/CloudFront, TLS tới Valkey, HTTPS tới OpenSearch, TLS tới MySQL khi cần (`require_secure_transport`).

## Ba tầng subnet

| Tầng | CIDR ví dụ (AZ a / AZ c) | Route ra ngoài | Chứa |
|---|---|---|---|
| **public** | 10.0.0.0/24 · 10.0.1.0/24 | `0.0.0.0/0 → IGW` | ALB, NAT Gateway |
| **private-app** | 10.0.10.0/23 · 10.0.12.0/23 | `0.0.0.0/0 → NAT` (hoặc không có, nếu dùng endpoints) | ECS task: fe, api, worker, scheduler |
| **private-data** | 10.0.20.0/24 · 10.0.21.0/24 | Không có route ra internet | RDS, ElastiCache, OpenSearch |

> 💡 **Mẹo:** Subnet app nên to (`/23` = 507 IP dùng được). Mỗi task Fargate chiếm **1 IP**. Khi deploy rolling, số task tạm thời gấp đôi, nên subnet nhỏ sẽ khiến deploy treo vì hết IP.

```mermaid
flowchart LR
    subgraph AZa["AZ ap-northeast-1a"]
      P1[public 10.0.0.0/24<br/>ALB · NAT]
      A1[private-app 10.0.10.0/23<br/>fe · api · worker]
      D1[private-data 10.0.20.0/24<br/>RDS primary · Valkey · OS]
    end
    subgraph AZc["AZ ap-northeast-1c"]
      P2[public 10.0.1.0/24<br/>ALB · NAT]
      A2[private-app 10.0.12.0/23<br/>fe · api · worker]
      D2[private-data 10.0.21.0/24<br/>RDS standby · Valkey replica · OS]
    end
    IGW((IGW)) --- P1 & P2
    P1 --> A1 --> D1
    P2 --> A2 --> D2
```

## Bảng cổng (Security Group matrix)

Đây là "bản đồ" quan trọng nhất của dự án. Mỗi dòng là **một inbound rule**.

| SG đích (nhận) | Cổng | Nguồn | Vì sao |
|---|---|---|---|
| `demo-<env>-alb-sg` | 443 | `0.0.0.0/0`, `::/0` | `api.example.com` được trình duyệt và app mobile gọi trực tiếp |
| `demo-<env>-alb-sg` | 80 | `0.0.0.0/0` | Chỉ để redirect HTTP → HTTPS |
| `demo-<env>-fe-sg` | 3000 | `alb-sg` | Next.js chỉ nhận traffic từ ALB |
| `demo-<env>-api-sg` | 8080 | `alb-sg` | nginx của API chỉ nhận traffic từ ALB |
| `demo-<env>-api-sg` | 8080 | `fe-sg` | *(tuỳ chọn)* FE gọi API nội bộ qua Service Connect |
| `demo-<env>-worker-sg` | — | *không có inbound* | Worker chỉ kéo job từ SQS, không ai gọi vào nó |
| `demo-<env>-rds-sg` | 3306 | `api-sg`, `worker-sg` | Chỉ backend đọc/ghi DB (scheduler dùng chung `worker-sg`) |
| `demo-<env>-redis-sg` | 6379 | `api-sg`, `worker-sg` | Cache, session, lock |
| `demo-<env>-os-sg` | 443 | `api-sg`, `worker-sg` | Search và indexing |

**Outbound:** để mặc định `0.0.0.0/0` cho các SG của task (cần ra ECR, Secrets Manager, SQS, S3, API bên thứ ba). SG của tầng dữ liệu không cần rule outbound nào, vì SG có trạng thái (stateful) nên response vẫn đi ra được.

```mermaid
flowchart LR
    NET([Internet]) -->|443, 80| ALB[alb-sg]
    CF([CloudFront]) -->|443| ALB
    ALB -->|3000| FE[fe-sg]
    ALB -->|8080| API[api-sg]
    FE -. 8080 tuỳ chọn .-> API
    API -->|3306| RDS[rds-sg]
    API -->|6379| RED[redis-sg]
    API -->|443| OS[os-sg]
    WK[worker-sg<br/>không inbound] -->|3306| RDS
    WK -->|6379| RED
    WK -->|443| OS
```

> ⚠️ **Cảnh báo:** Không mở 9000 (php-fpm). nginx và php-fpm chạy **trong cùng một task** (network mode `awsvpc`), nên gọi nhau qua `127.0.0.1:9000` mà không cần rule nào. Mở cổng này ra là để lộ FastCGI, một lỗ hổng nghiêm trọng.

### Chỉ cho CloudFront vào host `app.`

ALB dùng chung cho cả hai host, nên cổng 443 phải mở cho toàn internet (vì `api.`). Muốn `app.example.com` **chỉ** đi qua CloudFront, có 3 cách:

| Cách | Làm thế nào | Ghi chú |
|---|---|---|
| **Header bí mật** (phổ biến) | CloudFront gửi thêm header `X-Origin-Verify: <chuỗi ngẫu nhiên>`; listener rule cho host `app.*` chỉ forward khi header khớp, còn lại trả 403 | Lưu chuỗi trong Secrets Manager, định kỳ đổi |
| **Prefix list của CloudFront** | Inbound 443 từ managed prefix list `com.amazonaws.global.cloudfront.origin-facing` | Chỉ dùng được khi ALB **chỉ** phục vụ CloudFront → cần tách ALB riêng cho `api.` (hoặc để `api.` cũng đi qua CloudFront). Prefix list tính ~55 rule vào quota SG |
| **CloudFront VPC origin** | Dùng ALB *internal* (không public), CloudFront kết nối vào qua VPC origin | Gọn nhất về bảo mật, nhưng `api.` lúc đó cũng phải đi qua CloudFront |

> 💡 **Mẹo:** Một thiết kế rất phổ biến là **cho cả `api.` đi qua CloudFront** (behavior không cache, forward mọi header/cookie/query) và gắn WAF ở CloudFront. Khi đó ALB chỉ cần nhận traffic từ prefix list CloudFront. Trong sách giữ thiết kế "api đi thẳng ALB + WAF trên ALB" vì dễ hiểu và dễ debug hơn.

## NAT Gateway hay VPC endpoints?

Task trong private-app subnet cần gọi ra: ECR (pull image), CloudWatch Logs, Secrets Manager / SSM (lúc khởi động), SQS, S3, và API bên ngoài (Stripe, SendGrid…).

| Endpoint | Loại | Dùng cho | Giá |
|---|---|---|---|
| `com.amazonaws.<region>.s3` | **Gateway** | Pull layer ECR (lưu trên S3), upload file | **Miễn phí** — luôn tạo |
| `ecr.api`, `ecr.dkr` | Interface | Pull image | ~8 USD/tháng/AZ mỗi cái |
| `logs` | Interface | awslogs driver | như trên |
| `secretsmanager`, `ssm` | Interface | Inject secret/parameter lúc task start | như trên |
| `sqs` | Interface | Laravel queue | như trên |
| `ssmmessages` | Interface | ECS Exec | như trên |
| `es` (OpenSearch) | — | Không cần: domain đã nằm trong VPC | — |

| Tình huống | Khuyến nghị |
|---|---|
| App có gọi API bên ngoài internet | **Cần NAT** (endpoint không giúp được). Vẫn tạo S3 gateway endpoint để giảm data qua NAT |
| App chỉ nói chuyện với dịch vụ AWS | Chỉ dùng endpoints, bỏ NAT: rẻ hơn khi ít AZ, an toàn hơn |
| Dev cần rẻ | Task ở public subnet + `assign_public_ip`, SG vẫn chỉ cho ALB vào |
| prd | 1 NAT **mỗi AZ** (NAT là tài nguyên của một AZ; AZ chứa NAT chết thì AZ kia mất internet nếu dùng chung) |

> 📝 **Thi:** "Instance/container trong private subnet cần truy cập S3 mà không qua internet" → **Gateway endpoint cho S3**. "Truy cập Secrets Manager/SQS không qua internet" → **Interface endpoint (PrivateLink)**.

## DNS và chứng chỉ

| Bản ghi (Route 53, hosted zone `example.com`) | Loại | Trỏ tới |
|---|---|---|
| `app.example.com` | A + AAAA **Alias** | CloudFront distribution |
| `api.example.com` | A **Alias** | ALB |
| `_xxxx.app.example.com` | CNAME | Bản ghi xác thực ACM (DNS validation) |

| Chứng chỉ ACM | Region | Gắn vào |
|---|---|---|
| `app.example.com` | **us-east-1** (bắt buộc cho CloudFront) | CloudFront |
| `app.example.com`, `api.example.com` (hoặc `*.example.com`) | `ap-northeast-1` | Listener 443 của ALB (CloudFront → ALB cũng là HTTPS) |

> ⚠️ **Cảnh báo:** CloudFront gọi về ALB bằng HTTPS và kiểm tra chứng chỉ của origin. Origin domain phải khớp với chứng chỉ trên ALB. Đừng đặt origin là `demo-dev-alb-123.ap-northeast-1.elb.amazonaws.com`; hãy tạo bản ghi `origin-app.example.com` (Alias → ALB) và dùng nó làm origin.

Mỗi môi trường dùng subdomain riêng: `app.dev.example.com`, `api.dev.example.com`, `app.stg.example.com`… Một cách gọn là uỷ quyền (delegate) zone `dev.example.com` sang account dev, xem [multi-account](../10-nang-cao/02-multi-account.md).

## Terraform: Security Group theo bảng cổng

Với AWS provider v5+ trở lên, nên dùng `aws_vpc_security_group_ingress_rule` (mỗi rule là một resource, sửa một rule không ảnh hưởng rule khác) thay vì khối `ingress {}` lồng trong `aws_security_group`.

```hcl
locals {
  name = "${var.project}-${var.env}" # demo-dev

  # Danh sách SG cần tạo
  sgs = ["alb", "fe", "api", "worker", "rds", "redis", "os"]

  # Bảng cổng: key = mô tả, value = SG đích, cổng, SG nguồn
  sg_rules = {
    fe_from_alb     = { to = "fe",    port = 3000, from = "alb" }
    api_from_alb    = { to = "api",   port = 8080, from = "alb" }
    rds_from_api    = { to = "rds",   port = 3306, from = "api" }
    rds_from_worker = { to = "rds",   port = 3306, from = "worker" }
    redis_from_api  = { to = "redis", port = 6379, from = "api" }
    redis_from_wkr  = { to = "redis", port = 6379, from = "worker" }
    os_from_api     = { to = "os",    port = 443,  from = "api" }
    os_from_worker  = { to = "os",    port = 443,  from = "worker" }
  }
}

resource "aws_security_group" "this" {
  for_each    = toset(local.sgs)
  name        = "${local.name}-${each.key}-sg"
  description = "${local.name} ${each.key}"
  vpc_id      = var.vpc_id
  tags        = { Name = "${local.name}-${each.key}-sg" }
}

# ALB: mở internet cho 443 và 80
resource "aws_vpc_security_group_ingress_rule" "alb_public" {
  for_each          = toset(["80", "443"])
  security_group_id = aws_security_group.this["alb"].id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = tonumber(each.key)
  to_port           = tonumber(each.key)
  ip_protocol       = "tcp"
  description       = "public ${each.key}"
}

# Các rule SG → SG theo bảng
resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each                     = local.sg_rules
  security_group_id            = aws_security_group.this[each.value.to].id
  referenced_security_group_id = aws_security_group.this[each.value.from].id
  from_port                    = each.value.port
  to_port                      = each.value.port
  ip_protocol                  = "tcp"
  description                  = each.key
}

# Outbound cho các SG của task (fe, api, worker); tầng dữ liệu không cần egress
resource "aws_vpc_security_group_egress_rule" "tasks_all" {
  for_each          = toset(["alb", "fe", "api", "worker"])
  security_group_id = aws_security_group.this[each.key].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
```

> 💡 **Mẹo:** Khác với Console, `aws_security_group` tạo bằng Terraform **không có** rule egress mặc định. Quên `tasks_all` là task không pull được image (`CannotPullContainerError`).

Ở đây ALB cần egress để gọi tới task (3000/8080). Muốn chặt hơn, thay `tasks_all` cho `alb` bằng egress chỉ tới `fe-sg` và `api-sg`.

## Debug "không kết nối được"

Hiện tượng cho biết lỗi nằm ở tầng nào:

| Hiện tượng | Ý nghĩa | Kiểm tra |
|---|---|---|
| **Timeout** (treo vài chục giây) | Gói tin bị **chặn im lặng**: SG, NACL, route table, sai subnet | SG nguồn/đích, route table của subnet, NACL |
| **Connection refused** (lỗi ngay) | Tới được máy nhưng **không có process nghe** ở cổng đó | App có listen `0.0.0.0` không (không phải `127.0.0.1`)? Đúng cổng chưa? |
| **TLS handshake lỗi / certificate** | Kết nối được nhưng sai giao thức | Valkey bật TLS mà client dùng `tcp`; sai SNI/host |
| **403 / 401** | Mạng ổn, **quyền** sai | IAM policy (OpenSearch, S3, SQS), access policy của domain |
| ALB trả **502** | ALB tới được target nhưng target trả lỗi/đóng kết nối | Log container, keep-alive timeout của app < ALB idle timeout |
| ALB trả **503** | Target group **không có target healthy** | Health check path, cổng, SG fe/api cho alb-sg vào |
| ALB trả **504** | Target trả lời quá chậm | Query DB chậm, `fastcgi_read_timeout`, ALB idle timeout |

### Thử kết nối từ bên trong task

```bash
# Mở shell vào container php của service api (cần enableExecuteCommand = true)
TASK=$(aws ecs list-tasks --cluster demo-dev-cluster --service-name demo-dev-api \
  --query 'taskArns[0]' --output text)
aws ecs execute-command --cluster demo-dev-cluster --task "$TASK" \
  --container php --interactive --command "/bin/sh"

# Trong container:
nc -zv -w 3 demo-dev-mysql.xxxx.ap-northeast-1.rds.amazonaws.com 3306   # MySQL
nc -zv -w 3 master.demo-dev-valkey.xxxx.apne1.cache.amazonaws.com 6379  # Valkey
wget -qO- --timeout=3 https://vpc-demo-dev-search-xxxx.ap-northeast-1.es.amazonaws.com  # 403 = mạng OK, thiếu chữ ký
php artisan tinker --execute="DB::select('select 1');"                   # test bằng chính app
```

### Vào DB từ laptop (không có bastion SSH)

Dùng SSM port forwarding qua một task đang chạy (cần ECS Exec), hoặc qua một EC2 nhỏ có SSM Agent. Xem [SSM](../04-ec2/05-ssm.md).

```bash
# Lấy runtime ID của container php: ecs:<cluster>_<task-id>_<runtime-id>
TASK_ID=${TASK##*/}
RUNTIME_ID=$(aws ecs describe-tasks --cluster demo-dev-cluster --tasks "$TASK" \
  --query "tasks[0].containers[?name=='php'].runtimeId | [0]" --output text)

aws ssm start-session \
  --target "ecs:demo-dev-cluster_${TASK_ID}_${RUNTIME_ID}" \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters '{"host":["demo-dev-mysql.xxxx.ap-northeast-1.rds.amazonaws.com"],"portNumber":["3306"],"localPortNumber":["13306"]}'

# Terminal khác:
mysql -h 127.0.0.1 -P 13306 -u admin -p
```

### Reachability Analyzer

Console → **VPC → Reachability Analyzer → Create and analyze path**: source là ENI của task, destination là ENI của RDS, cổng 3306. Công cụ chỉ ra **chính xác** SG, NACL hay route nào đang chặn, không cần đoán. Giá khoảng 0.10 USD mỗi lần phân tích (cập nhật: 12/2026).

Bổ sung: bật **VPC Flow Logs** cho subnet app. Gói tin bị từ chối hiện với `action = REJECT`.

## Dọn dẹp tài nguyên

Phần mạng được tạo cùng toàn bộ dự án bằng Terraform ([chương 04](04-terraform.md)). Thứ tự xoá thủ công nếu cần: ECS services → ALB → RDS/ElastiCache/OpenSearch → VPC endpoints → NAT Gateway → **release Elastic IP của NAT** → VPC.

## Ghi nhớ cho kỳ thi

- SG **stateful**, chỉ có allow, nguồn có thể là SG khác. NACL **stateless**, có deny, áp cho cả subnet.
- 3 tầng subnet: public (ALB, NAT), private-app, private-data. DB `publicly_accessible = false`.
- NAT Gateway nằm ở **public subnet**, là tài nguyên của **một AZ**. HA thì mỗi AZ một cái.
- S3 và DynamoDB có **Gateway endpoint miễn phí**; các dịch vụ khác dùng **Interface endpoint** (tính tiền theo giờ + GB).
- Chứng chỉ cho CloudFront phải ở **us-east-1**.
- Chỉ cho CloudFront truy cập origin: **custom header**, **managed prefix list**, hoặc **VPC origin**; với S3 thì dùng **OAC**.
- ALB 503 = không có target healthy; 502 = target trả lỗi; 504 = target chậm.

## Câu hỏi ôn tập

**1.** Task api không kết nối được RDS: lệnh `nc -zv host 3306` treo rồi timeout. Kiểm tra gì trước?

<details>
<summary>Đáp án</summary>

Timeout nghĩa là bị chặn ở tầng mạng. Kiểm tra `rds-sg` có inbound 3306 với nguồn là **SG đang gắn vào task api** (không phải SG khác, không phải CIDR cũ), rồi NACL của subnet data, rồi xem RDS có nằm cùng VPC không. Dùng Reachability Analyzer để xác nhận.
</details>

**2.** Đội dev muốn mở cổng 3306 của RDS cho IP văn phòng để chạy query. Đề xuất cách an toàn hơn.

<details>
<summary>Đáp án</summary>

Giữ RDS private. Dùng **SSM Session Manager port forwarding** (qua ECS Exec hoặc một EC2 nhỏ có SSM Agent): không mở cổng inbound, có kiểm soát bằng IAM, có log trong CloudTrail/S3. Hoặc dùng RDS Query Editor (với Aurora) / IAM database authentication.
</details>

**3.** Môi trường prd có 2 AZ nhưng chỉ 1 NAT Gateway ở AZ a. Chuyện gì xảy ra khi AZ a gặp sự cố?

<details>
<summary>Đáp án</summary>

Task ở AZ c vẫn chạy nhưng mất đường ra internet (route của subnet AZ c trỏ tới NAT ở AZ a). Task mới không pull được image nếu không có VPC endpoint, và mọi lời gọi API bên ngoài đều lỗi. Cách sửa: mỗi AZ một NAT, route table của subnet trỏ tới NAT cùng AZ.
</details>

**4.** Muốn `app.example.com` chỉ truy cập được qua CloudFront, nhưng ALB còn phục vụ `api.example.com` cho app mobile. Chọn cách nào?

<details>
<summary>Đáp án</summary>

Không thể giới hạn bằng prefix list trên SG vì `api.` cần mở cho mọi IP. Dùng **custom header bí mật**: CloudFront thêm header, listener rule của ALB cho host `app.*` chỉ forward khi header khớp, còn lại trả 403. Cách khác là đưa cả `api.` qua CloudFront (behavior không cache) rồi giới hạn ALB bằng prefix list hoặc VPC origin.
</details>

**5.** Sau khi chuyển Terraform sang tạo SG, task mới bị `CannotPullContainerError` dù trước đó tạo bằng Console vẫn chạy. Vì sao?

<details>
<summary>Đáp án</summary>

SG tạo bằng Console có sẵn rule egress allow all; `aws_security_group` của Terraform thì không có egress nào. Task không ra được ECR/S3. Thêm `aws_vpc_security_group_egress_rule` (hoặc egress tới VPC endpoints + S3 prefix list).
</details>
