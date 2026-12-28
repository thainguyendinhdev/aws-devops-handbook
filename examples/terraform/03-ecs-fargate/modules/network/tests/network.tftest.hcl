# Chạy: cd modules/network && terraform init && terraform test
# Dùng mock provider -> không cần AWS credential.

mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-northeast-1a", "ap-northeast-1c", "ap-northeast-1d"]
    }
  }
}

variables {
  name     = "test"
  vpc_cidr = "10.99.0.0/16"
}

run "no_nat_by_default" {
  command = plan

  assert {
    condition     = length(aws_nat_gateway.this) == 0
    error_message = "Mặc định không được tạo NAT Gateway."
  }

  assert {
    condition     = aws_subnet.private[0].cidr_block == "10.99.10.0/24"
    error_message = "Private subnet đầu tiên phải là 10.99.10.0/24."
  }

  assert {
    condition     = length(aws_subnet.public) == 2
    error_message = "Mặc định dùng 2 AZ."
  }
}

run "single_nat" {
  command = plan

  variables {
    enable_nat_gateway = true
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 1
    error_message = "single_nat_gateway = true phải tạo đúng 1 NAT."
  }
}

run "nat_per_az" {
  command = plan

  variables {
    enable_nat_gateway = true
    single_nat_gateway = false
  }

  assert {
    condition     = length(aws_nat_gateway.this) == 2
    error_message = "Phải có 1 NAT mỗi AZ."
  }
}
