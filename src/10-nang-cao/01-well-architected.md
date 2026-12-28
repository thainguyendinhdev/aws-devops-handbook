# Well-Architected Framework

> **Mục tiêu:**
> - Nắm **6 trụ cột** của AWS Well-Architected và các nguyên tắc thiết kế chính
> - Biết cách đề thi "giấu" trụ cột trong câu hỏi (từ khoá → trụ cột → đáp án)
> - Tự review kiến trúc của mình bằng **Well-Architected Tool**
>
> **Liên quan chứng chỉ:** CLF, SAA (nền tảng của mọi câu hỏi), SAP, DOP
> **Chi phí lab:** 0 USD (Well-Architected Tool miễn phí)

## Khái niệm

Well-Architected Framework là bộ **câu hỏi + best practice** AWS đúc kết từ hàng nghìn kiến trúc khách hàng. Không phải tiêu chuẩn bắt buộc, mà là **cách đánh giá** một kiến trúc có "tốt" không và cần đánh đổi gì.

### Nguyên tắc chung

- Không đoán trước dung lượng — dùng Auto Scaling.
- Test ở quy mô production (dựng/huỷ môi trường theo nhu cầu).
- Tự động hoá để thử nghiệm kiến trúc dễ dàng (IaC).
- Kiến trúc tiến hoá — thay đổi nhỏ, thường xuyên, có thể đảo ngược.
- Quyết định dựa trên dữ liệu (metric, không phải cảm giác).
- Cải thiện qua game day.

### 6 trụ cột

```mermaid
mindmap
  root((Well-Architected))
    Operational Excellence
      IaC
      Thay đổi nhỏ, đảo ngược được
      Observability
      Runbook, postmortem
    Security
      Least privilege
      Truy vết mọi thứ
      Bảo mật mọi tầng
      Mã hoá at rest & in transit
    Reliability
      Tự phục hồi
      Scale ngang
      Multi-AZ
      Backup & DR đã test
    Performance Efficiency
      Dùng managed / serverless
      Đi toàn cầu trong vài phút
      Chọn đúng loại tài nguyên
    Cost Optimization
      Trả theo dùng
      Đo lường, gắn tag
      Rightsizing, Savings Plans
    Sustainability
      Hiệu suất sử dụng cao
      Graviton, managed services
      Giảm dữ liệu thừa
```

| Trụ cột | Câu hỏi cốt lõi | Best practice tiêu biểu | Dịch vụ AWS liên quan |
|---|---|---|---|
| **Operational Excellence** | Vận hành và cải tiến hệ thống thế nào? | IaC, CI/CD, thay đổi nhỏ thường xuyên, observability, runbook/playbook, rút kinh nghiệm sau sự cố | CloudFormation/Terraform, CodePipeline, CloudWatch, Systems Manager, X-Ray |
| **Security** | Bảo vệ dữ liệu, hệ thống, tài sản ra sao? | Identity mạnh (least privilege, không credential dài hạn), traceability, bảo mật mọi tầng, mã hoá, chuẩn bị ứng phó sự cố | IAM, Identity Center, KMS, CloudTrail, GuardDuty, WAF, Security Hub |
| **Reliability** | Hệ thống có làm đúng chức năng khi cần, và tự phục hồi? | Multi-AZ, Auto Scaling, health check, tự động phục hồi, quản lý quota, backup + DR có kiểm thử | ELB, ASG, RDS Multi-AZ, Route 53, AWS Backup, FIS |
| **Performance Efficiency** | Dùng tài nguyên hiệu quả khi nhu cầu thay đổi? | Chọn loại compute/storage/DB đúng workload, cache, CDN, serverless, đo đạc và thử nghiệm | CloudFront, ElastiCache, DynamoDB DAX, Graviton, Compute Optimizer |
| **Cost Optimization** | Đạt kết quả kinh doanh với chi phí thấp nhất? | Mô hình tiêu dùng (pay-as-you-go), gắn tag phân bổ chi phí, rightsizing, Savings Plans/Spot, tắt tài nguyên không dùng | Cost Explorer, Budgets, CUR, Savings Plans, Trusted Advisor |
| **Sustainability** | Giảm tác động môi trường? | Tối đa hoá mức sử dụng, dùng managed service, Graviton, xoá dữ liệu không cần, chọn region | Graviton, Fargate, S3 Intelligent-Tiering, Customer Carbon Footprint Tool |

