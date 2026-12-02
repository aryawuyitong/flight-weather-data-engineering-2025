-- quality_checks_flights.sql - checks the raw flight data for problems (Team 06, 95-815)
-- Run after load_flights.sql, in pgAdmin PSQL Tool:  \i '<folder>/quality_checks_flights.sql'
-- Each check counts how many flights have a given problem and saves one row to dq_log_flights.
-- At the end it prints the whole log. These are the numbers for our report.
\set ON_ERROR_STOP on
\ir flights_helpers.sql

DROP TABLE IF EXISTS dq_log_flights;
CREATE TABLE dq_log_flights (
    check_no      INT PRIMARY KEY,
    check_name    TEXT NOT NULL,
    category      TEXT NOT NULL,      -- missing values / duplicates / bad values / values that contradict / matching other tables / counts
    severity      TEXT NOT NULL,      -- STOP (script halts) / REMOVE (row dropped) / FIX (value corrected) / FLAG (kept, worth knowing) / INFO (normal)
    affected_rows BIGINT NOT NULL,
    pct_of_raw    NUMERIC(6,2),
    handling      TEXT NOT NULL,
    checked_at    TIMESTAMP DEFAULT now()
);

WITH r AS (
    SELECT f.*,
           fl_date(flight_date)        AS d,
           fl_flag(cancelled)          AS canc,
           fl_flag(diverted)           AS div,
           fl_num(dep_delay_minutes)   AS ddm,
           fl_num(arr_delay)           AS ad
    FROM raw_flights f
),
c AS (
    SELECT
        COUNT(*)                                                                            AS total,
        (SELECT COUNT(*) FROM raw_flights_manifest m
          WHERE m.kept_rows <> (SELECT COUNT(*) FROM raw_flights x WHERE x.source_file = m.zip_file))
                                                                                            AS manifest_mismatch,
        COUNT(*) FILTER (WHERE d IS NULL)                                                   AS bad_date,
        COUNT(*) FILTER (WHERE d IS NOT NULL AND EXTRACT(YEAR FROM d) <> 2025)              AS wrong_year,
        COUNT(*) FILTER (WHERE COALESCE(upper(btrim(origin)), '') !~ '^[A-Z0-9]{3}$'
                            OR COALESCE(upper(btrim(dest)), '')   !~ '^[A-Z0-9]{3}$')       AS bad_airport,
        COUNT(*) FILTER (WHERE fl_blank(reporting_airline))                                 AS no_airline,
        COUNT(*) FILTER (WHERE fl_num(flight_number) IS NULL)                               AS bad_flight_no,
        COUNT(*) FILTER (WHERE fl_hhmm(crs_dep_time) IS NULL)                               AS bad_crs_dep,
        COUNT(*) FILTER (WHERE canc IS NULL OR div IS NULL)                                 AS bad_flags,
        COUNT(*) FILTER (WHERE fl_blank(tail_number))                                       AS no_tail,
        COUNT(*) FILTER (WHERE fl_blank(dep_time) AND canc)                                 AS no_dep_cancelled,
        COUNT(*) FILTER (WHERE fl_blank(dep_time) AND canc IS FALSE)                        AS no_dep_not_cancelled,
        COUNT(*) FILTER (WHERE NOT fl_blank(dep_time) AND fl_hhmm(dep_time) IS NULL)        AS bad_dep_time,
        COUNT(*) FILTER (WHERE NOT fl_blank(arr_time) AND fl_hhmm(arr_time) IS NULL)        AS bad_arr_time,
        COUNT(*) FILTER (WHERE ad IS NULL AND (canc OR div))                                AS no_arr_delay_expected,
        COUNT(*) FILTER (WHERE ad IS NULL AND canc IS FALSE AND div IS FALSE)               AS no_arr_delay_unexpected,
        COUNT(*) FILTER (WHERE fl_blank(carrier_delay) AND fl_flag(arr_del15) IS FALSE)     AS no_cause_on_time,
        COUNT(*) FILTER (WHERE fl_blank(carrier_delay) AND fl_flag(arr_del15))              AS no_cause_delayed,
        COUNT(*) FILTER (WHERE canc AND fl_blank(cancellation_code))                        AS canc_no_code,
        COUNT(*) FILTER (WHERE canc IS FALSE AND NOT fl_blank(cancellation_code))           AS code_not_cancelled,
        COUNT(*) FILTER (WHERE NOT fl_blank(cancellation_code)
                           AND upper(btrim(cancellation_code)) NOT IN ('A','B','C','D'))    AS bad_canc_code,
        COUNT(*) FILTER (WHERE canc AND NOT fl_blank(dep_time) AND fl_blank(wheels_off))    AS canc_after_gate,
        COUNT(*) FILTER (WHERE fl_num(distance) IS NULL OR fl_num(distance) <= 0)           AS bad_distance,
        COUNT(*) FILTER (WHERE ddm IS NOT NULL AND fl_flag(dep_del15) IS DISTINCT FROM (ddm >= 15))
                                                                                            AS del15_mismatch,
        COUNT(*) FILTER (WHERE fl_num(dep_delay) < 0)                                       AS early_departures,
        COUNT(*) FILTER (WHERE ddm > 1440 OR fl_num(arr_delay_minutes) > 1440)              AS extreme_delay,
        COUNT(*) FILTER (WHERE upper(btrim(origin)) = upper(btrim(dest)))                   AS same_origin_dest,
        COUNT(*) FILTER (WHERE upper(btrim(origin)) NOT IN ('ATL','DEN','ORD','SFO')
                           AND upper(btrim(dest))   NOT IN ('ATL','DEN','ORD','SFO'))       AS outside_scope,
        COUNT(*) FILTER (WHERE upper(btrim(origin)) IN ('ATL','DEN','ORD','SFO'))           AS study_departures,
        COUNT(*) FILTER (WHERE upper(btrim(dest))   IN ('ATL','DEN','ORD','SFO'))           AS study_arrivals,
        COUNT(*) - COUNT(DISTINCT md5(ROW(year, quarter, month, day_of_month, day_of_week, flight_date,
            reporting_airline, iata_code_airline, tail_number, flight_number, origin, origin_city_name,
            origin_state, dest, dest_city_name, dest_state, crs_dep_time, dep_time, dep_delay,
            dep_delay_minutes, dep_del15, dep_time_blk, taxi_out, wheels_off, wheels_on, taxi_in,
            crs_arr_time, arr_time, arr_delay, arr_delay_minutes, arr_del15, arr_time_blk, cancelled,
            cancellation_code, diverted, crs_elapsed_time, actual_elapsed_time, air_time, flights,
            distance, carrier_delay, weather_delay, nas_delay, security_delay, late_aircraft_delay)::TEXT))
                                                                                            AS exact_dups,
        COUNT(*) - COUNT(DISTINCT (d, upper(btrim(reporting_airline)), fl_num(flight_number),
                                   upper(btrim(origin)), upper(btrim(dest)), fl_hhmm(crs_dep_time)))
                                                                                            AS key_dups
    FROM r
)
INSERT INTO dq_log_flights (check_no, check_name, category, severity, affected_rows, pct_of_raw, handling)
SELECT v.no, v.name, v.cat, v.sev, v.n, ROUND(100.0 * v.n / NULLIF(c.total, 0), 2), v.handling
FROM c CROSS JOIN LATERAL (VALUES
 ( 1, 'Flights loaded (leave from or land at ATL/DEN/ORD/SFO)', 'volume',     'INFO',   c.total,               'Starting count; every percent below is out of this'),
 ( 2, 'Monthly files whose row count does not match the download', 'volume',  'STOP',   c.manifest_mismatch,   'Must be 0. If not, reload the data'),
 ( 3, 'Flights leaving from one of our airports',            'volume',       'INFO',   c.study_departures,    'Kept; is_study_departure = true'),
 ( 4, 'Flights landing at one of our airports',              'volume',       'INFO',   c.study_arrivals,      'Kept; is_study_arrival = true'),
 ( 5, 'Flights that touch none of our airports',             'validity',     'STOP',   c.outside_scope,       'Must be 0 (the download step filters these out)'),
 ( 6, 'Exact duplicate rows (every column the same)',        'uniqueness',   'REMOVE', c.exact_dups,          'Keep the first copy only'),
 ( 7, 'Same flight listed twice (same date, airline, flight number, from, to and scheduled departure)', 'uniqueness', 'REMOVE', c.key_dups, 'Keep the first copy only (includes check 6)'),
 ( 8, 'Flight date missing or unreadable',                   'validity',     'REMOVE', c.bad_date,            'Removed: we cannot tell when the flight was'),
 ( 9, 'Flight date not in 2025',                             'validity',     'REMOVE', c.wrong_year,          'Removed: outside our study period'),
 (10, 'From or to airport code missing or not 3 letters',    'validity',     'REMOVE', c.bad_airport,         'Removed: cannot match to airports or weather'),
 (11, 'Airline missing',                                     'completeness', 'REMOVE', c.no_airline,          'Removed: needed to tell flights apart'),
 (12, 'Flight number missing or not a number',               'completeness', 'REMOVE', c.bad_flight_no,       'Removed: needed to tell flights apart'),
 (13, 'Scheduled departure time missing or impossible',      'validity',     'REMOVE', c.bad_crs_dep,         'Removed: needed to match the flight to the weather hour'),
 (14, 'Cancelled or diverted field is not 0 or 1',           'validity',     'REMOVE', c.bad_flags,           'Removed: we cannot tell what happened to the flight'),
 (15, 'Plane tail number missing',                           'completeness', 'FLAG',   c.no_tail,             'Kept; not needed for our questions'),
 (16, 'No actual departure time, flight was cancelled',      'completeness', 'INFO',   c.no_dep_cancelled,    'Normal: cancelled flights never left'),
 (17, 'No actual departure time, flight was NOT cancelled',  'completeness', 'FLAG',   c.no_dep_not_cancelled,'Kept; delay left blank'),
 (18, 'Actual departure time is an impossible clock time',   'validity',     'FIX',    c.bad_dep_time,        'Blanked out'),
 (19, 'Actual arrival time is an impossible clock time',     'validity',     'FIX',    c.bad_arr_time,        'Blanked out'),
 (20, 'No arrival delay, flight was cancelled or diverted',  'completeness', 'INFO',   c.no_arr_delay_expected,'Normal: the flight never arrived where planned'),
 (21, 'No arrival delay, flight was neither cancelled nor diverted', 'completeness', 'FLAG', c.no_arr_delay_unexpected,'Kept; arrival delay left blank'),
 (22, 'No delay cause, flight was on time',                  'completeness', 'INFO',   c.no_cause_on_time,    'Normal: BTS only gives causes for delays of 15+ min'),
 (23, 'No delay cause, flight was 15+ min late',             'completeness', 'FLAG',   c.no_cause_delayed,    'Kept; causes left blank'),
 (24, 'Cancelled but no cancellation reason',                'consistency',  'FLAG',   c.canc_no_code,        'Kept; reason left blank'),
 (25, 'Cancellation reason on a flight that was not cancelled', 'consistency', 'FIX',  c.code_not_cancelled,  'Reason removed'),
 (26, 'Cancellation reason is not one of the 4 BTS codes (A-D)', 'validity', 'FIX',    c.bad_canc_code,       'Reason removed'),
 (27, 'Cancelled after leaving the gate (pushed back, never took off)', 'consistency', 'INFO', c.canc_after_gate, 'Kept; this really happens'),
 (28, 'Distance missing, zero or negative',                  'validity',     'FIX',    c.bad_distance,        'Distance blanked out'),
 (29, '"Delayed 15+ min" flag does not match the delay minutes', 'consistency', 'FIX', c.del15_mismatch,      'Flag recalculated from the minutes'),
 (30, 'Left early (negative delay)',                         'validity',     'INFO',   c.early_departures,    'Kept: leaving early is real, not an error'),
 (31, 'Delay over 24 hours',                                 'validity',     'FLAG',   c.extreme_delay,       'Kept; is_extreme_delay = true so analysis can leave them out'),
 (32, 'From and to airport are the same',                    'consistency',  'FLAG',   c.same_origin_dest,    'Kept (plane returned to where it started)')
) AS v(no, name, cat, sev, n, handling);

