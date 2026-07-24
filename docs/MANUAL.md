# Manual do lab-dados — como isto foi construído e como reconstruir

> Este documento existe porque montar o ambiente **é** parte do estudo, não preparação para ele. O `README.md` diz *como usar*. Este aqui diz *por que cada coisa é do jeito que é* — que é o que você precisa para reconstruir sozinho, em outra máquina, em outro dataset, ou na frente de um entrevistador.

---

## Antes de tudo: uma ressalva honesta

Ler a explicação de decisões que outra pessoa tomou é aprendizado fraco. Muito mais fraco do que tomar a decisão. Então:

**Este manual não é para ser estudado de capa a capa agora.** Ele é uma referência para quando você for reconstruir. O uso certo é:

1. Rodar o ambiente e fazer SQL (a prioridade real das próximas semanas)
2. Em algum momento — outubro, quando migrar para o servidor — **apagar tudo e refazer do zero**, consultando aqui só quando travar
3. Aí sim você sabe montar

A Parte 2 é escrita para esse dia. O resto é contexto.

E cuidado com a armadilha: acumular documentação bonita é tão confortável e tão improdutivo quanto acumular curso. O que decide sua seleção é window function, não `docker-compose.yml`.

---

# Parte 1 — As decisões e o porquê

## 1.1 Por que Docker, se você sabe instalar nativamente

Você sabe instalar Postgres no Arch. Instalar em container parece um passo a mais, e é. As razões que compensam:

| Razão | Detalhe |
|---|---|
| **É como o mercado roda** | Docker é requisito explícito em vaga de engenharia de dados. Aprender a ferramenta enquanto usa a ferramenta é grátis. |
| **Reversibilidade** | `docker compose down -v` desfaz tudo em 2 segundos. Instalação nativa quebrada custa uma tarde. |
| **Isolamento de versão** | Postgres 16 aqui, Postgres 14 em outro projeto, sem conflito. Nativamente é sofrimento. |
| **O arquivo é o documento** | O `docker-compose.yml` descreve o ambiente inteiro. Alguém clona o repo e reproduz. Instalação nativa vive só na sua cabeça. |

A quarta razão é a mais importante e a menos óbvia. **Infraestrutura declarada em arquivo é o conceito central de DevOps e engenharia de dados moderna** (é a ideia por trás de Terraform, Kubernetes, dbt). O compose é sua primeira exposição a isso.

**Quando NÃO usar container:** quando o overhead importa de verdade (banco de produção com I/O pesado) ou quando você precisa de acesso a hardware específico. Nada disso é seu caso.

## 1.2 Por que profiles

Serviços marcados com `profiles:` não sobem por padrão. Motivação imediata: Metabase roda em JVM e consome 1–1,5 GB independente de estar sendo usado.

Mas o conceito é maior que economia de RAM: **separar o núcleo do opcional.** Em produção você faz o mesmo com ambientes (`dev`, `staging`, `prod`) e com serviços opcionais. É o mesmo mecanismo.

```yaml
metabase:
  profiles: [bi]     # só sobe com --profile bi
```

**A pegadinha:** os comandos precisam repetir a flag. `docker compose down` sem `--profile bi` não remove o Metabase — ele fica de pé e você não entende por quê. Isso pega todo mundo uma vez.

## 1.3 Por que `mem_limit` + `-Xmx` no Metabase

Dois limites porque atuam em camadas diferentes:

- `mem_limit: 1400m` — o **Docker** mata o container se passar disso (cgroup do kernel)
- `JAVA_OPTS: "-Xmx1g"` — a **JVM** se recusa a alocar heap além disso

Só o primeiro: a JVM tenta crescer, bate no teto, e o container morre com OOM. Só o segundo: a JVM respeita o heap mas usa memória fora dele (metaspace, buffers) e estoura mesmo assim. Os dois juntos: a JVM se contém e o Docker é a rede de segurança.

**Padrão geral:** sempre que rodar aplicação JVM em container, defina os dois. Vale para Metabase, Spark, Kafka, Airflow com executor Java.

## 1.4 Por que as portas em `127.0.0.1`

```yaml
ports:
  - "${BIND_ADDR:-127.0.0.1}:5432:5432"
```

A sintaxe `${VAR:-padrão}` é do shell e o compose entende: usa `BIND_ADDR` do `.env`, ou `127.0.0.1` se não existir.

