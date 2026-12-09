# 03. Evolução da Operação

> **Desafio central:** Evoluir confiabilidade, segurança e padronização de entregas **com os produtos funcionando**, sem "parar tudo para reescrever a infraestrutura" e sem quebrar o que ninguém conhece por completo.

---

## 1. Princípios de Condução

1. **Evolução incremental (*Strangler Fig*), não *Big Bang*:** Primeiro estabilizar e dar visibilidade; depois padronizar o que é novo (*Golden Path*); por fim, migrar ou importar gradualmente o legado por ordem de criticidade (Tier 1 → Tier 2 → Tier 3).
2. **Caminho dourado (*Paved Road*):** Em vez de impor burocracia manual, oferecer módulos Terraform e workflows GitHub Actions prontos que tornam o jeito seguro e padronizado também o jeito mais rápido de publicar.
3. **Mudanças reversíveis e rastreáveis:** Toda mudança em produção passa a ter histórico versionado, revisão por pares e procedimento de rollback.
4. **Separar o que é urgente do que depende de confirmação:** Decisões estruturais (como reestruturar contas AWS ou consolidar ALBs) só avançam após o mapa de dependências estar confirmado.

---

## 2. Roadmap Pragmático de Evolução (90 Dias)

```mermaid
flowchart LR
    subgraph F1["Fase 1: Estabilizar e Enxergar (Dias 1 a 30)"]
        F1A["Discovery Read-Only e Mapa de Criticidade"]
        F1B["Padrão de Tags e Ownership"]
        F1C["Observabilidade: Golden Signals Tier 1"]
        F1D["Higiene de Segurança: IAM, MFA e Restore RDS"]
    end

    subgraph F2["Fase 2: Padronizar e Proteger (Dias 31 a 60)"]
        F2A["CI/CD Único com AWS OIDC"]
        F2B["IaC Incremental com import e Drift Detection"]
        F2C["HA em Prod: >=2 tasks, Circuit Breaker e DLQs"]
        F2D["Runbooks e Primeiros SLOs com Produto"]
    end

    subgraph F3["Fase 3: Escalar e Amadurecer (Dias 61 a 90)"]
        F3A["Isolamento Multi-Conta - se validado necessário"]
        F3B["Secrets Manager e Hardening de Rede"]
        F3C["Testes de Restore e Game Days em Staging"]
    end

    F1A --> F1B --> F2B
    F1C --> F2D --> F3C
    F1D --> F2A --> F3B
    F2B --> F2C --> F3A
```

---

## 3. Detalhamento por Fase

### Fase 1 — Dias 1 a 30: Estabilização, Visibilidade e Segurança Urgente

**Objetivo:** Eliminar os pontos cegos mais perigosos e reduzir o risco de novos incidentes sem interromper o roadmap dos produtos.

| Pilar | Ações Concretas | Por que Agora / Risco Mitigado |
| :--- | :--- | :--- |
| **Ownership & Tagging** | Definir taxonomia mínima obrigatória: `product`, `environment`, `owner`, `cost_center`, `managed_by`. Aplicar inicialmente via automação/tags em recursos existentes (ação 100% não destrutiva) e exigir em todo recurso novo. | Sem ownership e tags não há responsabilização em incidentes nem alocação de custos para FinOps. |
| **Observabilidade Mínima (Tier 1)** | Instrumentar os *Four Golden Signals* (**Latência, Tráfego, Erros, Saturação**) nos fluxos críticos: ALB (5xx/P95), ECS (CPU/Mem/RunningTasks), SQS (AgeOfOldestMessage/DLQ), Lambda (Errors/Throttles/Duration) e RDS (CPU/Connections/Latency/Storage). Criar dashboards unificados com marcadores de deploy. | No incidente das 09h25 ninguém sabia *"desde quando"* o problema acontecia. Alertas devem ser poucos, acionáveis e roteados ao owner correto. |
| **Higiene de Segurança Urgente** | • Auditar os **33 usuários IAM**: impor MFA obrigatório, identificar e rotacionar/desativar chaves estáticas sem uso (>90 dias).<br>• Validar se **CloudTrail** está ativo em todas as regiões (retido em bucket seguro) e ativar **AWS GuardDuty** (custo baixo, zero impacto operacional).<br>• Auditar os **28 buckets S3** quanto a exposição pública indevida (sem bloquear cegamente buckets legítimos de assets).<br>• Confirmar backups automáticos, PITR e criptografia nos **5 RDS** e executar **1 teste de restore em ambiente isolado**. | Reduz risco de comprometimento de credenciais, perda de dados irreversível e ausência de trilha de auditoria. |
| **Gestão de Mudanças Leve** | Adotar um processo leve para mudanças em produção: PR revisado (ou ticket de mudança para ajustes legados), janela combinada, rollback documentado e registro de deploys no canal operacional. | Evita que "houve atualização ontem, não sabemos se tem relação" volte a acontecer. |

---

### Fase 2 — Dias 31 a 60: Padronização de Entregas e Infraestrutura Sob Controle

