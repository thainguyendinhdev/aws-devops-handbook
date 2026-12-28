# AWS CLI & SDK

> **Mục tiêu:**
> - Cài AWS CLI v2 trên macOS / Linux / Windows
> - Cấu hình credential bằng SSO (khuyến nghị) hoặc access key, dùng nhiều profile
> - Hiểu thứ tự CLI/SDK tìm credential (credential provider chain)
> - Lọc output bằng `--query` (JMESPath), gọi AWS từ code Node.js và Python
>
> **Liên quan chứng chỉ:** DVA (nặng), SOA, DOP
> **Chi phí lab:** 0 USD

## Khái niệm

Mọi thao tác trên Console đều là lời gọi **API HTTPS** tới endpoint của dịch vụ (ví dụ `ec2.ap-northeast-1.amazonaws.com`), được ký bằng **Signature Version 4 (SigV4)**. AWS CLI và SDK chỉ là lớp bọc giúp bạn ký và gửi request.

| Công cụ | Dùng khi |
|---|---|
| **AWS CLI v2** | Script, thao tác nhanh, CI/CD |
| **AWS SDK** (JS v3, boto3, Go v2, Java v2, PHP…) | Code ứng dụng |
| **CloudShell** | Terminal trên trình duyệt, đã có sẵn CLI + credential của user Console, 1 GB lưu trữ/region, miễn phí |
| **Terraform / CDK / CloudFormation** | Quản lý hạ tầng có trạng thái (xem [Phần VII](../07-terraform/01-gioi-thieu.md)) |

### Thứ tự tìm credential (CLI v2)

```mermaid
flowchart TD
    A[1. Tham số dòng lệnh<br/>--profile, --region] --> B[2. Biến môi trường<br/>AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY / AWS_SESSION_TOKEN<br/>AWS_PROFILE]
    B --> C[3. Assume role / Web identity<br/>role_arn, AWS_WEB_IDENTITY_TOKEN_FILE]
    C --> D[4. IAM Identity Center<br/>sso_session trong ~/.aws/config]
    D --> E[5. ~/.aws/credentials]
    E --> F[6. ~/.aws/config<br/>credential_process ...]
    F --> G[7. Container credentials<br/>ECS task role]
    G --> H[8. EC2 instance profile<br/>IMDS]
    H --> X[Không tìm thấy → lỗi<br/>Unable to locate credentials]
```

> 📝 **Thi (DVA):** Biến môi trường **ưu tiên hơn** file `~/.aws/credentials`. Khi dev quên `unset AWS_ACCESS_KEY_ID` trên máy, CLI sẽ dùng nhầm key đó dù đã chọn profile qua file. Trên EC2/ECS không nên có key trong env — để SDK tự lấy từ role.

## Thực hành

### Cài đặt

**macOS:**

```bash
curl "https://awscli.amazonaws.com/AWSCLIV2.pkg" -o AWSCLIV2.pkg
sudo installer -pkg AWSCLIV2.pkg -target /
# hoặc: brew install awscli
aws --version   # aws-cli/2.x.x Python/3.x Darwin/...
```

**Linux (x86_64):**

```bash
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o awscliv2.zip
unzip -q awscliv2.zip
sudo ./aws/install            # thêm --update nếu đã cài trước đó
# ARM (Graviton): thay x86_64 bằng aarch64
```

**Windows:** tải và chạy <https://awscli.amazonaws.com/AWSCLIV2.msi>, hoặc `winget install -e --id Amazon.AWSCLI`. Khuyến nghị dùng trong **WSL2** để chạy được các script bash trong sách.

**Amazon Linux 2023**: CLI v2 đã cài sẵn.

Bật auto-complete (bash/zsh):

```bash
# zsh
echo "autoload bashcompinit && bashcompinit" >> ~/.zshrc
echo "complete -C '$(which aws_completer)' aws" >> ~/.zshrc
# bash
echo "complete -C '$(which aws_completer)' aws" >> ~/.bashrc
```

