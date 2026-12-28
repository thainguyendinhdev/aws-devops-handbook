# CI/CD chuẩn cho monorepo

> **Mục tiêu:**
> - Thiết kế luồng nhánh và luồng deploy dev → stg → prd mà team nhỏ vẫn vận hành được
> - CI cho PR: chỉ chạy phần thay đổi, test thật với MySQL và Valkey, quét lỗ hổng, Terraform plan comment vào PR
> - Deploy: build một lần, chạy migrate an toàn, cập nhật 4 service, phát hiện rollback ngầm, smoke test
> - Rollback trong vài phút, và hiểu vì sao migration phải tương thích ngược
>
> **Liên quan chứng chỉ:** DOP (domain SDLC Automation), DVA (Deployment)
> **Chi phí lab:** GitHub Actions miễn phí 2.000 phút/tháng cho repo private (không giới hạn với repo public); ECR ~0.10 USD/GB/tháng (cập nhật: 12/2026)

Code đầy đủ nằm ở [`examples/fullstack/.github`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/fullstack/.github) và gồm 4 file:

- `workflows/ci.yml`: chạy cho Pull Request
- `workflows/deploy.yml`: build rồi deploy dev, stg, prd
- `workflows/_deploy-env.yml`: workflow tái sử dụng, deploy một môi trường
- `dependabot.yml`

Kiến thức nền nằm ở [Phần VIII](../08-cicd/01-github-actions-oidc.md): OIDC, pipeline ECS cơ bản, Terraform trong CI, blue/green.

## Nguyên tắc chung (mọi stack)

| Nguyên tắc | Nghĩa là | Trong dự án này |
|---|---|---|
| **Trunk-based** | Nhánh ngắn hạn, merge vào `main` hằng ngày. `main` luôn deploy được | PR → `main`, không có nhánh `develop` / `release` dài hạn |
| **CI chặn trước khi merge** | Lint, test và scan phải xanh mới được merge | 1 check tổng `ci-ok` làm Required status check |
| **Build once, deploy many** | Artifact đã test chính là thứ lên prd, không build lại | Image backend tag `<sha>` dùng cho cả 3 môi trường. ECR IMMUTABLE nên tag không thể bị ghi đè |
| **Không có access key** | CI lấy quyền AWS tạm thời qua OIDC | Role `demo-github-actions`, trust theo `environment:<env>` |
| **Thăng cấp có kiểm soát** | dev tự động → stg tự động (sau khi dev xanh) → prd cần người duyệt | GitHub Environments + Required reviewers |
| **Migration tách khỏi deploy code** | Migrate chạy trước, phải tương thích với code cũ | Task `demo-<env>-api-oneoff`, theo quy tắc expand/contract |
| **Rollback = deploy lại bản cũ** | Không sửa nóng trên server | `workflow_dispatch` với SHA cũ |

## Luồng nhánh và luồng deploy

```mermaid
gitGraph
    commit id: "v1.4.0"
    branch feature/search-filter
    checkout feature/search-filter
    commit id: "add filter"
    commit id: "tests"
    checkout main
    merge feature/search-filter id: "PR #120 (CI xanh)"
    branch fix/login-redirect
    checkout fix/login-redirect
    commit id: "fix"
    checkout main
    merge fix/login-redirect id: "PR #121"
    commit id: "tag v1.5.0" type: HIGHLIGHT
```

```mermaid
flowchart LR
    PR[Pull Request] --> CI{ci.yml<br/>lint · test · scan · plan}
    CI -->|xanh + review| M[merge main]
    M --> B[build<br/>api-php, api-nginx: sha<br/>fe: sha-dev/stg/prd]
    B --> D[deploy dev<br/>tự động]
    D --> S[deploy stg<br/>tự động]
    S --> A{{Duyệt prd<br/>Required reviewers}}
    A --> P[deploy prd]
    P --> SM[smoke test + summary]
```

**Biến thể theo tag:** nhiều team muốn prd chỉ deploy khi có tag `v*` hoặc GitHub Release. Khi đó tách `deploy-prd` thành workflow riêng với `on: push: tags: ['v*']`, nhận SHA từ tag, và kiểm tra image đó đã có trong ECR (đã qua dev và stg). Hai cách đều đạt yêu cầu "build once". Cách duyệt ngay trong cùng một run thì đơn giản hơn cho team nhỏ.

