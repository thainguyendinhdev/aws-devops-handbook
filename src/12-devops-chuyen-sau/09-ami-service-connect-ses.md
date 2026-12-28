# Golden AMI, Service Connect, SES

> **Mục tiêu:**
> - Dựng **golden AMI** tự động bằng **EC2 Image Builder** hoặc **Packer**, quản lý vòng đời AMI
> - Cho các service ECS gọi nhau bằng tên (`http://api`) qua **ECS Service Connect** thay vì internal ALB
> - Gửi email từ ứng dụng bằng **Amazon SES**: thoát sandbox, xác thực domain (DKIM/SPF/DMARC), xử lý bounce/complaint
>
> **Liên quan chứng chỉ:** SOA, DOP, SAA, DVA
> **Chi phí lab:** Image Builder miễn phí (chỉ trả EC2 build ~10–20 phút + EBS snapshot ~0.05 USD/GB-tháng); Service Connect miễn phí (sidecar Envoy dùng CPU/memory của task); SES ~0.10 USD / 1.000 email (cập nhật: 12/2026)

Ba chủ đề trong chương này không liên quan trực tiếp đến nhau, nhưng đều là những thứ **dự án thật nào cũng gặp** sau khi đã deploy được app: server khởi động chậm vì user data cài quá nhiều thứ, các service nội bộ gọi nhau qua đâu, và email xác nhận đăng ký rơi vào spam.

## Phần A — Golden AMI

### Khái niệm

**Golden AMI** = AMI đã cài sẵn OS patch, agent (SSM, CloudWatch), runtime (Node, PHP), cấu hình bảo mật chuẩn công ty. Instance mới chỉ cần kéo code/config là chạy.

| | User data cài mọi thứ lúc boot | Golden AMI |
|---|---|---|
| Thời gian instance sẵn sàng | Vài phút (dnf install, tải gói) | Vài chục giây |
| Phụ thuộc lúc scale-out | Repo gói, internet phải sẵn sàng | Gần như không |
| Mọi instance giống hệt nhau | Không chắc (phiên bản gói thay đổi theo ngày) | Có (bất biến) |
| Kiểm thử trước khi dùng | Khó | Test trong pipeline build AMI |
| Công vận hành | Thấp | Cần pipeline build + vòng đời AMI |

Kết hợp hợp lý: **AMI chứa thứ ít thay đổi** (OS, agent, runtime), **user data chỉ làm việc theo môi trường** (lấy config từ Parameter Store, kéo artifact phiên bản app). Cơ bản về AMI và Launch Template có ở [chương 4.3](../04-ec2/03-ami-launch-template.md).

```mermaid
flowchart LR
    BASE[AMI gốc<br/>Amazon Linux 2023<br/>bản mới nhất] --> BUILD[Build instance tạm<br/>chạy components:<br/>update-linux, Node, agent, CIS]
    BUILD --> TEST[Test instance<br/>node --version, nginx -t,<br/>Inspector scan]
    TEST -->|pass| AMI[(Golden AMI<br/>demo-web-2026-12-28)]
    AMI --> DIST[Distribution<br/>copy region khác,<br/>share account khác]
    DIST --> LT[Launch Template<br/>cập nhật version mới]
    LT --> ASG[ASG Instance Refresh]
    SCHED[Lịch tuần /<br/>khi AMI gốc có bản vá] --> BASE
```

### EC2 Image Builder

| Thành phần | Vai trò |
|---|---|
| **Component** | Tài liệu YAML gồm các bước (`build`, `validate`, `test`) — dùng component AWS có sẵn (`update-linux`, `amazon-cloudwatch-agent-linux`, CIS hardening…) hoặc tự viết |
| **Image recipe** | AMI gốc + danh sách component + ổ đĩa. Có version (`1.0.0`), thay đổi = version mới |
| **Infrastructure configuration** | Instance type, subnet, security group, instance profile dùng để build, SNS báo kết quả |
| **Distribution configuration** | Tên AMI, tag, copy sang region nào, share cho account / Organization nào, cập nhật Launch Template |
| **Image pipeline** | Ghép tất cả + **lịch chạy** (cron, hoặc chỉ chạy khi AMI gốc/component có bản mới) |
| **Lifecycle policy** | Tự deprecate / disable / xoá AMI và snapshot cũ theo tuổi hoặc số lượng |

