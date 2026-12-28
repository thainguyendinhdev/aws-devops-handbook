# ECS vs EKS vs App Runner vs Lambda

> **Mục tiêu:**
> - So sánh các cách chạy ứng dụng trên AWS: **ECS (Fargate/EC2), EKS, Lambda, Elastic Beanstalk, Lightsail, App Runner**
> - Có cây quyết định để chọn nhanh cho dự án thật và cho câu hỏi thi
>
> **Liên quan chứng chỉ:** CLF, SAA, DVA, DOP
> **Chi phí lab:** 0 USD (chương so sánh)

## Khái niệm

Cùng một app web có thể chạy trên rất nhiều dịch vụ. Khác biệt nằm ở **mức độ bạn phải tự quản lý** và **mô hình tính tiền**.

```mermaid
flowchart LR
    subgraph Tu_quan["Bạn quản lý nhiều hơn"]
        EC2["EC2<br/>(máy ảo)"]
        EKS_EC2["EKS + node EC2"]
        ECS_EC2["ECS on EC2"]
    end
    subgraph Giua["Ở giữa"]
        EB["Elastic Beanstalk"]
        ECS_F["ECS Fargate"]
        EKS_F["EKS Fargate / Auto Mode"]
    end
    subgraph AWS_quan["AWS quản lý nhiều hơn"]
        EXP["ECS Express Mode<br/>(App Runner cũ)"]
        L["Lambda"]
    end
    Tu_quan --> Giua --> AWS_quan
```

### Bảng so sánh

| Tiêu chí | **ECS Fargate** | **ECS on EC2** | **EKS** | **Lambda** | **Elastic Beanstalk** | **Lightsail** | **App Runner** |
|---|---|---|---|---|---|---|---|
| Đơn vị deploy | Container | Container | Container (Pod) | Hàm / container image | Code hoặc container | VPS / container | Container hoặc source |
| Quản lý server | Không | Có (ASG) | Node: có (hoặc Fargate / Auto Mode) | Không | AWS dựng EC2 hộ, bạn vẫn thấy EC2 | VPS đơn giản | Không |
| Độ phức tạp | Thấp–trung bình | Trung bình | **Cao** (Kubernetes) | Thấp (nhưng phải thiết kế event-driven) | Thấp | Rất thấp | Rất thấp |
| Tính tiền | vCPU + GB theo giây | Theo EC2 | **0.10 USD/giờ/cluster** + node | Theo request + GB-giây | Theo EC2/ALB bên dưới | Gói cố định/tháng | vCPU + GB, có trạng thái nghỉ |
| Thời gian chạy tối đa | Không giới hạn | Không giới hạn | Không giới hạn | **15 phút** / lần gọi | Không giới hạn | Không giới hạn | Không giới hạn |
| Scale về 0 | Không (min 1 task với service; có thể đặt 0 thủ công) | Không | Không mặc định (KEDA…) | **Có** | Không | Không | Gần như (tạm dừng / chỉ tính RAM khi idle) |
| Cold start | Không (task chạy sẵn) | Không | Không | Có (ms – vài giây) | Không | Không | Không |
| GPU | Không | **Có** | **Có** | Không | Có (qua EC2) | Không | Không |
| Portability | Tốt (image chuẩn OCI) | Tốt | **Rất tốt** (Kubernetes chạy mọi nơi) | Thấp (gắn với AWS) | Trung bình | Thấp | Trung bình |
| Hợp với | Web/API, worker — **lựa chọn mặc định** | Tải lớn ổn định, cần GPU, tối ưu chi phí | Team đã dùng K8s, multi-cloud, hệ sinh thái Helm/operators | Event-driven, API traffic thất thường, cron, xử lý file | Đưa app truyền thống lên nhanh | Blog, web nhỏ, người mới | (Đóng với khách hàng mới — xem dưới) |

