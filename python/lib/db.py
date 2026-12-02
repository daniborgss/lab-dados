"""Conexão com o Postgres e carga de DataFrames.

REGRA QUE VALE MAIS QUE O CÓDIGO: nenhuma credencial aparece aqui.
A senha vem de variável de ambiente, sempre. Credencial em código-fonte vai
para o Git e fica no histórico para sempre — mesmo que você apague depois.
"""

from __future__ import annotations

import logging
import os
from pathlib import Path

import pandas as pd
from sqlalchemy import create_engine, text
from sqlalchemy.engine import Engine

log = logging.getLogger(__name__)

RAIZ = Path(__file__).resolve().parents[2]


def _url_do_env_file() -> str | None:
    """Monta a URL a partir do .env do projeto (para rodar fora do container)."""
    env = RAIZ / ".env"
    if not env.exists():
        return None

    valores: dict[str, str] = {}
    for linha in env.read_text(encoding="utf-8").splitlines():
        linha = linha.strip()
        if not linha or linha.startswith("#") or "=" not in linha:
            continue
        chave, _, valor = linha.partition("=")
        valores[chave.strip()] = valor.strip()

    usuario = valores.get("POSTGRES_USER")
    senha = valores.get("POSTGRES_PASSWORD")
    banco = valores.get("POSTGRES_DB")
    if not (usuario and senha and banco):
        return None

    # Fora do container o Postgres está em localhost (porta publicada)
    return f"postgresql+psycopg2://{usuario}:{senha}@localhost:5432/{banco}"


def conectar() -> Engine:
    """Devolve um Engine do SQLAlchemy.

    Ordem de resolução:
      1. DATABASE_URL do ambiente (é o que o container do Jupyter já define)
      2. .env do projeto, apontando para localhost
    """
    url = os.environ.get("DATABASE_URL") or _url_do_env_file()
    if not url:
        raise RuntimeError(
            "não achei como conectar. Defina DATABASE_URL ou crie o .env do projeto."
        )
    return create_engine(url, pool_pre_ping=True)


def gravar(
    df: pd.DataFrame,
    tabela: str,
    schema: str = "raw",
    engine: Engine | None = None,
) -> int:
    """Grava um DataFrame numa tabela, substituindo o conteúdo anterior.

    `if_exists="replace"` torna a carga IDEMPOTENTE: rodar duas vezes deixa o
    mesmo resultado. É a mesma disciplina do `DROP TABLE IF EXISTS` no SQL.

    A alternativa `append` acumularia duplicatas a cada execução — o bug mais
    comum de pipeline caseiro, e dos mais difíceis de perceber, porque o
    script continua "funcionando".
    """
    if df.empty:
        raise ValueError(f"DataFrame vazio para {schema}.{tabela} — extração falhou?")

    engine = engine or conectar()
    with engine.begin() as conexao:
        conexao.execute(text(f"CREATE SCHEMA IF NOT EXISTS {schema}"))

    df.to_sql(tabela, engine, schema=schema, if_exists="replace", index=False)
    log.info("gravado: %s.%s (%d linhas, %d colunas)", schema, tabela, *df.shape)
    return len(df)


def contar(tabela: str, schema: str = "raw", engine: Engine | None = None) -> int:
    """Conta linhas de uma tabela. Útil para conferir a carga."""
    engine = engine or conectar()
    with engine.connect() as conexao:
        return conexao.execute(text(f"SELECT count(*) FROM {schema}.{tabela}")).scalar_one()
