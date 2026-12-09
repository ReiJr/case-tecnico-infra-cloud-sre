# 01. Entendimento do Ambiente

> **Premissa fundamental:** Temos um **inventário parcial**, não um mapa de dependências. Nenhuma decisão destrutiva ou estrutural deve ser tomada assumindo que um recurso está ocioso ou isolado sem evidência prévia.

---

## 1. Matriz de Clareza: Fatos vs. Hipóteses vs. A Confirmar

| Categoria | Itens |
| :--- | :--- |
| **O que sabemos (Fatos)** | • Operação multi-produto SaaS na AWS com ambientes de `dev`, `test` e `prod`.<br>• Região principal: `sa-east-1` (São Paulo).<br>• Infraestrutura híbrida: parte provisionada via código (IaC) e parte manualmente pelo console.<br>• Documentação desatualizada; formas heterogêneas de deploy e monitoramento.<br>• Ownership difuso: nem sempre está claro quem responde por cada recurso.<br>• Inventário parcial reportado (detalhado na seção 2), sem comprovação de utilização real.<br>• Custo mensal cresceu ~25% nos últimos 3 meses sem crescimento proporcional da base.<br>• Há incidente ativo reportado hoje, demanda de deploy esta semana e projeção de 3x uso em 90 dias. |
| **O que supomos (Hipóteses a validar)** | • **Baixa redundância ou fragmentação em ECS:** 41 tasks para 35 serviços em 13 clusters sugere média próxima de ~1,17 task/serviço — pode indicar serviços críticos rodando com 1 única réplica (SPOF) e/ou serviços de `dev`/`test` ou abandonados misturados na contagem.<br>• **Desperdício de rede/entrada:** 19 ALBs para 35 Target Groups e 42 Elastic IPs sugerem possível provisionamento de 1 ALB por serviço/ambiente (em vez de roteamento compartilhado por host/path) e EIPs órfãos ou vinculados a recursos legados.<br>• **Crescimento silencioso de custos em storage/logs:** 380 CloudWatch Log Groups e 83 repositórios ECR fortemente sugerem ausência de políticas de retenção e lifecycle.<br>• **Risco de segurança/IAM:** 33 usuários IAM estáticos sugerem ausência (ou adoção parcial) de SSO/IAM Identity Center e possível uso de chaves de acesso fixas em CI/CD ou máquinas locais.<br>• **Possível isolamento fraco entre ambientes:** A ausência de separação confiável de custos e o número concentrado de recursos (ex.: 4 zonas DNS, 4 NAT Gateways, 5 RDS) levantam a hipótese de uma única conta AWS (ou poucas contas) misturando `dev`, `test` e `prod`. |
| **O que precisamos confirmar (Lacunas críticas)** | • **Topologia de contas e VPCs:** Quantas contas AWS existem (AWS Organizations)? Quantas VPCs, subnets públicas/privadas e AZs em uso?<br>• **Mapa de dependências real:** Qual CloudFront/DNS aponta para qual ALB → Target Group → ECS/EC2 → RDS/ElastiCache/SQS/Lambda?<br>• **Quais recursos são de produção e críticos para receita** vs. o que é `dev`, `test`, legado ou órfão.<br>• **Modelo de execução do ECS:** Fargate ou EC2 launch type? (As 5 EC2 podem ser container instances, bastions ou workloads legados stateful).<br>• **Arquitetura de banco de dados:** Os 5 RDS são Multi-AZ? Qual engine/versão? Há backups automáticos, criptografia, RDS Proxy e Read Replicas?<br>• **Estado do IaC existente:** Qual ferramenta (Terraform, CloudFormation, CDK, Serverless)? Onde está o state? Qual o nível de drift?<br>• **Fluxos de deploy e monitoramento atuais:** Quais ferramentas de CI/CD, APM, logs e alertas existem por produto?<br>• **Dependências fora de `sa-east-1`:** CloudFront/ACM/Route53 (globais/`us-east-1`) e eventuais recursos esquecidos em outras regiões. |

---

## 2. Leitura Crítica do Inventário (`sa-east-1`)

