#!/usr/bin/env bash
# =============================================================================
#  Roda as extrações em Python (IBGE, feriados, população) dentro do container.
#
#  Uso:  ./scripts/extrair_externos.sh
#        ./scripts/extrair_externos.sh --sem-cache    (força rebaixar tudo)
#
#  Depois:  ./scripts/construir_pipeline.sh
# =============================================================================

set -euo pipefail

readonly RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"

if [[ -t 1 ]]; then
    readonly VERDE=$'\e[32m'; readonly VERM=$'\e[31m'; readonly AMAR=$'\e[33m'; readonly ZERA=$'\e[0m'
else
    readonly VERDE=''; readonly VERM=''; readonly AMAR=''; readonly ZERA=''
fi
info() { echo "${AMAR}>>${ZERA} $*"; }
ok()   { echo "${VERDE}OK${ZERA} $*"; }
erro() { echo "${VERM}ERRO${ZERA} $*" >&2; }

docker compose ps --status running --services 2>/dev/null | grep -qx jupyter \
    || { erro "container jupyter não está rodando. Rode: docker compose up -d"; exit 1; }

if [[ "${1:-}" == "--sem-cache" ]]; then
    info "limpando o cache HTTP ..."
    rm -rf data/cache_http
fi

info "extraindo (IBGE · BrasilAPI · Wikipédia) ..."
docker compose exec -T -w /home/jovyan/python jupyter python extrair_tudo.py

echo
ok "extrações concluídas."
echo "   Próximo passo:  ./scripts/construir_pipeline.sh"
