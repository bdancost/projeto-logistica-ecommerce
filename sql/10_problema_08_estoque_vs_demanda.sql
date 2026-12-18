-- =====================================================================
-- 10 | PROBLEMA 8: ESTOQUE vs. DEMANDA EM ABERTO
-- Pergunta : se destravássemos o backlog hoje, haveria produto para entregar?
-- Fontes   : analytics.vw_pedidos_logistica, public.itens_pedido,
--            public.produtos, public.categorias
-- Método   : cenários de demanda, cobertura (estoque / demanda) e alocação
--            de estoque em ordem de chegada (FIFO) com soma acumulada.
-- Cria     : analytics.vw_alocacao_estoque (reutilizável no Python e no BI).
-- Insight  : o estoque NÃO é o gargalo. No cenário base (203 pedidos pagos
--            ainda no armazém, 1.742 unidades) o déficit é de 17 unidades em
--            2 produtos; 196 de 203 pedidos (96,6%) são atendíveis com o
--            estoque atual. 66 pedidos (32,5%) contêm produto inativo.
-- Premissas: (1) o campo estoque representa o saldo físico na data de
--            referência; (2) pedidos já enviados não consomem mais estoque;
--            (3) a prioridade de atendimento é a ordem de chegada do pedido.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 0) VIEW DE ALOCAÇÃO: 1 linha por item de pedido a atender.
--    demanda_acumulada = unidades já "reservadas" para pedidos mais antigos
--    do mesmo produto, incluindo esta linha. Se ela é maior que o estoque,
--    o item não é coberto.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW analytics.vw_alocacao_estoque AS
SELECT
    v.pedido_id,
    v.data_pedido,
    v.status,
    v.valor_total,
    i.produto_id,
    i.quantidade,
    i.preco_unitario,
    p.estoque,
    p.ativo AS produto_ativo,
    SUM(i.quantidade) OVER (PARTITION BY i.produto_id
                            ORDER BY v.data_pedido, v.pedido_id)       AS demanda_acumulada,
    (SUM(i.quantidade) OVER (PARTITION BY i.produto_id
                             ORDER BY v.data_pedido, v.pedido_id)
        <= p.estoque)                                                  AS coberto_por_estoque
FROM analytics.vw_pedidos_logistica v
JOIN public.itens_pedido i ON i.pedido_id  = v.pedido_id
JOIN public.produtos     p ON p.produto_id = i.produto_id
WHERE v.status_pagamento = 'aprovado'
  AND v.status IN ('pendente', 'confirmado', 'em_separacao');

-- ---------------------------------------------------------------------
-- 8A | Três cenários de demanda contra o estoque atual
-- ---------------------------------------------------------------------
WITH itens_abertos AS (
    SELECT v.pedido_id, v.status, v.status_pagamento, i.produto_id, i.quantidade
    FROM analytics.vw_pedidos_logistica v
    JOIN public.itens_pedido i ON i.pedido_id = v.pedido_id
    WHERE v.flag_em_andamento
),
cenarios AS (
    SELECT '1. Base: pagos e ainda no armazém' AS cenario, produto_id, pedido_id, quantidade
    FROM itens_abertos
    WHERE status_pagamento = 'aprovado' AND status IN ('pendente', 'confirmado', 'em_separacao')
    UNION ALL
    SELECT '2. Todos os pagos (inclui já enviados)', produto_id, pedido_id, quantidade
    FROM itens_abertos
    WHERE status_pagamento = 'aprovado'
    UNION ALL
    SELECT '3. Pior caso: todos em andamento', produto_id, pedido_id, quantidade
    FROM itens_abertos
),
pedidos_por_cenario AS (
    SELECT cenario, COUNT(DISTINCT pedido_id) AS pedidos
    FROM cenarios
    GROUP BY cenario
),
por_produto AS (
    SELECT cenario, produto_id, SUM(quantidade) AS demanda
    FROM cenarios
    GROUP BY cenario, produto_id
)
SELECT
    pp.cenario,
    pc.pedidos,
    SUM(pp.demanda)                                                        AS unidades_demandadas,
    SUM(p.estoque)                                                         AS estoque_total,
    ROUND(SUM(p.estoque)::numeric / SUM(pp.demanda), 1)                    AS cobertura_geral_x,
    COUNT(*) FILTER (WHERE pp.demanda > p.estoque)                         AS produtos_em_deficit,
    SUM(GREATEST(pp.demanda - p.estoque, 0))                               AS deficit_unidades,
    ROUND(100.0 * SUM(GREATEST(pp.demanda - p.estoque, 0))
          / SUM(pp.demanda), 2)                                            AS deficit_pct_da_demanda
