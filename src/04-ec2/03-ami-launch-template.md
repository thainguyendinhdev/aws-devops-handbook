# AMI, User Data, Launch Template

> **Mục tiêu:**
> - Viết **user data** cài đặt toàn bộ app mẫu tự động khi instance boot
> - Tạo **AMI** tuỳ chỉnh ("golden image") từ instance đã cấu hình
> - Tạo **Launch Template** có version, bắt buộc IMDSv2 — nền móng cho Auto Scaling
>
> **Liên quan chứng chỉ:** SAA, SOA, DOP
> **Chi phí lab:** Free Tier (instance `t3.micro`); AMI = snapshot EBS ~0.05 USD/GB-tháng

## Khái niệm

Ở [lab trước](02-lab-deploy-web-ec2.md) bạn SSH vào cài tay — không lặp lại được, không scale được. Có hai cách để một instance mới "tự biết" phải chạy gì:

| Cách | Cách làm | Thời gian boot | Ưu | Nhược |
|---|---|---|---|---|
| **User data (bootstrap)** | Script chạy lúc boot: cài gói, kéo code, start service | Chậm (1–5 phút) | Luôn lấy bản mới nhất, dễ sửa | Phụ thuộc Internet/repo lúc boot, chậm khi scale gấp |
| **Golden AMI (bake)** | Cài sẵn mọi thứ rồi đóng gói thành AMI | Nhanh (~30 giây) | Scale nhanh, không phụ thuộc bên ngoài | Phải build lại AMI khi có thay đổi (dùng EC2 Image Builder / Packer) |
| **Kết hợp** | AMI cài sẵn runtime (Node, Nginx, agent), user data chỉ kéo config/code | Trung bình | Cân bằng | — |

**Launch Template** là "bản thiết kế" của một instance: AMI, instance type, SG, IAM role, user data, EBS, metadata options, tags… Nó có **version**, và được dùng bởi Auto Scaling Group, EC2 Fleet, Spot Fleet và `run-instances`.

> 📝 **Thi:** *Launch Configuration* là thế hệ cũ, **không còn tạo mới được** (từ 2023–2024), không có version, không hỗ trợ tính năng mới. Đề thi hỏi "best practice" → **Launch Template**.

## Sơ đồ

```mermaid
flowchart LR
    subgraph Build["Giai đoạn build (bake)"]
        B1["Instance gốc<br/>AL2023"] -->|"User data / cài tay<br/>Node, Nginx, app"| B2["Instance đã cấu hình"]
        B2 -->|Create image| AMI[("AMI tuỳ chỉnh<br/>ami-0abc…<br/>(snapshot EBS)")]
    end
    subgraph Run["Giai đoạn chạy"]
        LT["Launch Template<br/>demo-web-lt<br/>v1, v2, v3…"]
        AMI --> LT
        LT --> I1["EC2 #1"]
        LT --> I2["EC2 #2"]
        LT --> ASG["Auto Scaling Group"]
    end
```

### User data chạy khi nào?

```mermaid
sequenceDiagram
    participant EC2 as EC2 boot
    participant CI as cloud-init
    participant IMDS as IMDS
    participant S as Script user data
    EC2->>CI: Khởi động OS
    CI->>IMDS: Lấy user data (base64)
    IMDS-->>CI: #!/bin/bash ...
    CI->>S: Chạy bằng root (chỉ lần boot đầu)
    S-->>CI: Ghi log /var/log/cloud-init-output.log
```

## Thực hành

### Bước 1 — Script user data hoàn chỉnh

Lưu thành `userdata.sh`. Script này làm lại toàn bộ bước 4–7 của lab trước:

