# Lab: Deploy web lên EC2

> **Mục tiêu:**
> - Tự tay launch một EC2 Amazon Linux 2023 và cấu hình Security Group đúng
> - Cài Node.js 22, chạy app mẫu [`examples/app`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/app) bằng **systemd**
> - Đặt **Nginx** làm reverse proxy, (tuỳ chọn) bật HTTPS bằng **Let's Encrypt**
> - Làm lại toàn bộ bằng AWS CLI
>
> **Liên quan chứng chỉ:** SAA, SOA, DVA
> **Chi phí lab:** Free Tier (`t3.micro`, 30 GB gp3) — ngoài Free Tier ~0.014 USD/giờ + ~0.005 USD/giờ cho IPv4 public

## Khái niệm

Đây là cách deploy "cổ điển" nhất: một máy ảo, một process app, một web server phía trước. Nó không scale và không tự phục hồi, nhưng giúp bạn hiểu rõ mọi lớp mà ECS/Fargate sẽ tự động hoá sau này.

| Lớp | Thành phần | Vai trò |
|---|---|---|
| Mạng | Default VPC, public subnet, Security Group | Cho phép HTTP/HTTPS từ Internet, SSH chỉ từ IP của bạn |
| OS | Amazon Linux 2023 | `dnf`, `systemd`, SELinux permissive mặc định |
| Process manager | systemd unit `demo-web.service` | Tự khởi động khi boot, tự restart khi crash, gom log vào journald |
| Reverse proxy | Nginx :80/:443 → `127.0.0.1:3000` | TLS termination, gzip, header, chặn truy cập trực tiếp vào app |
| App | Node.js 22 + Express | `GET /`, `GET /health` |

## Sơ đồ

```mermaid
flowchart LR
    U([Người dùng]) -->|HTTP :80 / HTTPS :443| SG
    DEV(["Bạn: SSH :22<br/>chỉ từ IP của bạn"]) --> SG
    subgraph AWS["ap-northeast-1 — Default VPC — public subnet"]
        SG{{"Security Group<br/>demo-web-sg"}}
        subgraph EC2["EC2 t3.micro — Amazon Linux 2023"]
            N["Nginx<br/>:80 / :443"] -->|proxy_pass| A["Node.js app<br/>127.0.0.1:3000<br/>(systemd: demo-web)"]
            A --> J[(journald logs)]
        end
        SG --> N
    end
    LE["Let's Encrypt"] -.cấp chứng chỉ.-> N
```

## Thực hành

### Bước 1 — Tạo Security Group

**Console:** EC2 → *Network & Security* → **Security Groups** → **Create security group**

| Trường | Giá trị |
|---|---|
| Security group name | `demo-web-sg` |
| Description | `Web server for demo-web` |
| VPC | Default VPC |

**Inbound rules** → *Add rule*:

| Type | Port | Source | Mô tả |
|---|---|---|---|
| HTTP | 80 | `0.0.0.0/0` | Web |
| HTTPS | 443 | `0.0.0.0/0` | Web (nếu bật TLS) |
| SSH | 22 | **My IP** | Chỉ máy bạn |

Outbound: giữ mặc định *All traffic → 0.0.0.0/0* (để `dnf`, `npm` tải gói).

> ⚠️ **Cảnh báo:** Không mở SSH `0.0.0.0/0`. Bot quét cổng 22 liên tục. Nếu muốn dùng **EC2 Instance Connect** trên Console, thêm source là prefix list `com.amazonaws.ap-northeast-1.ec2-instance-connect` thay vì mở toàn Internet.

### Bước 2 — Launch instance

**Console:** EC2 → **Instances** → **Launch instances**

1. **Name and tags**: `demo-web-ec2`
2. **Application and OS Images**: *Amazon Linux* → **Amazon Linux 2023 AMI** (64-bit x86) — có nhãn *Free tier eligible*
3. **Instance type**: `t3.micro` (hoặc `t2.micro` nếu region chỉ cho Free Tier loại này)
4. **Key pair (login)**: *Create new key pair* → tên `demo-key`, type **ED25519**, format **.pem** → tải về, rồi:
   ```bash
   mv ~/Downloads/demo-key.pem ~/.ssh/ && chmod 400 ~/.ssh/demo-key.pem
   ```
