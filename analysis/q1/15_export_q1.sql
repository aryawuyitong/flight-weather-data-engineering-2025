-- Run after 14_q1_departure_analysis.sql.
-- Export all 132 result rows as Q1_results.csv, with a header.
SELECT *
FROM public.q1_departure_summary
ORDER BY analysis_level, airport, bts_month NULLS FIRST,
         scheduled_local_hour NULLS FIRST;
