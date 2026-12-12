# finmis-deploy: run FinMis Fineract (Postgres 19 default)

Deployment repo for our stack. Pulls the prebuilt image from Docker Hub,
wires Postgres 19, and mounts reports from the host so they can change
without rebuilding anything.

- Image: `wairuru/finmis:1.16.1` (also tagged `:1.16.1-pentaho`, `:latest`)
- Built from: `~/projects/fineract` branch `fixes` + `docker/finmis/` (see its README)
- Java 25, Fineract 1.16 line, Postgres default. For MariaDB sites see
  [MariaDB variant](#mariadb-variant) below.

## Contents

- `docker-compose.yml`: `db` (postgres:19), `fineract` (our Hub image), `gateway` (message gateway)
- `docker-compose.external-postgres.yml`: same app services, no `db`; points at your existing server
- `docker-compose.no-proxy.yml`: same as the default file without `proxy`, for when TLS and static files are served elsewhere (own nginx, another host). Exposes `8080`/`8443`/`9191`/`8090`; serve `webapps/` yourself (see [No-proxy variant](#no-proxy-variant))
- `.env.example`: copy to `.env`, fill secrets (never commit `.env`)
- `scripts/sync-reports.sh`: populate `reports/pentaho/` from the pentaho repo plus custom files
- `reports/`: the live reports, mounted `:ro` into the container
- `config/postgres-init/`: `01-init.sh` (tenant DB) + `02-gateway.sh` (gateway role + DB)
- `proxy/`: nginx+certbot plumbing image (no behaviour inside; see below)
- `config/nginx/`: `nginx.conf` + `conf.d/*.template` (host-owned, reloadable)
- `webapps/`: built web app files served by nginx (see `scripts/build-webapp.sh`)

## Fresh install (new server)

```bash
# 1. prerequisites
docker --version && docker compose version

# 2. get this repo + configure
git clone <this-repo> finmis-deploy && cd finmis-deploy
cp .env.example .env
nano .env   # set POSTGRES_PASSWORD (long random), ports if needed

# 3. populate reports (Postgres dialect by default)
chmod +x scripts/*.sh
./scripts/sync-reports.sh --db postgresql
# optional: add your custom reports
# cp /path/to/custom/*.prpt reports/pentaho/
# mkdir -p reports/pentaho/default && cp override.prpt reports/pentaho/default/
mkdir -p reports/birt

# 4. start (proxy is a local build, so build it once first)
docker compose pull --ignore-buildable
docker compose build proxy
docker compose up -d
docker compose logs -f fineract   # wait for "Started ServerApplication"

# 5. verify
curl -k https://localhost:8443/fineract-provider/actuator/health
curl http://localhost:9191/health
```

First boot creates `fineract_tenants` + `fineract_default` + `messagegateway`
and runs Fineract Liquibase migrations; allow several minutes. The gateway
migrates its own database on startup (embedded migrations, no extra step).

> Existing deployment created before `02-gateway.sh` existed? The init
> scripts only run on an empty `pgdata` volume, so create the role + DB once
> by hand (no data loss, fineract keeps running):
> ```bash
> docker compose exec -T db psql -U fineract -d fineract_tenants -c \
>   "CREATE ROLE messagegateway LOGIN PASSWORD '<GATEWAY_DB_PASSWORD>';"
> docker compose exec -T db createdb -U fineract -O messagegateway messagegateway
> docker compose up -d gateway
> ```

## External Postgres

No local `db` container, use your own Postgres 19 server:

```bash
cp .env.example .env
nano .env   # EXTERNAL_POSTGRES_HOST/PORT, real passwords, image pins
docker compose -f docker-compose.external-postgres.yml --env-file .env up -d
```

Prepare the server once (as superuser):

```sql
CREATE ROLE fineract LOGIN PASSWORD '<POSTGRES_PASSWORD>';
CREATE DATABASE fineract_tenants OWNER fineract;
CREATE DATABASE fineract_default OWNER fineract;
CREATE ROLE messagegateway LOGIN PASSWORD '<GATEWAY_DB_PASSWORD>';
CREATE DATABASE messagegateway OWNER messagegateway;
```

Fineract migrations still run automatically on first boot; the gateway
migrates itself. Reports work identically (same mounts).

## No-proxy variant

`docker-compose.no-proxy.yml` starts everything except the `proxy` service.
Use it when TLS termination and static-file serving already exist somewhere
else: host nginx, another machine, an ingress controller.

```bash
cp .env.example .env
nano .env   # passwords, image pins (PROXY_* vars unused here)
docker compose -f docker-compose.no-proxy.yml pull
docker compose -f docker-compose.no-proxy.yml up -d
```

No local build is involved, so plain `pull` works. On your own proxy, serve
`./webapps/` as static files and reverse-proxy these backends (same host or
another; the header comment at the top of the file lists the ports):

- fineract on `8080` (plain) or `8443` (TLS backend), paths under `/fineract-provider/*`
- gateway on `9191` (`/health`, `/sms/*`, prefix preserved)
- copilot on `8090` (`/copilot/*`, path preserved, SSE timeouts raised)

`config/nginx/conf.d/finmis.conf.template` in this repo shows the location
blocks to copy. Keep `COPILOT_FINERACT_BASE_URL` equal to the origin your
browser uses, or the copilot drift guard refuses to run.

## Reverse proxy (nginx + automatic HTTPS)

`proxy` terminates TLS and serves everything on one hostname:

- `https://$PROXY_DOMAIN/` → finmis-web static app (host dir `webapps/`)
- `https://$PROXY_DOMAIN/fineract-provider/*` → fineract (TLS backend)
- `https://$PROXY_DOMAIN/gateway/*` → message gateway (prefix stripped)
- `http://$PROXY_DOMAIN/.well-known/acme-challenge/*` → certbot webroot

Config independence (no rebuild, ever):

| Change | Command |
|---|---|
| Edit `config/nginx/*.template` | `docker compose restart proxy` (re-renders + reloads) |
| Tweak rendered conf directly | `docker compose exec proxy nginx -s reload` (lost on restart) |
| Update web app files | Rebuild into `webapps/` (`scripts/build-webapp.sh`), nothing else |
| Rotate/renew certs | Automatic (cron 00:17 + 12:17 UTC, reload on renew) |

TLS flow: first boot serves a 2-day snakeoil cert so nginx always starts.
A background loop runs `certbot certonly --webroot` until the CA signs
(requires DNS pointing at this host plus ports 80/443 reachable), then
reloads nginx.
Use `CERTBOT_STAGING=true` while testing (fake CA, no rate limits), flip to
`false` for the real cert. Certs persist in the `proxy-certs` volume; back it
up like data: `docker run --rm -v finmis_proxy-certs:/c -v $PWD:/b alpine tar czf /b/proxy-certs.tgz /c`.

Fresh-install order with proxy: set `PROXY_DOMAIN` + `CERTBOT_EMAIL` in
`.env`, `docker compose up -d` (or the external-postgres file), then
`./scripts/build-webapp.sh` for the UI.

> Ports 80/443 must be free on the Docker host (or remap via
> `PROXY_HTTP_PORT`/`PROXY_HTTPS_PORT`; ACME HTTP-01 needs port 80
> reachable from the internet for real certs). Another local reverse proxy
> already holding port 80 will block `proxy` with "port is already allocated".

## Copilot chat gateway

`copilot` (`wairuru/copilot-gateway`, built from `openMF/mcp-mifosx`
`gateway/`, pinned commit, see image tag) is the chat brain for the web-app
Copilot panel: `POST /copilot/api/v1/chat` (SSE), approvals at
`/copilot/api/v1/actions/{id}/decision`, served publicly as
`https://$PROXY_DOMAIN/copilot/*` (path preserved, SSE timeouts raised).

Setup: `COPILOT_FINERACT_BASE_URL` must equal the web-app backend origin
(the drift guard refuses loudly otherwise). Default LLM is `mock` (scripted
replies, real tool pipeline, good smoke test; `/health` shows
`configured:false`). Production: `COPILOT_LLM_PROVIDER=groq` (or
`openai`/`ollama`/any OpenAI-compatible via `COPILOT_LLM_BASE_URL`) plus
`COPILOT_LLM_API_KEY` in `.env` (server-side only, never the browser).

Full variable reference (all in `.env.example`; `FINERACT_*` are namespaced
as `COPILOT_FINERACT_*` here to avoid clashing with Fineract's own vars):

| Deploy var | Container env | Default | Meaning |
|---|---|---|---|
| `COPILOT_IMAGE` | none | `wairuru/copilot-gateway:latest` | Image pin (use `:a3c1ef9`-style SHA tags for prod; Hub also keeps `:b569a01`) |
| `COPILOT_PORT` | `COPILOT_PORT` | `8090` | Listen + host port |
| `COPILOT_FINERACT_BASE_URL` | `FINERACT_BASE_URL` | `https://app.example.com` | Fineract origin; must match web-app backend |
| `COPILOT_FINERACT_API_PATH` | `FINERACT_API_PATH` | `/fineract-provider/api/v1` | API root under base URL |
| `COPILOT_LLM_PROVIDER` | `COPILOT_LLM_PROVIDER` | `mock` | `mock`/`groq`/`openai`/`ollama` (+ base URL for others) |
| `COPILOT_LLM_BASE_URL` | `COPILOT_LLM_BASE_URL` | none | Override for Azure/vLLM/OpenRouter/private engines |
| `COPILOT_LLM_API_KEY` | `COPILOT_LLM_API_KEY` | none | Provider key, server-side only |
| `COPILOT_LLM_MODEL` | `COPILOT_LLM_MODEL` | `qwen/qwen3.6-27b` | Model id |
| `COPILOT_ALLOWED_ORIGINS` | `COPILOT_ALLOWED_ORIGINS` | `https://app.example.com` | CORS allow-list, comma-separated |
| `COPILOT_DATA_RESIDENCY` | `COPILOT_DATA_RESIDENCY` | `cloud` | Explicit ack of where tool results flow |
| `COPILOT_APPROVAL_TTL_SECONDS` | `COPILOT_APPROVAL_TTL_SECONDS` | `300` | Confirmation-card expiry |

Verified here: `/health` UP with 12 tools, mock SSE turn streams `done`,
matching origin runs the tool pipeline, mismatched origin refused.
Tool calls against live Fineract need the real domain plus a trusted cert
(snakeoil/localhost fails Java trust), covered automatically once
`PROXY_DOMAIN` has a real LetsEncrypt cert, which Java trusts by default.
The MCP tool servers in that repo (go/python/rust/java) are not used. The
gateway calls Fineract REST directly with the officer's own credential.

## Message gateway

`gateway` (`wairuru/message-gateway-rs:1.0.1`, source
`~/projects/message-gateway-rs`) exposes SMS REST on
`http://localhost:9191` (`/health` returns `{"status":"ok"}`). Rust port of the
python gateway: same routes, same env, migrates the same `messagegateway`
DB itself (embedded sqlx, no extra step). Non-sensitive tuning lives in
`.env` (`GATEWAY_RETRY_*`, `GATEWAY_PROVIDER_HTTP_TIMEOUT`,
`GATEWAY_CORS_ALLOWED_ORIGINS`; `GATEWAY_WORKERS` is accepted but ignored).
Provider credentials are configured inside the gateway app, not here.

Rollback to python: set `GATEWAY_IMAGE=wairuru/py-message-gateway:1.0` in
`.env`, then `docker compose pull gateway && docker compose up -d gateway`.
(The healthcheck tries curl first, python-urllib second, so it survives the
swap either way.)

## Daily operations

| Task | Command |
|---|---|
| Update image | `docker compose pull fineract && docker compose up -d fineract` |
| Add a report | `cp New.prpt reports/pentaho/` (live on next request) |
| Remove a report | `rm reports/pentaho/Old.prpt` (live immediately) |
| Per-tenant overwrite | `cp X.prpt reports/pentaho/<tenantId>/` |
| View logs | `docker compose logs -f fineract` |
| Stop / start | `docker compose stop` / `docker compose up -d` |
| Full reset (DESTROYS DATA) | `docker compose down -v` |

## How reports stay independent of the image

The image contains **zero** `.prpt` files, only empty mount points
`/opt/pentahoReports` and `/opt/birt`. Compose bind-mounts:

```yaml
- ${PENTAHO_REPORTS_DIR:-./reports/pentaho}:/opt/pentahoReports:ro
- ${BIRT_REPORTS_DIR:-./reports/birt}:/opt/birt:ro
```

with `FINERACT_PENTAHO_REPORTS_PATH=/opt/pentahoReports`.
`PentahoReportingProcessServiceImpl` opens the file per request, trying
`<tenantId>/<report>.prpt` first, then `<report>.prpt`. A missing file gives
`Report not found at: /opt/pentahoReports/...`, which means the mount or the
filename is wrong.

## MariaDB variant

The image already embeds both JDBC drivers, so only compose/env change:

```bash
# option A: separate file per DB (recommended if you run both)
cp docker-compose.yml docker-compose.mariadb.yml
# in it: replace db image with mariadb:11, jdbc url
# jdbc:mariadb://db:3306/fineract_tenants, driver org.mariadb.jdbc.Driver
```

Keep one compose file per DB flavor rather than branching logic inside one file.

## Upgrading Fineract

1. In `~/projects/fineract` (branch `fixes`): pull, rebuild, retag.
   See `docker/finmis/README.md`, then `build-image.sh --push`.
2. Here: bump `FINERACT_IMAGE=wairuru/finmis:<new>` in `.env`,
   `docker compose pull && docker compose up -d`. Reports in `reports/`
   are untouched.

## Troubleshooting

- `Report not found at: ...`: `ls reports/pentaho/` on host; check dialect
  (`Postgresql/` vs `MariaDB/` contents) and tenant subfolder spelling.
- Many upstream `.prpt` files are **0 bytes by design** (empty blobs committed
  in `fineract-pentaho`, e.g. `Client Listing(Pentaho).prpt`). A 0-byte file
  always returns HTTP 500 on `/runreports/...`. This is not a deploy bug.
  List only usable reports with:
  `find reports/pentaho -name '*.prpt' -size +0c | sort`.
  Do not open a `.prpt` with a text reader or PDF viewer. It is a
  binary zip and will hang or crash the tool. Inspect by size and `file` only.
- Healthcheck shows `unhealthy` but logs show scheduler jobs running:
  the old `wget` healthcheck is still configured. Pull the latest compose
  (TCP check, no binary needed). True readiness is always:
  `curl -k https://localhost:8443/fineract-provider/actuator/health`
  returning `{"status":"UP"}`. Note the `/fineract-provider` prefix. A bare
  `/actuator/health` 404s.
- `pg_isready` failing: wrong `POSTGRES_PASSWORD` or an old `pgdata` volume
  from a previous password (`docker compose down -v` only if data is expendable).
- Fineract exits fast with JDBC errors: `FINERACT_HIKARI_JDBC_URL` must use
  host `db`, not `localhost`.
