data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# --- IAM: EC2 instance role for the EB app ---

resource "aws_iam_role" "eb_ec2" {
  name = "${var.project_name}-ebstalk-${var.environment}-role"
  tags = { Name = "${var.project_name}-ebstalk-${var.environment}-role" }

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "eb_web_tier" {
  role       = aws_iam_role.eb_ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AWSElasticBeanstalkWebTier"
}

resource "aws_iam_role_policy" "app_permissions" {
  name = "${var.project_name}-ebstalk-${var.environment}-policy"
  role = aws_iam_role.eb_ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat([
      {
        Sid      = "Textract"
        Effect   = "Allow"
        Action   = ["textract:AnalyzeDocument", "textract:DetectDocumentText"]
        Resource = "*"
      },
      {
        Sid    = "DocumentsBucket"
        Effect = "Allow"
        # Delete: the worker deletes each upload as soon as it has read it (the app
        # keeps originals on the phone). The bucket is versioned, so removing the file
        # for real means deleting its versions, not just adding a delete marker.
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:DeleteObjectVersion"]
        Resource = "${var.documents_bucket_arn}/*"
      },
      {
        # Listing an upload's versions so each one can be deleted.
        Sid      = "DocumentsBucketVersions"
        Effect   = "Allow"
        Action   = ["s3:ListBucketVersions"]
        Resource = var.documents_bucket_arn
      },
      {
        Sid      = "ProcessingQueue"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
        Resource = var.processing_queue_arn
      },
      {
        Sid      = "ApnsPush"
        Effect   = "Allow"
        Action   = ["sns:CreatePlatformEndpoint", "sns:Publish", "sns:GetEndpointAttributes", "sns:SetEndpointAttributes", "sns:DeleteEndpoint"]
        Resource = "*"
      },
      {
        Sid      = "DbSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = var.db_secret_arn
      }
      ],
      # Backend dev-login (DEV_AUTH_ENABLED) uses Cognito admin auth. Originally
      # added by hand in AWS; codified here so applies stop removing it.
      var.environment == "dev" ? [
        {
          Sid    = "CognitoAuth"
          Effect = "Allow"
          Action = [
            "cognito-idp:AdminCreateUser",
            "cognito-idp:AdminSetUserPassword",
            "cognito-idp:AdminInitiateAuth",
            "cognito-idp:AdminGetUser",
            "cognito-idp:InitiateAuth",
            "cognito-idp:GlobalSignOut",
          ]
          Resource = var.cognito_user_pool_arn
        }
      ] : []
    )
  })
}

resource "aws_iam_instance_profile" "eb_ec2" {
  name = "${var.project_name}-ebstalk-${var.environment}-profile"
  role = aws_iam_role.eb_ec2.name
  tags = { Name = "${var.project_name}-ebstalk-${var.environment}-profile" }
}

# --- Elastic Beanstalk ---

resource "aws_elastic_beanstalk_application" "this" {
  name = "${var.project_name}-ebstalk-${var.environment}"
  tags = { Name = "${var.project_name}-ebstalk-${var.environment}" }
}

resource "aws_elastic_beanstalk_environment" "this" {
  name                = "${var.project_name}-ebstalk-${var.environment}-env"
  application         = aws_elastic_beanstalk_application.this.name
  tags                = { Name = "${var.project_name}-ebstalk-${var.environment}-env" }
  solution_stack_name = var.eb_solution_stack_name

  setting {
    namespace = "aws:autoscaling:launchconfiguration"
    name      = "InstanceType"
    value     = var.eb_instance_type
  }

  setting {
    namespace = "aws:autoscaling:launchconfiguration"
    name      = "IamInstanceProfile"
    value     = aws_iam_instance_profile.eb_ec2.name
  }

  setting {
    namespace = "aws:autoscaling:launchconfiguration"
    name      = "SecurityGroups"
    value     = var.security_group_id
  }

  setting {
    namespace = "aws:elasticbeanstalk:environment"
    name      = "EnvironmentType"
    value     = "SingleInstance"
  }

  setting {
    namespace = "aws:ec2:vpc"
    name      = "VPCId"
    value     = data.aws_vpc.default.id
  }

  setting {
    namespace = "aws:ec2:vpc"
    name      = "Subnets"
    value     = join(",", data.aws_subnets.default.ids)
  }

  setting {
    namespace = "aws:ec2:vpc"
    name      = "AssociatePublicIpAddress"
    value     = "true"
  }

  # Matches the app repo's .ebextensions; without it Terraform resets EB's 600s default.
  setting {
    namespace = "aws:elasticbeanstalk:command"
    name      = "Timeout"
    value     = "1800"
  }

  dynamic "setting" {
    for_each = var.environment_variables
    content {
      namespace = "aws:elasticbeanstalk:application:environment"
      name      = setting.key
      value     = setting.value
    }
  }
}
