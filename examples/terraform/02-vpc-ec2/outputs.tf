output "vpc_id" {
  value = aws_vpc.this.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  value = aws_subnet.private[*].id
}

output "alb_dns_name" {
  value = aws_lb.this.dns_name
}

output "url" {
  value = "http://${aws_lb.this.dns_name}"
}

output "asg_name" {
  value = aws_autoscaling_group.app.name
}
