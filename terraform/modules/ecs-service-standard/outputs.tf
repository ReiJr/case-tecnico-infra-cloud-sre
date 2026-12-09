output "service_name" {
  description = "Nome padronizado do servico ECS."
  value       = aws_ecs_service.this.name
}

output "task_definition_family" {
  description = "Familia da Task Definition criada."
  value       = aws_ecs_task_definition.this.family
}

output "log_group_name" {
  description = "Nome do CloudWatch Log Group com retencao configurada."
  value       = aws_cloudwatch_log_group.this.name
}

output "execution_role_arn" {
  description = "ARN da IAM Execution Role."
  value       = aws_iam_role.execution.arn
}

output "task_role_arn" {
  description = "ARN da IAM Task Role."
  value       = aws_iam_role.task.arn
}
