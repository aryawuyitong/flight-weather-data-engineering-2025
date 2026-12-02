-- Team 06 / Weather / 2025. Execute after raw ingestion.
-- Rules v1: preserve raw; canonicalize airport labels; type UTC/numeric values;
-- retain null measurements; reject missing/invalid keys, unit conflicts, invalid
-- ranges, ANY duplicate airport-hour, or conflicting pre-existing clean rows.
-- No filling, rounding, clipping, interpolation, risk grouping, or row deletion.
-- A successful run is atomic. An identical rerun keeps hourly rows unchanged.
BEGIN ISOLATION LEVEL REPEATABLE READ;
SET LOCAL TIME ZONE 'UTC';

-- Refuse to reuse an unrelated schema. No DROP/TRUNCATE/UPDATE of user data.
DO $guard$
BEGIN
    IF EXISTS (
        SELECT 1 FROM pg_namespace n WHERE n.nspname = 'clean_weather'
        AND obj_description(n.oid, 'pg_namespace') IS DISTINCT FROM
            'CMU95-815-Team06-weather-clean-v1'
    ) THEN
        RAISE EXCEPTION 'clean_weather is not owned by this cleaning workflow; choose another database/schema after review';
    END IF;
END;
$guard$;
CREATE SCHEMA IF NOT EXISTS clean_weather;
COMMENT ON SCHEMA clean_weather IS 'CMU95-815-Team06-weather-clean-v1';

-- PGlite and freshly loaded PostgreSQL databases may have no automatic planner
-- statistics yet. Analyze only the small join/filter columns, not large JSON.
ANALYZE raw_weather.documents (source_file,airport_iata,scope,row_count);
ANALYZE raw_weather.hourly (source_file,source_row,airport_iata,source_time_text);

CREATE TEMP TABLE _weather_dimensions (
    airport_iata text PRIMARY KEY,
    timezone_name text NOT NULL,
    latitude_deg double precision NOT NULL,
    longitude_deg double precision NOT NULL
) ON COMMIT DROP;
INSERT INTO _weather_dimensions VALUES
    ('ATL','America/New_York',33.636700,-84.428101),
    ('DEN','America/Denver',39.860027,-104.673792),
    ('ORD','America/Chicago',41.978600,-87.904800),
    ('SFO','America/Los_Angeles',37.619806,-122.374821);
ANALYZE _weather_dimensions;

CREATE TEMP TABLE _weather_sources ON COMMIT DROP AS
SELECT a.airport_iata,
       'raw_json/' || a.airport_iata || p.suffix AS source_file,
       p.scope, p.first_hour, p.last_hour, p.expected_rows,
       a.latitude_deg, a.longitude_deg
FROM _weather_dimensions a CROSS JOIN (VALUES
    ('_2025.json','primary_2025_utc',
     TIMESTAMPTZ '2025-01-01 00:00+00',TIMESTAMPTZ '2025-12-31 23:00+00',8760),
    ('_boundary_2026-01-01.json','boundary_2026_utc',
     TIMESTAMPTZ '2026-01-01 00:00+00',TIMESTAMPTZ '2026-01-01 23:00+00',24)
) AS p(suffix,scope,first_hour,last_hour,expected_rows);
ALTER TABLE _weather_sources ADD PRIMARY KEY (source_file);
ALTER TABLE _weather_sources ADD UNIQUE (airport_iata,scope);
ANALYZE _weather_sources;

CREATE TEMP TABLE _weather_units(variable text PRIMARY KEY, expected_unit text NOT NULL) ON COMMIT DROP;
INSERT INTO _weather_units VALUES
    ('temperature_2m', '°C'),
    ('relative_humidity_2m', '%'),
    ('dew_point_2m', '°C'),
    ('precipitation', 'mm'),
    ('rain', 'mm'),
    ('snowfall', 'cm'),
    ('weather_code', 'wmo code'),
    ('cloud_cover', '%'),
    ('cloud_cover_low', '%'),
    ('pressure_msl', 'hPa'),
    ('surface_pressure', 'hPa'),
    ('wind_speed_10m', 'm/s'),
    ('wind_direction_10m', '°'),
    ('wind_gusts_10m', 'm/s');
