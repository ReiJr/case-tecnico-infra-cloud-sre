variable "service_name" {
  description = "Nome do servico ECS (ex: billing-api)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.service_name))
    error_message = "service_name deve conter apenas letras minusculas, numeros e hifens."
  }
}

variable "environment" {
  description = "Ambiente de execucao (dev, staging ou prod)."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment deve ser um de: dev, staging, prod."
  }
}

variable "aws_region" {
  description = "Regiao AWS onde o servico e os logs operam."
  type        = string
  default     = "sa-east-1"
}

variable "product" {
  description = "Nome do produto SaaS (obrigatorio para FinOps e ownership)."
  type        = string

  validation {
    condition     = length(trimspace(var.product)) > 0
    error_message = "product e obrigatorio para alocacao de custos."
  }
}

variable "owner" {
  description = "Squad ou time responsavel pelo servico."
  type        = string

  validation {
    condition     = length(trimspace(var.owner)) > 0
    error_message = "owner e obrigatorio para governanca operacional."
  }
}

variable "cost_center" {
  description = "Centro de custo para rateio FinOps (Cost Allocation Tags)."
  type        = string

  validation {
    condition     = length(trimspace(var.cost_center)) > 0
    error_message = "cost_center e obrigatorio para alocacao de custos."
  }
}

variable "cluster_arn" {
  description = "ARN do cluster ECS de destino."
  type        = string
}

variable "cluster_name" {
  description = "Nome do cluster ECS (usado como resource_id no Application Auto Scaling)."
  type        = string
}

variable "container_image" {
  description = "Imagem de container imutavel (preferencialmente com digest @sha256 ou tag de release, nunca :latest)."
  type        = string

  validation {
    condition     = !endswith(var.container_image, ":latest")
    error_message = "Nao utilize tag :latest. Informe uma tag imutavel ou digest @sha256 para garantir paridade entre ambientes."
  }
}

variable "container_port" {
  description = "Porta exposta pelo container da aplicacao."
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "Unidades de CPU Fargate (256, 512, 1024, 2048 ou 4096)."
  type        = number
  default     = 512

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096], var.cpu)
    error_message = "cpu deve ser um valor Fargate valido: 256, 512, 1024, 2048 ou 4096."
  }
}

variable "memory" {
  description = "Memoria em MiB para a task Fargate."
  type        = number
  default     = 1024

  validation {
    condition     = var.memory >= 512 && var.memory <= 30720
    error_message = "memory deve estar entre 512 e 30720 MiB."
  }
}

variable "subnet_ids" {
  description = "Lista de subnets privadas onde as tasks serao executadas (minimo 2 AZs em producao)."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 1
    error_message = "Informe ao menos uma subnet privada."
  }
}

variable "security_group_ids" {
  description = "Security Groups associados as ENIs das tasks ECS."
  type        = list(string)

  validation {
    condition     = length(var.security_group_ids) >= 1
    error_message = "Informe ao menos um Security Group."
  }
}

variable "target_group_arn" {
  description = "ARN do Target Group do ALB (opcional para workers assincronos)."
  type        = string
  default     = null
}

variable "health_check_grace_period_seconds" {
  description = "Tempo de carencia (em segundos) antes do ALB considerar a task nao saudavel."
  type        = number
  default     = 60
}

variable "min_capacity" {
  description = "Numero minimo de tasks no Auto Scaling (em prod, exige >= 2 para evitar SPOF)."
  type        = number
  default     = 2

  validation {
    condition     = var.min_capacity >= 1
    error_message = "min_capacity deve ser >= 1."
  }
}

variable "max_capacity" {
  description = "Numero maximo de tasks no Auto Scaling."
  type        = number
  default     = 6

  validation {
    condition     = var.max_capacity >= 1
    error_message = "max_capacity deve ser >= 1."
  }
}

variable "cpu_target_value" {
  description = "Percentual alvo de CPU para Target Tracking Auto Scaling."
  type        = number
  default     = 65
}

variable "memory_target_value" {
  description = "Percentual alvo de Memoria para Target Tracking Auto Scaling."
  type        = number
  default     = 75
}

variable "log_retention_in_days" {
  description = "Retencao obrigatoria do CloudWatch Log Group (evita custo infinito de logs)."
  type        = number
  default     = 30

  validation {
    condition     = contains([7, 14, 30, 60, 90, 180, 365], var.log_retention_in_days)
    error_message = "log_retention_in_days deve ser um valor explicito aprovado: 7, 14, 30, 60, 90, 180 ou 365."
  }
}

variable "kms_key_arn" {
  description = "ARN opcional de chave KMS para criptografia do CloudWatch Log Group e leitura de segredos."
  type        = string
  default     = null
}

variable "environment_variables" {
  description = "Variaveis de ambiente nao sensiveis injetadas no container."
  type        = map(string)
  default     = {}
}

variable "secret_arns" {
  description = "Mapa de nome da variavel para ARN no Secrets Manager ou SSM Parameter Store."
  type        = map(string)
  default     = {}
}

variable "readonly_root_filesystem" {
  description = "Monta o sistema de arquivos raiz do container como somente leitura (hardening)."
  type        = bool
  default     = true
}

variable "enable_execute_command" {
  description = "Habilita ECS Exec apenas quando explicitamente necessario para diagnostico."
  type        = bool
  default     = false
}

variable "additional_tags" {
  description = "Tags extras opcionais aplicadas aos recursos do modulo."
  type        = map(string)
  default     = {}
}
