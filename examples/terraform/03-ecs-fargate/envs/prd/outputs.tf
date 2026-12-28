output "alb_dns_name" {
  value = module.alb.alb_dns_name
}

output "app_url" {
  value = "${var.certificate_arn == null ? "http" : "https"}://${module.alb.alb_dns_name}"
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}

output "ecs_cluster_name" {
  value = module.ecs_service.cluster_name
}

output "ecs_service_name" {
  value = module.ecs_service.service_name
}

output "task_definition_family" {
  value = module.ecs_service.task_definition_family
}

output "container_name" {
  value = "web"
}

output "log_group_name" {
  value = module.ecs_service.log_group_name
}

output "execution_role_arn" {
  value = module.ecs_service.execution_role_arn
}

output "task_role_arn" {
  value = module.ecs_service.task_role_arn
}

output "db_endpoint" {
  value = var.enable_rds ? module.rds[0].endpoint : null
}

output "db_secret_arn" {
  value = var.enable_rds ? module.rds[0].master_user_secret_arn : null
}