ANALYZE _weather_units;

-- Validate source documents before any type conversion.
DO $documents$
DECLARE variable_name text;
BEGIN
    IF EXISTS (SELECT 1 FROM _weather_sources e LEFT JOIN raw_weather.documents d USING(source_file)
               WHERE d.source_file IS NULL) THEN
        RAISE EXCEPTION 'One or more of the eight expected raw weather documents is missing';
    END IF;
    IF EXISTS (
        SELECT 1 FROM _weather_sources e JOIN raw_weather.documents d USING(source_file)
        WHERE upper(btrim(d.airport_iata)) IS DISTINCT FROM e.airport_iata
          OR d.scope IS DISTINCT FROM e.scope OR d.row_count IS DISTINCT FROM e.expected_rows
          OR d.payload->>'utc_offset_seconds' IS DISTINCT FROM '0'
          OR d.payload->>'timezone' IS NULL
          OR d.payload->>'timezone' NOT IN ('GMT','UTC')
          OR d.request_metadata->>'model' IS DISTINCT FROM 'era5'
          OR d.request_metadata#>>'{request_params,models}' IS DISTINCT FROM 'era5'
          OR d.request_metadata#>>'{request_params,timeformat}' IS DISTINCT FROM 'iso8601'
          OR d.request_metadata#>>'{request_params,timezone}' IS DISTINCT FROM 'GMT'
          OR d.request_metadata#>>'{request_params,start_date}' IS DISTINCT FROM (e.first_hour AT TIME ZONE 'UTC')::date::text
          OR d.request_metadata#>>'{request_params,end_date}' IS DISTINCT FROM (e.last_hour AT TIME ZONE 'UTC')::date::text
          OR (d.request_metadata#>>'{request_params,latitude}')::double precision IS DISTINCT FROM e.latitude_deg
          OR (d.request_metadata#>>'{request_params,longitude}')::double precision IS DISTINCT FROM e.longitude_deg
          OR d.payload IS DISTINCT FROM d.raw_text::jsonb
          OR d.byte_count IS DISTINCT FROM octet_length(convert_to(d.raw_text,'UTF8'))
          OR d.payload#>>'{hourly_units,time}' IS DISTINCT FROM 'iso8601'
          OR jsonb_typeof(d.payload->'hourly') IS DISTINCT FROM 'object'
    ) THEN
        RAISE EXCEPTION 'Raw document scope, coordinates, UTC, model, format, or text/payload metadata is inconsistent';
    END IF;
    IF EXISTS (
        SELECT 1 FROM _weather_sources e JOIN raw_weather.documents d USING(source_file)
        CROSS JOIN _weather_units u
        WHERE d.payload->'hourly_units'->>u.variable IS DISTINCT FROM u.expected_unit
    ) THEN
        RAISE EXCEPTION 'Source units do not match the approved Celsius / m/s / mm / cm contract';
    END IF;
    FOREACH variable_name IN ARRAY ARRAY['temperature_2m', 'relative_humidity_2m', 'dew_point_2m', 'precipitation', 'rain', 'snowfall', 'weather_code', 'cloud_cover', 'cloud_cover_low', 'pressure_msl', 'surface_pressure', 'wind_speed_10m', 'wind_direction_10m', 'wind_gusts_10m'] || ARRAY['time'] LOOP
        IF EXISTS (
            SELECT 1 FROM _weather_sources e JOIN raw_weather.documents d USING(source_file)
            WHERE jsonb_typeof(d.payload->'hourly'->variable_name) IS DISTINCT FROM 'array'
        ) THEN
            RAISE EXCEPTION 'A required hourly array is absent or invalid: %', variable_name;
        END IF;
        IF EXISTS (
            SELECT 1 FROM _weather_sources e JOIN raw_weather.documents d USING(source_file)
            WHERE jsonb_array_length(d.payload->'hourly'->variable_name) <> e.expected_rows
        ) THEN
            RAISE EXCEPTION 'An hourly array has an unexpected length: %', variable_name;
        END IF;
    END LOOP;
    IF EXISTS (
        SELECT e.source_file FROM _weather_sources e LEFT JOIN raw_weather.hourly h USING(source_file)
        GROUP BY e.source_file,e.expected_rows
        HAVING count(h.source_row) <> e.expected_rows OR min(h.source_row) <> 1 OR max(h.source_row) <> e.expected_rows
    ) THEN
        RAISE EXCEPTION 'Raw hourly counts or source-row numbering do not reconcile to the source documents';
    END IF;
    RAISE NOTICE 'weather-clean: source documents, arrays, units and row counts validated';
END;
$documents$;

CREATE TEMP TABLE _weather_document_times ON COMMIT DROP AS
SELECT d.source_file,t.ordinality::bigint AS source_row,t.value AS original_time
FROM raw_weather.documents d JOIN _weather_sources e USING(source_file)
CROSS JOIN LATERAL jsonb_array_elements_text(d.payload->'hourly'->'time') WITH ORDINALITY AS t(value,ordinality);
-- This key prevents a quadratic nested-loop scan when the two 35k-row tables
-- are joined below. It is a key on source-array position, not a cleaning rule.
ALTER TABLE _weather_document_times ADD PRIMARY KEY (source_file,source_row);
ANALYZE _weather_document_times;

DO $rows$
BEGIN
    IF EXISTS (
        SELECT 1 FROM raw_weather.hourly h JOIN _weather_sources e USING(source_file)
        LEFT JOIN _weather_document_times t USING(source_file,source_row)
        WHERE upper(btrim(h.airport_iata)) IS DISTINCT FROM e.airport_iata
           OR h.source_time_text IS NULL
           OR h.source_time_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T([01][0-9]|2[0-3]):00$'
           OR h.source_time_text IS DISTINCT FROM h.payload->>'time'
           OR h.source_time_text IS DISTINCT FROM t.original_time
           OR jsonb_typeof(h.payload) IS DISTINCT FROM 'object'
           OR NOT h.payload ?& ARRAY['temperature_2m', 'relative_humidity_2m', 'dew_point_2m', 'precipitation', 'rain', 'snowfall', 'weather_code', 'cloud_cover', 'cloud_cover_low', 'pressure_msl', 'surface_pressure', 'wind_speed_10m', 'wind_direction_10m', 'wind_gusts_10m']
    ) THEN
        RAISE EXCEPTION 'A raw hourly key, timestamp, or required variable is missing or malformed';
    END IF;
    IF EXISTS (
        SELECT 1 FROM raw_weather.hourly h JOIN _weather_sources e USING(source_file)
        CROSS JOIN _weather_units u
        WHERE jsonb_typeof(h.payload->u.variable) NOT IN ('number','null')
    ) THEN
        RAISE EXCEPTION 'A weather measurement is neither a JSON number nor null';
    END IF;
    IF EXISTS (
        SELECT 1 FROM raw_weather.hourly h JOIN _weather_sources e USING(source_file)
        WHERE (h.payload->>'weather_code')::numeric IS DISTINCT FROM trunc((h.payload->>'weather_code')::numeric)
    ) THEN
        RAISE EXCEPTION 'A non-integer weather code would be rounded by a cast';
    END IF;
    RAISE NOTICE 'weather-clean: source timestamp correspondence and measurement JSON types validated';
END;
$rows$;

-- Original timestamps remain untouched in raw_weather. UTC is explicit here.
CREATE TEMP TABLE _weather_stage ON COMMIT DROP AS
SELECT
    upper(btrim(h.airport_iata)) AS airport_iata,
    (h.source_time_text::timestamp AT TIME ZONE 'UTC') AS timestamp_utc,
    (h.payload->>'temperature_2m')::double precision AS temperature_2m_c,
    (h.payload->>'relative_humidity_2m')::double precision AS relative_humidity_2m_pct,
    (h.payload->>'dew_point_2m')::double precision AS dew_point_2m_c,
    (h.payload->>'precipitation')::double precision AS precipitation_mm,
    (h.payload->>'rain')::double precision AS rain_mm,
    (h.payload->>'snowfall')::double precision AS snowfall_cm,
    (h.payload->>'weather_code')::numeric::smallint AS weather_code,
    (h.payload->>'cloud_cover')::double precision AS cloud_cover_pct,
    (h.payload->>'cloud_cover_low')::double precision AS cloud_cover_low_pct,
    (h.payload->>'pressure_msl')::double precision AS pressure_msl_hpa,
    (h.payload->>'surface_pressure')::double precision AS surface_pressure_hpa,
    (h.payload->>'wind_speed_10m')::double precision AS wind_speed_10m_ms,
    (h.payload->>'wind_direction_10m')::double precision AS wind_direction_10m_deg,
    (h.payload->>'wind_gusts_10m')::double precision AS wind_gusts_10m_ms,
    e.scope,
    h.source_file,
    h.source_row
FROM raw_weather.hourly h JOIN _weather_sources e USING(source_file);

DO $stage$
BEGIN
    IF EXISTS (SELECT 1 FROM _weather_stage GROUP BY airport_iata,timestamp_utc HAVING count(*) > 1) THEN
        RAISE EXCEPTION 'Duplicate airport-hour keys found; no rows were removed. Review source provenance before rerunning';
    END IF;
    IF EXISTS (
        SELECT 1 FROM _weather_stage s JOIN _weather_sources e USING(source_file)
        WHERE s.timestamp_utc < e.first_hour OR s.timestamp_utc > e.last_hour
    ) THEN
        RAISE EXCEPTION 'A source timestamp lies outside its declared period';
    END IF;
    IF EXISTS (SELECT 1 FROM _weather_stage WHERE NOT ((temperature_2m_c IS NULL OR (temperature_2m_c > '-Infinity'::double precision AND temperature_2m_c < 'Infinity'::double precision))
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
        AND (wind_gusts_10m_ms IS NULL OR (wind_gusts_10m_ms > '-Infinity'::double precision AND wind_gusts_10m_ms < 'Infinity'::double precision)))) THEN
        RAISE EXCEPTION 'A non-finite weather measurement was found';
    END IF;
    IF EXISTS (SELECT 1 FROM _weather_stage WHERE NOT ((relative_humidity_2m_pct IS NULL OR relative_humidity_2m_pct BETWEEN 0 AND 100)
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
            (0,1,2,3,45,48,51,53,55,56,57,61,63,65,66,67,71,73,75,77,80,81,82,85,86,95,96,99)))) THEN
        RAISE EXCEPTION 'A weather value violates a physical or code-domain rule; review it without overwriting raw';
    END IF;
    RAISE NOTICE 'weather-clean: typed stage passed key, time and value-domain checks';
END;
$stage$;
CREATE UNIQUE INDEX weather_stage_source_position_idx ON _weather_stage(source_file,source_row);
CREATE UNIQUE INDEX weather_stage_airport_utc_idx ON _weather_stage(airport_iata,timestamp_utc);
ANALYZE _weather_stage;

CREATE TABLE IF NOT EXISTS clean_weather.airport_timezones (
    airport_iata text PRIMARY KEY CHECK (airport_iata ~ '^[A-Z]{3}$'),
    timezone_name text NOT NULL,
    latitude_deg double precision NOT NULL CHECK (latitude_deg BETWEEN -90 AND 90),
    longitude_deg double precision NOT NULL CHECK (longitude_deg BETWEEN -180 AND 180)
);
COMMENT ON TABLE clean_weather.airport_timezones IS
    'Team-approved coordinates and IANA time zones. Coordinates came from OurAirports via the shared Milestone 2 document; time zones are an explicit project mapping.';

DO $dimension_conflicts$
BEGIN
    IF EXISTS (
        SELECT 1 FROM clean_weather.airport_timezones c JOIN _weather_dimensions e USING(airport_iata)
        WHERE (c.timezone_name,c.latitude_deg,c.longitude_deg) IS DISTINCT FROM (e.timezone_name,e.latitude_deg,e.longitude_deg)
    ) THEN
        RAISE EXCEPTION 'An existing airport/timezone row conflicts with this snapshot; refusing to overwrite';
    END IF;
    IF EXISTS (SELECT 1 FROM _weather_dimensions a LEFT JOIN pg_timezone_names t ON t.name=a.timezone_name WHERE t.name IS NULL) THEN
        RAISE EXCEPTION 'A required IANA time zone is unavailable in this PostgreSQL installation';
    END IF;
END;
$dimension_conflicts$;
INSERT INTO clean_weather.airport_timezones SELECT * FROM _weather_dimensions ON CONFLICT (airport_iata) DO NOTHING;
ANALYZE clean_weather.airport_timezones;

CREATE TABLE IF NOT EXISTS clean_weather.hourly (
    airport_iata text NOT NULL REFERENCES clean_weather.airport_timezones(airport_iata),
    timestamp_utc timestamptz NOT NULL,
    temperature_2m_c double precision,
    relative_humidity_2m_pct double precision,
    dew_point_2m_c double precision,
    precipitation_mm double precision,
    rain_mm double precision,
    snowfall_cm double precision,
    weather_code smallint,
    cloud_cover_pct double precision,
    cloud_cover_low_pct double precision,
    pressure_msl_hpa double precision,
    surface_pressure_hpa double precision,
    wind_speed_10m_ms double precision,
    wind_direction_10m_deg double precision,
    wind_gusts_10m_ms double precision,
    scope text NOT NULL CHECK (scope IN ('primary_2025_utc','boundary_2026_utc')),
    source_file text NOT NULL,
    source_row bigint NOT NULL,
    PRIMARY KEY (airport_iata,timestamp_utc),
    UNIQUE (source_file,source_row),
    FOREIGN KEY (source_file,source_row) REFERENCES raw_weather.hourly(source_file,source_row),
    CONSTRAINT weather_finite_values CHECK ((temperature_2m_c IS NULL OR (temperature_2m_c > '-Infinity'::double precision AND temperature_2m_c < 'Infinity'::double precision))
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
        AND (wind_gusts_10m_ms IS NULL OR (wind_gusts_10m_ms > '-Infinity'::double precision AND wind_gusts_10m_ms < 'Infinity'::double precision))),
    CONSTRAINT weather_value_domains CHECK ((relative_humidity_2m_pct IS NULL OR relative_humidity_2m_pct BETWEEN 0 AND 100)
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
            (0,1,2,3,45,48,51,53,55,56,57,61,63,65,66,67,71,73,75,77,80,81,82,85,86,95,96,99))),
    CONSTRAINT weather_exact_hour CHECK ((timestamp_utc AT TIME ZONE 'UTC') = date_trunc('hour', timestamp_utc AT TIME ZONE 'UTC')),
    CONSTRAINT weather_scope_period CHECK (
        (scope='primary_2025_utc' AND timestamp_utc>=TIMESTAMPTZ '2025-01-01 00:00+00' AND timestamp_utc<TIMESTAMPTZ '2026-01-01 00:00+00')
        OR (scope='boundary_2026_utc' AND timestamp_utc>=TIMESTAMPTZ '2026-01-01 00:00+00' AND timestamp_utc<TIMESTAMPTZ '2026-01-02 00:00+00')
    )
);
COMMENT ON TABLE clean_weather.hourly IS
    'Typed weather observations derived from Open-Meteo ERA5 reanalysis. All 35136 source rows retained for this snapshot. UTC timestamp + airport key; source measurements are not imputed, rounded or clipped.';