Console: **EC2 Image Builder → Image pipelines → Create image pipeline** → đặt tên `demo-web`, lịch *Weekly* → *Create new recipe*: Base image *Amazon Linux 2023 x86*, chọn *Use latest available OS version*, thêm component `update-linux` + component tự tạo → *Create infrastructure configuration* (instance profile có `EC2InstanceProfileForImageBuilder` và `AmazonSSMManagedInstanceCore`) → Distribution mặc định → **Create pipeline** → **Actions → Run pipeline**.

Terraform (đoạn chính):

```hcl
resource "aws_imagebuilder_component" "node" {
  name     = "demo-install-node"
  platform = "Linux"
  version  = "1.0.0"
  data = yamlencode({
    schemaVersion = 1.0
    phases = [{
      name = "build"
      steps = [{
        name   = "InstallNode"
        action = "ExecuteBash"
        inputs = {
          commands = [
            "dnf install -y nodejs22 nginx amazon-cloudwatch-agent",
            "systemctl enable nginx"
          ]
        }
      }]
      }, {
      name = "validate"
      steps = [{
        name   = "CheckNode"
        action = "ExecuteBash"
        inputs = { commands = ["node --version"] }
      }]
    }]
  })
}

resource "aws_imagebuilder_image_recipe" "web" {
  name         = "demo-web"
  version      = "1.0.0"
  parent_image = "arn:aws:imagebuilder:ap-northeast-1:aws:image/amazon-linux-2023-x86/x.x.x"   # luôn lấy bản mới nhất

  component {
    component_arn = "arn:aws:imagebuilder:ap-northeast-1:aws:component/update-linux/x.x.x"
  }
  component {
    component_arn = aws_imagebuilder_component.node.arn
  }

  block_device_mapping {
    device_name = "/dev/xvda"
    ebs {
      volume_size           = 20
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }
}

resource "aws_imagebuilder_distribution_configuration" "this" {
  name = "demo-web"
  distribution {
    region = "ap-northeast-1"
    ami_distribution_configuration {
      name     = "demo-web-{{ imagebuilder:buildDate }}"
      ami_tags = { App = "demo-web" }
    }
  }
}

resource "aws_imagebuilder_image_pipeline" "web" {
  name                             = "demo-web"
  image_recipe_arn                 = aws_imagebuilder_image_recipe.web.arn
  infrastructure_configuration_arn = aws_imagebuilder_infrastructure_configuration.this.arn
  distribution_configuration_arn   = aws_imagebuilder_distribution_configuration.this.arn

  schedule {
    schedule_expression                = "cron(0 3 ? * SUN *)"
    pipeline_execution_start_condition = "EXPRESSION_MATCH_AND_DEPENDENCY_UPDATES_AVAILABLE"
  }

  image_tests_configuration {
    image_tests_enabled = true
  }
}
```

Instance build cần instance profile có 2 managed policy, và một infrastructure configuration:

```hcl
resource "aws_iam_role" "builder" {
  name = "demo-imagebuilder-instance"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "sts:AssumeRole", Principal = { Service = "ec2.amazonaws.com" } }]
  })
}

resource "aws_iam_role_policy_attachment" "builder" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore",
    "arn:aws:iam::aws:policy/EC2InstanceProfileForImageBuilder",
  ])
  role       = aws_iam_role.builder.name
  policy_arn = each.value
}

resource "aws_iam_instance_profile" "builder" {
  name = "demo-imagebuilder-instance"
  role = aws_iam_role.builder.name
}

resource "aws_imagebuilder_infrastructure_configuration" "this" {
  name                          = "demo-builder"
  instance_profile_name         = aws_iam_instance_profile.builder.name
  instance_types                = ["t3.small"]
  subnet_id                     = var.subnet_id          # subnet có đường ra internet (NAT) hoặc VPC endpoints cho SSM/S3
  security_group_ids            = [var.security_group_id] # chỉ cần outbound
  terminate_instance_on_failure = true
}
```

(Các đoạn Terraform trong chương này đã qua `terraform validate` với AWS provider v6. Tên gói `nodejs22` trên AL2023: kiểm tra bằng `dnf list available 'nodejs*'` — cập nhật: 12/2026.)

### Packer

**HashiCorp Packer** làm cùng việc nhưng chạy ở bất kỳ đâu (máy dev, GitHub Actions), cùng một template build được cho nhiều cloud. Hợp với đội đã dùng Terraform và muốn build AMI trong CI.

