# Tạo tài khoản & bảo mật ban đầu

> **Mục tiêu:**
> - Tạo tài khoản AWS và hiểu Free Tier hiện hành (credit-based từ 07/2025)
> - Khoá chặt root user (MFA, không tạo access key)
> - Tạo danh tính hằng ngày để làm việc (IAM Identity Center hoặc IAM user)
> - Bật cảnh báo chi phí bằng AWS Budgets **trước khi** làm bất kỳ lab nào
>
> **Liên quan chứng chỉ:** CLF, SAA, SOA
> **Chi phí lab:** 0 USD (Budgets: 2 budget đầu tiên miễn phí)

## Khái niệm

### Tài khoản AWS là gì

Một **AWS account** là một "thùng chứa" tài nguyên và đơn vị tính tiền. Mỗi account có:

| Thành phần | Ý nghĩa |
|---|---|
| **Account ID** | Số 12 chữ số, ví dụ `123456789012`. Không phải bí mật tuyệt đối nhưng đừng đăng công khai |
| **Root user** | Đăng nhập bằng email + mật khẩu đã đăng ký. Có toàn quyền, **không thể bị giới hạn bằng IAM policy** |
| **IAM** | Dịch vụ quản lý user/role/policy bên trong account |
| **Billing** | Hoá đơn, phương thức thanh toán, Free Tier |

### Free Tier — thay đổi từ 15/07/2025

AWS đổi mô hình Free Tier cho **tài khoản tạo từ ngày 15/07/2025** (cập nhật: 12/2026):

| | Tài khoản tạo **trước** 15/07/2025 (legacy) | Tài khoản tạo **từ** 15/07/2025 |
|---|---|---|
| Hình thức | "12 tháng miễn phí" theo từng dịch vụ (750 giờ t2/t3.micro, 5 GB S3, 750 giờ RDS db.t3.micro…) | **Credit**: 100 USD khi đăng ký + tối đa 100 USD nữa khi hoàn thành các hoạt động hướng dẫn (tạo EC2, RDS, Lambda, Budgets, dùng Bedrock…) |
| Gói | — | Chọn **Free plan** hoặc **Paid plan** |
| Free plan | — | Tối đa 6 tháng hoặc đến khi hết credit; không bị trừ tiền thẻ; một số dịch vụ đắt bị khoá; hết hạn thì account bị đóng nếu không nâng cấp (có thời gian ân hạn để lấy dữ liệu) |
| Paid plan | — | Credit vẫn được dùng để trừ hoá đơn, hết credit thì tính tiền bình thường; dùng được mọi dịch vụ |
| Always Free | Có | Vẫn có (Lambda 1 triệu request/tháng, DynamoDB 25 GB, CloudWatch 10 metric…) |

> 💡 **Mẹo:** Để học thi chứng chỉ, **Free plan** là an toàn nhất vì không thể bị trừ tiền. Khi cần dịch vụ bị khoá (ví dụ một số instance lớn, Marketplace), nâng cấp lên Paid plan — credit còn lại được giữ.

> ⚠️ **Cảnh báo:** Thông tin Free Tier thay đổi theo thời gian. Luôn kiểm tra lại tại <https://aws.amazon.com/free/> và trong **Billing and Cost Management → Free Tier**.

## Sơ đồ

```mermaid
flowchart TD
    A[Đăng ký account<br/>email + thẻ + SĐT] --> B[Đăng nhập root]
    B --> C[Bật MFA cho root]
    C --> D[Bật Budgets + cảnh báo email]
    D --> E{Danh tính hằng ngày}
    E -->|Khuyến nghị| F[IAM Identity Center<br/>user + permission set]
    E -->|Đơn giản| G[IAM user + MFA<br/>group Admins]
    F --> H[Đăng xuất root<br/>cất mật khẩu + MFA]
    G --> H
    H --> I[Làm lab bằng user thường]
```

## Thực hành

### Bước 1 — Đăng ký tài khoản

1. Vào <https://aws.amazon.com> → **Create an AWS Account**.
2. Nhập **Root user email** (nên dùng email riêng cho AWS, ví dụ `ten+aws@gmail.com`) và **AWS account name** (ví dụ `thai-learning`).
3. Xác minh email bằng mã gửi về, đặt mật khẩu mạnh (≥ 16 ký tự, lưu trong password manager).
4. **Contact information**: chọn *Personal*, điền địa chỉ (tiếng Anh, không dấu).
5. **Billing information**: thẻ Visa/Mastercard/JCB. AWS trừ thử ~1 USD rồi hoàn lại.
6. **Confirm your identity**: SMS hoặc cuộc gọi.
7. **Choose a plan**: *Free plan* (khuyến nghị khi học) hoặc *Paid plan*.
8. Đăng nhập Console bằng **Root user**.

### Bước 2 — Bật MFA cho root

1. Góc trên phải: bấm tên account → **Security credentials**.
2. Mục **Multi-factor authentication (MFA)** → **Assign MFA device**.
3. Device name: `root-mfa`; chọn loại:
   - **Passkey or security key** (YubiKey, Touch ID, passkey của password manager) — khuyến nghị.
   - **Authenticator app** (Google Authenticator, Authy, 1Password).
