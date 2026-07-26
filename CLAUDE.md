# lab-dados

Ambiente de estudo de dados em Docker: Postgres, MinIO (S3), Metabase, Jupyter. Serve ao plano em `~/plano-ate-setembro-2026.md`.

## Documentos

- `README.md` — uso do dia a dia
- `COMANDOS.md` — folha de consulta (make, serviços, psql, erros comuns)
- `docs/MANUAL.md` — decisões de arquitetura e guia de reconstrução do zero

## Comandos

```bash
docker compose up -d                    # postgres + jupyter (padrão)
docker compose --profile bi up -d       # + metabase
docker compose --profile lake up -d     # + minio

./scripts/carregar_olist.sh             # 9 tabelas do Olist -> raw
./scripts/extrair_externos.sh           # IBGE, feriados, população -> raw.ext_*
./scripts/construir_pipeline.sh         # raw -> staging -> marts -> testes

docker compose exec postgres psql -U lab -d lab
```

> Comandos com `--profile` precisam repetir a flag, inclusive no `down`.

## Arquitetura

```
CSV + APIs/scraping → raw → staging → marts → BI
```

- **raw** — espelho da origem. Tudo `TEXT`, nomes originais (inclusive os erros de digitação do dataset). **Nunca se altera.**
- **staging** — limpeza 1:1 com raw. Tipos corrigidos, nomes padronizados.
- **marts** — modelo dimensional para consumo do BI: `dim_cliente`, `dim_produto`, `dim_vendedor`, `dim_tempo`, `dim_uf`, `fct_pedido`, `fct_item_pedido`.

Dados externos entram por `python/` e pousam em `raw.ext_*`, seguindo a mesma disciplina.

## Convenções

- Nada de senha em código, notebook ou SQL — sempre via `.env` / variável de ambiente
- `.env` nunca vai para o Git; `.env.example` sempre vai
- SQL versionado em `sql/`, numerado na ordem de execução
- Comentar o **porquê** das decisões no próprio arquivo — o repositório é material de estudo, não só código
- Transformação nova: testar com amostra sintética pequena antes de rodar no volume real

## Armadilhas do dataset Olist

- `order_items` tem grain de **item**, não de pedido — `JOIN` + `COUNT(*)` infla contagem de pedidos
- `order_payments` não é 1:1 com pedido — pagamento dividido gera várias linhas
- `geolocation` não tem chave única — `JOIN` direto multiplica linhas e quebra somas
- `customer_id` muda a cada compra; a pessoa é `customer_unique_id`
- `product_category_translation` não cobre todas as categorias — use `LEFT JOIN`

## Documentação

`COMANDOS.md` é a referência rápida; `docs/MANUAL.md` traz as decisões de arquitetura; `docs/AMBIENTE.md`, a operação.

**Material de estudo vive fora deste repositório**, num vault separado. Este repo guarda só o que é do projeto — não trazer exercícios, gabaritos ou notas para cá.

## Estado

> **Não confie nesta seção para saber se o pipeline rodou.** Ela é um instantâneo e
> envelhece; o banco é a fonte da verdade. **Verifique antes de afirmar qualquer coisa
> sobre o estado dos dados** — em 25/07/2026 um agente afirmou que o projeto estava
> bloqueado nos CSVs porque leu aqui, quando o pipeline já tinha rodado por completo.

Como verificar, em ordem de custo:

```bash
ls data/raw/*.csv | wc -l                       # 9 = CSVs do Olist presentes
docker compose ps                               # containers no ar?
make test                                       # a suíte de qualidade, 22 testes
```

E para contagem por camada — `COUNT(*)`, nunca `pg_stat_user_tables.n_live_tup`,
que é estimativa e já enganou:

```sql
SELECT 'fct_pedido' t, COUNT(*) FROM marts.fct_pedido
UNION ALL SELECT 'stg_orders', COUNT(*) FROM staging.stg_orders
UNION ALL SELECT 'raw.orders', COUNT(*) FROM raw.orders;
```

Volumes esperados com o dataset completo: 99.441 pedidos, 112.650 itens,
1.000.163 linhas de `geolocation`, 27 UFs, 48 feriados.

`make test` deve dar **21 de 22 passando**. A única falha legítima é
`entregue tem data de entrega` (8 pedidos) — sujeira da origem, não bug do pipeline.
Qualquer falha diferente dessa é regressão de verdade.

### Onde o projeto está (atualizar ao mudar)

**Atualizado em 25/07/2026.** Material das 7 semanas escrito e testado. Pipeline
completo executado com dados reais; `marts` populado, relatório e PNGs em
`relatorio/` gerados do dado real.

**Pendente, e só o usuário pode fazer:** os marcadores `《》` no `README.md` e o bloco
`A PREENCHER` em `relatorio/ACHADOS.md` — são os números da análise, a frase de
interpretação de cada achado, nome e links. Sem isso o README não serve como portfólio.
Para localizar o que falta:

```bash
grep -rn '《\|A PREENCHER' README.md relatorio/ACHADOS.md
```

**Em curso:** estudo de SQL pelos exercícios (semanas 1–2), com VS Code + extensão
`ms-ossdata.vscode-pgsql` conectada em `localhost:5432`.

### Manutenção deste arquivo

Este projeto é longo. Para o `CLAUDE.md` não virar armadilha:

- **Nunca registrar aqui fato derivável do repo ou do banco.** Contagem de linhas,
  lista de arquivos, o que já rodou — tudo isso se descobre com um comando, e a cópia
  escrita apodrece. Registrar o comando, não o resultado.
- O que **pertence** aqui: decisões de arquitetura e o porquê delas, convenções,
  armadilhas do dataset, e o bloco "Onde o projeto está" acima.
- **Atualizar ao fim de uma sessão que mude o estado do projeto** — pipeline executado,
  camada nova, convenção decidida, pendência resolvida ou criada. Datar a mudança e
  apagar o que deixou de valer, em vez de empilhar.
- Contradição entre este arquivo e o repo/banco: **o repo e o banco ganham.** Corrigir
  o `CLAUDE.md` na hora, não depois.
- Detalhe de aprendizado, nota de estudo e sugestão de commit vão para o vault de
  estudo (caminho na memória, **nunca** citado aqui — este arquivo é versionado).

Referência de comandos: `COMANDOS.md`.