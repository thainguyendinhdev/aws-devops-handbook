locals {
  # Quy ước đặt tên: <project>-<env>-<thành phần>
  #   cluster: demo-dev-cluster | service: demo-dev-web | task family: demo-dev-web | log group: /ecs/demo-dev-web
  name = "${var.project}-${var.env}"

  # Cấu hình app lưu ở Parameter Store: /<project>/<env>/web/<TÊN_BIẾN>
  # Mỗi parameter dưới path này thành 1 biến môi trường của container (khối "secrets" của task definition).
  param_path = "/${var.project}/${var.env}/web"
  app_params = {
    for i, n in data.aws_ssm_parameters_by_path.web.names :
    reverse(split("/", n))[0] => data.aws_ssm_parameters_by_path.web.arns[i]
  }
}

data "aws_caller_identity" "current" {}

# with_decryption = false: SecureString không bị giải mã vào state, ECS tự giải mã lúc task khởi động
data "aws_ssm_parameters_by_path" "web" {
  path            = local.param_path
  recursive       = false
  with_decryption = false
}

module "network" {
  source = "../../modules/network"

  name               = local.name
  vpc_cidr           = var.vpc_cidr
  az_count           = var.az_count
  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = var.single_nat_gateway
}

module "ecr" {
  source = "../../modules/ecr"

  name         = var.ecr_repository_name
  create       = var.create_ecr
  force_delete = var.env != "prd"
}

module "alb" {
  source = "../../modules/alb"

  name                = local.name
  vpc_id              = module.network.vpc_id
  public_subnet_ids   = module.network.public_subnet_ids
  target_port         = var.container_port
  certificate_arn     = var.certificate_arn
  deletion_protection = var.env == "prd"
}

module "rds" {
  source = "../../modules/rds"
  count  = var.enable_rds ? 1 : 0

  name                       = local.name
  vpc_id                     = module.network.vpc_id
  private_subnet_ids         = module.network.private_subnet_ids
  allowed_security_group_ids = [module.ecs_service.security_group_id]
  instance_class             = var.db_instance_class
  multi_az                   = var.db_multi_az
  backup_retention_period    = var.db_backup_retention_days
  deletion_protection        = var.env == "prd"
  skip_final_snapshot        = var.env != "prd"
}

module "ecs_service" {
  source = "../../modules/ecs-service"

  name   = local.name
  region = var.region
  vpc_id = module.network.vpc_id

  # Không có NAT -> task chạy ở public subnet + public IP để pull image từ ECR
  subnet_ids       = var.tasks_in_public_subnets ? module.network.public_subnet_ids : module.network.private_subnet_ids
  assign_public_ip = var.tasks_in_public_subnets

  alb_security_group_id = module.alb.security_group_id
  target_group_arn      = module.alb.target_group_arn

  image          = "${module.ecr.repository_url}:${var.image_tag}"
  container_port = var.container_port
  cpu            = var.task_cpu
  memory         = var.task_memory

  desired_count    = var.desired_count
  min_capacity     = var.min_capacity
  max_capacity     = var.max_capacity
  use_fargate_spot = var.use_fargate_spot

  environment = merge(
    { APP_ENV = var.env },
    var.enable_rds ? {
      DB_HOST = module.rds[0].address
      DB_PORT = tostring(module.rds[0].port)
      DB_NAME = module.rds[0].db_name
    } : {}
  )

  # Secret do RDS quản lý có dạng JSON {"username": "...", "password": "..."}
  secrets = merge(
    local.app_params,
    var.enable_rds ? {
      DB_USER     = "${module.rds[0].master_user_secret_arn}:username::"
      DB_PASSWORD = "${module.rds[0].master_user_secret_arn}:password::"
    } : {}
  )
  secret_arns        = var.enable_rds ? [module.rds[0].master_user_secret_arn] : []
  ssm_parameter_arns = ["arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter${local.param_path}/*"]

  log_retention_days        = var.log_retention_days
  enable_container_insights = var.env == "prd"
}
