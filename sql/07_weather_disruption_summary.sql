-- Captured from the team database export; base tables must already exist.
BEGIN;
SET LOCAL search_path = pg_catalog, public;
SET LOCAL TIME ZONE 'UTC';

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