### Từ khoá đề thi → trụ cột → hướng đáp án

| Đề viết | Trụ cột | Đáp án thường là |
|---|---|---|
| "*highly available*", "*fault tolerant*", "*survive AZ failure*" | Reliability | Multi-AZ, ALB + ASG, RDS Multi-AZ, Route 53 failover |
| "*least operational overhead*" | Operational Excellence | Managed/serverless (Fargate, Lambda, Aurora Serverless, DynamoDB) thay vì tự quản trị EC2 |
| "*most cost-effective*" | Cost Optimization | Spot cho job chịu gián đoạn, Savings Plans cho tải ổn định, S3 lifecycle, serverless cho tải thất thường |
| "*lowest latency for global users*" | Performance | CloudFront, Global Accelerator, DynamoDB Global Tables, read replica |
| "*decouple*" | Reliability + Performance | SQS, SNS, EventBridge |
| "*securely*", "*without credentials in code*" | Security | IAM role, Secrets Manager, KMS, VPC endpoint |
| "*audit*", "*who did what*" | Security | CloudTrail |
| "*automate*", "*repeatable*" | Operational Excellence | IaC, SSM Automation, EventBridge |

> 📝 **Thi:** Khi có 2 đáp án đều đúng về kỹ thuật, đáp án thắng thường là cái **ít vận hành hơn** (managed service) **và** đúng ràng buộc chính trong đề (chi phí / độ trễ / bảo mật). Đọc kỹ từ khoá ở **câu cuối** của đề.

### Lenses

Ngoài framework chung còn các **lens** chuyên biệt: Serverless, SaaS, Container Build, Data Analytics, Machine Learning, Generative AI, Financial Services, IoT… Mỗi lens bổ sung câu hỏi riêng cho loại workload đó.

## Sơ đồ

Áp các trụ cột vào kiến trúc web của sách:

```mermaid
flowchart LR
    U[User] --> CF[CloudFront + WAF<br/>🔐 Security · ⚡ Performance]
    CF --> ALB[ALB Multi-AZ<br/>🛡 Reliability]
    ALB --> ECS[ECS Fargate 2+ AZ<br/>Auto Scaling<br/>💰 Cost · 🛡 Reliability]
    ECS --> RDS[(RDS Multi-AZ<br/>mã hoá KMS<br/>🛡 🔐)]
    ECS --> CACHE[(ElastiCache<br/>⚡)]
    GH[GitHub Actions + Terraform<br/>⚙️ Operational Excellence] --> ECS
    CW[CloudWatch alarms, dashboard<br/>⚙️] -.-> ECS
    BK[AWS Backup cross-region<br/>🛡] -.-> RDS
```

## Thực hành

### Review kiến trúc bằng Well-Architected Tool

1. Console → **AWS Well-Architected Tool** → **Define workload**.
2. Name `demo-web`, Environment `Production`, Region `ap-northeast-1`, (tuỳ chọn) gắn *Application* từ myApplications.
3. **Lenses:** chọn *AWS Well-Architected Framework* (+ *Container Build Lens* nếu muốn).
4. **Start reviewing** → trả lời từng câu hỏi theo trụ cột, ví dụ:
   - *OPS 5: How do you reduce defects, ease remediation, and improve flow into production?*
   - *SEC 2: How do you manage authentication for people and machines?*
   - *REL 9: How do you back up data?*
   - *COST 6: How do you meet cost targets when you select resource type, size and number?*
