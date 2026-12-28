output "instance_id" {
  value = aws_instance.web.id
}

output "public_ip" {
  value = aws_instance.web.public_ip
}

output "url" {
  value = "http://${aws_instance.web.public_dns}"
}

output "ssm_command" {
  description = "Vào máy không cần SSH"
  value       = "aws ssm start-session --target ${aws_instance.web.id} --region ${var.region}"
}
