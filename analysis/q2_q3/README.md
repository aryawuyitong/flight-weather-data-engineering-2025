# Q2/Q3 analysis package

This is the weather analysis component of the project, not the full pipeline submission.

1. Run `16_weather_analysis.sql` in the shared PostgreSQL database after building and validating `public.flights_merged_corrected`.
2. Export the final 65 rows as `Q2_Q3_results.csv`. The included CSV is the team's actual export analyzed here.
3. Run `python plot_q2_q3.py Q2_Q3_results.csv Q1_results_reference.csv regenerated_outputs` with Python, pandas, numpy and matplotlib installed. The Q1 reference export enables cross-question count reconciliation.
4. Use the three SVG figures (the script also regenerates PNG), the English `Q2_Q3_findings.md`, and supporting CSV/JSON files for the report and presentation. The two analysis questions have separate interpretations despite sharing one SQL summary.

`Q2_pooled_weather_summary.csv` contains pooled results; `Q3_airport_weather_summary.csv` contains individual airport results. `Q2_weather_contrasts.csv` calculates highest-bin versus baseline differences from integer counts, not rounded exported percentages. Missing/invalid and empty bins remain in the full source CSV. Empty-group rates remain NULL.

The local analysis and validation passed on the included export. The upstream database pipeline is a prerequisite and is not rebuilt by this script. No credentials are included.
