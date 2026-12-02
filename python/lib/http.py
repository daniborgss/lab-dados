"""Cliente HTTP para extração — com retry, cache e boas maneiras.

Por que isto não é `requests.get(url)` direto:

1. RETRY. Rede falha. API devolve 503. Sem retry, seu pipeline quebra por um
   soluço de 2 segundos e você reprocessa tudo.

2. CACHE EM DISCO. Durante o desenvolvimento você vai rodar o script 30 vezes.
   Sem cache, são 30 requisições à mesma URL — lento para você e abusivo com
   quem hospeda. Com cache, a segunda em diante é instantânea.

3. USER-AGENT HONESTO. Servidor tem o direito de saber quem está batendo.
   User-Agent genérico (ou o do requests) é a primeira coisa que um bloqueio
   filtra. Identifique-se: nome do projeto e finalidade.

4. INTERVALO ENTRE REQUISIÇÕES. Um laço `for` sem pausa é indistinguível de um
   ataque. Uma pausa curta é o mínimo de educação — e o que evita seu IP virar
   persona non grata.
"""

from __future__ import annotations

import hashlib
import logging
import time
from pathlib import Path

import requests

log = logging.getLogger(__name__)

CACHE_DIR = Path(__file__).resolve().parents[2] / "data" / "cache_http"
USER_AGENT = "lab-dados/1.0 (projeto de estudo; contato via GitHub)"

# Intervalo mínimo entre requisições à mesma origem, em segundos
INTERVALO = 1.0
_ultima_requisicao: float = 0.0


def _caminho_cache(url: str) -> Path:
    """Nome de arquivo determinístico a partir da URL."""
    chave = hashlib.sha256(url.encode()).hexdigest()[:16]
    return CACHE_DIR / f"{chave}.cache"


def buscar(
    url: str,
    *,
    usar_cache: bool = True,
    timeout: int = 30,
    tentativas: int = 3,
) -> str:
    """Busca uma URL e devolve o corpo como texto.

    Args:
        url: endereço a buscar.
        usar_cache: se True, reaproveita resposta já baixada.
        timeout: segundos até desistir de uma tentativa.
        tentativas: número de tentativas antes de falhar.

    Raises:
        requests.HTTPError: se todas as tentativas falharem.
    """
    global _ultima_requisicao

    cache = _caminho_cache(url)
    if usar_cache and cache.exists():
        log.info("cache: %s", url)
        return cache.read_text(encoding="utf-8")

    ultimo_erro: Exception | None = None
    for tentativa in range(1, tentativas + 1):
        # Espera o intervalo mínimo desde a última requisição
        espera = INTERVALO - (time.monotonic() - _ultima_requisicao)
        if espera > 0:
            time.sleep(espera)

        try:
            log.info("GET %s (tentativa %d/%d)", url, tentativa, tentativas)
            resp = requests.get(url, headers={"User-Agent": USER_AGENT}, timeout=timeout)
            _ultima_requisicao = time.monotonic()
            resp.raise_for_status()

            if usar_cache:
                CACHE_DIR.mkdir(parents=True, exist_ok=True)
                cache.write_text(resp.text, encoding="utf-8")
            return resp.text

        except requests.RequestException as e:
            ultimo_erro = e
            # Backoff exponencial: 2s, 4s, 8s. Insistir no mesmo ritmo em cima
            # de um servidor sobrecarregado só piora a situação dele e a sua.
            if tentativa < tentativas:
                pausa = 2**tentativa
                log.warning("falhou (%s), tentando de novo em %ds", e, pausa)
                time.sleep(pausa)

    raise requests.HTTPError(f"falhou após {tentativas} tentativas: {url}") from ultimo_erro


def buscar_json(url: str, **kwargs) -> list | dict:
    """Busca uma URL e interpreta a resposta como JSON."""
    import json

    return json.loads(buscar(url, **kwargs))
