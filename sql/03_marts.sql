-- =============================================================================
--  CAMADA MARTS — modelo dimensional (estrela)
-- =============================================================================
--  staging (limpo, 1:1 com a origem)  →  marts (fatos e dimensões, de negócio)
--
--  Executar:  ./scripts/construir_pipeline.sh
-- =============================================================================
--
--  O QUE É UM MODELO ESTRELA
--
--  Tabelas de FATO no centro (o que aconteceu: um pedido, um item vendido),
--  tabelas de DIMENSÃO em volta (o contexto: quem, o quê, quando, onde).
--
--                        dim_tempo
--                            |
--        dim_cliente --- fct_pedido --- dim_vendedor
--                            |
--                       dim_produto
--
--  POR QUE NÃO DEIXAR TUDO NORMALIZADO COMO EM staging
--
--  Banco transacional (OLTP) normaliza para evitar redundância na ESCRITA.
--  Banco analítico (OLAP) desnormaliza para acelerar a LEITURA. São objetivos
--  opostos, e é por isso que existem dois modelos.
--
--  Na prática: aqui o BI responde "receita por estado e categoria" com dois
--  JOINs simples, em vez dos seis JOINs encadeados que a base normalizada
--  exigiria. E o analista não precisa saber a estrutura inteira para começar.
--
--  GRAIN — declare sempre, antes de escrever a query
--     dim_cliente       → uma PESSOA (customer_unique_id)
--     dim_produto       → um produto
--     dim_vendedor      → um vendedor
--     dim_tempo         → um dia
--     fct_pedido        → um PEDIDO
--     fct_item_pedido   → um ITEM de pedido
--
--  Duas fatos em grains diferentes é proposital, não indecisão: métricas de
--  pedido (frete total, prazo de entrega) não fazem sentido no grain de item,
--  e métricas de produto não fazem sentido no grain de pedido.
-- =============================================================================

SET client_min_messages = warning;

BEGIN;

-- =============================================================================
-- DIMENSÕES
-- =============================================================================

-- dim_tempo -------------------------------------------------------------------
DROP TABLE IF EXISTS marts.dim_tempo CASCADE;
CREATE TABLE marts.dim_tempo AS
WITH limites AS (
    SELECT min(purchased_at)::date AS ini,
           max(purchased_at)::date AS fim
    FROM staging.stg_orders
)
SELECT d::date                                              AS data,
       EXTRACT(YEAR    FROM d)::int                         AS ano,
       EXTRACT(MONTH   FROM d)::int                         AS mes,
       EXTRACT(DAY     FROM d)::int                         AS dia,
       EXTRACT(QUARTER FROM d)::int                         AS trimestre,
       date_trunc('month', d)::date                         AS primeiro_dia_mes,
       to_char(d, 'YYYY-MM')                                AS ano_mes,
       EXTRACT(ISODOW FROM d)::int                          AS dia_semana,
       to_char(d, 'TMDay')                                  AS nome_dia_semana,
       (EXTRACT(ISODOW FROM d) >= 6)                        AS fim_de_semana
FROM limites, generate_series(ini, fim, interval '1 day') AS g(d);

ALTER TABLE marts.dim_tempo ADD PRIMARY KEY (data);
-- Dimensão de tempo se GERA, não se extrai dos dados. generate_series produz
-- todo dia do período, inclusive os dias SEM venda.
--
-- Por que isso importa: se você agrupar vendas por dia direto do fato, os dias
-- sem venda simplesmente não aparecem — e seu gráfico de série temporal fica
-- com buracos invisíveis, ou pior, com os pontos "colados" escondendo a queda.
-- É a mesma armadilha das linhas ausentes na curva de retenção.


