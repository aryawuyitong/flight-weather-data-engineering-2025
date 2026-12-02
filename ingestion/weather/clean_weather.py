#!/usr/bin/env python3
"""Execute the weather cleaning SQL on the PostgreSQL selected by DATABASE_URL.

First run load_weather.py to ingest the unchanged original JSON. This command
creates the separate clean_weather schema, then runs read-only verification.
Use --verify-only to check an existing cleaned database without running cleaning.
"""
import argparse
import json
import os
import sys
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path


def json_default(value):
    if isinstance(value, (datetime, date)):
        return value.isoformat()
    if isinstance(value, Decimal):
        return str(value)
    return str(value)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--verify-only',action='store_true')
    parser.add_argument('--data-dir',type=Path,default=Path(__file__).resolve().parent)
    args=parser.parse_args()
    if not os.environ.get('DATABASE_URL'):
        parser.error('Set DATABASE_URL to your PostgreSQL connection before running this script.')
    try:
        import psycopg
    except ImportError:
        parser.error('Install the dependency with python -m pip install -r requirements.txt')
    root=args.data_dir.resolve()
    sys.path.insert(0,str(root))
    import load_weather
    try:
        sources=load_weather.read_sources(root)
        if not load_weather.verify(sources):
            print('Raw-source verification failed. Cleaning has not been run.',file=sys.stderr)
            return 1
    except (RuntimeError,ValueError,OSError) as error:
        print('Raw verification could not complete: '+str(error),file=sys.stderr)
        return 1
    except psycopg.Error as error:
        print('Raw database verification failed. SQLSTATE='+str(error.sqlstate),file=sys.stderr)
        return 1
    results=[]
    try:
        with psycopg.connect(os.environ['DATABASE_URL'],autocommit=True,connect_timeout=15) as conn:
            conn.execute("SET timezone='UTC'")
            if not args.verify_only:
                conn.execute((root/'sql/04_clean_weather.sql').read_text(encoding='utf-8'))
                print('Executed sql/04_clean_weather.sql')
            with conn.cursor() as cursor:
                cursor.execute((root/'sql/05_verify_clean_weather.sql').read_text(encoding='utf-8'))
                while True:
                    if cursor.description:
                        names=[column.name for column in cursor.description]
                        rows=[dict(zip(names,row)) for row in cursor.fetchall()]
                        if rows:
                            results.append({'columns':names,'rows':rows})
                            print(json.dumps(rows,default=json_default,ensure_ascii=False))
                    if not cursor.nextset():break
    except psycopg.Error as error:
        print('Database execution failed. SQLSTATE='+str(error.sqlstate)+'. Review the failing SQL and connection configuration.',file=sys.stderr)
        return 1
    destination=root/'evidence/team_database_verification.json'
    destination.parent.mkdir(exist_ok=True)
    destination.write_text(json.dumps(results,default=json_default,ensure_ascii=False,indent=2)+'\n',encoding='utf-8')
    failed=[row for result in results for row in result['rows']
            if 'issue_count' in row and int(row['issue_count'])!=0]
    if failed:
        print('SQL verification found issues: '+', '.join(row['check_name'] for row in failed),file=sys.stderr)
        return 1
    print('Completed. Verification results written to evidence/team_database_verification.json')
    return 0


if __name__=='__main__':
    raise SystemExit(main())