COMMENT ON COLUMN clean_weather.hourly.precipitation_mm IS 'Total precipitation accumulated over the hour preceding timestamp_utc, in mm.';
COMMENT ON COLUMN clean_weather.hourly.rain_mm IS 'Liquid rain accumulated over the hour preceding timestamp_utc, in mm.';
COMMENT ON COLUMN clean_weather.hourly.snowfall_cm IS 'Snowfall accumulated over the hour preceding timestamp_utc, in cm.';
COMMENT ON COLUMN clean_weather.hourly.wind_speed_10m_ms IS 'Wind speed at 10 metres in metres per second; no risk-category threshold is applied.';

DO $existing_rows$
BEGIN
    IF EXISTS (
        SELECT 1 FROM clean_weather.hourly c JOIN _weather_stage s USING(airport_iata,timestamp_utc)
        WHERE c.temperature_2m_c IS DISTINCT FROM s.temperature_2m_c
       OR c.relative_humidity_2m_pct IS DISTINCT FROM s.relative_humidity_2m_pct
       OR c.dew_point_2m_c IS DISTINCT FROM s.dew_point_2m_c
       OR c.precipitation_mm IS DISTINCT FROM s.precipitation_mm
       OR c.rain_mm IS DISTINCT FROM s.rain_mm
       OR c.snowfall_cm IS DISTINCT FROM s.snowfall_cm
       OR c.weather_code IS DISTINCT FROM s.weather_code
       OR c.cloud_cover_pct IS DISTINCT FROM s.cloud_cover_pct
       OR c.cloud_cover_low_pct IS DISTINCT FROM s.cloud_cover_low_pct
       OR c.pressure_msl_hpa IS DISTINCT FROM s.pressure_msl_hpa
       OR c.surface_pressure_hpa IS DISTINCT FROM s.surface_pressure_hpa
       OR c.wind_speed_10m_ms IS DISTINCT FROM s.wind_speed_10m_ms
       OR c.wind_direction_10m_deg IS DISTINCT FROM s.wind_direction_10m_deg
       OR c.wind_gusts_10m_ms IS DISTINCT FROM s.wind_gusts_10m_ms
       OR c.scope IS DISTINCT FROM s.scope
       OR c.source_file IS DISTINCT FROM s.source_file
       OR c.source_row IS DISTINCT FROM s.source_row
    ) THEN
        RAISE EXCEPTION 'An existing cleaned row differs in values or provenance; refusing to overwrite';
    END IF;
    IF EXISTS (
        SELECT 1 FROM clean_weather.hourly c JOIN _weather_stage s USING(source_file,source_row)
        WHERE (c.airport_iata,c.timestamp_utc) IS DISTINCT FROM (s.airport_iata,s.timestamp_utc)
    ) THEN
        RAISE EXCEPTION 'A source record is already linked to a different cleaned key';
    END IF;
