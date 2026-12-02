#!/usr/bin/env python3
"""Extrai as unidades federativas da API do IBGE.

Fonte: https://servicodados.ibge.gov.br/api/v1/localidades/estados
Destino: raw.ext_uf

POR QUE COMEÇAR POR UMA API E NÃO POR SCRAPING
API é contrato. O IBGE se compromete com aquele formato; se mudar, muda com
versão nova. Página HTML não promete nada — o dono troca a estrutura numa
terça-feira e seu scraper morre sem aviso.

A regra é: **procure a API antes de escrever scraper**. Muita gente escreve
300 linhas de BeautifulSoup para dados que estavam num endpoint JSON.
"""

from __future__ import annotations

import logging
import sys

import pandas as pd

from lib import db, http

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
log = logging.getLogger(__name__)

URL = "https://servicodados.ibge.gov.br/api/v1/localidades/estados"


def extrair() -> pd.DataFrame:
    """Busca as UFs e devolve um DataFrame achatado."""
    dados = http.buscar_json(URL)

    if not isinstance(dados, list) or not dados:
        raise ValueError(f"resposta inesperada da API: {type(dados)}")

    # A API aninha a região dentro de cada UF. json_normalize achata isso em
    # colunas 'regiao.sigla', 'regiao.nome' — sem laço manual.
    df = pd.json_normalize(dados)

    df = df.rename(
        columns={
            "id": "uf_id",
            "sigla": "uf",
            "nome": "uf_nome",
            "regiao.sigla": "regiao_sigla",
            "regiao.nome": "regiao_nome",
        }
    )[["uf_id", "uf", "uf_nome", "regiao_sigla", "regiao_nome"]]

    validar(df)
    return df


def validar(df: pd.DataFrame) -> None:
    """Checa invariantes conhecidas ANTES de gravar.

    Validar na fronteira é o hábito mais valioso de quem trabalha com fonte
    externa: você não controla a origem, então não confie nela. Melhor falhar
    ruidosamente na extração do que gravar lixo e descobrir no dashboard.
    """
    if len(df) != 27:
        raise ValueError(f"esperava 27 UFs, vieram {len(df)}")
    if df["uf"].duplicated().any():
        raise ValueError("sigla de UF duplicada")
    if df.isna().any().any():
        raise ValueError(f"valores nulos:\n{df.isna().sum()}")
    if not df["uf"].str.fullmatch(r"[A-Z]{2}").all():
        raise ValueError("sigla fora do formato de 2 letras maiúsculas")


def main() -> int:
    df = extrair()
    n = db.gravar(df, "ext_uf", schema="raw")
    log.info("pronto: %d UFs em raw.ext_uf", n)
    print(df.head(3).to_string(index=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
