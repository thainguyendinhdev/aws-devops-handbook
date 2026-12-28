# Pipeline: build → ECR → deploy ECS

> **Mục tiêu:**
> - Dựng pipeline GitHub Actions hoàn chỉnh: test → build image → push ECR (tag = git SHA) → deploy ECS
> - Deploy **dev tự động**, **prd chờ người duyệt** bằng GitHub Environments
> - Hiểu từng bước, vì sao làm vậy, và cách rollback trong 1 phút
>
> **Liên quan chứng chỉ:** DVA, DOP
> **Chi phí lab:** chi phí của hạ tầng ECS ở [chương 7.6](../07-terraform/06-lab-ecs-full.md) (~0.1–0.2 USD/giờ); GitHub Actions miễn phí 2,000 phút/tháng cho repo private, không giới hạn cho repo public (cập nhật: 12/2026)

## Khái niệm

### Pipeline làm những gì

| Giai đoạn | Việc | Công cụ |
|---|---|---|
| CI | Cài dependency, chạy unit test | `actions/setup-node`, `npm test` |
| Build | Build Docker image, đẩy lên ECR | `docker/build-push-action`, `amazon-ecr-login` |
| Deploy dev | Tạo task definition revision mới với image mới → cập nhật service → chờ ổn định | `amazon-ecs-render-task-definition`, `amazon-ecs-deploy-task-definition` |
| Gate | Người duyệt bấm *Approve* | GitHub Environment `prd` + Required reviewers |
| Deploy prd | Cùng image đó, deploy lên prd | Reusable workflow |

### Nguyên tắc quan trọng

1. **Build once, deploy many** — image build một lần, cùng một digest đi từ dev lên prd. Không build lại cho prd (build lại = có thể khác dependency).
2. **Tag bất biến = git SHA** — không dùng `latest`. Nhìn tag là biết commit nào đang chạy, rollback = deploy lại SHA cũ. Bật **tag immutability** trên ECR để không ai ghi đè được tag.
3. **Task definition là "khuôn"** — Terraform tạo task definition (CPU, memory, env, secrets, role…). Pipeline chỉ **thay image** rồi đăng ký revision mới. Đây là cách chia việc: Terraform quản lý hạ tầng, CI quản lý phiên bản app.
4. **Chờ ổn định** — deploy chỉ được coi là xong khi service đạt `steady state` (task mới healthy trên ALB, task cũ đã dừng). Kết hợp **deployment circuit breaker** để ECS tự rollback khi task mới không healthy.

### Ai quản lý cái gì: Terraform hay CI?

Module [`ecs-service`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/03-ecs-fargate/modules/ecs-service) đã có sẵn:

```hcl
resource "aws_ecs_service" "this" {
  # ...
  lifecycle {
    ignore_changes = [desired_count, task_definition]
  }
}
```

Nghĩa là:

| Việc | Ai làm |
|---|---|
| Tạo cluster, service, ALB, role, log group, **revision task definition đầu tiên** (image `demo-web:v1`) | Terraform |
| Mọi revision tiếp theo (image mới) + cập nhật service | CI (workflow này) |
| `desired_count` khi chạy | Auto Scaling |

Hệ quả cần nhớ:

- CI **không** commit một file task definition JSON đầy đủ. CI luôn lấy **revision mới nhất của family** (`aws ecs describe-task-definition`), chỉ thay `image`, rồi đăng ký và deploy.
- Khi bạn sửa biến môi trường, CPU/memory, secret… trong Terraform, `terraform apply` chỉ **đăng ký revision mới** (vẫn với image `v1` trong Terraform), service **chưa** đổi. Thay đổi đó có hiệu lực ở **lần deploy kế tiếp** của CI (CI lấy revision mới nhất đó và thay image). Muốn có hiệu lực ngay: chạy lại workflow với `image_tag` đang chạy.
- Không có `ignore_changes`, lần `terraform apply` sau sẽ đưa service về image `v1` — đó là lý do phải tách vai trò như trên.

## Sơ đồ

