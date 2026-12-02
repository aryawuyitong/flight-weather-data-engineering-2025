-- 11_validate_weather.sql
-- Verify AWS weather coverage, measurement quality,
-- and consistency with the raw hourly records.

WITH airports (airport_iata, timezone_name) AS (
    VALUES
        ('ATL', 'America/New_York'),
        ('DEN', 'America/Denver'),
        ('ORD', 'America/Chicago'),
        ('SFO', 'America/Los_Angeles')
),

checked AS (
    SELECT
        c.airport_iata,
        c.timestamp_utc,

        (
            r.source_file IS NULL
            OR r.airport_iata IS DISTINCT FROM c.airport_iata
            OR (
                r.source_time_text::timestamp
                    AT TIME ZONE 'UTC'
            ) IS DISTINCT FROM c.timestamp_utc
        )::integer AS raw_link_issue,

        q.*

    FROM clean_weather.hourly AS c

    LEFT JOIN raw_weather.hourly AS r
        ON r.source_file = c.source_file
       AND r.source_row = c.source_row

    CROSS JOIN LATERAL (
        SELECT
            COUNT(*) AS checked_cells,

            COUNT(*) FILTER (
                WHERE v.clean_value IS NULL
            ) AS null_cells,

            COUNT(*) FILTER (
                WHERE v.clean_value::text IN (
                    'NaN', 'Infinity', '-Infinity'
                )
            ) AS nonfinite_cells,

            COUNT(*) FILTER (
                WHERE v.clean_value IS NOT NULL
                  AND v.clean_value::text NOT IN (
                      'NaN', 'Infinity', '-Infinity'
                  )
                  AND (
                      (
                          v.rule = 'percent'
                          AND (
                              v.clean_value < 0
                              OR v.clean_value > 100
                          )
                      )
                      OR (
                          v.rule = 'nonnegative'
                          AND v.clean_value < 0
                      )
                      OR (
                          v.rule = 'positive'
                          AND v.clean_value <= 0
                      )
                      OR (
                          v.rule = 'direction'
                          AND (
                              v.clean_value < 0
                              OR v.clean_value > 360
                          )
                      )
                      OR (
                          v.rule = 'weather_code'
                          AND v.clean_value NOT IN (
                              0, 1, 2, 3,
                              45, 48,
                              51, 53, 55, 56, 57,
                              61, 63, 65, 66, 67,
                              71, 73, 75, 77,
                              80, 81, 82, 85, 86,
                              95, 96, 99
                          )
                      )
                  )
            ) AS domain_violation_cells,

            COUNT(*) FILTER (
                WHERE (
                    r.payload ->> v.raw_name
                )::double precision
                    IS DISTINCT FROM v.clean_value
            ) AS raw_value_mismatches

        FROM (
            VALUES
                ('temperature_2m',
                    c.temperature_2m_c, 'finite'),

                ('relative_humidity_2m',
                    c.relative_humidity_2m_pct, 'percent'),

                ('dew_point_2m',
                    c.dew_point_2m_c, 'finite'),

                ('precipitation',
                    c.precipitation_mm, 'nonnegative'),

                ('rain',
                    c.rain_mm, 'nonnegative'),

                ('snowfall',
                    c.snowfall_cm, 'nonnegative'),

                ('weather_code',
                    c.weather_code::double precision,
                    'weather_code'),

                ('cloud_cover',
                    c.cloud_cover_pct, 'percent'),

                ('cloud_cover_low',
                    c.cloud_cover_low_pct, 'percent'),

                ('pressure_msl',
                    c.pressure_msl_hpa, 'positive'),

                ('surface_pressure',
                    c.surface_pressure_hpa, 'positive'),

                ('wind_speed_10m',
                    c.wind_speed_10m_ms, 'nonnegative'),

                ('wind_direction_10m',
                    c.wind_direction_10m_deg, 'direction'),

                ('wind_gusts_10m',
                    c.wind_gusts_10m_ms, 'nonnegative')

        ) AS v(raw_name, clean_value, rule)
    ) AS q
),