## CI cho Pull Request: `ci.yml`

```mermaid
flowchart TB
    C[changes<br/>dorny/paths-filter] -->|frontend| FE[frontend<br/>lint · tsc · test · build]
    C -->|backend| BE[backend<br/>pint · larastan · phpunit<br/>MySQL + Valkey service]
    C -->|frontend/backend| IS[image-scan ×3<br/>build + Trivy]
    C -->|infra| IF[infra<br/>fmt · validate · tflint · trivy config]
    IF --> PL[infra-plan ×3 env<br/>comment vào PR]
    FE & BE & IS & IF & PL --> OK[ci-ok<br/>Required status check]
```

### 1. Chỉ chạy phần thay đổi

```yaml
changes:
  steps:
    - uses: dorny/paths-filter@v3
      id: filter
      with:
        filters: |
          frontend:
            - 'frontend/**'
          backend:
            - 'backend/**'
          infra:
            - 'infra/**'
```

Mỗi job sau đó dùng `if: needs.changes.outputs.backend == 'true'`. Một PR chỉ sửa CSS sẽ không phải chờ PHPUnit.

> ⚠️ **Cảnh báo:** Không đặt `paths:` ở trigger `on.pull_request` nếu job là Required check. PR không khớp path sẽ không chạy workflow, check bị treo ở "Expected — Waiting" và PR không merge được. Hãy lọc ở **cấp job** như trên, rồi gom kết quả bằng `ci-ok`.

### 2. Backend: test với MySQL và Valkey thật

```yaml
backend:
  services:
    mysql:
      image: mysql:8.4                 # cùng major với RDS
      env: { MYSQL_ROOT_PASSWORD: root, MYSQL_DATABASE: testing }
      ports: ["3306:3306"]
      options: --health-cmd="mysqladmin ping -h 127.0.0.1 -proot" --health-interval=5s --health-retries=20
    valkey:
      image: valkey/valkey:8-alpine
      ports: ["6379:6379"]
  env:                                  # biến môi trường thật được ưu tiên hơn .env
    DB_HOST: 127.0.0.1
    DB_DATABASE: testing
    REDIS_HOST: 127.0.0.1
    QUEUE_CONNECTION: sync
  steps:
    - uses: shivammathur/setup-php@v2
      with: { php-version: "8.4", extensions: "pdo_mysql, redis, intl, zip, bcmath, pcntl" }
    - run: composer install --no-interaction --prefer-dist
    - run: cp .env.example .env && php artisan key:generate
    - run: vendor/bin/pint --test                       # code style
    - run: vendor/bin/phpstan analyse --memory-limit=1G # Larastan
    - run: php artisan test
```

Tại sao không dùng SQLite cho nhanh? Vì migration và query viết cho MySQL (JSON column, `ON DUPLICATE KEY`, collation `utf8mb4_0900_ai_ci`) có thể chạy được trên SQLite mà lại lỗi trên RDS. Test trên đúng engine sẽ bắt được những lỗi đó ngay ở PR.

### 3. Quét lỗ hổng image

```yaml
image-scan:
  strategy:
    matrix:
      include:
        - { name: fe,        context: frontend, file: frontend/Dockerfile }
        - { name: api-php,   context: backend,  file: backend/docker/php/Dockerfile }
        - { name: api-nginx, context: backend,  file: backend/docker/nginx/Dockerfile }
  steps:
    - uses: docker/build-push-action@v6
      with: { context: "${{ matrix.context }}", file: "${{ matrix.file }}", load: true, tags: "ci/${{ matrix.name }}:${{ github.sha }}" }
    - uses: aquasecurity/trivy-action@0.33.1
      with:
        image-ref: ci/${{ matrix.name }}:${{ github.sha }}
        severity: CRITICAL,HIGH
        ignore-unfixed: true       # chỉ chặn lỗ hổng ĐÃ có bản vá
        exit-code: "1"
```

Các lớp bảo mật trong chuỗi cung ứng:

