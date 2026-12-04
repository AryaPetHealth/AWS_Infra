# The environment's DNS name (….elasticbeanstalk.com). Unlike endpoint_url -
# the instance's IP on a single-instance environment - it can be a CloudFront
# origin.
output "environment_cname" {
  value = aws_elastic_beanstalk_environment.this.cname
}

output "api_https_url" {
  description = "The API over HTTPS (CloudFront). Use this as the app's apiBaseUrl."
  value       = module.cdn.https_url
}