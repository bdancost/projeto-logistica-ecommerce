-- =====================================================================
-- 05 | PROBLEMA 3: TENDÊNCIA MENSAL DO ATRASO E FLUXO DA OPERAÇÃO
-- Pergunta : o desempenho está piorando ou o problema é estrutural?
-- Fonte    : analytics.vw_pedidos_logistica
-- Insight  : sem tendência de piora (problema estrutural). A operação entrega
--            ~19% do que recebe; backlog cresce ~30 pedidos/mês até 352.
--            Out/2025: 1 entrega no mês. Jan/2026 é dado censurado.
-- =====================================================================


-- 3A | Coorte: o que aconteceu com os pedidos de cada mês?
SELECT
    mes_pedido,
    COUNT(*)                                                           AS pedidos_ativos,
    COUNT(*) FILTER (WHERE flag_entregue)                              AS entregues,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_entregue) / COUNT(*), 1) AS pct_entregue,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_atrasado)
          / NULLIF(COUNT(*) FILTER (WHERE flag_entregue), 0), 1)       AS pct_atraso_entregues,
    COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)               AS abertos_vencidos,
    COUNT(*) FILTER (WHERE flag_em_andamento
                       AND NOT flag_prazo_vencido_em_aberto)           AS abertos_no_prazo,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)
          / COUNT(*), 1)                                               AS pct_vencido,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_entregue AND NOT flag_atrasado)
          / NULLIF(COUNT(*) FILTER (WHERE flag_entregue
                                       OR flag_prazo_vencido_em_aberto), 0), 1) AS sla_real_pct
FROM analytics.vw_pedidos_logistica
WHERE NOT flag_cancelado
GROUP BY mes_pedido
ORDER BY mes_pedido;


-- 3B | Fluxo mensal: pedidos recebidos vs. entregas realizadas
WITH entradas AS (
    SELECT mes_pedido AS mes, COUNT(*) AS pedidos_recebidos
    FROM analytics.vw_pedidos_logistica
    WHERE NOT flag_cancelado
    GROUP BY mes_pedido
),
saidas AS (
    SELECT
        DATE_TRUNC('month', data_entrega_realizada)::date AS mes,
        COUNT(*)                                          AS entregas,
        COUNT(*) FILTER (WHERE flag_atrasado)             AS entregas_atrasadas
    FROM analytics.vw_pedidos_logistica
    WHERE flag_entregue AND NOT flag_entrega_futura
    GROUP BY 1
)
SELECT
    mes,
    e.pedidos_recebidos,
    COALESCE(s.entregas, 0)                                              AS entregas,
    e.pedidos_recebidos - COALESCE(s.entregas, 0)                        AS saldo_do_mes,
    SUM(e.pedidos_recebidos - COALESCE(s.entregas, 0)) OVER (ORDER BY mes) AS backlog_acumulado,
    ROUND(AVG(COALESCE(s.entregas, 0))
          OVER (ORDER BY mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 1) AS entregas_media_movel_3m,
    ROUND(100.0 * COALESCE(s.entregas_atrasadas, 0)
          / NULLIF(s.entregas, 0), 1)                                    AS pct_atraso_no_mes
FROM entradas e
LEFT JOIN saidas s USING (mes)
ORDER BY mes;