# Systems Manager (SSM) thay cho SSH

> **Mục tiêu:**
> - Vào shell của EC2 bằng **Session Manager**: không mở cổng 22, không key pair, có audit log
> - Chạy lệnh hàng loạt bằng **Run Command**, lưu cấu hình bằng **Parameter Store**
> - Vá OS tự động bằng **Patch Manager**
> - **Port forwarding** từ máy bạn tới RDS trong private subnet
>
> **Liên quan chứng chỉ:** SOA (rất nhiều câu), SAA, DOP
> **Chi phí lab:** Session Manager, Run Command, Parameter Store Standard: **miễn phí**. Chỉ trả tiền EC2/RDS.

## Khái niệm

**AWS Systems Manager (SSM)** là bộ công cụ quản lý server (EC2 và cả máy on-premises). Mỗi máy chạy **SSM Agent** (cài sẵn trên Amazon Linux 2023, Ubuntu, Windows AMI chính thức), agent này **chủ động kết nối ra ngoài** tới endpoint SSM bằng HTTPS 443 — vì vậy không cần mở bất kỳ cổng inbound nào.

Điều kiện để instance thành **managed node**:

1. SSM Agent đang chạy.
2. Instance có IAM role chứa **`AmazonSSMManagedInstanceCore`** (hoặc bật *Default Host Management Configuration* cho cả account).
3. Instance đi được tới endpoint `ssm`, `ssmmessages`, `ec2messages` qua Internet (IGW/NAT) **hoặc** qua **VPC Interface Endpoints**.

| Tính năng | Dùng để | Thay cho |
|---|---|---|
| **Session Manager** | Shell / port forwarding qua trình duyệt hoặc CLI | SSH, bastion host |
| **Run Command** | Chạy lệnh/script trên nhiều máy cùng lúc theo tag | Ansible ad-hoc, SSH vòng lặp |
| **Parameter Store** | Lưu cấu hình & secret (SecureString mã hoá KMS) | File `.env` trên server |
| **Patch Manager** | Quét & cài bản vá OS theo lịch | `dnf update` thủ công |
| **State Manager** | Giữ cấu hình mong muốn (cài agent, config) định kỳ | Cron cài đặt |
| **Automation** | Runbook nhiều bước (tạo AMI, restart, khắc phục sự cố) | Script nội bộ |
| **Inventory / Fleet Manager** | Liệt kê phần mềm, xem file, log, user trên máy | Đăng nhập kiểm tra từng máy |
| **Maintenance Windows** | Khung giờ cho phép chạy tác vụ (patch, script) | Lịch bảo trì thủ công |

## Sơ đồ

```mermaid
flowchart LR
    DEV([Bạn<br/>aws ssm start-session<br/>hoặc Console]) -->|HTTPS + IAM auth| SSM["AWS Systems Manager<br/>(regional endpoint)"]
    subgraph VPC["VPC"]
        subgraph PRIV["Private subnet (không public IP, SG không inbound)"]
            EC2["EC2<br/>SSM Agent<br/>Role: AmazonSSMManagedInstanceCore"]
        end
        VPCE["VPC Endpoints<br/>ssm · ssmmessages · ec2messages<br/>(hoặc NAT Gateway)"]
        RDS[("RDS MySQL<br/>private")]
    end
    EC2 -->|outbound 443| VPCE --> SSM
    SSM -->|S3 / CloudWatch Logs| LOG[("Session logs<br/>audit")]
    CT["CloudTrail<br/>StartSession: ai, lúc nào"] -.- SSM
    EC2 -.port forward 3306.-> RDS
```

So với bastion host truyền thống:

| Tiêu chí | Bastion + SSH | Session Manager |
|---|---|---|
| Cổng inbound | 22 mở trên bastion | **Không** |
| Quản lý key | Phân phối `.pem`, khó thu hồi | **IAM** — gỡ quyền là mất truy cập ngay |
| Audit | Tự cấu hình | CloudTrail (ai mở session) + log nội dung lên S3/CloudWatch |
| Chi phí | Thêm 1 instance chạy 24/7 | Miễn phí |
| MFA / SSO | Khó | Theo IAM Identity Center / MFA |

## Thực hành

### Bước 1 — Gắn IAM role cho instance

Nếu đã tạo `demo-ec2-role` ở [chương Launch Template](03-ami-launch-template.md) thì dùng lại.

**Console:** EC2 → chọn instance → *Actions* → *Security* → **Modify IAM role** → chọn `demo-ec2-role` → *Update IAM role*.

