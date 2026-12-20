"""Funções de carga e tipagem dos dados analíticos (schema analytics)."""
from __future__ import annotations

import pandas as pd
from sqlalchemy.engine import Engine

from .conexao import consultar

COLUNAS_DATA = [
    "data_pedido",
    "data_pedido_dia",
    "mes_pedido",
    "data_entrega_prevista",
    "data_entrega_realizada",
    "data_pagamento",
]


def carregar_pedidos(engine: Engine | None = None) -> pd.DataFrame:
    """Carrega analytics.vw_pedidos_logistica (1 linha por pedido) já tipada."""
    df = consultar("SELECT * FROM analytics.vw_pedidos_logistica ORDER BY pedido_id", engine)

    # Datas: o driver devolve objetos 'date'; convertemos para datetime64.
    for coluna in COLUNAS_DATA:
        df[coluna] = pd.to_datetime(df[coluna])

    # Flags: 'boolean' (com B minúsculo e N maiúsculo no nome do tipo) aceita nulos,
    # diferente do 'bool' comum. Ex.: flag_atrasado é nulo para pedidos não entregues.
    for coluna in [c for c in df.columns if c.startswith("flag_")]:
        df[coluna] = df[coluna].astype("boolean")

    return df