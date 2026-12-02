-- =============================================================================
--  ENRIQUECIMENTO COM DADOS EXTERNOS
-- =============================================================================
--  raw.ext_*  (extraído por python/)  →  staging  →  marts
--
--  Ordem: rode DEPOIS de 03_marts.sql. O construir_pipeline.sh cuida disso.
--  Pré-requisito: python/extrair_tudo.py já executado.
-- =============================================================================
--
--  POR QUE DADO EXTERNO TAMBÉM PASSA POR raw
--  Mesma disciplina do CSV: o que chega da fonte entra intocado, a limpeza
--  vem depois. Fonte externa muda sem avisar, e ter o bruto guardado é o que
--  permite reprocessar quando você descobrir que a regra estava errada.
--
--  UMA DIFERENÇA: aqui raw NÃO é tudo TEXT.
--  A regra do "tudo TEXT" existia porque CSV não tem tipo — qualquer coluna
--  pode trazer lixo e derrubar o COPY. JSON tem tipo, e o pandas já valida na
--  extração. O princípio é FIDELIDADE À ORIGEM, não "TEXT sempre".
-- =============================================================================

SET client_min_messages = warning;

BEGIN;

-- -----------------------------------------------------------------------------
-- staging.stg_uf — junta IBGE (oficial) com população (Wikipédia)
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_uf CASCADE;
CREATE TABLE staging.stg_uf AS
SELECT u.uf_id::int          AS uf_id,
       u.uf,
       u.uf_nome,
       u.regiao_sigla,
       u.regiao_nome,
       p.populacao::bigint   AS populacao
FROM raw.ext_uf u
LEFT JOIN raw.ext_populacao_uf p
       ON p.uf_nome = u.uf_nome;

ALTER TABLE staging.stg_uf ADD PRIMARY KEY (uf);
-- O JOIN é por NOME, não por sigla — a Wikipédia não traz a sigla.
-- Casar por texto é frágil: um acento diferente e o match falha em silêncio.
-- Por isso o teste de qualidade confere que nenhuma UF ficou sem população.
--
-- LEFT JOIN de propósito: se a Wikipédia mudar e alguma UF não casar, a UF
-- continua existindo com populacao NULL — e o teste denuncia. Com INNER ela
-- sumiria, e você perderia o estado inteiro da análise sem perceber.


-- -----------------------------------------------------------------------------
-- staging.stg_feriados
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS staging.stg_feriados CASCADE;
CREATE TABLE staging.stg_feriados AS
SELECT data::date        AS data,
       trim(nome)        AS nome,
       lower(trim(tipo)) AS tipo
FROM raw.ext_feriados;

ALTER TABLE staging.stg_feriados ADD PRIMARY KEY (data, nome);
-- CHAVE COMPOSTA (data, nome), não só data.
-- Em 2019, Tiradentes e Páscoa caíram ambos em 21 de abril. Dois feriados,
-- mesmo dia. Quem fizer JOIN por data sem agregar antes vai DUPLICAR linhas —
-- exatamente a armadilha da geolocation, em outra roupa.


-- -----------------------------------------------------------------------------
-- marts.dim_uf
-- -----------------------------------------------------------------------------
DROP TABLE IF EXISTS marts.dim_uf CASCADE;
CREATE TABLE marts.dim_uf AS
SELECT uf                                                        AS estado,
       uf_nome                                                   AS estado_nome,
       regiao_sigla                                              AS regiao,
       regiao_nome,
       populacao,
       round(100.0 * populacao / sum(populacao) OVER (), 2)      AS pct_populacao_br
FROM staging.stg_uf;

ALTER TABLE marts.dim_uf ADD PRIMARY KEY (estado);


-- -----------------------------------------------------------------------------
-- marts.dim_tempo — ganha as colunas de feriado
-- -----------------------------------------------------------------------------
ALTER TABLE marts.dim_tempo ADD COLUMN IF NOT EXISTS is_feriado boolean;
ALTER TABLE marts.dim_tempo ADD COLUMN IF NOT EXISTS feriados   text;

-- A agregação com string_agg é OBRIGATÓRIA, não estética: sem ela, o dia
-- 21/04/2019 geraria duas linhas em dim_tempo e a dimensão perderia o grain
-- de "um dia". Colapsar os nomes num campo só preserva a informação sem
-- quebrar a chave.
WITH por_dia AS (
    SELECT data, string_agg(nome, ' / ' ORDER BY nome) AS nomes
    FROM staging.stg_feriados
    GROUP BY data
)
UPDATE marts.dim_tempo t
   SET is_feriado = (p.data IS NOT NULL),
       feriados   = p.nomes
  FROM (SELECT data, nomes FROM por_dia) p
 WHERE p.data = t.data;

