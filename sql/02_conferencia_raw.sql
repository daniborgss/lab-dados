-- =============================================================================
--  CONFERÊNCIA DA CARGA
-- =============================================================================
--  Rodado automaticamente pelo carregar_olist.sh. Compara o que entrou com o
--  que era esperado.
--
--  Conferir contagem depois de carregar não é paranoia — é a diferença entre
--  descobrir um problema agora e descobrir depois de três dias de análise em
--  cima de dado incompleto. Todo pipeline de produção faz isso.
-- =============================================================================

\echo ''
\echo '=== LINHAS CARREGADAS ==='

WITH contagem AS (
    SELECT 'customers'                    AS tabela, count(*) AS linhas,   99441 AS esperado FROM raw.customers
    UNION ALL SELECT 'geolocation',                  count(*), 1000163 FROM raw.geolocation
    UNION ALL SELECT 'order_items',                  count(*),  112650 FROM raw.order_items
    UNION ALL SELECT 'order_payments',               count(*),  103886 FROM raw.order_payments
    UNION ALL SELECT 'order_reviews',                count(*),   99224 FROM raw.order_reviews
    UNION ALL SELECT 'orders',                       count(*),   99441 FROM raw.orders
    UNION ALL SELECT 'products',                     count(*),   32951 FROM raw.products
    UNION ALL SELECT 'sellers',                      count(*),    3095 FROM raw.sellers
    UNION ALL SELECT 'product_category_translation', count(*),      71 FROM raw.product_category_translation
)
SELECT
    tabela,
    to_char(linhas,   'FM999G999G999') AS carregado,
    to_char(esperado, 'FM999G999G999') AS esperado,
    CASE WHEN linhas = esperado THEN 'ok'
         ELSE 'DIVERGENTE (' || (linhas - esperado) || ')'
    END AS situacao
FROM contagem
ORDER BY tabela;

-- -----------------------------------------------------------------------------
-- Primeira olhada nos dados: integridade referencial.
-- Não há FOREIGN KEY declarada na camada raw (de propósito — FK rejeitaria
-- linhas na carga). Então a verificação é manual.
-- -----------------------------------------------------------------------------
\echo ''
\echo '=== INTEGRIDADE (orfaos devem ser 0) ==='

SELECT 'itens sem pedido'      AS verificacao,
       count(*) AS qtd
  FROM raw.order_items i LEFT JOIN raw.orders o USING (order_id)
 WHERE o.order_id IS NULL
UNION ALL
SELECT 'pedidos sem cliente',
       count(*)
  FROM raw.orders o LEFT JOIN raw.customers c USING (customer_id)
 WHERE c.customer_id IS NULL
UNION ALL
SELECT 'itens sem produto',
       count(*)
  FROM raw.order_items i LEFT JOIN raw.products p USING (product_id)
 WHERE p.product_id IS NULL;

-- -----------------------------------------------------------------------------
-- Duas verdades do dataset que valem conhecer desde já, porque elas mudam
-- como você escreve TODA query daqui pra frente.
-- -----------------------------------------------------------------------------
\echo ''
\echo '=== GRAIN DAS TABELAS ==='

SELECT 'pedidos distintos em orders'          AS metrica, count(DISTINCT order_id)::text AS valor FROM raw.orders
UNION ALL
SELECT 'linhas em order_items',                count(*)::text                            FROM raw.order_items
UNION ALL
SELECT 'pedidos distintos em order_items',     count(DISTINCT order_id)::text            FROM raw.order_items
UNION ALL
SELECT 'clientes (customer_id)',               count(DISTINCT customer_id)::text         FROM raw.customers
UNION ALL
SELECT 'pessoas (customer_unique_id)',         count(DISTINCT customer_unique_id)::text  FROM raw.customers;

\echo ''
\echo '>> Se linhas em order_items > pedidos distintos, o grain e ITEM, nao pedido.'
\echo '>> Se customer_id > customer_unique_id, ha clientes que compraram mais de uma vez.'
\echo ''
