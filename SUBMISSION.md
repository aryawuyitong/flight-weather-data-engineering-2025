# Team 06 final submission guide

95-815 Data Engineering, Fall 2026, Section A2.

## Final materials

| Deliverable | Location and submission format |
|---|---|
| Final report | [Editable Google Doc](https://docs.google.com/document/d/1hc72UfiENSuQ_E2tdFG6NXQIGMOgOFXzCoil_nhyK_U). Export the final version as a PDF for Canvas. The body must be 8–10 pages, including figures and tables; the reference list is excluded from this limit. |
| Code and scripts | [Public repository](https://github.com/aryawuyitong/flight-weather-data-engineering-2025). Include this link in the PDF report. |
| Final video walkthrough | [Team06 M3 Data Pipeline Walkthrough](https://drive.google.com/file/d/1uDnxzJzXfylV9dASkl8mI6c0pTJFjaEv/view). Include this final-video link in the PDF report. |
| Meeting record | [Original Google Doc](https://docs.google.com/document/d/1qPMsIbAI0hITuTOXwzcpMWom0sYcm_xOW6Gk-1WNFCs). Keep this link in the report so the teaching team can inspect decisions, action items and version history. |

The editable report source and this guide do not replace the PDF submitted to
Canvas. The video is the technical walkthrough, separate from the classroom
presentation. Drive resources keep their existing permissions; check that the
teaching team can open them without requesting access.

## Code navigation: rubric B1 and B2

| Pipeline step | Code and instructions |
|---|---|
| Airport ingestion and cleaning | [ingestion/airports/README.md](ingestion/airports/README.md), load_airports.py and cleaned_airports.sql |
| Flight acquisition, staging and raw loading | [ingestion/flights/README.md](ingestion/flights/README.md), fetch_flights.py and its generated load_flights.sql |
| Flight quality checks and baseline cleaning | ingestion/flights/quality_checks_flights.sql, clean_flights.sql and flights_helpers.sql |
| Weather JSON acquisition, raw storage and cleaning | [ingestion/weather/README.md](ingestion/weather/README.md), acquire_weather.py, load_weather.py, clean_weather.py and its sql/ directory |
| Time review, correction, integration and serving | The seven numbered files in [sql/](sql/), or [restore_views.sql](restore_views.sql) |
| Final data-quality checks | [checks/](checks/) and the expected results in the root README |
| Q1 analysis and figures | [analysis/q1/README.md](analysis/q1/README.md), SQL, exported CSV and plot_q1.py |
| Q2/Q3 analysis and figures | [analysis/q2_q3/README.md](analysis/q2_q3/README.md), SQL, exported CSV and plot_q2_q3.py |
| Actual-system walkthrough queries | [demo/09_walkthrough_queries.sql](demo/09_walkthrough_queries.sql) |

Start with [README.md](README.md) and [UPSTREAM_RUN_ORDER.md](UPSTREAM_RUN_ORDER.md)
for file purposes, prerequisites and execution order. Python 3.11+ is required
for the pinned analysis dependencies. Install each ingestion component's own
requirements when rebuilding that component.

Large preserved raw datasets are linked in [DATA_SOURCES.md](DATA_SOURCES.md).
The flight loader is generated on the review machine to use its local file paths;
its absence from Git is intentional. Flight upstream SQL uses psql meta-commands
and runs through psql or pgAdmin PSQL Tool. The final view scripts and read-only
checks can run in Query Tool after their prerequisites exist.

The two analysis scripts were rerun successfully on the bundled 132-row Q1 and
65-row Q2/Q3 exports. Their count, rate and cross-question reconciliation checks
passed, and figures were regenerated. This verifies analysis reproduction from
the exports. A complete rebuild from preserved raw inputs into an empty database
has not been tested. Use a separate empty review database for a rebuild, following
the run-order document.

## Final checks before submitting

- Export the latest report as PDF and verify the 8–10 page body limit, excluding references.
- Keep the repository, final walkthrough and meeting-record links in that PDF.
- Confirm that all pipeline code and the README/run-order instructions remain accessible.
- Confirm that the final video has voice-over and shows actual raw, staging, cleaned and serving data, including structure, sample records and quality issues, plus PostgreSQL tables/query results or scripts running. Slides alone do not meet the walkthrough requirement.
- Keep the original meeting document available for review of at least weekly meetings, decisions, action items and version history. A repository link to it does not establish that the frequency requirement has been met.
- Package the final PDF and, optionally, a copy of these links in one ZIP. Code files and the video need not be duplicated in the ZIP when the permitted links are included in the report and accessible.
- Upload all final files together in one Canvas submission attempt. Only the latest submission is graded, so a later attempt must contain the complete set again.
- Check the Canvas submission confirmation and uploaded file names.

The classroom presentation is submitted separately as Google Slides in the
instructor-designated folder at least one hour before the section session.
Everyone must speak; do not run live code or system demos during that presentation.
