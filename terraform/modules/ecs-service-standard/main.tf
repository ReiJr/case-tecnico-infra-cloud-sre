locals {
  name_prefix = "${var.product}-${var.service_name}-${var.environment}"

  common_tags = merge(
    {
      product     = var.product
      service     = var.service_name
      environment = var.environment
      owner       = var.owner
      cost_center = var.cost_center
      managed_by  = "terraform"
    },
    var.additional_tags
  )

  container_env = [
    for k, v in var.environment_variables : {
      name  = k
      value = v
    }
  ]

  container_secrets = [
    for k, v in var.secret_arns : {
      name      = k
      valueFrom = v
    }
  ]
}

# -----------------------------------------------------------------------------
# CloudWatch Log Group com retencao explicita (previne custo infinito de logs)
# -----------------------------------------------------------------------------
resource "aws_cloudwatch_log_group" "this" {
  name              = "/ecs/${var.environment}/${var.product}/${var.service_name}"
  retention_in_days = var.log_retention_in_days
  kms_key_id        = var.kms_key_arn

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# IAM Roles separadas: Execution Role (ECS Agent) e Task Role (Aplicacao)
# -----------------------------------------------------------------------------
resource "aws_iam_role" "execution" {
  name = "${local.name_prefix}-exec-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "execution_default" {
  role       = aws_iam_role.execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "execution_secrets" {
  count = length(var.secret_arns) > 0 ? 1 : 0

  name = "${local.name_prefix}-secrets-read"
  role = aws_iam_role.execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid      = "ReadConfiguredSecrets"
          Effect   = "Allow"
          Action   = ["secretsmanager:GetSecretValue", "ssm:GetParameters"]
          Resource = values(var.secret_arns)
        }
      ],
      var.kms_key_arn != null ? [
        {
          Sid      = "DecryptConfiguredSecrets"
          Effect   = "Allow"
          Action   = ["kms:Decrypt"]
          Resource = [var.kms_key_arn]
        }
      ] : []
    )
  })
}

resource "aws_iam_role" "task" {
  name = "${local.name_prefix}-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# ECS Task Definition (Fargate + hardening basico + logs estruturados)
# -----------------------------------------------------------------------------
resource "aws_ecs_task_definition" "this" {
  family                   = local.name_prefix
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = tostring(var.cpu)
  memory                   = tostring(var.memory)
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name                   = var.service_name
      image                  = var.container_image
      essential              = true
      privileged             = false
      readonlyRootFilesystem = var.readonly_root_filesystem
      portMappings = [
        {
          containerPort = var.container_port
          hostPort      = var.container_port
          protocol      = "tcp"
        }
      ]
      environment = local.container_env
      secrets     = local.container_secrets
      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.this.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = var.service_name
        }
      }
    }
  ])

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# ECS Service com Circuit Breaker, Rollback automatico e guardrails de HA
# -----------------------------------------------------------------------------
resource "aws_ecs_service" "this" {
  name                              = local.name_prefix
  cluster                           = var.cluster_arn
  task_definition                   = aws_ecs_task_definition.this.arn
  desired_count                     = var.min_capacity
  launch_type                       = "FARGATE"
  enable_execute_command            = var.enable_execute_command
  propagate_tags                    = "SERVICE"
  health_check_grace_period_seconds = var.target_group_arn != null ? var.health_check_grace_period_seconds : null

  deployment_minimum_healthy_percent = var.environment == "prod" ? 100 : 50
  deployment_maximum_percent         = 200

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  network_configuration {
    subnets          = var.subnet_ids
    security_groups  = var.security_group_ids
    assign_public_ip = false
  }

  dynamic "load_balancer" {
    for_each = var.target_group_arn != null ? [1] : []
    content {
      target_group_arn = var.target_group_arn
      container_name   = var.service_name
      container_port   = var.container_port
    }
  }

  # Guardrails de producao e coerencia de capacidade validados no plan
  lifecycle {
    # Evita que terraform apply reduza tasks durante um pico escalado pelo Auto Scaling
    ignore_changes = [desired_count]

    precondition {
      condition     = var.max_capacity >= var.min_capacity
      error_message = "max_capacity deve ser maior ou igual a min_capacity."
    }

    precondition {
      condition     = var.environment != "prod" || var.min_capacity >= 2
      error_message = "Servicos em producao exigem min_capacity >= 2 para evitar ponto unico de falha (SPOF)."
    }

    precondition {
      condition     = var.environment != "prod" || length(var.subnet_ids) >= 2
      error_message = "Servicos em producao exigem ao menos 2 subnets em AZs distintas."
    }
  }

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Application Auto Scaling (CPU e Memoria) - elasticidade para variacao diaria e 3x
# -----------------------------------------------------------------------------
resource "aws_appautoscaling_target" "this" {
  max_capacity       = var.max_capacity
  min_capacity       = var.min_capacity
  resource_id        = "service/${var.cluster_name}/${aws_ecs_service.this.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"
}

resource "aws_appautoscaling_policy" "cpu" {
  name               = "${local.name_prefix}-cpu-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.this.resource_id
  scalable_dimension = aws_appautoscaling_target.this.scalable_dimension
  service_namespace  = aws_appautoscaling_target.this.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }

    target_value       = var.cpu_target_value
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}

resource "aws_appautoscaling_policy" "memory" {
  name               = "${local.name_prefix}-memory-scaling"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.this.resource_id
  scalable_dimension = aws_appautoscaling_target.this.scalable_dimension
  service_namespace  = aws_appautoscaling_target.this.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageMemoryUtilization"
    }

    target_value       = var.memory_target_value
    scale_in_cooldown  = 300
    scale_out_cooldown = 60
  }
}
