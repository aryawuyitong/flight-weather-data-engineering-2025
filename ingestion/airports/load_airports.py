"""Load the preserved OurAirports CSV into a selected PostgreSQL database.

Adapted from the team's original loader: connection comes from DATABASE_URL,
the CSV path is explicit, and replacement requires --replace.
Example: python load_airports.py --csv airports.csv
Use a separate empty review database for a complete rebuild.
"""
import argparse
import os
from pathlib import Path

import pandas as pd
from sqlalchemy import create_engine


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--csv', type=Path, default=Path('airports.csv'))
    parser.add_argument('--replace', action='store_true',
                        help='Replace an existing raw_airports table; use only in a review database.')
    args = parser.parse_args()
    database_url = os.environ.get('DATABASE_URL')
    if not database_url:
        parser.error('Set DATABASE_URL for the intended PostgreSQL database.')
    if not args.csv.is_file():
        parser.error('The --csv input file does not exist.')
    frame = pd.read_csv(args.csv, dtype=str, keep_default_na=False)
    engine = create_engine(database_url, hide_parameters=True)
    try:
        frame.to_sql('raw_airports', engine, schema='public',
                     if_exists='replace' if args.replace else 'fail', index=False)
        print(f'{len(frame):,} raw airport rows loaded.')
    finally:
        engine.dispose()


if __name__ == '__main__':
    main()
