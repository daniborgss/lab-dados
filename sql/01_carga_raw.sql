-- =============================================================================
--  CARGA DA CAMADA RAW — Olist Brazilian E-Commerce (9 tabelas)
-- =============================================================================
--  Executar:  ./scripts/carregar_olist.sh
--  Ou direto: docker compose exec -T postgres psql -U lab -d lab -v ON_ERROR_STOP=1 \
--                 -f /data/../sql/01_carga_raw.sql     (ver o script, é mais fácil)
--
--  É idempotente: pode rodar quantas vezes quiser, sempre recria do zero.
-- =============================================================================
--
--  DUAS DECISÕES DE PROJETO AQUI, e elas valem mais que o script:
--
--  1. TUDO É TEXT.
--     Nenhuma coluna é DATE, INT ou NUMERIC nesta camada. Parece errado, mas é
--     deliberado: se você declara `review_score INT` e uma linha vem com lixo,
--     o COPY aborta a carga INTEIRA e você perde 1 milhão de linhas por causa
--     de uma. Com TEXT, tudo entra, e a conversão vira problema da camada
--     staging — onde você trata caso a caso, com CAST e validação.
--     Essa é a razão de existir da camada raw. Empresa séria faz assim.
--
--  2. RAW É ESPELHO, NÃO É LIMPEZA.
--     Nomes de coluna ficam exatamente como vieram do CSV — incluindo os erros
--     de digitação do dataset original (`product_name_lenght`, com o 'gh'
--     trocado). Corrigir aqui quebra a rastreabilidade: você não conseguiria
--     mais comparar a tabela com o arquivo de origem. Renomeia no staging.
-- =============================================================================

-- Silencia os avisos de "table does not exist, skipping" do DROP IF EXISTS,
-- que na primeira execução aparecem 9 vezes e não significam nada.
SET client_min_messages = warning;

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. customers — ~99.441 linhas
-- -----------------------------------------------------------------------------
-- Atenção ao par de IDs: customer_id é único POR PEDIDO (muda a cada compra),
-- customer_unique_id é a pessoa. Quem confunde os dois conta cliente errado.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.customers CASCADE;
CREATE TABLE raw.customers (
    customer_id               TEXT,
    customer_unique_id        TEXT,
    customer_zip_code_prefix  TEXT,
    customer_city             TEXT,
    customer_state            TEXT
);
COPY raw.customers FROM '/data/raw/olist_customers_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 2. geolocation — ~1.000.163 linhas (a maior; leva alguns segundos)
-- -----------------------------------------------------------------------------
-- NÃO tem chave única: o mesmo CEP aparece várias vezes com lat/lng diferentes.
-- Dar JOIN direto nela multiplica suas linhas e destrói qualquer soma de receita.
-- Se for usar, agregue antes (uma coordenada por CEP).
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.geolocation CASCADE;
CREATE TABLE raw.geolocation (
    geolocation_zip_code_prefix  TEXT,
    geolocation_lat              TEXT,
    geolocation_lng              TEXT,
    geolocation_city             TEXT,
    geolocation_state            TEXT
);
COPY raw.geolocation FROM '/data/raw/olist_geolocation_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 3. order_items — ~112.650 linhas
-- -----------------------------------------------------------------------------
-- O GRAIN É ITEM, NÃO PEDIDO. Um pedido com 3 produtos gera 3 linhas.
-- Este é o erro mais comum do dataset: dar JOIN de orders com order_items e
-- depois contar pedidos com COUNT(*) — o número sai inflado.
-- Chave real: (order_id, order_item_id).
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.order_items CASCADE;
CREATE TABLE raw.order_items (
    order_id             TEXT,
    order_item_id        TEXT,
    product_id           TEXT,
    seller_id            TEXT,
    shipping_limit_date  TEXT,
    price                TEXT,
    freight_value        TEXT
);
COPY raw.order_items FROM '/data/raw/olist_order_items_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 4. order_payments — ~103.886 linhas
-- -----------------------------------------------------------------------------
-- Também não é 1:1 com pedido: um pedido pode ser pago com 2 cartões + voucher,
-- gerando várias linhas (payment_sequential). Somar payment_value sem agrupar
-- por order_id primeiro é outra armadilha clássica.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.order_payments CASCADE;
CREATE TABLE raw.order_payments (
    order_id              TEXT,
    payment_sequential    TEXT,
    payment_type          TEXT,
    payment_installments  TEXT,
    payment_value         TEXT
);
COPY raw.order_payments FROM '/data/raw/olist_order_payments_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 5. order_reviews — ~99.224 linhas
-- -----------------------------------------------------------------------------
-- Os comentários têm VÍRGULA e QUEBRA DE LINHA dentro do texto. O CSV está
-- corretamente escapado com aspas, e o COPY em FORMAT csv respeita isso.
-- Se você tentar ler esse arquivo com split(',') em Python, quebra tudo — é o
-- melhor argumento prático para usar parser de CSV de verdade.
-- Observação: review_id se repete em alguns casos. Não é chave primária.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.order_reviews CASCADE;
CREATE TABLE raw.order_reviews (
    review_id                TEXT,
    order_id                 TEXT,
    review_score             TEXT,
    review_comment_title     TEXT,
    review_comment_message   TEXT,
    review_creation_date     TEXT,
    review_answer_timestamp  TEXT
);
COPY raw.order_reviews FROM '/data/raw/olist_order_reviews_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 6. orders — ~99.441 linhas — a tabela central
-- -----------------------------------------------------------------------------
-- As 4 colunas de data são a matéria-prima da análise de SLA:
--   purchase → approved → delivered_carrier → delivered_customer
--   vs. estimated_delivery (o prazo prometido ao cliente)
-- Pedidos não entregues têm data nula. Ao calcular atraso médio, decida
-- explicitamente o que fazer com eles — ignorar silenciosamente é viés.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.orders CASCADE;
CREATE TABLE raw.orders (
    order_id                       TEXT,
    customer_id                    TEXT,
    order_status                   TEXT,
    order_purchase_timestamp       TEXT,
    order_approved_at              TEXT,
    order_delivered_carrier_date   TEXT,
    order_delivered_customer_date  TEXT,
    order_estimated_delivery_date  TEXT
);
COPY raw.orders FROM '/data/raw/olist_orders_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 7. products — ~32.951 linhas
-- -----------------------------------------------------------------------------
-- 'lenght' está escrito errado no arquivo original (duas vezes). Mantido de
-- propósito — raw espelha a origem, inclusive os defeitos dela.
-- product_category_name vem em português e tem nulos.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.products CASCADE;
CREATE TABLE raw.products (
    product_id                  TEXT,
    product_category_name       TEXT,
    product_name_lenght         TEXT,   -- [sic] erro no dataset original
    product_description_lenght  TEXT,   -- [sic] idem
    product_photos_qty          TEXT,
    product_weight_g            TEXT,
    product_length_cm           TEXT,
    product_height_cm           TEXT,
    product_width_cm            TEXT
);
COPY raw.products FROM '/data/raw/olist_products_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 8. sellers — ~3.095 linhas
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.sellers CASCADE;
CREATE TABLE raw.sellers (
    seller_id               TEXT,
    seller_zip_code_prefix  TEXT,
    seller_city             TEXT,
    seller_state            TEXT
);
COPY raw.sellers FROM '/data/raw/olist_sellers_dataset.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

