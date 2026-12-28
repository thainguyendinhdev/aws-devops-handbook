# Tài nguyên học thêm

> Danh sách tài nguyên được chọn lọc, ưu tiên **chính thức và miễn phí**. (cập nhật: 12/2026)

## 1. Tài liệu chính thức AWS

| Tài nguyên | Link | Dùng khi |
|---|---|---|
| AWS Documentation | [docs.aws.amazon.com](https://docs.aws.amazon.com/) | Tra cứu chính xác từng dịch vụ (User Guide, API Reference) |
| AWS FAQs | [aws.amazon.com/faqs](https://aws.amazon.com/faqs/) | Ôn thi — rất nhiều câu hỏi lấy ý từ FAQ |
| AWS Whitepapers | [aws.amazon.com/whitepapers](https://aws.amazon.com/whitepapers/) | Well-Architected, DR, CI/CD, multi-account |
| Well-Architected Framework | [docs.aws.amazon.com/wellarchitected](https://docs.aws.amazon.com/wellarchitected/latest/framework/welcome.html) | Thiết kế & review kiến trúc |
| Architecture Center | [aws.amazon.com/architecture](https://aws.amazon.com/architecture/) | Sơ đồ kiến trúc tham khảo |
| Prescriptive Guidance | [aws.amazon.com/prescriptive-guidance](https://aws.amazon.com/prescriptive-guidance/) | Hướng dẫn từng bước cho migration, pattern |
| What's New | [aws.amazon.com/new](https://aws.amazon.com/new/) | Theo dõi tính năng mới |
| AWS Architecture Icons | [aws.amazon.com/architecture/icons](https://aws.amazon.com/architecture/icons/) | Vẽ sơ đồ (SVG/PNG chính thức) |
| AWS CLI Reference | [awscli.amazonaws.com/v2/documentation](https://awscli.amazonaws.com/v2/documentation/api/latest/index.html) | Tra tham số lệnh |
| Service Quotas | [docs.aws.amazon.com/general/latest/gr/aws-service-information.html](https://docs.aws.amazon.com/general/latest/gr/aws-service-information.html) | Giới hạn của từng dịch vụ |

## 2. Học & lab thực hành

| Tài nguyên | Ghi chú |
|---|---|
| [AWS Skill Builder](https://skillbuilder.aws/) | Khoá học chính thức, Exam Prep miễn phí, Practice Question Set; gói trả phí có lab, AWS Builder Labs, Official Practice Exam |
| [AWS Workshops](https://workshops.aws/) | Hàng trăm workshop có hướng dẫn. Gợi ý: **ECS Workshop**, **One Observability**, **Terraform on AWS**, **AWS Security Workshops** |
| [ECS Developer Guide — Best Practices](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/ecs-best-practices.html) | Bắt buộc đọc trước khi chạy ECS production |
| [Containers on AWS](https://containersonaws.com/) | Pattern ECS/Fargate có sẵn CloudFormation/CDK |
| [AWS Samples (GitHub)](https://github.com/aws-samples) | Code mẫu chính thức |
| [Serverless Land](https://serverlessland.com/) | Pattern Lambda, EventBridge, Step Functions |

## 3. Terraform

| Tài nguyên | Ghi chú |
|---|---|
| [developer.hashicorp.com/terraform](https://developer.hashicorp.com/terraform) | Tài liệu & tutorial chính thức |
| [Terraform AWS Provider docs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs) | Tra cứu từng resource |
| [terraform-aws-modules](https://github.com/terraform-aws-modules) | Module cộng đồng chất lượng cao (VPC, ECS, RDS, ALB…) — đọc code để học cách viết module |
| [Terraform Best Practices](https://www.terraform-best-practices.com/) | Quy ước cấu trúc, đặt tên (Anton Babenko) |
| Sách *Terraform: Up & Running* (Yevgeniy Brikman, O'Reilly, bản 3) | Sách hay nhất về Terraform |
| [Terraform Associate study guide (004)](https://developer.hashicorp.com/terraform/tutorials/certification-004) | Ôn chứng chỉ |

## 4. Khoá học & đề luyện (trả phí)

| Tác giả / nền tảng | Mạnh ở | Ghi chú |
|---|---|---|
| **Stephane Maarek** (Udemy) | Video gọn, đúng trọng tâm thi | Mua khi Udemy giảm giá (~10–15 USD) |
| **Adrian Cantrill** (learn.cantrill.io) | Sâu, nhiều lab, giải thích bản chất | Đắt hơn nhưng đáng cho SAA/SAP |
| **Tutorials Dojo / Jon Bonso** | Đề luyện sát đề thật, giải thích chi tiết, cheat sheet miễn phí | Gần như bắt buộc trước khi thi |
| **Neal Davis — Digital Cloud Training** | Đề luyện + khoá học | Lựa chọn thay thế |
| **KodeKloud** | Lab trên trình duyệt (cả Terraform, Docker, K8s) | Tốt cho thực hành |

## 5. YouTube

| Kênh | Nội dung |
|---|---|
| **AWS Events** | Video re:Invent, Summit — tìm theo mã session (ví dụ "CON" = containers, "ARC" = architecture) |
| **Be A Better Dev** | Giải thích dịch vụ AWS dễ hiểu |
| **freeCodeCamp.org** | Khoá full miễn phí CLF/SAA (Andrew Brown) |
| **Fireship** | Video ngắn về khái niệm |
| **HashiCorp** | Terraform tutorial, HashiConf |
| **TechWorld with Nana** | Docker, CI/CD, DevOps cơ bản |

> 💡 Video re:Invent **level 300–400** (ví dụ *Deep dive on Amazon ECS*, *Advanced VPC design*) là nguồn kiến thức nâng cao tốt nhất, miễn phí.

## 6. Sách

| Sách | Chủ đề |
|---|---|
| *AWS Certified Solutions Architect Study Guide* (Sybex, bản mới nhất cho SAA-C03) | Ôn SAA |
| *Amazon Web Services in Action* (Manning, bản 3) | AWS thực hành, có IaC |
| *Terraform: Up & Running* (O'Reilly) | Terraform |
| *The DevOps Handbook* (IT Revolution) | Văn hoá & thực hành DevOps |
| *Site Reliability Engineering* (Google, đọc miễn phí tại sre.google) | SRE, SLO, incident |
| *Docker Deep Dive* (Nigel Poulton) | Docker |

## 7. Cộng đồng

| Cộng đồng | Ghi chú |
|---|---|
| **AWS Vietnam User Group** (Facebook group, meetup) | Cộng đồng AWS lớn nhất Việt Nam, có chia sẻ kinh nghiệm thi |
| **JAWS-UG** (Japan AWS User Group) | Cộng đồng AWS Nhật Bản, chapter ở nhiều thành phố, có cả chapter tiếng Anh |
| **AWS Community Builders** | Chương trình của AWS cho người chia sẻ kiến thức — đăng ký mỗi năm |
| **AWS re:Post** ([repost.aws](https://repost.aws/)) | Hỏi đáp kỹ thuật chính thức (thay AWS Forums) |
| **r/aws**, **r/AWSCertifications** (Reddit) | Kinh nghiệm thi, tin tức đổi đề |
| **AWS Builder Center** ([builder.aws.com](https://builder.aws.com/)) | Bài viết cộng đồng, tin cập nhật chứng chỉ |
| **AWS Summit** (Tokyo, Singapore, ASEAN…) | Sự kiện miễn phí, nhiều session tiếng địa phương |

## 8. Công cụ hữu ích

| Công cụ | Dùng để |
|---|---|
| [AWS Pricing Calculator](https://calculator.aws/) | Ước tính chi phí |
| [draw.io / diagrams.net](https://app.diagrams.net/) | Vẽ sơ đồ có sẵn bộ icon AWS |
| [Mermaid Live Editor](https://mermaid.live/) | Thử sơ đồ Mermaid trước khi đưa vào sách |
| [cidr.xyz](https://cidr.xyz/) | Tính CIDR trực quan |
| [AWS Policy Generator](https://awspolicygen.s3.amazonaws.com/policygen.html) | Sinh IAM policy |
| [iam.cloudonaut.io](https://iam.cloudonaut.io/) / [aws.permissions.cloud](https://aws.permissions.cloud/) | Tra action, resource, condition key của IAM |
| [ec2instances.info](https://instances.vantage.sh/) | So sánh giá/cấu hình EC2 |
| [Infracost](https://www.infracost.io/) | Ước tính chi phí từ Terraform |
| [Granted](https://granted.dev/) / `aws-vault` | Chuyển đổi nhiều profile/role nhanh |

## 9. Theo dõi thay đổi chứng chỉ

- [AWS Certification](https://aws.amazon.com/certification/) — trang gốc, mỗi đề có mục "Exam guide" và thông báo version mới
- [AWS Training and Certification Blog](https://aws.amazon.com/blogs/training-and-certification/) — mỗi tháng có bài "Certification updates"
- Khi phát hiện thông tin cũ trong sách, sửa và ghi vào [CHANGELOG](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/CHANGELOG.md).
