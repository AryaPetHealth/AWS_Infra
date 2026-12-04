variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "origin_domain" {
  description = "The Elastic Beanstalk environment's CNAME (….elasticbeanstalk.com), without http://."
  type        = string
}