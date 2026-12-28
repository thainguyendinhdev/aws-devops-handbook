# Security Group & Network ACL

> **Mục tiêu:**
> - Phân biệt Security Group (stateful) và NACL (stateless)
> - Thiết kế SG cho kiến trúc 3 tầng bằng cách **tham chiếu SG lẫn nhau** thay vì IP
> - Tạo SG bằng Console, CLI, Terraform; debug kết nối bị chặn
>
> **Liên quan chứng chỉ:** SAA, SOA, SCS, ANS
> **Chi phí lab:** 0 USD

## Khái niệm

| | **Security Group (SG)** | **Network ACL (NACL)** |
|---|---|---|
| Áp dụng ở | **ENI** (network interface) của EC2, ALB, RDS, ECS task, Lambda trong VPC… | **Subnet** |
| Trạng thái | **Stateful** — cho phép chiều vào thì chiều trả lời tự động được ra | **Stateless** — phải mở cả chiều vào và chiều ra (gồm ephemeral port) |
| Loại rule | Chỉ **Allow** | **Allow** và **Deny** |
| Thứ tự | Đánh giá **tất cả** rule | Theo **số thứ tự** tăng dần, khớp rule đầu tiên thì dừng |
| Mặc định (khi tạo mới) | Inbound: chặn hết; Outbound: cho hết | NACL mặc định: cho hết; NACL tự tạo: **chặn hết** |
| Nguồn/đích | CIDR, prefix list, **SG khác** | Chỉ CIDR |
| Giới hạn (mặc định) | 60 inbound + 60 outbound rule/SG, 5 SG/ENI (có thể tăng) | 20 rule mỗi chiều (tăng tối đa 40) |
| Dùng để | Kiểm soát chính, chi tiết theo tầng ứng dụng | Chặn thô ở mức subnet (ví dụ chặn một dải IP tấn công) |

> 💡 **Mẹo:** Thực tế 95% trường hợp chỉ cần SG; để NACL mặc định (allow all). Dùng NACL khi cần **Deny** tường minh (SG không có Deny), hoặc theo yêu cầu compliance "phòng thủ nhiều lớp".

### Ephemeral port

Khi client kết nối tới server port 443, client dùng một **port nguồn ngẫu nhiên** (ephemeral). Server trả lời về port đó. Với NACL stateless, chiều trả lời phải được cho phép:

| Hệ điều hành / dịch vụ | Dải ephemeral |
|---|---|
| Linux | 32768–60999 |
| Windows Server 2008+ | 49152–65535 |
| ELB, NAT Gateway | **1024–65535** |

→ Rule NACL an toàn chung: cho phép `1024-65535` ở chiều ngược lại.

## Sơ đồ

### Thứ tự kiểm tra gói tin

```mermaid
flowchart LR
    I((Internet)) --> IGW --> NI{NACL inbound<br/>subnet public}
    NI -->|allow| SGI{SG inbound<br/>của ALB}
    SGI -->|allow| ALB[ALB]
    ALB -->|stateful:<br/>trả lời tự động| SGI
    SGI --> NO{NACL outbound<br/>phải mở 1024-65535}
    NO --> IGW
```

### Kiến trúc 3 tầng với SG tham chiếu SG

```mermaid
flowchart LR
    U((Internet<br/>0.0.0.0/0)) -->|443, 80| SGALB
    subgraph SGALB[demo-alb-sg]
        ALB[ALB]
    end
    subgraph SGAPP[demo-app-sg]
        APP[EC2 / ECS task :3000]
    end
    subgraph SGDB[demo-db-sg]
        DB[(RDS :3306)]
    end
    ALB -->|3000<br/>source = demo-alb-sg| APP
    APP -->|3306<br/>source = demo-app-sg| DB
```

| SG | Inbound | Nguồn |
|---|---|---|
| `demo-alb-sg` | TCP 80, 443 | `0.0.0.0/0` (và `::/0` nếu IPv6) |
| `demo-app-sg` | TCP 3000 | **`demo-alb-sg`** |
| `demo-db-sg` | TCP 3306 | **`demo-app-sg`** |

Ưu điểm tham chiếu SG: autoscaling thêm/bớt instance, IP thay đổi liên tục — rule vẫn đúng, không cần sửa.

## Thực hành

### Console

1. **VPC → Security groups → Create security group**.
2. Name `demo-alb-sg`, Description `ALB public`, VPC `demo-vpc`.
3. *Inbound rules → Add rule*: Type **HTTP**, Source **Anywhere-IPv4**; thêm **HTTPS**, **Anywhere-IPv4**. Outbound giữ mặc định → Create.
4. Tạo `demo-app-sg`: inbound **Custom TCP 3000**, Source: gõ `sg-` rồi chọn **`demo-alb-sg`**.
5. Tạo `demo-db-sg`: inbound **MYSQL/Aurora (3306)**, Source **`demo-app-sg`**.

