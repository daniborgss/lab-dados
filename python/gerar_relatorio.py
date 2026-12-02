#!/usr/bin/env python3
"""Roda as análises, gera os gráficos e escreve o relatório de achados.

Uso:  ./scripts/gerar_relatorio.sh
Saída: relatorio/ACHADOS.md + relatorio/*.png

POR QUE UM SCRIPT, E NÃO UM NOTEBOOK
O relatório precisa ser REGENERÁVEL. Se o dado mudar, você roda de novo e a
versão nova sai igual — mesmas queries, mesmos gráficos, mesma formatação.
Notebook depende de alguém executar as células na ordem certa, e guarda a
saída antiga dentro do arquivo, o que faz o Git registrar diferença mesmo
quando nada mudou de fato.

Explore no notebook. Publique com script.

O QUE ESTE ARQUIVO NÃO FAZ
Não escreve as CONCLUSÕES por você. Ele produz os números e os gráficos, e
deixa marcadores no texto para você preencher a interpretação. Um relatório
sem a frase "portanto a empresa deveria X" não é análise — é uma listagem.
"""

from __future__ import annotations

import logging
import sys
from pathlib import Path

import matplotlib.pyplot as plt
import pandas as pd
from sqlalchemy import text

from lib import db, viz

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
log = logging.getLogger(__name__)

RAIZ = Path(__file__).resolve().parent.parent
DIR_SQL = RAIZ / "sql" / "analises"
DIR_SAIDA = RAIZ / "relatorio"


def rodar(nome_arquivo: str, engine) -> pd.DataFrame:
    """Executa um .sql de sql/analises/ e devolve o resultado.

    O `text()` em volta do SQL não é enfeite — sem ele isto quebra.

    O psycopg2 usa `%s` como marcador de parâmetro, então qualquer `%` no SQL
    (inclusive dentro de COMENTÁRIO) é lido como início de placeholder e
    estoura com "immutabledict is not a sequence" — mensagem que não tem
    relação nenhuma com a causa real.

    Envolver em `text()` faz o SQLAlchemy tratar a string como SQL literal e
    escapar o que precisa. A alternativa seria escrever `%%` em todo lugar,
    o que quebraria o SQL ao rodar direto no psql.
    """
    caminho = DIR_SQL / nome_arquivo
    sql = caminho.read_text(encoding="utf-8")
    df = pd.read_sql(text(sql), engine)
    log.info("%s → %d linhas", nome_arquivo, len(df))
    return df


# =============================================================================
# GRÁFICOS
# =============================================================================
# Forma escolhida ANTES da cor, em cada caso:
#   a1 → barras verticais: comparar magnitude entre poucas categorias ordenadas
#   a2 → linha: mudança ao longo de uma sequência (a queda é a mensagem)
#   a3 → barras horizontais: ranking com rótulo textual longo
# =============================================================================


def grafico_atraso(df: pd.DataFrame) -> Path:
    """Nota média por faixa de atraso."""
    fig, ax = plt.subplots(figsize=(8, 4.5))

    rotulos = [f.split(". ", 1)[-1] for f in df["faixa_atraso"]]
    # Rampa ordinal: a faixa tem ordem natural, e escurecer conforme piora
    # reforça a leitura. Categoria SEM ordem levaria cor única.
    cores = viz.RAMPA_ORDINAL[: len(df)]

    barras = ax.bar(rotulos, df["nota_media"], color=cores, width=0.62)
    viz.rotular_barras(ax, barras, df["nota_media"], fmt="{:.2f}", dy=0.04)

    ax.set_title("Atraso na entrega derruba a nota da avaliação")
    viz.subtitulo(ax, "Nota média (1–5) por faixa de atraso · pedidos entregues e avaliados")
    ax.set_ylabel("nota média")
    ax.set_ylim(0, 5.4)
    ax.set_yticks([0, 1, 2, 3, 4, 5])
    ax.xaxis.grid(False)          # grade só no eixo da medida
    viz.limpar_eixo_y(ax)

    destino = DIR_SAIDA / "a1_atraso_satisfacao.png"
    fig.savefig(destino)
    plt.close(fig)
    return destino


