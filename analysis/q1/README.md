# Q1 analysis: 2025 flight disruption patterns

This package contains the verified Q1 export, its SQL, three reproducible figures,
and English findings for the final report. It is the Q1 analysis component, not
the complete ingestion, cleaning or integration submission.

## Files and run order

1. `14_q1_departure_analysis.sql`: create the Q1 summary view in the shared
   PostgreSQL database. It requires the already verified
   `public.flights_merged_corrected` serving view and its upstream tables/views.
2. `15_export_q1.sql`: select all summary rows. Export the result from pgAdmin
   as `Q1_results.csv`, with a header. The included CSV is the team's actual
   export analyzed here.
3. `plot_q1.py`: validate counts/rates and generate the figures and findings.
   With Python, pandas, numpy and matplotlib installed, run:

   ```bash
   python plot_q1.py Q1_results.csv regenerated_outputs
   ```

4. `Q1_01_airport_comparison`, `Q1_02_monthly_patterns`, and
   `Q1_03_hourly_patterns`: SVG versions (the script also regenerates PNG) of the three figures.
5. `Q1_findings.md`: English report text and methods; `Q1_findings.json` contains
   supporting numbers. The airport, monthly, hourly and hour-window CSVs contain
   the separate summaries used for charts and interpretation.

## Definitions and validation

- The cohort is 1,103,642 study-airport scheduled departures with BTS flight_date
  in 2025. Cancellations are retained. This is not the count of all integrated
  flights, which also includes study arrivals.
- Airport, monthly and hourly outputs summarize the same cohort. Do not add
  these three levels together.
- Cancellation denominator: all scheduled departures. Delay-rate denominator:
  noncancelled flights with a known delay flag. Mean nonnegative delay includes
  zero-delay observations. Conditional mean among flights delayed at least
  15 minutes is a separate measure.
- The 132 export rows comprise 4 airport, 48 month and 80 observed hour groups.
  Missing airport/hour groups are not zero-percent rates.
- Each level reconciles to 1,103,642 departures, 13,716 cancellations,
  1,089,926 valid noncancelled delay observations and 261,197 delayed flights.
- Hourly groups with fewer than 1,000 eligible delay observations are shown with
  hollow markers and actual counts. No flights are dropped from the summaries.
- Exported percentages and means are rounded to two decimals. Rates in combined
  hour windows are recomputed from integer counts. Weighted reconstructions of
  exported means are approximate because of rounding.
- These findings are descriptive. Q1 does not establish weather causes or
  remove differences in airline, route, season or scheduled-hour mix.

The chart script and reconciliation checks ran successfully on the included CSV.
The upstream pipeline and new SQL must be run in the team's database; no database
credentials are embedded in this package.