| Lớp | Công cụ | Chặn gì |
|---|---|---|
| Dependency | **Dependabot** (`dependabot.yml`) hoặc Renovate | Thư viện npm/composer, base image, provider Terraform, action cũ |
| Image | Trivy trong CI + **ECR scan on push** | CVE trong OS package và thư viện của image |
| IaC | `trivy config` / Checkov | S3 public, SG mở 0.0.0.0/0 cổng DB, RDS không mã hoá… |
| Secret | **GitHub secret scanning + push protection** (bật trong Settings → Code security) | Commit nhầm access key, token |
| Action bên thứ ba | Ghim theo **commit SHA** (`uses: owner/action@<40-ký-tự-sha>`) | Tag bị ghi đè, action bị chiếm quyền |

### 4. Terraform plan comment vào PR

```yaml
infra-plan:
  if: needs.changes.outputs.infra == 'true' && vars.TF_PLAN_ROLE_ARN != ''
  permissions: { id-token: write, pull-requests: write, contents: read }
  strategy:
    matrix:
      env: [dev, stg, prd]
  steps:
    - uses: aws-actions/configure-aws-credentials@v4
      with: { role-to-assume: "${{ vars.TF_PLAN_ROLE_ARN }}", aws-region: ap-northeast-1 }
    - run: terraform plan -lock=false -detailed-exitcode -no-color -out=tfplan > plan.txt
    - uses: actions/github-script@v7   # tìm comment có marker <!-- tf-plan-dev --> rồi sửa, không spam comment mới
```

- Role plan **chỉ đọc**, trust `sub = repo:OWNER/REPO:pull_request` (tạo bằng `create_terraform_roles = true` trong `04-github-oidc`).
- `-lock=false`: plan trên PR không giữ lock, không chặn apply đang chạy.
- `-detailed-exitcode`: 0 nghĩa là không đổi, 2 là có thay đổi, 1 là lỗi.
- Apply hạ tầng **không** nằm trong pipeline deploy app. Làm theo [08-cicd/03](../08-cicd/03-terraform-ci.md): apply khi merge, có environment protection. Lý do: hạ tầng đổi ít, rủi ro cao, cần người đọc plan.

### 5. Một check tổng cho branch protection

```yaml
ci-ok:
  if: always()
  needs: [changes, frontend, backend, image-scan, infra, infra-plan]
  steps:
    - run: echo '${{ toJSON(needs) }}' | jq -e 'to_entries | all(.value.result == "success" or .value.result == "skipped")'
```

Vào Settings → Branches (hoặc Rulesets) → `main` và bật 3 thứ:

- **Require status checks**: chỉ chọn `ci-ok`
- **Require pull request** với ít nhất 1 approval
- **Require linear history** (tuỳ chọn)

## Deploy: `deploy.yml` + `_deploy-env.yml`

### Build: một lần cho backend, mỗi môi trường một bản cho FE

```yaml
build-backend:                # demo-api-php:<sha>, demo-api-nginx:<sha>
  strategy:
    matrix:
      include:
        - { repo: api-php,   file: backend/docker/php/Dockerfile }
        - { repo: api-nginx, file: backend/docker/nginx/Dockerfile }
  steps:
    - uses: aws-actions/configure-aws-credentials@v4   # sub = ref:refs/heads/main
    - uses: aws-actions/amazon-ecr-login@v2
    - uses: docker/build-push-action@v6
      with:
        context: backend
        platforms: linux/amd64      # linux/arm64 nếu task chạy Graviton
        push: true
        provenance: false           # tránh image index lạ trong ECR
        tags: ${{ steps.ecr.outputs.registry }}/demo-${{ matrix.repo }}:${{ needs.meta.outputs.tag }}
        cache-from: type=gha,scope=${{ matrix.repo }}
        cache-to: type=gha,scope=${{ matrix.repo }},mode=max

build-fe:                     # demo-fe:<sha>-dev / -stg / -prd
  strategy:
    matrix:
      include:
        - { env: dev, api_url: "${{ vars.DEV_PUBLIC_API_URL }}" }
        - { env: stg, api_url: "${{ vars.STG_PUBLIC_API_URL }}" }
        - { env: prd, api_url: "${{ vars.PRD_PUBLIC_API_URL }}" }
```

Tại sao FE lại phá nguyên tắc "build once"? Vì `NEXT_PUBLIC_API_URL` được thay thẳng vào bundle JS lúc `next build` ([chương 02](02-dong-goi-ung-dung.md)). Có hai cách khắc phục, tuỳ mức đầu tư:

