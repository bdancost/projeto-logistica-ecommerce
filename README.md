# Análise de Operações Logísticas | E-commerce

![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=flat-square&logo=postgresql&logoColor=white)
![Python](https://img.shields.io/badge/Python-3776AB?style=flat-square&logo=python&logoColor=white)
![pandas](https://img.shields.io/badge/pandas-150458?style=flat-square&logo=pandas&logoColor=white)
![SciPy](https://img.shields.io/badge/SciPy-8CAAE6?style=flat-square&logo=scipy&logoColor=white)
![Looker Studio](https://img.shields.io/badge/Looker_Studio-em_desenvolvimento-lightgrey?style=flat-square&logo=looker&logoColor=white)
![Status](https://img.shields.io/badge/status-em_desenvolvimento-yellow?style=flat-square)

Diagnóstico completo das operações logísticas de um e-commerce, do dado bruto à recomendação: **auditoria de qualidade, camada analítica em SQL, análises estatísticas em Python e dashboard**. O projeto responde a perguntas de negócio com método e mostra, em cada etapa, como os números foram validados.

> **Sobre os dados:** a base é um conjunto de exemplo (fictício). O objetivo do projeto é demonstrar **método analítico**; os números não representam uma operação real.

---

## Resumo executivo

A operação **promete, mas não entrega**, e o problema é mais grave do que o indicador tradicional mostra.

- **SLA tradicional: 44,3%. SLA real: 9,2%.** O indicador usual olha só os 88 pedidos entregues; o real inclui os pedidos parados com prazo vencido.
- **Só 16,7% do valor dos pedidos virou receita entregue.** R$ 5,81 mi já foram pagos pelos clientes e não foram entregues.
- **O problema é de processo, e não de região nem de estoque.** O backlog é proporcional ao volume em todas as regiões, e 96,6% dos pedidos em aberto poderiam sair hoje com o estoque atual.
- **A operação entrega cerca de 1 a cada 5 pedidos que recebe.** O backlog cresce todo mês e chega a 352 pedidos.
- **A média de ~11 dias de entrega é uma ilusão.** Com análise de sobrevivência, só 20% dos pedidos chegam a ser entregues, e todos nos primeiros 20 dias: quem passa disso não é entregue depois.

![SLA tradicional vs SLA real](docs/img/p01_sla_tradicional_vs_real.png)

---

## Perguntas de negócio e respostas

| #   | Pergunta                                                 | Resposta                                                                                                      | Onde                                                                                                                  |
| --- | -------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------- |
| 1   | Estamos entregando o que prometemos?                     | **Não.** SLA real de 9,2% (tradicional: 44,3%)                                                                | [`03_problema_01_sla.sql`](sql/03_problema_01_sla.sql)                                                                |
| 2   | O problema é regional?                                   | **Sistêmico.** Exposição proporcional ao volume; exceção no Centro-Oeste (MS) e Tocantins sem nenhuma entrega | [`04_problema_02_regiao_estado.sql`](sql/04_problema_02_regiao_estado.sql)                                            |
| 3   | Está piorando com o tempo?                               | **Não, é estrutural.** Backlog cresce ~30 pedidos por mês                                                     | [`05_problema_03_tendencia_mensal.sql`](sql/05_problema_03_tendencia_mensal.sql)                                      |
| 4   | Onde o backlog está parado?                              | **Em todas as etapas.** 77% tem mais de 90 dias                                                               | [`06_problema_04_aging_backlog.sql`](sql/06_problema_04_aging_backlog.sql)                                            |
| 5   | Por que cancelamos?                                      | **Pagamento.** Região, método, valor e frete são ruído                                                        | [`07_problema_05_cancelamentos.sql`](sql/07_problema_05_cancelamentos.sql)                                            |
| 6   | O frete é coerente?                                      | **Não acompanha nenhuma variável** e pesa 0,118% do faturamento                                               | [`08_problema_06_frete.sql`](sql/08_problema_06_frete.sql)                                                            |
| 7   | Quanto dinheiro está em risco?                           | **R$ 6,18 mi** de obrigação com clientes                                                                      | [`09_problema_07_exposicao_financeira.sql`](sql/09_problema_07_exposicao_financeira.sql)                              |
| 8   | Falta estoque?                                           | **Não.** 96,6% dos pedidos são atendíveis                                                                     | [`10_problema_08_estoque_vs_demanda.sql`](sql/10_problema_08_estoque_vs_demanda.sql)                                  |
| 9   | O atraso afeta a nota das avaliações?                    | **Sem evidência**, com baixo poder estatístico                                                                | [`02_problema_09_atraso_vs_avaliacoes.ipynb`](python/notebooks/02_problema_09_atraso_vs_avaliacoes.ipynb)             |
| 10  | Quanto tempo leva, de fato, para um pedido ser entregue? | **Só 20% chegam a ser entregues**, todos em até 20 dias (Kaplan-Meier)                                        | [`04_problema_10_sobrevivencia_kaplan_meier.ipynb`](python/notebooks/04_problema_10_sobrevivencia_kaplan_meier.ipynb) |

---

## Principais análises

### 1. O SLA tradicional esconde o problema (viés de sobrevivência)

Medir só o que foi entregue ignora os 338 pedidos em aberto com prazo vencido. Ao incluí-los, o SLA cai de 44,3% para 9,2%. É a primeira figura deste documento.

### 2. A operação entrega ~19% do que recebe

Entram em média 36 pedidos por mês e saem 7 entregas. O backlog cresce em linha reta, e em outubro/2025 houve uma única entrega no mês.

![Fluxo de pedidos e backlog](docs/img/p03_fluxo_e_backlog.png)

### 3. O backlog é antigo e está parado em todas as etapas

Não há um gargalo único: o backlog se distribui de forma quase uniforme entre os status, e 267 dos 348 pedidos em andamento têm mais de 90 dias.

![Aging do backlog](docs/img/p04_aging_do_backlog.png)

### 4. Cancelamento: separar sinal de ruído

Com amostras pequenas, qualquer diferença parece um padrão. Usando gráfico de controle e z-score, o único sinal forte é o pagamento: pedidos com pagamento aprovado cancelam 4,5%, e os demais, de 38,6% a 58,5%. O pico de agosto/2025 (26,7%) está dentro da variação esperada.

![Cancelamento por situação do pagamento](docs/img/p05_cancelamento_por_pagamento.png)

### 5. Exposição financeira reconciliada

Cada pedido cai em uma única classe e a soma fecha com o total da base (517 pedidos, R$ 11.141.237,50).

![Mapa financeiro](docs/img/p07_mapa_financeiro.png)

### 6. Atraso e avaliações: um resultado nulo, tratado com rigor

Só 8,7% das avaliações têm uma compra do mesmo produto pelo mesmo cliente, então a análise foi feita por grupos de clientes. Os testes (Kruskal-Wallis p = 0,93; Mann-Whitney p = 0,86; Spearman p = 0,31) e o intervalo de confiança por bootstrap (de -0,91 a +1,00) não mostram efeito. O poder estatístico é baixo: só diferenças de ~1,5 ponto seriam detectáveis, e por isso a conclusão é "sem evidência", e não "sem efeito".

![Nota por experiência logística](docs/img/p09_nota_por_experiencia_logistica.png)

### 7. O prazo médio de entrega é uma ilusão (análise de sobrevivência)

O prazo médio dos pedidos entregues (~11 dias) só considera quem chegou ao fim e ignora os 352 pedidos ainda abertos, o mesmo viés de sobrevivência do SLA. Com o estimador de Kaplan-Meier, que trata os pedidos abertos como observações censuradas, só **20,0% dos pedidos chegam a ser entregues** (IC de 95% entre 16% e 24%), e a mediana do tempo até a entrega não existe. Todas as 84 entregas ocorreram em até 20 dias, e nenhum dos 325 pedidos que passaram desse ponto foi entregue depois. O mesmo método estima o SLA real em 9,1% (IC de 6,4% a 11,8%), em linha com os 9,2% da contagem direta.

![Curva de Kaplan-Meier](docs/img/p10_curva_kaplan_meier.png)

### Outras análises

- **Região e estado:** índice de exposição entre 0,94 e 0,98 em quatro regiões; o Centro-Oeste foge (1,21), puxado por MS.
- **Frete:** distribuição uniforme sem relação com valor, unidades, prazo ou região, e regressivo (pedidos até R$ 2 mil pagam proporcionalmente 38 vezes mais).
- **Estoque:** déficit de 17 unidades em 2 produtos; hipótese de suprimentos descartada com análise de sensibilidade e alocação por ordem de chegada.

---

## Arquitetura e método

```mermaid
flowchart LR
    A[("PostgreSQL<br/>dados brutos")] --> B["Auditoria de qualidade<br/>14 verificações"]
    B --> C["Camada analítica<br/>schema analytics"]
    C --> D["SQL<br/>8 problemas de negócio"]
    C --> E["Python<br/>análises estatísticas"]
    D --> F["Looker Studio<br/>(em desenvolvimento)"]
    E --> F
```

**Decisões de projeto:**

- **Dado bruto intocado.** Anomalias são sinalizadas com flags na camada analítica, nunca apagadas, o que preserva a rastreabilidade.
- **Regra de negócio em um lugar só.** As métricas ficam em views SQL (`vw_pedidos_logistica`), e o Python e o dashboard apenas consomem.
- **Data de referência fixa** (`vw_parametros`) em vez de `CURRENT_DATE`, para os resultados serem reproduzíveis.
- **Reconciliação entre ferramentas.** Os totais calculados em Python são comparados com os do SQL por `assert`.
- **Rigor estatístico.** Testes não paramétricos para notas ordinais, bootstrap para a incerteza, análise de poder para interpretar resultados nulos e análise de sobrevivência para tratar pedidos ainda abertos.

---

## Qualidade e rigor

- **Auditoria com 14 verificações** sobre o dado bruto (datas impossíveis, divergências de valores, pedidos cancelados com pagamento aprovado e outras).
- **Reconciliação:** classificação mutuamente exclusiva dos pedidos, com a soma das partes fechando com o total.
- **Sinal vs. ruído:** gráfico de controle e z-score antes de apontar qualquer padrão.
- **Scripts testados em banco limpo**, executados em sequência e sem erros.

---

## Estrutura do repositório

```
projeto-logistica-ecommerce/
├── data/raw/                  script original do banco
├── sql/                       01 auditoria, 02 camada analítica, 03 a 10 problemas, 11 camada de BI
├── python/
│   ├── src/                   conexão segura e carga dos dados
│   ├── notebooks/             01 validação, 02 problema 9, 03 gráficos, 04 sobrevivência
│   └── requirements.txt
├── docs/
│   ├── img/                   figuras das análises
│   └── diario_do_projeto.md   decisões, resultados e glossário
├── .env.example               modelo das credenciais (o .env não é versionado)
└── README.md
```

---

## Como reproduzir

1. Criar um banco PostgreSQL e executar `data/raw/dados_ecommerce_sql.sql`.
2. Executar, em ordem, os scripts de `sql/` (`01` a `11`).
3. Criar o ambiente Python e instalar as dependências:
   ```bash
   python3 -m venv .venv
   source .venv/bin/activate
   pip install -r python/requirements.txt
   ```
4. Copiar `.env.example` para `.env` e preencher host, porta, banco, usuário e senha.
5. Executar os notebooks de `python/notebooks/` em ordem.

---

## Limitações

- **Dados fictícios**, usados para demonstrar método.
- Sem custo logístico real, transportadora, centro de distribuição ou data de cancelamento, o que impede análises de margem e de causas operacionais.
- A tabela de avaliações não tem `pedido_id`, então a relação entre atraso e satisfação só pôde ser medida por grupos de clientes.
- Apenas 88 entregas concluídas: análises por estado exigem cautela, e por isso a comparação de atraso foi feita por região.

---

## Roadmap

- [x] Carga e auditoria de qualidade dos dados
- [x] Camada analítica (ETL em SQL)
- [x] Problemas de negócio 1 a 8 (SQL)
- [x] Conexão Python, reconciliação com o SQL e Problema 9
- [x] Problema 10: análise de sobrevivência (Kaplan-Meier) do tempo de entrega
- [ ] Dashboard no Looker Studio
- [ ] Testes automatizados e integração contínua
- [ ] Reprodutibilidade com Docker

Detalhes, decisões e glossário em [`docs/diario_do_projeto.md`](docs/diario_do_projeto.md).

---

## Autor

**Daniel Fernandes**, analista de dados e desenvolvedor fullstack.

[![LinkedIn](https://img.shields.io/badge/LinkedIn-0A66C2?style=for-the-badge&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/daniel-fernandes1988/)
[![Gmail](https://img.shields.io/badge/Gmail-D14836?style=for-the-badge&logo=gmail&logoColor=white)](mailto:pr.danfc88@gmail.com?subject=Contato%20sobre%20o%20projeto%20de%20log%C3%ADstica)
