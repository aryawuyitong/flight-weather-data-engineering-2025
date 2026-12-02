# Airport source ingestion

`load_airports.py` preserves the original all-text CSV ingestion and reads the
connection from `DATABASE_URL`. It defaults to failing if `raw_airports` exists;
replacement is an explicit `--replace` option. `cleaned_airports.sql` is the
team's original baseline cleaning SQL. Use a separate empty database to rebuild.

1. Obtain the preserved `airports.csv` snapshot from the team. Its expected raw
   row count is 86,371; a newly downloaded current source may differ.
2. Install this directory's `requirements.txt` and set `DATABASE_URL` locally.
3. Run `python load_airports.py --csv /path/to/airports.csv`.
4. Run `cleaned_airports.sql` in the review database before restoring final views.

Original public source: https://github.com/davidmegginson/ourairports-data

The connection/path adaptation was statically checked; it was not rerun against
the shared database. The existing shared snapshot was verified separately. The
cleaned baseline excludes non-US iso_country codes, including PR and VI; final
flight integration retains unmatched endpoints and documents that enrichment gap.
