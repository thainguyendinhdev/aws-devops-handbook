# Cheat sheet AWS CLI v2

> Tra cứu nhanh các lệnh hay dùng nhất khi học và vận hành. Mặc định region `ap-northeast-1`, tài nguyên có tiền tố `demo-`.
> Cài đặt & cấu hình chi tiết: [AWS CLI & SDK](../02-nen-tang/03-aws-cli.md).

## 1. Cấu hình & đăng nhập

```bash
aws --version                                   # aws-cli/2.x
aws configure sso                               # tạo profile dùng IAM Identity Center (khuyến nghị)
aws sso login --profile dev                     # đăng nhập (mở trình duyệt)
aws configure --profile legacy                  # profile access key (chỉ khi bắt buộc)
aws configure list-profiles
aws configure list --profile dev                # profile đang lấy credential từ đâu

export AWS_PROFILE=dev                          # dùng profile cho cả phiên shell
export AWS_REGION=ap-northeast-1
aws login                                       # (CLI bản mới, từ cuối 2025) đăng nhập bằng thông tin Console, không cần access key
```

File cấu hình `~/.aws/config`:

```ini
[profile dev]
sso_session    = my-sso
sso_account_id = 111122223333
sso_role_name  = AdministratorAccess
region         = ap-northeast-1
output         = json

[sso-session my-sso]
sso_start_url  = https://my-org.awsapps.com/start
sso_region     = ap-northeast-1
sso_registration_scopes = sso:account:access

# Assume role sang account khác dựa trên profile dev
[profile prod-readonly]
role_arn       = arn:aws:iam::444455556666:role/ReadOnly
source_profile = dev
region         = ap-northeast-1
```

## 2. Output, filter và JMESPath

| Tuỳ chọn | Ý nghĩa |
|---|---|
| `--output json\|yaml\|text\|table` | Định dạng output |
| `--query '<JMESPath>'` | Lọc **phía client** |
| `--filters Name=...,Values=...` | Lọc **phía server** (EC2 và một số API) — nhanh hơn |
| `--no-cli-pager` | Không mở `less` (hoặc `export AWS_PAGER=""`) |
| `--dry-run` | Kiểm tra quyền mà không thực thi (EC2) |
| `--debug` | In request/response chi tiết để debug |
| `--cli-input-json file://x.json` | Truyền tham số từ file |
| `--generate-cli-skeleton` | Sinh mẫu JSON tham số |

```bash
# Lấy 1 giá trị
aws sts get-caller-identity --query Account --output text

# Danh sách field dạng bảng
aws ec2 describe-instances \
  --query 'Reservations[].Instances[].{ID:InstanceId,Type:InstanceType,State:State.Name,Name:Tags[?Key==`Name`]|[0].Value}' \
  --output table

# Lọc theo điều kiện
aws ec2 describe-instances --query 'Reservations[].Instances[?State.Name==`running`].InstanceId' --output text

# Sắp xếp, lấy phần tử cuối
aws ec2 describe-images --owners amazon \
  --filters 'Name=name,Values=al2023-ami-2023.*-x86_64' \
  --query 'sort_by(Images,&CreationDate)[-1].ImageId' --output text
```

## 3. STS & IAM

```bash
aws sts get-caller-identity                              # tôi là ai?
aws sts assume-role --role-arn arn:aws:iam::444455556666:role/Deploy --role-session-name me

aws iam list-users --query 'Users[].UserName'
aws iam list-roles --query 'Roles[?starts_with(RoleName,`demo-`)].RoleName'
aws iam create-role --role-name demo-ec2-role --assume-role-policy-document file://trust.json
aws iam attach-role-policy --role-name demo-ec2-role \
  --policy-arn arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore
aws iam list-attached-role-policies --role-name demo-ec2-role
aws iam simulate-principal-policy \
  --policy-source-arn arn:aws:iam::111122223333:role/demo-ec2-role \
  --action-names s3:GetObject --resource-arns arn:aws:s3:::demo-bucket/*
aws iam generate-credential-report && aws iam get-credential-report --query Content --output text | base64 -d
```

## 4. EC2 & VPC

