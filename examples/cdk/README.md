# CDK (TypeScript): VPC + ECS Fargate + ALB cho examples/app

Dùng trong chương [CloudFormation & CDK](../../src/12-devops-chuyen-sau/01-cloudformation-cdk.md).

```bash
cd examples/cdk
npm install
npx cdk bootstrap aws://<ACCOUNT_ID>/ap-northeast-1   # 1 lần / account / region
npx cdk synth                 # sinh CloudFormation template vào cdk.out/
npx cdk diff                  # so với stack đang chạy
npx cdk deploy                # dev: CDK tự build ../app bằng Docker và push lên ECR
npx cdk deploy -c env=prd -c imageUri=<ECR_URI>:<tag>
npx cdk destroy               # dọn dẹp
```

| Môi trường | NAT | Subnet của task | Số task |
|---|---|---|---|
| `dev` (mặc định) | 0 | public + public IP | 1–2 |
| `prd` | 2 | private | 2–6 |

> ⚠️ Bản `prd` có 2 NAT Gateway — tính tiền theo giờ. Chạy `npx cdk destroy -c env=prd` sau khi thử.
