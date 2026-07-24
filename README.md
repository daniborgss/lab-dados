# lab-dados

Ambiente local de aprendizado de dados: Postgres, MinIO (S3), Metabase e Jupyter, tudo em Docker.

Feito para o plano descrito em [`../plano-ate-setembro-2026.md`](../plano-ate-setembro-2026.md).

```
┌─────────┐    ┌──────────┐    ┌──────────┐
│ Jupyter │───▶│ Postgres │◀───│ Metabase │
│  :8888  │    │  :5432   │    │  :3000   │
└────┬────┘    └──────────┘    └──────────┘
     │         raw → staging → marts
     ▼
┌─────────┐
│  MinIO  │  buckets: raw, staging, curated
│  :9001  │
└─────────┘
```

---

## 1. Instalar o Docker (Arch)

```bash
sudo pacman -S docker docker-compose
sudo systemctl enable --now docker.service

# Poder rodar docker sem sudo
sudo usermod -aG docker $USER
```

> **Faça logout e login** (ou `newgrp docker`) para o grupo valer. Confirme com `docker run --rm hello-world`.

## 2. Configurar

```bash
cd ~/lab-dados
cp .env.example .env
openssl rand -base64 24        # gere uma senha para cada serviço
nano .env                      # e cole nos três campos
```

## 3. Subir

O ambiente é dividido em **profiles** para não comer RAM à toa. Só o essencial sobe por padrão:

```bash
docker compose up -d                      # postgres + jupyter    (~500 MB)
docker compose --profile bi up -d         # + metabase            (~1,5 GB)
docker compose --profile lake up -d       # + minio               (~200 MB)

docker compose ps                         # todos 'running' / 'healthy'
```

Nas semanas de SQL você não precisa de Metabase nem de MinIO — Postgres e `psql` bastam. Suba o Metabase quando for de fato construir dashboard, e derrube depois:

```bash
docker compose --profile bi down          # libera a RAM; postgres/jupyter seguem de pé
```

> **Pegadinha dos profiles:** comandos precisam repetir a flag. Um `docker compose down` sem `--profile bi` **não** remove o Metabase.

A primeira subida baixa as imagens e o Jupyter instala os pacotes do `requirements.txt` — pode levar alguns minutos. Acompanhe com `docker compose logs -f jupyter`.

## 4. Acessar

Se estiver no próprio servidor, é só abrir no navegador. Se estiver no desktop, primeiro abra o túnel SSH:

```bash
ssh -L 5432:localhost:5432 -L 3000:localhost:3000 \
    -L 8888:localhost:8888 -L 9001:localhost:9001 usuario@servidor
```

| Serviço | URL | Login |
|---|---|---|
| Jupyter | http://localhost:8888 | token do `.env` |
| Metabase | http://localhost:3000 | cria na primeira tela |
| MinIO | http://localhost:9001 | usuário/senha do `.env` |
| Postgres | `localhost:5432` | usuário/senha do `.env` |

**Conectar o Metabase ao Postgres** (na tela inicial de setup):

| Campo | Valor |
|---|---|
| Tipo | PostgreSQL |
| Host | `postgres` ← nome do serviço, **não** `localhost` |
| Porta | `5432` |
| Banco | `lab` |

> Dentro da rede Docker, os containers se enxergam pelo **nome do serviço**. `localhost` dentro do Metabase é o próprio Metabase. Esse é o erro nº 1 de quem começa com compose.

---

## 5. Carregar o Olist

Baixe o [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) e descompacte os 9 CSVs **direto em `data/raw/`** (sem subpasta). Depois:

```bash
./scripts/carregar_olist.sh
```

O script confere se os arquivos estão no lugar, se o Postgres está de pé, carrega as 9 tabelas em `raw` e imprime a conferência de linhas e integridade. Leva menos de um minuto — o gargalo é a `geolocation`, com 1 milhão de linhas.

