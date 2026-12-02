-- Month is based on the BTS-reported flight_date.

WITH airports (airport) AS (
    VALUES ('ATL'), ('DEN'), ('ORD'), ('SFO')
),

monthly AS (
    SELECT
        e.airport,
        EXTRACT(
            MONTH FROM f.flight_date
        )::integer AS month_no,

        COUNT(*) FILTER (
            WHERE e.direction = 'departure'
        ) AS departures,

        COUNT(*) FILTER (
            WHERE e.direction = 'arrival'
        ) AS arrivals

    FROM public.flights_merged_corrected AS f

    CROSS JOIN LATERAL (
        VALUES
            (
                f.origin,
                'departure',
                f.is_study_departure
            ),
            (
                f.dest,
                'arrival',
                f.is_study_arrival
            )
    ) AS e(airport, direction, in_study)

    WHERE e.in_study IS TRUE
      AND f.flight_date >= DATE '2025-01-01'
      AND f.flight_date < DATE '2026-01-01'

    GROUP BY
        e.airport,
        EXTRACT(MONTH FROM f.flight_date)::integer
)

SELECT
    a.airport,

    COALESCE(
        SUM(m.departures), 0
    ) AS departures,

    COALESCE(
        SUM(m.arrivals), 0
    ) AS arrivals,

    COUNT(m.month_no) FILTER (
        WHERE m.departures > 0
    ) AS months_with_departures,

    COUNT(m.month_no) FILTER (
        WHERE m.arrivals > 0
    ) AS months_with_arrivals,

    CASE
        WHEN COUNT(m.month_no) FILTER (
            WHERE m.departures > 0
        ) = 12

        AND COUNT(m.month_no) FILTER (
            WHERE m.arrivals > 0
        ) = 12

        THEN 'PASS'
        ELSE 'REVIEW'
    END AS status

FROM airports AS a
LEFT JOIN monthly AS m
    ON m.airport = a.airport

GROUP BY a.airport
ORDER BY a.airport;
