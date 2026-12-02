#!/usr/bin/env python3
"""Extrai a população por unidade federativa da Wikipédia.

Fonte: pt.wikipedia.org — Lista de unidades federativas do Brasil por população
Destino: raw.ext_populacao_uf

ESTE É O ÚNICO SCRAPING DO PROJETO, E É DE PROPÓSITO
IBGE e feriados vieram de API. Aqui não há API pública conveniente com a série
já consolidada, então a página serve. A ordem de preferência sempre é:

    1. API oficial          (contrato, versionada, estável)
    2. Arquivo para download (CSV/XLSX publicado pela fonte)
    3. Scraping de HTML      (último recurso — quebra sem aviso)

DUAS FERRAMENTAS, DUAS FUNÇÕES
  pandas.read_html  → a TABELA. Uma linha resolve o que seriam 50 de
                      BeautifulSoup. Não escreva parser para o que o pandas
                      já parseia.
  BeautifulSoup     → o que NÃO é tabela. Aqui, a data da última edição da
                      página — metadado de linhagem: "de quando é este dado?".

Usar a ferramenta certa para cada parte é mais importante que dominar as duas.

ÉTICA E LEGALIDADE
A Wikipédia permite scraping e publica os dados em licença livre (CC BY-SA).
Ainda assim: User-Agent identificado, cache local, e uma requisição só.
Antes de raspar qualquer outro site, leia o robots.txt e os termos de uso.
"""

from __future__ import annotations

import io
import logging
import re
import sys

import pandas as pd
from bs4 import BeautifulSoup

from lib import db, http

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
log = logging.getLogger(__name__)

URL = (
    "https://pt.wikipedia.org/wiki/"
    "Lista_de_unidades_federativas_do_Brasil_por_popula%C3%A7%C3%A3o"
)


def _para_inteiro(valor) -> int | None:
    """Converte '44 411 238' (com espaço fino) em 44411238.

    A Wikipédia usa espaço não-quebrável (U+00A0) e espaço fino (U+202F) como
    separador de milhar. `int(v.replace(' ', ''))` NÃO funciona: aqueles não
    são o espaço comum. Descartar tudo que não é dígito é mais robusto que
    tentar listar cada variação de espaço em Unicode.
    """
    apenas_digitos = re.sub(r"[^\d]", "", str(valor))
    return int(apenas_digitos) if apenas_digitos else None


def extrair_tabela(html: str) -> pd.DataFrame:
    """Localiza e limpa a tabela de população por UF."""
    tabelas = pd.read_html(io.StringIO(html))
    log.info("%d tabelas na página", len(tabelas))

    # Não fixe o índice da tabela ("tabelas[1]"): a página muda e a posição
    # muda junto. Selecione pelo FORMATO — a tabela certa é a que tem ~27
    # linhas e uma coluna de unidade federativa.
    candidatas = [
        t for t in tabelas
        if 25 <= len(t) <= 30 and any("federativa" in str(c).lower() for c in t.columns)
    ]
    if not candidatas:
        raise ValueError("não encontrei a tabela de UFs — a página mudou de estrutura")
    tabela = candidatas[0]

    # read_html devolve MultiIndex quando o cabeçalho tem duas linhas
    tabela.columns = [
        "_".join(str(p) for p in c) if isinstance(c, tuple) else str(c)
        for c in tabela.columns
    ]

    col_nome = tabela.columns[0]
    colunas_pop = [c for c in tabela.columns if "2022" in c]
    if not colunas_pop:
        raise ValueError(f"não achei coluna de população 2022 em {list(tabela.columns)}")

    df = tabela[[col_nome, colunas_pop[0]]].copy()
    df.columns = ["uf_nome", "populacao"]
    df["uf_nome"] = df["uf_nome"].astype(str).str.strip()
    df["populacao"] = df["populacao"].map(_para_inteiro)

    # A tabela costuma trazer uma linha de total no rodapé
    df = df[~df["uf_nome"].str.contains("total|brasil", case=False, na=False)]
    df = df.dropna(subset=["populacao"]).reset_index(drop=True)
    df["populacao"] = df["populacao"].astype(int)

    return df


def extrair_linhagem(html: str) -> str | None:
    """Extrai a data da última edição — o que a tabela não diz.

    Aqui o BeautifulSoup ganha do read_html: não é tabela, é um elemento
    solto no rodapé. Guardar de quando o dado veio é higiene básica de
    linhagem — sem isso, ninguém sabe se o número é de 2022 ou de ontem.
    """
    sopa = BeautifulSoup(html, "lxml")
    rodape = sopa.find(id="footer-info-lastmod")
    return rodape.get_text(strip=True) if rodape else None


def validar(df: pd.DataFrame) -> None:
    if len(df) != 27:
        raise ValueError(f"esperava 27 UFs, vieram {len(df)}: {df['uf_nome'].tolist()}")
    if df["uf_nome"].duplicated().any():
        raise ValueError("UF duplicada")
    # O Brasil tem ~203 milhões de habitantes (Censo 2022). Uma margem larga
    # pega erro grosseiro de parsing sem quebrar quando a página for atualizada.
    total = df["populacao"].sum()
    if not 150_000_000 < total < 250_000_000:
        raise ValueError(f"população total implausível: {total:,}")
    if (df["populacao"] <= 0).any():
        raise ValueError("população não-positiva")


def main() -> int:
    html = http.buscar(URL)

    df = extrair_tabela(html)
    validar(df)

    linhagem = extrair_linhagem(html)
    df["fonte"] = "pt.wikipedia.org"
    df["fonte_atualizada_em"] = linhagem
    log.info("linhagem: %s", linhagem)

    n = db.gravar(df, "ext_populacao_uf", schema="raw")
    log.info("pronto: %d UFs em raw.ext_populacao_uf (total %s hab.)",
             n, f"{df['populacao'].sum():,}")
    print(df.head(3).to_string(index=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
