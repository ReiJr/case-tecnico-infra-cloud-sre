variable "aws_region" {
  description = "Regiao AWS de execucao."
  type        = string
  default     = "sa-east-1"
}

variable "cluster_arn" {
  description = "ARN do cluster ECS de desenvolvimento."
  type        = string
  default     = "arn:aws:ecs:sa-east-1:123456789012:cluster/dev-core"
}

variable "cluster_name" {
  description = "Nome do cluster ECS de desenvolvimento."
  type        = string
  default     = "dev-core"
}

variable "container_image" {
  description = "Imagem imutavel a ser publicada (digest @sha256 ou tag versionada)."
  type        = string
  default     = "123456789012.dkr.ecr.sa-east-1.amazonaws.com/billing-api:v1.4.2"
}

variable "subnet_ids" {
  description = "Subnets privadas do ambiente dev."
  type        = list(string)
  default     = ["subnet-0dev1111111111111", "subnet-0dev2222222222222"]
}

variable "security_group_ids" {
  description = "Security Groups do servico em dev."
  type        = list(string)
  default     = ["sg-0dev123456789abcdef"]
}

variable "target_group_arn" {
  description = "ARN do Target Group do ALB de dev."
  type        = string
  default     = "arn:aws:elasticloadbalancing:sa-east-1:123456789012:targetgroup/billing-api-dev/1234567890abcdef"
}