Bind em `0.0.0.0` expõe a porta em todas as interfaces. Num servidor com IP público, um Postgres assim é encontrado por scanner automatizado em horas — não é hipótese, é rotina da internet. O padrão seguro é escutar só em loopback e acessar por túnel SSH:

```bash
ssh -L 5432:localhost:5432 usuario@servidor
```

O túnel cria uma porta 5432 na *sua* máquina que sai pelo SSH e chega em `localhost:5432` **do servidor**. Tráfego criptografado, nada exposto.

**Princípio transferível:** exponha o mínimo, e use túnel em vez de abrir porta. Isso vale para qualquer serviço interno.

## 1.5 Por que `.env` + `.env.example`

O par é padrão de mercado:

- `.env` — senhas reais, **no `.gitignore`**, nunca versionado
- `.env.example` — mesmas chaves com valores falsos, **versionado**

Quem clona o repo vê quais variáveis precisa definir, sem que nenhum segredo tenha ido para o Git. Um `.env` commitado por acidente é o vazamento de credencial mais comum que existe — e o Git guarda para sempre, remover depois não resolve, porque fica no histórico.

## 1.6 Por que schemas `raw` / `staging` / `marts`

Esta é a decisão mais importante do projeto inteiro, e não tem nada a ver com Docker.

```
CSV → raw → staging → marts → BI
```

| Camada | Regra | Conteúdo |
|---|---|---|
| **raw** | Espelho da origem. **Nunca se altera.** | Tudo TEXT, sujeira inclusa, nomes originais (com os erros de digitação) |
| **staging** | Limpeza 1:1 com raw | Tipos corrigidos, nomes padronizados, nulos tratados |
| **marts** | Modelo dimensional | Fatos e dimensões, pronto para o BI |

**Por que raw é sagrado:** se você limpa na entrada e três semanas depois descobre que a regra de limpeza estava errada, precisa recarregar tudo da origem — e a origem pode não existir mais. Com raw intocado, você reescreve o staging e reprocessa em segundos.

**Por que 1:1 entre raw e staging:** rastreabilidade. Qualquer número no dashboard pode ser perseguido até a linha do CSV.

Esse vocabulário — *raw, staging, marts* (ou *bronze, silver, gold*, no dialeto Databricks) — é o mesmo em dbt, Databricks, Snowflake e na maioria das empresas. **Saber explicar isso numa entrevista vale mais que saber qualquer ferramenta.**

## 1.7 Por que tudo `TEXT` na raw

Contra-intuitivo, deliberado:

```sql
review_score TEXT   -- e não INT
```

Se você declara `INT` e uma linha traz `"cinco"`, o `COPY` **aborta a carga inteira**. Você perde 99 mil linhas boas por causa de uma ruim, e descobre depois de 40 segundos de espera.

Com `TEXT`, tudo entra. A conversão vira trabalho do staging, onde você faz caso a caso e **decide** o que fazer com o lixo:

```sql
-- No staging:
CASE WHEN review_score ~ '^\d+$' THEN review_score::INT END AS review_score
```

O `~ '^\d+$'` testa se é só dígito antes de converter. Sem match, vira NULL em vez de explodir.

**Princípio:** falha na ingestão é cara e opaca; falha na transformação é barata e visível. Empurre a validação para onde você tem controle.

## 1.8 Por que `COPY` e não pandas

```sql
COPY raw.orders FROM '/data/raw/olist_orders_dataset.csv' WITH (FORMAT csv, HEADER true);
```

O `COPY` roda **dentro do servidor Postgres**, lendo o arquivo direto do disco. Por isso `./data` está montado em `/data` no container — sem isso o servidor não enxergaria o arquivo.

A alternativa com pandas (`read_csv` + `to_sql`) faz: disco → memória do Python → rede → Postgres, linha a linha. Uma ordem de magnitude mais lento, e come RAM proporcional ao arquivo.

**Regra:** carga em massa é trabalho do banco. Python entra quando precisa de lógica que SQL não faz bem.

## 1.9 Por que índices e `ANALYZE` no fim

Índice é estrutura auxiliar que evita varrer a tabela inteira. Sem `ix_items_order`, todo `JOIN` de `order_items` com `orders` lê as 112 mil linhas.

