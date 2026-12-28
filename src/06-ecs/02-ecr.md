# ECR

> **Mục tiêu:**
> - Tạo repository ECR `demo-web`, đăng nhập, push image app mẫu
> - Cấu hình **tag immutability**, **image scanning**, **lifecycle policy** để tự xoá image cũ
> - Hiểu repository policy (cross-account), replication, pull through cache
>
> **Liên quan chứng chỉ:** DVA, DOP, SAA, SOA
> **Chi phí lab:** Lưu trữ 0.10 USD/GB-tháng (Free Tier 500 MB/tháng cho private repo trong 12 tháng đầu với account cũ); data transfer trong cùng region miễn phí

## Khái niệm

**Amazon ECR (Elastic Container Registry)** là registry Docker/OCI được quản lý: lưu image trên S3 phía sau, mã hoá sẵn, tích hợp IAM. ECS, EKS, Lambda, App Runner pull image từ ECR mà không cần quản lý username/password.

| Khái niệm | Ý nghĩa |
|---|---|
| **Registry** | Mỗi account mỗi region có một registry: `<account-id>.dkr.ecr.<region>.amazonaws.com` |
| **Repository** | Một "thư mục" image, ví dụ `demo-web`. URI: `<registry>/demo-web` |
| **Image tag** | `v1`, `3f2a1c9`, `latest` |
| **Tag immutability** | `IMMUTABLE`: không thể ghi đè tag đã tồn tại → đảm bảo `v1` luôn là một image duy nhất |
| **Image scanning** | *Basic* (miễn phí, quét CVE của OS khi push) hoặc *Enhanced* (Amazon Inspector, quét liên tục cả package ngôn ngữ, tính phí) |
| **Lifecycle policy** | Quy tắc tự xoá image (giữ N image gần nhất, xoá untagged sau X ngày) |
| **Repository policy** | Resource-based policy: cho account/role khác pull/push |
| **Replication** | Tự sao chép image sang region/account khác (DR, multi-region) |
| **Pull through cache** | ECR làm cache cho Docker Hub, GHCR, Quay, ECR Public… → tránh rate limit Docker Hub |

Có hai loại: **ECR private** (dùng cho app của bạn) và **ECR Public** (`public.ecr.aws`, phân phối image công khai, ví dụ `public.ecr.aws/docker/library/node:22-alpine`).

## Sơ đồ

```mermaid
sequenceDiagram
    participant Dev as Laptop / CI
    participant STS as AWS API (ecr:GetAuthorizationToken)
    participant ECR as ECR demo-web
    participant ECS as ECS Task (execution role)
    Dev->>STS: aws ecr get-login-password
    STS-->>Dev: token (hiệu lực 12 giờ)
    Dev->>ECR: docker login + docker push demo-web:v1
    ECR->>ECR: Scan on push, áp tag immutability
    ECS->>ECR: Pull demo-web:v1 (quyền từ task execution role)
    ECR-->>ECS: Image layers
    Note over ECR: Lifecycle policy chạy định kỳ:<br/>xoá untagged > 7 ngày, giữ 30 image mới nhất
```

## Thực hành

### Bước 1 — Tạo repository

**Console:** ECR → *Private registry* → **Repositories** → **Create repository**

| Trường | Giá trị |
|---|---|
| Repository name | `demo-web` |
| Image tag mutability | **Immutable** |
| Encryption | AES-256 (mặc định) — hoặc KMS nếu cần CMK |
| Image scanning | Cấu hình ở cấp registry: *Private registry* → *Settings* → *Scanning* → Basic, *Scan on push* với filter `*` |

→ **Create**.

**CLI:**

```bash
export AWS_REGION=ap-northeast-1
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export ECR_REGISTRY=$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com

aws ecr create-repository \
  --repository-name demo-web \
  --image-tag-mutability IMMUTABLE \
  --image-scanning-configuration scanOnPush=true \
  --encryption-configuration encryptionType=AES256
```

> 💡 **Mẹo:** Với `IMMUTABLE`, push lại cùng tag sẽ lỗi `ImageTagAlreadyExistsException`. Vì vậy hãy tag bằng **git SHA** hoặc số build, không dùng `latest` để deploy.

### Bước 2 — Đăng nhập Docker vào ECR

```bash
aws ecr get-login-password --region $AWS_REGION \
  | docker login --username AWS --password-stdin $ECR_REGISTRY
# Login Succeeded
```

