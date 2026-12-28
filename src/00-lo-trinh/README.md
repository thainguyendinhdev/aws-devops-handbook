# Lộ trình học

> **Mục tiêu:** chọn đúng lộ trình theo mục tiêu của bạn, biết tuần nào học gì, lab nào phải làm, và khi nào sẵn sàng đi thi.
> **Thời lượng gợi ý:** 12–16 tuần, ~1–1,5 giờ/ngày ngày thường + 3–4 giờ cuối tuần.
> **Chi phí lab:** phần lớn nằm trong Free Tier/credit; vài lab (NAT Gateway, ALB, RDS, ECS) tốn khoảng **0,05–0,2 USD/giờ** nếu dọn dẹp ngay sau khi học.

## 1. Ba lộ trình

```mermaid
flowchart TD
    S([Bắt đầu]) --> Q{Mục tiêu chính?}
    Q -->|A. Thi chứng chỉ| A1[Phần I: chọn đề] --> A2[Học theo bảng ôn của đề<br/>Phần II–X] --> A3[Luyện đề → Thi]
    Q -->|B. Deploy web cho công việc| B1[II Nền tảng] --> B2[III Networking] --> B3[IV EC2] --> B4[VI ECS] --> B5[VII Terraform] --> B6[VIII CI/CD] --> B7[IX Vận hành]
    Q -->|C. Cả hai — khuyến nghị| C1[Đi tuần tự Phần II → X<br/>làm mọi lab] --> C2[Thi SAA sau tuần 8] --> C3[Thi DVA/SOA sau tuần 12] --> C4[DOP-C02 sau tuần 16+]
```

| Lộ trình | Dành cho | Kết quả sau khi xong |
|---|---|---|
| **A. Thi chứng chỉ** | Cần chứng chỉ nhanh (yêu cầu công ty, xin việc) | Đỗ 1 đề cụ thể (CLF/SAA/DVA/SOA/DOP) |
| **B. Deploy web** | Developer được giao deploy/vận hành hệ thống trên AWS | Tự dựng được hạ tầng production-like bằng Terraform + CI/CD |
| **C. Cả hai** | Muốn hiểu sâu và có chứng chỉ chứng minh | Hạ tầng thật + SAA + DVA/SOA, nền tảng cho DOP |

## 2. Lộ trình C theo tuần (16 tuần)

```mermaid
gantt
    title Lộ trình 16 tuần (Lộ trình C)
    dateFormat  YYYY-MM-DD
    axisFormat  T%W
    section Nền tảng
    Tài khoản, IAM, CLI, Billing        :a1, 2027-01-04, 7d
    Networking — VPC, SG, Route 53, ALB :a2, after a1, 14d
    section Compute & Data
    EC2, Launch Template, ASG, SSM      :b1, after a2, 7d
    S3, CloudFront, EBS/EFS, RDS, DynamoDB :b2, after b1, 14d
    section Containers
    Docker, ECR, ECS Fargate            :c1, after b2, 14d
    section Thi SAA
    Luyện đề SAA + thi                  :crit, c2, after c1, 7d
    section IaC & CI/CD
    Terraform cơ bản → module           :d1, after c2, 14d
    Terraform ECS full + multi-env      :d2, after d1, 7d
    GitHub Actions OIDC, pipeline ECS   :d3, after d2, 7d
    section Vận hành & nâng cao
    CloudWatch, Secrets, KMS, bảo mật, DR :e1, after d3, 7d
    Well-Architected, multi-account, cost :e2, after e1, 7d
    Luyện đề DVA hoặc SOA + thi         :crit, e3, after e2, 7d
```

### Chi tiết từng tuần

