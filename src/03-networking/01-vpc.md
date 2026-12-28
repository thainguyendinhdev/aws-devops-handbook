# VPC cơ bản

> **Mục tiêu:**
> - Hiểu CIDR, subnet public/private, Internet Gateway, NAT Gateway, route table
> - Tự dựng một VPC 2 AZ chuẩn production bằng **Console** và **AWS CLI**
> - Biết VPC endpoint (gateway / interface), VPC peering vs Transit Gateway, Flow Logs
>
> **Liên quan chứng chỉ:** SAA (rất nặng), SOA, DOP, ANS
> **Chi phí lab:** VPC/subnet/IGW/route table miễn phí. **NAT Gateway ~0.062 USD/giờ + Elastic IP 0.005 USD/giờ** (cập nhật: 12/2026) → xoá ngay sau lab

## Khái niệm

**VPC (Virtual Private Cloud)** là mạng riêng ảo, cô lập logic, nằm trong **một region** và trải qua mọi AZ của region đó. Mỗi account có sẵn một **default VPC** mỗi region (`172.31.0.0/16`, toàn subnet public) — tiện thử nghiệm nhưng không nên dùng cho production.

### CIDR

CIDR `10.0.0.0/16` nghĩa là 16 bit đầu cố định → còn 32−16 = 16 bit cho host → 2¹⁶ = 65.536 địa chỉ.

| CIDR | Số IP | Dùng cho |
|---|---|---|
| `/16` | 65.536 | VPC (lớn nhất cho phép) |
| `/20` | 4.096 | Subnet lớn (EKS, nhiều task) |
| `/24` | 256 | Subnet thông thường |
| `/28` | 16 | Subnet nhỏ nhất cho phép |

- VPC: từ `/16` đến `/28`. Có thể thêm **secondary CIDR** sau này.
- Dùng dải private RFC 1918: `10.0.0.0/8`, `172.16.0.0/12`, `192.168.0.0/16`.
- **Không trùng CIDR** với VPC khác hoặc mạng on-premises nếu sau này cần peering/VPN.
- AWS giữ **5 IP** mỗi subnet. Với `10.0.0.0/24`: `.0` network, `.1` VPC router, `.2` DNS (Route 53 Resolver), `.3` dự phòng, `.255` broadcast → còn **251** IP dùng được.

> 📝 **Thi:** "Cần subnet chứa 29 EC2" → `/27` có 32 − 5 = 27 IP → **không đủ**; phải chọn `/26` (59 IP).

### Thành phần

| Thành phần | Vai trò |
|---|---|
| **Subnet** | Một dải CIDR con, nằm trong **đúng một AZ** |
| **Route table** | Quyết định gói tin đi đâu. Mỗi subnet gắn đúng 1 route table (mặc định là *main* route table) |
| **Internet Gateway (IGW)** | Cửa ra/vào Internet cho VPC, HA sẵn, miễn phí, 1 VPC – 1 IGW |
| **Public subnet** | Subnet có route `0.0.0.0/0 → IGW`. Tài nguyên cần **public IP** mới ra Internet được |
| **Private subnet** | Không có route tới IGW |
| **NAT Gateway** | Cho tài nguyên private **đi ra** Internet (tải package, gọi API), chặn chiều vào. Đặt trong public subnet, cần Elastic IP (public NAT) |
| **Elastic IP (EIP)** | Public IPv4 tĩnh thuộc account bạn |
| **Security Group / NACL** | Firewall — xem [chương sau](02-security-group-nacl.md) |
| **VPC endpoint** | Kết nối private tới dịch vụ AWS không cần Internet/NAT |
| **DHCP option set, DNS** | `enableDnsSupport`, `enableDnsHostnames` — phải bật để dùng VPC endpoint interface và hostname DNS public |

### Route table: ví dụ

**Public route table**

| Destination | Target |
|---|---|
| `10.0.0.0/16` | `local` (tự có, không xoá được) |
| `0.0.0.0/0` | `igw-xxxx` |

**Private route table (AZ a)**

| Destination | Target |
|---|---|
| `10.0.0.0/16` | `local` |
| `0.0.0.0/0` | `nat-xxxx` |
| `pl-61a54008` (S3 prefix list) | `vpce-xxxx` (gateway endpoint S3) |

