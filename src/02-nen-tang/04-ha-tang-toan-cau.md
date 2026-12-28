# Region, AZ & hạ tầng toàn cầu

> **Mục tiêu:**
> - Hiểu Region, Availability Zone, Local Zone, Wavelength, Outposts, Edge Location
> - Biết chọn region theo độ trễ, giá, pháp lý và dịch vụ có sẵn
> - Phân biệt dịch vụ global / regional / zonal
> - Nắm mô hình trách nhiệm chung (Shared Responsibility Model)
>
> **Liên quan chứng chỉ:** CLF (nặng), SAA
> **Chi phí lab:** 0 USD

## Khái niệm

| Khái niệm | Là gì | Ví dụ |
|---|---|---|
| **Region** | Một vùng địa lý độc lập, gồm ≥ 3 AZ (với region mới) | `ap-northeast-1` (Tokyo), `ap-southeast-1` (Singapore) |
| **Availability Zone (AZ)** | 1 hoặc nhiều data center có nguồn điện, mạng, làm mát riêng; cách nhau đủ xa để tránh thảm hoạ chung, nhưng nối với nhau bằng đường mạng độ trễ thấp (< ~2 ms) | `ap-northeast-1a`, `1c`, `1d` |
| **AZ ID** | ID vật lý cố định của AZ. Tên `1a` ở account bạn có thể khác `1a` ở account khác | `apne1-az4` |
| **Local Zone** | Mở rộng của region đặt gần đô thị lớn, cho độ trễ một chữ số ms | `us-west-2-lax-1a` (Los Angeles), `ap-northeast-1-tpe-1a` (Taipei, thuộc region Tokyo). Danh sách hiện hành: <https://aws.amazon.com/about-aws/global-infrastructure/localzones/locations/> |
| **Wavelength Zone** | Hạ tầng AWS đặt trong mạng 5G của nhà mạng | KDDI (Nhật), Verizon (Mỹ) |
| **AWS Outposts** | Rack phần cứng AWS đặt tại data center của bạn | Nhà máy cần xử lý tại chỗ |
| **Edge Location / PoP** | Điểm hiện diện cho CloudFront, Route 53, Global Accelerator, Shield; số lượng hàng trăm | Hà Nội, TP.HCM, Tokyo, Osaka… |
| **Regional Edge Cache** | Cache tầng giữa của CloudFront, lớn hơn edge location | — |

> 💡 **Mẹo:** Dùng **AZ ID** (không phải tên AZ) khi phối hợp giữa nhiều account, ví dụ khi chia sẻ subnet qua RAM hoặc đặt tài nguyên cùng AZ vật lý để giảm phí data transfer.

```bash
aws ec2 describe-availability-zones --region ap-northeast-1 \
  --query 'AvailabilityZones[].{Name:ZoneName,Id:ZoneId,State:State}' --output table
# Name             Id          State
# ap-northeast-1a  apne1-az4   available
# ap-northeast-1c  apne1-az1   available
# ap-northeast-1d  apne1-az2   available
```

### Phạm vi của dịch vụ

| Phạm vi | Dịch vụ tiêu biểu | Hệ quả |
|---|---|---|
| **Global** | IAM, Route 53, CloudFront, WAF (cho CloudFront), Organizations, Global Accelerator | Không chọn region (Console hiển thị *Global*) |
| **Regional** | S3 (bucket ở 1 region, tên global), VPC, Lambda, DynamoDB, SQS, ECS, ECR, ALB, RDS (cluster) | Dữ liệu không rời region trừ khi bạn cấu hình replication |
| **Zonal** | EC2 instance, EBS volume, subnet, NAT Gateway (zonal mode), RDS instance đơn | AZ chết → tài nguyên chết. Phải tự thiết kế Multi-AZ |

> 📝 **Thi:** EBS volume chỉ gắn được vào EC2 **cùng AZ**. Muốn chuyển AZ/region: tạo **snapshot** (lưu ở S3, phạm vi region) → copy snapshot sang region khác nếu cần → tạo volume mới.

