# Kế hoạch ôn thi & mẹo làm bài

> **Mục tiêu:**
> - Có lịch ôn cụ thể 4 / 8 / 12 tuần tuỳ đề và nền tảng
> - Đọc hiểu câu hỏi tình huống nhanh nhờ từ khoá, loại trừ đáp án sai có hệ thống
> - Chuẩn bị ngày thi (đặc biệt thi online) không bị huỷ bài vì lỗi kỹ thuật
>
> **Liên quan chứng chỉ:** tất cả

## 1. Phương pháp chung: 4 vòng

```mermaid
flowchart LR
    A["1. Khung<br/>Đọc exam guide<br/>xem danh sách service"] --> B["2. Học + Lab<br/>Khoá video + lab trong sách<br/>ghi chú theo domain"]
    B --> C["3. Luyện đề<br/>Làm đề theo domain<br/>→ đề full timed"]
    C --> D["4. Vá lỗ hổng<br/>Ôn lại câu sai<br/>đọc FAQ/docs"]
    D -->|"< 80%"| C
    D -->|"≥ 80% x 3 bộ"| E([Đặt lịch thi])
```

Nguyên tắc:

- **Lab trước, đề sau.** Đã tự tạo VPC, ALB, ECS service một lần thì nhớ lâu hơn đọc 10 lần.
- **Học từ câu sai.** Với mỗi câu sai (và cả câu đúng nhờ đoán), ghi lại *vì sao đáp án đúng đúng* và *vì sao từng đáp án sai sai*.
- **Ghi chú theo bảng so sánh** (SQS vs SNS, EFS vs EBS…), không chép lại tài liệu.
- Đặt lịch thi **trước** khoảng 4–6 tuần để có deadline — có thể đổi lịch miễn phí nếu ≥ 24 giờ trước giờ thi.

## 2. Lịch ôn mẫu

### 2.1 CLF-C02 — 4 tuần (~1 giờ/ngày)

| Tuần | Nội dung | Lab |
|---|---|---|
| 1 | Cloud concepts, hạ tầng toàn cầu, IAM, Shared Responsibility | [Tài khoản](../02-nen-tang/01-tai-khoan.md), [IAM](../02-nen-tang/02-iam.md) |
| 2 | Compute, storage, database, network (mức tổng quan) | [Deploy web lên EC2](../04-ec2/02-lab-deploy-web-ec2.md), [S3](../05-storage-database/01-s3.md) |
| 3 | Bảo mật, billing, Support plans, các dịch vụ còn lại | [Billing](../02-nen-tang/05-billing.md) |
| 4 | 3–4 bộ đề luyện, ôn câu sai | — |

### 2.2 SAA-C03 — 8 tuần (~1,5 giờ/ngày, cuối tuần 3–4 giờ)

| Tuần | Nội dung | Lab trong sách |
|---|---|---|
| 1 | IAM nâng cao, Organizations, CLI | [IAM](../02-nen-tang/02-iam.md), [CLI](../02-nen-tang/03-aws-cli.md) |
| 2 | VPC, SG/NACL, endpoint, NAT, peering, TGW | [VPC](../03-networking/01-vpc.md), [SG & NACL](../03-networking/02-security-group-nacl.md) |
| 3 | EC2, EBS, AMI, ASG, ELB | [EC2](../04-ec2/01-ec2-co-ban.md) → [Auto Scaling](../04-ec2/04-auto-scaling.md) |
| 4 | S3, CloudFront, Route 53, EFS/FSx | [Static website](../05-storage-database/02-lab-static-website.md), [Route 53](../03-networking/03-route53.md) |
| 5 | RDS, Aurora, DynamoDB, ElastiCache, Redshift, Athena | [RDS](../05-storage-database/04-rds-aurora.md), [DynamoDB](../05-storage-database/05-dynamodb-elasticache.md) |
| 6 | Container, serverless, SQS/SNS/EventBridge, Kinesis | [ECS Fargate](../06-ecs/04-lab-ecs-fargate.md), [Serverless](../10-nang-cao/03-serverless.md) |
| 7 | Bảo mật (KMS, WAF, GuardDuty…), DR, tối ưu chi phí, Well-Architected | [KMS](../09-van-hanh-bao-mat/03-kms.md), [Backup & DR](../09-van-hanh-bao-mat/05-backup-dr.md) |
| 8 | Đề full timed (6 bộ), ôn câu sai, đọc FAQ S3/EC2/VPC/RDS | — |

### 2.3 DVA-C03 hoặc SOA-C03 sau khi có SAA — 4–6 tuần

