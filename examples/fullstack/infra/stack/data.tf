module "rds" {
  source = "../modules/rds-mysql"

  name                       = local.name
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = local.backend_sgs
  instance_class             = var.db_instance_class
  multi_az                   = var.db_multi_az
  backup_retention_period    = var.db_backup_retention_days
  deletion_protection        = var.protect_data
  require_secure_transport   = var.db_require_tls
}

module "redis" {
  source = "../modules/elasticache"

  name                       = local.name
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = local.backend_sgs
  node_type                  = var.redis_node_type
  num_cache_clusters         = var.redis_num_cache_clusters
  snapshot_retention_limit   = var.protect_data ? 3 : 0
  apply_immediately          = !var.protect_data
}

module "opensearch" {
  source = "../modules/opensearch"

  name                       = local.name
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = local.backend_sgs
  allowed_role_arns          = [module.api.task_role_arn, module.worker.task_role_arn, module.scheduler.task_role_arn]
  instance_type              = var.opensearch_instance_type
  instance_count             = var.opensearch_instance_count
  volume_size                = var.opensearch_volume_size
  create_service_linked_role = var.opensearch_create_service_linked_role
}

module "sqs" {
  source = "../modules/sqs"

  name = local.name
}

module "uploads" {
  source = "../modules/s3-uploads"

  name                 = local.name
  force_destroy        = !var.protect_data
  cors_allowed_origins = [local.app_url]
}

# ---------- Secret & cấu hình ----------
# APP_KEY: Terraform chỉ tạo "vỏ" secret, giá trị đặt bằng CLI -> không nằm trong state.
#   aws secretsmanager put-secret-value --secret-id demo/dev/api/app-key \
#     --secret-string "base64:$(openssl rand -base64 32)"
resource "aws_secretsmanager_secret" "app_key" {
  name                    = "${var.project}/${var.env}/api/app-key"
  recovery_window_in_days = var.protect_data ? 30 : 0
}

# Giá trị lấy từ hạ tầng -> Terraform ghi vào Parameter Store /demo/<env>/api/*
locals {
  api_params = merge({
    APP_URL                 = local.api_url
    DB_HOST                 = module.rds.address
    DB_DATABASE             = module.rds.db_name
    REDIS_HOST              = module.redis.primary_endpoint
    SQS_PREFIX              = "https://sqs.${var.region}.amazonaws.com/${local.account_id}"
    SQS_QUEUE               = module.sqs.queue_name
    AWS_BUCKET              = module.uploads.bucket_name
    OPENSEARCH_HOST         = "https://${module.opensearch.endpoint}"
    OPENSEARCH_INDEX_PREFIX = "${var.env}_"
    }, var.db_require_tls ? {
    # CA bundle được ADD sẵn trong image php (backend/docker/php/Dockerfile)
    MYSQL_ATTR_SSL_CA = "/etc/ssl/certs/rds-global-bundle.pem"
  } : {})
  fe_params = {
    API_URL = local.api_url # gọi API phía server (SSR). Biến NEXT_PUBLIC_* thì nướng lúc build
  }
}

resource "aws_ssm_parameter" "api" {
  for_each = local.api_params

  name  = "/${var.project}/${var.env}/api/${each.key}"
  type  = "String"
  value = each.value
}

resource "aws_ssm_parameter" "fe" {
  for_each = local.fe_params

  name  = "/${var.project}/${var.env}/fe/${each.key}"
  type  = "String"
  value = each.value
}

# Parameter do NGƯỜI thêm tay (MAIL_*, API key bên thứ ba...) dưới cùng path:
# lần apply sau sẽ tự được đưa vào task definition.
data "aws_ssm_parameters_by_path" "api" {
  path            = "/${var.project}/${var.env}/api"
  with_decryption = false
}

data "aws_ssm_parameters_by_path" "fe" {
  path            = "/${var.project}/${var.env}/fe"
  with_decryption = false
}

locals {
  api_param_secrets = merge(
    { for i, n in data.aws_ssm_parameters_by_path.api.names : reverse(split("/", n))[0] => data.aws_ssm_parameters_by_path.api.arns[i] },
    { for k, p in aws_ssm_parameter.api : k => p.arn },
  )
  fe_param_secrets = merge(
    { for i, n in data.aws_ssm_parameters_by_path.fe.names : reverse(split("/", n))[0] => data.aws_ssm_parameters_by_path.fe.arns[i] },
    { for k, p in aws_ssm_parameter.fe : k => p.arn },
  )
}
