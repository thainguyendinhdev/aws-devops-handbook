# AWS DevOps Handbook — Từ cơ bản đến nâng cao

Ebook mã nguồn mở (tiếng Việt) để **ôn chứng chỉ AWS** và **tự tay deploy một web app lên AWS** bằng EC2, ECS Fargate, Terraform và GitHub Actions.

```mermaid
flowchart LR
    A[Nền tảng<br/>IAM · CLI · Billing] --> B[Networking<br/>VPC · ALB · Route 53]
    B --> C[EC2<br/>deploy thủ công]
    C --> D[Containers<br/>Docker · ECR · ECS]
    D --> E[Terraform<br/>Infrastructure as Code]
    E --> F[CI/CD<br/>GitHub Actions + OIDC]
    F --> G[Vận hành<br/>CloudWatch · Security · DR]
    G --> H[Nâng cao<br/>Multi-account · Cost · Well-Architected]
```

## Đọc ở đâu

| Cách đọc | Lệnh / link |
|---|---|
| Trên GitHub | Mở [`src/SUMMARY.md`](src/SUMMARY.md) rồi bấm vào từng chương |
| Bản web (GitHub Pages) | `https://thainguyendinhdev.github.io/aws-devops-handbook/` (sau khi bật Pages) |
| Chạy local | `brew install mdbook mdbook-mermaid && mdbook-mermaid install . && mdbook serve --open` |

## Nội dung

| Phần | Chủ đề | Chứng chỉ liên quan |
|---|---|---|
| I | [Chứng chỉ AWS: chọn gì, ôn gì](src/01-chung-chi/README.md) | Tất cả |
| II | [Nền tảng: tài khoản, IAM, CLI, billing](src/02-nen-tang/01-tai-khoan.md) | CLF, SAA |
| III | [Networking: VPC, SG, Route 53, ALB, CloudFront](src/03-networking/01-vpc.md) | SAA, SOA, ANS |
| IV | [EC2: deploy web, Launch Template, ASG, SSM](src/04-ec2/01-ec2-co-ban.md) | SAA, SOA |
| V | [Storage & DB: S3, EBS, EFS, RDS, DynamoDB](src/05-storage-database/01-s3.md) | SAA, DVA |
| VI | [Containers: Docker, ECR, ECS Fargate](src/06-ecs/01-docker.md) | SAA, DVA, DOP |
| VII | [Terraform: cơ bản → module → multi-env](src/07-terraform/01-gioi-thieu.md) | (HashiCorp Terraform Associate) |
| VIII | [CI/CD: GitHub Actions, OIDC, Blue/Green](src/08-cicd/01-github-actions-oidc.md) | DVA, DOP |
| IX | [Vận hành & bảo mật, cấu hình env / Parameter Store](src/09-van-hanh-bao-mat/01-cloudwatch.md) | SOA, SCS |
| X | [Nâng cao: Well-Architected, multi-account, serverless, cost](src/10-nang-cao/01-well-architected.md) | SAP, DOP |
| XI | [Dự án thực chiến: Next.js + Laravel + MySQL + Redis + OpenSearch, CI/CD chuẩn](src/11-du-an-thuc-chien/README.md) | SAA, DOP |
| XII | [DevOps chuyên sâu: CloudFormation, CodePipeline, EKS, batch, logging, hybrid, automation](src/12-devops-chuyen-sau/README.md) | DOP, SOA |

## Code mẫu

```
examples/
├── app/                      # Node.js web app + Dockerfile dùng xuyên suốt sách
├── terraform/
│   ├── 00-bootstrap-backend/ # S3 bucket chứa Terraform state
│   ├── 01-ec2-basic/         # 1 EC2 chạy web
│   ├── 02-vpc-ec2/           # VPC tự dựng + ALB + Auto Scaling Group
│   ├── 03-ecs-fargate/       # VPC + ALB + ECS Fargate + RDS (modules, envs dev/prd)
│   └── 04-github-oidc/       # IAM role cho GitHub Actions
├── cicd/                     # GitHub Actions workflow mẫu (deploy ECS, Terraform plan/apply)
├── fullstack/                # Dự án thực chiến: Next.js + Laravel + MySQL + Valkey + OpenSearch
│   ├── backend/ frontend/    #   Dockerfile, nginx, entrypoint, .env.example
│   ├── infra/                #   Terraform dev/stg/prd (ALB, WAF, ECS, RDS, ElastiCache, OpenSearch, SQS, CloudFront)
│   └── .github/workflows/    #   CI (path filter, test, scan) + deploy (migrate, promote, approval)
├── cloudformation/           # Template VPC+EC2 (cfn-init) và ECS Fargate
├── cdk/                      # CDK TypeScript: ALB + Fargate service
├── codepipeline/             # buildspec, appspec, pipeline V2
├── eks/                      # Terraform EKS, manifest K8s, Helm chart, Argo CD
└── batch/                    # EventBridge Scheduler → ECS RunTask + cảnh báo khi job lỗi
```

> ⚠️ **Chi phí:** Các lab đều có phần *Dọn dẹp tài nguyên*. NAT Gateway, ALB, RDS, EKS tính tiền theo giờ kể cả khi không dùng — luôn chạy `terraform destroy` hoặc xoá thủ công sau khi học. Hãy bật **AWS Budgets** ngay từ [chương 1](src/02-nen-tang/01-tai-khoan.md).

## Đóng góp & cập nhật

Xem [CONTRIBUTING.md](CONTRIBUTING.md) cho quy ước viết, và [CHANGELOG.md](CHANGELOG.md) cho lịch sử cập nhật.

## License

- Nội dung sách (`src/`): [CC BY-SA 4.0](LICENSE)
- Code mẫu (`examples/`): [MIT](examples/LICENSE)