4. Quét QR, nhập 2 mã liên tiếp → **Add MFA**.

> 📝 **Thi:** Câu hỏi "việc đầu tiên nên làm sau khi tạo account" → **bật MFA cho root** và **không tạo access key cho root**. Có thể gán tối đa 8 MFA device cho root/IAM user.

Kiểm tra root **không có access key**: cùng trang Security credentials, mục **Access keys** phải trống. Nếu có → **Delete**.

### Bước 3 — Bật cảnh báo chi phí (AWS Budgets)

**Console:**

1. Thanh tìm kiếm → **Billing and Cost Management** → **Budgets** → **Create budget**.
2. Chọn **Use a template (simplified)** → **Zero spend budget** (cảnh báo ngay khi có chi phí > 0.01 USD). Email nhận: email của bạn → **Create budget**.
3. Tạo thêm một budget nữa: **Monthly cost budget**, số tiền `10` USD, email nhận cảnh báo. Template này tự tạo ngưỡng 85% (actual), 100% (actual) và 100% (forecasted).

**Bật nhận cảnh báo Free Tier:** Billing and Cost Management → **Billing preferences** → **Alert preferences** → Edit → tick **Receive AWS Free Tier alerts** → nhập email → Save.

**Cho phép IAM user/role xem Billing** (mặc định chỉ root xem được): đăng nhập root → menu account → **Account** → mục **IAM user and role access to Billing information** → Edit → **Activate IAM Access** → Update.

**CLI** (sau khi có CLI ở [chương AWS CLI](03-aws-cli.md)):

```bash
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

cat > budget.json <<'EOF'
{
  "BudgetName": "demo-monthly-10usd",
  "BudgetLimit": { "Amount": "10", "Unit": "USD" },
  "TimeUnit": "MONTHLY",
  "BudgetType": "COST"
}
EOF

cat > notifications.json <<'EOF'
[
  {
    "Notification": {
      "NotificationType": "ACTUAL",
      "ComparisonOperator": "GREATER_THAN",
      "Threshold": 80,
      "ThresholdType": "PERCENTAGE"
    },
    "Subscribers": [{ "SubscriptionType": "EMAIL", "Address": "you@example.com" }]
  },
  {
    "Notification": {
      "NotificationType": "FORECASTED",
      "ComparisonOperator": "GREATER_THAN",
      "Threshold": 100,
      "ThresholdType": "PERCENTAGE"
    },
    "Subscribers": [{ "SubscriptionType": "EMAIL", "Address": "you@example.com" }]
  }
]
EOF

aws budgets create-budget \
  --account-id "$ACCOUNT_ID" \
  --budget file://budget.json \
  --notifications-with-subscribers file://notifications.json
```

**Terraform:**

```hcl
resource "aws_budgets_budget" "monthly" {
  name         = "demo-monthly-10usd"
  budget_type  = "COST"
  limit_amount = "10"
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = ["you@example.com"]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = ["you@example.com"]
  }
}
```

### Bước 4 — Tạo danh tính làm việc hằng ngày

Có hai lựa chọn:

| | **IAM Identity Center** (khuyến nghị) | **IAM user** |
|---|---|---|
| Đăng nhập | Portal riêng `https://d-xxxxxxxxxx.awsapps.com/start` | `https://<account-id>.signin.aws.amazon.com/console` |
| Credential cho CLI | Tạm thời (`aws configure sso`), tự hết hạn | Access key dài hạn — rủi ro lộ key |
| Nhiều account | Một lần đăng nhập vào nhiều account | Mỗi account một user |
| Yêu cầu | Bật AWS Organizations (miễn phí) | Không |
| Phù hợp | Thực tế công ty, học lâu dài | Lab nhanh, demo |

#### Cách A — IAM Identity Center

1. Console → **IAM Identity Center** → **Enable** → chọn **Enable with AWS Organizations** (Console sẽ tạo Organization với account hiện tại làm management account).
2. Chọn region cho Identity Center — chọn `ap-northeast-1` và **giữ cố định** (đổi region phải xoá và tạo lại).
3. **Users** → **Add user**: username `thai`, email của bạn, *Send an email to this user with password setup instructions* → Next → Add user.
4. **Permission sets** → **Create permission set** → **Predefined permission set** → `AdministratorAccess` → Session duration `4 hours` → Create.
5. **AWS accounts** → tick account của bạn → **Assign users or groups** → chọn user `thai` → chọn permission set `AdministratorAccess` → Submit.
6. Mở email, đặt mật khẩu, đăng ký MFA. Lưu lại **AWS access portal URL** (trang Settings / Dashboard).

#### Cách B — IAM user (nhanh)

