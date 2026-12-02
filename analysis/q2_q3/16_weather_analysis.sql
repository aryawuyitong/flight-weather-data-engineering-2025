-- Q2 and Q3: weather associations, using the same 2025 departure cohort as Q1.
-- Run the whole file in pgAdmin. Export the final 65-row result as Q2_Q3_results.csv.
-- Requires public.flights_merged_corrected, created and checked earlier.
-- Creates a view only; no raw or cleaned records are changed.
-- Bins are analysis choices, NOT official weather severity thresholds.
-- Delay rates exclude cancellations. Zero-observation groups have NULL rates.

BEGIN;

CREATE OR REPLACE VIEW public.weather_disruption_summary AS
WITH airport_scopes(airport) AS (
    VALUES ('ALL_4'), ('ATL'), ('DEN'), ('ORD'), ('SFO')
),
bin_definitions(weather_variable, bin_order, weather_bin) AS (
    VALUES
        ('precipitation_mm', 0, '0 mm'),
        ('precipitation_mm', 1, '>0 to 0.5 mm'),
        ('precipitation_mm', 2, '>0.5 to 2 mm'),
        ('precipitation_mm', 3, '>2 mm'),
        ('precipitation_mm', 99, 'Missing/invalid'),
        ('snowfall_cm', 0, '0 cm'),
        ('snowfall_cm', 1, '>0 cm'),
        ('snowfall_cm', 99, 'Missing/invalid'),
        ('wind_speed_10m_ms', 0, '<3 m/s'),
        ('wind_speed_10m_ms', 1, '3 to <6 m/s'),
        ('wind_speed_10m_ms', 2, '6 to <9 m/s'),
        ('wind_speed_10m_ms', 3, '>=9 m/s'),
        ('wind_speed_10m_ms', 99, 'Missing/invalid')
),
-- Aggregate sufficient statistics, not rates, at each matched airport-hour.
-- This reduces the rows processed by the three weather-variable summaries.
hourly AS (
    SELECT
        origin,
        dep_wx_timestamp_utc,
        dep_wx_precip_mm,
        dep_wx_snow_cm,
        dep_wx_wind_ms,
        (dep_wx_timestamp_utc IS NOT NULL)::integer AS hour_key_present,
        COUNT(*) AS scheduled_flights,
        COUNT(*) FILTER (WHERE cancelled IS NOT NULL) AS cancellation_status_known_flights,
        COUNT(*) FILTER (WHERE cancelled IS NULL) AS unknown_cancellation_status_flights,
        COUNT(*) FILTER (WHERE cancelled IS TRUE) AS cancelled_flights,
        COUNT(*) FILTER (WHERE cancelled IS FALSE) AS noncancelled_flights,
        COUNT(*) FILTER (WHERE cancelled IS FALSE AND dep_del15 IS NOT NULL) AS delay_eligible_flights,
        COUNT(*) FILTER (WHERE cancelled IS FALSE AND dep_del15 IS TRUE) AS departure_delayed_15_flights,
        COUNT(*) FILTER (WHERE cancelled IS FALSE AND dep_delay_minutes IS NOT NULL) AS delay_minutes_known_flights,
        SUM(dep_delay_minutes::numeric) FILTER (WHERE cancelled IS FALSE) AS delay_minutes_sum
    FROM public.flights_merged_corrected
    WHERE is_study_departure IS TRUE
      AND flight_date >= DATE '2025-01-01'
      AND flight_date < DATE '2026-01-01'
    GROUP BY origin, dep_wx_timestamp_utc,
             dep_wx_precip_mm, dep_wx_snow_cm, dep_wx_wind_ms
),
unpivoted AS (
    SELECT h.*, w.weather_variable, w.weather_value
    FROM hourly AS h
    CROSS JOIN LATERAL (
        VALUES
            ('precipitation_mm', h.dep_wx_precip_mm),
            ('snowfall_cm', h.dep_wx_snow_cm),
            ('wind_speed_10m_ms', h.dep_wx_wind_ms)
    ) AS w(weather_variable, weather_value)
),
binned AS (
    SELECT u.*,
        CASE
            WHEN weather_value IS NULL OR weather_value < 0
              OR weather_value::text IN ('NaN', 'Infinity', '-Infinity') THEN 99
            WHEN weather_variable = 'precipitation_mm' THEN
                CASE WHEN weather_value = 0 THEN 0
                     WHEN weather_value <= 0.5 THEN 1
                     WHEN weather_value <= 2 THEN 2 ELSE 3 END
            WHEN weather_variable = 'snowfall_cm' THEN
                CASE WHEN weather_value = 0 THEN 0 ELSE 1 END
            WHEN weather_variable = 'wind_speed_10m_ms' THEN
                CASE WHEN weather_value < 3 THEN 0
                     WHEN weather_value < 6 THEN 1
                     WHEN weather_value < 9 THEN 2 ELSE 3 END
        END AS bin_order
    FROM unpivoted AS u
),
aggregated AS (
    SELECT
        CASE WHEN GROUPING(origin) = 1 THEN 'ALL_4' ELSE origin::text END AS airport,
        weather_variable, bin_order,
        SUM(scheduled_flights)::bigint AS scheduled_flights,
        SUM(cancellation_status_known_flights)::bigint AS cancellation_status_known_flights,
        SUM(unknown_cancellation_status_flights)::bigint AS unknown_cancellation_status_flights,
        SUM(cancelled_flights)::bigint AS cancelled_flights,
        SUM(noncancelled_flights)::bigint AS noncancelled_flights,
        SUM(delay_eligible_flights)::bigint AS delay_eligible_flights,
        SUM(departure_delayed_15_flights)::bigint AS departure_delayed_15_flights,
        SUM(delay_minutes_known_flights)::bigint AS delay_minutes_known_flights,
        SUM(COALESCE(delay_minutes_sum, 0)) AS delay_minutes_sum,
        SUM(hour_key_present)::bigint AS distinct_airport_hours
    FROM binned
    GROUP BY GROUPING SETS (
        (origin, weather_variable, bin_order),
        (weather_variable, bin_order)
    )
)
SELECT
    s.airport, d.weather_variable, d.bin_order, d.weather_bin,
    COALESCE(a.scheduled_flights, 0::bigint) AS scheduled_flights,
    COALESCE(a.distinct_airport_hours, 0::bigint) AS distinct_airport_hours,
    COALESCE(a.cancelled_flights, 0::bigint) AS cancelled_flights,
    COALESCE(a.cancellation_status_known_flights, 0::bigint) AS cancellation_status_known_flights,
    COALESCE(a.unknown_cancellation_status_flights, 0::bigint) AS unknown_cancellation_status_flights,
    COALESCE(a.noncancelled_flights, 0::bigint) AS noncancelled_flights,
    COALESCE(a.delay_eligible_flights, 0::bigint) AS delay_eligible_flights,
    COALESCE(a.departure_delayed_15_flights, 0::bigint) AS departure_delayed_15_flights,
    COALESCE(a.delay_minutes_known_flights, 0::bigint) AS delay_minutes_known_flights,
    COALESCE(a.noncancelled_flights, 0::bigint)
        - COALESCE(a.delay_eligible_flights, 0::bigint) AS noncancelled_delay_flag_missing,
    COALESCE(a.noncancelled_flights, 0::bigint)
        - COALESCE(a.delay_minutes_known_flights, 0::bigint) AS noncancelled_delay_minutes_missing,
    a.delay_minutes_sum,
    ROUND(100.0 * a.departure_delayed_15_flights
        / NULLIF(a.delay_eligible_flights, 0), 2) AS departure_delay_rate_pct,
    ROUND(100.0 * a.cancelled_flights
        / NULLIF(a.cancellation_status_known_flights, 0), 2) AS cancellation_rate_pct,
    ROUND(a.delay_minutes_sum
        / NULLIF(a.delay_minutes_known_flights, 0), 2) AS mean_nonnegative_departure_delay_min
FROM airport_scopes AS s
CROSS JOIN bin_definitions AS d
LEFT JOIN aggregated AS a
    ON a.airport = s.airport
   AND a.weather_variable = d.weather_variable
   AND a.bin_order = d.bin_order;

COMMENT ON VIEW public.weather_disruption_summary IS
'Q2/Q3 descriptive weather associations for the 2025 BTS study-departure cohort. Bins are analysis-defined, not official severity thresholds. Precipitation and snowfall are preceding-hour accumulations at the matched timestamp. ALL_4 is flight-weighted. Distinct airport-hours measure support, not independent observations. Shared bins do not control season, scheduled hour, airline or other weather variables.';

COMMIT;

-- Export this result, including the explicit missing/invalid and empty bins.
-- Exactly 65 rows: 5 airport scopes times (5 precipitation + 3 snow + 5 wind bins).
-- Each variable separately totals 1,103,642 scheduled flights in ALL_4.
-- Do not sum across variables or add ALL_4 to its four airport components.
SELECT *
FROM public.weather_disruption_summary
ORDER BY weather_variable, bin_order, airport;
