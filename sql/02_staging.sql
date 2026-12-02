-- =============================================================================
--  CAMADA STAGING — limpeza e tipagem
-- =============================================================================
--  raw (tudo TEXT, espelho da origem)  →  staging (tipado, limpo, 1:1)
--
--  Executar:  ./scripts/construir_pipeline.sh
--  Idempotente: recria tudo do zero a cada execução.
-- =============================================================================
--
--  AS TRÊS REGRAS DESTA CAMADA
--
--  1. UM STAGING PARA CADA RAW, relação 1:1. Nada de juntar tabelas aqui.
--     Isso preserva rastreabilidade: todo número do dashboard pode ser
--     perseguido até a linha do CSV original.
--     (Uma exceção deliberada, documentada abaixo, em stg_products.)
--
--  2. LIMPEZA, NUNCA REGRA DE NEGÓCIO. Converter TEXT em DATE é limpeza.
--     Calcular "dias de atraso" é regra de negócio — vai para marts.
--     Essa disciplina é o que impede a camada de virar um depósito.
--
--  3. NOMES DA ORIGEM, com os erros corrigidos. Staging ainda fala a língua
--     do sistema de origem (inglês, aqui). Só marts fala a língua do negócio.
--
--  CONVENÇÃO DE IDIOMA DESTE PROJETO
--     raw + staging → nomes do sistema de origem (inglês)
--     marts         → nomes de negócio (português)
--  A troca marca a fronteira entre "dado técnico" e "dado de negócio". É
--  comum em empresa brasileira e evita ficar traduzindo cedo demais.
--
--  TABELA OU VIEW?
--     Aqui são TABELAS. Prós: consulta rápida, tipo materializado uma vez.
--     Contra: precisa reprocessar quando raw muda.
--     Como raw nunca muda neste projeto, tabela é a escolha certa.
--     Em pipeline com carga diária, o normal é view em staging e tabela em
--     marts — que é exatamente o padrão do dbt.
-- =============================================================================

SET client_min_messages = warning;

BEGIN;

-- -----------------------------------------------------------------------------
-- stg_customers
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_customers CASCADE;
CREATE TABLE staging.stg_customers AS
SELECT customer_id,
       customer_unique_id,
       lpad(NULLIF(trim(customer_zip_code_prefix), ''), 5, '0') AS customer_zip_code_prefix,
       -- initcap deixa 'sao paulo' → 'Sao Paulo'. Padronizar caixa aqui evita
       -- que o BI mostre a mesma cidade em três grafias diferentes.
       initcap(trim(NULLIF(customer_city, '')))                 AS customer_city,
       upper(trim(NULLIF(customer_state, '')))                  AS customer_state
FROM raw.customers;

ALTER TABLE staging.stg_customers ADD PRIMARY KEY (customer_id);
-- A PRIMARY KEY aqui não é decoração: se raw tivesse customer_id duplicado,
-- este comando FALHARIA e a construção pararia. Declarar chave é o teste de
-- qualidade mais barato que existe.


-- -----------------------------------------------------------------------------
-- stg_orders
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_orders CASCADE;
CREATE TABLE staging.stg_orders AS
SELECT order_id,
       customer_id,
       lower(trim(order_status))                                     AS order_status,
       NULLIF(order_purchase_timestamp, '')::timestamp               AS purchased_at,
       NULLIF(order_approved_at, '')::timestamp                      AS approved_at,
       NULLIF(order_delivered_carrier_date, '')::timestamp           AS delivered_carrier_at,
       NULLIF(order_delivered_customer_date, '')::timestamp          AS delivered_customer_at,
       NULLIF(order_estimated_delivery_date, '')::timestamp          AS estimated_delivery_at
FROM raw.orders;

ALTER TABLE staging.stg_orders ADD PRIMARY KEY (order_id);
CREATE INDEX ix_stg_orders_customer  ON staging.stg_orders (customer_id);
CREATE INDEX ix_stg_orders_purchased ON staging.stg_orders (purchased_at);
-- Renomeei as colunas de data para o sufixo _at, padrão amplamente usado para
-- timestamp. 'order_purchase_timestamp' vira 'purchased_at': mais curto, e o
-- prefixo 'order_' era redundante numa tabela chamada orders.


