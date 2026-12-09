# 02. Resposta aos Problemas ("Um Dia Difícil")

> **Princípio de atuação:** Quando produção está degradada e múltiplas áreas pressionam simultaneamente, a prioridade absoluta é **conter o impacto nos clientes**, comunicar com transparência para reduzir ruído e **nunca tomar decisões irreversíveis sem evidências**.

---

## 1. Matriz de Triagem e Priorização

| Horário / Origem | Relato Recebido | Prioridade | Classificação | Ação Imediata | Comunicação com o Stakeholder |
| :--- | :--- | :---: | :--- | :--- | :--- |
| **09h10 / Atendimento** | Clientes sem acesso e lentidão; houve atualização ontem (relação incerta). | **P0** | **Incidente ativo em produção** | Acionar resposta a incidente (War Room), coletar métricas de entrada (ALB/ECS) e correlacionar timestamp do deploy de ontem. | Confirmar abertura de incidente P0; alinhar updates objetivos a cada **15–20 min** (sem promessa de ETA antes da causa/mitigação clara). |
| **09h25 / Desenvolvimento** | Fila acumulando, erros em funções e banco mais ocupado (início desconhecido). | **P0** | **Provável correlato do mesmo incidente** | Unificar investigação no mesmo War Room com Dev; inspecionar SQS, Lambdas e RDS para confirmar se é o mesmo fluxo ou incidente paralelo. | Trazer Dev chave do serviço/deploy de ontem para o War Room para acelerar leitura de logs, queries e validação de rollback. |
| **10h15 / Produto** | Nova versão prevista para esta semana; sem garantia de paridade entre ambientes. | **P1** | **Risco operacional imediato** | Instituir **Change Freeze temporário** em produção enquanto o P0 estiver aberto; após estabilização, aplicar checklist mínimo de Go/No-Go para a entrega da semana. | Explicar que publicar em cima de produção instável multiplica o risco; propor conversa curta assim que o P0 estabilizar para viabilizar o deploy com critérios mínimos de segurança. |
| **10h00 / Financeiro** | Conta AWS subiu (+25% em 3 meses); sem visão por produto ou ociosidade. | **P2** | **Importante, não emergencial** | **Não cortar recursos agora.** Registrar demanda e iniciar coleta read-only de custos/tags assim que o P0 for encerrado (tratado no [doc 04](04-finops-escalabilidade.md)). | Responder rapidamente (em <5 min): *"Recebido; estamos atuando em um incidente P0 com clientes agora. Ainda esta semana trago o diagnóstico inicial dos 25% e plano seguro sem risco aos clientes."* |
| **10h30 / Comercial** | Novos clientes podem triplicar uso em 90 dias; incerteza sobre capacidade. | **P2** | **Estratégico (horizonte 90 dias)** | Alinhar expectativas; incluir avaliação de limites atuais e testes de capacidade logo após estabilização do P0 e mapeamento básico (tratado no [doc 04](04-finops-escalabilidade.md)). | Responder de forma objetiva: *"Alinhado. Assim que encerrarmos a instabilidade atual, preciso dos números de perfil de uso/horários dos novos clientes para validar capacidade com dados antes da entrada."* |

---

## 2. Condução do Incidente P0 (09h10 + 09h25)

### 2.1 Coordenação nos primeiros 10 minutos
1. **Estabelecer comando único:** Assumir o papel de *Incident Commander* (coordenação, priorização, registro de timeline e comunicação) e definir quem executa consultas técnicas (Dev + SRE), evitando alterações simultâneas e desordenadas no console AWS.
2. **Abrir canal dedicado** (ex.: `#inc-prod-latencia-fila`) e registrar horário exato dos sintomas reportados pelo Atendimento e pelo Dev.
3. **Congelar alterações paralelas:** Comunicar que nenhum deploy ou ajuste manual fora do incidente deve ser executado até a estabilização.

### 2.2 Formulação de Hipóteses (sem viés de confirmação)

O relato de ontem (atualização) + os sintomas de hoje (banco ocupado, erros em funções, fila acumulando, lentidão/indisponibilidade) sugerem uma **hipótese principal de falha em cascata**, mas **não comprovam causalidade ainda**. Precisamos testar também hipóteses alternativas em paralelo:

