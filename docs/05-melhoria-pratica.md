# 05. Uma Melhoria na Prática (Terraform + GitHub Actions)

## 1. O que Foi Escolhido para Automatizar e Por Quê

Entre todas as frentes identificadas no case, escolhi automatizar um **módulo padrão de serviço ECS Fargate (`ecs-service-standard`) com exemplos de ambientes (`dev` e `prod`) integrados a um pipeline de CI/CD no GitHub Actions**.

### Por que essa escolha tem o maior retorno imediato para o cenário da Triskin?

Um único *Golden Path* de serviço ECS ataca **cinco dores reais do inventário e dos relatos simultaneamente**:

| Dor Identificada no Case | Como o Módulo + Pipeline Resolve na Prática |
| :--- | :--- |
| **10h15 / Produto:** *"Ninguém consegue garantir que o processo seja igual em todos os ambientes."* | Os ambientes [`dev`](../terraform/environments/dev/main.tf) e [`prod`](../terraform/environments/prod/main.tf) consomem o **mesmo módulo Terraform** e rejeitam a tag mutável `:latest` (exigindo tag versionada ou digest `@sha256`). |
| **Inventário:** `35 serviços / 41 tasks` (risco de SPOF em produção) e incidente pós-deploy. | Guardrail obrigatório em `prod`: exige **`min_capacity >= 2`**, **ao menos 2 subnets/AZs**, `deployment_minimum_healthy_percent = 100` e **`deployment_circuit_breaker` com rollback automático**. |
| **Inventário:** `380 grupos de logs` + **FinOps:** falta de visibilidade de custos por produto/equipe. | **Retenção explícita obrigatória** no `aws_cloudwatch_log_group` (ex.: 7d em `dev`, 30d em `prod`) + **tags obrigatórias** (`product`, `owner`, `cost_center`, `environment`, `managed_by`) propagadas às tasks. |
| **Comercial:** uso varia ao longo do dia e pode **triplicar em 90 dias**. | **Application Auto Scaling** (Target Tracking por CPU e Memória) embutido por padrão + `lifecycle { ignore_changes = [desired_count] }` para impedir que um `terraform apply` reduza tasks durante um pico ativo. |
| **Inventário:** `33 usuários IAM` estáticos e riscos de segurança. | Pipeline GitHub Actions autentica via **AWS OIDC** (zero access keys estáticas), tasks rodam em **subnets privadas (`assign_public_ip = false`)**, `readonlyRootFilesystem = true`, IAM Execution/Task Roles separadas e segredos somente via **Secrets Manager/SSM ARN** (nunca plaintext). |

---

## 2. Estrutura do Código Entregue

```text
.
├── .github/
│   └── workflows/
│       └── terraform-ci.yml                  # CI offline (fmt, validate, test, tflint, trivy) + Plan/Apply via OIDC
└── terraform/
    ├── .tflint.hcl                           # Regras de lint Terraform + AWS
    ├── modules/
    │   └── ecs-service-standard/
    │       ├── versions.tf                   # Terraform >= 1.7 e provider AWS ~> 5.40
    │       ├── variables.tf                  # Contratos de entrada + validacoes de guardrail
    │       ├── main.tf                       # Log Group, IAM Roles, Task Def, ECS Service + Auto Scaling
    │       ├── outputs.tf                    # Saidas padronizadas
    │       └── tests/
    │           └── ecs_service_standard.tftest.hcl  # 7 testes unitarios 100% offline (mock_provider)
    └── environments/
        ├── dev/                              # Exemplo dev (1 task, retencao 7d)
        └── prod/                             # Exemplo prod (min 2 / max 10 tasks, retencao 30d, Secrets Manager)
```

---

## 3. Como o Fluxo no GitHub Actions Funciona

```mermaid
flowchart LR
    PR["Pull Request em terraform/"] --> CI["Job 1: validate-and-test - 100% Offline: fmt, validate, test, tflint, trivy"]
    CI --> PLAN["Job 2: plan dev e prod via AWS OIDC - se configurado"]
    PLAN --> MERGE["Code Review e Merge na main"]
    MERGE --> GATE["GitHub Environment prod - aprovação manual"]
    GATE --> APPLY["Job 3: apply-prod via AWS OIDC e State S3"]
```

