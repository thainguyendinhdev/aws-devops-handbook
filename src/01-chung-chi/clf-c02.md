# AWS Certified Cloud Practitioner (CLF-C02)

> **Mục tiêu:** nắm cấu trúc đề CLF-C02, danh sách kiến thức cần ôn theo từng domain, các cặp dịch vụ hay bị nhầm, và luyện với câu hỏi mẫu.
> **Cấp độ:** Foundational · **Lệ phí:** 100 USD · **Thời gian:** 90 phút (+30 phút nếu ESL) · **65 câu** · **Điểm đỗ:** 700/1000
> **Trang chính thức:** [Cloud Practitioner](https://aws.amazon.com/certification/certified-cloud-practitioner/) · [Exam guide CLF-C02](https://docs.aws.amazon.com/aws-certification/latest/cloud-practitioner-02/cloud-practitioner-02.html) (cập nhật: 12/2026)

## 1. Ai nên thi?

| Nên thi | Có thể bỏ qua |
|---|---|
| Mới bắt đầu với cloud, chưa từng dùng AWS | Đã làm việc với AWS > 6 tháng và định thi SAA ngay |
| PM, BA, QA, sales, kế toán làm việc với khách dùng AWS | Muốn tiết kiệm tiền (CLF không gia hạn được chứng chỉ nào khác) |
| Muốn làm quen format thi AWS trước khi thi Associate | |

> 💡 Nếu đã có kinh nghiệm, học SAA-C03 thẳng sẽ hiệu quả hơn: kiến thức CLF nằm trọn trong SAA.

## 2. Cấu trúc đề

| Domain | Tỉ trọng | Nội dung chính |
|---|---|---|
| 1. Cloud Concepts | **24%** | Lợi ích cloud, Well-Architected, chiến lược migration, kinh tế học cloud |
| 2. Security and Compliance | **30%** | Shared Responsibility, IAM, các dịch vụ bảo mật, compliance |
| 3. Cloud Technology and Services | **34%** | Cách deploy, hạ tầng toàn cầu, compute, DB, network, storage, AI/ML, analytics… |
| 4. Billing, Pricing, and Support | **12%** | Mô hình giá, công cụ quản lý chi phí, các gói Support |

Dạng câu hỏi: **multiple choice** (1 đáp án đúng/4) và **multiple response** (≥ 2 đáp án đúng/≥ 5 lựa chọn — đề bài ghi rõ "Choose TWO").

## 3. Kiến thức cần ôn

### Domain 1 — Cloud Concepts (24%)

**6 lợi ích của cloud** (thuộc lòng, hay ra đề):

1. Trade fixed expense for variable expense — CapEx → OpEx
2. Benefit from massive economies of scale — giá rẻ hơn nhờ quy mô
3. Stop guessing capacity — không cần đoán trước công suất
4. Increase speed and agility — tạo tài nguyên trong vài phút
5. Stop spending money running and maintaining data centers
6. Go global in minutes

**Well-Architected Framework — 6 pillar:** Operational Excellence, Security, Reliability, Performance Efficiency, Cost Optimization, Sustainability. Xem chi tiết ở [Well-Architected Framework](../10-nang-cao/01-well-architected.md).

**Mô hình triển khai:** Cloud (all-in), Hybrid, On-premises (private cloud).
**Mô hình dịch vụ:** IaaS (EC2) · PaaS (Elastic Beanstalk) · SaaS (Amazon WorkMail…).

**Chiến lược migration — 7R:** Retire, Retain, Rehost (lift-and-shift), Relocate, Repurchase, Replatform (lift-tinker-and-shift), Refactor/Re-architect.
**AWS Cloud Adoption Framework (CAF):** 6 perspective — Business, People, Governance, Platform, Security, Operations.
**Công cụ migration:** AWS Application Migration Service (MGN), Database Migration Service (DMS) + Schema Conversion Tool (SCT), Snow Family (chuyển dữ liệu vật lý), DataSync, Migration Hub.

### Domain 2 — Security and Compliance (30%)

**Shared Responsibility Model** — chủ đề quan trọng nhất của đề:

```mermaid
flowchart TB
    subgraph KH["KHÁCH HÀNG chịu trách nhiệm — Security IN the cloud"]
        direction LR
        K1[Dữ liệu khách hàng] --- K2[IAM: user, quyền] --- K3[OS, patch trên EC2] --- K4[Security Group, NACL] --- K5[Mã hoá dữ liệu]
    end
    subgraph AWS["AWS chịu trách nhiệm — Security OF the cloud"]
        direction LR
        A1[Data center vật lý] --- A2[Phần cứng, mạng] --- A3[Hypervisor] --- A4[Hạ tầng dịch vụ managed<br/>RDS engine patch, Lambda runtime…]
    end
    KH --> AWS
```

| Dịch vụ | AWS lo | Bạn lo |
|---|---|---|
| EC2 (IaaS) | Phần cứng, hypervisor | OS, patch, app, firewall (SG), dữ liệu |
| RDS | OS, patch DB engine, backup tự động | Quyền truy cập DB, SG, mã hoá bật/tắt, user DB |
| S3 | Độ bền, hạ tầng | Bucket policy, ACL, mã hoá, versioning |
| Lambda | OS, runtime | Code, IAM role, cấu hình |

**IAM:** root user (chỉ dùng cho việc đặc biệt, bật MFA), user, group, role, policy, principle of least privilege. **IAM Identity Center** (SSO cho nhiều account). Chi tiết: [IAM](../02-nen-tang/02-iam.md).

**Dịch vụ bảo mật cần phân biệt:**

| Dịch vụ | Dùng để |
|---|---|
| **AWS Shield** (Standard miễn phí / Advanced trả phí) | Chống DDoS |
| **AWS WAF** | Firewall tầng 7: chặn SQL injection, XSS, rate limit |
| **Amazon GuardDuty** | Phát hiện mối đe doạ (phân tích CloudTrail, VPC Flow Logs, DNS logs) bằng ML |
| **Amazon Inspector** | Quét lỗ hổng (CVE) của EC2, container image, Lambda |
| **Amazon Macie** | Tìm dữ liệu nhạy cảm (PII) trong S3 |
| **AWS Security Hub** | Tổng hợp cảnh báo bảo mật từ nhiều dịch vụ |
| **Amazon Detective** | Điều tra nguyên nhân sự cố bảo mật |
| **AWS KMS** | Quản lý khoá mã hoá |
| **AWS CloudHSM** | HSM phần cứng riêng (single-tenant) |
| **AWS Secrets Manager** | Lưu secret, **tự xoay vòng (rotation)** mật khẩu DB |
| **AWS Certificate Manager (ACM)** | Cấp chứng chỉ SSL/TLS miễn phí |
| **AWS Artifact** | Tải báo cáo compliance (SOC, ISO, PCI) của AWS |
| **AWS CloudTrail** | Ghi lại **ai đã gọi API gì, khi nào** (audit) |
| **AWS Config** | Ghi lại **lịch sử cấu hình** tài nguyên, kiểm tra tuân thủ rule |
| **Trusted Advisor** | Gợi ý tối ưu: chi phí, bảo mật, hiệu năng, quota, fault tolerance |

### Domain 3 — Cloud Technology and Services (34%)

**Hạ tầng toàn cầu:** Region (chọn theo: compliance, độ trễ, dịch vụ có sẵn, giá), Availability Zone (≥ 3 AZ/region), Edge Location (CloudFront), Local Zones, Wavelength, Outposts. Xem [Hạ tầng toàn cầu](../02-nen-tang/04-ha-tang-toan-cau.md).

**Cách truy cập AWS:** Console, CLI, SDK, CloudFormation/CDK (IaC).

| Nhóm | Dịch vụ cần biết (1 câu mô tả là đủ cho CLF) |
|---|---|
| Compute | EC2, Lambda, ECS, EKS, Fargate, Elastic Beanstalk, Lightsail, AWS Batch |
| Storage | S3 (+ các storage class), EBS, EFS, FSx, S3 Glacier, Storage Gateway, AWS Backup |
| Database | RDS, Aurora, DynamoDB, ElastiCache, Redshift, DocumentDB, Neptune |
| Network | VPC, Route 53, CloudFront, ELB, API Gateway, Direct Connect, Site-to-Site VPN, Global Accelerator, Transit Gateway |
| Analytics | Athena, Glue, Kinesis, EMR, QuickSight, OpenSearch |
| AI/ML | SageMaker AI, Amazon Bedrock, Amazon Q, Rekognition, Comprehend, Polly, Transcribe, Translate, Lex, Textract, Kendra |
| Integration | SQS, SNS, EventBridge, Step Functions |
| Management | CloudWatch, CloudFormation, Systems Manager, Organizations, Control Tower, Service Catalog |
| Developer | CodeCommit*, CodeBuild, CodeDeploy, CodePipeline, Cloud9*, X-Ray |

\* Cloud9 ngừng nhận khách hàng mới từ 07/2024. CodeCommit cũng từng bị dừng nhận khách mới (07/2024) rồi được AWS mở lại (cuối 2025) — kiểm tra trạng thái hiện tại trên trang dịch vụ. Cả hai vẫn có thể xuất hiện trong đề.

**S3 storage class** (hay ra đề):

| Class | Dùng khi |
|---|---|
| S3 Standard | Truy cập thường xuyên |
| S3 Intelligent-Tiering | Không biết trước tần suất truy cập |
| S3 Standard-IA / One Zone-IA | Ít truy cập nhưng cần lấy ngay |
| S3 Glacier Instant Retrieval | Lưu trữ, lấy trong mili giây, vài lần/quý |
| S3 Glacier Flexible Retrieval | Lấy trong vài phút – vài giờ |
| S3 Glacier Deep Archive | Rẻ nhất, lấy trong 12–48 giờ (lưu hồ sơ 7–10 năm) |

### Domain 4 — Billing, Pricing, and Support (12%)

**Mô hình giá EC2:**

| Loại | Đặc điểm | Dùng khi |
|---|---|---|
| On-Demand | Trả theo giây/giờ, không cam kết | Workload ngắn, không đoán được |
| Savings Plans | Cam kết **USD/giờ** trong 1/3 năm, giảm tới ~72% | Workload ổn định, linh hoạt đổi loại instance |
| Reserved Instances | Cam kết loại instance 1/3 năm | Workload ổn định, cố định |
| Spot Instances | Giảm tới 90%, **có thể bị thu hồi** với cảnh báo 2 phút | Batch, xử lý chịu được gián đoạn |
| Dedicated Hosts | Máy chủ vật lý riêng | License theo socket/core (BYOL), compliance |

**Công cụ chi phí:**

| Công cụ | Dùng để |
|---|---|
| **AWS Pricing Calculator** | Ước tính chi phí **trước khi** dùng |
| **AWS Cost Explorer** | Xem, phân tích chi phí **đã dùng**, dự báo |
| **AWS Budgets** | Đặt ngân sách và **cảnh báo** khi vượt |
| **Cost and Usage Report (CUR)** | Dữ liệu chi phí chi tiết nhất (xuất ra S3) |
| **Cost allocation tags** | Gắn tag để chia chi phí theo dự án/team |
| **AWS Organizations – Consolidated billing** | Gộp hoá đơn nhiều account, cộng dồn volume discount |

**Gói Support** (cập nhật: 12/2026 — AWS có đổi tên/cấu trúc gói theo thời gian, kiểm tra [trang Support Plans](https://aws.amazon.com/premiumsupport/plans/)):

| Gói | Điểm nhận biết trong đề |
|---|---|
| Basic | Miễn phí, chỉ có tài liệu, Trusted Advisor core checks |
| Developer | Hỗ trợ email giờ hành chính |
| Business | 24/7, phản hồi < 1 giờ khi production down, full Trusted Advisor |
| Enterprise On-Ramp | < 30 phút với business-critical, có pool TAM |
| Enterprise | < 15 phút, có **TAM (Technical Account Manager)** riêng, Concierge |

## 4. Các cặp dịch vụ hay bị nhầm

| A | B | Cách phân biệt |
|---|---|---|
| CloudTrail | CloudWatch | CloudTrail = **ai làm gì** (audit API). CloudWatch = **hệ thống đang thế nào** (metrics, logs, alarm) |
| CloudTrail | Config | Config = **tài nguyên đang được cấu hình ra sao** và lịch sử thay đổi cấu hình |
| Inspector | GuardDuty | Inspector quét **lỗ hổng phần mềm**. GuardDuty phát hiện **hành vi bất thường** |
| WAF | Shield | WAF lọc request tầng 7. Shield chống DDoS |
| Security Group | NACL | SG: gắn vào instance, stateful, chỉ allow. NACL: gắn subnet, stateless, allow + deny |
| Cost Explorer | Budgets | Explorer = phân tích. Budgets = cảnh báo |
| Pricing Calculator | Cost Explorer | Calculator = trước khi dùng. Explorer = sau khi dùng |
| Elastic Beanstalk | CloudFormation | Beanstalk = PaaS, upload code là chạy. CloudFormation = IaC định nghĩa hạ tầng |
| Direct Connect | Site-to-Site VPN | DX = đường truyền vật lý riêng, ổn định, lâu triển khai. VPN = qua Internet, mã hoá, nhanh triển khai |
| Snowball | DataSync | Snowball = thiết bị vật lý (TB–PB, mạng chậm). DataSync = qua mạng |

## 5. Bẫy hay gặp

- ⚠️ "Ai chịu trách nhiệm patch OS của EC2?" → **Khách hàng**. "...của RDS?" → **AWS**.
- ⚠️ "Dùng root user để làm việc hằng ngày" → luôn sai. Root chỉ dùng cho: đổi gói Support, đóng account, đổi thông tin thanh toán…
- ⚠️ Câu hỏi về **compliance report** → **AWS Artifact** (không phải Config hay Trusted Advisor).
- ⚠️ "Chi phí thấp nhất cho workload chạy liên tục 24/7 trong 3 năm" → Savings Plans/Reserved (3 năm, All Upfront), **không phải Spot**.
- ⚠️ Data transfer **vào** AWS (inbound) miễn phí; data transfer **ra** Internet (outbound) mất tiền.

## 6. Lab trong sách nên làm

| Lab | Vì sao |
|---|---|
| [Tạo tài khoản & bảo mật ban đầu](../02-nen-tang/01-tai-khoan.md) | MFA root, IAM user, Budgets |
| [IAM](../02-nen-tang/02-iam.md) | User/group/role/policy |
| [Billing & kiểm soát chi phí](../02-nen-tang/05-billing.md) | Cost Explorer, Budgets, tags |
| [Lab: Deploy web lên EC2](../04-ec2/02-lab-deploy-web-ec2.md) | Hiểu EC2, SG, key pair |
| [Lab: Static website S3 + CloudFront](../05-storage-database/02-lab-static-website.md) | S3, CloudFront, edge location |

## 7. Tài nguyên

- [Exam guide CLF-C02](https://docs.aws.amazon.com/aws-certification/latest/cloud-practitioner-02/cloud-practitioner-02.html)
- AWS Skill Builder: *AWS Cloud Practitioner Essentials* (miễn phí), *Exam Prep Standard Course: CLF-C02* (miễn phí), *Official Practice Question Set* (miễn phí)
- Whitepaper: *Overview of Amazon Web Services*, *How AWS Pricing Works*
- Đề luyện: Tutorials Dojo, Stephane Maarek (Udemy)

> 💡 Với CLF, 2–3 tuần học + 2–3 bộ đề luyện đạt ≥ 80% là đủ tự tin đi thi.

## 8. Câu hỏi mẫu

**Câu 1.** Theo Shared Responsibility Model, việc nào sau đây là trách nhiệm của AWS?
A. Cấu hình Security Group · B. Patch hệ điều hành của EC2 · C. Bảo vệ vật lý data center · D. Mã hoá dữ liệu trong S3

**Câu 2.** Công ty cần báo cáo PCI DSS của AWS để nộp cho kiểm toán viên. Dùng dịch vụ nào?
A. AWS Config · B. AWS Artifact · C. AWS Trusted Advisor · D. Amazon Inspector

**Câu 3.** Một batch xử lý ảnh có thể chạy bất cứ lúc nào trong tuần và chịu được việc bị dừng giữa chừng. Lựa chọn rẻ nhất?
A. On-Demand · B. Reserved Instances · C. Spot Instances · D. Dedicated Hosts

**Câu 4.** Dịch vụ nào cho biết user nào đã xoá một S3 bucket vào tuần trước?
A. Amazon CloudWatch · B. AWS CloudTrail · C. AWS Config · D. Amazon GuardDuty

**Câu 5.** Công ty muốn nhận email khi chi phí hàng tháng dự kiến vượt 500 USD. Dùng gì?
A. AWS Budgets · B. Cost Explorer · C. Pricing Calculator · D. Cost and Usage Report

**Câu 6.** Lợi ích nào của cloud được mô tả bởi: "không cần mua máy chủ dư thừa cho mùa cao điểm"?
A. Go global in minutes · B. Stop guessing capacity · C. Economies of scale · D. Increase speed and agility

**Câu 7.** (Chọn HAI) Dịch vụ nào giúp bảo vệ web app trước tấn công từ Internet?
A. AWS WAF · B. AWS Shield · C. Amazon Macie · D. AWS Artifact · E. AWS Backup

**Câu 8.** Gói Support thấp nhất có Technical Account Manager (TAM) riêng là?
A. Developer · B. Business · C. Enterprise On-Ramp · D. Enterprise

**Câu 9.** Công ty cần chuyển 500 TB dữ liệu từ data center lên S3, đường truyền Internet chỉ 100 Mbps. Cách nhanh nhất?
A. AWS DataSync · B. Site-to-Site VPN · C. AWS Snowball Edge · D. S3 Transfer Acceleration

**Câu 10.** Dịch vụ nào tự động phát hiện dữ liệu cá nhân (PII) trong S3?
A. Amazon GuardDuty · B. Amazon Macie · C. Amazon Inspector · D. AWS Security Hub

<details>
<summary>Đáp án & giải thích</summary>

1. **C.** A, B, D đều là "security IN the cloud" — trách nhiệm khách hàng.
2. **B.** Artifact là nơi tải báo cáo compliance của AWS.
3. **C.** Chịu được gián đoạn + linh hoạt thời gian = Spot (giảm tới 90%).
4. **B.** "Ai làm gì" = CloudTrail. Config chỉ cho biết bucket đã thay đổi cấu hình/bị xoá, không phải trọng tâm "ai".
5. **A.** Budgets hỗ trợ cảnh báo theo chi phí thực tế *và* dự báo (forecasted).
6. **B.** Stop guessing capacity — scale theo nhu cầu thật.
7. **A, B.** WAF chặn tấn công tầng ứng dụng, Shield chống DDoS.
8. **D.** Enterprise có TAM riêng; Enterprise On-Ramp chỉ có *pool* TAM dùng chung.
9. **C.** 500 TB qua 100 Mbps mất hơn 1 năm. Snowball Edge là thiết bị vật lý vận chuyển dữ liệu.
10. **B.** Macie dùng ML để tìm dữ liệu nhạy cảm trong S3.

</details>
