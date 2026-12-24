#!/usr/bin/env bash
# Remove serviço, arquivos e vhost. O certificado TLS é preservado.
set -euo pipefail
DOMINIO="${1:-lab.m3d.pro}"
[[ $EUID -eq 0 ]] || { echo "rode como root" >&2; exit 1; }
systemctl disable --now lab-m3d 2>/dev/null || true
rm -f /etc/systemd/system/lab-m3d.service
systemctl daemon-reload
rm -rf /opt/lab-m3d
rm -f "/etc/nginx/sites-enabled/${DOMINIO}" "/etc/nginx/sites-available/${DOMINIO}"
rm -f /etc/nginx/.htpasswd-labm3d
command -v nginx >/dev/null && { nginx -t >/dev/null 2>&1 && systemctl reload nginx; } || true
userdel labm3d 2>/dev/null || true
echo "removido. o certificado de ${DOMINIO}, se houver, continua em /etc/letsencrypt"
