-- =====================================================================
-- 06 | PROBLEMA 4: AGING DO BACKLOG E TRIAGEM POR PAGAMENTO
-- Pergunta : onde os pedidos em andamento estão parados e quem deve agir?
-- Fonte    : analytics.vw_pedidos_logistica
-- Insight  : backlog uniforme entre status (sem gargalo único); 77% com mais
--            de 90 dias; R$ 5,81 mi pagos e não entregues; 44 pedidos
--            "zumbis" (pagamento recusado/estornado) inflam o backlog.
-- =====================================================================


-- 4A | Backlog por status: volume, valor e idade
SELECT
    status,
    COUNT(*)                                                         AS pedidos,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)               AS pct_pedidos,
    ROUND(SUM(valor_total), 2)                                       AS valor_total,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1) AS pct_valor,
    ROUND(AVG(idade_dias_em_aberto), 0)                              AS idade_media_dias,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY idade_dias_em_aberto) AS idade_mediana_dias,
    MAX(idade_dias_em_aberto)                                        AS idade_max_dias,
    COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)             AS vencidos,
    ROUND(100.0 * COUNT(*) FILTER (WHERE flag_prazo_vencido_em_aberto)
          / COUNT(*), 1)                                             AS pct_vencido
FROM analytics.vw_pedidos_logistica
WHERE flag_em_andamento
GROUP BY status
ORDER BY CASE status WHEN 'pendente' THEN 1 WHEN 'confirmado' THEN 2
                     WHEN 'em_separacao' THEN 3 ELSE 4 END;



-- 4B | Aging: faixas de idade x status
SELECT
    CASE WHEN idade_dias_em_aberto <= 30  THEN '1) 0-30 dias'
         WHEN idade_dias_em_aberto <= 90  THEN '2) 31-90 dias'
         WHEN idade_dias_em_aberto <= 180 THEN '3) 91-180 dias'
         WHEN idade_dias_em_aberto <= 270 THEN '4) 181-270 dias'
         ELSE                                  '5) 271+ dias' END      AS faixa_idade,
    COUNT(*)                                                           AS pedidos,
    COUNT(*) FILTER (WHERE status = 'pendente')                        AS pendente,
    COUNT(*) FILTER (WHERE status = 'confirmado')                      AS confirmado,
    COUNT(*) FILTER (WHERE status = 'em_separacao')                    AS em_separacao,
    COUNT(*) FILTER (WHERE status = 'enviado')                         AS enviado,
    ROUND(SUM(valor_total), 2)                                         AS valor_total,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1) AS pct_valor
FROM analytics.vw_pedidos_logistica
WHERE flag_em_andamento
GROUP BY 1
ORDER BY 1;


-- 4C | Triagem do backlog por situação do pagamento
SELECT
    CASE WHEN status_pagamento = 'aprovado' THEN 'A. Pago, aguardando entrega'
         WHEN status_pagamento = 'pendente' THEN 'B. Pagamento pendente'
         ELSE                                    'C. Pagamento recusado/estornado' END AS grupo_triagem,
    COUNT(*)                                                           AS pedidos,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                 AS pct_pedidos,
    ROUND(SUM(valor_total), 2)                                         AS valor_total,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1) AS pct_valor,
    ROUND(AVG(idade_dias_em_aberto), 0)                                AS idade_media_dias,
    COUNT(*) FILTER (WHERE status = 'pendente')                        AS no_status_pendente
FROM analytics.vw_pedidos_logistica
WHERE flag_em_andamento
GROUP BY 1
ORDER BY 1;