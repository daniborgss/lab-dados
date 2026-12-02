-- =============================================================================
--  ANÁLISE 1 — O atraso na entrega derruba a satisfação?
-- =============================================================================
--  Pergunta de negócio: quanto custa, em nota de avaliação, cada dia de atraso?
--  Para quem: operações e logística.
--  Decisão que habilita: quanto vale investir em prazo de entrega.
-- =============================================================================
--
--  REPARE NO TAMANHO DESTA QUERY.
--  Contra a camada raw, a mesma pergunta exigiria uma CTE com quatro NULLIF,
--  dois CAST de data e um CASE de cinco ramos. Aqui são doze linhas, porque
--  `faixa_atraso` e `nota` já vivem prontas em fct_pedido.
--
--  Esse encolhimento é o retorno da camada de marts. E não é só conforto: a
--  regra do que conta como "atraso" está definida em UM lugar, então dois
--  analistas não podem mais chegar a números diferentes para a mesma pergunta.
-- =============================================================================

SELECT faixa_atraso,
       count(*)                                                   AS pedidos,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)          AS pct_dos_pedidos,
       round(avg(nota), 2)                                         AS nota_media,
       round(100.0 * count(*) FILTER (WHERE nota <= 2) / nullif(count(*) FILTER (WHERE nota IS NOT NULL), 0), 1) AS pct_nota_1_2,
       round(avg(dias_ate_entrega), 1)                             AS dias_ate_entrega
FROM marts.fct_pedido
WHERE status = 'delivered'
  AND nota IS NOT NULL
  AND faixa_atraso <> 'nao entregue'
GROUP BY faixa_atraso
ORDER BY faixa_atraso;
