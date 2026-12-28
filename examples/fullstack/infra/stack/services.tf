locals {
  image = {
    for k, v in local.ecr_repos : k => "${module.ecr[k].repository_url}:${var.bootstrap_image_tag}"
  }

  # Cấu hình Laravel dùng chung cho api / worker / scheduler / task migrate
  php_environment = {
    APP_NAME           = var.project
    APP_ENV            = local.laravel_env
    APP_DEBUG          = "false"
    LOG_CHANNEL        = "stderr"
    LOG_LEVEL          = var.env == "prd" ? "info" : "debug"
    DB_CONNECTION      = "mysql"
    DB_PORT            = "3306"
    REDIS_CLIENT       = "phpredis"
    REDIS_SCHEME       = "tls"
    REDIS_PORT         = "6379"
    CACHE_STORE        = "redis"
    SESSION_DRIVER     = "redis"
    QUEUE_CONNECTION   = "sqs"
    FILESYSTEM_DISK    = "s3"
    AWS_DEFAULT_REGION = var.region
    OPENSEARCH_AUTH    = "sigv4"
  }

  php_secrets = merge(local.api_param_secrets, {
    APP_KEY     = aws_secretsmanager_secret.app_key.arn
    DB_USERNAME = "${module.rds.master_user_secret_arn}:username::"
    DB_PASSWORD = "${module.rds.master_user_secret_arn}:password::"
  })

  php_secret_arns   = [aws_secretsmanager_secret.app_key.arn, module.rds.master_user_secret_arn]
  api_param_arn_all = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/${var.project}/${var.env}/api/*"
  fe_param_arn_all  = "arn:aws:ssm:${var.region}:${local.account_id}:parameter/${var.project}/${var.env}/fe/*"

  common_service = {
    region           = var.region
    cluster_arn      = module.cluster.arn
    cluster_name     = module.cluster.name
    subnet_ids       = local.app_subnets
    assign_public_ip = var.tasks_in_public_subnets
    cpu_architecture = var.cpu_architecture
  }
}

# Quyền của code Laravel: S3 uploads, SQS jobs, OpenSearch
data "aws_iam_policy_document" "laravel" {
  statement {
    sid       = "S3Uploads"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${module.uploads.bucket_arn}/*"]
  }

  statement {
    sid       = "S3List"
    actions   = ["s3:ListBucket"]
    resources = [module.uploads.bucket_arn]
  }

  statement {
    sid = "SqsJobs"
    actions = [
      "sqs:SendMessage", "sqs:ReceiveMessage", "sqs:DeleteMessage",
      "sqs:ChangeMessageVisibility", "sqs:GetQueueAttributes", "sqs:GetQueueUrl",
    ]
    resources = [module.sqs.queue_arn]
  }

  statement {
    sid       = "OpenSearch"
    actions   = ["es:ESHttpGet", "es:ESHttpHead", "es:ESHttpPost", "es:ESHttpPut", "es:ESHttpDelete"]
    resources = ["${module.opensearch.domain_arn}/*"]
  }
}

# ---------------- fe: Next.js ----------------
module "fe" {
  source = "../modules/ecs-service"

  name             = local.name
  service_name     = "fe"
  region           = local.common_service.region
  cluster_arn      = local.common_service.cluster_arn
  cluster_name     = local.common_service.cluster_name
  subnet_ids       = local.common_service.subnet_ids
  assign_public_ip = local.common_service.assign_public_ip
  cpu_architecture = local.common_service.cpu_architecture

  security_group_ids = [aws_security_group.fe.id]
  cpu                = var.services.fe.cpu
  memory             = var.services.fe.memory
  desired_count      = var.services.fe.min
  min_capacity       = var.services.fe.min
  max_capacity       = var.services.fe.max
  use_fargate_spot   = var.use_fargate_spot

  containers = [{
    name         = "fe"
    image        = local.image["fe"]
    port         = 3000
    secrets      = local.fe_param_secrets
    health_check = ["CMD-SHELL", "node -e \"require('http').get('http://127.0.0.1:3000/api/health', r => process.exit(r.statusCode === 200 ? 0 : 1)).on('error', () => process.exit(1))\""]
  }]

  load_balancer = {
    target_group_arn = module.alb.fe_target_group_arn
    container_name   = "fe"
    container_port   = 3000
  }

  ssm_parameter_arns = [local.fe_param_arn_all]
  log_retention_days = var.log_retention_days
}

# ---------------- api: nginx + php-fpm ----------------
module "api" {
  source = "../modules/ecs-service"

  name             = local.name
  service_name     = "api"
  region           = local.common_service.region
  cluster_arn      = local.common_service.cluster_arn
  cluster_name     = local.common_service.cluster_name
  subnet_ids       = local.common_service.subnet_ids
  assign_public_ip = local.common_service.assign_public_ip
  cpu_architecture = local.common_service.cpu_architecture

  security_group_ids = [aws_security_group.api.id]
  cpu                = var.services.api.cpu
  memory             = var.services.api.memory
  desired_count      = var.services.api.min
  min_capacity       = var.services.api.min
  max_capacity       = var.services.api.max
  use_fargate_spot   = var.use_fargate_spot

  containers = [
    {
      name         = "nginx"
      image        = local.image["api-nginx"]
      port         = 8080
      health_check = ["CMD-SHELL", "wget -qO- http://127.0.0.1:8080/up >/dev/null || exit 1"]
      depends_on   = [{ container_name = "php", condition = "HEALTHY" }]
    },
    {
      name         = "php"
      image        = local.image["api-php"]
      environment  = local.php_environment
      secrets      = local.php_secrets
      health_check = ["CMD-SHELL", "SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET cgi-fcgi -bind -connect 127.0.0.1:9000 || exit 1"]
    },
  ]

  load_balancer = {
    target_group_arn = module.alb.api_target_group_arn
    container_name   = "nginx"
    container_port   = 8080
  }

  secret_arns        = local.php_secret_arns
  ssm_parameter_arns = [local.api_param_arn_all]
  task_role_policies = { laravel = data.aws_iam_policy_document.laravel.json }
  log_retention_days = var.log_retention_days
}

# ---------------- worker: queue:work sqs ----------------
module "worker" {
  source = "../modules/ecs-service"

  name             = local.name
  service_name     = "worker"
  region           = local.common_service.region
  cluster_arn      = local.common_service.cluster_arn
  cluster_name     = local.common_service.cluster_name
  subnet_ids       = local.common_service.subnet_ids
  assign_public_ip = local.common_service.assign_public_ip
  cpu_architecture = local.common_service.cpu_architecture

  security_group_ids = [aws_security_group.worker.id]
  cpu                = var.services.worker.cpu
  memory             = var.services.worker.memory
  desired_count      = var.services.worker.min
  min_capacity       = var.services.worker.min
  max_capacity       = var.services.worker.max
  use_fargate_spot   = var.use_fargate_spot

  containers = [{
    name        = "php"
    image       = local.image["api-php"]
    command     = ["php", "artisan", "queue:work", "sqs", "--sleep=3", "--tries=3", "--timeout=90", "--max-time=3600"]
    environment = local.php_environment
    secrets     = local.php_secrets
    # Fargate cho tối đa 120 giây sau SIGTERM -> job đang chạy kịp xong (--timeout=90)
    stop_timeout = 120
  }]

  secret_arns        = local.php_secret_arns
  ssm_parameter_arns = [local.api_param_arn_all]
  task_role_policies = { laravel = data.aws_iam_policy_document.laravel.json }
  log_retention_days = var.log_retention_days
}

# ---------------- scheduler: schedule:work, luôn đúng 1 bản ----------------
module "scheduler" {
  source = "../modules/ecs-service"

  name             = local.name
  service_name     = "scheduler"
  region           = local.common_service.region
  cluster_arn      = local.common_service.cluster_arn
  cluster_name     = local.common_service.cluster_name
  subnet_ids       = local.common_service.subnet_ids
  assign_public_ip = local.common_service.assign_public_ip
  cpu_architecture = local.common_service.cpu_architecture

  security_group_ids = [aws_security_group.worker.id]
  cpu                = 256
  memory             = 512
  desired_count      = 1
  min_capacity       = 1
  max_capacity       = 1
  use_fargate_spot   = false # bị thu hồi giữa chừng = lỡ lịch chạy

  # Không bao giờ có 2 scheduler cùng lúc (job cron chạy 2 lần)
  deployment_minimum_healthy_percent = 0
  deployment_maximum_percent         = 100

  containers = [{
    name        = "php"
    image       = local.image["api-php"]
    command     = ["php", "artisan", "schedule:work"]
    environment = local.php_environment
    secrets     = local.php_secrets
  }]

  secret_arns        = local.php_secret_arns
  ssm_parameter_arns = [local.api_param_arn_all]
  task_role_policies = { laravel = data.aws_iam_policy_document.laravel.json }
  log_retention_days = var.log_retention_days
}

# ---------------- api-oneoff: khuôn "cli" (chỉ php) cho migrate / artisan một lần ----------------
# Không có service: CI gọi `aws ecs run-task --task-definition demo-<env>-api-oneoff`.
# Không dùng demo-<env>-api vì task đó có 2 container essential (nginx chạy mãi -> task không dừng).
# Dùng lại execution/task role của worker (cùng quyền: secrets, S3, SQS, OpenSearch).
resource "aws_cloudwatch_log_group" "oneoff" {
  name              = "/ecs/${local.name}-api-oneoff"
  retention_in_days = var.log_retention_days
}

resource "aws_ecs_task_definition" "oneoff" {
  family                   = "${local.name}-api-oneoff"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = 256
  memory                   = 512
  execution_role_arn       = module.worker.execution_role_arn
  task_role_arn            = module.worker.task_role_arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([{
    name        = "php"
    image       = local.image["api-php"]
    essential   = true
    command     = ["php", "artisan", "about"] # CI ghi đè bằng ["php","artisan","migrate","--force"]
    environment = [for k, v in local.php_environment : { name = k, value = v }]
    secrets     = [for k, v in local.php_secrets : { name = k, valueFrom = v }]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.oneoff.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "php"
      }
    }
  }])

  lifecycle {
    # CI đăng ký revision mới với image mới; Terraform không kéo về revision cũ
    ignore_changes = [container_definitions]
  }
}
