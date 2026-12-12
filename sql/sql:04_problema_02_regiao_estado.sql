-- =====================================================================
-- 04 | PROBLEMA 2: ONDE A OPERAÇÃO SOFRE MAIS? (REGIÃO E ESTADO)
-- Pergunta : o problema logístico é regional ou sistêmico?
-- Fonte    : analytics.vw_pedidos_logistica
-- Insight  : backlog vencido distribuído proporcionalmente ao volume
--            (índice de exposição 0,94 a 0,98), exceto Centro-Oeste (1,21,
--            puxado por MS). TO sem nenhuma entrega concluída.
-- =====================================================================



-- 2A | Desempenho logístico por região (carteira ativa, sem cancelados)
SELECT
    regiao,
    COUNT(*)                                                           AS pedidos_ativos,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                 AS pct_dos_pedidos,
    COUNT(*) FILTER (WHERE flag_entregue)                              AS entregues,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_atrasado)
          / NULLIF(COUNT(*) FILTER (WHERE flag_entregue), 0), 1)       AS pct_atraso_entregues,
    COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)               AS abertos_vencidos,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)
          / COUNT(*), 1)                                               AS pct_carteira_vencida,
    ROUND(SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto), 2) AS valor_vencido,
    ROUND(100.0 * SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto)
          / SUM(SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto)) OVER (), 1) AS pct_do_valor_vencido,
    ROUND( (SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto)
            / SUM(SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto)) OVER ())
         / (COUNT(*)::numeric / SUM(COUNT(*)) OVER ()), 2)             AS indice_exposicao,
    ROUND(AVG(dias_prazo_vencido), 0)                                  AS dias_vencido_medio,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_entregue AND NOT flag_atrasado)
          / NULLIF(COUNT(*) FILTER (WHERE flag_entregue OR flag_prazo_vencido_em_aberto), 0), 1) AS sla_real_pct
FROM analytics.vw_pedidos_logistica
WHERE NOT flag_cancelado
GROUP BY regiao
ORDER BY valor_vencido DESC;


-- 2B | Backlog vencido por estado + participação acumulada (Pareto)
WITH estados AS (
    SELECT
        estado,
        regiao,
        COUNT(*)                                                    AS pedidos_ativos,
        COUNT(*) FILTER (WHERE flag_entregue)                       AS entregues,
        COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)        AS abertos_vencidos,
        ROUND(SUM(valor_total) FILTER (WHERE flag_prazo_vencido_em_aberto), 0) AS valor_vencido,
        ROUND(AVG(dias_prazo_vencido), 0)                           AS dias_vencido_medio
    FROM analytics.vw_pedidos_logistica
    WHERE NOT flag_cancelado
    GROUP BY estado, regiao
)
SELECT
    estado, regiao, pedidos_ativos, entregues, abertos_vencidos,
    valor_vencido, dias_vencido_medio,
    ROUND(100.0 * valor_vencido / SUM(valor_vencido) OVER (), 1)    AS pct_valor,
    ROUND(100.0 * SUM(valor_vencido) OVER (ORDER BY valor_vencido DESC, estado)
          / SUM(valor_vencido) OVER (), 1)                          AS pct_acumulado
FROM estados
ORDER BY valor_vencido DESC NULLS LAST, estado;