Token hết hạn sau **12 giờ**. Trên CI dùng action `aws-actions/amazon-ecr-login` ([chương CI/CD](../08-cicd/02-pipeline-ecs.md)).

IAM tối thiểu để push:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    { "Effect": "Allow", "Action": "ecr:GetAuthorizationToken", "Resource": "*" },
    {
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer"
      ],
      "Resource": "arn:aws:ecr:ap-northeast-1:123456789012:repository/demo-web"
    }
  ]
}
```

### Bước 3 — Build và push

```bash
cd examples/app
IMAGE_TAG=$(git rev-parse --short HEAD 2>/dev/null || echo v1)

# --platform linux/amd64 nếu bạn dùng Mac Apple Silicon và task Fargate X86_64
docker buildx build --platform linux/amd64 \
  -t $ECR_REGISTRY/demo-web:$IMAGE_TAG \
  --push .

aws ecr describe-images --repository-name demo-web \
  --query 'sort_by(imageDetails,&imagePushedAt)[-5:].[imageTags[0],imageSizeInBytes,imagePushedAt]' \
  --output table
```

Không dùng buildx:

```bash
docker build -t demo-web:$IMAGE_TAG .
docker tag demo-web:$IMAGE_TAG $ECR_REGISTRY/demo-web:$IMAGE_TAG
docker push $ECR_REGISTRY/demo-web:$IMAGE_TAG
```

### Bước 4 — Xem kết quả scan

**Console:** ECR → `demo-web` → chọn image → tab **Vulnerabilities**.

```bash
aws ecr wait image-scan-complete --repository-name demo-web --image-id imageTag=$IMAGE_TAG
aws ecr describe-image-scan-findings --repository-name demo-web --image-id imageTag=$IMAGE_TAG \
  --query 'imageScanFindings.findingSeverityCounts'
```

| | Basic scanning | Enhanced scanning (Amazon Inspector) |
|---|---|---|
| Giá | Miễn phí | Tính phí theo image được quét |
| Phạm vi | Package hệ điều hành | OS + package ngôn ngữ (npm, pip, Maven…) |
| Thời điểm | Khi push / thủ công | Khi push **và liên tục** khi có CVE mới |
| Kết quả | ECR console/API | Inspector + Security Hub + EventBridge |

### Bước 5 — Lifecycle policy

Mục tiêu: xoá image **untagged** sau 7 ngày, chỉ giữ **30** image gần nhất.

```json
{
  "rules": [
    {
      "rulePriority": 1,
      "description": "Expire untagged images after 7 days",
      "selection": {
        "tagStatus": "untagged",
        "countType": "sinceImagePushed",
        "countUnit": "days",
        "countNumber": 7
      },
      "action": { "type": "expire" }
    },
    {
      "rulePriority": 2,
      "description": "Keep last 30 images",
      "selection": {
        "tagStatus": "any",
        "countType": "imageCountMoreThan",
        "countNumber": 30
      },
      "action": { "type": "expire" }
    }
  ]
}
```

```bash
# Thử trước kết quả (không xoá thật)
aws ecr start-lifecycle-policy-preview --repository-name demo-web \
  --lifecycle-policy-text file://lifecycle.json
aws ecr get-lifecycle-policy-preview --repository-name demo-web

# Áp dụng
aws ecr put-lifecycle-policy --repository-name demo-web \
  --lifecycle-policy-text file://lifecycle.json
```

> ⚠️ **Cảnh báo:** Rule `tagStatus: any` phải có `rulePriority` lớn nhất (chạy sau cùng). Cẩn thận: image đang được ECS service dùng **vẫn có thể bị xoá** nếu rơi ngoài 30 bản — giữ số lượng đủ lớn để rollback.

### Bước 6 — Cho account khác pull (repository policy)

Ví dụ account prd `222222222222` pull image build ở account tooling:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "AllowPullFromPrd",
    "Effect": "Allow",
    "Principal": { "AWS": "arn:aws:iam::222222222222:root" },
    "Action": [
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchCheckLayerAvailability"
    ]
  }]
}
```

```bash
aws ecr set-repository-policy --repository-name demo-web --policy-text file://repo-policy.json
```

Phía account prd, task execution role vẫn cần quyền `ecr:GetAuthorizationToken` và các action trên.

