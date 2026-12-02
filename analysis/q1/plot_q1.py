"""Reproduce Q1 charts and findings from the team's PostgreSQL CSV export.
Usage: python plot_q1.py Q1_results.csv output_directory
Requires pandas and matplotlib. No database credentials are needed.
"""
from pathlib import Path
import sys, json, shutil, zipfile
import pandas as pd
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

source=Path(sys.argv[1]).resolve()
out=Path(sys.argv[2]).resolve()
out.mkdir(parents=True, exist_ok=True)
d=pd.read_csv(source, na_values=["NULL"])
order=["ATL","DEN","ORD","SFO"]
colors={"ATL":"#0072B2","DEN":"#E69F00","ORD":"#CC79A7","SFO":"#009E73"}
a=d[d.analysis_level.eq("airport")].set_index("airport").loc[order]
m=d[d.analysis_level.eq("month")].copy()
h=d[d.analysis_level.eq("hour")].copy()
assert len(d)==132 and len(a)==4 and len(m)==48 and len(h)==80
assert int(a.scheduled_departures.sum())==1103642
for col in ["scheduled_departures","cancelled_flights","noncancelled_flights","delay_rate_denominator","delayed_15plus_flights","mean_delay_denominator","missing_delay_flag_count","missing_delay_minutes_count"]:
    for level in ["month","hour"]:
        got=d[d.analysis_level.eq(level)].groupby("airport")[col].sum().reindex(order)
        assert (got.to_numpy()==a[col].to_numpy()).all(), (level,col)
assert (d.scheduled_departures==d.cancelled_flights+d.noncancelled_flights).all()
assert (d.noncancelled_flights==d.delay_rate_denominator+d.missing_delay_flag_count).all()
assert (d.noncancelled_flights==d.mean_delay_denominator+d.missing_delay_minutes_count).all()
assert (d.delayed_15plus_flights<=d.delay_rate_denominator).all()
for value,num,den in [
    ("cancellation_rate_pct","cancelled_flights","scheduled_departures"),
    ("departure_delay_15plus_rate_pct","delayed_15plus_flights","delay_rate_denominator")
]:
    exact=100*d[num]/d[den]
    assert ((d[value]-exact).abs()<=0.0051).all(), value
for airport in order:
    assert set(m.loc[m.airport.eq(airport),"bts_month"].astype(int))==set(range(1,13))
    for level in ["month","hour"]:
        s=d[d.analysis_level.eq(level)&d.airport.eq(airport)]
        reconstructed=np.average(s.mean_nonnegative_dep_delay_min,weights=s.mean_delay_denominator)
        assert abs(reconstructed-a.loc[airport,"mean_nonnegative_dep_delay_min"])<=0.011
plt.rcParams.update({
    "font.family":"DejaVu Sans","font.size":11,
    "axes.titlesize":12,"axes.labelsize":10.5,
    "axes.spines.top":False,"axes.spines.right":False,
    "axes.edgecolor":"#B6BEC8","axes.linewidth":0.7,
    "xtick.labelsize":10,"ytick.labelsize":10,
    "figure.facecolor":"white","axes.facecolor":"white",
    "savefig.facecolor":"white","svg.fonttype":"path"
})
def style(ax):
    ax.set_axisbelow(True)
    ax.grid(axis="y",color="#E5E9EE",linewidth=0.65)
def save(fig,name):
    fig.savefig(out/(name+".png"),dpi=240,bbox_inches="tight")
    fig.savefig(out/(name+".svg"),bbox_inches="tight")
    plt.close(fig)

fig,axs=plt.subplots(1,3,figsize=(14,5))
metrics=[
("departure_delay_15plus_rate_pct","Departures delayed at least 15 minutes","Percent of noncancelled flights\nwith a known delay flag","%"),
("cancellation_rate_pct","Cancelled departures","Percent of all scheduled departures","%"),
("mean_nonnegative_dep_delay_min","Mean nonnegative departure delay","Minutes among noncancelled flights\nwith known delay minutes"," min")
]
for ax,(col,title,ylabel,suffix) in zip(axs,metrics):
    vals=a[col].to_numpy()
    bars=ax.bar(order,vals,color=[colors[k] for k in order],width=.62)
    ax.set_title(title,pad=13)
    ax.set_ylabel(ylabel)
    ax.set_ylim(0,max(vals)*1.25)
    style(ax)
    ax.bar_label(bars,labels=[f"{v:.2f}{suffix}" for v in vals],padding=5,fontsize=10)
