"""Exportação das tabelas para o dashboard (Google Sheets e Looker Studio).

Gera um CSV por tabela da camada de BI (schema bi) e a curva de Kaplan-Meier,
que é calculada em Python e não existe no banco.

Uso, a partir da pasta python/ do projeto:
    python -m src.exportacao
"""
from __future__ import annotations

from pathlib import Path

import pandas as pd

from .conexao import RAIZ_PROJETO, consultar, get_engine
from .dados import carregar_pedidos
from .sobrevivencia import curva_diaria, kaplan_meier, preparar_base

PASTA_SAIDA = RAIZ_PROJETO / "data" / "processed"

# Tabela -> coluna de ordenação (garante a mesma ordem de linhas a cada execução).
TABELAS_BI = {
    "fato_pedidos": "pedido_id",
    "fluxo_mensal": "mes",
    "fila_prioridade": "prioridade",
    "estoque_cobertura": "produto_id",
    "kpis_executivos": None,
}

# Contagens validadas no SQL. Se divergirem, a exportação é interrompida.
LINHAS_ESPERADAS = {
    "fato_pedidos": 517,
    "fluxo_mensal": 12,
    "fila_prioridade": 277,
    "estoque_cobertura": 50,
    "kpis_executivos": 1,
    "curva_kaplan_meier": 364,
}


def _gravar(df: pd.DataFrame, tabela: str, pasta_saida: Path) -> dict:
    """Confere o número de linhas, grava o CSV e devolve uma linha de resumo."""
    if len(df) != LINHAS_ESPERADAS[tabela]:
        raise ValueError(f"{tabela}: {len(df)} linhas, mas eram esperadas {LINHAS_ESPERADAS[tabela]}.")

    # convert_dtypes evita inteiros gravados como '3.0' quando a coluna tem nulos.
    df = df.convert_dtypes()
    arquivo = pasta_saida / f"{tabela}.csv"
    df.to_csv(arquivo, index=False, encoding="utf-8")
    return {
        "tabela": tabela,
        "linhas": len(df),
        "colunas": df.shape[1],
        "arquivo": str(arquivo.relative_to(RAIZ_PROJETO)),
    }


def exportar_tabelas_bi(pasta_saida: Path = PASTA_SAIDA) -> pd.DataFrame:
    """Lê cada tabela do schema bi e grava um CSV por tabela."""
    pasta_saida.mkdir(parents=True, exist_ok=True)
    engine = get_engine()
    resumo = []

    for tabela, coluna_ordem in TABELAS_BI.items():
        # Os nomes vêm das constantes acima (nunca de entrada externa), então o f-string é seguro.
        sql = f"SELECT * FROM bi.{tabela}"
        if coluna_ordem:
            sql += f" ORDER BY {coluna_ordem}"
        resumo.append(_gravar(consultar(sql, engine), tabela, pasta_saida))

    return pd.DataFrame(resumo)


def exportar_curva_kaplan_meier(pasta_saida: Path = PASTA_SAIDA) -> pd.DataFrame:
    """Calcula a curva de Kaplan-Meier do tempo até a entrega e grava uma linha por dia."""
    pasta_saida.mkdir(parents=True, exist_ok=True)
    engine = get_engine()

    df = carregar_pedidos(engine)
    data_referencia = pd.Timestamp(
        consultar("SELECT data_referencia FROM analytics.vw_parametros", engine).iloc[0, 0]
    )

    base = preparar_base(df, data_referencia)
    if len(base) != 436 or base["evento"].sum() != 84:
        raise ValueError("Base de sobrevivência diverge do esperado (436 pedidos, 84 entregas).")

    curva = curva_diaria(kaplan_meier(base["duracao"], base["evento"]))

    # Conferência com o resultado validado no notebook 04: 20,0% entregues a partir do dia 20.
    if round(curva.loc[curva["dia"] == 20, "prob_entrega_acumulada"].iloc[0] * 100, 1) != 20.0:
        raise ValueError("A curva diverge do resultado validado (20,0% no dia 20).")

    return pd.DataFrame([_gravar(curva, "curva_kaplan_meier", pasta_saida)])


if __name__ == "__main__":
    resumo = pd.concat([exportar_tabelas_bi(), exportar_curva_kaplan_meier()], ignore_index=True)
    print(resumo.to_string(index=False))