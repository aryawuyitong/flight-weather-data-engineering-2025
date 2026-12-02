#!/usr/bin/env python3
"""Download real Open-Meteo JSON, preserve response bytes, flatten and validate.

Python 3.9+ standard library only. No external packages or API key required.
Existing files are reused only when their request parameters and SHA-256 agree
with their individual acquisition receipts. Raw files are never silently replaced.
"""
from __future__ import annotations

import argparse
import collections
import csv
import hashlib
import json
import math
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime, timedelta, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parent
UTC = timezone.utc


def now_utc():
    return datetime.now(UTC).isoformat(timespec="seconds")


def save_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2, allow_nan=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def configuration():
    return json.loads((ROOT / "config.json").read_text(encoding="utf-8"))


def make_jobs(cfg):
    for airport in cfg["airports"]:
        for scope, first, last, suffix in [
            ("primary_2025_utc", cfg["start_date"], cfg["end_date"], "2025"),
            ("boundary_2026_utc", cfg["boundary_date"], cfg["boundary_date"], "boundary_2026-01-01"),
        ]:
            params = {
                "latitude": airport["latitude"], "longitude": airport["longitude"],
                "start_date": first, "end_date": last,
                "hourly": ",".join(cfg["hourly_variables"]), "models": cfg["model"],
                **{key: cfg[key] for key in ["timezone", "timeformat", "temperature_unit", "wind_speed_unit", "precipitation_unit", "cell_selection"]},
            }
            yield {
                "airport_iata": airport["iata"], "scope": scope,
                "relative_path": f"raw_json/{airport['iata']}_{suffix}.json",
                "request_params": params,
                "request_url": cfg["endpoint"] + "?" + urllib.parse.urlencode(params),
                "model": cfg["model"],
            }


