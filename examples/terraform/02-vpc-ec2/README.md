# 02-vpc-ec2

VPC tự dựng (2 AZ, public + private subnet) + ALB + Auto Scaling Group chạy app Node.js.

```mermaid
flowchart TB
    U((User)) --> ALB
    subgraph VPC["VPC 10.10.0.0/16"]
      subgraph PUB["Public subnets (2 AZ)"]
        ALB[ALB :80]
        NAT[NAT Gateway<br/>tuỳ chọn]
      end
      subgraph PRIV["Private subnets (2 AZ)"]
        EC2a[EC2 AZ-a]
        EC2c[EC2 AZ-c]
      end
    end
    ALB --> EC2a & EC2c
    EC2a & EC2c -.->|dnf install| NAT --> IGW[Internet Gateway]
```

| Biến | Mặc định | Ý nghĩa |
|---|---|---|
| `enable_nat_gateway` | `false` | `false`: EC2 đặt ở public subnet (rẻ, để học). `true`: EC2 ở private subnet + 1 NAT Gateway (giống production) |
| `az_count` | `2` | Số AZ |
| `asg_min/desired/max` | `2/2/4` | Kích thước ASG |

```bash
terraform init
terraform apply                              # hoặc -var enable_nat_gateway=true
curl "$(terraform output -raw url)"          # F5 nhiều lần: hostname đổi giữa 2 instance
terraform destroy
```

**Chi phí ước tính (Tokyo):** ALB ~0.0243 USD/giờ + LCU, 2 × t3.micro, NAT Gateway ~0.062 USD/giờ + 0.062 USD/GB nếu bật. Nhớ `terraform destroy`.
