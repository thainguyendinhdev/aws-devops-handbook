# Các chứng chỉ khác

> **Mục tiêu:** biết nhanh các chứng chỉ AWS còn lại (AI, Data, Professional, Specialty), các đề đã nghỉ, và chứng chỉ **HashiCorp Terraform Associate** bổ trợ cho Phần VII.
> **Cập nhật:** 12/2026. Các đề AI/ML thay đổi nhanh — luôn kiểm tra trang chính thức trước khi đăng ký.

## 1. Bản đồ nhanh

| Mã | Tên | Cấp | Lệ phí | Thời gian / số câu | Ai nên thi | Liên quan sách |
|---|---|---|---|---|---|---|
| AIF-C01 | AI Practitioner | Foundational | 100 USD | 90 phút / 65 | Mọi vai trò cần hiểu AI/GenAI | Thấp |
| AIB-C01 | AI Business Strategist *(mới)* | Foundational | 100 USD (beta 50) | Beta: 170 phút / 85 | Quản lý, người ra quyết định AI | Thấp |
| DEA-C01 | Data Engineer – Associate | Associate | 150 USD | 130 phút / 65 | Data engineer | Thấp |
| MLA-C02 | Machine Learning Engineer – Associate | Associate | 150 USD (beta 75) | Beta: 170 phút / 85 | ML engineer | Thấp |
| SAP-C03 | Solutions Architect – Professional | Professional | 300 USD | 180 phút / 75 | Architect | Cao |
| AIP-C01 | Generative AI Developer – Professional | Professional | 300 USD | 180 phút / 75 | Developer xây app GenAI | Trung bình |
| SCS-C03 | Security – Specialty | Specialty | 300 USD | 170 phút / 65 | Security engineer | Cao (Phần IX) |
| ANS-C01 | Advanced Networking – Specialty | Specialty | 300 USD | 170 phút / 65 | Network engineer | Trung bình — **nghỉ sau 31/12/2026** |
| Terraform Associate (004) | HashiCorp Certified: Terraform Associate | (HashiCorp) | 70,50 USD | 60 phút / ~57 | Bất kỳ ai dùng Terraform | **Rất cao (Phần VII)** |

## 2. AWS Certified AI Practitioner (AIF-C01)

