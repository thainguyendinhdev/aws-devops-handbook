# Thuật ngữ

> Giải thích ngắn gọn các thuật ngữ dùng trong sách, xếp theo A–Z. Thuật ngữ giữ nguyên tiếng Anh như trong tài liệu AWS.

## A

| Thuật ngữ | Giải thích |
|---|---|
| **ACM** (AWS Certificate Manager) | Dịch vụ cấp & tự gia hạn chứng chỉ SSL/TLS miễn phí cho ALB, CloudFront, API Gateway |
| **ALB** (Application Load Balancer) | Load balancer tầng 7 (HTTP/HTTPS), định tuyến theo path/host/header |
| **AMI** (Amazon Machine Image) | Ảnh đĩa mẫu để tạo EC2 (OS + phần mềm cài sẵn) |
| **ARN** (Amazon Resource Name) | Định danh duy nhất của tài nguyên, dạng `arn:aws:service:region:account:resource` |
| **ASG** (Auto Scaling Group) | Nhóm EC2 tự tăng/giảm số lượng và tự thay instance hỏng |
| **Assume role** | Tạm "đóng vai" một IAM role để nhận credentials tạm thời (qua STS) |
| **AZ** (Availability Zone) | Một hoặc nhiều data center độc lập trong một region, cách ly về điện, mạng |
| **Aurora** | Database quan hệ của AWS, tương thích MySQL/PostgreSQL, storage tự replicate 6 bản qua 3 AZ |
| **Auto Scaling policy** | Quy tắc tăng/giảm capacity: target tracking, step, scheduled, predictive |

## B

| Thuật ngữ | Giải thích |
|---|---|
| **Backend (Terraform)** | Nơi lưu state của Terraform (local, S3, HCP Terraform…) |
| **Bastion host** | EC2 ở public subnet dùng làm "cầu" SSH vào private subnet — nay nên thay bằng SSM Session Manager |
| **Blue/Green deployment** | Chạy song song bản cũ (blue) và mới (green), chuyển traffic sang green rồi tắt blue; rollback nhanh |
| **Bucket** | "Thùng" chứa object trong S3, tên duy nhất toàn cầu |
| **Bucket policy** | Resource-based policy gắn vào S3 bucket |

## C

| Thuật ngữ | Giải thích |
|---|---|
| **Canary deployment** | Chuyển một phần nhỏ traffic (ví dụ 10%) sang bản mới để thử trước khi chuyển hết |
| **Capacity provider** | Cơ chế ECS quyết định task chạy trên Fargate, Fargate Spot hay EC2 ASG |
| **CIDR** | Cách viết dải IP, ví dụ `10.0.0.0/16` (65.536 địa chỉ) |
| **CloudFormation** | Dịch vụ IaC gốc của AWS (template YAML/JSON → stack) |
| **CloudFront** | CDN của AWS, cache nội dung tại edge location gần người dùng |
| **CloudTrail** | Ghi lại mọi API call: ai, làm gì, lúc nào, từ đâu |
| **CloudWatch** | Dịch vụ monitoring: metrics, logs, alarms, dashboards |
| **Cluster (ECS)** | Nhóm logic chứa service/task ECS |
| **Cold start** | Độ trễ khi Lambda khởi tạo môi trường mới lần đầu |
| **Container** | Gói ứng dụng + thư viện chạy cô lập trên cùng kernel (Docker) |
| **Cross-zone load balancing** | Load balancer chia đều traffic cho target ở mọi AZ |

## D

| Thuật ngữ | Giải thích |
|---|---|
| **Data source (Terraform)** | Đọc thông tin tài nguyên có sẵn mà không quản lý nó |
| **Desired count** | Số task ECS (hoặc instance ASG) mong muốn chạy |
| **DLQ** (Dead-letter queue) | Queue chứa message xử lý lỗi quá số lần cho phép |
| **DNS** | Hệ thống phân giải tên miền thành IP; trên AWS là Route 53 |
| **Docker image** | Bản đóng gói bất biến để chạy container |
| **Drift** | Sai khác giữa cấu hình thực tế và code IaC (do sửa tay) |
| **DynamoDB** | NoSQL key-value/document serverless, độ trễ mili giây |

## E