-- -----------------------------------------------------------------------------
-- stg_order_items
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_order_items CASCADE;
CREATE TABLE staging.stg_order_items AS
SELECT order_id,
       order_item_id::int                              AS order_item_id,
       product_id,
       seller_id,
       NULLIF(shipping_limit_date, '')::timestamp      AS shipping_limit_at,
       price::numeric(12,2)                            AS price,
       freight_value::numeric(12,2)                    AS freight_value,
       (price::numeric + freight_value::numeric)::numeric(12,2) AS item_total
FROM raw.order_items;

ALTER TABLE staging.stg_order_items ADD PRIMARY KEY (order_id, order_item_id);
CREATE INDEX ix_stg_items_product ON staging.stg_order_items (product_id);
CREATE INDEX ix_stg_items_seller  ON staging.stg_order_items (seller_id);
-- A chave composta (order_id, order_item_id) é o GRAIN desta tabela, agora
-- declarado no banco. Se você algum dia esquecer o grain, o schema lembra.
--
-- item_total é a única coluna derivada que admiti nesta camada, e é limítrofe:
-- é soma de duas colunas da mesma linha, não regra de negócio. Cálculo que
-- dependa de outra tabela ou de política da empresa fica para marts.


-- -----------------------------------------------------------------------------
-- stg_order_payments
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_order_payments CASCADE;
CREATE TABLE staging.stg_order_payments AS
SELECT order_id,
       payment_sequential::int                 AS payment_sequential,
       lower(trim(payment_type))               AS payment_type,
       payment_installments::int               AS payment_installments,
       payment_value::numeric(12,2)            AS payment_value
FROM raw.order_payments;

ALTER TABLE staging.stg_order_payments ADD PRIMARY KEY (order_id, payment_sequential);
CREATE INDEX ix_stg_pay_order ON staging.stg_order_payments (order_id);


-- -----------------------------------------------------------------------------
-- stg_order_reviews
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_order_reviews CASCADE;
CREATE TABLE staging.stg_order_reviews AS
SELECT review_id,
       order_id,
       NULLIF(review_score, '')::int                  AS review_score,
       NULLIF(trim(review_comment_title), '')         AS review_comment_title,
       NULLIF(trim(review_comment_message), '')       AS review_comment_message,
       NULLIF(review_creation_date, '')::timestamp    AS created_at,
       NULLIF(review_answer_timestamp, '')::timestamp AS answered_at,
       -- Flag útil e barata: tem texto ou é só nota?
       (NULLIF(trim(review_comment_message), '') IS NOT NULL) AS has_comment
FROM raw.order_reviews;

CREATE INDEX ix_stg_rev_order ON staging.stg_order_reviews (order_id);
-- SEM PRIMARY KEY, de propósito: review_id se repete no dataset original.
--
-- Este é o tipo de decisão que se documenta em vez de "consertar". Poderíamos
-- deduplicar aqui, mas isso descartaria dado sem que ninguém soubesse. A
-- escolha certa é preservar em staging e resolver no ponto de consumo — em
-- marts, onde escolhemos explicitamente uma avaliação por pedido.


-- -----------------------------------------------------------------------------
-- stg_products  (a exceção deliberada à regra 1:1)
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_products CASCADE;
CREATE TABLE staging.stg_products AS
SELECT p.product_id,
       NULLIF(trim(p.product_category_name), '')                      AS category_pt,
       COALESCE(t.product_category_name_english,
                NULLIF(trim(p.product_category_name), ''),
                'sem_categoria')                                      AS category,
       NULLIF(p.product_name_lenght, '')::int        AS product_name_length,        -- typo corrigido
       NULLIF(p.product_description_lenght, '')::int AS product_description_length,  -- typo corrigido
       NULLIF(p.product_photos_qty, '')::int         AS product_photos_qty,
       NULLIF(p.product_weight_g, '')::numeric       AS product_weight_g,
       NULLIF(p.product_length_cm, '')::numeric      AS product_length_cm,
       NULLIF(p.product_height_cm, '')::numeric      AS product_height_cm,
       NULLIF(p.product_width_cm, '')::numeric       AS product_width_cm
