# Reports directory

Flat layout, and that is deliberate. The Pentaho service resolves:

1. `/opt/pentahoReports/<tenantId>/<report>.prpt` (per-tenant overwrite)
2. `/opt/pentahoReports/<report>.prpt` (shared default)

## `pentaho/`

Populate with:

```bash
./scripts/sync-reports.sh --db postgresql
```

then drop your custom `.prpt` files next to the ones from the pentaho repo.
Per-tenant overwrites go in `pentaho/<tenantId>/`, e.g. `pentaho/default/`,
containing only the files that differ for that tenant.

Add, remove, or edit files here anytime. The container reads them per request,
so no image rebuild is needed.

## `birt/`

Same convention for BIRT files (flat, plus an optional `<tenantId>/` subfolder).
Create the folder even if empty so the `:ro` mount in compose never fails:

```bash
mkdir -p reports/birt
```
