variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "name" {
  description = "Tiền tố tên tài nguyên"
  type        = string
  default     = "demo-ec2-basic"
}

variable "instance_type" {
  type    = string
  default = "t3.micro"
}

variable "ssh_cidr" {
  description = "CIDR được SSH vào (vd \"203.0.113.10/32\" = IP của bạn). Để null nếu chỉ dùng SSM Session Manager"
  type        = string
  default     = null

  validation {
    condition     = var.ssh_cidr == null || can(cidrhost(var.ssh_cidr, 0))
    error_message = "ssh_cidr phải là CIDR hợp lệ, ví dụ 203.0.113.10/32."
  }
}

variable "key_name" {
  description = "Tên EC2 key pair có sẵn (tuỳ chọn, chỉ cần khi SSH)"
  type        = string
  default     = null
}

variable "app_env" {
  type    = string
  default = "lab"
}