### Chọn region như thế nào

| Tiêu chí | Câu hỏi | Ghi chú |
|---|---|---|
| **Compliance / pháp lý** | Dữ liệu có bắt buộc lưu trong nước? | Thường là tiêu chí **số 1**. Ví dụ dữ liệu cá nhân Nhật → `ap-northeast-1`/`3` |
| **Latency** | Người dùng ở đâu? | VN → Singapore (~30–50 ms), Tokyo (~60–90 ms). Đo tại <https://www.awsspeedtest.com/latency> hoặc <https://cloudpingtest.com/aws> |
| **Service availability** | Dịch vụ/instance type cần dùng đã có ở region chưa? | Tính năng mới thường ra ở `us-east-1` trước. Xem *AWS Regional Services List* |
| **Pricing** | Giá có chênh lệch? | `us-east-1` thường rẻ nhất; Tokyo/São Paulo đắt hơn ~10–30% |

Ví dụ giá EC2 On-Demand `t3.micro` Linux (cập nhật: 12/2026, tham khảo):

| Region | USD/giờ |
|---|---|
| us-east-1 (N. Virginia) | 0.0104 |
| ap-southeast-1 (Singapore) | 0.0132 |
| ap-northeast-1 (Tokyo) | 0.0136 |

### Mô hình trách nhiệm chung

```mermaid
flowchart TB
    subgraph KH["KHÁCH HÀNG — bảo mật TRONG cloud (security IN the cloud)"]
        direction TB
        K1[Dữ liệu khách hàng]
        K2[IAM: user, role, policy, MFA]
        K3[Ứng dụng, cấu hình, patch OS khách trên EC2]
        K4[Security Group, NACL, firewall]
        K5[Mã hoá phía client / server, quản lý key]
    end
    subgraph AWS["AWS — bảo mật CỦA cloud (security OF the cloud)"]
        direction TB
        A1[Phần mềm: compute, storage, database, networking]
        A2[Hypervisor, hạ tầng ảo hoá]
        A3[Phần cứng, data center, an ninh vật lý]
        A4[Region, AZ, Edge Location]
    end
    KH --- AWS
```

Ranh giới dịch chuyển theo loại dịch vụ:

| Bạn chịu trách nhiệm | EC2 (IaaS) | RDS / ECS Fargate (managed) | Lambda / S3 / DynamoDB (serverless) |
|---|---|---|---|
| Patch hệ điều hành | ✅ Bạn | ❌ AWS | ❌ AWS |
| Patch DB engine | ✅ (nếu tự cài) | ❌ AWS (bạn chọn cửa sổ bảo trì) | — |
| Cấu hình network (SG) | ✅ | ✅ | Một phần |
| Code & dữ liệu | ✅ | ✅ | ✅ |
| IAM, mã hoá dữ liệu | ✅ | ✅ | ✅ |

**Shared controls** (cả hai cùng làm, mỗi bên một tầng): patch management, configuration management, awareness & training.

## Sơ đồ

```mermaid
flowchart LR
    U[Người dùng<br/>Việt Nam] -->|DNS| R53[Route 53<br/>Global]
    U -->|HTTPS| EDGE[CloudFront<br/>Edge Location HCM/HN]
    EDGE --> REC[Regional Edge Cache]
    REC --> ORIGIN
    subgraph REGION["Region ap-northeast-1 (Tokyo)"]
        ORIGIN[ALB<br/>Regional]
        subgraph AZA[AZ 1a]
            EC2A[EC2 / ECS task]
            RDSA[(RDS primary)]
        end
        subgraph AZC[AZ 1c]
            EC2C[EC2 / ECS task]
            RDSC[(RDS standby)]
        end
        ORIGIN --> EC2A & EC2C
        RDSA -. sync replication .-> RDSC
    end
```

## Thực hành

