variable "name" {
  description = "Tên repository, vd demo-web"
  type        = string
}

variable "create" {
  description = "true = tạo repo; false = dùng repo đã có (vd prd dùng chung repo do dev tạo, cùng account)"
  type        = bool
  default     = true
}

variable "keep_last_images" {
  type    = number
  default = 30
}

variable "force_delete" {
  description = "Cho phép xoá repo còn image (lab)"
  type        = bool
  default     = false
}
