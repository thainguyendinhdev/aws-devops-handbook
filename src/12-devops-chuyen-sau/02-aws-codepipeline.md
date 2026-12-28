# CI/CD với CodePipeline, CodeBuild, CodeDeploy

> **Mục tiêu:**
> - Hiểu vai trò của từng dịch vụ trong bộ **AWS Developer Tools**: CodeCommit, CodeConnections, CodeBuild, CodeArtifact, CodeDeploy, CodePipeline
> - Viết `buildspec.yml` (CodeBuild) và `appspec.yml` (CodeDeploy) đúng chuẩn
> - Dựng pipeline **V2**: GitHub → CodeBuild build & push ECR → deploy ECS dev → duyệt tay → deploy ECS prd, có **rollback theo stage**
> - Thiết kế pipeline **cross-account** (tooling account deploy sang dev / prd account)
>
> **Liên quan chứng chỉ:** **DOP** (domain *SDLC Automation* — nặng nhất đề), **DVA** (deployment), SOA
> **Chi phí lab:** CodePipeline V2 ~0.002 USD/phút chạy action; CodeBuild `general1.small` ~0.005 USD/phút (100 phút/tháng miễn phí); ECS Fargate + ALB như [lab ECS](../06-ecs/04-lab-ecs-fargate.md) (cập nhật: 12/2026)

[Phần VIII](../08-cicd/01-github-actions-oidc.md) dựng CI/CD bằng **GitHub Actions**. Chương này làm cùng việc đó bằng **dịch vụ của AWS**. Hai cách không loại trừ nhau: nhiều công ty build bằng GitHub Actions nhưng deploy bằng CodeDeploy, hoặc chạy GitHub Actions runner trên CodeBuild.

## Khái niệm

### Bộ Developer Tools

```mermaid
flowchart LR
    subgraph Source
      GH[GitHub / GitLab / Bitbucket] -->|CodeConnections| SRC
      CC[CodeCommit] --> SRC
      S3S[S3 / ECR] --> SRC
      SRC((Source stage))
    end
    SRC --> CB[CodeBuild<br/>build · test · scan]
    CB <-->|npm / pip / maven| CA[CodeArtifact]
    CB --> ART[(Artifact: S3 / ECR)]
    ART --> DEP{Deploy}
    DEP -->|ECS standard| ECS[ECS rolling]
    DEP -->|CodeDeploy| CD[CodeDeploy<br/>EC2 · on-prem · ECS blue/green · Lambda]
    DEP -->|CloudFormation| CFN[CloudFormation stack]
    DEP --> OTHER[S3 · Elastic Beanstalk · EC2 deploy · Lambda]
    CP[[CodePipeline điều phối toàn bộ]] -.-> SRC
    CP -.-> CB
    CP -.-> DEP
```

| Dịch vụ | Vai trò | Ghi chú |
|---|---|---|
| **CodeCommit** | Git repo managed | Từng ngừng nhận khách hàng mới (07/2024), **mở lại GA từ 11/2025** cho mọi tài khoản (cập nhật: 12/2026). Hầu hết công ty vẫn dùng GitHub / GitLab |
| **CodeConnections** (tên cũ CodeStar Connections) | Kết nối OAuth tới GitHub, GitLab, Bitbucket | ARN dạng `arn:aws:codeconnections:...` (ARN cũ `codestar-connections` vẫn chạy) |
| **CodeBuild** | Chạy build trong container managed, tính tiền theo phút | Có thể làm **runner cho GitHub Actions / GitLab CI** |
| **CodeArtifact** | Kho package riêng + proxy registry công khai | Hỗ trợ npm, PyPI, Maven, NuGet, Swift, Ruby, Cargo, generic. **Không hỗ trợ Composer (PHP)** (cập nhật: 12/2026) |
| **CodeDeploy** | Triển khai lên EC2 / on-prem, ECS (blue/green), Lambda (traffic shifting) | Có agent trên EC2 / on-prem |
| **CodePipeline** | Điều phối các stage | Bản **V2** là mặc định: trigger lọc branch / tag / path, biến, rollback theo stage |

### CodeBuild

**buildspec.yml** gồm các phase chạy theo thứ tự:

```mermaid
flowchart LR
    I[install<br/>runtime, tool] --> PB[pre_build<br/>login ECR, test] --> B[build<br/>docker build] --> PO[post_build<br/>push, xuất artifact]
    PO --> A[artifacts / reports / cache]
```

