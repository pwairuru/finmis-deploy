# AGENTS.md: finmis-deploy (Fineract 1.16.1 line)

## Stack

- **Fineract 1.16.1 + Pentaho** (Birt is not ready upstream, so reports stay on Pentaho).
  Image: `wairuru/finmis:1.16.1` (also `:1.16.1-pentaho`, `:latest`).
- **Postgres 19** (`db` service, `postgres:19`). The external-postgres variant
  expects your own Postgres 19 server.
- **Gateway**: `wairuru/message-gateway-rs:1.0.1` plus the `messagegateway`
  DB (rust, current; python `wairuru/py-message-gateway:1.0` stays available
  as rollback through `GATEWAY_IMAGE`). Frontend/webapps and proxy plumbing unchanged.
- Java 25 for Fineract 1.16.1 builds (the toolchain pins 25; 21 fails on class-file 69.0).

## Image build flow (in `~/projects/fineract`, branch/worktree `fixes` line)

1. Build provider + plugins (Java 25):
   `./gradlew :fineract-provider:compileJava`, then the Pentaho plugin
   (`~/projects/fineract-pentaho`, `./mvnw -Dmaven.test.skip=true clean package`).
2. `docker/finmis/collect-pentaho-libs.sh ~/projects/fineract-pentaho`
   stages `pentaho-plugin-*.jar` plus deps into `docker/finmis/staging/pentaho-libs/`.
   It prunes boot-provided duplicate JARs (older commons-lang3 etc.) so
   `loader.path` libs never shadow the boot JAR.
3. `JAVA_HOME=/usr/lib/jvm/java-25-openjdk-amd64 ./docker/finmis/build-image.sh`
   (add `--push` only with explicit approval). Tags produced:
   `wairuru/finmis:1.16.1`, `:1.16.1-pentaho`, `:latest`.
4. Here: bump `FINERACT_IMAGE=wairuru/finmis:1.16.1` in `.env`,
   then `docker compose pull && docker compose up -d fineract`.

Multitenant rule (must survive merges): `PentahoReportingProcessServiceImpl`
resolves `<tenantId>/<report>.prpt` first, falls back to `<report>.prpt`.
Do not regress this.

## Reports mount behavior

- The image ships **zero** `.prpt`: only empty `/opt/pentahoReports` and `/opt/birt`.
- Compose bind-mounts (read-only):
  `${PENTAHO_REPORTS_DIR:-./reports/pentaho}:/opt/pentahoReports:ro`
  with `FINERACT_PENTAHO_REPORTS_PATH=/opt/pentahoReports`.
- Populate: `./scripts/sync-reports.sh --db postgresql` copies the
  `fineract-pentaho/pentahoReports/Postgresql/*` files into `reports/pentaho/`
  without deleting tenant subdirs or custom-only files.
- Tenant overwrite: drop a same-named file in `reports/pentaho/<tenantId>/`
  (e.g. `default/`). It wins over the shared flat file. Keep the shared
  dir flat; only tenant overwrites use subfolders.
- **0-byte rule**: many upstream `.prpt` files are 0 bytes by design and always
  return HTTP 500 on `/runreports/`. That is not a deploy bug. List usable reports:
  `find reports/pentaho -name '*.prpt' -size +0c | sort`.
- `.prpt` files are binary zips. Use `ls -l` and `file` only, never a text reader.

## Postgres 19 upgrade note

- Fresh `pgdata` volume: first boot of `db` runs
  `config/postgres-init/01-init.sh` (creates `fineract_tenants` and
  `fineract_default`) and `02-gateway.sh` (role plus `messagegateway` DB).
  Then Fineract Liquibase and the gateway's own embedded migrations run automatically.
- Reusing an old Postgres 18 `pgdata` volume under `postgres:19` does not
  boot cleanly. Either `pg_upgrade` the data dir or start a fresh volume.
- `docker compose down -v` DESTROYS all data. Never run it against live data.
  Only throwaway copies, with explicit approval.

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

This repo is public. Never commit `.env`, key material, report binaries, or
`docs/superpowers/` (see `.gitignore`). The isolated upgrade copy under
`/tmp/opencode` stays local and is never pushed.