`web.pkr.hcl`:

```hcl
packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = ">= 1.3.0"
    }
  }
}

variable "region" {
  type    = string
  default = "ap-northeast-1"
}

source "amazon-ebs" "al2023" {
  region        = var.region
  instance_type = "t3.small"
  ami_name      = "demo-web-{{timestamp}}"
  ssh_username  = "ec2-user"

  source_ami_filter {
    filters = {
      name                = "al2023-ami-2023.*-kernel-*-x86_64"
      virtualization-type = "hvm"
      root-device-type    = "ebs"
    }
    owners      = ["amazon"]
    most_recent = true
  }

  metadata_options {
    http_tokens = "required"   # IMDSv2 cho instance build
  }
  imds_support = "v2.0"        # AMI tạo ra mặc định bắt buộc IMDSv2

  tags = {
    App       = "demo-web"
    BaseAMI   = "{{ .SourceAMI }}"
    BuildTime = "{{ timestamp }}"
  }
}

build {
  sources = ["source.amazon-ebs.al2023"]

  provisioner "shell" {
    inline = [
      "sudo dnf update -y",
      "sudo dnf install -y nodejs22 nginx amazon-cloudwatch-agent",
      "sudo systemctl enable nginx",
      "node --version"
    ]
  }

  post-processor "manifest" {
    output = "manifest.json"   # CI đọc AMI ID từ đây để cập nhật Launch Template
  }
}
```

```bash
packer init .
packer validate .
packer build web.pkr.hcl
```

| | EC2 Image Builder | Packer |
|---|---|---|
| Hạ tầng chạy build | AWS quản lý | Bạn chạy CLI (máy dev, CI) — Packer tự tạo/xoá instance tạm |
| Lịch tự động, rebuild khi có bản vá | ✅ có sẵn | Tự làm bằng CI cron |
| Component bảo mật/CIS dựng sẵn | ✅ | Tự viết / Ansible |
| Đa cloud | ❌ | ✅ |
| Container image | ✅ (container recipe) | ✅ (docker builder) |
| Lifecycle policy AMI cũ | ✅ | Tự viết |

### Vòng đời AMI

| Việc | Cách làm |
|---|---|
| Đánh dấu AMI cũ | `aws ec2 enable-image-deprecation --image-id ami-xxx --deprecate-at 2027-03-01T00:00:00Z` — AMI deprecated không hiện trong danh sách mặc định nhưng vẫn launch được bằng ID |
| Chặn launch AMI cũ | `aws ec2 disable-image` (có thể bật lại) |
| Xoá | `deregister-image` + **xoá snapshot** đi kèm (nếu không vẫn tốn tiền lưu trữ) |
| Tự động | **Image Builder lifecycle policy** hoặc **Recycle Bin** (giữ AMI/snapshot đã xoá N ngày phòng xoá nhầm) |
| Chia sẻ AMI | `modify-image-attribute --launch-permission "Add=[{UserId=111122223333}]"` hoặc share cho cả Organization/OU. AMI mã hoá bằng **CMK** → phải cấp quyền key cho account nhận |
| Chặn AMI không rõ nguồn | **Allowed AMIs** (account attribute) chỉ cho phép AMI từ account/nhà cung cấp tin cậy |
| Tìm AMI mới nhất trong Launch Template | Parameter Store: `resolve:ssm:/demo/golden-ami/web` (pipeline ghi AMI ID mới vào parameter) |

> 📝 **Thi:** "Giảm thời gian khởi động instance trong ASG", "đảm bảo mọi instance đều đã vá và hardening" → **golden AMI với EC2 Image Builder**. "Instance mới phải dùng AMI mới nhất mà không sửa template" → Launch Template tham chiếu **SSM parameter**.

## Phần B — ECS Service Connect

### Khái niệm

Trong [Phần XI](../11-du-an-thuc-chien/README.md), `fe` (Next.js SSR) cần gọi `api`. Có 3 cách:

