output "endpoint" {
  description = "Hostname (không có https://)"
  value       = aws_opensearch_domain.this.endpoint
}

output "domain_arn" {
  value = aws_opensearch_domain.this.arn
}

output "domain_name" {
  value = aws_opensearch_domain.this.domain_name
}

output "security_group_id" {
  value = aws_security_group.os.id
}
