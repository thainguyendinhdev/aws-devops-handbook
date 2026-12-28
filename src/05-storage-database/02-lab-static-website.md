# Lab: Static website với S3 + CloudFront + ACM + Route 53

> **Mục tiêu:**
> - Deploy một website tĩnh (HTML/CSS/JS hoặc SPA React/Vue build ra) với HTTPS và domain riêng
> - Bucket S3 **hoàn toàn private**, chỉ CloudFront đọc được qua **OAC**
> - Làm bằng Console, AWS CLI và Terraform; có script deploy + invalidation
>
> **Liên quan chứng chỉ:** SAA, DVA, SOA
> **Chi phí lab:** Gần như 0 USD (S3 vài MB, CloudFront trong Always Free). Hosted zone 0.50 USD/tháng và domain nếu chưa có (cập nhật: 12/2026)

## Khái niệm

Kiến trúc chuẩn cho frontend tĩnh trên AWS — rẻ, không có server phải quản lý, chịu tải gần như vô hạn:

| Thành phần | Vai trò |
|---|---|
| **S3 (private)** | Lưu file build. **Không** bật *Static website hosting* |
| **CloudFront + OAC** | CDN, HTTPS, cache; ký request tới S3 |
| **ACM (us-east-1)** | Certificate cho `www.example.com` |
| **Route 53** | Alias `www.example.com` (và apex) → CloudFront |
| **CloudFront Function** (tuỳ chọn) | Rewrite `/about` → `/about/index.html`, redirect apex → www |

> 💡 Không có domain? Bỏ qua bước ACM/Route 53, dùng luôn domain `dxxxx.cloudfront.net` (đã có HTTPS).

## Sơ đồ

```mermaid
flowchart LR
    DEV[Máy dev / CI<br/>npm run build] -->|aws s3 sync| S3[(S3 private<br/>demo-site-ACCOUNT)]
    DEV -->|create-invalidation| CF
    U((Người dùng)) -->|DNS| R53[Route 53<br/>www.example.com Alias]
    U -->|HTTPS<br/>cert ACM us-east-1| CF[CloudFront<br/>default root: index.html]
    CF -->|OAC: SigV4| S3
```

## Thực hành

Chuẩn bị nội dung:

```bash
mkdir -p site && cd site
cat > index.html <<'EOF'
<!doctype html>
<html lang="vi">
<head><meta charset="utf-8"><title>Demo static site</title><link rel="stylesheet" href="style.css"></head>
<body><h1>Xin chào từ S3 + CloudFront 🚀</h1><p>Phiên bản: v1</p></body>
</html>
EOF
echo 'body{font-family:sans-serif;max-width:640px;margin:4rem auto}' > style.css
cat > 404.html <<'EOF'
<!doctype html><html lang="vi"><meta charset="utf-8"><h1>404 — Không tìm thấy trang</h1></html>
EOF
cd ..
```

### Cách 1 — Console

**Bước 1. Bucket S3**

1. **S3 → Create bucket** → Name `demo-site-<account-id>`, region `ap-northeast-1`.
2. Giữ **Block all public access**, ACLs disabled → Create.
3. Mở bucket → **Upload** → kéo 3 file `index.html`, `style.css`, `404.html` → Upload.

**Bước 2. Certificate (bỏ qua nếu không có domain)**

1. Đổi region sang **US East (N. Virginia) us-east-1** → **Certificate Manager → Request**.
2. Domain: `www.example.com` (thêm `example.com` nếu muốn apex) → DNS validation → Request.
3. **Create records in Route 53** → chờ *Issued*.

**Bước 3. CloudFront distribution**