-- Dias que não casaram com feriado ficaram NULL; normaliza para false.
UPDATE marts.dim_tempo SET is_feriado = false WHERE is_feriado IS NULL;

CREATE INDEX IF NOT EXISTS ix_dim_tempo_feriado ON marts.dim_tempo (is_feriado);

COMMIT;


-- =============================================================================
--  VIEWS DE ANÁLISE — o que o enriquecimento tornou possível
-- =============================================================================

-- Desempenho por estado, agora NORMALIZADO POR POPULAÇÃO -----------------------
CREATE OR REPLACE VIEW marts.vw_desempenho_uf AS
SELECT u.estado,
       u.estado_nome,
       u.regiao_nome,
       u.populacao,
       count(*)                                              AS pedidos,
       count(DISTINCT f.cliente_id)                          AS clientes,
       round(sum(f.valor_total), 2)                          AS receita,
       round(avg(f.valor_total), 2)                          AS ticket_medio,
       round(avg(f.nota), 2)                                 AS nota_media,
       -- As três métricas que só existem por causa do dado externo:
       round(1000000.0 * count(*)            / u.populacao, 1) AS pedidos_por_milhao_hab,
       round(1000000.0 * count(DISTINCT f.cliente_id) / u.populacao, 1) AS clientes_por_milhao_hab,
       round(sum(f.valor_total)              / u.populacao, 4) AS receita_per_capita
FROM marts.fct_pedido f
JOIN marts.dim_cliente c ON c.cliente_id = f.cliente_id
JOIN marts.dim_uf      u ON u.estado     = c.estado
GROUP BY u.estado, u.estado_nome, u.regiao_nome, u.populacao;

COMMENT ON VIEW marts.vw_desempenho_uf IS
'Desempenho por UF normalizado por populacao. Receita bruta mede tamanho do
 estado; per capita mede PENETRACAO - que e a pergunta de negocio real.';
-- POR QUE ISTO IMPORTA
-- "São Paulo é o maior mercado" é uma observação sobre o tamanho de São Paulo,
-- não sobre o desempenho da empresa. Per capita responde outra coisa:
-- "onde a empresa penetra mais do que o esperado pelo tamanho da população?"
--
-- Estado pequeno com alta penetração é sinal de que algo ali funciona — e é
-- onde a próxima campanha de aquisição rende mais. Este é o tipo de conclusão
-- que só aparece quando você traz dado de fora.


-- Efeito de feriado no volume e no prazo --------------------------------------
CREATE OR REPLACE VIEW marts.vw_efeito_feriado AS
WITH diario AS (
    SELECT t.data,
           t.is_feriado,
           t.fim_de_semana,
           t.feriados,
           count(f.pedido_id)                                        AS pedidos,
           coalesce(sum(f.valor_total), 0)                           AS receita,
           avg(f.dias_ate_entrega) FILTER (WHERE f.status = 'delivered') AS dias_entrega_medio
    FROM marts.dim_tempo t
    LEFT JOIN marts.fct_pedido f ON f.data_compra = t.data
    GROUP BY t.data, t.is_feriado, t.fim_de_semana, t.feriados
)
SELECT CASE WHEN is_feriado    THEN '1. feriado'
            WHEN fim_de_semana THEN '2. fim de semana'
            ELSE                    '3. dia util'
       END                              AS tipo_de_dia,
       count(*)                         AS dias,
       round(avg(pedidos), 1)           AS pedidos_por_dia,
       round(avg(receita), 2)           AS receita_por_dia,
       round(avg(dias_entrega_medio), 2) AS dias_entrega_medio
FROM diario
GROUP BY 1
ORDER BY 1;

COMMENT ON VIEW marts.vw_efeito_feriado IS
'Volume e prazo por tipo de dia. So e possivel porque dim_tempo tem TODOS os
 dias, inclusive os sem venda - dia sem pedido conta como zero, nao some.';
-- A LEFT JOIN de dim_tempo para o fato é o detalhe que faz isto funcionar.
-- Se você agregasse a partir do fato, os dias sem nenhum pedido não
-- apareceriam, e a média de "pedidos por dia" seria calculada só sobre os
-- dias que tiveram pedido — inflada, e errada.

ANALYZE marts.dim_uf;
ANALYZE marts.dim_tempo;
ANALYZE staging.stg_uf;
ANALYZE staging.stg_feriados;