| Cách | Image FE | Ghi chú |
|---|---|---|
| Build theo môi trường (**workflow mẫu**) | 3 image / commit | Đơn giản, đúng ngay. Bản prd vẫn build từ đúng commit đã qua dev và stg |
| Không dùng URL tuyệt đối | 1 image | Trình duyệt gọi `/api/...` cùng origin (ALB có rule `/api/*` → Laravel, [chương 04](04-terraform.md)). `NEXT_PUBLIC_API_URL=/` hoặc bỏ hẳn |
| Runtime config | 1 image | Server component đọc `process.env.API_URL` rồi truyền xuống client |

### Deploy một môi trường: 8 bước

```mermaid
sequenceDiagram
    autonumber
    participant GH as GitHub Actions
    participant ECR
    participant ECS
    participant RDS
    GH->>ECR: describe-images (đủ 3 image chưa?)
    GH->>ECS: describe-task-definition ×5 → thay image → register ×5
    GH->>ECS: run-task demo-env-api-oneoff (migrate --force)
    ECS->>RDS: ALTER TABLE ...
    GH->>ECS: wait tasks-stopped → exitCode == 0 ?
    GH->>ECS: update-service ×4 (api, worker, scheduler, fe)
    GH->>ECS: wait services-stable
    GH->>ECS: PRIMARY deployment = revision mới & COMPLETED ?
    GH->>GH: smoke test /up và / → summary
```

**Bước 2: đăng ký revision mới, chỉ thay image.** Vì có 5 family và 2 loại image, workflow dùng `jq` thay cho `amazon-ecs-render-task-definition` (action đó mỗi lần chỉ thay 1 container):

```bash
register() { # register <family> <container>=<image> ...
  local family=$1; shift
  aws ecs describe-task-definition --task-definition "$family" --query taskDefinition > td.json
  for pair in "$@"; do
    jq --arg c "${pair%%=*}" --arg img "${pair#*=}" \
      '(.containerDefinitions[] | select(.name == $c) | .image) = $img' td.json > td.tmp && mv td.tmp td.json
  done
  # describe trả về cả field chỉ-đọc (revision, status, registeredAt...) -> chỉ giữ field register nhận
  jq '{family, taskRoleArn, executionRoleArn, networkMode, containerDefinitions, volumes,
       placementConstraints, requiresCompatibilities, cpu, memory, runtimePlatform}
      | with_entries(select(.value != null))' td.json > td-register.json
  aws ecs register-task-definition --cli-input-json file://td-register.json \
    --query taskDefinition.taskDefinitionArn --output text
}

register "$PREFIX-api"        nginx="$NGINX" php="$PHP"   # khuôn web: 2 image
register "$PREFIX-api-oneoff" php="$PHP"                  # khuôn cli
register "$PREFIX-worker"     php="$PHP"
register "$PREFIX-scheduler"  php="$PHP"
register "$PREFIX-fe"         fe="$FE"
```

Lấy revision **mới nhất** làm khuôn nghĩa là mọi thay đổi Terraform (CPU, biến môi trường, secret mới) sẽ tự đi theo lần deploy kế tiếp.

**Bước 3–4: migrate bằng task one-off, rồi kiểm tra exit code.**

```bash
TASK_ARN=$(aws ecs run-task \
  --cluster "$CLUSTER" --task-definition "$ONEOFF_ARN" --launch-type FARGATE \
  --network-configuration "awsvpcConfiguration={subnets=[$SUBNETS],securityGroups=[$SG],assignPublicIp=$PUBLIC_IP}" \
  --overrides '{"containerOverrides":[{"name":"php","command":["php","artisan","migrate","--force"]}]}' \
  --started-by "gha-$GITHUB_RUN_ID" --query 'tasks[0].taskArn' --output text)

aws ecs wait tasks-stopped --cluster "$CLUSTER" --tasks "$TASK_ARN"   # tối đa 10 phút
EXIT=$(aws ecs describe-tasks --cluster "$CLUSTER" --tasks "$TASK_ARN" \
  --query 'tasks[0].containers[0].exitCode' --output text)
aws logs get-log-events --log-group-name "/ecs/$PREFIX-api-oneoff" \
  --log-stream-name "php/php/${TASK_ARN##*/}" --query 'events[].message' --output text   # in log migrate ra CI
[ "$EXIT" = "0" ] || { echo "::error::Migration thất bại (exitCode=$EXIT)"; exit 1; }
```