```mermaid
flowchart LR
    DEV[Developer<br/>git push main] --> T[test<br/>npm test]
    T --> B[build<br/>docker buildx<br/>tag = SHA]
    B --> ECR[(ECR<br/>demo-web:SHA)]
    B --> DD[deploy-dev<br/>environment: dev]
    DD --> ECSD[ECS service dev]
    DD --> APR{prd: Required<br/>reviewers}
    APR -->|Approve| DP[deploy-prd<br/>environment: prd]
    DP --> ECSP[ECS service prd]
    ECR -.cùng image.-> ECSD
    ECR -.cùng image.-> ECSP
```

Bên trong một bước deploy:

```mermaid
sequenceDiagram
    participant GA as GitHub Actions
    participant ECS as ECS API
    participant SVC as ECS Service
    participant ALB as ALB Target Group

    GA->>ECS: DescribeTaskDefinition(family) → task-definition.json
    GA->>GA: render: thay image của container "web" = demo-web:SHA
    GA->>ECS: RegisterTaskDefinition → revision N+1
    GA->>ECS: UpdateService(taskDefinition = N+1)
    ECS->>SVC: Rolling update: chạy task mới
    SVC->>ALB: Đăng ký task mới, health check /health
    ALB-->>SVC: healthy
    SVC->>ALB: Deregister task cũ (draining) → stop
    GA->>ECS: Poll DescribeServices tới khi steady state
```

## Thực hành

### Bước 0 — Điều kiện

- Đã dựng hạ tầng bằng [`examples/terraform/03-ecs-fargate`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/03-ecs-fargate) cho env `dev` (và `prd` nếu muốn thử gate). Ghi lại các output:

```bash
terraform output
# alb_dns_name           = "demo-dev-alb-123456.ap-northeast-1.elb.amazonaws.com"
# ecr_repository_url     = "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web"
# ecs_cluster_name       = "demo-dev-cluster"
# ecs_service_name       = "demo-dev-web"
# task_definition_family = "demo-dev-web"
```

- Thứ tự dựng lần đầu (vì service cần sẵn một image để chạy):

```bash
cd examples/terraform/03-ecs-fargate/envs/dev
terraform init
terraform apply -target=module.ecr          # 1. tạo ECR demo-web trước

REPO=$(terraform output -raw ecr_repository_url)
aws ecr get-login-password | docker login --username AWS --password-stdin "${REPO%%/*}"
docker build --platform linux/amd64 -t "$REPO:v1" ../../../../app
docker push "$REPO:v1"                       # 2. đẩy image tag v1

terraform apply                              # 3. tạo phần còn lại (ECS service chạy v1)
```

  ECR được tạo với `image_tag_mutability = "IMMUTABLE"`: **không push lại cùng tag** (`latest`, `v1`) được. Từ đây mọi image do CI build đều mang tag = git SHA.

- Đã tạo role `demo-github-actions` ở [chương 8.1](01-github-actions-oidc.md).
- Có một repo GitHub chứa app (copy [`examples/app`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/app) vào repo mới, hoặc dùng luôn repo ebook với `APP_DIR=examples/app`).

### Bước 1 — Tạo GitHub Environments

**Settings → Environments → New environment**

| Environment | Cấu hình |
|---|---|
| `dev` | Không cần reviewer |
| `prd` | ✅ **Required reviewers**: chọn bạn (hoặc team lead)<br/>✅ **Prevent self-review** (khi có ≥2 người)<br/>**Deployment branches and tags:** *Selected branches* → `main` |

Rồi khai báo **Environment variables** cho từng environment (`ECS_CLUSTER`, `ECS_SERVICE`, `TASK_DEFINITION_FAMILY`, `APP_URL`) và **Repository variables** (`AWS_REGION`, `AWS_ROLE_ARN`, `ECR_REPOSITORY`, `CONTAINER_NAME`, `APP_DIR`). Bảng đầy đủ: [`examples/cicd/README.md`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cicd/README.md).

> 💡 **Mẹo:** Dev và prd nên ở **2 AWS account khác nhau** ([chương 10.2](../10-nang-cao/02-multi-account.md)). Khi đó `AWS_ROLE_ARN` đặt ở mức *environment* thay vì repository, mỗi account có role riêng, và image được copy sang ECR của prd (hoặc ECR prd cho phép account dev pull qua repository policy).

### Bước 2 — Thêm workflow

