variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-northeast-1"
}

variable "cluster_name" {
  description = "Tên EKS cluster"
  type        = string
  default     = "demo-eks"
}

variable "kubernetes_version" {
  description = "Phiên bản Kubernetes. Kiểm tra bản còn standard support: aws eks describe-cluster-versions"
  type        = string
  default     = "1.35"
}

variable "vpc_cidr" {
  description = "CIDR của VPC. EKS dùng IP của VPC cho từng Pod (VPC CNI) nên nên để rộng (/16)"
  type        = string
  default     = "10.20.0.0/16"
}

variable "node_instance_types" {
  description = "Instance type cho managed node group"
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_capacity_type" {
  description = "ON_DEMAND hoặc SPOT"
  type        = string
  default     = "ON_DEMAND"

  validation {
    condition     = contains(["ON_DEMAND", "SPOT"], var.node_capacity_type)
    error_message = "node_capacity_type phải là ON_DEMAND hoặc SPOT."
  }
}

variable "node_min_size" {
  type    = number
  default = 1
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 4
}

variable "single_nat_gateway" {
  description = "true = 1 NAT cho cả VPC (rẻ, hợp lab/dev). false = 1 NAT mỗi AZ (HA, prd)"
  type        = bool
  default     = true
}

variable "endpoint_public_access_cidrs" {
  description = "Dải IP được gọi Kubernetes API qua public endpoint. Nên giới hạn về IP văn phòng / máy bạn"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "admin_role_arns" {
  description = "IAM role (vd role SSO của team) được cấp quyền cluster-admin qua access entry"
  type        = list(string)
  default     = []
}