def grafico_retencao(df: pd.DataFrame) -> Path:
    """Curva de retenção — meses 1 em diante.

    O mês 0 é OMITIDO de propósito. Ele é 100% por definição (toda coorte está
    ativa no mês em que nasce), então não carrega informação — e, plotado
    junto, a queda de 100% para ~2% achata os meses 1–6 contra o eixo,
    escondendo exatamente a parte que interessa.

    Omitir ponto sem informação para deixar o resto legível é escolha de
    leitura, não manipulação. O que seria manipulação: cortar o eixo Y sem
    dizer, ou omitir ponto que muda a conclusão. O mês 0 continua declarado
    no subtítulo e na tabela do relatório.
    """
    d = df[df["mes_offset"] >= 1]

    fig, ax = plt.subplots(figsize=(8, 4.5))
    ax.plot(d["mes_offset"], d["retencao_pct"],
            color=viz.AZUL, marker="o", markersize=8,
            markerfacecolor=viz.AZUL, markeredgecolor=viz.SUPERFICIE,
            markeredgewidth=1.5)  # anel da superfície separa marcas sobrepostas

    teto = max(d["retencao_pct"].max() * 1.45, 1.0)

    # Rótulo direto SELETIVO: só o primeiro e o último. Número em todo ponto
    # polui e não acrescenta. O deslocamento vira para BAIXO quando o ponto
    # está alto, para o rótulo não invadir o subtítulo.
    for i in (0, len(d) - 1):
        y = float(d["retencao_pct"].iloc[i])
        acima = y < teto * 0.75
        ax.annotate(f"{y:.1f}%",
                    (d["mes_offset"].iloc[i], y),
                    textcoords="offset points",
                    xytext=(0, 12 if acima else -20),
                    ha="center", va="bottom" if acima else "top",
                    fontsize=9, color=viz.TINTA_SECUNDARIA, fontweight="600")

    # Título DERIVADO do dado, não digitado. Duas razões:
    #   1. honestidade — como o mês 0 saiu do gráfico, um título dizendo
    #      "despenca" afirmaria algo que a curva visível não mostra;
    #   2. durabilidade — título com número fixo mente na primeira vez que o
    #      dado muda, e ninguém percebe.
    pico = float(d["retencao_pct"].max())
    ax.set_title(f"A retenção nunca passa de {pico:.1f}% depois da primeira compra")
    viz.subtitulo(ax, "% da coorte que voltou a comprar · mês 0 = 100% por definição, omitido")
    ax.set_xlabel("meses desde a primeira compra")
    ax.set_ylabel("retenção (%)")
    ax.set_ylim(0, teto)
    ax.set_xticks(d["mes_offset"])
    ax.xaxis.grid(False)
    viz.limpar_eixo_y(ax)

    destino = DIR_SAIDA / "a2_retencao.png"
    fig.savefig(destino)
    plt.close(fig)
    return destino


def grafico_penetracao(df: pd.DataFrame, top: int = 12) -> Path:
    """Penetração por UF — pedidos por milhão de habitantes.

    Só entram UFs com volume suficiente (flag vinda da query). Estado de
    população pequena e poucos pedidos produz taxa volátil que domina a escala
    e achata todo o resto — ruído com aparência de achado.

    Eles continuam na TABELA do relatório. Sumir com dado no gráfico é
    aceitável quando declarado; sumir da análise inteira, não.
    """
    confiaveis = df[df["volume_suficiente"]] if "volume_suficiente" in df else df
    d = confiaveis.nlargest(top, "pedidos_por_milhao_hab").iloc[::-1]

    fig, ax = plt.subplots(figsize=(8, 5.5))
    # Cor única: o comprimento da barra já codifica a magnitude. Variar a cor
    # aqui seria redundante e sugeriria um agrupamento que não existe.
    barras = ax.barh(d["estado"], d["pedidos_por_milhao_hab"],
                     color=viz.AZUL, height=0.62)

    maximo = d["pedidos_por_milhao_hab"].max()
    for barra, valor in zip(barras, d["pedidos_por_milhao_hab"]):
        ax.text(valor + maximo * 0.015, barra.get_y() + barra.get_height() / 2,
                f"{valor:,.1f}".replace(",", "."),
                va="center", fontsize=9, color=viz.TINTA_SECUNDARIA, fontweight="600")

    ax.set_title("Penetração por estado, corrigida pela população")
    viz.subtitulo(ax, "Pedidos por milhão de hab. · só UFs com 100+ pedidos · pop.: Censo 2022 (IBGE)")
    ax.set_xlabel("pedidos por milhão de hab.")
    ax.set_xlim(0, maximo * 1.16)
    ax.yaxis.grid(False)
    ax.spines["bottom"].set_visible(False)
    ax.tick_params(axis="x", length=0)

    destino = DIR_SAIDA / "a3_penetracao_uf.png"
    fig.savefig(destino)
    plt.close(fig)
    return destino


