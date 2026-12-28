variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-northeast-1"
}

variable "name" {
  description = "Tên job, dùng làm tiền tố cho mọi tài nguyên (task family, schedule, log group...)"
  type        = string
  default     = "demo-dev-nightly-report"
}

variable "cluster_name" {
  description = "ECS cluster có sẵn (vd output ecs_cluster_name của examples/terraform/03-ecs-fargate)"
  type        = string
  default     = "demo-dev-cluster"
}

variable "subnet_ids" {
  description = "Subnet chạy task (private subnet nếu có NAT / VPC endpoints, public subnet nếu assign_public_ip = true)"
  type        = list(string)
}

variable "security_group_ids" {
  description = "Security group gắn vào task (job chỉ cần outbound)"
  type        = list(string)
}

variable "assign_public_ip" {
  description = "true khi chạy trong public subnet không có NAT (bản dev tiết kiệm)"
  type        = bool
  default     = false
}

variable "image" {
  description = "Image của job — thường là chính image app, chỉ khác command"
  type        = string
}

variable "command" {
  description = "Lệnh chạy job"
  type        = list(string)
  default     = ["node", "-e", "console.log('report started'); setTimeout(() => { console.log('report done'); process.exit(0) }, 5000)"]
}

variable "cpu" {
  description = "CPU units cho task Fargate"
  type        = number
  default     = 256
}

variable "memory" {
  description = "Memory (MiB) cho task Fargate"
  type        = number
  default     = 512
}

variable "schedule_expression" {
  description = "cron(...) / rate(...) / at(...) của EventBridge Scheduler"
  type        = string
  default     = "cron(0 2 * * ? *)"
}

variable "schedule_timezone" {
  description = "Múi giờ diễn giải cron"
  type        = string
  default     = "Asia/Tokyo"
}

variable "enabled" {
  description = "Bật/tắt schedule mà không xoá"
  type        = bool
  default     = true
}

variable "alert_email" {
  description = "Email nhận cảnh báo job lỗi (để trống = không tạo subscription)"
  type        = string
  default     = ""
}

variable "log_retention_days" {
  description = "Số ngày giữ log của job"
  type        = number
  default     = 30
}
