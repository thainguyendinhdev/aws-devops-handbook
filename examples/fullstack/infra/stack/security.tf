# Ma trận cổng (Security Group) của toàn hệ thống — đọc file này là biết ai gọi được ai.
#
#   Internet ──80/443──> alb-sg
#   alb-sg   ──3000───> fe-sg       (Next.js)
#   alb-sg   ──8080───> api-sg      (nginx -> php-fpm 127.0.0.1:9000 trong cùng task)
#   api-sg, worker-sg ──3306──> rds-sg     (module rds-mysql)
#   api-sg, worker-sg ──6379──> redis-sg   (module elasticache)
#   api-sg, worker-sg ──443───> os-sg      (module opensearch)
#   Không có cổng 22: vào container bằng ECS Exec.

resource "aws_security_group" "fe" {
  name        = "${local.name}-fe-sg"
  description = "Next.js: 3000 from ALB"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-fe-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "fe_from_alb" {
  security_group_id            = aws_security_group.fe.id
  referenced_security_group_id = module.alb.security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

resource "aws_security_group" "api" {
  name        = "${local.name}-api-sg"
  description = "Laravel nginx: 8080 from ALB"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-api-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "api_from_alb" {
  security_group_id            = aws_security_group.api.id
  referenced_security_group_id = module.alb.security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 8080
  to_port                      = 8080
}

# worker + scheduler + task migrate: không nhận kết nối nào
resource "aws_security_group" "worker" {
  name        = "${local.name}-worker-sg"
  description = "Laravel worker/scheduler: no ingress"
  vpc_id      = module.network.vpc_id
  tags        = { Name = "${local.name}-worker-sg" }
}

# Egress: task cần ra Internet/VPC endpoint (ECR, Secrets Manager, SQS, S3, API bên thứ ba)
resource "aws_vpc_security_group_egress_rule" "all" {
  for_each = {
    fe     = aws_security_group.fe.id
    api    = aws_security_group.api.id
    worker = aws_security_group.worker.id
  }

  security_group_id = each.value
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

locals {
  # Ai được vào DB / Valkey / OpenSearch
  backend_sgs = {
    api    = aws_security_group.api.id
    worker = aws_security_group.worker.id
  }
}