END;
$existing_rows$;
INSERT INTO clean_weather.hourly (airport_iata, timestamp_utc, temperature_2m_c, relative_humidity_2m_pct, dew_point_2m_c, precipitation_mm, rain_mm, snowfall_cm, weather_code, cloud_cover_pct, cloud_cover_low_pct, pressure_msl_hpa, surface_pressure_hpa, wind_speed_10m_ms, wind_direction_10m_deg, wind_gusts_10m_ms, scope, source_file, source_row)
SELECT airport_iata, timestamp_utc, temperature_2m_c, relative_humidity_2m_pct, dew_point_2m_c, precipitation_mm, rain_mm, snowfall_cm, weather_code, cloud_cover_pct, cloud_cover_low_pct, pressure_msl_hpa, surface_pressure_hpa, wind_speed_10m_ms, wind_direction_10m_deg, wind_gusts_10m_ms, scope, source_file, source_row FROM _weather_stage
ON CONFLICT (airport_iata,timestamp_utc) DO NOTHING;
ANALYZE clean_weather.hourly (airport_iata,timestamp_utc,scope,source_file,source_row);

-- Local wall-clock time is a presentation/analysis attribute, never a unique key.
-- The ISO string includes its UTC offset, distinguishing repeated DST hours.
CREATE OR REPLACE VIEW clean_weather.hourly_local AS
SELECT h.*, a.timezone_name,
       l.timestamp_local, o.utc_offset_seconds,
       to_char(l.timestamp_local,'YYYY-MM-DD"T"HH24:MI:SS')
       || CASE WHEN o.utc_offset_seconds>=0 THEN '+' ELSE '-' END
       || lpad((abs(o.utc_offset_seconds)/3600)::text,2,'0')
       || ':' || lpad(((abs(o.utc_offset_seconds)%3600)/60)::text,2,'0') AS timestamp_local_iso,
       l.timestamp_local::date AS local_date,
       extract(month FROM l.timestamp_local)::smallint AS local_month,
       extract(hour FROM l.timestamp_local)::smallint AS local_hour
