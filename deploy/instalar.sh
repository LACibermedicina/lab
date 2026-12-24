#!/usr/bin/env bash
#
# lab.m3d.pro — instalação autoconfigurável.
#
#   sudo bash deploy/instalar.sh [opções]
#
# Faz tudo sozinho: escolhe porta livre acima de 1000, instala dependências,
# cria o serviço, configura o nginx para o subdomínio, verifica o DNS e, se
# estiver apontado, emite o certificado TLS com renovação automática.
# É idempotente: pode rodar de novo a qualquer momento.
#
# Opções
#   --dominio NOME     domínio a servir            (padrão lab.m3d.pro)
#   --porta N          porta interna, N > 1000     (padrão: primeira livre a partir de 8099)
#   --email E          e-mail para o Let's Encrypt (padrão: sem e-mail)
#   --sem-tls          não tentar certificado
#   --sem-nginx        só o serviço, sem proxy nem domínio
#   --senha USUARIO:SENHA   protege o site com autenticação básica
#   --local            usa os arquivos desta pasta em vez de clonar do GitHub
#   --ref NOME         branch ou tag a instalar          (padrão main)
#
# Fonte: https://github.com/LACibermedicina/lab
#
set -euo pipefail

DOMINIO="lab.m3d.pro"
PORTA=""
EMAIL=""
USAR_TLS=1
USAR_NGINX=1
BASICA=""
LOCAL=0
REF="main"
REPO="https://github.com/LACibermedicina/lab.git"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dominio)   DOMINIO="$2"; shift 2 ;;
    --porta)     PORTA="$2";   shift 2 ;;
    --email)     EMAIL="$2";   shift 2 ;;
    --senha)     BASICA="$2";  shift 2 ;;
    --sem-tls)   USAR_TLS=0;   shift ;;
    --sem-nginx) USAR_NGINX=0; shift ;;
    --local)     LOCAL=1;      shift ;;
    --ref)       REF="$2";     shift 2 ;;
    -h|--help)   sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "opção desconhecida: $1" >&2; exit 1 ;;
  esac
done

ALVO=/opt/lab-m3d
SERVICO=lab-m3d
USUARIO=labm3d
ORIGEM="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

[[ $EUID -eq 0 ]] || { echo "rode como root: sudo bash deploy/instalar.sh" >&2; exit 1; }

