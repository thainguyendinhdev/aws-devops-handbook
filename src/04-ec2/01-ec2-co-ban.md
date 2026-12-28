# EC2 cơ bản

> **Mục tiêu:**
> - Đọc được tên instance type (`t3.micro`, `m7g.large`, `c7i.2xlarge`) và chọn đúng loại cho workload
> - Phân biệt các cách mua: On-Demand, Savings Plans, Reserved Instances, Spot
> - Hiểu các thành phần đi kèm một instance: AMI, EBS, Key Pair, Security Group, Elastic IP, IMDS
> - Biết khi nào dùng Placement Group và Graviton
>
> **Liên quan chứng chỉ:** CLF, SAA, SOA, DVA
> **Chi phí lab:** Free Tier (`t3.micro` / `t2.micro` tuỳ region) hoặc ~0.014 USD/giờ

## Khái niệm

**EC2 (Elastic Compute Cloud)** là dịch vụ cho thuê máy ảo (gọi là *instance*). Bạn chọn cấu hình CPU/RAM, hệ điều hành, ổ đĩa, mạng — AWS lo phần cứng, điện, data center.

### Các thành phần của một EC2 instance

```mermaid
flowchart LR
    subgraph VPC["VPC / Subnet (trong 1 AZ)"]
        direction TB
        ENI["ENI<br/>(card mạng ảo)<br/>Private IP + Public IP"]
        I["EC2 Instance<br/>t3.micro"]
        SG["Security Group<br/>(firewall stateful)"]
        ENI --- I
        SG -.bảo vệ.- ENI
    end
    AMI["AMI<br/>(image OS: Amazon Linux 2023)"] -->|khởi tạo từ| I
    EBS["EBS volume gp3<br/>(ổ root /dev/xvda)"] ---|gắn vào| I
    KP["Key Pair<br/>(SSH public key)"] -->|inject lúc boot| I
    ROLE["IAM Role<br/>(Instance Profile)"] -->|credentials tạm thời| I
    IMDS["IMDS 169.254.169.254<br/>(metadata, credentials)"] --- I
    EIP["Elastic IP<br/>(IP public cố định)"] -.tuỳ chọn.- ENI
```

| Thành phần | Là gì | Ghi chú |
|---|---|---|
| **AMI** (Amazon Machine Image) | Template chứa OS + phần mềm | Theo region. Amazon Linux 2023 (AL2023), Ubuntu, Windows, hoặc AMI tự tạo |
| **Instance type** | Cấu hình CPU / RAM / mạng | Đổi được khi instance ở trạng thái *stopped* |
| **EBS volume** | Ổ đĩa mạng gắn vào instance | Root volume mặc định bị xoá khi *terminate* (`DeleteOnTermination=true`) |
| **Instance store** | Ổ NVMe gắn vật lý trên host | Rất nhanh nhưng **mất dữ liệu khi stop/terminate** |
| **Key Pair** | Cặp khoá SSH | AWS chỉ giữ public key; private key tải về **một lần duy nhất** |
| **Security Group** | Firewall cấp ENI, stateful, chỉ có rule *allow* | Chi tiết ở [Security Group & NACL](../03-networking/02-security-group-nacl.md) |
| **IAM Role / Instance Profile** | Quyền cho app trên instance gọi AWS API | **Không bao giờ** để access key trong instance |
| **User Data** | Script chạy lần đầu khi boot (root) | Dùng để cài đặt tự động — xem [chương 3](03-ami-launch-template.md) |
| **Elastic IP** | IPv4 public tĩnh | Từ 02/2024 AWS tính phí **mọi** IPv4 public (~0.005 USD/giờ), kể cả đang gắn |

### Đọc tên instance type

```
  m  7  g  d  .  2xlarge
  │  │  │  │      └── Size: nano < micro < small < medium < large < xlarge < 2xlarge < … < metal
  │  │  │  └── Thuộc tính thêm: d = có NVMe instance store, n = mạng mạnh, e = thêm RAM/storage
  │  │  └── Bộ xử lý: g = Graviton (ARM), a = AMD, i = Intel (không có = Intel đời cũ)
  │  └── Thế hệ (generation): số càng lớn càng mới, thường rẻ hơn / nhanh hơn
  └── Family (họ): m = general purpose
```

