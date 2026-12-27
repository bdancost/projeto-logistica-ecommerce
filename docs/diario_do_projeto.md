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
│   ├── 06_problema_04_aging_backlog.sql
│   ├── 07_problema_05_cancelamentos.sql
│   ├── 08_problema_06_frete.sql
│   ├── 09_problema_07_exposicao_financeira.sql
│   ├── 10_problema_08_estoque_vs_demanda.sql
│   └── 11_camada_bi.sql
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

### Problema 5: Cancelamentos, sinal vs. ruído (`07_problema_05_cancelamentos.sql`)

**Pergunta:** por que e onde cancelamos pedidos? Existe algum padrão real ou só variação aleatória?

**Decisões metodológicas:**
- Com amostras pequenas (30 a 130 pedidos por segmento), qualquer diferença "parece" um padrão. Antes de interpretar, é preciso medir quanto de variação o **acaso** explica.
- **Gráfico de controle (p-chart)** para a série mensal: limite = média ± 3 desvios, com o desvio de cada mês dependendo do seu número de pedidos.
- **Z-score por segmento** (varredura de hipóteses): |z| >= 3 = sinal forte; 2 <= |z| < 3 = indício; abaixo disso = ruído. Com ~22 segmentos testados, é esperado que 1 ou 2 cruzem 2 desvios só por acaso, por isso "indício" nunca é tratado como conclusão.
- Base: todos os 517 pedidos (o cancelamento é o desfecho que queremos explicar).

**Resultados:**
- Taxa geral de cancelamento: **15,7%** (81 de 517), R$ 1,80 mi (16,2% do valor total).
- **Nenhum mês foge do esperado.** Agosto/2025 (26,7%) está dentro do limite superior (31,9%): é ruído estatístico.
- **Região, método de pagamento, valor do pedido e frete: tudo ruído** (|z| máximo = 1,80, cartão de crédito com 9,1% de cancelamento).
- **Único sinal forte: situação do pagamento.**

| Situação do pagamento | Pedidos | Cancelados | Taxa | z-score |
|---|---|---|---|---|
| aprovado | 382 | 17 | 4,5% | -6,03 |
| pendente | 50 | 23 | 46,0% | 5,90 |
| recusado | 44 | 17 | 38,6% | 4,19 |
| estornado | 41 | 24 | 58,5% | 7,55 |

**Destino dos pedidos com pagamento não aprovado (135 pedidos):**

| Situação | Cancelados | Em andamento (parados) | Valor parado (R$) |
|---|---|---|---|
| pendente | 23 | 27 | 512.281 |
| recusado | 17 | 27 | 652.040 |
| estornado | 24 | 17 | 509.980 |

**Insights:**
1. **Cancelamento é um problema de pagamento, não de logística.** 79% dos cancelamentos (64 de 81) têm pagamento não aprovado, embora esses pedidos sejam só 26% do total. A taxa é ~10 vezes maior (47% vs. 4,5%).
2. **O agosto "ruim" era ruído.** A coorte de agosto/2025 foi mal tratada em entregas (Problema 3), mas o pico de cancelamento é compatível com variação aleatória.
3. **O processo não fecha o ciclo:** dos 135 pedidos com pagamento não aprovado, só 64 (47%) foram cancelados. Os outros **71 (R$ 1,67 mi) continuam em andamento**, são os "zumbis" e os "aguardando pagamento" do Problema 4. Falta uma regra de expiração.
4. **Dos R$ 1,80 mi cancelados, só R$ 373 mil (20,7%) tiveram pagamento aprovado**: é o dinheiro realmente retido, que será detalhado no Problema 7.
5. **Ressalva de causalidade:** o estorno é, em parte, consequência do cancelamento (o cliente cancela e o dinheiro volta). Já pagamento recusado e pendente são causas plausíveis. A base não tem a data do cancelamento, então a ordem exata dos eventos não pode ser comprovada.
6. Testamos e descartamos como explicação: região, método de pagamento, faixa de valor e peso do frete.

### Problema 6: Frete (`08_problema_06_frete.sql`)

**Pergunta:** o frete cobrado é coerente com a operação logística (valor, tamanho, prazo, região)?

**Decisões metodológicas:**
- Quatro consultas, cada uma responde uma sub-pergunta: (6A) como é a distribuição e quanto pesa no faturamento; (6B) o frete acompanha alguma variável; (6C) varia por região; (6D) é proporcional ao valor do pedido.
- **Razão ponderada** (soma do frete ÷ soma do valor) em vez da média das razões por pedido: a média das razões é distorcida pelos pedidos pequenos (0,389% vs. 0,118% ponderado).
- **Correlação de Pearson** com limite de ruído aproximado de 1,96/√n (≈ 0,086 para n = 517). Abaixo disso, a correlação não se distingue do acaso.
- Para a região, o mesmo z-score do Problema 5, agora aplicado à **média** de uma variável contínua: z = (média do grupo − média geral) / (desvio geral / √n).

**Resultados:**

