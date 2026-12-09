# 04. Custos e Crescimento (FinOps e Escalabilidade)

> **Tensão central do negócio:** Os custos subiram ~25% em 3 meses sem aumento proporcional de clientes, a demanda pode **triplicar em 90 dias**, alguns clientes concentram grande parte da carga, e **não há orçamento adicional aprovado nem metas formais de desempenho**.  
> **Princípio orientador:** *Entender antes de reduzir; medir antes de escalar; usar economia de desperdício para financiar crescimento elástico.*

---

## 1. FinOps — Entender Antes de Reduzir

### 1.1 Como chegar a uma visão confiável dos gastos (Semanas 1–2)

Sem dados de faturamento detalhados, qualquer corte imediato carrega alto risco de indisponibilidade. O primeiro passo é construir **visibilidade auditável**:

1. **Diagnóstico forense da alta de +25% (últimos 3 meses):**
   - Analisar no **AWS Cost Explorer** a evolução mês a mês agrupada por `Service`, `Usage Type`, `API Operation` e `Region` (verificando se houve crescimento fora de `sa-east-1`, transferência de dados/NAT, ingestão/armazenamento de CloudWatch Logs, storage de RDS/ECR ou mudança de tipo de instância).
   - Ativar **AWS Cost Anomaly Detection** e **AWS Budgets** com alertas automáticos (ex.: 50%, 80%, 100% do previsto) para estancar surpresas futuras.
2. **Alocação de custos por produto, ambiente e owner:**
   - Habilitar **Cost Allocation Tags** no Billing Console com o padrão mínimo (`product`, `environment`, `owner`, `cost_center`).
   - Configurar **AWS Cost and Usage Report (CUR 2.0)** exportado para S3 (consultável via Athena/QuickSight) para granularidade por recurso/hora.
   - **Tratamento de recursos compartilhados** (ex.: os 5 RDS, 4 NAT Gateways, ALBs/ElastiCache compartilhados): criar **AWS Cost Categories** dividindo a conta em:
     - **Custos Diretos:** atribuídos 100% ao produto/ambiente via tag.
     - **Custos Compartilhados (Platform/Shared):** rateados via driver objetivo (ex.: proporção de requisições no ALB, número de tenants ativos ou percentual fixo acordado com Financeiro/Produto e revisado trimestralmente).

### 1.2 Oportunidades de economia ancoradas no inventário (`sa-east-1`)

A tabela abaixo ordena as hipóteses de redução do **menor risco para o maior esforço estrutural** (sempre condicionadas à confirmação no discovery):

| Prioridade | Alavanca de Economia (Baseada no Inventário) | Premissa / O que Confirmar Antes | Risco para Produção |
| :---: | :--- | :--- | :---: |
| **1** | **Políticas de retenção nos 380 CloudWatch Log Groups** (7–14d `dev/test`, 30–90d `prod`; arquivamento em S3 se exigido por compliance) e **Lifecycle nos 83 ECR repos**. | Confirmar se há exigência legal/auditoria de retenção longa e excluir apenas imagens não referenciadas por tasks ativas. | **Muito baixo** |
| **2** | **Limpeza de órfãos e IPv4 público:** liberar **42 EIPs** desassociados; remover ALBs/Target Groups/EC2/snapshots com uso zero comprovado em 30 dias. | Confirmar via CloudTrail + métricas (30 dias) e aprovação do owner antes de deletar qualquer recurso. | **Baixo** |
| **3** | **Gateway VPC Endpoints (gratuitos) para S3** (e DynamoDB, se houver) reduzindo tráfego nos **4 NAT Gateways** em `sa-east-1`. | Confirmar via VPC Flow Logs / Cost Explorer quanto do tráfego de NAT vai para S3/ECR (para ECR/CloudWatch, avaliar se o volume compensa o custo fixo de Interface Endpoints). | **Baixo** |
| **4** | **Desligamento agendado de `dev` e `test` fora do horário comercial** (ECS, RDS não-prod, EC2). | Confirmar horários das equipes e separar o que realmente é `dev`/`test` (nunca aplicar em recurso compartilhado com `prod`). | **Baixo** |
| **5** | **S3 Lifecycle / Intelligent-Tiering nos 28 buckets** + **Rightsizing** de ECS, 5 RDS, 9 ElastiCache e 5 EC2. | Exige mínimo de 14–30 dias de telemetria P95/P99 para não subdimensionar antes do crescimento de 3x. | **Moderado** |
| **6** | **Consolidação seletiva dos 19 ALBs** via *host/path-based routing* (mantendo separação `prod` vs `non-prod`). | Validar certificados ACM, regras WAF, limites de regras/TG por ALB e *blast radius* por produto. | **Moderado** |
| **7** | **Compute Savings Plans / RDS Reserved Instances** cobrindo apenas o *baseline* fixo (1 ano, No Upfront). | **Apenas após** concluir rightsizing e validar a curva real de crescimento de 90 dias. | **Financeiro (lock-in)** |