```bash
#!/bin/bash
# User data cho demo-web trên Amazon Linux 2023. Chạy bằng root ở lần boot đầu tiên.
set -euxo pipefail
exec > >(tee /var/log/user-data.log) 2>&1

APP_DIR=/opt/demo-web
APP_VERSION="v1"
APP_ENV="ec2"
REPO_URL="https://github.com/thainguyendinhdev/aws-devops-handbook.git"

# --- 1. Gói hệ thống ---
dnf update -y
curl -fsSL https://rpm.nodesource.com/setup_22.x | bash -
dnf install -y nodejs git nginx

# --- 2. User chạy app + code ---
id demo &>/dev/null || useradd --system --create-home --home-dir "$APP_DIR" --shell /sbin/nologin demo
TMP=$(mktemp -d)
git clone --depth 1 --filter=blob:none --sparse "$REPO_URL" "$TMP/repo"
git -C "$TMP/repo" sparse-checkout set examples/app
cp -r "$TMP/repo/examples/app/." "$APP_DIR/"
rm -rf "$TMP"
cd "$APP_DIR"
npm install --omit=dev --no-audit --no-fund
chown -R demo:demo "$APP_DIR"

# --- 3. Lấy metadata để hiển thị (IMDSv2) ---
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
AZ=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/availability-zone)

# --- 4. systemd ---
cat > /etc/systemd/system/demo-web.service <<EOF
[Unit]
Description=demo-web Node.js app
After=network-online.target
Wants=network-online.target

[Service]
User=demo
Group=demo
WorkingDirectory=$APP_DIR
Environment=NODE_ENV=production
Environment=PORT=3000
Environment=APP_ENV=$APP_ENV-$AZ
Environment=APP_VERSION=$APP_VERSION
ExecStart=/usr/bin/node src/server.js
Restart=always
RestartSec=3
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF

# --- 5. Nginx reverse proxy ---
sed -i 's/ default_server//' /etc/nginx/nginx.conf
cat > /etc/nginx/conf.d/demo-web.conf <<'EOF'
server {
    listen 80 default_server;
    server_name _;
    location / {
        proxy_pass http://127.0.0.1:3000;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
EOF

systemctl daemon-reload
systemctl enable --now demo-web nginx

# --- 6. Tự kiểm tra ---
for i in {1..10}; do
  curl -sf http://127.0.0.1/health && break
  sleep 2
done
```

> 💡 **Mẹo:** Repo private hoặc không muốn phụ thuộc GitHub? Đóng gói `app.tar.gz` lên S3, gắn IAM role có `s3:GetObject`, rồi trong user data dùng `aws s3 cp s3://demo-artifacts/app.tar.gz -` (AL2023 có sẵn AWS CLI v2).

> ⚠️ **Cảnh báo:** User data **không phải nơi chứa secret** — ai có quyền `ec2:DescribeInstanceAttribute` đều đọc được, và nó nằm trong IMDS. Secret lấy từ Secrets Manager / Parameter Store lúc runtime ([chương Secrets](../09-van-hanh-bao-mat/02-secrets.md)).

Kiểm tra trên instance:

```bash
sudo cat /var/log/cloud-init-output.log | tail -30
sudo cat /var/log/user-data.log | tail -30
# Xem lại user data đã truyền
TOKEN=$(curl -sX PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/user-data
```

### Bước 2 — Tạo IAM role cho instance (dùng cho cả SSM)

**Console:** IAM → **Roles** → **Create role** → *Trusted entity*: **AWS service** → *Use case*: **EC2** → Next → tick **AmazonSSMManagedInstanceCore** (và **CloudWatchAgentServerPolicy** nếu đẩy log) → Role name `demo-ec2-role` → **Create role**.

Console tự tạo *instance profile* cùng tên. Với CLI phải tạo riêng:

```bash
cat > trust-ec2.json <<'EOF'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "ec2.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
EOF
aws iam create-role --role-name demo-ec2-role --assume-role-policy-document file://trust-ec2.json
aws iam attach-role-policy --role-name demo-ec2-role \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam create-instance-profile --instance-profile-name demo-ec2-role
aws iam add-role-to-instance-profile --instance-profile-name demo-ec2-role --role-name demo-ec2-role
```

### Bước 3 — Tạo Launch Template

**Console:** EC2 → *Instances* → **Launch Templates** → **Create launch template**

| Mục | Giá trị |
|---|---|
| Launch template name | `demo-web-lt` |
| Template version description | `v1 - user data bootstrap` |
| Auto Scaling guidance | ✅ *Provide guidance to help me set up a template that I can use with EC2 Auto Scaling* |
| AMI | Amazon Linux 2023 (x86_64) |
| Instance type | `t3.micro` |
| Key pair | *Don't include* (dùng SSM) |
| Network settings → Subnet | *Don't include in launch template* (ASG sẽ chọn subnet) |
| Security groups | `demo-web-sg` (lab ASG sẽ đổi thành SG chỉ nhận từ ALB) |
| Storage | 8 GiB gp3, **Encrypted: Yes** |
| Advanced → IAM instance profile | `demo-ec2-role` |
| Advanced → **Metadata version** | **V2 only (token required)** |
| Advanced → Metadata response hop limit | `2` |
| Advanced → **User data** | Dán nội dung `userdata.sh` |

→ **Create launch template**.

