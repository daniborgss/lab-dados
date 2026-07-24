-- =============================================================================
--  Roda automaticamente na PRIMEIRA subida do Postgres (banco vazio).
--  Se editar depois, só reaplica com: docker compose down -v  (apaga os dados)
-- =============================================================================

-- Banco separado para o Metabase guardar dashboards, usuários e configuração.
-- Nunca misture metadados de ferramenta com dados de análise.
CREATE DATABASE metabase;

-- -----------------------------------------------------------------------------
-- Camadas do pipeline, como schemas.
-- Essa separação é a espinha dorsal de qualquer projeto de dados sério e é
-- exatamente o vocabulário que dbt, Databricks e a maioria das empresas usam.
-- -----------------------------------------------------------------------------

-- raw: espelho fiel do arquivo de origem. Tudo TEXT, nada limpo, nada corrigido.
--      Regra de ouro: nunca se altera o raw. Ele é a sua fonte de verdade.
CREATE SCHEMA IF NOT EXISTS raw;

-- staging: tipos corrigidos, nomes padronizados, sujeira tratada.
--          Uma tabela de staging para cada tabela de raw, relação 1:1.
CREATE SCHEMA IF NOT EXISTS staging;

-- marts: o modelo estrela — fatos e dimensões. É daqui que o BI lê.
CREATE SCHEMA IF NOT EXISTS marts;

COMMENT ON SCHEMA raw     IS 'Dados brutos, como vieram da origem. Somente leitura.';
COMMENT ON SCHEMA staging IS 'Dados limpos e tipados. 1:1 com raw.';
COMMENT ON SCHEMA marts   IS 'Modelo dimensional (fatos e dimensoes) para consumo.';
