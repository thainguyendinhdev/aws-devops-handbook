# AWS Certified Solutions Architect – Associate (SAA-C03)

> **Mục tiêu:** hiểu cấu trúc đề SAA-C03, ôn đúng trọng tâm theo 4 domain, nắm các "mẫu kiến trúc" hay ra đề và luyện câu hỏi tình huống.
> **Cấp độ:** Associate · **Lệ phí:** 150 USD · **Thời gian:** 130 phút (+30 ESL) · **65 câu** (50 tính điểm) · **Điểm đỗ:** 720/1000
> **Trang chính thức:** [Solutions Architect – Associate](https://aws.amazon.com/certification/certified-solutions-architect-associate/) · [Exam guide SAA-C03](https://docs.aws.amazon.com/aws-certification/latest/solutions-architect-associate-03/solutions-architect-associate-03.html) (cập nhật: 12/2026 — SAA-C03 vẫn là phiên bản hiện hành)

## 1. Ai nên thi?

- Developer, infra engineer, tech lead muốn **thiết kế hệ thống trên AWS** đúng chuẩn.
- Là chứng chỉ **phổ biến và được nhà tuyển dụng nhắc đến nhiều nhất**; cũng là nền cho SAP-C03, DOP-C02, SCS-C03.
- Kinh nghiệm khuyến nghị: ~1 năm làm việc với AWS. Nếu chưa có, làm hết lab Phần II–VI của sách này là bù được phần lớn.

## 2. Cấu trúc đề

| Domain | Tỉ trọng | Câu hỏi kiểu |
|---|---|---|
| 1. Design Secure Architectures | **30%** | IAM, phân quyền multi-account, bảo vệ dữ liệu, network security |
| 2. Design Resilient Architectures | **26%** | Multi-AZ, Auto Scaling, decoupling (SQS/SNS), DR |
| 3. Design High-Performing Architectures | **24%** | Chọn storage/DB/compute/network phù hợp, caching |
| 4. Design Cost-Optimized Architectures | **20%** | Chọn pricing model, storage class, kiến trúc tiết kiệm |

Đề SAA gần như toàn **câu tình huống** dài 3–6 dòng: *"Công ty X có ứng dụng…, yêu cầu…, giải pháp nào đáp ứng với chi phí thấp nhất / ít vận hành nhất?"*

## 3. Kiến thức cần ôn theo domain

### Domain 1 — Design Secure Architectures (30%)

| Chủ đề | Điểm then chốt |
|---|---|
| IAM | Policy evaluation: **explicit Deny > Allow > implicit deny**. Role cho EC2/Lambda/ECS task, không dùng access key trong code. Permission boundary, SCP |
| Multi-account | AWS Organizations, **SCP** (giới hạn quyền tối đa của account), IAM Identity Center, Control Tower |
| Cross-account | Assume role (`sts:AssumeRole`) + trust policy; resource-based policy (S3 bucket policy, KMS key policy) |
| Network | Public/private subnet, SG vs NACL, **VPC Endpoint** (Gateway cho S3/DynamoDB — miễn phí; Interface/PrivateLink cho dịch vụ khác), NAT Gateway |
| Bảo vệ edge | CloudFront + WAF + Shield, ALB + WAF, CloudFront **OAC** để S3 bucket không public |
| Mã hoá | At rest: KMS (SSE-S3, SSE-KMS, SSE-C), EBS/RDS encryption (phải bật lúc tạo; mã hoá DB có sẵn = snapshot → copy có mã hoá → restore). In transit: ACM + TLS |
| Secrets | Secrets Manager (rotation tự động) vs SSM Parameter Store (rẻ/miễn phí, SecureString) |
| Threat detection | GuardDuty, Inspector, Macie, Security Hub, Config rules |
| Cognito | User Pool (đăng nhập, JWT) vs Identity Pool (cấp AWS credentials tạm thời) |

### Domain 2 — Design Resilient Architectures (26%)

| Chủ đề | Điểm then chốt |
|---|---|
| High availability | Trải tài nguyên **≥ 2 AZ**; ALB + Auto Scaling Group multi-AZ; RDS **Multi-AZ** (standby đồng bộ, failover tự động — *không* dùng để đọc) |
| Đọc nhiều | RDS **Read Replica** (bất đồng bộ, có thể cross-region), Aurora Replicas (tới 15), ElastiCache |
| Decoupling | **SQS** (queue, pull, retry, DLQ), **SNS** (pub/sub, push, fan-out), **EventBridge** (event bus, rule, schedule), Step Functions (workflow) |
| SQS | Standard (at-least-once, không giữ thứ tự) vs **FIFO** (exactly-once, giữ thứ tự, 300 TPS / 3000 với batching / cao hơn với high-throughput mode). Visibility timeout, long polling, DLQ |
| Auto Scaling | Target tracking, step, scheduled, predictive scaling; health check ELB; lifecycle hooks |
| DR | 4 chiến lược: **Backup & Restore** (RPO/RTO giờ) → **Pilot Light** → **Warm Standby** → **Multi-site active/active** (RPO/RTO gần 0, đắt nhất) |
| Route 53 | Routing policy: simple, weighted, latency, **failover**, geolocation, geoproximity, multivalue; health check |
| Aurora | Global Database (RPO ~1s, RTO < 1 phút cross-region), Aurora Serverless v2 |
| Lưu trữ bền vững | S3 (11 số 9), cross-region replication, versioning, AWS Backup |

### Domain 3 — Design High-Performing Architectures (24%)

**Chọn storage:**

| Nhu cầu | Chọn |
|---|---|
| Disk cho 1 EC2, IOPS cao | EBS **gp3** (cân bằng), **io2 Block Express** (IOPS rất cao, DB lớn) |
| Disk tạm, cực nhanh, mất khi stop | Instance Store |
| File share nhiều EC2 Linux, nhiều AZ | **EFS** |
| File share Windows (SMB, AD) | FSx for Windows File Server |
| HPC, ML training tốc độ cao | FSx for Lustre (tích hợp S3) |
| Object storage, static file | S3 (+ Transfer Acceleration, multipart upload cho file lớn) |
| Hybrid: on-prem dùng S3 như NFS/SMB | Storage Gateway (File Gateway) |

**Chọn database:**

| Nhu cầu | Chọn |
|---|---|
| Quan hệ (MySQL/PostgreSQL), ít vận hành | RDS / **Aurora** |
| Key-value, ms-latency, scale không giới hạn, serverless | **DynamoDB** (+ DAX để µs-latency) |
| Cache, session store | ElastiCache (Redis OSS / Valkey / Memcached) |
| Data warehouse, phân tích OLAP | Redshift |
| Query trực tiếp file trên S3 bằng SQL | Athena |
| Graph | Neptune |
| MongoDB-compatible | DocumentDB |
| Time series | Timestream |
| Search full-text | OpenSearch Service |

**Chọn compute & network:**

- EC2 instance family: **C** (compute), **M** (general), **R/X** (memory), **I/D** (storage), **P/G/Inf/Trn** (GPU/ML). **Graviton** (ARM) = giá/hiệu năng tốt hơn ~20–40%.
- Placement group: **Cluster** (độ trễ thấp, 1 AZ), **Spread** (tối đa 7 instance/AZ, tránh lỗi chung phần cứng), **Partition** (Hadoop, Kafka).
- Container: ECS/EKS trên **Fargate** (serverless) hoặc EC2. Serverless: Lambda (tối đa 15 phút, 10 GB RAM).
- CloudFront (cache nội dung tĩnh/động gần user), **Global Accelerator** (Anycast IP, TCP/UDP, failover nhanh — không cache).
- Streaming: **Kinesis Data Streams** (real-time, tự xử lý), **Amazon Data Firehose** (đổ vào S3/Redshift/OpenSearch, near real-time, không cần code), Amazon MSK (Kafka).

### Domain 4 — Design Cost-Optimized Architectures (20%)

- Pricing model EC2: On-Demand / **Savings Plans** (Compute SP áp dụng cả Fargate & Lambda) / Reserved / **Spot** / Dedicated.
- **S3 Lifecycle**: Standard → Standard-IA (sau ≥ 30 ngày) → Glacier → Deep Archive; Intelligent-Tiering khi không rõ pattern.
- **NAT Gateway tốn tiền** (giờ + GB xử lý): dùng **VPC Gateway Endpoint** cho S3/DynamoDB để giảm chi phí.
- Data transfer: cùng AZ (private IP) miễn phí; cross-AZ, cross-region, ra Internet tính tiền. CloudFront thường rẻ hơn ra Internet trực tiếp từ S3/EC2.
- Serverless (Lambda, Fargate, DynamoDB on-demand, Aurora Serverless v2) cho workload không đều.
- Công cụ: Cost Explorer, Budgets, Compute Optimizer, Trusted Advisor, cost allocation tags.

## 4. Mẫu kiến trúc kinh điển (thuộc lòng)

### Web 3 tầng high availability

```mermaid
flowchart TB
    U[User] --> R53[Route 53] --> CF[CloudFront + WAF]
    CF --> ALB[ALB<br/>public subnet, 2 AZ]
    subgraph VPC
      ALB --> ASG
      subgraph ASG[Auto Scaling Group — private subnet]
        EC2a[EC2 / ECS task<br/>AZ-a]
        EC2b[EC2 / ECS task<br/>AZ-c]
      end
      EC2a --> RDSp[(RDS Primary<br/>AZ-a)]
      EC2b --> RDSp
      RDSp -. sync replication .-> RDSs[(RDS Standby<br/>AZ-c)]
      EC2a --> EC[(ElastiCache)]
    end
    CF --> S3[(S3 static<br/>OAC)]
```

### Decoupling bằng SQS (xử lý ảnh, đơn hàng)

```mermaid
flowchart LR
    W[Web tier] -->|SendMessage| Q[[SQS queue]]
    Q -->|poll| WK[Worker ASG<br/>scale theo<br/>ApproximateNumberOfMessages]
    Q -. lỗi > maxReceiveCount .-> DLQ[[Dead-letter queue]]
    WK --> S3[(S3)]
```

### Fan-out: 1 sự kiện → nhiều hệ thống

```mermaid
flowchart LR
    P[Order service] --> SNS((SNS topic))
    SNS --> Q1[[SQS: kho]]
    SNS --> Q2[[SQS: email]]
    SNS --> L[Lambda: analytics]
```

## 5. Các cặp dịch vụ hay bị nhầm

| A | B | Phân biệt |
|---|---|---|
| RDS Multi-AZ | Read Replica | Multi-AZ = HA (standby không đọc được — trừ Multi-AZ *DB cluster* 2 standby đọc được). Read Replica = scale đọc |
| SQS | SNS | SQS = queue, consumer pull, 1 message 1 consumer. SNS = push tới nhiều subscriber |
| SNS | EventBridge | EventBridge: lọc theo nội dung event phức tạp, nhận event từ SaaS, scheduler, archive/replay |
| Kinesis Data Streams | Data Firehose | Streams: real-time (ms), tự viết consumer, giữ dữ liệu 1–365 ngày. Firehose: tự động đổ vào đích, buffer ~60s |
| CloudFront | Global Accelerator | CloudFront cache HTTP(S). GA tăng tốc TCP/UDP, IP tĩnh, không cache |
| ALB | NLB | ALB: tầng 7, routing theo path/host, WAF. NLB: tầng 4, hàng triệu req/s, **IP tĩnh/Elastic IP**, giữ source IP |
| EBS | EFS | EBS gắn 1 instance (trừ io2 multi-attach), trong 1 AZ. EFS chia sẻ nhiều instance, nhiều AZ |
| Secrets Manager | Parameter Store | Cần **rotation tự động** → Secrets Manager. Chỉ cần lưu config/secret rẻ → Parameter Store |
| Gateway Endpoint | Interface Endpoint | Gateway: chỉ S3 & DynamoDB, miễn phí, qua route table. Interface: hầu hết dịch vụ, có phí, ENI trong subnet |
| Security Group | NACL | SG stateful, allow-only, gắn ENI. NACL stateless, có deny, gắn subnet, rule đánh số |
| Backup & Restore | Pilot Light | Pilot Light: phần lõi (DB replicate) luôn chạy, app server tắt sẵn |

## 6. Từ khoá → đáp án (pattern matching)

| Trong đề có… | Nghĩ ngay tới |
|---|---|
| "least operational overhead", "fully managed" | Serverless/managed: Lambda, Fargate, DynamoDB, Aurora Serverless, S3 |
| "decouple", "buffer", "spiky traffic to backend" | SQS |
| "real-time streaming", "clickstream" | Kinesis Data Streams |
| "share file across EC2 Linux" | EFS |
| "static IP for load balancer", "whitelist IP" | NLB hoặc Global Accelerator |
| "S3 private, chỉ truy cập qua CloudFront" | Origin Access Control (OAC) |
| "EC2 private subnet cần truy cập S3 không qua Internet" | VPC Gateway Endpoint |
| "giảm độ trễ đọc DynamoDB xuống microsecond" | DAX |
| "query log trên S3 bằng SQL, không quản lý server" | Athena |
| "migrate Oracle → Aurora PostgreSQL" | DMS + Schema Conversion Tool |
| "temporary credentials", "mobile app access S3" | Cognito Identity Pool / STS |
| "prevent accidental deletion" S3 | Versioning + MFA Delete, Object Lock |
| "WORM", "compliance retention" | S3 Object Lock (Compliance mode), Glacier Vault Lock |

## 7. Bẫy hay gặp

- ⚠️ "Highly available" ≠ "fault tolerant": fault tolerant đòi hỏi *không gián đoạn* (ví dụ 6 instance chia 3 AZ để mất 1 AZ vẫn đủ 4).
- ⚠️ Đáp án dùng **EC2 + cài phần mềm tự quản lý** thường sai khi đề có "least operational overhead".
- ⚠️ Read Replica không giải quyết HA của ghi; Multi-AZ không giải quyết tải đọc.
- ⚠️ Spot không phù hợp cho DB hoặc workload không chịu gián đoạn.
- ⚠️ S3 Standard-IA tính phí tối thiểu 30 ngày và 128 KB/object → không hợp cho file nhỏ hay bị xoá sớm.
- ⚠️ Lambda timeout tối đa **15 phút** — job dài hơn → ECS Fargate/AWS Batch/Step Functions.

## 8. Lab trong sách nên làm

| Lab | Domain liên quan |
|---|---|
| [IAM](../02-nen-tang/02-iam.md) | 1 |
| [VPC cơ bản](../03-networking/01-vpc.md), [Security Group & NACL](../03-networking/02-security-group-nacl.md) | 1, 3 |
| [Load Balancer](../03-networking/04-load-balancer.md), [Auto Scaling Group + ALB](../04-ec2/04-auto-scaling.md) | 2 |
| [CloudFront & ACM](../03-networking/05-cloudfront-acm.md), [Static website S3 + CloudFront](../05-storage-database/02-lab-static-website.md) | 1, 3 |
| [RDS & Aurora](../05-storage-database/04-rds-aurora.md), [DynamoDB & ElastiCache](../05-storage-database/05-dynamodb-elasticache.md) | 2, 3 |
| [Lab: ECS Fargate](../06-ecs/04-lab-ecs-fargate.md) | 3 |
| [Backup & DR](../09-van-hanh-bao-mat/05-backup-dr.md), [Tối ưu chi phí](../10-nang-cao/04-toi-uu-chi-phi.md) | 2, 4 |

## 9. Tài nguyên

- [Exam guide SAA-C03](https://docs.aws.amazon.com/aws-certification/latest/solutions-architect-associate-03/solutions-architect-associate-03.html)
- Skill Builder: *Exam Prep Standard Course: SAA-C03* (miễn phí), *Official Practice Question Set*, *Official Practice Exam* (subscription)
- Whitepaper: **AWS Well-Architected Framework**, *Disaster Recovery of Workloads on AWS*
- Khoá học: Stephane Maarek (Udemy), Adrian Cantrill (sâu, nhiều lab)
- Đề luyện: **Tutorials Dojo** (giải thích chi tiết, sát đề thật)

> 💡 Mục tiêu trước khi đi thi: làm đề luyện Tutorials Dojo ở chế độ timed đạt **≥ 80% liên tục 3 bộ**, và đọc kỹ giải thích của cả câu đúng lẫn câu sai.

## 10. Câu hỏi mẫu

**Câu 1.** Một web app chạy trên EC2 sau ALB. Thỉnh thoảng traffic tăng đột biến, backend xử lý đơn hàng không kịp và mất request. Giải pháp tốt nhất để không mất đơn hàng?
A. Tăng kích thước EC2 · B. Đưa đơn hàng vào SQS, worker xử lý từ queue · C. Dùng Route 53 weighted routing · D. Bật RDS Multi-AZ

**Câu 2.** EC2 trong private subnet cần đọc/ghi S3. Công ty muốn traffic không đi qua Internet và **giảm chi phí NAT Gateway**. Giải pháp?
A. Interface VPC Endpoint cho S3 · B. Gateway VPC Endpoint cho S3 · C. Internet Gateway · D. S3 Transfer Acceleration

**Câu 3.** Website tĩnh trên S3 phục vụ toàn cầu qua CloudFront. Yêu cầu: không ai truy cập trực tiếp được S3 URL. Giải pháp?
A. Bật S3 Block Public Access và dùng CloudFront Origin Access Control · B. Bật S3 static website hosting public · C. Dùng S3 pre-signed URL cho mọi file · D. Đặt S3 trong private subnet

**Câu 4.** Ứng dụng báo cáo chạy truy vấn nặng làm chậm DB MySQL production (RDS). Giải pháp ít thay đổi nhất?
A. Bật Multi-AZ, cho báo cáo đọc từ standby · B. Tạo Read Replica, trỏ báo cáo sang replica · C. Chuyển sang DynamoDB · D. Tăng storage IOPS

**Câu 5.** Công ty cần RPO ~ 1 giây và RTO < 1 phút cho DB quan hệ khi **cả region** gặp sự cố. Giải pháp?
A. RDS Multi-AZ · B. Snapshot RDS copy sang region khác mỗi giờ · C. Aurora Global Database · D. DynamoDB với PITR

**Câu 6.** Nhiều EC2 Linux ở 3 AZ cần cùng đọc/ghi một thư mục chia sẻ dùng giao thức NFS. Chọn?
A. EBS Multi-Attach · B. Amazon EFS · C. FSx for Windows File Server · D. Instance Store

**Câu 7.** Khách hàng đối tác yêu cầu whitelist **IP tĩnh** của ứng dụng chạy sau load balancer. Chọn? (Chọn HAI)
A. NLB với Elastic IP · B. ALB · C. AWS Global Accelerator trước ALB · D. CloudFront · E. Classic Load Balancer

**Câu 8.** Log ứng dụng lưu trên S3; truy cập nhiều trong 30 ngày, sau đó hiếm khi đọc nhưng phải giữ 7 năm, có thể chờ 12 giờ để lấy lại. Cách rẻ nhất?
A. Giữ S3 Standard 7 năm · B. Lifecycle: Standard → Glacier Deep Archive sau 30 ngày · C. Intelligent-Tiering · D. Lifecycle: Standard → One Zone-IA

**Câu 9.** Job xử lý video mất 40 phút/video, kích hoạt khi có file upload lên S3. Giải pháp serverless phù hợp?
A. S3 event → Lambda xử lý trực tiếp · B. S3 event → EventBridge → ECS Fargate task · C. Cron trên EC2 · D. S3 event → SNS → email

**Câu 10.** Account dev trong Organizations không được phép tạo tài nguyên ngoài region `ap-northeast-1`, kể cả admin của account đó. Dùng gì?
A. IAM policy gắn cho từng user · B. Service Control Policy (SCP) · C. AWS Config rule · D. Permission boundary

<details>
<summary>Đáp án & giải thích</summary>

1. **B.** SQS làm buffer, decouple web và worker; message được giữ tới khi xử lý xong. Scale EC2 không xử lý được spike tức thời.
2. **B.** Gateway Endpoint cho S3 miễn phí, không qua NAT. Interface Endpoint cũng private nhưng có phí theo giờ/GB.
3. **A.** OAC + bucket policy chỉ cho CloudFront đọc. S3 là dịch vụ regional, không "đặt trong subnet" được.
4. **B.** Read Replica dành cho scale đọc. Standby của Multi-AZ (instance) không phục vụ đọc.
5. **C.** Aurora Global Database replicate cross-region với độ trễ ~1s, promote region phụ < 1 phút.
6. **B.** EFS = NFS, multi-AZ. EBS Multi-Attach chỉ trong 1 AZ, chỉ io1/io2, cần cluster-aware filesystem.
7. **A, C.** NLB hỗ trợ Elastic IP mỗi AZ; Global Accelerator cấp 2 Anycast IP tĩnh. ALB không có IP tĩnh.
8. **B.** Chấp nhận 12 giờ khôi phục → Deep Archive là rẻ nhất.
9. **B.** Lambda tối đa 15 phút → không xử lý được 40 phút. Fargate chạy container không giới hạn thời gian, không quản lý server.
10. **B.** SCP giới hạn quyền tối đa của cả account, áp dụng cho mọi principal kể cả admin (trừ management account).

</details>