| Indicador | Valor |
|---|---|
| Frete mínimo / mediana / máximo | R$ 0,05 / R$ 26,06 / R$ 49,96 |
| Q1 e Q3 | R$ 13,01 e R$ 37,15 |
| Frete total | R$ 13.148,72 |
| Faturamento total | R$ 11.141.237,50 |
| **Frete como % do faturamento** | **0,118%** |
| Ticket médio | R$ 21.549,78 |
| Outliers (IQR, limite R$ 73,36) | 0 |

| Variável | Correlação com o frete | Limite de ruído | Leitura |
|---|---|---|---|
| valor_total | 0,008 | 0,086 | Ruído |
| qtd_unidades | 0,012 | 0,086 | Ruído |
| prazo_prometido_dias | 0,057 | 0,086 | Ruído |

| Região | Frete médio (R$) | z-score | Leitura |
|---|---|---|---|
| Nordeste | 26,14 | 0,68 | Ruído |
| Centro-Oeste | 25,65 | 0,13 | Ruído |
| Sul | 25,65 | 0,12 | Ruído |
| Norte | 24,75 | -0,52 | Ruído |
| Sudeste | 24,45 | -0,62 | Ruído |

| Faixa de valor do pedido | Pedidos | Frete médio (R$) | Frete % do valor (ponderado) | Vezes vs. menor peso |
|---|---|---|---|---|
| até R$ 2 mil | 28 | 21,90 | 2,336% | 37,8 |
| R$ 2 mil a 10 mil | 102 | 25,83 | 0,436% | 7,0 |
| R$ 10 mil a 30 mil | 256 | 25,57 | 0,129% | 2,1 |
| acima de R$ 30 mil | 131 | 25,60 | 0,062% | 1,0 |

**Insights:**
1. **O frete não segue nenhum direcionador logístico.** A distribuição é praticamente uniforme entre R$ 0 e R$ 50 (quartis em 13, 26 e 37) e não tem relação com valor, unidades, prazo prometido ou região.
2. **O frete não "compra" velocidade:** a correlação com o prazo prometido é de 0,057, dentro do ruído.
3. **Peso financeiro irrelevante:** 0,118% do faturamento. Mesmo sem dados de custo, um frete médio de R$ 25 para um ticket de R$ 21,5 mil indica que o frete não é uma alavanca de receita nem de controle de demanda.
4. **O frete é regressivo:** pedidos até R$ 2 mil pagam 2,34% de frete; pedidos acima de R$ 30 mil, 0,06%. O pedido pequeno suporta um peso proporcional ~38 vezes maior.
5. **Corrige a hipótese do Problema 5:** o peso do frete no pedido não explica cancelamentos (todas as faixas ficaram em ruído).
6. **Limitação:** sem custo logístico real, não é possível afirmar se o frete cobre o custo da entrega. Esse é o dado a solicitar à operação para uma análise de margem logística.

### Problema 7: Receita retida e exposição financeira (`09_problema_07_exposicao_financeira.sql`)

**Pergunta:** quanto dinheiro está em risco, de que tipo e por onde começar a agir?

**Decisões metodológicas:**
- **Classificação exaustiva e mutuamente exclusiva (MECE):** cada um dos 517 pedidos cai em exatamente uma de 7 classes, combinando o desfecho (concluído, em andamento, cancelado) com a situação do pagamento. Com isso, o total fecha com a base (517 pedidos, R$ 11.141.237,50), o que **reconcilia** o Problema 7 com os Problemas 1, 4 e 5.
- **Dinheiro em caixa vs. valor de carteira:** um pedido só representa dinheiro recebido se o pagamento foi aprovado. Pedidos com pagamento pendente, recusado ou estornado inflam a "carteira" sem gerar caixa.
- **Ordem do `CASE`:** o primeiro `WHEN` verdadeiro vale, então a ordem define a classificação (a classe 5 "cancelado" captura apenas o que sobrou depois das classes 3 e 4).
- **`ROLLUP` com `GROUPING`:** gera a linha de total na mesma consulta e permite identificá-la.
- **Idade do dinheiro:** medida pela data do pagamento (que ocorre 0 a 1 dia após o pedido, por isso é coerente com o aging do Problema 4).
- **Premissa explícita:** 120 dias como referência de contestação em cartão; valor a validar com o financeiro.

**Mapa financeiro (7A):**

| Classe | Dinheiro em caixa | Pedidos | Valor (R$) | % do valor |
|---|---|---|---|---|
| 1. Receita realizada (entregue e pago) | Sim | 88 | 1.858.879,30 | 16,7% |
| 2. Dívida de entrega (pago, não entregue) | Sim | 277 | 5.807.108,00 | 52,1% |
| 3. Reembolso devido (cancelado, pago) | Sim | 17 | 372.633,84 | 3,3% |
| 4. Já devolvido (cancelado e estornado) | Não | 24 | 536.624,89 | 4,8% |
| 5. Nunca cobrado (cancelado) | Não | 40 | 891.690,31 | 8,0% |
| 6. A cobrar (em andamento, pagamento pendente) | Não | 27 | 512.280,91 | 4,6% |
| 7. Pedido zumbi (em andamento, recusado/estornado) | Não | 44 | 1.162.020,25 | 10,4% |
| **TOTAL** | | **517** | **11.141.237,50** | **100%** |

