# The web page (frontend/), hosted in a PRIVATE S3 bucket behind Amazon CloudFront.
# Only CloudFront can read the bucket (Origin Access Control). Nobody can read it directly.

data "aws_region" "current" {}

resource "aws_s3_bucket" "website" {
  # Checkov (Module 6): findings we accept for a workshop page, each with a reason.
  #checkov:skip=CKV_AWS_18: Access logs are out of scope for the workshop. CloudTrail records changes to the bucket.
  #checkov:skip=CKV_AWS_144: The page can be rebuilt from Git at any time, so it needs no copy in another Region.
  #checkov:skip=CKV_AWS_145: A public web page with no secrets: S3-managed encryption (SSE-S3) is enough.
  #checkov:skip=CKV2_AWS_61: Old file versions are only kept for a workshop, so no lifecycle rules are needed.
  #checkov:skip=CKV2_AWS_62: Nothing needs to react to new files in this bucket.
  bucket_prefix = "${local.name}-website-"
  force_destroy = true # terraform destroy also deletes the page's files
}

resource "aws_s3_bucket_versioning" "website" {
  bucket = aws_s3_bucket.website.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_public_access_block" "website" {
  bucket                  = aws_s3_bucket.website.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "website" {
  bucket = aws_s3_bucket.website.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "website" {
  bucket = aws_s3_bucket.website.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# CloudFront can read the bucket, but only for this distribution. Plain HTTP is refused.
resource "aws_s3_bucket_policy" "website" {
  bucket = aws_s3_bucket.website.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowCloudFrontOnly"
        Effect    = "Allow"
        Principal = { Service = "cloudfront.amazonaws.com" }
        Action    = "s3:GetObject"
        Resource  = "${aws_s3_bucket.website.arn}/*"
        Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.website.arn } }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.website.arn, "${aws_s3_bucket.website.arn}/*"]
        Condition = { Bool = { "aws:SecureTransport" = "false" } }
      },
    ]
  })
  depends_on = [aws_s3_bucket_public_access_block.website]
}

resource "aws_cloudfront_origin_access_control" "website" {
  name                              = "${local.name}-website"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Security headers on every response. The page may only load its own files
# and call the API (API Gateway) in this Region.
resource "aws_cloudfront_response_headers_policy" "website" {
  name    = "${local.name}-security-headers"
  comment = "Commit to Cloud security headers"

  security_headers_config {
    content_security_policy {
      content_security_policy = join("; ", [
        "default-src 'none'",
        "script-src 'self'",
        "style-src 'self'",
        "connect-src 'self' https://*.execute-api.${data.aws_region.current.region}.amazonaws.com",
        "img-src data:",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
      ])
      override = true
    }
    strict_transport_security {
      access_control_max_age_sec = 31536000
      include_subdomains         = true
      preload                    = true
      override                   = true
    }
    content_type_options {
      override = true
    }
    frame_options {
      frame_option = "DENY"
      override     = true
    }
    referrer_policy {
      referrer_policy = "no-referrer"
      override        = true
    }
  }
}

# A short cache time, so a new version of the page shows within a minute of a deployment.
resource "aws_cloudfront_cache_policy" "website" {
  name        = "${local.name}-website"
  min_ttl     = 0
  default_ttl = 60
  max_ttl     = 300

  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_gzip   = true
    enable_accept_encoding_brotli = true
    cookies_config {
      cookie_behavior = "none"
    }
    headers_config {
      header_behavior = "none"
    }
    query_strings_config {
      query_string_behavior = "none"
    }
  }
}

resource "aws_cloudfront_distribution" "website" {
  #checkov:skip=CKV_AWS_68: A static page with no forms that write data. Add AWS WAF for production traffic.
  #checkov:skip=CKV2_AWS_47: No AWS WAF, see CKV_AWS_68.
  #checkov:skip=CKV_AWS_86: Access logs are out of scope for the workshop. Turn them on for production.
  #checkov:skip=CKV_AWS_174: The default *.cloudfront.net certificate. Use your own domain and certificate to set TLSv1.2_2021.
  #checkov:skip=CKV2_AWS_42: The default *.cloudfront.net certificate, see CKV_AWS_174.
  #checkov:skip=CKV_AWS_310: One S3 origin in one Region is enough for a workshop page.
  #checkov:skip=CKV_AWS_374: The page is for everyone, so there is no geo restriction.
  comment             = "Commit to Cloud (${local.name})"
  enabled             = true
  default_root_object = "index.html"
  http_version        = "http2and3"

  origin {
    origin_id                = "website"
    domain_name              = aws_s3_bucket.website.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.website.id
  }

  default_cache_behavior {
    target_origin_id           = "website"
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = aws_cloudfront_cache_policy.website.id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.website.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}

locals {
  website_origin = "https://${aws_cloudfront_distribution.website.domain_name}"

  frontend_dir = "${path.module}/../../frontend"
  content_types = {
    html = "text/html; charset=utf-8"
    js   = "text/javascript; charset=utf-8"
    css  = "text/css; charset=utf-8"
  }
}

# Upload the page...
resource "aws_s3_object" "frontend" {
  for_each     = fileset(local.frontend_dir, "**")
  bucket       = aws_s3_bucket.website.id
  key          = each.value
  source       = "${local.frontend_dir}/${each.value}"
  etag         = filemd5("${local.frontend_dir}/${each.value}")
  content_type = lookup(local.content_types, reverse(split(".", each.value))[0], "application/octet-stream")
}

# ...and a config.json that tells it where this environment's API is.
resource "aws_s3_object" "config" {
  bucket       = aws_s3_bucket.website.id
  key          = "config.json"
  content      = jsonencode({ apiUrl = aws_apigatewayv2_api.http.api_endpoint })
  content_type = "application/json"
}
