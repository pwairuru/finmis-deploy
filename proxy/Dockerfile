# Reverse proxy: nginx (TLS termination, static web apps) + certbot (ACME).
# Plumbing only — all behaviour lives in bind-mounted host files:
#   config/nginx/nginx.conf + config/nginx/conf.d/*.conf (edit + reload, no rebuild)
#   webapps/<app>/ (static files, edit/rebuild outside the container)
#   certbot-certs volume (persisted certs), certbot-www (ACME webroot)
FROM nginx:1.29-alpine3.22-slim

RUN apk add --no-cache certbot openssl dcron gettext \
    && mkdir -p /var/www/certbot /etc/nginx/conf.d

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
CMD ["nginx", "-g", "daemon off;"]
