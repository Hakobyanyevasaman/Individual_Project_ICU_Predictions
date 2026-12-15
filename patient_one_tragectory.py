from google.colab import auth
auth.authenticate_user()
from google.cloud import bigquery
client = bigquery.Client(project="individualproject2026-27")

import matplotlib.pyplot as plt
PATIENT = 14628781   

tr = client.query(f"""
SELECT hadm_id, eventtype, careunit, intime, outtime
FROM `physionet-data.mimiciv_3_1_hosp.transfers`
WHERE subject_id = {PATIENT}
ORDER BY intime
""").to_dataframe()
print(tr)   

t0 = tr.intime.min()
tr["start"] = (tr.intime - t0).dt.total_seconds()/86400
tr["end"]   = (tr.outtime - t0).dt.total_seconds()/86400
def lane(u):
    u = str(u)
    if "Emergency" in u: return "ED"
    if "ICU" in u or "Intensive" in u: return "ICU"
    if u in ("None", "nan", "Discharge Lounge", "UNKNOWN"): return "Out"
    return "Ward"
tr["lane"] = tr.careunit.map(lane)

lanes = ["ED", "Ward", "ICU"]
colors = {"ED":"#f4a261", "Ward":"#2a9d8f", "ICU":"#e63946"}
fig, ax = plt.subplots(figsize=(12, 3))
prev = None
for _, r in tr[(tr.lane != "Out") & tr.outtime.notna()].iterrows():
    y = lanes.index(r.lane)
    ax.barh(y, r.end - r.start, left=r.start, color=colors[r.lane], height=0.5)
    if prev is not None:
        ax.plot([prev[0], r.start], [prev[1], y], color="grey", lw=0.8)
    prev = (r.end, y)
ax.set_yticks(range(len(lanes))); ax.set_yticklabels(lanes)
ax.set_xlabel("Days since first admission")
# shade each hospital admission
for i, (h, g) in enumerate(tr.dropna(subset=["hadm_id"]).groupby("hadm_id", sort=False)):
    ax.axvspan(g.start.min(), g.end.max(), color="grey", alpha=0.12)
    ax.text(g.start.min(), 2.6, f"Admission {i+1}", fontsize=8)

    
# ICU episodes: label only when the patient enters ICU from somewhere else
seq = tr[tr.lane != "Out"].reset_index(drop=True)
new_icu = seq[(seq.lane == "ICU") & (seq.lane.shift() != "ICU")]
for k, (_, r) in enumerate(new_icu.iterrows()):
    label = "ICU admission" if k == 0 else f"ICU readmission {k}"
    ax.annotate(label, xy=(r.start, 2.25), xytext=(r.start, 3.05),
                arrowprops=dict(arrowstyle="->", lw=0.8), fontsize=8, ha="center")

# mark death, if any
d = client.query(f"""
SELECT MAX(deathtime) AS deathtime
FROM `physionet-data.mimiciv_3_1_hosp.admissions`
WHERE subject_id = {PATIENT}
""").to_dataframe()

ax.set_ylim(-0.6, 3.3)
if d.deathtime.notna().any():
    death_day = (d.deathtime.iloc[0] - t0).total_seconds() / 86400
    ax.axvline(death_day, color="black", ls="--")
    ax.text(death_day, 3.0, " Death", fontsize=8)

plt.tight_layout(); plt.show()


import pandas as pd, numpy as np, matplotlib.pyplot as plt
STAY = 36613436   
ITEMS = {  # name: itemid   (chart = vitals, lab = labs)
    "Respiratory rate": 220210, "Heart rate": 220045, "Systolic BP (non-invasive)": 220179,
    "Glucose": 50931, "Potassium": 50971, "Lymphocytes (%)": 51244}
ids = ",".join(str(i) for i in ITEMS.values())
P = "individualproject2026-27.lung_cancer"

# 1. this stay's measurements, as hours since ICU admission
ev = client.query(f"""
WITH c AS (SELECT stay_id, intime, outtime FROM `{P}.cohort` WHERE stay_id = {STAY})
SELECT e.itemid, DATETIME_DIFF(e.charttime, c.intime, MINUTE)/60 AS hr, e.valuenum
FROM `{P}.chartevents_cohort` e JOIN c USING (stay_id)
WHERE e.itemid IN ({ids}) AND e.valuenum IS NOT NULL AND e.charttime BETWEEN c.intime AND c.outtime
UNION ALL
SELECT l.itemid, DATETIME_DIFF(l.charttime, c.intime, MINUTE)/60, l.valuenum
FROM `{P}.labevents_cohort` l JOIN c USING (stay_id)
WHERE l.itemid IN ({ids}) AND l.valuenum IS NOT NULL AND l.charttime BETWEEN c.intime AND c.outtime
""").to_dataframe()

# 2. cohort mean and SD for each variable (for the colours)
stats = client.query(f"""
SELECT itemid, AVG(valuenum) mu, STDDEV(valuenum) sd FROM `{P}.chartevents_cohort` WHERE itemid IN ({ids}) GROUP BY itemid
UNION ALL
SELECT itemid, AVG(valuenum), STDDEV(valuenum) FROM `{P}.labevents_cohort` WHERE itemid IN ({ids}) GROUP BY itemid
""").to_dataframe().set_index("itemid")

