-- =====================================================================
-- 07 | PROBLEMA 5: CANCELAMENTOS (SINAL vs. RUÍDO)
-- Pergunta : por que e onde cancelamos pedidos?
-- Fonte    : analytics.vw_pedidos_logistica
-- Método   : gráfico de controle (p-chart) para a série mensal e
--            z-score por segmento para separar sinal de ruído.
-- Insight  : taxa geral de 15,7% (81 de 517). Nenhum mês é anormal
--            (agosto/2025 com 26,7% está dentro do limite de controle).
--            Região, método, valor e frete: ruído. O único sinal forte é
--            a situação do pagamento: 4,5% de cancelamento com pagamento
--            aprovado vs. 38,6% a 58,5% sem aprovação.
--            71 pedidos com pagamento não aprovado seguem em andamento.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 5A | Série mensal com limites de controle (3 sigma)
--      Pergunta: algum mês foge do comportamento esperado?
-- ---------------------------------------------------------------------
WITH geral AS (
    SELECT COUNT(*) FILTER (WHERE flag_cancelado)::numeric / COUNT(*) AS p
    FROM analytics.vw_pedidos_logistica
),
mensal AS (
    SELECT mes_pedido,
           COUNT(*)                                AS pedidos,
           COUNT(*) FILTER (WHERE flag_cancelado)  AS cancelados
    FROM analytics.vw_pedidos_logistica
    GROUP BY mes_pedido
)
SELECT
    m.mes_pedido,
    m.pedidos,
    m.cancelados,
    ROUND(100.0 * m.cancelados / m.pedidos, 1)                                  AS taxa_pct,
    ROUND(100 * g.p, 1)                                                         AS media_geral_pct,
    ROUND(100 * GREATEST(g.p - 3 * SQRT(g.p * (1 - g.p) / m.pedidos), 0), 1)    AS limite_inferior_pct,
    ROUND(100 * (g.p + 3 * SQRT(g.p * (1 - g.p) / m.pedidos)), 1)               AS limite_superior_pct,
    CASE
        WHEN m.cancelados::numeric / m.pedidos > g.p + 3 * SQRT(g.p * (1 - g.p) / m.pedidos) THEN 'ACIMA do esperado'
        WHEN m.cancelados::numeric / m.pedidos < g.p - 3 * SQRT(g.p * (1 - g.p) / m.pedidos) THEN 'ABAIXO do esperado'
        ELSE 'Dentro do esperado'
    END                                                                         AS sinal
FROM mensal m
CROSS JOIN geral g
ORDER BY m.mes_pedido;

-- ---------------------------------------------------------------------
-- 5B | Varredura de hipóteses: taxa de cancelamento por segmento + z-score
--      Pergunta: algum segmento cancela mais do que o acaso explicaria?
-- ---------------------------------------------------------------------
WITH base AS (
    SELECT
        flag_cancelado,
        regiao,
        metodo_pagamento,
        status_pagamento,
        NTILE(4) OVER (ORDER BY valor_total)     AS quartil_valor,
        NTILE(4) OVER (ORDER BY frete_pct_valor) AS quartil_frete
    FROM analytics.vw_pedidos_logistica
),
longo AS (
    SELECT 'Situação do pagamento' AS dimensao, status_pagamento AS segmento, flag_cancelado FROM base
    UNION ALL SELECT 'Método de pagamento',           metodo_pagamento,   flag_cancelado FROM base
    UNION ALL SELECT 'Região',                        regiao,             flag_cancelado FROM base
    UNION ALL SELECT 'Quartil de valor do pedido',    'Q' || quartil_valor, flag_cancelado FROM base
    UNION ALL SELECT 'Quartil de frete (% do valor)', 'Q' || quartil_frete, flag_cancelado FROM base
),
geral AS (
    SELECT AVG(flag_cancelado::int) AS p FROM base
),
calc AS (
    SELECT
        l.dimensao,
        l.segmento,
        COUNT(*)                                   AS pedidos,
        SUM(l.flag_cancelado::int)                 AS cancelados,
        AVG(l.flag_cancelado::int)                 AS taxa,
        (AVG(l.flag_cancelado::int) - g.p)
            / SQRT(g.p * (1 - g.p) / COUNT(*))     AS z
    FROM longo l
    CROSS JOIN geral g
    GROUP BY l.dimensao, l.segmento, g.p
)
SELECT
    dimensao,
    segmento,
    pedidos,
    cancelados,
    ROUND(100 * taxa, 1) AS taxa_cancel_pct,
    ROUND(z, 2)          AS z_score,
    CASE WHEN ABS(z) >= 3 THEN 'Sinal forte'
         WHEN ABS(z) >= 2 THEN 'Indício'
         ELSE                  'Ruído' END AS leitura
FROM calc
ORDER BY dimensao, segmento;

-- ---------------------------------------------------------------------
-- 5C | Destino dos pedidos conforme a situação do pagamento
--      Pergunta: o que acontece com os pedidos cujo pagamento falhou?
-- ---------------------------------------------------------------------
SELECT
    status_pagamento,
    COUNT(*)                                                       AS pedidos,
    COUNT(*) FILTER (WHERE flag_cancelado)                         AS cancelados,
    COUNT(*) FILTER (WHERE flag_em_andamento)                      AS em_andamento,
    COUNT(*) FILTER (WHERE flag_entregue)                          AS entregues,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_cancelado)
          / COUNT(*), 1)                                           AS pct_cancelado,
    ROUND(SUM(valor_total) FILTER (WHERE flag_cancelado), 2)       AS valor_cancelado,
    ROUND(SUM(valor_total) FILTER (WHERE flag_em_andamento), 2)    AS valor_em_andamento
FROM analytics.vw_pedidos_logistica
GROUP BY status_pagamento
ORDER BY status_pagamento;
