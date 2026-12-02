# Flight ingestion and baseline cleaning

These are the original Team 06 flight pipeline scripts. They preserve the BTS
source values and build the baseline Flight tables. Final analysis uses the later
review/correction and serving views described below.

## Inputs and environment

- Python 3.10+; `fetch_flights.py` uses only the standard library.
- A PostgreSQL server and psql client, or pgAdmin's **PSQL Tool**.
- The twelve preserved 2025 monthly BTS ZIPs from the
  [flight raw archive](https://drive.google.com/drive/folders/1HkuzpgTq6aFo6YNb4OZ8UYcbKEE06Nry).
- The [original acquisition manifest](https://drive.google.com/file/d/1CM-73JwVVWapSrOVqZ1op9BO4tsgFGdS/view)
  provides captured row counts and SHA-256 hashes.

The archive contains public BTS data. Use the preserved ZIPs for the reported
snapshot rather than assuming a fresh download is identical.

Create `data/raw/` beside `fetch_flights.py` and copy the twelve ZIPs into it.
The script writes staged monthly CSVs under `data/staging/` and its working
manifest under `data/manifest.csv`. Keep `flights_helpers.sql` beside the two
SQL files that include it.

## Run order

Use a separate empty review database for ingestion/rebuild. The original SQL
drops and recreates tables; it is not a read-only check of the working project
database. Load the Airport reference first if you want Flight quality check 33
to run against it.

From the repository root:

```bash
python ingestion/flights/fetch_flights.py --skip-download
```

This reads the cached ZIPs, regenerates staging CSVs and the working manifest,
and creates `ingestion/flights/load_flights.sql` with paths for the current
computer. Without `--skip-download`, the script downloads the monthly ZIPs.

Connect psql or PSQL Tool to the intended review database, then execute:

```text
1. ingestion/flights/load_flights.sql       (generated locally)
2. ingestion/flights/quality_checks_flights.sql
3. ingestion/flights/clean_flights.sql
```

The last two files include `flights_helpers.sql` automatically. These scripts
use psql commands such as `\copy`, `\ir`, `\set` and `\echo`; run them
as files through psql / **PSQL Tool**, not by pasting them into Query Tool.

The generated loader is intentionally absent from this repository because it
contains machine-specific paths. Regenerate it after moving the project. Keep
generated loaders and `data/` out of Git.

For the captured snapshot, the manifest records 7,001,619 nationwide flights and
2,142,858 flights touching ATL, DEN, ORD or SFO. The database load checks each
month against that manifest. Quality checks are recorded in `dq_log_flights`.

## Baseline versus final serving data

The original `clean_flights.sql` retains the v1 arrival-date rollover rule:
it adds a day when the arrival clock is earlier than the departure clock.
The final project reviews and corrects this in a separate layer while keeping
the original fields. After upstream Flight, Airport and Weather tables exist,
run the repository's `restore_views.sql` in its documented dependency order.

Relevant later files are:

- `sql/02_arrival_time_review.sql`
- `sql/03_flights_time_corrected.sql`
- `sql/05_flights_merged_corrected.sql`
- `sql/06_q1_departure_summary.sql`
- `sql/07_weather_disruption_summary.sql`

Use `public.flights_merged_corrected` as the final serving view and the final
summary views for report results. The baseline cleaner's diagnostic delay
percentage uses an older numerator policy; it is not the final Q1 metric.

Once dependent views exist, the baseline table-rebuilding scripts cannot be
treated as safely rerunnable in the shared database. Use the read-only queries
under `checks/` for normal verification.

These files were collected and reviewed for the repository. A complete rebuild
from an empty database has not been tested as part of this handoff.

