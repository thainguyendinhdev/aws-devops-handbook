# CloudFormation — template mẫu

Dùng trong chương [CloudFormation & CDK](../../src/12-devops-chuyen-sau/01-cloudformation-cdk.md).

| File | Tạo gì | Chi phí |
|---|---|---|
| `vpc-ec2.yaml` | VPC 2 public subnet, Security Group, EC2 Amazon Linux 2023 cài nginx bằng `cfn-init`, chờ `cfn-signal` (CreationPolicy), `cfn-hup` | ~Free Tier |
| `ecs-fargate.yaml` | ECS cluster, task definition, ALB, service Fargate (circuit breaker) chạy image `demo-web` | ~0.04 USD/giờ |

## Chạy

```bash
cd examples/cloudformation

# 1. Mạng + EC2
aws cloudformation validate-template --template-body file://vpc-ec2.yaml
aws cloudformation deploy --stack-name demo-dev-network --template-file vpc-ec2.yaml \
  --parameter-overrides Env=dev --capabilities CAPABILITY_IAM --tags Project=demo Env=dev
aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query 'Stacks[0].Outputs' --output table

# 2. ECS Fargate dùng lại VPC của stack trên (cần image demo-web:v1 trên ECR — xem chương ECR)
VPC=$(aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query "Stacks[0].Outputs[?OutputKey=='VpcId'].OutputValue" --output text)
SUBNETS=$(aws cloudformation describe-stacks --stack-name demo-dev-network \
  --query "Stacks[0].Outputs[?OutputKey=='PublicSubnetIds'].OutputValue" --output text)
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
aws cloudformation deploy --stack-name demo-dev-ecs --template-file ecs-fargate.yaml \
  --capabilities CAPABILITY_IAM \
  --parameter-overrides VpcId=$VPC SubnetIds=$SUBNETS \
    ImageUri=$ACCOUNT.dkr.ecr.ap-northeast-1.amazonaws.com/demo-web:v1 DesiredCount=1
```

Xem trước thay đổi mà không áp dụng: thêm `--no-execute-changeset`, rồi xem change set trên Console.

## Lint

```bash
pip install cfn-lint
cfn-lint *.yaml
```

## Dọn dẹp

Xoá theo thứ tự ngược (stack ECS trước vì dùng VPC của stack network):

```bash
aws cloudformation delete-stack --stack-name demo-dev-ecs
aws cloudformation wait stack-delete-complete --stack-name demo-dev-ecs
aws cloudformation delete-stack --stack-name demo-dev-network
aws cloudformation wait stack-delete-complete --stack-name demo-dev-network
```
