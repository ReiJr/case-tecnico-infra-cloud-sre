output "billing_api_service_name" {
  description = "Nome do servico ECS em prod."
  value       = module.billing_api.service_name
}

output "billing_api_log_group" {
  description = "Log Group do servico em prod."
  value       = module.billing_api.log_group_name
}