FROM raw.products p
LEFT JOIN raw.product_category_translation t
       ON t.product_category_name = p.product_category_name;

ALTER TABLE staging.stg_products ADD PRIMARY KEY (product_id);
-- DUAS DECISÕES AQUI:
--
-- 1. Os typos 'lenght' viraram 'length'. Em raw foram preservados (espelho da
--    origem); aqui são corrigidos, porque staging é onde a limpeza acontece.
--
-- 2. A tradução foi incorporada, quebrando a regra 1:1. Justificativa: a
--    tabela de tradução é uma LOOKUP pura — nada além de um de-para. Mantê-la
--    separada obrigaria todo consumidor a repetir o mesmo LEFT JOIN.
--    Regra prática: incorpore lookup estática; nunca incorpore tabela
--    transacional.
--    LEFT JOIN, não INNER: categoria sem tradução existe, e o COALESCE em
--    cascata garante que nenhum produto fique sem rótulo.


-- -----------------------------------------------------------------------------
-- stg_sellers
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_sellers CASCADE;
CREATE TABLE staging.stg_sellers AS
SELECT seller_id,
       lpad(NULLIF(trim(seller_zip_code_prefix), ''), 5, '0') AS seller_zip_code_prefix,
       initcap(trim(NULLIF(seller_city, '')))                 AS seller_city,
       upper(trim(NULLIF(seller_state, '')))                  AS seller_state
FROM raw.sellers;

ALTER TABLE staging.stg_sellers ADD PRIMARY KEY (seller_id);


-- -----------------------------------------------------------------------------
-- stg_geolocation  (deduplicada — a mudança mais importante desta camada)
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_geolocation CASCADE;
CREATE TABLE staging.stg_geolocation AS
SELECT lpad(trim(geolocation_zip_code_prefix), 5, '0') AS zip_code_prefix,
       -- Mediana, não média: coordenada tem outlier (erro de digitação leva o
       -- ponto para o oceano). A mediana é robusta a isso; a média não.
       percentile_cont(0.5) WITHIN GROUP (ORDER BY geolocation_lat::numeric) AS lat,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY geolocation_lng::numeric) AS lng,
       mode() WITHIN GROUP (ORDER BY initcap(trim(geolocation_city)))        AS city,
       mode() WITHIN GROUP (ORDER BY upper(trim(geolocation_state)))         AS state,
       count(*)                                                             AS pontos_originais
FROM raw.geolocation
WHERE NULLIF(trim(geolocation_zip_code_prefix), '') IS NOT NULL
  AND NULLIF(trim(geolocation_lat), '')             IS NOT NULL
  AND NULLIF(trim(geolocation_lng), '')             IS NOT NULL
GROUP BY 1;

ALTER TABLE staging.stg_geolocation ADD PRIMARY KEY (zip_code_prefix);
-- ESTA É A TABELA QUE MAIS GANHA COM A CAMADA STAGING.
--
-- Em raw, geolocation tem ~1 milhão de linhas e o mesmo CEP aparece dezenas de
-- vezes. Qualquer JOIN direto MULTIPLICA suas linhas e destrói toda soma de
-- receita — silenciosamente, sem erro nenhum.
--
-- Aqui ela vira uma linha por CEP, com PRIMARY KEY declarada. O JOIN passa a
-- ser seguro por construção: é impossível duplicar por acidente.
--
-- mode() = valor mais frequente. Para nome de cidade, é a escolha certa:
-- pega a grafia predominante e ignora as variações.
--
-- A coluna pontos_originais preserva quantas linhas foram colapsadas. Guardar
-- o rastro da agregação custa nada e salva a investigação de amanhã.

COMMIT;

ANALYZE staging.stg_customers;
ANALYZE staging.stg_orders;
ANALYZE staging.stg_order_items;
ANALYZE staging.stg_order_payments;
ANALYZE staging.stg_order_reviews;
ANALYZE staging.stg_products;
ANALYZE staging.stg_sellers;
ANALYZE staging.stg_geolocation;
