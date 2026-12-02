-- =============================================================================
--  TESTES DE QUALIDADE DE DADOS
-- =============================================================================
--  Roda depois de construir staging e marts. Falha ruidosamente se algo
--  estiver errado, em vez de deixar você descobrir três dias depois.
--
--  Executar:  ./scripts/construir_pipeline.sh   (já inclui)
-- =============================================================================
--
--  É ISTO QUE O dbt FAZ POR VOCÊ
--  Os quatro testes padrão do dbt são exatamente os quatro tipos aqui:
--    unique · not_null · relationships (integridade) · accepted_values
--  Escrever à mão uma vez faz você entender o que a ferramenta automatiza —
--  e por que ela existe. Quando migrar para dbt, isso vira YAML de 5 linhas.
--
--  A LÓGICA: cada teste retorna a CONTAGEM DE VIOLAÇÕES. Zero = passou.
--  Testar é sempre perguntar "quantas linhas quebram esta regra?" — nunca
--  "os dados estão bons?".
-- =============================================================================

\echo ''
\echo '=========================================================='
\echo ' TESTES DE QUALIDADE'
\echo '=========================================================='

WITH testes AS (

    -- ---------------------------------------------------------------------
    -- 1. VOLUME — nada se perdeu entre as camadas
    -- ---------------------------------------------------------------------
    SELECT 'volume' AS tipo, 'stg_orders = raw.orders' AS teste,
           (SELECT count(*) FROM raw.orders) - (SELECT count(*) FROM staging.stg_orders) AS violacoes
    UNION ALL
    SELECT 'volume', 'stg_order_items = raw.order_items',
           (SELECT count(*) FROM raw.order_items) - (SELECT count(*) FROM staging.stg_order_items)
    UNION ALL
    SELECT 'volume', 'fct_pedido = stg_orders',
           (SELECT count(*) FROM staging.stg_orders) - (SELECT count(*) FROM marts.fct_pedido)
    UNION ALL
    SELECT 'volume', 'fct_item_pedido = stg_order_items',
           (SELECT count(*) FROM staging.stg_order_items) - (SELECT count(*) FROM marts.fct_item_pedido)

    -- ---------------------------------------------------------------------
    -- 2. UNICIDADE — o grain declarado é o grain real
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'unicidade', 'fct_pedido.pedido_id unico',
           (SELECT count(*) FROM (SELECT pedido_id FROM marts.fct_pedido GROUP BY 1 HAVING count(*) > 1) x)
    UNION ALL
    SELECT 'unicidade', 'dim_cliente.cliente_id unico',
           (SELECT count(*) FROM (SELECT cliente_id FROM marts.dim_cliente GROUP BY 1 HAVING count(*) > 1) x)
    UNION ALL
    SELECT 'unicidade', 'stg_geolocation.zip_code_prefix unico',
           (SELECT count(*) FROM (SELECT zip_code_prefix FROM staging.stg_geolocation GROUP BY 1 HAVING count(*) > 1) x)

    -- ---------------------------------------------------------------------
    -- 3. NÃO-NULO — colunas que nunca podem faltar
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'nao_nulo', 'fct_pedido.cliente_id',
           (SELECT count(*) FROM marts.fct_pedido WHERE cliente_id IS NULL)
    UNION ALL
    SELECT 'nao_nulo', 'fct_pedido.purchased_at',
           (SELECT count(*) FROM marts.fct_pedido WHERE purchased_at IS NULL)
    UNION ALL
    SELECT 'nao_nulo', 'dim_produto.categoria',
           (SELECT count(*) FROM marts.dim_produto WHERE categoria IS NULL)

    -- ---------------------------------------------------------------------
    -- 4. INTEGRIDADE REFERENCIAL — todo fato aponta para dimensão existente
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'integridade', 'fct_pedido -> dim_cliente',
           (SELECT count(*) FROM marts.fct_pedido f
             LEFT JOIN marts.dim_cliente d ON d.cliente_id = f.cliente_id
            WHERE d.cliente_id IS NULL)
    UNION ALL
    SELECT 'integridade', 'fct_item_pedido -> dim_produto',
           (SELECT count(*) FROM marts.fct_item_pedido f
             LEFT JOIN marts.dim_produto d ON d.produto_id = f.produto_id
            WHERE d.produto_id IS NULL)
    UNION ALL
    SELECT 'integridade', 'fct_item_pedido -> dim_vendedor',
           (SELECT count(*) FROM marts.fct_item_pedido f
             LEFT JOIN marts.dim_vendedor d ON d.vendedor_id = f.vendedor_id
            WHERE d.vendedor_id IS NULL)
    UNION ALL
    SELECT 'integridade', 'fct_pedido.data_compra -> dim_tempo',
           (SELECT count(*) FROM marts.fct_pedido f
             LEFT JOIN marts.dim_tempo d ON d.data = f.data_compra
            WHERE d.data IS NULL)

    -- ---------------------------------------------------------------------
    -- 5. VALORES ACEITOS E FAIXAS
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'faixa', 'nota entre 1 e 5',
           (SELECT count(*) FROM marts.fct_pedido WHERE nota IS NOT NULL AND nota NOT BETWEEN 1 AND 5)
    UNION ALL
    SELECT 'faixa', 'valor_total >= 0',
           (SELECT count(*) FROM marts.fct_pedido WHERE valor_total < 0)
    UNION ALL
    SELECT 'faixa', 'preco > 0 em item',
           (SELECT count(*) FROM marts.fct_item_pedido WHERE preco <= 0)
    UNION ALL
    SELECT 'faixa', 'status em lista conhecida',
           (SELECT count(*) FROM marts.fct_pedido
             WHERE status NOT IN ('delivered','shipped','canceled','unavailable',
                                  'invoiced','processing','created','approved'))

    -- ---------------------------------------------------------------------
    -- 6. COERÊNCIA TEMPORAL — datas em ordem lógica
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'temporal', 'entrega nao antecede compra',
           (SELECT count(*) FROM marts.fct_pedido
             WHERE delivered_customer_at IS NOT NULL AND delivered_customer_at < purchased_at)
    UNION ALL
    SELECT 'temporal', 'coorte <= primeira compra',
           (SELECT count(*) FROM marts.dim_cliente WHERE coorte_mes > primeira_compra_em::date)

    -- ---------------------------------------------------------------------
    -- 7. COERÊNCIA DE NEGÓCIO
    -- ---------------------------------------------------------------------
    UNION ALL
    SELECT 'negocio', 'entregue tem data de entrega',
           (SELECT count(*) FROM marts.fct_pedido
             WHERE status = 'delivered' AND delivered_customer_at IS NULL)
    UNION ALL
    SELECT 'negocio', 'receita fct_pedido = receita fct_item',
           (SELECT CASE WHEN abs(coalesce((SELECT sum(valor_total) FROM marts.fct_pedido), 0)
                              - coalesce((SELECT sum(total)       FROM marts.fct_item_pedido), 0)) < 0.01
                        THEN 0 ELSE 1 END)
)
SELECT tipo,
       teste,
       violacoes,
       CASE WHEN violacoes = 0 THEN 'PASSOU' ELSE 'FALHOU' END AS resultado
FROM testes
ORDER BY (violacoes = 0), tipo, teste;

\echo ''
\echo '>> Linhas com FALHOU no topo. violacoes = 0 em todas = pipeline integro.'
\echo ''
\echo '>> ATENCAO ao teste "entregue tem data de entrega": no dataset real do'
\echo '   Olist ele FALHA com um punhado de pedidos. Nao e bug do pipeline - e'
\echo '   sujeira da origem. Teste que falha por causa do dado (e nao do codigo)'
\echo '   e informacao: documente, decida o que fazer, e siga.'
\echo ''