Route chọn theo **longest prefix match**: đích cụ thể nhất thắng.

## Sơ đồ

Kiến trúc chuẩn sẽ dựng trong lab (2 AZ × 3 tầng subnet):

![Kiến trúc VPC 2 AZ với public, private app và private DB subnet](../images/03-networking/vpc-architecture.svg)

Luồng gói tin:

```mermaid
flowchart LR
    U((Internet)) <-->|inbound + outbound| IGW[Internet Gateway]
    IGW <--> PUB[Public subnet<br/>ALB, NAT GW, bastion]
    PUB -->|ALB → target| APP[Private app subnet<br/>EC2 / ECS]
    APP -->|0.0.0.0/0| NAT[NAT Gateway] --> IGW
    APP --> DB[(Private DB subnet<br/>RDS)]
    APP -->|gateway endpoint| S3[(Amazon S3)]
```

Bảng phân chia CIDR dùng trong toàn sách:

| Subnet | AZ 1a | AZ 1c |
|---|---|---|
| public | `10.0.0.0/24` | `10.0.1.0/24` |
| private-app | `10.0.10.0/24` | `10.0.11.0/24` |
| private-db | `10.0.20.0/24` | `10.0.21.0/24` |

## Thực hành

### Cách 1 — Console với "VPC and more" (nhanh, 2 phút)

1. Console → **VPC** → **Create VPC**.
2. *Resources to create*: **VPC and more**.
3. *Name tag auto-generation*: `demo`.
4. *IPv4 CIDR block*: `10.0.0.0/16`; IPv6: *No IPv6 CIDR block*.
5. *Number of Availability Zones*: **2**; *Customize AZs*: `ap-northeast-1a`, `ap-northeast-1c`.
6. *Number of public subnets*: **2**; *Number of private subnets*: **4** (2 cho app, 2 cho DB).
7. *Customize subnets CIDR blocks*: điền theo bảng trên.
8. *NAT gateways*: **In 1 AZ** (lab/dev) — hoặc *1 per AZ* cho production (gấp đôi chi phí).
9. *VPC endpoints*: **S3 Gateway** (miễn phí).
10. *DNS options*: tick cả **Enable DNS hostnames** và **Enable DNS resolution**.
11. Xem *Preview* (sơ đồ bên phải) → **Create VPC** → chờ NAT Gateway ~2 phút.

> 💡 **Mẹo:** Đổi tên các subnet private thành `demo-private-app-1a`, `demo-private-db-1a`… để dễ phân biệt khi chọn subnet cho ECS/RDS.

### Cách 2 — Console thủ công (để hiểu từng mảnh)

1. **Your VPCs → Create VPC** → *VPC only* → Name `demo-vpc`, CIDR `10.0.0.0/16` → Create. Chọn VPC → *Actions → Edit VPC settings* → tick **Enable DNS hostnames**.
2. **Subnets → Create subnet** → VPC `demo-vpc` → thêm 6 subnet theo bảng (bấm *Add new subnet* để tạo nhiều cái một lúc).
3. Chọn `demo-public-1a` → *Actions → Edit subnet settings* → tick **Enable auto-assign public IPv4 address** (làm tương tự cho `public-1c`). *(Lưu ý: mỗi public IPv4 tính 0.005 USD/giờ.)*
4. **Internet gateways → Create** → `demo-igw` → *Actions → Attach to VPC* → `demo-vpc`.
5. **Route tables → Create** `demo-public-rt` (VPC `demo-vpc`) → tab *Routes → Edit routes → Add route*: `0.0.0.0/0` → *Internet Gateway* `demo-igw` → Save. Tab *Subnet associations → Edit* → chọn 2 public subnet.
6. **Elastic IPs → Allocate** → **NAT gateways → Create**: Name `demo-nat-1a`, Subnet `demo-public-1a`, Connectivity *Public*, chọn EIP vừa tạo.
7. **Route tables → Create** `demo-private-rt` → route `0.0.0.0/0` → *NAT Gateway* `demo-nat-1a` → associate 2 subnet private-app.
8. Tạo `demo-db-rt` không có route `0.0.0.0/0` → associate 2 subnet private-db.

### Cách 3 — AWS CLI (script hoàn chỉnh)