5. **Network settings** → *Edit*:
   - VPC: default · Subnet: *No preference* (hoặc chọn 1 subnet public)
   - **Auto-assign public IP: Enable**
   - Firewall: *Select existing security group* → `demo-web-sg`
6. **Configure storage**: 8 GiB **gp3** (Free Tier cho tới 30 GiB)
7. **Advanced details** (cuộn xuống):
   - **Metadata version: V2 only (token required)**
   - (Khuyến nghị) **IAM instance profile**: role có `AmazonSSMManagedInstanceCore` để dùng Session Manager — xem [chương SSM](05-ssm.md)
8. **Launch instance** → *View all instances*. Đợi *Instance state* = `Running` và *Status check* = `3/3 checks passed`.

Ghi lại **Public IPv4 address** (ví dụ `13.115.x.x`).

### Bước 3 — Kết nối vào instance

**Cách A — SSH từ máy bạn:**

```bash
ssh -i ~/.ssh/demo-key.pem ec2-user@<PUBLIC_IP>
```

User mặc định: Amazon Linux = `ec2-user`, Ubuntu = `ubuntu`, Debian = `admin`.

**Cách B — EC2 Instance Connect (trên trình duyệt):** chọn instance → **Connect** → tab *EC2 Instance Connect* → **Connect**.

**Cách C — Session Manager:** không cần cổng 22, không cần key — [chương SSM](05-ssm.md).

### Bước 4 — Cài Node.js 22, Git, Nginx

```bash
sudo dnf update -y

# Node.js 22 từ NodeSource (có /usr/bin/node, /usr/bin/npm)
curl -fsSL https://rpm.nodesource.com/setup_22.x | sudo bash -
sudo dnf install -y nodejs git nginx

node -v     # v22.x
npm -v
nginx -v
```

> 💡 **Mẹo:** AL2023 cũng có gói `nodejs22` trong repo chính thức (`sudo dnf install -y nodejs22`), nhưng binary được đặt tên theo phiên bản (`node-22`) và cần `alternatives` để thành `node`. NodeSource đơn giản hơn cho lab.

### Bước 5 — Đưa code lên instance

Tạo user hệ thống riêng để chạy app (không chạy bằng `root` hay `ec2-user`):

```bash
sudo useradd --system --create-home --home-dir /opt/demo-web --shell /sbin/nologin demo
```

**Cách A — clone từ GitHub** (chỉ lấy thư mục `examples/app`):

```bash
cd /tmp
git clone --depth 1 --filter=blob:none --sparse https://github.com/thainguyendinhdev/aws-devops-handbook.git
cd aws-devops-handbook && git sparse-checkout set examples/app
sudo cp -r examples/app/. /opt/demo-web/
```

**Cách B — copy từ máy bạn bằng `scp`:**

```bash
# chạy trên máy bạn, ở thư mục gốc repo
scp -i ~/.ssh/demo-key.pem -r examples/app ec2-user@<PUBLIC_IP>:/tmp/app
# rồi trên instance
sudo cp -r /tmp/app/. /opt/demo-web/
```

Cài dependency và phân quyền:

```bash
cd /opt/demo-web
sudo npm install --omit=dev --no-audit --no-fund
sudo chown -R demo:demo /opt/demo-web

# Chạy thử
sudo -u demo PORT=3000 node src/server.js &
curl -s http://127.0.0.1:3000/health     # {"status":"ok"}
kill %1
```

### Bước 6 — Chạy app bằng systemd

Tạo file `/etc/systemd/system/demo-web.service`:

```bash
sudo tee /etc/systemd/system/demo-web.service > /dev/null <<'EOF'
[Unit]
Description=demo-web Node.js app
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=demo
Group=demo
WorkingDirectory=/opt/demo-web
Environment=NODE_ENV=production
Environment=PORT=3000
Environment=APP_ENV=ec2
Environment=APP_VERSION=v1
# Có thể dùng file riêng cho biến môi trường:
# EnvironmentFile=/etc/demo-web.env
ExecStart=/usr/bin/node src/server.js
Restart=always
RestartSec=3
# systemd gửi SIGTERM, app có 10 giây để tắt gọn
KillSignal=SIGTERM
TimeoutStopSec=15

# Hardening cơ bản
NoNewPrivileges=true
ProtectSystem=full
ProtectHome=true
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now demo-web
sudo systemctl status demo-web --no-pager
```

Xem log:

