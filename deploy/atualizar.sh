#!/usr/bin/env bash
# Puxa a última versão do GitHub e reinicia o serviço.
#   sudo bash deploy/atualizar.sh [branch]
set -euo pipefail
ALVO=/opt/lab-m3d
REF="${1:-main}"
[[ $EUID -eq 0 ]] || { echo "rode como root" >&2; exit 1; }
[[ -d "$ALVO" ]] || { echo "não instalado; rode o bootstrap primeiro" >&2; exit 1; }

if [[ -d "$ALVO/.git" ]]; then
  ANTES="$(git -C "$ALVO" rev-parse --short HEAD 2>/dev/null || echo '?')"
  git -C "$ALVO" fetch --depth 1 origin "$REF"
  git -C "$ALVO" reset --hard "origin/${REF}"
  git -C "$ALVO" clean -fd
  DEPOIS="$(git -C "$ALVO" rev-parse --short HEAD)"
  echo "==> $ANTES -> $DEPOIS"
else
  echo "==> $ALVO não é um clone git; use --local no instalador ou reinstale" >&2
  exit 1
fi

chown -R root:root "$ALVO"; chmod -R a+rX "$ALVO"
systemctl restart lab-m3d
sleep 1
if systemctl is-active --quiet lab-m3d; then
  echo "==> atualizado e no ar"
else
  journalctl -u lab-m3d -n 20 --no-pager
  exit 1
fi
