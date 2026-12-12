-- =====================================================================
-- 03 | PROBLEMA 1: SLA DE ENTREGA
-- Pergunta : Estamos entregando o que prometemos ao cliente?
-- Fonte    : analytics.vw_pedidos_logistica
-- Insight  : SLA tradicional = 44,3%; SLA real (incluindo backlog) = 9,2%.
--            R$ 7,26 mi em pedidos com prazo vencido.
-- =====================================================================


-- 1A | SLA tradicional: desempenho sobre pedidos ENTREGUES
SELECT
    COUNT(*)                                                         AS entregas_concluidas,
    COUNT(*) FILTER (WHERE NOT flag_atrasado)                        AS no_prazo,
    COUNT(*) FILTER (WHERE flag_atrasado)                            AS atrasadas,
    ROUND(100.0 * COUNT(*) FILTER (WHERE NOT flag_atrasado)
          / COUNT(*), 1)                                             AS pct_no_prazo,
    ROUND(AVG(prazo_prometido_dias), 1)                              AS prazo_prometido_medio,
    ROUND(AVG(prazo_real_dias), 1)                                   AS prazo_real_medio,
    ROUND(AVG(dias_atraso) FILTER (WHERE flag_atrasado), 1)          AS atraso_medio_dos_atrasados,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY dias_atraso)
          FILTER (WHERE flag_atrasado)                               AS mediana_atraso_dos_atrasados,
    COUNT(*) FILTER (WHERE dias_atraso >= 8)                         AS atrasos_graves_8mais,
    MAX(dias_atraso)                                                 AS pior_atraso
FROM analytics.vw_pedidos_logistica
WHERE flag_entregue;



-- 1B | SLA real: toda a carteira ativa (exceto cancelados)
WITH carteira AS (
    SELECT
        valor_total,
        CASE
            WHEN flag_entregue AND NOT flag_atrasado THEN '1. Entregue no prazo'
            WHEN flag_entregue AND flag_atrasado     THEN '2. Entregue com atraso'
            WHEN flag_prazo_vencido_em_aberto        THEN '3. Em aberto - prazo vencido'
            ELSE                                          '4. Em aberto - dentro do prazo'
        END AS situacao
    FROM analytics.vw_pedidos_logistica
    WHERE NOT flag_cancelado
)
SELECT
    situacao,
    COUNT(*)                                                       AS pedidos,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)             AS pct_pedidos,
    ROUND(SUM(valor_total), 2)                                     AS valor_total,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1) AS pct_valor
FROM carteira
GROUP BY situacao
ORDER BY situacao;