A região `sa-east-1` possui custos unitários significativamente maiores do que regiões norte-americanas (como `us-east-1`). Portanto, recursos ociosos, tráfego em NAT Gateway, ALBs redundantes e retenção infinita de logs têm impacto financeiro amplificado.

| Camada | Inventário Conhecido | Sinais de Atenção (Hipóteses) | O que Confirmar (Evidências) |
| :--- | :--- | :--- | :--- |
| **Borda e DNS** | 8 distribuições CloudFront<br>4 zonas DNS (Route 53) | Múltiplos produtos/ambientes podem compartilhar zonas DNS. CloudFront pode cobrir apenas parte dos produtos (frontends/APIs). | Quais domínios estão ativos, se há WAF associado, origem (S3 vs ALB) e políticas de cache. |
| **Entrada e Rede** | 19 ALBs<br>35 Target Groups<br>4 NAT Gateways<br>42 Elastic IPs | **19 ALBs** é um volume elevado para 35 TGs (~1,8 TG/ALB); gera custo fixo mensal alto. **42 EIPs** excedem muito o total de 4 NAT GWs + 5 EC2 — forte indício de EIPs não associados ou interfaces legadas (IPv4 público é cobrado na AWS). **4 NAT GWs** podem estar absorvendo tráfego caro para S3/ECR/CloudWatch se não houver VPC Endpoints. | `RequestCount` por ALB, TGs sem targets saudáveis, status de associação dos 42 EIPs, VPC Flow Logs / `BytesOutToDestination` dos NAT GWs e existência de Gateway/Interface Endpoints. |
| **Aplicações (Containers)** | 13 clusters ECS<br>35 serviços<br>41 tasks<br>83 repositórios ECR | Razão de **~1,17 task/serviço**: alto risco de falta de alta disponibilidade (HA) em produção ou excesso de serviços com `desiredCount = 0/1`. **13 clusters** sugerem fragmentação por produto/ambiente ou tentativas antigas. **83 ECR repos** para 35 serviços indicam serviços descontinuados ou imagens sem lifecycle policy. | `desiredCount` vs `runningCount`, Fargate vs EC2, distribuição por AZ, autoscaling configurado, data da última imagem pulled/pushed e tamanho total no ECR. |
| **Compute Legado / Auxiliar** | 5 instâncias EC2 | Podem ser hosts de ECS, servidores bastion, workers legados, bancos auto-gerenciados ou máquinas esquecidas. | Tipo/tamanho, CPU/rede nos últimos 30 dias, se possuem SSM Agent (substituindo SSH/bastion) e se são stateful. |
| **Processamento Assíncrono** | 39 Lambdas<br>21 filas SQS<br>13 tópicos SNS<br>15 regras EventBridge | Arquitetura orientada a eventos relevante. Alto potencial para **falhas em cascata** se não houver DLQ (Dead-Letter Queue), `maxReceiveCount` adequado, timeout calibrado e limite de concorrência (protegendo os RDS). | Mapeamento Event Source → Lambda → RDS/API, existência de DLQs, taxa de erro/throttling, runtimes depreciados e `ReservedConcurrency`. |
| **Dados e Armazenamento** | 5 instâncias RDS<br>9 recursos ElastiCache<br>28 buckets S3 | Apenas **5 RDS para vários produtos SaaS e 3 ambientes** reforça a hipótese de **bancos compartilhados** (alto blast radius e risco de *noisy neighbor*). **9 ElastiCache** pode incluir clusters separados por produto/ambiente ou instâncias subutilizadas. **28 S3** sem visibilidade de lifecycle, versionamento ou acesso público. | Multi-AZ, engine/versão, tamanho/storage autoscaling, IOPS, usuários/schemas por banco, hit ratio do ElastiCache, políticas de acesso público/criptografia e classes de armazenamento no S3. |
| **Operação, Logs e IAM** | 380 grupos de logs<br>33 usuários IAM<br>~162 roles IAM | **380 Log Groups** (>5x o total de ECS+Lambdas) aponta para retenção `Never Expire` e grupos órfãos acumulando custo contínuo. **33 IAM users** indicam gestão manual/chaves estáticas e risco de privilégio excessivo. **~162 roles** sugerem proliferação via console/serverless sem governança. | Retenção e `IncomingBytes`/`StoredBytes` por Log Group; Credential Report do IAM (MFA, idade de access keys, último uso); roles com `AdministratorAccess` ou sem uso há >90 dias. |