Launch thử: chọn template → *Actions* → **Launch instance from template** → chọn subnet public, bật public IP → *Launch*. Sau ~2 phút: `curl http://<PUBLIC_IP>/health`.

**CLI:**

```bash
export AWS_REGION=ap-northeast-1
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)
SG_ID=$(aws ec2 describe-security-groups --filters Name=group-name,Values=demo-web-sg \
  --query 'SecurityGroups[0].GroupId' --output text)

cat > lt-data.json <<EOF
{
  "ImageId": "$AMI_ID",
  "InstanceType": "t3.micro",
  "SecurityGroupIds": ["$SG_ID"],
  "IamInstanceProfile": { "Name": "demo-ec2-role" },
  "MetadataOptions": {
    "HttpTokens": "required",
    "HttpEndpoint": "enabled",
    "HttpPutResponseHopLimit": 2
  },
  "BlockDeviceMappings": [{
    "DeviceName": "/dev/xvda",
    "Ebs": { "VolumeSize": 8, "VolumeType": "gp3", "Encrypted": true, "DeleteOnTermination": true }
  }],
  "TagSpecifications": [{
    "ResourceType": "instance",
    "Tags": [{ "Key": "Name", "Value": "demo-web-asg" }]
  }],
  "UserData": "$(base64 < userdata.sh | tr -d '\n')"
}
EOF

aws ec2 create-launch-template \
  --launch-template-name demo-web-lt \
  --version-description "v1 - user data bootstrap" \
  --launch-template-data file://lt-data.json
```

### Bước 4 — Tạo AMI tuỳ chỉnh (golden image)

Khi instance từ template đã chạy ổn:

**Console:** EC2 → Instances → chọn instance → *Actions* → *Image and templates* → **Create image**

- Image name: `demo-web-ami-v1`
- **No reboot**: để *bỏ tick* (AWS reboot instance để đảm bảo filesystem nhất quán)
- → **Create image**. Theo dõi ở *Images → AMIs* đến khi `Available`.

```bash
AMI_CUSTOM=$(aws ec2 create-image --instance-id <instance-id> \
  --name "demo-web-ami-$(date +%Y%m%d-%H%M)" \
  --description "AL2023 + Node 22 + Nginx + demo-web" \
  --tag-specifications 'ResourceType=image,Tags=[{Key=Name,Value=demo-web-ami}]' \
  --query ImageId --output text)
aws ec2 wait image-available --image-ids "$AMI_CUSTOM"
```

Tạo **version 2** của Launch Template dùng AMI mới, user data chỉ còn restart service (hoặc để trống vì service đã `enable`):

```bash
aws ec2 create-launch-template-version \
  --launch-template-name demo-web-lt \
  --source-version 1 \
  --version-description "v2 - golden AMI" \
  --launch-template-data "{\"ImageId\":\"$AMI_CUSTOM\",\"UserData\":\"\"}"

# Đặt version mặc định
aws ec2 modify-launch-template --launch-template-name demo-web-lt --default-version 2
```

> 💡 **Mẹo:** Trong ASG, tham chiếu `$Latest` hoặc `$Default` thay vì số version cố định để không phải sửa ASG mỗi lần ra template mới; kết hợp **Instance Refresh** để thay instance ([chương ASG](04-auto-scaling.md)).

Copy AMI sang region khác (cho DR):

```bash
aws ec2 copy-image --source-region ap-northeast-1 --source-image-id "$AMI_CUSTOM" \
  --name demo-web-ami-dr --region ap-southeast-1
```

### Terraform: Launch Template

```hcl
resource "aws_launch_template" "web" {
  name_prefix   = "demo-web-"
  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = "t3.micro"

  vpc_security_group_ids = [aws_security_group.web.id]

  iam_instance_profile {
    name = aws_iam_instance_profile.ec2.name
  }

  metadata_options {
    http_tokens                 = "required"
    http_endpoint               = "enabled"
    http_put_response_hop_limit = 2
  }

  block_device_mappings {
    device_name = "/dev/xvda"
    ebs {
      volume_size = 8
      volume_type = "gp3"
      encrypted   = true
    }
  }

  user_data = filebase64("${path.module}/userdata.sh")

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "demo-web-asg" }
  }

  lifecycle {
    create_before_destroy = true
  }
}
```

### Tự động build AMI: EC2 Image Builder / Packer

