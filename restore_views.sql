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

CREATE OR REPLACE VIEW public.flight_arrival_time_review AS
 WITH airport_tz(airport_iata, timezone_name) AS (
         VALUES ('ATL'::text,'America/New_York'::text), ('HPN'::text,'America/New_York'::text), ('SBN'::text,'America/Indiana/Indianapolis'::text), ('ORD'::text,'America/Chicago'::text), ('BHM'::text,'America/Chicago'::text), ('HSV'::text,'America/Chicago'::text), ('MGM'::text,'America/Chicago'::text), ('ECP'::text,'America/Chicago'::text), ('MDW'::text,'America/Chicago'::text)
        ), flagged AS (
         SELECT f.flight_id,
            f.flight_date,
            f.year,
            f.month,
            f.day_of_week,
            f.airline,
            f.flight_number,
            f.tail_number,
            f.origin,
            f.origin_city,
            f.origin_state,
            f.dest,
            f.dest_city,
            f.dest_state,
            f.is_study_departure,
            f.is_study_arrival,
            f.crs_dep_time,
            f.sched_dep_local,
            f.sched_dep_hour,
            f.sched_dep_utc,
            f.dep_time,
            f.dep_delay,
            f.dep_delay_minutes,
            f.dep_del15,
            f.dep_time_blk,
            f.taxi_out,
            f.crs_arr_time,
            f.sched_arr_local,
            f.sched_arr_hour,
            f.sched_arr_utc,
            f.arr_time,
            f.arr_delay,
            f.arr_delay_minutes,
            f.arr_del15,
            f.taxi_in,
            f.cancelled,
            f.cancellation_code,
            f.cancellation_reason,
            f.diverted,
            f.crs_elapsed_min,
            f.actual_elapsed_min,
            f.air_time_min,
            f.distance_mi,
            f.carrier_delay,
            f.weather_delay,
            f.nas_delay,
            f.security_delay,
            f.late_aircraft_delay,
            f.is_extreme_delay,
            f.source_file
           FROM flights_clean f
          WHERE f.crs_elapsed_min > 0 AND abs(EXTRACT(epoch FROM f.sched_arr_local - f.sched_dep_local) / 60::numeric - f.crs_elapsed_min::numeric) > 720::numeric
        ), proposed_local AS (
         SELECT f.flight_id,
            f.flight_date,
            f.year,
            f.month,
            f.day_of_week,
            f.airline,
            f.flight_number,
            f.tail_number,
            f.origin,
            f.origin_city,
            f.origin_state,
            f.dest,
            f.dest_city,
            f.dest_state,
            f.is_study_departure,
            f.is_study_arrival,
            f.crs_dep_time,
            f.sched_dep_local,
            f.sched_dep_hour,
            f.sched_dep_utc,
            f.dep_time,
            f.dep_delay,
            f.dep_delay_minutes,
            f.dep_del15,
            f.dep_time_blk,
            f.taxi_out,
            f.crs_arr_time,
            f.sched_arr_local,
            f.sched_arr_hour,
            f.sched_arr_utc,
            f.arr_time,
            f.arr_delay,
            f.arr_delay_minutes,
            f.arr_del15,
            f.taxi_in,
            f.cancelled,
            f.cancellation_code,
            f.cancellation_reason,
            f.diverted,
            f.crs_elapsed_min,
            f.actual_elapsed_min,
            f.air_time_min,
            f.distance_mi,
            f.carrier_delay,
            f.weather_delay,
            f.nas_delay,
            f.security_delay,
            f.late_aircraft_delay,
            f.is_extreme_delay,
            f.source_file,
            o.timezone_name AS origin_timezone,
            d.timezone_name AS destination_timezone,
            f.sched_arr_local - '1 day'::interval AS proposed_arrival_local
           FROM flagged f
             LEFT JOIN airport_tz o ON o.airport_iata = f.origin::text
             LEFT JOIN airport_tz d ON d.airport_iata = f.dest::text
        ), instants AS (
         SELECT p.flight_id,
            p.flight_date,
            p.year,
            p.month,
            p.day_of_week,
            p.airline,
            p.flight_number,
            p.tail_number,
            p.origin,
            p.origin_city,
            p.origin_state,
            p.dest,
            p.dest_city,
            p.dest_state,
            p.is_study_departure,
            p.is_study_arrival,
            p.crs_dep_time,
            p.sched_dep_local,
            p.sched_dep_hour,
            p.sched_dep_utc,
            p.dep_time,
            p.dep_delay,
            p.dep_delay_minutes,
            p.dep_del15,
            p.dep_time_blk,
            p.taxi_out,
            p.crs_arr_time,
            p.sched_arr_local,
            p.sched_arr_hour,
            p.sched_arr_utc,
            p.arr_time,
            p.arr_delay,
            p.arr_delay_minutes,
            p.arr_del15,
            p.taxi_in,
            p.cancelled,
            p.cancellation_code,
            p.cancellation_reason,
            p.diverted,
            p.crs_elapsed_min,
            p.actual_elapsed_min,
            p.air_time_min,
            p.distance_mi,
            p.carrier_delay,
            p.weather_delay,
            p.nas_delay,
            p.security_delay,
            p.late_aircraft_delay,
            p.is_extreme_delay,
            p.source_file,
            p.origin_timezone,
            p.destination_timezone,
            p.proposed_arrival_local,
            (p.sched_dep_local AT TIME ZONE p.origin_timezone) AS departure_instant,
            (p.proposed_arrival_local AT TIME ZONE p.destination_timezone) AS proposed_arrival_instant
           FROM proposed_local p
        ), classified AS (
         SELECT p.flight_id,
            p.flight_date,
            p.year,
            p.month,
            p.day_of_week,
            p.airline,
            p.flight_number,
            p.tail_number,
            p.origin,
            p.origin_city,
            p.origin_state,
            p.dest,
            p.dest_city,
            p.dest_state,
            p.is_study_departure,
            p.is_study_arrival,
            p.crs_dep_time,
            p.sched_dep_local,
            p.sched_dep_hour,
            p.sched_dep_utc,
            p.dep_time,
            p.dep_delay,
            p.dep_delay_minutes,
            p.dep_del15,
            p.dep_time_blk,
            p.taxi_out,
            p.crs_arr_time,
            p.sched_arr_local,
            p.sched_arr_hour,
            p.sched_arr_utc,
            p.arr_time,
            p.arr_delay,
            p.arr_delay_minutes,
            p.arr_del15,
            p.taxi_in,
            p.cancelled,
            p.cancellation_code,
            p.cancellation_reason,
            p.diverted,
            p.crs_elapsed_min,
            p.actual_elapsed_min,
            p.air_time_min,
            p.distance_mi,
            p.carrier_delay,
            p.weather_delay,
            p.nas_delay,
            p.security_delay,
            p.late_aircraft_delay,
            p.is_extreme_delay,
            p.source_file,
            p.origin_timezone,
            p.destination_timezone,
            p.proposed_arrival_local,
            p.departure_instant,
            p.proposed_arrival_instant,
                CASE
                    WHEN p.origin_timezone IS NULL OR p.destination_timezone IS NULL THEN 'review_missing_timezone'::text
                    WHEN (p.crs_arr_time < p.crs_dep_time) IS NOT TRUE THEN 'review_original_day_rule'::text
                    WHEN (p.departure_instant AT TIME ZONE p.origin_timezone) IS DISTINCT FROM p.sched_dep_local OR (p.proposed_arrival_instant AT TIME ZONE p.destination_timezone) IS DISTINCT FROM p.proposed_arrival_local THEN 'review_nonexistent_local_time'::text
                    WHEN ((p.departure_instant + '01:00:00'::interval) AT TIME ZONE p.origin_timezone) = p.sched_dep_local OR ((p.departure_instant - '01:00:00'::interval) AT TIME ZONE p.origin_timezone) = p.sched_dep_local OR ((p.proposed_arrival_instant + '01:00:00'::interval) AT TIME ZONE p.destination_timezone) = p.proposed_arrival_local OR ((p.proposed_arrival_instant - '01:00:00'::interval) AT TIME ZONE p.destination_timezone) = p.proposed_arrival_local THEN 'review_ambiguous_local_time'::text
                    WHEN p.proposed_arrival_instant <= p.departure_instant THEN 'unresolved_nonpositive_duration'::text
                    WHEN (EXTRACT(epoch FROM p.proposed_arrival_instant - p.departure_instant) / 60::numeric) <> p.crs_elapsed_min::numeric THEN 'unresolved_duration_mismatch'::text
                    ELSE 'candidate_time_consistent'::text
                END AS repair_status
           FROM instants p
        )
 SELECT flight_id,
    proposed_arrival_local,
    proposed_arrival_instant,
    repair_status
   FROM classified;

