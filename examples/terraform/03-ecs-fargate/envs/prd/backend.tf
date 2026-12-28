# Thay <ACCOUNT_ID> bằng giá trị từ `terraform output bucket_name` ở 00-bootstrap-backend.
# Mỗi môi trường một key riêng -> state tách biệt.
terraform {
  backend "s3" {
    bucket       = "demo-tfstate-<ACCOUNT_ID>-ap-northeast-1"
    key          = "03-ecs-fargate/prd/terraform.tfstate"
    region       = "ap-northeast-1"
    encrypt      = true
    use_lockfile = true # S3 native locking (Terraform >= 1.10), không cần DynamoDB
  }
}
