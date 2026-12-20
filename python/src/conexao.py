"""Conexão com o PostgreSQL e leitura de consultas SQL em DataFrames.

As credenciais vêm do arquivo .env (na raiz do projeto), nunca do código.
"""
from __future__ import annotations

import os
from pathlib import Path

import pandas as pd
from dotenv import load_dotenv
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL, Engine

# Este arquivo está em <raiz>/python/src/conexao.py; a raiz está 2 níveis acima.
RAIZ_PROJETO = Path(__file__).resolve().parents[2]
load_dotenv(RAIZ_PROJETO / ".env")


def _variavel(nome: str) -> str:
    """Lê uma variável de ambiente obrigatória, com mensagem de erro clara."""
    valor = os.getenv(nome)
    if not valor:
        raise EnvironmentError(
            f"Variável '{nome}' não encontrada. "
            f"Confira o arquivo .env em: {RAIZ_PROJETO / '.env'}"
        )
    return valor


def get_engine() -> Engine:
    """Cria o 'engine' do SQLAlchemy, o objeto que gerencia a conexão com o banco."""
    url = URL.create(
        drivername="postgresql+psycopg2",
        username=_variavel("DB_USER"),
        password=_variavel("DB_PASSWORD"),  # URL.create trata caracteres especiais
        host=_variavel("DB_HOST"),
        port=int(_variavel("DB_PORT")),
        database=_variavel("DB_NAME"),
    )
    # client_encoding='utf8' garante acentos corretos mesmo se o banco ou o
    # sistema (comum no Windows) usarem outra codificação.
    return create_engine(
        url,
        pool_pre_ping=True,
        connect_args={"client_encoding": "utf8"},
    )


def consultar(sql: str, engine: Engine | None = None, params: dict | None = None) -> pd.DataFrame:
    """Executa uma consulta SQL e devolve o resultado como DataFrame."""
    engine = engine or get_engine()
    with engine.connect() as conexao:
        return pd.read_sql_query(text(sql), conexao, params=params)