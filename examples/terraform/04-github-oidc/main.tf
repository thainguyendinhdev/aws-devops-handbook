data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
  repo       = "${var.github_owner}/${var.github_repo}"

  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : "arn:${local.partition}:iam::${local.account_id}:oidc-provider/token.actions.githubusercontent.com"
}

# ---------------------------------------------------------------------------
# 1. OIDC identity provider: AWS tin token do GitHub Actions phát hành.
#    Từ AWS provider 5.81+, thumbprint_list là tuỳ chọn — AWS tự xác minh
#    chứng chỉ của token.actions.githubusercontent.com.
# ---------------------------------------------------------------------------
resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

# ---------------------------------------------------------------------------
# 2. Role deploy app: build image → push ECR → deploy ECS.
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "deploy_trust" {
  statement {
    sid     = "GitHubActionsOIDC"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    # Chỉ đúng repo + đúng branch/environment mới assume được.
    # Dùng StringEquals (không wildcard) để fork hay branch lạ không lấy được quyền.
    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [for s in var.deploy_subjects : "repo:${local.repo}:${s}"]
    }
  }
}

resource "aws_iam_role" "deploy" {
  name                 = "${var.name_prefix}-github-actions"
  description          = "GitHub Actions (${local.repo}) push ECR + deploy ECS"
  assume_role_policy   = data.aws_iam_policy_document.deploy_trust.json
  max_session_duration = 3600
}

data "aws_iam_policy_document" "deploy" {
  # Lấy token đăng nhập ECR: API này không hỗ trợ giới hạn theo resource.
  statement {
    sid       = "EcrLogin"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "EcrPushPull"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:BatchGetImage",
      "ecr:GetDownloadUrlForLayer",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:DescribeImages",
    ]
    resources = [
      for r in var.ecr_repository_names :
      "arn:${local.partition}:ecr:${var.aws_region}:${local.account_id}:repository/${r}"
    ]
  }

  # Register/Describe task definition không giới hạn được theo ARN.
  statement {
    sid = "EcsTaskDefinition"
    actions = [
      "ecs:RegisterTaskDefinition",
      "ecs:DescribeTaskDefinition",
    ]
    resources = ["*"]
  }

  # Service ARN dạng service/<cluster>/<service>, ví dụ service/demo-prd-cluster/demo-prd-web
  statement {
    sid = "EcsDeployService"
    actions = [
      "ecs:UpdateService",
      "ecs:DescribeServices",
    ]
    resources = [
      "arn:${local.partition}:ecs:${var.aws_region}:${local.account_id}:service/${var.name_prefix}-*/*",
    ]
  }

  statement {
    sid       = "EcsDescribeCluster"
    actions   = ["ecs:DescribeClusters"]
    resources = ["arn:${local.partition}:ecs:${var.aws_region}:${local.account_id}:cluster/${var.name_prefix}-*-cluster"]
  }

  # Task definition mới tham chiếu taskRoleArn / executionRoleArn → cần PassRole.
  # Chỉ cho đúng 2 loại role do module ecs-service tạo
  # (demo-<env>-web-execution, demo-<env>-web-task) và chỉ được truyền cho ECS tasks.
  statement {
    sid     = "PassEcsTaskRoles"
    actions = ["iam:PassRole"]
    resources = [
      "arn:${local.partition}:iam::${local.account_id}:role/${var.name_prefix}-*-execution",
      "arn:${local.partition}:iam::${local.account_id}:role/${var.name_prefix}-*-task",
    ]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  name   = "ecr-push-ecs-deploy"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.deploy.json
}

# ---------------------------------------------------------------------------
# 3. (Tuỳ chọn) Role cho pipeline Terraform
#    - plan : chạy trên Pull Request, chỉ đọc
#    - apply: chỉ job có environment "prd" (có người duyệt) mới assume được
# ---------------------------------------------------------------------------
data "aws_iam_policy_document" "tf_plan_trust" {
  count = var.create_terraform_roles ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values = [
        "repo:${local.repo}:pull_request",
        "repo:${local.repo}:ref:refs/heads/main",
      ]
    }
  }
}

data "aws_iam_policy_document" "tf_apply_trust" {
  count = var.create_terraform_roles ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${local.repo}:environment:prd"]
    }
  }
}

resource "aws_iam_role" "tf_plan" {
  count              = var.create_terraform_roles ? 1 : 0
  name               = "${var.name_prefix}-github-terraform-plan"
  assume_role_policy = data.aws_iam_policy_document.tf_plan_trust[0].json
}

resource "aws_iam_role_policy_attachment" "tf_plan_readonly" {
  count      = var.create_terraform_roles ? 1 : 0
  role       = aws_iam_role.tf_plan[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/ReadOnlyAccess"
}

# Plan cần đọc state và ghi/xoá file khoá *.tflock (S3 native locking).
data "aws_iam_policy_document" "tf_state" {
  count = var.create_terraform_roles ? 1 : 0

  statement {
    sid       = "ListStateBucket"
    actions   = ["s3:ListBucket"]
    resources = ["arn:${local.partition}:s3:::${var.tf_state_bucket}"]
  }

  statement {
    sid       = "ReadState"
    actions   = ["s3:GetObject"]
    resources = ["arn:${local.partition}:s3:::${var.tf_state_bucket}/*"]
  }

  statement {
    sid       = "StateLock"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:${local.partition}:s3:::${var.tf_state_bucket}/*.tflock"]
  }
}

resource "aws_iam_role_policy" "tf_plan_state" {
  count  = var.create_terraform_roles ? 1 : 0
  name   = "terraform-state"
  role   = aws_iam_role.tf_plan[0].id
  policy = data.aws_iam_policy_document.tf_state[0].json
}

resource "aws_iam_role" "tf_apply" {
  count              = var.create_terraform_roles ? 1 : 0
  name               = "${var.name_prefix}-github-terraform-apply"
  assume_role_policy = data.aws_iam_policy_document.tf_apply_trust[0].json
}

# Để học: AdministratorAccess cho gọn. Production: thay bằng policy chỉ gồm
# các dịch vụ stack thực sự dùng, kèm permissions boundary.
resource "aws_iam_role_policy_attachment" "tf_apply_admin" {
  count      = var.create_terraform_roles ? 1 : 0
  role       = aws_iam_role.tf_apply[0].name
  policy_arn = "arn:${local.partition}:iam::aws:policy/AdministratorAccess"
}
