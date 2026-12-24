#!/usr/bin/env bash
#
# Atualiza o lab.m3d.pro para a última versão e reaplica a configuração.
#
#   sudo bash /opt/lab-m3d/deploy/atualizar.sh [branch-ou-tag]
#
# Sem argumento, usa main. Argumentos que não sejam um nome válido de branch
# são ignorados com aviso — colar duas linhas emendadas não quebra mais nada.
#
set -euo pipefail

ALVO=/opt/lab-m3d
SERVICO=lab-m3d
REPO="https://github.com/LACibermedicina/lab.git"
UNIT="/etc/systemd/system/${SERVICO}.service"

passo(){ printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
aviso(){ printf '\033[1;33m !\033[0m %s\n' "$*"; }
erro(){ printf '\033[1;31m x\033[0m %s\n' "$*" >&2; }

[[ $EUID -eq 0 ]] || { erro "rode como root: sudo bash $0"; exit 1; }

# ------------------------------------------------- 1. ler o argumento com cuidado
REF="main"
if [[ $# -gt 0 ]]; then
  if [[ "$1" =~ ^[A-Za-z0-9._/-]+$ ]] && [[ "$1" != "sudo" ]] && [[ "$1" != /* ]]; then
    REF="$1"
  else
    aviso "argumento ignorado: '$1' não é um nome de branch. Usando 'main'."
  fi
  if [[ $# -gt 1 ]]; then aviso "$(($#-1)) argumento(s) extra(s) ignorado(s)."; fi
fi

# ------------------------------------------------- 2. o que está instalado
if [[ ! -d "$ALVO" ]]; then
  erro "$ALVO não existe: o projeto não está instalado."
  echo "    instale com:"
  echo "    curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh | sudo bash"
  exit 1
fi

command -v git >/dev/null || { export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y -qq git; }

if [[ ! -d "$ALVO/.git" ]]; then
  aviso "$ALVO não é um clone git. Refazendo a partir do repositório."
  TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
  git clone --depth 1 --branch "$REF" "$REPO" "$TMP/lab"
  rm -rf "$ALVO.antigo"; mv "$ALVO" "$ALVO.antigo"
  mv "$TMP/lab" "$ALVO"
  echo "    versão anterior guardada em $ALVO.antigo"
else
  V_ANTES="$(cat "$ALVO/VERSION" 2>/dev/null || echo '?')"
  passo "Buscando $REF em $REPO (instalada: $V_ANTES)"
  git -C "$ALVO" remote set-url origin "$REPO"
  if ! git -C "$ALVO" ls-remote --exit-code --heads --tags origin "$REF" >/dev/null 2>&1; then
    erro "o repositório não tem a branch ou tag '$REF'."
    echo "    disponíveis:"
    git -C "$ALVO" ls-remote --heads origin | sed 's#.*refs/heads/#      #'
    exit 1
  fi
  ANTES="$(git -C "$ALVO" rev-parse --short HEAD 2>/dev/null || echo '?')"
  git -C "$ALVO" fetch --depth 1 origin "$REF"
  git -C "$ALVO" reset --hard FETCH_HEAD
  git -C "$ALVO" clean -fd
  DEPOIS="$(git -C "$ALVO" rev-parse --short HEAD)"
  V_DEPOIS="$(cat "$ALVO/VERSION" 2>/dev/null || echo '?')"
  echo "    commit $ANTES -> $DEPOIS"
  if [[ "$V_ANTES" != "$V_DEPOIS" ]]; then
    echo "    versão $V_ANTES -> $V_DEPOIS"
  else
    echo "    versão $V_DEPOIS (sem mudança de versão)"
  fi
fi

chown -R root:root "$ALVO"; chmod -R a+rX "$ALVO"

# ------------------------------------------------- 3. reaplicar a configuração
# O serviço instalado por uma versão antiga pode não ter o diretório de estado
# nem as variáveis que o servidor novo precisa. Rodar o instalador de novo
# acerta o unit, o nginx e o firewall, preservando porta, domínio e senha.
DOMINIO="lab.m3d.pro"
if [[ -f "$UNIT" ]] && ls /etc/nginx/sites-enabled/ >/dev/null 2>&1; then
  D="$(ls /etc/nginx/sites-enabled/ 2>/dev/null | grep -m1 '\.' || true)"
  if [[ -n "$D" && "$D" != "default" ]]; then DOMINIO="$D"; fi
fi

ARGS=(--dominio "$DOMINIO" --ref "$REF" --local)
if [[ -f /etc/nginx/.htpasswd-labm3d ]]; then aviso "autenticação básica do nginx mantida"; fi

passo "Reaplicando a configuração"
bash "$ALVO/deploy/instalar.sh" "${ARGS[@]}"

# ------------------------------------------------- 4. conferir
passo "Conferindo"
if systemctl is-active --quiet "$SERVICO"; then
  PORTA="$(sed -n 's/^Environment=LAB_PORT=//p' "$UNIT" | head -1 || true)"
  CODIGO="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://127.0.0.1:${PORTA}/api/estado" || echo 000)"
  if [[ "$CODIGO" == "200" ]]; then
    echo "    módulo de contas respondendo:"
    curl -s --max-time 8 "http://127.0.0.1:${PORTA}/api/estado" | sed 's/^/      /'
    echo
  else
    aviso "/api/estado respondeu $CODIGO — o servidor pode estar numa versão sem contas"
  fi
  python3 "$ALVO/serve.py" --diagnostico 2>/dev/null || true
else
  erro "o serviço não subiu"
  journalctl -u "$SERVICO" -n 25 --no-pager
  exit 1
fi
