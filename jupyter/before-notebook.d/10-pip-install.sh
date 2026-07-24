#!/bin/bash
# Roda antes do Jupyter subir, a cada start do container.
# O pip pula o que já está instalado, então restart depois do primeiro é rápido.

set -e

if [ -f /opt/requirements.txt ]; then
    echo ">> instalando pacotes de /opt/requirements.txt ..."
    pip install --quiet --no-cache-dir -r /opt/requirements.txt
    echo ">> pacotes prontos"
fi