CREATE OR REPLACE VIEW public.flights_time_corrected AS
 SELECT f.flight_id,
    f.flight_date,
    f.year,
    f.month,
    f.day_of_week,
    f.airline,
    f.flight_number,
    f.tail_number,
    f.origin,
    f.origin_city,
    f.origin_state,
    f.dest,
    f.dest_city,
    f.dest_state,
    f.is_study_departure,
    f.is_study_arrival,
    f.crs_dep_time,
    f.sched_dep_local,
    f.sched_dep_hour,
    f.sched_dep_utc,
    f.dep_time,
    f.dep_delay,
    f.dep_delay_minutes,
    f.dep_del15,
    f.dep_time_blk,
    f.taxi_out,
    f.crs_arr_time,
    f.sched_arr_local,
    f.sched_arr_hour,
    f.sched_arr_utc,
    f.arr_time,
    f.arr_delay,
    f.arr_delay_minutes,
    f.arr_del15,
    f.taxi_in,
    f.cancelled,
    f.cancellation_code,
    f.cancellation_reason,
    f.diverted,
    f.crs_elapsed_min,
    f.actual_elapsed_min,
    f.air_time_min,
    f.distance_mi,
    f.carrier_delay,
    f.weather_delay,
    f.nas_delay,
    f.security_delay,
    f.late_aircraft_delay,
    f.is_extreme_delay,
    f.source_file,
        CASE
            WHEN r.flight_id IS NULL THEN f.sched_arr_local
            WHEN r.repair_status = 'candidate_time_consistent'::text THEN r.proposed_arrival_local
            ELSE NULL::timestamp without time zone
        END AS sched_arr_local_corrected,
        CASE
            WHEN NOT f.is_study_arrival THEN NULL::timestamp with time zone
            WHEN r.flight_id IS NULL THEN (f.sched_arr_utc AT TIME ZONE 'UTC'::text)
            WHEN r.repair_status = 'candidate_time_consistent'::text THEN r.proposed_arrival_instant
            ELSE NULL::timestamp with time zone
        END AS sched_arr_utc_corrected,
        CASE
            WHEN r.flight_id IS NULL THEN 'as_reported'::text
            WHEN r.repair_status = 'candidate_time_consistent'::text THEN 'date_corrected'::text
            ELSE 'unresolved'::text
        END AS arrival_time_status,
        CASE
            WHEN NOT f.is_study_arrival THEN false
            WHEN r.flight_id IS NULL THEN f.sched_arr_utc IS NOT NULL
            ELSE r.repair_status = 'candidate_time_consistent'::text
        END AS arrival_weather_eligible,
        CASE
            WHEN NOT (f.is_study_departure AND f.is_study_arrival) THEN 'not_assessed'::text
            WHEN f.sched_dep_utc IS NULL OR f.sched_arr_utc IS NULL OR f.crs_elapsed_min IS NULL OR f.crs_elapsed_min <= 0 THEN 'insufficient_data'::text
            WHEN (EXTRACT(epoch FROM f.sched_arr_utc - f.sched_dep_utc) / 60::numeric) <> f.crs_elapsed_min::numeric THEN 'reported_duration_inconsistent'::text
            ELSE 'consistent'::text
        END AS duration_check_status
   FROM flights_clean f
     LEFT JOIN flight_arrival_time_review r ON r.flight_id = f.flight_id;