5. Mỗi câu chọn những best practice bạn **đã** làm. Tool đánh dấu **High risk / Medium risk** cho phần còn thiếu.
6. **Save milestone** (chụp lại trạng thái) → **Generate report** (PDF) → tạo **improvement plan**.

Review lại sau mỗi thay đổi lớn hoặc mỗi quý; so sánh milestone để thấy tiến bộ.

> 💡 **Mẹo:** Dùng bảng câu hỏi Well-Architected làm **checklist trước khi go-live** ([chương 10.5](05-kien-truc-production.md)). Bạn sẽ thấy hầu hết các chương trong sách này tương ứng với một nhóm câu hỏi.

### Bài tập tự đánh giá

Với stack đã dựng ở chương 7.6 + 8.2, tự trả lời:

| # | Câu hỏi | Trạng thái của bạn |
|---|---|---|
| 1 | Có mất dịch vụ khi 1 AZ chết không? | ☐ |
| 2 | Có credential dài hạn nào trong repo / GitHub Secrets không? | ☐ |
| 3 | Khôi phục DB về 1 giờ trước mất bao lâu? Đã thử chưa? | ☐ |
| 4 | Ai được báo khi 5xx tăng? Bao lâu thì biết? | ☐ |
| 5 | Chi phí theo môi trường (dev/prd) xem được ở đâu? Có tag không? | ☐ |
| 6 | Deploy lỗi thì rollback thế nào, mất bao lâu? | ☐ |
| 7 | Task có đang dư CPU/memory > 50% không? | ☐ |

## Kiểm tra kết quả

- Workload có ít nhất 1 milestone và báo cáo PDF.
- Danh sách *High risk issues* đã chuyển thành ticket công việc.

## Dọn dẹp tài nguyên

Không tốn phí. Có thể xoá workload nếu chỉ thử nghiệm: **Workloads → chọn → Delete**.

## Ghi nhớ cho kỳ thi

- Thuộc tên **6 trụ cột** (Sustainability được thêm vào 12/2021).
- CLF hỏi định nghĩa trụ cột và nguyên tắc; SAA/SAP hỏi tình huống — đáp án tối ưu theo trụ cột mà đề nhấn mạnh.
- Well-Architected Tool: miễn phí, review workload theo lens, milestone, improvement plan, chia sẻ cho account khác.
- Liên quan: **Trusted Advisor** (kiểm tra tự động theo 5 nhóm: cost, performance, security, fault tolerance, service limits — bản đầy đủ cần Business Support trở lên), **AWS Health Dashboard**, **Compute Optimizer**.

## Câu hỏi ôn tập

**1.** "Thực hiện thay đổi nhỏ, thường xuyên, có thể đảo ngược" thuộc trụ cột nào?

<details><summary>Đáp án</summary>

**Operational Excellence**.
</details>

**2.** Công ty muốn biết chi phí từng team trên cùng một account. Best practice thuộc trụ cột Cost Optimization nào?

<details><summary>Đáp án</summary>

Thực hành **cloud financial management / expenditure awareness**: gắn **cost allocation tags** (ví dụ `Team`, `Env`), kích hoạt tag trong Billing, phân tích bằng Cost Explorer / CUR; tốt hơn nữa là tách account theo team.
</details>

**3.** Một kiến trúc chạy 1 EC2 duy nhất với DB cài trên cùng máy. Trụ cột nào bị vi phạm rõ nhất và cải thiện ra sao?

<details><summary>Đáp án</summary>

**Reliability** (single point of failure). Tách DB sang RDS Multi-AZ, app chạy trong ASG ≥ 2 instance trên nhiều AZ sau ALB (hoặc ECS Fargate).
</details>

**4.** Dịch vụ nào giúp đánh giá miễn phí một workload theo framework và tạo improvement plan?

<details><summary>Đáp án</summary>

**AWS Well-Architected Tool**.
</details>
