-- Inspect airport-reference gaps without removing flights.

WITH unmatched AS (
    SELECT
        f.flight_id,
        e.airport,
        e.study_endpoint

    FROM public.flights_merged_corrected AS f

    CROSS JOIN LATERAL (
        VALUES
            (
                f.origin,
                f.origin_airport_matched,
                f.is_study_departure
            ),
            (
                f.dest,
                f.dest_airport_matched,
                f.is_study_arrival
            )
    ) AS e(airport, matched, study_endpoint)

    WHERE e.matched IS NOT TRUE
),

affected AS (
    SELECT
        airport,
        COUNT(DISTINCT flight_id) AS affected_flights,

        COUNT(*) FILTER (
            WHERE study_endpoint
        ) AS missing_study_endpoints

    FROM unmatched
    GROUP BY airport
),

raw_reference AS (
    SELECT
        UPPER(BTRIM(r.iata_code)) AS airport,
        COUNT(*) AS raw_reference_rows,

        STRING_AGG(
            DISTINCT NULLIF(BTRIM(r.iso_country), ''),
            ', '
        ) AS raw_countries,

        STRING_AGG(
            DISTINCT NULLIF(BTRIM(r.type), ''),
            ', '
        ) AS raw_airport_types,

        STRING_AGG(
            DISTINCT NULLIF(BTRIM(r.name), ''),
            ' | '
        ) AS raw_airport_names

    FROM public.raw_airports AS r

    WHERE UPPER(BTRIM(r.iata_code)) IN (
        SELECT airport
        FROM affected
    )

    GROUP BY UPPER(BTRIM(r.iata_code))
)

SELECT
    a.airport AS airport_code,
    a.affected_flights,
    a.missing_study_endpoints,

    COALESCE(
        r.raw_reference_rows, 0
    ) AS raw_reference_rows,

    r.raw_countries,
    r.raw_airport_types,
    r.raw_airport_names,

    (
        SELECT COUNT(DISTINCT flight_id)
        FROM unmatched
    ) AS total_affected_flights

FROM affected AS a
LEFT JOIN raw_reference AS r
    ON r.airport = a.airport

ORDER BY
    a.affected_flights DESC,
    a.airport;
