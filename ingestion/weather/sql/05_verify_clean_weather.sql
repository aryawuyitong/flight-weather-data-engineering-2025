-- Read-only, labeled checks for the weather cleaning snapshot.
-- Run after 04_clean_weather.sql. Zero in each issue-count result means no
-- problem was found; the record counts and field nulls are measured results.
BEGIN TRANSACTION READ ONLY;
SET LOCAL TIME ZONE 'UTC';

SELECT '01_latest_cleaning_run' AS check_name,r.*
FROM clean_weather.cleaning_runs r ORDER BY run_id DESC LIMIT 1;

SELECT '02_rows_by_airport_and_scope' AS check_name,airport_iata,scope,
       count(*) AS rows,min(timestamp_utc) AS first_utc_hour,max(timestamp_utc) AS last_utc_hour
FROM clean_weather.hourly GROUP BY airport_iata,scope ORDER BY airport_iata,scope;

SELECT '03_raw_to_clean_reconciliation' AS check_name,d.source_file,d.row_count AS document_rows,
       (SELECT count(*) FROM raw_weather.hourly r WHERE r.source_file=d.source_file) AS raw_hourly_rows,
       count(c.source_row) AS clean_hourly_rows
FROM raw_weather.documents d LEFT JOIN clean_weather.hourly c USING(source_file)
WHERE d.source_file IN (SELECT DISTINCT source_file FROM clean_weather.hourly)
GROUP BY d.source_file ORDER BY d.source_file;

SELECT '04_missing_utc_hours' AS check_name,count(*) AS issue_count
FROM clean_weather.airport_timezones a
CROSS JOIN generate_series(TIMESTAMPTZ '2025-01-01 00:00+00',TIMESTAMPTZ '2026-01-01 23:00+00',INTERVAL '1 hour') t(ts)
LEFT JOIN clean_weather.hourly h ON h.airport_iata=a.airport_iata AND h.timestamp_utc=t.ts
WHERE h.timestamp_utc IS NULL;

SELECT '05_duplicate_utc_keys' AS check_name,count(*) AS issue_count
FROM (SELECT airport_iata,timestamp_utc FROM clean_weather.hourly GROUP BY airport_iata,timestamp_utc HAVING count(*)>1) x;

SELECT '06_nulls_by_variable' AS check_name,v.variable,count(*) AS total_rows,
       count(*) FILTER(WHERE v.value IS NULL) AS null_rows
FROM clean_weather.hourly c CROSS JOIN LATERAL (VALUES
    ('temperature_2m',c.temperature_2m_c::double precision),
    ('relative_humidity_2m',c.relative_humidity_2m_pct::double precision),
    ('dew_point_2m',c.dew_point_2m_c::double precision),
    ('precipitation',c.precipitation_mm::double precision),
    ('rain',c.rain_mm::double precision),
    ('snowfall',c.snowfall_cm::double precision),
    ('weather_code',c.weather_code::double precision),
    ('cloud_cover',c.cloud_cover_pct::double precision),
    ('cloud_cover_low',c.cloud_cover_low_pct::double precision),
    ('pressure_msl',c.pressure_msl_hpa::double precision),
    ('surface_pressure',c.surface_pressure_hpa::double precision),
    ('wind_speed_10m',c.wind_speed_10m_ms::double precision),
    ('wind_direction_10m',c.wind_direction_10m_deg::double precision),
    ('wind_gusts_10m',c.wind_gusts_10m_ms::double precision)
) v(variable,value)
GROUP BY v.variable ORDER BY v.variable;