**Objetivo:** Garantir que deploys sejam repetíveis entre `dev`, `test` e `prod`, trazendo gradualmente o ambiente do console para código sem gerar downtime.

| Pilar | Ações Concretas | Por que Agora / Risco Mitigado |
| :--- | :--- | :--- |
| **CI/CD Padronizado (*Golden Path*)** | Criar workflows reutilizáveis no **GitHub Actions** com autenticação via **AWS OIDC** (eliminando chaves IAM fixas em CI). Padrão único: build de imagem imutável (SHA) → scan de vulnerabilidades → promoção do mesmo artefato por `dev` → `test` → `prod` (com aprovação manual em `prod`). | Resolve diretamente a dor de Produto (10h15) e elimina divergências de build entre ambientes. |
| **IaC Incremental + Drift Detection** | • Não recriar recursos de produção do zero.<br>• Usar blocos `import {}` / `terraform import` por prioridade (Tier 1 primeiro), com estado remoto versionado em S3 + locking.<br>• Criar job agendado (diário, read-only) rodando `terraform plan` para **detectar drift** de alterações feitas manualmente no console.<br>• Migrar gradualmente permissões humanas no console para **ReadOnly** em produção, mantendo papel *break-glass* auditado para emergências. | Fecha a lacuna entre infra em código e infra feita no console sem risco de recriação acidental. |
| **Resiliência de Produção** | • Garantir **mínimo de 2 tasks por serviço crítico em produção** distribuídas em múltiplas AZs (atacando o risco da razão atual de 41 tasks / 35 serviços).<br>• Habilitar `deployment_circuit_breaker` com rollback automático no ECS.<br>• Padronizar **DLQ (Dead-Letter Queue)**, política de retry com *backoff* e alarme de idade de mensagem nas **21 filas SQS**.<br>• Avaliar **Multi-AZ** nos RDS de produção que ainda forem Single-AZ (a confirmar no discovery). | Impede que um deploy ruim ou falha de instância/AZ tire o serviço do ar. |
| **Runbooks & SLOs Iniciais** | Documentar runbooks objetivos para os 5 cenários mais prováveis (latência/5xx, acúmulo SQS, saturação RDS, rollback de deploy, OOMKill ECS). Negociar **SLIs/SLOs iniciais** com Produto/Diretoria (ex.: disponibilidade e latência P95 dos fluxos críticos). | Hoje não há metas formalizadas de desempenho — sem SLO, não existe critério objetivo para priorizar confiabilidade vs. novas features. |

---

### Fase 3 — Dias 61 a 90: Isolamento, Segurança Estrutural e Maturidade

**Objetivo:** Consolidar uma fundação segura e preparada para crescimento contínuo.

1. **Isolamento de Contas AWS (condicional à confirmação do discovery):**
   - *Hipótese:* Caso `dev`, `test` e `prod` hoje convivam na mesma conta AWS, estruturar **AWS Organizations** com contas separadas (`prod`, `non-prod`, `security/audit`), **IAM Identity Center (SSO)** para acesso humano (aposentando os 33 usuários IAM estáticos) e **SCPs** básicas (ex.: impedir desabilitar CloudTrail ou criar recursos fora de regiões aprovadas).
   - *Migração segura:* Novos produtos/ambientes nascem já na estrutura multi-conta; workloads existentes migram em janelas planejadas, nunca às pressas.
2. **Segredos e Rede:**
   - Centralizar credenciais de banco e APIs no **AWS Secrets Manager** / **SSM Parameter Store** (com rotação para RDS), eliminando segredos em texto plano.
   - Revisar Security Groups (eliminar regras `0.0.0.0/0` indevidas), validar necessidade das **5 instâncias EC2** (se forem bastions SSH, substituir por **AWS Systems Manager Session Manager**).
3. **Validação Contínua da Operação:**
   - Instituir **Game Days / Testes de Falha** controlados em `staging` (failover de RDS, perda de task ECS, simulação de fila represada) e rotina trimestral de teste de restore de backup.
   - Estabelecer rito mensal conjunto (Engenharia + Produto + Financeiro) cobrindo **SLOs, Incidentes, Custos Unitários e Capacidade**.

---

## 4. Resumo: O que Muda na Prática para a Empresa

| Antes (Estado Atual) | Depois (90 Dias) |
| :--- | :--- |
| Documentação desatualizada e ownership difuso | Mapa vivo de dependências, tags obrigatórias e owner por serviço |
| Infra híbrida (console + código) sem controle de drift | IaC incremental com `import {}`, módulos padrão e drift detection diário |
| Deploys diferentes por produto e risco entre ambientes | Pipeline único (GitHub Actions + OIDC), artefato imutável e promoção padronizada |
| 33 usuários IAM estáticos e visibilidade parcial | SSO (IAM Identity Center), OIDC no CI/CD, CloudTrail + GuardDuty + backups testados |
| Reação no escuro quando cliente reclama | *Golden Signals*, alertas acionáveis, SLOs acordados e post-mortems blameless |
