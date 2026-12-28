# GitHub Actions + OIDC với AWS

> **Mục tiêu:**
> - Hiểu vì sao **không** nên lưu `AWS_ACCESS_KEY_ID` trong GitHub Secrets
> - Hiểu luồng OIDC: GitHub phát token → AWS STS đổi thành credential tạm thời
> - Tạo OIDC provider + IAM role `demo-github-actions` bằng Console và Terraform
> - Viết trust policy chỉ cho đúng repo / branch / environment, permission tối thiểu cho ECR + ECS
>
> **Liên quan chứng chỉ:** DVA, SOA, DOP, SCS
> **Chi phí lab:** 0 USD (IAM miễn phí)

## Khái niệm

### Vấn đề của access key dài hạn

Cách "cổ điển": tạo IAM user `github-deployer`, sinh access key, dán vào GitHub Secrets. Nhược điểm:

| Rủi ro | Hậu quả |
|---|---|
| Key **không bao giờ hết hạn** (trừ khi bạn tự rotate) | Lộ một lần = bị dùng mãi |
| Key nằm ở nhiều nơi (Secrets, máy dev, log…) | Khó biết ai đang dùng, khó thu hồi |
| Bất kỳ workflow nào trong repo (kể cả branch thử nghiệm) đều dùng được | Không phân biệt dev / prd |
| Phải rotate thủ công | Thường bị quên |

### OIDC (OpenID Connect) giải quyết thế nào

GitHub Actions có sẵn một **OIDC identity provider**. Mỗi lần job chạy, GitHub có thể phát cho job một **JWT** (token ký số) mô tả *job này là ai*: repo nào, branch nào, environment nào, ai kích hoạt…

AWS IAM được cấu hình để **tin** token do `token.actions.githubusercontent.com` ký. Job gửi token cho **AWS STS** (`AssumeRoleWithWebIdentity`), STS kiểm tra chữ ký + điều kiện trong trust policy rồi trả về **credential tạm thời** (mặc định 1 giờ).

→ Không có secret nào được lưu. Credential tự hết hạn. Quyền gắn với *repo + branch + environment* cụ thể.

### Các claim quan trọng trong token

```json
{
  "iss": "https://token.actions.githubusercontent.com",
  "aud": "sts.amazonaws.com",
  "sub": "repo:thainguyendinhdev/demo-web:environment:prd",
  "repository": "thainguyendinhdev/demo-web",
  "ref": "refs/heads/main",
  "environment": "prd",
  "event_name": "push",
  "workflow_ref": "thainguyendinhdev/demo-web/.github/workflows/deploy-ecs.yml@refs/heads/main",
  "actor": "thainguyendinhdev"
}
```

Claim `sub` (subject) là thứ bạn dùng để giới hạn trong trust policy. Định dạng phụ thuộc vào ngữ cảnh job:

| Ngữ cảnh job | Giá trị `sub` |
|---|---|
| Job có `environment: prd` | `repo:OWNER/REPO:environment:prd` |
| Push lên branch (không có environment) | `repo:OWNER/REPO:ref:refs/heads/main` |
| Push tag | `repo:OWNER/REPO:ref:refs/tags/v1.2.0` |
| Pull request | `repo:OWNER/REPO:pull_request` |

> ⚠️ **Cảnh báo:** Khi job khai báo `environment`, `sub` **chuyển sang dạng `environment:…`** và không còn chứa `ref`. Đây là lỗi hay gặp nhất: trust policy chỉ cho `ref:refs/heads/main` nhưng job có `environment: prd` → `Not authorized to perform sts:AssumeRoleWithWebIdentity`.

## Sơ đồ

```mermaid
sequenceDiagram
    autonumber
    participant J as GitHub Actions job
    participant G as GitHub OIDC Provider<br/>token.actions.githubusercontent.com
    participant S as AWS STS
    participant I as IAM (trust policy)
    participant A as ECR / ECS

    J->>G: Xin ID token (cần permissions: id-token: write)
    G-->>J: JWT ký số (sub = repo:owner/repo:environment:prd)
    J->>S: AssumeRoleWithWebIdentity(RoleArn, JWT)
    S->>G: Lấy public key (JWKS) để xác minh chữ ký
    S->>I: Kiểm tra aud, sub có khớp Condition?
    I-->>S: Khớp
    S-->>J: AccessKeyId + SecretAccessKey + SessionToken (hết hạn sau 1h)
    J->>A: docker push / ecs:UpdateService bằng credential tạm
```

