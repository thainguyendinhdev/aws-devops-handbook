# AWS Certified CloudOps Engineer – Associate (SOA-C03)

> **Mục tiêu:** ôn đề dành cho người vận hành hệ thống trên AWS: monitoring, độ tin cậy, tự động hoá deploy, bảo mật vận hành, networking.
> **Cấp độ:** Associate · **Lệ phí:** 150 USD · **Thời gian:** 130 phút (+30 ESL) · **65 câu** · **Điểm đỗ:** 720/1000
> **Trang chính thức:** [aws.amazon.com/certification](https://aws.amazon.com/certification/) → CloudOps Engineer – Associate · [Exam guide SOA-C03](https://docs.aws.amazon.com/aws-certification/latest/sysops-administrator-associate-03/sysops-administrator-associate-03.html) · [So sánh SOA-C02 ↔ C03](https://docs.aws.amazon.com/aws-certification/latest/sysops-administrator-associate-03/sysops-administrator-associate-03-comparison.html) (cập nhật: 12/2026)

> 📝 **Đổi tên:** "SysOps Administrator – Associate (SOA-C02)" được thay bằng **"CloudOps Engineer – Associate (SOA-C03)"** từ **30/09/2025**. Mã đề vẫn bắt đầu bằng SOA. Người có chứng chỉ SysOps cũ vẫn giữ hiệu lực đến hết hạn.
>
> Khác biệt lớn nhất so với C02: **bỏ phần thi lab (exam labs)** từ 2023 — giờ chỉ có câu trắc nghiệm; nội dung mở rộng sang **container (ECS/EKS)**, multi-account, IaC (CloudFormation, CDK, Terraform ở mức khái niệm) và tối ưu hiệu năng.

## 1. Ai nên thi?

- SRE, infra/ops engineer, DevOps junior: người **trực hệ thống**, xử lý alarm, patch, backup, scale.
- Developer muốn hiểu vận hành để tiến tới DOP-C02.
- Khó hơn SAA ở chỗ hỏi **chi tiết cấu hình** (metric nào, agent nào, setting nào) chứ không chỉ chọn dịch vụ.

## 2. Cấu trúc đề

| Domain | SOA-C03 | (SOA-C02) |
|---|---|---|
| 1. Monitoring, Logging, Analysis, Remediation, and Performance Optimization | **22%** | 20% |
| 2. Reliability and Business Continuity | **22%** | 16% |
| 3. Deployment, Provisioning, and Automation | **22%** | 18% |
| 4. Security and Compliance | **16%** | 16% |
| 5. Networking and Content Delivery | **18%** | 18% |

(Domain "Cost and Performance Optimization" 12% của C02 đã được gộp vào Domain 1.)

## 3. Kiến thức cần ôn theo domain

### Domain 1 — Monitoring, Logging, Analysis, Remediation, Performance (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| CloudWatch Metrics | Basic monitoring EC2 = 5 phút, detailed = 1 phút. **Memory và disk usage KHÔNG có sẵn** → cài **CloudWatch Agent**. Custom metric, high-resolution, metric math |
| CloudWatch Alarms | State OK/ALARM/INSUFFICIENT_DATA; action: SNS, Auto Scaling, **EC2 action (recover/reboot/stop)**, Systems Manager; composite alarm; anomaly detection |
| CloudWatch Logs | Agent gửi log, retention, metric filter, **Logs Insights**, subscription filter → Firehose/Lambda/OpenSearch, export S3, Live Tail |
| Container | **Container Insights** cho ECS/EKS (CPU/memory task/pod) |
| Tự khắc phục | EventBridge rule → Lambda/SSM Automation; **SSM Automation runbook** (`AWS-RestartEC2Instance`…); Config rule + **auto remediation** |
| Truy vết | CloudTrail (management vs data event, CloudTrail Lake, Insights), Config (timeline cấu hình), X-Ray |
| Hiệu năng | EBS gp3 tăng IOPS/throughput độc lập với dung lượng; EC2 Compute Optimizer; RDS Performance Insights / Database Insights; S3 Transfer Acceleration, multipart; CloudFront cache hit ratio |
| Chi phí | Cost Explorer, Budgets + budget action, tags, Trusted Advisor, Compute Optimizer |

### Domain 2 — Reliability and Business Continuity (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| Scaling | ASG: dynamic (target tracking), scheduled, predictive; warm pool; instance refresh; lifecycle hook; health check grace period |
| Load balancing | ALB/NLB health check, cross-zone load balancing, deregistration delay (connection draining), sticky session |
| Caching | ElastiCache, CloudFront, DAX, RDS Proxy (connection pooling) |
| HA DB | RDS Multi-AZ (instance & cluster), Aurora replicas & auto failover, read replica promote |
| Backup | **AWS Backup** (backup plan, vault, cross-region/cross-account copy, Vault Lock), EBS snapshot + **Data Lifecycle Manager**, RDS automated backup (PITR, 1–35 ngày) vs manual snapshot, S3 versioning + replication |
| DR | RPO/RTO; backup & restore, pilot light, warm standby, active-active; **AWS Elastic Disaster Recovery (DRS)**; Route 53 failover + health check |

### Domain 3 — Deployment, Provisioning, and Automation (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| AMI | Tạo AMI, copy cross-region, share cross-account (KMS key), **EC2 Image Builder** pipeline |
| CloudFormation | Stack, parameters, mappings, conditions, outputs/export, **change set**, **drift detection**, **StackSets** (nhiều account/region), `DeletionPolicy: Retain/Snapshot`, `UpdateReplacePolicy`, cfn-init/cfn-signal + `CreationPolicy`, lỗi `UPDATE_ROLLBACK_FAILED` |
| IaC khác | AWS CDK, Terraform (khái niệm), AWS Service Catalog |
| Systems Manager | **Session Manager** (thay SSH, không mở port 22), **Run Command**, **Patch Manager** (patch baseline, maintenance window), State Manager, Parameter Store, Inventory, Fleet Manager |
| Container | ECS service update, ECR lifecycle policy, EKS (khái niệm) |
| Tự động hoá | EventBridge Scheduler, Lambda, SSM Automation, RAM (Resource Access Manager — chia sẻ subnet/TGW cross-account) |

### Domain 4 — Security and Compliance (16%)

| Chủ đề | Điểm then chốt |
|---|---|
| IAM | Policy simulator, **Access Analyzer**, credential report, access advisor, MFA, permission boundary, SCP |
| Multi-account | Organizations, Control Tower (guardrail/control), IAM Identity Center |
| Mã hoá | KMS (key rotation tự động hằng năm, key policy, grant), ACM (gia hạn tự động — chứng chỉ import thì không), EBS default encryption |
| Phát hiện | GuardDuty, Security Hub, Inspector, Macie, Config conformance pack, Trusted Advisor |
| Log bảo mật | CloudTrail multi-region trail + log file validation, S3 server access log, VPC Flow Logs |

### Domain 5 — Networking and Content Delivery (18%)

| Chủ đề | Điểm then chốt |
|---|---|
| VPC | CIDR, subnet, route table, IGW, **NAT Gateway** (per AZ cho HA), SG vs NACL (ephemeral port 1024–65535 cho NACL outbound) |
| Kết nối | VPC Peering (không transitive), **Transit Gateway**, Site-to-Site VPN, Direct Connect, **VPC Endpoint** (Gateway/Interface), PrivateLink |
| Troubleshoot | **VPC Flow Logs** (ACCEPT/REJECT), **Reachability Analyzer**, Network Access Analyzer |
| DNS | Route 53 hosted zone public/private, record (A, AAAA, CNAME, **Alias**), routing policy, health check, Resolver (inbound/outbound endpoint cho hybrid DNS) |
| CDN | CloudFront: origin, behavior, cache policy, TTL, **invalidation**, OAC, signed URL/cookie, geo restriction; S3 static website |
| Bảo vệ | WAF (web ACL, rate-based rule, managed rules), Shield Advanced, Network Firewall |

## 4. Các tình huống vận hành hay ra đề

| Triệu chứng | Nguyên nhân/giải pháp thường gặp |
|---|---|
| Không thấy metric RAM của EC2 | Cài CloudWatch Agent + IAM role `CloudWatchAgentServerPolicy` |
| EC2 không SSH được, muốn bỏ port 22 | Session Manager: SSM Agent + role `AmazonSSMManagedInstanceCore` + đường ra endpoint SSM (NAT hoặc Interface endpoint) |
| EC2 hỏng phần cứng (status check system failed) | Alarm `StatusCheckFailed_System` → action **EC2 recover** |
| Stack CloudFormation bị sửa tay trên Console | **Drift detection** |
| Xoá stack nhưng phải giữ DB | `DeletionPolicy: Snapshot` hoặc `Retain` |
| Instance mới trong ASG bị terminate liên tục | Health check grace period quá ngắn / app khởi động chậm |
| NACL cho phép 443 inbound nhưng client vẫn timeout | NACL **stateless**: thiếu rule outbound cho ephemeral port |
| Private subnet không ra Internet | Thiếu route `0.0.0.0/0 → NAT Gateway`, hoặc NAT đặt ở private subnet |
| Cập nhật nội dung CloudFront chưa thấy | TTL cache → tạo **invalidation** hoặc dùng tên file có version |
| Patch hàng trăm EC2 định kỳ | SSM Patch Manager + Maintenance Window |
| Cảnh báo khi ai đó tắt CloudTrail | EventBridge rule cho API `StopLogging` → SNS; hoặc Config rule |

## 5. Bẫy hay gặp

- ⚠️ "Monitor memory/disk" → luôn cần **CloudWatch Agent**, không có metric mặc định.
- ⚠️ **Reboot** EC2 giữ nguyên host & public IP; **stop/start** chuyển host, mất public IP (trừ Elastic IP), mất dữ liệu instance store.
- ⚠️ ACM tự gia hạn chứng chỉ do ACM cấp; chứng chỉ **import** phải tự gia hạn (Config rule `acm-certificate-expiration-check`).
- ⚠️ VPC Peering **không transitive** và không cho CIDR trùng nhau.
- ⚠️ CloudTrail mặc định chỉ lưu 90 ngày event history (management event) — muốn lâu hơn phải tạo trail ghi vào S3.

## 6. Lab trong sách nên làm

| Lab | Domain |
|---|---|
| [CloudWatch: logs, metrics, alarms](../09-van-hanh-bao-mat/01-cloudwatch.md) | 1 |
| [Systems Manager (SSM)](../04-ec2/05-ssm.md) | 3, 4 |
| [AMI, User Data, Launch Template](../04-ec2/03-ami-launch-template.md), [Auto Scaling](../04-ec2/04-auto-scaling.md) | 2, 3 |
| [VPC](../03-networking/01-vpc.md), [SG & NACL](../03-networking/02-security-group-nacl.md), [Route 53](../03-networking/03-route53.md), [CloudFront](../03-networking/05-cloudfront-acm.md) | 5 |
| [Backup & DR](../09-van-hanh-bao-mat/05-backup-dr.md) | 2 |
| [WAF, GuardDuty, CloudTrail](../09-van-hanh-bao-mat/04-bao-mat.md), [KMS](../09-van-hanh-bao-mat/03-kms.md) | 4 |
| [ECS vận hành](../06-ecs/06-ecs-van-hanh.md), [Terraform](../07-terraform/01-gioi-thieu.md) | 1, 3 |

## 7. Tài nguyên

- [Exam guide SOA-C03](https://docs.aws.amazon.com/aws-certification/latest/sysops-administrator-associate-03/sysops-administrator-associate-03.html) và [bảng so sánh C02 ↔ C03](https://docs.aws.amazon.com/aws-certification/latest/sysops-administrator-associate-03/sysops-administrator-associate-03-comparison.html)
- Skill Builder: *Exam Prep Standard Course: CloudOps Engineer – Associate*, *Official Practice Question Set*
- Workshop: *One Observability Workshop*, *AWS Systems Manager Workshop* (workshops.aws)
- Khoá học: Stephane Maarek, Adrian Cantrill. Đề luyện: Tutorials Dojo (đã có bộ SOA-C03)

## 8. Câu hỏi mẫu

**Câu 1.** Team cần cảnh báo khi memory của EC2 Linux vượt 80%. Cần làm gì đầu tiên?
A. Bật detailed monitoring · B. Cài và cấu hình CloudWatch Agent · C. Bật VPC Flow Logs · D. Dùng Trusted Advisor

**Câu 2.** EC2 bị lỗi `StatusCheckFailed_System`. Cách tự động khôi phục instance (giữ instance ID, private IP, EBS)?
A. Alarm với action EC2 Recover · B. Auto Scaling replace · C. Lambda tạo instance mới · D. Reboot thủ công

**Câu 3.** Công ty cấm mở port 22 nhưng admin vẫn cần shell vào EC2 private subnet (không có NAT). Cần gì? (Chọn HAI)
A. SSM Agent + instance profile có `AmazonSSMManagedInstanceCore` · B. Interface VPC endpoints cho `ssm`, `ssmmessages`, `ec2messages` · C. Bastion host · D. Elastic IP · E. Mở port 443 inbound từ 0.0.0.0/0

**Câu 4.** Ai đó sửa Security Group được tạo bởi CloudFormation trực tiếp trên Console. Phát hiện bằng cách nào?
A. CloudFormation drift detection · B. Change set · C. StackSets · D. Rollback trigger

**Câu 5.** Stack chứa RDS production. Yêu cầu: khi xoá stack phải giữ lại snapshot DB. Cấu hình?
A. `DeletionPolicy: Snapshot` trên resource RDS · B. Termination protection · C. Stack policy · D. `CreationPolicy`

**Câu 6.** NACL của public subnet cho phép inbound TCP 443 từ 0.0.0.0/0, outbound chỉ cho TCP 443. Người dùng không truy cập được web. Nguyên nhân?
A. SG chặn · B. Thiếu outbound rule cho ephemeral port 1024–65535 · C. Thiếu IGW · D. Thiếu NAT Gateway

**Câu 7.** Cần patch OS cho 300 EC2 vào 2h sáng Chủ nhật hằng tuần và có báo cáo compliance. Dùng gì?
A. Cron trên mỗi EC2 · B. SSM Patch Manager + Maintenance Window · C. EC2 Image Builder · D. AWS Config

**Câu 8.** Sau khi deploy ảnh mới lên S3 (origin của CloudFront), user vẫn thấy ảnh cũ. Cách nhanh nhất để user thấy ảnh mới?
A. Tạo CloudFront invalidation cho đường dẫn ảnh · B. Xoá distribution · C. Bật S3 versioning · D. Đổi origin

**Câu 9.** Cần backup tập trung EBS, RDS, DynamoDB, EFS của 20 account, copy sang region khác, và không ai (kể cả root) xoá được backup trong 1 năm. Giải pháp?
A. Script snapshot bằng Lambda · B. AWS Backup với backup policy của Organizations, cross-region copy và Vault Lock (compliance mode) · C. S3 replication · D. Data Lifecycle Manager

**Câu 10.** ASG liên tục terminate instance mới ngay sau khi launch vì ALB health check fail; app mất 4 phút để khởi động. Sửa thế nào?
A. Tăng health check grace period > 4 phút · B. Tắt health check · C. Giảm deregistration delay · D. Đổi sang NLB

<details>
<summary>Đáp án & giải thích</summary>

1. **B.** Memory là metric trong OS — cần CloudWatch Agent. Detailed monitoring chỉ tăng tần suất metric có sẵn.
2. **A.** EC2 recover action giữ instance ID, private IP, Elastic IP, EBS, chuyển sang host khoẻ.
3. **A, B.** Session Manager cần agent + quyền IAM + đường kết nối tới endpoint SSM (không có NAT → Interface endpoints).
4. **A.** Drift detection so sánh cấu hình thực tế với template.
5. **A.** `DeletionPolicy: Snapshot` tạo snapshot trước khi xoá resource.
6. **B.** NACL stateless: response trả về client dùng ephemeral port nên cần outbound 1024–65535.
7. **B.** Patch Manager + Maintenance Window + báo cáo compliance trong SSM.
8. **A.** Invalidation xoá cache ở edge. Về lâu dài nên đặt tên file có version/hash.
9. **B.** AWS Backup hỗ trợ policy qua Organizations, cross-region/cross-account copy, Vault Lock chống xoá.
10. **A.** Grace period cho instance đủ thời gian khởi động trước khi ASG đánh giá health.

</details>
