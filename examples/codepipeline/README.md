# Ví dụ CodePipeline / CodeBuild / CodeDeploy

Dùng trong chương [CI/CD với CodePipeline, CodeBuild, CodeDeploy](../../src/12-devops-chuyen-sau/02-aws-codepipeline.md).

| File | Dùng cho |
|---|---|
| `pipeline.json` | Định nghĩa CodePipeline **V2**: Source (GitHub qua CodeConnections, trigger lọc branch + path) → Build → Deploy dev → Approval → Deploy prd |
| `buildspec.yml` | CodeBuild: build `examples/app` → push ECR → `imagedefinitions.json` cho action **ECS (standard deploy)** |
| `appspec-ec2.yml` | CodeDeploy trên EC2 (đổi tên thành `appspec.yml` ở gốc bundle) |
| `scripts/*.sh` | Hook của CodeDeploy: ApplicationStop → BeforeInstall → AfterInstall → ApplicationStart → ValidateService |

## Đặt buildspec ở đâu

CodeBuild mặc định đọc `buildspec.yml` ở **gốc repo**. Repo sách để file ở `examples/codepipeline/`, nên khi tạo project hãy điền
*Buildspec name* = `examples/codepipeline/buildspec.yml`.

## Biến môi trường cần cho CodeBuild project

| Biến | Ví dụ |
|---|---|
| `AWS_ACCOUNT_ID` | `123456789012` |
| `ECR_REPO` | `demo-web` |
| `CONTAINER_NAME` | `web` (phải trùng tên container trong task definition) |

Quyền tối thiểu của service role CodeBuild (ngoài log): `ecr:GetAuthorizationToken`, và trên repo `demo-web`:
`ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`, `ecr:BatchGetImage`, `ecr:GetDownloadUrlForLayer`.

## Bundle cho CodeDeploy EC2

```bash
mkdir -p /tmp/bundle && cp -r examples/app/* /tmp/bundle/
cp examples/codepipeline/appspec-ec2.yml /tmp/bundle/appspec.yml
cp -r examples/codepipeline/scripts /tmp/bundle/
aws deploy push --application-name demo-web-ec2 \
  --s3-location s3://<bucket>/demo-web/bundle.zip --source /tmp/bundle
```