**Caixa recebido (7B), R$ 8.038.621,14 em 382 pedidos com pagamento aprovado:** 72,2% em pedidos em andamento (R$ 5.807.108,00), 23,1% em pedidos concluídos (R$ 1.858.879,30) e 4,6% em pedidos cancelados (R$ 372.633,84).

**Idade do dinheiro pago e não entregue (7C):**

| Tempo desde o pagamento | Pedidos | Valor (R$) | % | Em cartão (R$) |
|---|---|---|---|---|
| até 30 dias | 24 | 538.370,49 | 9,3 | 237.779,14 |
| 31 a 90 dias | 36 | 645.307,64 | 11,1 | 243.203,92 |
| 91 a 120 dias | 27 | 603.190,33 | 10,4 | 275.805,48 |
| 121 a 180 dias | 52 | 1.074.025,56 | 18,5 | 650.465,31 |
| mais de 180 dias | 138 | 2.946.213,98 | 50,7 | 1.283.695,94 |

**Fila de priorização (7D):** os 28 maiores pedidos pagos e não entregues (10% dos 277) somam R$ 1,37 mi, ou 23,7% do valor. Destes, 22 foram pagos há mais de 120 dias.

**Insights:**
1. **Só 16,7% do valor dos pedidos virou receita entregue** (R$ 1,86 mi de R$ 11,14 mi). A "carteira" é majoritariamente promessa.
2. **O passivo com clientes é de R$ 6,18 mi** (dívida de entrega + reembolso devido), equivalente a 76,9% do caixa recebido.
3. **Do caixa recebido, apenas 23,1% corresponde a pedido entregue.**
4. **O dinheiro retido é antigo:** 69,2% (R$ 4,02 mi, 190 pedidos) foi pago há mais de 120 dias, e 50,7% (R$ 2,95 mi) há mais de 180 dias.
5. **Pagamentos em cartão somam R$ 2,69 mi (46,3%)** do dinheiro pago e não entregue, sujeitos a contestação. Os prazos variam por bandeira e emissor e devem ser validados com o financeiro.
6. **R$ 372,6 mil de reembolsos são devidos de forma inequívoca** (17 pedidos cancelados com pagamento aprovado). É a ação mais simples e de menor risco.
7. **R$ 1,67 mi (71 pedidos, 15% do valor)** são pedidos sem dinheiro em caixa (classes 6 e 7) que inflam a carteira. Uma regra de expiração limparia o indicador.
8. **A fila de priorização tem limite:** ordenar só por valor coloca no topo o pedido 501, pago há 8 dias. Em produção, a prioridade deve combinar valor e tempo de espera (ex.: valor × dias), e a escolha do critério é uma decisão de negócio.

**Recomendação:** (1) reembolsar ou concluir a entrega dos 28 pedidos da fila, começando pelos mais antigos; (2) reembolsar imediatamente os R$ 372,6 mil já devidos; (3) expirar os 71 pedidos sem pagamento aprovado; (4) adotar "receita realizada ÷ valor dos pedidos" (hoje 16,7%) como indicador-chave de saúde da operação.

### Problema 8: Estoque vs. demanda em aberto (`10_problema_08_estoque_vs_demanda.sql`)

**Pergunta:** se destravássemos o backlog hoje, haveria produto para entregar? O gargalo é de suprimentos ou de processo?

**Decisões metodológicas:**
- **Demanda a atender (cenário base):** pedidos com pagamento aprovado nos status `pendente`, `confirmado` e `em_separacao` (203 pedidos, 1.742 unidades). Os pedidos `enviado` ficam de fora porque já saíram do armazém e, presumivelmente, já baixaram o estoque (premissa documentada).
- **Três cenários (análise de sensibilidade):** base; todos os pagos (inclui enviados); pior caso (todos em andamento). Se a conclusão se mantém nos três, ela é robusta.
- **Cobertura = estoque ÷ demanda** por produto (acima de 1 = estoque suficiente).
- **Alocação em ordem de chegada (FIFO):** soma acumulada da demanda por produto, ordenada por data do pedido. Um item é coberto se a demanda acumulada até ele não passa do estoque. Um pedido só é atendível se **todos** os seus itens estão cobertos.
- **Nova view `analytics.vw_alocacao_estoque`** (1 linha por item a atender), reutilizável no Python e no Looker Studio.
- **Premissas:** o campo `estoque` representa o saldo físico na data de referência e a prioridade de atendimento é a ordem de chegada do pedido.

**Resultados (8A, cenários):**

| Cenário | Pedidos | Unidades | Cobertura geral | Produtos em déficit | Déficit (unid.) | % da demanda |
|---|---|---|---|---|---|---|
| 1. Base: pagos e ainda no armazém | 203 | 1.742 | 7,5x | 2 | 17 | 0,98% |
| 2. Todos os pagos (inclui enviados) | 277 | 2.358 | 5,6x | 2 | 60 | 2,54% |
| 3. Pior caso: todos em andamento | 348 | 3.025 | 4,3x | 3 | 93 | 3,07% |

