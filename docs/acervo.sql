-- Consultas básicas

SELECT * FROM raw.tabela LIMIT 1;

SELECT COUNT(*) FROM raw.tabela;

SELECT coluna, COUNT(*) FROM raw.tabela GROUP BY 1 ORDER BY 2 DESC;


-- Diagnóstico padrão
SELECT COUNT(*)                                 AS linhas,
       COUNT(coluna)                            AS com_valor,
       COUNT(DISTINCT coluna)                   AS distintos,
       COUNT(*) FILTER(WHERE coluna = '')       AS vazias,
       COUNT(*) - COUNT(coluna)                 AS nulos,
       MIN(coluna)                              AS minimo,
       MAX(coluna)                              AS maximo
FROM raw.tabela;


-- Teste de colunas com valor vazio
SELECT COUNT(*) FILTER (WHERE coluna IN ('')) AS vazias
FROM raw.tabela;
-- NULL : desconhecido, sem valor               x IS NULL
-- ''   : string vazia, texto com 0 caractéres  x = ''
-- 0    : o número zero, valor legítmo          x = 0

WITH t (x) AS (VALUES (10), (NULL), (0)) select x from t;
WITH t (x) AS (VALUES (10), (NULL), (0))
SELECT COUNT(*)     AS linhas,        -- 3
       COUNT(x)     AS preenchidos,   -- 2  (o NULL nao conta, o 0 conta)
       SUM(x)       AS soma,          -- 10 (NULL pulado, 0 somado)
       AVG(x)       AS media          -- 5  (10+0)/2, nao /3
FROM t;


-- GRAIN unitário
SELECT COUNT(*) = COUNT(DISTINCT coluna) AS grain,
FROM raw.tabela;


-- GRAIN composto
SELECT COUNT(*) = COUNT(DISTINCT (coluna1, coluna2)) AS grain,
FROM raw.tabela;


-- SOMA
ROUND(SUM(coluna::numeric), 2) AS soma


-- MÉDIA
ROUND(SUM(coluna1::numeric) / COUNT(DISTINCT coluna2), 2) AS valor_medio


-- PORCENTAGEM
ROUND(100.0 * SUM(coluna::numeric) / SUM(SUM(coluna::numeric)) OVER(), 2) AS porcentagem



-- CTE Common Table Expression
-- Tabela temporária que só existe em tempo de execução e deve ser referida em FROM ou por um JOIN
WITH temp_table AS (
   SELECT ... FROM real_table
)
SELECT COUNT(*)
FROM temp_table;



-- Scalar subquery (independente)
-- Roda uma vez e devolve um valor fixo. O FROM da query externa pode ser omitido
SELECT
    (SELECT ... FROM tabela_interna) AS alias
FROM tabela_externa



-- Correlated subquery (correlacionada/dependente)
-- Roda conceitualmente uma vez por linha da query externa. O FROM da query externa NÃO pode ser omitido
SELECT
    (SELECT 1 FROM tabela_interna i WHERE i.coluna = e.coluna) AS alias
FROM tabela_externa e




-- ANTI-JOIN
SELECT (SELECT COUNT(*) FROM a WHERE NOT EXISTS (SELECT 1 FROM b WHERE b.chave = a.chave)) AS so_em_a,
       (SELECT COUNT(*) FROM b WHERE NOT EXISTS (SELECT 1 FROM a WHERE a.chave = b.chave)) AS so_em_b;
-- Os dois zerados = conjuntos idênticos. Se um for diferente de zero,
-- ele te diz de que lado está a sobra.

-- Exemplo de anti-join:
SELECT (SELECT COUNT(*) FROM raw.sellers s
         WHERE NOT EXISTS (SELECT 1 FROM raw.order_items i WHERE i.seller_id = s.seller_id)) AS vendedor_sem_venda,
       (SELECT COUNT(DISTINCT i.seller_id) FROM raw.order_items i
         WHERE NOT EXISTS (SELECT 1 FROM raw.sellers s WHERE s.seller_id = i.seller_id)) AS venda_sem_cadastro;