```bash
mkdir -p .github/workflows
cp examples/cicd/deploy-ecs.yml examples/cicd/deploy-ecs-reusable.yml .github/workflows/
git add .github/workflows && git commit -m "ci: deploy to ECS" && git push
```

### Bước 3 — Đọc hiểu workflow

**Trigger và quyền**

```yaml
on:
  push:
    branches: [main]
    paths-ignore: ["**.md", "docs/**"]   # sửa README không deploy
  workflow_dispatch:
    inputs:
      image_tag:
        description: "Deploy lại một image đã có (git SHA). Bỏ trống = build mới."

permissions:
  contents: read
  id-token: write            # để xin OIDC token (chương 8.1)

concurrency:
  group: deploy-ecs-${{ github.ref }}
  cancel-in-progress: false  # 2 lần push liên tiếp: chạy tuần tự, không huỷ deploy dở
```

**Job `test`** — chạy trước, lỗi thì dừng toàn bộ:

```yaml
  test:
    if: ${{ !inputs.image_tag }}
    runs-on: ubuntu-latest
    defaults:
      run:
        working-directory: ${{ env.APP_DIR }}
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 22
      - run: if [ -f package-lock.json ]; then npm ci; else npm install; fi
      - run: npm test --if-present
```

**Job `build`** — đăng nhập ECR bằng OIDC, build bằng Buildx có cache:

```yaml
      - uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: ${{ vars.AWS_ROLE_ARN }}
          aws-region: ${{ env.AWS_REGION }}

      - id: ecr
        uses: aws-actions/amazon-ecr-login@v2      # output: registry = 1234...dkr.ecr...amazonaws.com

      - id: meta
        run: echo "tag=${GITHUB_SHA::12}" >> "$GITHUB_OUTPUT"

      - uses: docker/setup-buildx-action@v3
      - uses: docker/build-push-action@v6
        with:
          context: ${{ env.APP_DIR }}
          platforms: linux/amd64
          push: true
          provenance: false
          tags: ${{ steps.ecr.outputs.registry }}/${{ env.ECR_REPOSITORY }}:${{ steps.meta.outputs.tag }}
          cache-from: type=gha
          cache-to: type=gha,mode=max
```

| Tuỳ chọn | Ý nghĩa |
|---|---|
| `platforms: linux/amd64` | Phải khớp `runtime_platform.cpu_architecture` của task. Task chạy Graviton (`ARM64`, rẻ hơn ~20%) → `linux/arm64` |
| `provenance: false` | Không đẩy thêm attestation manifest — tránh tạo "image" không tag trong ECR làm rối lifecycle policy |
| `cache-from/to: type=gha` | Cache layer trên GitHub Actions cache → build lần sau nhanh hơn nhiều |

**Job `deploy-dev` / `deploy-prd`** — gọi reusable workflow với environment khác nhau:

```yaml
  deploy-dev:
    needs: build
    uses: ./.github/workflows/deploy-ecs-reusable.yml
    with:
      environment: dev
      image_tag: ${{ needs.build.outputs.image_tag }}

  deploy-prd:
    needs: [build, deploy-dev]
    if: ${{ always() && !cancelled() && !failure() }}
    uses: ./.github/workflows/deploy-ecs-reusable.yml
    with:
      environment: prd
      image_tag: ${{ inputs.image_tag || needs.build.outputs.image_tag }}
```

`if: always() && !cancelled() && !failure()` cho phép `deploy-prd` chạy cả khi `build`/`deploy-dev` bị **skip** (trường hợp rollback bằng `workflow_dispatch`), nhưng không chạy nếu chúng **fail**.

**Reusable workflow** — phần cốt lõi:

```yaml
jobs:
  deploy:
    runs-on: ubuntu-latest
    environment:
      name: ${{ inputs.environment }}   # prd → dừng chờ Approve tại đây
      url: ${{ vars.APP_URL }}
    steps:
      # ... configure-aws-credentials, amazon-ecr-login ...

      - name: Download current task definition
        run: |
          aws ecs describe-task-definition \
            --task-definition "${{ vars.TASK_DEFINITION_FAMILY }}" \
            --query taskDefinition > task-definition.json

      - id: render
        uses: aws-actions/amazon-ecs-render-task-definition@v1
        with:
          task-definition: task-definition.json
          container-name: ${{ env.CONTAINER_NAME }}
          image: ${{ steps.ecr.outputs.registry }}/${{ env.ECR_REPOSITORY }}:${{ inputs.image_tag }}
          environment-variables: |
            APP_VERSION=${{ inputs.image_tag }}

      - uses: aws-actions/amazon-ecs-deploy-task-definition@v2
        with:
          task-definition: ${{ steps.render.outputs.task-definition }}
          cluster: ${{ vars.ECS_CLUSTER }}
          service: ${{ vars.ECS_SERVICE }}
          wait-for-service-stability: true
          wait-for-minutes: 15
```

