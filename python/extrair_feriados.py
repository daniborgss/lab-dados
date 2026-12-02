#!/usr/bin/env python3
"""Extrai os feriados nacionais da BrasilAPI, para o período do dataset Olist.

Fonte: https://brasilapi.com.br/api/feriados/v1/{ano}
Destino: raw.ext_feriados

PARA QUE ISTO SERVE NA ANÁLISE
`dim_tempo` ganha a coluna `is_feriado`, e aí você consegue responder
perguntas que não dá para responder sem essa informação externa:

  - Feriado derruba ou aumenta o volume de pedidos?
  - O prazo de entrega piora em semanas com feriado?
  - A queda de dezembro é sazonalidade ou efeito de calendário?

É este o ponto de enriquecer dado interno com fonte externa: responder
perguntas que os dados da empresa, sozinhos, não alcançam.
"""

from __future__ import annotations

import logging
import sys

import pandas as pd

from lib import db, http

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
log = logging.getLogger(__name__)

URL = "https://brasilapi.com.br/api/feriados/v1/{ano}"
# Período coberto pelo dataset Olist, com uma folga de um ano de cada lado
ANOS = range(2016, 2020)


def extrair(anos=ANOS) -> pd.DataFrame:
    """Busca os feriados de vários anos e empilha num só DataFrame."""
    partes: list[pd.DataFrame] = []

    for ano in anos:
        dados = http.buscar_json(URL.format(ano=ano))
        if not dados:
            log.warning("ano %d voltou vazio — pulando", ano)
            continue
        parte = pd.DataFrame(dados)
        parte["ano"] = ano
        partes.append(parte)
        log.info("ano %d: %d feriados", ano, len(parte))

    if not partes:
        raise RuntimeError("nenhum ano retornou dados")

    df = pd.concat(partes, ignore_index=True)
    df = df.rename(columns={"date": "data", "name": "nome", "type": "tipo"})
    df["data"] = pd.to_datetime(df["data"]).dt.date
    df = df[["data", "ano", "nome", "tipo"]]

    validar(df)
    return df


def validar(df: pd.DataFrame) -> None:
    """Invariantes: o Brasil tem entre 8 e 15 feriados nacionais por ano.

    ATENÇÃO AO GRAIN: a chave é (data, nome), NÃO data.

    Dois feriados diferentes podem cair no mesmo dia — em 2019, Tiradentes e
    a Páscoa foram ambos em 21 de abril. A primeira versão desta função
    validava unicidade só por data e quebrou na primeira execução.

    A validação estava certa em disparar; a PREMISSA é que estava errada.
    É assim que se descobre que o mundo real é mais bagunçado do que a gente
    supõe — e é exatamente para isso que serve validar na fronteira.

    Consequência para quem consome: nunca faça JOIN por data com esta tabela
    sem agregar antes, ou você duplica linhas. O `05_enriquecimento.sql`
    agrega com string_agg justamente por causa disso.
    """
    if df.duplicated(subset=["data", "nome"]).any():
        dups = df[df.duplicated(subset=["data", "nome"], keep=False)]
        raise ValueError(f"feriado repetido (mesma data E mesmo nome):\n{dups}")

    por_ano = df.groupby("ano").size()
    fora = por_ano[(por_ano < 8) | (por_ano > 15)]
    if not fora.empty:
        raise ValueError(f"contagem de feriados suspeita:\n{fora}")

    if df[["data", "nome"]].isna().any().any():
        raise ValueError("data ou nome nulo")


def main() -> int:
    df = extrair()
    n = db.gravar(df, "ext_feriados", schema="raw")
    log.info("pronto: %d feriados em raw.ext_feriados", n)
    print(df.head(3).to_string(index=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