| Arquivo | Papel |
|---|---|
| `sql/01_carga_raw.sql` | DDL + `COPY` das 9 tabelas. Idempotente: pode rodar de novo. |
| `sql/02_conferencia_raw.sql` | Confere contagens, órfãos e o grão de cada tabela. |
| `scripts/carregar_olist.sh` | Orquestra os dois, com validação e mensagens de erro úteis. |

**Por que `COPY` e não pandas:** o `COPY` roda dentro do servidor e lê o arquivo direto do disco (`./data` está montado em `/data` no container). É ordens de magnitude mais rápido que ler para a memória do Python e inserir linha a linha.

**Por que tudo `TEXT`:** se você declarar `review_score INT` e uma linha vier com lixo, o `COPY` aborta a carga inteira. Com `TEXT`, tudo entra e a conversão vira trabalho da camada `staging`, com `CAST` e validação caso a caso. É a razão de existir da camada raw.

### Armadilhas do dataset

Estão documentadas em comentário no `01_carga_raw.sql`, mas as três que mais custam tempo:

- **`order_items` tem grão de ITEM, não de pedido.** Um pedido com 3 produtos vira 3 linhas. `JOIN` com `orders` + `COUNT(*)` infla a contagem de pedidos.
- **`order_payments` também não é 1:1.** Um pedido pago com 2 cartões gera 2 linhas. Some `payment_value` agrupando por `order_id` antes de qualquer coisa.
- **`geolocation` não tem chave única.** O mesmo CEP aparece várias vezes. `JOIN` direto multiplica linhas e destrói toda soma de receita.
- **`customer_id` ≠ `customer_unique_id`.** O primeiro muda a cada compra; a pessoa é o segundo. Confundir os dois faz você concluir que ninguém compra duas vezes.

Depois da carga, a primeira query:

```sql
SELECT order_status, count(*) FROM raw.orders GROUP BY 1 ORDER BY 2 DESC;
```

---

## 6. Comandos do dia a dia

```bash
docker compose up -d              # sobe o essencial (postgres + jupyter)
docker compose --profile bi up -d # sobe também o metabase
docker compose stop               # para (dados preservados)
docker compose down               # remove containers (volumes preservados)
docker compose down -v            # APAGA os volumes — recomeça do zero
docker compose logs -f postgres   # logs de um serviço
docker compose ps                 # status
docker compose restart jupyter    # reinicia um serviço

docker compose exec postgres psql -U lab -d lab     # psql direto

# Backup do banco
docker compose exec postgres pg_dump -U lab lab | gzip > backup_$(date +%F).sql.gz
```

Dentro de um notebook, a conexão já vem pronta por variável de ambiente:

```python
import os, pandas as pd
from sqlalchemy import create_engine

engine = create_engine(os.environ["DATABASE_URL"])
pd.read_sql("SELECT * FROM raw.orders LIMIT 5", engine)
```

---

## 7. Crescer daqui

Quando o projeto pedir — e **só** quando pedir:

- **dbt** para as transformações de `staging` → `marts` (adicione como serviço no compose)
- **Airflow** para orquestrar (use a imagem oficial e o compose que a documentação fornece; nunca monte do zero)
- **PySpark** trocando a imagem do Jupyter por `quay.io/jupyter/pyspark-notebook:latest`

**Não** adicione Kubernetes, Kafka ou cluster Spark multi-node. Nenhuma vaga júnior cobra, e o tempo sai do SQL — que é o que realmente decide seleção.

---

## Estrutura

```
lab-dados/
├── docker-compose.yml
├── .env.example              # modelo versionado
├── .env                      # senhas reais (gitignored)
├── postgres/init/            # SQL que roda na criação do banco
├── jupyter/
│   ├── requirements.txt      # pacotes extras
│   └── before-notebook.d/    # hook de instalação no start
├── scripts/
│   └── carregar_olist.sh     # carga das 9 tabelas na camada raw
├── sql/
│   ├── 01_carga_raw.sql      # DDL + COPY (idempotente)
│   ├── 02_conferencia_raw.sql
│   └── ...                   # suas queries daqui pra frente
├── notebooks/                # seus .ipynb (montado no Jupyter)
└── data/raw/                 # CSVs do Olist (gitignored)
```
