-- =====================================================================
-- 02 | CAMADA ANALÍTICA (schema analytics)
-- Projeto : Análise de Operações Logísticas - E-commerce
-- Objetivo: expor uma visão limpa e padronizada, 1 linha por pedido,
--           com métricas logísticas e flags de qualidade de dados.
-- Princípio: o dado bruto (schema public) NUNCA é alterado.
-- Idempotente: pode ser executado várias vezes sem efeitos colaterais.
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS analytics;

-- ---------------------------------------------------------------------
-- 1) PARÂMETROS: fonte única da data de referência do projeto.
--    O script de origem foi gerado em 31/01/2026; qualquer cálculo de
--    "hoje" (aging, prazo vencido) usa esta data, e não CURRENT_DATE,
--    para que os resultados sejam reproduzíveis.
-- ---------------------------------------------------------------------
-- CASCADE: remove também views dependentes (ex.: vw_alocacao_estoque, criada no script 10).
-- Após reexecutar este script, reexecute os scripts que criam views dependentes.
DROP VIEW IF EXISTS analytics.vw_pedidos_logistica CASCADE;
DROP VIEW IF EXISTS analytics.vw_parametros;

CREATE VIEW analytics.vw_parametros AS
SELECT DATE '2026-01-31' AS data_referencia;

-- ---------------------------------------------------------------------
-- 2) VIEW MESTRE: 1 linha por pedido
-- ---------------------------------------------------------------------
CREATE VIEW analytics.vw_pedidos_logistica AS
WITH itens AS (
    SELECT
        pedido_id,
        COUNT(*)                          AS qtd_linhas,
        SUM(quantidade)                   AS qtd_unidades,
        SUM(quantidade * preco_unitario)  AS valor_itens
    FROM public.itens_pedido
    GROUP BY pedido_id
),
base AS (
    SELECT
        p.pedido_id,
        p.cliente_id,
        p.status,
        p.data_pedido,
        p.data_pedido::date                AS data_pedido_dia,
        p.data_entrega_prevista,
        p.data_entrega_realizada,
        p.valor_total,
        p.frete,
        p.desconto,
        i.qtd_linhas,
        i.qtd_unidades,
        i.valor_itens,
        c.cidade,
        c.estado,
        CASE
            WHEN c.estado IN ('AC','AP','AM','PA','RO','RR','TO')                          THEN 'Norte'
            WHEN c.estado IN ('AL','BA','CE','MA','PB','PE','PI','RN','SE')                THEN 'Nordeste'
            WHEN c.estado IN ('DF','GO','MT','MS')                                         THEN 'Centro-Oeste'
            WHEN c.estado IN ('ES','MG','RJ','SP')                                         THEN 'Sudeste'
            WHEN c.estado IN ('PR','RS','SC')                                              THEN 'Sul'
            ELSE 'Não mapeado'
        END                                AS regiao,
        c.ativo                            AS cliente_ativo,
        c.data_cadastro                    AS cliente_data_cadastro,
        pg.metodo                          AS metodo_pagamento,
        pg.status                          AS status_pagamento,
        pg.data_pagamento,
        prm.data_referencia
    FROM public.pedidos p
    JOIN       public.clientes   c   ON c.cliente_id = p.cliente_id
    LEFT JOIN  itens             i   ON i.pedido_id  = p.pedido_id
    LEFT JOIN  public.pagamentos pg  ON pg.pedido_id = p.pedido_id
    CROSS JOIN analytics.vw_parametros prm
)
SELECT
    -- identificação
    pedido_id,
    cliente_id,
    data_pedido,
    data_pedido_dia,
    DATE_TRUNC('month', data_pedido)::date                              AS mes_pedido,

    -- localização
    cidade,
    estado,
    regiao,

    -- status
    status,
    CASE
        WHEN status = 'entregue'  THEN 'Concluído'
        WHEN status = 'cancelado' THEN 'Cancelado'
        ELSE                           'Em andamento'
    END                                                                 AS grupo_status,

    -- financeiro
    valor_itens,
    frete,
    desconto,
    valor_total,
    ROUND(frete / NULLIF(valor_total, 0) * 100, 4)                      AS frete_pct_valor,
    qtd_linhas,
    qtd_unidades,

    -- pagamento
    metodo_pagamento,
    status_pagamento,
    data_pagamento,

    -- prazos
    data_entrega_prevista,
    data_entrega_realizada,
    (data_entrega_prevista  - data_pedido_dia)                          AS prazo_prometido_dias,
    (data_entrega_realizada - data_pedido_dia)                          AS prazo_real_dias,
    (data_entrega_realizada - data_entrega_prevista)                    AS dias_atraso,   -- >0 atrasou, <=0 no prazo

    -- aging dos pedidos em andamento (referência: vw_parametros)
    CASE WHEN status NOT IN ('entregue','cancelado')
         THEN (data_referencia - data_pedido_dia) END                   AS idade_dias_em_aberto,
    CASE WHEN status NOT IN ('entregue','cancelado')
          AND data_entrega_prevista < data_referencia
         THEN (data_referencia - data_entrega_prevista) END             AS dias_prazo_vencido,

    -- flags de negócio
    (status = 'entregue')                                               AS flag_entregue,
    (status = 'cancelado')                                              AS flag_cancelado,
    (status NOT IN ('entregue','cancelado'))                            AS flag_em_andamento,
    CASE WHEN status = 'entregue'
         THEN data_entrega_realizada > data_entrega_prevista END        AS flag_atrasado,
    (status NOT IN ('entregue','cancelado')
        AND data_entrega_prevista < data_referencia)                    AS flag_prazo_vencido_em_aberto,

    -- flags de qualidade de dados (ver 01_auditoria_qualidade_dados.sql)
    COALESCE(data_entrega_realizada > data_referencia, FALSE)           AS flag_entrega_futura,         -- check 03
    (data_pedido < cliente_data_cadastro)                               AS flag_pedido_pre_cadastro,    -- check 06
    (status = 'cancelado' AND status_pagamento = 'aprovado')            AS flag_cancelado_pago,         -- check 12
    (status_pagamento = 'pendente' AND data_pagamento IS NOT NULL)      AS flag_pagamento_inconsistente,-- check 13
    (NOT cliente_ativo)                                                 AS flag_cliente_inativo         -- check 14 (informativo)
FROM base;

COMMENT ON VIEW analytics.vw_pedidos_logistica IS
'Visão mestre de logística: 1 linha por pedido, com prazos, aging, região, pagamento e flags de qualidade.';
