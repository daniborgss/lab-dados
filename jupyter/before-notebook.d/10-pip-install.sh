#!/bin/bash
# Roda antes do Jupyter subir, a cada start do container.
# O pip pula o que já está instalado, então restart depois do primeiro é rápido.

# ATENÇÃO: este script é SOURCED pela imagem, não executado. Por isso não tem
# 'set -e' — um exit aqui derruba o processo de inicialização inteiro e o
# container entra em loop de restart, sem Jupyter e sem chance de investigar.
#
# A escolha aqui é deliberada: se o pip falhar, AVISA ALTO e deixa o Jupyter
# subir mesmo assim. Ambiente de estudo quebrado que você consegue abrir para
# depurar é melhor que ambiente que reinicia eternamente.

if [ -f /opt/requirements.txt ]; then
    echo ">> instalando pacotes de /opt/requirements.txt ..."

    # --only-binary=:all: proíbe compilar do código-fonte.
    # Sem isso, um pacote sem wheel para este Python tenta compilar, não acha
    # compilador (ou pg_config, no caso do psycopg2) e falha com um erro de
    # 40 linhas difícil de ler. Com a flag, o erro é curto e direto:
    # "não existe versão compatível" — que é a informação que você precisa.
    if pip install --quiet --no-cache-dir --only-binary=:all: -r /opt/requirements.txt; then
        echo ">> pacotes prontos"
    else
        echo ""
        echo "############################################################"
        echo "## ATENCAO: a instalacao de pacotes FALHOU."
        echo "## O Jupyter vai subir, mas sem as bibliotecas do requirements."
        echo "##"
        echo "## Para investigar, de dentro de um notebook ou terminal:"
        echo "##   pip install --only-binary=:all: -r /opt/requirements.txt"
        echo "##"
        echo "## Causa mais comum: versao fixada no requirements.txt que nao"
        echo "## tem wheel para o Python desta imagem. Confira com:"
        echo "##   python -V"
        echo "############################################################"
        echo ""
    fi
fi
