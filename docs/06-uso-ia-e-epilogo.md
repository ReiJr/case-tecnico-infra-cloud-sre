# 06. Uso de IA, Processo de Verificação e Epílogo

> **Regra do case:** *"Documentação e IA são permitidas. Informe onde usou IA e como conferiu o resultado."*

---

## 1. Onde a IA Foi Utilizada

Utilizei assistente de IA como **copiloto de engenharia e revisão técnica** nas seguintes etapas, mantendo todas as decisões arquiteturais, prioridades operacionais e trade-offs sob minha responsabilidade:

| Etapa | Como a IA Auxiliou |
| :--- | :--- |
| **Análise e organização do conteúdo** | Estruturação inicial do índice modular (alinhado aos 5 entregáveis do enunciado), tabelas comparativas e rascunhos de diagramas Mermaid. |
| **Aceleração de código IaC e CI/CD** | Geração do boilerplate inicial do módulo Terraform (`ecs-service-standard`), estrutura dos arquivos de teste `.tftest.hcl` e esqueleto do workflow `.github/workflows/terraform-ci.yml`. |
| **Revisão crítica (checklist de consistência)** | Confronto dos textos produzidos contra as restrições do enunciado (especialmente a separação entre fatos, hipóteses e itens a confirmar, e coerência entre FinOps e escalabilidade). |

---

## 2. Como Conferi o Resultado (e o que Foi Corrigido Manualmente)

A verificação não se limitou a "ler se o texto parecia bom". Apliquei três camadas de conferência técnica e crítica:

### 2.1 Conferência contra as regras e lacunas do case
- **Auditoria de "certezas sem evidência":** Revisei cada seção para garantir que inferências a partir do inventário (ex.: 42 EIPs possivelmente órfãos, 5 RDS possivelmente compartilhados, 1 conta vs. multi-conta) estivessem explicitamente rotuladas como **hipóteses a confirmar**, acompanhadas de qual evidência read-only da AWS valida ou refuta cada hipótese.
- **Alinhamento quantitativo:** Conferi manualmente todos os números do inventário (`sa-east-1`, 13 clusters ECS, 35 serviços, 41 tasks, 83 ECR, 19 ALBs, 35 Target Groups, 4 NAT Gateways, 42 EIPs, 5 RDS, 9 ElastiCache, 28 S3, 39 Lambdas, 21 SQS, 13 SNS, 15 EventBridge, 380 log groups, 33 usuários IAM, ~162 roles, 8 CloudFront, 4 zonas DNS, 5 EC2) e a linha do tempo dos relatos (09h10–10h30) contra o PDF original.

### 2.2 Pontos onde ajustei ou descartei abordagens genéricas de IA
Durante o desenho da solução, decisões típicas de respostas genéricas foram deliberadamente corrigidas ou descartadas por violarem responsabilidade com produção:

1. **Descartado: "Consolidar imediatamente os 19 ALBs e comprar Savings Plans agora"** → Sem mapa de dependências e sem saber como a demanda de 3x vai se comportar nos próximos 90 dias, isso geraria risco de indisponibilidade e *lock-in* financeiro prematuro. Movido para fases posteriores baseadas em evidência.
2. **Descartado: "Migrar de `sa-east-1` para `us-east-1` ou migrar ECS para EKS"** → Aumentaria latência/risco regulatório (LGPD) ou introduziria complexidade operacional alta exatamente quando a equipe precisa estabilizar produção e absorver 3x crescimento.
3. **Corrigido no Terraform (detalhes reais de produção e compatibilidade):**
   - Adicionado `lifecycle { ignore_changes = [desired_count] }` no `aws_ecs_service` para evitar conflito destrutivo com o Application Auto Scaling durante picos.
   - Condicionado `health_check_grace_period_seconds` à presença de `target_group_arn` (a API da AWS rejeita esse parâmetro quando não há `load_balancer` anexado).
   - Substituído `data "aws_iam_policy_document"` e `data "aws_region"` por `jsonencode(...)` e `var.aws_region` para garantir determinismo total em testes offline com `mock_provider "aws" {}`.
   - Implementados guardrails multi-variável via `lifecycle { precondition }` (compatível com Terraform `>= 1.7`, sem depender de validações cross-variable exclusivas do Terraform `>= 1.9`).
   - Evitado indexar `[0]` em `load_balancer` nos asserts de teste (já que `load_balancer` é um `TypeSet` no provider AWS, usando `length(...) == 1`).
