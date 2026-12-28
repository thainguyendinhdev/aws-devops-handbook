variable "name" {
  type = string
}

variable "versioning" {
  type    = bool
  default = true
}

variable "force_destroy" {
  description = "true chỉ cho dev: destroy xoá cả object"
  type        = bool
  default     = false
}

variable "cors_allowed_origins" {
  type    = list(string)
  default = []
}
