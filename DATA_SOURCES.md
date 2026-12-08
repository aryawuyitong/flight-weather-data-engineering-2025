# Source datasets and preserved inputs

The repository contains source code, summary CSVs and SVG figures. Large raw
datasets remain outside Git. Exact reported counts require the preserved
snapshot rather than newly downloaded current files. Analyses can run directly
on the bundled summary exports.

| Dataset | Source / preserved snapshot |
|---|---|
| Flight records | BTS reporting-carrier On-Time Performance monthly archives. Python constructs monthly archive URLs from a template; its manifest records ZIP filenames, byte counts, SHA-256 hashes and nationwide/kept row counts. Twelve-ZIP snapshot: https://drive.google.com/drive/folders/1HkuzpgTq6aFo6YNb4OZ8UYcbKEE06Nry |
| Airports | https://github.com/davidmegginson/ourairports-data . Preserved airports.csv: https://drive.google.com/file/d/1svRd5_kQH2IHdMkgXNz33iQgFp7M4Q-M/view |
| Weather | Open-Meteo historical weather API, ERA5 model. Preserved JSON responses and acquisition metadata: https://drive.google.com/drive/folders/132k5M9e2OSMiyXQVm881v1b-q6V7YFr8 |

Flight ZIPs belong under `ingestion/flights/data/raw/`. Weather responses belong
under `ingestion/weather/raw_json/`, matching its acquisition manifest. The
preserved data folders/files were accessible by link when checked. These are
dataset archive links; executable code copies are in this repository.

The acquisition/ingestion code preserves provider attribution, timestamps,
hashes and row counts. Original provider terms continue to govern source data;
this repository does not relicense those datasets.