```bash
#!/usr/bin/env bash
# create-vpc.sh — dựng VPC 2 AZ, 6 subnet, IGW, 1 NAT GW, S3 gateway endpoint
set -euo pipefail
export AWS_REGION=ap-northeast-1
AZ1=ap-northeast-1a; AZ2=ap-northeast-1c
tag() { echo "ResourceType=$1,Tags=[{Key=Name,Value=$2},{Key=Project,Value=aws-handbook}]"; }

VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 \
  --tag-specifications "$(tag vpc demo-vpc)" --query Vpc.VpcId --output text)
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames '{"Value":true}'
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-support   '{"Value":true}'
echo "VPC: $VPC_ID"

mk_subnet() { # cidr az name
  aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block "$1" --availability-zone "$2" \
    --tag-specifications "$(tag subnet "$3")" --query Subnet.SubnetId --output text
}
PUB1=$(mk_subnet 10.0.0.0/24  $AZ1 demo-public-1a)
PUB2=$(mk_subnet 10.0.1.0/24  $AZ2 demo-public-1c)
APP1=$(mk_subnet 10.0.10.0/24 $AZ1 demo-private-app-1a)
APP2=$(mk_subnet 10.0.11.0/24 $AZ2 demo-private-app-1c)
DB1=$(mk_subnet  10.0.20.0/24 $AZ1 demo-private-db-1a)
DB2=$(mk_subnet  10.0.21.0/24 $AZ2 demo-private-db-1c)
for s in $PUB1 $PUB2; do
  aws ec2 modify-subnet-attribute --subnet-id "$s" --map-public-ip-on-launch
done

# Internet Gateway + public route table
IGW_ID=$(aws ec2 create-internet-gateway --tag-specifications "$(tag internet-gateway demo-igw)" \
  --query InternetGateway.InternetGatewayId --output text)
aws ec2 attach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"

PUB_RT=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tag route-table demo-public-rt)" --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id "$PUB_RT" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" >/dev/null
for s in $PUB1 $PUB2; do aws ec2 associate-route-table --route-table-id "$PUB_RT" --subnet-id "$s" >/dev/null; done

# NAT Gateway (1 cái, ở AZ1) + private app route table
EIP_ALLOC=$(aws ec2 allocate-address --domain vpc \
  --tag-specifications "$(tag elastic-ip demo-nat-eip)" --query AllocationId --output text)
NAT_ID=$(aws ec2 create-nat-gateway --subnet-id "$PUB1" --allocation-id "$EIP_ALLOC" \
  --tag-specifications "$(tag natgateway demo-nat-1a)" --query NatGateway.NatGatewayId --output text)
echo "Đợi NAT Gateway $NAT_ID available..."
aws ec2 wait nat-gateway-available --nat-gateway-ids "$NAT_ID"

APP_RT=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tag route-table demo-private-app-rt)" --query RouteTable.RouteTableId --output text)
aws ec2 create-route --route-table-id "$APP_RT" --destination-cidr-block 0.0.0.0/0 --nat-gateway-id "$NAT_ID" >/dev/null
for s in $APP1 $APP2; do aws ec2 associate-route-table --route-table-id "$APP_RT" --subnet-id "$s" >/dev/null; done

# DB route table: chỉ có route local
DB_RT=$(aws ec2 create-route-table --vpc-id "$VPC_ID" \
  --tag-specifications "$(tag route-table demo-private-db-rt)" --query RouteTable.RouteTableId --output text)
for s in $DB1 $DB2; do aws ec2 associate-route-table --route-table-id "$DB_RT" --subnet-id "$s" >/dev/null; done

# S3 gateway endpoint (miễn phí) gắn vào route table private
aws ec2 create-vpc-endpoint --vpc-id "$VPC_ID" --vpc-endpoint-type Gateway \
  --service-name com.amazonaws.$AWS_REGION.s3 --route-table-ids "$APP_RT" "$DB_RT" \
  --tag-specifications "$(tag vpc-endpoint demo-s3-endpoint)" >/dev/null

cat <<EOF
Xong!
VPC_ID=$VPC_ID
PUBLIC_SUBNETS=$PUB1,$PUB2
APP_SUBNETS=$APP1,$APP2
DB_SUBNETS=$DB1,$DB2
NAT_ID=$NAT_ID
EOF
```

```bash
chmod +x create-vpc.sh && ./create-vpc.sh | tee vpc-output.txt
```

