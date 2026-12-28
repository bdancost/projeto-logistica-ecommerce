"""Análise de sobrevivência (Kaplan-Meier) aplicada ao tempo até a entrega do pedido."""
from __future__ import annotations

import numpy as np
import pandas as pd


def preparar_base(df: pd.DataFrame, data_referencia: pd.Timestamp) -> pd.DataFrame:
    """Monta os dados de sobrevivência: um evento (entrega) e uma duração por pedido.

    - Cancelados ficam fora (não há data de cancelamento).
    - As entregas com data posterior à extração são tratadas como censuradas.
    - Pedidos ainda abertos são censurados: a duração é a idade na data de referência.
    """
    base = df[~df["flag_cancelado"]].copy()
    base["evento"] = (base["flag_entregue"] & ~base["flag_entrega_futura"]).astype(int)
    base["duracao"] = np.where(
        base["evento"] == 1,
        base["prazo_real_dias"],
        (data_referencia - base["data_pedido_dia"]).dt.days,
    ).astype(int)
    return base


def kaplan_meier(duracao, evento) -> pd.DataFrame:
    """Estimador de Kaplan-Meier com intervalo de confiança de 95% (Greenwood)."""
    d = pd.DataFrame({"t": np.asarray(duracao), "e": np.asarray(evento)})
    t = d.groupby("t").agg(saidas=("e", "size"), eventos=("e", "sum"))
    t["censurados"] = t["saidas"] - t["eventos"]
    t["em_risco"] = len(d) - t["saidas"].cumsum().shift(fill_value=0)
    t["s"] = (1 - t["eventos"] / t["em_risco"]).cumprod()

    termo = t["eventos"] / (t["em_risco"] * (t["em_risco"] - t["eventos"]).replace(0, np.nan))
    erro = t["s"] * np.sqrt(termo.fillna(0).cumsum())
    t["ic_baixo"] = (t["s"] - 1.96 * erro).clip(0, 1)
    t["ic_alto"] = (t["s"] + 1.96 * erro).clip(0, 1)
    return t


def curva_diaria(km: pd.DataFrame) -> pd.DataFrame:
    """Expande a curva (uma escada) para uma linha por dia, de 0 até o último dia observado.

    Gráficos de linha precisam de pontos em todos os dias: nos dias sem entrega,
    vale o valor do último degrau.
    """
    dias = pd.RangeIndex(0, int(km.index.max()) + 1, name="dia")
    curva = (
        km[["s", "ic_baixo", "ic_alto"]]
        .reindex(km.index.union(dias))
        .sort_index()
        .ffill()
        .reindex(dias)
        .fillna(1.0)  # antes do primeiro degrau, ninguém foi entregue ainda
    )
    return pd.DataFrame({
        "dia": dias,
        "prob_entrega_acumulada": 1 - curva["s"],
        "ic95_baixo": 1 - curva["ic_alto"],
        "ic95_alto": 1 - curva["ic_baixo"],
    }).round(4).reset_index(drop=True)