-- flights_helpers.sql - small parsing functions shared by quality_checks_flights.sql and clean_flights.sql.
-- Each returns NULL instead of raising an error when the raw text is not valid.

-- TRUE when the raw value is NULL, empty or only spaces
CREATE OR REPLACE FUNCTION fl_blank(t TEXT) RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE AS $$
    SELECT COALESCE(btrim(t), '') = ''
$$;

-- '12.00', '-3', ' 7 ' -> numeric; anything else -> NULL
CREATE OR REPLACE FUNCTION fl_num(t TEXT) RETURNS NUMERIC
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE WHEN btrim(t) ~ '^-?[0-9]+(\.[0-9]+)?$' THEN btrim(t)::NUMERIC END
$$;

-- '1.00' / '0.00' -> TRUE / FALSE; anything else -> NULL
CREATE OR REPLACE FUNCTION fl_flag(t TEXT) RETURNS BOOLEAN
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE fl_num(t) WHEN 1 THEN TRUE WHEN 0 THEN FALSE END
$$;

-- BTS clock times are local hhmm ('0600', '600', '2400' = midnight at the end of the day).
-- Returns the normalised 4-character string, or NULL if not a valid time.
CREATE OR REPLACE FUNCTION fl_hhmm(t TEXT) RETURNS CHAR(4)
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE
        WHEN btrim(t) ~ '^[0-9]{1,4}(\.0+)?$'
         AND substr(lpad(split_part(btrim(t), '.', 1), 4, '0'), 1, 2)::INT BETWEEN 0 AND 24
         AND substr(lpad(split_part(btrim(t), '.', 1), 4, '0'), 3, 2)::INT BETWEEN 0 AND 59
         AND NOT (substr(lpad(split_part(btrim(t), '.', 1), 4, '0'), 1, 2) = '24'
                  AND substr(lpad(split_part(btrim(t), '.', 1), 4, '0'), 3, 2) <> '00')
        THEN lpad(split_part(btrim(t), '.', 1), 4, '0')::CHAR(4)
    END
$$;

-- hhmm -> interval since local midnight ('2400' -> 24 hours, i.e. 00:00 the next day)
CREATE OR REPLACE FUNCTION fl_hhmm_interval(t TEXT) RETURNS INTERVAL
LANGUAGE sql IMMUTABLE AS $$
    SELECT make_interval(hours => substr(fl_hhmm(t), 1, 2)::INT,
                         mins  => substr(fl_hhmm(t), 3, 2)::INT)
$$;

-- 'YYYY-MM-DD' (BTS FlightDate; newer files may add ' 12:00:00 AM') -> DATE, or NULL
CREATE OR REPLACE FUNCTION fl_date(t TEXT) RETURNS DATE
LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF btrim(t) ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}' THEN
        RETURN substr(btrim(t), 1, 10)::DATE;
    ELSIF btrim(t) ~ '^[0-9]{1,2}/[0-9]{1,2}/[0-9]{4}' THEN
        RETURN to_date(split_part(btrim(t), ' ', 1), 'MM/DD/YYYY');
    END IF;
    RETURN NULL;
EXCEPTION WHEN others THEN
    RETURN NULL;   -- e.g. 2025-02-30
END $$;

-- Study airports and their IANA time zones (used for UTC conversion / weather join)
CREATE OR REPLACE FUNCTION fl_study_tz(code TEXT) RETURNS TEXT
LANGUAGE sql IMMUTABLE AS $$
    SELECT CASE btrim(code)
        WHEN 'ATL' THEN 'America/New_York'
        WHEN 'ORD' THEN 'America/Chicago'
        WHEN 'DEN' THEN 'America/Denver'
        WHEN 'SFO' THEN 'America/Los_Angeles'
    END
$$;

