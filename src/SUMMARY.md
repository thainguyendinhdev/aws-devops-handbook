# Summary

[Giới thiệu](README.md)
[Lộ trình học](00-lo-trinh/README.md)

# Phần I — Chứng chỉ AWS

- [Tổng quan chứng chỉ AWS](01-chung-chi/README.md)
  - [Cloud Practitioner (CLF-C02)](01-chung-chi/clf-c02.md)
  - [Solutions Architect – Associate (SAA-C03)](01-chung-chi/saa-c03.md)
  - [Developer – Associate (DVA-C03)](01-chung-chi/dva-c02.md)
  - [CloudOps Engineer – Associate (SOA)](01-chung-chi/soa.md)
  - [DevOps Engineer – Professional (DOP-C02)](01-chung-chi/dop-c02.md)
  - [Các chứng chỉ khác](01-chung-chi/cac-chung-chi-khac.md)
  - [Kế hoạch ôn thi & mẹo làm bài](01-chung-chi/ke-hoach-on-thi.md)

# Phần II — Nền tảng

- [Tạo tài khoản & bảo mật ban đầu](02-nen-tang/01-tai-khoan.md)
- [IAM](02-nen-tang/02-iam.md)
- [AWS CLI & SDK](02-nen-tang/03-aws-cli.md)
- [Region, AZ, hạ tầng toàn cầu](02-nen-tang/04-ha-tang-toan-cau.md)
- [Billing & kiểm soát chi phí](02-nen-tang/05-billing.md)

# Phần III — Networking

- [VPC cơ bản](03-networking/01-vpc.md)
- [Security Group & NACL](03-networking/02-security-group-nacl.md)
- [Route 53 & DNS](03-networking/03-route53.md)
- [Load Balancer (ALB/NLB)](03-networking/04-load-balancer.md)
- [CloudFront & ACM (HTTPS)](03-networking/05-cloudfront-acm.md)

# Phần IV — Compute: EC2

- [EC2 cơ bản](04-ec2/01-ec2-co-ban.md)
- [Lab: Deploy web lên EC2](04-ec2/02-lab-deploy-web-ec2.md)
- [AMI, User Data, Launch Template](04-ec2/03-ami-launch-template.md)
- [Auto Scaling Group + ALB](04-ec2/04-auto-scaling.md)
- [Systems Manager (SSM) thay cho SSH](04-ec2/05-ssm.md)

# Phần V — Storage & Database

- [S3](05-storage-database/01-s3.md)
- [Lab: Static website S3 + CloudFront](05-storage-database/02-lab-static-website.md)
- [EBS & EFS](05-storage-database/03-ebs-efs.md)
- [RDS & Aurora](05-storage-database/04-rds-aurora.md)
- [DynamoDB & ElastiCache](05-storage-database/05-dynamodb-elasticache.md)

# Phần VI — Containers: ECS

- [Docker cho người làm AWS](06-ecs/01-docker.md)
- [ECR](06-ecs/02-ecr.md)
- [ECS: cluster, task, service](06-ecs/03-ecs-khai-niem.md)
- [Lab: Deploy web lên ECS Fargate (Console)](06-ecs/04-lab-ecs-fargate.md)
- [ECS on EC2, Capacity Provider, Auto Scaling](06-ecs/05-ecs-ec2-scaling.md)
- [Secrets, logging, ECS Exec, debug](06-ecs/06-ecs-van-hanh.md)
- [ECS vs EKS vs App Runner vs Lambda](06-ecs/07-so-sanh.md)

# Phần VII — Terraform

- [Terraform là gì, cài đặt](07-terraform/01-gioi-thieu.md)
- [HCL: provider, resource, variable, output](07-terraform/02-hcl-co-ban.md)
- [State & remote backend (S3)](07-terraform/03-state-backend.md)
- [Lab: VPC + EC2 bằng Terraform](07-terraform/04-lab-vpc-ec2.md)
- [Module & cấu trúc dự án](07-terraform/05-modules.md)
- [Lab: ECS Fargate + ALB + RDS bằng Terraform](07-terraform/06-lab-ecs-full.md)
- [Nhiều môi trường: dev / stg / prd](07-terraform/07-moi-truong.md)
- [Nâng cao: import, moved, for_each, testing, lint](07-terraform/08-nang-cao.md)

