# Flight delays and weather across four U.S. airports

PostgreSQL pipelines integrating **2025 BTS flight records**, **OurAirports airport
metadata**, and **Open-Meteo ERA5 hourly weather** for ATL, DEN, ORD and SFO.

95-815 Data Engineering, Fall 2026, Section A2, Team 06.
Team: Donald Taggart, Faith Ajumobi, Samuel McMillan and Yitong Wu.

## Final deliverables

| Material | Location |
|---|---|
| Final report, editable source | [Google Doc](https://docs.google.com/document/d/1hc72UfiENSuQ_E2tdFG6NXQIGMOgOFXzCoil_nhyK_U) — submit an 8–10 page PDF to Canvas, excluding references |
| Final technical video walkthrough | [Pipeline walkthrough](https://drive.google.com/file/d/1uDnxzJzXfylV9dASkl8mI6c0pTJFjaEv/view) |
| Meeting record | [Original meeting document](https://docs.google.com/document/d/1qPMsIbAI0hITuTOXwzcpMWom0sYcm_xOW6Gk-1WNFCs) |
| Code, file purposes and execution order | This repository, [UPSTREAM_RUN_ORDER.md](UPSTREAM_RUN_ORDER.md) and the source-folder READMEs |

See [SUBMISSION.md](SUBMISSION.md) for the deliverable checklist and where to find
the code for each pipeline stage. Include this repository link and the final
walkthrough link in the submitted report. Google Drive materials retain their
existing access permissions; teaching-team access must work without requesting
additional access.

## Questions

1. How do departure delays and cancellations vary by airport, month and local hour?
2. How are precipitation, snowfall and wind associated with disruptions?
3. How do airports differ within common weather categories?

These comparisons describe associations, not causes or a controlled ranking of
airport resilience.

## Repository

| Stage | Code and evidence |
|---|---|
| Airport ingestion and cleaning | [ingestion/airports](ingestion/airports) |
| BTS acquisition, staging, raw loading and baseline cleaning | [ingestion/flights](ingestion/flights) |
| Weather JSON acquisition, raw text/JSONB ingestion and typed cleaning | [ingestion/weather](ingestion/weather) |
| Timezone-aware review, correction, integration and SQL summaries | [sql](sql), [restore_views.sql](restore_views.sql) |
| Quality checks | [checks](checks) |
| Q1 analysis, summary data and figures | [analysis/q1](analysis/q1) |
| Q2/Q3 analysis, summary data and figures | [analysis/q2_q3](analysis/q2_q3) |
| Actual-system walkthrough queries | [demo/09_walkthrough_queries.sql](demo/09_walkthrough_queries.sql) |
| Captured view definitions and validation snapshot | [evidence](evidence), [view dependencies](metadata/view_dependencies.csv) |

Large raw files are outside Git; see [DATA_SOURCES.md](DATA_SOURCES.md).
Summary CSVs and SVG charts are included. The plotting scripts also regenerate PNGs.

## Reproduce analyses without a database

Use Python 3.11+ and install the analysis dependencies. NumPy 2.3.0 requires
Python 3.11 or newer. Root requirements record the versions used for these
analyses; ingestion has separate requirements.

```bash
python -m pip install -r requirements.txt
python analysis/q1/plot_q1.py analysis/q1/Q1_results.csv regenerated/q1
python analysis/q2_q3/plot_q2_q3.py analysis/q2_q3/Q2_Q3_results.csv analysis/q1/Q1_results.csv regenerated/q2_q3
```

The scripts validate the bundled exports, generate charts and write English findings.

## Database run order

For a complete rebuild, use a separate empty review database. Set DATABASE_URL
locally using the placeholder in [.env.example](.env.example).

1. Load the preserved airport CSV and run its baseline cleaner.
2. Load the preserved weather JSON and run its cleaning/verification route.
3. Stage the twelve BTS ZIPs and regenerate the local flight loader. Run the raw
   loader, quality checks and baseline cleaner through **psql or pgAdmin PSQL
   Tool**: these upstream SQL files use psql meta-commands.
4. Run restore_views.sql, or the seven sql/ files in numeric order. These ordinary
   SQL scripts can run in Query Tool. Cleaned upstream tables must already exist.
5. Run read-only checks, export the summaries and run the analysis scripts.

See [UPSTREAM_RUN_ORDER.md](UPSTREAM_RUN_ORDER.md) and source-folder READMEs.
The working shared database already contains the views; ordinary review uses
read-only checks. A full rebuild into an empty database was not tested during
repository preparation.

**public.flights_merged_corrected** is the final analysis-serving view.
public.flights_merged preserves the baseline. Exported SQL bodies are unchanged;
wrappers fix the transaction-local search path and display timezone.

## Validated snapshot

| Quantity | Value |
|---|---:|
| Integrated unique flights | 2,142,858 |
| Study departures used for Q1/Q2/Q3 | 1,103,642 |
| Eligible study arrivals | 1,103,643 |
| Full cleaned hourly weather rows | 35,136 |
| Weather rows in the four local 2025 calendar years | 35,040 |
| Clean/raw weather measurement cells checked | 491,904 |
| Local arrival dates corrected | 5,401 |
| Study-arrival weather keys changed | 157 |
| Unresolved arrivals retained | 1 |
| Preserved raw-duration conflicts in the both-study audit | 2 |

Weather includes a UTC boundary supplement on January 1, 2026; 8,784 rows per
airport does not mean 2025 is a leap year. Corrected arrival UTC is defined for
study-arrival scope. Nonstudy airport-reference gaps remain flagged without
removing flights.

| Check | Captured expected result |
|---|---|
| checks/08_verify_final_snapshot.sql | 14 serving checks PASS |
| checks/11_validate_weather.sql | Four PASS rows; 8,784 full / 8,760 local-year hours and 122,976 measurement cells per airport; issue counts zero |
| checks/12_check_monthly_coverage.sql | Four PASS rows; 12 nonempty BTS flight-date months in both directions per airport |
| checks/13_check_airport_references.sql | Four documented reference gaps, 19,872 distinct retained flights, zero missing study endpoints; an exception report with no PASS column |

Check 11 compares stored raw-hourly payloads, not original JSON byte hashes.
Check 12 establishes nonempty coverage, not independent source completeness.
Check 13 repeats the global affected-flight count; do not sum that repeated column.

## Findings

- DEN has the highest annual departure-delay rate (25.57%); ORD has the highest
  cancellation rate (1.73%) and mean nonnegative departure delay (20.50 minutes).
- Count-weighted delay rates are 12.68% at scheduled local 06:00–09:59 and 32.77%
  at 16:00–21:59. Each airport has a higher rate in the later window.
- Pooled delay rates rise from 22.20% at zero precipitation to 49.60% at >2 mm.
  Snow-associated cancellation rates are 9.52%, versus 1.11% without snowfall.
- At >2 mm precipitation, DEN has the highest delay rate but lowest cancellation
  rate. Both outcomes matter.

![Weather associations](analysis/q2_q3/Q2_01_weather_associations.svg)

Full methods and counts are in the analysis findings. Delay-rate denominators
exclude cancellations; cancellation rates use all scheduled departures. Empty
groups have undefined rates. SFO has no positive-snowfall sample, and ATL snowfall
and ATL/SFO highest-wind groups have limited airport-hour support. ERA5 is gridded
reanalysis. Precipitation and snowfall are preceding-hour accumulations at the
matched timestamp. Flights sharing weather hours and adjacent hours are correlated.

## Verification notes

The shared snapshot supplied successful SQL checks and reconciled CSV results.
Analysis scripts ran and figures were inspected. View definitions and dependencies
were checked. The public airport loader adapts connection/path configuration and
makes replacement explicit; this adaptation was statically checked, not rerun
on the shared database. Historical baseline scripts and later correction layers
remain labelled. No complete empty-database rebuild is claimed.
