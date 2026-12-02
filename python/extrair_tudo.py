#!/usr/bin/env python3
"""Roda as três extrações em sequência.

Executar de dentro do container do Jupyter:
    docker compose exec jupyter python /home/jovyan/work/../python/extrair_tudo.py

Ou via o script de conveniência:
    ./scripts/extrair_externos.sh

POR QUE UM ORQUESTRADOR ASSIM É PROVISÓRIO
Este arquivo faz o que o Airflow faria: define a ordem, trata falha, reporta.
A diferença é que o Airflow te dá agendamento, retentativa por tarefa,
histórico de execução e visualização de dependências — de graça.

Enquanto são três extrações independentes, um `for` resolve. Quando virarem
quinze, com dependências entre elas, você vai QUERER o Airflow. Sentir essa
dor antes de adotar a ferramenta é o jeito certo de aprender para que ela serve.
"""

from __future__ import annotations

import logging
import sys
import time

import extrair_feriados
import extrair_ibge
import extrair_populacao

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
log = logging.getLogger(__name__)

EXTRACOES = [
    ("IBGE — unidades federativas", extrair_ibge),
    ("BrasilAPI — feriados nacionais", extrair_feriados),
    ("Wikipédia — população por UF", extrair_populacao),
]


def main() -> int:
    resultados: list[tuple[str, str, float]] = []

    for nome, modulo in EXTRACOES:
        log.info("=" * 60)
        log.info("%s", nome)
        log.info("=" * 60)
        inicio = time.monotonic()
        try:
            modulo.main()
            resultados.append((nome, "OK", time.monotonic() - inicio))
        except Exception as e:
            # Uma extração que falha NÃO derruba as outras. Em pipeline de
            # verdade, isolar falha é o que evita que um endpoint fora do ar
            # invalide a carga inteira do dia.
            log.error("FALHOU: %s", e)
            resultados.append((nome, f"FALHOU ({type(e).__name__})", time.monotonic() - inicio))

    print("\n" + "=" * 60)
    print("RESUMO")
    print("=" * 60)
    for nome, status, dur in resultados:
        print(f"  {status:28} {dur:5.1f}s  {nome}")

    falhas = [r for r in resultados if r[1] != "OK"]
    if falhas:
        print(f"\n{len(falhas)} de {len(resultados)} falharam.")
        return 1

    print("\nTodas as extrações concluíram.")
    print("Próximo passo:  ./scripts/construir_pipeline.sh")
    print("                (o 05_enriquecimento.sql integra estes dados às marts)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
