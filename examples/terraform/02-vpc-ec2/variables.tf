variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "name" {
  type    = string
  default = "demo-vpc-ec2"
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "az_count" {
  description = "Số AZ sử dụng (2 là đủ cho lab, tối thiểu để ALB hoạt động)"
  type        = number
  default     = 2

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count phải là 2 hoặc 3."
  }
}

variable "enable_nat_gateway" {
  description = <<-EOT
    true  = EC2 nằm trong private subnet, ra Internet qua 1 NAT Gateway (~45 USD/tháng).
    false = EC2 nằm trong public subnet có public IP (rẻ, chỉ để học). SG vẫn chỉ cho ALB vào.
  EOT
  type        = bool
  default     = false
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "asg_min" {
  type    = number
  default = 2
}

variable "asg_desired" {
  type    = number
  default = 2
}

variable "asg_max" {
  type    = number
  default = 4
}
