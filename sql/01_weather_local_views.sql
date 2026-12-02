-- Captured from the team database export; base tables must already exist.
BEGIN;
SET LOCAL search_path = pg_catalog, public;
SET LOCAL TIME ZONE 'UTC';

CREATE OR REPLACE VIEW clean_weather.hourly_local AS
 SELECT h.airport_iata,
    h.timestamp_utc,
    h.temperature_2m_c,
    h.relative_humidity_2m_pct,
    h.dew_point_2m_c,
    h.precipitation_mm,
    h.rain_mm,
    h.snowfall_cm,
    h.weather_code,
    h.cloud_cover_pct,
    h.cloud_cover_low_pct,
    h.pressure_msl_hpa,
    h.surface_pressure_hpa,
    h.wind_speed_10m_ms,
    h.wind_direction_10m_deg,
    h.wind_gusts_10m_ms,
    h.scope,
    h.source_file,
    h.source_row,
    a.timezone_name,
    l.timestamp_local,
    o.utc_offset_seconds,
    (((to_char(l.timestamp_local, 'YYYY-MM-DD"T"HH24:MI:SS'::text) ||
        CASE
            WHEN o.utc_offset_seconds >= 0 THEN '+'::text
            ELSE '-'::text
        END) || lpad((abs(o.utc_offset_seconds) / 3600)::text, 2, '0'::text)) || ':'::text) || lpad((abs(o.utc_offset_seconds) % 3600 / 60)::text, 2, '0'::text) AS timestamp_local_iso,
    l.timestamp_local::date AS local_date,
    EXTRACT(month FROM l.timestamp_local)::smallint AS local_month,
    EXTRACT(hour FROM l.timestamp_local)::smallint AS local_hour
   FROM clean_weather.hourly h
     JOIN clean_weather.airport_timezones a USING (airport_iata)
     CROSS JOIN LATERAL ( SELECT (h.timestamp_utc AT TIME ZONE a.timezone_name) AS timestamp_local) l
     CROSS JOIN LATERAL ( SELECT EXTRACT(epoch FROM l.timestamp_local - (h.timestamp_utc AT TIME ZONE 'UTC'::text))::integer AS utc_offset_seconds) o;

CREATE OR REPLACE VIEW clean_weather.hourly_2025_local AS
 SELECT airport_iata,
    timestamp_utc,
    temperature_2m_c,
    relative_humidity_2m_pct,
    dew_point_2m_c,
    precipitation_mm,
    rain_mm,
    snowfall_cm,
    weather_code,
    cloud_cover_pct,
    cloud_cover_low_pct,
    pressure_msl_hpa,
    surface_pressure_hpa,
    wind_speed_10m_ms,
    wind_direction_10m_deg,
    wind_gusts_10m_ms,
    scope,
    source_file,
    source_row,
    timezone_name,
    timestamp_local,
    utc_offset_seconds,
    timestamp_local_iso,
    local_date,
    local_month,
    local_hour
   FROM clean_weather.hourly_local
  WHERE local_date >= '2025-01-01'::date AND local_date < '2026-01-01'::date;

COMMIT;
