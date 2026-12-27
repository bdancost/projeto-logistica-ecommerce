-- =====================================================================
-- 11 | CAMADA DE BI (schema bi)
-- Projeto : Análise de Operações Logísticas (E-commerce)
-- Objetivo: expor tabelas "prontas para dashboard", em formato amigável ao
--           Google Sheets e ao Looker Studio. Cada view tem um grão definido,
--           nomes em português, datas em formato ISO, flags numéricas (0/1)
--           e colunas de valor pré-calculadas, para que os indicadores no
--           Looker sejam somas e divisões simples, sem lógica escondida.
-- Princípio: nenhuma regra nova é criada aqui. Tudo deriva de
--           analytics.vw_pedidos_logistica e analytics.vw_alocacao_estoque.
-- Dependência: executar depois dos scripts 02 e 10.
-- Idempotente: pode ser reexecutado sem efeitos colaterais.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS bi;

DROP VIEW IF EXISTS bi.kpis_executivos;
DROP VIEW IF EXISTS bi.estoque_cobertura;
DROP VIEW IF EXISTS bi.fila_prioridade;
DROP VIEW IF EXISTS bi.fluxo_mensal;
DROP VIEW IF EXISTS bi.fato_pedidos;

-- ---------------------------------------------------------------------
-- 1) FATO DE PEDIDOS | grão: 1 linha por pedido (517 linhas)
-- ---------------------------------------------------------------------
CREATE VIEW bi.fato_pedidos AS
WITH base AS (
    SELECT
        v.*,
        CASE
            WHEN v.flag_entregue    AND v.status_pagamento = 'aprovado'  THEN '1. Receita realizada'
            WHEN v.flag_em_andamento AND v.status_pagamento = 'aprovado' THEN '2. Divida de entrega'
            WHEN v.flag_cancelado   AND v.status_pagamento = 'aprovado'  THEN '3. Reembolso devido'
            WHEN v.flag_cancelado   AND v.status_pagamento = 'estornado' THEN '4. Ja devolvido'
            WHEN v.flag_cancelado                                        THEN '5. Nunca cobrado'
            WHEN v.flag_em_andamento AND v.status_pagamento = 'pendente' THEN '6. A cobrar'
            ELSE                                                              '7. Pedido zumbi'
        END AS classe_financeira
    FROM analytics.vw_pedidos_logistica v
)
SELECT
    pedido_id,
    data_pedido_dia                                   AS data_pedido,
    mes_pedido,
    estado,
    'BR-' || estado                                   AS uf_iso,
    regiao,
    cidade,
    status,
    grupo_status,
    metodo_pagamento,
    status_pagamento,

    valor_total,
    frete,
    desconto,
    qtd_unidades,

    data_entrega_prevista,
    data_entrega_realizada,
    prazo_prometido_dias,
    prazo_real_dias,
    dias_atraso,
    idade_dias_em_aberto,
    dias_prazo_vencido,

    CASE WHEN flag_em_andamento THEN
        CASE WHEN idade_dias_em_aberto <= 30  THEN '1) 0-30 dias'
             WHEN idade_dias_em_aberto <= 90  THEN '2) 31-90 dias'
             WHEN idade_dias_em_aberto <= 180 THEN '3) 91-180 dias'
             WHEN idade_dias_em_aberto <= 270 THEN '4) 181-270 dias'
             ELSE                                  '5) 271+ dias' END
    END                                               AS faixa_idade,

    CASE
        WHEN flag_cancelado                           THEN '5. Cancelado'
        WHEN flag_entregue AND NOT flag_atrasado      THEN '1. Entregue no prazo'
        WHEN flag_entregue AND flag_atrasado          THEN '2. Entregue com atraso'
        WHEN flag_prazo_vencido_em_aberto             THEN '3. Em aberto, prazo vencido'
        ELSE                                               '4. Em aberto, dentro do prazo'
    END                                               AS situacao_sla,

    classe_financeira,

    CASE WHEN flag_em_andamento THEN
        CASE WHEN status_pagamento = 'aprovado' THEN 'A. Pago, aguardando entrega'
             WHEN status_pagamento = 'pendente' THEN 'B. Pagamento pendente'
             ELSE                                    'C. Pagamento recusado ou estornado' END
    END                                               AS triagem_backlog,

    -- flags numéricas (0/1): somar = contar; média = percentual
    flag_entregue::int                                AS entregue,
    flag_cancelado::int                               AS cancelado,
    flag_em_andamento::int                            AS em_andamento,
    (flag_entregue AND NOT flag_atrasado)::int        AS entregue_no_prazo,
    (flag_entregue AND flag_atrasado)::int            AS entregue_com_atraso,
    flag_prazo_vencido_em_aberto::int                 AS aberto_vencido,
    (NOT flag_cancelado
        AND (flag_entregue OR flag_prazo_vencido_em_aberto))::int AS sla_exigivel,
    flag_entrega_futura::int                          AS entrega_data_futura,

    -- valores pré-calculados por indicador
    CASE WHEN flag_prazo_vencido_em_aberto THEN valor_total ELSE 0 END AS valor_aberto_vencido,
    CASE WHEN classe_financeira = '1. Receita realizada' THEN valor_total ELSE 0 END AS valor_receita_realizada,
    CASE WHEN classe_financeira = '2. Divida de entrega' THEN valor_total ELSE 0 END AS valor_divida_entrega,
    CASE WHEN classe_financeira = '3. Reembolso devido'  THEN valor_total ELSE 0 END AS valor_reembolso_devido
FROM base;