**Produtos mais pressionados (8B, cenário base):** Guarda-Roupa 4 Portas (estoque 14, demanda 30, cobertura 0,47x, déficit 16 unidades) e GPS Automotivo Premium (estoque 33, demanda 34, cobertura 0,97x, déficit 1 unidade). Todos os demais têm cobertura acima de 1,4x.

**Alocação FIFO (8C):**

| Situação | Pedidos | % | Valor (R$) | % valor |
|---|---|---|---|---|
| Atendível com o estoque atual | 196 | 96,6% | 3.995.359,76 | 96,3% |
| Bloqueado por falta de estoque | 7 | 3,4% | 152.237,24 | 3,7% |

**Itens bloqueados (8D):** 6 pedidos do Guarda-Roupa 4 Portas (363, 29, 257, 140, 355 e 94) e 1 pedido do GPS Automotivo Premium (240).

**Produtos inativos em pedidos a atender (8E):** 66 pedidos (32,5% dos 203), 6 produtos, 231 unidades e R$ 485.129,01 em itens. Estante Lite (16 pedidos, R$ 144.896,92), Sofá 2 Lugares Premium (8 pedidos, R$ 130.776,60) e Rack para TV Basic (15 pedidos, R$ 83.122,32) concentram a maior parte.

**Insights:**
1. **O estoque não é o gargalo.** A cobertura é de 7,5x no cenário base e de 4,3x no pior caso, e o déficit nunca passa de 3,1% da demanda. A demanda aberta consome só ~13% do estoque disponível.
2. **96,6% dos pedidos (R$ 4,00 mi) podem ser enviados hoje** com o estoque atual. Combinado com os Problemas 3 e 4, o gargalo está em **separação e expedição** (capacidade de ~19% do fluxo de entrada), e não em compra de produto.
3. **Um único produto explica quase todo o déficit:** Guarda-Roupa 4 Portas, com 16 das 17 unidades faltantes. A ação de Compras é pontual: repor 16 unidades.
4. **Falha de controle de processo:** 3 dos 7 pedidos bloqueados (140, 355 e 240) já estão em `em_separacao` sem saldo suficiente para cobri-los. O status do pedido não está atrelado à reserva de estoque (ou o saldo do sistema está desatualizado). Em ambos os casos, é um achado de governança.
5. **Conflito de catálogo:** 1 em cada 3 pedidos a atender contém um produto inativo. É preciso definir uma política (entregar, substituir ou cancelar com reembolso) e entender o significado de `ativo` (descontinuado ou pausado), informação que a base não traz.

**Recomendação:** (1) concentrar o plano de recuperação em separação e expedição, já que há produto para 96,6% dos pedidos; (2) repor 16 unidades do Guarda-Roupa 4 Portas; (3) definir a política para os 66 pedidos com produto inativo; (4) vincular o status "em separação" à reserva de estoque.

## Etapa 5: Python (Fase B)

### 5.1 Ambiente, conexão e validação da carga (`python/notebooks/01_conexao_e_validacao.ipynb`)

**Estrutura adicionada ao repositório:**

```
projeto-logistica-ecommerce/
├── .env.example                  (modelo das credenciais; o .env real nunca é versionado)
├── python/
│   ├── requirements.txt
│   ├── src/
│   │   ├── conexao.py            (engine do SQLAlchemy e função consultar)
│   │   └── dados.py              (carregar_pedidos: leitura e tipagem da view mestre)
│   └── notebooks/
│       ├── 01_conexao_e_validacao.ipynb
│       ├── 02_problema_09_atraso_vs_avaliacoes.ipynb
│       ├── 03_graficos_para_o_readme.ipynb
│       └── 04_problema_10_sobrevivencia_kaplan_meier.ipynb
└── docs/img/                     (gráficos gerados pelos notebooks)
```

**Decisões técnicas:**
- **Ambiente virtual (`.venv`)** para isolar as dependências do projeto, e `requirements.txt` com versões mínimas para reprodutibilidade.
- **Credenciais em `.env`** (lido com `python-dotenv`), nunca no código. O repositório versiona só o `.env.example`.
- **`URL.create` do SQLAlchemy** para montar a conexão, o que trata corretamente senhas com caracteres especiais.
- **`client_encoding=utf8` na conexão**, para evitar problemas de acentuação (comuns em bancos Windows).
- **Código reutilizável em `src/`** (conexão e carga), e análise em notebooks: separar infraestrutura de análise facilita testes e manutenção.
- **Tipagem na carga:** datas viram `datetime64`; as colunas `flag_*` viram o tipo `boolean` do pandas, que aceita nulos (ex.: `flag_atrasado` é nulo para pedidos não entregues).
- **Reconciliação Python x SQL:** 12 totais conferidos com `assert` (517 pedidos, 88 entregues, 81 cancelados, 348 em andamento, 39 no prazo, 49 atrasados, 338 vencidos e as 5 flags de qualidade) mais o valor total de R$ 11.141.237,50.
- O Problema 1 foi reproduzido em pandas (SLA tradicional 44,3% e SLA real 9,2%), com a tabela de equivalência SQL x pandas (`WHERE` x filtro booleano, `FILTER` x `.sum()`, `CASE` x `np.select`, `GROUP BY` x `.groupby`).