1. Console → **IAM** → **User groups** → **Create group** → tên `Admins` → gắn policy `AdministratorAccess` → Create.
2. **Users** → **Create user** → `thai-admin` → tick **Provide user access to the AWS Management Console** → *I want to create an IAM user* → mật khẩu tự đặt → bỏ tick *must create new password* → Next.
3. **Add user to group** → `Admins` → Create user.
4. Đăng nhập bằng user mới → **Security credentials** → **Assign MFA device**.
5. Tạo **account alias** để URL đăng nhập dễ nhớ: IAM Dashboard → **Account Alias** → Create → `thai-learning` → URL thành `https://thai-learning.signin.aws.amazon.com/console`.

> ⚠️ **Cảnh báo:** Nếu tạo access key cho IAM user để dùng CLI: **không bao giờ** commit lên Git, không gửi qua chat. Bot quét GitHub tìm key trong vài phút và dùng để đào coin — hoá đơn có thể lên hàng nghìn USD. Ưu tiên `aws configure sso`.

### Bước 5 — Các thiết lập nên bật thêm

| Thiết lập | Ở đâu | Vì sao |
|---|---|---|
| **IAM password policy** | IAM → Account settings → Password policy | Độ dài tối thiểu, ký tự đặc biệt |
| **Alternate contacts** | Account → Alternate contacts | AWS báo sự cố bảo mật/billing đúng người |
| **CloudTrail** | Mặc định có *Event history* 90 ngày, miễn phí | Tra ai đã làm gì (xem [chương bảo mật](../09-van-hanh-bao-mat/04-bao-mat.md)) |
| **Default region** | Góc trên phải Console | Tránh tạo nhầm tài nguyên ở `us-east-1` |
| **Cost Explorer** | Billing → Cost Explorer → Launch | Cần bật một lần, dữ liệu có sau ~24h |

## Kiểm tra kết quả

- [ ] Đăng nhập root yêu cầu MFA.
- [ ] Root không có access key (IAM → Dashboard → *Security recommendations* hiển thị dấu tích xanh).
- [ ] **Budgets** có ít nhất 1 budget, trạng thái *OK*.
- [ ] Đăng nhập được bằng user Identity Center hoặc IAM user; chạy thử:

```bash
aws sts get-caller-identity
# {
#   "UserId": "AROA...:thai",
#   "Account": "123456789012",
#   "Arn": "arn:aws:sts::123456789012:assumed-role/AWSReservedSSO_AdministratorAccess_xxxx/thai"
# }
```

## Dọn dẹp tài nguyên

Chương này không tạo tài nguyên tính phí. **Giữ nguyên** budgets và MFA.

Khi không học nữa và muốn đóng account: xoá hết tài nguyên → đăng nhập root → **Account** → **Close account**. Account vào trạng thái *suspended* 90 ngày (có thể mở lại), sau đó bị xoá vĩnh viễn.

## Ghi nhớ cho kỳ thi

- Root user: chỉ dùng cho các tác vụ **bắt buộc root** — đổi thông tin account, đóng account, đổi support plan, khôi phục quyền IAM khi bị khoá, một số thiết lập billing (thuế), đăng ký GovCloud.
- **MFA cho root** + không có root access key = best practice số 1.
- **AWS Budgets** gửi cảnh báo theo ngưỡng thực tế hoặc dự báo; có **Budget Actions** để tự động áp policy/SCP hoặc dừng EC2/RDS khi vượt ngân sách.
- **CloudWatch Billing Alarm** (cách cũ): metric `EstimatedCharges`, chỉ có ở `us-east-1`.
- **IAM Identity Center** (tên cũ: AWS SSO) là cách khuyến nghị để người dùng truy cập nhiều account.
- Support plans: Basic (miễn phí), Developer, Business, Enterprise On-Ramp, Enterprise. **TAM** (Technical Account Manager) chỉ có ở Enterprise / Enterprise On-Ramp (dạng pool).

## Câu hỏi ôn tập

**1.** Công ty mới tạo AWS account. Hành động nào **quan trọng nhất** để bảo vệ root user?

A. Tạo access key cho root và lưu trong Secrets Manager
B. Bật MFA cho root và dùng IAM identity cho công việc hằng ngày
C. Đổi tên root user
D. Gắn policy `ReadOnlyAccess` vào root

<details><summary>Đáp án</summary>

**B.** Root không thể bị giới hạn bằng IAM policy (D sai), không đổi tên được (C sai), và root không nên có access key (A sai).
</details>

**2.** Bạn muốn nhận email khi chi phí **dự kiến** cuối tháng vượt 50 USD. Dùng dịch vụ nào?

<details><summary>Đáp án</summary>

**AWS Budgets** với notification type `FORECASTED`. CloudWatch Billing Alarm chỉ so sánh với `EstimatedCharges` hiện tại, không dự báo.
</details>

**3.** IAM user không mở được trang Billing dù có `AdministratorAccess`. Nguyên nhân?

<details><summary>Đáp án</summary>

Chưa bật **IAM user and role access to Billing information** — chỉ root bật được trong trang Account.
</details>

**4.** Tác vụ nào **chỉ root** làm được?

A. Tạo VPC · B. Đóng AWS account · C. Tạo IAM role · D. Xem CloudTrail

<details><summary>Đáp án</summary>

**B.** Đóng account (và đổi support plan, đổi email root…) cần root.
</details>
