#!/usr/bin/env bash
# =============================================================================
#  Carrega os 9 CSVs do Olist na camada raw do Postgres.
#
#  Uso:   ./scripts/carregar_olist.sh
#
#  Pré-requisitos:
#    - CSVs descompactados em data/raw/
#    - docker compose up -d  (postgres rodando)
# =============================================================================
#
#  set -euo pipefail — a primeira linha de todo script sério:
#    -e  aborta no primeiro comando que falhar
#    -u  aborta se usar variável não definida (pega erro de digitação)
#    -o pipefail  faz um pipe falhar se QUALQUER parte dele falhar
#  Sem isso, um script continua alegremente depois de um erro e você acaba
#  com carga parcial sem perceber.
# =============================================================================

set -euo pipefail

# Caminho do projeto, independente de onde o script foi chamado
readonly RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"

# Cores (só se a saída for um terminal de verdade, não um arquivo de log)
if [[ -t 1 ]]; then
    readonly VERDE=$'\e[32m'; readonly VERM=$'\e[31m'
    readonly AMAR=$'\e[33m';  readonly ZERA=$'\e[0m'
else
    readonly VERDE=''; readonly VERM=''; readonly AMAR=''; readonly ZERA=''
fi

info()  { echo "${AMAR}>>${ZERA} $*"; }
ok()    { echo "${VERDE}OK${ZERA} $*"; }
erro()  { echo "${VERM}ERRO${ZERA} $*" >&2; }

# -----------------------------------------------------------------------------
# 1. Ler as credenciais do .env
# -----------------------------------------------------------------------------
if [[ ! -f .env ]]; then
    erro "arquivo .env não encontrado."
    echo "     Rode:  cp .env.example .env  e edite as senhas."
    exit 1
fi

# shellcheck disable=SC1091
set -a; source .env; set +a
: "${POSTGRES_USER:?faltando no .env}"
: "${POSTGRES_DB:?faltando no .env}"

# -----------------------------------------------------------------------------
# 2. Conferir se os 9 arquivos estão no lugar
# -----------------------------------------------------------------------------
readonly ARQUIVOS=(
    olist_customers_dataset.csv
    olist_geolocation_dataset.csv
    olist_order_items_dataset.csv
    olist_order_payments_dataset.csv
    olist_order_reviews_dataset.csv
    olist_orders_dataset.csv
    olist_products_dataset.csv
    olist_sellers_dataset.csv
    product_category_name_translation.csv
)

info "conferindo os CSVs em data/raw/ ..."
faltando=0
for arq in "${ARQUIVOS[@]}"; do
    if [[ ! -f "data/raw/$arq" ]]; then
        erro "faltando: data/raw/$arq"
        faltando=1
    fi
done

if [[ $faltando -eq 1 ]]; then
    echo
    echo "Baixe o dataset em:"
    echo "  https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce"
    echo "e descompacte os CSVs direto em data/raw/ (sem subpasta)."
    exit 1
fi
ok "9 arquivos encontrados"

# -----------------------------------------------------------------------------
# 3. Conferir se o Postgres está de pé
# -----------------------------------------------------------------------------
if ! docker compose ps --status running --services 2>/dev/null | grep -qx postgres; then
    erro "o container do postgres não está rodando."
    echo "     Rode:  docker compose up -d"
    exit 1
fi

# pg_isready: o banco pode estar 'running' mas ainda inicializando
if ! docker compose exec -T postgres \
        pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q; then
    erro "o postgres está subindo ainda. Espere alguns segundos e tente de novo."
    exit 1
fi
ok "postgres aceitando conexões"

# -----------------------------------------------------------------------------
# 4. Carregar
# -----------------------------------------------------------------------------
# -v ON_ERROR_STOP=1  → o psql aborta no primeiro erro de SQL. Sem isso ele
#                        segue executando e você recebe "sucesso" com dados
#                        pela metade. É o equivalente do set -e para o psql.
# -q                   → só a saída que interessa
# -----------------------------------------------------------------------------
info "carregando as 9 tabelas (a geolocation tem 1 milhão de linhas, aguarde)..."
inicio=$SECONDS

docker compose exec -T postgres \
    psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 \
    < sql/01_carga_raw.sql

ok "carga concluída em $((SECONDS - inicio))s"

# -----------------------------------------------------------------------------
# 5. Conferir
# -----------------------------------------------------------------------------
docker compose exec -T postgres \
    psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q -v ON_ERROR_STOP=1 \
    < sql/02_conferencia_raw.sql

echo
ok "pronto. Abra o psql com:"
echo "     docker compose exec postgres psql -U $POSTGRES_USER -d $POSTGRES_DB"
echo
echo "   Primeira query sugerida:"
echo "     SELECT order_status, count(*) FROM raw.orders GROUP BY 1 ORDER BY 2 DESC;"
