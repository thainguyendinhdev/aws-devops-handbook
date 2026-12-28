variable "aws_region" {
  description = "Region chứa ECR / ECS"
  type        = string
  default     = "ap-northeast-1"
}

variable "github_owner" {
  description = "User hoặc organization GitHub, ví dụ: thainguyendinhdev"
  type        = string
}

variable "github_repo" {
  description = "Tên repository chứa code app / Terraform, ví dụ: demo-web"
  type        = string
}

variable "name_prefix" {
  description = "Tiền tố tên tài nguyên. Quyền deploy chỉ áp dụng cho tài nguyên có tiền tố này."
  type        = string
  default     = "demo"
}

variable "create_oidc_provider" {
  description = "Mỗi account chỉ có 1 OIDC provider cho GitHub. Đặt false nếu account đã có."
  type        = bool
  default     = true
}

variable "deploy_subjects" {
  description = <<-EOT
    Các giá trị claim 'sub' được phép assume role deploy (sau tiền tố repo:OWNER/REPO:).
    Job có 'environment: prd' sẽ có sub = repo:OWNER/REPO:environment:prd (KHÔNG còn ref:...).
  EOT
  type        = list(string)
  default = [
    "ref:refs/heads/main",
    "environment:dev",
    "environment:prd",
  ]
}

variable "ecr_repository_names" {
  description = "Các ECR repository mà pipeline được push image"
  type        = list(string)
  default     = ["demo-web"]
}

variable "create_terraform_roles" {
  description = "Tạo thêm 2 role cho pipeline Terraform: plan (read-only) và apply"
  type        = bool
  default     = false
}

variable "tf_state_bucket" {
  description = "Tên S3 bucket chứa Terraform state (bắt buộc khi create_terraform_roles = true)"
  type        = string
  default     = ""
}