```bash
# Instance
aws ec2 describe-instances --filters Name=tag:Project,Values=handbook
aws ec2 run-instances --image-id ami-xxxx --instance-type t3.micro \
  --subnet-id subnet-xxxx --security-group-ids sg-xxxx \
  --iam-instance-profile Name=demo-ec2-profile \
  --user-data file://user-data.sh \
  --tag-specifications 'ResourceType=instance,Tags=[{Key=Name,Value=demo-web}]'
aws ec2 stop-instances --instance-ids i-xxxx
aws ec2 start-instances --instance-ids i-xxxx
aws ec2 terminate-instances --instance-ids i-xxxx
aws ec2 wait instance-running --instance-ids i-xxxx        # waiter
aws ec2 get-console-output --instance-id i-xxxx --latest --output text

# VPC / network
aws ec2 describe-vpcs --query 'Vpcs[].{ID:VpcId,CIDR:CidrBlock,Default:IsDefault}' --output table
aws ec2 describe-subnets --filters Name=vpc-id,Values=vpc-xxxx \
  --query 'Subnets[].{ID:SubnetId,AZ:AvailabilityZone,CIDR:CidrBlock,Public:MapPublicIpOnLaunch}' --output table
aws ec2 describe-security-groups --group-ids sg-xxxx
aws ec2 authorize-security-group-ingress --group-id sg-xxxx --protocol tcp --port 443 --cidr 0.0.0.0/0
aws ec2 revoke-security-group-ingress --group-id sg-xxxx --protocol tcp --port 22 --cidr 0.0.0.0/0
aws ec2 describe-nat-gateways --query 'NatGateways[?State==`available`].NatGatewayId'
aws ec2 describe-addresses --query 'Addresses[?AssociationId==null].PublicIp'   # EIP chưa gắn (tốn tiền)
```

## 5. S3

```bash
aws s3 ls
aws s3 mb s3://demo-handbook-$RANDOM
aws s3 cp index.html s3://demo-bucket/
aws s3 sync ./dist s3://demo-bucket/ --delete --exclude '*.map'
aws s3 rm s3://demo-bucket --recursive
aws s3 rb s3://demo-bucket --force                       # xoá bucket + object (không xoá version cũ)
aws s3 presign s3://demo-bucket/report.pdf --expires-in 3600

aws s3api get-bucket-policy --bucket demo-bucket
aws s3api put-bucket-versioning --bucket demo-bucket --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket demo-bucket \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

## 6. ECR

```bash
aws ecr create-repository --repository-name demo-web --image-scanning-configuration scanOnPush=true
ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
REGISTRY=$ACCOUNT.dkr.ecr.ap-northeast-1.amazonaws.com
aws ecr get-login-password | docker login --username AWS --password-stdin $REGISTRY
docker build -t $REGISTRY/demo-web:1.0.0 . && docker push $REGISTRY/demo-web:1.0.0
aws ecr list-images --repository-name demo-web
aws ecr describe-image-scan-findings --repository-name demo-web --image-id imageTag=1.0.0
aws ecr batch-delete-image --repository-name demo-web --image-ids imageTag=old
```

## 7. ECS

```bash
aws ecs list-clusters
aws ecs list-services --cluster demo-cluster
aws ecs describe-services --cluster demo-cluster --services demo-web \
  --query 'services[0].{desired:desiredCount,running:runningCount,taskDef:taskDefinition,events:events[:5].message}'
aws ecs register-task-definition --cli-input-json file://taskdef.json
aws ecs update-service --cluster demo-cluster --service demo-web --task-definition demo-web:12
aws ecs update-service --cluster demo-cluster --service demo-web --force-new-deployment   # pull lại image tag cũ
aws ecs update-service --cluster demo-cluster --service demo-web --desired-count 0          # tạm tắt
aws ecs wait services-stable --cluster demo-cluster --services demo-web
aws ecs list-tasks --cluster demo-cluster --service-name demo-web
aws ecs describe-tasks --cluster demo-cluster --tasks <task-id> \
  --query 'tasks[0].{status:lastStatus,stopped:stoppedReason,containers:containers[].{n:name,exit:exitCode,reason:reason}}'
aws ecs execute-command --cluster demo-cluster --task <task-id> --container web --interactive --command "/bin/sh"
```

## 8. CloudWatch Logs

```bash
aws logs describe-log-groups --log-group-name-prefix /ecs/
aws logs tail /ecs/demo-web --follow --since 10m             # giống tail -f
aws logs tail /ecs/demo-web --filter-pattern ERROR --since 1h
aws logs put-retention-policy --log-group-name /ecs/demo-web --retention-in-days 14

