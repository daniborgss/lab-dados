-- =============================================================================
--  ANÁLISE 2 — Os clientes voltam?
-- =============================================================================
--  Pergunta de negócio: qual a taxa de recompra nos meses seguintes à primeira
--  compra, e ela melhora ao longo do tempo?
--  Para quem: crescimento / CRM.
--  Decisão que habilita: investir em aquisição ou em retenção.
-- =============================================================================
--
--  A cohort já está pronta em dim_cliente.coorte_mes, o que elimina duas CTEs.
--  Mas a GRADE continua necessária — o problema das LINHAS AUSENTES não se
--  resolve por modelagem, é matemático: cohort sem atividade num mês não gera
--  linha, e some do denominador.
--
--  Modelagem elimina repetição, não elimina raciocínio.
-- =============================================================================

WITH atividade AS (
    SELECT c.cliente_id,
           c.coorte_mes,
           date_trunc('month', f.purchased_at)::date AS mes_atividade
    FROM marts.fct_pedido f
    JOIN marts.dim_cliente c USING (cliente_id)
    GROUP BY 1, 2, 3
),
tamanho AS (
    SELECT coorte_mes, count(*) AS clientes
    FROM marts.dim_cliente
    GROUP BY 1
),
ultimo_mes AS (
    SELECT max(date_trunc('month', purchased_at)::date) AS fim FROM marts.fct_pedido
),
-- Só coortes que já tiveram tempo de viver os 6 meses da janela
coortes_maduras AS (
    SELECT coorte_mes FROM tamanho, ultimo_mes
    WHERE (EXTRACT(YEAR  FROM age(fim, coorte_mes)) * 12
         + EXTRACT(MONTH FROM age(fim, coorte_mes))) >= 6
),
-- A GRADE: toda coorte madura × todo mês de 0 a 6, exista atividade ou não.
-- Sem isso o denominador encolhe nos meses vazios e a retenção sai inflada.
grade AS (
    SELECT cm.coorte_mes, t.clientes, g.mes_offset
    FROM coortes_maduras cm
    JOIN tamanho t USING (coorte_mes)
    CROSS JOIN generate_series(0, 6) AS g(mes_offset)
),
ativos AS (
    SELECT coorte_mes,
           (EXTRACT(YEAR  FROM age(mes_atividade, coorte_mes)) * 12
          + EXTRACT(MONTH FROM age(mes_atividade, coorte_mes)))::int AS mes_offset,
           count(DISTINCT cliente_id) AS ativos
    FROM atividade
    GROUP BY 1, 2
)
SELECT g.mes_offset,
       count(*)                                                        AS coortes,
       sum(g.clientes)                                                 AS base,
       sum(coalesce(a.ativos, 0))                                      AS clientes_ativos,
       round(100.0 * sum(coalesce(a.ativos, 0)) / sum(g.clientes), 2)   AS retencao_pct
FROM grade g
LEFT JOIN ativos a USING (coorte_mes, mes_offset)
GROUP BY g.mes_offset
ORDER BY g.mes_offset;

-- VERIFICAÇÃO OBRIGATÓRIA: mes_offset 0 tem que dar 100,00 e 'base' tem que
-- ser constante em todas as linhas. Qualquer coisa diferente disso significa
-- denominador errado — não confie no resto do resultado.