full_stats AS (
    SELECT
        airport_iata,
        COUNT(*) AS full_rows,
        COUNT(DISTINCT timestamp_utc) AS unique_utc_hours,
        SUM(checked_cells) AS checked_cells,
        SUM(null_cells) AS null_cells,

        SUM(
            nonfinite_cells + domain_violation_cells
        ) AS invalid_cells,

        SUM(raw_link_issue) AS raw_link_issues,
        SUM(raw_value_mismatches) AS raw_value_mismatches

    FROM checked
    GROUP BY airport_iata
),

local_stats AS (
    SELECT
        airport_iata,
        COUNT(*) AS local_2025_rows,
        COUNT(DISTINCT timestamp_utc) AS unique_local_year_hours

    FROM clean_weather.hourly_2025_local
    GROUP BY airport_iata
),

full_gaps AS (
    SELECT
        a.airport_iata,

        COUNT(*) FILTER (
            WHERE h.timestamp_utc IS NULL
        ) AS missing_full_hours

    FROM airports AS a

    CROSS JOIN generate_series(
        TIMESTAMPTZ '2025-01-01 00:00:00+00',
        TIMESTAMPTZ '2026-01-01 23:00:00+00',
        INTERVAL '1 hour'
    ) AS g(timestamp_utc)

    LEFT JOIN clean_weather.hourly AS h
        ON h.airport_iata = a.airport_iata
       AND h.timestamp_utc = g.timestamp_utc

    GROUP BY a.airport_iata
),

local_gaps AS (
    SELECT
        a.airport_iata,

        COUNT(*) FILTER (
            WHERE h.timestamp_utc IS NULL
        ) AS missing_local_hours

    FROM airports AS a

    CROSS JOIN LATERAL generate_series(
        TIMESTAMP '2025-01-01 00:00:00'
            AT TIME ZONE a.timezone_name,

        (
            TIMESTAMP '2026-01-01 00:00:00'
                AT TIME ZONE a.timezone_name
        ) - INTERVAL '1 hour',

        INTERVAL '1 hour'
    ) AS g(timestamp_utc)

    LEFT JOIN clean_weather.hourly_2025_local AS h
        ON h.airport_iata = a.airport_iata
       AND h.timestamp_utc = g.timestamp_utc

    GROUP BY a.airport_iata
),

unexpected_airports AS (
    SELECT COUNT(*) AS unexpected_rows
    FROM clean_weather.hourly AS h
    WHERE NOT EXISTS (
        SELECT 1
        FROM airports AS a
        WHERE a.airport_iata = h.airport_iata
    )
),

summary AS (
    SELECT
        a.airport_iata,
        COALESCE(f.full_rows, 0) AS full_rows,
        COALESCE(f.unique_utc_hours, 0) AS unique_utc_hours,

        COALESCE(l.local_2025_rows, 0) AS local_2025_rows,
        COALESCE(
            l.unique_local_year_hours, 0
        ) AS unique_local_year_hours,

        COALESCE(f.checked_cells, 0) AS checked_cells,
        g.missing_full_hours,
        lg.missing_local_hours,

        COALESCE(f.null_cells, 0) AS null_cells,
        COALESCE(f.invalid_cells, 0) AS invalid_cells,
        COALESCE(f.raw_link_issues, 0) AS raw_link_issues,

        COALESCE(
            f.raw_value_mismatches, 0
        ) AS raw_value_mismatches,

        u.unexpected_rows

    FROM airports AS a
    LEFT JOIN full_stats AS f USING (airport_iata)
    LEFT JOIN local_stats AS l USING (airport_iata)
    JOIN full_gaps AS g USING (airport_iata)
    JOIN local_gaps AS lg USING (airport_iata)
    CROSS JOIN unexpected_airports AS u
)

SELECT
    airport_iata,
    full_rows,
    local_2025_rows,
    checked_cells,
    missing_full_hours,
    missing_local_hours,
    null_cells,
    invalid_cells,
    raw_link_issues,
    raw_value_mismatches,

    CASE
        WHEN full_rows = 8784
         AND unique_utc_hours = 8784
         AND local_2025_rows = 8760
         AND unique_local_year_hours = 8760
         AND checked_cells = 122976
         AND missing_full_hours = 0
         AND missing_local_hours = 0
         AND null_cells = 0
         AND invalid_cells = 0
         AND raw_link_issues = 0
         AND raw_value_mismatches = 0
         AND unexpected_rows = 0
            THEN 'PASS'
        ELSE 'REVIEW'
    END AS status

FROM summary
ORDER BY airport_iata;
