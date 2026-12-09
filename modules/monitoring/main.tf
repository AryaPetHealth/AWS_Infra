# Alarms for every part of the backend, emailed through one SNS topic, plus one
# dashboard. The server's logs are streamed to CloudWatch by the compute module
# (StreamLogs); the log groups below are the ones Elastic Beanstalk creates.
#
# Thresholds are set for a single small instance and pilot traffic: loud enough
# to catch an outage or a stuck queue, quiet enough not to page on a busy minute.

locals {
  name      = "${var.project_name}-${var.environment}"
  namespace = "Arya/${var.environment}"
  log_root  = "/aws/elasticbeanstalk/${var.eb_environment_name}/var/log"
  alarm_to  = [aws_sns_topic.alerts.arn]
}

# --- Where alarms go ---

resource "aws_sns_topic" "alerts" {
  name = "${local.name}-alerts"
  tags = { Name = "${local.name}-alerts" }
}

# AWS emails a confirmation link first; alarms reach the inbox once it's clicked.
resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email != "" ? 1 : 0
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# --- Server (Elastic Beanstalk / EC2) ---

# EB's own verdict (enhanced health): 20 = Degraded, 25 = Severe. It already
# weighs failing requests, CPU and an instance that won't respond.
resource "aws_cloudwatch_metric_alarm" "eb_health" {
  alarm_name          = "${local.name}-server-unhealthy"
  alarm_description   = "The backend (${var.eb_environment_name}) is Degraded or Severe in Elastic Beanstalk for 5 minutes."
  namespace           = "AWS/ElasticBeanstalk"
  metric_name         = "EnvironmentHealth"
  dimensions          = { EnvironmentName = var.eb_environment_name }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 5
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 20
  treat_missing_data  = "breaching" # no health report at all means the environment is gone
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "ec2_cpu" {
  alarm_name          = "${local.name}-server-cpu-high"
  alarm_description   = "Backend server CPU above 85% for 15 minutes (PDF parsing piling up, or the instance is too small)."
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = var.eb_autoscaling_group }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = 85
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "ec2_status" {
  alarm_name          = "${local.name}-server-status-check"
  alarm_description   = "The backend's EC2 instance is failing AWS status checks."
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  dimensions          = { AutoScalingGroupName = var.eb_autoscaling_group }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

# --- API errors, counted from the streamed logs ---

# nginx access log: ip - user [time] "request" status bytes "referer" "agent" "forwarded"
resource "aws_cloudwatch_log_metric_filter" "api_5xx" {
  name           = "${local.name}-api-5xx"
  log_group_name = "${local.log_root}/nginx/access.log"
  pattern        = "[ip, ident, user, time, request, status = 5*, ...]"

  metric_transformation {
    name          = "Api5xx"
    namespace     = local.namespace
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "api_5xx" {
  alarm_name          = "${local.name}-api-5xx"
  alarm_description   = "5 or more server errors (HTTP 5xx) from the API in 5 minutes. Details: ${local.log_root}/nginx/access.log"
  namespace           = local.namespace
  metric_name         = "Api5xx"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 5
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
  depends_on          = [aws_cloudwatch_log_metric_filter.api_5xx]
}

# The app's own output (uvicorn + Python). A traceback is a bug worth reading.
resource "aws_cloudwatch_log_metric_filter" "app_errors" {
  name           = "${local.name}-app-errors"
  log_group_name = "${local.log_root}/eb-docker/containers/eb-current-app/stdouterr.log"
  pattern        = "?Traceback ?\"ERROR:\" ?CRITICAL"

  metric_transformation {
    name          = "AppErrors"
    namespace     = local.namespace
    value         = "1"
    default_value = "0"
  }
}

resource "aws_cloudwatch_metric_alarm" "app_errors" {
  alarm_name          = "${local.name}-app-errors"
  alarm_description   = "The backend logged an error or a Python traceback. Details: ${local.log_root}/eb-docker/containers/eb-current-app/stdouterr.log"
  namespace           = local.namespace
  metric_name         = "AppErrors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  depends_on          = [aws_cloudwatch_log_metric_filter.app_errors]
}

# --- Database (RDS) ---

resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${local.name}-db-cpu-high"
  alarm_description   = "Database CPU above 80% for 15 minutes."
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = { DBInstanceIdentifier = var.db_instance_id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "GreaterThanThreshold"
  threshold           = 80
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "rds_storage" {
  alarm_name          = "${local.name}-db-storage-low"
  alarm_description   = "Database disk below 15% free. It stops accepting writes when full."
  namespace           = "AWS/RDS"
  metric_name         = "FreeStorageSpace"
  dimensions          = { DBInstanceIdentifier = var.db_instance_id }
  statistic           = "Minimum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "LessThanThreshold"
  threshold           = var.db_allocated_storage_gb * 0.15 * 1024 * 1024 * 1024
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "rds_memory" {
  alarm_name          = "${local.name}-db-memory-low"
  alarm_description   = "Database free memory below 64 MB for 15 minutes."
  namespace           = "AWS/RDS"
  metric_name         = "FreeableMemory"
  dimensions          = { DBInstanceIdentifier = var.db_instance_id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 3
  comparison_operator = "LessThanThreshold"
  threshold           = 64 * 1024 * 1024
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "rds_connections" {
  alarm_name          = "${local.name}-db-connections-high"
  alarm_description   = "More than 60 open database connections (a leak, or traffic beyond this instance size)."
  namespace           = "AWS/RDS"
  metric_name         = "DatabaseConnections"
  dimensions          = { DBInstanceIdentifier = var.db_instance_id }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 2
  comparison_operator = "GreaterThanThreshold"
  threshold           = 60
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

# --- Document processing queue (SQS) ---

resource "aws_cloudwatch_metric_alarm" "dlq" {
  alarm_name          = "${local.name}-uploads-failed"
  alarm_description   = "An uploaded document failed processing 5 times and went to the dead-letter queue (${var.processing_dlq_name})."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  dimensions          = { QueueName = var.processing_dlq_name }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

resource "aws_cloudwatch_metric_alarm" "queue_stuck" {
  alarm_name          = "${local.name}-uploads-stuck"
  alarm_description   = "An uploaded document has waited over 15 minutes to be processed: the worker is down or behind."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateAgeOfOldestMessage"
  dimensions          = { QueueName = var.processing_queue_name }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  comparison_operator = "GreaterThanThreshold"
  threshold           = 900
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

# --- Push notifications (SNS → APNs) ---

resource "aws_cloudwatch_metric_alarm" "push_failed" {
  count               = var.apns_application_name != "" ? 1 : 0
  alarm_name          = "${local.name}-push-failing"
  alarm_description   = "3 or more push notifications to iPhones failed in 15 minutes (expired APNs key, or wrong bundle/sandbox)."
  namespace           = "AWS/SNS"
  metric_name         = "NumberOfNotificationsFailed"
  dimensions          = { Application = var.apns_application_name, Platform = "APNS" }
  statistic           = "Sum"
  period              = 900
  evaluation_periods  = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 3
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.alarm_to
  ok_actions          = local.alarm_to
}

# --- One page with everything ---

resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = local.name
  dashboard_body = jsonencode({
    widgets = concat([
      {
        type = "alarm", x = 0, y = 0, width = 24, height = 4
        properties = {
          title = "Alarms"
          alarms = concat(
            [
              aws_cloudwatch_metric_alarm.eb_health.arn,
              aws_cloudwatch_metric_alarm.api_5xx.arn,
              aws_cloudwatch_metric_alarm.app_errors.arn,
              aws_cloudwatch_metric_alarm.ec2_cpu.arn,
              aws_cloudwatch_metric_alarm.ec2_status.arn,
              aws_cloudwatch_metric_alarm.rds_cpu.arn,
              aws_cloudwatch_metric_alarm.rds_storage.arn,
              aws_cloudwatch_metric_alarm.rds_memory.arn,
              aws_cloudwatch_metric_alarm.rds_connections.arn,
              aws_cloudwatch_metric_alarm.dlq.arn,
              aws_cloudwatch_metric_alarm.queue_stuck.arn,
            ],
            aws_cloudwatch_metric_alarm.push_failed[*].arn,
          )
        }
      },
      {
        type = "metric", x = 0, y = 4, width = 8, height = 6
        properties = {
          title   = "Server health (0 OK · 15 warning · 20 degraded · 25 severe)", region = var.aws_region, stat = "Maximum", period = 60
          metrics = [["AWS/ElasticBeanstalk", "EnvironmentHealth", "EnvironmentName", var.eb_environment_name]]
        }
      },
      {
        type = "metric", x = 8, y = 4, width = 8, height = 6
        properties = {
          title = "API errors", region = var.aws_region, stat = "Sum", period = 300
          metrics = [
            [local.namespace, "Api5xx", { label = "HTTP 5xx" }],
            [local.namespace, "AppErrors", { label = "App errors / tracebacks" }],
          ]
        }
      },
      {
        type = "metric", x = 16, y = 4, width = 8, height = 6
        properties = {
          title = "Requests through CloudFront", region = "us-east-1", stat = "Sum", period = 300
          metrics = [
            ["AWS/CloudFront", "Requests", "DistributionId", var.cloudfront_distribution_id, "Region", "Global"],
            ["AWS/CloudFront", "5xxErrorRate", "DistributionId", var.cloudfront_distribution_id, "Region", "Global", { stat = "Average", yAxis = "right", label = "5xx %" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 10, width = 8, height = 6
        properties = {
          title = "CPU %", region = var.aws_region, stat = "Average", period = 300
          metrics = [
            ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.eb_autoscaling_group, { label = "Server" }],
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", var.db_instance_id, { label = "Database" }],
          ]
        }
      },
      {
        type = "metric", x = 8, y = 10, width = 8, height = 6
        properties = {
          title = "Database", region = var.aws_region, period = 300
          metrics = [
            ["AWS/RDS", "DatabaseConnections", "DBInstanceIdentifier", var.db_instance_id, { stat = "Maximum", label = "Connections" }],
            ["AWS/RDS", "FreeStorageSpace", "DBInstanceIdentifier", var.db_instance_id, { stat = "Minimum", yAxis = "right", label = "Free disk (bytes)" }],
          ]
        }
      },
      {
        type = "metric", x = 16, y = 10, width = 8, height = 6
        properties = {
          title = "Document uploads", region = var.aws_region, stat = "Maximum", period = 300
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.processing_queue_name, { label = "Waiting" }],
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.processing_dlq_name, { label = "Failed (DLQ)" }],
            ["AWS/SQS", "ApproximateAgeOfOldestMessage", "QueueName", var.processing_queue_name, { yAxis = "right", label = "Oldest wait (s)" }],
          ]
        }
      },
      {
        type = "metric", x = 0, y = 16, width = 12, height = 6
        properties = {
          title = "Sign-ins (Cognito)", region = var.aws_region, stat = "Sum", period = 3600
          metrics = [
            ["AWS/Cognito", "SignInSuccesses", "UserPool", var.cognito_user_pool_id, "UserPoolClient", var.cognito_client_id, { label = "Successful sign-ins" }],
            ["AWS/Cognito", "SignUpSuccesses", "UserPool", var.cognito_user_pool_id, "UserPoolClient", var.cognito_client_id, { label = "Sign-ups" }],
          ]
        }
      },
      ],
      var.apns_application_name == "" ? [] : [{
        type = "metric", x = 12, y = 16, width = 12, height = 6
        properties = {
          title = "Push notifications", region = var.aws_region, stat = "Sum", period = 3600
          metrics = [
            ["AWS/SNS", "NumberOfNotificationsDelivered", "Application", var.apns_application_name, "Platform", "APNS", { label = "Delivered" }],
            ["AWS/SNS", "NumberOfNotificationsFailed", "Application", var.apns_application_name, "Platform", "APNS", { label = "Failed" }],
          ]
        }
      }],
      [{
        type = "log", x = 0, y = 22, width = 24, height = 8
        properties = {
          title  = "Latest app errors"
          region = var.aws_region
          query  = "SOURCE '${local.log_root}/eb-docker/containers/eb-current-app/stdouterr.log' | fields @timestamp, @message | filter @message like /Traceback|ERROR:|CRITICAL/ | sort @timestamp desc | limit 50"
          view   = "table"
        }
      }],
    )
  })
}
