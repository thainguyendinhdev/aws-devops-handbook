terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Bật khi dùng remote state (xem examples/terraform/00-bootstrap-backend)
  # backend "s3" {
  #   bucket       = "<state-bucket>"
  #   key          = "eks/demo/terraform.tfstate"
  #   region       = "ap-northeast-1"
  #   use_lockfile = true
  # }
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "demo"
      ManagedBy = "terraform"
      Example   = "eks"
    }
  }
}