### 1.3 Comparação de Cenários FinOps

Como não dispomos da fatura atual nem da distribuição exata de custos por serviço, as economias abaixo são **faixas estimadas relativas** baseadas em operações típicas AWS em `sa-east-1`, condicionadas às premissas explicitadas:

| Dimensão | Cenário A — Conservador (Higiene) | Cenário B — Equilibrado *(Recomendado)* | Cenário C — Agressivo (Corte Máximo) |
| :--- | :--- | :--- | :--- |
| **Ações incluídas** | Retenção de logs, ECR lifecycle, limpeza de EIPs/órfãos, Gateway Endpoint S3, desligamento de `dev`/`test`. | Tudo do Cenário A + rightsizing guiado por métricas, S3 Intelligent-Tiering, consolidação seletiva de ALBs de baixo uso e Savings Plan cobrindo apenas 50–60% do baseline após estabilização. | Tudo do Cenário B + consolidação máxima de ALBs/RDS/ElastiCache, migração para Spot em workloads críticos, compra imediata de RIs/SPs de 3 anos ou mudança de região (`sa-east-1` → `us-east-1`). |
| **Premissas** | Parte relevante dos +25% veio de crescimento silencioso (logs/ECR/NAT/recursos esquecidos) e ambientes não-prod 24×7. | Existe folga estrutural em compute/rede/storage identificável em 30 dias de telemetria e flexibilidade para consolidar serviços não-críticos. | Latência extra (`us-east-1` ~110–140 ms) e riscos de interrupção (Spot/consolidação rápida) seriam aceitos pelo negócio. |
| **Redução estimada** | **~8% a 15%** da fatura base (em 30 dias) | **~18% a 30%** da fatura base (em 60–90 dias) | **~30% a 45%** (porém com alto risco operacional/comercial) |
| **Risco para produção** | Muito baixo | Baixo a moderado (controlado por evidência) | **Alto** (pode degradar experiência em meio à expansão 3x e gerar *lock-in* errado) |
| **Como verificar o resultado** | Comparativo no CUR/Cost Explorer (mês a mês por serviço) + zero aumento de erros/latência. | Custo unitário (BRL por cliente ativo ou por 1k requisições) em queda + 100% dos SLOs preservados após cada onda de otimização. | Exigiria testes extensivos de latência/resiliência e aprovação executiva de risco — **não recomendado neste momento**. |

---

## 2. Capacidade e Crescimento — Preparar para 3x em 90 Dias

### 2.1 Por que não podemos apenas "multiplicar recursos por 3"
O contexto traz dois dados cruciais:
1. **O uso varia ao longo do dia** (existem vales e picos — escalar estaticamente para 3x o pico desperdiçaria dinheiro nos períodos ociosos).
2. **Alguns clientes concentram grande parte do processamento** (*skew / noisy neighbors* — o gargalo real depende de *quem* são os novos clientes e *quando* eles geram carga, não apenas da média).

### 2.2 Estratégia em 4 Passos para Avaliar e Preparar Capacidade

```mermaid
flowchart LR
    P1["1. Medir Baseline e Curva de Picos/Tenants - Semanas 1 a 3"] --> P2["2. Mapear Limites Atuais: Quotas, RDS, ECS, SQS/Lambda - Semanas 2 a 4"]
    P2 --> P3["3. Testes de Capacidade 1x -> 2x -> 3x em Staging - Semanas 4 a 6"]
    P3 --> P4["4. Ajustes e Auto Scaling Guiados por Evidência - Semanas 6 a 12"]
```

