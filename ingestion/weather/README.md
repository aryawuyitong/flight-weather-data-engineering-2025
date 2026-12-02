# Weather ingestion and cleaning

This module preserves the team's Weather Python and SQL sources in the directory layout their relative paths expect. It supplies the standard PostgreSQL route from original Open-Meteo JSON to separate raw and cleaned schemas. The optional historical CSV-audit utilities are also retained.

The canonical integration input is `clean_weather.hourly`, including UTC boundary hours. The local-calendar view is a separate selection of the same observations.

## Preserved inputs

Get the eight original JSON files from the team's [Weather data folder](https://drive.google.com/drive/folders/132k5M9e2OSMiyXQVm881v1b-q6V7YFr8). Copy them into this module's `raw_json/` directory without editing their bytes.

For each airport `ATL`, `DEN`, `ORD`, and `SFO`, the required names are:

- `raw_json/<IATA>_2025.json`: 8,760 UTC hours.
- `raw_json/<IATA>_boundary_2026-01-01.json`: 24 additional UTC hours.

The checked-in `metadata/acquisition_manifest.json` records all eight exact relative paths, request settings, retrieval metadata, byte counts, and SHA-256 hashes. `config.json` records ERA5, GMT timestamps, Celsius, m/s wind, mm precipitation, cm snowfall, and the four airport coordinates.

Raw JSON and generated outputs are not included in this repository. The preserved snapshot contains 35,136 hourly rows. Its local-calendar 2025 selection contains 35,040 rows.

## Run against PostgreSQL

Use Python 3.10 or later. Run these commands from `ingestion/weather/` after placing the original files as described above:

```bash
python -m pip install -r requirements.txt
export DATABASE_URL='postgresql://USER:PASSWORD@HOST:5432/DATABASE'

python load_weather.py --data-dir .
python load_weather.py --data-dir . --verify
python clean_weather.py --data-dir .
python clean_weather.py --data-dir . --verify-only
```

Use the database connection settings supplied by the team. The example contains placeholders, and no working database credential is included here.

| Step | Code | Result |
|---|---|---|
| Raw ingestion | `load_weather.py`, `sql/01_create_raw_weather.sql` | Original response text and JSONB in `raw_weather.documents`; flattened, unmodified hourly payloads in `raw_weather.hourly` |
| Cleaning | `clean_weather.py`, `sql/04_clean_weather.sql` | Typed `clean_weather.hourly`, airport timezone mapping, local-time views, and a cleaning-run record |
| Verification | Loader `--verify`; cleaner `--verify-only`; `sql/05_verify_clean_weather.sql` | Source/provenance, counts, keys, domains, and cleaning checks; cleaner writes `evidence/team_database_verification.json` |

Matching existing raw files are reused; conflicting stored sources are rejected. Cleaning preserves source measurements and keeps raw data separate. Both verification modes inspect existing database data; they do not rerun ingestion or cleaning. The cleaner's verification mode still writes its local evidence JSON.

Expected snapshot counts are eight raw documents, 35,136 raw hours, 35,136 full clean hours, four timezone rows, and 35,040 local-calendar 2025 hours.

## Acquisition and historical utilities

- `acquire_weather.py` is the original public-API acquisition and initial flattening code. For a fresh acquisition, run `python acquire_weather.py` in a separate working copy. It creates raw JSON, per-request receipts, a new manifest, and initial CSV/quality outputs. Existing JSON reuse also requires matching `metadata/receipts/` files. Fresh API responses can differ from the preserved snapshot; use the original JSON and checked-in manifest to reproduce the reported dataset.
- `audit_cleaned_outputs.py` independently compares preserved clean CSVs against original JSON using Decimal and zoneinfo. It additionally requires `cleaned/weather_clean_all.csv`, `cleaned/weather_clean_2025_local.csv`, and `cleaned/airport_timezones.csv`, available in the team's [Weather cleaned-data folder](https://drive.google.com/drive/folders/1m15z3dw2ccSMNDD1kngFH6IbyfF33f79). Then run `python audit_cleaned_outputs.py --data-dir .`. This is a CSV audit, not a direct AWS database audit; the PostgreSQL cleaner does not automatically export those CSVs.
- `build_quality_summary.py` is retained as a historical local-evidence reporting utility. It requires the original CSVs plus `quality/independent_audit.json`, `quality/sql_cleaning_summary.json`, and `evidence/cleaning_sql_query_results.json`. Its original output includes a historical pending-AWS-deployment entry. It is excluded from the current AWS run order; use the project's current SQL acceptance checks and recorded AWS results for final deployment status.

The Node/PGlite execution route is not bundled in this standard-PostgreSQL module. Original local evidence remains separate from subsequent AWS verification.

## Scope and verification limits

Weather joins use airport IATA code plus a resolved UTC hour. Rain, total precipitation, and snowfall accumulate over the hour preceding the matched timestamp; wind and temperature use their documented hourly reading. Keep the full clean table for integration boundaries, and use the local-year view when explicitly studying each airport's local calendar.

ERA5 is gridded reanalysis, rather than an airport weather-station observation. Weather category thresholds and flight metrics are defined in the downstream analysis scripts.

These source files and their relative-path layout have been inspected. A fresh full-database rebuild from this repository has not been executed during this assembly.