-- dim_cliente -----------------------------------------------------------------
DROP TABLE IF EXISTS marts.dim_cliente CASCADE;
CREATE TABLE marts.dim_cliente AS
WITH pedidos_por_pessoa AS (
    SELECT c.customer_unique_id,
           min(o.purchased_at)                              AS primeira_compra_em,
           max(o.purchased_at)                              AS ultima_compra_em,
           count(DISTINCT o.order_id)                       AS qtd_pedidos
    FROM staging.stg_orders o
    JOIN staging.stg_customers c USING (customer_id)
    GROUP BY 1
),
-- Localização da PRIMEIRA compra: a mesma pessoa pode aparecer com estados
-- diferentes em pedidos diferentes. Fixar num critério explícito evita que a
-- pessoa seja contada em dois estados.
local_primeira AS (
    SELECT DISTINCT ON (c.customer_unique_id)
           c.customer_unique_id, c.customer_state, c.customer_city, c.customer_zip_code_prefix
    FROM staging.stg_orders o
    JOIN staging.stg_customers c USING (customer_id)
    ORDER BY c.customer_unique_id, o.purchased_at
)
SELECT p.customer_unique_id                                 AS cliente_id,
       l.customer_state                                     AS estado,
       l.customer_city                                      AS cidade,
       l.customer_zip_code_prefix                           AS cep_prefixo,
       p.primeira_compra_em,
       p.ultima_compra_em,
       p.qtd_pedidos,
       date_trunc('month', p.primeira_compra_em)::date      AS coorte_mes,
       (p.qtd_pedidos > 1)                                  AS is_recorrente
FROM pedidos_por_pessoa p
JOIN local_primeira l USING (customer_unique_id);

ALTER TABLE marts.dim_cliente ADD PRIMARY KEY (cliente_id);
CREATE INDEX ix_dim_cliente_coorte ON marts.dim_cliente (coorte_mes);
-- O GRAIN MUDOU: em staging o registro é customer_id (um por pedido); aqui é a
-- PESSOA (customer_unique_id). É a decisão de modelagem mais importante deste
-- projeto — o modelo passa a responder "quantos clientes temos?" corretamente.
--
-- coorte_mes já vem calculada. Toda análise de coorte que você escreveu na
-- semana passada agora é um GROUP BY nesta coluna, sem CTE nenhuma. É esse o
-- ganho de uma camada de marts bem feita.
--
-- NOTA — SCD Tipo 2: se um cliente muda de estado, aqui a mudança se perde
-- (guardamos só a primeira). Isso é SCD Tipo 1 (sobrescreve). Tipo 2 manteria
-- uma linha por versão, com valido_de / valido_ate, permitindo perguntar
-- "onde ele morava QUANDO comprou". É o próximo degrau de modelagem.


-- dim_produto -----------------------------------------------------------------
DROP TABLE IF EXISTS marts.dim_produto CASCADE;
CREATE TABLE marts.dim_produto AS
SELECT product_id                                           AS produto_id,
       category                                             AS categoria,
       category_pt                                          AS categoria_pt,
       product_weight_g                                     AS peso_g,
       product_length_cm                                    AS comprimento_cm,
       product_height_cm                                    AS altura_cm,
       product_width_cm                                     AS largura_cm,
       (product_length_cm * product_height_cm * product_width_cm) AS volume_cm3,
       product_photos_qty                                   AS qtd_fotos,
       product_description_length                           AS tam_descricao
FROM staging.stg_products;

ALTER TABLE marts.dim_produto ADD PRIMARY KEY (produto_id);
CREATE INDEX ix_dim_produto_categoria ON marts.dim_produto (categoria);


-- dim_vendedor ----------------------------------------------------------------
DROP TABLE IF EXISTS marts.dim_vendedor CASCADE;
CREATE TABLE marts.dim_vendedor AS
SELECT s.seller_id                                          AS vendedor_id,
       s.seller_state                                       AS estado,
       s.seller_city                                        AS cidade,
       s.seller_zip_code_prefix                             AS cep_prefixo,
       count(DISTINCT i.order_id)                           AS qtd_pedidos_atendidos,
       coalesce(sum(i.item_total), 0)::numeric(14,2)        AS receita_total
FROM staging.stg_sellers s
LEFT JOIN staging.stg_order_items i USING (seller_id)
GROUP BY 1, 2, 3, 4;

