-- Raw storage only: no source-weather values are imputed, dropped, or coerced.
-- Execute through load_weather.py, which loads each file in its own transaction.
CREATE SCHEMA IF NOT EXISTS raw_weather;

CREATE TABLE IF NOT EXISTS raw_weather.documents (
    source_file text PRIMARY KEY,
    airport_iata text NOT NULL,
    scope text NOT NULL,
    sha256 text NOT NULL,
    byte_count bigint NOT NULL,
    row_count bigint NOT NULL,
    request_metadata jsonb NOT NULL,
    raw_text text NOT NULL,
    payload jsonb NOT NULL,
    ingested_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS raw_weather.hourly (
    source_file text NOT NULL REFERENCES raw_weather.documents(source_file),
    source_row bigint NOT NULL,
    airport_iata text NOT NULL,
    source_time_text text,
    payload jsonb NOT NULL,
    PRIMARY KEY (source_file, source_row)
);

CREATE INDEX IF NOT EXISTS weather_hourly_airport_time_idx
    ON raw_weather.hourly (airport_iata, source_time_text);

COMMENT ON TABLE raw_weather.documents IS
    'Complete downloaded JSON responses plus original UTF-8 text and acquisition metadata; files remain on disk.';
COMMENT ON TABLE raw_weather.hourly IS
    'Lossless flattening of hourly arrays; source rows, nulls, and duplicate timestamps are retained.';