`ANALYZE` recalcula as estatísticas que o planejador usa para escolher o plano de execução. Depois de uma carga grande as estatísticas estão desatualizadas e o Postgres escolhe planos ruins — você conclui que "SQL é lento" quando o problema é estatística velha.

**Ordem importa:** criar índice *antes* de carregar deixa a carga mais lenta (cada linha inserida atualiza o índice). Carregue primeiro, indexe depois. É por isso que os `CREATE INDEX` estão no fim do arquivo.

## 1.10 Por que `before-notebook.d` em vez de Dockerfile

A imagem do Jupyter suporta scripts em `/usr/local/bin/before-notebook.d/` que rodam antes do serviço subir. Usamos isso para instalar o `requirements.txt`.

**Trade-off consciente:**

| | `before-notebook.d` | Dockerfile próprio |
|---|---|---|
| Editar dependência | edita o txt e reinicia | rebuild da imagem |
| Start do container | mais lento (pip roda) | instantâneo |
| Reprodutibilidade | boa | melhor (imagem fixa) |

Para aprendizado, o primeiro ganha: você mexe em dependência toda hora. Quando o projeto estabilizar, migre para Dockerfile — e aí você aprende a construir imagem, que é o próximo degrau.

---

# Parte 2 — Reconstruir do zero

Feito para o dia em que você apagar tudo e refazer. Faça o máximo sem olhar; consulte a Parte 1 quando travar no *porquê*.

## Passo 0 — Docker

```bash
sudo pacman -S docker docker-compose
sudo systemctl enable --now docker.service
sudo usermod -aG docker $USER
newgrp docker                    # ativa o grupo sem deslogar
docker run --rm hello-world      # confirma
```

> `usermod -aG` só vale em sessão nova. `newgrp docker` abre uma no shell atual — para valer em apps gráficos, precisa de logout/login.

## Passo 1 — Estrutura

```bash
mkdir -p ~/lab-dados/{postgres/init,jupyter/before-notebook.d,notebooks,data/raw,sql,scripts,docs}
cd ~/lab-dados
git init
```

## Passo 2 — Os arquivos, nesta ordem

1. **`.gitignore`** — antes de qualquer coisa, para nunca haver a chance de commitar `.env`
2. **`.env.example`** → copiar para `.env` e trocar as senhas (`openssl rand -base64 24`)
3. **`postgres/init/01-databases.sql`** — cria banco `metabase` e os 3 schemas
4. **`docker-compose.yml`** — os serviços
5. **`jupyter/requirements.txt`** e **`before-notebook.d/10-pip-install.sh`** (com `chmod +x`)
6. **`sql/01_carga_raw.sql`** e **`sql/02_conferencia_raw.sql`**
7. **`scripts/carregar_olist.sh`** (com `chmod +x`)

**A ordem importa em um ponto só:** os scripts de `postgres/init/` rodam **uma única vez**, na criação do volume. Se você subir o Postgres e só depois escrever o script de init, ele não roda. Para forçar: `docker compose down -v` (apaga os dados) e sobe de novo.

## Passo 3 — Validar antes de subir

```bash
docker compose --env-file .env.example config --quiet    # sintaxe do YAML
docker compose --env-file .env.example config --services # o que sobe por padrão
bash -n scripts/carregar_olist.sh                        # sintaxe do bash
```

Usar `--env-file .env.example` valida a interpolação sem tocar no `.env` real.

## Passo 4 — Subir e carregar

```bash
docker compose up -d
docker compose logs -f jupyter     # acompanhar a instalação dos pacotes
# descompactar os CSVs em data/raw/
./scripts/carregar_olist.sh
```

## Passo 5 — Primeiro commit

```bash
git add -A
git status                         # CONFIRMAR que .env não está na lista
git commit -m "ambiente de dados: postgres, minio, metabase, jupyter"
```

O `git status` antes do commit é hábito, não paranoia.

---

# Parte 3 — O que isto ensina (vocabulário de entrevista)

Conceitos que você encostou construindo isto. Se souber explicar cada um em duas frases, já vale mais que a maioria dos candidatos a estágio:

