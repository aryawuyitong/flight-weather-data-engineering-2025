"""Validate and reproduce Q2/Q3 results from the team's PostgreSQL export.
Usage: python plot_q2_q3.py Q2_Q3_results.csv Q1_results.csv output_directory
Dependencies: pandas, numpy, matplotlib. No database connection is required.
"""
from pathlib import Path
import sys
import json
import shutil
import zipfile
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt

source, q1source, out = [Path(x).resolve() for x in sys.argv[1:4]]
out.mkdir(parents=True, exist_ok=True)
d = pd.read_csv(source, na_values=['NULL'])
q = pd.read_csv(q1source, na_values=['NULL'])
airports = ['ATL', 'DEN', 'ORD', 'SFO']
variables = ['precipitation_mm', 'snowfall_cm', 'wind_speed_10m_ms']
orders = {'precipitation_mm': [0,1,2,3,99], 'snowfall_cm': [0,1,99], 'wind_speed_10m_ms': [0,1,2,3,99]}
colors = dict(zip(airports, ['#0072B2', '#E69F00', '#CC79A7', '#009E73']))
counts = ['scheduled_flights', 'distinct_airport_hours', 'cancelled_flights',
          'cancellation_status_known_flights', 'unknown_cancellation_status_flights',
          'noncancelled_flights', 'delay_eligible_flights', 'departure_delayed_15_flights',
          'delay_minutes_known_flights', 'noncancelled_delay_flag_missing',
          'noncancelled_delay_minutes_missing']
assert d.shape == (65, 19)
assert not d.duplicated(['airport','weather_variable','bin_order']).any()
assert set(d.airport) == set(airports + ['ALL_4'])
for airport in airports + ['ALL_4']:
    for v in variables:
        assert set(d.loc[d.airport.eq(airport) & d.weather_variable.eq(v), 'bin_order']) == set(orders[v])
for col in counts:
    assert d[col].notna().all() and (d[col] >= 0).all() and (d[col] % 1 == 0).all(), col
assert (d.scheduled_flights == d.cancellation_status_known_flights + d.unknown_cancellation_status_flights).all()
assert (d.cancellation_status_known_flights == d.cancelled_flights + d.noncancelled_flights).all()
assert (d.noncancelled_flights == d.delay_eligible_flights + d.noncancelled_delay_flag_missing).all()
assert (d.noncancelled_flights == d.delay_minutes_known_flights + d.noncancelled_delay_minutes_missing).all()
assert (d.departure_delayed_15_flights <= d.delay_eligible_flights).all()
assert (d.distinct_airport_hours <= d.scheduled_flights).all()
assert d[d.bin_order.eq(99)][counts].eq(0).all().all()
assert d[['unknown_cancellation_status_flights','noncancelled_delay_flag_missing','noncancelled_delay_minutes_missing']].eq(0).all().all()
for metric, num, den in [
    ('departure_delay_rate_pct','departure_delayed_15_flights','delay_eligible_flights'),
    ('cancellation_rate_pct','cancelled_flights','cancellation_status_known_flights'),
    ('mean_nonnegative_departure_delay_min','delay_minutes_sum','delay_minutes_known_flights')
]:
    valid = d[den] > 0
    exact = d.loc[valid,num] / d.loc[valid,den] * (1 if metric.startswith('mean') else 100)
    assert ((d.loc[valid,metric] - exact).abs() <= .0051).all(), metric
    assert d.loc[~valid,metric].isna().all(), ('empty group',metric)
for v in variables:
    g = d[d.weather_variable.eq(v)]
    components = g[g.airport.ne('ALL_4')].groupby('bin_order')[counts + ['delay_minutes_sum']].sum(min_count=1)
    pooled = g[g.airport.eq('ALL_4')].set_index('bin_order')[counts + ['delay_minutes_sum']]
    assert np.allclose(components.to_numpy(), pooled.loc[components.index].to_numpy(), equal_nan=True)
    for airport in airports:
        sums = g[g.airport.eq(airport)].sum(numeric_only=True)
        base = q[q.analysis_level.eq('airport') & q.airport.eq(airport)].iloc[0]
        for new, old in [('scheduled_flights','scheduled_departures'), ('cancelled_flights','cancelled_flights'),
                         ('delay_eligible_flights','delay_rate_denominator'), ('departure_delayed_15_flights','delayed_15plus_flights')]:
            assert sums[new] == base[old], (v,airport,new)
        assert abs(sums.delay_minutes_sum / sums.delay_minutes_known_flights - base.mean_nonnegative_dep_delay_min) <= .0051
    total = g[g.airport.eq('ALL_4')].sum(numeric_only=True)
    assert tuple(int(total[c]) for c in ['scheduled_flights','cancelled_flights','delay_eligible_flights','departure_delayed_15_flights','delay_minutes_sum','distinct_airport_hours']) == (1103642,13716,1089926,261197,19739456,28137)