CREATE OR REPLACE VIEW public.flights_merged AS
 SELECT f.flight_id,
    f.flight_date,
    f.year,
    f.month,
    f.day_of_week,
    f.airline,
    f.flight_number,
    f.tail_number,
    f.origin,
    f.origin_city,
    f.origin_state,
    f.dest,
    f.dest_city,
    f.dest_state,
    f.is_study_departure,
    f.is_study_arrival,
    f.crs_dep_time,
    f.sched_dep_local,
    f.sched_dep_hour,
    f.sched_dep_utc,
    f.dep_time,
    f.dep_delay,
    f.dep_delay_minutes,
    f.dep_del15,
    f.dep_time_blk,
    f.taxi_out,
    f.crs_arr_time,
    f.sched_arr_local,
    f.sched_arr_hour,
    f.sched_arr_utc,
    f.arr_time,
    f.arr_delay,
    f.arr_delay_minutes,
    f.arr_del15,
    f.taxi_in,
    f.cancelled,
    f.cancellation_code,
    f.cancellation_reason,
    f.diverted,
    f.crs_elapsed_min,
    f.actual_elapsed_min,
    f.air_time_min,
    f.distance_mi,
    f.carrier_delay,
    f.weather_delay,
    f.nas_delay,
    f.security_delay,
    f.late_aircraft_delay,
    f.is_extreme_delay,
    f.source_file,
    oa.name AS origin_airport_name,
    oa.type AS origin_airport_type,
    oa.latitude_deg AS origin_lat,
    oa.longitude_deg AS origin_lon,
    oa.elevation_ft AS origin_elevation_ft,
    da.name AS dest_airport_name,
    da.type AS dest_airport_type,
    da.latitude_deg AS dest_lat,
    da.longitude_deg AS dest_lon,
    da.elevation_ft AS dest_elevation_ft,
    dw.temperature_2m_c AS dep_wx_temp_c,
    dw.precipitation_mm AS dep_wx_precip_mm,
    dw.rain_mm AS dep_wx_rain_mm,
    dw.snowfall_cm AS dep_wx_snow_cm,
    dw.weather_code AS dep_wx_code,
    dw.cloud_cover_pct AS dep_wx_cloud_pct,
    dw.wind_speed_10m_ms AS dep_wx_wind_ms,
    dw.wind_gusts_10m_ms AS dep_wx_gust_ms,
    dw.relative_humidity_2m_pct AS dep_wx_humidity_pct,
    aw.temperature_2m_c AS arr_wx_temp_c,
    aw.precipitation_mm AS arr_wx_precip_mm,
    aw.rain_mm AS arr_wx_rain_mm,
    aw.snowfall_cm AS arr_wx_snow_cm,
    aw.weather_code AS arr_wx_code,
    aw.cloud_cover_pct AS arr_wx_cloud_pct,
    aw.wind_speed_10m_ms AS arr_wx_wind_ms,
    aw.wind_gusts_10m_ms AS arr_wx_gust_ms,
    aw.relative_humidity_2m_pct AS arr_wx_humidity_pct
   FROM flights_clean f
     LEFT JOIN airports_clean oa ON oa.iata_code = f.origin::text
     LEFT JOIN airports_clean da ON da.iata_code = f.dest::text
     LEFT JOIN clean_weather.hourly dw ON f.is_study_departure AND dw.airport_iata = f.origin::text AND dw.timestamp_utc = (date_trunc('hour'::text, f.sched_dep_utc) AT TIME ZONE 'UTC'::text)
     LEFT JOIN clean_weather.hourly aw ON f.is_study_arrival AND aw.airport_iata = f.dest::text AND aw.timestamp_utc = (date_trunc('hour'::text, f.sched_arr_utc) AT TIME ZONE 'UTC'::text);

