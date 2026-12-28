# Header bí mật CloudFront -> ALB. Giá trị nằm trong state (state đã mã hoá + chặn public).
resource "random_password" "origin_verify" {
  count   = var.enable_cloudfront ? 1 : 0
  length  = 32
  special = false
}

module "cloudfront" {
  source = "../modules/cloudfront"
  count  = var.enable_cloudfront ? 1 : 0

  name                      = local.name
  app_domain                = var.app_domain
  origin_domain             = var.origin_domain
  certificate_arn_us_east_1 = var.cloudfront_certificate_arn
  origin_verify_secret      = random_password.origin_verify[0].result
}
