-- Captured from the team database export; base tables must already exist.
BEGIN;
SET LOCAL search_path = pg_catalog, public;
SET LOCAL TIME ZONE 'UTC';

CREATE OR REPLACE VIEW public.q1_departure_summary AS
 WITH cohort AS (
         SELECT flights_merged_corrected.origin AS airport,
            EXTRACT(month FROM flights_merged_corrected.flight_date)::integer AS bts_month,
            EXTRACT(hour FROM flights_merged_corrected.sched_dep_local)::integer AS scheduled_local_hour,
            flights_merged_corrected.cancelled,
            flights_merged_corrected.dep_del15,
            flights_merged_corrected.dep_delay_minutes
           FROM flights_merged_corrected
          WHERE flights_merged_corrected.is_study_departure IS TRUE AND flights_merged_corrected.flight_date >= '2025-01-01'::date AND flights_merged_corrected.flight_date < '2026-01-01'::date
        ), summary AS (
         SELECT
                CASE
                    WHEN GROUPING(cohort.bts_month) = 0 THEN 'month'::text
                    WHEN GROUPING(cohort.scheduled_local_hour) = 0 THEN 'hour'::text
                    ELSE 'airport'::text
                END AS analysis_level,
            cohort.airport,
            cohort.bts_month,
            cohort.scheduled_local_hour,
            count(*) AS scheduled_departures,
            count(*) FILTER (WHERE cohort.cancelled IS TRUE) AS cancelled_flights,
            count(*) FILTER (WHERE cohort.cancelled IS FALSE AND cohort.dep_del15 IS NOT NULL) AS delay_rate_denominator,
            count(*) FILTER (WHERE cohort.cancelled IS FALSE AND cohort.dep_del15 IS TRUE) AS delayed_15plus_flights,
            count(cohort.dep_delay_minutes) FILTER (WHERE cohort.cancelled IS FALSE) AS mean_delay_denominator,
            round(avg(cohort.dep_delay_minutes) FILTER (WHERE cohort.cancelled IS FALSE), 2) AS mean_nonnegative_dep_delay_min,
            round(avg(cohort.dep_delay_minutes) FILTER (WHERE cohort.cancelled IS FALSE AND cohort.dep_delay_minutes >= 15), 2) AS mean_delay_among_15plus_flights_min
           FROM cohort
          GROUP BY GROUPING SETS ((cohort.airport), (cohort.airport, cohort.bts_month), (cohort.airport, cohort.scheduled_local_hour))
        )
 SELECT analysis_level,
    airport,
    bts_month,
    scheduled_local_hour,
    scheduled_departures,
    cancelled_flights,
    scheduled_departures - cancelled_flights AS noncancelled_flights,
    delay_rate_denominator,
    delayed_15plus_flights,
    mean_delay_denominator,
    scheduled_departures - cancelled_flights - delay_rate_denominator AS missing_delay_flag_count,
    scheduled_departures - cancelled_flights - mean_delay_denominator AS missing_delay_minutes_count,
    round(100.0 * cancelled_flights::numeric / NULLIF(scheduled_departures, 0)::numeric, 2) AS cancellation_rate_pct,
    round(100.0 * delayed_15plus_flights::numeric / NULLIF(delay_rate_denominator, 0)::numeric, 2) AS departure_delay_15plus_rate_pct,
    mean_nonnegative_dep_delay_min,
    mean_delay_among_15plus_flights_min
   FROM summary;

COMMIT;