```bash
aws ec2 associate-iam-instance-profile --instance-id i-0123456789abcdef0 \
  --iam-instance-profile Name=demo-ec2-role
```

Sau 1–3 phút, kiểm tra instance đã thành managed node:

```bash
aws ssm describe-instance-information \
  --query 'InstanceInformationList[].[InstanceId,PingStatus,PlatformName,AgentVersion]' --output table
```

`PingStatus` = `Online` là được. Nếu không thấy, khởi động lại agent: `sudo systemctl restart amazon-ssm-agent` (hoặc reboot instance).

> 💡 **Mẹo:** Bật **Default Host Management Configuration** (Systems Manager → *Fleet Manager* → *Account management* → *Configure Default Host Management Configuration*) để mọi EC2 trong region tự thành managed node mà không cần gắn role từng máy.

### Bước 2 — Mở session

**Console:** EC2 → chọn instance → **Connect** → tab **Session Manager** → **Connect**. Hoặc Systems Manager → *Session Manager* → *Start session*.

**CLI** cần cài thêm **Session Manager plugin**:

```bash
# macOS
brew install --cask session-manager-plugin
session-manager-plugin --version

aws ssm start-session --target i-0123456789abcdef0
# Bạn vào shell với user "ssm-user" (có sudo)
sudo -i
```

Tiện hơn: dùng SSH **qua** Session Manager (vẫn không mở cổng 22, dùng được `scp`, VS Code Remote-SSH):

```bash
# ~/.ssh/config
Host i-* mi-*
    User ec2-user
    IdentityFile ~/.ssh/demo-key.pem
    ProxyCommand sh -c "aws ssm start-session --target %h --document-name AWS-StartSSHSession --parameters 'portNumber=%p'"
```

```bash
ssh i-0123456789abcdef0
scp ./file.txt i-0123456789abcdef0:/tmp/
```

### Bước 3 — Ghi log session (audit)

Systems Manager → *Session Manager* → tab **Preferences** → *Edit*:

- ✅ **CloudWatch logging** → log group `/ssm/sessions` (✅ *Enforce encryption* nếu log group có KMS)
- ✅ **S3 logging** (tuỳ chọn)
- **Linux shell profile**: `cd ~ && bash` (mặc định là `sh`)
- **Idle session timeout**: 20 phút

Role của instance cần thêm quyền ghi log (`logs:CreateLogStream`, `logs:PutLogEvents`… — policy `CloudWatchAgentServerPolicy` đủ dùng cho lab).

### Bước 4 — Run Command

Chạy lệnh trên **mọi** instance có tag `Name=demo-web-asg`:

**Console:** Systems Manager → *Node Tools* → **Run Command** → *Run command* → document **AWS-RunShellScript** → Commands: `systemctl status demo-web --no-pager` → *Targets*: *Specify instance tags* `Name : demo-web-asg` → (tuỳ chọn) *Output options* ghi ra S3/CloudWatch → **Run**.

```bash
CMD_ID=$(aws ssm send-command \
  --document-name AWS-RunShellScript \
  --targets Key=tag:Name,Values=demo-web-asg \
  --parameters 'commands=["systemctl is-active demo-web","curl -s localhost/health"]' \
  --comment "health check" \
  --max-concurrency 50% --max-errors 1 \
  --query Command.CommandId --output text)

aws ssm list-command-invocations --command-id $CMD_ID --details \
  --query 'CommandInvocations[].[InstanceId,Status,CommandPlugins[0].Output]' --output text
```

`--max-concurrency` và `--max-errors` giúp chạy cuốn chiếu và dừng sớm nếu lỗi — kiểu rolling cho thao tác vận hành.

### Bước 5 — Parameter Store

```bash
# Cấu hình thường
aws ssm put-parameter --name /demo/web/APP_ENV --type String --value prd

# Secret (mã hoá bằng KMS key aws/ssm hoặc CMK)
aws ssm put-parameter --name /demo/web/DB_PASSWORD --type SecureString --value 'S3cr3t!'

# Đọc theo cây thư mục
aws ssm get-parameters-by-path --path /demo/web --with-decryption \
  --query 'Parameters[].[Name,Value]' --output table
```

Trên EC2 (role cần `ssm:GetParametersByPath` và `kms:Decrypt`), sinh file env cho systemd lúc boot:

