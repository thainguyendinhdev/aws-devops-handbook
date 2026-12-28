# 04-github-oidc — IAM role cho GitHub Actions (không dùng access key)

Tạo:

| Tài nguyên | Tên | Dùng cho |
|---|---|---|
| OIDC identity provider | `token.actions.githubusercontent.com` | AWS tin token do GitHub phát hành |
| IAM role | `demo-github-actions` | Push image lên ECR + deploy ECS ([chương 8.2](../../../src/08-cicd/02-pipeline-ecs.md)) |
| IAM role (tuỳ chọn) | `demo-github-terraform-plan` | `terraform plan` trên PR — chỉ đọc |
| IAM role (tuỳ chọn) | `demo-github-terraform-apply` | `terraform apply` — chỉ job có `environment: prd` |

Giải thích chi tiết: [chương 8.1 — GitHub Actions + OIDC](../../../src/08-cicd/01-github-actions-oidc.md).

## Chạy

```bash
cd examples/terraform/04-github-oidc
cp terraform.tfvars.example terraform.tfvars   # sửa github_owner / github_repo
terraform init
terraform plan
terraform apply
terraform output deploy_role_arn
```

> ⚠️ Mỗi account chỉ có **1** OIDC provider cho cùng URL. Nếu account đã có (ví dụ do người khác tạo), đặt `create_oidc_provider = false`.

## Trust policy được tạo ra

```json
{
  "Effect": "Allow",
  "Principal": { "Federated": "arn:aws:iam::<ACCOUNT_ID>:oidc-provider/token.actions.githubusercontent.com" },
  "Action": "sts:AssumeRoleWithWebIdentity",
  "Condition": {
    "StringEquals": {
      "token.actions.githubusercontent.com:aud": "sts.amazonaws.com",
      "token.actions.githubusercontent.com:sub": [
        "repo:<OWNER>/<REPO>:ref:refs/heads/main",
        "repo:<OWNER>/<REPO>:environment:dev",
        "repo:<OWNER>/<REPO>:environment:prd"
      ]
    }
  }
}
```

## Dọn dẹp

```bash
terraform destroy
```

Tài nguyên IAM không tốn tiền, nhưng nên xoá role không còn dùng.
