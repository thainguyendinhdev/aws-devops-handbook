variable "name" {
  type = string
}

variable "alb_arn" {
  type = string
}

variable "rate_limit_per_5min" {
  description = "Số request tối đa mỗi IP trong 5 phút"
  type        = number
  default     = 2000
}
