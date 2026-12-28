# Secrets Manager & Parameter Store

> **Mục tiêu:**
> - Chọn đúng giữa **Secrets Manager** và **SSM Parameter Store**
> - Lưu mật khẩu DB, API key; bật **rotation** tự động
> - Đưa secret vào ECS task, EC2, Lambda **mà không ghi vào code / image / Terraform state dạng rõ**
>
> **Liên quan chứng chỉ:** DVA, SOA, SAA, SCS
> **Chi phí lab:** Secrets Manager 0.40 USD/secret/tháng + 0.05 USD/10,000 API call; Parameter Store Standard miễn phí (cập nhật: 12/2026)

> Cách đưa **toàn bộ cấu hình** (không chỉ secret) vào app theo từng môi trường dev/stg/prd được trình bày ở chương [Quản lý cấu hình & biến môi trường](06-cau-hinh-moi-truong.md).

## Khái niệm

### So sánh

| | **Secrets Manager** | **Parameter Store** (SSM) |
|---|---|---|
| Mục đích | Secret: mật khẩu DB, API key, token | Cấu hình + secret đơn giản |
| Kiểu dữ liệu | String / JSON (tối đa 64 KB) | `String`, `StringList`, `SecureString` (Standard 4 KB, Advanced 8 KB) |
| Mã hoá | Luôn mã hoá bằng KMS | Chỉ `SecureString` mã hoá bằng KMS |
| **Rotation tự động** | ✅ Có sẵn cho RDS/Aurora/Redshift/DocumentDB, Lambda tuỳ biến cho loại khác | ❌ Không (tự làm bằng Lambda + EventBridge) |
| Nhiều version / staging label | `AWSCURRENT`, `AWSPREVIOUS`, `AWSPENDING` | Version số + label |
| Chia sẻ cross-account | ✅ Resource policy | Advanced tier qua AWS RAM |
| Nhân bản sang region khác | ✅ Replica secret | ❌ |
| Giá | 0.40 USD/secret/tháng | Standard miễn phí, Advanced 0.05 USD/param/tháng |
| Phân cấp | Tên có `/` nhưng không có API theo path | `GetParametersByPath /demo/prd/` |

**Quy tắc chọn nhanh:**

- Mật khẩu DB cần rotate → **Secrets Manager** (RDS còn có *managed master user password* — RDS tự tạo và rotate secret cho bạn).
- Cấu hình thường (`APP_ENV`, feature flag, URL) → **Parameter Store String**.
- Secret ít đổi, ngân sách chặt (API key bên thứ ba) → **Parameter Store SecureString**.

### Đặt tên theo phân cấp

```
/demo/prd/web/APP_ENV            String
/demo/prd/web/SENTRY_DSN         SecureString
/demo/prd/db                     (Secrets Manager, JSON: username, password, host, port, dbname)
```

## Sơ đồ

```mermaid
flowchart LR
    subgraph Store
      SM[(Secrets Manager<br/>demo/prd/db)]
      PS[(Parameter Store<br/>/demo/prd/web/*)]
      KMS[KMS key]
    end
    ROT[Lambda rotation<br/>hoặc RDS managed] -->|đổi mật khẩu mỗi 30 ngày| SM
    ROT --> RDS[(RDS)]
    SM -.mã hoá.-> KMS
    PS -.SecureString.-> KMS

    AG[ECS agent<br/>dùng task execution role] -->|GetSecretValue<br/>GetParameters| SM
    AG --> PS
    AG -->|biến môi trường<br/>DB_PASSWORD| C[Container web]
    C --> RDS
```

## Thực hành

### 1. Tạo secret

**Console — Secrets Manager:**

1. **Secrets Manager → Store a new secret**.
2. **Secret type:** *Credentials for Amazon RDS database* (nếu có RDS) hoặc *Other type of secret*.
3. Nhập key/value: `username = app`, `password = ...` (hoặc *Plaintext* JSON).
4. **Encryption key:** `aws/secretsmanager` (mặc định) hoặc CMK của bạn.
5. **Secret name:** `demo/prd/db` → **Next** → (tuỳ chọn) bật rotation → **Store**.

**CLI:**

```bash
# Secrets Manager — sinh mật khẩu ngẫu nhiên, không gõ tay
PASS=$(aws secretsmanager get-random-password --password-length 32 \
  --exclude-punctuation --query RandomPassword --output text)
aws secretsmanager create-secret --name demo/prd/db \
  --secret-string "{\"username\":\"app\",\"password\":\"$PASS\"}"

# Parameter Store
aws ssm put-parameter --name /demo/prd/web/APP_ENV --type String --value production
aws ssm put-parameter --name /demo/prd/web/SENTRY_DSN --type SecureString --value 'https://xxx@sentry.io/1'

# Đọc
aws secretsmanager get-secret-value --secret-id demo/prd/db --query SecretString --output text
aws ssm get-parameters-by-path --path /demo/prd/web/ --with-decryption
```

