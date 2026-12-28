# Quản lý cấu hình & biến môi trường

> **Mục tiêu:**
> - Hiểu nguyên tắc **config tách khỏi code** (12-factor) và áp dụng cho dev / stg / prd
> - Dùng **Parameter Store** đúng cách: phân cấp theo môi trường, version, label, quyền IAM theo path
> - Đưa cấu hình vào app chạy trên **EC2**, **ECS**, **Lambda**, và biết khi nào app nhận giá trị mới
> - Biết cách mỗi stack (Laravel, Node.js, Next.js, Django, Spring Boot, Go) đọc cấu hình
>
> **Liên quan chứng chỉ:** DVA, SOA, SAA, DOP
> **Chi phí lab:** Parameter Store Standard miễn phí; Advanced 0.05 USD/parameter/tháng; Secrets Manager 0.40 USD/secret/tháng (cập nhật: 12/2026)

Chương [Secrets Manager & Parameter Store](02-secrets.md) trả lời câu hỏi *lưu secret ở đâu*. Chương này trả lời câu hỏi rộng hơn: **toàn bộ cấu hình của app đi từ đâu, qua đường nào, tới process đang chạy**, và làm sao để cùng một image chạy được ở mọi môi trường.

## Khái niệm

### Nguyên tắc: build một lần, cấu hình theo môi trường

```mermaid
flowchart LR
    CODE[Source code] --> BUILD[CI build<br/>1 image duy nhất<br/>tag = git sha]
    BUILD --> IMG[(ECR<br/>demo-web:abc123)]
    IMG --> DEV[dev]
    IMG --> STG[stg]
    IMG --> PRD[prd]
    PSD[/Parameter Store<br/>/demo/dev/web/*/] -.inject.-> DEV
    PSS[/Parameter Store<br/>/demo/stg/web/*/] -.inject.-> STG
    PSP[/Parameter Store<br/>/demo/prd/web/*/] -.inject.-> PRD
```

| Nên | Không nên |
|---|---|
| Một image chạy được ở mọi môi trường | Build image riêng cho từng môi trường chỉ vì khác config |
| Config đọc từ **biến môi trường** hoặc service config | Hard-code URL, mật khẩu trong code |
| Secret nằm trong Secrets Manager / SecureString | Commit file `.env` thật lên Git, bake `.env` vào image |
| Mỗi môi trường một **path riêng** (`/demo/prd/...`) | Dùng chung một bộ giá trị, phân biệt bằng `if (env == 'prd')` rải rác trong code |
| Thay đổi config có lịch sử (version, ai sửa — CloudTrail) | Sửa tay trên server bằng `vi .env` |

### Ba loại cấu hình

| Loại | Ví dụ | Lưu ở đâu | Thay đổi bao lâu một lần |
|---|---|---|---|
| **Hạ tầng** (do Terraform sinh ra) | `DB_HOST`, `REDIS_HOST`, tên bucket, URL queue | Terraform output → `environment` của task def, hoặc ghi vào Parameter Store bằng Terraform | Khi hạ tầng đổi |
| **Ứng dụng** (do dev/ops quyết định) | `APP_ENV`, `LOG_LEVEL`, `MAIL_FROM`, timeout, URL dịch vụ ngoài | Parameter Store `String` | Thỉnh thoảng |
| **Bí mật** | Mật khẩu DB, `APP_KEY`, API key bên thứ ba | Secrets Manager (cần rotation) hoặc Parameter Store `SecureString` | Hiếm, hoặc theo lịch rotation |
| *(Feature flag)* | Bật/tắt tính năng, % rollout | **AWS AppConfig** | Liên tục, không deploy lại |

### Parameter Store chi tiết

| Thuộc tính | Standard | Advanced |
|---|---|---|
| Số parameter tối đa / region / account | 10,000 | 100,000 |
| Kích thước giá trị | 4 KB | 8 KB |
| Parameter policies (hết hạn, nhắc đổi) | ❌ | ✅ |
| Chia sẻ cross-account (AWS RAM) | ❌ | ✅ |
| Giá lưu trữ | Miễn phí | 0.05 USD/parameter/tháng |
| Giá API | Miễn phí ở throughput mặc định | Như Standard |

**Kiểu dữ liệu:** `String`, `StringList` (giá trị phân cách bằng dấu phẩy), `SecureString` (mã hoá bằng KMS — key `aws/ssm` hoặc CMK của bạn).