FROM clean_weather.hourly h JOIN clean_weather.airport_timezones a USING(airport_iata)
CROSS JOIN LATERAL (SELECT h.timestamp_utc AT TIME ZONE a.timezone_name AS timestamp_local) l
CROSS JOIN LATERAL (SELECT extract(epoch FROM (l.timestamp_local-(h.timestamp_utc AT TIME ZONE 'UTC')))::integer AS utc_offset_seconds) o;

CREATE OR REPLACE VIEW clean_weather.hourly_2025_local AS
SELECT * FROM clean_weather.hourly_local
WHERE local_date>=DATE '2025-01-01' AND local_date<DATE '2026-01-01';
COMMENT ON VIEW clean_weather.hourly_2025_local IS
    'Analysis selection of each airport local-calendar 2025. Uses 26 hours from the UTC boundary supplement and excludes 26 UTC-2025 hours belonging to local 2024. Raw and full clean tables keep every row.';

DO $final_gate$
BEGIN
    IF (SELECT count(*) FROM clean_weather.hourly c JOIN _weather_sources e USING(source_file)) <> (SELECT count(*) FROM _weather_stage) THEN
        RAISE EXCEPTION 'Cleaned row counts do not reconcile with the validated raw snapshot';
    END IF;
    IF EXISTS (
        SELECT a.airport_iata FROM _weather_dimensions a
        LEFT JOIN clean_weather.hourly_2025_local c USING(airport_iata)
        GROUP BY a.airport_iata HAVING count(c.timestamp_utc) <> 8760
    ) THEN
        RAISE EXCEPTION 'Local-calendar 2025 coverage is incomplete or duplicated';
    END IF;
    RAISE NOTICE 'weather-clean: cleaned rows and local-calendar coverage validated';