-- ---------------------------------------------------------------------
-- 2) FLUXO MENSAL | grão: 1 linha por mês (12 linhas)
--    Entradas pelo mês do pedido; saídas pelo mês da entrega.
-- ---------------------------------------------------------------------
CREATE VIEW bi.fluxo_mensal AS
WITH entradas AS (
    SELECT mes_pedido AS mes, COUNT(*) AS pedidos_recebidos
    FROM analytics.vw_pedidos_logistica
    WHERE NOT flag_cancelado
    GROUP BY mes_pedido
),
saidas AS (
    SELECT DATE_TRUNC('month', data_entrega_realizada)::date AS mes, COUNT(*) AS entregas
    FROM analytics.vw_pedidos_logistica
    WHERE flag_entregue AND NOT flag_entrega_futura
    GROUP BY 1
)
SELECT
    e.mes,
    e.pedidos_recebidos,
    COALESCE(s.entregas, 0)                                              AS entregas,
    e.pedidos_recebidos - COALESCE(s.entregas, 0)                        AS saldo_do_mes,
    SUM(e.pedidos_recebidos - COALESCE(s.entregas, 0)) OVER (ORDER BY e.mes) AS backlog_acumulado
FROM entradas e
LEFT JOIN saidas s ON s.mes = e.mes;

-- ---------------------------------------------------------------------
-- 3) FILA DE PRIORIDADE | grão: 1 linha por pedido pago e não entregue (277)
--    Critério de prioridade: valor do pedido (ver script 09, consulta 7D).
-- ---------------------------------------------------------------------
CREATE VIEW bi.fila_prioridade AS
WITH base AS (
    SELECT
        v.pedido_id, v.estado, v.regiao, v.status, v.metodo_pagamento,
        v.valor_total, v.data_pagamento::date AS data_pagamento,
        (prm.data_referencia - v.data_pagamento::date) AS dias_desde_pagamento
    FROM analytics.vw_pedidos_logistica v
    CROSS JOIN analytics.vw_parametros prm
    WHERE v.status_pagamento = 'aprovado' AND v.flag_em_andamento
)
SELECT
    ROW_NUMBER() OVER (ORDER BY valor_total DESC, pedido_id)              AS prioridade,
    pedido_id, estado, regiao, status, metodo_pagamento,
    valor_total, data_pagamento, dias_desde_pagamento,
    ROUND(100.0 * SUM(valor_total) OVER (ORDER BY valor_total DESC, pedido_id)
          / SUM(valor_total) OVER (), 1)                                  AS pct_acumulado_valor,
    CASE WHEN NTILE(10) OVER (ORDER BY valor_total DESC, pedido_id) = 1
         THEN 'Fila critica (10% maiores)' ELSE 'Demais pedidos' END      AS grupo_prioridade
FROM base;

-- ---------------------------------------------------------------------
-- 4) ESTOQUE E COBERTURA | grão: 1 linha por produto (50 linhas)
--    Demanda = pedidos pagos ainda no armazém (cenário base do script 10).
-- ---------------------------------------------------------------------
CREATE VIEW bi.estoque_cobertura AS
SELECT
    p.produto_id,
    p.nome                                                   AS produto,
    c.nome                                                   AS categoria,
    p.estoque,
    p.ativo::int                                             AS produto_ativo,
    COALESCE(d.demanda_aberta, 0)                            AS demanda_aberta,
    COALESCE(d.pedidos, 0)                                   AS pedidos_com_o_produto,
    ROUND(p.estoque::numeric / NULLIF(d.demanda_aberta, 0), 2) AS cobertura_x,
    GREATEST(COALESCE(d.demanda_aberta, 0) - p.estoque, 0)   AS deficit_unidades
FROM public.produtos p
JOIN public.categorias c ON c.categoria_id = p.categoria_id
LEFT JOIN (
    SELECT produto_id, SUM(quantidade) AS demanda_aberta, COUNT(DISTINCT pedido_id) AS pedidos
    FROM analytics.vw_alocacao_estoque
    GROUP BY produto_id
) d ON d.produto_id = p.produto_id;

-- ---------------------------------------------------------------------
-- 5) KPIs EXECUTIVOS | grão: 1 linha (tabela de controle dos indicadores)
--    Deriva da própria fato: se Looker e esta tabela divergirem, há erro.
-- ---------------------------------------------------------------------
CREATE VIEW bi.kpis_executivos AS
SELECT
    COUNT(*)                                                           AS pedidos_total,
    ROUND(SUM(valor_total), 2)                                         AS valor_total,
    SUM(entregue)                                                      AS pedidos_entregues,
    SUM(cancelado)                                                     AS pedidos_cancelados,
    SUM(em_andamento)                                                  AS backlog_pedidos,
    SUM(aberto_vencido)                                                AS backlog_vencido_pedidos,
    ROUND(100.0 * SUM(entregue_no_prazo) / NULLIF(SUM(entregue), 0), 1)       AS sla_tradicional_pct,
    ROUND(100.0 * SUM(entregue_no_prazo) / NULLIF(SUM(sla_exigivel), 0), 1)   AS sla_real_pct,
    ROUND(SUM(valor_aberto_vencido), 2)                                AS valor_vencido,
    ROUND(SUM(valor_divida_entrega), 2)                                AS divida_de_entrega,
    ROUND(SUM(valor_reembolso_devido), 2)                              AS reembolso_devido,
    ROUND(100.0 * SUM(valor_receita_realizada) / SUM(valor_total), 1)  AS receita_realizada_pct
FROM bi.fato_pedidos;
