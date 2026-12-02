"""
fetch_flights.py - Download and stage BTS On-Time Performance data (Team 06, 95-815).

Steps
  1. Download the monthly BTS "Reporting Carrier On-Time Performance (1987-present)"
     zip files for the chosen year (default 2025) into data/raw/. Files already on
     disk are not downloaded again. The zips are never modified (they are our raw archive).
  2. Read each zip's CSV and keep the rows where Origin OR Dest is one of the study
     airports (ATL, DEN, ORD, SFO), using the columns listed in COLUMNS. Writes one staging
     CSV per month to data/staging/ and adds a source_file column.
  3. Write data/manifest.csv (per month: zip size, SHA-256, nationwide rows, kept rows).
  4. Generate load_flights.sql with the absolute paths filled in. Run it in pgAdmin's PSQL Tool.

Only the Python standard library is used.  Usage:
    python fetch_flights.py                 # 2025, months 1-12
    python fetch_flights.py --months 1      # just January (quick test)
"""
import argparse
import csv
import hashlib
import io
import sys
import time
import urllib.request
import zipfile
from pathlib import Path

URL = ("https://transtats.bts.gov/PREZIP/"
       "On_Time_Reporting_Carrier_On_Time_Performance_1987_present_{year}_{month}.zip")
STUDY_AIRPORTS = {"ATL", "DEN", "ORD", "SFO"}

# BTS column name -> our raw column name (lower snake case). Order = raw table order.
COLUMNS = {
    "Year": "year", "Quarter": "quarter", "Month": "month", "DayofMonth": "day_of_month",
    "DayOfWeek": "day_of_week", "FlightDate": "flight_date",
    "Reporting_Airline": "reporting_airline", "IATA_CODE_Reporting_Airline": "iata_code_airline",
    "Tail_Number": "tail_number", "Flight_Number_Reporting_Airline": "flight_number",
    "Origin": "origin", "OriginCityName": "origin_city_name", "OriginState": "origin_state",
    "Dest": "dest", "DestCityName": "dest_city_name", "DestState": "dest_state",
    "CRSDepTime": "crs_dep_time", "DepTime": "dep_time", "DepDelay": "dep_delay",
    "DepDelayMinutes": "dep_delay_minutes", "DepDel15": "dep_del15", "DepTimeBlk": "dep_time_blk",
    "TaxiOut": "taxi_out", "WheelsOff": "wheels_off", "WheelsOn": "wheels_on", "TaxiIn": "taxi_in",
    "CRSArrTime": "crs_arr_time", "ArrTime": "arr_time", "ArrDelay": "arr_delay",
    "ArrDelayMinutes": "arr_delay_minutes", "ArrDel15": "arr_del15", "ArrTimeBlk": "arr_time_blk",
    "Cancelled": "cancelled", "CancellationCode": "cancellation_code", "Diverted": "diverted",
    "CRSElapsedTime": "crs_elapsed_time", "ActualElapsedTime": "actual_elapsed_time",
    "AirTime": "air_time", "Flights": "flights", "Distance": "distance",
    "CarrierDelay": "carrier_delay", "WeatherDelay": "weather_delay", "NASDelay": "nas_delay",
    "SecurityDelay": "security_delay", "LateAircraftDelay": "late_aircraft_delay",
}


def parse_months(spec):
    months = set()
    for part in spec.split(","):
        if "-" in part:
            a, b = part.split("-")
            months.update(range(int(a), int(b) + 1))
        else:
            months.add(int(part))
    bad = [m for m in months if not 1 <= m <= 12]
    if bad:
        sys.exit(f"Invalid month(s): {bad}")
    return sorted(months)


def download(url, dest, retries=3):
    """Download url to dest unless it already exists with the server's size."""
    req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (course data pipeline)"})
    for attempt in range(1, retries + 1):
        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                size = int(resp.headers.get("Content-Length", 0))
                if dest.exists() and size and dest.stat().st_size == size:
                    print(f"  already downloaded: {dest.name}")
                    return
                tmp = dest.with_suffix(".part")
                with open(tmp, "wb") as f:
                    while chunk := resp.read(1 << 20):
                        f.write(chunk)
                if size and tmp.stat().st_size != size:
                    raise IOError(f"incomplete download ({tmp.stat().st_size} of {size} bytes)")
                tmp.replace(dest)
                print(f"  downloaded {dest.name} ({dest.stat().st_size / 1e6:.1f} MB)")
                return
        except Exception as e:  # network hiccups are common on transtats
            print(f"  attempt {attempt} failed: {e}")
            if attempt == retries:
                raise
            time.sleep(5 * attempt)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while chunk := f.read(1 << 20):
            h.update(chunk)
    return h.hexdigest()