### Decisões importantes de segurança no pipeline ([`terraform-ci.yml`](../.github/workflows/terraform-ci.yml))
- **Princípio do menor privilégio:** `permissions: contents: read` no topo; `id-token: write` concedido apenas nos jobs que assumem role via OIDC.
- **Zero credenciais estáticas:** Sem `AWS_ACCESS_KEY_ID` ou `AWS_SECRET_ACCESS_KEY` nos secrets do repositório.
- **Portabilidade e verificação segura:** Caso `vars.AWS_OIDC_ROLE_ARN` e `vars.TF_STATE_BUCKET` não estejam definidos (como neste case), apenas o job `validate-and-test` executa — validando sintaxe, formatação, guardrails unitários, lint e segurança **sem precisar de conta AWS**.
- **Evolução natural para Drift Detection:** O mesmo padrão do job `plan` pode ser agendado diariamente via `schedule: cron` (somente leitura) para alertar alterações manuais feitas no console.

---

## 4. Como Verificar o Exemplo Sem Criar Recursos na AWS

Todas as verificações abaixo executam **100% localmente (ou no GitHub Actions)**, sem credenciais AWS e sem provisionar nenhum recurso.

### Pré-requisitos (opção nativa)
- [Terraform](https://developer.hashicorp.com/terraform/install) `>= 1.7.0` (suporte a `mock_provider` no `terraform test`)
- *(Opcional)* [TFLint](https://github.com/terraform-linters/tflint) e [Trivy](https://aquasecurity.github.io/trivy/)

### Passo a passo de verificação local (Bash / Linux / macOS)

```bash
# 1. Conferir formatacao HCL
terraform fmt -check -recursive -diff terraform/

# 2. Inicializar sem backend remoto e validar sintaxe/esquema do modulo e dos ambientes
for dir in \
  terraform/modules/ecs-service-standard \
  terraform/environments/dev \
  terraform/environments/prod; do
  terraform -chdir="$dir" init -backend=false -input=false
  terraform -chdir="$dir" validate
done

# 3. Executar os 7 testes automatizados offline (usa mock_provider "aws" {})
# Valida: HA em prod, circuit breaker, tags FinOps, retencao de logs, bloqueio de :latest e bloqueio de SPOF em prod
terraform -chdir=terraform/modules/ecs-service-standard test -verbose

# 4. (Opcional) Lint estatico com TFLint
tflint --init --config="$(pwd)/terraform/.tflint.hcl"
tflint --recursive --config="$(pwd)/terraform/.tflint.hcl" --chdir=terraform

# 5. (Opcional) Scan de seguranca IaC com Trivy
trivy config --severity HIGH,CRITICAL --exit-code 1 terraform/
```

### Passo a passo equivalente em PowerShell (Windows)

```powershell
# 1. Formatacao
terraform fmt -check -recursive -diff terraform/

# 2. Validacao sem backend remoto
foreach ($dir in @(
  "terraform/modules/ecs-service-standard",
  "terraform/environments/dev",
  "terraform/environments/prod"
)) {
  terraform -chdir=$dir init -backend=false -input=false
  terraform -chdir=$dir validate
}

# 3. Testes unitarios offline com mock_provider
terraform -chdir=terraform/modules/ecs-service-standard test -verbose
```

### Alternativa via Docker (sem instalar Terraform localmente)

```bash
docker run --rm -v "$(pwd):/workspace" -w /workspace hashicorp/terraform:1.9.8 \
  fmt -check -recursive -diff terraform/

docker run --rm -v "$(pwd):/workspace" -w /workspace/terraform/modules/ecs-service-standard hashicorp/terraform:1.9.8 \
  sh -c "terraform init -backend=false -input=false && terraform validate && terraform test -verbose"
```

### O que os 7 testes offline em [`ecs_service_standard.tftest.hcl`](../terraform/modules/ecs-service-standard/tests/ecs_service_standard.tftest.hcl) comprovam

1. `prod_valid_configuration`: confirma retenção de 30 dias, `deployment_circuit_breaker` com rollback, `assign_public_ip = false`, `deployment_minimum_healthy_percent = 100`, Auto Scaling (`2..8`), tags obrigatórias de FinOps/ownership e criação da policy restrita de segredos.
2. `dev_allows_single_task_and_shorter_retention`: confirma flexibilidade de economia em `dev` (1 task, retenção 7 dias, sem policy de segredos quando não há `secret_arns`).
3. `reject_prod_single_task_spof`: comprova que tentar provisionar `prod` com `min_capacity = 1` falha no `plan`.
4. `reject_prod_single_subnet`: comprova que tentar provisionar `prod` em apenas 1 subnet/AZ falha no `plan`.
5. `reject_latest_container_tag`: comprova que a tag mutável `:latest` é bloqueada na validação.
6. `reject_invalid_environment`: comprova que nomes fora do padrão (`dev`, `staging`, `prod`) são bloqueados.
7. `reject_invalid_log_retention`: comprova que retenção indefinida/inválida (`0`) é bloqueada.
