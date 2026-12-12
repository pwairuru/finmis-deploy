#!/bin/sh
# Proxy entrypoint: guarantee a valid cert pair exists (snakeoil fallback),
# schedule certbot renewals, then run nginx. No rebuild needed for any
# config/web change: edit host files, `docker compose exec proxy nginx -s reload`.
set -e

DOMAIN="${PROXY_DOMAIN:?set PROXY_DOMAIN in .env}"
EMAIL="${CERTBOT_EMAIL:?set CERTBOT_EMAIL in .env}"
STAGING="${CERTBOT_STAGING:-false}"
LIVE_DIR="/etc/letsencrypt/live/${DOMAIN}"

# 0. Render our template(s): substitute ONLY $PROXY_DOMAIN so nginx's own
# $host/$uri/$scheme vars pass through untouched. Also drop the image-baked
# default server so unmatched hosts fall through to our blocks.
rm -f /etc/nginx/conf.d/default.conf
mkdir -p /etc/nginx/conf.d
for tpl in /host-templates/*.template; do
  [ -e "$tpl" ] || continue
  out="/etc/nginx/conf.d/$(basename "$tpl" .template)"
  PROXY_DOMAIN="$DOMAIN" envsubst '${PROXY_DOMAIN}' < "$tpl" > "$out"
done

# 1. Snakeoil fallback so nginx config is always valid on first boot.
if [ ! -f "${LIVE_DIR}/fullchain.pem" ] || [ ! -f "${LIVE_DIR}/privkey.pem" ]; then
  echo "[proxy] no cert for ${DOMAIN}, generating temporary self-signed cert"
  mkdir -p "${LIVE_DIR}"
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 \
    -keyout "${LIVE_DIR}/privkey.pem" -out "${LIVE_DIR}/fullchain.pem" \
    -subj "/CN=${DOMAIN}" 2>/dev/null
fi

# 2. Twice-daily renewal; reload nginx only when a cert actually renews.
CRON_LINE="17 0,12 * * * certbot renew --quiet --deploy-hook 'nginx -s reload' >>/var/log/cron-certbot.log 2>&1"
echo "$CRON_LINE" | crontab -
crond -b -l 8
echo "[proxy] renewal cron installed (00:17 + 12:17 UTC, reload on renew)"

# 3. Try initial issuance in background: needs nginx up for HTTP-01, so
# retry until the CA signs (or keep snakeoil if DNS/validation not ready).
(
  STAGE_FLAG=""
  [ "$STAGING" = "true" ] && STAGE_FLAG="--staging"
  # shellcheck disable=SC2086
  for i in $(seq 1 30); do
    sleep 20
    if certbot certonly --webroot -w /var/www/certbot \
        -d "$DOMAIN" --non-interactive --agree-tos -m "$EMAIL" \
        --keep-until-expiring $STAGE_FLAG >>/var/log/certbot-issue.log 2>&1; then
      echo "[proxy] cert issued for ${DOMAIN}, reloading nginx"
      nginx -s reload 2>/dev/null || true
      break
    fi
    echo "[proxy] cert issuance attempt $i failed, retrying..."
  done
) &

exec /docker-entrypoint.sh "$@"
