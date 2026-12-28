variable "region" {
  type    = string
  default = "ap-northeast-1"
}

variable "project" {
  type    = string
  default = "demo"
}

variable "env" {
  type    = string
  default = "prd"

  validation {
    condition     = contains(["dev", "stg", "prd"], var.env)
    error_message = "env phải là dev, stg hoặc prd."
  }
}

# ---------- Network ----------
variable "vpc_cidr" {
  type    = string
  default = "10.30.0.0/16"
}

variable "az_count" {
  type    = number
  default = 2
}

variable "enable_nat_gateway" {
  type    = bool
  default = true
}

variable "single_nat_gateway" {
  type    = bool
  default = false
}

variable "tasks_in_public_subnets" {
  description = "true = task ở public subnet + public IP (không cần NAT, rẻ). false = private subnet (cần NAT hoặc VPC endpoints)"
  type        = bool
  default     = false

  validation {
    condition     = var.tasks_in_public_subnets || var.enable_nat_gateway
    error_message = "Task ở private subnet cần enable_nat_gateway = true (hoặc tự thêm VPC endpoints cho ECR/Logs/S3/Secrets Manager)."
  }
}

# ---------- ALB ----------
variable "certificate_arn" {
  description = "ACM certificate ARN cùng region với ALB. null = chỉ HTTP"
  type        = string
  default     = null
}

# ---------- ECR / image ----------
variable "ecr_repository_name" {
  type    = string
  default = "demo-web"
}

variable "create_ecr" {
  description = "dev tạo repo; prd cùng account đặt false để dùng lại repo"
  type        = bool
  default     = false
}

variable "image_tag" {
  description = "Tag image dùng cho revision task definition đầu tiên. Sau đó CI/CD deploy tag mới"
  type        = string
  default     = "v1"
}

# ---------- ECS ----------
variable "container_port" {
  type    = number
  default = 3000
}

variable "task_cpu" {
  type    = number
  default = 512
}

variable "task_memory" {
  type    = number
  default = 1024
}

variable "desired_count" {
  type    = number
  default = 2
}

variable "min_capacity" {
  type    = number
  default = 2
}

variable "max_capacity" {
  type    = number
  default = 6
}

variable "use_fargate_spot" {
  type    = bool
  default = false
}

variable "log_retention_days" {
  type    = number
  default = 90
}

# ---------- RDS ----------
variable "enable_rds" {
  type    = bool
  default = true
}

variable "db_instance_class" {
  type    = string
  default = "db.t4g.small"
}

variable "db_multi_az" {
  type    = bool
  default = true
}

variable "db_backup_retention_days" {
  type    = number
  default = 7
}