---

## 3. Desenho do Ambiente: O Conhecido vs. O Desconhecido

O diagrama abaixo diferencia explicitamente os **elementos confirmados no inventário** (blocos sólidos) das **lacunas e fronteiras ainda não mapeadas** (blocos tracejados com `?`).

```mermaid
flowchart TB
    classDef known fill:#eef6ff,stroke:#1d4ed8,stroke-width:1.5px,color:#0f172a
    classDef risk fill:#fff7ed,stroke:#c2410c,stroke-width:1.5px,color:#7c2d12
    classDef unknown fill:#f8fafc,stroke:#64748b,stroke-width:1.5px,stroke-dasharray: 5 5,color:#334155

    Users["Clientes SaaS e Usuários Finais"]

    subgraph EDGE["Borda e Global - Conhecido parcialmente"]
        R53["Route 53: 4 zonas DNS"]:::known
        CF["CloudFront: 8 distribuições"]:::known
        WAF_Q["? WAF / Shield / Certificados ACM - a confirmar"]:::unknown
    end

    subgraph AWS_BOUNDARY["AWS sa-east-1 - Topologia de contas e VPCs a confirmar"]
        subgraph NET["Rede e Entrada - Topologia VPC/AZ desconhecida"]
            ALB["19 ALBs e 35 Target Groups - alerta: alta razão ALB/serviço"]:::risk
            NAT["4 NAT Gateways e 42 Elastic IPs - alerta: possíveis EIPs órfãos"]:::risk
            VPC_Q["? Quantas VPCs, Subnets, Peering e VPC Endpoints?"]:::unknown
        end

        subgraph COMPUTE["Aplicações e Compute"]
            ECS["13 Clusters ECS / 35 Serviços / 41 Tasks - alerta: ~1,17 task por serviço"]:::risk
            ECR["83 Repositórios ECR - alerta: possível ausência de lifecycle"]:::risk
            EC2["5 Instâncias EC2 - ? Bastions, hosts ECS ou legado?"]:::unknown
        end

        subgraph ASYNC["Processamento Assíncrono e Eventos"]
            EB["15 Regras EventBridge"]:::known
            SNS["13 Tópicos SNS"]:::known
            SQS["21 Filas SQS - ? DLQs e retry policies?"]:::unknown
            LAMBDA["39 Funções Lambda - ? Concurrency e acesso ao RDS?"]:::unknown
        end

        subgraph DATA["Camada de Dados - Compartilhamento entre ambientes a confirmar"]
            RDS["5 Instâncias RDS - alerta: provável compartilhamento / gargalo"]:::risk
            CACHE["9 Recursos ElastiCache"]:::known
            S3["28 Buckets S3 - ? Lifecycle, backup e acesso público?"]:::unknown
        end

        subgraph OPS["Operação, Segurança e Governança"]
            LOGS["380 CloudWatch Log Groups - alerta: retenção e volume desconhecidos"]:::risk
            IAM["33 Usuários IAM e ~162 Roles - alerta: chaves estáticas / privilégio"]:::risk
            IAC_Q["? Infra híbrida IaC + Console / Drift / CI-CD heterogêneo"]:::unknown
            OWN_Q["? Mapa Produto -> Recursos -> Owner -> Custo"]:::unknown
        end
    end

    Users --> R53
    R53 --> CF
    CF -.->|"quais produtos passam pelo CF?"| ALB
    Users -.->|"acesso direto sem CloudFront?"| ALB
    ALB -.->|"roteamento não mapeado"| ECS
    ALB -.->|"targets em EC2?"| EC2
    ECS -.->|"dependências síncronas"| RDS
    ECS -.->|"cache e sessão"| CACHE
    ECS -.->|"leitura e escrita"| S3
    ECS -.->|"publicação de eventos"| SQS
    ECS -.-> SNS
    EB -.-> SQS
    EB -.-> LAMBDA
    SNS -.-> SQS
    SQS -.->|"event source mapping"| LAMBDA
    LAMBDA -.->|"pool de conexões / RDS Proxy?"| RDS
    ECS -.->|"saída internet / APIs AWS"| NAT
    LAMBDA -.->|"saída internet / APIs AWS"| NAT
    EC2 -.->|"saída internet / APIs AWS"| NAT
    ECS -.->|"logs"| LOGS
    LAMBDA -.->|"logs"| LOGS
    ALB -.->|"access logs?"| LOGS
```

