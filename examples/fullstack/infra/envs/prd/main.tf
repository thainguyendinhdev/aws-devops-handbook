# prd: Multi-AZ mọi tầng, NAT mỗi AZ, CloudFront + WAF, auto scaling, Container Insights.
module "stack" {
  source = "../../stack"

  project = "demo"
  env     = "prd"

  vpc_cidr                = "10.30.0.0/16"
  az_count                = 2
  enable_nat_gateway      = true
  single_nat_gateway      = false
  tasks_in_public_subnets = false

  app_domain                 = "app.example.com"
  api_domain                 = "api.example.com"
  origin_domain              = "origin-app.example.com"
  alb_certificate_arn        = "arn:aws:acm:ap-northeast-1:<ACCOUNT_ID>:certificate/<PRD_CERT_ID>"
  cloudfront_certificate_arn = "arn:aws:acm:us-east-1:<ACCOUNT_ID>:certificate/<CF_CERT_ID>"
  enable_cloudfront          = true
  enable_waf                 = true

  cpu_architecture   = "X86_64" # chuyển ARM64 (Graviton) khi CI build image linux/arm64
  container_insights = "enhanced"
  log_retention_days = 90

  services = {
    fe     = { cpu = 512, memory = 1024, min = 2, max = 6 }
    api    = { cpu = 1024, memory = 2048, min = 2, max = 10 }
    worker = { cpu = 512, memory = 1024, min = 2, max = 6 }
  }

  db_instance_class        = "db.m7g.large"
  db_multi_az              = true
  db_backup_retention_days = 14
  db_require_tls           = true
  protect_data             = true

  redis_node_type          = "cache.m7g.large"
  redis_num_cache_clusters = 2 # primary + replica, tự failover

  opensearch_instance_type  = "m7g.large.search"
  opensearch_instance_count = 2
  opensearch_volume_size    = 50

  github_actions_role_name = "demo-github-actions"
}
