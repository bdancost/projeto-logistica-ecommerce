-- =====================================================================
-- 01 | AUDITORIA DE QUALIDADE DE DADOS
-- Projeto : Análise de Operações Logísticas (E-commerce)
-- Objetivo: medir inconsistências no dado bruto (schema public) ANTES de
--           qualquer transformação. O dado bruto nunca é alterado.
-- Resultado esperado: 9 checks com 0 ocorrências; check 03 = 4; 06 = 87;
--           12 = 17; 13 = 50; 14 = 35 (informativo).
-- =====================================================================
WITH itens AS (
    SELECT pedido_id, SUM(quantidade * preco_unitario) AS soma_itens
    FROM itens_pedido
    GROUP BY pedido_id
)
SELECT '01' AS id,
       'Pedidos "entregue" sem data_entrega_realizada' AS verificacao,
       COUNT(*) AS qtd
FROM pedidos
WHERE status = 'entregue' AND data_entrega_realizada IS NULL

UNION ALL
SELECT '02', 'Pedidos NÃO entregues com data_entrega_realizada preenchida', COUNT(*)
FROM pedidos
WHERE status <> 'entregue' AND data_entrega_realizada IS NOT NULL

UNION ALL
SELECT '03', 'Entrega realizada após a data de extração (31/01/2026)', COUNT(*)
FROM pedidos
WHERE data_entrega_realizada > DATE '2026-01-31'

UNION ALL
SELECT '04', 'Entrega realizada ANTES da data do pedido', COUNT(*)
FROM pedidos
WHERE data_entrega_realizada < data_pedido::date

UNION ALL
SELECT '05', 'Prazo previsto igual ou anterior à data do pedido', COUNT(*)
FROM pedidos
WHERE data_entrega_prevista <= data_pedido::date

UNION ALL
SELECT '06', 'Pedido feito ANTES do cadastro do cliente', COUNT(*)
FROM pedidos p
JOIN clientes c ON c.cliente_id = p.cliente_id
WHERE p.data_pedido < c.data_cadastro

UNION ALL
SELECT '07', 'valor_total diverge de (itens + frete - desconto)', COUNT(*)
FROM pedidos p
JOIN itens i ON i.pedido_id = p.pedido_id
WHERE ABS(p.valor_total - (i.soma_itens + p.frete - p.desconto)) > 0.01

UNION ALL
SELECT '08', 'Valor do pagamento diverge do valor_total do pedido', COUNT(*)
FROM pagamentos pg
JOIN pedidos p ON p.pedido_id = pg.pedido_id
WHERE ABS(pg.valor - p.valor_total) > 0.01

UNION ALL
SELECT '09', 'preco_unitario do item diverge do preço do catálogo', COUNT(*)
FROM itens_pedido i
JOIN produtos pr ON pr.produto_id = i.produto_id
WHERE ABS(i.preco_unitario - pr.preco) > 0.01

UNION ALL
SELECT '10', 'Pedidos sem nenhum item', COUNT(*)
FROM pedidos p
WHERE NOT EXISTS (SELECT 1 FROM itens_pedido i WHERE i.pedido_id = p.pedido_id)

UNION ALL
SELECT '11', 'Pedidos sem pagamento', COUNT(*)
FROM pedidos p
WHERE NOT EXISTS (SELECT 1 FROM pagamentos pg WHERE pg.pedido_id = p.pedido_id)

UNION ALL
SELECT '12', 'Pedidos cancelados com pagamento APROVADO', COUNT(*)
FROM pedidos p
JOIN pagamentos pg ON pg.pedido_id = p.pedido_id
WHERE p.status = 'cancelado' AND pg.status = 'aprovado'

UNION ALL
SELECT '13', 'Pagamentos "pendente" com data_pagamento preenchida', COUNT(*)
FROM pagamentos
WHERE status = 'pendente' AND data_pagamento IS NOT NULL

UNION ALL
SELECT '14', 'Pedidos de clientes marcados como inativos', COUNT(*)
FROM pedidos p
JOIN clientes c ON c.cliente_id = p.cliente_id
WHERE c.ativo = FALSE

ORDER BY id;
