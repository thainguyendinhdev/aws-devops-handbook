# stg: giống prd về kiến trúc (private subnet + NAT, HTTPS, WAF) nhưng nhỏ hơn và 1 AZ cho dữ liệu.
module "stack" {
  source = "../../stack"

  project = "demo"
  env     = "stg"

  vpc_cidr                = "10.20.0.0/16"
  enable_nat_gateway      = true
  single_nat_gateway      = true
  tasks_in_public_subnets = false

  app_domain          = "app.stg.example.com"
  api_domain          = "api.stg.example.com"
  alb_certificate_arn = "arn:aws:acm:ap-northeast-1:<ACCOUNT_ID>:certificate/<STG_CERT_ID>"
  enable_waf          = true

  services = {
    fe     = { cpu = 256, memory = 512, min = 1, max = 2 }
    api    = { cpu = 512, memory = 1024, min = 2, max = 3 }
    worker = { cpu = 256, memory = 512, min = 1, max = 2 }
  }

  db_instance_class         = "db.t4g.small"
  db_backup_retention_days  = 7
  db_require_tls            = true
  protect_data              = true
  redis_node_type           = "cache.t4g.small"
  opensearch_instance_type  = "t3.medium.search"
  opensearch_instance_count = 1

  github_actions_role_name = "demo-github-actions"
}