### 5.2 Problema 9: O atraso afeta a nota das avaliações? (`python/notebooks/02_problema_09_atraso_vs_avaliacoes.ipynb`)

**Pergunta:** clientes que enfrentam atrasos avaliam pior os produtos?

**Decisões metodológicas:**
- **Vínculo direto avaliação-pedido não existe** (`avaliacoes` não tem `pedido_id`). Testamos o vínculo mais forte possível: o mesmo cliente ter comprado o mesmo produto. Só **13 de 150 avaliações (8,7%)** têm essa compra, e apenas **2** com pedido entregue. Conclusão: a análise precisa ser feita no **nível do cliente**.
- **Experiência logística do cliente** em 4 grupos mutuamente exclusivos: A (recebeu pedido com atraso, 24 avaliações), B (recebeu, todos no prazo, 11), C (sem entrega, com pedido vencido, 77) e D (sem entrega nem pedido vencido, 38).
- **Testes não paramétricos** (notas de 1 a 5 são ordinais e os grupos são pequenos): Kruskal-Wallis (4 grupos), Mann-Whitney (A vs. B), correlação de Spearman (atraso médio x nota).
- **Bootstrap** (10.000 reamostragens, semente fixa) para o intervalo de confiança da diferença de médias.
- **Análise de poder estatístico:** com 24 e 11 avaliações, o menor efeito detectável (80% de poder, 5% de significância) é de 1,48 ponto.
- **Verificação de qualidade:** teste qui-quadrado de aderência da distribuição das notas à uniforme.

**Resultados:**

| Grupo | Avaliações | Nota média | Mediana | Desvio-padrão |
|---|---|---|---|---|
| A. Recebeu pedido com atraso | 24 | 3,12 | 3,5 | 1,54 |
| B. Recebeu, todos no prazo | 11 | 3,09 | 3,0 | 1,30 |
| C. Sem entrega, pedido vencido | 77 | 2,97 | 3,0 | 1,48 |
| D. Sem entrega nem pedido vencido | 38 | 2,87 | 3,0 | 1,44 |

| Teste | Estatística | p-valor | Leitura |
|---|---|---|---|
| Kruskal-Wallis (4 grupos) | 0,47 | 0,925 | Sem diferença |
| Mann-Whitney (A vs. B) | 137,5 | 0,856 | Sem diferença |
| Spearman (atraso médio x nota, n = 35) | 0,177 | 0,309 | Sem diferença |

Diferença de médias (A - B): +0,03 ponto, IC 95% por bootstrap [-0,91; +1,00]. Distribuição das notas: 31, 33, 27, 26 e 33 avaliações para as notas de 1 a 5 (qui-quadrado = 1,47, p = 0,833, compatível com uma distribuição uniforme).

**Insights:**
1. **Não há evidência de que o atraso afete a nota.** A diferença entre os grupos é compatível com o acaso e o IC de 95% inclui o zero.
2. **O resultado tem baixo poder:** só diferenças de ~1,5 ponto seriam detectáveis. A formulação correta é "não encontramos evidência", e não "o atraso não importa".
3. **Problema de qualidade de dados:** 91% das avaliações não correspondem a uma compra do mesmo produto pelo mesmo cliente, e as notas seguem uma distribuição uniforme, o que reduz o valor informativo das avaliações.
4. **Recomendação:** vincular a avaliação ao `pedido_id` e permitir avaliar somente produtos comprados e entregues.

**Gráficos gerados:** `docs/img/p01_carteira_por_situacao.png`, `docs/img/p09_nota_por_experiencia_logistica.png` e `docs/img/p09_distribuicao_das_notas.png`.

### 5.3 Problema 10: Quanto tempo leva, de fato, para um pedido ser entregue? (`python/notebooks/04_problema_10_sobrevivencia_kaplan_meier.ipynb`)

**Pergunta:** qual a probabilidade de um pedido ser entregue, e em quanto tempo?

**O problema da média simples:** o prazo médio dos pedidos entregues (~11 dias) só considera quem chegou ao fim e ignora os 352 pedidos ainda abertos. É o viés de sobrevivência do Problema 1, agora tratado com a técnica estatística apropriada.

**Decisões metodológicas:**
- **Análise de sobrevivência (Kaplan-Meier):** mede "tempo até um evento" quando parte das observações ainda não teve o evento. O evento é a entrega; os pedidos ainda abertos são **observações censuradas** (sabemos que levaram pelo menos X dias).
- **Base:** 436 pedidos não cancelados (84 eventos e 352 censurados). Cancelados ficam fora porque não há data de cancelamento. As 4 entregas com data posterior à extração entram como censuradas, pois na data de referência ainda não tinham ocorrido.
- **Duração:** para entregues, dias do pedido até a entrega; para abertos, dias do pedido até a data de referência (lida de `analytics.vw_parametros`, fonte única).
- **Estimador implementado do zero** (pandas e numpy), com intervalo de confiança de 95% pela fórmula de Greenwood. Validado em ambiente de teste contra a biblioteca `lifelines`, com diferença máxima de 1e-15 na curva.
- **SLA ajustado por censura:** o mesmo estimador, com o tempo medido em relação ao prazo prometido.
- **Comparação por região:** curvas separadas e teste qui-quadrado de independência (menor contagem esperada de 10,2, acima do mínimo de 5).