4. **Corrigido no CI/CD após execução real (supply chain / versionamento):**
   - A sugestão inicial da IA referenciava `aquasecurity/trivy-action@0.28.0`, que falhou na resolução do GitHub Actions porque a Aqua removeu tags antigas sem prefixo `v` após incidente de supply chain. A falha foi capturada na primeira execução do workflow e corrigida para `aquasecurity/trivy-action@v0.36.0` (commit `758cd87`).
5. **Corrigido na renderização da documentação:**
   - Diagrama de roadmap inicialmente gerado em formato Mermaid `gantt` falhou no previewer local; substituído por `flowchart LR` com `subgraph`s e removidas tags HTML (`<br/>`) dos rótulos Mermaid para máxima portabilidade.

### 2.3 Verificação executada em pipeline real (100% offline, sem AWS)
- **Execução validada no GitHub Actions:** O workflow [`.github/workflows/terraform-ci.yml`](../.github/workflows/terraform-ci.yml) foi executado no repositório ([GitHub Actions](https://github.com/ReiJr/case-tecnico-infra-cloud-sre/actions/workflows/terraform-ci.yml)) e concluiu com **sucesso** (`Format, Validate, Unit Tests & Security Scan` em ~39s), comprovando sem credenciais AWS:
  - `terraform fmt -check -recursive -diff terraform/`
  - `terraform init -backend=false` + `terraform validate` no módulo e nos ambientes `dev` e `prod`
  - **7 testes unitários nativos** (`terraform test -verbose` com `mock_provider "aws" {}`)
  - `tflint --recursive` (ruleset `terraform` + `aws`)
  - `aquasecurity/trivy-action@v0.36.0` (`HIGH,CRITICAL`, zero achados bloqueantes)
  - Jobs `plan` e `apply-prod` corretamente ignorados na ausência de variáveis OIDC/state remoto.
- **Reprodução local:** Todos os passos podem ser reexecutados localmente via CLI ou Docker conforme documentado em [05-melhoria-pratica.md](05-melhoria-pratica.md#4-como-verificar-o-exemplo-sem-criar-recursos-na-aws).

---

## 3. Epílogo — Visão Futura: Agentes Especializados de Plataforma e Evals

> *Nota: Esta seção está deliberadamente separada como uma **visão de evolução futura** (fora do escopo imediato da entrega de 90 dias), para não introduzir complexidade prematura antes de consolidar os fundamentos de SRE.*

Uma vez estabelecida a fundação operacional (mapa confiável, tags, observabilidade, IaC e pipelines), grande parte do método estruturado aplicado neste case pode evoluir para **Agentes Internos de Engenharia de Plataforma**, sempre com **humano no circuito (*human-in-the-loop*)** e permissões **somente leitura por padrão**:

1. **Agente de Triagem de Incidentes (Read-Only Copilot):** Ao abrir um incidente, correlaciona automaticamente deploys recentes (GitHub/CloudTrail), *Golden Signals* (ALB/ECS/SQS/Lambda/RDS) e runbooks, entregando em minutos um resumo estruturado de *fatos coletados vs. hipóteses prioritárias* para o Incident Commander.
2. **Agente de Auditoria FinOps & Inventário:** Analisa periodicamente CUR/Cost Explorer, logs sem retenção, EIPs órfãos e anomalias de custo por tag, abrindo issues/PRs já contextualizados para o owner correto — sem jamais deletar recursos automaticamente.
3. **Agente Revisor de PRs de Infraestrutura:** Complementa `tflint`/`trivy` avaliando impacto arquitetural e aderência a políticas internas (ex.: alertar se um PR adiciona banco Single-AZ em produção ou remove tags obrigatórias).

### Governança com Evals (avaliação objetiva antes de confiar)
Para que agentes de plataforma sejam seguros em ambientes reais, eles precisariam ser continuamente testados por uma suíte de **Evals** (casos sintéticos baseados em incidentes e post-mortems reais) medindo critérios objetivos:
- **Separação Fato vs. Hipótese:** Penaliza respostas que afirmam causa raiz sem evidência de métrica/log.
- **Segurança Operacional:** Reprovação automática (*zero tolerance*) se sugerir ação destrutiva sem backup/rollback (ex.: reiniciar RDS compartilhado ou deletar recurso sem validar uso).
- **Aderência a Guardrails:** Verifica se recomendações de IaC e FinOps preservam disponibilidade e custo unitário.

Em resumo: **primeiro fundamentos sólidos de SRE e visibilidade real; depois IA e agentes amplificando a produtividade do time com governança mensurável.**
