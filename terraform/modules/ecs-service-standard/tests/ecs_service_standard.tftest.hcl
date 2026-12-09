mock_provider "aws" {}

variables {
  service_name          = "billing-api"
  environment           = "prod"
  aws_region            = "sa-east-1"
  product               = "saas-billing"
  owner                 = "squad-pagamentos"
  cost_center           = "cc-billing-01"
  cluster_arn           = "arn:aws:ecs:sa-east-1:123456789012:cluster/prod-core"
  cluster_name          = "prod-core"
  container_image       = "123456789012.dkr.ecr.sa-east-1.amazonaws.com/billing-api@sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
  container_port        = 8080
  cpu                   = 512
  memory                = 1024
  subnet_ids            = ["subnet-01111111111111111", "subnet-02222222222222222"]
  security_group_ids    = ["sg-0123456789abcdef0"]
  target_group_arn      = "arn:aws:elasticloadbalancing:sa-east-1:123456789012:targetgroup/billing-api-prod/1234567890abcdef"
  min_capacity          = 2
  max_capacity          = 8
  log_retention_in_days = 30

  secret_arns = {
    DB_PASSWORD = "arn:aws:secretsmanager:sa-east-1:123456789012:secret:prod/billing-api/db-password-AbCdEf"
  }
}

run "prod_valid_configuration" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.this.retention_in_days == 30
    error_message = "Log Group de producao deve ter retencao explicita de 30 dias."
  }

  assert {
    condition     = aws_ecs_service.this.deployment_circuit_breaker[0].enable == true && aws_ecs_service.this.deployment_circuit_breaker[0].rollback == true
    error_message = "Circuit breaker com rollback automatico deve estar habilitado."
  }

  assert {
    condition     = aws_ecs_service.this.network_configuration[0].assign_public_ip == false
    error_message = "Tasks ECS nao devem receber IP publico."
  }

  assert {
    condition     = aws_ecs_service.this.deployment_minimum_healthy_percent == 100
    error_message = "Producao deve manter 100% de tasks saudaveis durante deploy."
  }

  assert {
    condition     = length(aws_ecs_service.this.load_balancer) == 1
    error_message = "Target Group deve estar associado ao servico ECS."
  }

  assert {
    condition     = aws_appautoscaling_target.this.min_capacity == 2 && aws_appautoscaling_target.this.max_capacity == 8
    error_message = "Auto Scaling deve respeitar min_capacity=2 e max_capacity=8."
  }

  assert {
    condition     = aws_ecs_service.this.tags["product"] == "saas-billing" && aws_ecs_service.this.tags["cost_center"] == "cc-billing-01" && aws_ecs_service.this.tags["owner"] == "squad-pagamentos"
    error_message = "Tags obrigatorias de FinOps e ownership devem estar presentes no servico."
  }

  assert {
    condition     = length(aws_iam_role_policy.execution_secrets) == 1
    error_message = "Politica restrita de leitura de segredos deve ser criada quando secret_arns for informado."
  }
}

run "dev_allows_single_task_and_shorter_retention" {
  command = plan

  variables {
    environment           = "dev"
    min_capacity          = 1
    max_capacity          = 2
    log_retention_in_days = 7
    subnet_ids            = ["subnet-01111111111111111"]
    target_group_arn      = null
    secret_arns           = {}
  }

  assert {
    condition     = aws_cloudwatch_log_group.this.retention_in_days == 7
    error_message = "Ambiente dev deve aceitar retencao reduzida de 7 dias."
  }

  assert {
    condition     = aws_ecs_service.this.desired_count == 1
    error_message = "Ambiente dev deve permitir 1 task para economia de custos."
  }

  assert {
    condition     = length(aws_iam_role_policy.execution_secrets) == 0
    error_message = "Nao deve criar politica de segredos quando secret_arns estiver vazio."
  }
}

run "reject_prod_single_task_spof" {
  command = plan

  variables {
    environment  = "prod"
    min_capacity = 1
    max_capacity = 4
  }

  expect_failures = [
    aws_ecs_service.this
  ]
}

run "reject_prod_single_subnet" {
  command = plan

  variables {
    environment = "prod"
    subnet_ids  = ["subnet-01111111111111111"]
  }

  expect_failures = [
    aws_ecs_service.this
  ]
}

run "reject_latest_container_tag" {
  command = plan

  variables {
    container_image = "123456789012.dkr.ecr.sa-east-1.amazonaws.com/billing-api:latest"
  }

  expect_failures = [
    var.container_image
  ]
}

run "reject_invalid_environment" {
  command = plan

  variables {
    environment = "production"
  }

  expect_failures = [
    var.environment
  ]
}

run "reject_invalid_log_retention" {
  command = plan

  variables {
    log_retention_in_days = 0
  }

  expect_failures = [
    var.log_retention_in_days
  ]
}