```mermaid
flowchart TD
    S["Sintomas: Clientes com erro/lentidão 09h10 + SQS acumulando, Lambda com erros e RDS ocupado 09h25"]

    S --> H1["Hipótese A - Principal: Regressão do deploy de ontem satura RDS -> timeout Lambda -> fila SQS / retry storm -> erro nos clientes"]
    S --> H2["Hipótese B: Mudança de infra/runtime no deploy -> OOMKill ou health check ECS falhando com 1 task"]
    S --> H3["Hipótese C: Independente do deploy -> noisy neighbor, BurstBalance/IOPS/Storage no RDS ou dependência externa"]

    H1 --> EV["Correlação Temporal Read-Only: quando a anomalia começou vs. horário exato do deploy?"]
    H2 --> EV
    H3 --> EV
```

### 2.3 Quais informações buscar (Checklist Read-Only por Camada)

A primeira pergunta técnica que resolve 70% da ambiguidade é: **"Exatamente a que horas as métricas saíram do baseline — antes ou depois da atualização de ontem?"**

| Camada | Onde Consultar (AWS / Código) | Sinais / Métricas Específicas | O que Isso Responde |
| :--- | :--- | :--- | :--- |
| **Mudanças Recentes** | Git/CI-CD + **CloudTrail** (últimas 48h) | `UpdateService`, `RegisterTaskDefinition`, `UpdateFunctionCode`, `ModifyDBInstance`, `PutBucketPolicy`, alterações de Security Group/ALB. | Qual serviço mudou, horário exato, o que mudou (código, env var, migration de banco ou infra) e se houve mudança manual via console. |
| **Entrada (Borda / ALB)** | CloudWatch Metrics dos ALBs afetados + Access Logs (se ativos) | `HTTPCode_Target_5XX_Count`, `HTTPCode_ELB_5XX_Count`, `TargetResponseTime` (P95/P99), `UnHealthyHostCount`, `RequestCount`. | Quais produtos/rotas estão com erro vs. lentidão; se há aumento anormal de tráfego (pico/noisy neighbor) ou falha dos backends. |
| **Aplicação (ECS / EC2)** | ECS Console/API + CloudWatch Container Insights / Logs | `RunningTaskCount` vs `DesiredCount`, eventos de serviço (tasks parando/reiniciando), exit codes (`137` = OOMKill), CPU/Memória, erros de conexão com banco/timeout nos logs. | Se algum serviço crítico está sem réplicas saudáveis (agravado pela razão de ~1,17 task/serviço) ou bloqueado esperando resposta do RDS. |
| **Assíncrono (SQS / Lambda)** | CloudWatch Metrics de SQS e Lambda + Logs das Lambdas | **SQS:** `ApproximateNumberOfMessagesVisible`, `ApproximateAgeOfOldestMessage`, volume em DLQ.<br>**Lambda:** `Errors`, `Throttles`, `Duration` (perto do timeout?), `ConcurrentExecutions`. | Desde quando a fila cresce; qual erro exato as Lambdas lançam (timeout de rede, `too many connections`, erro de aplicação, throttling); se há *retry storm* reenviando mensagens em loop. |
| **Banco e Cache (RDS / ElastiCache)** | **RDS Performance Insights**, Enhanced Monitoring, CloudWatch Metrics | `CPUUtilization`, `DatabaseConnections` (vs `max_connections`), `FreeableMemory`, `ReadLatency`/`WriteLatency`, `DiskQueueDepth`, `BurstBalance`, `FreeStorageSpace`, top SQL e eventos de espera (*locks*, I/O).<br>**ElastiCache:** `CacheHitRate`, `Evictions`, `EngineCPUUtilization`. | Se o banco é a causa raiz (query ruim/lock/conexões esgotadas) ou sintoma (perda de cache no ElastiCache jogando carga no RDS); quais produtos compartilham este mesmo RDS. |

---

## 3. Estratégia de Mitigação Segura (Responsabilidade com Produção)

Mitigar não significa corrigir a causa raiz definitiva no calor do incidente — significa **devolver estabilidade ao cliente com o menor risco de dano colateral**.

### Ordem de ações conforme a evidência encontrada

1. **Se confirmado *retry storm* de Lambda/SQS agravando o RDS:**
   - Reduzir temporariamente `MaximumConcurrency` do *Event Source Mapping* (ou pausar o consumo da fila específica em alinhamento com Dev/Produto).
   - **Por que é seguro:** A SQS retém as mensagens de forma durável (sem perda de dados) enquanto alivia a pressão no banco para restaurar o acesso síncrono dos clientes.