-- -----------------------------------------------------------------------------
-- 9. product_category_translation — 71 linhas
-- -----------------------------------------------------------------------------
-- Tabela de-para pt→en. Nem toda categoria de products aparece aqui: sobram
-- algumas sem tradução. Use LEFT JOIN, nunca INNER — senão você perde produtos
-- silenciosamente e a receita total não fecha.
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS raw.product_category_translation CASCADE;
CREATE TABLE raw.product_category_translation (
    product_category_name          TEXT,
    product_category_name_english  TEXT
);
COPY raw.product_category_translation FROM '/data/raw/product_category_name_translation.csv'
    WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');

COMMIT;

-- =============================================================================
--  Índices — o dataset é pequeno, mas sem eles os JOINs de order_items com
--  orders ficam visivelmente lentos e você aprende a impressão errada de que
--  "SQL é devagar".
-- =============================================================================
CREATE INDEX IF NOT EXISTS ix_orders_customer       ON raw.orders (customer_id);
CREATE INDEX IF NOT EXISTS ix_orders_id             ON raw.orders (order_id);
CREATE INDEX IF NOT EXISTS ix_items_order           ON raw.order_items (order_id);
CREATE INDEX IF NOT EXISTS ix_items_product         ON raw.order_items (product_id);
CREATE INDEX IF NOT EXISTS ix_items_seller          ON raw.order_items (seller_id);
CREATE INDEX IF NOT EXISTS ix_payments_order        ON raw.order_payments (order_id);
CREATE INDEX IF NOT EXISTS ix_reviews_order         ON raw.order_reviews (order_id);
CREATE INDEX IF NOT EXISTS ix_customers_id          ON raw.customers (customer_id);
CREATE INDEX IF NOT EXISTS ix_customers_unique      ON raw.customers (customer_unique_id);
CREATE INDEX IF NOT EXISTS ix_products_id           ON raw.products (product_id);
CREATE INDEX IF NOT EXISTS ix_geo_zip               ON raw.geolocation (geolocation_zip_code_prefix);

-- Atualiza as estatísticas do planejador de queries. Sem isso o Postgres
-- escolhe planos ruins logo depois de uma carga grande.
ANALYZE;