fig.suptitle("Q1 | Flight disruption differs across four U.S. airports",fontsize=16,y=.99,weight="bold")
fig.subplots_adjust(top=.80,bottom=.24,wspace=.4)
fig.text(.055,.075,"2025 BTS flight-date cohort: 1,103,642 scheduled departures. Cancellation and delay rates use different denominators.",fontsize=10)
fig.text(.055,.025,"Mean nonnegative delay includes zero-delay flights; early departures contribute zero. Source: team PostgreSQL serving view.",fontsize=9.5,color="#4B5563")
save(fig,"Q1_01_airport_comparison")

fig,axs=plt.subplots(1,2,figsize=(14,5.8))
for airport in order:
    sub=m[m.airport.eq(airport)].sort_values("bts_month")
    for ax,col in zip(axs,["departure_delay_15plus_rate_pct","cancellation_rate_pct"]):
        ax.plot(sub.bts_month,sub[col],color=colors[airport],marker="o",markersize=4,linewidth=2,label=airport)
for ax,title in zip(axs,["Departure delay rate (at least 15 minutes)","Cancellation rate"]):
    ax.set_title(title,pad=12)
    ax.set_xticks(range(1,13),["Jan","Feb","Mar","Apr","May","Jun","Jul","Aug","Sep","Oct","Nov","Dec"],rotation=45)
    ax.set_ylabel("Percent")
    ax.set_xlim(.7,12.3)
    style(ax)
axs[0].set_ylim(0,40)
axs[1].set_ylim(0,6.3)
axs[1].annotate("ATL Jan: 5.23%",xy=(1,5.23),xytext=(2.1,5.8),fontsize=9,color=colors["ATL"],arrowprops={"arrowstyle":"-","color":colors["ATL"],"lw":.8})
axs[1].annotate("ORD Nov: 5.59%",xy=(11,5.59),xytext=(7.3,5.9),fontsize=9,color=colors["ORD"],arrowprops={"arrowstyle":"-","color":colors["ORD"],"lw":.8})
fig.suptitle("Q1 | Disruptions vary by month",fontsize=16,y=.99,weight="bold")
fig.legend(*axs[0].get_legend_handles_labels(),loc="upper center",bbox_to_anchor=(.5,.925),ncol=4,frameon=False)
fig.subplots_adjust(top=.80,bottom=.23,wspace=.24)
fig.text(.065,.065,"Month uses the BTS-reported flight date. Delay rates exclude cancellations; cancellation rates include all scheduled departures.",fontsize=9.5)
fig.text(.065,.025,"Each airport has all 12 months. These are descriptive associations; this chart does not identify the cause of a disruption.",fontsize=9.5,color="#4B5563")
save(fig,"Q1_02_monthly_patterns")

fig,axs=plt.subplots(2,2,figsize=(14,8),sharex=True,sharey=True)
threshold=1000
low_points=[]
for ax,airport in zip(axs.flat,order):
    sub=h[h.airport.eq(airport)].copy()
    sub["hour"]=sub.scheduled_local_hour.astype(int)
    sub=sub.set_index("hour").sort_index()
    full=sub.reindex(range(24))
    main=full.departure_delay_15plus_rate_pct.where(full.delay_rate_denominator.ge(threshold))
    ax.plot(range(24),main,color=colors[airport],marker="o",markersize=4,linewidth=2)
    low=sub[sub.delay_rate_denominator.lt(threshold)]
    for hour,row in low.iterrows():
        y=row.departure_delay_15plus_rate_pct
        n=int(row.delay_rate_denominator)
        ax.scatter([hour],[y],facecolors="white",edgecolors="#B45309",s=65,linewidths=1.7,zorder=5)
        tx=hour+1.3 if hour<2 else hour-3.5 if hour>21 else hour+.4
        ty=y-13 if y>90 else y+10
        ax.annotate(f"n={n:,}",xy=(hour,y),xytext=(tx,ty),fontsize=9,color="#8A450A",arrowprops={"arrowstyle":"-","color":"#8A450A","lw":.7})
        low_points.append({"airport":airport,"hour":int(hour),"delay_denominator":n,"delay_rate_pct":float(y),"scheduled_departures":int(row.scheduled_departures)})
    ax.set_title(airport,color=colors[airport],weight="bold",pad=9)
    ax.set_xlim(-.7,23.7); ax.set_ylim(0,108)
    ax.set_xticks([0,3,6,9,12,15,18,21,23])
    ax.set_yticks([0,20,40,60,80,100])
    style(ax)
