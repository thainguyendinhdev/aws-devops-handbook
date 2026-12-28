data "aws_caller_identity" "current" {}

locals {
  name       = "${var.project}-${var.env}" # demo-dev
  account_id = data.aws_caller_identity.current.account_id

  https       = var.alb_certificate_arn != null
  scheme      = local.https ? "https" : "http"
  app_url     = var.app_domain != null ? "https://${var.app_domain}" : "${local.scheme}://${module.alb.alb_dns_name}"
  api_url     = var.api_domain != null ? "https://${var.api_domain}" : "${local.scheme}://${module.alb.alb_dns_name}"
  app_subnets = var.tasks_in_public_subnets ? module.network.public_subnet_ids : module.network.private_subnet_ids

  laravel_env = { dev = "development", stg = "staging", prd = "production" }[var.env]

  ecr_repos = {
    fe          = "${var.project}-fe"
    "api-php"   = "${var.project}-api-php"
    "api-nginx" = "${var.project}-api-nginx"
  }
}

# Dùng lại module network và ecr của examples/terraform/03-ecs-fargate
module "network" {
  source = "../../../terraform/03-ecs-fargate/modules/network"

  name               = local.name
  vpc_cidr           = var.vpc_cidr
  az_count           = var.az_count
  enable_nat_gateway = var.enable_nat_gateway
  single_nat_gateway = var.single_nat_gateway
}

module "ecr" {
  source   = "../../../terraform/03-ecs-fargate/modules/ecr"
  for_each = local.ecr_repos

  name         = each.value
  create       = var.create_ecr
  force_delete = !var.protect_data
}

module "alb" {
  source = "../modules/alb"

  name                  = local.name
  vpc_id                = module.network.vpc_id
  vpc_cidr              = module.network.vpc_cidr
  public_subnet_ids     = module.network.public_subnet_ids
  certificate_arn       = var.alb_certificate_arn
  api_domain            = var.api_domain
  deletion_protection   = var.protect_data
  require_origin_header = var.enable_cloudfront
  origin_verify_secret  = var.enable_cloudfront ? random_password.origin_verify[0].result : null
}

module "waf" {
  source = "../modules/waf"
  count  = var.enable_waf ? 1 : 0

  name    = local.name
  alb_arn = module.alb.alb_arn
}

module "cluster" {
  source = "../modules/ecs-cluster"

  name               = local.name
  container_insights = var.container_insights
}