**Throughput:** mặc định khoảng 40 TPS cho `GetParameter*` (chia sẻ cho cả account/region). Bật **Higher throughput** (tính phí theo API call) nếu có hàng trăm task khởi động cùng lúc. App đọc config lúc runtime **phải cache**, không gọi mỗi request. *(cập nhật: 12/2026 — xem [Service Quotas](https://docs.aws.amazon.com/general/latest/gr/ssm.html))*

**Version & label:** mỗi lần `put-parameter --overwrite` tạo version mới. Có thể đọc version cụ thể (`/demo/prd/web/LOG_LEVEL:3`) hoặc gắn label (`/demo/prd/web/LOG_LEVEL:stable`).

**Public parameters:** AWS công bố sẵn parameter như AMI mới nhất — dùng trong user data / Terraform:

```bash
aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text
```

### Quy ước đặt tên

```
/<project>/<env>/<service>/<TÊN_BIẾN>

/demo/dev/web/APP_ENV           String        dev
/demo/dev/web/LOG_LEVEL         String        debug
/demo/dev/web/MAIL_FROM         String        no-reply@dev.example.com
/demo/dev/web/THIRD_PARTY_KEY   SecureString  ****
/demo/prd/web/APP_ENV           String        production
/demo/prd/web/LOG_LEVEL         String        info
...
```

Lợi ích của cách đặt tên này:

- **IAM theo path:** role của dev chỉ đọc được `/demo/dev/*`, prd tách biệt hoàn toàn.
- **Tên biến = phần cuối của path** → script / Terraform tự map thành biến môi trường, không phải khai báo từng biến.
- `get-parameters-by-path /demo/prd/web` lấy đủ cấu hình của một service.

> 📝 **Thi:** "Lưu cấu hình theo môi trường, phân quyền theo môi trường, chi phí thấp nhất" → **Parameter Store, phân cấp theo path + IAM policy giới hạn resource theo path**.

## Sơ đồ

Cấu hình đi tới process theo 3 con đường:

```mermaid
flowchart TB
    subgraph Nguồn
      PS[(Parameter Store)]
      SM[(Secrets Manager)]
      TF[Terraform outputs]
      AC[(AppConfig)]
    end

    subgraph "① Inject lúc khởi động"
      ECSA[ECS agent<br/>task execution role] -->|environment / secrets| C1[Container]
      LMB[Lambda<br/>environment variables] --> F1[Function]
    end

    subgraph "② Script sinh file env"
      BOOT[EC2 boot / ExecStartPre<br/>instance role] -->|/etc/demo-web.env| SYS[systemd service]
    end

    subgraph "③ App tự đọc lúc runtime"
      SDK[SDK + cache<br/>task role / instance role]
      EXT[Lambda extension<br/>localhost:2773]
    end

    PS --> ECSA
    SM --> ECSA
    TF --> ECSA
    PS --> BOOT
    SM --> BOOT
    PS --> SDK
    AC --> SDK
    PS --> EXT
```

| Con đường | Ưu điểm | Nhược điểm | Nhận giá trị mới khi |
|---|---|---|---|
| ① Inject lúc khởi động | App không cần biết AWS, chỉ đọc `env` | Không đổi được khi đang chạy | **Task / instance mới khởi động** |
| ② Script sinh file env | Hợp với EC2 + systemd, app không đổi | Phải tự viết script, chú ý quyền file | `systemctl restart` |
| ③ App tự đọc runtime | Đổi config không cần restart (nếu cache có TTL) | App phụ thuộc SDK AWS, phải xử lý lỗi/cache | Hết TTL cache |

## Thực hành

### 1. Tạo cấu hình cho 2 môi trường

```bash
for ENV in dev prd; do
  aws ssm put-parameter --name /demo/$ENV/web/APP_ENV   --type String --value "$ENV" --overwrite
  aws ssm put-parameter --name /demo/$ENV/web/LOG_LEVEL --type String \
    --value "$([ $ENV = prd ] && echo info || echo debug)" --overwrite
done

# Secret (SecureString, key mặc định aws/ssm)
aws ssm put-parameter --name /demo/prd/web/THIRD_PARTY_KEY --type SecureString \
  --value 'sk_live_xxx' --overwrite

# Gắn tag để biết ai quản lý
aws ssm add-tags-to-resource --resource-type Parameter \
  --resource-id /demo/prd/web/LOG_LEVEL --tags Key=Owner,Value=team-web

# Xem toàn bộ cấu hình của 1 service
aws ssm get-parameters-by-path --path /demo/prd/web --with-decryption \
  --query 'Parameters[].[Name,Type,Version,Value]' --output table

# Lịch sử thay đổi của 1 parameter
aws ssm get-parameter-history --name /demo/prd/web/LOG_LEVEL \
  --query 'Parameters[].[Version,LastModifiedDate,LastModifiedUser,Value]' --output table
```

Trên Console: **Systems Manager → Application Tools → Parameter Store → Create parameter** → nhập Name `/demo/dev/web/APP_ENV`, Tier *Standard*, Type *String*, Value `dev` → **Create parameter**.

### 2. IAM: mỗi môi trường chỉ đọc path của mình

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "ReadOwnEnvConfig",
      "Effect": "Allow",
      "Action": ["ssm:GetParameters", "ssm:GetParameter", "ssm:GetParametersByPath"],
      "Resource": [
        "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/dev/web",
        "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/dev/web/*"
      ]
    },
    {
      "Sid": "DecryptSecureString",
      "Effect": "Allow",
      "Action": "kms:Decrypt",
      "Resource": "arn:aws:kms:ap-northeast-1:123456789012:key/<cmk-id>",
      "Condition": { "StringEquals": { "kms:ViaService": "ssm.ap-northeast-1.amazonaws.com" } }
    }
  ]
}
```

> ⚠️ **Cảnh báo:** `GetParametersByPath` cần quyền trên **chính path** (`.../parameter/demo/dev/web`), không chỉ `.../web/*`. Thiếu dòng này sẽ gặp `AccessDeniedException` dù đọc từng parameter vẫn được.

`kms:Decrypt` chỉ cần khi `SecureString` dùng **CMK**. Với key `aws/ssm`, quyền SSM là đủ.

### 3. EC2: sinh file env lúc service khởi động

Thay vì chạy script một lần lúc boot (chương [SSM](../04-ec2/05-ssm.md)), cho systemd **tự lấy config mới mỗi lần start/restart**:

`/usr/local/bin/demo-web-env.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail
ENV_NAME="${1:?usage: demo-web-env.sh <env>}"
PARAM_PATH="/demo/${ENV_NAME}/web"
OUT=/run/demo-web/env
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')
REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region)

mkdir -p /run/demo-web
umask 077
aws ssm get-parameters-by-path --region "$REGION" --path "$PARAM_PATH" \
  --with-decryption --query 'Parameters[].[Name,Value]' --output json \
  | jq -r '.[] | "\(.[0] | split("/") | last)=\(.[1])"' > "$OUT.tmp"
mv "$OUT.tmp" "$OUT"
```

`/etc/systemd/system/demo-web.service`:

```ini
[Unit]
Description=demo web
After=network-online.target
Wants=network-online.target

[Service]
User=demo
WorkingDirectory=/opt/demo-web
# Chạy với quyền root (dấu +) để ghi /run, trước khi start app
ExecStartPre=+/usr/local/bin/demo-web-env.sh prd
EnvironmentFile=/run/demo-web/env
ExecStart=/usr/bin/node src/server.js
Restart=always

[Install]
WantedBy=multi-user.target
```

Đổi config:

```bash
aws ssm put-parameter --name /demo/prd/web/LOG_LEVEL --value warn --type String --overwrite
# Trên từng instance (hoặc chạy hàng loạt bằng Run Command)
aws ssm send-command --document-name AWS-RunShellScript \
  --targets Key=tag:App,Values=demo-web \
  --parameters 'commands=["systemctl restart demo-web"]'
```

Cài `jq` trước (`sudo dnf install -y jq` trên Amazon Linux 2023).

> 💡 **Mẹo:** Dùng `jq` thay vì `awk` để giá trị có dấu cách / ký tự `=` không bị cắt. File nằm ở `/run` (tmpfs) nên secret không ghi xuống đĩa.

Với Auto Scaling Group, instance mới tự chạy `ExecStartPre` → luôn có config mới nhất, không cần build lại AMI.

### 4. ECS: `environment`, `secrets`, `environmentFiles`

| Khối trong task definition | Giá trị lấy từ | Dùng cho | Ghi chú |
|---|---|---|---|
| `environment` | Ghi thẳng trong task def | Config không bí mật, đặc biệt giá trị từ Terraform output | Ai có quyền `ecs:DescribeTaskDefinition` đều đọc được |
| `secrets` | Parameter Store (ARN hoặc tên) / Secrets Manager (ARN, có thể chọn JSON key) | Secret **và** config từ Parameter Store | Execution role cần `ssm:GetParameters` / `secretsmanager:GetSecretValue` |
| `environmentFiles` | File `.env` trên **S3** | Nhiều biến, đã có sẵn file | Execution role cần `s3:GetObject`; tối đa 10 file; không mã hoá từng giá trị |

```json
{
  "name": "web",
  "environment": [
    { "name": "DB_HOST", "value": "demo-prd-db.xxxx.ap-northeast-1.rds.amazonaws.com" }
  ],
  "secrets": [
    { "name": "APP_ENV",         "valueFrom": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/prd/web/APP_ENV" },
    { "name": "LOG_LEVEL",       "valueFrom": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/prd/web/LOG_LEVEL" },
    { "name": "THIRD_PARTY_KEY", "valueFrom": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/prd/web/THIRD_PARTY_KEY" },
    { "name": "DB_PASSWORD",     "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:rds!db-xxxx:password::" }
  ],
  "environmentFiles": [
    { "value": "arn:aws:s3:::demo-prd-config/web.env", "type": "s3" }
  ]
}
```

> ⚠️ **Cảnh báo:** ECS **không** hỗ trợ "lấy cả path". Mỗi biến phải liệt kê một dòng trong `secrets`. Biến trong `environment` được ưu tiên hơn biến cùng tên trong `environmentFiles`; tốt nhất là **không để trùng tên** giữa các khối.

**Tự động hoá bằng Terraform** — code mẫu [`examples/terraform/03-ecs-fargate/envs/dev/main.tf`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/03-ecs-fargate/envs/dev) đã làm sẵn: mọi parameter dưới `/demo/<env>/web/` thành một biến môi trường.

```hcl
locals {
  param_path = "/${var.project}/${var.env}/web"
  app_params = {
    for i, n in data.aws_ssm_parameters_by_path.web.names :
    reverse(split("/", n))[0] => data.aws_ssm_parameters_by_path.web.arns[i]
  }
}

# with_decryption = false: SecureString không bị giải mã vào state
data "aws_ssm_parameters_by_path" "web" {
  path            = local.param_path
  recursive       = false
  with_decryption = false
}

module "service" {
  source = "../../modules/ecs-service"
  # ...
  secrets            = merge(local.app_params, { DB_PASSWORD = "${module.rds[0].master_user_secret_arn}:password::" })
  ssm_parameter_arns = ["arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${local.param_path}/*"]
}
```

Quy trình khi thêm / đổi config:

```mermaid
sequenceDiagram
    participant Dev
    participant PS as Parameter Store
    participant TF as Terraform / CI
    participant ECS
    Dev->>PS: put-parameter /demo/prd/web/NEW_VAR
    Note over Dev,PS: Biến MỚI → task def phải có thêm 1 dòng secrets
    Dev->>TF: terraform apply (tạo task def revision mới)
    TF->>ECS: register-task-definition
    Note over Dev,ECS: Chỉ ĐỔI GIÁ TRỊ biến cũ → không cần revision mới
    Dev->>ECS: update-service --force-new-deployment
    ECS->>ECS: rolling: task mới đọc giá trị mới, task cũ dừng
```

```bash
# Đổi giá trị biến đã có → chỉ cần thay task (rolling, không downtime)
aws ssm put-parameter --name /demo/prd/web/LOG_LEVEL --value warn --type String --overwrite
aws ecs update-service --cluster demo-prd-cluster --service demo-prd-web --force-new-deployment
aws ecs wait services-stable --cluster demo-prd-cluster --services demo-prd-web
```

> 💡 **Mẹo:** Muốn tự động deploy lại khi parameter đổi: EventBridge rule bắt sự kiện `Parameter Store Change` (source `aws.ssm`) cho path `/demo/prd/web/` → Lambda gọi `UpdateService --force-new-deployment`. Cân nhắc kỹ với prd — thường người ta muốn thay đổi config đi qua review như code.

### 5. Lambda

| Cách | Khi nào |
|---|---|
| **Environment variables** của function (Terraform ghi giá trị vào) | Config không bí mật, ít đổi. Đổi = cập nhật function config |
| **Parameters and Secrets Lambda Extension** (`http://localhost:2773/systemsmanager/parameters/get?name=...`) | Đọc Parameter Store / Secrets Manager có cache sẵn, không phải tự viết |
| SDK + cache ngoài handler | Cần kiểm soát hoàn toàn (xem ví dụ ở [chương Secrets](02-secrets.md#4-ec2-và-lambda)) |

### 6. Đọc cấu hình theo từng stack

Nguyên tắc chung giống nhau: **app chỉ đọc biến môi trường**, AWS lo phần inject. Khác nhau ở chỗ framework gom config thế nào và có cache config hay không.

| Stack | App đọc config bằng | Điểm cần chú ý trên AWS |
|---|---|---|
| **Laravel** | `.env` → `config/*.php` qua `env()` | Trong container **không dùng file `.env`**: biến môi trường của ECS ghi đè. Chạy `php artisan config:cache` **lúc container khởi động** (entrypoint), không phải lúc build image, vì lúc build chưa có biến của môi trường đó. Sau `config:cache`, `env()` ngoài thư mục `config/` trả về `null`. `APP_KEY` để trong Secrets Manager |
| **Node.js / NestJS** | `process.env`, `@nestjs/config` | Không gói `.env` vào image (thêm vào `.dockerignore`). `dotenv` chỉ dùng cho local. Validate config lúc start (zod / joi) để task chết sớm nếu thiếu biến |
| **Next.js** | `process.env` | `NEXT_PUBLIC_*` được **nhúng vào bundle lúc build** → không đổi được bằng biến môi trường của ECS. Muốn một image cho mọi môi trường: chỉ đọc config ở server (Server Components, Route Handlers) hoặc expose qua endpoint `/api/config`. Xem [Phần XI](../11-du-an-thuc-chien/02-dong-goi-ung-dung.md) |
| **Django / FastAPI** | `os.environ`, `django-environ`, `pydantic-settings` | `pydantic-settings` validate kiểu sẵn. `DEBUG` phải là `False` ở prd — đọc từ env, đừng để mặc định `True` |
| **Spring Boot** | `application.yml` + relaxed binding (`SPRING_DATASOURCE_URL` → `spring.datasource.url`) | Biến môi trường tự map vào property. Có thể dùng **Spring Cloud AWS** đọc trực tiếp Parameter Store (`spring.config.import=aws-parameterstore:/demo/prd/web/`) |
| **Go** | `os.Getenv`, `envconfig`, `viper` | Binary tĩnh, chỉ cần env. Nhớ giá trị mặc định an toàn khi biến trống |

Ví dụ entrypoint Laravel (chi tiết ở [Phần XI](../11-du-an-thuc-chien/02-dong-goi-ung-dung.md)):

```bash
#!/bin/sh
set -e
# Biến môi trường đã được ECS inject; cache lại để tăng tốc
php artisan config:cache
php artisan route:cache
php artisan view:cache
exec "$@"
```

### 7. Local development

| Môi trường | Cấu hình từ |
|---|---|
| Máy dev | File `.env` (không commit, có `.env.example` trong repo) |
| docker compose | `env_file: .env` hoặc khối `environment:` |
| Muốn dùng đúng config của dev trên AWS | Kéo về file: `aws ssm get-parameters-by-path --path /demo/dev/web ... > .env.dev` (script ở mục 3), **không** làm với prd |

### 8. AppConfig cho feature flag (giới thiệu)

**AWS AppConfig** dùng khi cần bật/tắt tính năng **không cần deploy**, có **triển khai dần** (ví dụ 10% → 50% → 100% trong 30 phút) và **tự rollback** khi CloudWatch alarm kêu.

```mermaid
flowchart LR
    DEVOPS[Sửa flag] --> AC[AppConfig<br/>configuration profile]
    AC -->|deployment strategy<br/>Linear 20%/6 phút| AGENT[AppConfig Agent<br/>sidecar / Lambda extension]
    AGENT -->|localhost:2772| APP[App]
    ALARM[CloudWatch alarm] -.rollback.-> AC
```

| | Parameter Store | AppConfig |
|---|---|---|
| Mục đích | Lưu giá trị cấu hình | Triển khai thay đổi cấu hình an toàn |
| Validate trước khi áp dụng | ❌ | ✅ JSON Schema / Lambda validator |
| Rollout dần + rollback theo alarm | ❌ | ✅ |
| App nhận giá trị mới | Khi restart / hết cache | Agent poll định kỳ, không restart |

## Kiểm tra kết quả

```bash
# 1. Parameter tồn tại đủ cho từng môi trường
aws ssm get-parameters-by-path --path /demo/dev/web --query 'Parameters[].Name'
aws ssm get-parameters-by-path --path /demo/prd/web --query 'Parameters[].Name'

# 2. Role dev KHÔNG đọc được prd (mong đợi AccessDeniedException)
aws ssm get-parameter --name /demo/prd/web/APP_ENV --profile demo-dev-role

# 3. Container nhận đúng giá trị (ECS Exec)
aws ecs execute-command --cluster demo-dev-cluster --task <task-id> --container web \
  --interactive --command "printenv APP_ENV LOG_LEVEL"
```

Mở trang `/` của app mẫu: dòng **Environment** phải hiện `dev` ở dev và `prd` ở prd — cùng một image tag.

## Dọn dẹp tài nguyên

```bash
for ENV in dev prd; do
  NAMES=$(aws ssm get-parameters-by-path --path /demo/$ENV/web --query 'Parameters[].Name' --output text)
  [ -n "$NAMES" ] && aws ssm delete-parameters --names $NAMES
done
```

Xoá thêm bucket S3 chứa `environmentFiles` và EventBridge rule (nếu đã tạo).

## Ghi nhớ cho kỳ thi

- **Parameter Store** = cấu hình + secret đơn giản, phân cấp theo path, Standard miễn phí. **Secrets Manager** = secret cần **rotation tự động** hoặc chia sẻ cross-account / nhân bản region.
- ECS inject secret qua **task execution role**; code gọi SDK lúc chạy dùng **task role**.
- ECS và EC2 chỉ đọc biến **lúc khởi động** → đổi giá trị cần `--force-new-deployment` / restart.
- `GetParametersByPath` + IAM resource theo path = tách quyền theo môi trường.
- Thay đổi cấu hình **an toàn, rollout dần, rollback theo alarm, không deploy lại** → **AppConfig**.
- Lambda đọc Parameter Store/Secrets có cache → **Parameters and Secrets Lambda Extension**.
- AMI mới nhất trong template → **public parameter** `/aws/service/ami-amazon-linux-latest/...`.

## Câu hỏi ôn tập

**1.** Một team chạy app trên ECS Fargate ở 3 môi trường. Họ muốn cùng một image dùng được cho cả 3, cấu hình khác nhau, chi phí thấp nhất, và role của dev không đọc được cấu hình prd. Giải pháp nào?

<details><summary>Đáp án</summary>

Lưu cấu hình ở **Parameter Store Standard** theo path `/app/<env>/...`, inject qua khối `secrets` của task definition; **task execution role** của mỗi môi trường chỉ có `ssm:GetParameters` trên `arn:...:parameter/app/<env>/*`. Secrets Manager cũng được nhưng đắt hơn và không cần rotation.
</details>

**2.** Sau khi sửa giá trị một parameter, container ECS vẫn đọc giá trị cũ. Vì sao và làm gì?

<details><summary>Đáp án</summary>

ECS chỉ lấy giá trị từ Parameter Store **lúc task khởi động**. Chạy `aws ecs update-service --force-new-deployment` để thay task (rolling). Không cần đăng ký task definition mới vì ARN parameter không đổi.
</details>

**3.** Role có quyền `ssm:GetParametersByPath` trên `arn:aws:ssm:...:parameter/demo/dev/web/*` nhưng lệnh `get-parameters-by-path --path /demo/dev/web` vẫn bị `AccessDenied`. Thiếu gì?

<details><summary>Đáp án</summary>

Thiếu resource là **chính path** `arn:aws:ssm:...:parameter/demo/dev/web` (không có `/*`). `GetParametersByPath` được kiểm tra quyền trên path cha.
</details>

**4.** Ứng dụng Next.js dùng `NEXT_PUBLIC_API_URL`. Team đặt biến này trong task definition prd nhưng trình duyệt vẫn gọi URL của dev. Nguyên nhân?

<details><summary>Đáp án</summary>

Biến `NEXT_PUBLIC_*` được **nhúng vào JavaScript lúc `next build`**. Image được build với giá trị dev. Phải build riêng cho từng môi trường, hoặc chuyển sang đọc config phía server / qua endpoint runtime.
</details>

**5.** Công ty muốn bật một tính năng mới cho 10% người dùng, tăng dần trong 1 giờ, tự động quay lại nếu tỉ lệ lỗi tăng, không deploy lại app. Dịch vụ nào?

<details><summary>Đáp án</summary>

**AWS AppConfig** (feature flag + deployment strategy linear/exponential + rollback theo CloudWatch alarm).
</details>