---

## 4. Plano de Discovery Read-Only (Primeiras 48–72h)

Antes de alterar qualquer recurso em produção (exceto mitigação de incidente P0, tratada no documento [02-resposta-problemas.md](02-resposta-problemas.md)), o objetivo é **transformar o inventário em um mapa confiável usando apenas operações de leitura (`ReadOnlyAccess`)**.

```mermaid
flowchart LR
    A["1. Coleta Read-Only via AWS APIs"] --> B["2. Correlação de Fluxos: DNS -> ALB -> App -> Dados"]
    B --> C["3. Cruzamento com Repos Git, IaC e CI/CD"]
    C --> D["4. Validação Humana em Entrevistas de 30 min"]
    D --> E["5. Mapa Vivo + Matriz de Criticidade e Ownership"]
```

### Etapas práticas de investigação (sem risco para produção)

1. **Inventário enriquecido e multi-região (Dia 1):**
   - Ativar/consultar **AWS Resource Explorer** e **AWS Config** (ou scripts read-only com `boto3`/AWS CLI) para listar ARNs, tags existentes, data de criação e checar se existem recursos relevantes fora de `sa-east-1`.
   - Exportar o **IAM Credential Report** para mapear os 33 usuários IAM (MFA, chaves ativas, último login/uso) e identificar roles com privilégios administrativos.
2. **Mapeamento de dependência de entrada até dados (Dia 1–2):**
   - **DNS → Borda → Compute:** Cruzar registros do Route 53 → origins do CloudFront → Listeners/Rules dos 19 ALBs → Target Groups → ECS Services / EC2. Isso revela imediatamente ALBs ou Target Groups sem tráfego (`RequestCount == 0` em 14–30 dias) e separa o que está exposto ao cliente.
   - **Compute → Dados e Assíncrono:** Inspecionar variáveis de ambiente e referências de Secrets/SSM nas Task Definitions do ECS e nas 39 Lambdas (sem ler valores sensíveis, apenas endpoints/nomes de filas/bancos) + `EventSourceMappings` de SQS/Lambda + regras de EventBridge + assinaturas SNS.
   - **Rede:** Analisar Route Tables, Security Groups e (se habilitados) VPC Flow Logs para identificar qual tráfego está atravessando os 4 NAT Gateways e quais dos 42 EIPs estão sem associação (`AssociationId == null`).
3. **Levantamento do IaC existente e pipelines (Dia 2):**
   - Mapear todos os repositórios Git de infraestrutura e aplicação: identificar onde há Terraform/CDK/CloudFormation, onde estão armazenados os states remotos e quais pipelines fazem deploy em cada ambiente.
   - Rodar `terraform plan` (somente leitura) nos repositórios existentes para medir o tamanho do **drift** entre código e console.
4. **Entrevistas focadas com Produto, Dev e Atendimento (Dia 2–3):**
   - Sessões curtas (30 min por squad/produto) para validar o mapa rascunhado: *"Este serviço é produção? Qual cliente depende dele? Qual o impacto se cair por 15 minutos? Quem é o owner técnico?"*.
   - **Entregável do Discovery:** Uma tabela viva (no repositório de plataforma) classificando cada produto/serviço por **Criticidade (Tier 1/2/3)**, **Ambiente**, **Owner**, **Forma de Deploy**, **Dependências de Dados** e **Status de IaC**.
