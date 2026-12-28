# Kết nối hybrid: VPN, Direct Connect, Transit Gateway

> **Mục tiêu:**
> - Chọn đúng cách để **văn phòng / on-premises / developer làm từ xa** truy cập tài nguyên private trong VPC
> - Hiểu và dựng được **Site-to-Site VPN**, **Client VPN**, biết khi nào cần **Direct Connect**
> - Thiết kế **Transit Gateway hub-spoke** cho nhiều VPC / nhiều account, DNS hybrid bằng **Route 53 Resolver**
> - Quy hoạch IP không trùng lặp với **VPC IPAM**
>
> **Liên quan chứng chỉ:** SAA, SOA, DOP, **ANS** (Advanced Networking), SAP
> **Chi phí lab:** Client VPN khoảng 0.10–0.15 USD/giờ mỗi subnet được associate + 0.05 USD/giờ mỗi kết nối; Transit Gateway khoảng 0.07 USD/giờ mỗi attachment + 0.02 USD/GB; Site-to-Site VPN khoảng 0.05 USD/giờ mỗi kết nối (cập nhật: 12/2026, giá Tokyo, kiểm tra [Pricing Calculator](https://calculator.aws/)). **Xoá ngay sau lab** — các dịch vụ này tính tiền theo giờ kể cả khi không có traffic.

Chương [VPC cơ bản](../03-networking/01-vpc.md) đã nói về VPC endpoint, peering và giới thiệu Transit Gateway. Chương này đi tiếp phần mà công ty nào cũng gặp: **nối mạng AWS với thế giới bên ngoài** và **nối nhiều VPC với nhau** một cách có kiểm soát.

## Khái niệm

### Ai cần vào mạng private, bằng cách nào?

```mermaid
flowchart LR
    DEV[Developer<br/>ở nhà / quán cà phê] -->|SSM Session Manager<br/>port forwarding| AWS
    DEV -->|Client VPN<br/>hoặc Verified Access| AWS
    OFFICE[Văn phòng<br/>router có IP tĩnh] -->|Site-to-Site VPN<br/>IPsec qua Internet| AWS
    DC[Data center<br/>on-premises] -->|Direct Connect<br/>đường riêng 1–100 Gbps| AWS
    DC -.->|backup: Site-to-Site VPN| AWS
    subgraph AWS[AWS]
      TGW((Transit Gateway)) --- VPC1[VPC dev]
      TGW --- VPC2[VPC stg]
      TGW --- VPC3[VPC prd]
      TGW --- VPC4[VPC shared<br/>DNS, CI runner, tools]
    end
```

| Cách | Dành cho | Băng thông | Chi phí (tham khảo) | Ghi chú |
|---|---|---|---|---|
| **SSM Session Manager / port forwarding** | Developer cần shell hoặc mở 1 cổng (RDS, Redis) | Thấp, đủ cho thao tác | Miễn phí (chỉ trả VPC endpoint nếu không có NAT) | Không mở cổng nào, audit đầy đủ. **Lựa chọn mặc định** — xem [SSM](../04-ec2/05-ssm.md) |
| **Bastion host** (EC2 ở public subnet) | Đội quen SSH, tool cần SSH tunnel | Theo instance | Giá EC2 | Phải mở cổng 22, quản lý key, patch → hạn chế dùng |
| **Client VPN** | Nhiều developer cần vào nhiều dịch vụ private như đang ở trong VPC | Khoảng 10 Mbps/kết nối *(tham khảo)* | Theo giờ mỗi subnet association + mỗi kết nối | OpenVPN, auth bằng cert / SAML (Identity Center) / AD |
| **Verified Access** | Truy cập ứng dụng nội bộ (HTTP, và từ 02/2025 cả TCP/SSH/RDP) theo zero trust, không cần VPN client | Theo ứng dụng | Theo giờ mỗi endpoint + theo kết nối | Kiểm tra danh tính + trạng thái thiết bị mỗi request (cập nhật: 12/2026) |
| **Site-to-Site VPN** | Cả văn phòng / data center nối với VPC | 1.25 Gbps/tunnel (standard), tới **5 Gbps/tunnel** (large, chỉ khi gắn TGW / Cloud WAN, từ 11/2025) | Theo giờ mỗi kết nối + data out | IPsec qua Internet, dựng trong vài phút |
| **Direct Connect (DX)** | Data center cần băng thông lớn, độ trễ ổn định, dữ liệu nhiều | 50 Mbps – 100 Gbps | Theo giờ mỗi port + data out (rẻ hơn Internet) | Dựng mất **vài tuần** (cáp vật lý), **không mã hoá mặc định** |
| **DX + VPN backup** | Production cần sẵn sàng cao, chi phí vừa phải | DX là chính | DX + VPN | Mẫu kiến trúc rất hay gặp trong đề thi |

> 📝 **Thi:** "Cần kết nối **trong vài giờ / vài ngày**" → Site-to-Site VPN. "Băng thông ổn định, độ trễ thấp, lượng dữ liệu lớn" → Direct Connect. "Direct Connect và cần **mã hoá**" → **VPN chạy trên DX (public VIF / transit VIF)** hoặc **MACsec** (port 10/100 Gbps). "Kết nối dự phòng rẻ cho DX" → Site-to-Site VPN.

### Site-to-Site VPN

| Thành phần | Ý nghĩa |
|---|---|
| **Customer Gateway (CGW)** | Bản ghi trong AWS mô tả router phía bạn: IP public, ASN (nếu dùng BGP) |
| **Virtual Private Gateway (VGW)** | Đầu VPN phía AWS, gắn vào **1 VPC** |
| **Transit Gateway attachment** | Đầu VPN gắn vào **TGW** → một kết nối VPN dùng cho mọi VPC sau TGW, hỗ trợ ECMP, large tunnel |
| **2 tunnel** | Mỗi kết nối VPN luôn có 2 tunnel ở 2 thiết bị AWS khác nhau → cấu hình **cả hai** trên router để không mất kết nối khi AWS bảo trì |
| **Static vs BGP** | Static: tự khai báo dải on-prem. **BGP (dynamic)**: router tự quảng bá route, failover tự động giữa tunnel / giữa DX và VPN → nên dùng |
| **Accelerated VPN** | Đi vào mạng AWS qua edge location của Global Accelerator gần nhất → ổn định hơn khi văn phòng ở xa region. **Chỉ với TGW attachment**, không dùng chung với large tunnel |

```mermaid
flowchart LR
    subgraph Office[Văn phòng 192.168.0.0/16]
      R[Router<br/>IP tĩnh 203.0.113.10<br/>ASN 65000]
    end
    R ==>|Tunnel 1 IPsec + BGP| T1[AWS endpoint 1]
    R ==>|Tunnel 2 IPsec + BGP| T2[AWS endpoint 2]
    T1 --> TGW((Transit Gateway<br/>ASN 64512))
    T2 --> TGW
    TGW --> V1[VPC dev 10.10.0.0/16]
    TGW --> V2[VPC prd 10.30.0.0/16]
```

> ⚠️ **Cảnh báo:** Tunnel IPsec chỉ "up" khi có traffic hoặc khi router bật DPD/keepalive. Nếu chỉ cấu hình 1 tunnel, mỗi lần AWS bảo trì endpoint đó bạn sẽ mất kết nối vài phút.

### Client VPN

| Tuỳ chọn | Giải thích |
|---|---|
| **Xác thực** | **Mutual TLS** (cert client + root CA trong ACM) — đơn giản cho lab; **SAML 2.0** (IAM Identity Center, Okta, Entra ID) — nên dùng ở công ty để quản lý theo nhóm; **Active Directory** (AWS Managed Microsoft AD) |
| **Client CIDR** | Dải IP cấp cho máy người dùng, **/22 trở lên**, không trùng VPC / on-prem |
| **Target network association** | Subnet mà endpoint "cắm" vào; mỗi association tính tiền theo giờ; 2 subnet ở 2 AZ để sẵn sàng cao |
| **Authorization rule** | Ai (nhóm SAML / mọi người) được vào dải CIDR nào. Ví dụ: nhóm `dev` vào `10.10.0.0/16`, nhóm `ops` vào `10.0.0.0/8` |
| **Route table** | Đường đi cho các dải ngoài VPC chứa endpoint (VPC khác qua TGW, on-prem, Internet) |
| **Split tunnel** | Bật: chỉ traffic tới AWS đi qua VPN, Internet đi thẳng → nhanh và rẻ hơn. Tắt: mọi traffic qua VPN (khi cần kiểm soát / IP cố định ra ngoài) |

### Direct Connect

| Khái niệm | Ý nghĩa |
|---|---|
| **Dedicated connection** | Port vật lý riêng 1 / 10 / 100 Gbps tại DX location, đặt trực tiếp với AWS |
| **Hosted connection** | Qua **đối tác** DX, từ 50 Mbps tới 25 Gbps, dựng nhanh hơn |
| **Private VIF** | Vào VPC (qua VGW hoặc DX Gateway) |
| **Public VIF** | Vào endpoint public của AWS (S3, DynamoDB…) mà không qua Internet |
| **Transit VIF** | Vào **Transit Gateway** qua DX Gateway → một đường DX cho nhiều VPC / nhiều region |
| **DX Gateway** | Đối tượng toàn cầu, nối một DX tới VGW / TGW ở **nhiều region** |
| **LAG** | Gộp nhiều port cùng tốc độ thành một kết nối logic |
| **MACsec** | Mã hoá lớp 2 trên port 10 / 100 Gbps dedicated |

**Mô hình độ sẵn sàng** (theo [DX Resiliency Toolkit](https://docs.aws.amazon.com/directconnect/latest/UserGuide/resilency_toolkit.html)):

| Mô hình | Cấu trúc | Dùng khi |
|---|---|---|
| Development & test | 1 kết nối, 1 location | Không quan trọng |
| **High resiliency** | 2 kết nối ở **2 location** khác nhau | Production thông thường |
| **Maximum resiliency** | 4 kết nối: 2 thiết bị × 2 location | Hệ thống quan trọng, SLA cao |
| DX + VPN backup | 1 DX + Site-to-Site VPN | Ngân sách hạn chế |

### Transit Gateway: hub-spoke

Peering giữa N VPC cần N×(N−1)/2 kết nối và không transitive. Transit Gateway là **router trung tâm của region**: mỗi VPC / VPN / DX chỉ cần một attachment.

```mermaid
flowchart TB
    subgraph Accounts
      subgraph Dev[Account dev]
        VD[VPC dev<br/>10.10.0.0/16]
      end
      subgraph Prd[Account prd]
        VP[VPC prd<br/>10.30.0.0/16]
      end
      subgraph Net[Account network]
        TGW((Transit Gateway<br/>chia sẻ qua AWS RAM))
        VS[VPC shared-services<br/>10.0.0.0/16<br/>Resolver, CI runner]
        VI[VPC inspection<br/>Network Firewall<br/>appliance mode]
      end
    end
    VD --- TGW
    VP --- TGW
    VS --- TGW
    VI --- TGW
    TGW --- VPN[Site-to-Site VPN<br/>văn phòng]
    TGW --- DXG[DX Gateway<br/>transit VIF]
```

| Khái niệm | Ý nghĩa |
|---|---|
| **Attachment** | VPC, VPN, DX Gateway, TGW peering (khác region), Connect (SD-WAN) |
| **TGW route table** | Mỗi attachment được **associate** với đúng 1 route table (quyết định *nó gửi đi đâu*) và **propagate** route của nó vào một hay nhiều route table (quyết định *ai thấy nó*) |
| **Segmentation** | Ví dụ: route table `prd` chỉ thấy `shared` + `onprem`; route table `dev` thấy `dev` + `shared`; **dev không thấy prd** dù cùng TGW |
| **Appliance mode** | Bật trên attachment của VPC inspection để traffic đi và về qua **cùng một AZ** của firewall (tránh bị drop do bất đối xứng) |
| **Chia sẻ qua AWS RAM** | TGW nằm ở account network, chia sẻ cho cả Organization → các account khác tự tạo attachment |
| **TGW peering** | Nối TGW ở 2 region (route tĩnh) |
| **Cloud WAN** | Quản lý mạng toàn cầu nhiều region bằng policy, khi số region / site lớn |

> 💡 **Mẹo:** Tắt `default_route_table_association` / `propagation` khi tạo TGW và tự quản lý route table. Mặc định "mọi attachment thấy nhau" rất tiện cho lab nhưng là lỗ hổng phân tách môi trường ở công ty.

### DNS hybrid với Route 53 Resolver

| Endpoint | Hướng | Ví dụ |
|---|---|---|
| **Inbound endpoint** | On-prem → AWS | Máy ở văn phòng phân giải `db.internal.demo` (private hosted zone) — DNS server on-prem forward về IP của inbound endpoint |
| **Outbound endpoint + forwarding rule** | AWS → on-prem | EC2 / ECS phân giải `corp.local` — rule forward domain này tới DNS server on-prem |
| **Chia sẻ rule qua RAM** | Nhiều account | Đặt endpoint ở VPC shared, chia sẻ rule cho mọi VPC |

```mermaid
sequenceDiagram
    participant PC as Máy văn phòng
    participant OnDNS as DNS on-prem
    participant In as Resolver inbound endpoint<br/>(VPC shared)
    participant PHZ as Private hosted zone<br/>internal.demo
    PC->>OnDNS: db.internal.demo ?
    OnDNS->>In: conditional forward (qua VPN/DX)
    In->>PHZ: tra cứu
    PHZ-->>In: 10.30.21.15
    In-->>OnDNS: 10.30.21.15
    OnDNS-->>PC: 10.30.21.15
```

### Service-to-service giữa VPC / account: PrivateLink và VPC Lattice

Không phải lúc nào cũng cần nối cả mạng. Nếu chỉ cần **account A gọi một service của account B**:

| | **PrivateLink** (endpoint service) | **VPC Lattice** | Transit Gateway |
|---|---|---|---|
| Phạm vi | 1 service (NLB / GWLB phía sau) | Mạng ứng dụng nhiều service (HTTP/gRPC/TCP) | Toàn bộ mạng L3 |
| CIDR trùng nhau | ✅ Được | ✅ Được | ❌ Không |
| Chiều kết nối | Một chiều (consumer → provider) | Theo policy | Hai chiều |
| Auth | Security group, endpoint policy | **IAM auth policy** từng service | Security group, NACL |
| Dùng khi | Cung cấp API cho account / khách hàng khác (SaaS) | Microservice nhiều account, cần auth + routing L7 | Cần truy cập rộng, on-prem, inspection tập trung |

### Quy hoạch IP

Kết nối hybrid **không chịu được CIDR trùng nhau** (trừ PrivateLink / Lattice). Quy hoạch từ đầu:

```
10.0.0.0/8      — toàn bộ AWS của công ty
  10.0.0.0/16   — shared-services (ap-northeast-1)
  10.10.0.0/16  — dev
  10.20.0.0/16  — stg
  10.30.0.0/16  — prd
  10.100.0.0/14 — dự phòng region thứ hai
172.16.0.0/22   — Client VPN
192.168.0.0/16  — văn phòng / on-prem (đã có sẵn, không đụng)
```

**Amazon VPC IPAM** quản lý pool CIDR cho cả Organization: account tạo VPC sẽ được cấp CIDR tự động từ pool, không trùng, có báo cáo dải nào đang dùng. Free tier của IPAM đủ cho việc theo dõi trong 1 account; tier Advanced tính theo IP được quản lý *(cập nhật: 12/2026)*.

## Sơ đồ

Kiến trúc mục tiêu của lab: 2 VPC nối qua Transit Gateway, developer vào bằng Client VPN, văn phòng vào bằng Site-to-Site VPN (tuỳ chọn).

```mermaid
flowchart LR
    LAPTOP[Laptop developer<br/>AWS VPN Client] -->|mutual TLS<br/>172.16.0.0/22| CVPN[Client VPN endpoint<br/>associate subnet VPC shared]
    subgraph VS[VPC shared 10.0.0.0/16]
      CVPN
    end
    CVPN --> TGW((demo-tgw))
    OFFICE[Router văn phòng] -.Site-to-Site VPN<br/>BGP.-> TGW
    TGW --> VD[VPC dev 10.10.0.0/16<br/>EC2 test 10.10.x.x]
```

## Thực hành

> Lab dùng 2 VPC tạo nhanh bằng **"VPC and more"** ([chương VPC](../03-networking/01-vpc.md)): `demo-shared` 10.0.0.0/16 và `demo-dev` 10.10.0.0/16, **không cần NAT Gateway**. Trong `demo-dev` chạy một EC2 t3.micro ở private subnet, SG cho phép ICMP + 80 từ `10.0.0.0/8` và `172.16.0.0/22`.

### Bước 1 — Transit Gateway nối 2 VPC (Console)

1. **VPC → Transit gateways → Create transit gateway**
   - Name: `demo-tgw`, Amazon side ASN: `64512`
   - **Bỏ chọn** *Default route table association* và *Default route table propagation*
   - Giữ *DNS support*, *VPN ECMP support* → **Create**
2. **Transit gateway attachments → Create** (làm 2 lần cho `demo-shared` và `demo-dev`)
   - Attachment type: *VPC*, chọn VPC, chọn **1 subnet private mỗi AZ** (nên dùng subnet /28 riêng cho TGW)
3. **Transit gateway route tables → Create** `demo-tgw-rt-main`
   - Tab **Associations → Create association**: chọn cả 2 attachment
   - Tab **Propagations → Create propagation**: chọn cả 2 attachment
   - Tab **Routes** sẽ thấy `10.0.0.0/16` và `10.10.0.0/16`
4. **Route table của từng VPC** (private subnets): thêm route `10.0.0.0/8 → Transit Gateway demo-tgw`

CLI tương đương:

```bash
TGW_ID=$(aws ec2 create-transit-gateway --description demo-tgw \
  --options AmazonSideAsn=64512,DefaultRouteTableAssociation=disable,DefaultRouteTablePropagation=disable,DnsSupport=enable,VpnEcmpSupport=enable \
  --tag-specifications 'ResourceType=transit-gateway,Tags=[{Key=Name,Value=demo-tgw}]' \
  --query TransitGateway.TransitGatewayId --output text)
aws ec2 wait transit-gateway-available --transit-gateway-ids $TGW_ID 2>/dev/null || sleep 120

ATT_DEV=$(aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id $TGW_ID \
  --vpc-id $VPC_DEV --subnet-ids $DEV_SUBNET_A $DEV_SUBNET_C \
  --query TransitGatewayVpcAttachment.TransitGatewayAttachmentId --output text)
ATT_SHARED=$(aws ec2 create-transit-gateway-vpc-attachment --transit-gateway-id $TGW_ID \
  --vpc-id $VPC_SHARED --subnet-ids $SHARED_SUBNET_A $SHARED_SUBNET_C \
  --query TransitGatewayVpcAttachment.TransitGatewayAttachmentId --output text)

RT=$(aws ec2 create-transit-gateway-route-table --transit-gateway-id $TGW_ID \
  --query TransitGatewayRouteTable.TransitGatewayRouteTableId --output text)
for ATT in $ATT_DEV $ATT_SHARED; do
  aws ec2 associate-transit-gateway-route-table --transit-gateway-route-table-id $RT --transit-gateway-attachment-id $ATT
  aws ec2 enable-transit-gateway-route-table-propagation --transit-gateway-route-table-id $RT --transit-gateway-attachment-id $ATT
done

aws ec2 create-route --route-table-id $DEV_PRIVATE_RT    --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGW_ID
aws ec2 create-route --route-table-id $SHARED_PRIVATE_RT --destination-cidr-block 10.0.0.0/8 --transit-gateway-id $TGW_ID
```

> 📝 **Thi:** Hai VPC gắn TGW nhưng không ping được nhau → kiểm tra theo thứ tự: **TGW route table** (association + propagation) → **route table của subnet** có route tới TGW → **security group / NACL** phía đích.

### Bước 2 — Client VPN với mutual TLS

**2.1. Tạo certificate** bằng `easy-rsa` (theo [hướng dẫn chính thức](https://docs.aws.amazon.com/vpn/latest/clientvpn-admin/mutual.html)):

```bash
git clone https://github.com/OpenVPN/easy-rsa.git && cd easy-rsa/easyrsa3
./easyrsa init-pki
./easyrsa build-ca nopass                       # Common Name: demo-vpn-ca
./easyrsa --san=DNS:server build-server-full server nopass
./easyrsa build-client-full dev1.demo.local nopass

mkdir -p ~/demo-vpn && cp pki/ca.crt pki/issued/server.crt pki/private/server.key \
  pki/issued/dev1.demo.local.crt pki/private/dev1.demo.local.key ~/demo-vpn/
cd ~/demo-vpn

# Import vào ACM (cùng region với Client VPN)
SERVER_CERT_ARN=$(aws acm import-certificate --certificate fileb://server.crt \
  --private-key fileb://server.key --certificate-chain fileb://ca.crt \
  --query CertificateArn --output text)
# Root CA cho client: dùng chung CA → có thể dùng luôn SERVER_CERT_ARN làm root chain,
# hoặc import riêng cert client để tách biệt
CLIENT_CA_ARN=$(aws acm import-certificate --certificate fileb://dev1.demo.local.crt \
  --private-key fileb://dev1.demo.local.key --certificate-chain fileb://ca.crt \
  --query CertificateArn --output text)
```

> ⚠️ **Cảnh báo:** Thư mục `pki/` chứa private key của CA. Không commit lên Git; ở công ty nên dùng **SAML (IAM Identity Center)** thay vì tự phát cert cho từng người.

**2.2. Tạo endpoint (Console):** **VPC → Client VPN endpoints → Create**

| Trường | Giá trị |
|---|---|
| Name | `demo-client-vpn` |
| Client IPv4 CIDR | `172.16.0.0/22` |
| Server certificate ARN | `SERVER_CERT_ARN` |
| Authentication | *Use mutual authentication* → Client certificate ARN = `CLIENT_CA_ARN` |
| Connection logging | Bật, log group `/demo/client-vpn` |
| Split-tunnel | **Bật** |
| VPC / Security group | `demo-shared`, SG mới `demo-client-vpn-sg` (egress all) |
| Transport | UDP, port 443 |

Sau khi tạo:

1. **Target network associations → Associate** → chọn 1 private subnet của `demo-shared` (thêm subnet AZ thứ hai nếu cần HA). Chờ trạng thái **Available** (5–10 phút).
2. **Authorization rules → Add** → Destination `10.0.0.0/8`, *Allow access to all users*.
3. **Route table → Create route** → Destination `10.10.0.0/16`, subnet = subnet vừa associate (route cho VPC `demo-shared` được tạo tự động; dải `demo-dev` phải thêm tay và sẽ đi tiếp qua TGW).

**2.3. Kết nối từ laptop:**

```bash
aws ec2 export-client-vpn-client-configuration --client-vpn-endpoint-id $CVPN_ID \
  --output text > demo-vpn.ovpn

# Thêm cert + key của client vào cuối file
{
  echo "<cert>"; cat dev1.demo.local.crt; echo "</cert>"
  echo "<key>";  cat dev1.demo.local.key; echo "</key>"
} >> demo-vpn.ovpn
```

Mở **AWS VPN Client** (hoặc OpenVPN Connect) → *File → Manage Profiles → Add* → chọn `demo-vpn.ovpn` → **Connect**.

### Bước 3 — (Tuỳ chọn) Site-to-Site VPN tới văn phòng

Cần router có IP public tĩnh hỗ trợ IPsec (Yamaha RTX, Cisco, FortiGate, pfSense, strongSwan…).

1. **VPC → Customer gateways → Create**: IP `203.0.113.10`, BGP ASN `65000`.
2. **Site-to-Site VPN connections → Create**: Target gateway type *Transit gateway* → `demo-tgw`, Customer gateway vừa tạo, Routing *Dynamic (requires BGP)*. Tunnel bandwidth: *Standard* (hoặc *Large* nếu cần tới 5 Gbps).
3. **Download configuration** → chọn đúng hãng router → áp dụng cho **cả 2 tunnel**.
4. TGW route table: associate + propagate attachment VPN → dải `192.168.0.0/16` sẽ xuất hiện sau khi BGP lên.
5. Thêm `192.168.0.0/16 → TGW` vào route table các VPC, mở SG cho dải văn phòng.

### Terraform

Đoạn dưới gom cả 3 bước (TGW + attachment + route, Site-to-Site VPN qua BGP, Client VPN mutual TLS). Đã chạy `terraform validate` với AWS provider v6.

```hcl
variable "vpcs" {
  description = "tên => { vpc_id, subnet_ids (1 subnet/AZ), route_table_ids, cidr }"
  type = map(object({
    vpc_id          = string
    subnet_ids      = list(string)
    route_table_ids = list(string)
    cidr            = string
  }))
}

# ---------- Transit Gateway ----------
resource "aws_ec2_transit_gateway" "this" {
  description                     = "demo hub"
  amazon_side_asn                 = 64512
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"
  dns_support                     = "enable"
  vpn_ecmp_support                = "enable"
  tags                            = { Name = "demo-tgw" }
}

resource "aws_ec2_transit_gateway_vpc_attachment" "this" {
  for_each           = var.vpcs
  transit_gateway_id = aws_ec2_transit_gateway.this.id
  vpc_id             = each.value.vpc_id
  subnet_ids         = each.value.subnet_ids

  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false
  tags                                            = { Name = "demo-tgw-${each.key}" }
}

resource "aws_ec2_transit_gateway_route_table" "main" {
  transit_gateway_id = aws_ec2_transit_gateway.this.id
  tags               = { Name = "demo-tgw-rt-main" }
}

resource "aws_ec2_transit_gateway_route_table_association" "vpc" {
  for_each                       = aws_ec2_transit_gateway_vpc_attachment.this
  transit_gateway_attachment_id  = each.value.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.main.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "vpc" {
  for_each                       = aws_ec2_transit_gateway_vpc_attachment.this
  transit_gateway_attachment_id  = each.value.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.main.id
}

locals {
  vpc_routes = merge([
    for name, v in var.vpcs : {
      for pair in setproduct(v.route_table_ids, ["10.0.0.0/8", var.onprem_cidr]) :
      "${name}|${pair[0]}|${pair[1]}" => { rt = pair[0], cidr = pair[1] }
    }
  ]...)
}

resource "aws_route" "to_tgw" {
  for_each               = local.vpc_routes
  route_table_id         = each.value.rt
  destination_cidr_block = each.value.cidr
  transit_gateway_id     = aws_ec2_transit_gateway.this.id
  depends_on             = [aws_ec2_transit_gateway_vpc_attachment.this]
}

# ---------- Site-to-Site VPN (BGP) ----------
resource "aws_customer_gateway" "office" {
  bgp_asn    = 65000
  ip_address = var.office_public_ip
  type       = "ipsec.1"
  tags       = { Name = "demo-office-cgw" }
}

resource "aws_vpn_connection" "office" {
  customer_gateway_id = aws_customer_gateway.office.id
  transit_gateway_id  = aws_ec2_transit_gateway.this.id
  type                = "ipsec.1"
  static_routes_only  = false
  tags                = { Name = "demo-office-vpn" }
}

resource "aws_ec2_transit_gateway_route_table_association" "vpn" {
  transit_gateway_attachment_id  = aws_vpn_connection.office.transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.main.id
}

resource "aws_ec2_transit_gateway_route_table_propagation" "vpn" {
  transit_gateway_attachment_id  = aws_vpn_connection.office.transit_gateway_attachment_id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.main.id
}

# ---------- Client VPN ----------
resource "aws_ec2_client_vpn_endpoint" "this" {
  description            = "demo-client-vpn"
  server_certificate_arn = var.server_certificate_arn
  client_cidr_block      = "172.16.0.0/22"
  split_tunnel           = true
  transport_protocol     = "udp"
  vpc_id                 = var.vpcs[var.client_vpn_vpc].vpc_id
  security_group_ids     = [aws_security_group.client_vpn.id]
  session_timeout_hours  = 12

  authentication_options {
    type                       = "certificate-authentication"
    root_certificate_chain_arn = var.client_root_ca_arn
  }

  connection_log_options {
    enabled              = true
    cloudwatch_log_group = aws_cloudwatch_log_group.client_vpn.name
  }
}

resource "aws_ec2_client_vpn_network_association" "this" {
  for_each               = toset(var.vpcs[var.client_vpn_vpc].subnet_ids)
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this.id
  subnet_id              = each.value
}

resource "aws_ec2_client_vpn_authorization_rule" "all_private" {
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this.id
  target_network_cidr    = "10.0.0.0/8"
  authorize_all_groups   = true
}

resource "aws_ec2_client_vpn_route" "via_tgw" {
  for_each               = aws_ec2_client_vpn_network_association.this
  client_vpn_endpoint_id = aws_ec2_client_vpn_endpoint.this.id
  destination_cidr_block = "10.0.0.0/8"
  target_vpc_subnet_id   = each.value.subnet_id
}
```

(Bản đầy đủ có thêm `variable` cho `onprem_cidr`, `office_public_ip`, `server_certificate_arn`, `client_root_ca_arn`, `client_vpn_vpc`, security group và log group.)

Khi dùng **SAML** thay cho cert, đổi khối `authentication_options`:

```hcl
authentication_options {
  type                           = "federated-authentication"
  saml_provider_arn              = aws_iam_saml_provider.identity_center.arn
  self_service_saml_provider_arn = aws_iam_saml_provider.identity_center.arn
}
```

và dùng `access_group_id` (ID nhóm trong IdP) thay cho `authorize_all_groups` ở authorization rule.

## Kiểm tra kết quả

```bash
# 1. TGW: attachment available, route table có đủ CIDR
aws ec2 describe-transit-gateway-attachments --filters Name=transit-gateway-id,Values=$TGW_ID \
  --query 'TransitGatewayAttachments[].[ResourceType,ResourceId,State]' --output table
aws ec2 search-transit-gateway-routes --transit-gateway-route-table-id $RT \
  --filters Name=state,Values=active --query 'Routes[].[DestinationCidrBlock,Type]' --output table

# 2. Client VPN: kết nối đang active
aws ec2 describe-client-vpn-connections --client-vpn-endpoint-id $CVPN_ID \
  --query 'Connections[].[CommonName,ClientIp,Status.Code]' --output table

# 3. Từ laptop (đã connect VPN): vào được EC2 ở VPC dev qua TGW
ping -c 3 10.10.x.x
curl -s http://10.10.x.x/

# 4. Site-to-Site VPN: trạng thái 2 tunnel và số route BGP nhận được
aws ec2 describe-vpn-connections --vpn-connection-ids $VPN_ID \
  --query 'VpnConnections[].VgwTelemetry[].[OutsideIpAddress,Status,AcceptedRouteCount]' --output table
```

Không vào được? Dùng **VPC Reachability Analyzer** (VPC → Network Manager → Reachability Analyzer): chọn nguồn là Client VPN ENI / TGW attachment, đích là ENI của EC2 → công cụ chỉ ra chặng bị chặn (route thiếu, SG, NACL).

## Dọn dẹp tài nguyên

Xoá theo thứ tự (ngược với lúc tạo):

```bash
# Client VPN: route → authorization → association → endpoint
aws ec2 disassociate-client-vpn-target-network --client-vpn-endpoint-id $CVPN_ID --association-id $ASSOC_ID
aws ec2 delete-client-vpn-endpoint --client-vpn-endpoint-id $CVPN_ID

# Site-to-Site VPN
aws ec2 delete-vpn-connection --vpn-connection-id $VPN_ID
aws ec2 delete-customer-gateway --customer-gateway-id $CGW_ID

# TGW: route trong VPC → attachment → route table → TGW
aws ec2 delete-route --route-table-id $DEV_PRIVATE_RT --destination-cidr-block 10.0.0.0/8
aws ec2 delete-route --route-table-id $SHARED_PRIVATE_RT --destination-cidr-block 10.0.0.0/8
aws ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id $ATT_DEV
aws ec2 delete-transit-gateway-vpc-attachment --transit-gateway-attachment-id $ATT_SHARED
# chờ attachment ở trạng thái deleted rồi:
aws ec2 delete-transit-gateway-route-table --transit-gateway-route-table-id $RT
aws ec2 delete-transit-gateway --transit-gateway-id $TGW_ID

# Certificate trong ACM, EC2 test, 2 VPC
aws acm delete-certificate --certificate-arn $SERVER_CERT_ARN
aws acm delete-certificate --certificate-arn $CLIENT_CA_ARN
```

Với Terraform: `terraform destroy`. Kiểm tra lại **VPC → Client VPN endpoints** và **Transit gateway attachments** không còn gì, vì đây là các khoản tính theo giờ dễ quên nhất.

## Ghi nhớ cho kỳ thi

- **Site-to-Site VPN**: dựng nhanh, qua Internet, mã hoá IPsec, **2 tunnel**; gắn **TGW** để dùng ECMP, accelerated VPN, large tunnel 5 Gbps.
- **Direct Connect**: băng thông ổn định, mất vài tuần để có, **không mã hoá mặc định** → VPN over DX hoặc MACsec. Dự phòng rẻ = VPN; HA cao = 2 location.
- **Private VIF** → VPC; **Public VIF** → dịch vụ public của AWS; **Transit VIF** → TGW qua DX Gateway. **DX Gateway** nối nhiều region.
- **Transit Gateway**: transitive, hub-spoke, route table để **phân tách môi trường**, chia sẻ qua **AWS RAM**, **appliance mode** cho firewall.
- **Client VPN**: người dùng từ xa; auth **mutual TLS / SAML / AD**; **authorization rule** + **route** đều phải có; **split tunnel** giảm traffic.
- DNS hybrid: **Resolver inbound** (on-prem hỏi AWS), **outbound + rule** (AWS hỏi on-prem).
- CIDR trùng nhau mà vẫn cần gọi service → **PrivateLink** hoặc **VPC Lattice**.
- Quy hoạch IP cho cả Organization → **VPC IPAM**.

## Câu hỏi ôn tập

**1.** Công ty cần nối data center với VPC **trong vòng 1 tuần** cho dự án migration, về lâu dài cần băng thông 10 Gbps ổn định. Phương án nào?

<details><summary>Đáp án</summary>

Dựng **Site-to-Site VPN** ngay (vài giờ), song song đặt **Direct Connect** 10 Gbps (vài tuần). Khi DX xong, giữ VPN làm **đường dự phòng**, BGP tự failover.
</details>

**2.** Dữ liệu đi qua Direct Connect phải được mã hoá theo quy định bảo mật. Cách nào?

<details><summary>Đáp án</summary>

Chạy **Site-to-Site VPN trên Direct Connect** (qua public VIF hoặc transit VIF), hoặc bật **MACsec** nếu dùng dedicated connection 10/100 Gbps. DX bản thân không mã hoá.
</details>

**3.** 20 VPC ở 5 account cần nói chuyện với nhau và với văn phòng; dev không được thấy prd. Thiết kế nào ít vận hành nhất?

<details><summary>Đáp án</summary>

Một **Transit Gateway** ở account network, **chia sẻ qua AWS RAM**; VPN văn phòng gắn vào TGW; dùng **nhiều TGW route table** (dev, prd, shared) với association/propagation tách biệt. Peering full-mesh cần 190 kết nối và không transitive.
</details>

**4.** Developer đã connect Client VPN, ping được EC2 trong VPC chứa endpoint nhưng không vào được VPC khác nối qua TGW. Thiếu gì?

<details><summary>Đáp án</summary>

Thiếu **route** trong Client VPN route table cho CIDR VPC kia (target = subnet đã associate) và/hoặc **authorization rule** cho CIDR đó. Ngoài ra kiểm tra route trả về: VPC đích phải có route `172.16.0.0/22` (hoặc dải tổng) về TGW, và SG đích cho phép dải Client VPN.
</details>

**5.** Firewall tập trung trong VPC inspection nối TGW bị drop gói khi traffic đi qua nhiều AZ. Cấu hình nào khắc phục?

<details><summary>Đáp án</summary>

Bật **appliance mode** trên TGW attachment của VPC inspection để luồng đi và về được giữ ở cùng một AZ (đối xứng).
</details>

**6.** Máy ở văn phòng cần phân giải tên trong private hosted zone `internal.demo` của AWS. Dùng gì?

<details><summary>Đáp án</summary>

**Route 53 Resolver inbound endpoint** trong VPC, và cấu hình DNS server on-prem **conditional forward** `internal.demo` tới IP của inbound endpoint (đi qua VPN / DX).
</details>

**7.** Account SaaS muốn cho 200 khách hàng gọi API private của mình; nhiều khách hàng dùng cùng CIDR 10.0.0.0/16. Chọn gì?

<details><summary>Đáp án</summary>

**AWS PrivateLink** (endpoint service phía sau NLB). Khách hàng tạo interface endpoint trong VPC của họ; CIDR trùng không ảnh hưởng, kết nối một chiều.
</details>

**8.** Văn phòng ở châu Âu kết nối VPN tới VPC Tokyo, độ trễ và jitter cao do đi qua Internet công cộng đường dài. Cải thiện nhanh nhất?

<details><summary>Đáp án</summary>

Dùng **Accelerated Site-to-Site VPN** (gắn Transit Gateway): traffic vào mạng AWS tại edge location gần văn phòng rồi đi trên backbone AWS tới Tokyo.
</details>