```bash
sudo journalctl -u demo-web -f          # theo dõi realtime
sudo journalctl -u demo-web --since "10 min ago"
```

Thử crash app — systemd tự khởi động lại sau 3 giây:

```bash
sudo pkill -f "node src/server.js"; sleep 4; systemctl is-active demo-web   # active
```

### Bước 7 — Cấu hình Nginx reverse proxy

```bash
sudo tee /etc/nginx/conf.d/demo-web.conf > /dev/null <<'EOF'
upstream demo_web {
    server 127.0.0.1:3000;
    keepalive 32;
}

server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;            # đổi thành domain của bạn khi bật HTTPS

    # Giới hạn kích thước upload
    client_max_body_size 10m;

    gzip on;
    gzip_types text/plain text/css application/json application/javascript;

    location / {
        proxy_pass         http://demo_web;
        proxy_http_version 1.1;
        proxy_set_header   Connection "";
        proxy_set_header   Host              $host;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
        proxy_read_timeout 60s;
    }

    location = /health {
        proxy_pass http://demo_web;
        access_log off;
    }
}
EOF

# Gỡ cờ default_server ở server block mặc định của nginx.conf (nếu có) để không bị trùng
sudo sed -i 's/ default_server//' /etc/nginx/nginx.conf

sudo nginx -t                    # syntax is ok / test is successful
sudo systemctl enable --now nginx
sudo systemctl reload nginx
```

> 💡 **Mẹo:** AL2023 bật SELinux ở chế độ *permissive* nên Nginx proxy tới port 3000 không bị chặn. Trên RHEL/Rocky (enforcing) phải chạy `sudo setsebool -P httpd_can_network_connect 1`.

### Bước 8 (tuỳ chọn) — HTTPS với Let's Encrypt

Điều kiện: bạn có domain, tạo **A record** `demo.example.com` → Public IP của instance (Route 53 hoặc nhà cung cấp DNS khác — xem [Route 53](../03-networking/03-route53.md)). Nên gắn **Elastic IP** để IP không đổi khi stop/start.

```bash
# 1. Đặt server_name đúng domain
sudo sed -i 's/server_name _;/server_name demo.example.com;/' /etc/nginx/conf.d/demo-web.conf
sudo nginx -t && sudo systemctl reload nginx

# 2. Cài certbot bằng pip trong virtualenv (cách certbot khuyến nghị cho AL2023)
sudo dnf install -y python3 augeas-libs
sudo python3 -m venv /opt/certbot
sudo /opt/certbot/bin/pip install --upgrade pip
sudo /opt/certbot/bin/pip install certbot certbot-nginx
sudo ln -sf /opt/certbot/bin/certbot /usr/bin/certbot

# 3. Xin chứng chỉ + để certbot tự sửa config Nginx (redirect HTTP → HTTPS)
sudo certbot --nginx -d demo.example.com --redirect \
  --agree-tos -m you@example.com --non-interactive
```

Tự gia hạn bằng systemd timer (AL2023 không cài sẵn cron):

```bash
sudo tee /etc/systemd/system/certbot-renew.service > /dev/null <<'EOF'
[Unit]
Description=Renew Let's Encrypt certificates

[Service]
Type=oneshot
ExecStart=/usr/bin/certbot renew --quiet --deploy-hook "systemctl reload nginx"
EOF

sudo tee /etc/systemd/system/certbot-renew.timer > /dev/null <<'EOF'
[Unit]
Description=Run certbot renew twice a day

[Timer]
OnCalendar=*-*-* 00,12:00:00
RandomizedDelaySec=1h
Persistent=true

[Install]
WantedBy=timers.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now certbot-renew.timer
sudo certbot renew --dry-run
```

> 💡 **Mẹo:** Trong production, thay vì certbot trên từng máy, đặt **ALB + chứng chỉ ACM miễn phí, tự gia hạn** ([CloudFront & ACM](../03-networking/05-cloudfront-acm.md)). Certbot chỉ hợp với 1 máy đơn lẻ.

### Bước 9 — Deploy phiên bản mới

```bash
# Ví dụ đổi version
sudo sed -i 's/APP_VERSION=v1/APP_VERSION=v2/' /etc/systemd/system/demo-web.service
sudo systemctl daemon-reload
sudo systemctl restart demo-web
```