Nếu migrate lỗi thì dừng pipeline, **service chưa bị đổi gì**: người dùng vẫn chạy bản cũ. `exitCode` là `None` khi task không khởi động được (thiếu quyền secret, hết IP subnet…). Khi đó workflow in thêm `stoppedReason` để biết nguyên nhân.

**Bước 5–7: cập nhật service, rồi xác nhận đúng revision.**

```bash
aws ecs wait services-stable --cluster "$CLUSTER" --services "$PREFIX-api" "$PREFIX-worker" "$PREFIX-scheduler" "$PREFIX-fe"

# Circuit breaker có thể đã ROLLBACK về revision cũ: service "stable" nhưng không phải bản mới!
aws ecs describe-services --cluster "$CLUSTER" --services "$PREFIX-api" \
  --query 'services[0].deployments[?status==`PRIMARY`] | [0].[taskDefinition, rolloutState]' --output text
# -> phải bằng ARN vừa đăng ký và COMPLETED, nếu không thì fail job
```

> 📝 **Thi (DOP):** `deploymentCircuitBreaker { enable = true, rollback = true }` tự quay về bản cũ khi task mới liên tục fail health check. Nhưng pipeline vẫn phải **tự kiểm tra** kết quả, nếu không sẽ báo "deploy thành công" trong khi prd đang chạy bản cũ. Một cách khác là đặt CloudWatch alarm trên service, kết hợp `deploymentAlarms` để rollback theo metric (5xx, latency).

**Bước 8: smoke test.** Gọi `API_URL/up` và `APP_URL/`, thử lại 10 lần cách nhau 6 giây. Nếu cần kiểm tra sâu hơn (đăng nhập, tìm kiếm), hãy thêm một bộ test Playwright nhỏ chạy với stg.

### Environments, biến và concurrency

| GitHub Environment | Protection | Variables (lấy từ `terraform output github_environment_variables`) |
|---|---|---|
| `dev` | không | `AWS_ROLE_ARN`, `ECS_CLUSTER`, `MIGRATION_SUBNETS`, `MIGRATION_SECURITY_GROUP`, `MIGRATION_PUBLIC_IP`, `APP_URL`, `API_URL` |
| `stg` | Deployment branches: `main` | như trên |
| `prd` | **Required reviewers** (1–2 người), Deployment branches: `main`, tuỳ chọn wait timer | như trên + `CLOUDFRONT_DISTRIBUTION` |
| *(repo level)* | | `PROJECT=demo`, `AWS_REGION`, `DEV/STG/PRD_PUBLIC_API_URL` |

- Job có `environment: prd` thì claim OIDC là `sub = repo:OWNER/REPO:environment:prd`. Role trust phải liệt kê đúng chuỗi này. Người không có quyền duyệt không thể chạy job đó, nên cũng không lấy được quyền AWS của prd.
- `concurrency: deploy-<env>` với `cancel-in-progress: false`: hai lần merge liên tiếp sẽ **xếp hàng**, không huỷ deploy đang chạy dở (huỷ giữa chừng có thể để lại migrate dở dang).
- CI cho PR thì ngược lại: `cancel-in-progress: true`, vì commit mới làm kết quả cũ vô nghĩa.

## Migration an toàn: expand / contract

Thứ tự là **migrate trước, đổi code sau**. Trong vài phút rolling deploy, **code cũ chạy trên schema mới**. Mọi migration vì thế phải tương thích ngược:

| Thay đổi | ❌ Làm một lần | ✅ Expand / contract (nhiều release) |
|---|---|---|
| Đổi tên cột `name` → `full_name` | `renameColumn` (code cũ lỗi ngay) | R1: thêm `full_name`, code ghi cả 2 cột · R2: backfill, code đọc `full_name` · R3: xoá `name` |
| Thêm cột NOT NULL | `->nullable(false)` không default | Thêm cột nullable hoặc có default → backfill → đổi NOT NULL |
| Xoá cột | `dropColumn` cùng lúc bỏ code | R1: bỏ mọi chỗ code dùng cột · R2: `dropColumn` |
| Thêm index bảng lớn | `ALTER TABLE` khoá bảng lâu | MySQL 8: `ALGORITHM=INPLACE, LOCK=NONE` (Laravel: `DB::statement`), bảng rất lớn dùng `gh-ost` / `pt-online-schema-change` |

