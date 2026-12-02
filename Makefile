# =============================================================================
#  lab-dados — reprodutibilidade em um comando
# =============================================================================
#  make            mostra esta ajuda
#  make all        do zero ao relatório
#
#  Rodar SEMPRE a partir da raiz do projeto (~/lab-dados), onde este arquivo
#  está. O make procura o Makefile no diretório atual e não sobe na árvore.
#
#  NOMES DOS ALVOS
#  Alvos em inglês, seguindo a convenção do GNU Make: `all` é o alvo padrão
#  por tradição — todo Makefile que você encontrar no mundo tem um. Manter a
#  convenção significa que qualquer pessoa sabe o que `make all` faz sem ler
#  este arquivo. Comentário em português; interface em inglês.
#
#  POR QUE MAKE E NÃO MAIS UM SHELL SCRIPT
#  O make declara DEPENDÊNCIA entre etapas, não sequência. `make report` sabe
#  que precisa do pipeline antes, e o pipeline sabe que precisa da carga. Você
#  pede o que quer; ele descobre a ordem. É o mesmo princípio do Airflow, numa
#  escala que cabe num arquivo.
# =============================================================================

.DEFAULT_GOAL := help
.PHONY: help up down load extract pipeline report all test psql clean

help:
	@echo "lab-dados — rodar a partir de ~/lab-dados"
	@echo ""
	@echo "  make all        do zero ao relatório (tudo abaixo, na ordem)"
	@echo ""
	@echo "  make up         sobe postgres + jupyter"
	@echo "  make load       carrega os 9 CSVs do Olist em raw"
	@echo "  make extract    extrai IBGE, feriados e população (Python)"
	@echo "  make pipeline   constrói staging -> marts -> testes"
	@echo "  make report     roda as análises e gera relatorio/ACHADOS.md"
	@echo ""
	@echo "  make test       só os testes de qualidade"
	@echo "  make psql       abre o psql"
	@echo "  make down       para os containers"
	@echo "  make clean      APAGA os volumes (dados inclusive)"

up:
	docker compose up -d
	@echo "aguardando o postgres aceitar conexão..."
	@until docker compose exec -T postgres pg_isready -q 2>/dev/null; do sleep 2; done
	@echo "pronto."

load: up
	./scripts/carregar_olist.sh

extract: up
	./scripts/extrair_externos.sh

pipeline: up
	./scripts/construir_pipeline.sh

report: pipeline
	./scripts/gerar_relatorio.sh

# A ordem importa: `extract` ANTES de `pipeline`, senão o 05_enriquecimento é
# pulado e a análise 3 (penetração por UF) fica sem a tabela de população.
all: up load extract pipeline report
	@echo ""
	@echo "=========================================="
	@echo " Pronto. Relatório em relatorio/ACHADOS.md"
	@echo "=========================================="

test:
	docker compose exec -T postgres psql -U $${POSTGRES_USER:-lab} -d $${POSTGRES_DB:-lab} \
		-q -f - < sql/04_testes_qualidade.sql

psql:
	docker compose exec postgres psql -U $${POSTGRES_USER:-lab} -d $${POSTGRES_DB:-lab}

down:
	docker compose down

clean:
	@echo "Isto APAGA todos os dados dos volumes."
	@read -p "Digite 'sim' para confirmar: " ok && [ "$$ok" = "sim" ]
	docker compose --profile bi --profile lake down -v