### Cách 4 — Terraform (xem trước)

Dùng module cộng đồng `terraform-aws-modules/vpc/aws` — chi tiết ở [Lab VPC + EC2 bằng Terraform](../07-terraform/04-lab-vpc-ec2.md):

```hcl
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.0"

  name = "demo-vpc"
  cidr = "10.0.0.0/16"
  azs  = ["ap-northeast-1a", "ap-northeast-1c"]

  public_subnets   = ["10.0.0.0/24", "10.0.1.0/24"]
  private_subnets  = ["10.0.10.0/24", "10.0.11.0/24"]
  database_subnets = ["10.0.20.0/24", "10.0.21.0/24"]

  enable_nat_gateway     = true
  single_nat_gateway     = true   # dev: 1 NAT; prd: false + one_nat_gateway_per_az = true
  enable_dns_hostnames   = true
  create_database_subnet_group = true
}
```

### VPC Endpoints

| | **Gateway endpoint** | **Interface endpoint** (PrivateLink) |
|---|---|---|
| Dịch vụ | **Chỉ S3 và DynamoDB** | Hầu hết dịch vụ: ECR, ECS, CloudWatch Logs, SSM, Secrets Manager, STS, SQS, KMS… (và S3) |
| Cơ chế | Thêm route (prefix list) vào route table | Tạo **ENI** có private IP trong subnet, DNS private trỏ về ENI |
| Chi phí | **Miễn phí** | ~0.014 USD/giờ/AZ + 0.01 USD/GB (cập nhật: 12/2026) |
| Bảo mật | Endpoint policy | Endpoint policy + Security Group |
| Truy cập từ on-prem/peering | Không | Có |

Ví dụ ECS Fargate trong private subnet **không có NAT** cần các interface endpoint: `ecr.api`, `ecr.dkr`, `logs`, (`secretsmanager`/`ssm` nếu dùng secret) + **gateway endpoint S3** (layer image ECR nằm trên S3).

```bash
for svc in ecr.api ecr.dkr logs; do
  aws ec2 create-vpc-endpoint --vpc-id "$VPC_ID" --vpc-endpoint-type Interface \
    --service-name com.amazonaws.ap-northeast-1.$svc \
    --subnet-ids "$APP1" "$APP2" --security-group-ids sg-xxxxxxxx \
    --private-dns-enabled
done
```

Endpoint policy giới hạn chỉ cho truy cập bucket của mình (chống rò dữ liệu ra bucket ngoài):

```json
{
  "Statement": [{
    "Effect": "Allow",
    "Principal": "*",
    "Action": ["s3:GetObject", "s3:PutObject", "s3:ListBucket"],
    "Resource": ["arn:aws:s3:::demo-assets-123456789012", "arn:aws:s3:::demo-assets-123456789012/*",
                 "arn:aws:s3:::prod-ap-northeast-1-starport-layer-bucket/*"]
  }]
}
```

(`prod-<region>-starport-layer-bucket` là bucket chứa layer của ECR — cần cho phép nếu ECS kéo image qua endpoint.)

### Kết nối nhiều VPC

| | **VPC Peering** | **Transit Gateway** | **PrivateLink (endpoint service)** |
|---|---|---|---|
| Mô hình | 1–1 | Hub & spoke, hàng nghìn VPC + VPN + Direct Connect | Công khai **một service** (sau NLB) cho VPC khác |
| Transitive | **Không** (A–B, B–C ≠ A–C) | **Có** (điều khiển bằng TGW route table) | Không áp dụng |
| CIDR trùng | Không được | Không được (trừ khi NAT) | **Được** |
| Cross-region / cross-account | Có | Có (TGW peering) | Có |
| Chi phí | Không phí giờ, chỉ data transfer | Phí attachment/giờ + 0.02 USD/GB | Phí endpoint |
| Dùng khi | Vài VPC | Nhiều VPC, mạng doanh nghiệp | SaaS, chia sẻ service giữa team |

Kết nối on-premises: **Site-to-Site VPN** (qua Internet, IPsec, triển khai nhanh), **Direct Connect** (đường riêng 1/10/100 Gbps, ổn định, triển khai vài tuần), **Client VPN** (cho người dùng cá nhân).

### VPC Flow Logs

