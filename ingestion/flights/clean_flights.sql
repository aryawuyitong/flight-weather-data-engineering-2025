-- clean_flights.sql - builds flights_clean, the analysis-ready flight table (Team 06, 95-815)
-- Run after quality_checks_flights.sql:  \i '<folder>/clean_flights.sql'
-- One row per 2025 flight that leaves from or lands at ATL/DEN/ORD/SFO. Dates are real dates,
-- delays are numbers, yes/no fields are true/false, and each flight appears only once.
-- Use is_study_departure / is_study_arrival to pick departures, arrivals or both.
-- What gets removed or fixed here matches the REMOVE / FIX rows in dq_log_flights.
\set ON_ERROR_STOP on
\ir flights_helpers.sql

-- 1) Parse every raw row once (temporary staging; not kept)
DROP TABLE IF EXISTS _flights_parsed;
CREATE TEMP TABLE _flights_parsed AS
SELECT
    fl_date(flight_date)                               AS flight_date,
    fl_num(day_of_week)::SMALLINT                      AS day_of_week,
    NULLIF(upper(btrim(reporting_airline)), '')        AS airline,
    fl_num(flight_number)::INT                         AS flight_number,
    NULLIF(upper(btrim(tail_number)), '')              AS tail_number,
    upper(btrim(origin))                               AS origin,
    NULLIF(btrim(origin_city_name), '')                AS origin_city,
    NULLIF(upper(btrim(origin_state)), '')             AS origin_state,
    upper(btrim(dest))                                 AS dest,
    NULLIF(btrim(dest_city_name), '')                  AS dest_city,
    NULLIF(upper(btrim(dest_state)), '')               AS dest_state,
    fl_hhmm(crs_dep_time)                              AS crs_dep_time,
    fl_hhmm(dep_time)                                  AS dep_time,
    ROUND(fl_num(dep_delay))::INT                      AS dep_delay,
    ROUND(fl_num(dep_delay_minutes))::INT              AS dep_delay_minutes,
    NULLIF(btrim(dep_time_blk), '')                    AS dep_time_blk,
    ROUND(fl_num(taxi_out))::INT                       AS taxi_out,
    fl_hhmm(crs_arr_time)                              AS crs_arr_time,
    fl_hhmm(arr_time)                                  AS arr_time,
    ROUND(fl_num(arr_delay))::INT                      AS arr_delay,
    ROUND(fl_num(arr_delay_minutes))::INT              AS arr_delay_minutes,
    fl_flag(arr_del15)                                 AS arr_del15,
    ROUND(fl_num(taxi_in))::INT                        AS taxi_in,
    fl_flag(cancelled)                                 AS cancelled,
    CASE WHEN fl_flag(cancelled) AND upper(btrim(cancellation_code)) IN ('A','B','C','D')
         THEN upper(btrim(cancellation_code)) END      AS cancellation_code,
    fl_flag(diverted)                                  AS diverted,
    ROUND(fl_num(crs_elapsed_time))::INT               AS crs_elapsed_min,
    ROUND(fl_num(actual_elapsed_time))::INT            AS actual_elapsed_min,
    ROUND(fl_num(air_time))::INT                       AS air_time_min,
    CASE WHEN fl_num(distance) > 0 THEN fl_num(distance) END AS distance_mi,
    ROUND(fl_num(carrier_delay))::INT                  AS carrier_delay,
    ROUND(fl_num(weather_delay))::INT                  AS weather_delay,
    ROUND(fl_num(nas_delay))::INT                      AS nas_delay,
    ROUND(fl_num(security_delay))::INT                 AS security_delay,
    ROUND(fl_num(late_aircraft_delay))::INT            AS late_aircraft_delay,
    source_file,
    ctid                                               AS raw_ctid
FROM raw_flights;

