#!/usr/bin/env bash
# Instalação em um comando, direto do GitHub:
#
#   curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh | sudo bash
#
# Para passar opções:
#   curl -fsSL .../bootstrap.sh | sudo bash -s -- --email voce@m3d.pro --senha equipe:senha
set -euo pipefail
REPO="https://github.com/LACibermedicina/lab.git"
REF="${LAB_REF:-main}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
[[ $EUID -eq 0 ]] || { echo "rode como root: curl ... | sudo bash" >&2; exit 1; }
command -v git >/dev/null || { export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y -qq git; }
echo "==> baixando $REPO ($REF)"
git clone --depth 1 --branch "$REF" "$REPO" "$TMP/lab" >/dev/null 2>&1
cd "$TMP/lab"
exec bash deploy/instalar.sh --ref "$REF" "$@"