Vì trùng ~40–50% với SAA, tập trung vào phần riêng:

| Tuần | DVA-C03 | SOA-C03 |
|---|---|---|
| 1 | Lambda sâu, API Gateway | CloudWatch Agent, Logs Insights, alarm, EventBridge |
| 2 | DynamoDB (RCU/WCU, index, streams), SQS/SNS chi tiết | Systems Manager (Session/Patch/Automation), Config remediation |
| 3 | Cognito, KMS envelope encryption, Secrets | CloudFormation (drift, StackSets, DeletionPolicy), Image Builder |
| 4 | SAM, CodeBuild/CodeDeploy/CodePipeline, Bedrock API | AWS Backup, DR, networking troubleshoot (Flow Logs, Reachability Analyzer) |
| 5–6 | X-Ray, CloudWatch EMF, troubleshooting + đề luyện | ECS/EKS vận hành, đề luyện |

### 2.4 DOP-C02 — 12 tuần (~1,5 giờ/ngày)

| Tuần | Nội dung |
|---|---|
| 1–2 | CodePipeline/CodeBuild/CodeDeploy sâu (cross-account, ECS/Lambda blue/green), GitHub Actions OIDC — làm [Phần VIII](../08-cicd/01-github-actions-oidc.md) |
| 3–4 | CloudFormation nâng cao, StackSets, CDK, Terraform module/multi-env — làm [Phần VII](../07-terraform/05-modules.md) |
| 5 | Organizations, Control Tower, SCP, Identity Center — [Multi-account](../10-nang-cao/02-multi-account.md) |
| 6 | Systems Manager toàn bộ, AppConfig, Image Builder |
| 7 | HA/DR multi-region: Aurora Global, DynamoDB Global Tables, Route 53 ARC |
| 8 | Observability: CloudWatch cross-account, subscription filter, X-Ray/ADOT, Synthetics |
| 9 | Incident response: EventBridge + Lambda/SSM remediation, Health, Incident Manager |
| 10 | Security: Security Hub, GuardDuty, Inspector, Config conformance pack, KMS cross-account |
| 11–12 | Đề full timed (≥ 5 bộ), ôn câu sai, whitepaper CI/CD + Blue/Green |

## 3. Đọc câu hỏi: từ khoá quyết định đáp án

Đề AWS thường có **nhiều đáp án chạy được**; từ khoá ràng buộc mới quyết định đáp án *tốt nhất*.

| Từ khoá trong đề | Ưu tiên đáp án |
|---|---|
| **MOST cost-effective / lowest cost** | Spot, Savings Plans, S3 lifecycle/Glacier, serverless khi tải không đều, Gateway endpoint thay NAT, tắt tài nguyên ngoài giờ |
| **LEAST operational overhead / fully managed** | Dịch vụ managed/serverless: Fargate > ECS on EC2 > EC2 tự cài; Aurora Serverless, DynamoDB, Lambda; Control Tower thay vì tự dựng |
| **Highly available** | Multi-AZ, ASG ≥ 2 AZ, ALB, Route 53 health check |
| **Fault tolerant** | Dư capacity để mất 1 AZ vẫn đủ tải, không gián đoạn |
| **Disaster recovery, another region** | Cross-region replication, Aurora Global, Backup copy cross-region, pilot light/warm standby |
| **Decouple / asynchronous** | SQS, SNS, EventBridge |
| **Real-time** | Kinesis Data Streams, DynamoDB Streams, WebSocket |
| **Near real-time** | Data Firehose |
| **Securely / without traversing the Internet** | VPC endpoint/PrivateLink, private subnet, KMS, IAM role |
| **Minimal code changes / quickly** | Lift-and-shift, cấu hình thay vì viết code mới (RDS read replica, ElastiCache, CloudFront) |
| **Temporary credentials** | IAM role, STS, Cognito Identity Pool |
| **Audit / who did what** | CloudTrail |
| **Compliance / configuration history** | AWS Config |

> 📝 Gạch chân (trong đầu) **2 thứ**: (1) yêu cầu kỹ thuật bắt buộc, (2) tiêu chí tối ưu (cost / ops / performance / time). Đáp án đúng phải thoả *cả hai*.

## 4. Kỹ thuật loại trừ