-- 2) Clean table
DROP TABLE IF EXISTS flights_clean;
CREATE TABLE flights_clean (
    flight_id            BIGSERIAL PRIMARY KEY,
    flight_date          DATE        NOT NULL,
    year                 SMALLINT    NOT NULL,
    month                SMALLINT    NOT NULL CHECK (month BETWEEN 1 AND 12),
    day_of_week          SMALLINT    CHECK (day_of_week BETWEEN 1 AND 7),   -- 1 = Monday (BTS)
    airline              VARCHAR(3)  NOT NULL,
    flight_number        INT         NOT NULL,
    tail_number          VARCHAR(10),
    origin               VARCHAR(3)  NOT NULL,
    origin_city          TEXT,
    origin_state         VARCHAR(2),
    dest                 VARCHAR(3)  NOT NULL,
    dest_city            TEXT,
    dest_state           VARCHAR(2),
    is_study_departure   BOOLEAN     NOT NULL,     -- origin is ATL/DEN/ORD/SFO
    is_study_arrival     BOOLEAN     NOT NULL,     -- dest is ATL/DEN/ORD/SFO
    crs_dep_time         CHAR(4)     NOT NULL,     -- scheduled departure, local hhmm as published
    sched_dep_local      TIMESTAMP   NOT NULL,     -- local time at origin
    sched_dep_hour       SMALLINT    NOT NULL,     -- 0-23, for hourly weather join
    sched_dep_utc        TIMESTAMP,                -- UTC, filled when origin is a study airport
    dep_time             CHAR(4),
    dep_delay            INT,                      -- minutes, negative = early
    dep_delay_minutes    INT,                      -- minutes, early = 0
    dep_del15            BOOLEAN,                  -- departure delayed 15+ min
    dep_time_blk         VARCHAR(9),
    taxi_out             INT,
    crs_arr_time         CHAR(4),
    sched_arr_local      TIMESTAMP,                -- local time at dest (+1 day if arr hhmm < dep hhmm)
    sched_arr_hour       SMALLINT,
    sched_arr_utc        TIMESTAMP,                -- UTC, filled when dest is a study airport
    arr_time             CHAR(4),
    arr_delay            INT,
    arr_delay_minutes    INT,
    arr_del15            BOOLEAN,
    taxi_in              INT,
    cancelled            BOOLEAN     NOT NULL,
    cancellation_code    CHAR(1)     CHECK (cancellation_code IN ('A','B','C','D')),
    cancellation_reason  TEXT,                     -- Carrier / Weather / National Air System / Security
    diverted             BOOLEAN     NOT NULL,
    crs_elapsed_min      INT,
    actual_elapsed_min   INT,
    air_time_min         INT,
    distance_mi          NUMERIC(7,1) CHECK (distance_mi > 0),
    carrier_delay        INT,
    weather_delay        INT,
    nas_delay            INT,
    security_delay       INT,
    late_aircraft_delay  INT,
    is_extreme_delay     BOOLEAN     NOT NULL,     -- dep or arr delay > 24 h (kept, flagged)
    source_file          TEXT        NOT NULL,
    CONSTRAINT uq_flights_clean_natural_key
        UNIQUE (flight_date, airline, flight_number, origin, dest, crs_dep_time),
    CONSTRAINT ck_flights_clean_scope CHECK (is_study_departure OR is_study_arrival),
    CONSTRAINT ck_flights_clean_codes CHECK (origin ~ '^[A-Z0-9]{3}$' AND dest ~ '^[A-Z0-9]{3}$')
);

-- 3) Insert valid rows, keeping the first copy of each natural key
INSERT INTO flights_clean (
    flight_date, year, month, day_of_week, airline, flight_number, tail_number,
    origin, origin_city, origin_state, dest, dest_city, dest_state,
    is_study_departure, is_study_arrival,
    crs_dep_time, sched_dep_local, sched_dep_hour, sched_dep_utc,
    dep_time, dep_delay, dep_delay_minutes, dep_del15, dep_time_blk, taxi_out,
    crs_arr_time, sched_arr_local, sched_arr_hour, sched_arr_utc,
    arr_time, arr_delay, arr_delay_minutes, arr_del15, taxi_in,
    cancelled, cancellation_code, cancellation_reason, diverted,
    crs_elapsed_min, actual_elapsed_min, air_time_min, distance_mi,
    carrier_delay, weather_delay, nas_delay, security_delay, late_aircraft_delay,
    is_extreme_delay, source_file)
SELECT
    flight_date, EXTRACT(YEAR FROM flight_date), EXTRACT(MONTH FROM flight_date), day_of_week,
    airline, flight_number, tail_number,
    origin, origin_city, origin_state, dest, dest_city, dest_state,
    fl_study_tz(origin) IS NOT NULL, fl_study_tz(dest) IS NOT NULL,
    crs_dep_time, dep_local, EXTRACT(HOUR FROM dep_local),
    CASE WHEN fl_study_tz(origin) IS NOT NULL
         THEN (dep_local AT TIME ZONE fl_study_tz(origin)) AT TIME ZONE 'UTC' END,
    dep_time, dep_delay, dep_delay_minutes,
    CASE WHEN dep_delay_minutes IS NOT NULL THEN dep_delay_minutes >= 15 END,   -- recomputed (check 29)
    dep_time_blk, taxi_out,
    crs_arr_time, arr_local, EXTRACT(HOUR FROM arr_local),
    CASE WHEN fl_study_tz(dest) IS NOT NULL
         THEN (arr_local AT TIME ZONE fl_study_tz(dest)) AT TIME ZONE 'UTC' END,
    arr_time, arr_delay, arr_delay_minutes, arr_del15, taxi_in,
    cancelled, cancellation_code,
    CASE cancellation_code WHEN 'A' THEN 'Carrier' WHEN 'B' THEN 'Weather'
                           WHEN 'C' THEN 'National Air System' WHEN 'D' THEN 'Security' END,
    diverted,
    crs_elapsed_min, actual_elapsed_min, air_time_min, distance_mi,
    carrier_delay, weather_delay, nas_delay, security_delay, late_aircraft_delay,
    COALESCE(dep_delay_minutes > 1440 OR arr_delay_minutes > 1440, FALSE),
    source_file
