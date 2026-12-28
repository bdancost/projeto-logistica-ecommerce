"""Exportação das tabelas da camada de BI (schema bi) para arquivos CSV.

Uso, a partir da pasta python/ do projeto:
    python -m src.exportacao
"""
from __future__ import annotations

from pathlib import Path

import pandas as pd

from .conexao import RAIZ_PROJETO, consultar, get_engine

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
}


def exportar_tabelas_bi(pasta_saida: Path = PASTA_SAIDA) -> pd.DataFrame:
    """Lê cada tabela do schema bi, confere o número de linhas e grava um CSV por tabela."""
    pasta_saida.mkdir(parents=True, exist_ok=True)
    engine = get_engine()
    resumo = []

    for tabela, coluna_ordem in TABELAS_BI.items():
        # Os nomes vêm das constantes acima (nunca de entrada externa), então o f-string é seguro.
        sql = f"SELECT * FROM bi.{tabela}"
        if coluna_ordem:
            sql += f" ORDER BY {coluna_ordem}"

        df = consultar(sql, engine)
        if len(df) != LINHAS_ESPERADAS[tabela]:
            raise ValueError(
                f"bi.{tabela}: {len(df)} linhas, mas eram esperadas {LINHAS_ESPERADAS[tabela]}."
            )

        # convert_dtypes evita inteiros gravados como '3.0' quando a coluna tem nulos.
        df = df.convert_dtypes()
        arquivo = pasta_saida / f"{tabela}.csv"
        df.to_csv(arquivo, index=False, encoding="utf-8")

        resumo.append({
            "tabela": tabela,
            "linhas": len(df),
            "colunas": df.shape[1],
            "arquivo": str(arquivo.relative_to(RAIZ_PROJETO)),
        })

    return pd.DataFrame(resumo)


if __name__ == "__main__":
    print(exportar_tabelas_bi().to_string(index=False))