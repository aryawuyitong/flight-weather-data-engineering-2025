-- Read-only acceptance checks.
-- Snapshot baselines come from the team's verified counts.
-- One unresolved arrival is intentionally ineligible for arrival-weather analysis.

WITH stats AS (
    SELECT
        COUNT(*) AS total_rows,
        COUNT(DISTINCT flight_id) AS unique_flights,
        COUNT(*) FILTER (WHERE cancelled) AS cancelled_flights,
        COUNT(*) FILTER (WHERE is_study_departure) AS study_departures,
        COUNT(*) FILTER (WHERE is_study_arrival) AS study_arrivals,
        COUNT(*) FILTER (WHERE arrival_weather_eligible) AS eligible_arrivals,
        COUNT(*) FILTER (
            WHERE arrival_time_status = 'date_corrected'
        ) AS date_corrected,
        COUNT(*) FILTER (
            WHERE arrival_time_status = 'unresolved'
        ) AS unresolved_arrivals,
        COUNT(*) FILTER (
            WHERE is_study_departure
              AND (
                  dep_wx_timestamp_utc IS NULL
                  OR dep_wx_temp_c IS NULL
                  OR dep_wx_precip_mm IS NULL
                  OR dep_wx_snow_cm IS NULL
                  OR dep_wx_wind_ms IS NULL
              )
        ) AS departure_weather_missing,
        COUNT(*) FILTER (
            WHERE arrival_weather_eligible
              AND (
                  arr_wx_timestamp_utc IS NULL
                  OR arr_wx_temp_c IS NULL
                  OR arr_wx_precip_mm IS NULL
                  OR arr_wx_snow_cm IS NULL
                  OR arr_wx_wind_ms IS NULL
              )
        ) AS eligible_arrival_weather_missing,
        COUNT(*) FILTER (
            WHERE arrival_time_status = 'unresolved'
              AND arr_wx_timestamp_utc IS NOT NULL
        ) AS unresolved_with_weather,
        COUNT(*) FILTER (
            WHERE is_study_arrival
              AND arrival_time_status = 'date_corrected'
        ) AS repaired_study_arrivals,
        COUNT(*) FILTER (
            WHERE is_study_arrival
              AND arrival_time_status = 'date_corrected'
              AND arr_wx_timestamp_utc IS DISTINCT FROM (
                  date_trunc('hour', original_sched_arr_utc)
                      AT TIME ZONE 'UTC'
              )
        ) AS repaired_arrival_weather_keys_changed,
        COUNT(*) FILTER (
            WHERE duration_check_status = 'reported_duration_inconsistent'
        ) AS reported_duration_conflicts
    FROM public.flights_merged_corrected
)

SELECT
    checks.check_name,
    checks.actual_value,
    checks.expected_value,
    CASE
        WHEN checks.actual_value = checks.expected_value THEN 'PASS'
        ELSE 'REVIEW'
    END AS status
FROM stats AS s
CROSS JOIN LATERAL (
    VALUES
        (1, 'serving_row_count', s.total_rows, 2142858::bigint),
        (2, 'unique_flight_count', s.unique_flights, 2142858::bigint),
        (3, 'cancelled_flights_preserved', s.cancelled_flights, 27735::bigint),
        (4, 'study_departures_preserved', s.study_departures, 1103642::bigint),
        (5, 'study_arrivals_preserved', s.study_arrivals, 1103644::bigint),
        (6, 'eligible_study_arrivals', s.eligible_arrivals, 1103643::bigint),
        (7, 'arrival_dates_corrected', s.date_corrected, 5401::bigint),
        (8, 'unresolved_arrivals_retained', s.unresolved_arrivals, 1::bigint),
        (9, 'departure_weather_missing', s.departure_weather_missing, 0::bigint),
        (10, 'eligible_arrival_weather_missing', s.eligible_arrival_weather_missing, 0::bigint),
        (11, 'unresolved_arrivals_with_weather', s.unresolved_with_weather, 0::bigint),
        (12, 'repaired_study_arrivals', s.repaired_study_arrivals, 157::bigint),
        (13, 'repaired_weather_keys_changed', s.repaired_arrival_weather_keys_changed, 157::bigint),
        (14, 'reported_duration_conflicts_flagged', s.reported_duration_conflicts, 2::bigint)
) AS checks(check_order, check_name, actual_value, expected_value)
ORDER BY checks.check_order;