### Cách 1 — `aws configure sso` (khuyến nghị)

Cần đã bật IAM Identity Center ([chương Tài khoản](01-tai-khoan.md#cách-a--iam-identity-center)).

```bash
aws configure sso
# SSO session name (Recommended): my-sso
# SSO start URL [None]: https://d-xxxxxxxxxx.awsapps.com/start
# SSO region [None]: ap-northeast-1
# SSO registration scopes [sso:account:access]:   (Enter)
# → Trình duyệt mở ra, đăng nhập + Allow
# There are N AWS accounts available to you. → chọn account
# Using the role name "AdministratorAccess"
# CLI default client Region [None]: ap-northeast-1
# CLI default output format [None]: json
# CLI profile name [AdministratorAccess-123456789012]: learn
```

File `~/.aws/config` sinh ra:

```ini
[profile learn]
sso_session = my-sso
sso_account_id = 123456789012
sso_role_name = AdministratorAccess
region = ap-northeast-1
output = json

[sso-session my-sso]
sso_start_url = https://d-xxxxxxxxxx.awsapps.com/start
sso_region = ap-northeast-1
sso_registration_scopes = sso:account:access
```

Dùng hằng ngày:

```bash
aws sso login --profile learn        # mỗi khi token hết hạn
export AWS_PROFILE=learn             # để khỏi gõ --profile
aws sts get-caller-identity
aws sso logout
```

### Cách 2 — Access key (IAM user)

IAM → Users → chọn user → **Security credentials** → **Create access key** → use case *Command Line Interface (CLI)* → tick xác nhận → Create → tải `.csv` (chỉ hiển thị **một lần**).

```bash
aws configure --profile lab
# AWS Access Key ID [None]: AKIA................
# AWS Secret Access Key [None]: ........................................
# Default region name [None]: ap-northeast-1
# Default output format [None]: json
```

Sinh ra hai file:

```ini
# ~/.aws/credentials
[lab]
aws_access_key_id = AKIA................
aws_secret_access_key = ........................................

# ~/.aws/config
[profile lab]
region = ap-northeast-1
output = json
```

> ⚠️ **Cảnh báo:** Xoay (rotate) access key định kỳ ≤ 90 ngày; xoá key không dùng. Trong repo, thêm `.env`, `*.csv` chứa key vào `.gitignore` và cài [git-secrets](https://github.com/awslabs/git-secrets) hoặc `gitleaks` để chặn commit lỡ tay.

### Biến môi trường hay dùng

| Biến | Ý nghĩa |
|---|---|
| `AWS_PROFILE` | Profile mặc định |
| `AWS_REGION` / `AWS_DEFAULT_REGION` | Region (SDK đọc `AWS_REGION`, CLI đọc cả hai) |
| `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Credential trực tiếp |
| `AWS_PAGER=""` | Tắt pager `less` khi in output dài (hữu ích trong script) |
| `AWS_CONFIG_FILE`, `AWS_SHARED_CREDENTIALS_FILE` | Đổi đường dẫn file cấu hình |

### Cú pháp lệnh và output

```bash
aws <service> <operation> [--tham-số] [--query ...] [--output json|yaml|text|table] [--profile ...] [--region ...]

aws ec2 describe-regions --output table
aws ec2 describe-instances help        # tài liệu đầy đủ, hoặc: aws ec2 describe-instances --generate-cli-skeleton
aws s3 ls s3://my-bucket --recursive --human-readable --summarize
```

### Lọc output bằng `--query` (JMESPath)

`--query` lọc **phía client** sau khi nhận response; `--filters` (nếu API hỗ trợ) lọc **phía server** — nhanh hơn với dữ liệu lớn.

```bash
# Danh sách instance đang chạy: ID, type, private IP, tag Name
aws ec2 describe-instances \
  --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].{ID:InstanceId,Type:InstanceType,IP:PrivateIpAddress,Name:Tags[?Key==`Name`]|[0].Value}' \
  --output table

# Lấy một giá trị duy nhất để dùng trong script
VPC_ID=$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true \
  --query 'Vpcs[0].VpcId' --output text)

# AMI Amazon Linux 2023 mới nhất (qua SSM public parameter — cách chuẩn)
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query 'Parameter.Value' --output text)