| Cách | fe gọi tới | Ưu | Nhược |
|---|---|---|---|
| **Public ALB** (`https://api.example.com`) | Đi ra internet rồi vào lại | Đơn giản, dùng lại ALB có sẵn | Tốn NAT/data transfer, thêm độ trễ, lộ API |
| **Internal ALB** | `http://internal-demo-api-xxx.elb.amazonaws.com` | Health check, routing L7 đầy đủ | Thêm ~20 USD/tháng/ALB + LCU, thêm một hop |
| **Service Connect** | `http://api` | Không thêm load balancer; retry, outlier detection, metric theo service miễn phí | Chỉ trong ECS; namespace Cloud Map không share cross-account |
| *Cloud Map DNS (service discovery)* | `api.demo-prd.local` (DNS A record) | Nhẹ | Client tự xử lý cache DNS, không cân bằng tải thông minh |
| *VPC Lattice* | Tên dịch vụ Lattice | Nối ECS, EKS, Lambda, EC2, nhiều VPC/account | Tốn phí theo giờ + GB, phức tạp hơn |

```mermaid
flowchart LR
    subgraph NS[Namespace Cloud Map: demo-prd.local]
      subgraph FE[Task fe]
        FEC[fe container] -->|http://api:80| P1[Service Connect<br/>proxy Envoy]
      end
      subgraph API1[Task api #1]
        P2[proxy] --> A1[nginx :8080]
      end
      subgraph API2[Task api #2]
        P3[proxy] --> A2[nginx :8080]
      end
    end
    P1 -->|cân bằng tải,<br/>retry, outlier detection| P2
    P1 --> P3
    P1 -.metric RequestCount,<br/>5xx, latency.-> CW[CloudWatch]
```

| Thuật ngữ | Ý nghĩa |
|---|---|
| **Namespace** | Cloud Map HTTP namespace (`demo-prd.local`); service cùng namespace gọi được nhau. Đặt mặc định ở cluster |
| **Port name** | Tên của `portMapping` trong task definition (`http`), kèm `appProtocol` (`http`, `http2`, `grpc`) |
| **Discovery name** | Tên đăng ký trong Cloud Map (`api`) |
| **Client alias** | Tên + cổng mà client dùng (`dns_name = "api"`, `port = 80` → `http://api`) |
| **Client-only service** | Service chỉ gọi đi (như `fe`, `worker`), không công bố endpoint |
| **Proxy (sidecar)** | ECS tự chèn container Envoy do AWS quản lý vào task — bạn không cần khai báo |

> ⚠️ **Cảnh báo:** **AWS App Mesh đã ngừng hỗ trợ từ 30/09/2026** — không còn truy cập console/tài nguyên App Mesh. ECS chuyển sang **Service Connect**, EKS chuyển sang **VPC Lattice** (cập nhật: 12/2026). Đề thi cũ và tài liệu cũ vẫn có thể nhắc App Mesh.

### Cấu hình

**Task definition** của `api` — `portMappings` phải có `name` và `appProtocol`:

```json
"portMappings": [
  { "name": "http", "containerPort": 8080, "protocol": "tcp", "appProtocol": "http" }
]
```

**Terraform:**

```hcl
resource "aws_service_discovery_http_namespace" "this" {
  name = "demo-prd.local"
}

resource "aws_ecs_cluster" "this" {
  name = "demo-prd-cluster"
  service_connect_defaults {
    namespace = aws_service_discovery_http_namespace.this.arn
  }
}

# Service công bố endpoint: các service khác gọi http://api
resource "aws_ecs_service" "api" {
  name = "demo-prd-api"
  # ... cluster, task_definition, network_configuration, load_balancer (ALB cho traffic bên ngoài vẫn giữ)

  service_connect_configuration {
    enabled   = true
    namespace = aws_service_discovery_http_namespace.this.arn

    service {
      port_name      = "http"     # khớp portMappings[].name
      discovery_name = "api"
      client_alias {
        port     = 80
        dns_name = "api"
      }
      timeout {
        per_request_timeout_seconds = 30
      }
    }

    log_configuration {
      log_driver = "awslogs"
      options = {
        awslogs-group         = "/ecs/demo-prd-service-connect"
        awslogs-region        = "ap-northeast-1"
        awslogs-stream-prefix = "envoy"
      }
    }
  }
}

# Client-only: fe gọi được http://api, không tự công bố
resource "aws_ecs_service" "fe" {
  name = "demo-prd-fe"
  # ...
  service_connect_configuration {
    enabled   = true
    namespace = aws_service_discovery_http_namespace.this.arn
  }
}
```

