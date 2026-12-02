# Comandos

Referência rápida. `make` sem argumento lista todos os alvos:

```bash
cd ~/lab-dados
make
```

---

## Os principais

```bash
cd ~/lab-dados      # rodar a partir da raiz — o make não sobe na árvore de diretórios
make all            # do zero ao relatório
make psql           # abre o banco
make down           # para tudo (dados preservados)
```

---

## Todos os alvos do make

| Comando | O que faz | Depende de |
|---|---|---|
| `make` | Mostra a ajuda | — |
| `make all` | Tudo abaixo, na ordem certa | — |
| `make up` | Sobe Postgres + Jupyter e espera o banco aceitar conexão | — |
| `make load` | `COPY` dos 9 CSVs do Olist para `raw` | `up` + CSVs em `data/raw/` |
| `make extract` | Extrai IBGE, feriados e população (Python) | `up` |
| `make pipeline` | Constrói `staging` → `marts` → roda os testes | `up` + dados em `raw` |
| `make report` | Gera `relatorio/ACHADOS.md` + gráficos | `pipeline` |
| `make test` | Só os 22 testes de qualidade | `pipeline` |
| `make psql` | Abre o `psql` no banco | `up` |
| `make down` | Para os containers (**dados preservados**) | — |
| `make clean` | ⚠️ **APAGA os volumes** — pede confirmação | — |

O make resolve dependência sozinho: `make report` sobe o ambiente, carrega e constrói o pipeline se precisar. Você pede o resultado, não a sequência.

> **`make down` vs `make clean`:** `down` para os containers e você sobe de novo com tudo lá. `clean` destrói os volumes — perde o banco inteiro, inclusive as extrações já feitas. Use `clean` só quando quiser recomeçar do zero de propósito.

---

## Subir os serviços

O padrão sobe só o essencial (~500 MB de RAM). Metabase e MinIO são opt-in:

```bash
docker compose up -d                      # postgres + jupyter        (padrão)
docker compose --profile bi up -d         # + metabase                (~1,5 GB)
docker compose --profile lake up -d       # + minio
docker compose --profile bi --profile lake up -d    # tudo
```

> **Pegadinha dos profiles:** o `--profile` precisa ser repetido em **todo** comando, inclusive no `down`. Um `docker compose down` sem `--profile bi` **não** remove o Metabase — ele fica de pé consumindo RAM.
> ```bash
> docker compose --profile bi down        # derruba só o metabase
> ```

## Acessar cada serviço

| Serviço | Endereço | Login |
|---|---|---|
| **Jupyter** | http://localhost:8888 | token do `.env` (`JUPYTER_TOKEN`) |
| **Metabase** | http://localhost:3000 | você cria na primeira tela |
| **MinIO** | http://localhost:9001 | usuário/senha do `.env` |
| **Postgres** | `localhost:5432` | usuário/senha do `.env` |

As portas escutam só em `127.0.0.1`. Do próprio computador, basta abrir no navegador. **De outra máquina**, abra um túnel SSH primeiro:

```bash
ssh -L 5432:localhost:5432 -L 3000:localhost:3000 \
    -L 8888:localhost:8888 -L 9001:localhost:9001 usuario@servidor
```

**Ao ligar o Metabase no Postgres** (tela inicial de setup):

| Campo | Valor |
|---|---|
| Tipo | PostgreSQL |
| Host | `postgres` ← nome do serviço, **não** `localhost` |
| Porta | `5432` |
| Banco | `lab` |

> Dentro da rede do Docker os containers se enxergam pelo nome do serviço. `localhost` dentro do Metabase é o próprio Metabase. É o erro nº 1 de quem começa.

---

## Se preferir os scripts diretamente

O make só chama estes. Funcionam igual:

```bash
./scripts/carregar_olist.sh              # = make load
./scripts/extrair_externos.sh            # = make extract
./scripts/extrair_externos.sh --sem-cache   # ignora o cache HTTP e rebaixa tudo
./scripts/construir_pipeline.sh          # = make pipeline
./scripts/construir_pipeline.sh --tudo   # recarrega a raw antes
./scripts/gerar_relatorio.sh             # = make report
```

## Docker no dia a dia

```bash
docker compose ps                    # o que está de pé
docker compose logs -f jupyter       # acompanhar um serviço (Ctrl+C sai)
docker compose logs --tail=50 postgres
docker compose restart jupyter
docker compose exec jupyter bash     # terminal dentro do container
```

Se der `permission denied` no socket do Docker, o grupo não está ativo na sessão:

```bash
newgrp docker     # vale para o shell atual; logout/login vale para tudo
```

## psql — o mínimo

```bash
make psql
```

| Comando | O que faz |
|---|---|
| `\dt raw.*` | Lista as tabelas do schema `raw` |
| `\d raw.orders` | Mostra as colunas de uma tabela |
| `\dn` | Lista os schemas |
| `\x` | Alterna saída em coluna (bom para linha larga) |
| `\timing` | Mostra a duração de cada query |
| `\e` | Abre a última query num editor |
| `\i arquivo.sql` | Executa um arquivo |
| `\q` | Sai |

Backup rápido do banco:

```bash
docker compose exec -T postgres pg_dump -U lab lab | gzip > backup_$(date +%F).sql.gz
```

---

## Primeira execução

```bash
cd ~/lab-dados
newgrp docker                    # se der permission denied
cp .env.example .env             # se ainda não existir
openssl rand -base64 24          # gere 3 senhas e cole no .env
nano .env

# baixe os 9 CSVs do Olist no Kaggle e descompacte em data/raw/ (sem subpasta)

make all
```

## Quando algo der errado

| Sintoma | Causa provável |
|---|---|
| `permission denied` no socket | Grupo `docker` inativo → `newgrp docker` |
| Metabase não acha o banco | Host está como `localhost`; use `postgres` |
| `could not open file "/data/raw/..."` | CSV em subpasta, ou falta o bind mount |
| Script diz "camada raw está vazia" | Faltou `make load` |
| Script pula o passo 05 | Faltou `make extract` |
| Container reiniciando em loop | `docker compose logs --tail=50 <serviço>` |
| `down` não removeu tudo | Faltou repetir a flag `--profile` |
| Contagem divergente após a carga | CSV em subpasta ou download incompleto |

Diagnóstico mais detalhado: [`docs/MANUAL.md`](docs/MANUAL.md), Parte 4.

**Operação do ambiente em detalhe:** [`docs/AMBIENTE.md`](docs/AMBIENTE.md)
**Decisões de arquitetura:** [`docs/MANUAL.md`](docs/MANUAL.md)
