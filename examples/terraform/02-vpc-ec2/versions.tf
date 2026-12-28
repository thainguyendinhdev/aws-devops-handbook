terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # backend "s3" {
  #   bucket       = "demo-tfstate-<account_id>-ap-northeast-1"
  #   key          = "02-vpc-ec2/terraform.tfstate"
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
      Stack     = "02-vpc-ec2"
    }
  }
}