```mermaid
flowchart LR
    subgraph GitHub
      R[repo thainguyendinhdev/demo-web] --> W[workflow deploy-ecs.yml]
      W -->|environment: dev| JD[job deploy-dev]
      W -->|environment: prd<br/>cần duyệt| JP[job deploy-prd]
    end
    subgraph AWS["AWS account"]
      P[OIDC provider] --> ROLE[IAM role<br/>demo-github-actions]
      ROLE --> POL[Policy: ECR push<br/>ECS deploy<br/>PassRole demo-*-execution / -task]
    end
    JD -- JWT --> P
    JP -- JWT --> P
```

## Thực hành

### Cách 1 — Console

**Bước 1: Tạo identity provider**

1. Console → **IAM** → **Identity providers** → **Add provider**.
2. **Provider type:** `OpenID Connect`.
3. **Provider URL:** `https://token.actions.githubusercontent.com`.
4. **Audience:** `sts.amazonaws.com`.
5. **Add provider**.

> 💡 **Mẹo:** Trước đây phải bấm *Get thumbprint*. Hiện AWS tự xác minh chứng chỉ của GitHub bằng thư viện CA tin cậy, thumbprint không còn được dùng cho provider này (cập nhật: 12/2026).

**Bước 2: Tạo role**

1. **IAM** → **Roles** → **Create role**.
2. **Trusted entity type:** `Web identity`.
3. **Identity provider:** `token.actions.githubusercontent.com`; **Audience:** `sts.amazonaws.com`.
4. **GitHub organization:** `thainguyendinhdev`; **GitHub repository:** `demo-web`; **GitHub branch:** để trống (ta sửa trust policy bằng tay ở bước 5).
5. **Next** → chưa gắn policy → **Role name:** `demo-github-actions` → **Create role**.
6. Mở role vừa tạo → tab **Trust relationships** → **Edit trust policy**, thay bằng:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "GitHubActionsOIDC",
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
          "token.actions.githubusercontent.com:sub": [
            "repo:thainguyendinhdev/demo-web:ref:refs/heads/main",
            "repo:thainguyendinhdev/demo-web:environment:dev",
            "repo:thainguyendinhdev/demo-web:environment:prd"
          ]
        }
      }
    }
  ]
}
```

7. Tab **Permissions** → **Add permissions** → **Create inline policy** → JSON:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "EcrLogin",
      "Effect": "Allow",
      "Action": "ecr:GetAuthorizationToken",
      "Resource": "*"
    },
    {
      "Sid": "EcrPushPull",
      "Effect": "Allow",
      "Action": [
        "ecr:BatchCheckLayerAvailability",
        "ecr:BatchGetImage",
        "ecr:GetDownloadUrlForLayer",
        "ecr:InitiateLayerUpload",
        "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload",
        "ecr:PutImage",
        "ecr:DescribeImages"
      ],
      "Resource": "arn:aws:ecr:ap-northeast-1:123456789012:repository/demo-web"
    },
    {
      "Sid": "EcsTaskDefinition",
      "Effect": "Allow",
      "Action": ["ecs:RegisterTaskDefinition", "ecs:DescribeTaskDefinition"],
      "Resource": "*"
    },
    {
      "Sid": "EcsDeployService",
      "Effect": "Allow",
      "Action": ["ecs:UpdateService", "ecs:DescribeServices"],
      "Resource": "arn:aws:ecs:ap-northeast-1:123456789012:service/demo-*-cluster/demo-*"
    },
    {
      "Sid": "PassEcsTaskRoles",
      "Effect": "Allow",
      "Action": "iam:PassRole",
      "Resource": [
        "arn:aws:iam::123456789012:role/demo-*-execution",
        "arn:aws:iam::123456789012:role/demo-*-task"
      ],
      "Condition": {
        "StringEquals": { "iam:PassedToService": "ecs-tasks.amazonaws.com" }
      }
    }
  ]
}
```

