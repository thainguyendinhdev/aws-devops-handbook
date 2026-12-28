# 01-ec2-basic

Một EC2 (Amazon Linux 2023) trong **default VPC**, chạy app Node.js sau Nginx. Bài Terraform đầu tiên — xem giải thích từng bước ở chương [Lab: VPC + EC2 bằng Terraform](../../../src/07-terraform/04-lab-vpc-ec2.md).

| Tài nguyên | Ghi chú |
|---|---|
| `aws_security_group` + rules | 80 từ mọi nơi; 22 chỉ khi đặt `ssh_cidr` |
| `aws_iam_role` + instance profile | `AmazonSSMManagedInstanceCore` → vào máy bằng Session Manager |
| `aws_instance` | AMI lấy từ SSM Parameter, IMDSv2 bắt buộc, EBS gp3 mã hoá |

```bash
terraform init
terraform apply -var "ssh_cidr=$(curl -s https://checkip.amazonaws.com)/32"
curl "$(terraform output -raw url)"          # đợi ~1–2 phút cho user_data chạy xong
curl "$(terraform output -raw url)/health"
terraform destroy
```

**Chi phí:** `t3.micro` nằm trong Free Tier (tài khoản đủ điều kiện); ngoài Free Tier ≈ 0.0136 USD/giờ ở Tokyo + public IPv4 0.005 USD/giờ.