# Phần VIII — CI/CD

- [GitHub Actions + OIDC với AWS](08-cicd/01-github-actions-oidc.md)
- [Pipeline: build → ECR → deploy ECS](08-cicd/02-pipeline-ecs.md)
- [Terraform trong CI (plan/apply)](08-cicd/03-terraform-ci.md)
- [Blue/Green deployment](08-cicd/04-blue-green.md)

# Phần IX — Vận hành & Bảo mật

- [CloudWatch: logs, metrics, alarms](09-van-hanh-bao-mat/01-cloudwatch.md)
- [Secrets Manager & Parameter Store](09-van-hanh-bao-mat/02-secrets.md)
- [Quản lý cấu hình & biến môi trường](09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md)
- [KMS & mã hoá](09-van-hanh-bao-mat/03-kms.md)
- [WAF, Shield, GuardDuty, CloudTrail](09-van-hanh-bao-mat/04-bao-mat.md)
- [Backup & Disaster Recovery](09-van-hanh-bao-mat/05-backup-dr.md)

# Phần X — Nâng cao

- [Well-Architected Framework](10-nang-cao/01-well-architected.md)
- [Multi-account: Organizations, Identity Center](10-nang-cao/02-multi-account.md)
- [Serverless: Lambda, API Gateway, SQS/SNS/EventBridge](10-nang-cao/03-serverless.md)
- [Tối ưu chi phí](10-nang-cao/04-toi-uu-chi-phi.md)
- [Kiến trúc tham khảo production](10-nang-cao/05-kien-truc-production.md)

# Phần XI — Dự án thực chiến: web full-stack

- [Tổng quan dự án & kiến trúc](11-du-an-thuc-chien/README.md)
  - [Mạng, Security Group & mở cổng](11-du-an-thuc-chien/01-mang-va-cong.md)
  - [Đóng gói ứng dụng: Next.js, Laravel & các stack khác](11-du-an-thuc-chien/02-dong-goi-ung-dung.md)
  - [Database, Redis, OpenSearch, S3, SQS](11-du-an-thuc-chien/03-du-lieu-cache-search.md)
  - [Hạ tầng bằng Terraform](11-du-an-thuc-chien/04-terraform.md)
  - [CI/CD chuẩn cho monorepo](11-du-an-thuc-chien/05-cicd.md)
  - [Go-live, vận hành & chi phí](11-du-an-thuc-chien/06-go-live.md)

# Phần XII — DevOps chuyên sâu trên AWS

- [Tổng quan Phần XII](12-devops-chuyen-sau/README.md)
  - [CloudFormation & CDK](12-devops-chuyen-sau/01-cloudformation-cdk.md)
  - [CI/CD với CodePipeline, CodeBuild, CodeDeploy](12-devops-chuyen-sau/02-aws-codepipeline.md)
  - [EKS & Kubernetes cơ bản](12-devops-chuyen-sau/03-eks-co-ban.md)
  - [EKS nâng cao: Helm, Karpenter, ArgoCD (GitOps)](12-devops-chuyen-sau/04-eks-nang-cao.md)
  - [Batch & job định kỳ](12-devops-chuyen-sau/05-batch-job.md)
  - [Logging tập trung & Observability](12-devops-chuyen-sau/06-logging-observability.md)
  - [Kết nối hybrid: VPN, Direct Connect, Transit Gateway](12-devops-chuyen-sau/07-ket-noi-hybrid.md)
  - [Tự động hoá vận hành & xử lý sự cố](12-devops-chuyen-sau/08-tu-dong-hoa-van-hanh.md)
  - [Golden AMI, Service Connect, SES](12-devops-chuyen-sau/09-ami-service-connect-ses.md)

# Phụ lục

- [Cheat sheet AWS CLI](phu-luc/cheat-sheet-cli.md)
- [Cheat sheet Terraform](phu-luc/cheat-sheet-terraform.md)
- [Thuật ngữ](phu-luc/thuat-ngu.md)
- [Tài nguyên học thêm](phu-luc/tai-nguyen.md)