1. **Đọc câu hỏi cuối trước** (dòng "Which solution will meet these requirements…?") để biết tiêu chí, rồi mới đọc phần mô tả.
2. Loại đáp án **sai kỹ thuật** (dịch vụ không làm được việc đó: Lambda chạy 40 phút, NACL gắn vào instance…).
3. Loại đáp án **vi phạm best practice**: access key trong code, mở 0.0.0.0/0 cho port 22, dùng root user, tự viết script khi có dịch vụ managed.
4. Còn 2 đáp án → so theo **tiêu chí tối ưu** của đề.
5. Câu "chọn HAI/BA": mỗi đáp án được đánh giá độc lập; thường là các bước *bổ trợ nhau* của cùng một giải pháp.
6. Không chắc → **Flag for review**, chọn tạm một đáp án (không bỏ trống — sai không bị trừ điểm), đi tiếp.

### Quản lý thời gian

| Đề | Thời gian/câu | Có ESL +30 |
|---|---|---|
| Foundational (65 câu / 90 phút) | ~1,4 phút | ~1,8 phút |
| Associate (65 câu / 130 phút) | 2 phút | ~2,5 phút |
| Professional (75 câu / 180 phút) | 2,4 phút | 2,8 phút |

Mốc kiểm tra cho Professional: câu 25 ở phút ~60, câu 50 ở phút ~120, dành 20–30 phút cuối xem lại câu đã flag.

## 5. Checklist ngày thi online

Thi online qua **Pearson VUE OnVUE**. Bài thi có thể bị huỷ nếu vi phạm quy định — chuẩn bị kỹ:

**Trước ngày thi (≥ 1 ngày):**

- [ ] Chạy **System test** của OnVUE trên đúng máy, đúng mạng sẽ dùng
- [ ] Máy cá nhân (máy công ty thường bị chặn bởi VPN/proxy/phần mềm bảo mật)
- [ ] Tắt VPN, tắt các app chạy nền (Slack, Teams, OneDrive, phần mềm ghi màn hình), chỉ dùng **1 màn hình**
- [ ] Giấy tờ tuỳ thân còn hạn, **tên khớp chính xác** với tên trong tài khoản certification (hộ chiếu là an toàn nhất với tên tiếng Việt không dấu)
- [ ] Phòng riêng, cửa đóng, bàn trống hoàn toàn, không có giấy/bút/điện thoại trong tầm với

**Ngày thi:**

- [ ] Check-in sớm **30 phút** (mở trước 30 phút, trễ > 15 phút có thể mất lượt)
- [ ] Chụp ảnh khuôn mặt, giấy tờ, 4 góc phòng bằng điện thoại, sau đó cất điện thoại ngoài tầm tay
- [ ] Không đọc thành tiếng, không che miệng, không nhìn ra ngoài màn hình lâu
- [ ] Không có ai vào phòng trong suốt bài thi
- [ ] Không được nghỉ giữa giờ (trừ khi có accommodation)

**Thi tại test center:** mang giấy tờ tuỳ thân (thường 2 loại, 1 loại có ảnh), đến sớm 15–30 phút; được phát bảng ghi chú.

## 6. Sau khi thi

- Kết quả Pass/Fail chính thức trong **≤ 5 ngày làm việc** (thường vài giờ). Score report có điểm và đánh giá theo từng domain ("Meets / Needs improvement").
- **Đỗ:** nhận badge Credly → gắn LinkedIn; lấy **voucher 50%** trong mục *Benefits* cho đề tiếp theo; ghi ngày hết hạn (3 năm) vào lịch.
- **Trượt:** xem domain "Needs improvement", học lại phần đó, chờ **14 ngày** rồi thi lại. Điểm 650–700 thường chỉ cần thêm 2–3 tuần.
- Ghi lại các chủ đề lạ gặp trong đề (không chép câu hỏi — vi phạm NDA) và bổ sung vào sách này qua một commit `docs(cert): …`.

## Câu hỏi ôn tập

1. Đề hỏi "giải pháp nào đáp ứng yêu cầu với **ít vận hành nhất**", hai đáp án còn lại: (A) ECS trên EC2 với ASG, (B) ECS trên Fargate. Chọn gì?
2. Gặp câu không chắc chắn khi còn nhiều câu chưa làm, nên làm gì?
3. Vì sao nên chạy System test OnVUE trên đúng mạng sẽ dùng khi thi?

<details>
<summary>Đáp án</summary>

1. **B — Fargate**: không phải quản lý EC2 host, patch OS, scale cluster.
2. Chọn tạm đáp án hợp lý nhất, **Flag for review**, đi tiếp. Không bỏ trống vì sai không bị trừ điểm.
3. Mạng công ty/VPN/proxy có thể chặn kết nối của OnVUE hoặc làm rớt kết nối giữa bài, dẫn đến huỷ bài thi.

</details>