| Family | Nhóm | Dùng cho | Ví dụ |
|---|---|---|---|
| `t` (t3, t4g) | General purpose — **burstable** | Web nhỏ, dev/test, traffic thấp nhưng có lúc tăng đột biến | `t3.micro`, `t4g.small` |
| `m` (m7i, m7g, m8g) | General purpose | App server, backend cân bằng CPU/RAM (1 vCPU : 4 GiB) | `m7g.large` |
| `c` (c7i, c7g) | Compute optimized | Batch xử lý CPU, encode video, game server (1 : 2) | `c7g.xlarge` |
| `r`, `x` | Memory optimized | DB in-memory, cache, phân tích dữ liệu lớn (1 : 8 trở lên) | `r7g.2xlarge` |
| `i`, `d` | Storage optimized | NoSQL, data warehouse cần IOPS cục bộ cực cao | `i4i.large` |
| `p`, `g`, `inf`, `trn` | Accelerated | GPU training / inference ML, đồ hoạ | `g5.xlarge` |

> 💡 **Mẹo:** Instance `t` dùng **CPU credit**. Khi chạy dưới baseline (ví dụ `t3.micro` baseline 10%) thì tích credit, vượt baseline thì tiêu credit. Ở chế độ `unlimited` (mặc định cho t3/t4g) nếu hết credit bạn bị **tính thêm tiền** chứ không bị bóp CPU. Web có CPU cao liên tục → chọn `m` hoặc `c`.

### Graviton (ARM)

Graviton là chip ARM do AWS tự thiết kế (chữ `g` trong tên: `t4g`, `m7g`, `c8g`…). Giá rẻ hơn khoảng 20% và hiệu năng/giá tốt hơn tới ~40% so với x86 cùng thế hệ.

- Phần lớn ngôn ngữ thông dịch (Node.js, Python, PHP, Java) chạy được ngay.
- Docker image phải build cho `linux/arm64` (hoặc multi-arch). Xem [Docker cho người làm AWS](../06-ecs/01-docker.md).
- RDS, ElastiCache, Lambda, Fargate đều có tuỳ chọn Graviton.

### Cách mua (Purchasing options)

| Cách mua | Giảm giá so với On-Demand | Cam kết | Khi nào dùng |
|---|---|---|---|
| **On-Demand** | 0% | Không | Dev/test, workload ngắn hạn, chưa biết nhu cầu |
| **Savings Plans** (Compute / EC2 Instance) | tới ~66% (Compute) / ~72% (EC2 Instance) | 1 hoặc 3 năm, cam kết **USD/giờ** | Workload ổn định. *Compute SP* áp dụng cả EC2, Fargate, Lambda, đổi family/region thoải mái |
| **Reserved Instances** (Standard / Convertible) | tới ~72% | 1 hoặc 3 năm, cam kết **instance type + region** | Hệ thống legacy, RDS/ElastiCache/OpenSearch (các dịch vụ này vẫn dùng RI) |
| **Spot Instances** | tới ~90% | Không, nhưng AWS **thu hồi với cảnh báo 2 phút** | Batch, CI runner, xử lý ảnh, worker stateless chịu được gián đoạn |
| **Dedicated Hosts** | — | Có thể có | License theo socket/core (Windows Server, Oracle), yêu cầu compliance |
| **Dedicated Instances** | — | Không | Phần cứng không chia sẻ với account khác |
| **Capacity Reservations** (On-Demand CR) | 0% (kết hợp được SP) | Không | Đảm bảo có capacity ở một AZ cho sự kiện lớn |

> 📝 **Thi:** "Workload chạy 24/7 trong 3 năm, muốn rẻ nhất và linh hoạt đổi instance family" → **Compute Savings Plans**. "Batch job có thể chạy lại khi bị ngắt" → **Spot**. "License BYOL theo physical core" → **Dedicated Hosts**.

### Vòng đời instance

```mermaid
stateDiagram-v2
    [*] --> pending: Launch
    pending --> running
    running --> stopping: Stop
    stopping --> stopped
    stopped --> pending: Start
    running --> shutting_down: Terminate
    stopped --> shutting_down: Terminate
    shutting_down --> terminated
    terminated --> [*]
    running --> running: Reboot (giữ nguyên host, IP)
    running --> stopped: Hibernate (lưu RAM xuống EBS)
```