| Conceito | Onde apareceu |
|---|---|
| **Infra como código** | O `docker-compose.yml` descreve o ambiente inteiro em arquivo versionado |
| **Rede de containers** | Metabase acha o banco em `postgres:5432`, não `localhost` — DNS interno do Docker |
| **Volume vs. bind mount** | `postgres_data:` (gerenciado pelo Docker, persiste) vs. `./data:/data` (pasta sua, montada) |
| **Healthcheck e dependência** | `depends_on: condition: service_healthy` — subir na ordem certa não é `sleep 10` |
| **Gestão de segredo** | `.env` fora do Git, `.env.example` dentro |
| **Arquitetura em camadas** | raw → staging → marts (= bronze/silver/gold) |
| **Schema-on-read** | Tudo TEXT na raw, tipagem adiada para o staging |
| **Idempotência** | O script de carga roda N vezes com o mesmo resultado |
| **Grão (grain)** | `order_items` é por item, não por pedido — a origem de metade dos erros de análise |
| **Integridade referencial** | Checar órfão com `LEFT JOIN ... WHERE x IS NULL` |
| **Carga em massa** | `COPY` server-side vs. inserção linha a linha |
| **Planejador de queries** | Índice + `ANALYZE`, e por que indexar depois de carregar |

Se um entrevistador perguntar *"me fala de um projeto seu"*, esta tabela é o roteiro. Não descreva o que instalou — descreva as decisões e os trade-offs. É isso que separa quem seguiu tutorial de quem entendeu.

---

# Parte 4 — Diagnóstico

Erros que você vai encontrar, e como pensar sobre eles.

### `permission denied` no socket do Docker
Grupo `docker` não ativo na sessão. `newgrp docker`, ou logout/login.

### Metabase não acha o banco
Host configurado como `localhost`. Dentro do container, `localhost` é o próprio Metabase. Use o **nome do serviço**: `postgres`.

### Script de `postgres/init/` não rodou
Só executa na criação do volume. Se o banco já existia, foi ignorado. `docker compose down -v` e sobe de novo — **apaga os dados**.

### `could not open file "/data/raw/..." for reading`
O `COPY` roda no servidor, não no seu shell. Confira o bind mount `./data:/data` e teste de dentro:
```bash
docker compose exec postgres ls /data/raw/
```

### Container reiniciando em loop
```bash
docker compose logs --tail=50 <servico>
```
Causa frequente: senha do MinIO com menos de 8 caracteres, ou variável faltando no `.env`.

### `docker compose down` não removeu tudo
Faltou a flag de profile. `docker compose --profile bi --profile lake down`.

### Contagem divergente depois da carga
Comum: CSV em subpasta (`data/raw/olist/`) em vez de direto em `data/raw/`. Ou download incompleto — confira o tamanho do arquivo.

---

# Parte 5 — Como isto foi validado (e por que o método importa)

O ambiente não foi entregue "no escrito". Foi testado assim:

1. **Postgres descartável** — container isolado, sem tocar nos volumes reais
2. **Dados sintéticos** — 9 CSVs gerados com os cabeçalhos exatos do Olist, 2 linhas cada
3. **Caso adversarial** — uma linha com vírgula e quebra de linha dentro do campo, para provar que o parser de CSV aguenta (`order_reviews` tem isso de verdade)
4. **Execução dupla** — rodar o script duas vezes e confirmar que a contagem não muda (idempotência)
5. **Limpeza** — container e arquivos removidos

**Este é o padrão que vale levar para tudo:** testar transformação de dados com uma amostra minúscula e artificial, incluindo os casos ruins de propósito, antes de rodar no volume real. Um erro de digitação em 200 linhas de SQL aparece em 10 segundos com dados falsos, ou em 3 dias de análise errada com dados reais.

Gerar os CSVs sintéticos foi 20 linhas de Python. Rodar o teste, 2 minutos. É o melhor retorno por minuto que existe em trabalho com dados.

---

## Referências no repositório

| Arquivo | Papel |
|---|---|
| `README.md` | Uso do dia a dia — instalar, subir, acessar, carregar |
| `docs/MANUAL.md` | Este documento — as decisões e como reconstruir |
| `docker-compose.yml` | Os serviços, comentados |
| `sql/01_carga_raw.sql` | Carga, com as armadilhas do dataset em comentário |
| `~/plano-ate-setembro-2026.md` | O plano de estudo que este ambiente atende |
| `~/guia-vagas-dados-junior.md` | Requisitos de mercado e escolha do dataset |
