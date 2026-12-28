# ---------- chung ----------
variable "project" {
  type    = string
  default = "demo"
}

variable "env" {
  description = "dev | stg | prd"
  type        = string
  validation {
    condition     = contains(["dev", "stg", "prd"], var.env)
    error_message = "env phải là dev, stg hoặc prd."
  }
}

variable "region" {
  type    = string
  default = "ap-northeast-1"
}

# ---------- mạng ----------
variable "vpc_cidr" {
  type = string
}

variable "az_count" {
  type    = number
  default = 2
}

variable "enable_nat_gateway" {
  type    = bool
  default = false
}

variable "single_nat_gateway" {
  type    = bool
  default = true
}

variable "tasks_in_public_subnets" {
  description = "true = task ECS ở public subnet + public IP (dev không NAT). prd: false"
  type        = bool
  default     = false
}

# ---------- domain / HTTPS ----------
variable "app_domain" {
  description = "vd app.example.com (null = truy cập qua DNS của ALB)"
  type        = string
  default     = null
}

variable "api_domain" {
  description = "vd api.example.com"
  type        = string
  default     = null
}

variable "alb_certificate_arn" {
  description = "ACM cert ở region của ALB, phủ app/api/origin (vd *.example.com)"
  type        = string
  default     = null
}

variable "enable_waf" {
  type    = bool
  default = false
}

variable "enable_cloudfront" {
  description = "FE đi qua CloudFront (cần alb_certificate_arn, cloudfront_certificate_arn, app_domain, origin_domain)"
  type        = bool
  default     = false
}

variable "cloudfront_certificate_arn" {
  description = "ACM cert ở us-east-1 cho app_domain"
  type        = string
  default     = null
}

variable "origin_domain" {
  description = "vd origin-app.example.com -> CNAME về ALB"
  type        = string
  default     = null
}

# ---------- ECR / image ----------
variable "create_ecr" {
  description = "Chỉ 1 môi trường (dev) tạo ECR; stg/prd dùng chung repo"
  type        = bool
  default     = false
}

variable "bootstrap_image_tag" {
  description = "Tag dùng cho revision task definition ĐẦU TIÊN. Sau đó CI/CD thay image."
  type        = string
  default     = "bootstrap"
}

# ---------- ECS ----------
variable "cpu_architecture" {
  type    = string
  default = "X86_64"
}

variable "use_fargate_spot" {
  type    = bool
  default = false
}

variable "services" {
  description = "Kích thước từng service"
  type = map(object({
    cpu    = number
    memory = number
    min    = number
    max    = number
  }))
  default = {
    fe     = { cpu = 256, memory = 512, min = 1, max = 1 }
    api    = { cpu = 512, memory = 1024, min = 1, max = 1 }
    worker = { cpu = 256, memory = 512, min = 1, max = 1 }
  }
}

variable "container_insights" {
  type    = string
  default = "disabled"
}

variable "log_retention_days" {
  type    = number
  default = 14
}

# ---------- dữ liệu ----------
variable "db_instance_class" {
  type    = string
  default = "db.t4g.micro"
}

variable "db_multi_az" {
  type    = bool
  default = false
}

variable "db_backup_retention_days" {
  type    = number
  default = 1
}

variable "db_require_tls" {
  type    = bool
  default = false
}

variable "protect_data" {
  description = "Bật deletion protection cho ALB/RDS, không force_destroy S3 (stg/prd)"
  type        = bool
  default     = false
}

variable "redis_node_type" {
  type    = string
  default = "cache.t4g.micro"
}

variable "redis_num_cache_clusters" {
  type    = number
  default = 1
}

variable "opensearch_instance_type" {
  type    = string
  default = "t3.small.search"
}

variable "opensearch_instance_count" {
  type    = number
  default = 1
}

variable "opensearch_volume_size" {
  type    = number
  default = 10
}

variable "opensearch_create_service_linked_role" {
  type    = bool
  default = false
}

# ---------- CI/CD ----------
variable "github_actions_role_name" {
  description = "Tên role OIDC (examples/terraform/04-github-oidc). null = không gắn quyền bổ sung"
  type        = string
  default     = null
}