> ⚠️ **Thay đổi quan trọng (cập nhật: 12/2026):** **AWS App Runner ngừng nhận khách hàng mới từ 30/04/2026**. Khách hàng hiện tại vẫn dùng được (kể cả tạo service mới), AWS vẫn duy trì bảo mật và tính sẵn sàng nhưng không thêm tính năng mới. Với workload container mới, AWS khuyến nghị **Amazon ECS Express Mode** — một tính năng của ECS tự dựng ALB, auto scaling, HTTPS chỉ từ image. Nguồn: [AWS App Runner availability change](https://docs.aws.amazon.com/apprunner/latest/dg/apprunner-availability-change.html). Đề thi có thể vẫn nhắc tới App Runner như "cách đơn giản nhất chạy web container" — hiểu ý đồ câu hỏi, còn dự án mới thì chọn ECS.

### Thêm vài lựa chọn đáng biết

| Dịch vụ | Mô tả ngắn |
|---|---|
| **ECS Express Mode** | Chạy web container trên ECS chỉ với image + vài tham số; AWS tạo sẵn ALB, target group, scaling, HTTPS. Thay thế App Runner |
| **ECS Managed Instances** | ECS trên EC2 nhưng AWS lo chọn/vá/scale instance; dùng khi cần GPU hoặc instance đặc thù mà không muốn quản lý ASG |
| **EKS Auto Mode** | EKS với node, add-on, scaling do AWS quản lý (dựa trên Karpenter) |
| **AWS Batch** | Job batch/HPC trên ECS/EKS/Fargate, có hàng đợi, ưu tiên, array jobs |
| **Amplify Hosting** | Frontend (React/Next.js) + SSR, CI/CD từ Git |
| **S3 + CloudFront** | Website tĩnh (SPA) — rẻ nhất, xem [lab static website](../05-storage-database/02-lab-static-website.md) |

### ECS hay EKS?

| Câu hỏi | Nếu "có" → |
|---|---|
| Team đã thành thạo Kubernetes, dùng Helm, ArgoCD, operators? | EKS |
| Cần chạy cùng một nền tảng trên nhiều cloud / on-prem? | EKS (hoặc ECS Anywhere nếu chỉ cần on-prem) |
| Hệ thống có hàng trăm microservice, cần service mesh, CRD, policy engine? | EKS |
| Team nhỏ, muốn ít thứ phải vận hành, tích hợp sâu với AWS (IAM, ALB, CloudWatch)? | **ECS** |
| Ngân sách nhỏ? | ECS (control plane miễn phí, EKS ~73 USD/tháng/cluster chỉ riêng control plane) |

### ECS Fargate hay Lambda?

| Đặc điểm workload | Lambda | ECS Fargate |
|---|---|---|
| Request thưa, có lúc 0 traffic | ✅ trả tiền theo request | Luôn trả cho task chạy |
| Traffic đều, cao liên tục | Có thể đắt hơn | ✅ rẻ hơn |
| Mỗi xử lý > 15 phút | ❌ | ✅ |
| Kết nối lâu dài (WebSocket server, gRPC streaming) | Hạn chế (dùng API Gateway WebSocket) | ✅ |
| Framework web có sẵn (Express, Laravel, Spring) | Cần adapter (Lambda Web Adapter, Bref…) | ✅ chạy nguyên trạng |
| Xử lý sự kiện S3/SQS/DynamoDB Streams | ✅ tích hợp native | Phải tự poll |
| Cold start nhạy cảm | Cần provisioned concurrency / SnapStart | ✅ không có |

## Sơ đồ

Cây quyết định:

```mermaid
flowchart TD
    S([App cần chạy trên AWS]) --> Q1{Chỉ là web tĩnh / SPA?}
    Q1 -->|Có| STATIC["S3 + CloudFront<br/>hoặc Amplify Hosting"]
    Q1 -->|Không| Q2{"Event-driven, mỗi lần xử lý < 15 phút,<br/>traffic thất thường hoặc có lúc = 0?"}
    Q2 -->|Có| LAMBDA["Lambda<br/>(+ API Gateway / SQS / EventBridge)"]
    Q2 -->|Không| Q3{Đã đóng gói container được?}
    Q3 -->|"Chưa, app truyền thống,<br/>muốn lên nhanh"| Q3b{Quy mô?}
    Q3b -->|"Rất nhỏ, 1 máy,<br/>giá cố định"| LS["Lightsail"]
    Q3b -->|Cần ASG, ALB| EB["Elastic Beanstalk<br/>(hoặc container hoá rồi dùng ECS)"]
    Q3 -->|Có| Q4{Team đã dùng Kubernetes /<br/>cần multi-cloud, Helm, CRD?}
    Q4 -->|Có| EKS["EKS<br/>(Auto Mode / managed node group / Fargate)"]
    Q4 -->|Không| Q5{Cần GPU, instance đặc thù<br/>hoặc tối ưu chi phí ở quy mô lớn?}
    Q5 -->|Có| ECSEC2["ECS on EC2<br/>hoặc ECS Managed Instances"]
    Q5 -->|Không| Q6{Muốn cấu hình tối thiểu,<br/>chỉ có image?}
    Q6 -->|Có| EXP["ECS Express Mode"]
    Q6 -->|"Không, muốn kiểm soát<br/>VPC, ALB, deploy"| FARGATE["⭐ ECS Fargate<br/>(lộ trình chính của sách)"]
```

## Thực hành

Bài tập tự làm (không bắt buộc): deploy cùng app mẫu bằng 2 cách và so sánh.

| Bài | Gợi ý |
|---|---|
| Lambda | Dùng [AWS Lambda Web Adapter](https://github.com/awslabs/aws-lambda-web-adapter) để chạy nguyên Express app trong Lambda container image; gắn **Lambda Function URL** |
| ECS Express Mode | ECS Console → *Express Mode* → chọn image `demo-web` trên ECR, port 3000, health check `/health` |
| Lightsail | Lightsail → *Containers* → tạo container service nano, deploy image công khai |

Ghi lại: số bước, thời gian từ lúc bắt đầu tới URL chạy được, chi phí ước tính mỗi tháng với 1 triệu request.

### Ước tính chi phí nhanh (Tokyo, minh hoạ, cập nhật: 12/2026)

Web nhỏ, 24/7, 2 bản chạy, 0.25 vCPU / 0.5 GB:

| Lựa chọn | Thành phần chính | Ước tính/tháng |
|---|---|---|
| ECS Fargate (public subnet) | 2 task + ALB + 2 IPv4 | ~23 USD task + ~18 USD ALB + ~7 USD IPv4 ≈ **48 USD** |
| ECS Fargate (private + 1 NAT) | Như trên + NAT | ≈ **95 USD** |
| ECS Fargate Spot | Task giảm ~70% | ≈ **35 USD** |
| Lambda + Function URL | 1 triệu request, 200 ms, 512 MB | ≈ **2–3 USD** |
| EC2 t3.micro đơn | 1 instance + IPv4 | ≈ **13 USD** (hoặc Free Tier) |
| EKS | Control plane + 2 node t3.small | ≈ 73 + 40 ≈ **113 USD+** |

Dùng [AWS Pricing Calculator](https://calculator.aws/) để tính chính xác cho region và cấu hình của bạn.

## Kiểm tra kết quả

Tự trả lời: với dự án hiện tại của bạn, chọn dịch vụ nào và vì sao? Viết lại lý do theo 4 tiêu chí: **vận hành, chi phí, khả năng scale, kỹ năng của team**.

## Dọn dẹp tài nguyên

Nếu đã làm bài tập: xoá Lambda function + Function URL, ECS Express service (xoá cả ALB nó tạo), Lightsail container service.

## Ghi nhớ cho kỳ thi

- 📝 "Ít vận hành nhất để chạy container" → **Fargate** (ECS hoặc EKS). "Không quản lý server, chạy theo sự kiện, < 15 phút" → **Lambda**.
- 📝 "Đã dùng Kubernetes on-prem, muốn chuyển lên AWS giữ nguyên công cụ" → **EKS**. Chạy K8s on-prem do AWS quản lý → **EKS Anywhere**; ECS trên máy on-prem → **ECS Anywhere**.
- 📝 "Developer không biết hạ tầng, upload code là chạy, có ASG/ALB" → **Elastic Beanstalk**.
- 📝 "VPS giá cố định, đơn giản cho người mới" → **Lightsail**.
- 📝 Lambda: timeout tối đa 15 phút, memory 128 MB–10 GB, container image tới 10 GB, ephemeral `/tmp` tới 10 GB.
- 📝 Job batch dài, cần hàng đợi và ưu tiên → **AWS Batch**.
- 📝 EKS tính phí control plane theo giờ; ECS control plane miễn phí.

## Câu hỏi ôn tập

**1.** Startup có API REST với traffic rất thất thường (đêm gần như 0 request), mỗi request xử lý < 1 giây. Muốn chi phí thấp nhất và không quản lý server. Chọn gì?

<details><summary>Đáp án</summary>

**Lambda** + API Gateway (hoặc Function URL). Trả theo request, tự scale về 0. ECS Fargate luôn tốn tiền cho task chạy kể cả khi không có traffic.
</details>

**2.** Công ty có 80 microservice đang chạy Kubernetes on-prem với Helm chart và ArgoCD, muốn lên AWS với ít thay đổi nhất. Chọn gì?

<details><summary>Đáp án</summary>

**Amazon EKS** — giữ nguyên Kubernetes API, Helm, ArgoCD. Có thể dùng EKS Auto Mode hoặc managed node groups để giảm vận hành node.
</details>

**3.** Job xử lý video mất 40 phút mỗi file, chạy khi có file mới trên S3. Lambda có phù hợp không? Đề xuất?

<details><summary>Đáp án</summary>

Không — Lambda tối đa 15 phút. Dùng S3 event → EventBridge → **ECS RunTask trên Fargate** (hoặc **AWS Batch**). Lambda chỉ nên làm phần điều phối nhẹ.
</details>

**4.** Team 3 developer, web Laravel đã có Dockerfile, muốn kiểm soát VPC, ALB, deploy rolling, không muốn học Kubernetes. Chọn gì?

<details><summary>Đáp án</summary>

**ECS Fargate** — không quản lý server, control plane miễn phí, tích hợp ALB/IAM/CloudWatch, đúng lộ trình của sách này.
</details>