passo(){ printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
aviso(){ printf '\033[1;33m !\033[0m %s\n' "$*"; }

# ---------------------------------------------------------------- 1. pacotes
passo "Instalando dependências"
export DEBIAN_FRONTEND=noninteractive
FALTAM=()
command -v python3 >/dev/null || FALTAM+=(python3)
command -v ss      >/dev/null || FALTAM+=(iproute2)
command -v curl    >/dev/null || FALTAM+=(curl)
command -v git     >/dev/null || FALTAM+=(git)
if [[ $USAR_NGINX -eq 1 ]]; then
  command -v nginx    >/dev/null || FALTAM+=(nginx)
  command -v htpasswd >/dev/null || FALTAM+=(apache2-utils)
fi
if [[ ${#FALTAM[@]} -gt 0 ]]; then
  apt-get update -qq
  apt-get install -y -qq "${FALTAM[@]}"
fi
echo "    python: $(python3 -V 2>&1)"
[[ $USAR_NGINX -eq 1 ]] && echo "    nginx:  $(nginx -v 2>&1)"

# ------------------------------------------------------------------ 2. porta
# tenta ocupar a porta de fato: funciona mesmo sem o ss instalado
livre(){
  python3 - "$1" <<'PY'
import socket, sys
p = int(sys.argv[1])
for fam, addr in ((socket.AF_INET, ("0.0.0.0", p)), (socket.AF_INET, ("127.0.0.1", p))):
    s = socket.socket(fam, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    try:
        s.bind(addr)
    except OSError:
        sys.exit(1)
    finally:
        s.close()
sys.exit(0)
PY
}
if [[ -n "$PORTA" ]]; then
  [[ "$PORTA" -gt 1000 ]] || { echo "a porta precisa ser maior que 1000" >&2; exit 1; }
  if ! livre "$PORTA"; then aviso "porta $PORTA ocupada, procurando a próxima"; fi
else
  PORTA=8099
fi
while ! livre "$PORTA"; do PORTA=$((PORTA+1)); [[ $PORTA -lt 65535 ]] || { echo "sem porta livre" >&2; exit 1; }; done
passo "Porta interna: $PORTA"

# o serviço só escuta fora se não houver proxy na frente
if [[ $USAR_NGINX -eq 1 ]]; then BIND=127.0.0.1; else BIND=0.0.0.0; fi

# --------------------------------------------------------------- 3. arquivos
passo "Publicando em $ALVO"
id -u "$USUARIO" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin "$USUARIO"

if [[ $LOCAL -eq 1 ]]; then
  echo "    copiando o checkout local $ORIGEM"
  mkdir -p "$ALVO"
  rm -rf "$ALVO/public"
  cp -R "$ORIGEM/public" "$ALVO/public"
  cp "$ORIGEM/serve.py" "$ALVO/serve.py"
elif [[ -d "$ALVO/.git" ]]; then
  echo "    atualizando o clone existente para $REF"
  git -C "$ALVO" remote set-url origin "$REPO"
  git -C "$ALVO" fetch --depth 1 origin "$REF"
  git -C "$ALVO" reset --hard "origin/${REF}"
  git -C "$ALVO" clean -fd
else
  echo "    clonando $REPO ($REF)"
  rm -rf "$ALVO"
  git clone --depth 1 --branch "$REF" "$REPO" "$ALVO"
fi

[[ -f "$ALVO/serve.py" && -d "$ALVO/public" ]] || { echo "conteudo incompleto em $ALVO" >&2; exit 1; }
chown -R root:root "$ALVO"; chmod -R a+rX "$ALVO"
echo "    $(find "$ALVO/public" -type f | wc -l) arquivo(s) publicados"

# --------------------------------------------------------------- 4. systemd
EH_HTTPS=0
[[ $USAR_NGINX -eq 1 && -d "/etc/letsencrypt/live/${DOMINIO}" ]] && EH_HTTPS=1

passo "Configurando o serviço systemd"
cat > "/etc/systemd/system/${SERVICO}.service" <<UNIT
[Unit]
Description=lab.m3d.pro - servidor estatico
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${USUARIO}
Group=${USUARIO}
Environment=LAB_PORT=${PORTA}
Environment=LAB_ROOT=${ALVO}/public
Environment=LAB_HOST=${BIND}
Environment=LAB_DADOS=/var/lib/lab-m3d
Environment=LAB_HTTPS=${EH_HTTPS}
ExecStart=/usr/bin/python3 ${ALVO}/serve.py
Restart=always
RestartSec=3
WorkingDirectory=${ALVO}
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ReadOnlyPaths=${ALVO}
StateDirectory=lab-m3d
StateDirectoryMode=0700
ReadWritePaths=/var/lib/lab-m3d
PrivateDevices=yes
ProtectKernelTunables=yes
ProtectControlGroups=yes
RestrictAddressFamilies=AF_INET AF_INET6
MemoryMax=256M

[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --quiet "${SERVICO}"
systemctl restart "${SERVICO}"
sleep 1
systemctl is-active --quiet "${SERVICO}" || { journalctl -u "${SERVICO}" -n 20 --no-pager; exit 1; }
echo "    serviço ativo em ${BIND}:${PORTA}"

# ----------------------------------------------------------- 5. senha opcional
AUTH=""
if [[ -n "$BASICA" && $USAR_NGINX -eq 1 ]]; then
  U="${BASICA%%:*}"; S="${BASICA#*:}"
  htpasswd -bc /etc/nginx/.htpasswd-labm3d "$U" "$S" >/dev/null 2>&1
  chmod 640 /etc/nginx/.htpasswd-labm3d; chown root:www-data /etc/nginx/.htpasswd-labm3d
  AUTH=$'        auth_basic "lab.m3d.pro";\n        auth_basic_user_file /etc/nginx/.htpasswd-labm3d;'
  passo "Autenticação básica ativada para o usuário $U"
fi

# ------------------------------------------------------------------ 6. nginx
if [[ $USAR_NGINX -eq 1 ]]; then
  passo "Configurando o nginx para $DOMINIO"
  cat > "/etc/nginx/sites-available/${DOMINIO}" <<NGINX
server {
    listen 80;
    listen [::]:80;
    server_name ${DOMINIO};

    access_log /var/log/nginx/${DOMINIO}.access.log;
    error_log  /var/log/nginx/${DOMINIO}.error.log;

    add_header X-Content-Type-Options nosniff always;
    add_header X-Frame-Options SAMEORIGIN always;
    add_header Referrer-Policy strict-origin-when-cross-origin always;

    gzip on;
    gzip_types text/html text/css application/javascript image/svg+xml;
    gzip_min_length 1024;

    location / {
${AUTH}
        proxy_pass http://127.0.0.1:${PORTA};
        proxy_http_version 1.1;
        proxy_set_header Host              \$host;
        proxy_set_header X-Real-IP         \$remote_addr;
        proxy_set_header X-Forwarded-For   \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_read_timeout 30s;
    }
}
NGINX
  ln -sfn "/etc/nginx/sites-available/${DOMINIO}" "/etc/nginx/sites-enabled/${DOMINIO}"
  nginx -t >/dev/null 2>&1 || { nginx -t; exit 1; }
  systemctl reload nginx || systemctl restart nginx
  echo "    vhost ativo para ${DOMINIO}"
fi

# --------------------------------------------------------------- 7. firewall
if command -v ufw >/dev/null && ufw status 2>/dev/null | grep -qi "^Status: active"; then
  passo "Liberando portas no ufw"
  if [[ $USAR_NGINX -eq 1 ]]; then
    ufw allow 80/tcp  >/dev/null 2>&1 || true
    ufw allow 443/tcp >/dev/null 2>&1 || true
    echo "    80 e 443 liberadas"
  else
    ufw allow "${PORTA}/tcp" >/dev/null 2>&1 || true
    echo "    ${PORTA} liberada"
  fi
fi

# --------------------------------------------------------------------- 8. DNS
IPS_LOCAIS="$(hostname -I 2>/dev/null || true)"
IP_PUBLICO="$(curl -s --max-time 6 https://api.ipify.org 2>/dev/null || true)"
[[ -n "$IP_PUBLICO" ]] && IPS_LOCAIS="$IPS_LOCAIS $IP_PUBLICO"
DNS_OK=0
if [[ $USAR_NGINX -eq 1 ]]; then
  passo "Verificando o DNS de $DOMINIO"
  RESOLVIDO="$(getent ahostsv4 "$DOMINIO" 2>/dev/null | awk '{print $1}' | sort -u | tr '\n' ' ')"
  if [[ -z "$RESOLVIDO" ]]; then
    aviso "$DOMINIO ainda não resolve. Crie o registro A apontando para este servidor."
  else
    echo "    $DOMINIO -> $RESOLVIDO"
    for ip in $RESOLVIDO; do
      for meu in $IPS_LOCAIS; do [[ "$ip" == "$meu" ]] && DNS_OK=1; done
    done
    [[ $DNS_OK -eq 1 ]] && echo "    aponta para este servidor" || aviso "o DNS aponta para outro endereço"
  fi
fi

# ----------------------------------------------------------------- 9. TLS
TEM_TLS=0
if [[ $USAR_NGINX -eq 1 && $USAR_TLS -eq 1 && $DNS_OK -eq 1 ]]; then
  passo "Emitindo certificado TLS"
  command -v certbot >/dev/null || apt-get install -y -qq certbot python3-certbot-nginx
  if [[ -n "$EMAIL" ]]; then
    CB=(--email "$EMAIL" --agree-tos --no-eff-email)
  else
    CB=(--register-unsafely-without-email --agree-tos)
  fi
  if certbot --nginx -d "$DOMINIO" --redirect --non-interactive "${CB[@]}"; then
    TEM_TLS=1
    systemctl enable --quiet certbot.timer 2>/dev/null || true
    # agora ha HTTPS: o cookie de sessao passa a ser marcado como Secure
    sed -i 's/^Environment=LAB_HTTPS=.*/Environment=LAB_HTTPS=1/' "/etc/systemd/system/${SERVICO}.service"
    systemctl daemon-reload && systemctl restart "${SERVICO}"
    echo "    certificado emitido; renovação automática ligada"
  else
    aviso "certbot falhou; o site segue no ar em HTTP"
  fi
elif [[ $USAR_NGINX -eq 1 && $USAR_TLS -eq 1 ]]; then
  aviso "TLS adiado: aponte o DNS e rode este script de novo"
fi

# -------------------------------------------------------------- 10. verificar
passo "Verificando"
CODIGO="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 "http://127.0.0.1:${PORTA}/" || echo 000)"
echo "    servidor interno: HTTP $CODIGO"
if [[ $USAR_NGINX -eq 1 ]]; then
  CODIGO_H="$(curl -s -o /dev/null -w '%{http_code}' --max-time 8 -H "Host: ${DOMINIO}" "http://127.0.0.1/" || echo 000)"
  echo "    através do nginx: HTTP $CODIGO_H"
fi

IP1="$(echo $IPS_LOCAIS | awk '{print $1}')"
cat <<FIM

================================================================
 lab.m3d.pro no ar
FIM
if [[ $USAR_NGINX -eq 1 && $TEM_TLS -eq 1 ]]; then
  echo "   https://${DOMINIO}"
elif [[ $USAR_NGINX -eq 1 && $DNS_OK -eq 1 ]]; then
  echo "   http://${DOMINIO}   (sem TLS ainda)"
elif [[ $USAR_NGINX -eq 1 ]]; then
  echo "   nginx pronto para ${DOMINIO}; falta o registro A no DNS"
  echo "   depois de apontar, rode de novo:  sudo bash deploy/instalar.sh"
else
  echo "   http://${IP1}:${PORTA}"
fi
cat <<FIM

 acesso: o primeiro cadastro em /cadastro.html vira administrador
         ou crie um agora:
         sudo python3 ${ALVO}/serve.py --criar-admin voce@m3d.pro

 porta interna: ${PORTA}        serviço: ${SERVICO}
 logs:      journalctl -u ${SERVICO} -f
 atualizar: sudo bash deploy/atualizar.sh
 remover:   sudo bash deploy/desinstalar.sh
================================================================
FIM