| Hành động | Tính tiền compute? | Public IP tự động | Private IP | Dữ liệu EBS | Instance store |
|---|---|---|---|---|---|
| Reboot | Có | Giữ | Giữ | Giữ | Giữ |
| Stop | **Không** (vẫn trả tiền EBS, EIP) | **Đổi IP mới** khi start | Giữ | Giữ | **Mất** |
| Hibernate | Không | Đổi | Giữ | Giữ (cả RAM) | Mất |
| Terminate | Không | Mất | Mất | Root mất (mặc định), volume phụ giữ | Mất |

### EBS root volume

- Loại khuyên dùng: **gp3** (3,000 IOPS + 125 MB/s baseline, chỉnh độc lập dung lượng). Rẻ hơn gp2 ~20%.
- Bật **Encrypted** (dùng KMS key `aws/ebs` hoặc CMK). Có thể bật *EBS encryption by default* cho cả region.
- Chi tiết ở [EBS & EFS](../05-storage-database/03-ebs-efs.md).

### Instance Metadata Service (IMDS) — bắt buộc IMDSv2

Trong instance, địa chỉ `http://169.254.169.254` trả về thông tin của chính nó (instance ID, AZ, IAM credentials tạm thời…).

- **IMDSv1**: GET thẳng, không cần token → lỗ hổng SSRF có thể đánh cắp credentials (vụ Capital One 2019).
- **IMDSv2**: phải lấy session token bằng `PUT` trước. **Luôn đặt `HttpTokens=required`**.

```bash
# Trong instance — cách gọi IMDSv2
TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")

curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id

curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/availability-zone

# Credentials tạm thời của IAM role gắn vào instance
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/iam/security-credentials/
```

```bash
# Bắt buộc IMDSv2 cho instance đang chạy
aws ec2 modify-instance-metadata-options \
  --instance-id i-0123456789abcdef0 \
  --http-tokens required \
  --http-put-response-hop-limit 2   # =2 nếu trong instance có container cần gọi IMDS
```

### Placement Groups

| Loại | Cách đặt | Ưu | Nhược | Dùng cho |
|---|---|---|---|---|
| **Cluster** | Gom sát nhau trên cùng rack, 1 AZ | Latency thấp, băng thông 10–100 Gbps | Rack hỏng → chết cả nhóm | HPC, Big Data cần mạng nhanh |
| **Spread** | Mỗi instance trên rack riêng | Cô lập lỗi tối đa | Tối đa **7 instance/AZ/group** | Vài node quan trọng (master DB, Zookeeper) |
| **Partition** | Chia nhóm partition, mỗi partition 1 tập rack | Cô lập lỗi theo nhóm, scale hàng trăm instance | Phức tạp hơn | Hadoop, Cassandra, Kafka |

### Elastic IP

- IPv4 public tĩnh, gắn vào instance hoặc ENI, có thể chuyển sang instance khác khi failover.
- Mặc định 5 EIP/region (xin tăng được).
- Từ 2024: mọi IPv4 public đều tính phí. Kiến trúc tốt hơn: đặt instance sau **ALB** và dùng DNS (Route 53), không phụ thuộc IP cố định.

## Thực hành

### Liệt kê instance type phù hợp bằng CLI

```bash
# Các instance type thế hệ hiện tại thuộc Free Tier trong region
aws ec2 describe-instance-types \
  --filters Name=free-tier-eligible,Values=true \
  --query 'InstanceTypes[].[InstanceType,VCpuInfo.DefaultVCpus,MemoryInfo.SizeInMiB]' \
  --output table --region ap-northeast-1

# Lấy AMI ID Amazon Linux 2023 mới nhất (x86_64) từ SSM Public Parameter
aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text --region ap-northeast-1

# Giá Spot gần nhất của t3.micro
aws ec2 describe-spot-price-history \
  --instance-types t3.micro --product-descriptions "Linux/UNIX" \
  --max-items 3 --region ap-northeast-1
```

### Tạo Key Pair

```bash
aws ec2 create-key-pair \
  --key-name demo-key \
  --key-type ed25519 \
  --query KeyMaterial --output text > ~/.ssh/demo-key.pem
chmod 400 ~/.ssh/demo-key.pem
```

> ⚠️ **Cảnh báo:** Mất file `.pem` = không SSH được bằng key đó nữa. Cách an toàn hơn: không dùng SSH, dùng **SSM Session Manager** ([chương 5](05-ssm.md)).

