#!/usr/bin/env python3
"""Independently audit exported weather CSVs against the original JSON documents.

Python 3.9+; standard library only. Run from any directory:
    python audit_cleaned_outputs.py
Optionally compare the preserved raw bytes with an earlier acquisition folder:
    python audit_cleaned_outputs.py --original-dir /path/to/Team06_Weather_2025

This does not query or modify PostgreSQL. Decimal comparisons independently
verify source numeric values; Python zoneinfo independently recomputes every
local timestamp exported by PostgreSQL. Only the audit JSON is written.
"""

import argparse
import csv
import hashlib
import json
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from pathlib import Path
from zoneinfo import ZoneInfo


FIELD_MAP = {
    "temperature_2m": "temperature_2m_c",
    "relative_humidity_2m": "relative_humidity_2m_pct",
    "dew_point_2m": "dew_point_2m_c",
    "precipitation": "precipitation_mm",
    "rain": "rain_mm",
    "snowfall": "snowfall_cm",
    "weather_code": "weather_code",
    "cloud_cover": "cloud_cover_pct",
    "cloud_cover_low": "cloud_cover_low_pct",
    "pressure_msl": "pressure_msl_hpa",
    "surface_pressure": "surface_pressure_hpa",
    "wind_speed_10m": "wind_speed_10m_ms",
    "wind_direction_10m": "wind_direction_10m_deg",
    "wind_gusts_10m": "wind_gusts_10m_ms",
}
HEADERS = [
    "airport_iata", "timestamp_utc", *FIELD_MAP.values(), "scope",
    "source_file", "source_row", "timezone_name", "timestamp_local_iso",
    "local_date", "local_month", "local_hour", "utc_offset_seconds",
]
UTC = timezone.utc
AIRPORTS = {"ATL", "DEN", "ORD", "SFO"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def read_csv(path, expected_headers=None):
    with path.open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if expected_headers is not None:
            require(reader.fieldnames == expected_headers, f"Unexpected headers: {path.name}")
        return list(reader)


def hour_range(start, end):
    while start < end:
        yield start
        start += timedelta(hours=1)


def utc_from_csv(text):
    require(text.endswith("Z"), f"UTC timestamp lacks explicit Z: {text}")
    parsed = datetime.fromisoformat(text[:-1] + "+00:00")
    require(text == parsed.strftime("%Y-%m-%dT%H:%M:%SZ"), f"Noncanonical UTC: {text}")
    require(parsed.minute == parsed.second == parsed.microsecond == 0,
            f"Timestamp is not an exact hour: {text}")
    return parsed


def run_audit(root, original, report):
    manifest = json.loads((root / "metadata/acquisition_manifest.json").read_text())
    config = json.loads((root / "config.json").read_text())
    require(set(config["hourly_variables"]) == set(FIELD_MAP), "Unexpected variable set")
    airports = {entry["iata"]: entry for entry in config["airports"]}
    require(set(airports) == AIRPORTS, "Unexpected airport scope")
    zones = {iata: ZoneInfo(entry["timezone"]) for iata, entry in airports.items()}
    sources = manifest["downloads"]
    require(len(sources) == 8, "Expected eight source files")
    require(len({entry["relative_path"] for entry in sources}) == 8, "Duplicate manifest source")

    expected = {}
    raw_hashes = {}
    source_nulls = 0
    source_numeric_cells = 0
    for entry in sources:
        source_file = entry["relative_path"]
        raw_path = root / source_file
        raw_bytes = raw_path.read_bytes()
        raw_hash = hashlib.sha256(raw_bytes).hexdigest()
        require(raw_hash == entry["sha256"], f"SHA-256 mismatch: {source_file}")
        require(len(raw_bytes) == entry["bytes"], f"Byte count mismatch: {source_file}")
        if original is not None:
            require(raw_bytes == (original / source_file).read_bytes(),
                    f"Raw source differs from acquisition: {source_file}")
        raw_hashes[source_file] = raw_hash
        # Decimal preserves the written JSON numeric value, without a binary
        # floating-point conversion shared with PostgreSQL/JavaScript exports.
        payload = json.loads(raw_bytes, parse_float=Decimal)
        require(payload["utc_offset_seconds"] == 0, f"Source is not UTC: {source_file}")
        hourly = payload["hourly"]
        require(len(hourly["time"]) == entry["row_count"], f"Source row count: {source_file}")
        for source_field in FIELD_MAP:
            require(len(hourly[source_field]) == len(hourly["time"]),
                    f"Unequal source arrays: {source_file}/{source_field}")
        for index, source_time in enumerate(hourly["time"]):
            utc = datetime.strptime(source_time, "%Y-%m-%dT%H:%M").replace(tzinfo=UTC)
            key = (entry["airport_iata"], utc)
            require(key not in expected, f"Duplicate original airport/hour: {key}")
            values = {field: hourly[field][index] for field in FIELD_MAP}
            source_nulls += sum(value is None for value in values.values())
            source_numeric_cells += len(values)
            expected[key] = {
                "source_file": source_file, "source_row": str(index + 1),
                "scope": entry["scope"], "values": values,
            }

    expected_utc_keys = {
        (airport, instant) for airport in AIRPORTS
        for instant in hour_range(datetime(2025, 1, 1, tzinfo=UTC), datetime(2026, 1, 2, tzinfo=UTC))
    }
    require(set(expected) == expected_utc_keys, "Raw UTC coverage is incomplete or out of scope")
    require(len(expected) == 35136 and source_numeric_cells == 491904, "Unexpected snapshot size")
    report.update(raw_documents=len(sources), raw_sha256=raw_hashes,
                  original_acquisition_bytes_compared=original is not None,
                  raw_rows=len(expected), source_numeric_cells=source_numeric_cells,
                  source_null_measurements=source_nulls)

    all_path = root / "cleaned/weather_clean_all.csv"
    local_path = root / "cleaned/weather_clean_2025_local.csv"
    all_rows = read_csv(all_path, HEADERS)
    local_rows = read_csv(local_path, HEADERS)
    cleaned = {}
    numeric_comparisons = 0
    clean_nulls = 0
    year_counts = Counter()
    for row in all_rows:
        airport = row["airport_iata"]
        require(airport in AIRPORTS, f"Unknown cleaned airport: {airport}")
        utc = utc_from_csv(row["timestamp_utc"])
        key = (airport, utc)
        require(key not in cleaned, f"Duplicate cleaned airport/hour: {key}")
        require(key in expected, f"Unexpected cleaned airport/hour: {key}")
        source = expected[key]
        for field in ("source_file", "source_row", "scope"):
            require(row[field] == source[field], f"Provenance mismatch {key}: {field}")
        for source_field, clean_field in FIELD_MAP.items():
            raw_value = source["values"][source_field]
            clean_value = None if row[clean_field] == "" else Decimal(row[clean_field])
            expected_value = None if raw_value is None else Decimal(str(raw_value))
            clean_nulls += clean_value is None
            require(clean_value == expected_value, f"Numeric mismatch {key}/{source_field}: {raw_value} -> {row[clean_field]}")
            if clean_value is not None:
                require(clean_value.is_finite(), f"Nonfinite numeric value: {key}/{source_field}")
            numeric_comparisons += 1

        local = utc.astimezone(zones[airport])
        require(row["timezone_name"] == airports[airport]["timezone"], f"Timezone mapping: {key}")
        require(row["timestamp_local_iso"] == local.isoformat(timespec="seconds"), f"Local ISO/offset mismatch: {key}")
        require(row["local_date"] == local.date().isoformat(), f"Local date mismatch: {key}")
        require(int(row["local_month"]) == local.month, f"Local month mismatch: {key}")
        require(int(row["local_hour"]) == local.hour, f"Local hour mismatch: {key}")
        require(int(row["utc_offset_seconds"]) == int(local.utcoffset().total_seconds()), f"UTC offset mismatch: {key}")
        year_counts[(airport, row["scope"], local.year)] += 1
        cleaned[key] = row
    require(set(cleaned) == expected_utc_keys, "Cleaned UTC keys do not match all source hours")
    require(len(all_rows) == 35136, "Full clean row count is not 35136")
    require(numeric_comparisons == source_numeric_cells, "Not all source values were compared")
    require(clean_nulls == source_nulls, "Missing-value count changed")

    local_keys = set()
    local_counts = Counter()
    boundary_counts = Counter()
    repeated_clock = defaultdict(list)
    for row in local_rows:
        airport = row["airport_iata"]
        utc = utc_from_csv(row["timestamp_utc"])
        key = (airport, utc)
        require(key not in local_keys, f"Duplicate local-view key: {key}")
        require(key in cleaned and row == cleaned[key], f"Local CSV changed a full-clean row: {key}")
        local = utc.astimezone(zones[airport])
        require(local.year == 2025, f"Outside local calendar 2025: {key}")
        local_keys.add(key)
        local_counts[airport] += 1
        boundary_counts[airport] += row["scope"] == "boundary_2026_utc"
        repeated_clock[(airport, local.replace(tzinfo=None))].append(row)
    expected_local_keys = {
        (airport, utc) for airport, tz in zones.items()
        for utc in hour_range(datetime(2025, 1, 1, tzinfo=tz).astimezone(UTC),
                              datetime(2026, 1, 1, tzinfo=tz).astimezone(UTC))
    }
    require(local_keys == expected_local_keys, "Local-year coverage differs from independent UTC boundaries")
    require(len(local_rows) == 35040, "Local 2025 row count is not 35040")
    require(dict(local_counts) == {airport: 8760 for airport in AIRPORTS}, "An airport lacks 8760 local-year hours")
    require(dict(boundary_counts) == {"ATL": 5, "DEN": 7, "ORD": 6, "SFO": 8}, "Boundary supplement selection differs")
    early_core_excluded = sum(count for (airport, scope, year), count in year_counts.items()
                              if scope == "primary_2025_utc" and year == 2024)
    require(early_core_excluded == 26, "Expected 26 early core hours belonging to local 2024")

    dst_examples = []
    for (airport, wall_clock), rows in sorted(repeated_clock.items()):
        if len(rows) <= 1:
            continue
        require(len(rows) == 2, f"Unexpected repeated local-hour multiplicity: {airport}/{wall_clock}")
        require(len({r["timestamp_utc"] for r in rows}) == 2, "DST UTC instants collapsed")
        require(len({r["utc_offset_seconds"] for r in rows}) == 2, "DST offsets collapsed")
        require(len({r["timestamp_local_iso"] for r in rows}) == 2, "Offset-bearing local ISO keys collapsed")
        dst_examples.append({"airport_iata": airport, "wall_clock_hour": wall_clock.isoformat(),
                             "utc_instants": [r["timestamp_utc"] for r in rows],
                             "local_times_with_offsets": [r["timestamp_local_iso"] for r in rows]})
    require(len(dst_examples) == 4, "Expected one preserved autumn DST repeated hour per airport")

    dimension_rows = read_csv(root / "cleaned/airport_timezones.csv")
    require(len(dimension_rows) == 4, "Unexpected airport dimension count")
    require({row["airport_iata"] for row in dimension_rows} == AIRPORTS, "Airport dimension keys differ")
    for row in dimension_rows:
        entry = airports[row["airport_iata"]]
        require(row["timezone_name"] == entry["timezone"], "Airport dimension timezone differs")
        require(Decimal(row["latitude_deg"]) == Decimal(str(entry["latitude"])), "Airport latitude changed")
        require(Decimal(row["longitude_deg"]) == Decimal(str(entry["longitude"])), "Airport longitude changed")

    report.update(
        audit_passed=True, cleaned_all_rows=len(all_rows), cleaned_local_2025_rows=len(local_rows),
        numeric_values_compared=numeric_comparisons, numeric_value_mismatches=0,
        cleaned_null_measurements=clean_nulls, source_rows_removed=0,
        duplicate_utc_keys=0, missing_utc_hours=0, missing_local_2025_hours=0,
        timezone_rows_independently_checked=len(all_rows), timezone_mismatches=0,
        local_2025_hours_by_airport=dict(sorted(local_counts.items())),
        boundary_hours_used_by_airport=dict(sorted(boundary_counts.items())),
        boundary_hours_used_total=sum(boundary_counts.values()),
        early_primary_hours_in_local_2024_excluded_from_view=early_core_excluded,
        full_clean_rows_not_in_local_2025_view=len(all_rows)-len(local_rows),
        repeated_dst_hours_preserved=dst_examples,
        local_year_counts=[{"airport_iata": a, "scope": s, "local_year": y, "rows": count}
                           for (a, s, y), count in sorted(year_counts.items())],
        output_sha256={"cleaned/weather_clean_all.csv": digest(all_path),
                       "cleaned/weather_clean_2025_local.csv": digest(local_path)},
        method="Raw JSON and CSV numerics compared using Python Decimal; every UTC-to-local conversion independently recomputed using Python zoneinfo. No database connection used.",
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=Path(__file__).resolve().parent)
    parser.add_argument("--original-dir", type=Path, help="Optional original acquisition folder for byte-for-byte raw comparison")
    args = parser.parse_args()
    root = args.data_dir.resolve()
    report = {"audit_version": "weather-independent-audit-v1", "audit_passed": False,
              "executed_at_utc": datetime.now(UTC).isoformat()}
    try:
        run_audit(root, args.original_dir.resolve() if args.original_dir else None, report)
    except Exception as error:
        report["error"] = f"{type(error).__name__}: {error}"
    destination = root / "quality/independent_audit.json"
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps(report, indent=2, ensure_ascii=False))
    return 0 if report["audit_passed"] else 1


if __name__ == "__main__":
    sys.exit(main())