# Logs Insights
QID=$(aws logs start-query --log-group-name /ecs/demo-web \
  --start-time $(date -v-1H +%s) --end-time $(date +%s) \
  --query-string 'fields @timestamp, @message | filter @message like /ERROR/ | sort @timestamp desc | limit 20' \
  --query queryId --output text)
aws logs get-query-results --query-id $QID
```

> 💡 `date -v-1H` là cú pháp macOS; trên Linux dùng `date -d '1 hour ago' +%s`.

## 9. SSM (Systems Manager)

```bash
aws ssm start-session --target i-xxxx                          # cần Session Manager plugin
aws ssm start-session --target i-xxxx \
  --document-name AWS-StartPortForwardingSessionToRemoteHost \
  --parameters '{"host":["demo-db.xxxx.ap-northeast-1.rds.amazonaws.com"],"portNumber":["3306"],"localPortNumber":["13306"]}'
aws ssm send-command --instance-ids i-xxxx --document-name AWS-RunShellScript \
  --parameters 'commands=["uptime","df -h"]'
aws ssm put-parameter --name /demo/prd/db_host --value demo-db.local --type String
aws ssm put-parameter --name /demo/prd/db_password --value 'S3cret!' --type SecureString
aws ssm get-parameter --name /demo/prd/db_password --with-decryption --query Parameter.Value --output text
aws ssm get-parameters-by-path --path /demo/prd --recursive --with-decryption
aws ssm describe-instance-information --query 'InstanceInformationList[].{ID:InstanceId,Ping:PingStatus}'
```

## 10. RDS

```bash
aws rds describe-db-instances \
  --query 'DBInstances[].{ID:DBInstanceIdentifier,Engine:Engine,Class:DBInstanceClass,Status:DBInstanceStatus,MultiAZ:MultiAZ,Endpoint:Endpoint.Address}' --output table
aws rds create-db-snapshot --db-instance-identifier demo-db --db-snapshot-identifier demo-db-manual-$(date +%Y%m%d)
aws rds describe-db-snapshots --db-instance-identifier demo-db
aws rds stop-db-instance --db-instance-identifier demo-db          # tự start lại sau 7 ngày
aws rds reboot-db-instance --db-instance-identifier demo-db --force-failover   # test Multi-AZ failover
aws rds delete-db-instance --db-instance-identifier demo-db --skip-final-snapshot   # ⚠️ chỉ cho lab
```

## 11. CloudFormation

```bash
aws cloudformation deploy --template-file template.yaml --stack-name demo-stack \
  --parameter-overrides Env=dev --capabilities CAPABILITY_NAMED_IAM
aws cloudformation describe-stacks --stack-name demo-stack --query 'Stacks[0].Outputs'
aws cloudformation describe-stack-events --stack-name demo-stack --max-items 20 \
  --query 'StackEvents[?contains(ResourceStatus,`FAILED`)].[LogicalResourceId,ResourceStatusReason]' --output table
aws cloudformation detect-stack-drift --stack-name demo-stack
aws cloudformation delete-stack --stack-name demo-stack
aws cloudformation wait stack-delete-complete --stack-name demo-stack
```

## 12. Tìm & dọn tài nguyên bị bỏ quên

```bash
# Mọi tài nguyên có tag Project=handbook (ở region hiện tại)
aws resourcegroupstaggingapi get-resources --tag-filters Key=Project,Values=handbook \
  --query 'ResourceTagMappingList[].ResourceARN'

# Quét EC2 đang chạy ở mọi region
for r in $(aws ec2 describe-regions --query 'Regions[].RegionName' --output text); do
  echo "== $r"; aws ec2 describe-instances --region $r \
    --filters Name=instance-state-name,Values=running --query 'Reservations[].Instances[].InstanceId' --output text
done

# Chi phí tháng này theo dịch vụ
aws ce get-cost-and-usage --time-period Start=$(date +%Y-%m-01),End=$(date -v+1d +%Y-%m-%d) \
  --granularity MONTHLY --metrics UnblendedCost --group-by Type=DIMENSION,Key=SERVICE \
  --query 'ResultsByTime[0].Groups[?to_number(Metrics.UnblendedCost.Amount)>`0.01`].[Keys[0],Metrics.UnblendedCost.Amount]' --output table
```

> ⚠️ Cost Explorer API tính **0,01 USD/request** — đừng chạy lệnh `ce` trong vòng lặp.
