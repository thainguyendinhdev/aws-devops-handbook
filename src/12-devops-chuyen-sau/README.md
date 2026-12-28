# Phần XII — DevOps chuyên sâu trên AWS

> **Mục tiêu:**
> - Biết những dịch vụ AWS mà một **DevOps / SRE trong công ty** dùng hằng ngày ngoài luồng deploy web cơ bản
> - Phủ phần lớn kiến thức của đề **DOP-C02** (DevOps Engineer – Professional) và **SOA-C03** (CloudOps Engineer – Associate)
> - Biết khi nào công ty chọn công cụ của AWS (CloudFormation, CodePipeline) và khi nào chọn công cụ bên ngoài (Terraform, GitHub Actions, ArgoCD)
>
> **Liên quan chứng chỉ:** DOP, SOA, SAP, SCS
> **Chi phí lab:** tuỳ chương — EKS (~0.10 USD/giờ cho control plane + node), Transit Gateway / VPN (~0.05 USD/giờ mỗi attachment / kết nối) là các phần đắt nhất. Mọi lab đều có phần *Dọn dẹp*.

## Vì sao cần phần này

Phần I–XI đưa bạn từ con số 0 tới một web app production: VPC → EC2 → ECS → Terraform → GitHub Actions → vận hành. Đó là **xương sống**. Khi đi làm hoặc khi thi DOP, bạn sẽ gặp thêm:

- Công ty dùng **CloudFormation / CDK** thay vì Terraform, hoặc cần **StackSets** để rải cấu hình lên hàng chục account.
- Pipeline chạy trên **CodePipeline / CodeBuild** vì chính sách "mọi thứ nằm trong AWS".
- Hệ thống chạy trên **Kubernetes (EKS)**, deploy bằng **Helm + ArgoCD**.
- Có hàng chục **batch job định kỳ** (tổng hợp dữ liệu, gửi mail, đồng bộ) chạy trên ECS hoặc AWS Batch.
- Cần **log tập trung**, truy vấn log ALB bằng **Athena**, metric Prometheus, trace phân tán.
- Văn phòng / data center nối vào VPC bằng **VPN / Direct Connect**, nhiều VPC nối qua **Transit Gateway**.
- Sự cố lặp lại được xử lý tự động bằng **SSM Automation**, cấu hình sai được **AWS Config** tự sửa.
- Có **golden AMI**, service gọi nhau qua **Service Connect**, gửi email bằng **SES**.

## Bản đồ Phần XII

```mermaid
flowchart TB
    subgraph IaC["Hạ tầng dưới dạng code"]
      C1[01 CloudFormation & CDK]
    end
    subgraph CICD["Build & deploy"]
      C2[02 CodePipeline / CodeBuild / CodeDeploy]
    end
    subgraph K8S["Kubernetes"]
      C3[03 EKS cơ bản] --> C4[04 EKS nâng cao<br/>Helm · Karpenter · ArgoCD]
    end
    subgraph RUN["Chạy & quan sát"]
      C5[05 Batch & job định kỳ]
      C6[06 Logging tập trung & Observability]
    end
    subgraph NET["Mạng doanh nghiệp"]
      C7[07 VPN · Direct Connect · Transit Gateway]
    end
    subgraph OPS["Vận hành"]
      C8[08 Tự động hoá vận hành & xử lý sự cố]
      C9[09 Golden AMI · Service Connect · SES]
    end

    C1 --> C2
    C1 -.StackSets.-> C8
    C2 --> C3
    C2 -.CodeDeploy.-> C9
    C5 --> C6
    C6 --> C8
    C7 --> C8
```

Các chương **độc lập tương đối**: đọc theo thứ tự nếu ôn DOP, hoặc nhảy thẳng vào chương công ty bạn đang dùng.

## Chương nào dùng khi nào