Ghi metadata các kết nối IP (không ghi nội dung) ở mức VPC / subnet / ENI → CloudWatch Logs, S3 hoặc Firehose.

```bash
aws logs create-log-group --log-group-name /demo/vpc-flow-logs
aws logs put-retention-policy --log-group-name /demo/vpc-flow-logs --retention-in-days 7

# Role cho dịch vụ vpc-flow-logs ghi vào CloudWatch Logs
aws iam create-role --role-name demo-flowlogs-role --assume-role-policy-document '{
  "Version":"2012-10-17","Statement":[{"Effect":"Allow",
  "Principal":{"Service":"vpc-flow-logs.amazonaws.com"},"Action":"sts:AssumeRole"}]}'
aws iam put-role-policy --role-name demo-flowlogs-role --policy-name logs --policy-document '{
  "Version":"2012-10-17","Statement":[{"Effect":"Allow","Action":["logs:CreateLogStream",
  "logs:PutLogEvents","logs:DescribeLogGroups","logs:DescribeLogStreams"],"Resource":"*"}]}'

aws ec2 create-flow-logs --resource-type VPC --resource-ids "$VPC_ID" \
  --traffic-type ALL --log-destination-type cloud-watch-logs \
  --log-group-name /demo/vpc-flow-logs \
  --deliver-logs-permission-arn arn:aws:iam::123456789012:role/demo-flowlogs-role
```

Một dòng flow log (định dạng mặc định v2):

```text
2 123456789012 eni-0abc 203.0.113.12 10.0.0.25 51234 443 6 10 840 1735362000 1735362060 ACCEPT OK
#  account     interface  srcaddr      dstaddr   sport dport proto pkts bytes start end action status
```

Truy vấn bằng CloudWatch Logs Insights: tìm IP bị từ chối nhiều nhất:

```text
fields @timestamp, @message
| parse @message "* * * * * * * * * * * * * *" as v, acct, eni, src, dst, sport, dport, proto, pkts, bytes, start, end, action, status
| filter action = "REJECT"
| stats count(*) as hits by src, dport
| sort hits desc
| limit 20
```

> 💡 **Mẹo debug:** `REJECT` ở flow log → bị Security Group hoặc NACL chặn. Nếu chiều vào `ACCEPT` mà chiều ra `REJECT` → gần như chắc chắn là **NACL** (stateless) thiếu rule cho ephemeral port. Dùng thêm **Reachability Analyzer** (VPC → Network Analysis) để AWS tự chỉ ra thành phần chặn.

## Kiểm tra kết quả

```bash
aws ec2 describe-subnets --filters Name=vpc-id,Values=$VPC_ID \
  --query 'Subnets[].{Name:Tags[?Key==`Name`]|[0].Value,CIDR:CidrBlock,AZ:AvailabilityZone,PublicIP:MapPublicIpOnLaunch}' \
  --output table

aws ec2 describe-route-tables --filters Name=vpc-id,Values=$VPC_ID \
  --query 'RouteTables[].{Name:Tags[?Key==`Name`]|[0].Value,Routes:Routes[].[DestinationCidrBlock,GatewayId,NatGatewayId]}'
```

Kiểm tra thực tế (sau khi học [EC2](../04-ec2/01-ec2-co-ban.md)): launch 1 EC2 trong `private-app-1a` có role SSM → *Session Manager* vào được → `curl -I https://aws.amazon.com` trả `200` (đi qua NAT); `curl ifconfig.me` trả về **Elastic IP của NAT**.

## Dọn dẹp tài nguyên

Thứ tự quan trọng (phụ thuộc ngược chiều khi tạo):