plt.rcParams.update({'font.family':'DejaVu Sans','font.size':10,
                     'axes.titlesize':12,'axes.labelsize':10,'axes.spines.top':False,
                     'axes.spines.right':False,'axes.edgecolor':'#B6BEC8',
                     'axes.linewidth':.7,'figure.facecolor':'white','svg.fonttype':'path'})
def style(ax):
    ax.set_axisbelow(True)
    ax.grid(axis='y', color='#E4E9EF', linewidth=.65)
def save(fig, name):
    for ext in ['png','svg']:
        fig.savefig(out / f'{name}.{ext}', dpi=220, bbox_inches='tight')
    plt.close(fig)
def group(v,airport='ALL_4'):
    return d[d.weather_variable.eq(v) & d.airport.eq(airport) & d.bin_order.ne(99)].sort_values('bin_order')

# Q2: pooled associations. Each column repeats the same departure cohort.
fig, axs = plt.subplots(2,3,figsize=(16,8.5),sharey='row')
titles = ['Precipitation (mm)','Snowfall (cm)','Wind speed at 10 m (m/s)']
for j,v in enumerate(variables):
    g = group(v)
    x = np.arange(len(g))
    labels = [f'{r.weather_bin}\nn={int(r.scheduled_flights):,}\nh={int(r.distinct_airport_hours):,}' for r in g.itertuples()]
    for i,metric in enumerate(['departure_delay_rate_pct','cancellation_rate_pct']):
        ax=axs[i,j]
        ax.bar(x,g[metric],color='#0072B2' if i==0 else '#D55E00',width=.65)
        for xx,val in zip(x,g[metric]):
            ax.text(xx,val+(.9 if i==0 else .22),f'{val:.2f}%',ha='center',fontsize=10)
        ax.set_xticks(x,labels,fontsize=8.5)
        ax.tick_params(axis='x',length=0,pad=6)
        ax.set_ylim(0,60 if i==0 else 12)
        style(ax)
        if i==0: ax.set_title(titles[j],pad=14)
        if j==0: ax.set_ylabel('Departure delay rate >=15 min (%)' if i==0 else 'Cancellation rate (%)')
fig.suptitle('Q2 | Disruption rates are higher in wetter, snowy and windier groups',fontsize=18,fontweight='bold',y=.98)
fig.subplots_adjust(top=.88,bottom=.20,hspace=.64,wspace=.14)
fig.text(.02,.095,'n = scheduled flights; h = matched airport-hours containing scheduled departures. ALL_4 rates are flight-weighted.',fontsize=10)
fig.text(.02,.058,'Delay rates exclude cancellations; cancellation rates use all scheduled flights. Bins are analysis-defined; each variable is summarized separately.',fontsize=9.6,color='#4B5563')
fig.text(.02,.021,'Precipitation/snowfall: preceding-hour accumulation at the matched timestamp. Associations do not identify causes or independent weather effects.',fontsize=9.6,color='#4B5563')
save(fig,'Q2_01_weather_associations')

# Q3: common precipitation intervals across airports, with support disclosed.
fig,axs=plt.subplots(1,2,figsize=(14,5.9))
x=np.arange(4); width=.18
for j,metric in enumerate(['departure_delay_rate_pct','cancellation_rate_pct']):
    ax=axs[j]
    for k,airport in enumerate(airports):
        g=group('precipitation_mm',airport)
        pos=x+(k-1.5)*width
        ax.bar(pos,g[metric],width=width,color=colors[airport],label=airport)
        for bin_index,(xx,val) in enumerate(zip(pos,g[metric])):
            if bin_index != 3:
                continue
            offset=(.65 + 1.8*(k % 2)) if j==0 else (.12 + .22*(k % 2))
            ax.text(xx,val+offset,f'{val:.1f}',ha='center',fontsize=7)
    ax.set_xticks(x,['0','>0 to 0.5','>0.5 to 2','>2'])
    ax.set_xlabel('Preceding-hour precipitation at matched timestamp (mm)')
    ax.set_ylabel('Percent')
    ax.set_title('Departure delay rate >=15 min' if j==0 else 'Cancellation rate')
    ax.set_ylim(0,70 if j==0 else 10.5)
    style(ax)