for ax in axs[-1,:]:
    ax.set_xlabel("Scheduled departure hour, origin-local time")
for ax in axs[:,0]:
    ax.set_ylabel("Departures delayed at least 15 minutes (%)")
fig.suptitle("Q1 | Delay rates generally rise later in the day",fontsize=16,y=.99,weight="bold")
fig.subplots_adjust(top=.89,bottom=.19,hspace=.32,wspace=.13)
fig.text(.065,.10,"Lines connect hours with at least 1,000 valid noncancelled observations; hollow markers show smaller groups with their actual n.",fontsize=9.5)
fig.text(.065,.065,"This display rule is not a significance test and excludes no flights from the SQL summaries. Blank hours have no observed group",fontsize=9.5,color="#4B5563")
fig.text(.065,.03,"or fall below the line-display threshold. SFO 01:00 has one flight; its 100% rate is not evidence of a stable airport pattern.",fontsize=9.5,color="#4B5563")
save(fig,"Q1_03_hourly_patterns")

# Exact count-weighted rates; do not average rounded group percentages.
periods=[]
for airport in order+["ALL"]:
    part=h if airport=="ALL" else h[h.airport.eq(airport)]
    for label,lo,hi in [("06-09",6,9),("16-21",16,21)]:
        s=part[part.scheduled_local_hour.between(lo,hi)]
        den=int(s.delay_rate_denominator.sum()); delayed=int(s.delayed_15plus_flights.sum())
        periods.append({"airport":airport,"local_hour_window":label,"scheduled_departures":int(s.scheduled_departures.sum()),"delay_denominator":den,"delayed_15plus_flights":delayed,"delay_rate_pct":100*delayed/den if den else None})
periods=pd.DataFrame(periods)
periods.to_csv(out/"Q1_hour_windows.csv",index=False)
a.reset_index().to_csv(out/"Q1_airport_summary.csv",index=False)
m.to_csv(out/"Q1_monthly_summary.csv",index=False)
h.to_csv(out/"Q1_hourly_summary.csv",index=False)
shutil.copyfile(source,out/"Q1_results.csv")
shutil.copyfile(Path(__file__).resolve(),out/"plot_q1.py")

monthly_extremes=[]
for airport in order:
    s=m[m.airport.eq(airport)]
    for metric in ["departure_delay_15plus_rate_pct","cancellation_rate_pct"]:
        hi=s.loc[s[metric].idxmax()];lo=s.loc[s[metric].idxmin()]
        monthly_extremes.append({"airport":airport,"metric":metric,"peak_month":int(hi.bts_month),"peak_pct":float(hi[metric]),"minimum_month":int(lo.bts_month),"minimum_pct":float(lo[metric])})