```bash
# 1. Endpoint, flow log
aws ec2 describe-vpc-endpoints --filters Name=vpc-id,Values=$VPC_ID --query 'VpcEndpoints[].VpcEndpointId' --output text \
  | xargs -r aws ec2 delete-vpc-endpoints --vpc-endpoint-ids
aws ec2 describe-flow-logs --filter Name=resource-id,Values=$VPC_ID --query 'FlowLogs[].FlowLogId' --output text \
  | xargs -r aws ec2 delete-flow-logs --flow-log-ids

# 2. NAT Gateway rồi Elastic IP (EIP chỉ release được sau khi NAT đã deleted)
aws ec2 delete-nat-gateway --nat-gateway-id "$NAT_ID"
aws ec2 wait nat-gateway-deleted --nat-gateway-ids "$NAT_ID"
aws ec2 release-address --allocation-id "$EIP_ALLOC"

# 3. IGW
aws ec2 detach-internet-gateway --internet-gateway-id "$IGW_ID" --vpc-id "$VPC_ID"
aws ec2 delete-internet-gateway --internet-gateway-id "$IGW_ID"

# 4. Subnet, route table (không xoá main route table — nó đi theo VPC)
for s in $PUB1 $PUB2 $APP1 $APP2 $DB1 $DB2; do aws ec2 delete-subnet --subnet-id "$s"; done
for rt in $PUB_RT $APP_RT $DB_RT; do aws ec2 delete-route-table --route-table-id "$rt"; done

# 5. VPC
aws ec2 delete-vpc --vpc-id "$VPC_ID"
aws logs delete-log-group --log-group-name /demo/vpc-flow-logs
```

Cách nhanh hơn trên Console: **Your VPCs → chọn `demo-vpc` → Actions → Delete VPC** — Console xoá kèm subnet, route table, IGW, endpoint (vẫn phải xoá NAT Gateway và release EIP trước nếu còn).

> ⚠️ **Cảnh báo:** Kiểm tra **Elastic IPs** sau khi xoá — EIP không gắn vẫn bị tính 0.005 USD/giờ.

## Ghi nhớ cho kỳ thi

- Subnet ↔ **1 AZ**; VPC ↔ **1 region**. AWS giữ **5 IP**/subnet.
- Public subnet = route `0.0.0.0/0 → IGW`. Instance cần public IP/EIP để ra Internet qua IGW.
- **NAT Gateway**: managed, scale tới 100 Gbps, nằm trong **1 AZ** → HA thì **mỗi AZ một NAT** và route table private mỗi AZ trỏ tới NAT cùng AZ. **NAT instance** (cũ): tự quản lý, phải tắt *source/destination check*.
- Chỉ cho **IPv6** đi ra mà không cho vào → **Egress-only Internet Gateway**.
- S3/DynamoDB từ private subnet không qua NAT → **Gateway endpoint** (miễn phí). Dịch vụ khác → **Interface endpoint**.
- Peering **không transitive**, không cho CIDR trùng; nhiều VPC → **Transit Gateway**.
- Chia sẻ subnet cho account khác trong Organization → **VPC sharing (AWS RAM)**.
- Flow Logs không ghi nội dung gói tin; muốn bắt gói tin → **Traffic Mirroring**.
- Lỗi "hết IP" trong subnet khi scale ECS/EKS → chọn subnet lớn hơn hoặc thêm secondary CIDR.

## Câu hỏi ôn tập

**1.** EC2 trong private subnet cần tải bản cập nhật từ Internet nhưng không được nhận kết nối từ Internet. Giải pháp managed?

<details><summary>Đáp án</summary>

Tạo **NAT Gateway** trong public subnet (có EIP), thêm route `0.0.0.0/0 → NAT` vào route table của private subnet.
</details>

**2.** Ứng dụng trong private subnet ghi hàng TB dữ liệu lên S3 mỗi tháng, hoá đơn NAT Gateway rất cao. Cách giảm chi phí?

<details><summary>Đáp án</summary>

Tạo **S3 Gateway VPC endpoint** và gắn vào route table của private subnet — traffic S3 đi qua endpoint (miễn phí), không qua NAT.
</details>

**3.** VPC A peering với B, B peering với C. EC2 ở A có gọi được EC2 ở C không?

<details><summary>Đáp án</summary>

**Không.** VPC peering không transitive. Cần peering A–C hoặc dùng Transit Gateway.
</details>

**4.** Kiến trúc có NAT Gateway duy nhất ở AZ 1a. AZ 1a gặp sự cố. Điều gì xảy ra với EC2 private ở AZ 1c?

<details><summary>Đáp án</summary>

Mất kết nối ra Internet (route vẫn trỏ về NAT ở 1a). Giải pháp HA: **mỗi AZ một NAT Gateway**, mỗi AZ một route table private.
</details>

**5.** Subnet `/28` cho bao nhiêu IP dùng được?

<details><summary>Đáp án</summary>

16 − 5 = **11**.
</details>