Đặt tên `ecr-push-ecs-deploy` → **Create policy**.

Giải thích từng statement:

| Statement | Vì sao cần | Vì sao `Resource` như vậy |
|---|---|---|
| `EcrLogin` | `docker login` vào ECR | API này không hỗ trợ giới hạn theo resource → bắt buộc `*` |
| `EcrPushPull` | Upload layer + tạo tag | Chỉ repo `demo-web` |
| `EcsTaskDefinition` | Đăng ký revision mới với image mới | Không giới hạn được theo ARN |
| `EcsDeployService` | Trỏ service sang revision mới, chờ ổn định | Chỉ service trong cluster `demo-*-cluster` (ví dụ `service/demo-prd-cluster/demo-prd-web`) |
| `PassEcsTaskRoles` | Task definition có `taskRoleArn` / `executionRoleArn` → ECS cần quyền "trao" role đó | Chỉ 2 role do module tạo: `demo-<env>-web-execution`, `demo-<env>-web-task`; chỉ trao cho ECS tasks |

> 📝 **Thi:** `iam:PassRole` là chủ đề rất hay ra ở DVA/DOP/SCS. Không có `PassRole`, bạn không thể gắn role cho EC2/ECS/Lambda dù có quyền tạo tài nguyên đó. Điều kiện `iam:PassedToService` giúp chặn việc dùng role cho dịch vụ khác.

### Cách 2 — Terraform

Code đầy đủ: [`examples/terraform/04-github-oidc`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/04-github-oidc).

Trích đoạn chính:

```hcl
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
  # thumbprint_list không còn bắt buộc từ AWS provider 5.81+
}

data "aws_iam_policy_document" "deploy_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${var.github_owner}/${var.github_repo}:ref:refs/heads/main",
        "repo:${var.github_owner}/${var.github_repo}:environment:dev",
        "repo:${var.github_owner}/${var.github_repo}:environment:prd",
      ]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name               = "demo-github-actions"
  assume_role_policy = data.aws_iam_policy_document.deploy_trust.json
}
```

Chạy:

```bash
cd examples/terraform/04-github-oidc
cp terraform.tfvars.example terraform.tfvars     # sửa github_owner, github_repo
terraform init
terraform apply
terraform output deploy_role_arn
# arn:aws:iam::123456789012:role/demo-github-actions
```

### Cách 3 — AWS CLI (tham khảo)

```bash
aws iam create-open-id-connect-provider \
  --url https://token.actions.githubusercontent.com \
  --client-id-list sts.amazonaws.com

aws iam create-role --role-name demo-github-actions \
  --assume-role-policy-document file://trust-policy.json

aws iam put-role-policy --role-name demo-github-actions \
  --policy-name ecr-push-ecs-deploy \
  --policy-document file://deploy-policy.json
```

### Dùng role trong workflow

```yaml
name: OIDC smoke test
on: workflow_dispatch

permissions:
  id-token: write   # BẮT BUỘC: cho phép job xin OIDC token
  contents: read

jobs:
  whoami:
    runs-on: ubuntu-latest
    steps:
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ap-northeast-1
      - run: aws sts get-caller-identity
```

Khai báo `AWS_ROLE_ARN` tại **Settings → Secrets and variables → Actions → Variables** (ARN role không phải bí mật, dùng *Variables* là đủ).

## Kiểm tra kết quả

Chạy workflow `OIDC smoke test` (**Actions → OIDC smoke test → Run workflow**, chọn branch `main`). Output:

```json
{
  "UserId": "AROAXXXXXXXXXXXXXXXX:GitHubActions",
  "Account": "123456789012",
  "Arn": "arn:aws:sts::123456789012:assumed-role/demo-github-actions/GitHubActions"
}
```

Thử chạy từ một branch khác (`feature/x`) → phải **thất bại**:

```
Error: Could not assume role with OIDC: Not authorized to perform sts:AssumeRoleWithWebIdentity
```

Đó là trust policy đang làm đúng việc.

Xem lại trong **CloudTrail → Event history**, lọc `Event name = AssumeRoleWithWebIdentity` để thấy claim `sub` thực tế của mỗi lần assume — rất hữu ích khi debug.

