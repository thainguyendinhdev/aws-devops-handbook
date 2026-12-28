variable "name" {
  description = "Tiền tố tên, vd demo-dev"
  type        = string
}

variable "vpc_cidr" {
  type = string
}

variable "az_count" {
  type    = number
  default = 2
}

variable "enable_nat_gateway" {
  description = "Tạo NAT Gateway cho private subnet"
  type        = bool
  default     = false
}

variable "single_nat_gateway" {
  description = "true = 1 NAT dùng chung (rẻ), false = 1 NAT mỗi AZ (HA)"
  type        = bool
  default     = true
}