SELECT '07_invalid_value_domains' AS check_name,count(*) AS issue_count
FROM clean_weather.hourly WHERE NOT ((temperature_2m_c IS NULL OR (temperature_2m_c > '-Infinity'::double precision AND temperature_2m_c < 'Infinity'::double precision))
        AND (relative_humidity_2m_pct IS NULL OR (relative_humidity_2m_pct > '-Infinity'::double precision AND relative_humidity_2m_pct < 'Infinity'::double precision))
        AND (dew_point_2m_c IS NULL OR (dew_point_2m_c > '-Infinity'::double precision AND dew_point_2m_c < 'Infinity'::double precision))
        AND (precipitation_mm IS NULL OR (precipitation_mm > '-Infinity'::double precision AND precipitation_mm < 'Infinity'::double precision))
        AND (rain_mm IS NULL OR (rain_mm > '-Infinity'::double precision AND rain_mm < 'Infinity'::double precision))
        AND (snowfall_cm IS NULL OR (snowfall_cm > '-Infinity'::double precision AND snowfall_cm < 'Infinity'::double precision))
        AND (cloud_cover_pct IS NULL OR (cloud_cover_pct > '-Infinity'::double precision AND cloud_cover_pct < 'Infinity'::double precision))
        AND (cloud_cover_low_pct IS NULL OR (cloud_cover_low_pct > '-Infinity'::double precision AND cloud_cover_low_pct < 'Infinity'::double precision))
        AND (pressure_msl_hpa IS NULL OR (pressure_msl_hpa > '-Infinity'::double precision AND pressure_msl_hpa < 'Infinity'::double precision))
        AND (surface_pressure_hpa IS NULL OR (surface_pressure_hpa > '-Infinity'::double precision AND surface_pressure_hpa < 'Infinity'::double precision))
        AND (wind_speed_10m_ms IS NULL OR (wind_speed_10m_ms > '-Infinity'::double precision AND wind_speed_10m_ms < 'Infinity'::double precision))
        AND (wind_direction_10m_deg IS NULL OR (wind_direction_10m_deg > '-Infinity'::double precision AND wind_direction_10m_deg < 'Infinity'::double precision))
        AND (wind_gusts_10m_ms IS NULL OR (wind_gusts_10m_ms > '-Infinity'::double precision AND wind_gusts_10m_ms < 'Infinity'::double precision))) OR NOT ((relative_humidity_2m_pct IS NULL OR relative_humidity_2m_pct BETWEEN 0 AND 100)
        AND (cloud_cover_pct IS NULL OR cloud_cover_pct BETWEEN 0 AND 100)
        AND (cloud_cover_low_pct IS NULL OR cloud_cover_low_pct BETWEEN 0 AND 100)
        AND (precipitation_mm IS NULL OR precipitation_mm >= 0)
        AND (rain_mm IS NULL OR rain_mm >= 0)
        AND (snowfall_cm IS NULL OR snowfall_cm >= 0)
        AND (wind_speed_10m_ms IS NULL OR wind_speed_10m_ms >= 0)
        AND (wind_gusts_10m_ms IS NULL OR wind_gusts_10m_ms >= 0)
        AND (wind_direction_10m_deg IS NULL OR wind_direction_10m_deg BETWEEN 0 AND 360)
        AND (pressure_msl_hpa IS NULL OR pressure_msl_hpa > 0)
        AND (surface_pressure_hpa IS NULL OR surface_pressure_hpa > 0)
        AND (weather_code IS NULL OR weather_code IN
            (0,1,2,3,45,48,51,53,55,56,57,61,63,65,66,67,71,73,75,77,80,81,82,85,86,95,96,99)));