Với code mới: copy code → `npm install --omit=dev` → `chown` → `systemctl restart demo-web`. Có vài giây downtime — đây chính là lý do ta chuyển sang **ASG + ALB** ([chương 4](04-auto-scaling.md)) hoặc **ECS rolling deploy** ([Lab ECS Fargate](../06-ecs/04-lab-ecs-fargate.md)).

### Làm lại toàn bộ bằng AWS CLI

```bash
export AWS_REGION=ap-northeast-1
MY_IP=$(curl -s https://checkip.amazonaws.com)/32
VPC_ID=$(aws ec2 describe-vpcs --filters Name=is-default,Values=true \
  --query 'Vpcs[0].VpcId' --output text)
AMI_ID=$(aws ssm get-parameter \
  --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --query Parameter.Value --output text)

# 1. Security group
SG_ID=$(aws ec2 create-security-group --group-name demo-web-sg \
  --description "Web server for demo-web" --vpc-id "$VPC_ID" \
  --query GroupId --output text)
aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port 80  --cidr 0.0.0.0/0
aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port 443 --cidr 0.0.0.0/0
aws ec2 authorize-security-group-ingress --group-id "$SG_ID" --protocol tcp --port 22  --cidr "$MY_IP"

# 2. Key pair
aws ec2 create-key-pair --key-name demo-key --key-type ed25519 \
  --query KeyMaterial --output text > ~/.ssh/demo-key.pem && chmod 400 ~/.ssh/demo-key.pem

# 3. Launch instance (IMDSv2 bắt buộc, gp3 encrypted, public IP)
INSTANCE_ID=$(aws ec2 run-instances \
  --image-id "$AMI_ID" \
  --instance-type t3.micro \
  --key-name demo-key \
  --security-group-ids "$SG_ID" \
  --associate-public-ip-address \
  --metadata-options HttpTokens=required,HttpEndpoint=enabled \
  --block-device-mappings 'DeviceName=/dev/xvda,Ebs={VolumeSize=8,VolumeType=gp3,Encrypted=true}' \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=demo-web-ec2}]' \
  --query 'Instances[0].InstanceId' --output text)

aws ec2 wait instance-status-ok --instance-ids "$INSTANCE_ID"
PUBLIC_IP=$(aws ec2 describe-instances --instance-ids "$INSTANCE_ID" \
  --query 'Reservations[0].Instances[0].PublicIpAddress' --output text)
echo "ssh -i ~/.ssh/demo-key.pem ec2-user@$PUBLIC_IP"
```

> 💡 **Mẹo:** Thay vì SSH vào cài tay (bước 4–7), truyền toàn bộ script vào `--user-data file://userdata.sh`. Script hoàn chỉnh có ở [AMI, User Data, Launch Template](03-ami-launch-template.md).

## Kiểm tra kết quả

```bash
# Từ máy bạn
curl -i http://<PUBLIC_IP>/health        # HTTP/1.1 200 OK  {"status":"ok"}
curl -s http://<PUBLIC_IP>/ | grep -i version
curl -I https://demo.example.com         # nếu đã bật HTTPS

# Cổng 3000 KHÔNG được mở ra ngoài
curl -m 5 http://<PUBLIC_IP>:3000/ || echo "OK - bị chặn bởi Security Group"
```

Mở trình duyệt `http://<PUBLIC_IP>` — thấy trang *Hello from demo-web 👋* với hostname dạng `ip-172-31-x-x...`.

### Troubleshooting

| Triệu chứng | Nguyên nhân thường gặp | Cách kiểm tra / sửa |
|---|---|---|
| `ssh: connect ... Connection timed out` | SG không mở 22 cho IP hiện tại (IP nhà/quán cafe đổi), subnet không có route ra IGW | Sửa inbound rule *My IP*; kiểm tra route table có `0.0.0.0/0 → igw-` |
| `Permission denied (publickey)` | Sai user, sai key, file key quyền quá rộng | `ssh -i key.pem ec2-user@…`, `chmod 400 key.pem` |
| `UNPROTECTED PRIVATE KEY FILE!` | Key có quyền 644 | `chmod 400 ~/.ssh/demo-key.pem` |
| Trình duyệt timeout ở port 80 | SG thiếu rule 80, Nginx chưa chạy | `sudo systemctl status nginx`, `sudo ss -tlnp \| grep :80` |
| `502 Bad Gateway` | App chết hoặc sai port upstream | `systemctl status demo-web`, `curl 127.0.0.1:3000/health`, `journalctl -u demo-web -n 50` |
| Thấy trang *Welcome to nginx* | Server block mặc định vẫn là default | Kiểm tra lại bước `sed ... default_server`, `sudo nginx -T \| grep listen` |
| `nginx: [emerg] a duplicate default server` | Hai server block cùng `default_server` | Chạy lại lệnh `sed` ở bước 7 |
| `npm ERR! EACCES` | Thư mục thuộc user khác | `sudo chown -R demo:demo /opt/demo-web` |
| `status=203/EXEC` trong systemd | Sai đường dẫn `node` | `which node` → sửa `ExecStart` |
| Certbot lỗi `Timeout during connect` | DNS chưa trỏ đúng IP, port 80 bị chặn | `dig +short demo.example.com`, mở 80 trong SG |
| Mất truy cập sau stop/start | Public IP đổi | Gắn Elastic IP, cập nhật DNS |