```yaml
version: 0.2

env:
  variables:                       # biến thường
    APP_DIR: examples/app
  parameter-store:                 # đọc từ SSM Parameter Store
    SONAR_HOST: /demo/ci/sonar-host
  secrets-manager:                 # đọc từ Secrets Manager: secret-id:json-key
    SONAR_TOKEN: demo/ci/sonar:token
  exported-variables:              # cho CodePipeline dùng: #{BuildVariables.IMAGE_TAG}
    - IMAGE_TAG

phases:
  install:
    runtime-versions:
      nodejs: 22
  pre_build:
    commands:
      - aws ecr get-login-password | docker login --username AWS --password-stdin "$REGISTRY"
  build:
    commands:
      - docker build -t "$IMAGE_URI:$IMAGE_TAG" "$APP_DIR"
  post_build:
    commands:
      - docker push "$IMAGE_URI:$IMAGE_TAG"

reports:                           # hiển thị kết quả test / coverage trên Console
  unit-tests:
    files: ["junit.xml"]
    base-directory: examples/app/reports
    file-format: JUNITXML

artifacts:
  files: [imagedefinitions.json]

cache:
  paths: ["/root/.npm/**/*"]
```

File đầy đủ dùng trong lab: [`examples/codepipeline/buildspec.yml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/codepipeline/buildspec.yml).

| Cấu hình project | Cần biết |
|---|---|
| **Environment image** | `aws/codebuild/amazonlinux-x86_64-standard:5.0` (hoặc bản aarch64 để build ARM / Graviton), hoặc image tự build trên ECR |
| **Privileged mode** | **Bật** khi cần chạy Docker (build image). Quên bật → `Cannot connect to the Docker daemon` |
| **Compute** | EC2 (`general1.small` → `2xlarge`, GPU), **Lambda compute** (khởi động nhanh, không chạy Docker), **Reserved capacity fleet** (máy luôn sẵn, không cold start) |
| **Cache** | **S3 cache** (chia sẻ giữa các build) hoặc **local cache**: `LOCAL_DOCKER_LAYER_CACHE`, `LOCAL_SOURCE_CACHE`, `LOCAL_CUSTOM_CACHE` (chỉ còn khi host được tái sử dụng) |
| **VPC** | Build cần truy cập RDS / service nội bộ → cấu hình VPC, subnet **private có NAT** (CodeBuild không gán public IP) |
| **Service role** | Quyền của build: ghi log, push ECR, đọc secret… |
| **Batch builds** | Build song song nhiều biến thể (build-list, build-matrix, build-graph) |
| **Timeout** | Mặc định 60 phút, tối đa 36 giờ (cập nhật: 12/2026) |

> 💡 **Mẹo:** **CodeBuild-hosted GitHub Actions runner**: trong workflow ghi `runs-on: codebuild-<project-name>-${{ github.run_id }}-${{ github.run_attempt }}`. Job GitHub Actions chạy trên CodeBuild trong VPC của bạn, dùng IAM role của project — không cần OIDC, truy cập được tài nguyên private.

### CodeArtifact

```mermaid
flowchart LR
    DEV[Developer / CodeBuild] -->|npm install| REPO[CodeArtifact repo<br/>demo-npm]
    REPO -->|upstream| SHARED[repo npm-store]
    SHARED -->|external connection<br/>public:npmjs| NPM[(registry.npmjs.org)]
    DEV -->|npm publish @demo/ui| REPO
```

```bash
aws codeartifact create-domain --domain demo
aws codeartifact create-repository --domain demo --repository npm-store
aws codeartifact associate-external-connection --domain demo --repository npm-store \
  --external-connection public:npmjs
aws codeartifact create-repository --domain demo --repository demo-npm \
  --upstreams repositoryName=npm-store

# Cấu hình npm trỏ vào CodeArtifact (token hết hạn sau 12 giờ)
aws codeartifact login --tool npm --domain demo --repository demo-npm
```

Lợi ích: **cache package** (npm bị gỡ package vẫn build được), **chặn package lạ** (chỉ cho phép qua upstream đã duyệt), **publish package nội bộ**, build trong VPC không cần ra internet (dùng VPC endpoint `codeartifact.api` / `codeartifact.repositories`).

> ⚠️ **Cảnh báo:** PHP / Composer **không** có trong CodeArtifact. Dự án Laravel dùng Private Packagist, Satis, hoặc cache thư mục `vendor/` / `~/.composer/cache` bằng CodeBuild cache.

### CodeDeploy

| Compute platform | Cách deploy | Deployment config có sẵn |
|---|---|---|
| **EC2 / On-premises** | Agent trên máy kéo bundle từ S3 / GitHub, chạy hook theo `appspec.yml` | `AllAtOnce`, `HalfAtATime`, `OneAtATime`, hoặc tuỳ biến (min healthy hosts). Có **in-place** và **blue/green** (thay instance mới trong ASG) |
| **ECS** | Blue/green: hai target group, chuyển listener | `ECSAllAtOnce`, `ECSLinear10PercentEvery1Minutes`, `ECSCanary10Percent5Minutes`… |
| **Lambda** | Chuyển traffic giữa hai version qua alias | `LambdaAllAtOnce`, `LambdaLinear10PercentEvery1Minute`, `LambdaCanary10Percent5Minutes`… |

> 📝 **Thi:** Với ECS, từ 07/2025 ECS có **blue/green, canary, linear tích hợp sẵn** không cần CodeDeploy (xem [Blue/Green deployment](../08-cicd/04-blue-green.md)). Đề thi vẫn hỏi CodeDeploy cho ECS / Lambda / EC2, nên cần biết cả hai.

**Hook trên EC2 / on-prem (in-place):**

```mermaid
flowchart LR
    AS[ApplicationStop] --> DL[DownloadBundle] --> BI[BeforeInstall] --> IN[Install] --> AI[AfterInstall] --> ST[ApplicationStart] --> VS[ValidateService]
    style DL fill:#eee,stroke:#999
    style IN fill:#eee,stroke:#999
```

Ô xám do CodeDeploy tự làm, không gắn script được. Khi có load balancer thêm `BeforeBlockTraffic` / `BlockTraffic` / `AfterBlockTraffic` ở đầu và `BeforeAllowTraffic` / `AllowTraffic` / `AfterAllowTraffic` ở cuối.

[`examples/codepipeline/appspec-ec2.yml`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/codepipeline/appspec-ec2.yml):

```yaml
version: 0.0
os: linux
files:
  - source: /
    destination: /opt/demo-web
file_exists_behavior: OVERWRITE
hooks:
  ApplicationStop:
    - location: scripts/stop.sh
      timeout: 60
  BeforeInstall:
    - location: scripts/before_install.sh    # tạo user, cài Node.js
  AfterInstall:
    - location: scripts/after_install.sh     # npm install, ghi systemd unit
  ApplicationStart:
    - location: scripts/start.sh
  ValidateService:
    - location: scripts/validate.sh          # curl /health, lỗi → deployment failed
      timeout: 120
```

**Hook ECS blue/green** (`appspec.yml` dạng ECS): `BeforeInstall` → `AfterInstall` → `AfterAllowTestTraffic` → `BeforeAllowTraffic` → `AfterAllowTraffic`, mỗi hook gọi **Lambda** để kiểm thử. **Lambda**: `BeforeAllowTraffic`, `AfterAllowTraffic`.

**Rollback tự động:** bật trong deployment group khi *deployment fails* hoặc khi **CloudWatch alarm** kêu (ví dụ alarm 5xx của ALB).

> 📝 **Thi:** `ApplicationStop` chạy script của **bản đang cài** (bản cũ). Nếu script đó lỗi khiến deploy mới thất bại mãi → dùng `--ignore-application-stop-failures`. Lỗi hay gặp nhất của CodeDeploy EC2: **agent chưa cài / chưa chạy**, hoặc **instance profile thiếu quyền đọc S3** chứa bundle.

### CodePipeline V2

| Tính năng | Ý nghĩa |
|---|---|
| **Trigger lọc** | Chạy khi push vào branch, tạo **git tag**, mở / cập nhật **pull request**; lọc theo **file path** (monorepo) |
| **Execution mode** | `SUPERSEDED` (bản mới đè bản đang chờ — mặc định V1), `QUEUED` (xếp hàng lần lượt), `PARALLEL` (chạy song song, hợp với nhánh feature) |
| **Pipeline variables** | Tham số nhập khi chạy tay; action variables qua `namespace` → `#{BuildVariables.IMAGE_TAG}` |
| **Stage rollback** | Stage lỗi → tự chạy lại stage đó với revision **thành công gần nhất** (`onFailure: ROLLBACK`); rollback tay bằng `RollbackStage` |
| **Stage conditions** | Điều kiện vào / ra stage: kiểm tra CloudWatch alarm, khung giờ deploy, chạy CodeBuild / Commands làm cổng kiểm tra |
| **Action mới** | `Commands` (chạy lệnh shell không cần buildspec), `ECRBuildAndPublish` (build + push image không cần buildspec), `EC2` deploy (deploy thẳng lên instance qua SSM, 03/2025) |
| **Giá** | V2 tính theo **phút chạy action** (~0.002 USD/phút); V1 tính theo **pipeline/tháng** (1 USD) (cập nhật: 12/2026) |

**Manual approval**: action `Approval / Manual`, gửi SNS (email, Slack qua Amazon Q Developer in chat apps), hết hạn sau **7 ngày**. Người duyệt cần quyền `codepipeline:PutApprovalResult`.

## Sơ đồ

### Pipeline của lab

```mermaid
flowchart LR
    GH[(GitHub<br/>main)] -->|push examples/app/**| S[Source<br/>CodeConnections]
    S --> B[Build<br/>CodeBuild: test, docker build,<br/>push ECR, imagedefinitions.json]
    B --> D1[DeployDev<br/>ECS standard<br/>demo-dev-web]
    D1 -->|lỗi → ROLLBACK| D1
    D1 --> AP{{ApprovePrd<br/>Manual + SNS}}
    AP --> D2[DeployPrd<br/>ECS standard<br/>demo-prd-web]
    D2 -->|lỗi → ROLLBACK| D2
```

### Cross-account: tooling account deploy sang dev / prd

```mermaid
flowchart TB
    subgraph Tooling["Tooling account (111111111111)"]
      CP[CodePipeline] --> ART[(S3 artifact bucket)]
      ART -.mã hoá.-> KMS[KMS customer managed key]
      CB[CodeBuild] --> ECR[(ECR demo-web)]
    end
    subgraph Dev["Dev account (222222222222)"]
      RD[Role cross-account<br/>cho CodePipeline] --> ECSD[ECS demo-dev-web]
    end
    subgraph Prd["Prd account (333333333333)"]
      RP[Role cross-account<br/>cho CodePipeline] --> ECSP[ECS demo-prd-web]
    end
    CP -->|sts:AssumeRole| RD
    CP -->|sts:AssumeRole| RP
    ECSD -->|pull image| ECR
    ECSP -->|pull image| ECR
    RD -->|kms:Decrypt, s3:GetObject| ART
    RP -->|kms:Decrypt, s3:GetObject| ART
```

Bốn thứ bắt buộc cho cross-account (đề DOP hỏi gần như chắc chắn):

1. **KMS customer managed key** cho artifact bucket (key mặc định `aws/s3` **không** chia sẻ cross-account được). Key policy cho phép role của account đích `kms:Decrypt`.
2. **Bucket policy** cho phép account đích `s3:GetObject`.
3. **Role trong account đích** tin tưởng account tooling, có quyền deploy (ECS / CloudFormation / CodeDeploy); action trong pipeline khai báo `roleArn` trỏ tới role đó.
4. **ECR repository policy** cho phép account đích pull image (hoặc dùng ECR replication).

## Thực hành

### Lab — GitHub → CodeBuild → ECS (dev → duyệt → prd)

Chuẩn bị: hai ECS service `demo-dev-web` và `demo-prd-web` đã chạy (tạo bằng [Terraform `03-ecs-fargate`](../07-terraform/06-lab-ecs-full.md); chỉ làm thử thì dùng một service dev và bỏ hai stage cuối), ECR repo `demo-web`, repo GitHub fork từ sách.

#### Bước 1 — Tạo kết nối GitHub (CodeConnections)

1. **Developer Tools → Settings → Connections → Create connection**.
2. Provider **GitHub**, tên `demo-github` → **Connect to GitHub** → **Install a new app** → chọn repo → **Connect**.
3. Trạng thái phải là **Available** (tạo bằng CLI sẽ ở `PENDING` cho tới khi bấm *Update pending connection* trên Console để hoàn tất OAuth).

```bash
aws codeconnections create-connection --provider-type GitHub --connection-name demo-github
aws codeconnections list-connections --query 'Connections[].[ConnectionName,ConnectionStatus,ConnectionArn]'
```

#### Bước 2 — CodeBuild project

Console: **CodeBuild → Build projects → Create build project**:

| Mục | Giá trị |
|---|---|
| Project name | `demo-web-build` |
| Source | Để trống (CodePipeline cấp source) — chọn **AWS CodePipeline** khi tạo từ pipeline |
| Environment | Managed image, **Amazon Linux**, runtime *Standard*, image `aws/codebuild/amazonlinux-x86_64-standard:5.0` |
| **Privileged** | ✅ Bật |
| Service role | New service role `codebuild-demo-web-build-service-role` |
| Environment variables | `AWS_ACCOUNT_ID`, `ECR_REPO=demo-web`, `CONTAINER_NAME=web` |
| Buildspec | *Use a buildspec file*, name `examples/codepipeline/buildspec.yml` |

Gắn thêm quyền push ECR cho service role:

```bash
ROLE=codebuild-demo-web-build-service-role
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
aws iam put-role-policy --role-name $ROLE --policy-name ecr-push --policy-document "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [
    {\"Effect\": \"Allow\", \"Action\": \"ecr:GetAuthorizationToken\", \"Resource\": \"*\"},
    {\"Effect\": \"Allow\", \"Action\": [
      \"ecr:BatchCheckLayerAvailability\", \"ecr:InitiateLayerUpload\", \"ecr:UploadLayerPart\",
      \"ecr:CompleteLayerUpload\", \"ecr:PutImage\", \"ecr:BatchGetImage\", \"ecr:GetDownloadUrlForLayer\"],
      \"Resource\": \"arn:aws:ecr:ap-northeast-1:${ACCOUNT}:repository/demo-web\"}
  ]
}"
```

Tạo bằng CLI:

```bash
aws codebuild create-project --name demo-web-build \
  --source type=CODEPIPELINE,buildspec=examples/codepipeline/buildspec.yml \
  --artifacts type=CODEPIPELINE \
  --environment "type=LINUX_CONTAINER,computeType=BUILD_GENERAL1_SMALL,image=aws/codebuild/amazonlinux-x86_64-standard:5.0,privilegedMode=true,environmentVariables=[{name=AWS_ACCOUNT_ID,value=${ACCOUNT}},{name=ECR_REPO,value=demo-web},{name=CONTAINER_NAME,value=web}]" \
  --service-role arn:aws:iam::${ACCOUNT}:role/${ROLE}
```

Buildspec ghi ra `imagedefinitions.json` — file mà action **ECS (standard)** đọc để biết container nào đổi sang image nào:

```json
[{"name":"web","imageUri":"123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:3f9c2a1"}]
```

| File | Dùng cho action |
|---|---|
| `imagedefinitions.json` | **ECS standard deploy** (rolling update) |
| `imageDetail.json` + `taskdef.json` + `appspec.yaml` | **CodeDeployToECS** (blue/green qua CodeDeploy) |

#### Bước 3 — Tạo pipeline

Console: **CodePipeline → Create pipeline → Build custom pipeline**:

1. Name `demo-web-pipeline`, *Execution mode* **Queued**, service role mới.
2. **Source**: GitHub (via GitHub App) → connection `demo-github` → repo, branch `main`. Mục *Trigger*: **Specify filter** → Event *Push*, branch `main`, file paths `examples/app/**`.
3. **Build**: AWS CodeBuild → project `demo-web-build`. Mục *Variable namespace* = `BuildVariables`.
4. **Deploy**: Amazon ECS → cluster `demo-dev-cluster`, service `demo-dev-web`, image definitions file `imagedefinitions.json`.
5. **Create pipeline** — lần chạy đầu tự bắt đầu.
6. **Edit** pipeline → thêm stage `ApprovePrd` (action *Manual approval*, SNS topic) và `DeployPrd` (ECS, `demo-prd-cluster` / `demo-prd-web`).
7. Với mỗi stage Deploy: **Edit stage → Configure automatic rollback on stage failure**.

Hoặc tạo từ file định nghĩa [`examples/codepipeline/pipeline.json`](https://github.com/thainguyendinhdev/aws-devops-handbook/blob/main/examples/codepipeline/pipeline.json) (thay `<ACCOUNT_ID>`, `<CONNECTION_ID>`, `<GITHUB_OWNER>`):

```bash
aws s3 mb s3://demo-pipeline-artifacts-${ACCOUNT}
aws codepipeline create-pipeline --cli-input-json file://examples/codepipeline/pipeline.json
```

Trích phần quan trọng:

```json
"pipelineType": "V2",
"executionMode": "QUEUED",
"triggers": [{
  "providerType": "CodeStarSourceConnection",
  "gitConfiguration": {
    "sourceActionName": "Source",
    "push": [{
      "branches":  { "includes": ["main"] },
      "filePaths": { "includes": ["examples/app/**", "examples/codepipeline/**"] }
    }]
  }
}],
...
{
  "name": "DeployDev",
  "actions": [{
    "actionTypeId": { "category": "Deploy", "owner": "AWS", "provider": "ECS", "version": "1" },
    "configuration": { "ClusterName": "demo-dev-cluster", "ServiceName": "demo-dev-web", "FileName": "imagedefinitions.json" },
    "inputArtifacts": [{ "name": "BuildOutput" }]
  }],
  "onFailure": { "result": "ROLLBACK" }
}
```

Service role của CodePipeline cần: đọc/ghi artifact bucket, `codeconnections:UseConnection`, `codebuild:StartBuild` + `BatchGetBuilds`, `ecs:DescribeServices` + `UpdateService` + `RegisterTaskDefinition` + `DescribeTaskDefinition`, `iam:PassRole` cho task execution role / task role, `sns:Publish` cho approval.

> ⚠️ **Cảnh báo:** Action ECS standard **lấy task definition đang chạy của service**, chỉ thay image của container có tên trong `imagedefinitions.json`, rồi đăng ký revision mới. Tên container (`web`) phải khớp tuyệt đối, sai tên → lỗi *"The container web does not exist in the task definition"*.

#### Bước 4 — Deploy EC2 bằng CodeDeploy (tuỳ chọn)

Dùng cho app chạy trên EC2 / ASG như [Phần IV](../04-ec2/04-auto-scaling.md):

```bash
# Instance cần agent + instance profile đọc được S3 bundle
sudo dnf install -y ruby wget
wget https://aws-codedeploy-ap-northeast-1.s3.ap-northeast-1.amazonaws.com/latest/install
chmod +x ./install && sudo ./install auto && systemctl status codedeploy-agent

aws deploy create-application --application-name demo-web-ec2 --compute-platform Server
aws deploy create-deployment-group --application-name demo-web-ec2 \
  --deployment-group-name dev --service-role-arn arn:aws:iam::${ACCOUNT}:role/demo-codedeploy \
  --ec2-tag-filters Key=App,Value=demo-web,Type=KEY_AND_VALUE \
  --deployment-config-name CodeDeployDefault.OneAtATime \
  --auto-rollback-configuration enabled=true,events=DEPLOYMENT_FAILURE

# Đóng gói và deploy (bundle = app + appspec.yml + scripts/)
mkdir -p /tmp/bundle && cp -r examples/app/* /tmp/bundle/
cp examples/codepipeline/appspec-ec2.yml /tmp/bundle/appspec.yml && cp -r examples/codepipeline/scripts /tmp/bundle/
aws deploy push --application-name demo-web-ec2 --s3-location s3://demo-pipeline-artifacts-${ACCOUNT}/bundle.zip --source /tmp/bundle
aws deploy create-deployment --application-name demo-web-ec2 --deployment-group-name dev \
  --s3-location bucket=demo-pipeline-artifacts-${ACCOUNT},key=bundle.zip,bundleType=zip
```

Trong pipeline, thay stage Deploy bằng action **AWS CodeDeploy** (input là artifact chứa bundle). Với ASG, gắn deployment group vào **Auto Scaling group** để instance mới scale-out tự nhận bản deploy mới nhất.

## Kiểm tra kết quả

```bash
aws codepipeline get-pipeline-state --name demo-web-pipeline \
  --query 'stageStates[].[stageName,latestExecution.status]' --output table

aws codepipeline list-pipeline-executions --pipeline-name demo-web-pipeline --max-items 5 \
  --query 'pipelineExecutionSummaries[].[pipelineExecutionId,status,trigger.triggerType]' --output table

# Image đang chạy trên ECS đã là tag mới chưa?
TD=$(aws ecs describe-services --cluster demo-dev-cluster --services demo-dev-web \
  --query 'services[0].taskDefinition' --output text)
aws ecs describe-task-definition --task-definition $TD --query 'taskDefinition.containerDefinitions[0].image'

# Duyệt bằng CLI (thay cho bấm trên Console)
TOKEN=$(aws codepipeline get-pipeline-state --name demo-web-pipeline \
  --query "stageStates[?stageName=='ApprovePrd'].actionStates[0].latestExecution.token" --output text)
aws codepipeline put-approval-result --pipeline-name demo-web-pipeline --stage-name ApprovePrd \
  --action-name ManualApproval --token $TOKEN --result summary="OK from CLI",status=Approved
```

Thử rollback: sửa `src/server.js` để `/health` trả 500 → push → stage `DeployDev` thất bại (circuit breaker của ECS) → CodePipeline tự chạy lại stage với revision cũ.

## So sánh GitHub Actions và CodePipeline

| Tiêu chí | GitHub Actions | CodePipeline + CodeBuild |
|---|---|---|
| Nơi định nghĩa | YAML trong repo | Pipeline trong AWS (Console / JSON / CloudFormation / CDK) + `buildspec.yml` trong repo |
| Xác thực với AWS | OIDC → assume role | IAM role sẵn có, không cần OIDC |
| Truy cập tài nguyên private (RDS, service nội bộ) | Cần self-hosted runner | CodeBuild chạy trong **VPC** |
| Hệ sinh thái action | Rất lớn (Marketplace) | Ít hơn, chủ yếu action của AWS |
| Deploy cross-account | Assume role từng account | Mô hình tooling account chuẩn (KMS + bucket policy + role) |
| Deploy EC2 / on-prem có hook | Tự viết script / SSM | **CodeDeploy** có sẵn hook, rollback, tích hợp ASG |
| Duyệt tay | Environment protection rules | Manual approval action + SNS |
| Audit | Log của GitHub | **CloudTrail**, IAM, nằm trong AWS |
| Giá | Phút runner (miễn phí với repo public) | Phút action (V2) + phút CodeBuild |
| Công ty chọn khi | Code trên GitHub, team quen GitHub | Chính sách "mọi thứ trong AWS", deploy nhiều account, nhiều EC2 / on-prem |

Mô hình lai phổ biến: **GitHub Actions** chạy lint / test / build trên PR, **CodePipeline** (trigger từ ECR hoặc S3) lo phần deploy cross-account có duyệt.

## Dọn dẹp tài nguyên

```bash
aws codepipeline delete-pipeline --name demo-web-pipeline
aws codebuild delete-project --name demo-web-build
aws deploy delete-application --application-name demo-web-ec2
aws s3 rb s3://demo-pipeline-artifacts-${ACCOUNT} --force
aws codeconnections delete-connection --connection-arn <ARN>
aws codeartifact delete-repository --domain demo --repository demo-npm
aws codeartifact delete-repository --domain demo --repository npm-store
aws codeartifact delete-domain --domain demo
# Xoá IAM role tạo trong lab: codebuild-demo-web-build-service-role, role của CodePipeline, demo-codedeploy
```

ECS service / ECR dọn theo chương [Terraform ECS](../07-terraform/06-lab-ecs-full.md) hoặc [lab ECS](../06-ecs/04-lab-ecs-fargate.md).

## Ghi nhớ cho kỳ thi

- **CodeBuild**: phase `install → pre_build → build → post_build`; build Docker cần **privileged mode**; secret qua `env.parameter-store` / `env.secrets-manager`; build trong VPC cần **private subnet + NAT** (hoặc VPC endpoints).
- **CodeArtifact**: upstream + external connection (`public:npmjs`, `public:pypi`, `public:maven-central`…), token 12 giờ, VPC endpoint cho build không internet.
- **CodeDeploy EC2**: thứ tự hook `ApplicationStop → BeforeInstall → AfterInstall → ApplicationStart → ValidateService`; lỗi hay gặp là **agent** và **instance profile**; rollback theo **CloudWatch alarm**; tích hợp **ASG** để instance mới nhận bản mới nhất.
- **CodeDeploy ECS / Lambda**: canary / linear / all-at-once; hook gọi Lambda để test trước khi chuyển traffic.
- **CodePipeline**: ECS standard cần **`imagedefinitions.json`**; blue/green qua CodeDeploy cần **`imageDetail.json` + taskdef + appspec**. V2: trigger lọc branch / tag / path, `QUEUED` / `SUPERSEDED` / `PARALLEL`, **stage rollback**, stage conditions.
- **Cross-account**: **KMS CMK** cho artifact bucket + **bucket policy** + **role ở account đích** + ECR policy. Key `aws/s3` không dùng được cross-account.
- **Manual approval**: SNS, quyền `codepipeline:PutApprovalResult`, hết hạn 7 ngày.
- Theo dõi pipeline: **EventBridge** bắt sự kiện `CodePipeline Pipeline Execution State Change` → SNS / Lambda.

## Câu hỏi ôn tập

**1.** CodeBuild báo lỗi `Cannot connect to the Docker daemon at unix:///var/run/docker.sock` khi chạy `docker build`. Sửa thế nào?

<details><summary>Đáp án</summary>

Bật **Privileged mode** trong cấu hình environment của CodeBuild project (hoặc `privilegedMode=true`). Build image Docker trong CodeBuild bắt buộc cần quyền này.
</details>

**2.** Build cần chạy integration test với RDS trong private subnet. Build hiện không kết nối được DB. Giải pháp?

<details><summary>Đáp án</summary>

Cấu hình **VPC** cho CodeBuild project (VPC, **private subnet**, security group được RDS cho phép). Vì CodeBuild không gán public IP, subnet cần **NAT Gateway** (hoặc VPC endpoints) nếu build còn phải tải package / gọi API AWS.
</details>

**3.** Pipeline ở tooling account deploy CloudFormation sang prd account bị lỗi `AccessDenied` khi đọc artifact. Bucket dùng mã hoá mặc định SSE-KMS với key `aws/s3`. Cần sửa gì?

<details><summary>Đáp án</summary>

Đổi sang **KMS customer managed key**, key policy cho phép role của prd account `kms:Decrypt`; thêm **bucket policy** cho prd account `s3:GetObject`; action trong pipeline dùng **role ở prd account** (cross-account role). AWS managed key không chia sẻ được cross-account.
</details>

**4.** Deploy CodeDeploy lên EC2 bị kẹt ở bước `ApplicationStop` vì script của bản cũ bị lỗi, mọi lần deploy mới đều thất bại. Cách nhanh nhất?

<details><summary>Đáp án</summary>

Tạo deployment với **`--ignore-application-stop-failures`** (hoặc tích tuỳ chọn tương ứng trên Console). `ApplicationStop` chạy script của revision đang cài, nên bản mới không thể tự sửa lỗi đó.
</details>

**5.** Team muốn deploy Lambda: 10% traffic sang version mới trong 5 phút, nếu alarm lỗi kêu thì tự quay lại, không thì chuyển 100%. Cấu hình nào?

<details><summary>Đáp án</summary>

**CodeDeploy** cho Lambda với deployment config **`LambdaCanary10Percent5Minutes`** (qua alias), gắn **CloudWatch alarm** vào deployment group và bật **automatic rollback** khi alarm kêu. Với SAM: `DeploymentPreference: Type: Canary10Percent5Minutes, Alarms: [...]`.
</details>

**6.** Monorepo chứa `frontend/` và `backend/`. Mỗi lần sửa README, cả hai pipeline đều chạy. Làm sao chỉ chạy pipeline backend khi `backend/` thay đổi?

<details><summary>Đáp án</summary>

Dùng **CodePipeline V2 trigger** với **file path filter** (`filePaths.includes: ["backend/**"]`) trên sự kiện push của branch tương ứng. V1 không có lọc theo path.
</details>

**7.** Người duyệt bấm *Approve* trên Console nhưng báo không có quyền. Họ thiếu quyền gì?

<details><summary>Đáp án</summary>

**`codepipeline:PutApprovalResult`** trên resource action approval của pipeline (và `codepipeline:GetPipelineState` / `ListPipelines` để xem). Managed policy `AWSCodePipelineApproverAccess` có sẵn các quyền này.
</details>

**8.** Stage deploy prd thất bại sau khi ECS circuit breaker rollback task. Team muốn pipeline tự quay stage về revision đã chạy thành công lần trước mà không cần ai bấm. Tính năng nào?

<details><summary>Đáp án</summary>

**Stage-level automatic rollback** của CodePipeline **V2**: cấu hình `onFailure: { result: ROLLBACK }` cho stage. CodePipeline chạy lại stage với source revision của lần thực thi thành công gần nhất (chỉ áp dụng khi stage đã từng thành công ít nhất một lần).
</details>