| Chương | Dịch vụ chính | Khi nào gặp trong công ty | Trọng số thi |
|---|---|---|---|
| [01 CloudFormation & CDK](01-cloudformation-cdk.md) | CloudFormation, StackSets, CDK, cfn-init, Guard | Công ty "AWS-native", landing zone nhiều account, Control Tower customizations | **DOP rất cao**, SOA cao |
| [02 CodePipeline, CodeBuild, CodeDeploy](02-aws-codepipeline.md) | CodePipeline V2, CodeBuild, CodeDeploy, CodeArtifact, CodeConnections | Không muốn phụ thuộc GitHub Actions, deploy cross-account, deploy EC2/on-prem | **DOP rất cao**, DVA cao |
| [03 EKS & Kubernetes cơ bản](03-eks-co-ban.md) | EKS, eksctl, kubectl, managed node group, Fargate profile | Hệ thống microservice lớn, team đã quen K8s | DOP trung bình, SAA thấp |
| [04 EKS nâng cao](04-eks-nang-cao.md) | Helm, AWS Load Balancer Controller, Karpenter, Pod Identity, ArgoCD | Vận hành EKS production, GitOps | DOP trung bình |
| [05 Batch & job định kỳ](05-batch-job.md) | EventBridge Scheduler, ECS run-task, AWS Batch, Step Functions | Batch tổng hợp hằng đêm, cron cũ chuyển lên cloud | SAA, DOP trung bình |
| [06 Logging & Observability](06-logging-observability.md) | CloudWatch Logs subscription, Firehose, S3 + Athena, OpenSearch, ADOT, X-Ray, Managed Prometheus / Grafana | Điều tra sự cố, audit, dashboard SRE | **DOP cao**, SOA cao |
| [07 Kết nối hybrid](07-ket-noi-hybrid.md) | Site-to-Site VPN, Client VPN, Direct Connect, Transit Gateway, Route 53 Resolver | Văn phòng / on-prem nối vào AWS, nhiều VPC | SAA cao, **ANS rất cao** |
| [08 Tự động hoá vận hành](08-tu-dong-hoa-van-hanh.md) | SSM Automation, State Manager, AWS Config + remediation, EventBridge, Incident Manager, FIS | Runbook, on-call, tự sửa lỗi cấu hình, chaos engineering | **DOP rất cao**, SOA rất cao |
| [09 Golden AMI, Service Connect, SES](09-ami-service-connect-ses.md) | EC2 Image Builder, Packer, ECS Service Connect, Cloud Map, SES | Chuẩn hoá AMI, microservice trên ECS, email giao dịch | SOA, DOP trung bình |

> 📝 **Thi:** Đề DOP-C02 có 6 domain — *SDLC Automation*, *Configuration Management & IaC*, *Resilient Cloud Solutions*, *Monitoring & Logging*, *Incident & Event Response*, *Security & Compliance*. Chương 01–02 phủ hai domain đầu (chiếm khoảng 39%), chương 06 và 08 phủ phần *Monitoring* và *Incident Response*. Xem chi tiết ở [DOP-C02](../01-chung-chi/dop-c02.md).

## Công cụ AWS hay công cụ bên ngoài?

| Nhu cầu | Công cụ AWS | Công cụ bên ngoài phổ biến | Gợi ý |
|---|---|---|---|
| IaC | CloudFormation, CDK | Terraform / OpenTofu, Pulumi | Team đa cloud hoặc đã có Terraform → giữ Terraform ([Phần VII](../07-terraform/01-gioi-thieu.md)). Landing zone nhiều account, Control Tower → CloudFormation StackSets |
| CI | CodeBuild | GitHub Actions, GitLab CI, Jenkins | Code trên GitHub → GitHub Actions ([Phần VIII](../08-cicd/01-github-actions-oidc.md)). Build cần chạy trong VPC / cần IAM role sẵn → CodeBuild (có thể làm runner cho GitHub Actions) |
| CD | CodePipeline, CodeDeploy | ArgoCD, Flux, Spinnaker | EKS → ArgoCD. ECS / EC2 / Lambda + cross-account → CodePipeline |
| Observability | CloudWatch, X-Ray, Managed Prometheus / Grafana | Datadog, New Relic, Grafana Cloud | Bắt đầu với CloudWatch; khi nhiều cluster / đa cloud mới cân nhắc SaaS |

Không có lựa chọn đúng tuyệt đối — đề thi AWS luôn ưu tiên **dịch vụ managed của AWS** và **ít vận hành nhất** (*least operational overhead*). Ngoài đời, công ty chọn theo kỹ năng sẵn có của team.

## Chuẩn bị

| Công cụ | Cài đặt | Dùng ở chương |
|---|---|---|
| AWS CLI v2 | [chương CLI](../02-nen-tang/03-aws-cli.md) | Tất cả |
| Node.js 22 + `npm i -g aws-cdk` | `brew install node` | 01 |
| `cfn-lint` | `pip install cfn-lint` | 01 |
| `kubectl`, `eksctl`, `helm` | `brew install kubectl eksctl helm` | 03, 04 |
| Session Manager plugin | [chương SSM](../04-ec2/05-ssm.md) | 07, 08 |
| Packer (tuỳ chọn) | `brew install packer` | 09 |

Code mẫu: [`examples/cloudformation`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/cloudformation), [`examples/cdk`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/cdk), [`examples/codepipeline`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/codepipeline) và các thư mục khác được nhắc trong từng chương.