```bash
aws ssm get-parameters-by-path --path /demo/web --with-decryption \
  --query 'Parameters[].[Name,Value]' --output text \
  | awk '{n=$1; sub(".*/","",n); print n"="$2}' | sudo tee /etc/demo-web.env > /dev/null
sudo chmod 600 /etc/demo-web.env
# rồi trong demo-web.service: EnvironmentFile=/etc/demo-web.env
```

| | Parameter Store Standard | Parameter Store Advanced | Secrets Manager |
|---|---|---|---|
| Giá | Miễn phí | 0.05 USD/param/tháng | 0.40 USD/secret/tháng |
| Kích thước | 4 KB | 8 KB | 64 KB |
| Tự xoay vòng (rotation) | Không | Không (có policy hết hạn) | **Có** (Lambda, sẵn cho RDS) |
| Dùng khi | Config, secret đơn giản | Nhiều param, cần TTL | Mật khẩu DB cần rotation, chia sẻ cross-account |

So sánh chi tiết ở [Secrets Manager & Parameter Store](../09-van-hanh-bao-mat/02-secrets.md). Cách tổ chức cấu hình theo môi trường, cho systemd tự lấy config mới mỗi lần restart, và inject vào ECS: xem [Quản lý cấu hình & biến môi trường](../09-van-hanh-bao-mat/06-cau-hinh-moi-truong.md).

### Bước 6 — Patch Manager

**Console:** Systems Manager → *Node Tools* → **Patch Manager** → **Create patch policy** (Quick Setup)

- Configuration name: `demo-patch`
- Scanning: **Scan** hằng ngày · Installation: **Scan and install** Chủ nhật 03:00
- Patch baseline: *Use recommended defaults* (AL2023: Security + Bugfix, approve sau 7 ngày)
- Targets: *Specify node tags* `Patch Group : demo` (hoặc toàn bộ region)
- Reboot: *Reboot if needed*

Hoặc chạy ngay bằng Run Command:

```bash
aws ssm send-command --document-name AWS-RunPatchBaseline \
  --targets Key=tag:Name,Values=demo-web-asg \
  --parameters 'Operation=Scan'          # đổi thành Install để cài

aws ssm describe-instance-patch-states --instance-ids i-0123456789abcdef0 \
  --query 'InstancePatchStates[].[InstanceId,InstalledCount,MissingCount,FailedCount]'
```

> 💡 **Mẹo:** Với ASG, cách "immutable" tốt hơn là **bake AMI đã vá** (EC2 Image Builder) rồi Instance Refresh, thay vì vá tại chỗ từng máy.

### Bước 7 — Port forwarding tới RDS trong private subnet

Bạn muốn dùng MySQL Workbench / TablePlus trên máy mình kết nối tới RDS không public. Dùng một EC2 bất kỳ trong cùng VPC (đã là managed node) làm điểm trung chuyển:

```bash
aws ssm start-session \
  --target i-0123456789abcdef0 \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters '{"host":["demo-db.abc123xyz.ap-northeast-1.rds.amazonaws.com"],"portNumber":["3306"],"localPortNumber":["13306"]}'
```

```bash
# Ở terminal khác
mysql -h 127.0.0.1 -P 13306 -u admin -p
```

Yêu cầu: SG của RDS cho phép 3306 **từ SG của EC2** trung chuyển. Không cần bastion, không mở cổng nào ra Internet.

Port forward tới chính instance (ví dụ xem app ở port 3000 không qua Nginx):

```bash
aws ssm start-session --target i-0123456789abcdef0 \
  --document-name AWS-StartPortForwardingSession \
  --parameters '{"portNumber":["3000"],"localPortNumber":["8080"]}'
# mở http://localhost:8080
```

### Instance trong private subnet không có NAT: VPC Endpoints

Tạo 3 **Interface Endpoint** (VPC → *Endpoints* → *Create endpoint*): `com.amazonaws.ap-northeast-1.ssm`, `...ssmmessages`, `...ec2messages`. Chọn private subnet, SG endpoint cho phép **443 từ CIDR của VPC**, bật **Private DNS**.

```hcl
locals {
  ssm_endpoints = ["ssm", "ssmmessages", "ec2messages"]
}

resource "aws_vpc_endpoint" "ssm" {
  for_each            = toset(local.ssm_endpoints)
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.ap-northeast-1.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpce.id]
  private_dns_enabled = true
}
```

> ⚠️ **Cảnh báo:** Mỗi interface endpoint ~0.014 USD/giờ/AZ (~10 USD/tháng/AZ). 3 endpoint × 2 AZ ≈ 60 USD/tháng — vẫn rẻ hơn NAT Gateway nếu chỉ cần SSM, nhưng nhớ xoá sau lab.

