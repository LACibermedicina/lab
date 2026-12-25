#!/usr/bin/env bash
#
# Grava as credenciais de login com Google e Apple, sem deixá-las no histórico.
#
#   sudo bash /opt/lab-m3d/deploy/credenciais.sh
#
# Os valores vão para /etc/lab-m3d.env, com permissão 600, lido pelo systemd.
# Explicação de onde obter cada um: deploy/oauth.md
#
set -uo pipefail

ENV=/etc/lab-m3d.env
UNIT=/etc/systemd/system/lab-m3d.service
SERVICO=lab-m3d

v(){ printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
a(){ printf '\033[1;33m !\033[0m %s\n' "$*"; }
x(){ printf '\033[1;31m x\033[0m %s\n' "$*" >&2; }

[[ $EUID -eq 0 ]] || { x "rode como root: sudo bash $0"; exit 1; }
[[ -f "$UNIT" ]] || { x "o serviço não está instalado. Rode antes o deploy/instalar.sh"; exit 1; }

atual(){ [[ -f "$ENV" ]] && sed -n "s/^$1=//p" "$ENV" | head -1 || true; }

pergunta(){   # nome, descrição, valor atual
  # O texto da pergunta vai para a saída de erro; só o valor vai para a padrão,
  # senão a pergunta seria capturada junto e acabaria gravada no arquivo.
  local nome="$1" desc="$2" tem="$3" resp=""
  if [[ -n "$tem" ]]; then
    printf '  %s\n  atual: %s…%s  (Enter mantém, "-" apaga)\n  > ' \
      "$desc" "${tem:0:6}" "${tem: -4}" >&2
  else
    printf '  %s\n  (Enter deixa em branco)\n  > ' "$desc" >&2
  fi
  read -r resp
  printf '\n' >&2
  if [[ -z "$resp" ]]; then printf '%s' "$tem"
  elif [[ "$resp" == "-" ]]; then printf ''
  else printf '%s' "$resp"; fi
}

v "Endereço público do site"
echo "  Precisa ser https, com domínio real. Google e Apple recusam IP e http."
BASE="$(atual LAB_BASE)"; BASE="${BASE:-https://lab.m3d.pro}"
printf '  atual: %s\n  > ' "$BASE"; read -r r; [[ -n "$r" ]] && BASE="$r"
BASE="${BASE%/}"
if [[ "$BASE" != https://* ]]; then
  a "esse endereço não é https. Os botões não vão funcionar até que seja."
fi

v "Firebase  (opcional, e recomendado se você já usa Firebase)"
echo "  Com Firebase configurado, ele conduz o login e as duas chaves abaixo"
echo "  substituem as do Google e da Apple — que podem ficar em branco."
echo "  Console do Firebase → Configurações do projeto → Seus aplicativos (Web)."
echo "  Em Authentication → Settings → Authorized domains, acrescente:"
echo "      ${BASE#https://}"
echo
FBPROJ="$(pergunta LAB_FIREBASE_PROJECT 'Project ID' "$(atual LAB_FIREBASE_PROJECT)")"
FBKEY="$(pergunta LAB_FIREBASE_APIKEY 'Web API Key' "$(atual LAB_FIREBASE_APIKEY)")"
FBAPP="$(pergunta LAB_FIREBASE_APPID 'App ID' "$(atual LAB_FIREBASE_APPID)")"
FBSEND="$(pergunta LAB_FIREBASE_SENDER 'Messaging Sender ID' "$(atual LAB_FIREBASE_SENDER)")"

if [[ -n "$FBPROJ" && -n "$FBKEY" ]]; then
  echo
  echo "  Firebase configurado: ele vai conduzir o login."
  echo "  Pode deixar Google e Apple em branco abaixo."
fi

v "Google  (só se NÃO for usar Firebase)"
echo "  Console → APIs e serviços → Credenciais → ID do cliente OAuth."
echo "  URI de redirecionamento: ${BASE}/api/oauth/google/retorno"
echo
GID="$(pergunta LAB_GOOGLE_ID 'ID do cliente' "$(atual LAB_GOOGLE_ID)")"
GSEC="$(pergunta LAB_GOOGLE_SECRET 'Chave secreta do cliente' "$(atual LAB_GOOGLE_SECRET)")"

v "Apple  (precisa do Apple Developer Program, que é pago)"
echo "  Deixe em branco se não for usar agora."
echo "  URL de retorno a registrar:"
echo "      ${BASE}/api/oauth/apple/retorno"
echo
AID="$(pergunta LAB_APPLE_ID 'Services ID' "$(atual LAB_APPLE_ID)")"
ASEC="$(pergunta LAB_APPLE_SECRET 'Client secret (o JWT; veja deploy/oauth.md)' "$(atual LAB_APPLE_SECRET)")"

umask 077
{
  echo "# Credenciais do lab.m3d.pro. Não versionar, não compartilhar."
  echo "# Gerado por deploy/credenciais.sh em $(date -Is)"
  echo "LAB_BASE=${BASE}"
  [[ -n "$GID"  ]] && echo "LAB_GOOGLE_ID=${GID}"
  [[ -n "$GSEC" ]] && echo "LAB_GOOGLE_SECRET=${GSEC}"
  [[ -n "$AID"  ]] && echo "LAB_APPLE_ID=${AID}"
  [[ -n "$ASEC" ]] && echo "LAB_APPLE_SECRET=${ASEC}"
  [[ -n "$FBPROJ" ]] && echo "LAB_FIREBASE_PROJECT=${FBPROJ}"
  [[ -n "$FBKEY"  ]] && echo "LAB_FIREBASE_APIKEY=${FBKEY}"
  [[ -n "$FBAPP"  ]] && echo "LAB_FIREBASE_APPID=${FBAPP}"
  [[ -n "$FBSEND" ]] && echo "LAB_FIREBASE_SENDER=${FBSEND}"
} > "$ENV"
chmod 600 "$ENV"; chown root:root "$ENV"

# o systemd precisa saber que deve ler esse arquivo
if ! grep -q "^EnvironmentFile=-${ENV}$" "$UNIT"; then
  sed -i "/^\[Service\]/a EnvironmentFile=-${ENV}" "$UNIT"
  systemctl daemon-reload
fi
systemctl restart "$SERVICO"
sleep 2

PORTA="$(sed -n 's/^Environment=LAB_PORT=//p' "$UNIT" | head -1 || true)"; PORTA="${PORTA:-8099}"
RESP="$(curl -s --max-time 8 "http://127.0.0.1:${PORTA}/api/oauth/provedores" || true)"

echo
echo "================================================================"
if [[ "$RESP" == *'"firebase"'* ]]; then
  echo " Login pelo Firebase, com Google e Apple."
  echo
  echo " Confirme que este domínio está em Authentication → Settings →"
  echo " Authorized domains:  ${BASE#https://}"
  echo
  echo " Teste abrindo ${BASE}/entrar.html"
elif [[ "$RESP" == *'"google"'* || "$RESP" == *'"apple"'* ]]; then
  echo " Provedores ativos no servidor:"
  [[ "$RESP" == *'"google"'* ]] && echo "   · Google"
  [[ "$RESP" == *'"apple"'*  ]] && echo "   · Apple"
  echo
  echo " Teste abrindo ${BASE}/entrar.html"
  if [[ "$BASE" != https://* ]]; then
    a "sem https, o provedor vai recusar o retorno."
  fi
else
  a "Nenhum provedor ficou ativo."
  echo "   Falta credencial, ou o serviço não subiu. Para ver o motivo:"
  echo "     sudo journalctl -u ${SERVICO} -n 30 --no-pager"
fi
echo "================================================================"
