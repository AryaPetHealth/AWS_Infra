variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "ap-south-1"
}

variable "project_name" {
  description = "Short name used to prefix/tag resources"
  type        = string
  default     = "arya"
}

variable "environment" {
  description = "Deployment environment name (e.g. dev, prod)"
  type        = string
  default     = "prod"
}

variable "github_repo" {
  description = "GitHub repo (owner/name) allowed to assume the CI IAM role via OIDC"
  type        = string
  default     = "AryaPetHealth/AWS_Infra"
}

# --- Cognito / Sign in with Apple ---
# Deferred until real Apple credentials exist. Cognito still stands up with
# plain username/password auth; flip enable_apple_signin to true and fill
# in the rest once you have them.

variable "enable_apple_signin" {
  description = "Set true once real Sign in with Apple credentials are supplied below"
  type        = bool
  default     = false
}

variable "apple_services_id" {
  description = "Apple 'Sign in with Apple' Services ID, used as the Cognito identity provider client_id"
  type        = string
  sensitive   = true
  default     = ""
}

variable "apple_team_id" {
  description = "Apple Developer Team ID"
  type        = string
  sensitive   = true
  default     = ""
}

variable "apple_key_id" {
  description = "Key ID for the Sign in with Apple private key"
  type        = string
  sensitive   = true
  default     = ""
}

variable "apple_private_key" {
  description = "Contents of the Sign in with Apple .p8 private key"
  type        = string
  sensitive   = true
  default     = ""
}

variable "cognito_callback_urls" {
  description = "Allowed OAuth callback URLs for the Cognito app client"
  type        = list(string)
  default     = ["arya://callback"]
}

variable "cognito_logout_urls" {
  description = "Allowed OAuth logout URLs for the Cognito app client"
  type        = list(string)
  default     = ["arya://logout"]
}

# --- SNS / APNs push ---
# Push alerts to the iOS app (walks with a walker). SNS holds the Apple key and
# signs the pushes; the app server only publishes to SNS and never sees the key.
# The .p8 key itself lives in Secrets Manager (apns_signing_key_secret), never in
# this repo or a tfvars file.

variable "enable_apns" {
  description = "Create the SNS Apple push app (needs the key in Secrets Manager first)"
  type        = bool
  default     = true
}

variable "apns_signing_key_secret" {
  description = "Secrets Manager secret (name or ARN) holding the APNs .p8 token-signing key, as plain text"
  type        = string
  default     = "arya/apns-signing-key"
}

variable "apns_signing_key_id" {
  description = "Key ID of the APNs token-signing key (Apple Developer > Keys)"
  type        = string
  default     = "4CZJ3T87XV"
}

variable "apns_team_id" {
  description = "Apple Developer Team ID (APNs)"
  type        = string
  default     = "9N5AAYZ3D6"
}

variable "apns_bundle_id" {
  description = "iOS app bundle identifier registered for push notifications"
  type        = string
  default     = "in.aryapet.horizon.dev"
}

variable "apns_sandbox" {
  description = "Whether to use the APNs sandbox environment instead of production"
  type        = bool
  default     = false
}

# --- RDS ---

variable "db_name" {
  description = "Postgres database name"
  type        = string
  default     = "arya"
}

variable "db_username" {
  description = "Master username for RDS"
  type        = string
  default     = "arya_admin"
}

variable "db_instance_class" {
  description = "RDS instance class"
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "RDS allocated storage in GB"
  type        = number
  default     = 20
}

# --- Elastic Beanstalk ---

variable "eb_instance_type" {
  description = "EC2 instance type for the Elastic Beanstalk environment (prod; dev overrides via eb_instance_type_dev)"
  type        = string
  default     = "t3.micro"
}

# t3.small (2 GB): the on-instance Docker build (spaCy) on a 1 GB t3.micro runs past
# EB's deploy timeout. Can go back to t3.micro once the image is built in CI and pushed to ECR.
variable "eb_instance_type_dev" {
  description = "EC2 instance type for the dev Elastic Beanstalk environment"
  type        = string
  default     = "t3.small"
}

variable "eb_solution_stack_name" {
  description = "Elastic Beanstalk solution stack (Docker platform)"
  type        = string
  default     = "64bit Amazon Linux 2023 v4.13.4 running Docker"
}

# --- S3 ---

variable "documents_bucket_name" {
  description = "Globally-unique S3 bucket name for uploaded pet health documents. Leave blank to auto-generate one scoped to this AWS account (guaranteed unique)."
  type        = string
  default     = ""
}

# --- Monitoring ---

variable "alert_email" {
  description = "Email for CloudWatch alarms (AWS sends a confirmation link first). Empty: alarms only show in the console."
  type        = string
  default     = ""
}
