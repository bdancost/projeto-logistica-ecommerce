# Diário do Projeto: Análise de Operações Logísticas (E-commerce)

> Documento de trabalho. Cada etapa concluída é registrada aqui (decisões, resultados e insights)
> e será a base do README final. Atualizado a cada etapa.

## Visão geral

- **Objetivo:** responder problemas de negócio de logística a partir de um banco de e-commerce, com PostgreSQL, Python e Looker Studio.
- **Banco:** 7 tabelas: `categorias` (10), `produtos` (50), `clientes` (350), `pedidos` (517), `itens_pedido` (1.507), `pagamentos` (517), `avaliacoes` (150). Período: fev/2025 a jan/2026.
- **Limitações do dado:** não há transportadora, centro de distribuição, peso nem data de despacho. Só foram propostas análises que o dado sustenta.
- **Data de referência do projeto:** 31/01/2026 (data de geração do script), fixada em `analytics.vw_parametros` para garantir reprodutibilidade.

## Estrutura do repositório

```
projeto-logistica-ecommerce/
├── data/raw/dados_ecommerce_sql.sql
├── sql/
│   ├── 01_auditoria_qualidade_dados.sql
│   ├── 02_create_analytics_layer.sql
│   ├── 03_problema_01_sla.sql
│   ├── 04_problema_02_regiao_estado.sql
│   ├── 05_problema_03_tendencia_mensal.sql
│   └── 06_problema_04_aging_backlog.sql
├── python/
├── dashboard/
├── docs/
└── README.md
```

## Etapa 1: Carga do banco

Criação do banco `ecommerce_logistica` no PostgreSQL e execução do script original. Validação por contagem de linhas por tabela (todas bateram).

## Etapa 2: Auditoria de qualidade de dados (`01_auditoria_qualidade_dados.sql`)

**Decisão:** o dado bruto (schema `public`) nunca é alterado. Anomalias são **sinalizadas com flags**, não deletadas.

14 verificações em uma única consulta (`UNION ALL`):

| Resultado | Checks | Qtd |
|---|---|---|
| Integridade perfeita | 01, 02, 04, 05, 07, 08, 09, 10, 11 | 0 |
| Entrega realizada após a data de extração | 03 | 4 |
| Pedido anterior ao cadastro do cliente | 06 | 87 |
| Cancelado com pagamento aprovado | 12 | 17 |
| Pagamento pendente com data de pagamento | 13 | 50 |
| Pedidos de clientes inativos (informativo) | 14 | 35 |

**Ajuste de escopo:** todos os pedidos `enviado` e `entregue` têm pagamento aprovado. Por isso o problema "enviados com pagamento recusado" foi substituído por "receita retida em cancelamentos".

## Etapa 3: Camada analítica (`02_create_analytics_layer.sql`)

Schema `analytics` com a view mestre `vw_pedidos_logistica` (1 linha por pedido) e `vw_parametros`.

Decisões:
- Data de referência fixa em vez de `CURRENT_DATE` (resultados reproduzíveis).
- `dias_atraso` positivo significa atraso; `flag_atrasado` é `NULL` para pedidos não entregues, para não distorcer o SLA.
- `flag_prazo_vencido_em_aberto`: pedido ainda sem entrega cujo prazo prometido já passou.
- Região derivada do estado (análise em dois níveis).
- Flags de qualidade ligadas aos checks da auditoria.

Validação: 517 linhas e 517 pedidos distintos (sem duplicação por JOIN). A soma das flags reconcilia com a auditoria (4, 87, 17, 50, 35).

## Etapa 4: Problemas de negócio

### Problema 1: SLA de entrega (`03_problema_01_sla.sql`)

**Pergunta:** estamos entregando o que prometemos?

