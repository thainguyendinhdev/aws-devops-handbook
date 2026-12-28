variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "vpc_cidr" {
  description = "ALB chỉ cần đi ra trong VPC (tới task)"
  type        = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "certificate_arn" {
  description = "ACM cert cùng region với ALB (vd *.example.com). null = chỉ HTTP"
  type        = string
  default     = null
}

variable "api_domain" {
  description = "vd api.example.com. null = chỉ dùng path /api/*"
  type        = string
  default     = null
}

variable "fe_health_check_path" {
  type    = string
  default = "/api/health"
}

variable "deletion_protection" {
  type    = bool
  default = false
}

variable "require_origin_header" {
  description = "true khi FE đứng sau CloudFront (cần certificate_arn): ALB chỉ chuyển tới FE nếu có header X-Origin-Verify đúng"
  type        = bool
  default     = false
}

variable "origin_verify_secret" {
  type      = string
  default   = null
  sensitive = true
}