-- Check 33: are all our airport codes in Faith's airports_clean table? (skipped if that table isn't in this database)
DO $$
DECLARE n BIGINT; codes TEXT;
BEGIN
    IF to_regclass('airports_clean') IS NULL THEN
        RAISE NOTICE 'airports_clean is not in this database, so check 33 (airport codes) was skipped';
        RETURN;
    END IF;
    EXECUTE $q$
        SELECT COUNT(*), string_agg(DISTINCT code, ', ')
        FROM (SELECT upper(btrim(origin)) AS code FROM raw_flights
              UNION ALL SELECT upper(btrim(dest)) FROM raw_flights) x
        WHERE code NOT IN (SELECT iata_code::TEXT FROM airports_clean WHERE iata_code IS NOT NULL)
    $q$ INTO n, codes;
    INSERT INTO dq_log_flights (check_no, check_name, category, severity, affected_rows, pct_of_raw, handling)
    VALUES (33, 'Airport codes not found in airports_clean: ' || COALESCE(left(codes, 200), 'none'),
            'integration', 'FLAG', n,
            ROUND(100.0 * n / NULLIF((SELECT COUNT(*) FROM raw_flights), 0), 2),
            'Kept; airport details will be blank for these. Review with Faith');
END $$;

\echo
\echo ===== Flight data quality results (saved in dq_log_flights) =====
SELECT check_no AS "#", severity, affected_rows AS rows, pct_of_raw AS "%", check_name, handling
FROM dq_log_flights ORDER BY check_no;

-- Stop here if a STOP check found any rows
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM dq_log_flights WHERE severity = 'STOP' AND affected_rows > 0) THEN
        RAISE EXCEPTION 'A STOP check found problems. See dq_log_flights and reload the data';
    END IF;
END $$;