Trong Next.js (server side): `API_INTERNAL_URL=http://api` → `fetch(`${process.env.API_INTERNAL_URL}/api/orders`)`. Security group của `api` phải cho phép **8080 từ SG của `fe`** (traffic đi thẳng task-to-task, không qua ALB) — bổ sung vào bảng ở [Mạng & mở cổng](../11-du-an-thuc-chien/01-mang-va-cong.md).

Lưu ý khi bật:

- Proxy chiếm một phần CPU/memory của task → cộng thêm khoảng 256 CPU units / 64 MiB khi tính size task (tham khảo tài liệu, cập nhật: 12/2026).
- Chỉ task **khởi động sau khi bật** mới có proxy → bật Service Connect sẽ tạo deployment mới.
- Service A muốn gọi B thì cả hai phải bật Service Connect trong **cùng namespace**; client đã chạy trước khi B đăng ký cần redeploy để nhận endpoint mới.
- Metric miễn phí trong CloudWatch namespace `AWS/ECS` (dimension `DiscoveryName`, `TargetDiscoveryName`): `RequestCount`, `HTTPCode_Target_5XX_Count`, `TargetResponseTime`.

> 📝 **Thi:** "Các microservice trên ECS gọi nhau bằng tên, cân bằng tải, retry, có metric, không thêm load balancer, ít vận hành nhất" → **ECS Service Connect**.

## Phần C — Amazon SES

### Khái niệm

```mermaid
flowchart LR
    APP[App: Laravel / Node<br/>task role ses:SendEmail] -->|API SESv2<br/>hoặc SMTP 587| SES[Amazon SES<br/>configuration set]
    SES -->|DKIM ký,<br/>MAIL FROM mail.example.com| ISP[Gmail / Outlook / Yahoo]
    ISP -->|bounce / complaint| SES
    SES -->|event destination| SNS[SNS topic]
    SNS --> Q[SQS] --> H[Worker cập nhật DB:<br/>đánh dấu email hỏng,<br/>dừng gửi]
    SES --> SUP[(Account-level<br/>suppression list)]
    SES -->|reputation metrics| CW[CloudWatch alarm<br/>bounce > 5%, complaint > 0.1%]
```

| Khái niệm | Ý nghĩa |
|---|---|
| **Sandbox** | Account mới: chỉ gửi tới **địa chỉ đã verify**, tối đa 200 email/24h, 1 email/giây. Phải **Request production access** để gửi cho khách thật |
| **Identity** | Domain (`example.com`, khuyến nghị) hoặc email đã verify. Verify domain = thêm 3 bản ghi DKIM CNAME |
| **DKIM** | Chữ ký số chứng minh email do domain bạn gửi, không bị sửa. *Easy DKIM*: SES quản lý khoá |
| **SPF + custom MAIL FROM** | Mặc định envelope sender là `amazonses.com` → SPF không *aligned* với domain bạn. Đặt MAIL FROM `mail.example.com` (MX + TXT SPF) để SPF aligned |
| **DMARC** | Chính sách cho ISP khi email không qua DKIM/SPF aligned (`p=none` → `quarantine` → `reject`) + nhận báo cáo |
| **Configuration set** | Gom cài đặt khi gửi: event destination (SNS, Firehose, CloudWatch, EventBridge), tracking open/click, suppression, IP pool |
| **Suppression list** | Account-level: SES tự không gửi tới địa chỉ từng bounce cứng / complaint |
| **Dedicated IP** | IP riêng (standard thủ công hoặc *managed* tự warm-up) — chỉ cần khi gửi khối lượng lớn đều đặn |
| **Virtual Deliverability Manager** | Dashboard deliverability, gợi ý cải thiện |
| **Mail Manager** | Xử lý email **nhận vào** / relay / archive cấp doanh nghiệp (ingress endpoint, rule set) |

> ⚠️ **Cảnh báo:** Từ 2024, Gmail và Yahoo yêu cầu người gửi số lượng lớn có **SPF + DKIM + DMARC**, tỉ lệ spam thấp, và **one-click unsubscribe** cho email marketing. Thiếu DMARC là lý do phổ biến nhất khiến email "rơi vào spam".

### Thực hành

**1. Verify domain (Console):** **Amazon SES → Configuration → Identities → Create identity** → *Domain* `example.com` → *Use a custom MAIL FROM domain*: `mail.example.com` → *Easy DKIM*, RSA 2048 → nếu domain nằm trên Route 53 cùng account, chọn **Publish DNS records to Route 53** → **Create identity**. Trạng thái chuyển *Verified* sau vài phút.

