# CloudFront & ACM (HTTPS)

> **Mục tiêu:**
> - Hiểu CDN CloudFront: distribution, origin, cache behavior, cache policy, TTL, invalidation
> - Bảo vệ S3 origin bằng **OAC** (Origin Access Control)
> - Xin certificate miễn phí với **ACM**, xác thực bằng DNS, nhớ quy tắc **us-east-1** cho CloudFront
> - Bật HTTPS cho ALB và cho CloudFront với domain riêng
>
> **Liên quan chứng chỉ:** SAA (nặng), DVA, SOA, SCS
> **Chi phí lab:** ACM public cert **miễn phí**; CloudFront có Always Free 1 TB data ra + 10 triệu request/tháng; hoặc gói flat-rate (Free/Pro…) (cập nhật: 12/2026)

## Khái niệm

### CloudFront

**CloudFront** là CDN: cache nội dung tại hàng trăm edge location gần người dùng, giảm độ trễ và giảm tải cho origin. Ngoài cache tĩnh, nó còn tăng tốc nội dung động (kết nối TLS kết thúc ở edge, đi tiếp bằng backbone AWS), chống DDoS (Shield Standard miễn phí) và gắn được WAF.

| Khái niệm | Ý nghĩa |
|---|---|
| **Distribution** | Một "cấu hình CDN", có domain `dxxxxxxxx.cloudfront.net` và có thể gắn domain riêng (alternate domain / CNAME) |
| **Origin** | Nguồn nội dung: S3 bucket, ALB, API Gateway, MediaStore, bất kỳ HTTP server nào (custom origin), **VPC origin** (ALB/NLB/EC2 private) |
| **Origin group** | Primary + secondary origin → failover khi lỗi 5xx/4xx |
| **Cache behavior** | Quy tắc theo path pattern (`/api/*`, `/static/*`, `Default (*)`) → origin nào, cache policy nào, method nào, viewer protocol |
| **Cache policy** | Cái gì nằm trong **cache key** (header, cookie, query string) + TTL. Có managed policy: `CachingOptimized`, `CachingDisabled` |
| **Origin request policy** | Header/cookie/query **gửi tới origin** nhưng không đưa vào cache key. Managed: `AllViewer`, `AllViewerExceptHostHeader` |
| **Response headers policy** | Thêm header bảo mật (HSTS, CSP), CORS |
| **Invalidation** | Xoá cache trước hạn: `/*`, `/index.html`. 1.000 path/tháng miễn phí |
| **OAC** | Cho phép CloudFront ký request (SigV4) tới S3 → bucket có thể **hoàn toàn private**. Thay thế OAI cũ |
| **Signed URL / Signed cookie** | Giới hạn truy cập nội dung trả phí/riêng tư |
| **CloudFront Functions / Lambda@Edge** | Code chạy ở edge: rewrite URL, thêm header, auth đơn giản (Functions: JS nhẹ, < 1ms) / logic phức tạp, gọi mạng (Lambda@Edge) |

### ACM — AWS Certificate Manager

| | |
|---|---|
| Public certificate | **Miễn phí**, tự gia hạn (nếu record DNS validation còn tồn tại) |
| Validation | **DNS** (khuyến nghị, tự gia hạn) hoặc Email |
| Phạm vi | **Regional** — cert chỉ dùng được ở region đã tạo |
| Dùng được với | ALB, NLB, CloudFront, API Gateway, App Runner, Elastic Beanstalk… (không cài trực tiếp lên EC2 được; ACM có tuỳ chọn *exportable* public cert có tính phí) |
| Private CA | **AWS Private CA** — trả phí, cho cert nội bộ |

> 📝 **Thi:** Certificate cho **CloudFront** phải tạo ở **us-east-1 (N. Virginia)** dù origin ở Tokyo. Certificate cho **ALB** phải ở **cùng region với ALB**. Đây là câu hỏi kinh điển.

## Sơ đồ

```mermaid
flowchart LR
    U((Người dùng<br/>https://www.example.com)) -->|DNS Alias| R53[Route 53]
    U -->|TLS: cert ACM us-east-1| CF[CloudFront<br/>Edge location]
    CF -->|"/* (default)<br/>CachingOptimized<br/>OAC SigV4"| S3[(S3 bucket private<br/>SPA / static)]
    CF -->|"/api/*<br/>CachingDisabled<br/>AllViewerExceptHostHeader"| ALB[ALB Tokyo<br/>cert ACM ap-northeast-1]
    ALB --> APP[ECS / EC2]
    WAF[AWS WAF] -.gắn vào.-> CF
```

## Thực hành

### 1. Xin certificate ACM bằng DNS validation

**Console (cho ALB — region Tokyo):**