1. **CloudFront → Create distribution** (giao diện mới có thể hỏi chọn *pricing plan* — chọn **Pay-as-you-go** hoặc **Free plan** nếu phù hợp).
2. *Origin domain*: chọn `demo-site-<account-id>.s3.ap-northeast-1.amazonaws.com` (**không** chọn endpoint `s3-website`).
3. *Origin access*: **Origin access control settings (recommended)** → **Create new OAC** → giữ mặc định (*Sign requests*) → Create.
4. *Viewer protocol policy*: **Redirect HTTP to HTTPS**.
5. *Cache policy*: **CachingOptimized**.
6. *Alternate domain name (CNAME)*: `www.example.com`; *Custom SSL certificate*: chọn cert vừa tạo.
7. *Default root object*: `index.html`.
8. **Create distribution**. Trên màn hình hiện banner **"The S3 bucket policy needs to be updated"** → bấm **Copy policy** → **Go to S3 bucket permissions** → *Bucket policy → Edit* → dán → Save.
9. Tab **Error pages → Create custom error response**: HTTP 403 → *Customize* → `/404.html`, response code 404. (S3 trả 403 cho key không tồn tại khi CloudFront không có quyền `s3:ListBucket`.)

   > Với **SPA** (React Router…): map cả 403 và 404 → `/index.html`, response **200**.

**Bước 4. Route 53**

Hosted zone `example.com` → **Create record** → `www`, type A, **Alias** → *Alias to CloudFront distribution* → chọn distribution → Create. Lặp lại cho type **AAAA** nếu distribution bật IPv6.

### Cách 2 — AWS CLI

```bash
#!/usr/bin/env bash
set -euo pipefail
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
REGION=ap-northeast-1
BUCKET=demo-site-$ACCOUNT_ID

# 1. Bucket private + upload
aws s3api create-bucket --bucket "$BUCKET" --region $REGION \
  --create-bucket-configuration LocationConstraint=$REGION
aws s3 sync ./site "s3://$BUCKET/"

# 2. OAC
OAC_ID=$(aws cloudfront create-origin-access-control --origin-access-control-config '{
  "Name": "demo-site-oac",
  "SigningProtocol": "sigv4",
  "SigningBehavior": "always",
  "OriginAccessControlOriginType": "s3"
}' --query OriginAccessControl.Id --output text)

# 3. Distribution (không domain riêng; thêm Aliases + ViewerCertificate nếu có cert)
CACHE_POLICY_ID=658327ea-f89d-4fab-a63d-7e88639e58f6   # Managed-CachingOptimized
cat > dist.json <<EOF
{
  "CallerReference": "demo-site-$(date +%s)",
  "Comment": "demo static site",
  "Enabled": true,
  "DefaultRootObject": "index.html",
  "HttpVersion": "http2and3",
  "PriceClass": "PriceClass_200",
  "Origins": {
    "Quantity": 1,
    "Items": [{
      "Id": "s3-origin",
      "DomainName": "$BUCKET.s3.$REGION.amazonaws.com",
      "OriginAccessControlId": "$OAC_ID",
      "S3OriginConfig": { "OriginAccessIdentity": "" }
    }]
  },
  "DefaultCacheBehavior": {
    "TargetOriginId": "s3-origin",
    "ViewerProtocolPolicy": "redirect-to-https",
    "CachePolicyId": "$CACHE_POLICY_ID",
    "Compress": true,
    "AllowedMethods": { "Quantity": 2, "Items": ["GET", "HEAD"] }
  },
  "CustomErrorResponses": {
    "Quantity": 1,
    "Items": [{ "ErrorCode": 403, "ResponsePagePath": "/404.html", "ResponseCode": "404", "ErrorCachingMinTTL": 60 }]
  }
}
EOF
read DIST_ID DIST_DOMAIN < <(aws cloudfront create-distribution --distribution-config file://dist.json \
  --query 'Distribution.[Id,DomainName]' --output text)

# 4. Bucket policy chỉ cho distribution này đọc
aws s3api put-bucket-policy --bucket "$BUCKET" --policy "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [{
    \"Sid\": \"AllowCloudFrontServicePrincipalReadOnly\",
    \"Effect\": \"Allow\",
    \"Principal\": { \"Service\": \"cloudfront.amazonaws.com\" },
    \"Action\": \"s3:GetObject\",
    \"Resource\": \"arn:aws:s3:::$BUCKET/*\",
    \"Condition\": { \"StringEquals\": {
      \"AWS:SourceArn\": \"arn:aws:cloudfront::$ACCOUNT_ID:distribution/$DIST_ID\" } }
  }]
}"

echo "Đợi distribution deploy (~5 phút)..."
aws cloudfront wait distribution-deployed --id "$DIST_ID"
echo "https://$DIST_DOMAIN"
```

