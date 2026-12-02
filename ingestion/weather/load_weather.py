#!/usr/bin/env python3
"""Load preserved Open-Meteo JSON into PostgreSQL without cleaning source values.

    export DATABASE_URL='postgresql://USER:PASSWORD@HOST:5432/DATABASE'
    python load_weather.py
    python load_weather.py --verify

The default data directory is this script's directory. The --verify mode is
read-only; it never creates tables or changes an existing database. Credentials
are read only from DATABASE_URL and are not printed.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
from typing import Any


@dataclass
class Source:
    entry: dict[str, Any]
    raw_text: str
    payload: dict[str, Any]
    hours: dict[str, list[Any]]

    @property
    def name(self) -> str:
        return self.entry["relative_path"]

    @property
    def airport(self) -> str:
        return self.entry["airport_iata"]

    @property
    def count(self) -> int:
        return len(self.hours["time"])


def read_sources(root: Path) -> list[Source]:
    """Check source fidelity and array shape; do not impute/filter source rows."""
    manifest = json.loads((root / "metadata/acquisition_manifest.json").read_text(encoding="utf-8"))
    config = json.loads((root / "config.json").read_text(encoding="utf-8"))
    variables = config["hourly_variables"]
    airports = {item["iata"] for item in config["airports"]}
    entries = manifest.get("downloads", [])
    if not entries:
        raise ValueError("The acquisition manifest contains no downloaded files.")
    sources: list[Source] = []
    names: set[str] = set()
    for entry in entries:
        name = entry["relative_path"]
        relative = Path(name)
        if relative.is_absolute() or not relative.parts or relative.parts[0] != "raw_json":
            raise ValueError(f"Unexpected raw-file path in the manifest: {name}")
        path = (root / relative).resolve()
        if not path.is_relative_to(root):
            raise ValueError("A manifest file path points outside the data directory.")
        if name in names:
            raise ValueError(f"Duplicate source-file entry: {name}")
        names.add(name)
        content = path.read_bytes()
        digest = hashlib.sha256(content).hexdigest()
        if digest != entry["sha256"] or len(content) != entry["bytes"]:
            raise ValueError(f"Source checksum or byte count disagrees with the manifest: {name}")
        if entry["airport_iata"] not in airports:
            raise ValueError(f"Unknown airport in manifest entry: {name}")
        if entry["scope"] not in {"primary_2025_utc", "boundary_2026_utc"}:
            raise ValueError(f"Unexpected scope in manifest entry: {name}")
        raw_text = content.decode("utf-8")
        payload = json.loads(raw_text)
        if not isinstance(payload, dict) or payload.get("error"):
            raise ValueError(f"Expected a successful, single-location API response: {name}")
        if payload.get("utc_offset_seconds") != 0:
            raise ValueError(f"Expected UTC/GMT weather timestamps: {name}")
        hours = payload.get("hourly")
        if not isinstance(hours, dict) or not isinstance(hours.get("time"), list):
            raise ValueError(f"Missing hourly time array: {name}")
        n_rows = len(hours["time"])
        if n_rows != entry["row_count"]:
            raise ValueError(f"Source row count disagrees with the manifest: {name}")
        if any(var not in hours for var in variables):
            raise ValueError(f"A configured weather variable is missing: {name}")
        if any(not isinstance(values, list) or len(values) != n_rows for values in hours.values()):
            raise ValueError(f"Hourly arrays do not have equal lengths: {name}")
        # Null source values remain null. Invalid non-string timestamps cannot
        # be represented faithfully in the source_time_text convenience column.
        if any(value is not None and not isinstance(value, str) for value in hours["time"]):
            raise ValueError(f"The source time array contains a non-string value: {name}")
        sources.append(Source(entry, raw_text, payload, hours))
    return sources


def connect():
    """Import only when needed so --help works without installed dependencies."""
    dsn = os.environ.get("DATABASE_URL")
    if not dsn:
        raise RuntimeError("Set DATABASE_URL to your PostgreSQL database before running this command.")
    try:
        import psycopg
    except ImportError as exc:
        raise RuntimeError("Install the database dependency: python -m pip install -r requirements.txt") from exc
    try:
        return psycopg.connect(dsn, autocommit=True, connect_timeout=15, application_name="team06-weather-loader")
    except psycopg.Error as exc:
        # Connection exceptions can contain connection parameters; do not echo.
        raise RuntimeError(
            "PostgreSQL connection failed. Check DATABASE_URL, database access, and network reachability. "
            "Connection details are intentionally omitted."
        ) from exc


def load(root: Path, sources: list[Source]) -> None:
    from psycopg.types.json import Jsonb

    with connect() as conn:
        with conn.transaction():
            conn.execute((root / "sql/01_create_raw_weather.sql").read_text(encoding="utf-8"))
        for source in sources:
            entry = source.entry
            with conn.transaction():
                # Serialize concurrent attempts for the same source file. The
                # document + all its hourly rows commit or roll back together.
                conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", ("raw_weather:" + source.name,))
                existing = conn.execute(
                    "SELECT sha256, airport_iata, scope, row_count FROM raw_weather.documents WHERE source_file = %s",
                    (source.name,),
                ).fetchone()
                if existing is not None:
                    expected = (entry["sha256"], source.airport, entry["scope"], source.count)
                    if existing != expected:
                        raise ValueError(
                            f"Refusing to overwrite a changed or conflicting source: {source.name}. "
                            "Review the existing load before using a new database or a new source filename."
                        )
                    actual_count = conn.execute(
                        "SELECT count(*) FROM raw_weather.hourly WHERE source_file = %s", (source.name,)
                    ).fetchone()[0]
                    if actual_count != source.count:
                        raise ValueError(f"An existing load has an unexpected hourly row count: {source.name}")
                    print(f"SKIPPED {source.name}: matching checksum, {actual_count:,} stored rows")
                    continue
                conn.execute(
                    """INSERT INTO raw_weather.documents
                    (source_file, airport_iata, scope, sha256, byte_count, row_count,
                     request_metadata, raw_text, payload)
                    VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)""",
                    (
                        source.name, source.airport, entry["scope"], entry["sha256"],
                        entry["bytes"], source.count, Jsonb(entry), source.raw_text, Jsonb(source.payload),
                    ),
                )
                with conn.cursor().copy(
                    "COPY raw_weather.hourly (source_file, source_row, airport_iata, source_time_text, payload) FROM STDIN"
                ) as copy:
                    for index, source_time in enumerate(source.hours["time"]):
                        row_payload = {name: values[index] for name, values in source.hours.items()}
                        copy.write_row((source.name, index + 1, source.airport, source_time, Jsonb(row_payload)))
                count = conn.execute(
                    "SELECT count(*) FROM raw_weather.hourly WHERE source_file = %s", (source.name,)
                ).fetchone()[0]
                if count != source.count:
                    raise RuntimeError(f"Row-count validation failed; this file will be rolled back: {source.name}")
            print(f"LOADED {source.name}: {source.count:,} rows")
    print("Raw ingestion completed. Run python load_weather.py --verify for read-only database checks.")


def verify(sources: list[Source]) -> bool:
    expected = {source.name: source for source in sources}
    failures: list[str] = []
    source_names = list(expected)
    with connect() as conn, conn.transaction():
        conn.execute("SET TRANSACTION READ ONLY")
        rows = conn.execute(
            """SELECT d.source_file, d.airport_iata, d.scope, d.sha256, d.byte_count,
                      d.row_count, count(h.source_row), count(h.source_time_text),
                      count(DISTINCT h.source_time_text), min(h.source_time_text), max(h.source_time_text)
               FROM raw_weather.documents AS d
               LEFT JOIN raw_weather.hourly AS h USING (source_file)
               WHERE d.source_file = ANY(%s)
               GROUP BY d.source_file
               ORDER BY d.source_file""",
            (source_names,),
        ).fetchall()
        loaded_names: set[str] = set()
        totals: Counter[str] = Counter()
        airport_totals: Counter[tuple[str, str]] = Counter()
        for name, airport, scope, digest, n_bytes, declared, count, nonnull, unique, first, last in rows:
            loaded_names.add(name)
            source = expected[name]
            wanted = source.entry
            issues = []
            if (airport, scope, digest, n_bytes, declared) != (
                source.airport, wanted["scope"], wanted["sha256"], wanted["bytes"], source.count
            ):
                issues.append("document metadata/checksum mismatch")
            if count != source.count:
                issues.append("hourly row count mismatch")
            if nonnull != count:
                issues.append("null timestamp")
            if unique != nonnull:
                issues.append("duplicate timestamps within file")
            expected_times = [value for value in source.hours["time"] if value is not None]
            if expected_times and (first, last) != (min(expected_times), max(expected_times)):
                issues.append("timestamp bounds mismatch")
            totals[scope] += count
            airport_totals[(airport, scope)] += count
            print(f"{'FAIL' if issues else 'PASS'} {name}: source={source.count:,}, database={count:,}, "
                  f"unique_hours={unique:,}, range={first} .. {last}")
            failures.extend(f"{name}: {problem}" for problem in issues)
        for missing in sorted(set(expected) - loaded_names):
            failures.append(f"Missing database source: {missing}")
        # Confirm the complete original response text is retained, in addition
        # to its JSONB interpretation. No PostgreSQL extension is required.
        for name, raw_text in conn.execute(
            "SELECT source_file, raw_text FROM raw_weather.documents WHERE source_file = ANY(%s)",
            (source_names,),
        ):
            if hashlib.sha256(raw_text.encode("utf-8")).hexdigest() != expected[name].entry["sha256"]:
                failures.append(f"Stored raw_text checksum mismatch: {name}")
        duplicate_groups = conn.execute(
            """SELECT count(*) FROM (
                SELECT airport_iata, source_time_text
                FROM raw_weather.hourly WHERE source_file = ANY(%s)
                GROUP BY airport_iata, source_time_text HAVING count(*) > 1
            ) AS duplicates""", (source_names,)
        ).fetchone()[0]
        inconsistent_rows = conn.execute(
            """SELECT count(*) FROM raw_weather.hourly AS h
                JOIN raw_weather.documents AS d USING (source_file)
                WHERE h.source_file = ANY(%s)
                  AND (h.airport_iata IS DISTINCT FROM d.airport_iata
                       OR h.source_time_text IS DISTINCT FROM h.payload->>'time')""", (source_names,)
        ).fetchone()[0]
        if duplicate_groups:
            failures.append(f"Duplicate airport/time groups across files: {duplicate_groups}")
        if inconsistent_rows:
            failures.append(f"Rows with inconsistent airport or timestamp metadata: {inconsistent_rows}")
    print("\nCounts by airport and scope:")
    for (airport, scope), count in sorted(airport_totals.items()):
        print(f"  {airport} {scope}: {count:,}")
    expected_totals = Counter()
    for source in sources:
        expected_totals[source.entry["scope"]] += source.count
    print("\nCounts by scope:")
    for scope, count in sorted(expected_totals.items()):
        print(f"  {scope}: database={totals[scope]:,}, source={count:,}")
        if totals[scope] != count:
            failures.append(f"Scope row-count mismatch: {scope}")
    print(f"Duplicate airport/time groups: {duplicate_groups}")
    if failures:
        for failure in failures:
            print("FAIL:", failure)
        return False
    print("PASS: manifest files, stored raw text, per-file rows, scopes, and timestamp keys match.")
    print("This verifies raw ingestion; it does not certify completed cleaning or flight/weather integration.")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--data-dir", type=Path, default=Path(__file__).resolve().parent,
                        help="Package directory containing config.json, raw_json/, metadata/, and sql/.")
    parser.add_argument("--verify", action="store_true", help="Only run read-only PostgreSQL verification; do not ingest or create objects.")
    args = parser.parse_args()
    try:
        sources = read_sources(args.data_dir.resolve())
        if args.verify:
            return 0 if verify(sources) else 1
        # Connect() owns the friendly missing-driver diagnostic. Import after
        # this check because load() uses psycopg Jsonb adapters directly.
        if not os.environ.get("DATABASE_URL"):
            raise RuntimeError("Set DATABASE_URL to your PostgreSQL database before running this command.")
        try:
            import psycopg  # noqa: F401
        except ImportError as exc:
            raise RuntimeError("Install the database dependency: python -m pip install -r requirements.txt") from exc
        load(args.data_dir.resolve(), sources)
        return 0
    except (OSError, ValueError, KeyError, RuntimeError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1
    except Exception as exc:
        # Never expose a driver exception that might include credentials or a
        # connection string. SQLSTATE and type suffice for a safe first report.
        state = getattr(exc, "sqlstate", None)
        suffix = f" (SQLSTATE {state})" if state else ""
        print(f"ERROR: database operation failed: {type(exc).__name__}{suffix}. "
              "The current source-file transaction was rolled back. Connection details are omitted.", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())