# 3. build hourly rows: value row + recency row per variable
ev["hour"] = ev.hr.astype(float).astype(int)
H = int(ev.hour.max()) + 1
rows, heights = [], []
for name, iid in ITEMS.items():
    s = ev[ev.itemid == iid].groupby("hour").valuenum.mean().reindex(range(H))
    measured = s.notna().values
    z = ((s - stats.loc[iid, "mu"]) / stats.loc[iid, "sd"]).ffill()
    last = pd.Series(np.where(measured, np.arange(H), np.nan)).ffill()
    since = np.arange(H) - last.values                  # hours since last measurement
    rows += [z.values, 1.2 * np.exp(-since / 4)]        # recency: 1.2 just measured, fades over ~4 h
    heights += [1, 0.25]                                # thick value band, thin recency band

# 4. draw
C = np.ma.masked_invalid(np.vstack(rows))
y = np.concatenate([[0], np.cumsum(heights)])
fig, ax = plt.subplots(figsize=(10, 5))
m = ax.pcolormesh(np.arange(H + 1), y, C, cmap="coolwarm", vmin=-1.2, vmax=1.2)
ax.invert_yaxis()
ax.set_yticks([(y[2*i] + y[2*i+1]) / 2 for i in range(len(ITEMS))]); ax.set_yticklabels(ITEMS.keys())
ax.set_xlabel("Time since ICU admission (hours)"); fig.colorbar(m, ax=ax)
plt.tight_layout(); plt.show()


import pandas as pd, numpy as np, matplotlib.pyplot as plt
STAY = 35489917   
ITEMS = {  # name: itemid   (chart = vitals, lab = labs)
    "Respiratory rate": 220210, "Heart rate": 220045, "Systolic BP (non-invasive)": 220179,
    "Glucose": 50931, "Potassium": 50971, "Lymphocytes (%)": 51244}
ids = ",".join(str(i) for i in ITEMS.values())
P = "individualproject2026-27.lung_cancer"

# 1. this stay's measurements, as hours since ICU admission
ev = client.query(f"""
WITH c AS (SELECT stay_id, intime, outtime FROM `{P}.cohort` WHERE stay_id = {STAY})
SELECT e.itemid, DATETIME_DIFF(e.charttime, c.intime, MINUTE)/60 AS hr, e.valuenum
FROM `{P}.chartevents_cohort` e JOIN c USING (stay_id)
WHERE e.itemid IN ({ids}) AND e.valuenum IS NOT NULL AND e.charttime BETWEEN c.intime AND c.outtime
UNION ALL
SELECT l.itemid, DATETIME_DIFF(l.charttime, c.intime, MINUTE)/60, l.valuenum
FROM `{P}.labevents_cohort` l JOIN c USING (stay_id)
WHERE l.itemid IN ({ids}) AND l.valuenum IS NOT NULL AND l.charttime BETWEEN c.intime AND c.outtime
""").to_dataframe()

# 2. cohort mean and SD for each variable (for the colours)
stats = client.query(f"""
SELECT itemid, AVG(valuenum) mu, STDDEV(valuenum) sd FROM `{P}.chartevents_cohort` WHERE itemid IN ({ids}) GROUP BY itemid
UNION ALL
SELECT itemid, AVG(valuenum), STDDEV(valuenum) FROM `{P}.labevents_cohort` WHERE itemid IN ({ids}) GROUP BY itemid
""").to_dataframe().set_index("itemid")

# 3. build hourly rows: value row + recency row per variable
ev["hour"] = ev.hr.astype(float).astype(int)
H = int(ev.hour.max()) + 1
rows, heights = [], []
for name, iid in ITEMS.items():
    s = ev[ev.itemid == iid].groupby("hour").valuenum.mean().reindex(range(H))
    measured = s.notna().values
    z = ((s - stats.loc[iid, "mu"]) / stats.loc[iid, "sd"]).ffill()
    last = pd.Series(np.where(measured, np.arange(H), np.nan)).ffill()
    since = np.arange(H) - last.values                  # hours since last measurement
    rows += [z.values, 1.2 * np.exp(-since / 4)]        # recency: 1.2 just measured, fades over ~4 h
    heights += [1, 0.25]                                # thick value band, thin recency band

# 4. draw
C = np.ma.masked_invalid(np.vstack(rows))
y = np.concatenate([[0], np.cumsum(heights)])
fig, ax = plt.subplots(figsize=(10, 5))
m = ax.pcolormesh(np.arange(H + 1), y, C, cmap="coolwarm", vmin=-1.2, vmax=1.2)
ax.invert_yaxis()
ax.set_yticks([(y[2*i] + y[2*i+1]) / 2 for i in range(len(ITEMS))]); ax.set_yticklabels(ITEMS.keys())
ax.set_xlabel("Time since ICU admission (hours)"); fig.colorbar(m, ax=ax)
plt.tight_layout(); plt.show()