**2. Terraform (domain trên Route 53):**

```hcl
resource "aws_sesv2_email_identity" "domain" {
  email_identity = "example.com"
}

# 3 bản ghi DKIM
resource "aws_route53_record" "dkim" {
  count   = 3
  zone_id = var.zone_id
  name    = "${aws_sesv2_email_identity.domain.dkim_signing_attributes[0].tokens[count.index]}._domainkey.example.com"
  type    = "CNAME"
  ttl     = 600
  records = ["${aws_sesv2_email_identity.domain.dkim_signing_attributes[0].tokens[count.index]}.dkim.amazonses.com"]
}

# Custom MAIL FROM → SPF aligned
resource "aws_sesv2_email_identity_mail_from_attributes" "domain" {
  email_identity         = aws_sesv2_email_identity.domain.email_identity
  mail_from_domain       = "mail.example.com"
  behavior_on_mx_failure = "USE_DEFAULT_VALUE"
}

resource "aws_route53_record" "mail_from_mx" {
  zone_id = var.zone_id
  name    = "mail.example.com"
  type    = "MX"
  ttl     = 600
  records = ["10 feedback-smtp.ap-northeast-1.amazonses.com"]
}

resource "aws_route53_record" "mail_from_spf" {
  zone_id = var.zone_id
  name    = "mail.example.com"
  type    = "TXT"
  ttl     = 600
  records = ["v=spf1 include:amazonses.com ~all"]
}

# DMARC: bắt đầu p=none để theo dõi báo cáo, sau đó nâng lên quarantine/reject
resource "aws_route53_record" "dmarc" {
  zone_id = var.zone_id
  name    = "_dmarc.example.com"
  type    = "TXT"
  ttl     = 600
  records = ["v=DMARC1; p=quarantine; rua=mailto:dmarc-reports@example.com; adkim=r; aspf=r"]
}

# Configuration set: bounce/complaint → SNS, bật suppression
resource "aws_sesv2_configuration_set" "default" {
  configuration_set_name = "demo-prd-default"
  reputation_options {
    reputation_metrics_enabled = true
  }
  suppression_options {
    suppressed_reasons = ["BOUNCE", "COMPLAINT"]
  }
}

resource "aws_sesv2_configuration_set_event_destination" "sns" {
  configuration_set_name = aws_sesv2_configuration_set.default.configuration_set_name
  event_destination_name = "bounce-complaint-to-sns"
  event_destination {
    enabled              = true
    matching_event_types = ["BOUNCE", "COMPLAINT", "REJECT"]
    sns_destination {
      topic_arn = aws_sns_topic.ses_events.arn
    }
  }
}
```

**3. Xin production access:** **SES → Account dashboard → Request production access** → *Mail type*: Transactional, *Website URL*, mô tả use case (email xác nhận đăng ký, đặt lại mật khẩu; danh sách người nhận lấy từ người dùng tự đăng ký; cách xử lý bounce/complaint bằng SNS + suppression list). AWS thường trả lời trong 24 giờ. Mỗi **region** xin riêng.

**4. Gửi từ ứng dụng — API hay SMTP?**

| | **API (SDK, SESv2)** | **SMTP** (`email-smtp.ap-northeast-1.amazonaws.com:587`, STARTTLS) |
|---|---|---|
| Xác thực | **IAM role** (task role / instance role) — không có secret | **SMTP credentials** sinh từ một **IAM user** (access key quy đổi) → phải lưu secret |
| Hợp với | App chạy trên AWS | Phần mềm có sẵn chỉ hỗ trợ SMTP (WordPress plugin, hệ thống cũ) |
| Tính năng | Đầy đủ (configuration set, tags, template) | Header `X-SES-CONFIGURATION-SET` |

Task role cần:

```json
{
  "Effect": "Allow",
  "Action": ["ses:SendEmail", "ses:SendRawEmail"],
  "Resource": "*",
  "Condition": { "StringEquals": { "ses:FromAddress": "no-reply@example.com" } }
}
```

**Laravel** (`composer require aws/aws-sdk-php`), `.env` / Parameter Store:

```dotenv
MAIL_MAILER=ses            # hoặc ses-v2 (SES API v2)
MAIL_FROM_ADDRESS=no-reply@example.com
MAIL_FROM_NAME="Demo Shop"
AWS_DEFAULT_REGION=ap-northeast-1
# Không đặt AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY: SDK tự dùng task role
```