2. **Se confirmada correlação direta com o deploy de ontem:**
   - Avaliar **rollback do código/imagem/Lambda** para a versão anterior conhecida como boa.
   - **Trava obrigatória antes de executar:** Confirmar com Dev se houve **migration de schema no RDS** incompatível com a versão anterior. Se houver migration irreversível, priorizar *hotfix* cirúrgico ou *feature flag* em vez de rollback cego.
3. **Se confirmado lock/query travada no RDS:**
   - Com validação do Dev responsável, encerrar apenas as sessões/queries problemáticas específicas (ex.: `pg_terminate_backend` / `KILL QUERY`).
   - **O que NÃO fazer:** Nunca reiniciar o RDS sem diagnóstico prévio — além de derrubar outros produtos se o banco for compartilhado, o *crash recovery* pode prolongar a indisponibilidade.
4. **Se confirmado OOMKill ou falta de capacidade momentânea em ECS:**
   - Escalar horizontalmente (`desiredCount`) ou ajustar limites de memória na Task Definition de forma controlada, monitorando se o aumento de tasks não satura ainda mais as conexões do RDS.
5. **Se confirmado *noisy neighbor* (um cliente concentrando requisições abusivas):**
   - Aplicar mitigação direcionada (rate limiting temporário no WAF/API ou isolamento da fila daquele tenant), preservando o restante da base de clientes.

---

## 4. Como Saber que a Situação Foi Resolvida (Critérios Objetivos)

O incidente só é declarado **mitigado/resolvido** quando **todos** os critérios abaixo forem sustentados por uma janela contínua de estabilização (ex.: **30 a 60 minutos**):

- [ ] **Borda / Clientes:** `HTTPCode_Target_5XX_Count` e `HTTPCode_ELB_5XX_Count` de volta ao baseline normal (< 0,1% ou zero); latência P95/P99 no ALB estabilizada no patamar pré-incidente.
- [ ] **Aplicações:** Todas as tasks ECS dos serviços afetados em estado `RUNNING` e `HEALTHY` no Target Group, sem reinícios contínuos.
- [ ] **Processamento Assíncrono:** Taxa de erro das Lambdas normalizada; `ApproximateNumberOfMessagesVisible` e `ApproximateAgeOfOldestMessage` na SQS em queda sustentada até drenagem do backlog (e plano definido para reprocessamento seguro de eventual DLQ).
- [ ] **Banco de Dados:** `CPUUtilization`, `DatabaseConnections`, latência de leitura/escrita e waits no RDS estáveis em zona segura (ex.: CPU < 70%, conexões com folga).
- [ ] **Validação Externa (Negócio):** Confirmação explícita com o **Atendimento** de que clientes afetados voltaram a operar normalmente e os chamados cessaram.
- [ ] **Fechamento Disciplinado:** Comunicado formal de encerramento, remoção coordenada do *Change Freeze* e agendamento de **Post-Mortem Blameless** em até 48h (documentando linha do tempo, causa raiz, lacunas de observabilidade expostas e ações preventivas com dono e prazo).

---

## 5. Condução da Entrega Prevista para Esta Semana (10h15 / Produto)

A equipe de Produto tem compromisso de negócio esta semana, mas admitiu que **ninguém garante paridade entre ambientes**. A resposta madura não é bloquear indefinidamente nem aprovar às cegas — é estabelecer um **checklist mínimo de Go/No-Go** para reduzir risco imediatamente:

1. **Pré-condição:** P0 encerrado e produção estável há pelo menos 24h (ou janela acordada com liderança).
2. **Paridade mínima de artefato:** O mesmo artefato/imagem Docker (referenciado por digest SHA256, não tag `:latest`) validado em `test` é o que vai para `prod`.
3. **Diff de configuração explícito:** Comparar antes do deploy variáveis de ambiente, Secrets, versões de runtime, parâmetros de fila/banco e permissões IAM entre `test` e `prod`.
4. **Migrations seguras:** Qualquer alteração no RDS deve ser *expand-and-contract* (compatível com a versão antiga em caso de rollback) e precedida por **snapshot manual do RDS**.
5. **Execução controlada:** Janela fora do horário de pico, plano de rollback escrito e validado antes de começar, e acompanhamento em tempo real (Dev + SRE) das métricas de ALB, ECS, SQS, Lambda e RDS pelos 30–60 minutos seguintes ao deploy.
