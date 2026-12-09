variable "aws_region" {
  description = "Regiao AWS de execucao."
  type        = string
  default     = "sa-east-1"
}

variable "cluster_arn" {
  description = "ARN do cluster ECS de producao."
  type        = string
  default     = "arn:aws:ecs:sa-east-1:123456789012:cluster/prod-core"
}

variable "cluster_name" {
  description = "Nome do cluster ECS de producao."
  type        = string
  default     = "prod-core"
}

variable "container_image" {
  description = "Mesma imagem imutavel validada em dev/staging (preferencialmente digest @sha256)."
  type        = string
  default     = "123456789012.dkr.ecr.sa-east-1.amazonaws.com/billing-api:v1.4.2"
}

variable "subnet_ids" {
  description = "Subnets privadas em multiplas AZs do ambiente prod."
  type        = list(string)
  default     = ["subnet-0prd1111111111111", "subnet-0prd2222222222222"]
}

variable "security_group_ids" {
  description = "Security Groups do servico em prod."
  type        = list(string)
  default     = ["sg-0prd123456789abcdef"]
}

variable "target_group_arn" {
  description = "ARN do Target Group do ALB de prod."
  type        = string
  default     = "arn:aws:elasticloadbalancing:sa-east-1:123456789012:targetgroup/billing-api-prod/1234567890abcdef"
}

variable "db_password_secret_arn" {
  description = "ARN no AWS Secrets Manager da credencial do banco (nunca plaintext)."
  type        = string
  default     = "arn:aws:secretsmanager:sa-east-1:123456789012:secret:prod/billing-api/db-password-AbCdEf"
}
