output "bucket_name" {
  description = "Tên bucket — dán vào backend \"s3\" của các module khác"
  value       = aws_s3_bucket.state.bucket
}

output "region" {
  value = var.region
}

output "backend_config_example" {
  description = "Đoạn backend mẫu để copy"
  value       = <<-EOT
    terraform {
      backend "s3" {
        bucket       = "${aws_s3_bucket.state.bucket}"
        key          = "<stack>/<env>/terraform.tfstate"
        region       = "${var.region}"
        encrypt      = true
        use_lockfile = true
      }
    }
  EOT
}
