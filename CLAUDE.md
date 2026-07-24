# lab-dados

Ambiente de estudo de dados em Docker: Postgres, MinIO (S3), Metabase, Jupyter. Serve ao plano em `~/plano-ate-setembro-2026.md`.

## Documentos

- `README.md` — uso do dia a dia
- `docs/MANUAL.md` — decisões de arquitetura e guia de reconstrução do zero

## Comandos

```bash
docker compose up -d                    # postgres + jupyter (padrão)
docker compose --profile bi up -d       # + metabase
docker compose --profile lake up -d     # + minio
./scripts/carregar_olist.sh             # carrega as 9 tabelas do Olist na raw

docker compose exec postgres psql -U lab -d lab
```

> Comandos com `--profile` precisam repetir a flag, inclusive no `down`.

## Arquitetura

```
CSV → raw → staging → marts → BI
```

- **raw** — espelho da origem. Tudo `TEXT`, nomes originais (inclusive os erros de digitação do dataset). **Nunca se altera.**
- **staging** — limpeza 1:1 com raw. Tipos corrigidos, nomes padronizados.
- **marts** — modelo dimensional (fatos e dimensões) para consumo do BI.

## Convenções

- Nada de senha em código, notebook ou SQL — sempre via `.env` / variável de ambiente
- `.env` nunca vai para o Git; `.env.example` sempre vai
- SQL versionado em `sql/`, numerado na ordem de execução
- Comentar o **porquê** das decisões no próprio arquivo — o repositório é material de estudo, não só código
- Transformação nova: testar com amostra sintética pequena antes de rodar no volume real

## Armadilhas do dataset Olist

- `order_items` tem grão de **item**, não de pedido — `JOIN` + `COUNT(*)` infla contagem de pedidos
- `order_payments` não é 1:1 com pedido — pagamento dividido gera várias linhas
- `geolocation` não tem chave única — `JOIN` direto multiplica linhas e quebra somas
- `customer_id` muda a cada compra; a pessoa é `customer_unique_id`
- `product_category_translation` não cobre todas as categorias — use `LEFT JOIN`

## Estado

Ambiente pronto e validado (jul/2026). Próxima etapa do plano: semanas de SQL — JOINs e CTEs, depois **window functions**, que são a prioridade.
