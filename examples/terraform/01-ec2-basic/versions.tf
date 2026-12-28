terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Bỏ comment sau khi tạo bucket ở 00-bootstrap-backend
  # backend "s3" {
  #   bucket       = "demo-tfstate-<account_id>-ap-northeast-1"
  #   key          = "01-ec2-basic/terraform.tfstate"
  #   region       = "ap-northeast-1"
  #   encrypt      = true
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "demo"
      ManagedBy = "terraform"
      Stack     = "01-ec2-basic"
    }
  }
}
