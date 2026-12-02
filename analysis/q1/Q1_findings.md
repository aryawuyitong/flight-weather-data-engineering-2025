# Q1: Flight disruption patterns across four U.S. airports in 2025

## Cohort and definitions
The analysis covers 1,103,642 scheduled departures from ATL, DEN, ORD and SFO with a BTS-reported flight date in 2025. All cancellations are retained. The three export levels repeat the same cohort and must not be added together.

Cancellation rate is cancelled flights divided by all scheduled departures. The departure delay rate is noncancelled flights delayed at least 15 minutes divided by noncancelled flights with a known delay flag. Mean nonnegative delay averages known departure-delay minutes among noncancelled flights, includes zeros, and treats early departures as zero. Mean delay among 15-plus-minute delayed flights is a different, conditional metric. All groups have zero missing delay flags and delay-minute values.

## Overall airport comparison
DEN has the highest departure delay rate (25.57%), compared with 25.04% at ORD, 23.54% at ATL and 18.93% at SFO. ORD has the highest cancellation rate (1.73%) and mean nonnegative departure delay (20.50 minutes). Among flights delayed at least 15 minutes, ORD also has the longest mean delay (77.67 minutes). SFO has the lowest delay rate and mean nonnegative delay; its 0.75% cancellation rate is close to DEN's 0.77%.

## Monthly patterns
ATL's delay rate peaks in June (35.09%), while DEN and ORD peak in July (35.75% and 35.46%). SFO peaks in December (25.31%); ORD is also high in December (35.30%). Cancellation peaks differ: ATL in January (5.23%), DEN in July (1.48%), ORD in November (5.59%), and SFO in November (1.86%). These different patterns support examining airport and time together; no weather or operational cause is established by Q1 alone.

## Time of day
Using exact numerator and denominator counts pooled across airports, the delay rate is 12.68% for scheduled local departures from 06:00 through 09:59 (32,477/256,086) and 32.77% from 16:00 through 21:59 (122,396/373,504), a difference of 20.09 percentage points. Each airport individually has a higher rate in the later window. This is an observational comparison, not proof that departure time causes delay.

Sparse hours must be interpreted cautiously. SFO 01:00 has one scheduled flight and a 100% delay rate. ORD 23:00 has 114 scheduled flights and 76 noncancelled observations, with a 63.16% delay rate. ORD 00:00 has 110 noncancelled observations. The hourly figure marks these smaller groups separately and does not use them to claim a stable peak.

## Meaning and limitations
Airport, season and local departure hour all provide useful descriptive context for travel planning and operational monitoring. Q2 and Q3 assess weather associations using consistent bins and sample counts. Q1 does not isolate weather, airline mix, route mix or other confounders. Findings apply to four airports and the BTS-covered 2025 cohort, not all airports or future trips.

The analysis keeps flights with extreme delays and the documented source-duration flags. Missing nonstudy-endpoint airport metadata does not remove flight records. Monthly grouping uses BTS flight_date; hourly grouping uses scheduled origin-local departure time. ERA5 weather interpretation belongs to Q2 and Q3.

## Reproducibility and checks
Input: Q1_results.csv, exported from public.q1_departure_summary. The input contains 132 summary rows: 4 airport, 48 monthly and 80 observed hourly groups. No row in the export is an individual flight. All three levels reconcile independently to 1,103,642 departures, 13,716 cancellations, 1,089,926 valid noncancelled delay observations and 261,197 delayed flights. Percentages are checked against their count numerators and denominators. Exported means are rounded to two decimal places, so reconstructed weighted means are approximate.

Run: python plot_q1.py Q1_results.csv OUTPUT_DIRECTORY
Dependencies: pandas, numpy, matplotlib.
PNG files are raster graphics; SVG files are vector graphics. Hour windows use count-weighted rates, not means of group percentages. The 1,000-observation hourly line-display rule is disclosed on the chart, is not a significance test, and retains all flights in exported summaries.
