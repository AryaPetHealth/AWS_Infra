data "aws_vpc" "default" {
  default = true
}

locals {
  # AWS account IDs are unique per-account, so appending it guarantees a
  # globally-unique S3 bucket name without requiring manual input.
  documents_bucket_name = coalesce(
    var.documents_bucket_name != "" ? var.documents_bucket_name : null,
    "${var.project_name}-${var.environment}-documents-${data.aws_caller_identity.current.account_id}"
  )
}

# Shared by compute (attached to the EC2 instance) and database (source of
# the RDS ingress rule) — lives at root so neither module depends on the
# other's output, which would create a module cycle.
resource "aws_security_group" "app" {
  name        = "${var.project_name}-ebstalk-${var.environment}-sg"
  description = "EB app instance"
  vpc_id      = data.aws_vpc.default.id
  tags        = { Name = "${var.project_name}-ebstalk-${var.environment}-sg" }

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

module "cognito" {
  source = "./modules/cognito"

  project_name = var.project_name
  environment  = var.environment

  enable_apple_signin = var.enable_apple_signin
  apple_services_id   = var.apple_services_id
  apple_team_id       = var.apple_team_id
  apple_key_id        = var.apple_key_id
  apple_private_key   = var.apple_private_key

  callback_urls = var.cognito_callback_urls
  logout_urls   = var.cognito_logout_urls
}

# The APNs .p8 key, put in Secrets Manager by hand (see variables.tf). Read here
# only to hand to SNS; it also ends up in the (encrypted) Terraform state.
data "aws_secretsmanager_secret_version" "apns_signing_key" {
  count     = var.enable_apns ? 1 : 0
  secret_id = var.apns_signing_key_secret
}

module "storage" {
  source = "./modules/storage"

  project_name          = var.project_name
  environment           = var.environment
  documents_bucket_name = local.documents_bucket_name

  enable_apns         = var.enable_apns
  apns_signing_key    = var.enable_apns ? data.aws_secretsmanager_secret_version.apns_signing_key[0].secret_string : ""
  apns_signing_key_id = var.apns_signing_key_id
  apns_team_id        = var.apns_team_id
  apns_bundle_id      = var.apns_bundle_id
  apns_sandbox        = var.apns_sandbox
}

module "database" {
  source = "./modules/database"

  project_name = var.project_name
  environment  = var.environment

  app_security_group_id = aws_security_group.app.id

  db_name              = var.db_name
  db_username          = var.db_username
  db_instance_class    = var.db_instance_class
  db_allocated_storage = var.db_allocated_storage
}

module "compute" {
  source = "./modules/compute"

  project_name = var.project_name
  environment  = var.environment

  security_group_id = aws_security_group.app.id

  eb_instance_type       = var.environment == "dev" ? var.eb_instance_type_dev : var.eb_instance_type
  eb_solution_stack_name = var.eb_solution_stack_name

  documents_bucket_arn = module.storage.documents_bucket_arn
  processing_queue_arn = module.storage.processing_queue_arn
  db_secret_arn        = module.database.secret_arn

  cognito_user_pool_arn = module.cognito.user_pool_arn

  environment_variables = {
    AWS_REGION                = var.aws_region
    S3_DOCUMENTS_BUCKET       = module.storage.documents_bucket_name
    SQS_PROCESSING_QUEUE_URL  = module.storage.processing_queue_url
    SNS_APNS_PLATFORM_APP_ARN = module.storage.apns_platform_application_arn
    DB_SECRET_ARN             = module.database.secret_arn
    COGNITO_USER_POOL_ID      = module.cognito.user_pool_id
    COGNITO_APP_CLIENT_ID     = module.cognito.user_pool_client_id
  }
}

module "cdn" {
  source = "./modules/cdn"

  project_name  = var.project_name
  environment   = var.environment
  origin_domain = module.compute.environment_cname
}

module "monitoring" {
  source = "./modules/monitoring"

  project_name = var.project_name
  environment  = var.environment
  aws_region   = var.aws_region
  alert_email  = var.alert_email

  eb_environment_name  = module.compute.environment_name
  eb_autoscaling_group = module.compute.autoscaling_group

  db_instance_id          = module.database.instance_id
  db_allocated_storage_gb = var.db_allocated_storage

  processing_queue_name = module.storage.processing_queue_name
  processing_dlq_name   = module.storage.processing_dlq_name
  apns_application_name = module.storage.apns_platform_application_name

  cloudfront_distribution_id = module.cdn.distribution_id
  cognito_user_pool_id       = module.cognito.user_pool_id
  cognito_client_id          = module.cognito.user_pool_client_id
}
