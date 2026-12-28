variable "name" {
  description = "Tiền tố, vd demo-dev -> cluster demo-dev-cluster, service demo-dev-web"
  type        = string
}

variable "service_name" {
  description = "Hậu tố tên service"
  type        = string
  default     = "web"
}

variable "region" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Subnet chạy task (private nếu có NAT, public nếu không)"
  type        = list(string)
}

variable "assign_public_ip" {
  description = "true khi task chạy ở public subnet không có NAT (để pull image từ ECR)"
  type        = bool
  default     = false
}

variable "alb_security_group_id" {
  type = string
}

variable "target_group_arn" {
  type = string
}

variable "image" {
  description = "URI image đầy đủ, vd 123456789012.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:1.0.0"
  type        = string
}

variable "container_port" {
  type    = number
  default = 3000
}

variable "cpu" {
  description = "Fargate CPU units (256 = 0.25 vCPU)"
  type        = number
  default     = 256
}

variable "memory" {
  description = "MiB"
  type        = number
  default     = 512
}

variable "cpu_architecture" {
  description = "X86_64 hoặc ARM64 (Graviton, rẻ hơn ~20% — image phải build cho arm64)"
  type        = string
  default     = "X86_64"
}

variable "desired_count" {
  type    = number
  default = 1
}

variable "min_capacity" {
  type    = number
  default = 1
}

variable "max_capacity" {
  type    = number
  default = 4
}

variable "cpu_target_percent" {
  type    = number
  default = 60
}

variable "use_fargate_spot" {
  description = "Chạy trên FARGATE_SPOT (rẻ tới ~70%, có thể bị thu hồi) — hợp cho dev"
  type        = bool
  default     = false
}

variable "environment" {
  description = "Biến môi trường thường (không bí mật)"
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Map tên biến -> ARN secret (Secrets Manager, có thể kèm :json-key::) hoặc SSM parameter"
  type        = map(string)
  default     = {}
}

variable "secret_arns" {
  description = "ARN các secret (không kèm json-key) để cấp quyền GetSecretValue cho execution role"
  type        = list(string)
  default     = []
}

variable "ssm_parameter_arns" {
  description = "ARN các SSM parameter (có thể dùng wildcard, vd .../parameter/demo/dev/web/*) để cấp quyền ssm:GetParameters cho execution role"
  type        = list(string)
  default     = []
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "enable_container_insights" {
  type    = bool
  default = false
}