**Resultados:**

| Dia | % acumulado entregue | IC de 95% |
|---|---|---|
| 5 | 5,1% | 3,0% a 7,2% |
| 10 | 8,6% | 6,0% a 11,3% |
| 15 | 13,9% | 10,6% a 17,2% |
| 20 em diante | **20,0%** | 16,2% a 23,8% |

| Tolerância após o prazo prometido | % entregue | IC de 95% |
|---|---|---|
| 0 dias (SLA real) | 9,1% | 6,4% a 11,8% |
| 7 dias | 15,6% | 12,1% a 19,0% |
| 14 dias | 19,2% | 15,5% a 23,0% |

| Região | Pedidos | Entregues | % entregue |
|---|---|---|---|
| Norte | 100 | 27 | 27,0% |
| Sul | 53 | 11 | 20,8% |
| Sudeste | 63 | 12 | 19,0% |
| Nordeste | 153 | 28 | 18,3% |
| Centro-Oeste | 67 | 6 | 9,0% |

Teste qui-quadrado entre regiões: 8,59 com 4 graus de liberdade, p = 0,072. Distribuição dos prazos dos 84 pedidos entregues: mínimo 2 dias, mediana 12, máximo 20, nenhum outlier pelo método IQR (limite superior de 32,5 dias).

**Insights:**
1. **A média de ~11 dias é uma ilusão.** Com a censura tratada corretamente, só 20,0% dos pedidos chegam a ser entregues, e a mediana do tempo até a entrega não existe (a curva nunca passa de 20%).
2. **Existe um "ponto sem volta" aos 20 dias.** Todas as 84 entregas ocorreram entre 2 e 20 dias; dos 325 pedidos que passaram desse ponto sem entrega, nenhum foi entregue depois, com até 363 dias de observação.
3. **O SLA real estimado por Kaplan-Meier (9,1%) confirma o SQL (9,2%)**, agora com intervalo de confiança.
4. **As regiões não se distinguem de forma conclusiva** (p = 0,072): o Norte parece melhor e o Centro-Oeste pior, mas a diferença é compatível com o acaso, o que reforça o diagnóstico de problema sistêmico.
5. **Recomendação:** tratar como risco crítico todo pedido que passar de 20 dias sem entrega, com escalonamento imediato, pois os dados mostram que esperar mais não resolve.

**Limitações:** cancelados excluídos (sem data de cancelamento); o Kaplan-Meier supõe que a censura não depende do risco de entrega, o que é plausível aqui, pois ela é determinada apenas pela data do pedido; o p-valor de 0,072 é inconclusivo, e não prova ausência de diferença regional.

**Gráficos:** `docs/img/p10_curva_kaplan_meier.png` e `docs/img/p10_curvas_por_regiao.png`.

## Etapa 6: Camada de BI e Google Sheets (dia 1 do plano final)

**Decisão de arquitetura:** o Looker Studio não enxerga o PostgreSQL local. A primeira versão do dashboard usa **Google Sheets como camada de entrega**: o banco gera tabelas prontas para BI, que são exportadas em CSV e importadas na planilha. Em um passo seguinte, o Python assume a exportação (reprodutível e versionada) e acrescenta as tabelas que só ele calcula, como a curva de Kaplan-Meier.

**Novo schema `bi` (`sql/11_camada_bi.sql`).** Nenhuma regra nova foi criada: tudo deriva de `analytics.vw_pedidos_logistica` e `analytics.vw_alocacao_estoque`. Princípios de modelagem para BI:
- **Um grão por tabela**, definido e documentado.
- **Nomes em português, datas em formato ISO e flags numéricas (0/1)**: somar a flag conta pedidos e a média dá o percentual.
- **Colunas de valor pré-calculadas** (`valor_aberto_vencido`, `valor_divida_entrega` etc.), para que os indicadores no Looker sejam somas e divisões simples, sem lógica escondida.
- **Chave geográfica `uf_iso`** (ex.: `BR-SP`), usada pelo mapa do Looker Studio.
- **Tabela de controle `kpis_executivos`**, derivada da própria fato: se o Looker e essa tabela divergirem, há erro.

| View | Grão | Linhas | Uso no dashboard |
|---|---|---|---|
| `bi.fato_pedidos` | 1 por pedido | 517 | Fato principal: SLA, geografia, aging, triagem e mapa financeiro |
| `bi.fluxo_mensal` | 1 por mês | 12 | Entradas, entregas e backlog acumulado |
| `bi.fila_prioridade` | 1 por pedido pago e não entregue | 277 | Plano de ação, com os 10% maiores sinalizados (28 pedidos) |
| `bi.estoque_cobertura` | 1 por produto | 50 | Cobertura de estoque e déficit |
| `bi.kpis_executivos` | 1 linha | 1 | Indicadores de capa e tabela de controle |