-- As três formas de escrever um anti-join
-- 1. NOT EXISTS — a mais segura:
SELECT COUNT(*) FROM a WHERE NOT EXISTS (SELECT 1 FROM b WHERE b.k = a.k);

-- 2. LEFT JOIN + IS NULL — a que você usou no exercício 3:
SELECT COUNT(*) FROM a LEFT JOIN b USING (k) WHERE b.k IS NULL;

-- 3. EXCEPT — operação de conjunto, a mais direta semanticamente:
SELECT k FROM a
EXCEPT
SELECT k FROM b;
-- EXCEPT já elimina duplicatas sozinho e lê-se como a própria pergunta ("o que está em a e não em b").
-- Para comparar conjuntos, é a mais expressiva. Para contar linhas órfãs, NOT EXISTS.



ROW_NUMBER() OVER (
    [PARTITION BY partition_expression, ... ]
    ORDER BY sort_expression [ASC | DESC], ...
)
RANK() OVER (
    [PARTITION BY partition_expression, ... ]
    ORDER BY sort_expression [ASC | DESC], ...
)
DENSE_RANK() OVER (
    [PARTITION BY partition_expression, ... ]
    ORDER BY sort_expression [ASC | DESC], ...
)



-- GROUP BY
-- Somente um exercício para entender melhor o funcionamento do GROUP BY

WITH v(uf, ano, valor) AS (VALUES
  ('SP',2017,10),('SP',2017,20),('SP',2018,30),
  ('RJ',2017,40),('RJ',2018,50),('RJ',2018,60))
SELECT uf, ano, valor FROM v ORDER BY uf;

WITH v(uf, ano, valor) AS (VALUES
  ('SP',2017,10),('SP',2017,20),('SP',2018,30),
  ('RJ',2017,40),('RJ',2018,50),('RJ',2018,60))
SELECT uf, SUM(valor) AS soma, COUNT(*) AS linhas FROM v GROUP BY uf ORDER BY uf;

WITH v(uf, ano, valor) AS (VALUES
  ('SP',2017,10),('SP',2017,20),('SP',2018,30),
  ('RJ',2017,40),('RJ',2018,50),('RJ',2018,60))
SELECT uf, ano, SUM(valor) AS soma, COUNT(*) AS linhas FROM v GROUP BY uf, ano ORDER BY uf, ano;

-- GROUP BY colapsa LINHAS. As colunas do GROUP BY se transformam em chaves, ou únicas ou compostas, e sai uma linha por combinação distinta dessa chave, ex: (col1), (col1, col2), (col1, col2, ...). As outras não viram chave nenhuma — elas ou entram numa agregadora ou ficam de fora do SELECT.

-- Aqui na camada raw deste projeto, que não tem constraint nenhuma, toda coluna do SELECT está no GROUP BY ou dentro de uma agregadora. Em camadas que existam PK (primary keys) declarada, se você agrupa pela chave primária de uma tabela, pode selecionar as outras colunas dela sem agregar, porque elas são determinadas pela chave.

-- Acrescentar coluna no GROUP BY faz grupos Menores ou iguais, mais numerosos ou iguais. Se a coluna acrescentada for funcionalmente dependente da que já estava lá, o número de grupos não muda.

-- É o conceito de buckets. As linhas de ENTRADA continuam as mesmas. O que muda é em quantos baldes elas caem. SUM(valor) e COUNT(*) operam dentro de cada balde.

-- E a função agregadora se EXIGIDA a coluna que não está na chave. Quem está na chave sai inteira, porque dentro do grupo ela tem um valor só, por definição. Coluna fora da chave que você queira no SELECT precisa estar dentro de uma agregadora — ou simplesmente não aparece. Não é obrigatório trazer todas.
