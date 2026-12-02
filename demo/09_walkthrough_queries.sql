-- Run ONE block at a time in Query Tool so its result stays visible.
-- Show actual system/data and explain each stage with voice-over.

-- 1. Connection and environment. Do not display passwords.
SELECT current_database() AS database_name,
       current_user AS database_user,
       current_setting('server_version') AS postgres_version,
       current_setting('TimeZone') AS display_timezone;

-- 2. Original semi-structured weather documents and provenance.
SELECT source_file, airport_iata, scope, row_count, byte_count,
       left(raw_text, 350) AS raw_json_excerpt
FROM raw_weather.documents
ORDER BY airport_iata, source_file
LIMIT 4;

-- 3. Flattened raw records, still retaining their JSON payload.
SELECT airport_iata, source_file, source_row, source_time_text, payload
FROM raw_weather.hourly
ORDER BY airport_iata, source_file, source_row
LIMIT 5;

-- 4. Typed, cleaned weather and lineage.
SELECT airport_iata, timestamp_utc, temperature_2m_c,
       precipitation_mm, snowfall_cm, wind_speed_10m_ms,
       source_file, source_row
FROM clean_weather.hourly
ORDER BY airport_iata, timestamp_utc
LIMIT 5;

-- 5. Arrival-date review and its decision counts.
SELECT repair_status, count(*) AS flight_count
FROM public.flight_arrival_time_review
GROUP BY repair_status
ORDER BY repair_status;

-- 6. Corrected serving records and actual arrival-weather join keys.
SELECT flight_id, origin, dest, original_sched_arr_local,
       sched_arr_local, sched_arr_utc, arr_wx_timestamp_utc,
       arrival_time_status, arrival_weather_eligible,
       dep_wx_precip_mm, arr_wx_precip_mm
FROM public.flights_merged_corrected
WHERE is_study_arrival
  AND arrival_time_status IN ('date_corrected', 'unresolved')
ORDER BY flight_id
LIMIT 8;

-- 7. Q1 airport comparison.
SELECT *
FROM public.q1_departure_summary
WHERE analysis_level = 'airport'
ORDER BY airport;

-- 8. Q2/Q3 pooled and airport results in the same precipitation interval.
SELECT airport, weather_bin, scheduled_flights, distinct_airport_hours,
       delay_eligible_flights, departure_delay_rate_pct,
       cancellation_rate_pct
FROM public.weather_disruption_summary
WHERE weather_variable = 'precipitation_mm' AND bin_order = 3
ORDER BY airport;

-- 9. Full final serving acceptance: open checks/08_verify_final_snapshot.sql.