def stage(zip_path, out_csv):
    """Filter one monthly zip into a staging CSV. Returns (nationwide_rows, kept_rows)."""
    with zipfile.ZipFile(zip_path) as z:
        members = [n for n in z.namelist() if n.lower().endswith(".csv")]
        if len(members) != 1:
            sys.exit(f"STOPPED: {zip_path.name} should hold exactly one CSV file but has {members}")
        raw = z.read(members[0])
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = raw.decode("cp1252")
    reader = csv.DictReader(io.StringIO(text, newline=""))
    missing = [c for c in COLUMNS if c not in (reader.fieldnames or [])]
    if missing:  # BTS changed the columns: stop instead of loading wrong data
        sys.exit(f"STOPPED: {zip_path.name} is missing columns we need: {missing}. BTS may have changed the file layout.")

    total = kept = 0
    with open(out_csv, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(list(COLUMNS.values()) + ["source_file"])
        for row in reader:
            total += 1
            if row["Origin"].strip() in STUDY_AIRPORTS or row["Dest"].strip() in STUDY_AIRPORTS:
                w.writerow([row[c] for c in COLUMNS] + [zip_path.name])
                kept += 1
    return total, kept


def sql_path(p):
    return p.resolve().as_posix().replace("'", "''")


def write_load_sql(script_dir, staged, manifest):
    cols = ",\n    ".join(f"{c} TEXT" for c in list(COLUMNS.values()) + ["source_file"])
    copies = "\n".join(
        f"\\copy raw_flights FROM '{sql_path(p)}' CSV HEADER ENCODING 'UTF8'" for p in staged)
    sql = f"""-- load_flights.sql  (GENERATED by fetch_flights.py - re-run that script to refresh paths)
-- Run in pgAdmin: right-click your database > PSQL Tool, then:  \\i '{sql_path(script_dir / 'load_flights.sql')}'
-- Raw layer: every column TEXT, no constraints, so no source record is rejected at load time.
\\set ON_ERROR_STOP on

DROP TABLE IF EXISTS raw_flights;
CREATE TABLE raw_flights (
    {cols}
);

DROP TABLE IF EXISTS raw_flights_manifest;
CREATE TABLE raw_flights_manifest (
    month INT, zip_file TEXT, zip_bytes BIGINT, sha256 TEXT,
    nationwide_rows BIGINT, kept_rows BIGINT, downloaded_at TEXT
);

{copies}
\\copy raw_flights_manifest FROM '{sql_path(manifest)}' CSV HEADER

-- Critical check: rows in the database must equal rows staged per file. Stops the script if not.
DO $$
DECLARE bad INT;
BEGIN
    SELECT COUNT(*) INTO bad
    FROM raw_flights_manifest m
    LEFT JOIN (SELECT source_file, COUNT(*) AS n FROM raw_flights GROUP BY source_file) r
           ON r.source_file = m.zip_file
    WHERE COALESCE(r.n, 0) <> m.kept_rows;
    IF bad > 0 THEN
        RAISE EXCEPTION 'raw_flights row counts do not match the manifest for % file(s)', bad;
    END IF;
    RAISE NOTICE 'raw_flights loaded OK: % rows', (SELECT COUNT(*) FROM raw_flights);
END $$;

SELECT m.month, m.zip_file, m.nationwide_rows, m.kept_rows, COUNT(r.*) AS loaded_rows
FROM raw_flights_manifest m LEFT JOIN raw_flights r ON r.source_file = m.zip_file
GROUP BY 1, 2, 3, 4 ORDER BY 1;
"""
    out = script_dir / "load_flights.sql"
    out.write_text(sql, encoding="utf-8")
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--year", type=int, default=2025)
    ap.add_argument("--months", default="1-12", help="e.g. 1-12, 1,2,3 or 1")
    ap.add_argument("--data-dir", default=None, help="default: ./data next to this script")
    ap.add_argument("--skip-download", action="store_true", help="use zips already in data/raw")
    args = ap.parse_args()

    script_dir = Path(__file__).resolve().parent
    data = Path(args.data_dir).resolve() if args.data_dir else script_dir / "data"
    raw_dir, stg_dir = data / "raw", data / "staging"
    raw_dir.mkdir(parents=True, exist_ok=True)
    stg_dir.mkdir(parents=True, exist_ok=True)

    manifest_rows, staged = [], []
    for m in parse_months(args.months):
        url = URL.format(year=args.year, month=m)
        zip_path = raw_dir / url.rsplit("/", 1)[1]
        print(f"[{args.year}-{m:02d}]")
        if not args.skip_download:
            download(url, zip_path)
        if not zip_path.exists():
            sys.exit(f"STOPPED: {zip_path} not found. Run without --skip-download to download it.")
        out_csv = stg_dir / f"flights_{args.year}_{m:02d}.csv"
        total, kept = stage(zip_path, out_csv)
        print(f"  {total:,} rows nationwide -> {kept:,} rows touching ATL/DEN/ORD/SFO")
        staged.append(out_csv)
        manifest_rows.append([m, zip_path.name, zip_path.stat().st_size, sha256(zip_path), total, kept,
                              time.strftime("%Y-%m-%d %H:%M", time.localtime(zip_path.stat().st_mtime))])

    manifest = data / "manifest.csv"
    with open(manifest, "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["month", "zip_file", "zip_bytes", "sha256", "nationwide_rows", "kept_rows", "downloaded_at"])
        w.writerows(manifest_rows)

    sql = write_load_sql(script_dir, staged, manifest)
    print(f"\nTotal: {sum(r[4] for r in manifest_rows):,} nationwide rows, "
          f"{sum(r[5] for r in manifest_rows):,} kept.")
    print(f"Manifest: {manifest}\nNext: in pgAdmin PSQL Tool run  \\i '{sql.as_posix()}'")


if __name__ == "__main__":
    main()
