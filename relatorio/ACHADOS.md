# Achados — análise do marketplace Olist

> Gerado por `python/gerar_relatorio.py`. **Não edite à mão** — os números vêm
> das queries em `sql/analises/` e são reescritos a cada execução.
> Reproduzir: `make all`

---

## Resumo

1. **Entregar atrasado custa 2,56 pontos de nota.**
   Pedidos na faixa "adiantado" têm nota média
   **4,29**; os de "atraso > 15 dias",
   **1,73**. A proporção de avaliações 1–2 vai de
   9,2% para 78,3%.

2. **Praticamente ninguém volta.** A retenção no mês seguinte à primeira compra
   é de **0,5%**. Este é um negócio de compra única, sustentado por
   aquisição contínua.

3. **A liderança em volume não é liderança em penetração.** Corrigido pela
   população, **São Paulo (SP)** lidera com
   939,9 pedidos por milhão de habitantes.

> **⚠️ A PREENCHER — a parte que só você pode escrever**
>
> Os números acima são fatos. Falta o que eles significam e o que fazer com
> eles. Para cada achado, escreva duas frases: *o que isso implica* e *o que a
> empresa deveria fazer*. Sem isso, este documento é uma listagem, não análise.

---

## 1. Atraso na entrega × satisfação

![Nota média por faixa de atraso](a1_atraso_satisfacao.png)

| faixa_atraso        |   pedidos |   pct_dos_pedidos |   nota_media |   pct_nota_1_2 |   dias_ate_entrega |
|:--------------------|----------:|------------------:|-------------:|---------------:|-------------------:|
| 1. adiantado        |     88163 |             92.00 |         4.29 |           9.20 |              10.80 |
| 2. no prazo         |      1280 |              1.30 |         4.03 |          12.40 |              19.10 |
| 3. atraso 1-5 dias  |      2722 |              2.80 |         2.99 |          41.10 |              24.30 |
| 4. atraso 6-15 dias |      2479 |              2.60 |         1.74 |          78.20 |              33.50 |
| 5. atraso > 15 dias |      1180 |              1.20 |         1.73 |          78.30 |              56.30 |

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

![Curva de retenção](a2_retencao.png)

|   mes_offset |   coortes |      base |   clientes_ativos |   retencao_pct |
|-------------:|----------:|----------:|------------------:|---------------:|
|         0.00 |     19.00 | 71,186.00 |         71,186.00 |         100.00 |
|         1.00 |     19.00 | 71,186.00 |            350.00 |           0.49 |
|         2.00 |     19.00 | 71,186.00 |            250.00 |           0.35 |
|         3.00 |     19.00 | 71,186.00 |            188.00 |           0.26 |
|         4.00 |     19.00 | 71,186.00 |            185.00 |           0.26 |
|         5.00 |     19.00 | 71,186.00 |            143.00 |           0.20 |
|         6.00 |     19.00 | 71,186.00 |            133.00 |           0.19 |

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

![Penetração por UF](a3_penetracao_uf.png)

| estado   | estado_nome        |   populacao |   pedidos |   pedidos_por_milhao_hab |   indice_penetracao | volume_suficiente   |
|:---------|:-------------------|------------:|----------:|-------------------------:|--------------------:|:--------------------|
| SP       | São Paulo          |    44411238 |     41742 |                   939.90 |                1.92 | True                |
| RJ       | Rio de Janeiro     |    16055174 |     12850 |                   800.40 |                1.63 | True                |
| DF       | Distrito Federal   |     2817381 |      2142 |                   760.30 |                1.55 | True                |
| MG       | Minas Gerais       |    20539989 |     11639 |                   566.70 |                1.16 | True                |
| ES       | Espírito Santo     |     3833712 |      2032 |                   530.00 |                1.08 | True                |
| RS       | Rio Grande do Sul  |    10882965 |      5466 |                   502.30 |                1.03 | True                |
| SC       | Santa Catarina     |     7610361 |      3634 |                   477.50 |                0.98 | True                |
| PR       | Paraná             |    11444380 |      5047 |                   441.00 |                0.90 | True                |
| GO       | Goiás              |     7056495 |      2022 |                   286.50 |                0.59 | True                |
| MS       | Mato Grosso do Sul |     2757013 |       716 |                   259.70 |                0.53 | True                |
| MT       | Mato Grosso        |     3658649 |       907 |                   247.90 |                0.51 | True                |
| BA       | Bahia              |    14141626 |      3382 |                   239.20 |                0.49 | True                |
| TO       | Tocantins          |     1511460 |       280 |                   185.30 |                0.38 | True                |
| PE       | Pernambuco         |     9058931 |      1653 |                   182.50 |                0.37 | True                |
| RO       | Rondônia           |     1581196 |       252 |                   159.40 |                0.33 | True                |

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