| Tuần | Chủ đề | Đọc | Lab bắt buộc |
|---|---|---|---|
| 1 | Tài khoản, IAM, CLI, billing, hạ tầng toàn cầu | Phần II | Bật MFA root, tạo IAM Identity Center user, cấu hình `aws configure sso`, tạo Budget 10 USD |
| 2 | VPC, subnet, route table, IGW, NAT, SG, NACL | [VPC](../03-networking/01-vpc.md), [SG & NACL](../03-networking/02-security-group-nacl.md) | Tự dựng VPC 2 AZ (public + private) bằng Console |
| 3 | Route 53, ALB/NLB, CloudFront, ACM | [Route 53](../03-networking/03-route53.md), [Load Balancer](../03-networking/04-load-balancer.md), [CloudFront & ACM](../03-networking/05-cloudfront-acm.md) | Chứng chỉ ACM + ALB HTTPS (nếu có domain) |
| 4 | EC2, AMI, Launch Template, ASG, SSM | Phần IV | [Deploy web lên EC2](../04-ec2/02-lab-deploy-web-ec2.md), [ASG + ALB](../04-ec2/04-auto-scaling.md), [SSM](../04-ec2/05-ssm.md) |
| 5 | S3, CloudFront, EBS, EFS | [S3](../05-storage-database/01-s3.md), [EBS & EFS](../05-storage-database/03-ebs-efs.md) | [Static website S3 + CloudFront](../05-storage-database/02-lab-static-website.md) |
| 6 | RDS, Aurora, DynamoDB, ElastiCache | [RDS](../05-storage-database/04-rds-aurora.md), [DynamoDB](../05-storage-database/05-dynamodb-elasticache.md) | RDS MySQL Multi-AZ trong private subnet, kết nối từ EC2 |
| 7 | Docker, ECR, khái niệm ECS | [Docker](../06-ecs/01-docker.md), [ECR](../06-ecs/02-ecr.md), [ECS](../06-ecs/03-ecs-khai-niem.md) | Build image app mẫu, push ECR |
| 8 | ECS Fargate, scaling, vận hành | [Lab ECS Fargate](../06-ecs/04-lab-ecs-fargate.md), [Scaling](../06-ecs/05-ecs-ec2-scaling.md), [Vận hành](../06-ecs/06-ecs-van-hanh.md) | Deploy app lên ECS Fargate sau ALB qua Console, ECS Exec |
| 9 | **Luyện đề & thi SAA-C03** | [SAA-C03](../01-chung-chi/saa-c03.md), [Kế hoạch ôn thi](../01-chung-chi/ke-hoach-on-thi.md) | ≥ 80% trên 3 bộ đề timed |
| 10 | Terraform cơ bản, state, backend | [Giới thiệu](../07-terraform/01-gioi-thieu.md) → [State](../07-terraform/03-state-backend.md) | Bootstrap S3 backend, [VPC + EC2 bằng Terraform](../07-terraform/04-lab-vpc-ec2.md) |
| 11 | Terraform module, cấu trúc dự án | [Modules](../07-terraform/05-modules.md) | Tách VPC/ALB thành module |
| 12 | Terraform ECS full, multi-env, nâng cao | [ECS full](../07-terraform/06-lab-ecs-full.md), [Môi trường](../07-terraform/07-moi-truong.md), [Nâng cao](../07-terraform/08-nang-cao.md) | ECS Fargate + ALB + RDS cho `dev` và `prd` |
| 13 | CI/CD | Phần VIII | GitHub Actions OIDC → build → ECR → deploy ECS; Terraform plan trên PR |
| 14 | Vận hành & bảo mật | Phần IX | Alarm 5xx ALB → SNS email; secret DB trong Secrets Manager; bật GuardDuty |
| 15 | Nâng cao | Phần X | Đọc Well-Architected, review lại hạ tầng của mình theo 6 pillar |
| 16 | **Luyện đề & thi DVA-C03 hoặc SOA-C03** | [DVA](../01-chung-chi/dva-c02.md) / [SOA](../01-chung-chi/soa.md) | ≥ 80% trên 3 bộ đề |

> 💡 Sau tuần 16, nếu muốn tiếp: ôn DOP-C02 theo lịch 12 tuần trong [Kế hoạch ôn thi](../01-chung-chi/ke-hoach-on-thi.md) (mục 2.4), dùng voucher 50% từ lần đỗ trước.

## 3. Lộ trình B rút gọn: "Tuần sau phải deploy web lên AWS"

Nếu công việc gấp, đi theo đường ngắn nhất (~3 tuần):

```mermaid
flowchart LR
    W1["Tuần 1<br/>IAM · VPC · SG<br/>EC2 deploy thủ công"] --> W2["Tuần 2<br/>Docker · ECR<br/>ECS Fargate + ALB + RDS"] --> W3["Tuần 3<br/>Terraform hoá<br/>GitHub Actions deploy"]
```