1. Chọn region **ap-northeast-1** → **Certificate Manager** → **Request** → *Request a public certificate*.
2. *Fully qualified domain name*: `example.com`; *Add another name*: `*.example.com`.
3. *Validation method*: **DNS validation**; *Key algorithm*: RSA 2048 (hoặc ECDSA P-256) → **Request**.
4. Mở cert vừa tạo → **Create records in Route 53** → chọn domain → Create records.
5. Chờ trạng thái **Issued** (thường < 5 phút; nếu DNS ở nhà cung cấp khác, thêm CNAME thủ công).

**Cho CloudFront:** lặp lại y hệt nhưng **đổi region sang us-east-1** trước khi request.

**CLI:**

```bash
CERT_ARN=$(aws acm request-certificate --region us-east-1 \
  --domain-name example.com --subject-alternative-names '*.example.com' \
  --validation-method DNS --query CertificateArn --output text)

# Lấy record CNAME cần tạo
aws acm describe-certificate --region us-east-1 --certificate-arn "$CERT_ARN" \
  --query 'Certificate.DomainValidationOptions[0].ResourceRecord'
# { "Name": "_3a1b....example.com.", "Type": "CNAME", "Value": "_9f8e....acm-validations.aws." }

# Tạo record đó trong Route 53 (change batch UPSERT CNAME), rồi chờ:
aws acm wait certificate-validated --region us-east-1 --certificate-arn "$CERT_ARN"
```

**Terraform** (validation tự động hoàn toàn):

```hcl
provider "aws" {
  alias  = "us_east_1"
  region = "us-east-1"
}

resource "aws_acm_certificate" "cf" {
  provider                  = aws.us_east_1        # CloudFront → us-east-1
  domain_name               = "example.com"
  subject_alternative_names = ["*.example.com"]
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cert_validation" {
  for_each = {
    for dvo in aws_acm_certificate.cf.domain_validation_options : dvo.domain_name => {
      name   = dvo.resource_record_name
      record = dvo.resource_record_value
      type   = dvo.resource_record_type
    }
  }

  zone_id         = data.aws_route53_zone.main.zone_id
  name            = each.value.name
  type            = each.value.type
  records         = [each.value.record]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "cf" {
  provider                = aws.us_east_1
  certificate_arn         = aws_acm_certificate.cf.arn
  validation_record_fqdns = [for r in aws_route53_record.cert_validation : r.fqdn]
}
```

> 💡 `example.com` và `*.example.com` dùng **chung một** record validation, nên `for_each` theo `domain_name` có thể sinh trùng — `allow_overwrite = true` xử lý chuyện đó.

### 2. HTTPS cho ALB

