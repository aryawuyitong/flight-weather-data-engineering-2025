# Pipeline run order

Source code is included under ingestion/. Large preserved raw inputs are linked
from [DATA_SOURCES.md](DATA_SOURCES.md). Use the bundled CSV summaries to reproduce
the analyses without connecting to a database.

## Inspect the existing database

Use the read-only checks under checks/ and run individual blocks from
demo/09_walkthrough_queries.sql. The eight views already exist in the validated
shared snapshot. Original loaders and baseline cleaners can replace/drop tables,
so they are rebuild steps, not verification queries.

## Rebuild in a separate empty PostgreSQL database

Set DATABASE_URL locally and check the target before loading:

```sql
SELECT current_database(), current_user;
```

| Order | Action |
|---:|---|
| 1 | Install ingestion/airports/requirements.txt. Load the preserved airports.csv with ingestion/airports/load_airports.py, then run cleaned_airports.sql. |
| 2 | Restore the eight weather JSON responses under ingestion/weather/raw_json/, matching metadata/acquisition_manifest.json. Follow the weather README to load and clean them using DATABASE_URL. |
| 3 | Place all twelve BTS ZIPs under ingestion/flights/data/raw/. Run fetch_flights.py --skip-download from that source directory. It restages ZIPs, rewrites its working manifest and generates load_flights.sql with correct local paths. |
| 4 | Run that generated flight loader through psql or pgAdmin PSQL Tool, then quality_checks_flights.sql and clean_flights.sql. Keep flights_helpers.sql beside those SQL files. |
| 5 | Run restore_views.sql, or the seven files under sql/ in numeric order. Upstream cleaned tables must already exist. |
| 6 | Run checks, export the Q1/Q2/Q3 summaries and reproduce plots. |

The airport loader was adapted to read its connection from the environment and
to require explicit replacement. The original baseline cleaner remains preserved.
The flight loader is generated on the destination machine; an old teammate's
absolute paths are not shipped as executable configuration.

Weather's server route is load_weather.py followed by clean_weather.py. The
original local-audit utilities are historical support code, not an alternative
AWS verification route; follow their README labels. Preserved raw inputs reproduce
the snapshot. A fresh acquisition may differ and needs its own provenance checks.

## Restore eight views

The wrapper uses a transaction-local search path of pg_catalog, public because
some captured public references are unqualified. It fixes the display timezone
to UTC within that transaction and does not reload base data.

| File | View(s) |
|---|---|
| sql/01_weather_local_views.sql | clean_weather.hourly_local; clean_weather.hourly_2025_local |
| sql/02_arrival_time_review.sql | public.flight_arrival_time_review |
| sql/03_flights_time_corrected.sql | public.flights_time_corrected |
| sql/04_legacy_flights_merged.sql | public.flights_merged |
| sql/05_flights_merged_corrected.sql | public.flights_merged_corrected |
| sql/06_q1_departure_summary.sql | public.q1_departure_summary |
| sql/07_weather_disruption_summary.sql | public.weather_disruption_summary |

The final serving view is flights_merged_corrected. The original flight cleaner
contains its earlier local-clock rollover inference; the review/correction layer
implements the final time policy. The baseline cleaner's end-of-script rates
also differ from the final Q1 denominator policy.

## Validate and export

See the README check table for expected captured results:
checks/08_verify_final_snapshot.sql, checks/11_validate_weather.sql,
checks/12_check_monthly_coverage.sql and checks/13_check_airport_references.sql.
Check 11 additionally needs raw_weather.hourly; check 13 needs raw_airports.
Check 13 documents retained exceptions and does not have a PASS column.

Export all 132 Q1 rows to analysis/q1/Q1_results.csv. Export all 65 weather
summary rows to analysis/q2_q3/Q2_Q3_results.csv, including empty and missing bins.
Never add repeated analysis levels/variables or add ALL_4 to its components.

A complete empty-database replay was not tested during repository preparation.
Successful existing-database query results, preserved view definitions and
reconciled analysis exports are separate verification evidence. No automatic
CASCADE drops or shared-database reload is part of the review route.