### Xem danh sách region và opt-in

Một số region mới (Hong Kong, Jakarta, Melbourne, Hyderabad, Bahrain, Cape Town, Milan, Malaysia, Thailand, Taipei…) là **opt-in**: phải bật trước khi dùng.

**Console:** menu account → **Account** → mục **AWS Regions** → chọn region → **Enable**.

```bash
aws account list-regions --region-opt-status-contains ENABLED ENABLED_BY_DEFAULT \
  --query 'Regions[].RegionName' --output text

aws ec2 describe-regions --all-regions \
  --query 'Regions[].{Name:RegionName,Opt:OptInStatus}' --output table
```

### Kiểm tra instance type có ở AZ nào

```bash
aws ec2 describe-instance-type-offerings \
  --location-type availability-zone \
  --filters Name=instance-type,Values=t4g.micro,m7g.large \
  --region ap-northeast-1 \
  --query 'InstanceTypeOfferings[].[InstanceType,Location]' --output table
```

### Liệt kê dịch vụ có ở region (qua SSM public parameter)

```bash
aws ssm get-parameters-by-path \
  --path /aws/service/global-infrastructure/regions/ap-northeast-1/services \
  --query 'Parameters[].Value' --output text | tr '\t' '\n' | sort | head -50
```

## Kiểm tra kết quả

- Bạn biết account mình có những AZ nào ở Tokyo và AZ ID tương ứng.
- Bạn trả lời được: nếu app phục vụ người dùng Việt Nam, không có ràng buộc pháp lý → chọn `ap-southeast-1` (latency) hay `us-east-1` (giá)? → thường là Singapore + CloudFront.

## Dọn dẹp tài nguyên

Không tạo tài nguyên.

## Ghi nhớ cho kỳ thi

- **High availability** = triển khai **≥ 2 AZ**. **Disaster recovery** khu vực = **nhiều region**.
- Region được chọn dựa trên: **compliance → latency → dịch vụ có sẵn → giá**.
- **Edge location** phục vụ CloudFront, Route 53, Shield, WAF, Global Accelerator, Lambda@Edge / CloudFront Functions.
- **Global Accelerator**: 2 anycast IP tĩnh, đi đường backbone AWS đến endpoint regional (ALB/NLB/EC2) — hợp TCP/UDP, game, failover nhanh. **CloudFront**: cache nội dung HTTP(S).
- **Local Zones** = độ trễ cực thấp gần người dùng; **Wavelength** = 5G; **Outposts** = on-premises.
- Shared Responsibility: AWS lo *of* the cloud (vật lý, hypervisor), khách hàng lo *in* the cloud (dữ liệu, IAM, patch OS trên EC2, SG). Với dịch vụ managed, AWS lo thêm OS/patch.

## Câu hỏi ôn tập

**1.** Ứng dụng phải chịu được sự cố mất một data center. Thiết kế tối thiểu?

<details><summary>Đáp án</summary>

Triển khai trên **nhiều Availability Zone** (ví dụ ASG/ECS service trải 2–3 AZ sau ALB, RDS Multi-AZ). Không cần multi-region cho yêu cầu này.
</details>

**2.** Theo Shared Responsibility Model, ai chịu trách nhiệm patch hệ điều hành của RDS MySQL?

<details><summary>Đáp án</summary>

**AWS** (RDS là managed service). Khách hàng chọn maintenance window, cấu hình SG, quản lý user DB và dữ liệu.
</details>

**3.** Công ty cần chạy workload xử lý dữ liệu tại nhà máy (không được rời khỏi cơ sở) nhưng muốn dùng cùng API AWS. Chọn gì?

<details><summary>Đáp án</summary>

**AWS Outposts.**
</details>

**4.** Dịch vụ nào **không** phải regional: Amazon VPC, AWS IAM, Amazon SQS, AWS Lambda?

<details><summary>Đáp án</summary>

**AWS IAM** (global).
</details>