- **Nội dung:** khái niệm AI/ML/deep learning, GenAI (foundation model, prompt engineering, RAG, fine-tuning), dịch vụ AI của AWS (Bedrock, SageMaker AI, Amazon Q, Rekognition, Comprehend…), Responsible AI, bảo mật & governance cho AI.
- **Domain:** Fundamentals of AI and ML (20%) · Fundamentals of Generative AI (24%) · Applications of Foundation Models (28%) · Guidelines for Responsible AI (14%) · Security, Compliance, and Governance for AI Solutions (14%).
- **Dạng câu mới:** ngoài multiple choice/response còn có **ordering, matching, case study**.
- **Khi nào thi:** muốn có chứng chỉ AI cơ bản, hoặc trước khi học AIP-C01. Có thể thay CLF nếu bạn quan tâm AI hơn.
- [Trang chính thức](https://aws.amazon.com/certification/certified-ai-practitioner/)

## 3. AWS Certified AI Business Strategist (AIB-C01) — mới 2026

- Đề **không thiên về kỹ thuật**: chiến lược ứng dụng AI, đánh giá use case, ROI, quản trị rủi ro.
- Beta từ **29/09/2026** (85 câu, 170 phút, 50 USD); giá chuẩn 100 USD, điểm đỗ 700.
- ⚠️ Thông tin mới, chi tiết có thể đã thay đổi khi đề chính thức (GA) — kiểm tra lại trang chứng chỉ.

## 4. AWS Certified Data Engineer – Associate (DEA-C01)

- **Domain:** Data Ingestion and Transformation (34%) · Data Store Management (26%) · Data Operations and Support (22%) · Data Security and Governance (18%).
- **Dịch vụ trọng tâm:** Glue (ETL, Data Catalog, crawler), Kinesis/MSK, Data Firehose, Redshift, Athena, EMR, Lake Formation, Step Functions/MWAA (Airflow), DMS, S3 data lake (partition, Parquet).
- **Thay thế** cho Data Analytics Specialty và Database Specialty đã nghỉ.
- [Trang chính thức](https://aws.amazon.com/certification/certified-data-engineer-associate/)

## 5. AWS Certified Machine Learning Engineer – Associate (MLA-C02)

- **Lịch sử:** MLA-C01 (2024) → MLA-C02. Bản tiếng Anh của MLA-C01 nhận thí sinh tới **28/09/2026**; **MLA-C02 beta** từ 29/09/2026; **GA từ 14/01/2027** cho mọi ngôn ngữ.
- **Nội dung:** chuẩn bị dữ liệu, train/tune/deploy model trên **SageMaker AI**, MLOps (pipeline, model registry, monitoring), bảo mật; phiên bản C02 tăng nội dung GenAI.
- Thay thế cho **Machine Learning – Specialty (MLS-C01)** đã nghỉ ngày 31/03/2026.
- [Trang chính thức](https://aws.amazon.com/certification/certified-machine-learning-engineer-associate/)

## 6. AWS Certified Solutions Architect – Professional (SAP-C03)

- **Phiên bản:** SAP-C02 nhận thí sinh tới **16/11/2026**; **SAP-C03** từ **17/11/2026**.
- **Thay đổi chính của C03:** từ 4 domain thành **5 domain**; bảo mật thành domain riêng (~25%); nội dung **GenAI được tính điểm** (thiết kế tích hợp Bedrock, kiến trúc agent với Bedrock AgentCore, RAG, Guardrails).
- **Domain (theo nguồn luyện thi, chưa đối chiếu PDF chính thức):** Architecture Design and Implementation Built for the Cloud (25%) · Security, Compliance, and Governance (25%) · Cost-Optimized Architecture Design (15%) · Resilience, Migration, and Business Continuity (15%) · domain còn lại (20%) — xem exam guide.
- **Kiến thức:** multi-account (Organizations, Control Tower, SCP, RAM), hybrid network (Direct Connect, Transit Gateway, PrivateLink), migration (MGN, DMS, Migration Hub), DR multi-region, tối ưu chi phí ở quy mô tổ chức.
- **Khó nhất trong các đề AWS** về độ dài câu hỏi; thường cần SAA + 2 năm kinh nghiệm thiết kế. Đỗ SAP gia hạn SAA.
- [Trang chính thức](https://aws.amazon.com/certification/certified-solutions-architect-professional/)

## 7. AWS Certified Generative AI Developer – Professional (AIP-C01)

- Công bố 10/2025, mở đăng ký chuẩn đầu 2026.
- **Nội dung:** xây ứng dụng GenAI production trên **Amazon Bedrock**: chọn model, prompt engineering, **RAG** (Knowledge Bases, vector store: OpenSearch Serverless, Aurora pgvector…), agent (Bedrock Agents/AgentCore), Guardrails, đánh giá model, tối ưu chi phí/độ trễ, bảo mật và giám sát.
- Format phổ biến được báo cáo: 75 câu, 180 phút, 300 USD, điểm đỗ 750. ⚠️ Các nguồn khác nhau về số domain và tỉ trọng — đọc [exam guide chính thức](https://docs.aws.amazon.com/aws-certification/latest/ai-professional-01/ai-professional-01.html).
- **Khi nào thi:** developer đã có DVA/SAA và đang làm sản phẩm dùng LLM.
- [Trang chính thức](https://aws.amazon.com/certification/certified-generative-ai-developer-professional/)

## 8. AWS Certified Security – Specialty (SCS-C03)

- **Phiên bản:** SCS-C02 nhận thí sinh tới 01/12/2025; **SCS-C03** mở đăng ký từ 18/11/2025.
- **Thay đổi:** tách riêng domain **Detection** và **Incident Response**; thêm nội dung bảo mật cho GenAI/ML.
- **Kiến thức:** IAM nâng cao (policy evaluation đa tầng: SCP, RCP, permission boundary, session policy, resource policy), KMS sâu (key policy, grant, multi-region key, CloudHSM), log & detection (CloudTrail, GuardDuty, Security Hub, Detective, Security Lake), incident response (cô lập EC2, forensic snapshot), network security (WAF, Network Firewall, Shield), data protection (Macie, S3 Object Lock).
- **Khi nào thi:** sau SAA (hoặc SOA); rất hữu ích cho người phụ trách bảo mật hạ tầng. Phần [Vận hành & Bảo mật](../09-van-hanh-bao-mat/04-bao-mat.md) của sách là điểm khởi đầu.
- [Trang chính thức](https://aws.amazon.com/certification/certified-security-specialty/)

## 9. AWS Certified Advanced Networking – Specialty (ANS-C01) — sắp nghỉ

- **Ngày thi cuối: 31/12/2026** (ban đầu thông báo 25/08/2026, sau đó được lùi). AWS không công bố đề thay thế.
- Chứng chỉ đã đạt vẫn còn hiệu lực đủ 3 năm.
- ⚠️ Không nên bắt đầu ôn đề này từ bây giờ. Kiến thức networking nâng cao vẫn quan trọng và được đưa vào SAP-C03/SOA-C03.

## 10. Các đề đã nghỉ

| Đề | Nghỉ | Học gì thay |
|---|---|---|
| Machine Learning – Specialty (MLS-C01) | 31/03/2026 | MLA-C02, AIP-C01 |
| Data Analytics – Specialty (DAS-C01) | 04/2024 | DEA-C01 |
| Database – Specialty (DBS-C01) | 04/2024 | DEA-C01, SAA/SAP |
| SAP on AWS – Specialty (PAS-C01) | 04/2024 | — |
| SysOps Administrator – Associate (SOA-C02) | 09/2025 | SOA-C03 CloudOps Engineer |
| Security – Specialty (SCS-C02) | 12/2025 | SCS-C03 |
| Advanced Networking – Specialty (ANS-C01) | 31/12/2026 | — |

## 11. HashiCorp Certified: Terraform Associate (004)

Không phải chứng chỉ AWS nhưng **rất đáng thi** nếu bạn dùng Terraform (Phần VII):

| Thông tin | Chi tiết (cập nhật: 12/2026) |
|---|---|
| Phiên bản | **004** (thay 003 từ 01/2026), kiểm tra trên **Terraform 1.12** |
| Lệ phí | 70,50 USD + thuế |
| Thời gian | 60 phút, ~57 câu (multiple choice, multiple select, true/false) |
| Hình thức | Online proctored |
| Hiệu lực | **2 năm** |
| Điểm đỗ | HashiCorp không công bố (thường ước ~70%) |
| Trang chính thức | [developer.hashicorp.com/certifications/terraform-associate](https://developer.hashicorp.com/certifications/terraform-associate) |

**Nội dung ôn:**

- IaC concepts, lợi ích Terraform, so sánh với tool khác
- Workflow: `init` → `validate` → `plan` → `apply` → `destroy`, `fmt`
- Provider, resource, data source, variable, output, locals, **module** (registry, version constraint)
- **State**: mục đích, remote backend, locking, `terraform state` subcommands, `import` block, `moved`/`removed` block, sensitive data trong state
- Meta-argument: `count`, `for_each`, `depends_on`, `lifecycle`, `provider` alias
- Expressions: function, dynamic block, conditional, `for` expression, type constraint, validation, `check` block
- HCP Terraform (Terraform Cloud): workspace, remote run, VCS integration, Sentinel/OPA policy, variable set
- Debug: `TF_LOG`, `terraform console`, `terraform test`

> 💡 Làm hết các lab Phần VII ([Giới thiệu](../07-terraform/01-gioi-thieu.md) → [Nâng cao](../07-terraform/08-nang-cao.md)) + đọc [Terraform Associate study guide](https://developer.hashicorp.com/terraform/tutorials/certification-004) là đủ để thi. Cheat sheet: [Phụ lục Terraform](../phu-luc/cheat-sheet-terraform.md).

## Câu hỏi ôn tập

1. Bạn đang có ML Specialty đạt năm 2024. Năm 2027 muốn gia hạn thì thi đề nào?
2. Bạn là DevOps đã có SAA, muốn thêm một chứng chỉ chuyên sâu ngoài DOP. Chọn giữa SCS-C03 và ANS-C01?
3. Chứng chỉ Terraform Associate có hiệu lực bao lâu?

<details>
<summary>Đáp án</summary>

1. MLS-C01 đã nghỉ nên không thể thi lại cùng đề. Chọn chứng chỉ mới phù hợp: **MLA-C02** (Associate) hoặc **AIP-C01** (Professional). Chứng chỉ MLS cũ vẫn hiệu lực tới hết 3 năm.
2. **SCS-C03** — ANS-C01 nghỉ sau 31/12/2026.
3. **2 năm** (khác với 3 năm của AWS).

</details>