`config/services.php`:

```php
'ses' => [
    'region' => env('AWS_DEFAULT_REGION', 'ap-northeast-1'),
    'options' => [
        'ConfigurationSetName' => env('SES_CONFIGURATION_SET', 'demo-prd-default'),
    ],
],
```

Gửi mail qua **queue** (`Mail::to($user)->queue(new WelcomeMail($user))`) để request web không phải chờ SES — worker SQS ở [Phần XI](../11-du-an-thuc-chien/03-du-lieu-cache-search.md) xử lý.

**Node.js:**

```javascript
import { SESv2Client, SendEmailCommand } from "@aws-sdk/client-sesv2";

const ses = new SESv2Client({ region: "ap-northeast-1" });

await ses.send(new SendEmailCommand({
  FromEmailAddress: "no-reply@example.com",
  Destination: { ToAddresses: ["customer@example.net"] },
  ConfigurationSetName: "demo-prd-default",
  Content: {
    Simple: {
      Subject: { Data: "Xác nhận đăng ký", Charset: "UTF-8" },
      Body: {
        Html: { Data: "<p>Chào bạn, bấm vào liên kết để xác nhận.</p>", Charset: "UTF-8" },
        Text: { Data: "Chào bạn, mở liên kết để xác nhận.", Charset: "UTF-8" }
      }
    }
  }
}));
```

| Stack khác | Cách dùng |
|---|---|
| Django | `django-ses` (`EMAIL_BACKEND = "django_ses.SESBackend"`) |
| Spring Boot | Spring Cloud AWS SES (`SimpleEmailServiceMailSender`) hoặc SDK v2 `SesV2Client` |
| Go | `github.com/aws/aws-sdk-go-v2/service/sesv2` |

**5. Xử lý bounce/complaint:** SNS → SQS → worker đánh dấu `email_invalid_at` cho user, ngừng gửi. Đặt CloudWatch alarm cho `Reputation.BounceRate` > 5% và `Reputation.ComplaintRate` > 0.1% — SES có thể **tạm dừng quyền gửi** của account nếu bounce ~10% hoặc complaint ~0.5% (ngưỡng tham khảo, cập nhật: 12/2026).

> 📝 **Thi:** "Email transactional từ app trên AWS, chi phí thấp" → **SES**. "Không gửi được tới khách, chỉ gửi tới địa chỉ đã verify" → account đang ở **sandbox**. "Theo dõi bounce/complaint" → **configuration set + event destination (SNS/Firehose/EventBridge)**.

## Kiểm tra kết quả

```bash
# A — AMI mới nhất do pipeline tạo
aws ec2 describe-images --owners self --filters Name=tag:App,Values=demo-web \
  --query 'sort_by(Images,&CreationDate)[-1].[ImageId,Name,DeprecationTime]'

# B — Service Connect: từ trong task fe gọi api
aws ecs execute-command --cluster demo-prd-cluster --task <fe-task-id> --container fe \
  --interactive --command "wget -qO- http://api/up"
aws servicediscovery list-services   # thấy service "api" trong namespace demo-prd.local

# C — SES
aws sesv2 get-email-identity --email-identity example.com \
  --query '{verified:VerifiedForSendingStatus,dkim:DkimAttributes.Status,mailFrom:MailFromAttributes.MailFromDomainStatus}'
aws sesv2 get-account --query '{production:ProductionAccessEnabled,quota:SendQuota}'
aws sesv2 send-email --from-email-address no-reply@example.com \
  --destination ToAddresses=success@simulator.amazonses.com \
  --content 'Simple={Subject={Data=Test},Body={Text={Data=Hello}}}'
```

Địa chỉ `success@`, `bounce@`, `complaint@simulator.amazonses.com` là **mailbox simulator**: thử luồng bounce/complaint mà không ảnh hưởng reputation. Mở email thật trong Gmail → *Show original*: phải thấy `SPF: PASS`, `DKIM: PASS`, `DMARC: PASS`.

## Dọn dẹp tài nguyên

```bash
# A
aws imagebuilder delete-image-pipeline --image-pipeline-arn <arn>
aws ec2 deregister-image --image-id ami-xxx
aws ec2 delete-snapshot --snapshot-id snap-xxx      # snapshot của AMI
# B — tắt Service Connect: bỏ service_connect_configuration rồi apply; xoá namespace khi không còn service
aws servicediscovery delete-namespace --id <ns-id>
# C — identity không tốn tiền; xoá nếu không dùng
aws sesv2 delete-email-identity --email-identity example.com
aws sesv2 delete-configuration-set --configuration-set-name demo-prd-default
```