Để gắn domain riêng, thêm vào `dist.json`:

```json
  "Aliases": { "Quantity": 1, "Items": ["www.example.com"] },
  "ViewerCertificate": {
    "ACMCertificateArn": "arn:aws:acm:us-east-1:123456789012:certificate/xxxx",
    "SSLSupportMethod": "sni-only",
    "MinimumProtocolVersion": "TLSv1.2_2021"
  }
```

### Cách 3 — Terraform

```hcl
# main.tf
terraform {
  required_version = ">= 1.10"
  required_providers {
    aws = { source = "hashicorp/aws", version = "~> 6.0" }
  }
}

provider "aws" {
  region = "ap-northeast-1"
}

provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

variable "domain_name" {
  description = "Domain gốc đã có hosted zone trong Route 53, ví dụ example.com"
  type        = string
}

variable "subdomain" {
  type    = string
  default = "www"
}

locals {
  fqdn = "${var.subdomain}.${var.domain_name}"
}

data "aws_caller_identity" "current" {}

data "aws_route53_zone" "main" {
  name = var.domain_name
}

# ---------- S3 ----------
resource "aws_s3_bucket" "site" {
  bucket        = "demo-site-${data.aws_caller_identity.current.account_id}"
  force_destroy = true # chỉ dùng cho lab
}

resource "aws_s3_bucket_public_access_block" "site" {
  bucket                  = aws_s3_bucket.site.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# ---------- ACM (us-east-1) ----------
resource "aws_acm_certificate" "site" {
  provider          = aws.us_east_1
  domain_name       = local.fqdn
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "validation" {
  for_each = {
    for o in aws_acm_certificate.site.domain_validation_options : o.domain_name => o
  }
  zone_id         = data.aws_route53_zone.main.zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "site" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.site.arn
  validation_record_fqdns = [for r in aws_route53_record.validation : r.fqdn]
}

# ---------- CloudFront ----------
resource "aws_cloudfront_origin_access_control" "site" {
  name                              = "demo-site-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

resource "aws_cloudfront_distribution" "site" {
  enabled             = true
  comment             = "demo static site"
  default_root_object = "index.html"
  aliases             = [local.fqdn]
  http_version        = "http2and3"
  price_class         = "PriceClass_200"

  origin {
    origin_id                = "s3-origin"
    domain_name              = aws_s3_bucket.site.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.site.id
  }

  default_cache_behavior {
    target_origin_id       = "s3-origin"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = data.aws_cloudfront_cache_policy.optimized.id
    compress               = true
  }

  custom_error_response {
    error_code            = 403
    response_code         = 404
    response_page_path    = "/404.html"
    error_caching_min_ttl = 60
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = aws_acm_certificate_validation.site.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }
}

data "aws_iam_policy_document" "site" {
  statement {
    sid       = "AllowCloudFrontOAC"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.site.arn}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudfront.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "AWS:SourceArn"
      values   = [aws_cloudfront_distribution.site.arn]
    }
  }
}

resource "aws_s3_bucket_policy" "site" {
  bucket     = aws_s3_bucket.site.id
  policy     = data.aws_iam_policy_document.site.json
  depends_on = [aws_s3_bucket_public_access_block.site]
}

# ---------- Route 53 ----------
resource "aws_route53_record" "site" {
  for_each = toset(["A", "AAAA"])
  zone_id  = data.aws_route53_zone.main.zone_id
  name     = local.fqdn
  type     = each.value

  alias {
    name                   = aws_cloudfront_distribution.site.domain_name
    zone_id                = aws_cloudfront_distribution.site.hosted_zone_id
    evaluate_target_health = false
  }
}

output "bucket" {
  value = aws_s3_bucket.site.id
}

output "distribution_id" {
  value = aws_cloudfront_distribution.site.id
}

output "url" {
  value = "https://${local.fqdn}"
}
```

