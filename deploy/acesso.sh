#!/usr/bin/env bash
#
# "Não consigo entrar." — este script resolve.
#
#   sudo bash /opt/lab-m3d/deploy/acesso.sh
#
# Atualiza, reaplica a configuração, abre o acesso pelo IP enquanto o DNS do
# subdomínio não aponta, confere que o servidor responde de verdade e imprime
# o endereço exato para o primeiro acesso, sem senha.
#
# Opções
#   --criar-admin [EMAIL]   cria o administrador aqui pelo terminal, sem navegador
#   --sem-senha             remove a autenticação básica do nginx
#   --sem-atualizar         não busca versão nova, só conserta e informa
#
set -uo pipefail

ALVO=/opt/lab-m3d
SERVICO=lab-m3d
UNIT="/etc/systemd/system/${SERVICO}.service"

CRIAR=0; EMAIL_ADMIN=""; EXTRA=(); ATUALIZAR=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --criar-admin) CRIAR=1; shift
                   if [[ $# -gt 0 && "$1" != --* ]]; then EMAIL_ADMIN="$1"; shift; fi ;;
    --sem-senha)   EXTRA+=(--sem-senha); shift ;;
    --sem-atualizar) ATUALIZAR=0; shift ;;
    *) shift ;;   # tolera lixo colado
  esac
done