> ⚠️ **Cảnh báo:** `php artisan migrate:rollback` trên prd gần như **không bao giờ** là cách rollback đúng: `down()` thường xoá cột kèm dữ liệu. Chính sách nên là **roll forward** (viết migration mới để sửa). Rollback code thì luôn an toàn, nhờ schema tương thích ngược.

## Rollback

```mermaid
flowchart LR
    I([Sự cố sau deploy]) --> Q{Do code<br/>hay do migration?}
    Q -->|code| R1[Actions → Deploy → Run workflow<br/>environment=prd, sha=bản trước<br/>run_migration=false]
    Q -->|migration| R2[Roll forward:<br/>migration mới + deploy]
    R1 --> V[~5–8 phút<br/>image đã có sẵn trong ECR]
    Q -->|khẩn cấp, chưa kịp chạy workflow| R3["aws ecs update-service<br/>--task-definition demo-prd-api:&lt;rev cũ&gt;"<br/>×4 service]
```

Cả ba cách đều nhanh vì **image cũ vẫn còn trong ECR**. Lifecycle policy giữ N image gần nhất, nên đặt N đủ lớn (ví dụ 30). Revision task definition cũ cũng không bao giờ bị xoá tự động. Cách R3 nhanh nhất nhưng không để lại dấu vết trong GitHub, nên sau đó vẫn chạy R1 để lịch sử deploy khớp với thực tế.

## Stack khác thì lệnh CI khác gì?

Phần **deploy** (`_deploy-env.yml`) giữ nguyên hoàn toàn, chỉ đổi tên container và family. Phần **CI** thay theo ngôn ngữ:

| Bước | Laravel (sách) | Node.js | Python | Java (Gradle) | Go |
|---|---|---|---|---|---|
| Setup | `shivammathur/setup-php` | `actions/setup-node` (cache npm/pnpm) | `actions/setup-python` hoặc `astral-sh/setup-uv` | `actions/setup-java` + `gradle/actions/setup-gradle` | `actions/setup-go` |
| Cài dependency | `composer install` | `npm ci` / `pnpm install --frozen-lockfile` | `uv sync --frozen` / `pip install -r` | (tự động khi build) | `go mod download` |
| Format / lint | `pint --test` | `eslint`, `prettier --check` | `ruff check`, `ruff format --check` | `spotlessCheck` | `gofmt -l`, `golangci-lint` |
| Static / type | `phpstan` (Larastan) | `tsc --noEmit` | `mypy` / `pyright` | (compiler) + `errorprone` | `go vet` |
| Test | `php artisan test` | `vitest` / `jest` | `pytest` | `./gradlew test` (Testcontainers) | `go test ./... -race` |
| Build artifact | image php + nginx | image node | image python | `./gradlew bootJar` → image (hoặc Jib) | `CGO_ENABLED=0 go build` → distroless |
| Migrate (task oneoff) | `artisan migrate --force` | `prisma migrate deploy` | `alembic upgrade head` / `manage.py migrate` | Flyway task | `migrate up` |

## Kiểm tra kết quả

1. Mở một PR chỉ sửa `frontend/`: chỉ thấy các job `changes`, `frontend`, `image-scan (fe)` và `ci-ok` chạy. Các job còn lại báo *skipped*.
2. Merge PR, rồi vào tab **Actions → Deploy**: thấy dev rồi stg chạy, còn prd hiện **Waiting for review**.
3. Mở summary của job deploy: thấy bảng ARN task definition cùng revision mới.
4. Thử rollback: **Run workflow** với `environment=dev`, nhập SHA trước đó, `run_migration=false`. Khi xong, trang web hiện đúng phiên bản cũ.

## Dọn dẹp tài nguyên

Workflow không tạo tài nguyên AWS nào ngoài revision task definition (miễn phí) và image ECR (lifecycle policy tự xoá). Khi bỏ dự án, hãy xoá cả GitHub Environments và variables, và gỡ quyền của role `demo-github-actions`: chạy `terraform destroy` ở `04-github-oidc`.

## Ghi nhớ cho kỳ thi