- **SLA tradicional (só entregues):** 44,3% no prazo (39 de 88). Sem as 4 entregas sinalizadas: 46,4%.
- Prazo prometido médio 9,0 dias vs. realizado 10,9 dias.
- Atraso médio dos atrasados: 6,4 dias (mediana 6). 19 atrasos graves (8 dias ou mais). Pior caso: 17 dias.
- **SLA real (incluindo backlog):** dos 426 pedidos com prazo já vencido, só 39 foram cumpridos (**9,2%**).
- Carteira ativa (sem cancelados): 77,5% dos pedidos (338) e R$ 7,26 mi (77,7% do valor) estão em aberto com prazo vencido.

**Insight central:** o SLA tradicional sofre de **viés de sobrevivência**: só enxerga quem foi entregue e esconde o problema real, que é a estagnação da carteira.

### Problema 2: Onde a operação sofre mais? (`04_problema_02_regiao_estado.sql`)

**Pergunta:** o problema logístico é regional ou sistêmico?

**Decisões metodológicas:**
- Atraso das entregas analisado por **região** (por estado há de 0 a 7 entregas, amostra pequena demais). Por estado, o ranking usa o **backlog vencido**, que tem volume suficiente.
- **Normalização pelo volume:** índice de exposição = % do valor vencido ÷ % dos pedidos (acima de 1 = pior que o proporcional).

**Resultados por região (carteira ativa, sem cancelados):**

| Região | Pedidos | % atraso (entregues) | Abertos vencidos | Valor vencido (R$) | Índice exposição | Dias vencido (média) | SLA real |
|---|---|---|---|---|---|---|---|
| Nordeste | 153 | 46,4% | 122 | 2.393.901 | 0,94 | 157 | 10,0% |
| Norte | 100 | 50,0% | 71 | 1.637.266 | 0,98 | 202 | 14,1% |
| Centro-Oeste | 67 | 62,5% | 56 | 1.349.048 | **1,21** | 166 | 4,7% |
| Sudeste | 63 | 66,7% | 50 | 1.013.162 | 0,97 | 175 | 6,5% |
| Sul | 53 | 75,0% | 39 | 865.409 | 0,98 | 185 | 5,9% |

**Insights:**
1. O problema é **sistêmico, não regional**: carteira vencida entre 71% e 84% em todas as regiões e exposição proporcional ao volume (0,94 a 0,98).
2. **Centro-Oeste é a exceção** (índice 1,21, pior SLA real, 4,7%), puxado por **MS** (R$ 568 mil parados, 22 pedidos vencidos, maior valor do país).
3. Entre as entregas concluídas, o Sul é o pior (75% de atraso) e o Nordeste o melhor (46%), mas com apenas 12 entregas no Sul: **hipótese, não conclusão** (margem de erro alta).
4. Os pedidos em aberto estão vencidos há **157 a 202 dias** em média: deixaram de ser "atraso" e viraram pedidos abandonados.
5. **Sem efeito Pareto:** são necessários 10 dos 27 estados para chegar a 50% do valor parado. O backlog está espalhado pelo país.
6. **Tocantins: 0 entregas** em 12 pedidos não cancelados, todos vencidos (212 dias em média). Possível falha de cobertura logística.

### Problema 3: O atraso está piorando ao longo do tempo? (`05_problema_03_tendencia_mensal.sql`)

**Pergunta:** a situação é uma deterioração recente ou sempre foi assim?

**Decisões metodológicas:**
- **Coorte por mês do pedido** (3A): acompanha o destino de cada "safra" de pedidos.
- **Fluxo de entradas e saídas** (3B): pedidos recebidos vs. entregas realizadas por mês, com backlog acumulado (window function) e média móvel de 3 meses.
- As 4 entregas com data futura (flag da auditoria) ficam fora do fluxo, porque na data de referência ainda não tinham ocorrido. Reconciliação: backlog acumulado final de 352 = 348 pedidos em andamento + 4 entregas com data futura.