ALTER TABLE marts.dim_vendedor ADD PRIMARY KEY (vendedor_id);
-- LEFT JOIN de propósito: vendedor cadastrado que nunca vendeu continua na
-- dimensão, com receita 0. Com INNER ele sumiria, e você nunca saberia quantos
-- vendedores estão inativos — que é justamente uma pergunta de negócio.


-- =============================================================================
-- FATOS
-- =============================================================================

-- fct_pedido — grain: um pedido ----------------------------------------------
DROP TABLE IF EXISTS marts.fct_pedido CASCADE;
CREATE TABLE marts.fct_pedido AS
WITH itens AS (
    SELECT order_id,
           count(*)                             AS qtd_itens,
           count(DISTINCT product_id)           AS qtd_produtos_distintos,
           count(DISTINCT seller_id)            AS qtd_vendedores,
           sum(price)::numeric(12,2)            AS valor_produtos,
           sum(freight_value)::numeric(12,2)    AS valor_frete,
           sum(item_total)::numeric(12,2)       AS valor_total
    FROM staging.stg_order_items
    GROUP BY 1
),
pagamentos AS (
    SELECT order_id,
           sum(payment_value)::numeric(12,2)    AS valor_pago,
           max(payment_installments)            AS max_parcelas,
           -- Meio de pagamento principal = o de maior valor no pedido
           (array_agg(payment_type ORDER BY payment_value DESC))[1] AS meio_pagamento_principal,
           count(*)                             AS qtd_pagamentos
    FROM staging.stg_order_payments
    GROUP BY 1
),
-- Uma avaliação por pedido: a MAIS RECENTE. Alguns pedidos têm duas.
avaliacao AS (
    SELECT DISTINCT ON (order_id)
           order_id, review_score, has_comment
    FROM staging.stg_order_reviews
    ORDER BY order_id, created_at DESC NULLS LAST
)
SELECT o.order_id                                           AS pedido_id,
       c.customer_unique_id                                 AS cliente_id,
       o.order_status                                       AS status,
       o.purchased_at,
       o.purchased_at::date                                 AS data_compra,
       o.delivered_customer_at,
       o.estimated_delivery_at,

       -- Métricas de valor
       coalesce(i.qtd_itens, 0)                             AS qtd_itens,
       coalesce(i.qtd_produtos_distintos, 0)                AS qtd_produtos_distintos,
       coalesce(i.qtd_vendedores, 0)                        AS qtd_vendedores,
       coalesce(i.valor_produtos, 0)                        AS valor_produtos,
       coalesce(i.valor_frete, 0)                           AS valor_frete,
       coalesce(i.valor_total, 0)                           AS valor_total,
       p.valor_pago,
       p.max_parcelas,
       p.meio_pagamento_principal,

       -- Métricas de prazo (REGRA DE NEGÓCIO — por isso está aqui, não em staging)
       (o.delivered_customer_at::date - o.purchased_at::date)        AS dias_ate_entrega,
       (o.delivered_customer_at::date - o.estimated_delivery_at::date) AS dias_vs_prometido,
       CASE
           WHEN o.delivered_customer_at IS NULL THEN NULL
           WHEN o.delivered_customer_at::date > o.estimated_delivery_at::date THEN true
           ELSE false
       END                                                  AS is_atrasado,
       CASE
           WHEN o.delivered_customer_at IS NULL THEN 'nao entregue'
           WHEN o.delivered_customer_at::date <  o.estimated_delivery_at::date THEN '1. adiantado'
           WHEN o.delivered_customer_at::date =  o.estimated_delivery_at::date THEN '2. no prazo'
           WHEN o.delivered_customer_at::date <= o.estimated_delivery_at::date + 5  THEN '3. atraso 1-5 dias'
           WHEN o.delivered_customer_at::date <= o.estimated_delivery_at::date + 15 THEN '4. atraso 6-15 dias'
           ELSE '5. atraso > 15 dias'
       END                                                  AS faixa_atraso,

       -- Avaliação
       a.review_score                                       AS nota,
       a.has_comment                                        AS tem_comentario,
       (a.order_id IS NOT NULL)                             AS foi_avaliado