| Bước | Giải thích |
|---|---|
| `describe-task-definition` | Lấy revision mới nhất của family làm khuôn. Các trường chỉ-đọc (`taskDefinitionArn`, `revision`, `status`, `registeredAt`…) được action deploy tự loại bỏ khi đăng ký lại |
| `render-task-definition` | Sửa đúng container `web`: đổi `image`, thêm/ghi đè biến `APP_VERSION`. Không đụng gì khác |
| `deploy-task-definition` | `RegisterTaskDefinition` → `UpdateService` → poll tới steady state. Quá 15 phút = fail |
| Smoke test | `curl /health` qua `APP_URL` — phát hiện lỗi mà health check ALB không bắt được (ví dụ sai routing) |

Toàn bộ file: [`examples/cicd/deploy-ecs.yml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cicd/deploy-ecs.yml), [`examples/cicd/deploy-ecs-reusable.yml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/cicd/deploy-ecs-reusable.yml).

### Bước 4 — Lưới an toàn phía ECS (đã có trong module)

Module `ecs-service` và `ecr` ở chương 7.6 đã bật sẵn — đây là phần giúp deploy lỗi không làm sập production:

```hcl
resource "aws_ecs_service" "this" {
  # ...
  deployment_minimum_healthy_percent = 100   # giữ đủ task cũ tới khi task mới healthy
  deployment_maximum_percent         = 200

  deployment_circuit_breaker {
    enable   = true
    rollback = true    # task mới fail liên tục → tự quay về revision trước
  }
}

resource "aws_ecr_repository" "this" {
  name                 = "demo-web"
  image_tag_mutability = "IMMUTABLE"   # tag đã push không bị ghi đè
  image_scanning_configuration {
    scan_on_push = true
  }
}
```

Kiểm tra lại trong code module của bạn nếu đã chỉnh sửa (giá trị chính xác xem [`modules/ecs-service/main.tf`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/terraform/03-ecs-fargate/modules/ecs-service/main.tf)).

## Kiểm tra kết quả

1. Sửa nội dung trang chủ app, push lên `main`.
2. **Actions** → run mới: `test` ✅ → `build` ✅ → `deploy-dev` ✅ → `deploy-prd` ⏸ *Waiting for review*.
3. Mở `http://<alb_dns_name_dev>` → thấy `APP_VERSION` = 12 ký tự đầu của SHA.
4. Bấm **Review deployments → prd → Approve and deploy** → `deploy-prd` chạy.
5. Kiểm tra bằng CLI:

```bash
aws ecs describe-services --cluster demo-dev-cluster --services demo-dev-web \
  --query 'services[0].{taskDef:taskDefinition,running:runningCount,deployments:deployments[].{status:status,rollout:rolloutState}}'

aws ecr describe-images --repository-name demo-web \
  --query 'sort_by(imageDetails,&imagePushedAt)[-3:].{tag:imageTags[0],pushed:imagePushedAt}' --output table
```

6. Thử làm hỏng: sửa `/health` trả về 500 → push. Kết quả mong đợi: task mới fail health check → **circuit breaker** rollback → bước deploy fail (`Deployment failed`) → `deploy-prd` không chạy. Prod an toàn.

## Rollback

| Cách | Khi nào | Thao tác | Thời gian |
|---|---|---|---|
| **Tự động** (circuit breaker) | Task mới không khởi động / không healthy | Không cần làm gì | 3–10 phút |
| **Deploy lại SHA cũ** | App chạy được nhưng có bug nghiệp vụ | **Actions → Deploy to ECS → Run workflow** → `image_tag` = SHA cũ | 3–5 phút |
| **Trỏ service về revision cũ** | Khẩn cấp, GitHub Actions có vấn đề | CLI bên dưới | 2–5 phút |
| **git revert** | Muốn lịch sử Git phản ánh đúng | `git revert <sha> && git push` → pipeline chạy lại | 5–10 phút |

