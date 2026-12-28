# Bucket tạo ở examples/terraform/00-bootstrap-backend. Mỗi môi trường một key -> state tách biệt.
# Khuyến nghị production: mỗi môi trường một AWS account riêng (xem 10-nang-cao/02-multi-account.md).
terraform {
  backend "s3" {
    bucket       = "demo-tfstate-<ACCOUNT_ID>-ap-northeast-1"
    key          = "fullstack/dev/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true
  }
}