### Terraform: IAM role cho SSM

```hcl
resource "aws_iam_role" "ec2" {
  name = "demo-ec2-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  name = "demo-ec2-role"
  role = aws_iam_role.ec2.name
}
```

## Kiểm tra kết quả

- `aws ssm describe-instance-information` → instance `Online`.
- Xoá rule SSH 22 khỏi Security Group → vẫn `aws ssm start-session` được.
- CloudTrail → *Event history* → lọc `Event name = StartSession` → thấy user nào mở session.
- CloudWatch Logs `/ssm/sessions` → thấy toàn bộ lệnh đã gõ.

## Dọn dẹp tài nguyên

```bash
aws ssm delete-parameters --names /demo/web/APP_ENV /demo/web/DB_PASSWORD
aws ec2 describe-vpc-endpoints --filters Name=tag:Name,Values=demo-* --query 'VpcEndpoints[].VpcEndpointId'
aws ec2 delete-vpc-endpoints --vpc-endpoint-ids <vpce-ids>
aws logs delete-log-group --log-group-name /ssm/sessions
# Patch policy: Systems Manager → Quick Setup → chọn configuration → Delete
```

## Ghi nhớ cho kỳ thi

- 📝 Session Manager cần: **SSM Agent + IAM role `AmazonSSMManagedInstanceCore` + kết nối ra endpoint** (IGW/NAT hoặc VPC endpoints `ssm`, `ssmmessages`, `ec2messages`).
- 📝 Instance không hiện trong Fleet Manager → kiểm tra role, agent, route ra Internet/endpoint, SG outbound 443.
- 📝 "Truy cập an toàn, không mở port, có audit" → **Session Manager**, không phải bastion.
- 📝 Run Command: chạy theo tag, `max-concurrency`, `max-errors`, output ra S3/CloudWatch, sự kiện qua EventBridge.
- 📝 Parameter Store vs Secrets Manager: cần **rotation tự động** → Secrets Manager.
- 📝 Patch Manager: **patch baseline**, **patch group** (tag), chạy trong **maintenance window**, document `AWS-RunPatchBaseline`.
- 📝 Cấu hình liên tục, sửa drift → **State Manager**; quy trình nhiều bước → **Automation runbook** (ví dụ `AWS-RestartEC2Instance`, `AWS-CreateImage`).

## Câu hỏi ôn tập

**1.** Công ty yêu cầu bỏ hết bastion host, không mở cổng 22, nhưng admin vẫn phải vào shell của EC2 trong private subnet (không có NAT). Thiết kế?

<details><summary>Đáp án</summary>

Gắn role `AmazonSSMManagedInstanceCore` cho EC2, tạo VPC **interface endpoints** `ssm`, `ssmmessages`, `ec2messages` (Private DNS bật, SG cho 443 từ VPC), admin dùng **Session Manager**. Bật ghi log session vào CloudWatch Logs/S3, kiểm soát quyền bằng IAM (`ssm:StartSession` theo tag).
</details>

**2.** Instance mới không xuất hiện trong danh sách managed node dù đã cài agent. Ba nguyên nhân phổ biến?

<details><summary>Đáp án</summary>

(1) Không có IAM instance profile hoặc role thiếu `AmazonSSMManagedInstanceCore`; (2) instance không đi ra được endpoint SSM (private subnet không NAT, thiếu VPC endpoint, SG/NACL chặn outbound 443); (3) SSM Agent không chạy/phiên bản quá cũ.
</details>

**3.** Cần cài bản vá bảo mật cho 200 instance vào 2 giờ sáng Chủ nhật, không quá 10% máy cùng lúc. Dùng gì?

<details><summary>Đáp án</summary>

**Patch Manager** với patch baseline phù hợp, gom máy bằng tag *Patch Group*, đăng ký task `AWS-RunPatchBaseline` (Operation=Install) vào **Maintenance Window** 02:00 Chủ nhật, đặt `max-concurrency = 10%` và `max-errors`.
</details>

**4.** Developer cần kết nối MySQL client trên laptop tới RDS private để debug mà không public RDS. Cách nào an toàn nhất?

<details><summary>Đáp án</summary>

**Session Manager port forwarding** với document `AWS-StartPortForwardingSessionToRemoteHost` qua một EC2 managed node trong VPC; SG của RDS chỉ cho 3306 từ SG của EC2 đó. Không cần bastion, không mở cổng ra Internet, quyền kiểm soát qua IAM.
</details>