handles,labels=axs[0].get_legend_handles_labels()
fig.legend(handles,labels,loc='upper center',bbox_to_anchor=(.5,.91),ncol=4,frameon=False)
fig.suptitle('Q3 | Common precipitation bins reveal different airport patterns',fontsize=17,fontweight='bold',y=1.01)
fig.subplots_adjust(top=.77,bottom=.26,wspace=.22)
fig.text(.02,.13,'Support in >2 mm bin (scheduled flights / airport-hours): ATL 4,974 / 107; DEN 1,383 / 27; ORD 4,634 / 90; SFO 558 / 28.',fontsize=9.7)
fig.text(.02,.075,'Flight-weighted descriptive comparisons. Common bins do not control season, scheduled hour, airline, or other weather conditions.',fontsize=9.7,color='#4B5563')
fig.text(.02,.025,'A higher delay rate and a higher cancellation rate describe different outcomes; these charts do not establish a causal resilience ranking.',fontsize=9.7,color='#4B5563')
save(fig,'Q3_01_precipitation_airport_comparison')

# Q3: snowfall. SFO has no matching observations, not a zero disruption rate.
fig,axs=plt.subplots(1,2,figsize=(14,5.9))
g=d[d.weather_variable.eq('snowfall_cm') & d.bin_order.eq(1) & d.airport.ne('ALL_4')].set_index('airport').loc[airports]
for j,metric in enumerate(['departure_delay_rate_pct','cancellation_rate_pct']):
    ax=axs[j]
    vals=g[metric].to_numpy()
    ax.bar(np.arange(3),vals[:3],color=[colors[a] for a in airports[:3]],width=.62)
    for k,val in enumerate(vals[:3]):
        ax.text(k,val+1.2,f'{val:.2f}%',ha='center',fontsize=11)
    ax.text(3,9,'No matched\nsnowfall >0\nobservations',ha='center',va='center',color='#6B7280',fontsize=10)
    ax.set_xticks(np.arange(4),[f'{a}\nn={int(g.loc[a,"scheduled_flights"]):,}; h={int(g.loc[a,"distinct_airport_hours"]):,}' for a in airports],fontsize=9)
    ax.set_xlim(-.6,3.6)
    ax.set_ylim(0,85 if j==0 else 65)
    ax.set_ylabel('Percent')
    ax.set_title('Departure delay rate >=15 min' if j==0 else 'Cancellation rate')
    style(ax)
fig.suptitle('Q3 | Snowfall groups differ sharply, with limited support at ATL',fontsize=17,fontweight='bold',y=.99)
fig.subplots_adjust(top=.83,bottom=.25,wspace=.20)
fig.text(.02,.125,'n = scheduled flights; h = matched airport-hours containing departures. ATL delay denominator is 293; cancellation denominator is 605.',fontsize=9.8)
fig.text(.02,.07,'ATL snowfall spans only 14 airport-hours. SFO has no snowfall >0 sample; its rate is undefined, not 0%.',fontsize=9.8,color='#4B5563')
fig.text(.02,.02,'These unadjusted comparisons do not isolate differences in airport preparedness, weather intensity, season or airline mix.',fontsize=9.8,color='#4B5563')
save(fig,'Q3_02_snowfall_airport_comparison')

pooled=d[d.airport.eq('ALL_4') & d.bin_order.ne(99)]
byairport=d[d.airport.ne('ALL_4') & d.bin_order.ne(99)]
pooled.to_csv(out/'Q2_pooled_weather_summary.csv',index=False)
byairport.to_csv(out/'Q3_airport_weather_summary.csv',index=False)
shutil.copy2(source,out/'Q2_Q3_results.csv')
shutil.copy2(q1source,out/'Q1_results_reference.csv')
shutil.copy2(Path(__file__),out/'plot_q2_q3.py')
for name in ['16_weather_analysis.sql']:
    p=Path(__file__).resolve().parent.parent/'outputs'/name
    if p.exists(): shutil.copy2(p,out/name)