| Thuật ngữ | Giải thích |
|---|---|
| **EBS** (Elastic Block Store) | Ổ đĩa block gắn vào EC2, nằm trong 1 AZ |
| **EC2** (Elastic Compute Cloud) | Máy ảo trên AWS |
| **ECR** (Elastic Container Registry) | Kho chứa Docker image private của AWS |
| **ECS** (Elastic Container Service) | Dịch vụ điều phối container của AWS |
| **Edge location** | Điểm hiện diện (PoP) của CloudFront/Route 53 gần người dùng |
| **EFS** (Elastic File System) | File system NFS dùng chung nhiều EC2/container, multi-AZ |
| **EIP** (Elastic IP) | IPv4 public tĩnh gắn được vào EC2/NAT |
| **EKS** (Elastic Kubernetes Service) | Kubernetes managed của AWS |
| **ENI** (Elastic Network Interface) | Card mạng ảo trong VPC, có private IP và SG |
| **EventBridge** | Event bus serverless: nhận event, lọc theo rule, gửi tới đích; có Scheduler |

## F – G

| Thuật ngữ | Giải thích |
|---|---|
| **Fargate** | Chạy container mà không quản lý server (serverless compute cho ECS/EKS) |
| **Free Tier** | Mức dùng miễn phí / credit cho tài khoản mới |
| **GitHub Actions** | Hệ thống CI/CD của GitHub, chạy workflow YAML |
| **GuardDuty** | Phát hiện mối đe doạ bằng phân tích log (CloudTrail, VPC Flow, DNS) |
| **Graviton** | CPU ARM do AWS thiết kế, giá/hiệu năng tốt hơn x86 |

## H – I

| Thuật ngữ | Giải thích |
|---|---|
| **HCL** | Ngôn ngữ cấu hình của Terraform |
| **Health check** | Kiểm tra định kỳ (thường HTTP `/health`) để biết target còn sống |
| **IaC** (Infrastructure as Code) | Quản lý hạ tầng bằng code (Terraform, CloudFormation, CDK) |
| **IAM** (Identity and Access Management) | Quản lý danh tính & quyền truy cập AWS |
| **IAM Identity Center** | SSO tập trung cho nhiều account AWS (tên cũ: AWS SSO) |
| **IAM policy** | Tài liệu JSON mô tả quyền: Effect, Action, Resource, Condition |
| **IAM role** | Danh tính không có mật khẩu, được "assume" để lấy credentials tạm thời |
| **Idempotent** | Thực hiện nhiều lần cho cùng kết quả như một lần |
| **IGW** (Internet Gateway) | Cổng nối VPC với Internet |
| **Instance profile** | "Vỏ" để gắn IAM role vào EC2 |
| **Instance type** | Cấu hình EC2 (CPU/RAM/mạng), ví dụ `t3.micro`, `m7g.large` |

## K – L

| Thuật ngữ | Giải thích |
|---|---|
| **KMS** (Key Management Service) | Quản lý khoá mã hoá, tích hợp hầu hết dịch vụ AWS |
| **Lambda** | Chạy code theo sự kiện, không quản lý server, tối đa 15 phút/lần |
| **Launch Template** | Mẫu cấu hình để tạo EC2 (AMI, type, SG, user data…) |
| **Least privilege** | Chỉ cấp quyền tối thiểu cần thiết |
| **Lifecycle policy** | Quy tắc tự chuyển/xoá object S3 hoặc image ECR theo thời gian |
| **Listener** | Cổng/giao thức load balancer lắng nghe (ví dụ HTTPS:443) + rule chuyển tiếp |

## M – N

| Thuật ngữ | Giải thích |
|---|---|
| **MFA** | Xác thực nhiều lớp (mật khẩu + mã OTP/passkey) |
| **Module (Terraform)** | Nhóm resource đóng gói để tái sử dụng |
| **Multi-AZ** | Triển khai trên nhiều AZ để chịu lỗi một AZ |
| **NACL** (Network ACL) | Firewall stateless cấp subnet, có allow và deny |
| **NAT Gateway** | Cho tài nguyên trong private subnet ra Internet (một chiều); tính tiền theo giờ + GB |
| **NLB** (Network Load Balancer) | Load balancer tầng 4 (TCP/UDP), hiệu năng cao, IP tĩnh |

## O – P

| Thuật ngữ | Giải thích |
|---|---|
| **OAC** (Origin Access Control) | Cơ chế cho CloudFront đọc S3 private |
| **OIDC** (OpenID Connect) | Chuẩn xác thực; GitHub Actions dùng OIDC để assume IAM role không cần access key |
| **On-Demand** | Trả theo giờ/giây sử dụng, không cam kết |
| **Organizations** | Quản lý nhiều account AWS, gộp billing, áp SCP |
| **Parameter Store** | Lưu cấu hình/secret dạng key-value trong Systems Manager |
| **Plan (Terraform)** | Bản xem trước thay đổi Terraform sẽ thực hiện |
| **Private subnet** | Subnet không có route trực tiếp tới IGW |
| **Provider (Terraform)** | Plugin giao tiếp với API của nền tảng (aws, github…) |
| **Public subnet** | Subnet có route `0.0.0.0/0` tới IGW |

