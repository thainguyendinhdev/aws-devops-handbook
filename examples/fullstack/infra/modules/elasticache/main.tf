resource "aws_elasticache_subnet_group" "this" {
  name       = "${var.name}-valkey"
  subnet_ids = var.private_subnet_ids
}

resource "aws_security_group" "redis" {
  name        = "${var.name}-redis-sg"
  description = "Valkey 6379 from api/worker only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-redis-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "redis" {
  for_each = var.allowed_security_group_ids

  security_group_id            = aws_security_group.redis.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 6379
  to_port                      = 6379
  description                  = "from ${each.key}"
}

# Valkey: fork mã nguồn mở của Redis, tương thích giao thức Redis, rẻ hơn Redis OSS trên ElastiCache
resource "aws_elasticache_replication_group" "this" {
  replication_group_id = "${var.name}-valkey"
  description          = "${var.name} cache / session"

  engine               = "valkey"
  engine_version       = var.engine_version
  node_type            = var.node_type
  num_cache_clusters   = var.num_cache_clusters # 1 primary + (n-1) replica
  parameter_group_name = "default.valkey8"
  port                 = 6379

  automatic_failover_enabled = var.num_cache_clusters > 1
  multi_az_enabled           = var.num_cache_clusters > 1

  subnet_group_name  = aws_elasticache_subnet_group.this.name
  security_group_ids = [aws_security_group.redis.id]

  at_rest_encryption_enabled = true
  transit_encryption_enabled = true # app phải kết nối bằng TLS (Laravel: REDIS_SCHEME=tls)

  snapshot_retention_limit   = var.snapshot_retention_limit
  snapshot_window            = "17:00-18:00"
  maintenance_window         = "sun:20:00-sun:21:00"
  auto_minor_version_upgrade = true
  apply_immediately          = var.apply_immediately
}