contrasts=[]
for v in variables:
    g=group(v); low=g.iloc[0]; high=g.iloc[-1]
    row={'variable':v,'baseline':low.weather_bin,'comparison':high.weather_bin}
    for label,num,den in [('delay','departure_delayed_15_flights','delay_eligible_flights'),('cancellation','cancelled_flights','cancellation_status_known_flights')]:
        a=low[num]/low[den]; b=high[num]/high[den]
        row.update({label+'_baseline_pct':100*a,label+'_comparison_pct':100*b,label+'_difference_pp':100*(b-a),label+'_rate_ratio':b/a})
    contrasts.append(row)
pd.DataFrame(contrasts).to_csv(out/'Q2_weather_contrasts.csv',index=False)
findings={'validation':'passed','rows':65,'scheduled_departures_per_variable':1103642,
          'cancelled_departures_per_variable':13716,'delay_denominator_per_variable':1089926,
          'delayed_departures_per_variable':261197,'matched_airport_hours_per_variable':28137,
          'sum_nonnegative_delay_minutes_per_variable':19739456,
          'missing_weather_flights_per_variable':0,'contrasts':contrasts}
(out/'Q2_Q3_findings.json').write_text(json.dumps(findings,indent=2),encoding='utf-8')
report='''# Q2 and Q3: weather associations and airport differences

## Cohort, method and checks
We analyzed 1,103,642 scheduled departures from ATL, DEN, ORD and SFO with a BTS-reported flight date in 2025. The PostgreSQL summary contains 65 rows, including pooled and airport-specific results, explicit missing/invalid bins and empty bins. Each weather variable separately reconciles to 1,103,642 scheduled departures, 13,716 cancellations, 1,089,926 noncancelled delay observations and 261,197 departures delayed at least 15 minutes. There are no missing weather values, cancellation flags or eligible delay metrics. Pooled totals exactly equal the four airport components and agree with Q1. The data covers 28,137 matched airport-hours with scheduled departures, not all available weather hours.

Cancellation rate uses all scheduled departures. The delay rate uses noncancelled departures with a known delay flag. Mean nonnegative departure delay includes zero values; early departures contribute zero. Rates and means are calculated by summing flight counts and minute totals, not by averaging hourly or airport percentages. The common numeric bin boundaries are analysis choices, not official severity categories. All flights, including cancellations and extreme delays, remain in the appropriate summaries.

## Q2: weather associations
Pooled departure delay rates rise across precipitation bins: 22.20% at 0 mm, 32.85% at >0 to 0.5 mm, 38.93% at >0.5 to 2 mm, and 49.60% at >2 mm. The last group contains 11,549 scheduled flights across 252 airport-hours. Its delay rate is 27.40 percentage points above the zero-precipitation group, approximately 2.23 times as high. Cancellation rates are also above the zero-precipitation baseline (0.94%) in every positive-precipitation bin, but they are not strictly increasing: 2.30%, 5.38% and 5.19%. Thus increasing precipitation has a monotonic pooled relationship with delay frequency in these bins, but not with cancellation frequency.

For snowfall >0 cm, the pooled delay rate is 45.19%, compared with 23.64% at 0 cm. The cancellation rate is 9.52%, compared with 1.11%, approximately 8.60 times as high. The snowfall group contains 17,889 scheduled flights and 422 airport-hours. Mean nonnegative departure delay is 42.63 minutes with snowfall versus 17.74 without it. The no-snow pooled group includes SFO, while the snow group does not; within-airport comparisons are needed alongside pooled results.

Pooled delay rates rise across wind bins from 22.15% (<3 m/s) to 25.68%, 30.81% and 41.99% (>=9 m/s). Cancellation rates are 0.99%, 1.36%, 2.92% and 3.22%. However, the highest wind group covers only 3,199 flights across 64 airport-hours; 97.62% of these flights are from DEN and ORD. This increasing pooled pattern is not universal within each airport; DEN's delay and cancellation rates are slightly lower at >=9 m/s than at 6 to <9 m/s.

## Q3: airport comparisons within common weather bins
At precipitation >2 mm, DEN has the highest delay rate (59.38%; 810/1,364 noncancelled observations), compared with ATL 48.68%, ORD 47.53% and SFO 49.25%. ORD has the highest cancellation rate in this bin (8.98%; 416/4,634 scheduled flights), followed by SFO 5.02%, ATL 2.73% and DEN 1.37%. Thus the airport with the most frequent delays is not the airport with the most frequent cancellations. Support differs: ATL has 4,974 scheduled flights across 107 airport-hours, DEN 1,383/27, ORD 4,634/90 and SFO 558/28. Comparisons at this threshold are descriptive and should display these counts.

With snowfall >0 cm, ATL has a 51.57% cancellation rate (312/605) and a 70.31% delay rate among remaining noncancelled flights (206/293). ORD's corresponding rates are 11.61% and 43.75%; DEN's are 2.66% and 46.07%. However, ATL's snowfall group contains only 14 airport-hours, compared with 227 at ORD and 181 at DEN. This is a concentrated exposure and does not establish an annual causal ranking of airport preparedness. SFO has no scheduled departures matched to snowfall >0 in this dataset. Its snowfall-group rates are NULL, not zero, and cannot be compared.

Airport-level comparisons at >=9 m/s require particular care: SFO has 15 scheduled flights in one airport-hour, and ATL has 61 flights in two airport-hours. Their 66.67% and 50.00% delay rates cannot support stable airport rankings. DEN and ORD have 23 and 38 airport-hours respectively. These small-support results remain in the export and are disclosed rather than omitted without explanation. A better-supported four-airport wind comparison is 6 to <9 m/s: delay rates are SFO 41.81% (143 airport-hours), DEN 36.84% (253), ATL 31.77% (278), and ORD 27.15% (665). The corresponding cancellation rates are 2.41%, 1.33%, 3.42% and 3.36%.

## Interpretation and limitations
The results support monitoring delay and cancellation separately when examining weather-associated disruption. Wetter groups show higher delay rates at all four airports; snowfall groups show substantial disruption at ATL, DEN and ORD, with very different sample support. These findings provide descriptive context for traveler planning and airport monitoring but do not prove that a weather variable caused an individual disruption or that one airport is inherently more resilient.

Precipitation and snowfall are preceding-hour accumulations at the matched timestamp, using the existing floor-to-hour scheduled-UTC join. They are not measurements of the entire clock hour following the departure time. ERA5 is gridded reanalysis, not a runway-level weather observation or forecast. Flights share airport-hour weather, and neighboring hours are correlated; flight counts are not independent weather events. The variables are analyzed separately and can co-occur, so the plots do not estimate independent precipitation, snow or wind effects. Common bins do not equal identical weather: intensity within each bin, season, scheduled time, airline/route mix and other conditions remain uncontrolled. Cancellations can also change which flights remain in delay-rate denominators. No causal, predictive or statistical-significance claim is made.

## Reproduce
Run `python plot_q2_q3.py Q2_Q3_results.csv Q1_results_reference.csv regenerated_outputs` with pandas, numpy and matplotlib installed. The script checks denominators, rounded rates/means, empty groups, pooled-versus-airport counts and cross-question reconciliation. PNG figures and SVG vector versions contain the same data. The SQL requires the team's previously verified `public.flights_merged_corrected` serving view.
'''
(out/'Q2_Q3_findings.md').write_text(report,encoding='utf-8')
(out/'README.md').write_text('''# Q2/Q3 analysis package

This is the weather analysis component of the project, not the full pipeline submission.

1. Run `16_weather_analysis.sql` in the shared PostgreSQL database after building and validating `public.flights_merged_corrected`.
2. Export the final 65 rows as `Q2_Q3_results.csv`. The included CSV is the team's actual export analyzed here.
3. Run `python plot_q2_q3.py Q2_Q3_results.csv Q1_results_reference.csv regenerated_outputs` with Python, pandas, numpy and matplotlib installed. The Q1 reference export enables cross-question count reconciliation.
4. Use the three PNG/SVG figures, the English `Q2_Q3_findings.md`, and supporting CSV/JSON files for the report and presentation. The two analysis questions have separate interpretations despite sharing one SQL summary.

`Q2_pooled_weather_summary.csv` contains pooled results; `Q3_airport_weather_summary.csv` contains individual airport results. `Q2_weather_contrasts.csv` calculates highest-bin versus baseline differences from integer counts, not rounded exported percentages. Missing/invalid and empty bins remain in the full source CSV. Empty-group rates remain NULL.

The local analysis and validation passed on the included export. The upstream database pipeline is a prerequisite and is not rebuilt by this script. No credentials are included.
''',encoding='utf-8')
package=out.parent/'Q2_Q3_analysis_package.zip'
with zipfile.ZipFile(package,'w',zipfile.ZIP_DEFLATED) as z:
    for p in sorted(out.iterdir()):
        if p.is_file(): z.write(p,p.name)
with zipfile.ZipFile(package) as z: assert z.testzip() is None
print(json.dumps({'validation':'passed','rows':len(d),'package':str(package),'files':len(list(out.iterdir()))}))
