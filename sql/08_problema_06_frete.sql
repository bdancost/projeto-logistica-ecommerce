-- =====================================================================
-- 08 | PROBLEMA 6: FRETE
-- Pergunta : o frete cobrado é coerente com a operação logística?
-- Fonte    : analytics.vw_pedidos_logistica
-- Método   : estatística descritiva, correlação (limite de ruído 1,96/√n),
--            z-score por região e razão ponderada por faixa de valor.
-- Insight  : o frete é praticamente um valor aleatório entre R$ 0,05 e
--            R$ 49,96 (média R$ 25,43), sem relação com valor do pedido,
--            quantidade de unidades, prazo prometido ou região.
--            Representa só 0,118% do faturamento e é REGRESSIVO: pedidos
--            até R$ 2 mil pagam 2,34% de frete; acima de R$ 30 mil, 0,06%
--            (cerca de 38 vezes menos, em proporção).
-- Limitação: a base não tem custo logístico real; não é possível afirmar
--            se o frete cobre ou não o custo de entrega.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 6A | Raio-X do frete: distribuição, peso no faturamento e outliers
-- ---------------------------------------------------------------------
SELECT
    COUNT(*)                                                                AS pedidos,
    MIN(frete)                                                              AS minimo,
    ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY frete)::numeric, 2)  AS q1,
    ROUND(PERCENTILE_CONT(0.50) WITHIN GROUP (ORDER BY frete)::numeric, 2)  AS mediana,
    ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY frete)::numeric, 2)  AS q3,
    ROUND(PERCENTILE_CONT(0.95) WITHIN GROUP (ORDER BY frete)::numeric, 2)  AS p95,
    MAX(frete)                                                              AS maximo,
    ROUND(AVG(frete), 2)                                                    AS media,
    ROUND(SUM(frete), 2)                                                    AS frete_total,
    ROUND(SUM(valor_total), 2)                                              AS faturamento_total,
    ROUND(100 * SUM(frete) / SUM(valor_total), 3)                           AS frete_pct_do_faturamento,
    ROUND(AVG(frete_pct_valor), 3)                                          AS media_das_razoes_pct,
    ROUND(AVG(valor_total), 2)                                              AS ticket_medio
FROM analytics.vw_pedidos_logistica;

-- Outliers pelo método IQR (limite superior = Q3 + 1,5 x (Q3 - Q1))
WITH lim AS (
    SELECT PERCENTILE_CONT(0.25) WITHIN GROUP (ORDER BY frete) AS q1,
           PERCENTILE_CONT(0.75) WITHIN GROUP (ORDER BY frete) AS q3
    FROM analytics.vw_pedidos_logistica
)
SELECT
    ROUND((q3 + 1.5 * (q3 - q1))::numeric, 2) AS limite_superior_iqr,
    (SELECT COUNT(*)
     FROM analytics.vw_pedidos_logistica v
     WHERE v.frete > lim.q3 + 1.5 * (lim.q3 - lim.q1)) AS outliers
FROM lim;

-- ---------------------------------------------------------------------
-- 6B | O frete acompanha alguma variável logística? (correlação de Pearson)
--      Limite de ruído aproximado: 1,96 / raiz(n)
-- ---------------------------------------------------------------------
WITH r AS (
    SELECT 'valor_total' AS variavel, CORR(frete, valor_total) AS correlacao,
           1.96 / SQRT(COUNT(*)) AS limite_ruido
    FROM analytics.vw_pedidos_logistica
    UNION ALL
    SELECT 'qtd_unidades', CORR(frete, qtd_unidades), 1.96 / SQRT(COUNT(*))
    FROM analytics.vw_pedidos_logistica
    UNION ALL
    SELECT 'prazo_prometido_dias', CORR(frete, prazo_prometido_dias), 1.96 / SQRT(COUNT(*))
    FROM analytics.vw_pedidos_logistica
)
SELECT
    variavel,
    ROUND(correlacao::numeric, 3)   AS correlacao,
    ROUND(limite_ruido::numeric, 3) AS limite_ruido,
    CASE WHEN ABS(correlacao) > limite_ruido THEN 'Relação detectada' ELSE 'Ruído' END AS leitura
FROM r;

-- ---------------------------------------------------------------------
-- 6C | O frete varia por região? (z-score da média regional)
-- ---------------------------------------------------------------------
WITH geral AS (
    SELECT AVG(frete) AS media_g, STDDEV_SAMP(frete) AS dp_g
    FROM analytics.vw_pedidos_logistica
),
reg AS (
    SELECT
        v.regiao,
        COUNT(*)                                                AS pedidos,
        AVG(v.frete)                                            AS frete_medio,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY v.frete)    AS frete_mediano,
        AVG(v.prazo_prometido_dias)                             AS prazo_medio,
        (AVG(v.frete) - g.media_g) / (g.dp_g / SQRT(COUNT(*)))  AS z
    FROM analytics.vw_pedidos_logistica v
    CROSS JOIN geral g
    GROUP BY v.regiao, g.media_g, g.dp_g
)
SELECT
    regiao,
    pedidos,
    ROUND(frete_medio::numeric, 2)    AS frete_medio,
    ROUND(frete_mediano::numeric, 2)  AS frete_mediano,
    ROUND(prazo_medio::numeric, 1)    AS prazo_prometido_medio,
    ROUND(z::numeric, 2)              AS z_score,
    CASE WHEN ABS(z) >= 3 THEN 'Sinal forte'
         WHEN ABS(z) >= 2 THEN 'Indício'
         ELSE                  'Ruído' END AS leitura
FROM reg
ORDER BY frete_medio DESC;

-- ---------------------------------------------------------------------
-- 6D | O frete é justo em proporção ao valor? (regressividade)
--      Razão ponderada = soma do frete / soma do valor (não a média das razões)
-- ---------------------------------------------------------------------
SELECT
    CASE WHEN valor_total < 2000  THEN '1) até R$ 2 mil'
         WHEN valor_total < 10000 THEN '2) R$ 2 mil a 10 mil'
         WHEN valor_total < 30000 THEN '3) R$ 10 mil a 30 mil'
         ELSE                          '4) acima de R$ 30 mil' END          AS faixa_valor,
    COUNT(*)                                                                AS pedidos,
    ROUND(AVG(valor_total), 0)                                              AS valor_medio,
    ROUND(AVG(frete), 2)                                                    AS frete_medio,
    ROUND(100 * SUM(frete) / SUM(valor_total), 3)                           AS frete_pct_ponderado,
    ROUND((100 * SUM(frete) / SUM(valor_total))
          / MIN(100 * SUM(frete) / SUM(valor_total)) OVER (), 1)            AS vezes_vs_menor_peso
FROM analytics.vw_pedidos_logistica
GROUP BY 1
ORDER BY 1;