FROM por_produto pp
JOIN public.produtos p          ON p.produto_id = pp.produto_id
JOIN pedidos_por_cenario pc     ON pc.cenario   = pp.cenario
GROUP BY pp.cenario, pc.pedidos
ORDER BY pp.cenario;

-- ---------------------------------------------------------------------
-- 8B | Produtos mais pressionados no cenário base (menor cobertura)
-- ---------------------------------------------------------------------
SELECT
    p.produto_id,
    p.nome,
    c.nome                                                                 AS categoria,
    p.estoque,
    SUM(a.quantidade)                                                      AS demanda,
    COUNT(DISTINCT a.pedido_id)                                            AS pedidos,
    ROUND(p.estoque::numeric / SUM(a.quantidade), 2)                       AS cobertura_x,
    GREATEST(SUM(a.quantidade) - p.estoque, 0)                             AS deficit_unidades,
    p.ativo
FROM analytics.vw_alocacao_estoque a
JOIN public.produtos   p ON p.produto_id   = a.produto_id
JOIN public.categorias c ON c.categoria_id = p.categoria_id
GROUP BY p.produto_id, p.nome, c.nome, p.estoque, p.ativo
ORDER BY cobertura_x
LIMIT 10;

-- ---------------------------------------------------------------------
-- 8C | Pedidos atendíveis x bloqueados por falta de estoque (ordem de chegada)
--      Um pedido só é atendível se TODOS os seus itens estão cobertos.
-- ---------------------------------------------------------------------
WITH pedidos AS (
    SELECT
        pedido_id,
        MAX(valor_total)               AS valor_total,
        BOOL_AND(coberto_por_estoque)  AS atendivel
    FROM analytics.vw_alocacao_estoque
    GROUP BY pedido_id
)
SELECT
    CASE WHEN atendivel THEN 'Atendível com o estoque atual'
         ELSE                'Bloqueado por falta de estoque' END           AS situacao,
    COUNT(*)                                                               AS pedidos,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1)                     AS pct_pedidos,
    ROUND(SUM(valor_total), 2)                                             AS valor_total,
    ROUND(100.0 * SUM(valor_total) / SUM(SUM(valor_total)) OVER (), 1)     AS pct_valor
FROM pedidos
GROUP BY atendivel
ORDER BY atendivel DESC;

-- ---------------------------------------------------------------------
-- 8D | Detalhe dos itens bloqueados (lista de ação para Compras)
-- ---------------------------------------------------------------------
SELECT
    p.produto_id,
    p.nome                         AS produto,
    a.estoque,
    a.pedido_id,
    a.data_pedido::date            AS data_pedido,
    a.status,
    a.quantidade,
    a.demanda_acumulada
FROM analytics.vw_alocacao_estoque a
JOIN public.produtos p ON p.produto_id = a.produto_id
WHERE NOT a.coberto_por_estoque
ORDER BY a.produto_id, a.data_pedido, a.pedido_id;

-- ---------------------------------------------------------------------
-- 8E | Pedidos a atender que contêm produto INATIVO (conflito de catálogo)
--      O total usa ROLLUP; COUNT(DISTINCT) na linha de total conta cada pedido uma vez.
-- ---------------------------------------------------------------------
SELECT
    COALESCE(p.nome, 'TOTAL')                                              AS produto_inativo,
    COUNT(DISTINCT a.pedido_id)                                            AS pedidos,
    SUM(a.quantidade)                                                      AS unidades,
    ROUND(SUM(a.quantidade * a.preco_unitario), 2)                         AS valor_dos_itens
FROM analytics.vw_alocacao_estoque a
JOIN public.produtos p ON p.produto_id = a.produto_id
WHERE NOT a.produto_ativo
GROUP BY ROLLUP (p.nome)
ORDER BY GROUPING(p.nome), valor_dos_itens DESC;
