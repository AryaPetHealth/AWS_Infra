output "environment_endpoint_url" {
  value = aws_elastic_beanstalk_environment.this.endpoint_url
}

output "application_name" {
  value = aws_elastic_beanstalk_application.this.name
}

output "environment_name" {
  value = aws_elastic_beanstalk_environment.this.name
}

# The environment's DNS name (….elasticbeanstalk.com). Unlike endpoint_url -
# the instance's IP on a single-instance environment - it can be a CloudFront
# origin.
output "environment_cname" {
  value = aws_elastic_beanstalk_environment.this.cname
}