def expected_times(params):
    first = datetime.fromisoformat(params["start_date"])
    end_exclusive = datetime.fromisoformat(params["end_date"]) + timedelta(days=1)
    return [(first + timedelta(hours=i)).strftime("%Y-%m-%dT%H:%M") for i in range(int((end_exclusive - first).total_seconds() // 3600))]


def validate_payload(payload, job, variables):
    if not isinstance(payload, dict) or payload.get("error"):
        raise ValueError(f"Invalid API response for {job['relative_path']}: {str(payload)[:300]}")
    if payload.get("utc_offset_seconds") != 0:
        raise ValueError("The API response does not use UTC")
    hourly = payload.get("hourly", {})
    timestamps = hourly.get("time", [])
    if not timestamps:
        raise ValueError("The response has no hourly timestamps")
    for variable in variables:
        if variable not in hourly or not isinstance(hourly[variable], list) or len(hourly[variable]) != len(timestamps):
            raise ValueError(f"Missing or misaligned array: {variable}")
        if variable not in payload.get("hourly_units", {}):
            raise ValueError(f"Unit metadata missing: {variable}")
    return hourly


def fetch_one(job, variables, offline):
    path = ROOT / job["relative_path"]
    receipt_path = ROOT / "metadata" / "receipts" / (path.stem + ".json")
    if path.exists():
        if not receipt_path.exists():
            raise RuntimeError(f"Existing source lacks a provenance receipt: {path}")
        receipt = json.loads(receipt_path.read_text(encoding="utf-8"))
        raw = path.read_bytes()
        if receipt["sha256"] != hashlib.sha256(raw).hexdigest() or receipt["request_params"] != job["request_params"]:
            raise RuntimeError(f"Existing file or request changed; refusing to overwrite: {path}")
        validate_payload(json.loads(raw), job, variables)
        print(f"VERIFIED EXISTING {path.name}: {receipt['row_count']:,} hours", flush=True)
        return receipt
    if offline:
        raise FileNotFoundError(f"Missing source in offline mode: {path}")
    for attempt in range(3):
        try:
            request = urllib.request.Request(job["request_url"], headers={"User-Agent": "CMU-95-815-Team06-weather-acquisition/2.0", "Accept": "application/json"})
            with urllib.request.urlopen(request, timeout=45) as response:
                raw = response.read()
                status = response.status
                headers = {key: response.headers[key] for key in ["Content-Type", "Date", "ETag", "Last-Modified"] if key in response.headers}
            break
        except (urllib.error.URLError, TimeoutError) as error:
            if isinstance(error, urllib.error.HTTPError) and error.code not in (429, 500, 502, 503, 504):
                detail = error.read(1000).decode("utf-8", errors="replace")
                raise RuntimeError(f"HTTP {error.code}: {detail}") from error
            if attempt == 2:
                raise
            time.sleep(2 ** (attempt + 1))
    payload = json.loads(raw)
    hourly = validate_payload(payload, job, variables)
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".json.part")
    temporary.write_bytes(raw)
    temporary.replace(path)
    receipt = {
        **job, "fetched_at_utc": now_utc(), "http_status": status,
        "response_headers": headers, "bytes": len(raw),
        "sha256": hashlib.sha256(raw).hexdigest(), "row_count": len(hourly["time"]),
        "first_timestamp_utc": hourly["time"][0] + ":00Z",
        "last_timestamp_utc": hourly["time"][-1] + ":00Z",
        "response_latitude": payload["latitude"], "response_longitude": payload["longitude"],
        "response_elevation_m": payload.get("elevation"),
        "response_timezone": payload.get("timezone"),
        "utc_offset_seconds": payload["utc_offset_seconds"], "hourly_units": payload["hourly_units"],
    }
    save_json(receipt_path, receipt)
    print(f"DOWNLOADED {path.name}: {receipt['row_count']:,} hours, {len(raw):,} bytes", flush=True)
    return receipt


def range_flags(variable, values):
    checks = {
        "relative_humidity_2m": lambda x: 0 <= x <= 100,
        "cloud_cover": lambda x: 0 <= x <= 100,
        "cloud_cover_low": lambda x: 0 <= x <= 100,
        "precipitation": lambda x: x >= 0,
        "rain": lambda x: x >= 0,
        "snowfall": lambda x: x >= 0,
        "wind_speed_10m": lambda x: x >= 0,
        "wind_gusts_10m": lambda x: x >= 0,
        "wind_direction_10m": lambda x: 0 <= x <= 360,
        "pressure_msl": lambda x: x > 0,
        "surface_pressure": lambda x: x > 0,
        "temperature_2m": lambda x: -90 <= x <= 60,
        "dew_point_2m": lambda x: -100 <= x <= 60,
        "weather_code": lambda x: x in {0, 1, 2, 3, 45, 48, 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 71, 73, 75, 77, 80, 81, 82, 85, 86, 95, 96, 99},
    }
    return sum(1 for x in values if x is not None and (not isinstance(x, (int, float)) or isinstance(x, bool) or not math.isfinite(x) or not checks[variable](x)))


def write_csv(path, rows, fields):
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fields)
        writer.writeheader()
        writer.writerows(rows)


def flatten_and_check(cfg, receipts):
    variables = cfg["hourly_variables"]
    data_rows = {"primary_2025_utc": [], "boundary_2026_utc": []}
    checks = []
    units_reference = None
    for receipt in receipts:
        raw = (ROOT / receipt["relative_path"]).read_bytes()
        if hashlib.sha256(raw).hexdigest() != receipt["sha256"]:
            raise RuntimeError("Source checksum failed during flattening")
        payload = json.loads(raw)
        hourly = validate_payload(payload, receipt, variables)
        units = payload["hourly_units"]
        if units_reference is None:
            units_reference = units
        if units_reference != units:
            raise ValueError("Variable units are inconsistent between source files")
        actual = hourly["time"]
        expected = expected_times(receipt["request_params"])
        missing = sorted(set(expected) - set(actual))
        extra = sorted(set(actual) - set(expected))
        duplicates = len(actual) - len(set(actual))
        nulls = {v: sum(value is None for value in hourly[v]) for v in variables}
        flags = {v: range_flags(v, hourly[v]) for v in variables}
        stats = {v: {"min": min((x for x in hourly[v] if isinstance(x, (float, int))), default=None), "max": max((x for x in hourly[v] if isinstance(x, (float, int))), default=None)} for v in variables}
        check = {
            "airport_iata": receipt["airport_iata"], "scope": receipt["scope"], "source_file": receipt["relative_path"],
            "expected_rows": len(expected), "actual_rows": len(actual),
            "first_timestamp_utc": receipt["first_timestamp_utc"], "last_timestamp_utc": receipt["last_timestamp_utc"],
            "missing_hours": len(missing), "duplicate_hours": duplicates, "unexpected_hours": len(extra),
            "timestamps_in_expected_order": actual == expected, "null_measurements": sum(nulls.values()),
            "nulls_by_variable": nulls, "range_flags_by_variable": flags,
            "range_flag_count": sum(flags.values()), "statistics_by_variable": stats,
            "missing_hour_examples": missing[:10], "unexpected_hour_examples": extra[:10],
        }
        check["checks_passed"] = not (missing or extra or duplicates or sum(nulls.values()) or sum(flags.values())) and actual == expected
        checks.append(check)
        for index, timestamp in enumerate(actual):
            # Explicit Z is valid only because utc_offset_seconds was checked above.
            # Numeric values are not rounded, imputed, deduplicated or filtered.
            data_rows[receipt["scope"]].append({
                "airport_iata": receipt["airport_iata"], "timestamp_utc": timestamp + ":00Z",
                **{v: hourly[v][index] for v in variables},
                "source_file": receipt["relative_path"], "source_row": index + 1,
            })
    fields = ["airport_iata", "timestamp_utc", *variables, "source_file", "source_row"]
    primary = data_rows["primary_2025_utc"]
    boundary = data_rows["boundary_2026_utc"]
    write_csv(ROOT / "tables/weather_hourly_2025_utc.csv", primary, fields)
    write_csv(ROOT / "tables/weather_hourly_boundary_2026_01_01.csv", boundary, fields)
    summary_fields = ["airport_iata", "scope", "expected_rows", "actual_rows", "missing_hours", "duplicate_hours", "unexpected_hours", "null_measurements", "range_flag_count", "checks_passed"]
    write_csv(ROOT / "quality/quality_summary.csv", [{k: c[k] for k in summary_fields} for c in checks], summary_fields)
    by_airport = collections.defaultdict(list)
    for row in primary + boundary:
        by_airport[row["airport_iata"]].append(row)
    local_checks = []
    for airport in cfg["airports"]:
        tz = ZoneInfo(airport["timezone"])
        times = [datetime.fromisoformat(row["timestamp_utc"].replace("Z", "+00:00")) for row in by_airport[airport["iata"]]]
        times_2025_local = [t for t in times if t.astimezone(tz).year == 2025]
        expected_start = datetime(2025, 1, 1, tzinfo=tz).astimezone(UTC)
        expected_end = datetime(2026, 1, 1, tzinfo=tz).astimezone(UTC)
        required = {expected_start + timedelta(hours=h) for h in range(int((expected_end - expected_start).total_seconds() // 3600))}
        local_checks.append({"airport_iata": airport["iata"], "timezone": airport["timezone"], "expected_local_year_hours": len(required), "covered_hours": len(set(times_2025_local) & required), "missing_local_year_hours": len(required - set(times)), "utc_start": expected_start.isoformat(), "utc_end_exclusive": expected_end.isoformat()})
    report = {
        "generated_at_utc": now_utc(), "primary_2025_rows": len(primary), "boundary_rows": len(boundary),
        "total_source_rows": len(primary) + len(boundary), "source_json_files": len(receipts),
        "measured_variables": len(variables), "units": units_reference,
        "all_checks_passed": all(c["checks_passed"] for c in checks) and all(c["missing_local_year_hours"] == 0 for c in local_checks),
        "files": checks, "local_calendar_year_coverage_with_buffer": local_checks,
        "transformations": ["Flattened aligned hourly arrays without filtering or changing numeric values", "Added airport_iata, UTC Z suffix, source_file and 1-based source_row"],
        "cleaning_performed": False,
        "postgresql_ingestion_performed": False,
        "quality_note": "Checks describe completeness and basic plausibility of this download, not accuracy of modeled weather. No rows or values were deleted, filled or altered. Range flags are review signals only.",
    }
    save_json(ROOT / "quality/quality_report.json", report)
    print(json.dumps({key: report[key] for key in ["primary_2025_rows", "boundary_rows", "total_source_rows", "source_json_files", "measured_variables", "all_checks_passed"]}, indent=2), flush=True)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--offline", action="store_true", help="Verify existing checksummed JSON and regenerate CSV/quality outputs without network access")
    args = parser.parse_args()
    cfg = configuration()
    jobs = list(make_jobs(cfg))
    receipts = []
    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = [executor.submit(fetch_one, job, cfg["hourly_variables"], args.offline) for job in jobs]
        for future in as_completed(futures):
            receipts.append(future.result())
    order = {job["relative_path"]: i for i, job in enumerate(jobs)}
    receipts.sort(key=lambda r: order[r["relative_path"]])
    manifest = {"schema_version": 1, "generated_at_utc": now_utc(), "scope": "2025 UTC primary dataset and separate 2026-01-01 UTC boundary supplement", "config": cfg, "downloads": receipts}
    save_json(ROOT / "metadata/acquisition_manifest.json", manifest)
    report = flatten_and_check(cfg, receipts)
    if not report["all_checks_passed"]:
        print("Review quality/quality_report.json: at least one check requires attention.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