FROM staging.stg_orders o
JOIN staging.stg_customers c USING (customer_id)
LEFT JOIN itens      i USING (order_id)
LEFT JOIN pagamentos p USING (order_id)
LEFT JOIN avaliacao  a USING (order_id);

ALTER TABLE marts.fct_pedido ADD PRIMARY KEY (pedido_id);
CREATE INDEX ix_fct_pedido_cliente ON marts.fct_pedido (cliente_id);
CREATE INDEX ix_fct_pedido_data    ON marts.fct_pedido (data_compra);
CREATE INDEX ix_fct_pedido_status  ON marts.fct_pedido (status);
--
-- TRÊS PONTOS DE MODELAGEM AQUI:
--
-- 1. TODOS OS JOINS SÃO 'LEFT'. Pedido cancelado pode não ter item; pedido sem
--    avaliação existe aos montes. Com INNER JOIN eles sumiriam do fato e sua
--    contagem de pedidos ficaria menor que a realidade — em silêncio.
--
-- 2. AS AGREGAÇÕES ACONTECEM ANTES DO JOIN. As CTEs itens/pagamentos já vêm no
--    grain de pedido. Juntar as tabelas detalhadas direto multiplicaria linhas
--    (3 itens × 2 pagamentos = 6 linhas para um pedido) e inflaria tudo.
--    Este é O erro clássico de modelagem — a "armadilha do fan-out".
--
-- 3. AS REGRAS DE NEGÓCIO VIVEM AQUI. faixa_atraso, is_atrasado, dias_vs_
--    prometido são decisões da empresa, não limpeza de dado. Definidas UMA vez
--    no fato, todo dashboard usa a mesma definição — e ninguém mais discute em
--    reunião se "atrasado" conta o dia da entrega ou não.


-- fct_item_pedido — grain: um item -------------------------------------------
DROP TABLE IF EXISTS marts.fct_item_pedido CASCADE;
CREATE TABLE marts.fct_item_pedido AS
SELECT i.order_id                                           AS pedido_id,
       i.order_item_id                                      AS item_seq,
       c.customer_unique_id                                 AS cliente_id,
       i.product_id                                         AS produto_id,
       i.seller_id                                          AS vendedor_id,
       o.purchased_at::date                                 AS data_compra,
       o.order_status                                       AS status_pedido,
       i.price                                              AS preco,
       i.freight_value                                      AS frete,
       i.item_total                                         AS total,
       -- Peso do frete no valor: métrica de eficiência logística
       round(100.0 * i.freight_value / NULLIF(i.price, 0), 2) AS frete_pct_do_preco
FROM staging.stg_order_items i
JOIN staging.stg_orders o    USING (order_id)
JOIN staging.stg_customers c USING (customer_id);

ALTER TABLE marts.fct_item_pedido ADD PRIMARY KEY (pedido_id, item_seq);
CREATE INDEX ix_fct_item_produto  ON marts.fct_item_pedido (produto_id);
CREATE INDEX ix_fct_item_vendedor ON marts.fct_item_pedido (vendedor_id);
CREATE INDEX ix_fct_item_data     ON marts.fct_item_pedido (data_compra);
-- pedido_id aqui é uma DIMENSÃO DEGENERADA: um identificador que vive no fato
-- sem tabela de dimensão própria, porque não tem atributos além dele mesmo.
-- Termo que aparece em entrevista de engenharia de dados.
--
-- CUIDADO AO SOMAR: valor_frete em fct_pedido e frete em fct_item_pedido NÃO
-- são intercambiáveis. Somar frete no grain de item e comparar com o total do
-- pedido dá o mesmo número aqui — mas em modelos onde o frete é rateado, não
-- dá. Sempre confira o grain antes de somar.

COMMIT;

ANALYZE marts.dim_tempo;
ANALYZE marts.dim_cliente;
ANALYZE marts.dim_produto;
ANALYZE marts.dim_vendedor;
ANALYZE marts.fct_pedido;
ANALYZE marts.fct_item_pedido;