| Công cụ | Khi nào dùng |
|---|---|
| **EC2 Image Builder** | Dịch vụ AWS managed: pipeline build AMI theo lịch, tự vá OS, chạy test, phân phối sang nhiều region/account. Đề thi SOA/DOP hay hỏi |
| **HashiCorp Packer** | Đa cloud, viết HCL như Terraform, dễ đưa vào CI |

## Kiểm tra kết quả

```bash
aws ec2 describe-launch-template-versions --launch-template-name demo-web-lt \
  --query 'LaunchTemplateVersions[].[VersionNumber,VersionDescription,DefaultVersion,LaunchTemplateData.MetadataOptions.HttpTokens]' \
  --output table

aws ec2 describe-images --owners self --filters Name=tag:Name,Values=demo-web-ami \
  --query 'Images[].[ImageId,Name,State]' --output table
```

Launch một instance từ template version 2 → `curl http://<IP>/health` trả `{"status":"ok"}` trong < 1 phút (nhanh hơn rõ rệt so với v1 bootstrap).

## Dọn dẹp tài nguyên

```bash
# Instance
aws ec2 terminate-instances --instance-ids <instance-id>

# AMI + snapshot đi kèm (deregister KHÔNG tự xoá snapshot)
SNAP_IDS=$(aws ec2 describe-images --image-ids "$AMI_CUSTOM" \
  --query 'Images[0].BlockDeviceMappings[].Ebs.SnapshotId' --output text)
aws ec2 deregister-image --image-id "$AMI_CUSTOM"
for s in $SNAP_IDS; do aws ec2 delete-snapshot --snapshot-id "$s"; done

# Launch template (giữ lại nếu làm tiếp lab ASG)
aws ec2 delete-launch-template --launch-template-name demo-web-lt
```

> ⚠️ **Cảnh báo:** *Deregister* AMI không xoá snapshot EBS phía sau — snapshot vẫn tính tiền. Luôn xoá snapshot sau.

## Ghi nhớ cho kỳ thi

- 📝 User data: chạy **một lần**, bằng **root**, giới hạn **16 KB**, log ở `/var/log/cloud-init-output.log`. Muốn chạy mỗi lần boot → dùng cloud-init `#cloud-config` với `bootcmd` hoặc systemd service.
- 📝 AMI thuộc **một region**; muốn dùng region khác → **copy AMI**. Chia sẻ AMI cho account khác: sửa *launch permissions* (nếu snapshot mã hoá bằng CMK phải chia sẻ cả KMS key).
- 📝 Cần instance khởi động nhanh khi scale → **golden AMI** thay vì user data dài.
- 📝 Launch Template có version; Launch Configuration là legacy và không chỉnh sửa được.
- 📝 Tự động hoá build + vá AMI định kỳ → **EC2 Image Builder**.

## Câu hỏi ôn tập

**1.** ASG mất 6 phút để instance mới nhận traffic vì user data cài quá nhiều gói. Cách giảm thời gian này?

<details><summary>Đáp án</summary>

Bake **golden AMI** chứa sẵn runtime và app (bằng EC2 Image Builder hoặc Packer), user data chỉ còn lấy cấu hình. Có thể bổ sung **warm pool** cho ASG để giữ sẵn instance đã khởi tạo ở trạng thái stopped.
</details>

**2.** Đội vận hành cần dùng AMI của account A để launch trong account B, AMI có snapshot mã hoá bằng customer managed KMS key. Cần làm gì?

<details><summary>Đáp án</summary>

Chia sẻ AMI (launch permission) cho account B **và** cấp quyền cho account B dùng KMS key trong key policy (`kms:Decrypt`, `kms:CreateGrant`, `kms:DescribeKey`…). AMI mã hoá bằng key mặc định `aws/ebs` thì không chia sẻ được — phải copy lại bằng CMK.
</details>

**3.** Script user data không chạy như mong đợi. Xem log ở đâu?

<details><summary>Đáp án</summary>

`/var/log/cloud-init-output.log` (stdout/stderr của script) và `/var/log/cloud-init.log`. Kiểm tra script có dòng `#!/bin/bash` đầu tiên và đã truyền đúng (Console tự base64, CLI `run-instances --user-data file://` cũng tự encode; còn trong JSON launch template phải tự base64).
</details>

**4.** Tại sao không đưa mật khẩu DB vào user data?

<details><summary>Đáp án</summary>

User data lưu dạng gần như plain text (base64), đọc được qua IMDS từ trong instance và qua API `DescribeInstanceAttribute` bởi bất kỳ ai có quyền. Dùng Secrets Manager / SSM Parameter Store (SecureString) và IAM role để lấy secret lúc runtime.
</details>