**Validação no banco (todas reconciliam com os problemas anteriores):** 517 pedidos e R$ 11.141.237,50; 88 entregues, 81 cancelados e 348 em andamento; SLA tradicional de 44,3% e SLA real de 9,2%; 338 pedidos vencidos e R$ 7.258.786,74 em valor vencido; dívida de entrega de R$ 5.807.108,00; reembolso devido de R$ 372.633,84; receita realizada de 16,7%; as 7 classes financeiras (88, 277, 17, 24, 40, 27 e 44 pedidos); backlog acumulado final de 352; fila crítica com 28 pedidos (23,7% do valor); estoque total de 13.141 unidades, demanda de 1.742 e déficit de 17.

**Importação no Google Sheets:**
- Planilha criada com **localidade "Estados Unidos"** antes da importação, para os decimais com ponto serem lidos como números. A formatação brasileira fica a cargo do relatório do Looker Studio.
- Uma aba por view, com o mesmo nome. Nenhuma aba é editada à mão: qualquer correção é feita no SQL e reexportada.
- Aba `conferencia` com fórmulas que comparam a planilha com os números esperados do SQL, com status OK ou ERRO.

## Como reproduzir (ordem de execução)

1. Criar o banco `ecommerce_logistica` e executar `data/raw/dados_ecommerce_sql.sql`.
2. Executar, nesta ordem, os scripts da pasta `sql/`: `01` (auditoria), `02` (camada analítica) e depois `03` a `10` (um por problema de negócio) e `11` (camada de BI, schema `bi`).
3. O script `02` recria as views `analytics.vw_parametros` e `analytics.vw_pedidos_logistica`. Como usa `DROP ... CASCADE`, reexecutá-lo remove também `analytics.vw_alocacao_estoque`, que é recriada ao rodar o script `10`.
4. Todos os scripts foram testados em um banco limpo, em sequência e sem erros (PostgreSQL 16).
5. Python: criar o ambiente virtual (`python3 -m venv .venv`), instalar `pip install -r python/requirements.txt`, copiar `.env.example` para `.env` com as credenciais e executar os notebooks de `python/notebooks/` em ordem.

**Objetos criados no schema `analytics`:** `vw_parametros` (data de referência), `vw_pedidos_logistica` (1 linha por pedido, com métricas e flags) e `vw_alocacao_estoque` (1 linha por item a atender, com alocação FIFO).

## Glossário técnico (conceitos usados, base para o roteiro de entrevista)

- **Coorte:** grupo de itens com a mesma origem (ex.: pedidos de um mesmo mês), acompanhado até o desfecho.
- **Viés de sobrevivência:** medir só quem "chegou até o fim" (pedidos entregues) e ignorar quem ficou pelo caminho.
- **Dado censurado à direita:** coortes recentes ainda não tiveram tempo de ter o desfecho observado (ex.: pedidos de jan/2026 ainda dentro do prazo).
- **Window functions:** cálculos sobre "janelas" de linhas sem colapsá-las (`SUM() OVER`, `AVG() OVER ROWS BETWEEN`, `NTILE`).
- **Índice de exposição:** participação no problema dividida pela participação no volume (acima de 1 = pior que o proporcional).
- **Gráfico de controle (p-chart) e z-score:** técnicas para distinguir variação normal (ruído) de sinal real.
- **Flags de qualidade:** sinalizar anomalias em vez de deletar, preservando a rastreabilidade do dado bruto.
- **Correlação de Pearson e limite de ruído:** mede a relação linear entre duas variáveis (-1 a 1). Com n observações, valores abaixo de ~1,96/√n não se distinguem do acaso.
- **Média das razões vs. razão das somas (ponderada):** a média das razões dá o mesmo peso a pedidos pequenos e grandes; a razão ponderada reflete o impacto financeiro real.
- **IQR (intervalo interquartil):** Q3 − Q1. São considerados outliers os valores acima de Q3 + 1,5×IQR ou abaixo de Q1 − 1,5×IQR.
- **Regressividade:** quando o peso relativo de uma cobrança diminui à medida que a base aumenta (ex.: frete fixo sobre pedidos de valores diferentes).
- **Classificação MECE (mutuamente exclusiva e coletivamente exaustiva):** cada registro pertence a uma única categoria e nenhuma fica de fora, o que permite reconciliar o total.
- **Reconciliação:** conferir que a soma das partes fecha com o total e com as análises anteriores.
- **`ROLLUP` e `GROUPING`:** `ROLLUP` gera subtotais e total geral na mesma consulta; `GROUPING()` identifica as linhas de total.
- **Caixa vs. carteira:** caixa é o dinheiro efetivamente recebido (pagamento aprovado); carteira é o valor dos pedidos, que inclui promessas ainda sem entrega ou sem pagamento.
- **Passivo com cliente:** obrigação de entregar o produto ou devolver o dinheiro.
- **Chargeback (contestação):** o cliente contesta a cobrança no cartão; o prazo varia por bandeira e emissor.
- **Análise de sensibilidade (cenários):** repetir a análise com premissas diferentes para verificar se a conclusão se mantém.
- **Cobertura de estoque:** estoque ÷ demanda. Abaixo de 1, o estoque não cobre a demanda.
- **Alocação FIFO (primeiro que entra, primeiro que sai):** o estoque é distribuído aos pedidos mais antigos primeiro; implementada com soma acumulada (`SUM() OVER (PARTITION BY ... ORDER BY ...)`).
- **Idempotência e dependência entre views:** um script idempotente pode ser reexecutado sem erro; `DROP ... CASCADE` remove também os objetos dependentes, que precisam ser recriados.
- **Engine (SQLAlchemy):** objeto que gerencia a conexão com o banco; o pandas usa o engine para ler o resultado de consultas em DataFrames.
- **Variáveis de ambiente e `.env`:** forma de manter credenciais fora do código e do repositório.
- **Tipo `boolean` do pandas:** versão da coluna booleana que aceita valores nulos (diferente de `bool`).
- **Testes não paramétricos (Kruskal-Wallis, Mann-Whitney, Spearman):** não exigem distribuição normal; adequados para notas ordinais e amostras pequenas.
- **p-valor:** probabilidade de observar uma diferença tão grande quanto a encontrada se, na verdade, não houvesse relação; acima de 0,05, a diferença é compatível com o acaso.
- **Bootstrap:** estimar a incerteza de uma estatística reamostrando os dados (com reposição) milhares de vezes.
- **Poder estatístico e MDE (menor efeito detectável):** capacidade de um teste detectar um efeito real; com amostras pequenas, só efeitos grandes aparecem.
- **Resultado nulo:** "não encontramos evidência" não equivale a "o efeito não existe".
- **Análise de sobrevivência:** conjunto de técnicas para medir o tempo até um evento (aqui, a entrega) quando parte das observações ainda não teve o evento.
- **Censura (à direita):** observação em que só sabemos que o evento não ocorreu até o fim do acompanhamento (pedido ainda aberto). Descartá-las produz viés de sobrevivência.
- **Estimador de Kaplan-Meier:** estima a probabilidade de "ainda não ter tido o evento" ao longo do tempo, tratando a censura corretamente; a curva é uma escada.
- **Fórmula de Greenwood:** estima a variância do Kaplan-Meier e permite construir o intervalo de confiança da curva.
- **Qui-quadrado de independência:** testa se duas variáveis categóricas (região e entrega) estão associadas; exige contagem esperada de pelo menos 5 por célula.

