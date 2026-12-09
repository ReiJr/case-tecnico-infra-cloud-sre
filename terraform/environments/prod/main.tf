provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      repository  = "triskin-platform-infra"
      environment = "prod"
      managed_by  = "terraform"
    }
  }
}

module "billing_api" {
  source = "../../modules/ecs-service-standard"

  service_name       = "billing-api"
  environment        = "prod"
  aws_region         = var.aws_region
  product            = "saas-billing"
  owner              = "squad-pagamentos"
  cost_center        = "cc-billing-prod"
  cluster_arn        = var.cluster_arn
  cluster_name       = var.cluster_name
  container_image    = var.container_image
  container_port     = 8080
  cpu                = 512
  memory             = 1024
  subnet_ids         = var.subnet_ids
  security_group_ids = var.security_group_ids
  target_group_arn   = var.target_group_arn

  # Em prod: HA garantida (>= 2 tasks em >= 2 AZs), elasticidade para picos/3x e retencao controlada
  min_capacity          = 2
  max_capacity          = 10
  cpu_target_value      = 65
  memory_target_value   = 75
  log_retention_in_days = 30

  environment_variables = {
    APP_ENV   = "production"
    LOG_LEVEL = "info"
  }

  secret_arns = {
    DB_PASSWORD = var.db_password_secret_arn
  }
}
