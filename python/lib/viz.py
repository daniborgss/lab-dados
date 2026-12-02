"""Tokens e helpers de visualização.

Os valores de cor não foram escolhidos por gosto — vêm de uma paleta validada
por script contra os critérios que importam: monotonia de luminosidade, gap
entre passos, contraste com a superfície e separação para daltonismo.

REGRAS SEGUIDAS AQUI (e o porquê de cada uma)

1. UMA SÉRIE NÃO TEM LEGENDA. O título já diz o que é. Caixa de legenda para
   uma linha só é ruído.

2. GRADE E EIXOS RECESSIVOS. A grade orienta, não compete. Cinza claro, fino,
   e sempre ATRÁS dos dados.

3. RÓTULO DIRETO E SELETIVO. Número em cima da barra elimina a ida e volta até
   o eixo. Mas número em TODO ponto de uma linha polui — só nos que importam.

4. RAMPA ORDINAL PARA CATEGORIA ORDENADA. Faixa de atraso tem ordem natural;
   escurecer conforme piora reforça a leitura. Para categoria sem ordem, cor
   única — variar a cor sem significado é decoração, e decoração engana.

5. TEXTO NUNCA VESTE A COR DA SÉRIE. Rótulo e eixo usam tinta neutra; a cor
   fica na marca.

6. SUPERFÍCIE EXPLÍCITA. O PNG carrega o próprio fundo, então não muda de
   aparência conforme o tema de quem abre.
"""

from __future__ import annotations

# --- Superfície e tinta -------------------------------------------------------
SUPERFICIE = "#fcfcfb"
TINTA_PRIMARIA = "#0b0b0b"
TINTA_SECUNDARIA = "#52514e"
TINTA_MUDA = "#898781"
GRADE = "#e1e0d9"
EIXO = "#c3c2b7"

# --- Série única --------------------------------------------------------------
AZUL = "#2a78d6"

# --- Rampa ordinal (claro → escuro), validada para superfície clara -----------
# O passo mais claro (#86b6ef) fica em 2,06:1 contra a superfície — acima do
# mínimo de 2:1 exigido para marca ordinal discreta.
RAMPA_ORDINAL = ["#86b6ef", "#5598e7", "#2a78d6", "#1c5cab", "#104281"]


def aplicar_estilo() -> None:
    """Configura o matplotlib com os tokens. Chame uma vez, antes de plotar."""
    import matplotlib

    matplotlib.use("Agg")  # sem display; salva direto em arquivo
    import matplotlib.pyplot as plt

    plt.rcParams.update(
        {
            "figure.facecolor": SUPERFICIE,
            "axes.facecolor": SUPERFICIE,
            "savefig.facecolor": SUPERFICIE,
            "figure.dpi": 140,
            "savefig.bbox": "tight",
            "font.size": 10,
            "font.family": "DejaVu Sans",
            # Eixos: só as duas bordas que orientam. Moldura fechada é ruído.
            "axes.edgecolor": EIXO,
            "axes.linewidth": 0.8,
            "axes.spines.top": False,
            "axes.spines.right": False,
            "axes.labelcolor": TINTA_SECUNDARIA,
            "axes.titlecolor": TINTA_PRIMARIA,
            "axes.titlesize": 12,
            "axes.titleweight": "600",
            "axes.titlelocation": "left",
            # Folga suficiente para o subtítulo caber ENTRE o título e os eixos.
            # Com pad menor os dois se sobrepõem — foi o que aconteceu na
            # primeira renderização. Validador confere cor, não layout: sempre
            # abra o PNG e olhe.
            "axes.titlepad": 30,
            # Grade fina, atrás dos dados
            "axes.grid": True,
            "axes.axisbelow": True,
            "grid.color": GRADE,
            "grid.linewidth": 0.8,
            "xtick.color": TINTA_MUDA,
            "ytick.color": TINTA_MUDA,
            "xtick.labelcolor": TINTA_SECUNDARIA,
            "ytick.labelcolor": TINTA_SECUNDARIA,
            "lines.linewidth": 2.0,
            "lines.markersize": 8,
        }
    )


def subtitulo(ax, texto: str) -> None:
    """Linha de contexto abaixo do título, em tinta secundária.

    Bom título diz o ACHADO ('atraso derruba a nota'), não a mecânica
    ('nota média por faixa'). O subtítulo carrega a mecânica e a fonte.
    """
    ax.text(
        0.0, 1.02, texto,
        transform=ax.transAxes, fontsize=9,
        color=TINTA_MUDA, ha="left", va="bottom",
    )


def rotular_barras(ax, barras, valores, fmt="{:.2f}", dx=0.0, dy=0.0) -> None:
    """Rótulo direto no fim de cada barra — dispensa consultar o eixo."""
    for barra, valor in zip(barras, valores):
        ax.text(
            barra.get_x() + barra.get_width() / 2 + dx,
            barra.get_height() + dy,
            fmt.format(valor),
            ha="center", va="bottom", fontsize=9,
            color=TINTA_SECUNDARIA, fontweight="600",
        )


def limpar_eixo_y(ax) -> None:
    """Remove a linha do eixo Y — a grade horizontal já basta para orientar."""
    ax.spines["left"].set_visible(False)
    ax.tick_params(axis="y", length=0)
