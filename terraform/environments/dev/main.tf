provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      repository  = "triskin-platform-infra"
      environment = "dev"
      managed_by  = "terraform"
    }
  }
}

module "billing_api" {
  source = "../../modules/ecs-service-standard"

  service_name       = "billing-api"
  environment        = "dev"
  aws_region         = var.aws_region
  product            = "saas-billing"
  owner              = "squad-pagamentos"
  cost_center        = "cc-billing-dev"
  cluster_arn        = var.cluster_arn
  cluster_name       = var.cluster_name
  container_image    = var.container_image
  container_port     = 8080
  cpu                = 256
  memory             = 512
  subnet_ids         = var.subnet_ids
  security_group_ids = var.security_group_ids
  target_group_arn   = var.target_group_arn

  # Em dev: foco em economia (1 task base, teto reduzido e retencao curta de logs)
  min_capacity          = 1
  max_capacity          = 2
  log_retention_in_days = 7

  environment_variables = {
    APP_ENV   = "development"
    LOG_LEVEL = "debug"
  }
}
