-- =============================================================================
--  ANÁLISE 3 — Onde a empresa penetra mais do que o tamanho do estado explica?
-- =============================================================================
--  Pergunta de negócio: quais mercados estão sub ou sobre-explorados?
--  Para quem: marketing / expansão.
--  Decisão que habilita: onde concentrar orçamento de aquisição.
-- =============================================================================
--
--  Esta é a única análise que depende de DADO EXTERNO (população por UF, via
--  scraping). Sem ela, o máximo que se conclui é "SP é o maior mercado" — que
--  é uma observação sobre o tamanho de São Paulo, não sobre a empresa.
--
--  Pré-requisito: ./scripts/extrair_externos.sh
-- =============================================================================

SELECT estado,
       estado_nome,
       regiao_nome,
       populacao,
       pedidos,
       receita,
       ticket_medio,
       nota_media,
       pedidos_por_milhao_hab,
       receita_per_capita,
       -- Índice de penetração: 1,0 = a UF tem exatamente a fatia de pedidos
       -- que sua população faria esperar. Acima de 1, sobre-indexa.
       round(
           (pedidos::numeric / sum(pedidos) OVER ())
         / nullif(populacao::numeric / sum(populacao) OVER (), 0)
       , 2) AS indice_penetracao,
       -- Volume mínimo para a TAXA ser confiável.
       --
       -- Taxa com denominador pequeno é volátil: um estado com 600 mil
       -- habitantes e 30 pedidos salta ao topo do ranking por causa de meia
       -- dúzia de compras. RR, AC e AP entram nesse caso.
       --
       -- A flag não descarta o estado — ele continua na tabela, e sumir com
       -- ele em silêncio seria pior. Mas o GRÁFICO usa só os confiáveis, para
       -- que um outlier de ruído não domine a escala e esconda o resto.
       (pedidos >= 100) AS volume_suficiente
FROM marts.vw_desempenho_uf
ORDER BY pedidos_por_milhao_hab DESC;

-- COMO LER O ÍNDICE
--   1,00  a UF responde por exatamente a fatia de pedidos esperada pelo seu peso populacional
--   1,50  vende 50% mais do que o tamanho da população explicaria
--   0,60  vende 40% menos — mercado sub-explorado, OU barreira logística
--
-- Índice alto não é automaticamente "bom": pode ser concentração de vendedores
-- na região, frete mais barato, ou viés do próprio dataset. Índice é ponto de
-- partida de investigação, não conclusão.
