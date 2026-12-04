# HTTPS in front of the Elastic Beanstalk API. CloudFront gives an
# https://<id>.cloudfront.net address with its own certificate - no domain
# needed - which browsers require for the walker web page (/walk/<code>) to use
# location and the camera. Nothing is cached: every request goes through to the
# API exactly as it does on the EB address.

# Authorization can only reach the origin as part of a cache policy's key, and a
# policy whose MaxTTL is 0 can't have one - so MaxTTL is 1 and DefaultTTL 0,
# which keeps responses uncached since the API sends no Cache-Control.
resource "aws_cloudfront_cache_policy" "api" {
  name        = "${var.project_name}-${var.environment}-api-no-cache"
  comment     = "Forward Authorization and every query string; cache nothing."
  min_ttl     = 0
  default_ttl = 0
  max_ttl     = 1

  parameters_in_cache_key_and_forwarded_to_origin {
    enable_accept_encoding_gzip   = true
    enable_accept_encoding_brotli = true

    headers_config {
      header_behavior = "whitelist"
      headers {
        items = ["Authorization"]
      }
    }
    cookies_config {
      cookie_behavior = "none"
    }
    query_strings_config {
      query_string_behavior = "all"
    }
  }
}

# Every other header, cookie and query string goes through; Host becomes the EB
# address.
data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

resource "aws_cloudfront_distribution" "api" {
  comment         = "${var.project_name}-ebstalk-${var.environment}-env over HTTPS"
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2and3"
  # Edge locations in India included; cheaper than PriceClass_All.
  price_class = "PriceClass_200"

  origin {
    origin_id   = "eb-api"
    domain_name = var.origin_domain

    custom_origin_config {
      # The EB environment has no certificate yet, so CloudFront reaches it over
      # plain HTTP: phone -> CloudFront is encrypted, CloudFront -> EB is not.
      # Fine for the pilot; give EB a certificate before launch.
      origin_protocol_policy   = "http-only"
      http_port                = 80
      https_port               = 443
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 60
      origin_keepalive_timeout = 5
    }
  }

  default_cache_behavior {
    target_origin_id         = "eb-api"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = aws_cloudfront_cache_policy.api.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer_except_host.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = { Name = "${var.project_name}-${var.environment}-api-cdn" }
}

module "cdn" {
  source = "./modules/cdn"

  project_name  = var.project_name
  environment   = var.environment
  origin_domain = module.compute.environment_cname
}