v(){ printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
a(){ printf '\033[1;33m !\033[0m %s\n' "$*"; }
x(){ printf '\033[1;31m x\033[0m %s\n' "$*" >&2; }

[[ $EUID -eq 0 ]] || { x "rode como root: sudo bash $0"; exit 1; }
[[ -d "$ALVO" ]] || {
  x "$ALVO não existe. Instale primeiro:"
  echo "   curl -fsSL https://raw.githubusercontent.com/LACibermedicina/lab/main/deploy/bootstrap.sh | sudo bash"
  exit 1; }

# ------------------------------------------------------------ 1. versão nova
if [[ $ATUALIZAR -eq 1 && -d "$ALVO/.git" ]]; then
  v "Buscando a versão mais recente"
  git -C "$ALVO" fetch --depth 1 origin main >/dev/null 2>&1 \
    && git -C "$ALVO" reset --hard FETCH_HEAD >/dev/null 2>&1 \
    && git -C "$ALVO" clean -fd >/dev/null 2>&1 \
    && echo "    versão $(cat "$ALVO/VERSION" 2>/dev/null || echo '?')" \
    || a "não consegui buscar do GitHub; seguindo com o que está instalado"
  chown -R root:root "$ALVO"; chmod -R a+rX "$ALVO"
fi

# -------------------------------------------- 2. reaplicar toda a configuração
# É aqui que um serviço instalado por versão antiga ganha o diretório de estado
# sem o qual o cadastro não grava e o servidor nem sobe.
v "Reaplicando a configuração do serviço e do nginx"
bash "$ALVO/deploy/instalar.sh" --local --com-ip "${EXTRA[@]+"${EXTRA[@]}"}" >/tmp/acesso-instalar.log 2>&1
SAIDA=$?
if [[ $SAIDA -ne 0 ]]; then
  x "a configuração falhou. Últimas linhas:"
  tail -20 /tmp/acesso-instalar.log >&2
  exit 1
fi
grep -E '^\s+(versão|Porta|serviço ativo)' /tmp/acesso-instalar.log | sed 's/^/  /' || true

# ------------------------------------------------------------ 3. está no ar?
v "Conferindo o servidor"
PORTA="$(sed -n 's/^Environment=LAB_PORT=//p' "$UNIT" 2>/dev/null | head -1 || true)"
PORTA="${PORTA:-8099}"
if ! systemctl is-active --quiet "$SERVICO"; then
  x "o serviço não está ativo. Últimas linhas do log:"
  journalctl -u "$SERVICO" -n 25 --no-pager >&2
  exit 1
fi
ESTADO="$(curl -s --max-time 8 "http://127.0.0.1:${PORTA}/api/estado" || true)"
if [[ -z "$ESTADO" ]]; then
  x "o servidor não respondeu em 127.0.0.1:${PORTA}"
  journalctl -u "$SERVICO" -n 25 --no-pager >&2
  exit 1
fi
echo "    $ESTADO"

# ---- 502: o nginx aponta para a porta onde o serviço realmente está? ----
# Causa clássica aqui: uma reinstalação subiu o serviço noutra porta e o vhost
# ficou apontando para a antiga. O nginx responde, o serviço responde, e mesmo
# assim o visitante vê 502.
VHOSTS=""
for d in /etc/nginx/sites-enabled /etc/nginx/conf.d; do
  [[ -d "$d" ]] || continue
  while IFS= read -r f; do VHOSTS="${VHOSTS}${f}"$'\n'; done < <(
    grep -rlE "proxy_pass[[:space:]]+https?://(127\.0\.0\.1|localhost)" "$d" 2>/dev/null || true)
done

DESENCONTRO=0
while IFS= read -r vh; do
  [[ -n "$vh" ]] || continue
  grep -q "lab" "$vh" 2>/dev/null || continue
  ALVOS="$(sed -nE 's#.*proxy_pass[[:space:]]+https?://(127\.0\.0\.1|localhost):([0-9]+).*#\2#p' "$vh" | sort -u || true)"
  for pa in $ALVOS; do
    if [[ "$pa" != "$PORTA" ]]; then
      DESENCONTRO=1
      a "o nginx em $(basename "$vh") envia para a porta $pa, mas o serviço está na $PORTA"
      if [[ "$vh" == *lab-m3d* ]]; then
        sed -i -E "s#(proxy_pass[[:space:]]+https?://(127\.0\.0\.1|localhost)):[0-9]+#\1:${PORTA}#g" "$vh"
        echo "    corrigido para $PORTA"
      else
        echo "    esse arquivo não é do instalador, então não vou editá-lo."
        echo "    Troque $pa por $PORTA nele e recarregue o nginx."
      fi
    fi
  done
done <<< "$VHOSTS"

if [[ $DESENCONTRO -eq 1 ]]; then
  if nginx -t >/dev/null 2>&1; then
    systemctl reload nginx && echo "    nginx recarregado"
  else
    x "a configuração do nginx ficou inválida; nada foi recarregado:"
    nginx -t 2>&1 | sed 's/^/      /' >&2
  fi
fi

CONTAS="$(printf '%s' "$ESTADO" | sed -n 's/.*"contas": *\([0-9]*\).*/\1/p')"
CONTAS="${CONTAS:-0}"

# -------------------------------------------------- 4. criar admin, se pedido
if [[ $CRIAR -eq 1 ]]; then
  v "Criando o administrador"
  if [[ -n "$EMAIL_ADMIN" ]]; then
    python3 "$ALVO/serve.py" --criar-admin "$EMAIL_ADMIN"
  else
    python3 "$ALVO/serve.py" --criar-admin
  fi
  systemctl restart "$SERVICO"
  CONTAS=1
fi

# ------------------------------------------------------- 5. por onde entrar
IP="$( (hostname -I 2>/dev/null || true) | awk '{print $1}' || true)"
DOM="lab.m3d.pro"
TEM_TLS=0; [[ -d "/etc/letsencrypt/live/${DOM}" ]] && TEM_TLS=1
DNS_OK=0
RES="$( (getent ahostsv4 "$DOM" 2>/dev/null || true) | awk '{print $1}' | sort -u || true)"
for r in $RES; do [[ "$r" == "$IP" ]] && DNS_OK=1; done

echo
echo "================================================================"
if [[ "$CONTAS" -eq 0 ]]; then
  echo " PRIMEIRO ACESSO, SEM SENHA"
  CAMINHO="/inicio.html"
else
  echo " ENTRAR"
  CAMINHO="/entrar.html"
fi
echo
if [[ $TEM_TLS -eq 1 && $DNS_OK -eq 1 ]]; then
  echo "   https://${DOM}${CAMINHO}"
elif [[ $DNS_OK -eq 1 ]]; then
  echo "   http://${DOM}${CAMINHO}"
else
  echo "   http://${IP}${CAMINHO}"
  echo "   (o DNS de ${DOM} ainda não aponta para cá; use o IP por enquanto)"
fi
if [[ -f /etc/nginx/.htpasswd-labm3d ]]; then
  USUARIO_HT="$(cut -d: -f1 /etc/nginx/.htpasswd-labm3d 2>/dev/null | head -1 || true)"
  echo
  a "O nginx pede usuário e senha ANTES de a página carregar."
  echo "   usuário: ${USUARIO_HT:-?}   (a senha é a que você passou em --senha)"
  echo "   Para tirar essa barreira:"
  echo "     sudo bash ${ALVO}/deploy/acesso.sh --sem-senha"
fi
if [[ "$CONTAS" -eq 0 ]]; then
  echo
  echo " Na página, clique em \"Abrir o primeiro acesso\" e crie sua conta."
  echo " Sem navegador, dá para fazer tudo por aqui:"
  echo "     sudo bash ${ALVO}/deploy/acesso.sh --criar-admin seu@email"
else
  echo
  echo " Já existem ${CONTAS} conta(s). Se perdeu a senha:"
  echo "     sudo python3 ${ALVO}/serve.py --criar-admin seu@email"
fi
echo "================================================================"
