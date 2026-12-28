# dev: rẻ nhất có thể — không NAT (task ở public subnet), Fargate Spot, 1 node mọi thứ, chưa cần domain.
module "stack" {
  source = "../../stack"

  project = "demo"
  env     = "dev"

  vpc_cidr                = "10.10.0.0/16"
  enable_nat_gateway      = false
  tasks_in_public_subnets = true

  create_ecr       = true # dev tạo 3 repo ECR, stg/prd dùng chung
  use_fargate_spot = true

  services = {
    fe     = { cpu = 256, memory = 512, min = 1, max = 1 }
    api    = { cpu = 512, memory = 1024, min = 1, max = 1 }
    worker = { cpu = 256, memory = 512, min = 1, max = 1 }
  }

  db_instance_class         = "db.t4g.micro"
  redis_node_type           = "cache.t4g.micro"
  opensearch_instance_type  = "t3.small.search"
  opensearch_instance_count = 1

  # Bỏ comment sau khi có domain + cert
  # app_domain          = "app.dev.example.com"
  # api_domain          = "api.dev.example.com"
  # alb_certificate_arn = "arn:aws:acm:ap-northeast-1:<ACCOUNT_ID>:certificate/xxxx"

  # Lần đầu dùng OpenSearch trong VPC ở account này: true (hoặc tạo bằng CLI, xem README)
  opensearch_create_service_linked_role = false

  github_actions_role_name = "demo-github-actions"
}
