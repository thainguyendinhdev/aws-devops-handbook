variable "name" {
  type = string
}

variable "app_domain" {
  description = "vd app.example.com"
  type        = string
}

variable "origin_domain" {
  description = "Tên DNS trỏ về ALB, có trong cert của ALB (vd origin-app.example.com)"
  type        = string
}

variable "certificate_arn_us_east_1" {
  description = "Cert ACM cho CloudFront BẮT BUỘC ở us-east-1"
  type        = string
}

variable "origin_verify_secret" {
  type      = string
  sensitive = true
}

variable "web_acl_arn" {
  type    = string
  default = null
}

variable "price_class" {
  description = "PriceClass_200 gồm châu Á; PriceClass_All đắt nhất"
  type        = string
  default     = "PriceClass_200"
}
