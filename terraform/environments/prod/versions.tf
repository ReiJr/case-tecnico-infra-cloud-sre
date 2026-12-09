terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
  }

  # Configuracao parcial de backend remoto (passada via -backend-config no CI/CD).
  # Em validacoes offline, execute: terraform init -backend=false
  backend "s3" {}
}