> ⚠️ **Cảnh báo:** Lệnh có giá trị secret trong tham số sẽ nằm trong lịch sử shell. Dùng `--secret-string file://secret.json` rồi xoá file, hoặc để AWS tự sinh.

### 2. Terraform — không để mật khẩu lọt vào state

Cách tốt nhất cho RDS: để RDS tự quản lý mật khẩu master trong Secrets Manager:

```hcl
resource "aws_db_instance" "main" {
  identifier                  = "demo-prd-db"
  engine                      = "postgres"
  instance_class              = "db.t4g.micro"
  allocated_storage           = 20
  username                    = "app"
  manage_master_user_password = true # RDS tạo secret + tự rotate (mặc định 7 ngày)
  # ...
}

output "db_secret_arn" {
  value = aws_db_instance.main.master_user_secret[0].secret_arn
}
```

Với secret khác: Terraform chỉ tạo **vỏ** secret, giá trị đặt ngoài Terraform (Console/CLI), hoặc dùng *ephemeral resource* + *write-only argument* (Terraform ≥ 1.11, provider ≥ 6) để giá trị không bao giờ ghi vào state:

```hcl
resource "aws_secretsmanager_secret" "api_key" {
  name = "demo/prd/stripe-api-key"
}

# Cách 1: tạo version ngoài Terraform
#   aws secretsmanager put-secret-value --secret-id demo/prd/stripe-api-key --secret-string '...'

# Cách 2: write-only (không lưu vào state)
ephemeral "random_password" "internal_token" {
  length  = 40
  special = false
}

resource "aws_secretsmanager_secret_version" "internal_token" {
  secret_id                = aws_secretsmanager_secret.api_key.id
  secret_string_wo         = ephemeral.random_password.internal_token.result
  secret_string_wo_version = 1 # tăng số này khi muốn ghi giá trị mới
}
```

> 📝 **Ghi chú:** Mọi giá trị Terraform đọc/ghi bình thường đều lưu **dạng rõ** trong state. Vì vậy state bucket phải mã hoá, chặn public, giới hạn quyền đọc ([chương 7.3](../07-terraform/03-state-backend.md)).

### 3. Đưa secret vào ECS task

Task definition — khối `secrets` (khác `environment`):

```json
{
  "name": "web",
  "image": "123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:abc123",
  "environment": [
    { "name": "APP_ENV", "value": "production" }
  ],
  "secrets": [
    { "name": "DB_PASSWORD", "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:demo/prd/db-AbCdEf:password::" },
    { "name": "DB_USER",     "valueFrom": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:demo/prd/db-AbCdEf:username::" },
    { "name": "SENTRY_DSN",  "valueFrom": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/prd/web/SENTRY_DSN" }
  ]
}
```

Cú pháp `valueFrom` của Secrets Manager: `ARN:json-key:version-stage:version-id` — `:password::` = lấy key `password`, version hiện tại.

**Task execution role** (không phải task role!) cần quyền đọc:

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["secretsmanager:GetSecretValue"],
      "Resource": "arn:aws:secretsmanager:ap-northeast-1:123456789012:secret:demo/prd/*"
    },
    {
      "Effect": "Allow",
      "Action": ["ssm:GetParameters"],
      "Resource": "arn:aws:ssm:ap-northeast-1:123456789012:parameter/demo/prd/*"
    },
    {
      "Effect": "Allow",
      "Action": ["kms:Decrypt"],
      "Resource": "arn:aws:kms:ap-northeast-1:123456789012:key/<cmk-id>"
    }
  ]
}
```

(`kms:Decrypt` chỉ cần khi dùng CMK; với key AWS managed thì không.)

> ⚠️ **Cảnh báo:** ECS chỉ đọc secret **lúc task khởi động**. Sau khi rotate, task đang chạy vẫn giữ giá trị cũ → cần `aws ecs update-service --force-new-deployment` hoặc app tự đọc secret qua SDK có cache.

| Role | Ai dùng | Ví dụ quyền |
|---|---|---|
| **Task execution role** | ECS agent, *trước khi* container chạy | Pull ECR, ghi CloudWatch Logs, đọc secret để inject |
| **Task role** | Code trong container *khi chạy* | Đọc S3, gửi SQS, gọi `GetSecretValue` từ SDK |

### 4. EC2 và Lambda

**EC2** — instance role có quyền đọc, app đọc qua SDK hoặc script khởi động:

```bash
DB_PASSWORD=$(aws secretsmanager get-secret-value --secret-id demo/prd/db \
  --query SecretString --output text | jq -r .password)
```

**Lambda** — đọc qua SDK và cache ngoài handler, hoặc dùng **AWS Parameters and Secrets Lambda Extension** (cache cục bộ, gọi qua `http://localhost:2773`):