### CLI

```bash
VPC_ID=vpc-xxxxxxxx   # từ chương VPC

ALB_SG=$(aws ec2 create-security-group --group-name demo-alb-sg \
  --description "ALB public" --vpc-id "$VPC_ID" --query GroupId --output text)
APP_SG=$(aws ec2 create-security-group --group-name demo-app-sg \
  --description "App tier" --vpc-id "$VPC_ID" --query GroupId --output text)
DB_SG=$(aws ec2 create-security-group --group-name demo-db-sg \
  --description "DB tier" --vpc-id "$VPC_ID" --query GroupId --output text)

aws ec2 authorize-security-group-ingress --group-id "$ALB_SG" \
  --ip-permissions 'IpProtocol=tcp,FromPort=80,ToPort=80,IpRanges=[{CidrIp=0.0.0.0/0,Description=http}]' \
                   'IpProtocol=tcp,FromPort=443,ToPort=443,IpRanges=[{CidrIp=0.0.0.0/0,Description=https}]'

aws ec2 authorize-security-group-ingress --group-id "$APP_SG" \
  --protocol tcp --port 3000 --source-group "$ALB_SG"

aws ec2 authorize-security-group-ingress --group-id "$DB_SG" \
  --protocol tcp --port 3306 --source-group "$APP_SG"

# Xem rule
aws ec2 describe-security-group-rules --filters Name=group-id,Values=$APP_SG \
  --query 'SecurityGroupRules[].{In:!IsEgress,Proto:IpProtocol,From:FromPort,To:ToPort,CIDR:CidrIpv4,SG:ReferencedGroupInfo.GroupId}' \
  --output table
```

### Terraform

Provider AWS v5+ khuyến nghị dùng resource riêng cho từng rule (`aws_vpc_security_group_ingress_rule`) thay vì block `ingress {}` inline:

```hcl
resource "aws_security_group" "alb" {
  name        = "demo-alb-sg"
  description = "ALB public"
  vpc_id      = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "alb_all" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_security_group" "app" {
  name   = "demo-app-sg"
  vpc_id = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

resource "aws_vpc_security_group_egress_rule" "app_all" {
  security_group_id = aws_security_group.app.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
```

> ⚠️ **Cảnh báo:** Terraform **xoá** rule egress "allow all" mặc định khi tạo `aws_security_group` — phải khai báo egress rõ ràng như trên, nếu không instance không ra Internet được.

### NACL: chặn một dải IP tấn công

```bash
NACL_ID=$(aws ec2 describe-network-acls --filters Name=vpc-id,Values=$VPC_ID Name=default,Values=true \
  --query 'NetworkAcls[0].NetworkAclId' --output text)

# Rule số nhỏ hơn được xét trước → đặt Deny trước rule 100 (allow all mặc định)
aws ec2 create-network-acl-entry --network-acl-id "$NACL_ID" \
  --ingress --rule-number 50 --protocol -1 --cidr-block 198.51.100.0/24 --rule-action deny
```

NACL tự tạo cho public subnet chạy web (ví dụ chặt chẽ):

| # | Chiều | Protocol | Port | Nguồn/Đích | Action |
|---|---|---|---|---|---|
| 100 | Inbound | TCP | 443 | 0.0.0.0/0 | ALLOW |
| 110 | Inbound | TCP | 80 | 0.0.0.0/0 | ALLOW |
| 120 | Inbound | TCP | 1024–65535 | 0.0.0.0/0 | ALLOW (trả lời cho kết nối đi ra) |
| * | Inbound | All | All | 0.0.0.0/0 | DENY |
| 100 | Outbound | TCP | 1024–65535 | 0.0.0.0/0 | ALLOW (trả lời cho client) |
| 110 | Outbound | TCP | 443 | 0.0.0.0/0 | ALLOW (gọi HTTPS ra ngoài) |
| 120 | Outbound | TCP | 3000 | 10.0.0.0/16 | ALLOW (ALB → target) |
| * | Outbound | All | All | 0.0.0.0/0 | DENY |

### Debug kết nối bị chặn — checklist

