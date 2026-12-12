# AGENTS.md — finmis-deploy (Fineract 1.16.1 line)

## Stack

- **Fineract 1.16.1 + Pentaho** (not Birt — Birt is not ready upstream).
  Image: `wairuru/finmis:1.16.1` (also `:1.16.1-pentaho`, `:latest`).
- **Postgres 19** (`db` service, `postgres:19`). External-postgres variant
  expects your own Postgres 19 server.
- **Gateway**: `wairuru/message-gateway-rs:1.0.1` + `messagegateway`
  DB (rust, current; python `wairuru/py-message-gateway:1.0` kept as
  rollback via `GATEWAY_IMAGE`). Frontend/webapps and proxy plumbing unchanged.
- Java 25 for Fineract 1.16.1 builds (toolchain pins 25; 21 fails on class-file 69.0).

## Image build flow (in `~/projects/fineract`, branch/worktree `fixes` line)

1. Build provider + plugins (Java 25):
   `./gradlew :fineract-provider:compileJava` then the Pentaho plugin
   (`~/projects/fineract-pentaho`, `./mvnw -Dmaven.test.skip=true clean package`).
2. `docker/finmis/collect-pentaho-libs.sh ~/projects/fineract-pentaho` —
   stages `pentaho-plugin-*.jar` + deps into `docker/finmis/staging/pentaho-libs/`.
   It prunes boot-provided duplicate JARs (older commons-lang3 etc.) so
   `loader.path` libs never shadow the boot JAR.
3. `JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64 ./docker/finmis/build-image.sh`
   (add `--push` only with explicit approval) — tags
   `wairuru/finmis:1.16.1`, `:1.16.1-pentaho`, `:latest`.
4. Here: bump `FINERACT_IMAGE=wairuru/finmis:1.16.1` in `.env`,
   `docker compose pull && docker compose up -d fineract`.

Multitenant rule (must survive merges): `PentahoReportingProcessServiceImpl`
resolves `<tenantId>/<report>.prpt` first, falls back to `<report>.prpt`.
Do not regress this.

## Reports mount behavior

- The image ships **zero** `.prpt` — only empty `/opt/pentahoReports`, `/opt/birt`.
- Compose bind-mounts (read-only):
  `${PENTAHO_REPORTS_DIR:-./reports/pentaho}:/opt/pentahoReports:ro`
  with `FINERACT_PENTAHO_REPORTS_PATH=/opt/pentahoReports`.
- Populate: `./scripts/sync-reports.sh --db postgresql` copies upstream
  `fineract-pentaho/pentahoReports/Postgresql/*` into `reports/pentaho/`
  without deleting tenant subdirs or custom-only files.
- Tenant overwrite: drop a same-named file in `reports/pentaho/<tenantId>/`
  (e.g. `default/`) — it wins over the shared flat file. Keep the shared
  dir flat; only tenant overwrites use subfolders.
- **0-byte rule**: many upstream `.prpt` are 0 bytes by design and always
  HTTP 500 on `/runreports/`. That is not a deploy bug. List usable reports:
  `find reports/pentaho -name '*.prpt' -size +0c | sort`.
- `.prpt` are binary zips — `ls -l` + `file` only, never text-read.

## Postgres 19 upgrade note

- Fresh `pgdata` volume: first boot of `db` runs
  `config/postgres-init/01-init.sh` (creates `fineract_tenants` +
  `fineract_default`) and `02-gateway.sh` (role + `messagegateway` DB),
  then Fineract Liquibase + gateway alembic migrate automatically.
- Reusing an old Postgres 18 `pgdata` volume under `postgres:19` will NOT
  boot cleanly — either `pg_upgrade` the data dir or start a fresh volume.
- `docker compose down -v` DESTROYS all data. Never run it against live data;
  only on throwaway copies with explicit approval.

## Verification commands

```bash
docker compose -f docker-compose.yml config -q          # compose valid
./scripts/sync-reports.sh --db postgresql               # populate reports
find reports/pentaho -name '*.prpt' -size +0c | sort    # usable reports (>0)
curl -k https://localhost:8443/fineract-provider/actuator/health   # {"status":"UP"}; /fineract-provider prefix required, bare /actuator/health 404s
curl http://localhost:9191/health                       # gateway {"status":"ok"}
# runreports smoke (usable report only, tenant default):
curl -k -u mifos:password \
  'https://localhost:8443/fineract-provider/api/v1/runreports/<UsableReport>?tenantIdentifier=default&R_startDate=2020-01-01&R_endDate=2026-12-31&output-type=PDF' \
  -o /tmp/report.pdf && file /tmp/report.pdf            # expect %PDF, HTTP 200
```

This deploy copy has no git — do not `git init` noise here; report paths
and diffs instead. Never edit `~/projects/finmis-deploy` (live dir) until
verified; work in the isolated copy only.
