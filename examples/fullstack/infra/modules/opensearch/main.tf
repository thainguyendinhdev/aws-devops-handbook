data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  domain_name = "${var.name}-search" # 3-28 ký tự, chữ thường
  domain_arn  = "arn:aws:es:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:domain/${local.domain_name}"
  multi_az    = var.instance_count > 1
}

resource "aws_security_group" "os" {
  name        = "${var.name}-os-sg"
  description = "OpenSearch HTTPS 443 from api/worker only"
  vpc_id      = var.vpc_id
  tags        = { Name = "${var.name}-os-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "os" {
  for_each = var.allowed_security_group_ids

  security_group_id            = aws_security_group.os.id
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  description                  = "from ${each.key}"
}

# Domain trong VPC cần service-linked role AWSServiceRoleForAmazonOpenSearchService.
# Mỗi account chỉ tạo 1 lần -> mặc định không tạo (xem README).
resource "aws_iam_service_linked_role" "opensearch" {
  count            = var.create_service_linked_role ? 1 : 0
  aws_service_name = "opensearchservice.amazonaws.com"
}

resource "aws_opensearch_domain" "this" {
  domain_name    = local.domain_name
  engine_version = var.engine_version

  cluster_config {
    instance_type          = var.instance_type
    instance_count         = var.instance_count
    zone_awareness_enabled = local.multi_az

    dynamic "zone_awareness_config" {
      for_each = local.multi_az ? [1] : []
      content {
        availability_zone_count = 2
      }
    }

    dedicated_master_enabled = var.dedicated_master_count > 0
    dedicated_master_type    = var.dedicated_master_count > 0 ? var.dedicated_master_type : null
    dedicated_master_count   = var.dedicated_master_count > 0 ? var.dedicated_master_count : null
  }

  ebs_options {
    ebs_enabled = true
    volume_type = "gp3"
    volume_size = var.volume_size
  }

  vpc_options {
    subnet_ids         = slice(var.private_subnet_ids, 0, local.multi_az ? 2 : 1)
    security_group_ids = [aws_security_group.os.id]
  }

  encrypt_at_rest {
    enabled = true
  }

  node_to_node_encryption {
    enabled = true
  }

  domain_endpoint_options {
    enforce_https       = true
    tls_security_policy = "Policy-Min-TLS-1-2-2019-07"
  }

  # Chỉ các IAM role được liệt kê (task role của api/worker) mới gọi được -> request phải ký SigV4
  access_policies = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { AWS = var.allowed_role_arns }
      Action    = "es:ESHttp*"
      Resource  = "${local.domain_arn}/*"
    }]
  })

  depends_on = [aws_iam_service_linked_role.opensearch]
}