```javascript
import { SecretsManagerClient, GetSecretValueCommand } from "@aws-sdk/client-secrets-manager";
const sm = new SecretsManagerClient({});
let cached; // tồn tại giữa các lần gọi trên cùng execution environment

async function getDbSecret() {
  if (!cached) {
    const out = await sm.send(new GetSecretValueCommand({ SecretId: "demo/prd/db" }));
    cached = JSON.parse(out.SecretString);
  }
  return cached;
}

export const handler = async () => {
  const { username } = await getDbSecret();
  return { ok: true, user: username };
};
```

### 5. Rotation

```mermaid
sequenceDiagram
    participant SM as Secrets Manager
    participant L as Rotation Lambda
    participant DB as RDS
    SM->>L: createSecret: tạo mật khẩu mới → AWSPENDING
    SM->>L: setSecret: ALTER USER ... PASSWORD trên DB
    L->>DB: đổi mật khẩu
    SM->>L: testSecret: đăng nhập thử bằng AWSPENDING
    SM->>L: finishSecret: chuyển AWSPENDING → AWSCURRENT
```

Bật rotation cho secret RDS do bạn tạo:

```bash
aws secretsmanager rotate-secret --secret-id demo/prd/db \
  --rotation-rules '{"ScheduleExpression":"rate(30 days)"}' \
  --rotation-lambda-arn arn:aws:lambda:ap-northeast-1:123456789012:function:SecretsManagerRDSPostgreSQLRotationSingleUser
```

Hai chiến lược: **single user** (đổi mật khẩu của chính user đó — có khoảnh khắc ngắn kết nối cũ lỗi) và **alternating users** (2 user luân phiên — không gián đoạn, cần user admin để đổi).

## Kiểm tra kết quả

```bash
# Container có biến đúng chưa (cần ECS Exec, chương 6.6)
aws ecs execute-command --cluster demo-prd-cluster --task <task-id> --container web \
  --interactive --command "printenv DB_USER"

# Ai đã đọc secret (CloudTrail)
aws cloudtrail lookup-events \
  --lookup-attributes AttributeKey=EventName,AttributeValue=GetSecretValue --max-results 5
```

Nếu task không khởi động được, xem **Stopped reason**: `ResourceInitializationError: unable to pull secrets or registry auth` → kiểm tra quyền execution role, ARN secret, và đường mạng tới Secrets Manager (NAT Gateway hoặc VPC endpoint `secretsmanager` / `ssm`).

## Dọn dẹp tài nguyên

```bash
# Secrets Manager xoá có thời gian chờ 7–30 ngày (có thể khôi phục; tên secret bị giữ trong thời gian này)
aws secretsmanager delete-secret --secret-id demo/prd/db --recovery-window-in-days 7
# Xoá ngay (lab)
aws secretsmanager delete-secret --secret-id demo/prd/db --force-delete-without-recovery

aws ssm delete-parameters --names /demo/prd/web/APP_ENV /demo/prd/web/SENTRY_DSN
```

## Ghi nhớ cho kỳ thi

- "Rotate mật khẩu DB tự động" → **Secrets Manager**. "Lưu cấu hình, rẻ/miễn phí" → **Parameter Store**.
- ECS inject secret qua `secrets` + **task execution role**; Lambda đọc qua SDK/extension; EC2 qua instance role.
- Parameter Store có thể **tham chiếu** secret Secrets Manager: `/aws/reference/secretsmanager/<secret-name>`.
- Parameter công khai của AWS: `/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64` — lấy AMI mới nhất.
- CloudFormation dynamic reference: `{{resolve:secretsmanager:demo/prd/db:SecretString:password}}`, `{{resolve:ssm-secure:/demo/prd/x}}`.
- Không bao giờ để secret trong: code, Docker image, `environment` của task definition, user data, Git.

## Câu hỏi ôn tập

**1.** Công ty yêu cầu mật khẩu RDS đổi mỗi 30 ngày, không sửa code ứng dụng. Giải pháp?

<details><summary>Đáp án</summary>

Lưu thông tin đăng nhập trong **Secrets Manager**, bật rotation (hoặc dùng `manage_master_user_password` của RDS); ứng dụng luôn lấy secret qua SDK (có cache ngắn) thay vì cấu hình cứng.
</details>

**2.** ECS task fail với `unable to pull secrets`. Task role đã có `secretsmanager:GetSecretValue`. Thiếu gì?

<details><summary>Đáp án</summary>

Quyền phải nằm ở **task execution role** (ECS agent đọc secret trước khi container chạy). Ngoài ra kiểm tra task trong private subnet có đường tới Secrets Manager (NAT hoặc VPC interface endpoint).
</details>

**3.** Cần lưu 200 cấu hình không nhạy cảm cho nhiều môi trường, chi phí thấp nhất. Chọn gì?

<details><summary>Đáp án</summary>

**SSM Parameter Store Standard** (miễn phí), tổ chức theo path `/app/env/key`, đọc bằng `GetParametersByPath`.
</details>

**4.** Ứng dụng ở region DR cần cùng secret với region chính. Cách đơn giản nhất?

<details><summary>Đáp án</summary>

Bật **replica secret** của Secrets Manager sang region DR — secret được đồng bộ (kể cả sau rotation).
</details>
