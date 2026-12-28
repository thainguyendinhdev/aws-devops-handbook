output "oidc_provider_arn" {
  value = local.oidc_provider_arn
}

output "deploy_role_arn" {
  description = "Đặt vào GitHub variable AWS_ROLE_ARN"
  value       = aws_iam_role.deploy.arn
}

output "terraform_plan_role_arn" {
  description = "Đặt vào GitHub variable TF_PLAN_ROLE_ARN"
  value       = var.create_terraform_roles ? aws_iam_role.tf_plan[0].arn : null
}

output "terraform_apply_role_arn" {
  description = "Đặt vào GitHub variable TF_APPLY_ROLE_ARN (environment prd)"
  value       = var.create_terraform_roles ? aws_iam_role.tf_apply[0].arn : null
}