**Resultados e insights:**
1. **Não há tendência de piora: o problema é estrutural e estável.** A taxa de pedidos entregues por coorte oscila entre 9% e 29%, sem direção clara.
2. **O tempo não resolve o backlog.** A coorte de fev/2025, com 12 meses de idade, tem só 23,5% entregue, praticamente igual à de nov/2025 (28,9%). Pedido que não sai logo não sai depois.
3. **Capacidade muito abaixo da demanda:** entram em média ~36 pedidos ativos por mês e saem ~7 entregas (cerca de 19% do fluxo de entrada). O backlog cresce ~30 pedidos por mês e chega a **352 em jan/2026**.
4. **Out/2025: só 1 entrega no mês** (pior ponto da série; a coorte de out tem SLA real de 2,3%), seguida de **recuperação em nov/2025: 14 entregas**, das quais 64% atrasadas.
5. **Cautela com jan/2026:** a coorte parece melhor (51,3% vencido), mas é efeito de **dado censurado à direita**: 10 pedidos ainda estão dentro do prazo. Não é melhora real.
6. A coorte de ago/2025 é a pior: 9,1% entregue, 100% das entregas atrasadas e 26,7% de cancelamento.

### Problema 4: Aging do backlog e triagem por pagamento (`06_problema_04_aging_backlog.sql`)

**Pergunta:** onde os 348 pedidos em andamento estão parados e há quanto tempo? Qual área da empresa deve agir primeiro?

**Decisões metodológicas:**
- Três lentes: **status** (4A), **faixas de idade** por status (4B) e **triagem por situação do pagamento** (4C).
- Idade medida contra a data de referência (31/01/2026), nunca contra `CURRENT_DATE`.
- A triagem por pagamento transforma o diagnóstico em **plano de ação**: cada grupo tem um dono e uma ação diferente.

**Resultados por status (pedidos em andamento):**

| Status | Pedidos | % | Valor (R$) | Idade média (dias) | % vencido |
|---|---|---|---|---|---|
| pendente | 94 | 27,0 | 2.073.213 | 175 | 95,7 |
| confirmado | 81 | 23,3 | 1.792.359 | 174 | 96,3 |
| em_separacao | 99 | 28,4 | 1.956.326 | 172 | 99,0 |
| enviado | 74 | 21,3 | 1.659.511 | 192 | 97,3 |

**Aging:** 0-30 dias: 30 pedidos; 31-90: 51; 91-180: 100; 181-270: 80; 271+: 87. Pedidos com mais de 90 dias: 267 (76,7%). Pedidos com mais de 180 dias: 167 (48%), R$ 3,65 mi.

**Triagem por pagamento:**

| Grupo | Pedidos | Valor (R$) | % valor | Ação |
|---|---|---|---|---|
| A. Pago, aguardando entrega | 277 | 5.807.108 | 77,6% | Prioridade 1: entregar ou reembolsar |
| B. Pagamento pendente | 27 | 512.281 | 6,8% | Cobrança ou expiração |
| C. Pagamento recusado/estornado | 44 | 1.162.020 | 15,5% | Candidatos a cancelamento |

**Insights:**
1. **Não há um gargalo único:** o backlog se distribui de forma quase uniforme entre os 4 status (21% a 28%), com idade média de 172 a 192 dias em todos. O processo trava em todas as etapas.
2. **Enviado há 192 dias, em média, e nunca entregue:** 74 pedidos (R$ 1,66 mi). Ou foram extraviados, ou a confirmação de entrega não é registrada. Prioridade de investigação com a transportadora.
3. **277 pedidos (R$ 5,81 mi) já foram pagos e não entregues:** é uma "dívida de entrega" com o cliente, o maior risco financeiro e de reputação.
4. **44 pedidos "zumbis"** (pagamento recusado ou estornado, R$ 1,16 mi) continuam como pendentes e inflam o backlog. Um processo de expiração automática os removeria e deixaria os indicadores mais fiéis.
5. O backlog é antigo: **77% tem mais de 90 dias**.

## Próximas etapas

- Problema 5: cancelamentos
- Problema 6: frete
- Problema 7: receita retida em cancelamentos
- Problema 8: estoque vs. demanda em aberto
- Problemas 9 a 11 (Python): atraso vs. avaliação, outliers, modelo preditivo
- Dashboard no Looker Studio
- README final
