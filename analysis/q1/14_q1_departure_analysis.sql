BEGIN;

CREATE OR REPLACE VIEW public.q1_departure_summary AS
WITH cohort AS (
    SELECT
        origin AS airport,
        EXTRACT(MONTH FROM flight_date)::integer AS bts_month,
        EXTRACT(HOUR FROM sched_dep_local)::integer AS scheduled_local_hour,
        cancelled,
        dep_del15,
        dep_delay_minutes
    FROM public.flights_merged_corrected
    WHERE is_study_departure IS TRUE
      AND flight_date >= DATE '2025-01-01'
      AND flight_date < DATE '2026-01-01'
),
summary AS (
    SELECT
        CASE
            WHEN GROUPING(bts_month) = 0 THEN 'month'
            WHEN GROUPING(scheduled_local_hour) = 0 THEN 'hour'
            ELSE 'airport'
        END AS analysis_level,
        airport,
        bts_month,
        scheduled_local_hour,
        COUNT(*) AS scheduled_departures,
        COUNT(*) FILTER (WHERE cancelled IS TRUE) AS cancelled_flights,
        COUNT(*) FILTER (
            WHERE cancelled IS FALSE AND dep_del15 IS NOT NULL
        ) AS delay_rate_denominator,
        COUNT(*) FILTER (
            WHERE cancelled IS FALSE AND dep_del15 IS TRUE
        ) AS delayed_15plus_flights,
        COUNT(dep_delay_minutes) FILTER (
            WHERE cancelled IS FALSE
        ) AS mean_delay_denominator,
        ROUND(AVG(dep_delay_minutes) FILTER (
            WHERE cancelled IS FALSE
        ), 2) AS mean_nonnegative_dep_delay_min,
        ROUND(AVG(dep_delay_minutes) FILTER (
            WHERE cancelled IS FALSE AND dep_delay_minutes >= 15
        ), 2) AS mean_delay_among_15plus_flights_min
    FROM cohort
    GROUP BY GROUPING SETS (
        (airport),
        (airport, bts_month),
        (airport, scheduled_local_hour)
    )
)
SELECT
    analysis_level,
    airport,
    bts_month,
    scheduled_local_hour,
    scheduled_departures,
    cancelled_flights,
    scheduled_departures - cancelled_flights AS noncancelled_flights,
    delay_rate_denominator,
    delayed_15plus_flights,
    mean_delay_denominator,
    scheduled_departures - cancelled_flights - delay_rate_denominator
        AS missing_delay_flag_count,
    scheduled_departures - cancelled_flights - mean_delay_denominator
        AS missing_delay_minutes_count,
    ROUND(100.0 * cancelled_flights
        / NULLIF(scheduled_departures, 0), 2) AS cancellation_rate_pct,
    ROUND(100.0 * delayed_15plus_flights
        / NULLIF(delay_rate_denominator, 0), 2)
        AS departure_delay_15plus_rate_pct,
    mean_nonnegative_dep_delay_min,
    mean_delay_among_15plus_flights_min
FROM summary;

COMMIT;

SELECT
    airport,
    scheduled_departures,
    cancelled_flights,
    delay_rate_denominator,
    delayed_15plus_flights,
    cancellation_rate_pct,
    departure_delay_15plus_rate_pct,
    mean_nonnegative_dep_delay_min,
    mean_delay_among_15plus_flights_min,
    missing_delay_flag_count,
    missing_delay_minutes_count
FROM public.q1_departure_summary
WHERE analysis_level = 'airport'
ORDER BY airport;

