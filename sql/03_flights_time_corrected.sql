-- Captured from the team database export; base tables must already exist.
BEGIN;
SET LOCAL search_path = pg_catalog, public;
SET LOCAL TIME ZONE 'UTC';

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

COMMIT;