- **Build once, deploy many**: thăng cấp *cùng một artifact* (image digest) qua các môi trường. Không build lại cho prd.
- Thứ tự an toàn là **migrate → deploy**, kèm migration **tương thích ngược** (expand/contract).
- Bảng so sánh chiến lược deploy:

  | Chiến lược | Đặc điểm |
  |---|---|
  | Rolling | Mặc định của ECS, rẻ |
  | Blue/green | Chuyển traffic tức thì, rollback tức thì |
  | Canary / linear | Chuyển dần traffic |

  Xem chi tiết ở [08-cicd/04](../08-cicd/04-blue-green.md).
- OIDC + role trust theo `sub` (branch / environment) để **không có access key dài hạn**. Đây là đáp án gần như chắc chắn cho các câu "CI/CD truy cập AWS an toàn".
- Gate thủ công trước prd: GitHub Environments Required reviewers (tương đương *manual approval action* trong CodePipeline).

## Câu hỏi ôn tập

**1.** Required status check `ci-ok` đang bật. PR chỉ sửa `README.md` có merge được không? Vì sao không đặt `paths:` ở trigger `pull_request`?

<details><summary>Đáp án</summary>

Merge được. Workflow vẫn chạy, các job `frontend`/`backend`/`infra` đều bị *skipped*, và `ci-ok` coi *skipped* là đạt. Nếu đặt `paths:` ở trigger, workflow sẽ không chạy với PR này, check `ci-ok` không bao giờ được báo cáo, và PR bị chặn vĩnh viễn ở trạng thái "Expected — Waiting for status".
</details>

**2.** Pipeline báo deploy prd thành công, nhưng người dùng vẫn thấy phiên bản cũ. Bước `wait services-stable` đã pass. Chuyện gì có thể đã xảy ra, và workflow mẫu phát hiện nó bằng cách nào?

<details><summary>Đáp án</summary>

Task mới fail health check liên tục, nên deployment circuit breaker đã **rollback** về revision cũ. Service lại "stable", nhưng là ở bản cũ. Bước "Xác nhận đang chạy đúng revision mới" so sánh `taskDefinition` của deployment PRIMARY với ARN vừa đăng ký và yêu cầu `rolloutState == COMPLETED`. Không khớp thì job fail, nên lỗi được phát hiện ngay chứ không bị che đi.
</details>

**3.** Một PR đổi tên cột `users.name` thành `users.display_name` bằng `renameColumn` và sửa toàn bộ code trong cùng PR. Điều gì xảy ra lúc deploy, và nên làm thế nào?

<details><summary>Đáp án</summary>

Migrate chạy trước, nên cột `name` biến mất. Trong vài phút rolling deploy, các task **code cũ** vẫn nhận request và query `name`, gây lỗi 500. Worker cũ đang xử lý job cũng lỗi theo. Nên chia thành nhiều release:

1. Thêm `display_name`, code ghi cả hai cột.
2. Backfill dữ liệu, code chuyển sang đọc `display_name`.
3. Xoá `name`.
</details>

**4.** Vì sao image FE có tag `<sha>-<env>` còn image backend chỉ có `<sha>`? Nêu cách để FE cũng chỉ cần một image.

<details><summary>Đáp án</summary>

Next.js nhúng `NEXT_PUBLIC_*` vào bundle JS lúc build, nên URL API của từng môi trường gắn chặt vào image. Backend đọc cấu hình lúc runtime (biến môi trường từ task definition), nên một image dùng được ở mọi nơi. Để FE chỉ cần một image: cho trình duyệt gọi API bằng đường dẫn tương đối `/api/...` cùng origin (ALB đã có rule `/api/*` → Laravel), hoặc đọc cấu hình runtime phía server rồi truyền xuống client.
</details>

**5.** Job `deploy-prd` dùng `environment: prd`. Role trust của `demo-github-actions` chỉ có `ref:refs/heads/main`. Bước `configure-aws-credentials` sẽ ra sao?

<details><summary>Đáp án</summary>

Lỗi `Not authorized to perform sts:AssumeRoleWithWebIdentity`. Khi job có `environment`, claim `sub` của token OIDC là `repo:OWNER/REPO:environment:prd`, không còn là `ref:refs/heads/main`. Phải thêm `environment:prd` (và `environment:dev`, `environment:stg`) vào `deploy_subjects` của role.
</details>