# =============================================================================
# RELATÓRIO
# =============================================================================

def br(valor: float, casas: int = 2) -> str:
    """Formata número no padrão pt-BR: 1.234,56.

    O texto do relatório é lido por pessoas; a tabela é saída técnica. Prosa
    em português usa vírgula decimal — número com ponto num parágrafo em
    português denuncia relatório traduzido de tutorial.
    """
    s = f"{valor:,.{casas}f}"
    return s.replace(",", "\x00").replace(".", ",").replace("\x00", ".")


def tabela_md(df: pd.DataFrame, colunas: list[str] | None = None, n: int = 10) -> str:
    d = df[colunas] if colunas else df
    return d.head(n).to_markdown(index=False, floatfmt=",.2f")


def montar_relatorio(a1, a2, a3, graficos: dict[str, Path]) -> str:
    # Números puxados do resultado, nunca digitados à mão: relatório com número
    # fixo no texto envelhece na primeira reexecução e ninguém percebe.
    melhor = a1.iloc[0]
    pior = a1.iloc[-1]
    queda = melhor["nota_media"] - pior["nota_media"]

    ret_m1 = a2.loc[a2["mes_offset"] == 1, "retencao_pct"]
    ret_m1 = float(ret_m1.iloc[0]) if len(ret_m1) else float("nan")

    # O líder tem que sair das UFs com volume confiável — a tabela inclui
    # todas, mas o texto do resumo não pode destacar ruído de amostra pequena.
    confiaveis = a3[a3["volume_suficiente"]] if "volume_suficiente" in a3 else a3
    lider = (confiaveis if len(confiaveis) else a3).iloc[0]

    return f"""# Achados — análise do marketplace Olist

> Gerado por `python/gerar_relatorio.py`. **Não edite à mão** — os números vêm
> das queries em `sql/analises/` e são reescritos a cada execução.
> Reproduzir: `make all`

---

## Resumo

1. **Entregar atrasado custa {br(queda)} {'ponto' if queda < 2 else 'pontos'} de nota.**
   Pedidos na faixa "{melhor['faixa_atraso'].split('. ', 1)[-1]}" têm nota média
   **{br(melhor['nota_media'])}**; os de "{pior['faixa_atraso'].split('. ', 1)[-1]}",
   **{br(pior['nota_media'])}**. A proporção de avaliações 1–2 vai de
   {br(melhor['pct_nota_1_2'], 1)}% para {br(pior['pct_nota_1_2'], 1)}%.

2. **Praticamente ninguém volta.** A retenção no mês seguinte à primeira compra
   é de **{br(ret_m1, 1)}%**. Este é um negócio de compra única, sustentado por
   aquisição contínua.

3. **A liderança em volume não é liderança em penetração.** Corrigido pela
   população, **{lider['estado_nome']} ({lider['estado']})** lidera com
   {br(lider['pedidos_por_milhao_hab'], 1)} pedidos por milhão de habitantes.

> **⚠️ A PREENCHER — a parte que só você pode escrever**
>
> Os números acima são fatos. Falta o que eles significam e o que fazer com
> eles. Para cada achado, escreva duas frases: *o que isso implica* e *o que a
> empresa deveria fazer*. Sem isso, este documento é uma listagem, não análise.

---

## 1. Atraso na entrega × satisfação

![Nota média por faixa de atraso]({graficos['a1'].name})

{tabela_md(a1)}

**Pergunta:** quanto custa, em nota, cada dia de atraso?
**Para quem:** operações e logística.
**Decisão que habilita:** quanto vale investir em prazo.

> **Ressalva metodológica.** Isto é **correlação**. Pedidos atrasados podem ter
> outras características (vendedor pior, rota mais difícil, produto de menor
> qualidade) que também derrubam a nota. Para afirmar causalidade seria preciso
> comparar pedidos semelhantes em tudo exceto o atraso. Dizer isso numa
> entrevista pega bem; omitir e ser questionado, não.

---

## 2. Retenção por coorte

![Curva de retenção]({graficos['a2'].name})

{tabela_md(a2)}

**Pergunta:** os clientes voltam?
**Para quem:** crescimento / CRM.
**Decisão que habilita:** investir em aquisição ou em retenção.

> **Verificação.** O mês 0 tem que ser exatamente 100% e a coluna `base`
> constante — toda coorte, por definição, está ativa no mês em que nasce.
> Valor diferente disso denuncia denominador errado.
>
> **Limite.** Só entram coortes com 6+ meses de vida. Sem esse filtro, coortes
> recentes — que ainda não tiveram tempo de voltar — derrubariam a ponta da
> curva artificialmente.

---

## 3. Penetração por estado

![Penetração por UF]({graficos['a3'].name})

{tabela_md(a3, ['estado', 'estado_nome', 'populacao', 'pedidos', 'pedidos_por_milhao_hab', 'indice_penetracao', 'volume_suficiente'], n=15)}

**Pergunta:** quais mercados estão sub ou sobre-explorados?
**Para quem:** marketing / expansão.
**Decisão que habilita:** onde concentrar orçamento de aquisição.

> **Como ler o índice.** 1,00 = a UF responde por exatamente a fatia de pedidos
> que seu peso populacional faria esperar. Acima de 1, sobre-indexa.
>
> **Ressalva.** Índice alto não é automaticamente bom: pode refletir
> concentração de vendedores na região, frete mais barato, ou viés do próprio
> dataset. É ponto de partida de investigação, não conclusão.

---

## Reprodutibilidade

```bash
make all     # ambiente → carga → extrações → pipeline → testes → relatório
```

| Camada | Origem |
|---|---|
| `raw` | 9 CSVs do Olist (Kaggle) + APIs do IBGE e BrasilAPI + Wikipédia |
| `staging` | tipagem, limpeza, deduplicação — 1:1 com raw |
| `marts` | modelo estrela: 5 dimensões, 2 fatos |
| análises | `sql/analises/*.sql` |

Qualidade verificada por `sql/04_testes_qualidade.sql` (22 asserções: volume,
unicidade, não-nulo, integridade referencial, faixas, coerência temporal e de
negócio).
"""