SELECT '08_raw_vs_clean_value_mismatches' AS check_name,count(*) AS issue_count
FROM raw_weather.hourly r JOIN clean_weather.hourly c USING(source_file,source_row)
WHERE c.airport_iata IS DISTINCT FROM upper(btrim(r.airport_iata))
   OR c.timestamp_utc IS DISTINCT FROM (r.source_time_text::timestamp AT TIME ZONE 'UTC')
   OR c.temperature_2m_c IS DISTINCT FROM (r.payload->>'temperature_2m')::double precision
           OR c.relative_humidity_2m_pct IS DISTINCT FROM (r.payload->>'relative_humidity_2m')::double precision
           OR c.dew_point_2m_c IS DISTINCT FROM (r.payload->>'dew_point_2m')::double precision
           OR c.precipitation_mm IS DISTINCT FROM (r.payload->>'precipitation')::double precision
           OR c.rain_mm IS DISTINCT FROM (r.payload->>'rain')::double precision
           OR c.snowfall_cm IS DISTINCT FROM (r.payload->>'snowfall')::double precision
           OR c.weather_code IS DISTINCT FROM (r.payload->>'weather_code')::numeric::smallint
           OR c.cloud_cover_pct IS DISTINCT FROM (r.payload->>'cloud_cover')::double precision
           OR c.cloud_cover_low_pct IS DISTINCT FROM (r.payload->>'cloud_cover_low')::double precision
           OR c.pressure_msl_hpa IS DISTINCT FROM (r.payload->>'pressure_msl')::double precision
           OR c.surface_pressure_hpa IS DISTINCT FROM (r.payload->>'surface_pressure')::double precision
           OR c.wind_speed_10m_ms IS DISTINCT FROM (r.payload->>'wind_speed_10m')::double precision
           OR c.wind_direction_10m_deg IS DISTINCT FROM (r.payload->>'wind_direction_10m')::double precision
           OR c.wind_gusts_10m_ms IS DISTINCT FROM (r.payload->>'wind_gusts_10m')::double precision;

SELECT '09_local_year_coverage' AS check_name,airport_iata,timezone_name,count(*) AS hours,
       min(local_date) AS first_local_date,max(local_date) AS last_local_date,
       count(*) FILTER(WHERE scope='boundary_2026_utc') AS boundary_hours_used
FROM clean_weather.hourly_2025_local GROUP BY airport_iata,timezone_name ORDER BY airport_iata;

SELECT '10_missing_local_2025_hours' AS check_name,count(*) AS issue_count
FROM clean_weather.airport_timezones a
CROSS JOIN LATERAL generate_series(
    TIMESTAMP '2025-01-01 00:00' AT TIME ZONE a.timezone_name,
    (TIMESTAMP '2026-01-01 00:00' AT TIME ZONE a.timezone_name)-INTERVAL '1 hour',
    INTERVAL '1 hour') t(ts)
LEFT JOIN clean_weather.hourly_2025_local h ON h.airport_iata=a.airport_iata AND h.timestamp_utc=t.ts
WHERE h.timestamp_utc IS NULL;

-- Each airport has one repeated local wall-clock hour in the autumn DST change.
-- Its two UTC timestamps and two offset-bearing ISO strings remain distinct.
SELECT '11_dst_repeated_local_hours_preserved' AS check_name,airport_iata,timestamp_local,
       count(*) AS observations,array_agg(timestamp_utc ORDER BY timestamp_utc) AS utc_instants,
       array_agg(timestamp_local_iso ORDER BY timestamp_utc) AS local_times_with_offsets
FROM clean_weather.hourly_2025_local GROUP BY airport_iata,timestamp_local HAVING count(*)>1
ORDER BY airport_iata,timestamp_local;

SELECT '12_before_after_example' AS check_name,r.airport_iata AS raw_airport,
       r.source_time_text AS raw_time,c.timestamp_utc,c.timestamp_local_iso,
       r.payload->>'temperature_2m' AS raw_temperature,c.temperature_2m_c,
       r.payload->>'wind_speed_10m' AS raw_wind_speed,c.wind_speed_10m_ms,
       c.source_file,c.source_row
FROM raw_weather.hourly r JOIN clean_weather.hourly_local c USING(source_file,source_row)
ORDER BY c.airport_iata,c.timestamp_utc LIMIT 8;

SELECT '13_declared_types' AS check_name,column_name,data_type,is_nullable
FROM information_schema.columns WHERE table_schema='clean_weather' AND table_name='hourly'
ORDER BY ordinal_position;

COMMIT;

