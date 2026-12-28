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

variable "engine_version" {
  type    = string
  default = "8.0"
}

variable "node_type" {
  type    = string
  default = "cache.t4g.micro"
}

variable "num_cache_clusters" {
  description = "1 = không replica (dev). >= 2 = có failover Multi-AZ (prd)"
  type        = number
  default     = 1
}

variable "snapshot_retention_limit" {
  type    = number
  default = 0
}

variable "apply_immediately" {
  type    = bool
  default = true
}