## R

| Thuật ngữ | Giải thích |
|---|---|
| **RDS** (Relational Database Service) | Database quan hệ managed: MySQL, PostgreSQL, MariaDB, Oracle, SQL Server |
| **Read Replica** | Bản sao chỉ đọc của DB, replicate bất đồng bộ |
| **Region** | Khu vực địa lý chứa nhiều AZ, ví dụ `ap-northeast-1` (Tokyo) |
| **Reserved Instance** | Cam kết dùng 1/3 năm để giảm giá |
| **Rolling update** | Thay dần từng phần instance/task sang phiên bản mới |
| **Route 53** | DNS managed + đăng ký domain + health check |
| **Route table** | Bảng định tuyến của subnet |
| **RPO / RTO** | Lượng dữ liệu tối đa chấp nhận mất / thời gian tối đa để khôi phục |

## S

| Thuật ngữ | Giải thích |
|---|---|
| **S3** (Simple Storage Service) | Object storage, độ bền 99,999999999% |
| **Savings Plans** | Cam kết chi tiêu USD/giờ trong 1/3 năm để giảm giá EC2/Fargate/Lambda |
| **SCP** (Service Control Policy) | Policy của Organizations giới hạn quyền tối đa của account |
| **Secrets Manager** | Lưu secret, hỗ trợ rotation tự động |
| **Security Group** | Firewall stateful gắn vào ENI, chỉ có rule allow |
| **Service (ECS)** | Duy trì số task mong muốn, gắn load balancer, tự thay task chết |
| **Shared Responsibility Model** | Phân chia trách nhiệm bảo mật giữa AWS và khách hàng |
| **SNS** | Pub/sub: gửi message tới nhiều subscriber (SQS, Lambda, email, HTTP) |
| **Spot Instance** | EC2 dùng capacity dư, giảm tới 90%, có thể bị thu hồi |
| **SQS** | Hàng đợi message managed |
| **SSM** (Systems Manager) | Bộ công cụ vận hành: Session Manager, Run Command, Patch Manager, Parameter Store… |
| **State (Terraform)** | File ánh xạ code Terraform ↔ tài nguyên thực tế |
| **Stateful / Stateless** | Có/không ghi nhớ trạng thái kết nối (SG stateful, NACL stateless) |
| **STS** (Security Token Service) | Cấp credentials tạm thời |
| **Subnet** | Dải IP con của VPC, nằm trong 1 AZ |

## T

| Thuật ngữ | Giải thích |
|---|---|
| **Tag** | Cặp key-value gắn vào tài nguyên để quản lý, phân chia chi phí |
| **Target group** | Nhóm đích (instance, IP, Lambda) nhận traffic từ load balancer |
| **Task (ECS)** | Một lần chạy của task definition (1 hoặc nhiều container) |
| **Task definition** | Bản mô tả container: image, CPU/memory, port, env, log, role |
| **Task role / Task execution role** | Quyền của app trong container / quyền của ECS agent (pull image, ghi log, lấy secret) |
| **Transit Gateway** | Hub kết nối nhiều VPC và mạng on-prem |
| **Trust policy** | Policy của IAM role quy định ai được assume role đó |

## U – Z

| Thuật ngữ | Giải thích |
|---|---|
| **User data** | Script chạy khi EC2 khởi động lần đầu |
| **VPC** (Virtual Private Cloud) | Mạng riêng ảo của bạn trên AWS |
| **VPC Endpoint** | Kết nối private tới dịch vụ AWS không qua Internet (Gateway / Interface) |
| **VPC Flow Logs** | Log luồng traffic IP vào/ra ENI |
| **VPC Peering** | Kết nối trực tiếp 2 VPC (không transitive) |
| **WAF** | Web Application Firewall, lọc request HTTP độc hại |
| **Well-Architected Framework** | Bộ nguyên tắc thiết kế 6 pillar của AWS |
| **Workspace (Terraform)** | Nhiều state độc lập cho cùng một bộ code |
| **X-Ray** | Distributed tracing: theo dõi request đi qua nhiều service |