## Limitações e observações sobre o dado

- **Sem custo logístico real:** impede análise de margem de frete.
- **Sem transportadora, centro de distribuição, peso ou data de despacho:** limita a análise de causas operacionais.
- **`avaliacoes` não tem `pedido_id`:** a relação entre atraso e satisfação só pode ser medida no nível do cliente. Além disso, apenas 8,7% das avaliações têm uma compra do mesmo produto pelo mesmo cliente e as notas seguem uma distribuição uniforme.
- **Sem data de cancelamento:** não é possível comprovar a ordem dos eventos entre pagamento e cancelamento.
- **Amostra pequena de entregas (88):** análises por estado exigem cautela, por isso usamos região e testes de sinal vs. ruído.
- **Natureza do dataset:** o ticket médio de R$ 21,5 mil e o frete aproximadamente uniforme sugerem dados fictícios (gerados para fins didáticos). O README deve declarar isso de forma transparente: o objetivo do projeto é demonstrar **método analítico**, e os números não representam uma operação real.

## Próximas etapas (plano até o final do projeto)

Cada "dia" é uma sessão de trabalho. O núcleo analítico (SQL e Python) está concluído; o que falta é a comunicação (dashboard), a engenharia (testes, Docker e CI) e a documentação.

| Dia | Foco | Entrega | Pronto quando |
|---|---|---|---|
| 1 | Looker Studio: preparar os dados e decidir a conexão | Views e/ou CSVs exportados, com modelo de dados do dashboard definido | Os números do Looker batem com o SQL em 3 indicadores de teste |
| 2 | Looker Studio: construir as 3 páginas | Dashboard publicado (visão executiva, geografia, backlog e plano de ação) | Link público no README e prints em `docs/img/` |
| 3 | Testes automatizados (pytest) | A reconciliação com o SQL e a auditoria de qualidade viram testes | `pytest` passa localmente |
| 4 | Docker Compose | `docker compose up` sobe o PostgreSQL com os scripts 01 a 10 carregados | Uma pessoa sem o projeto roda tudo seguindo o README |
| 5 | Integração contínua (GitHub Actions) | A cada push, sobe o banco, roda os scripts e os testes | Selo verde no README |
| 6 | Documentação em camadas | Dicionário de dados, registro de decisões de projeto, glossário e diagrama do modelo de dados | Todos os documentos linkados no README |
| 7 | Guia de entrevista, memo executivo e revisão final | Perguntas e respostas por problema; memo de 1 página; checklist final | Projeto publicado como versão 1.0, com texto de divulgação |

**Opcional, depois do núcleo:** fase de eventos tardios, com tabela de eventos simulada (com rótulo explícito de simulação) e SLA idempotente por partição, que responde na prática à pergunta de arquitetura sobre reprocessamento.

**Decisões de escopo já tomadas:** o Problema 11 (modelo preditivo de atraso) foi cortado por falta de amostra (88 entregas) e de variáveis explicativas (ver Problemas 2 e 6), e o Problema 10 passou a usar análise de sobrevivência.
