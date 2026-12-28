variable "name" {
  type = string
}

variable "visibility_timeout_seconds" {
  description = "Phải lớn hơn thời gian chạy job dài nhất (Laravel: --timeout của queue:work)"
  type        = number
  default     = 120
}

variable "max_receive_count" {
  description = "Job lỗi quá số lần này -> chuyển sang DLQ"
  type        = number
  default     = 5
}