### Bảng lỗi thường gặp

| Lỗi | Nguyên nhân | Cách sửa |
|---|---|---|
| `Credentials could not be loaded` / không xin được token | Thiếu `permissions: id-token: write` | Thêm vào workflow (hoặc job) |
| `Not authorized to perform sts:AssumeRoleWithWebIdentity` | `sub` không khớp (thường do có/không có `environment`) | Xem `sub` trong CloudTrail, sửa trust policy |
| `No OpenIDConnect provider found` | Chưa tạo provider, hoặc tạo ở account khác | Tạo provider ở đúng account |
| `AccessDenied ... iam:PassRole` | Task definition dùng role không khớp `demo-*-execution` / `demo-*-task` | Sửa tên role hoặc `Resource` của PassRole |
| Workflow từ PR của fork không assume được | GitHub không cấp `id-token` cho PR từ fork | Đúng thiết kế — không cấp quyền AWS cho code chưa review |

## Dọn dẹp tài nguyên

```bash
cd examples/terraform/04-github-oidc
terraform destroy
```

Hoặc Console: xoá role `demo-github-actions` → xoá identity provider (nếu không còn role nào dùng). IAM không tính phí, nhưng role thừa là rủi ro bảo mật.

## Ghi nhớ cho kỳ thi

- Ứng dụng/hệ thống bên ngoài AWS cần quyền AWS → ưu tiên **federation + role (credential tạm thời)**, không dùng access key dài hạn.
- `AssumeRoleWithWebIdentity` = đổi token OIDC (GitHub, Google, Cognito, EKS IRSA…) lấy credential STS.
- Trust policy (ai được assume) ≠ permission policy (assume xong được làm gì).
- Luôn giới hạn `sub` — trust policy chỉ kiểm tra `aud` thì **mọi repo trên GitHub** đều assume được role của bạn.
- `iam:PassRole` + `iam:PassedToService` để cấp quyền gắn role cho dịch vụ.
- Thay thế tương đương ở các nền tảng khác: GitLab CI (OIDC), Bitbucket Pipelines (OIDC), on-premise server (**IAM Roles Anywhere** với chứng chỉ X.509).

## Câu hỏi ôn tập

**1.** Một team lưu access key của IAM user trong GitHub Secrets để deploy. Security yêu cầu bỏ credential dài hạn với ít thay đổi nhất. Giải pháp?

<details><summary>Đáp án</summary>

Tạo IAM OIDC identity provider cho `token.actions.githubusercontent.com`, tạo IAM role có trust policy giới hạn `sub` theo repo/branch, dùng `aws-actions/configure-aws-credentials` với `role-to-assume`, rồi xoá IAM user + access key.
</details>

**2.** Trust policy có `sub = repo:acme/web:ref:refs/heads/main`. Job deploy có `environment: production` chạy trên `main` nhưng bị từ chối. Vì sao?

<details><summary>Đáp án</summary>

Khi job có environment, `sub` trở thành `repo:acme/web:environment:production`. Cần thêm giá trị này vào điều kiện `sub`.
</details>

**3.** Pipeline đăng ký task definition mới thành công nhưng `UpdateService` báo `AccessDenied` cho `iam:PassRole`. Cần thêm gì?

<details><summary>Đáp án</summary>

Thêm `iam:PassRole` cho ARN của task role và execution role trong task definition, kèm điều kiện `iam:PassedToService = ecs-tasks.amazonaws.com`.
</details>

**4.** Vì sao không nên dùng `StringLike` với `repo:acme/*` cho role deploy production?

<details><summary>Đáp án</summary>

Mọi repo và mọi branch trong org (kể cả repo thử nghiệm, branch chưa review) đều assume được role production. Nên dùng `StringEquals` với repo + environment cụ thể, kết hợp environment protection rule (Required reviewers) trên GitHub.
</details>

**5.** Một server on-premise cần gọi S3 mà không lưu access key. Dịch vụ nào phù hợp?

<details><summary>Đáp án</summary>

**IAM Roles Anywhere**: server dùng chứng chỉ X.509 từ CA tin cậy để lấy credential tạm thời cho một IAM role.
</details>
