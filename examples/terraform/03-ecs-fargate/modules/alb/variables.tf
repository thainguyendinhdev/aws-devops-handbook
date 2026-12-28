variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "target_port" {
  description = "Port container lắng nghe"
  type        = number
  default     = 3000
}

variable "health_check_path" {
  type    = string
  default = "/health"
}

variable "certificate_arn" {
  description = "ARN chứng chỉ ACM. Có giá trị -> tạo listener 443 và redirect 80 -> 443"
  type        = string
  default     = null
}

variable "deletion_protection" {
  type    = bool
  default = false
}
