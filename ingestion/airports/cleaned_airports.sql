--Quality checks on the raw data

SELECT
  COUNT(*) AS total_rows,
  COUNT(*) FILTER (WHERE iso_country = 'US') AS us_rows,
  COUNT(*) FILTER (WHERE iata_code = '') AS missing_iata,
  COUNT(*) FILTER (WHERE type = 'closed') AS closed_airports,
  COUNT(*) - COUNT(DISTINCT id) AS duplicate_ids
FROM raw_airports;


--build clean table
CREATE TABLE airports_clean AS
SELECT
  iata_code,
  ident,
  NULLIF(icao_code, '') AS icao_code,
  name,
  type,
  CAST(latitude_deg AS DOUBLE PRECISION) AS latitude_deg,
  CAST(longitude_deg AS DOUBLE PRECISION) AS longitude_deg,
  CAST(NULLIF(elevation_ft, '') AS INTEGER) AS elevation_ft,
  municipality,
  iso_region,
  scheduled_service = 'yes' AS scheduled_service
FROM raw_airports
WHERE iso_country = 'US'
  AND iata_code <> ''
  AND type IN ('large_airport', 'medium_airport', 'small_airport');


  SELECT COUNT(*) FROM airports_clean;

-- Check for duplicate IATA codes before adding the primary key
SELECT iata_code, COUNT(*)
FROM airports_clean
GROUP BY iata_code
HAVING COUNT(*) > 1;

-- Check the airport type breakdown
SELECT type, COUNT(*) FROM airports_clean GROUP BY type;


-- Add the primary key (fails if duplicates exist)
ALTER TABLE airports_clean ADD PRIMARY KEY (iata_code);


-- Confirm the four airports are present
SELECT iata_code, name, latitude_deg FROM airports_clean
WHERE iata_code IN ('ATL','DEN','ORD','SFO');



