# Quyền bổ sung cho role GitHub Actions (role tạo ở examples/terraform/04-github-oidc).
# Role đó đã có: push ECR, Register/DescribeTaskDefinition, UpdateService, PassRole demo-*-execution/-task.
# Ở đây thêm: chạy task migrate (demo-<env>-api-oneoff), đọc log của nó, invalidate CloudFront.
data "aws_iam_policy_document" "ci_extra" {
  count = var.github_actions_role_name == null ? 0 : 1

  statement {
    sid       = "RunMigrationTask"
    actions   = ["ecs:RunTask"]
    resources = ["arn:aws:ecs:${var.region}:${local.account_id}:task-definition/${local.name}-api-oneoff:*"]
    condition {
      test     = "ArnEquals"
      variable = "ecs:cluster"
      values   = [module.cluster.arn]
    }
  }

  statement {
    sid       = "WatchMigrationTask"
    actions   = ["ecs:DescribeTasks", "ecs:StopTask"]
    resources = ["arn:aws:ecs:${var.region}:${local.account_id}:task/${module.cluster.name}/*"]
  }

  statement {
    sid       = "ReadMigrationLogs"
    actions   = ["logs:GetLogEvents", "logs:FilterLogEvents"]
    resources = ["arn:aws:logs:${var.region}:${local.account_id}:log-group:${aws_cloudwatch_log_group.oneoff.name}:*"]
  }

  dynamic "statement" {
    for_each = var.enable_cloudfront ? [1] : []
    content {
      sid       = "InvalidateCloudFront"
      actions   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
      resources = [module.cloudfront[0].distribution_arn]
    }
  }
}

resource "aws_iam_role_policy" "ci_extra" {
  count = var.github_actions_role_name == null ? 0 : 1

  name   = "${local.name}-ci-extra"
  role   = var.github_actions_role_name
  policy = data.aws_iam_policy_document.ci_extra[0].json
}
