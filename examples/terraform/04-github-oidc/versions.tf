terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Bỏ comment và điền bucket tạo ở 00-bootstrap-backend để lưu state trên S3.
  # backend "s3" {
  #   bucket       = "demo-tfstate-<account-id>"
  #   key          = "github-oidc/terraform.tfstate"
  #   region       = "ap-northeast-1"
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = "aws-devops-handbook"
      ManagedBy = "terraform"
      Stack     = "github-oidc"
    }
  }
}
