# Case Técnico — Assumir uma Infraestrutura AWS em Produção (Infra Cloud / SRE Sênior)

[![Terraform CI/CD (Offline Validation + OIDC)](https://github.com/ReiJr/case-tecnico-infra-cloud-sre/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/ReiJr/case-tecnico-infra-cloud-sre/actions/workflows/terraform-ci.yml)

**Candidato:** Reinaldo Inacio ([github.com/ReiJr](https://github.com/ReiJr))  
**Contexto:** Triskin — Engenharia de Plataforma (`sa-east-1`, múltiplos produtos SaaS em `dev`, `test` e `prod`)

---

## Resumo Executivo

Assumir uma operação em produção que funciona, mas tem documentação desatualizada, infraestrutura híbrida (IaC + console), ownership difuso, incidente ativo, custos crescendo ~25% e previsão de triplicar a demanda em 90 dias exige **disciplina de priorização e responsabilidade com produção**.

A estratégia desta proposta se apoia em quatro pilares:

1. **Conter antes de otimizar:** Priorizar o incidente P0 em produção (09h10/09h25) com evidências read-only e comunicação disciplinada, proteger a entrega da semana (10h15) com critérios mínimos de Go/No-Go e só então atuar em FinOps e escala.
2. **Enxergar antes de mudar:** Tratar o inventário atual como ponto de partida — diferenciando explicitamente **o que sabemos**, **o que supomos** e **o que precisamos confirmar** via discovery read-only de 48–72h.
3. **Evoluir de forma incremental (*Strangler Fig*):** Adotar *Golden Path* (módulo padrão Terraform + CI/CD com OIDC + importação gradual com drift detection) sem parar entregas nem reescrever produção do zero.
4. **Conciliar FinOps e Escala 3x sem orçamento extra:** Usar economias de baixo risco (higiene de logs/ECR, EIPs órfãos, Gateway Endpoint S3, agendamento `dev`/`test`, rightsizing guiado por dados) para financiar elasticidade e migrar a discussão executiva de *fatura fixa* para **custo unitário + SLOs formalizados**.

---

## Navegação da Entrega (Mapeamento Direto aos Itens Solicitados)

| Item do Case | Documento / Artefato | O que Contém |
| :---: | :--- | :--- |
| **01** | [01. Entendimento do Ambiente](docs/01-entendimento-ambiente.md) | Separação Fatos vs. Hipóteses vs. A Confirmar, leitura crítica do inventário em `sa-east-1`, **diagrama do conhecido vs. lacunas** e plano de discovery read-only (48–72h). |
| **02** | [02. Resposta aos Problemas](docs/02-resposta-problemas.md) | Matriz de priorização (P0/P1/P2) dos 5 relatos do "dia difícil", playbook do incidente P0, métricas exatas por camada AWS, mitigação segura, critérios objetivos de resolução e checklist Go/No-Go para a entrega da semana. |
| **03** | [03. Evolução da Operação](docs/03-evolucao-operacao.md) | Roadmap pragmático de 90 dias (Estabilizar → Padronizar → Escalar), adoção incremental de IaC (`import {}` + drift detection), segurança IAM/backups, observabilidade (*Golden Signals*) e SLOs. |
| **04** | [04. Custos e Crescimento (FinOps e Escalabilidade)](docs/04-finops-escalabilidade.md) | Diagnóstico de custos + rateio de recursos compartilhados, **comparação de 3 cenários FinOps** com premissas/riscos/verificação, estratégia de testes de capacidade para 3x (incluindo *noisy neighbors*), gatilhos objetivos de investimento e **matriz Agora vs. Esperar**. |
| **05** | [05. Uma Melhoria na Prática](docs/05-melhoria-pratica.md) | Justificativa técnica da automação escolhida (**módulo Terraform `ecs-service-standard` + ambientes `dev`/`prod` + GitHub Actions com OIDC**) e **guia de verificação 100% offline sem criar recursos na AWS**. |
| **IA + Visão** | [06. Uso de IA, Verificação e Epílogo](docs/06-uso-ia-e-epilogo.md) | Transparência sobre onde a IA foi utilizada, **como o resultado foi conferido e o que foi ajustado manualmente**, seguido de um breve epílogo sobre visão futura com Agentes de Plataforma + Evals. |

---

## Estrutura do Repositório

```text
.
├── README.md
├── docs/
│   ├── 01-entendimento-ambiente.md
│   ├── 02-resposta-problemas.md
│   ├── 03-evolucao-operacao.md
│   ├── 04-finops-escalabilidade.md
│   ├── 05-melhoria-pratica.md
│   └── 06-uso-ia-e-epilogo.md
├── terraform/
│   ├── .tflint.hcl
│   ├── modules/
│   │   └── ecs-service-standard/
│   │       ├── versions.tf
│   │       ├── variables.tf
│   │       ├── main.tf
│   │       ├── outputs.tf
│   │       └── tests/
│   │           └── ecs_service_standard.tftest.hcl
│   └── environments/
│       ├── dev/
│       └── prod/
└── .github/
    └── workflows/
        └── terraform-ci.yml
```

---

## Verificação Rápida da Automação (Sem Criar Recursos na AWS)

O exemplo prático inclui formatação, validação de schema, **7 testes unitários nativos do Terraform (`mock_provider "aws" {}`)**, TFLint e scan de segurança Trivy — tudo executável **sem credenciais AWS e sem custo**:

```bash
# 1. Formatação
terraform fmt -check -recursive -diff terraform/

# 2. Validação do módulo e ambientes (sem backend remoto)
for dir in \
  terraform/modules/ecs-service-standard \
  terraform/environments/dev \
  terraform/environments/prod; do
  terraform -chdir="$dir" init -backend=false -input=false
  terraform -chdir="$dir" validate
done

# 3. Testes unitários offline (valida guardrails de HA, circuit breaker, tags, logs e bloqueio de :latest)
terraform -chdir=terraform/modules/ecs-service-standard test -verbose
```

Instruções completas (incluindo PowerShell, Docker, TFLint e Trivy) estão em [docs/05-melhoria-pratica.md](docs/05-melhoria-pratica.md#4-como-verificar-o-exemplo-sem-criar-recursos-na-aws).