# Sắp xếp và lấy phần tử cuối: snapshot mới nhất của tôi
aws ec2 describe-snapshots --owner-ids self \
  --query 'sort_by(Snapshots,&StartTime)[-1].{ID:SnapshotId,Time:StartTime}'

# Đếm
aws s3api list-buckets --query 'length(Buckets)'

# Lọc theo điều kiện chuỗi
aws lambda list-functions --query "Functions[?starts_with(FunctionName,'demo-')].FunctionName"
```

| Biểu thức JMESPath | Ý nghĩa |
|---|---|
| `a.b` | Truy cập field |
| `list[]` | Làm phẳng mảng |
| `list[0]`, `list[-1]` | Phần tử đầu / cuối |
| `list[?State=='running']` | Lọc (dùng `` ` `` cho literal: ``[?Key==`Name`]``) |
| `{A:x,B:y}` | Đổi tên/chọn field |
| `sort_by(list,&Field)`, `length()`, `contains()`, `starts_with()` | Hàm |

### Một số mẹo CLI

```bash
# Chờ đến khi tài nguyên sẵn sàng
aws ec2 wait instance-running --instance-ids i-0123456789abcdef0
aws rds wait db-instance-available --db-instance-identifier demo-db

# Phân trang: CLI tự gom hết trang; giới hạn bằng --max-items
aws s3api list-objects-v2 --bucket demo-bucket --max-items 100

# Chạy thử quyền mà không tạo tài nguyên (chỉ EC2 và vài API hỗ trợ)
aws ec2 run-instances --dry-run --image-id "$AMI_ID" --instance-type t3.micro
# → "Request would have succeeded, but DryRun flag is set." = có quyền

# Debug request/response chi tiết
aws s3 ls --debug 2>&1 | less

# Alias: ~/.aws/cli/alias
mkdir -p ~/.aws/cli && cat >> ~/.aws/cli/alias <<'EOF'
[toplevel]
whoami = sts get-caller-identity
EOF
aws whoami
```

### SDK — Node.js (AWS SDK for JavaScript v3)

```bash
mkdir sdk-demo && cd sdk-demo && npm init -y
npm install @aws-sdk/client-s3 @aws-sdk/client-sts
```

```javascript
// index.mjs
import { STSClient, GetCallerIdentityCommand } from "@aws-sdk/client-sts";
import { S3Client, ListBucketsCommand, PutObjectCommand } from "@aws-sdk/client-s3";

// Không truyền credential: SDK tự dùng credential provider chain
const region = process.env.AWS_REGION ?? "ap-northeast-1";
const sts = new STSClient({ region });
const s3 = new S3Client({ region });

const me = await sts.send(new GetCallerIdentityCommand({}));
console.log("Đang chạy với:", me.Arn);

const { Buckets = [] } = await s3.send(new ListBucketsCommand({}));
Buckets.forEach((b) => console.log("-", b.Name));

if (process.env.BUCKET) {
  await s3.send(new PutObjectCommand({
    Bucket: process.env.BUCKET,
    Key: "hello.txt",
    Body: "Xin chào từ SDK v3",
    ContentType: "text/plain; charset=utf-8",
  }));
  console.log("Đã upload hello.txt");
}
```

```bash
AWS_PROFILE=learn node index.mjs
```

### SDK — Python (boto3)

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install boto3
```

```python
# main.py
import os
import boto3
from botocore.exceptions import ClientError

session = boto3.Session(profile_name=os.getenv("AWS_PROFILE"),
                        region_name=os.getenv("AWS_REGION", "ap-northeast-1"))

print("Identity:", session.client("sts").get_caller_identity()["Arn"])