findings={
"source_file":"Q1_results.csv",
"rows":len(d),"levels":d.analysis_level.value_counts().to_dict(),
"scheduled_departures":int(a.scheduled_departures.sum()),
"cancelled_flights":int(a.cancelled_flights.sum()),
"delay_denominator":int(a.delay_rate_denominator.sum()),
"delayed_15plus_flights":int(a.delayed_15plus_flights.sum()),
"monthly_extremes":monthly_extremes,"hour_windows":periods.to_dict("records"),
"low_sample_hour_groups":low_points,"validation":"All grouping levels reconcile to the airport totals; count identities and exported percentages pass; all monthly groups present."
}
(out/"Q1_findings.json").write_text(json.dumps(findings,indent=2),encoding="utf-8")
early=periods[(periods.airport=="ALL")&(periods.local_hour_window=="06-09")].iloc[0]
late=periods[(periods.airport=="ALL")&(periods.local_hour_window=="16-21")].iloc[0]
report=f"""# Q1: Flight disruption patterns across four U.S. airports in 2025

## Cohort and definitions
The analysis covers {findings["scheduled_departures"]:,} scheduled departures from ATL, DEN, ORD and SFO with a BTS-reported flight date in 2025. All cancellations are retained. The three export levels repeat the same cohort and must not be added together.

Cancellation rate is cancelled flights divided by all scheduled departures. The departure delay rate is noncancelled flights delayed at least 15 minutes divided by noncancelled flights with a known delay flag. Mean nonnegative delay averages known departure-delay minutes among noncancelled flights, includes zeros, and treats early departures as zero. Mean delay among 15-plus-minute delayed flights is a different, conditional metric. All groups have zero missing delay flags and delay-minute values.

## Overall airport comparison
DEN has the highest departure delay rate (25.57%), compared with 25.04% at ORD, 23.54% at ATL and 18.93% at SFO. ORD has the highest cancellation rate (1.73%) and mean nonnegative departure delay (20.50 minutes). Among flights delayed at least 15 minutes, ORD also has the longest mean delay (77.67 minutes). SFO has the lowest delay rate and mean nonnegative delay; its 0.75% cancellation rate is close to DEN's 0.77%.

## Monthly patterns
ATL's delay rate peaks in June (35.09%), while DEN and ORD peak in July (35.75% and 35.46%). SFO peaks in December (25.31%); ORD is also high in December (35.30%). Cancellation peaks differ: ATL in January (5.23%), DEN in July (1.48%), ORD in November (5.59%), and SFO in November (1.86%). These different patterns support examining airport and time together; no weather or operational cause is established by Q1 alone.

## Time of day
Using exact numerator and denominator counts pooled across airports, the delay rate is {early.delay_rate_pct:.2f}% for scheduled local departures from 06:00 through 09:59 ({int(early.delayed_15plus_flights):,}/{int(early.delay_denominator):,}) and {late.delay_rate_pct:.2f}% from 16:00 through 21:59 ({int(late.delayed_15plus_flights):,}/{int(late.delay_denominator):,}), a difference of {late.delay_rate_pct-early.delay_rate_pct:.2f} percentage points. Each airport individually has a higher rate in the later window. This is an observational comparison, not proof that departure time causes delay.

Sparse hours must be interpreted cautiously. SFO 01:00 has one scheduled flight and a 100% delay rate. ORD 23:00 has 114 scheduled flights and 76 noncancelled observations, with a 63.16% delay rate. ORD 00:00 has 110 noncancelled observations. The hourly figure marks these smaller groups separately and does not use them to claim a stable peak.

## Meaning and limitations
Airport, season and local departure hour all provide useful descriptive context for travel planning and operational monitoring. Q2 and Q3 assess weather associations using consistent bins and sample counts. Q1 does not isolate weather, airline mix, route mix or other confounders. Findings apply to four airports and the BTS-covered 2025 cohort, not all airports or future trips.

The analysis keeps flights with extreme delays and the documented source-duration flags. Missing nonstudy-endpoint airport metadata does not remove flight records. Monthly grouping uses BTS flight_date; hourly grouping uses scheduled origin-local departure time. ERA5 weather interpretation belongs to Q2 and Q3.

## Reproducibility and checks
Input: Q1_results.csv, exported from public.q1_departure_summary. The input contains 132 summary rows: 4 airport, 48 monthly and 80 observed hourly groups. No row in the export is an individual flight. All three levels reconcile independently to 1,103,642 departures, 13,716 cancellations, 1,089,926 valid noncancelled delay observations and 261,197 delayed flights. Percentages are checked against their count numerators and denominators. Exported means are rounded to two decimal places, so reconstructed weighted means are approximate.

Run: python plot_q1.py Q1_results.csv OUTPUT_DIRECTORY
Dependencies: pandas, numpy, matplotlib.
PNG files are raster graphics; SVG files are vector graphics. Hour windows use count-weighted rates, not means of group percentages. The 1,000-observation hourly line-display rule is disclosed on the chart, is not a significance test, and retains all flights in exported summaries.
"""
(out/"Q1_findings.md").write_text(report,encoding="utf-8")
zip_path=out.parent/"Q1_analysis_package.zip"
with zipfile.ZipFile(zip_path,"w",compression=zipfile.ZIP_DEFLATED) as z:
    for p in sorted(out.iterdir()):
        if p.is_file():
            z.write(p,p.name)
print(json.dumps(findings,indent=2))
print(json.dumps({"output_directory":str(out),"zip":str(zip_path),"files":[p.name for p in out.iterdir()]}))

