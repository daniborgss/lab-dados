<!--
  ⚠️ ESTE README É UM ESQUELETO COM SEUS DADOS AINDA POR PREENCHER.

  Tudo entre 《》 depende de você ter rodado `make all` com os dados reais do
  Kaggle. Os números saem de relatorio/ACHADOS.md.

  Apague este comentário quando terminar.
-->

# Análise do marketplace Olist — pipeline de dados e achados de negócio

Pipeline completo em SQL e Python sobre 100 mil pedidos de e-commerce brasileiro:
da ingestão de CSV bruto ao modelo dimensional, com enriquecimento por API e
web scraping, testes automatizados de qualidade e três análises de negócio.

**Stack:** PostgreSQL · Python (pandas, SQLAlchemy) · Docker · Metabase · MinIO

---

## Os achados

### 1. Atrasar a entrega custa 《X,XX》 pontos de avaliação

Pedidos entregues adiantados têm nota média **《4,XX》**; os com mais de 15 dias
de atraso, **《1,XX》**. A proporção de avaliações 1–2 sobe de 《X%》 para 《XX%》.

《Uma frase sobre o que isso implica para o negócio — por exemplo, se avaliação
afeta ranqueamento no marketplace, atraso deixa de ser só custo logístico e vira
custo de aquisição.》

![Nota média por faixa de atraso](relatorio/a1_atraso_satisfacao.png)

> Correlação, não causalidade: pedidos atrasados podem ter outras
> características (vendedor, rota, categoria) que também derrubam a nota.

### 2. Apenas 《X,X%》 dos clientes voltam a comprar no mês seguinte

《Sua frase: o que isso diz sobre o modelo de negócio, e o que fazer a respeito.》

![Curva de retenção](relatorio/a2_retencao.png)

> Só coortes com 6+ meses de maturidade entram na curva, para evitar viés de
> truncamento. O mês 0 é 100% por definição e foi omitido do gráfico.

### 3. Liderar em volume não é liderar em penetração

Corrigido pela população (Censo 2022), 《UF》 lidera com 《XX》 pedidos por milhão
de habitantes — enquanto São Paulo, maior mercado absoluto, aparece em 《XXº》.

《Sua frase: onde a empresa deveria concentrar aquisição, e por quê.》

![Penetração por estado](relatorio/a3_penetracao_uf.png)

> Requer dado externo (população por UF), obtido via API do IBGE e scraping.
> UFs com menos de 100 pedidos ficam fora do gráfico: taxa com denominador
> pequeno é volátil.

**Relatório completo:** [`relatorio/ACHADOS.md`](relatorio/ACHADOS.md)

---

## Rodar

```bash
git clone 《url-do-repositorio》 && cd lab-dados
cp .env.example .env          # e troque as senhas
# baixe o dataset do Kaggle e descompacte os 9 CSVs em data/raw/
make all
```

`make all` sobe os containers, carrega os CSVs, extrai os dados externos,
constrói o pipeline, roda os testes de qualidade e gera o relatório.

Dataset: [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)
(~100 mil pedidos, 2016–2018, 9 tabelas relacionais).

---

## Arquitetura

```
CSVs do Kaggle ─┐
APIs (IBGE,     ├──► raw ──► staging ──► marts ──► análises ──► relatório
BrasilAPI)      │    │         │           │
Wikipédia ──────┘    │         │           └─ 5 dimensões + 2 fatos (modelo estrela)
                     │         └─ tipagem, limpeza, deduplicação (1:1 com raw)
                     └─ espelho fiel da origem, imutável
```

| Camada | Regra |
|---|---|
| **raw** | Espelho da origem. Tudo `TEXT`, nomes originais (inclusive os erros de digitação do dataset). Nunca se altera. |
| **staging** | Limpeza e tipagem, 1:1 com raw. Sem regra de negócio. |
| **marts** | Modelo dimensional. Regras de negócio definidas uma vez, aqui. |

Separar as camadas não é preciosismo. Ao validar o pipeline, a mesma pergunta
respondida contra `raw` e contra `marts` deu **números diferentes**: a consulta
direta descartava pedidos gravados como `DELIVERED` (caixa inconsistente) e
duplicava linhas no `JOIN` com avaliações. Nenhum dos dois erros gerava
mensagem. A camada corrige **uma vez, num lugar só** — e quem escrever a query
errada amanhã obtém o número certo mesmo assim.

### Qualidade

`sql/04_testes_qualidade.sql` roda **22 asserções** a cada construção: volume
entre camadas, unicidade de chave, não-nulo, integridade referencial, faixas
de valor, coerência temporal e coerência de negócio. Cada teste retorna a
contagem de violações — zero significa aprovado.

São as mesmas quatro categorias que o dbt automatiza (`unique`, `not_null`,
`relationships`, `accepted_values`), escritas à mão de propósito.

---

## Estrutura

```
├── docker-compose.yml       Postgres · MinIO · Metabase · Jupyter (com profiles)
├── Makefile                 make all — do zero ao relatório
├── sql/
│   ├── 01_carga_raw.sql     COPY dos 9 CSVs
│   ├── 02_staging.sql       limpeza e tipagem
│   ├── 03_marts.sql         modelo estrela
│   ├── 04_testes_qualidade.sql
│   ├── 05_enriquecimento.sql
│   └── analises/            as 3 análises de negócio
├── python/
│   ├── lib/                 http (retry/cache), db, viz
│   ├── extrair_*.py         IBGE · BrasilAPI · Wikipédia
│   └── gerar_relatorio.py   análises → gráficos → ACHADOS.md
├── relatorio/               saída gerada
└── docs/                    decisões de arquitetura e operação
```

## Decisões técnicas

Documentadas em [`docs/MANUAL.md`](docs/MANUAL.md). As principais:

- **Tudo `TEXT` em raw** — tipo declarado errado aborta o `COPY` inteiro por causa de uma linha ruim; a conversão vira trabalho do staging, onde há controle.
- **`COPY` em vez de pandas** — carga em massa é trabalho do banco.
- **`geolocation` deduplicada em staging** — em raw o mesmo CEP repete dezenas de vezes; qualquer `JOIN` direto multiplica linhas e destrói somas.
- **Dimensão de tempo gerada, não extraída** — dias sem venda precisam existir, senão a série temporal ganha buracos invisíveis.
- **Portas em `127.0.0.1`** — acesso por túnel SSH; Postgres exposto é comprometido em horas.
- **Cliente HTTP com retry, cache e User-Agent identificado** — extração educada e reexecutável.

## Documentação

| Documento | Conteúdo |
|---|---|
| [`COMANDOS.md`](COMANDOS.md) | Folha de consulta: make, serviços, psql, erros comuns |
| [`docs/AMBIENTE.md`](docs/AMBIENTE.md) | Instalação e acesso em detalhe |
| [`docs/MANUAL.md`](docs/MANUAL.md) | Decisões de arquitetura e guia de reconstrução |

---

## Sobre

Projeto de estudo construído por 《seu nome》 entre julho e setembro de 2026,
durante a preparação para a graduação em Ciência de Dados.

《seu-linkedin》 · 《seu-github》