Đã trình bày ở [chương Load Balancer](04-load-balancer.md#https--redirect-http--https): listener 443 với `certificate_arn` (cert **Tokyo**) + listener 80 redirect 301.

### 3. CloudFront trước ALB (nội dung động)

Console → **CloudFront** → **Create distribution**:

1. *Origin domain*: chọn ALB `demo-alb-...elb.amazonaws.com`.
2. *Protocol*: **HTTPS only** (ALB cần cert cho một domain như `origin.example.com`, và *Origin domain* nên đặt là domain đó để TLS khớp tên); hoặc HTTP only khi lab.
3. *Add custom header*: `X-Origin-Verify: <chuỗi-bí-mật-dài>` — ALB rule chỉ forward khi header khớp, còn lại trả 403.
4. *Default cache behavior*: Viewer protocol **Redirect HTTP to HTTPS**; Allowed methods **GET, HEAD, OPTIONS, PUT, POST, PATCH, DELETE**; Cache policy **CachingDisabled**; Origin request policy **AllViewerExceptHostHeader**.
5. *Web Application Firewall*: bật bảo vệ (tuỳ chọn, tính phí WAF).
6. *Alternate domain name*: `app.example.com`; *Custom SSL certificate*: chọn cert **us-east-1**.
7. **Create distribution** → chờ *Deploying* → *Enabled* (~5 phút).
8. Route 53: A **Alias** `app.example.com` → distribution.

Giới hạn SG của ALB chỉ nhận từ CloudFront:

```bash
PL_ID=$(aws ec2 describe-managed-prefix-lists \
  --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
  --query 'PrefixLists[0].PrefixListId' --output text)

aws ec2 authorize-security-group-ingress --group-id "$ALB_SG" \
  --ip-permissions "IpProtocol=tcp,FromPort=443,ToPort=443,PrefixListIds=[{PrefixListId=$PL_ID}]"
# rồi revoke rule 0.0.0.0/0
```

### 4. CloudFront trước S3 với OAC

Lab đầy đủ (S3 + CloudFront + ACM + Route 53, cả CLI và Terraform) ở [Lab Static website](../05-storage-database/02-lab-static-website.md). Bucket policy mấu chốt:

```json
{
  "Version": "2012-10-17",
  "Statement": [{
    "Sid": "AllowCloudFrontOAC",
    "Effect": "Allow",
    "Principal": { "Service": "cloudfront.amazonaws.com" },
    "Action": "s3:GetObject",
    "Resource": "arn:aws:s3:::demo-site-123456789012/*",
    "Condition": {
      "StringEquals": {
        "AWS:SourceArn": "arn:aws:cloudfront::123456789012:distribution/E1ABCDEF2GHIJK"
      }
    }
  }]
}
```

### 5. Cache và invalidation

| Loại file | Chiến lược |
|---|---|
| `index.html` | TTL ngắn (`Cache-Control: no-cache` hoặc `max-age=60`) |
| JS/CSS có hash trong tên (`app.3f9a1c.js`) | TTL dài: `Cache-Control: public, max-age=31536000, immutable` |
| Ảnh người dùng upload | TTL trung bình, đổi tên file khi cập nhật |
| API | `CachingDisabled` |

```bash
aws cloudfront create-invalidation --distribution-id E1ABCDEF2GHIJK --paths "/index.html" "/assets/*"
```

> 💡 **Mẹo:** Đổi tên file (versioning) thay vì invalidation — nhanh hơn, không tốn phí, không phụ thuộc thời gian lan truyền.

### 6. CloudFront Function — thêm header bảo mật / rewrite SPA

```javascript
// Viewer request: /about → /about/index.html (site tĩnh nhiều thư mục)
function handler(event) {
  var request = event.request;
  var uri = request.uri;
  if (uri.endsWith('/')) {
    request.uri += 'index.html';
  } else if (!uri.includes('.')) {
    request.uri += '/index.html';
  }
  return request;
}
```

## Kiểm tra kết quả

```bash
curl -sI https://app.example.com | grep -iE 'HTTP/|x-cache|via|age'
# HTTP/2 200
# x-cache: Hit from cloudfront     (lần 2 trở đi với nội dung cache được)
# via: 1.1 xxxx.cloudfront.net (CloudFront)

openssl s_client -connect app.example.com:443 -servername app.example.com </dev/null 2>/dev/null \
  | openssl x509 -noout -subject -issuer -dates
# issuer= /C=US/O=Amazon/CN=Amazon RSA 2048 M03
```

## Dọn dẹp tài nguyên

1. CloudFront → chọn distribution → **Disable** → chờ *Deployed* → **Delete**.
2. Xoá record Route 53 Alias.
3. ACM: certificate chỉ xoá được khi không còn gắn vào tài nguyên nào; cert public miễn phí nên có thể giữ.

```bash
ETAG=$(aws cloudfront get-distribution-config --id E1ABCDEF2GHIJK --query ETag --output text)
# Sửa "Enabled": false trong config rồi update-distribution, chờ deployed, sau đó:
aws cloudfront delete-distribution --id E1ABCDEF2GHIJK --if-match "$ETAG"
```

## Ghi nhớ cho kỳ thi

- **ACM cho CloudFront → us-east-1.** ACM cho ALB/API Gateway regional → cùng region.
- S3 origin private → **OAC** (mới) / OAI (cũ). Không cần bật S3 static website hosting.
- **S3 website endpoint** (`bucket.s3-website-...`) chỉ HTTP, không dùng được OAC → CloudFront coi là custom origin.
- Nội dung riêng tư cho người dùng trả phí → **Signed URL** (một file) / **Signed cookie** (nhiều file).
- **Geo restriction**: chặn/cho phép theo quốc gia.
- **Origin Shield**: lớp cache tập trung giảm tải origin.
- **CloudFront Functions** (nhẹ, viewer request/response) vs **Lambda@Edge** (nặng hơn, cả origin request/response, gọi mạng).
- **Global Accelerator** không cache — dùng cho TCP/UDP, IP tĩnh; **CloudFront** cache HTTP.
- Field-level encryption: mã hoá một trường form nhạy cảm từ edge tới origin.

## Câu hỏi ôn tập

**1.** Đã tạo certificate ACM ở `ap-northeast-1` nhưng không thấy nó trong danh sách khi cấu hình CloudFront. Vì sao?

<details><summary>Đáp án</summary>

CloudFront chỉ dùng certificate ở **us-east-1**. Tạo lại cert ở us-east-1.
</details>

**2.** Website tĩnh trên S3 + CloudFront. Yêu cầu: người dùng **không** được truy cập trực tiếp URL S3. Cấu hình?

<details><summary>Đáp án</summary>

Bucket private (Block Public Access bật), tạo **Origin Access Control**, bucket policy chỉ cho `cloudfront.amazonaws.com` với điều kiện `AWS:SourceArn` = ARN distribution.
</details>

**3.** Sau khi deploy, người dùng vẫn thấy `index.html` cũ. Hai cách khắc phục?

<details><summary>Đáp án</summary>

(1) **Invalidation** `/index.html`; (2) đặt `Cache-Control` TTL ngắn cho `index.html` và dùng tên file có hash cho asset.
</details>

**4.** Video khoá học chỉ cho học viên đã mua xem, mỗi khoá gồm hàng trăm file. Dùng gì?

<details><summary>Đáp án</summary>

**CloudFront signed cookies** (nhiều file). Signed URL hợp với từng file riêng lẻ.
</details>
