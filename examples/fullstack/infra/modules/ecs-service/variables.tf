variable "name" {
  description = "Tiền tố <project>-<env>, ví dụ demo-dev"
  type        = string
}

variable "service_name" {
  description = "fe | api | worker | scheduler -> service demo-dev-api"
  type        = string
}

variable "region" {
  type = string
}

variable "cluster_arn" {
  type = string
}

variable "cluster_name" {
  type = string
}

variable "subnet_ids" {
  type = list(string)
}

variable "security_group_ids" {
  description = "SG tạo sẵn ở stack/security.tf (ma trận cổng nằm một chỗ)"
  type        = list(string)
}

variable "assign_public_ip" {
  type    = bool
  default = false
}

variable "cpu" {
  type    = number
  default = 256
}

variable "memory" {
  type    = number
  default = 512
}

variable "cpu_architecture" {
  description = "X86_64 hoặc ARM64 (Graviton, rẻ hơn ~20%) — image phải build đúng kiến trúc"
  type        = string
  default     = "X86_64"
}

variable "containers" {
  description = "Danh sách container trong task (api có 2: nginx + php)"
  type = list(object({
    name         = string
    image        = string
    essential    = optional(bool, true)
    port         = optional(number)
    command      = optional(list(string))
    environment  = optional(map(string), {})
    secrets      = optional(map(string), {})
    health_check = optional(list(string))
    stop_timeout = optional(number, 30)
    depends_on = optional(list(object({
      container_name = string
      condition      = string # START | HEALTHY | COMPLETE | SUCCESS
    })), [])
  }))
}

variable "load_balancer" {
  description = "null với worker/scheduler (không nhận traffic)"
  type = object({
    target_group_arn = string
    container_name   = string
    container_port   = number
  })
  default = null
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
  default = 1
}

variable "cpu_target_percent" {
  type    = number
  default = 60
}

variable "deployment_minimum_healthy_percent" {
  description = "Scheduler đặt 0 để không bao giờ có 2 bản chạy song song"
  type        = number
  default     = 100
}

variable "use_fargate_spot" {
  type    = bool
  default = false
}

variable "secret_arns" {
  type    = list(string)
  default = []
}

variable "ssm_parameter_arns" {
  type    = list(string)
  default = []
}

variable "task_role_policies" {
  description = "Map tên policy -> JSON policy gắn vào task role"
  type        = map(string)
  default     = {}
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "deployment_maximum_percent" {
  description = "Scheduler: 100 (dừng bản cũ rồi mới chạy bản mới)"
  type        = number
  default     = 200
}