#### Passo 1 — Medir o perfil real de demanda (antes de chutar arquitetura)
- Coletar 14–30 dias de telemetria horária nos fluxos críticos para identificar **horário de pico**, **razão pico/vale** e **consumo por cliente (`tenant_id`)**.
- Alinhar com o **Comercial** o perfil esperado dos novos clientes: cronograma real de entrada nos próximos 90 dias (rampa gradual vs. entrada em bloco), tamanho estimado (clientes "pesados" ou "médios") e quais produtos serão mais demandados.

#### Passo 2 — Mapear os limites atuais (*Hard Limits* e Gargalos Prováveis)
Com base no inventário, os primeiros pontos a auditar quanto a saturação são:

| Componente | O que Medir / Auditar | Risco em Cenário 3x |
| :--- | :--- | :--- |
| **5 Instâncias RDS** *(principal suspeito)* | `max_connections`, CPU, IOPS/throughput, `FreeableMemory`, locks, *slow queries* e compartilhamento entre produtos. | Exaustão de conexões (agravada pelas 39 Lambdas se não houver **RDS Proxy**), contenção de I/O ou um cliente pesado travando o banco para todos. |
| **ECS (35 serviços / 41 tasks)** | CPU/Memória no pico, existência de Auto Scaling, tempo de *cold start* de nova task, limites de IPs nas subnets da VPC. | Serviços sem autoscaling ou com 1 task falham imediatamente sob pico; subnets pequenas podem impedir scale-out. |
| **39 Lambdas + 21 SQS** | Cota regional de **ConcurrentExecutions** (padrão AWS: 1.000 por região, compartilhada entre todas as Lambdas!), tempo médio de execução, `BatchSize` e DLQs. | Uma única Lambda consumindo fila pesada pode esgotar a concorrência da conta inteira e estrangular funções críticas de outros produtos. |
| **9 ElastiCache** | `CacheHitRate`, `Evictions`, memória livre e conexões. | Evictions em cascata derrubam o hit rate e transferem toda a leitura de volta ao RDS. |
| **Rede & Quotas (`sa-east-1`)** | Conexões simultâneas / portas SNAT nos **4 NAT Gateways**, limites de LCU nos ALBs e AWS Service Quotas da conta. | Saturação silenciosa de SNAT ou recusa de provisionamento de tasks/ENIs durante picos. |

#### Passo 3 — Testes de capacidade reproduzíveis (em `staging`)
Como não há testes recentes, executar uma bateria controlada em ambiente isolado (dimensionado de forma proporcional conhecida em relação à produção), usando **k6** ou **Locust** com dados anonimizados:
- **Load Test escalonado (1x → 1,5x → 2x → 3x):** replicando a distribuição real de clientes (incluindo o peso dos clientes maiores).
- **Stress Test:** aumentar carga até identificar o **ponto exato de quebra** e qual recurso cede primeiro (ex.: RDS em 2,1x antes do ECS).
- **Soak Test (4–8 horas em 1,5x–2x):** detectar vazamentos de memória, acúmulo lento de filas SQS e vazamento de conexões de banco.

#### Passo 4 — Gatilhos objetivos para investir ou mudar a infraestrutura
Nenhuma mudança cara é feita "por precaução genérica". Cada investimento é destravado por uma **evidência mensurável**:

| Evidência Observada (Telemetria ou Teste de Carga) | Ação / Mudança Indicada | Alternativa Mais Barata Testada Antes |
| :--- | :--- | :--- |
| **ECS:** CPU/Mem > 65–70% no pico ou latência P95 sobe com tráfego diário | Habilitar **Auto Scaling elástico** (Target Tracking + Scheduled Scaling para picos previsíveis). | Otimizar requests/memory footprint e ajustar *rightsizing* da task. |
| **RDS:** `DatabaseConnections` > 70% do limite durante picos de Lambda/ECS | Implantar **Amazon RDS Proxy** (pooling gerenciado) e ajustar pool na aplicação. | Evita upgrade caro de instância RDS apenas por limite de conexões. |
| **RDS:** CPU > 70% ou alta latência de leitura sob carga 2x | Tuning de top queries/índices + melhoria de cache no **ElastiCache**; se persistir, adicionar **Read Replica**. | Otimização de query e cache costumam resolver antes de escalar verticalmente. |
| **SQS/Lambda:** Backlog cresce continuamente ou `Throttles > 0` | Configurar `ReservedConcurrency` (isolamento entre funções), otimizar `BatchSize` e escalar workers ECS baseados em `ApproximateNumberOfMessagesVisible`. | Evitar aumento cego de concorrência se o gargalo for o RDS a jusante. |
| **Noisy Neighbor:** 1–3 clientes geram >40–50% da carga e degradam demais | Aplicar **rate limiting** (WAF/API), filas segregadas (*fair queuing*) e, se justificado comercialmente, **silo/cell dedicada** para clientes Enterprise. | Protege a estabilidade da base inteira sem superdimensionar tudo para todos. |