1. [Tài khoản](../02-nen-tang/01-tai-khoan.md) → [IAM](../02-nen-tang/02-iam.md) → [VPC](../03-networking/01-vpc.md) → [Deploy web lên EC2](../04-ec2/02-lab-deploy-web-ec2.md)
2. [Docker](../06-ecs/01-docker.md) → [ECR](../06-ecs/02-ecr.md) → [Lab ECS Fargate](../06-ecs/04-lab-ecs-fargate.md) → [RDS](../05-storage-database/04-rds-aurora.md)
3. [Lab ECS full bằng Terraform](../07-terraform/06-lab-ecs-full.md) → [Pipeline ECS](../08-cicd/02-pipeline-ecs.md) → [CloudWatch](../09-van-hanh-bao-mat/01-cloudwatch.md)

## 4. Checklist kỹ năng

Đánh dấu khi bạn làm được **không cần nhìn hướng dẫn**:

**Nền tảng**
- [ ] Bật MFA cho root, không dùng root hằng ngày
- [ ] Đăng nhập CLI bằng `aws sso login` / profile, không dùng access key dài hạn
- [ ] Viết IAM policy least-privilege cho 1 bucket S3
- [ ] Có Budget cảnh báo qua email

**Networking & compute**
- [ ] Dựng VPC 2 AZ, public/private subnet, NAT Gateway, route table đúng
- [ ] Giải thích được vì sao private EC2 ra Internet được nhưng Internet không vào được
- [ ] Deploy web lên EC2 bằng user data, truy cập qua ALB
- [ ] Vào shell EC2 bằng Session Manager (không mở port 22)
- [ ] ASG tự thay instance khi bạn terminate thủ công

**Container**
- [ ] Viết Dockerfile multi-stage, image < 200 MB
- [ ] Push image lên ECR, ECS service chạy image đó sau ALB
- [ ] Giải thích task role vs task execution role
- [ ] Xem log trên CloudWatch, `ecs execute-command` vào container

**Terraform & CI/CD**
- [ ] Remote state trên S3 có locking
- [ ] Tự viết module, gọi module cho 2 môi trường
- [ ] `terraform plan` chạy tự động trên Pull Request
- [ ] GitHub Actions deploy ECS bằng OIDC, không lưu access key trong GitHub Secrets

**Vận hành**
- [ ] Alarm khi ALB 5xx tăng → email
- [ ] Secret DB lấy từ Secrets Manager inject vào ECS task
- [ ] Biết RPO/RTO hiện tại của hệ thống mình và cách khôi phục DB từ snapshot

## 5. Kiểm soát chi phí khi học

| Thói quen | Lý do |
|---|---|
| Tạo **AWS Budget** 10–20 USD ngay ngày đầu | Nhận email trước khi hoá đơn tăng bất ngờ |
| Đặt tiền tố `demo-` và tag `Project=handbook` cho mọi tài nguyên | Dễ tìm để xoá, lọc chi phí trong Cost Explorer |
| Dùng Terraform cho lab từ Phần VII | `terraform destroy` xoá sạch trong 1 lệnh |
| **Xoá ngay sau lab:** NAT Gateway, ALB, RDS, Elastic IP không gắn, EKS | Tính tiền theo giờ kể cả khi không có traffic |
| Chọn 1 region cố định (`ap-northeast-1` hoặc `ap-southeast-1`) | Tránh quên tài nguyên ở region khác |
| Cuối tuần mở **Cost Explorer** + **Tag Editor** kiểm tra | Phát hiện tài nguyên bị bỏ quên |

> ⚠️ Free Tier cho tài khoản tạo từ 15/07/2025 chuyển sang mô hình **credit** (tối đa 200 USD, gói Free hết hạn sau 6 tháng hoặc khi hết credit). Xem chi tiết ở [Tạo tài khoản](../02-nen-tang/01-tai-khoan.md).

## Câu hỏi ôn tập

1. Bạn cần deploy web cho dự án công ty trong 3 tuần và chưa từng dùng AWS. Đi lộ trình nào, bắt đầu từ chương nào?
2. Những tài nguyên nào tốn tiền theo giờ dù không có traffic, cần xoá ngay sau lab?
3. Tại sao nên Terraform hoá lab từ Phần VII trở đi?

<details>
<summary>Đáp án</summary>

1. **Lộ trình B rút gọn**: Tài khoản → IAM → VPC → Deploy EC2, tuần 2 sang ECS Fargate, tuần 3 Terraform + CI/CD.
2. NAT Gateway, ALB/NLB, RDS/Aurora, Elastic IP không gắn instance (và mọi public IPv4), EKS control plane, Interface VPC Endpoint.
3. Tạo/xoá cả môi trường bằng 1 lệnh → không bị bỏ sót tài nguyên tốn tiền, và lab có thể lặp lại y hệt.

</details>
