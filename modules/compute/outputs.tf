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

output "autoscaling_group" {
  description = "The single instance's Auto Scaling group (EB makes one per environment)."
  value       = one(aws_elastic_beanstalk_environment.this.autoscaling_groups)
}
