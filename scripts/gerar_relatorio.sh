#!/usr/bin/env bash
# =============================================================================
#  Roda as análises e gera relatorio/ACHADOS.md + gráficos.
#
#  Uso:  ./scripts/gerar_relatorio.sh
#  Pré-requisito: ./scripts/construir_pipeline.sh já executado
# =============================================================================

set -euo pipefail

readonly RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"

if [[ -t 1 ]]; then
    readonly VERDE=$'\e[32m'; readonly VERM=$'\e[31m'; readonly ZERA=$'\e[0m'
else
    readonly VERDE=''; readonly VERM=''; readonly ZERA=''
fi

docker compose ps --status running --services 2>/dev/null | grep -qx jupyter \
    || { echo "${VERM}ERRO${ZERA} container jupyter parado. Rode: docker compose up -d" >&2; exit 1; }

docker compose exec -T -w /home/jovyan/python jupyter python gerar_relatorio.py

echo
echo "${VERDE}OK${ZERA} relatório em relatorio/ACHADOS.md"
echo "   Abra e preencha as seções marcadas com 'A PREENCHER'."
