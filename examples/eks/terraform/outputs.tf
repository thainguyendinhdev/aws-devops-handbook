output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "cluster_version" {
  value = module.eks.cluster_version
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "configure_kubectl" {
  description = "Lệnh cấu hình kubectl"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "aws_lb_controller_role_arn" {
  value = module.aws_lb_controller_pod_identity.iam_role_arn
}

output "external_secrets_role_arn" {
  value = module.external_secrets_pod_identity.iam_role_arn
}
