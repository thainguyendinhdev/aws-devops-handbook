# Lab: VPC + EC2 bằng Terraform

> **Mục tiêu:**
> - Phần A: dựng 1 EC2 chạy web trong default VPC ([`01-ec2-basic`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/01-ec2-basic))
> - Phần B: tự dựng VPC 2 AZ + ALB + Auto Scaling Group ([`02-vpc-ec2`](https://github.com/thainguyendinhdev/aws-devops-handbook/tree/main/examples/terraform/02-vpc-ec2))
> - Đọc hiểu output `plan`, thử thay đổi và quan sát Terraform xử lý
>
> **Liên quan chứng chỉ:** Terraform Associate; SAA-C03 / SOA (VPC, ALB, ASG)
> **Chi phí lab:** Phần A: Free Tier (hoặc ~0.02 USD/giờ). Phần B: ~0.05 USD/giờ (ALB + 2 EC2), +0.062 USD/giờ nếu bật NAT Gateway

Chuẩn bị: đã làm chương [State & remote backend](03-state-backend.md) (có bucket state, tuỳ chọn) và `aws sts get-caller-identity` chạy được.

```bash
git clone https://github.com/thainguyendinhdev/aws-devops-handbook.git
cd aws-devops-handbook/examples/terraform
```

---

## Phần A — 01-ec2-basic

### Sơ đồ

```mermaid
flowchart LR
    U((Browser)) -->|HTTP :80| EC2
    subgraph DVPC["Default VPC"]
      subgraph SG["SG demo-ec2-basic-sg<br/>80 ← 0.0.0.0/0<br/>22 ← IP của bạn (tuỳ chọn)"]
        EC2["EC2 t3.micro · AL2023<br/>Nginx :80 → Node :3000"]
      end
    end
    EC2 -. IAM role .-> SSM[SSM Session Manager]
```

### Đọc code

| File | Nội dung |
|---|---|
| `versions.tf` | Terraform ≥ 1.10, AWS provider `~> 6.0`, `default_tags`, backend S3 (đang comment) |
| `variables.tf` | `region`, `name`, `instance_type`, `ssh_cidr` (có `validation`), `key_name`, `app_env` |
| `main.tf` | data AMI + default VPC, SG + rules, IAM role SSM, `aws_instance` |
| `user_data.sh.tftpl` | Script cài Node.js + Nginx, tạo systemd service |
| `outputs.tf` | `instance_id`, `public_ip`, `url`, `ssm_command` |

Ba điểm đáng chú ý trong `main.tf`:

```hcl
# 1. AMI luôn mới nhất, không hard-code ami-xxxx (ID khác nhau theo region)
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# 2. Rule SSH chỉ tạo khi bạn truyền ssh_cidr
resource "aws_vpc_security_group_ingress_rule" "ssh" {
  count       = var.ssh_cidr == null ? 0 : 1
  cidr_ipv4   = var.ssh_cidr
  # ...
}

# 3. Bảo mật mặc định tốt
resource "aws_instance" "web" {
  ami       = data.aws_ssm_parameter.al2023.value
  user_data = templatefile("${path.module}/user_data.sh.tftpl", { app_env = var.app_env })
  user_data_replace_on_change = true      # sửa script -> tạo lại máy

  metadata_options {
    http_tokens = "required"              # IMDSv2, chống SSRF đánh cắp credential
  }
  root_block_device {
    volume_type = "gp3"
    encrypted   = true
  }
}
```

`templatefile` thay `${app_env}` trong file `.tftpl`. Vì `$` trong JavaScript template literal cũng có `${...}`, trong file mẫu phải viết `$${os.hostname()}` để Terraform không hiểu nhầm.

### Thực hành

```bash
cd 01-ec2-basic
terraform init
terraform plan -var "ssh_cidr=$(curl -s https://checkip.amazonaws.com)/32" -out tfplan
```

Output plan (rút gọn):

```text
data.aws_ssm_parameter.al2023: Reading...
data.aws_vpc.default: Reading...
data.aws_vpc.default: Read complete after 0s [id=vpc-0a1b2c3d]

Terraform will perform the following actions:

  # aws_iam_instance_profile.ec2 will be created
  # aws_iam_role.ec2 will be created
  # aws_iam_role_policy_attachment.ssm will be created

  # aws_instance.web will be created
  + resource "aws_instance" "web" {
      + ami                    = (sensitive value)
      + instance_type          = "t3.micro"
      + public_ip              = (known after apply)
      + tags                   = { "Name" = "demo-ec2-basic" }
      + tags_all               = {
          + "ManagedBy" = "terraform"
          + "Name"      = "demo-ec2-basic"
          + "Project"   = "demo"
          + "Stack"     = "01-ec2-basic"
        }
      + metadata_options {
          + http_tokens = "required"
        }
      ...
    }

  # aws_security_group.web will be created
  # aws_vpc_security_group_egress_rule.all will be created
  # aws_vpc_security_group_ingress_rule.http will be created
  # aws_vpc_security_group_ingress_rule.ssh[0] will be created

Plan: 8 to add, 0 to change, 0 to destroy.

Changes to Outputs:
  + instance_id = (known after apply)
  + public_ip   = (known after apply)
  + url         = (known after apply)
```

Cách đọc:

- `(known after apply)`: giá trị AWS chỉ trả về sau khi tạo (IP, ID).
- `tags_all` = `tags` + `default_tags` của provider.
- `ami = (sensitive value)`: giá trị lấy từ SSM Parameter được đánh dấu sensitive.
- `-out tfplan` lưu plan; `apply tfplan` áp dụng **đúng** plan đó, không hỏi lại.

```bash
terraform apply tfplan
```

```text
aws_iam_role.ec2: Creating...
aws_security_group.web: Creating...
aws_security_group.web: Creation complete after 2s [id=sg-0123...]
...
aws_instance.web: Still creating... [10s elapsed]
aws_instance.web: Creation complete after 13s [id=i-0abc...]

Apply complete! Resources: 8 added, 0 changed, 0 destroyed.

Outputs:
instance_id = "i-0abc..."
public_ip   = "54.250.x.x"
url         = "http://ec2-54-250-x-x.ap-northeast-1.compute.amazonaws.com"
ssm_command = "aws ssm start-session --target i-0abc... --region ap-northeast-1"
```

### Kiểm tra kết quả

```bash
sleep 90   # đợi user_data cài xong
curl "$(terraform output -raw url)/health"
# {"status":"ok"}
curl -s "$(terraform output -raw url)" | head
# <h1>Hello from EC2</h1><p>host: ip-172-31-x-x...</p>

# Vào máy không cần SSH (cần Session Manager plugin cho AWS CLI)
$(terraform output -raw ssm_command)
sudo tail -50 /var/log/cloud-init-output.log
systemctl status demo-app nginx
```

### Thử thay đổi

| Thay đổi | Plan hiển thị | Vì sao |
|---|---|---|
| Thêm `Owner = "me"` vào `tags` của instance | `~ update in-place` | Tag sửa được tại chỗ |
| `-var instance_type=t3.small` | `~ update in-place` (máy bị stop/start) | Đổi type cần stop instance |
| Sửa nội dung `user_data.sh.tftpl` | `-/+ must be replaced` | Vì `user_data_replace_on_change = true` |
| Bỏ `-var ssh_cidr` | `- destroy` rule `ssh[0]` | `count` về 0 |

---

## Phần B — 02-vpc-ec2

### Sơ đồ

```mermaid
flowchart TB
    U((User)) -->|HTTP :80| ALB
    subgraph VPC["VPC 10.10.0.0/16"]
      IGW[Internet Gateway]
      subgraph AZa["AZ ap-northeast-1a"]
        PUBa["Public 10.10.0.0/24"]
        PRIVa["Private 10.10.10.0/24<br/>EC2"]
      end
      subgraph AZc["AZ ap-northeast-1c"]
        PUBc["Public 10.10.1.0/24"]
        PRIVc["Private 10.10.11.0/24<br/>EC2"]
      end
      ALB["ALB (public subnets)"]
      NAT["NAT Gateway<br/>(enable_nat_gateway = true)"]
    end
    ALB --> PRIVa & PRIVc
    PRIVa & PRIVc -.-> NAT -.-> IGW
    ASG["Auto Scaling Group<br/>min 2 · max 4 · CPU 50%"] -. quản lý .-> PRIVa & PRIVc
```

> 💡 **Mẹo tiết kiệm:** mặc định `enable_nat_gateway = false` — EC2 được đặt vào **public subnet** có public IP (để tải package), nhưng SG chỉ cho ALB truy cập port 80. Khi muốn giống production, bật `-var enable_nat_gateway=true`: EC2 chuyển sang private subnet, ra Internet qua NAT.

### Các khối chính

**Chia subnet bằng `cidrsubnet` + `for`:**

```hcl
locals {
  azs             = slice(data.aws_availability_zones.available.names, 0, var.az_count)
  public_subnets  = [for i, az in local.azs : cidrsubnet(var.vpc_cidr, 8, i)]        # .0.0/24, .1.0/24
  private_subnets = [for i, az in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 10)]   # .10.0/24, .11.0/24
  instance_subnet_ids = var.enable_nat_gateway ? aws_subnet.private[*].id : aws_subnet.public[*].id
}
```

**NAT Gateway có điều kiện:**

```hcl
resource "aws_nat_gateway" "this" {
  count         = var.enable_nat_gateway ? 1 : 0
  allocation_id = aws_eip.nat[0].id
  subnet_id     = aws_subnet.public[0].id
  depends_on    = [aws_internet_gateway.this]
}
```

**SG tham chiếu SG** — EC2 chỉ nhận traffic từ ALB:

```hcl
resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
}
```

**Launch Template + ASG + instance refresh:**

```hcl
resource "aws_autoscaling_group" "app" {
  min_size            = var.asg_min
  desired_capacity    = var.asg_desired
  max_size            = var.asg_max
  vpc_zone_identifier = local.instance_subnet_ids
  target_group_arns   = [aws_lb_target_group.app.arn]
  health_check_type   = "ELB"          # máy fail health check của ALB sẽ bị thay

  launch_template {
    id      = aws_launch_template.app.id
    version = aws_launch_template.app.latest_version
  }

  instance_refresh {                   # đổi launch template -> thay máy cuốn chiếu
    strategy = "Rolling"
    preferences { min_healthy_percentage = 50 }
  }
}
```

### Thực hành

```bash
cd ../02-vpc-ec2
terraform init
terraform plan
# Plan: 29 to add, 0 to change, 0 to destroy.
terraform apply
```

Mất khoảng 3–5 phút (ALB tạo lâu nhất).

### Kiểm tra kết quả

```bash
URL=$(terraform output -raw url)
for i in $(seq 1 6); do curl -s $URL | grep -o 'host: [^<]*'; done
# host: ip-10-10-0-23...
# host: ip-10-10-1-117...   <- ALB chia tải giữa 2 AZ

aws elbv2 describe-target-health \
  --target-group-arn $(aws elbv2 describe-target-groups --names demo-vpc-ec2-tg --query 'TargetGroups[0].TargetGroupArn' --output text) \
  --query 'TargetHealthDescriptions[].[Target.Id,TargetHealth.State]' --output table
```

**Thử tự phục hồi:** terminate 1 instance trong Console → sau ~1–2 phút ASG tạo máy mới, ALB tự đăng ký.

**Thử rolling update:** sửa chữ `Hello from EC2 (ASG)` trong `user_data.sh.tftpl` → `terraform apply` → launch template lên version mới, instance refresh thay lần lượt từng máy (xem tab *Instance refresh* của ASG).

**Thử bật NAT:**

```bash
terraform plan -var enable_nat_gateway=true
# + aws_eip.nat[0], + aws_nat_gateway.this[0], + aws_route.private_nat[0]
# ~ aws_autoscaling_group.app (vpc_zone_identifier đổi sang private subnet)
# ~ aws_launch_template.app (associate_public_ip_address = false)
```

## Dọn dẹp tài nguyên

```bash
cd examples/terraform/02-vpc-ec2 && terraform destroy
cd ../01-ec2-basic && terraform destroy
```

> ⚠️ **Cảnh báo:** Kiểm tra lại Console → EC2 → *Load Balancers*, *NAT gateways*, *Elastic IPs* trống. EIP không gắn vào gì vẫn tính tiền.

## Ghi nhớ cho kỳ thi Terraform Associate

- `terraform plan -out=file` + `terraform apply file` đảm bảo áp dụng đúng plan đã review (dùng trong CI).
- Ký hiệu plan: `+` create, `~` update in-place, `-` destroy, `-/+` replace (destroy trước), `+/-` replace (create trước, khi `create_before_destroy`).
- `(known after apply)` = giá trị chỉ biết sau khi tạo.
- Data source đọc lúc plan; nếu phụ thuộc tài nguyên chưa tạo thì đọc trễ đến lúc apply.
- `templatefile()` render template; escape `${` thành `$${`.
- `default_tags` ở provider → hiện trong `tags_all`.

## Câu hỏi ôn tập

1. Vì sao dùng `data "aws_ssm_parameter"` để lấy AMI thay vì ghi cứng `ami-0abc...`?
2. Bạn sửa `user_data` nhưng plan báo "No changes" với instance. Thiếu thuộc tính gì?
3. Plan hiển thị `~ aws_autoscaling_group.app` sau khi đổi launch template — các instance cũ có bị thay ngay không?
4. Trong 02-vpc-ec2, vì sao EC2 trong private subnet cần NAT Gateway?
5. Ký hiệu `+/-` khác `-/+` thế nào?

<details>
<summary>Đáp án</summary>

1. AMI ID khác nhau theo region và thay đổi mỗi lần AWS vá lỗi; SSM Parameter public luôn trỏ tới bản mới nhất.
2. Thiếu `user_data_replace_on_change = true`. Mặc định thay đổi user_data chỉ cập nhật thuộc tính (cần stop/start) và script không chạy lại vì cloud-init chỉ chạy lần boot đầu.
3. Có thay, nhưng cuốn chiếu nhờ `instance_refresh` (giữ ≥ 50% healthy). Không có `instance_refresh` thì chỉ máy mới tạo sau này mới dùng template mới.
4. Private subnet không có route ra Internet Gateway; NAT cho phép kết nối **chiều đi** (cài package, gọi API) mà không nhận kết nối từ ngoài vào.
5. `-/+`: xoá cũ rồi tạo mới (có downtime). `+/-`: tạo mới trước rồi xoá cũ (`create_before_destroy = true`).

</details>