ec2 = session.client("ec2")
paginator = ec2.get_paginator("describe_instances")   # tự xử lý NextToken
for page in paginator.paginate(Filters=[{"Name": "instance-state-name", "Values": ["running"]}]):
    for r in page["Reservations"]:
        for i in r["Instances"]:
            print(i["InstanceId"], i["InstanceType"], i.get("PrivateIpAddress"))

s3 = session.client("s3")
try:
    url = s3.generate_presigned_url(
        "get_object",
        Params={"Bucket": "demo-assets-123456789012", "Key": "hello.txt"},
        ExpiresIn=300,
    )
    print("Presigned URL (5 phút):", url)
except ClientError as e:
    print("Lỗi:", e.response["Error"]["Code"])
```

> 💡 **Mẹo:** SDK tự **retry** với exponential backoff khi gặp lỗi throttling (`ThrottlingException`, HTTP 429/503). Có thể chỉnh `retryMode: "adaptive"` (JS) hoặc `Config(retries={"mode": "adaptive", "max_attempts": 10})` (boto3).

## Kiểm tra kết quả

```bash
aws configure list                 # profile, region và NGUỒN credential đang dùng
aws configure list-profiles
aws sts get-caller-identity --profile learn
aws ec2 describe-availability-zones --query 'AvailabilityZones[].ZoneName' --output text
# ap-northeast-1a ap-northeast-1c ap-northeast-1d
```

## Dọn dẹp tài nguyên

- Xoá file test trong S3 nếu đã upload: `aws s3 rm s3://<bucket>/hello.txt`.
- Nếu đã tạo access key chỉ để thử: IAM → user → Security credentials → **Deactivate** rồi **Delete**.

## Ghi nhớ cho kỳ thi

- Thứ tự credential: **CLI option → env vars → web identity/assume role → SSO → credentials file → config file → container (ECS) → instance profile (EC2)**.
- **Credential tạm** (STS) gồm 3 phần; thiếu `AWS_SESSION_TOKEN` sẽ lỗi `InvalidClientTokenId`/`SignatureDoesNotMatch`.
- Lỗi `ThrottlingException` → dùng **exponential backoff with jitter** (SDK có sẵn).
- `--dry-run` kiểm tra quyền mà không tạo tài nguyên (EC2).
- Thông báo lỗi bị mã hoá (`Encoded authorization failure message`) → giải bằng `aws sts decode-authorization-message`.
- **Pagination**: API trả `NextToken`; CLI tự phân trang, `--page-size` giảm số item mỗi lần gọi để tránh timeout.
- Endpoint gọi API trong VPC private không có Internet → dùng **VPC interface endpoint** (PrivateLink).

## Câu hỏi ôn tập

**1.** Developer đã cấu hình profile `dev` trong `~/.aws/credentials` nhưng CLI vẫn chạy bằng credential của account khác. Nguyên nhân phổ biến nhất?

<details><summary>Đáp án</summary>

Biến môi trường `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY` đang được set — chúng có độ ưu tiên cao hơn file credentials. Kiểm tra bằng `aws configure list` (cột *Type* = `env`).
</details>

**2.** Ứng dụng chạy trên ECS Fargate dùng SDK, không truyền credential. SDK lấy credential từ đâu?

<details><summary>Đáp án</summary>

Từ **container credentials provider** (endpoint `AWS_CONTAINER_CREDENTIALS_RELATIVE_URI`) — tức **ECS task role**.
</details>

**3.** Script cần lấy duy nhất ID của VPC mặc định để dùng tiếp. Viết lệnh.

<details><summary>Đáp án</summary>

```bash
aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text
```
</details>

**4.** Gọi API liên tục bị `ThrottlingException`. Nên làm gì ở phía code?

<details><summary>Đáp án</summary>

Retry với **exponential backoff + jitter** (bật retry mode `adaptive`/`standard` của SDK); nếu vẫn thiếu, xin tăng quota qua **Service Quotas**.
</details>