1. **SG inbound** của đích có mở port, đúng nguồn?
2. **SG outbound** của nguồn có cho đi? (mặc định có, Terraform thì không)
3. **NACL** cả hai subnet, cả hai chiều, có ephemeral port?
4. **Route table**: có đường đi (IGW/NAT/peering/TGW)?
5. Ứng dụng có **listen** đúng `0.0.0.0:port` (không phải `127.0.0.1`)? OS firewall (`firewalld`, `ufw`)?
6. Dùng **VPC Reachability Analyzer**: Console → VPC → *Reachability Analyzer* → Source = ENI/instance, Destination = instance, port → *Analyze path* → chỉ ra chính xác thành phần chặn.

```bash
# Trên máy nguồn
nc -zv 10.0.20.15 3306       # "succeeded" = mở; treo = SG/NACL chặn; "refused" = tới nơi nhưng app không listen
curl -v http://10.0.10.25:3000/health
```

> 💡 **Mẹo:** Kết nối **treo (timeout)** → thường do SG/NACL/route. Kết nối **bị từ chối ngay (connection refused)** → mạng thông, nhưng không có process lắng nghe port đó.

## Kiểm tra kết quả

- Từ Internet: `curl http://<ALB-DNS>` OK.
- Từ máy cá nhân: `nc -zv <private-ip-ec2> 3000` → không truy cập được (private).
- Từ EC2 trong `demo-app-sg`: `nc -zv <rds-endpoint> 3306` OK; từ EC2 không thuộc SG này: timeout.

## Dọn dẹp tài nguyên

```bash
# Phải xoá rule tham chiếu (hoặc xoá theo thứ tự db → app → alb)
aws ec2 delete-security-group --group-id "$DB_SG"
aws ec2 delete-security-group --group-id "$APP_SG"
aws ec2 delete-security-group --group-id "$ALB_SG"
aws ec2 delete-network-acl-entry --network-acl-id "$NACL_ID" --ingress --rule-number 50
```

SG không xoá được nếu còn gắn vào ENI nào đó (EC2, ENI của Lambda/ECS cũ, VPC endpoint) — tìm bằng:

```bash
aws ec2 describe-network-interfaces --filters Name=group-id,Values=$APP_SG \
  --query 'NetworkInterfaces[].[NetworkInterfaceId,Description]'
```

## Ghi nhớ cho kỳ thi

- **SG stateful, chỉ Allow, gắn ENI. NACL stateless, Allow + Deny, gắn subnet, đánh giá theo số thứ tự.**
- Chặn một IP cụ thể → **NACL Deny** (SG không có Deny) hoặc **WAF** (tầng HTTP).
- Tham chiếu SG (`source = sg-xxx`) là best practice cho tầng app/DB.
- NACL phải mở **ephemeral port 1024–65535** cho chiều trả lời.
- SG có thể tham chiếu SG ở VPC peer (cùng region) hoặc qua Transit Gateway (tính năng *SG referencing* cho TGW).
- Quản lý SG tập trung cho nhiều account → **AWS Firewall Manager**.
- **Managed prefix list** gom nhiều CIDR (ví dụ IP văn phòng), dùng trong SG/route table. AWS cung cấp prefix list `com.amazonaws.global.cloudfront.origin-facing` để chỉ cho CloudFront vào ALB.

## Câu hỏi ôn tập

**1.** Web server nhận được request (port 443) nhưng client không nhận được phản hồi. SG mở 443 inbound. Nguyên nhân có thể?

<details><summary>Đáp án</summary>

**NACL outbound** của subnet chưa cho phép ephemeral port (1024–65535) về client. NACL stateless.
</details>

**2.** Cần chặn ngay một dải IP đang tấn công ứng dụng trên EC2 sau ALB. Cách nhanh ở tầng mạng?

<details><summary>Đáp án</summary>

Thêm rule **Deny** vào **NACL** subnet public với số thứ tự nhỏ hơn rule allow. (Ở tầng HTTP: **AWS WAF IP set** gắn vào ALB — tốt hơn vì sau ALB, IP nguồn đến EC2 là IP của ALB.)
</details>

**3.** RDS chỉ được truy cập từ các ECS task (số lượng thay đổi theo autoscaling). Cấu hình SG cho RDS?

<details><summary>Đáp án</summary>

Inbound TCP 3306 với **source = SG của ECS task** (không dùng CIDR/IP).
</details>

**4.** Trong NACL có rule #100 ALLOW TCP 22 từ 0.0.0.0/0 và rule #200 DENY TCP 22 từ 203.0.113.5/32. IP 203.0.113.5 SSH được không?

<details><summary>Đáp án</summary>

**Được.** NACL dừng ở rule khớp đầu tiên (#100). Muốn chặn phải đặt rule Deny số nhỏ hơn 100.
</details>