def main() -> int:
    DIR_SAIDA.mkdir(exist_ok=True)
    viz.aplicar_estilo()
    engine = db.conectar()

    a1 = rodar("a1_atraso_satisfacao.sql", engine)
    a2 = rodar("a2_retencao_coorte.sql", engine)
    a3 = rodar("a3_penetracao_uf.sql", engine)

    for nome, df in (("a1", a1), ("a2", a2), ("a3", a3)):
        if df.empty:
            log.error("%s voltou vazia — o pipeline foi construído?", nome)
            return 1

    # A verificação da coorte roda aqui, não só no comentário: relatório que
    # se auto-verifica é melhor que relatório com aviso no rodapé.
    m0 = a2.loc[a2["mes_offset"] == 0, "retencao_pct"]
    if len(m0) and abs(float(m0.iloc[0]) - 100.0) > 0.01:
        log.error("coorte: mês 0 deu %.2f%%, deveria ser 100%%. Denominador errado.",
                  float(m0.iloc[0]))
        return 1

    graficos = {
        "a1": grafico_atraso(a1),
        "a2": grafico_retencao(a2),
        "a3": grafico_penetracao(a3),
    }
    for chave, caminho in graficos.items():
        log.info("gráfico %s → %s", chave, caminho.name)

    destino = DIR_SAIDA / "ACHADOS.md"
    destino.write_text(montar_relatorio(a1, a2, a3, graficos), encoding="utf-8")
    log.info("relatório → %s", destino)

    print(f"\nPronto: {destino}")
    print("Agora preencha as seções marcadas com 'A PREENCHER'.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