CREATE OR REPLACE VIEW public.flights_merged_corrected AS
 SELECT f.flight_id,
    f.flight_date,
    f.year,
    f.month,
    f.day_of_week,
    f.airline,
    f.flight_number,
    f.tail_number,
    f.origin,
    f.origin_city,
    f.origin_state,
    f.dest,
    f.dest_city,
    f.dest_state,
    f.is_study_departure,
    f.is_study_arrival,
    f.crs_dep_time,
    f.sched_dep_local,
    f.sched_dep_hour,
    (f.sched_dep_utc AT TIME ZONE 'UTC'::text) AS sched_dep_utc,
    f.dep_time,
    f.dep_delay,
    f.dep_delay_minutes,
    f.dep_del15,
    f.dep_time_blk,
    f.taxi_out,
    f.crs_arr_time,
    f.sched_arr_local_corrected AS sched_arr_local,
    EXTRACT(hour FROM f.sched_arr_local_corrected)::smallint AS sched_arr_hour,
    f.sched_arr_utc_corrected AS sched_arr_utc,
    f.arr_time,
    f.arr_delay,
    f.arr_delay_minutes,
    f.arr_del15,
    f.taxi_in,
    f.cancelled,
    f.cancellation_code,
    f.cancellation_reason,
    f.diverted,
    f.crs_elapsed_min,
    f.actual_elapsed_min,
    f.air_time_min,
    f.distance_mi,
    f.carrier_delay,
    f.weather_delay,
    f.nas_delay,
    f.security_delay,
    f.late_aircraft_delay,
    f.is_extreme_delay,
    f.source_file,
    oa.name AS origin_airport_name,
    oa.type AS origin_airport_type,
    oa.latitude_deg AS origin_lat,
    oa.longitude_deg AS origin_lon,
    oa.elevation_ft AS origin_elevation_ft,
    da.name AS dest_airport_name,
    da.type AS dest_airport_type,
    da.latitude_deg AS dest_lat,
    da.longitude_deg AS dest_lon,
    da.elevation_ft AS dest_elevation_ft,
    dw.temperature_2m_c AS dep_wx_temp_c,
    dw.precipitation_mm AS dep_wx_precip_mm,
    dw.rain_mm AS dep_wx_rain_mm,
    dw.snowfall_cm AS dep_wx_snow_cm,
    dw.weather_code AS dep_wx_code,
    dw.cloud_cover_pct AS dep_wx_cloud_pct,
    dw.wind_speed_10m_ms AS dep_wx_wind_ms,
    dw.wind_gusts_10m_ms AS dep_wx_gust_ms,
    dw.relative_humidity_2m_pct AS dep_wx_humidity_pct,
    aw.temperature_2m_c AS arr_wx_temp_c,
    aw.precipitation_mm AS arr_wx_precip_mm,
    aw.rain_mm AS arr_wx_rain_mm,
    aw.snowfall_cm AS arr_wx_snow_cm,
    aw.weather_code AS arr_wx_code,
    aw.cloud_cover_pct AS arr_wx_cloud_pct,
    aw.wind_speed_10m_ms AS arr_wx_wind_ms,
    aw.wind_gusts_10m_ms AS arr_wx_gust_ms,
    aw.relative_humidity_2m_pct AS arr_wx_humidity_pct,
    f.sched_arr_local AS original_sched_arr_local,
    f.sched_arr_utc AS original_sched_arr_utc,
    f.arrival_time_status,
    f.arrival_weather_eligible,
    f.duration_check_status,
    dw.timestamp_utc AS dep_wx_timestamp_utc,
    aw.timestamp_utc AS arr_wx_timestamp_utc,
    oa.iata_code IS NOT NULL AS origin_airport_matched,
    da.iata_code IS NOT NULL AS dest_airport_matched
   FROM flights_time_corrected f
     LEFT JOIN airports_clean oa ON oa.iata_code = f.origin::text
     LEFT JOIN airports_clean da ON da.iata_code = f.dest::text
     LEFT JOIN clean_weather.hourly dw ON f.is_study_departure AND dw.airport_iata = f.origin::text AND dw.timestamp_utc = (date_trunc('hour'::text, f.sched_dep_utc) AT TIME ZONE 'UTC'::text)
     LEFT JOIN clean_weather.hourly aw ON f.arrival_weather_eligible AND aw.airport_iata = f.dest::text AND aw.timestamp_utc = date_trunc('hour'::text, f.sched_arr_utc_corrected, 'UTC'::text);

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

