variable "name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "private_subnet_ids" {
  type = list(string)
}

variable "allowed_security_group_ids" {
  type = map(string)
}

variable "allowed_role_arns" {
  description = "IAM role (task role) được phép gọi OpenSearch API"
  type        = list(string)
}

variable "engine_version" {
  type    = string
  default = "OpenSearch_2.19"
}

variable "instance_type" {
  type    = string
  default = "t3.small.search"
}

variable "instance_count" {
  description = "1 = dev. >= 2 (số chẵn) = chia 2 AZ"
  type        = number
  default     = 1
}

variable "dedicated_master_count" {
  description = "0 = không có master riêng. Production lớn: 3"
  type        = number
  default     = 0
}

variable "dedicated_master_type" {
  type    = string
  default = "m6g.large.search"
}

variable "volume_size" {
  description = "GiB mỗi node"
  type        = number
  default     = 10
}

variable "create_service_linked_role" {
  type    = bool
  default = false
}
