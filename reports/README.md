# Reports directory

Flat layout — this is deliberate. The Pentaho service resolves:

1. `/opt/pentahoReports/<tenantId>/<report>.prpt` (per-tenant overwrite)
2. `/opt/pentahoReports/<report>.prpt` (shared default)

## `pentaho/`

Populate with:

```bash
./scripts/sync-reports.sh --db postgresql
```

then drop your custom `.prpt` files next to the upstream ones.
Per-tenant overwrites go in `pentaho/<tenantId>/`, e.g. `pentaho/default/`,
containing **only** the files that differ for that tenant.

Add/remove/edit files here anytime — the container reads them per request,
no image rebuild needed.

## `birt/`

Same convention for BIRT files (flat + optional `<tenantId>/` subfolder).
Create the folder even if empty so the `:ro` mount in compose never fails:

```bash
mkdir -p reports/birt
```