FROM (
    SELECT p.*,
           p.flight_date + fl_hhmm_interval(p.crs_dep_time) AS dep_local,
           p.flight_date + fl_hhmm_interval(p.crs_arr_time)
             + CASE WHEN p.crs_arr_time < p.crs_dep_time THEN INTERVAL '1 day' ELSE INTERVAL '0' END
                                                            AS arr_local,
           ROW_NUMBER() OVER (PARTITION BY p.flight_date, p.airline, p.flight_number,
                                           p.origin, p.dest, p.crs_dep_time
                              ORDER BY p.source_file, p.raw_ctid) AS copy_no
    FROM _flights_parsed p
    WHERE p.flight_date IS NOT NULL
      AND EXTRACT(YEAR FROM p.flight_date) = 2025                -- study period
      AND p.origin ~ '^[A-Z0-9]{3}$' AND p.dest ~ '^[A-Z0-9]{3}$'
      AND (fl_study_tz(p.origin) IS NOT NULL OR fl_study_tz(p.dest) IS NOT NULL)
      AND p.airline IS NOT NULL
      AND p.flight_number IS NOT NULL
      AND p.crs_dep_time IS NOT NULL
      AND p.cancelled IS NOT NULL AND p.diverted IS NOT NULL
) s
WHERE copy_no = 1;

CREATE INDEX ix_flights_clean_origin_date ON flights_clean (origin, flight_date);
CREATE INDEX ix_flights_clean_dest_date   ON flights_clean (dest, flight_date);
CREATE INDEX ix_flights_clean_dep_utc     ON flights_clean (sched_dep_utc);
ANALYZE flights_clean;

-- 4) Foreign keys to Faith's airports_clean, only if that table is here and every code matches
DO $$
DECLARE unmatched BIGINT;
BEGIN
    IF to_regclass('airports_clean') IS NULL THEN
        RAISE NOTICE 'airports_clean not in this database - foreign keys not added';
        RETURN;
    END IF;
    EXECUTE $q$
        SELECT COUNT(*) FROM (SELECT origin AS c FROM flights_clean UNION SELECT dest FROM flights_clean) x
        WHERE c NOT IN (SELECT iata_code::TEXT FROM airports_clean WHERE iata_code IS NOT NULL)
    $q$ INTO unmatched;
    IF unmatched > 0 THEN
        RAISE NOTICE '% airport code(s) in flights_clean are not in airports_clean - foreign keys not added (see dq check 33)', unmatched;
        RETURN;
    END IF;
    BEGIN
        ALTER TABLE flights_clean
            ADD CONSTRAINT fk_flights_clean_origin FOREIGN KEY (origin) REFERENCES airports_clean (iata_code),
            ADD CONSTRAINT fk_flights_clean_dest   FOREIGN KEY (dest)   REFERENCES airports_clean (iata_code);
        RAISE NOTICE 'Foreign keys to airports_clean added';
    EXCEPTION WHEN others THEN
        RAISE NOTICE 'Could not add foreign keys (%). Check the iata_code column type.', SQLERRM;
    END;
END $$;

-- 5) Final counts into the quality log
DO $$
DECLARE raw_n BIGINT; clean_n BIGINT;
BEGIN
    IF to_regclass('dq_log_flights') IS NULL THEN RETURN; END IF;
    SELECT COUNT(*) INTO raw_n FROM raw_flights;
    SELECT COUNT(*) INTO clean_n FROM flights_clean;
    DELETE FROM dq_log_flights WHERE check_no >= 90;
    INSERT INTO dq_log_flights (check_no, check_name, category, severity, affected_rows, pct_of_raw, handling) VALUES
      (90, 'Flights removed in total (bad data + duplicates)', 'volume', 'INFO', raw_n - clean_n,
           ROUND(100.0 * (raw_n - clean_n) / NULLIF(raw_n, 0), 2), 'See the REMOVE checks above'),
      (91, 'Flights in flights_clean', 'volume', 'INFO', clean_n,
           ROUND(100.0 * clean_n / NULLIF(raw_n, 0), 2), 'Ready for analysis');
END $$;

\echo
\echo ===== flights_clean summary by study airport =====
SELECT airport,
       SUM(deps)  AS departures,
       SUM(arrs)  AS arrivals,
       ROUND(100.0 * SUM(dep_delayed) / NULLIF(SUM(deps) - SUM(dep_cancelled), 0), 1) AS pct_dep_delayed_15,
       ROUND(100.0 * SUM(dep_cancelled) / NULLIF(SUM(deps), 0), 2)                    AS pct_dep_cancelled
FROM (
    SELECT origin AS airport, 1 AS deps, 0 AS arrs,
           (dep_del15 IS TRUE)::INT AS dep_delayed, cancelled::INT AS dep_cancelled
    FROM flights_clean WHERE is_study_departure
    UNION ALL
    SELECT dest, 0, 1, 0, 0 FROM flights_clean WHERE is_study_arrival
) t
GROUP BY airport ORDER BY airport;

SELECT check_no AS "#", severity, affected_rows AS rows, pct_of_raw AS "%", check_name
FROM dq_log_flights WHERE check_no >= 90 ORDER BY check_no;

