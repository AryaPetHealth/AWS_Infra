variable "project_name" {
  type = string
}

variable "environment" {
  type = string
}

variable "aws_region" {
  type = string
}

variable "alert_email" {
  description = "Where alarms are emailed. Empty: alarms still fire and show in the console, but nobody is emailed."
  type        = string
  default     = ""
}

variable "eb_environment_name" {
  type = string
}

variable "eb_autoscaling_group" {
  description = "The EB environment's Auto Scaling group: EC2 metrics for whichever instance is current."
  type        = string
}

variable "db_instance_id" {
  type = string
}

variable "db_allocated_storage_gb" {
  type = number
}

variable "processing_queue_name" {
  type = string
}

variable "processing_dlq_name" {
  type = string
}

variable "apns_application_name" {
  description = "SNS platform application name; empty when push is off."
  type        = string
  default     = ""
}

variable "cloudfront_distribution_id" {
  type = string
}

variable "cognito_user_pool_id" {
  type = string
}

variable "cognito_client_id" {
  type = string
}