---

## 3. Conciliando Crescimento, Estabilidade e Custos (Sem Orçamento Extra)

Como conciliar as pressões da Diretoria, Financeiro e Comercial quando **não há verba adicional nem metas formais**?

1. **Autofinanciamento da escala (FinOps paga a elasticidade):**
   - As economias do **Cenário Equilibrado (~18–30%)** obtidas nos primeiros 30–60 dias (higiene de logs/ECR, órfãos, VPC Endpoint S3, agendamento `dev`/`test`, rightsizing) criam **margem dentro do orçamento atual** para absorver a infraestrutura elástica necessária à entrada dos novos clientes.
2. **Mudar a métrica executiva de "Fatura Total" para "Custo Unitário":**
   - Triplicar a base com orçamento congelado em valor absoluto só é sustentável até certo limite físico. Apresentar à Diretoria a curva de **Custo por Cliente Ativo** (ou **Custo por 1k requisições**): mostrar que a eficiência melhora com escala elástica e deixar claro o ponto exato (baseado nos testes de 2x/3x) em que novos contratos precisarão destravar expansão de banco/capacidade financiada pela própria receita nova.
3. **Formalizar metas mínimas (Semanas 2–3):**
   - Propor um acordo simples e mensurável entre Engenharia, Produto e Diretoria:
     - **Metas de desempenho (SLOs iniciais):** ex.: disponibilidade alvo e latência P95 por criticidade de produto.
     - **Guardrail de custo:** teto de custo unitário ou % da receita alocado à nuvem, revisado mensalmente.

---

## 4. Matriz de Decisões: O que Fazer AGORA vs. O que ESPERAR

| Decidir e Executar AGORA (Semanas 1–4) | ESPERAR por Mais Evidências (Após Discovery + Testes) | Por que Esperar |
| :--- | :--- | :--- |
| Ativar Cost Allocation Tags, CUR 2.0, Budgets e Cost Anomaly Detection. | Comprar **Savings Plans ou Reserved Instances** de 1–3 anos. | Comprar compromisso antes de rightsizing e de conhecer o perfil real da expansão 3x gera desperdício e *lock-in*. |
| Aplicar retenção nos 380 Log Groups, ECR Lifecycle e limpar EIPs desassociados. | Consolidar em massa os **19 ALBs** ou mesclar os **13 clusters ECS**. | Sem mapa de dependências e tráfego confirmado, consolidação apressada pode derrubar produção ou aumentar *blast radius*. |
| Configurar Gateway Endpoint S3 e agendar desligamento de `dev`/`test` confirmados. | **Migrar região** (`sa-east-1` → `us-east-1`) para cortar preço unitário. | Impacta latência percebida, compliance/residência de dados (LGPD/contratos) e exige esforço alto em meio à expansão 3x. |
| Habilitar Auto Scaling padronizado em serviços ECS críticos e iniciar testes de carga em `staging`. | **Escalar verticalmente os 5 RDS** ou reescrever arquitetura (ex.: migrar para EKS). | Upgrade cego de banco mascara queries ruins e estoura custo; migração de orquestrador desvia foco por meses sem ganho imediato. |
| Formalizar SLOs iniciais e coletar projeção detalhada de clientes com Comercial. | Criar infraestrutura dedicada (*single-tenant/silo*) para clientes pesados. | Só faz sentido após medir o impacto real de *noisy neighbors* e confirmar retorno comercial com a Diretoria. |
