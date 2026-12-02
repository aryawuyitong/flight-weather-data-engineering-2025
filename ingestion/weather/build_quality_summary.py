#!/usr/bin/env python3
"""Build human-readable quality logs from the actual audit and SQL results."""
import csv
import json
from collections import Counter
from decimal import Decimal
from pathlib import Path


def main():
    root=Path(__file__).resolve().parent
    audit=json.loads((root/'quality/independent_audit.json').read_text())
    summary=json.loads((root/'quality/sql_cleaning_summary.json').read_text())
    sql=json.loads((root/'evidence/cleaning_sql_query_results.json').read_text())
    if not audit['audit_passed']:
        raise SystemExit('Independent audit must pass before publishing the quality log.')
    queries={item['rows'][0]['check_name']:item['rows'] for item in sql if item.get('rows')}
    checks=[]
    def check(name,before,after,action,evidence,status='PASS'):
        checks.append({'check':name,'before_or_scope':before,'measured_after':after,
                       'decision_or_transformation':action,'status':status,'evidence':evidence})
    check('Raw file fidelity','8 original JSON files',str(audit['raw_documents'])+' hashes match',
          'Preserve original bytes; no raw edits','independent_audit.json / acquisition_manifest.json')
    check('Raw-to-clean record retention',audit['raw_rows'],audit['cleaned_all_rows'],
          'Keep every source hour in full clean table','independent_audit.json')
    check('Numeric source fidelity',audit['numeric_values_compared'],audit['numeric_value_mismatches'],
          'Zero numeric differences; type conversion without changing source values','independent_audit.json')
    for name,key,action in [
        ('Duplicate UTC airport-hour keys','duplicate_utc_keys','No deduplication required; duplicate keys cause SQL failure'),
        ('Missing expected UTC hours','missing_utc_hours','No interpolation or synthetic hours created'),
        ('Missing local-year hours','missing_local_2025_hours','Validate complete local-calendar 2025'),
        ('Timezone conversion mismatches','timezone_mismatches','Check every row independently with Python zoneinfo')]:
        check(name,audit['raw_rows'],audit[key],action,'independent_audit.json')
    check('Measurement NULLs',audit['source_null_measurements'],audit['cleaned_null_measurements'],
          'No imputation; retain source NULLs if present','independent_audit.json')
    check('Numeric-domain violations',audit['raw_rows'],queries['07_invalid_value_domains'][0]['issue_count'],
          'Finite numbers, physical ranges and code-domain checks; no clipping','cleaning_sql_query_results.json')
    check('PostgreSQL declared types','Raw timestamp strings and JSON numbers','19 typed base-table columns',
          'timestamptz / double precision / smallint / bigint / text','cleaned_database_columns.csv')
    check('Local 2025 selection',audit['cleaned_all_rows'],audit['cleaned_local_2025_rows'],
          'Calendar view only; all source hours remain in full clean table','independent_audit.json')
    check('Boundary hours included','2026-01-01 UTC supplement',audit['boundary_hours_used_total'],
          'Use 26 supplement hours that belong to local 2025','year_boundary_counts.csv')
    check('Autumn DST repeated clock hours','4 airports',len(audit['repeated_dst_hours_preserved']),
          'Keep two UTC instants and two offsets for each repeated hour','independent_audit.json / dst_examples.csv')
    check('Team AWS deployment','No team connection supplied','Not executed',
          'Run supplied loader and SQL against the team database separately','database_execution.json','PENDING_TEAM_DEPLOYMENT')
    with (root/'quality/data_quality_log.csv').open('w',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=list(checks[0]));w.writeheader();w.writerows(checks)
    with (root/'cleaned/weather_clean_all.csv').open(newline='',encoding='utf-8') as f:
        rows=list(csv.DictReader(f))
    units={r['clean_column']:r['unit'] for r in csv.DictReader((root/'metadata/cleaned_data_dictionary.csv').open(encoding='utf-8'))}
    profiles=[]
    for column in summary['numeric_field_map'].values():
        values=[Decimal(r[column]) for r in rows if r[column]!='']
        profiles.append({'column':column,'unit':units[column],'rows':len(rows),'non_null':len(values),
                         'nulls':len(rows)-len(values),'minimum':min(values) if values else '',
                         'maximum':max(values) if values else ''})
    with (root/'quality/variable_profile.csv').open('w',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=list(profiles[0]));w.writeheader();w.writerows(profiles)
    airport_counts=Counter(r['airport_iata'] for r in rows)
    airports=[{'airport_iata':a,'full_clean_rows':n,
               'local_2025_rows':audit['local_2025_hours_by_airport'][a],
               'boundary_hours_used':audit['boundary_hours_used_by_airport'][a]}
              for a,n in sorted(airport_counts.items())]
    with (root/'quality/airport_summary.csv').open('w',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=list(airports[0]));w.writeheader();w.writerows(airports)
    print(f'Wrote {len(checks)} quality-log entries, {len(profiles)} variable profiles and {len(airports)} airport summaries.')


if __name__=='__main__':
    main()

