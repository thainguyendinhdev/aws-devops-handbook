output "alb_dns_name" {
  value = module.alb.alb_dns_name
}

output "app_url" {
  value = local.app_url
}

output "api_url" {
  value = local.api_url
}

output "ecr_repository_urls" {
  value = { for k, m in module.ecr : k => m.repository_url }
}

output "ecs_cluster_name" {
  value = module.cluster.name
}

output "ecs_service_names" {
  value = {
    fe        = module.fe.service_name
    api       = module.api.service_name
    worker    = module.worker.service_name
    scheduler = module.scheduler.service_name
  }
}

output "task_definition_families" {
  value = {
    fe        = module.fe.task_definition_family
    api       = module.api.task_definition_family
    worker    = module.worker.task_definition_family
    scheduler = module.scheduler.task_definition_family
    oneoff    = aws_ecs_task_definition.oneoff.family
  }
}

output "migration_network" {
  description = "Dùng cho aws ecs run-task (task migrate)"
  value = {
    subnets          = local.app_subnets
    security_group   = aws_security_group.worker.id
    assign_public_ip = var.tasks_in_public_subnets ? "ENABLED" : "DISABLED"
  }
}

output "db_endpoint" {
  value = module.rds.address
}

output "db_secret_arn" {
  value = module.rds.master_user_secret_arn
}

output "app_key_secret_name" {
  value = aws_secretsmanager_secret.app_key.name
}

output "redis_endpoint" {
  value = module.redis.primary_endpoint
}

output "opensearch_endpoint" {
  value = module.opensearch.endpoint
}

output "sqs_queue_url" {
  value = module.sqs.queue_url
}

output "sqs_dlq_name" {
  value = module.sqs.dlq_name
}

output "uploads_bucket" {
  value = module.uploads.bucket_name
}

output "cloudfront_distribution_id" {
  value = var.enable_cloudfront ? module.cloudfront[0].distribution_id : null
}

# Copy vào GitHub > Settings > Environments > <env> > Variables
output "github_environment_variables" {
  value = {
    ECS_CLUSTER              = module.cluster.name
    MIGRATION_SUBNETS        = join(",", local.app_subnets)
    MIGRATION_SECURITY_GROUP = aws_security_group.worker.id
    MIGRATION_PUBLIC_IP      = var.tasks_in_public_subnets ? "ENABLED" : "DISABLED"
    APP_URL                  = local.app_url
    API_URL                  = local.api_url
    CLOUDFRONT_DISTRIBUTION  = var.enable_cloudfront ? module.cloudfront[0].distribution_id : ""
  }
}

# Dimension cho CloudWatch alarm của ALB (xem chương 11-06)
output "alb_arn_suffix" {
  value = module.alb.alb_arn_suffix
}

output "api_target_group_arn_suffix" {
  value = module.alb.api_target_group_arn_suffix
}

