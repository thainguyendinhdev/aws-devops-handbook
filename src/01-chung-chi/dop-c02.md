# AWS Certified DevOps Engineer – Professional (DOP-C02)

> **Mục tiêu:** ôn đề Professional cho DevOps/SRE: CI/CD, IaC, multi-account, high availability, observability, incident response và bảo mật tự động.
> **Cấp độ:** Professional · **Lệ phí:** 300 USD (150 USD nếu dùng voucher 50%) · **Thời gian:** 180 phút (+30 ESL) · **75 câu** (65 tính điểm) · **Điểm đỗ:** 750/1000
> **Trang chính thức:** [DevOps Engineer – Professional](https://aws.amazon.com/certification/certified-devops-engineer-professional/) · [Exam guide DOP-C02](https://docs.aws.amazon.com/aws-certification/latest/examguides/devops-engineer-professional-02.html) (cập nhật: 12/2026 — DOP-C02 vẫn là phiên bản hiện hành, chưa có thông báo DOP-C03)

## 1. Ai nên thi?

- DevOps/SRE/Platform engineer có **~2 năm** vận hành hệ thống trên AWS.
- Đã có DVA và/hoặc SOA (không bắt buộc nhưng nên). Đỗ DOP-C02 **gia hạn DVA, SOA và CLF**.
- Đây là chứng chỉ khớp nhất với nội dung Phần VI–IX của sách (ECS, Terraform, CI/CD, vận hành).

## 2. Cấu trúc đề

| Domain | Tỉ trọng |
|---|---|
| 1. SDLC Automation | **22%** |
| 2. Configuration Management and IaC | **17%** |
| 3. Resilient Cloud Solutions | **15%** |
| 4. Monitoring and Logging | **15%** |
| 5. Incident and Event Response | **14%** |
| 6. Security and Compliance | **17%** |

Đặc trưng đề Professional:

- Câu hỏi **rất dài** (6–12 dòng), 4–5 đáp án đều "chạy được", khác nhau ở chi tiết nhỏ.
- Trung bình **~2,4 phút/câu** (2,8 phút nếu có ESL +30). Quản lý thời gian là kỹ năng sống còn.
- Nhiều câu "chọn HAI/BA".

## 3. Kiến thức cần ôn theo domain

### Domain 1 — SDLC Automation (22%)

| Chủ đề | Điểm then chốt |
|---|---|
| CodePipeline | Stage/action, **manual approval**, cross-region action, cross-account pipeline (KMS key + artifact bucket policy + role), trigger từ GitHub (CodeStar/CodeConnections), pipeline V2 (trigger theo branch/tag, variables) |
| CodeBuild | `buildspec.yml`, cache S3/local, chạy trong VPC, test reports, batch build, build docker image push ECR |
| CodeDeploy | EC2/on-prem (in-place, blue/green với ASG), **Lambda** (canary/linear/all-at-once), **ECS blue/green** (2 target group, test listener, hooks `BeforeAllowTraffic`/`AfterAllowTraffic`), rollback theo CloudWatch alarm |
| ECS native | Rolling update (`minimumHealthyPercent`/`maximumPercent`), **deployment circuit breaker** (tự rollback), ECS native blue/green (2025+) |
| Chiến lược deploy | Rolling, immutable, blue/green, canary, feature flag (**AWS AppConfig**) |
| Artifact | ECR (image scanning, lifecycle policy, replication cross-region/account), CodeArtifact (npm/pip/maven proxy), S3 |
| GitHub Actions | OIDC federation tới IAM role (không dùng access key dài hạn) — xem [chương OIDC](../08-cicd/01-github-actions-oidc.md) |
| Test tự động | Unit/integration trong CodeBuild, test trên môi trường tạm, CodeGuru Reviewer (khái niệm), Amazon Q Developer |

### Domain 2 — Configuration Management and IaC (17%)

| Chủ đề | Điểm then chốt |
|---|---|
| CloudFormation nâng cao | Nested stack vs **cross-stack reference** (Export/ImportValue), **StackSets** (service-managed với Organizations, tự deploy vào account mới), **custom resource** (Lambda), macro, `cfn-hup`, **stack policy**, change set, drift, **rollback configuration** (alarm), Hooks, Guard |
| CDK | Construct L1/L2/L3, `cdk synth/diff/deploy`, CDK Pipelines (self-mutating) |
| SAM | Serverless, `DeploymentPreference` |
| Multi-account | **Organizations**, OU, **SCP**, **Control Tower** (Account Factory, controls), **IAM Identity Center**, delegated administrator |
| Cấu hình fleet | **Systems Manager**: State Manager, Patch Manager, Automation, Run Command, Parameter Store, Distributor, Inventory; OpsWorks đã ngừng (05/2024) |
| AMI pipeline | EC2 Image Builder (recipe, component, pipeline, phân phối cross-region/account) |
| Service Catalog | Portfolio/product cho team tự tạo tài nguyên chuẩn hoá |

### Domain 3 — Resilient Cloud Solutions (15%)

| Chủ đề | Điểm then chốt |
|---|---|
| HA/scaling | ASG (lifecycle hook, warm pool, instance refresh, mixed instances + Spot), ECS service auto scaling, DynamoDB auto scaling/on-demand, Aurora auto scaling replicas |
| Multi-region | Route 53 (failover, latency, ARC — Application Recovery Controller), **Aurora Global Database**, **DynamoDB Global Tables**, S3 CRR, ECR replication, CloudFront origin failover |
| DR | RPO/RTO 4 chiến lược, AWS Backup, Elastic Disaster Recovery |
| Decoupling | SQS, SNS, EventBridge, Kinesis, Step Functions (retry, catch) |

### Domain 4 — Monitoring and Logging (15%)

| Chủ đề | Điểm then chốt |
|---|---|
| CloudWatch | Agent, Logs Insights, metric filter, **cross-account observability**, **subscription filter** → Kinesis/Firehose → S3/OpenSearch, anomaly detection, composite alarm, dashboard, Synthetics (canary), RUM, Application Signals, Container Insights |
| Tập trung log | Log từ nhiều account về **log archive account**: CloudTrail organization trail, Config aggregator, CloudWatch Logs cross-account subscription |
| Tracing | X-Ray, ADOT (OpenTelemetry), Amazon Managed Prometheus/Grafana |
| Audit | CloudTrail (data event S3/Lambda, Lake, Insights), Config (rule, conformance pack, aggregator) |

### Domain 5 — Incident and Event Response (14%)

| Chủ đề | Điểm then chốt |
|---|---|
| Event-driven ops | **EventBridge** rule (event pattern từ AWS service, CloudTrail API call, Health) → Lambda / SSM Automation / Step Functions / SNS |
| Tự khắc phục | Config rule + **remediation** (SSM Automation document), GuardDuty finding → EventBridge → Lambda cô lập instance |
| Health | **AWS Health** events (scheduled maintenance, retirement), Health organizational view |
| Xử lý sự cố | **Systems Manager Incident Manager**, OpsCenter (OpsItem), runbook; ASG troubleshooting (lifecycle hook kẹt, launch failure), CodeDeploy fail, CloudFormation rollback failure |
| Lỗi deploy | Phân tích log CodeBuild/CodeDeploy, rollback tự động bằng alarm |

### Domain 6 — Security and Compliance (17%)

| Chủ đề | Điểm then chốt |
|---|---|
| IAM nâng cao | Permission boundary, SCP, session policy, ABAC (tag-based), cross-account role, **IAM Access Analyzer** (unused access, policy validation), resource-based policy |
| Secrets & key | Secrets Manager (rotation, cross-account), KMS (key policy, grant, multi-region key), ACM |
| Phát hiện & tuân thủ | **Security Hub** (standard CIS/FSBP, tổng hợp cross-account), GuardDuty (delegated admin), Inspector (ECR + EC2 + Lambda), Macie, Config conformance pack, Audit Manager |
| Network security | WAF, Shield Advanced, Network Firewall, Firewall Manager, VPC endpoint policy, SG reference |
| Pipeline security | Quét image (Inspector/ECR enhanced scanning), ký artifact, least privilege cho role CodeBuild/CodeDeploy |

## 4. Các cặp dễ nhầm

| A | B | Phân biệt |
|---|---|---|
| Nested stack | Cross-stack reference | Nested: tái sử dụng template, vòng đời gắn stack cha. Cross-stack: các stack độc lập chia sẻ output (Export) |
| StackSets self-managed | Service-managed | Service-managed dùng Organizations, tự deploy vào account mới trong OU |
| CodeDeploy ECS blue/green | ECS rolling + circuit breaker | Blue/green: 2 target group, test traffic, chuyển canary/linear, rollback tức thì. Rolling: thay dần task, circuit breaker rollback khi task không healthy |
| AppConfig | Parameter Store | AppConfig: feature flag/config có **validation + deployment strategy + rollback** theo alarm |
| Config rule | Security Hub | Config: đánh giá cấu hình tài nguyên. Security Hub: tổng hợp finding nhiều nguồn + security standards |
| Incident Manager | OpsCenter | Incident Manager: quản lý sự cố (on-call, escalation, response plan). OpsCenter: hàng đợi OpsItem vận hành |
| CloudWatch Synthetics | RUM | Synthetics: script giả lập user định kỳ. RUM: dữ liệu từ user thật trên trình duyệt |

## 5. Bẫy hay gặp

- ⚠️ Cross-account CodePipeline: artifact bucket phải dùng **KMS customer managed key** (không dùng AWS managed key mặc định), key policy cho account kia.
- ⚠️ CodeDeploy blue/green cho EC2 cần ASG; không hỗ trợ instance standalone dùng tag (chỉ in-place).
- ⚠️ ECR lifecycle policy xoá image cũ — cẩn thận khi rollback cần image cũ.
- ⚠️ Câu hỏi "ít vận hành nhất" → ưu tiên dịch vụ managed (Control Tower > tự dựng Organizations + StackSets).
- ⚠️ SCP không cấp quyền — chỉ giới hạn. Không ảnh hưởng management account.

## 6. Lab trong sách nên làm

| Lab | Domain |
|---|---|
| [Terraform: module, nhiều môi trường, nâng cao](../07-terraform/05-modules.md) | 2 |
| [GitHub Actions + OIDC](../08-cicd/01-github-actions-oidc.md), [Pipeline ECS](../08-cicd/02-pipeline-ecs.md), [Terraform CI](../08-cicd/03-terraform-ci.md), [Blue/Green](../08-cicd/04-blue-green.md) | 1 |
| [ECS vận hành](../06-ecs/06-ecs-van-hanh.md), [ECS scaling](../06-ecs/05-ecs-ec2-scaling.md) | 3, 4 |
| [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md), [Bảo mật](../09-van-hanh-bao-mat/04-bao-mat.md) | 4, 5, 6 |
| [Backup & DR](../09-van-hanh-bao-mat/05-backup-dr.md) | 3 |
| [Multi-account](../10-nang-cao/02-multi-account.md) | 2, 6 |

## 7. Tài nguyên

- [Exam guide DOP-C02](https://docs.aws.amazon.com/aws-certification/latest/examguides/devops-engineer-professional-02.html)
- Skill Builder: *Exam Prep Standard Course: DOP-C02*, *Official Practice Exam*
- Whitepaper: *Practicing Continuous Integration and Continuous Delivery on AWS*, *Blue/Green Deployments on AWS*, *Organizing Your AWS Environment Using Multiple Accounts*
- Khoá học: Stephane Maarek & Abhishek Singh (Udemy), Adrian Cantrill. Đề luyện: Tutorials Dojo

## 8. Câu hỏi mẫu

**Câu 1.** ECS service trên Fargate cần deploy phiên bản mới: chuyển 10% traffic, chờ 5 phút, nếu alarm lỗi 5xx không bật thì chuyển 100%; nếu bật thì rollback tự động. Giải pháp?
A. ECS rolling update với `minimumHealthyPercent=90` · B. CodeDeploy blue/green cho ECS với `CodeDeployDefault.ECSCanary10Percent5Minutes` + alarm · C. Route 53 weighted routing thủ công · D. Tạo service mới và xoá service cũ

**Câu 2.** Công ty có 50 account trong Organizations. Mỗi account mới tạo trong OU "Workloads" phải tự động có IAM role audit và Config rule chuẩn. Cách ít vận hành nhất?
A. Script Lambda chạy hằng ngày · B. CloudFormation StackSets service-managed với automatic deployment cho OU · C. Tạo thủ công · D. Terraform chạy local

**Câu 3.** Pipeline ở account Tools deploy CloudFormation sang account Prod. Deploy lỗi `AccessDenied` khi đọc artifact. Nguyên nhân hay gặp nhất?
A. Artifact bucket dùng AWS managed KMS key, account Prod không giải mã được · B. Thiếu manual approval · C. CodeBuild không có VPC · D. Thiếu stack policy

**Câu 4.** Cần tự động cô lập EC2 khi GuardDuty phát hiện instance đang giao tiếp với IP đào coin. Giải pháp?
A. EventBridge rule bắt finding GuardDuty → Lambda/SSM Automation đổi SG của instance sang SG cô lập · B. Kiểm tra GuardDuty console mỗi ngày · C. Config rule · D. Inspector

**Câu 5.** Team muốn bật/tắt tính năng mới cho 5% user, có validation cấu hình và rollback tự động khi alarm bật, không cần deploy lại code. Dùng gì?
A. Biến môi trường ECS · B. AWS AppConfig feature flags với deployment strategy + CloudWatch alarm · C. Parameter Store · D. S3 file cấu hình

**Câu 6.** (Chọn HAI) Tập trung log CloudWatch từ mọi account về một log archive account để phân tích bằng OpenSearch, gần real-time.
A. CloudWatch Logs subscription filter cross-account tới Firehose/Kinesis ở log account · B. Export log sang S3 hằng ngày · C. Firehose ở log account đẩy vào OpenSearch · D. CloudTrail Insights · E. Trusted Advisor

**Câu 7.** ASG dùng lifecycle hook `autoscaling:EC2_INSTANCE_TERMINATING` để upload log trước khi terminate. Một số instance bị terminate trước khi upload xong. Sửa thế nào?
A. Tăng heartbeat timeout của lifecycle hook / gọi `RecordLifecycleActionHeartbeat`, rồi `CompleteLifecycleAction` khi xong · B. Tắt scale-in · C. Dùng Spot · D. Giảm cooldown

**Câu 8.** Stack CloudFormation cập nhật lỗi và rollback cũng lỗi, stack ở trạng thái `UPDATE_ROLLBACK_FAILED` do một resource đã bị xoá tay. Làm gì?
A. Xoá stack · B. `ContinueUpdateRollback` với `ResourcesToSkip` · C. Tạo change set mới · D. Bật termination protection

**Câu 9.** Cần biết khi nào AWS lên lịch bảo trì (retirement) EC2 của mọi account và tự động tạo ticket. Dùng gì?
A. AWS Health (organizational view) events → EventBridge → Lambda tạo ticket · B. CloudTrail · C. Config · D. Trusted Advisor

**Câu 10.** Deploy ECS rolling update thường bị kẹt khi image mới lỗi khiến task liên tục crash. Muốn tự động dừng và rollback với ít thay đổi nhất?
A. Bật ECS deployment circuit breaker với rollback · B. Chuyển sang EC2 · C. Tăng `maximumPercent` · D. Viết Lambda theo dõi

<details>
<summary>Đáp án & giải thích</summary>

1. **B.** CodeDeploy ECS blue/green hỗ trợ cấu hình canary và rollback theo alarm. Rolling update không chia traffic theo %.
2. **B.** StackSets service-managed tự deploy vào account mới trong OU target.
3. **A.** Cross-account cần customer managed KMS key với key policy cho phép role ở account Prod, cùng bucket policy.
4. **A.** Mẫu event-driven remediation chuẩn.
5. **B.** AppConfig có feature flags, validator, deployment strategy, rollback theo alarm.
6. **A, C.** Subscription filter cross-account (destination) → Firehose → OpenSearch là kiến trúc chuẩn.
7. **A.** Lifecycle hook có heartbeat timeout; gia hạn bằng heartbeat và kết thúc bằng `CompleteLifecycleAction`.
8. **B.** `ContinueUpdateRollback` bỏ qua resource gây lỗi để đưa stack về `UPDATE_ROLLBACK_COMPLETE`.
9. **A.** AWS Health phát event qua EventBridge; organizational view gom toàn tổ chức.
10. **A.** Circuit breaker tự phát hiện deployment thất bại và rollback về revision trước.

</details>