END;
$final_gate$;

CREATE TABLE IF NOT EXISTS clean_weather.cleaning_runs (
    run_id bigserial PRIMARY KEY,
    executed_at_utc timestamptz NOT NULL DEFAULT now(),
    rules_version text NOT NULL,
    source_documents integer NOT NULL,
    raw_rows bigint NOT NULL,
    clean_rows bigint NOT NULL,
    primary_utc_rows bigint NOT NULL,
    boundary_rows bigint NOT NULL,
    local_2025_rows bigint NOT NULL,
    rows_removed bigint NOT NULL,
    airport_label_normalizations bigint NOT NULL,
    null_measurements bigint NOT NULL,
    source_sha256 jsonb NOT NULL
);
INSERT INTO clean_weather.cleaning_runs
(rules_version,source_documents,raw_rows,clean_rows,primary_utc_rows,boundary_rows,local_2025_rows,rows_removed,airport_label_normalizations,null_measurements,source_sha256)
SELECT 'weather-clean-v1', (SELECT count(*) FROM _weather_sources),
       (SELECT count(*) FROM _weather_stage), count(*),
       count(*) FILTER(WHERE c.scope='primary_2025_utc'),count(*) FILTER(WHERE c.scope='boundary_2026_utc'),
       (SELECT count(*) FROM clean_weather.hourly_2025_local),
       (SELECT count(*) FROM _weather_stage)-count(*),
       (SELECT count(*) FROM raw_weather.hourly h JOIN _weather_sources e USING(source_file) WHERE h.airport_iata IS DISTINCT FROM upper(btrim(h.airport_iata))),
       coalesce(sum(((temperature_2m_c IS NULL)::integer) + ((relative_humidity_2m_pct IS NULL)::integer) + ((dew_point_2m_c IS NULL)::integer) + ((precipitation_mm IS NULL)::integer) + ((rain_mm IS NULL)::integer) + ((snowfall_cm IS NULL)::integer) + ((weather_code IS NULL)::integer) + ((cloud_cover_pct IS NULL)::integer) + ((cloud_cover_low_pct IS NULL)::integer) + ((pressure_msl_hpa IS NULL)::integer) + ((surface_pressure_hpa IS NULL)::integer) + ((wind_speed_10m_ms IS NULL)::integer) + ((wind_direction_10m_deg IS NULL)::integer) + ((wind_gusts_10m_ms IS NULL)::integer)),0),
       (SELECT jsonb_object_agg(d.source_file,d.sha256) FROM raw_weather.documents d JOIN _weather_sources e USING(source_file))
FROM clean_weather.hourly c JOIN _weather_sources e USING(source_file);

COMMIT;

