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


