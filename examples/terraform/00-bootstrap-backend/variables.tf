variable "region" {
  description = "Region đặt bucket chứa state"
  type        = string
  default     = "ap-northeast-1"
}

variable "bucket_prefix" {
  description = "Tiền tố tên bucket. Tên đầy đủ = <prefix>-<account_id>-<region> để đảm bảo duy nhất toàn cầu"
  type        = string
  default     = "demo-tfstate"
}

variable "noncurrent_version_retention_days" {
  description = "Số ngày giữ các phiên bản cũ của file state"
  type        = number
  default     = 90
}

variable "force_destroy" {
  description = "Cho phép terraform destroy xoá bucket kể cả khi còn object. Chỉ bật khi học/lab"
  type        = bool
  default     = false
}
