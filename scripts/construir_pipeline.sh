#!/usr/bin/env bash
# =============================================================================
#  Constrói o pipeline completo: raw -> staging -> marts -> testes
#
#  Uso:  ./scripts/construir_pipeline.sh          (staging + marts + testes)
#        ./scripts/construir_pipeline.sh --tudo   (recarrega raw antes)
#
#  Pré-requisito: dados já carregados em raw (./scripts/carregar_olist.sh)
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

[[ -f .env ]] || { erro "arquivo .env não encontrado."; exit 1; }
# shellcheck disable=SC1091
set -a; source .env; set +a
: "${POSTGRES_USER:?faltando no .env}"
: "${POSTGRES_DB:?faltando no .env}"

docker compose ps --status running --services 2>/dev/null | grep -qx postgres \
    || { erro "postgres não está rodando. Rode: docker compose up -d"; exit 1; }

psql_f() {
    docker compose exec -T postgres \
        psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 < "$1"
}

# Recarrega a raw só se pedido explicitamente
if [[ "${1:-}" == "--tudo" ]]; then
    info "01 — recarregando a camada raw ..."
    t=$SECONDS; psql_f sql/01_carga_raw.sql; ok "raw carregada (${SECONDS}s)"
else
    # Confere que a raw existe antes de tentar transformar
    n=$(docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
            -At -c "SELECT count(*) FROM raw.orders" 2>/dev/null || echo 0)
    if [[ "${n:-0}" -eq 0 ]]; then
        erro "a camada raw está vazia."
        echo "     Rode primeiro: ./scripts/carregar_olist.sh"
        exit 1
    fi
    info "raw com $n pedidos — pulando recarga (use --tudo para refazer)"
fi

info "02 — construindo staging ..."
t=$SECONDS; psql_f sql/02_staging.sql; ok "staging pronta ($((SECONDS-t))s)"

info "03 — construindo marts ..."
t=$SECONDS; psql_f sql/03_marts.sql;  ok "marts prontas ($((SECONDS-t))s)"

# O enriquecimento só roda se as extrações em Python já tiverem sido feitas.
# Pipeline que exige passo manual anterior deve DETECTAR e avisar, nunca
# quebrar com erro críptico de "relação não existe".
tem_ext=$(docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At -c \
    "SELECT count(*) FROM information_schema.tables
      WHERE table_schema='raw' AND table_name IN ('ext_uf','ext_feriados','ext_populacao_uf')" 2>/dev/null || echo 0)

if [[ "${tem_ext:-0}" -eq 3 ]]; then
    info "05 — enriquecendo com dados externos ..."
    t=$SECONDS; psql_f sql/05_enriquecimento.sql; ok "enriquecimento pronto ($((SECONDS-t))s)"
else
    info "05 — pulado (dados externos ausentes)"
    echo "     Para incluir:  ./scripts/extrair_externos.sh"
fi

info "04 — rodando testes de qualidade ..."
docker compose exec -T postgres \
    psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 < sql/04_testes_qualidade.sql

# Resumo do que foi construído
info "resumo das camadas:"
docker compose exec -T postgres psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q <<'SQL'
SELECT schemaname AS camada, relname AS tabela, n_live_tup AS linhas
FROM pg_stat_user_tables
WHERE schemaname IN ('raw','staging','marts')
ORDER BY CASE schemaname WHEN 'raw' THEN 1 WHEN 'staging' THEN 2 ELSE 3 END, relname;
SQL

echo
ok "pipeline construído."
echo "   Agora suas queries ficam assim:"
echo
echo "     SELECT estado, count(*), round(avg(nota),2)"
echo "     FROM marts.fct_pedido JOIN marts.dim_cliente USING (cliente_id)"
echo "     GROUP BY 1 ORDER BY 2 DESC;"
echo
echo "   Sem CAST. Sem NULLIF. Sem CTE de coorte. Era esse o objetivo."