## Ghi nhớ cho kỳ thi

- Golden AMI tự động, vá định kỳ, test, phân phối nhiều region/account → **EC2 Image Builder**. Đa cloud / build trong CI → Packer.
- AMI cũ: **deprecate → disable → deregister + xoá snapshot**; chia sẻ AMI mã hoá CMK phải cấp quyền KMS key.
- Launch Template dùng AMI mới nhất không sửa template → `resolve:ssm:<parameter>`.
- Service-to-service trên ECS không cần load balancer, có retry/metric → **Service Connect**. **App Mesh đã ngừng hỗ trợ (30/09/2026)**.
- Service Connect: namespace Cloud Map, `portMappings.name` + `appProtocol`, client alias; client-only service cho bên chỉ gọi đi.
- SES sandbox: chỉ gửi tới địa chỉ đã verify, 200 email/ngày → xin **production access** (theo từng region).
- Deliverability: **DKIM + SPF (custom MAIL FROM) + DMARC**.
- Bounce/complaint → **configuration set event destination** + suppression list; reputation quá ngưỡng → SES tạm dừng gửi.
- App trên AWS gửi qua **SES API với IAM role**; SMTP cần SMTP credentials từ IAM user.

## Câu hỏi ôn tập

**1.** ASG mất 6 phút để instance mới sẵn sàng vì user data cài Node, nginx, agent và cập nhật OS. Khi traffic tăng đột ngột, scale-out quá chậm. Giải pháp lâu dài?

<details><summary>Đáp án</summary>

Dựng **golden AMI** (EC2 Image Builder pipeline chạy hằng tuần: update-linux + cài runtime + agent + test), Launch Template dùng AMI đó; user data chỉ còn lấy config/phiên bản app. Có thể bổ sung **warm pool** cho ASG.
</details>

**2.** Đội bảo mật yêu cầu mọi AMI dùng trong công ty phải được vá trong vòng 7 ngày kể từ khi Amazon Linux ra bản mới, được quét lỗ hổng và chia sẻ tới 20 account. Dịch vụ nào đáp ứng với ít công sức nhất?

<details><summary>Đáp án</summary>

**EC2 Image Builder**: pipeline với điều kiện chạy khi AMI gốc/component có bản cập nhật (`EXPRESSION_MATCH_AND_DEPENDENCY_UPDATES_AVAILABLE`), bước test + quét Amazon Inspector, distribution configuration chia sẻ cho Organization/OU, lifecycle policy dọn AMI cũ.
</details>

**3.** Service `fe` và `api` chạy trên cùng ECS cluster. Hiện `fe` gọi `api` qua public ALB, tốn tiền NAT và tăng độ trễ. Team muốn `fe` gọi `http://api` trong mạng nội bộ, có cân bằng tải và metric, không thêm load balancer. Làm gì?

<details><summary>Đáp án</summary>

Bật **ECS Service Connect** với một Cloud Map namespace: `api` là service công bố (port name, discovery name, client alias `api:80`), `fe` là client-only service trong cùng namespace; mở SG của `api` cho cổng container từ SG của `fe`; redeploy để task có proxy.
</details>

**4.** Ứng dụng mới deploy gửi email xác nhận thành công tới email của dev nhưng khách hàng không nhận được, SES trả lỗi `Email address is not verified`. Nguyên nhân?

<details><summary>Đáp án</summary>

Account SES đang ở **sandbox** (chỉ gửi tới địa chỉ/domain đã verify). Gửi yêu cầu **production access** cho region đó, kèm mô tả cách xử lý bounce/complaint.
</details>

**5.** Email từ `example.com` gửi qua SES đã có DKIM pass nhưng Gmail báo SPF không aligned và DMARC fail khi bật `aspf=s`. Cần cấu hình gì?

<details><summary>Đáp án</summary>

Cấu hình **custom MAIL FROM domain** (ví dụ `mail.example.com`) với bản ghi **MX** trỏ `feedback-smtp.<region>.amazonses.com` và **TXT** `v=spf1 include:amazonses.com ~all`. Khi đó envelope sender thuộc domain của bạn → SPF aligned.
</details>