## Dọn dẹp tài nguyên

**Console:** EC2 → Instances → chọn `demo-web-ec2` → *Instance state* → **Terminate (delete) instance**. Sau đó xoá Security Group `demo-web-sg`, Key Pair `demo-key`, Elastic IP (nếu có: *Disassociate* → *Release*), và DNS record.

```bash
aws ec2 terminate-instances --instance-ids "$INSTANCE_ID"
aws ec2 wait instance-terminated --instance-ids "$INSTANCE_ID"
aws ec2 delete-security-group --group-id "$SG_ID"
aws ec2 delete-key-pair --key-name demo-key
rm -f ~/.ssh/demo-key.pem
```

## Ghi nhớ cho kỳ thi

- 📝 Security Group **stateful**: mở inbound 80 thì response tự được đi ra, không cần rule outbound tương ứng.
- 📝 Không truy cập được instance → kiểm tra theo thứ tự: **SG → NACL → Route table (IGW) → public IP → OS firewall/app**.
- 📝 User data chạy **một lần** khi boot đầu tiên, bằng quyền **root**; log tại `/var/log/cloud-init-output.log`.
- 📝 Status check `2/2` (hoặc `3/3` gồm EBS): *System status* lỗi → stop/start để chuyển host; *Instance status* lỗi → lỗi OS/cấu hình. CloudWatch alarm có action **recover** cho system status check.
- 📝 Một EC2 đơn = **single point of failure**. Câu hỏi "high availability" → ASG trải nhiều AZ + ALB.

## Câu hỏi ôn tập

**1.** Bạn SSH vào instance được hôm qua, hôm nay bị timeout dù instance vẫn running và không ai sửa gì. Nguyên nhân khả dĩ nhất?

<details><summary>Đáp án</summary>

IP public của **máy bạn** đã đổi (mạng nhà/ISP cấp IP động), trong khi rule SSH chỉ cho phép `My IP` cũ. Sửa inbound rule, hoặc dùng Session Manager để khỏi phụ thuộc IP và cổng 22.
</details>

**2.** Nginx trả về `502 Bad Gateway`. Bạn kiểm tra những gì?

<details><summary>Đáp án</summary>

502 nghĩa là Nginx chạy nhưng không kết nối được upstream. Kiểm tra: `systemctl status demo-web` (app có chạy không), `curl 127.0.0.1:3000/health`, port trong `upstream` khớp `PORT` của app, `journalctl -u demo-web` để xem lỗi khởi động (thiếu module, sai biến môi trường).
</details>

**3.** Vì sao không nên chạy app Node.js trực tiếp ở port 80 bằng root?

<details><summary>Đáp án</summary>

Port < 1024 cần quyền root; nếu app có lỗ hổng, kẻ tấn công có quyền root trên máy. Chạy app bằng user thường ở port cao (3000), để Nginx (master process root, worker user `nginx`) lắng nghe 80/443 và lo TLS, gzip, giới hạn request.
</details>

**4.** Lab này có những điểm yếu gì nếu dùng cho production?

<details><summary>Đáp án</summary>

Single instance/single AZ (không HA), deploy có downtime, cài tay không tái tạo được, chứng chỉ quản lý trên máy, mở SSH, log chỉ nằm trên máy (mất khi terminate). Cải thiện: Launch Template + ASG đa AZ + ALB + ACM, SSM thay SSH, CloudWatch Agent đẩy log, hoặc chuyển sang ECS Fargate.
</details>
