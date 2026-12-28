terraform {
  required_version = ">= 1.10"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }

  # Module này cố ý dùng local state: nó tạo ra bucket chứa state cho mọi module khác.
}

provider "aws" {
  region = var.region

  default_tags {
    tags = {
      Project   = "demo"
      ManagedBy = "terraform"
      Stack     = "bootstrap-backend"
    }
  }
}
