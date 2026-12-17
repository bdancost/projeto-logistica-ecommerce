-- =====================================================================
-- 09 | PROBLEMA 7: RECEITA RETIDA E EXPOSIÇÃO FINANCEIRA
-- Pergunta : quanto dinheiro está em risco, de que tipo e por onde começar?
-- Fonte    : analytics.vw_pedidos_logistica + analytics.vw_parametros
-- Método   : classificação exaustiva e mutuamente exclusiva dos pedidos
--            (reconciliada com o total), ROLLUP, faixas de tempo e fila
--            de priorização com soma acumulada (window function).
-- Insight  : de R$ 11,14 mi em pedidos, só R$ 1,86 mi (16,7%) viraram
--            receita entregue. R$ 5,81 mi já foram pagos e não entregues
--            (52,1%) e R$ 372,6 mil estão retidos em pedidos cancelados.
--            Do caixa recebido (R$ 8,04 mi), só 23,1% corresponde a pedido
--            entregue. 69,2% do dinheiro pago e não entregue foi pago há mais
--            de 120 dias. 28 pedidos (10%) concentram 23,7% desse valor.
-- Premissa : prazo de 120 dias é uma referência de mercado para contestação
--            de pagamentos no cartão; deve ser validado com o financeiro.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 7A | Mapa financeiro: 7 classes, mutuamente exclusivas, com total reconciliado
--      A ordem dos WHEN importa: o primeiro que for verdadeiro vale.
-- ---------------------------------------------------------------------
WITH classificado AS (
    SELECT
        valor_total,
        CASE
            WHEN grupo_status = 'Concluído'    AND status_pagamento = 'aprovado'  THEN '1. Receita realizada (entregue e pago)'
            WHEN grupo_status = 'Em andamento' AND status_pagamento = 'aprovado'  THEN '2. Dívida de entrega (pago, não entregue)'
            WHEN grupo_status = 'Cancelado'    AND status_pagamento = 'aprovado'  THEN '3. Reembolso devido (cancelado, pago)'
            WHEN grupo_status = 'Cancelado'    AND status_pagamento = 'estornado' THEN '4. Já devolvido (cancelado e estornado)'
            WHEN grupo_status = 'Cancelado'                                       THEN '5. Nunca cobrado (cancelado)'
            WHEN grupo_status = 'Em andamento' AND status_pagamento = 'pendente'  THEN '6. A cobrar (em andamento, pagamento pendente)'
            ELSE                                                                       '7. Pedido zumbi (em andamento, recusado/estornado)'
        END AS classe,
        (status_pagamento = 'aprovado') AS dinheiro_em_caixa
    FROM analytics.vw_pedidos_logistica
)
SELECT
    COALESCE(classe, 'TOTAL')                                              AS classe,
    CASE WHEN GROUPING(classe) = 1 THEN NULL
         WHEN dinheiro_em_caixa    THEN 'Sim'
         ELSE                           'Não' END                          AS dinheiro_em_caixa,
    COUNT(*)                                                               AS pedidos,
    ROUND(SUM(valor_total), 2)                                             AS valor_total,
    ROUND(100.0 * SUM(valor_total)
          / (SELECT SUM(valor_total) FROM analytics.vw_pedidos_logistica), 1) AS pct_do_valor
FROM classificado
GROUP BY ROLLUP ((classe, dinheiro_em_caixa))
ORDER BY GROUPING(classe), classe;

-- ---------------------------------------------------------------------
-- 7B | Visão de caixa: do dinheiro efetivamente recebido, quanto virou entrega?
-- ---------------------------------------------------------------------
SELECT
    grupo_status                                                           AS desfecho_do_pedido,
    COUNT(*)                                                               AS pedidos,
    ROUND(SUM(valor_total), 2)                                             AS caixa_recebido,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1)     AS pct_do_caixa
FROM analytics.vw_pedidos_logistica
WHERE status_pagamento = 'aprovado'
GROUP BY grupo_status
ORDER BY caixa_recebido DESC;

-- ---------------------------------------------------------------------
-- 7C | Idade do dinheiro pago e não entregue, com a parcela em cartão
-- ---------------------------------------------------------------------
SELECT
    CASE WHEN (prm.data_referencia - v.data_pagamento::date) <= 30  THEN '1) até 30 dias'
         WHEN (prm.data_referencia - v.data_pagamento::date) <= 90  THEN '2) 31 a 90 dias'
         WHEN (prm.data_referencia - v.data_pagamento::date) <= 120 THEN '3) 91 a 120 dias'
         WHEN (prm.data_referencia - v.data_pagamento::date) <= 180 THEN '4) 121 a 180 dias'
         ELSE                                                            '5) mais de 180 dias' END AS tempo_desde_o_pagamento,
    COUNT(*)                                                               AS pedidos,
    ROUND(SUM(v.valor_total), 2)                                           AS valor_pago_nao_entregue,
    ROUND(100.0 * SUM(v.valor_total) / SUM(SUM(v.valor_total)) OVER (), 1) AS pct_do_valor,
    ROUND(SUM(v.valor_total) FILTER (
          WHERE v.metodo_pagamento IN ('cartao_credito', 'cartao_debito')), 2) AS valor_em_cartao
FROM analytics.vw_pedidos_logistica v
CROSS JOIN analytics.vw_parametros prm
WHERE v.status_pagamento = 'aprovado'
  AND v.flag_em_andamento
GROUP BY 1
ORDER BY 1;

-- ---------------------------------------------------------------------
-- 7D | Fila de priorização: os 28 maiores pedidos pagos e não entregues
--      (10% dos 277 pedidos). Critério: valor do pedido.
--      Alternativa: ORDER BY valor_total * dias_desde_pagamento DESC (R$ x dia).
-- ---------------------------------------------------------------------
WITH base AS (
    SELECT
        v.pedido_id, v.estado, v.status, v.metodo_pagamento, v.valor_total,
        (prm.data_referencia - v.data_pagamento::date) AS dias_desde_pagamento
    FROM analytics.vw_pedidos_logistica v
    CROSS JOIN analytics.vw_parametros prm
    WHERE v.status_pagamento = 'aprovado'
      AND v.flag_em_andamento
)
SELECT
    ROW_NUMBER() OVER (ORDER BY valor_total DESC, pedido_id)               AS prioridade,
    pedido_id, estado, status, metodo_pagamento, valor_total, dias_desde_pagamento,
    ROUND(100.0 * SUM(valor_total) OVER (ORDER BY valor_total DESC, pedido_id)
          / SUM(valor_total) OVER (), 1)                                   AS pct_acumulado
FROM base
ORDER BY prioridade
LIMIT 28;