### Bước 7 — Pull through cache (tránh rate limit Docker Hub)

```bash
aws ecr create-pull-through-cache-rule \
  --ecr-repository-prefix ecr-public \
  --upstream-registry-url public.ecr.aws

# Dùng trong Dockerfile:
# FROM <account>.dkr.ecr.ap-northeast-1.amazonaws.com/ecr-public/docker/library/node:22-alpine
```

Docker Hub làm upstream thì cần lưu credential Docker Hub trong Secrets Manager (tên bắt đầu bằng `ecr-pullthroughcache/`).

### Terraform

```hcl
resource "aws_ecr_repository" "web" {
  name                 = "demo-web"
  image_tag_mutability = "IMMUTABLE"
  force_delete         = true # lab: cho phép destroy khi repo còn image

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

resource "aws_ecr_lifecycle_policy" "web" {
  repository = aws_ecr_repository.web.name
  policy     = file("${path.module}/lifecycle.json")
}

output "repository_url" {
  value = aws_ecr_repository.web.repository_url
}
```

## Kiểm tra kết quả

```bash
aws ecr describe-repositories --repository-names demo-web \
  --query 'repositories[0].[repositoryUri,imageTagMutability,imageScanningConfiguration.scanOnPush]'
aws ecr list-images --repository-name demo-web
docker pull $ECR_REGISTRY/demo-web:$IMAGE_TAG
```

Thử push lại cùng tag → phải nhận lỗi `tag invalid: The image tag '...' already exists ... cannot be overwritten because the repository is immutable`.

## Dọn dẹp tài nguyên

```bash
aws ecr delete-repository --repository-name demo-web --force   # --force xoá cả image
aws ecr delete-pull-through-cache-rule --ecr-repository-prefix ecr-public
```

> Nếu bạn làm tiếp [Lab ECS Fargate](04-lab-ecs-fargate.md), giữ lại repo `demo-web`.

## Ghi nhớ cho kỳ thi

- 📝 `aws ecr get-login-password | docker login --username AWS --password-stdin <registry>`; token 12 giờ.
- 📝 ECS pull image bằng **task execution role** (policy `AmazonECSTaskExecutionRolePolicy`), không phải task role.
- 📝 Task trong private subnet không NAT cần VPC endpoints `ecr.api`, `ecr.dkr` (interface) và **S3 gateway endpoint** (layer image nằm trên S3), thêm `logs` nếu dùng awslogs.
- 📝 Chống ghi đè tag → **tag immutability**. Dọn image cũ → **lifecycle policy**. Quét CVE liên tục cả package ngôn ngữ → **Enhanced scanning (Inspector)**.
- 📝 Dùng image cross-account → **repository policy** + quyền IAM phía người pull. Multi-region → **replication**.

## Câu hỏi ôn tập

**1.** ECS task trong private subnet (không có NAT Gateway) báo `CannotPullContainerError`. Cần tạo gì?

<details><summary>Đáp án</summary>

VPC interface endpoints `com.amazonaws.<region>.ecr.api` và `com.amazonaws.<region>.ecr.dkr`, **S3 gateway endpoint** (để tải layer), và `logs` endpoint nếu dùng awslogs. SG của endpoint cho phép 443 từ subnet của task. Ngoài ra kiểm tra execution role có quyền ECR.
</details>

**2.** Đội bảo mật muốn đảm bảo image đã deploy với tag `v1.2.0` không bao giờ bị thay nội dung. Cấu hình gì?

<details><summary>Đáp án</summary>

Bật **tag immutability = IMMUTABLE** trên repository. (Hoặc deploy theo **digest** `@sha256:…` trong task definition.)
</details>

**3.** Chi phí ECR tăng vì mỗi lần CI build lại đẩy một image. Giải pháp tự động?

<details><summary>Đáp án</summary>

**Lifecycle policy**: expire untagged sau vài ngày và chỉ giữ N image gần nhất (hoặc theo tiền tố tag như `pr-` sau 14 ngày).
</details>

**4.** Basic scanning khác Enhanced scanning như thế nào?

<details><summary>Đáp án</summary>

Basic: miễn phí, quét CVE package OS khi push/thủ công. Enhanced: dùng **Amazon Inspector**, quét cả package ngôn ngữ lập trình, quét **liên tục** khi có CVE mới, đẩy finding sang Security Hub/EventBridge, có tính phí.
</details>