### Terraform: một instance tối giản

```hcl
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "web" {
  ami           = data.aws_ssm_parameter.al2023.value
  instance_type = "t3.micro"

  metadata_options {
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  tags = { Name = "demo-web" }
}
```

Lab đầy đủ (VPC, SG, user data) có trong [Lab: VPC + EC2 bằng Terraform](../07-terraform/04-lab-vpc-ec2.md).

## Kiểm tra kết quả

```bash
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=demo-*" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].[InstanceId,InstanceType,PublicIpAddress,MetadataOptions.HttpTokens]' \
  --output table
```

Cột cuối phải là `required` (IMDSv2).

## Dọn dẹp tài nguyên

```bash
aws ec2 terminate-instances --instance-ids <instance-id>
aws ec2 delete-key-pair --key-name demo-key
# Elastic IP chưa gắn vẫn bị tính tiền
aws ec2 describe-addresses --query 'Addresses[?AssociationId==null].AllocationId'
aws ec2 release-address --allocation-id <eipalloc-id>
```

## Ghi nhớ cho kỳ thi

- 📝 Stop → start: **public IP đổi**, private IP giữ, instance store mất. Cần IP cố định → Elastic IP (hoặc tốt hơn: ALB + DNS).
- 📝 Spot: cảnh báo 2 phút qua IMDS / EventBridge (`EC2 Spot Instance Interruption Warning`). Spot Fleet / ASG mixed instances để đa dạng hoá.
- 📝 Savings Plans vs RI: SP cam kết **$/giờ**, RI cam kết **instance**. Compute SP áp dụng cho cả Fargate và Lambda.
- 📝 Placement group: Cluster = hiệu năng mạng, Spread = cô lập lỗi (max 7/AZ), Partition = Big Data phân tán.
- 📝 App trên EC2 cần gọi S3/DynamoDB → **IAM Role (instance profile)**, không bao giờ dùng access key.
- 📝 IMDSv2 bảo vệ khỏi SSRF; `http_put_response_hop_limit = 2` khi chạy container trên instance.
- 📝 Hibernate: RAM lưu vào EBS root (phải encrypted, RAM < 150 GB), tối đa 60 ngày.

## Câu hỏi ôn tập

**1.** Một công ty chạy job xử lý video ban đêm, mỗi job 20 phút, job có thể chạy lại nếu bị ngắt. Cách mua EC2 nào rẻ nhất?

<details><summary>Đáp án</summary>

**Spot Instances.** Workload chịu được gián đoạn, không cần chạy liên tục → Spot giảm tới 90%. Savings Plans/RI cần cam kết dài hạn, không hợp với job ban đêm.
</details>

**2.** Sau khi stop rồi start lại một instance, người dùng không truy cập được web qua IP cũ. Vì sao, và cách khắc phục tốt nhất?

<details><summary>Đáp án</summary>

Public IPv4 tự động được cấp lại mới sau mỗi lần start. Khắc phục: gắn **Elastic IP**, hoặc tốt hơn là đặt instance sau **Application Load Balancer** và trỏ domain (Route 53 alias) vào ALB.
</details>

**3.** Ứng dụng HPC cần latency mạng thấp nhất giữa các node. Chọn placement group nào?

<details><summary>Đáp án</summary>

**Cluster placement group** — các instance nằm sát nhau trong cùng AZ, băng thông cao, latency thấp. Đánh đổi: rủi ro hỏng đồng loạt.
</details>

**4.** Developer để access key trong file `.env` trên EC2 để app upload lên S3. Đề xuất cách đúng?

<details><summary>Đáp án</summary>

Tạo **IAM Role** với policy tối thiểu (`s3:PutObject` trên bucket cụ thể), gắn vào instance qua **instance profile**. SDK tự lấy credentials tạm thời từ IMDS, tự xoay vòng, không lưu key trên đĩa. Xoá và vô hiệu hoá access key cũ.
</details>

**5.** Khác nhau giữa EBS volume và instance store?

<details><summary>Đáp án</summary>

EBS là ổ mạng, dữ liệu bền vững qua stop/start, snapshot được, gắn/tháo được. Instance store là ổ vật lý trên host, rất nhanh nhưng **dữ liệu mất khi stop, hibernate hoặc terminate** — chỉ dùng cho cache, buffer, dữ liệu tạm.
</details>