```bash
# Xem các revision gần nhất
aws ecs list-task-definitions --family-prefix demo-prd-web --sort DESC --max-items 5

# Trỏ về revision trước
aws ecs update-service --cluster demo-prd-cluster --service demo-prd-web \
  --task-definition demo-prd-web:41
aws ecs wait services-stable --cluster demo-prd-cluster --services demo-prd-web
```

> ⚠️ **Cảnh báo:** Rollback image **không** rollback database migration. Viết migration theo kiểu *expand → contract* (thêm cột mới trước, xoá cột cũ ở release sau) để image cũ vẫn chạy được với schema mới.

## Dọn dẹp tài nguyên

- Hạ tầng ECS: `terraform destroy` trong `examples/terraform/03-ecs-fargate/envs/dev` (và `prd`) — **đây là phần tốn tiền**.
- Image trong ECR: lifecycle policy giữ N image gần nhất, hoặc xoá repo (`force_delete = true` khi destroy).
- GitHub: tắt workflow (**Actions → … → Disable workflow**) hoặc xoá file để tránh deploy vào hạ tầng không còn tồn tại.

## Ghi nhớ cho kỳ thi

- Dịch vụ CI/CD gốc của AWS: **CodePipeline** (điều phối) + **CodeBuild** (build/test) + **CodeDeploy** (deploy EC2/ECS/Lambda) + ECR. Đề thi DVA/DOP hỏi nhiều về bộ này; GitHub Actions là lựa chọn tương đương ngoài thực tế.
- CodeBuild dùng `buildspec.yml`; với ECS, bước build thường xuất `imagedefinitions.json` (rolling update) hoặc `imageDetail.json` + `appspec.yaml` + `taskdef.json` (blue/green qua CodeDeploy).
- ECS **rolling update** điều khiển bởi `minimumHealthyPercent` / `maximumPercent`.
- **Deployment circuit breaker** = tự phát hiện + tự rollback khi task không đạt steady state.
- Không dùng tag `latest` cho production; bật ECR **tag immutability** + **scan on push**.
- Phê duyệt thủ công: CodePipeline có **Manual approval action**; GitHub có **Environment protection rules**.

## Câu hỏi ôn tập

**1.** Team build image riêng cho từng môi trường dev/stg/prd. Thỉnh thoảng prd lỗi dù stg chạy tốt. Nguyên nhân khả dĩ và cách sửa?

<details><summary>Đáp án</summary>

Mỗi lần build có thể kéo dependency/base image khác nhau → image prd khác image đã test. Áp dụng "build once, deploy many": build một lần, tag bằng commit SHA, promote đúng image đó qua các môi trường.
</details>

**2.** Sau khi CI deploy image mới, lần `terraform apply` kế tiếp lại đưa service về image cũ. Sửa thế nào?

<details><summary>Đáp án</summary>

Thêm `lifecycle { ignore_changes = [task_definition, desired_count] }` cho `aws_ecs_service` để Terraform không quản lý revision task definition mà CI tạo ra (hoặc để Terraform nhận image tag qua biến và cho CI chạy Terraform — nhưng không trộn hai cách).
</details>

**3.** Deploy ECS bị treo 30 phút rồi mới fail vì container crash ngay khi khởi động. Làm sao để fail nhanh và tự quay về bản cũ?

<details><summary>Đáp án</summary>

Bật `deployment_circuit_breaker { enable = true, rollback = true }` cho service. ECS đếm số task khởi động thất bại, vượt ngưỡng thì đánh dấu deployment FAILED và rollback về revision ổn định cuối cùng. Kết hợp `wait-for-minutes` hợp lý trong pipeline.
</details>

**4.** Trong CodePipeline, cần một người trong team QA xác nhận trước khi deploy prod. Dùng gì?

<details><summary>Đáp án</summary>

Thêm **Manual approval action** vào stage trước Deploy-Prod, gửi thông báo qua SNS cho nhóm QA; chỉ người có quyền `codepipeline:PutApprovalResult` mới approve được.
</details>