```bash
terraform init
terraform apply -var domain_name=example.com
aws s3 sync ./site "s3://$(terraform output -raw bucket)/"
```

### Script deploy (dùng lại cho CI)

```bash
#!/usr/bin/env bash
# deploy-site.sh <bucket> <distribution-id> [build-dir]
set -euo pipefail
BUCKET=$1; DIST_ID=$2; DIR=${3:-dist}

# Asset có hash → cache 1 năm
aws s3 sync "$DIR" "s3://$BUCKET/" --delete \
  --exclude "*.html" \
  --cache-control "public,max-age=31536000,immutable"

# HTML → luôn kiểm tra lại
aws s3 sync "$DIR" "s3://$BUCKET/" --delete \
  --exclude "*" --include "*.html" \
  --cache-control "no-cache" --content-type "text/html; charset=utf-8"

aws cloudfront create-invalidation --distribution-id "$DIST_ID" --paths "/*.html" "/" >/dev/null
echo "Deployed to $BUCKET, invalidation created."
```

## Kiểm tra kết quả

```bash
curl -sI https://www.example.com | grep -iE '^HTTP|x-cache|content-type'
curl -s  https://www.example.com/khong-ton-tai | head -3                     # trang 404 tuỳ chỉnh
curl -sI "https://$BUCKET.s3.ap-northeast-1.amazonaws.com/index.html" | head -1  # HTTP/1.1 403 Forbidden ✅
```

Đổi `v1` → `v2` trong `index.html`, chạy `deploy-site.sh` → tải lại trang thấy `v2`.

## Dọn dẹp tài nguyên

```bash
terraform destroy -var domain_name=example.com
```

Nếu làm bằng Console/CLI: Disable → Delete distribution (chờ ~5 phút giữa hai bước) → Empty + Delete bucket → xoá OAC → xoá record Route 53 → (tuỳ chọn) xoá certificate.

## Ghi nhớ cho kỳ thi

- Origin S3 REST endpoint + **OAC** = bucket private. Origin **website endpoint** = bucket phải public, chỉ HTTP tới origin.
- Cert CloudFront ở **us-east-1**.
- 403 từ S3 qua CloudFront thường = thiếu bucket policy OAC hoặc object không tồn tại (không có `s3:ListBucket`).
- SPA: custom error response 403/404 → `/index.html` 200.
- Cập nhật nội dung: invalidation hoặc versioned file name.

## Câu hỏi ôn tập

**1.** Sau khi tạo distribution với OAC, truy cập trả `AccessDenied`. Thiếu gì?

<details><summary>Đáp án</summary>

**Bucket policy** cho principal `cloudfront.amazonaws.com` với điều kiện `AWS:SourceArn` = ARN distribution.
</details>

**2.** SPA React: truy cập `/dashboard` trực tiếp bị 403. Sửa thế nào?

<details><summary>Đáp án</summary>

Custom error response: 403 (và 404) → `/index.html`, mã **200**; hoặc CloudFront Function rewrite các path không có phần mở rộng về `/index.html`.
</details>

**3.** Tại sao không nên bật S3 static website hosting trong kiến trúc này?

<details><summary>Đáp án</summary>

Website endpoint chỉ hỗ trợ HTTP và yêu cầu bucket public — không dùng được OAC. REST endpoint + OAC giữ bucket private.
</details>