CREATE OR REPLACE VIEW public.weather_disruption_summary AS
 WITH airport_scopes(airport) AS (
         VALUES ('ALL_4'::text), ('ATL'::text), ('DEN'::text), ('ORD'::text), ('SFO'::text)
        ), bin_definitions(weather_variable, bin_order, weather_bin) AS (
         VALUES ('precipitation_mm'::text,0,'0 mm'::text), ('precipitation_mm'::text,1,'>0 to 0.5 mm'::text), ('precipitation_mm'::text,2,'>0.5 to 2 mm'::text), ('precipitation_mm'::text,3,'>2 mm'::text), ('precipitation_mm'::text,99,'Missing/invalid'::text), ('snowfall_cm'::text,0,'0 cm'::text), ('snowfall_cm'::text,1,'>0 cm'::text), ('snowfall_cm'::text,99,'Missing/invalid'::text), ('wind_speed_10m_ms'::text,0,'<3 m/s'::text), ('wind_speed_10m_ms'::text,1,'3 to <6 m/s'::text), ('wind_speed_10m_ms'::text,2,'6 to <9 m/s'::text), ('wind_speed_10m_ms'::text,3,'>=9 m/s'::text), ('wind_speed_10m_ms'::text,99,'Missing/invalid'::text)
        ), hourly AS (
         SELECT flights_merged_corrected.origin,
            flights_merged_corrected.dep_wx_timestamp_utc,
            flights_merged_corrected.dep_wx_precip_mm,
            flights_merged_corrected.dep_wx_snow_cm,
            flights_merged_corrected.dep_wx_wind_ms,
            (flights_merged_corrected.dep_wx_timestamp_utc IS NOT NULL)::integer AS hour_key_present,
            count(*) AS scheduled_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS NOT NULL) AS cancellation_status_known_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS NULL) AS unknown_cancellation_status_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS TRUE) AS cancelled_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS FALSE) AS noncancelled_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS FALSE AND flights_merged_corrected.dep_del15 IS NOT NULL) AS delay_eligible_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS FALSE AND flights_merged_corrected.dep_del15 IS TRUE) AS departure_delayed_15_flights,
            count(*) FILTER (WHERE flights_merged_corrected.cancelled IS FALSE AND flights_merged_corrected.dep_delay_minutes IS NOT NULL) AS delay_minutes_known_flights,
            sum(flights_merged_corrected.dep_delay_minutes::numeric) FILTER (WHERE flights_merged_corrected.cancelled IS FALSE) AS delay_minutes_sum
           FROM flights_merged_corrected
          WHERE flights_merged_corrected.is_study_departure IS TRUE AND flights_merged_corrected.flight_date >= '2025-01-01'::date AND flights_merged_corrected.flight_date < '2026-01-01'::date
          GROUP BY flights_merged_corrected.origin, flights_merged_corrected.dep_wx_timestamp_utc, flights_merged_corrected.dep_wx_precip_mm, flights_merged_corrected.dep_wx_snow_cm, flights_merged_corrected.dep_wx_wind_ms
        ), unpivoted AS (
         SELECT h.origin,
            h.dep_wx_timestamp_utc,
            h.dep_wx_precip_mm,
            h.dep_wx_snow_cm,
            h.dep_wx_wind_ms,
            h.hour_key_present,
            h.scheduled_flights,
            h.cancellation_status_known_flights,
            h.unknown_cancellation_status_flights,
            h.cancelled_flights,
            h.noncancelled_flights,
            h.delay_eligible_flights,
            h.departure_delayed_15_flights,
            h.delay_minutes_known_flights,
            h.delay_minutes_sum,
            w.weather_variable,
            w.weather_value
           FROM hourly h
             CROSS JOIN LATERAL ( VALUES ('precipitation_mm'::text,h.dep_wx_precip_mm), ('snowfall_cm'::text,h.dep_wx_snow_cm), ('wind_speed_10m_ms'::text,h.dep_wx_wind_ms)) w(weather_variable, weather_value)
        ), binned AS (
         SELECT u.origin,
            u.dep_wx_timestamp_utc,
            u.dep_wx_precip_mm,
            u.dep_wx_snow_cm,
            u.dep_wx_wind_ms,
            u.hour_key_present,
            u.scheduled_flights,
            u.cancellation_status_known_flights,
            u.unknown_cancellation_status_flights,
            u.cancelled_flights,
            u.noncancelled_flights,
            u.delay_eligible_flights,
            u.departure_delayed_15_flights,
            u.delay_minutes_known_flights,
            u.delay_minutes_sum,
            u.weather_variable,
            u.weather_value,
                CASE
                    WHEN u.weather_value IS NULL OR u.weather_value < 0::double precision OR (u.weather_value::text = ANY (ARRAY['NaN'::text, 'Infinity'::text, '-Infinity'::text])) THEN 99
                    WHEN u.weather_variable = 'precipitation_mm'::text THEN
                    CASE
                        WHEN u.weather_value = 0::double precision THEN 0
                        WHEN u.weather_value <= 0.5::double precision THEN 1
                        WHEN u.weather_value <= 2::double precision THEN 2
                        ELSE 3
                    END
                    WHEN u.weather_variable = 'snowfall_cm'::text THEN
                    CASE
                        WHEN u.weather_value = 0::double precision THEN 0
                        ELSE 1
                    END
                    WHEN u.weather_variable = 'wind_speed_10m_ms'::text THEN
                    CASE
                        WHEN u.weather_value < 3::double precision THEN 0
                        WHEN u.weather_value < 6::double precision THEN 1
                        WHEN u.weather_value < 9::double precision THEN 2
                        ELSE 3
                    END
                    ELSE NULL::integer
                END AS bin_order
           FROM unpivoted u
        ), aggregated AS (
         SELECT
                CASE
                    WHEN GROUPING(binned.origin) = 1 THEN 'ALL_4'::text
                    ELSE binned.origin::text
                END AS airport,
            binned.weather_variable,
            binned.bin_order,
            sum(binned.scheduled_flights)::bigint AS scheduled_flights,
            sum(binned.cancellation_status_known_flights)::bigint AS cancellation_status_known_flights,
            sum(binned.unknown_cancellation_status_flights)::bigint AS unknown_cancellation_status_flights,
            sum(binned.cancelled_flights)::bigint AS cancelled_flights,
            sum(binned.noncancelled_flights)::bigint AS noncancelled_flights,
            sum(binned.delay_eligible_flights)::bigint AS delay_eligible_flights,
            sum(binned.departure_delayed_15_flights)::bigint AS departure_delayed_15_flights,
            sum(binned.delay_minutes_known_flights)::bigint AS delay_minutes_known_flights,
            sum(COALESCE(binned.delay_minutes_sum, 0::numeric)) AS delay_minutes_sum,
            sum(binned.hour_key_present) AS distinct_airport_hours
           FROM binned
          GROUP BY GROUPING SETS ((binned.origin, binned.weather_variable, binned.bin_order), (binned.weather_variable, binned.bin_order))
        )
 SELECT s.airport,
    d.weather_variable,
    d.bin_order,
    d.weather_bin,
    COALESCE(a.scheduled_flights, 0::bigint) AS scheduled_flights,
    COALESCE(a.distinct_airport_hours, 0::bigint) AS distinct_airport_hours,
    COALESCE(a.cancelled_flights, 0::bigint) AS cancelled_flights,
    COALESCE(a.cancellation_status_known_flights, 0::bigint) AS cancellation_status_known_flights,
    COALESCE(a.unknown_cancellation_status_flights, 0::bigint) AS unknown_cancellation_status_flights,
    COALESCE(a.noncancelled_flights, 0::bigint) AS noncancelled_flights,
    COALESCE(a.delay_eligible_flights, 0::bigint) AS delay_eligible_flights,
    COALESCE(a.departure_delayed_15_flights, 0::bigint) AS departure_delayed_15_flights,
    COALESCE(a.delay_minutes_known_flights, 0::bigint) AS delay_minutes_known_flights,
    COALESCE(a.noncancelled_flights, 0::bigint) - COALESCE(a.delay_eligible_flights, 0::bigint) AS noncancelled_delay_flag_missing,
    COALESCE(a.noncancelled_flights, 0::bigint) - COALESCE(a.delay_minutes_known_flights, 0::bigint) AS noncancelled_delay_minutes_missing,
    a.delay_minutes_sum,
    round(100.0 * a.departure_delayed_15_flights::numeric / NULLIF(a.delay_eligible_flights, 0)::numeric, 2) AS departure_delay_rate_pct,
    round(100.0 * a.cancelled_flights::numeric / NULLIF(a.cancellation_status_known_flights, 0)::numeric, 2) AS cancellation_rate_pct,
    round(a.delay_minutes_sum / NULLIF(a.delay_minutes_known_flights, 0)::numeric, 2) AS mean_nonnegative_departure_delay_min
   FROM airport_scopes s
     CROSS JOIN bin_definitions d
     LEFT JOIN aggregated a ON a.airport = s.airport AND a.weather_variable = d.weather_variable AND a.bin_order = d.bin_order;

COMMIT;

-- This final SELECT shows which of the eight views exist after the restore.
SELECT schemaname, viewname
FROM pg_catalog.pg_views
WHERE (schemaname, viewname) IN (
    ('clean_weather','hourly_local'),
    ('clean_weather','hourly_2025_local'),
    ('public','flight_arrival_time_review'),
    ('public','flights_time_corrected'),
    ('public','flights_merged'),
    ('public','flights_merged_corrected'),
    ('public','q1_departure_summary'),
    ('public','weather_disruption_summary')
)
ORDER BY schemaname, viewname;
