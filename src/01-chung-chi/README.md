# Tổng quan chứng chỉ AWS

> **Mục tiêu:**
> - Biết AWS hiện có những chứng chỉ nào, mỗi cái dành cho ai
> - Chọn được lộ trình thi phù hợp với vai trò (Developer, DevOps, Architect, Data/AI, Security)
> - Biết cách đăng ký, xin thêm 30 phút (ESL), gia hạn và tận dụng voucher giảm 50%
>
> **Cập nhật:** 12/2026 — AWS thay đổi đề thi khá thường xuyên. Luôn kiểm tra lại tại [aws.amazon.com/certification](https://aws.amazon.com/certification/) trước khi đăng ký.

## 1. Bốn cấp độ chứng chỉ

```mermaid
flowchart BT
    F["🟢 Foundational<br/>CLF · AIF · AIB<br/>Không cần kinh nghiệm"]
    A["🔵 Associate<br/>SAA · DVA · SOA · DEA · MLA<br/>~1 năm làm việc với AWS"]
    P["🟣 Professional<br/>SAP · DOP · AIP<br/>~2 năm, thiết kế/vận hành hệ thống phức tạp"]
    S["🟠 Specialty<br/>SCS (Security) · ANS (sắp nghỉ)<br/>Chuyên sâu 1 mảng"]
    F --> A --> P
    A --> S
```

- **Không có điều kiện tiên quyết**: bạn có thể thi thẳng Associate hay Professional mà không cần có chứng chỉ cấp dưới. Tuy nhiên đi theo thứ tự giúp học dễ hơn nhiều.
- Mỗi chứng chỉ có hiệu lực **3 năm**.

## 2. Bảng tổng hợp các đề đang có (cập nhật: 12/2026)

| Cấp | Mã đề | Tên đầy đủ | Thời gian | Số câu | Lệ phí | Điểm đỗ (/1000) | Phù hợp cho |
|---|---|---|---|---|---|---|---|
| Foundational | **CLF-C02** | Cloud Practitioner | 90 phút | 65 | 100 USD | 700 | Người mới, BA, PM, sales, sinh viên |
| Foundational | **AIF-C01** | AI Practitioner | 90 phút | 65 | 100 USD | 700 | Người cần hiểu AI/ML/GenAI trên AWS ở mức khái niệm |
| Foundational | **AIB-C01** | AI Business Strategist *(mới, beta từ 29/09/2026)* | — | — | 100 USD (beta 50 USD) | 700 | Quản lý, người làm chiến lược AI, không cần kỹ thuật |
| Associate | **SAA-C03** | Solutions Architect – Associate | 130 phút | 65 | 150 USD | 720 | Developer/Infra muốn thiết kế hệ thống — **chứng chỉ phổ biến nhất** |
| Associate | **DVA-C03** | Developer – Associate *(thay DVA-C02 từ 01/12/2026)* | 130 phút | 65 | 150 USD | 720 | Developer viết app chạy trên AWS (Lambda, DynamoDB, CI/CD, SDK) |
| Associate | **SOA-C03** | CloudOps Engineer – Associate *(tên cũ: SysOps Administrator, đổi từ 30/09/2025)* | 130 phút | 65 | 150 USD | 720 | Ops/SRE/Infra vận hành hệ thống |
| Associate | **DEA-C01** | Data Engineer – Associate | 130 phút | 65 | 150 USD | 720 | Data engineer (Glue, Redshift, Kinesis, Athena) |
| Associate | **MLA-C02** | Machine Learning Engineer – Associate *(beta; GA 14/01/2027)* | 170 phút (beta) | 85 (beta) | 75 USD (beta) | 720 | ML engineer dùng SageMaker |
| Professional | **SAP-C03** | Solutions Architect – Professional *(thay SAP-C02 từ 17/11/2026)* | 180 phút | 75 | 300 USD | 750 | Architect thiết kế hệ thống lớn, multi-account, migration |
| Professional | **DOP-C02** | DevOps Engineer – Professional | 180 phút | 75 | 300 USD | 750 | DevOps/SRE: CI/CD, IaC, monitoring, incident response |
| Professional | **AIP-C01** | Generative AI Developer – Professional | 180 phút | 75 | 300 USD | 750 | Developer xây ứng dụng GenAI với Amazon Bedrock |
| Specialty | **SCS-C03** | Security – Specialty | 170 phút | 65 | 300 USD | 750 | Security engineer, người phụ trách bảo mật cloud |
| Specialty | **ANS-C01** | Advanced Networking – Specialty *(ngày thi cuối: 31/12/2026)* | 170 phút | 65 | 300 USD | 750 | Network engineer (hybrid, Direct Connect, Transit Gateway) |

> 📝 **Ghi chú về con số:**
> - Số câu gồm cả câu **không tính điểm** (unscored, AWS dùng để thử câu mới): Associate 50 tính điểm + 15 không tính; Professional 65 + 10. Bạn không biết câu nào không tính → làm hết.
> - Điểm theo thang **100–1000 (scaled score)**, không phải phần trăm. Chấm theo mô hình **compensatory**: không cần đạt từng domain, chỉ cần tổng điểm đạt.
> - Lệ phí chưa gồm thuế. Ở Nhật, giá niêm yết bằng JPY (đã gồm thuế tiêu dùng) và có thể khác chút so với quy đổi.

### Các đề đã/đang nghỉ (retired)

| Đề | Ngày thi cuối | Thay bằng |
|---|---|---|
| SOA-C02 SysOps Administrator | 29/09/2025 | SOA-C03 CloudOps Engineer |
| SCS-C02 Security Specialty | 01/12/2025 | SCS-C03 |
| MLS-C01 Machine Learning Specialty | 31/03/2026 | MLA (Associate) + AIP (Professional) |
| MLA-C01 (bản tiếng Anh) | 28/09/2026 | MLA-C02 |
| SAP-C02 | 16/11/2026 | SAP-C03 |
| DVA-C02 | 30/11/2026 | DVA-C03 |
| ANS-C01 Advanced Networking | 31/12/2026 | Không có đề thay thế |
| DBS-C01 Database, DAS-C01 Data Analytics, PAS-C01 SAP on AWS | 04/2024 | DEA-C01 (một phần) |

> 💡 Chứng chỉ đã đạt của đề bị nghỉ **vẫn còn hiệu lực đủ 3 năm** kể từ ngày đỗ.

## 3. Chọn chứng chỉ theo vai trò

```mermaid
flowchart LR
    START([Bạn là ai?]) --> DEV[Developer<br/>backend/fullstack]
    START --> OPS[DevOps / SRE / Infra]
    START --> ARC[Architect / Tech lead]
    START --> DATA[Data / AI / ML]
    START --> SEC[Security]
    START --> BIZ[PM / BA / Sales / Mới bắt đầu]

    DEV --> CLF1[CLF-C02<br/>tuỳ chọn] --> DVA[DVA-C03] --> SAA1[SAA-C03] --> DOP1[DOP-C02]
    OPS --> SAA2[SAA-C03] --> SOA[SOA-C03] --> DOP2[DOP-C02]
    ARC --> SAA3[SAA-C03] --> SAP[SAP-C03]
    DATA --> AIF[AIF-C01] --> DEA[DEA-C01 / MLA-C02] --> AIP[AIP-C01]
    SEC --> SAA4[SAA-C03] --> SCS[SCS-C03]
    BIZ --> CLF2[CLF-C02] --> AIB[AIF-C01 / AIB-C01]
```

### Lộ trình gợi ý cho người đọc sách này (deploy web, ECS, Terraform)

| Thứ tự | Đề | Lý do |
|---|---|---|
| 1 | **CLF-C02** (tuỳ chọn) | Làm quen format thi, từ vựng AWS. Bỏ qua nếu đã làm AWS > 6 tháng |
| 2 | **SAA-C03** | Nền tảng thiết kế: VPC, EC2, ALB, RDS, S3, ECS… — gần như mọi phần của sách |
| 3 | **DVA-C03** hoặc **SOA-C03** | DVA nếu thiên về code/serverless/CI-CD; SOA nếu thiên về vận hành/monitoring |
| 4 | **DOP-C02** | Tổng hợp CI/CD, IaC, observability, incident response — đúng mảng Phần VII–IX |
| (+) | **HashiCorp Terraform Associate (004)** | Rẻ (~70 USD), bổ trợ trực tiếp cho Phần VII |

> 💡 **Combo hiệu quả nhất:** SAA → DVA → SOA → DOP. Ba đề Associate trùng nhau khoảng 40–50% kiến thức, nên học nối tiếp sẽ rất nhanh. Đỗ DOP-C02 cũng **gia hạn luôn DVA và SOA**.

## 4. Đăng ký thi

### 4.1 Các bước

1. Tạo tài khoản tại [aws.training/certification](https://www.aws.training/Certification) (đăng nhập bằng **AWS Builder ID**, không phải tài khoản AWS root).
2. Chọn đề → **Schedule with Pearson VUE**.
3. Chọn hình thức:
   - **Test center** (trung tâm khảo thí): yên tâm về mạng/thiết bị. Ở Việt Nam và Nhật đều có nhiều trung tâm Pearson VUE.
   - **Online proctored (OnVUE)**: thi tại nhà, có giám thị qua webcam. Tiện nhưng điều kiện phòng thi khắt khe (xem [Kế hoạch ôn thi](ke-hoach-on-thi.md#5-checklist-ngày-thi-online)).
4. Chọn ngôn ngữ thi, ngày giờ, thanh toán (thẻ quốc tế hoặc voucher).

### 4.2 Ngôn ngữ thi

- Hầu hết đề có: **English, Japanese, Korean, Simplified Chinese**, một số đề thêm Portuguese, Spanish, French, German, Italian, Traditional Chinese, Indonesian (danh sách khác nhau theo từng đề — xem trang của đề).
- **Không có tiếng Việt.**
- Đề mới/beta thường chỉ có English trong giai đoạn đầu.

### 4.3 Xin thêm 30 phút (ESL +30)

Nếu tiếng Anh **không phải tiếng mẹ đẻ** và bạn thi bằng tiếng Anh, hãy xin accommodation **"ESL +30 MINUTES"**:

1. Vào trang chứng chỉ → **Request Exam Accommodations** → chọn *ESL +30*.
2. Được duyệt gần như ngay lập tức, áp dụng cho **tất cả các lần thi sau**.
3. **Phải xin TRƯỚC khi đặt lịch** — đặt lịch rồi mới xin thì không áp dụng cho lịch đã đặt (phải huỷ và đặt lại).

> ⚠️ Đây là mẹo quan trọng nhất cho người Việt: Professional 180 phút → **210 phút**, rất cần với đề dài.

### 4.4 Đổi lịch, huỷ, thi lại

| Việc | Quy định (cập nhật: 12/2026) |
|---|---|
| Đổi lịch / huỷ miễn phí | Trước giờ thi **≥ 24 giờ** |
| Số lần đổi lịch | Tối đa 2 lần/lịch thi |
| Thi trượt | Chờ **14 ngày** mới được thi lại, phải trả phí lại |
| Kết quả | Pass/Fail thường có trong vòng **5 ngày làm việc** (đa số nhận email sau vài giờ) |

## 5. Quyền lợi sau khi đỗ

- **Voucher giảm 50%** cho lần thi tiếp theo (vào *Benefits* trong tài khoản certification). Dùng voucher này cho đề kế tiếp — tiết kiệm đáng kể với đề Professional (300 → 150 USD).
- **Digital badge** (Credly) để gắn vào LinkedIn, CV.
- Truy cập **AWS Certified Global Community**, lounge tại các sự kiện AWS (re:Invent, Summit).
- Một số chương trình **AWS Partner** yêu cầu số lượng nhân viên có chứng chỉ → công ty thường hỗ trợ phí thi.

## 6. Gia hạn (Recertification)

Chứng chỉ hết hạn sau **3 năm**. Cách gia hạn:

| Cách | Áp dụng |
|---|---|
| Thi lại đề hiện hành cùng chứng chỉ | Tất cả |
| Thi đỗ đề **cấp cao hơn** cùng nhánh | Đỗ Associate → gia hạn CLF. Đỗ SAP → gia hạn SAA. Đỗ DOP → gia hạn DVA + SOA (+ CLF) |
| **Maintain trên Skill Builder** (beta, từ 23/06/2026) | Hiện cho SAA và DVA: hoàn thành khoá học + lab chọn sẵn thay vì thi lại. Cần Skill Builder subscription và chứng chỉ còn ≤ 90 ngày hết hạn |

> 💡 Thời hạn mới được tính từ ngày đỗ đề gia hạn. Nên gia hạn khi còn vài tháng để không bị gián đoạn.

## 7. Tài nguyên chính thức (miễn phí trước)

| Tài nguyên | Ghi chú |
|---|---|
| [Exam guide](https://docs.aws.amazon.com/aws-certification/latest/userguide/certification-exam-guides.html) của từng đề | **Đọc đầu tiên.** Liệt kê domain, task, service trong/ngoài phạm vi |
| [AWS Skill Builder](https://skillbuilder.aws/) | *Exam Prep Standard Course* (miễn phí), *Official Practice Question Set* (20 câu, miễn phí). Gói trả phí có *Official Practice Exam* đầy đủ và lab |
| [AWS Whitepapers](https://aws.amazon.com/whitepapers/) | Well-Architected Framework (6 pillar) — bắt buộc cho SAA/SAP |
| [AWS FAQs](https://aws.amazon.com/faqs/) | FAQ của EC2, S3, VPC, RDS… rất hay ra đề |
| [AWS Workshops](https://workshops.aws/) | Lab thực hành có hướng dẫn |

Tài nguyên bên thứ ba được đánh giá cao (trả phí): **Tutorials Dojo** (Jon Bonso – đề luyện sát đề thật), **Stephane Maarek** (Udemy – khoá video), **Adrian Cantrill** (learn.cantrill.io – rất sâu, nhiều lab). Chi tiết ở [Tài nguyên học thêm](../phu-luc/tai-nguyen.md).

## 8. Các chương tiếp theo

| Chương | Nội dung |
|---|---|
| [CLF-C02](clf-c02.md) | Cloud Practitioner |
| [SAA-C03](saa-c03.md) | Solutions Architect – Associate |
| [DVA-C03](dva-c02.md) | Developer – Associate |
| [SOA-C03](soa.md) | CloudOps Engineer – Associate |
| [DOP-C02](dop-c02.md) | DevOps Engineer – Professional |
| [Các chứng chỉ khác](cac-chung-chi-khac.md) | AI, Data, SAP, Security, Networking, Terraform |
| [Kế hoạch ôn thi](ke-hoach-on-thi.md) | Lịch học 4/8/12 tuần, kỹ thuật làm bài, checklist ngày thi |

## Câu hỏi ôn tập

1. Bạn là backend developer, muốn chứng minh khả năng xây dựng ứng dụng serverless và CI/CD. Nên thi đề nào trước?
2. Đỗ DOP-C02 thì những chứng chỉ nào được gia hạn tự động?
3. Bạn đã đặt lịch thi SAA bằng tiếng Anh rồi mới biết đến ESL +30. Làm sao để được cộng giờ?
4. Thi trượt SAA hôm nay, sớm nhất bao giờ được thi lại?

<details>
<summary>Đáp án</summary>

1. **DVA-C03** (Developer – Associate). SAA-C03 cũng tốt nhưng thiên về thiết kế kiến trúc hơn là code.
2. **DVA và SOA** (cùng nhánh Associate của DevOps), và cả **CLF**.
3. Xin accommodation ESL +30, sau đó **huỷ lịch cũ (≥ 24 giờ trước giờ thi) và đặt lại** — accommodation không tự áp dụng vào lịch đã đặt trước đó.
4. Sau **14 ngày**, và phải trả phí lại (có thể dùng voucher 50% nếu còn từ lần đỗ trước).

</details>
