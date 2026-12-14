from google.colab import auth
auth.authenticate_user()
from google.cloud import bigquery
import matplotlib.pyplot as plt
import numpy as np
client = bigquery.Client(project="individualproject2026-27")

# ICU death
df = client.query("""
SELECT stay_id, subject_id, icu_los_days, hosp_los_days, died_in_hospital,
  IF(deathtime IS NOT NULL
     AND deathtime >= intime
     AND deathtime <= DATETIME_ADD(outtime, INTERVAL 6 HOUR), 1, 0) AS died_in_icu
FROM `individualproject2026-27.lung_cancer.cohort`
""").to_dataframe()
print(df["icu_los_days"].describe())
print(df["died_in_icu"].value_counts())
print(round(df["died_in_icu"].mean() * 100, 1), "% died in ICU")

# Histogram of the LOS distribution
los = df["icu_los_days"]
plt.figure(figsize=(8,4))
plt.hist(los, bins=60, range=(0, 30))
plt.axvline(los.median(), color="black", ls="--", label=f"median {los.median():.1f} d")
plt.xlabel("ICU length of stay (days)"); plt.ylabel("Number of ICU stays")
plt.title(f"ICU LOS, lung cancer cohort (n={len(df)})"); plt.legend()
plt.show()
print((los > 30).sum(), "stays longer than 30 days not shown")

# Log scale to show the stays longer than 30 days
plt.hist(los, bins=np.logspace(np.log10(0.05), np.log10(los.max()), 50))
plt.xscale("log"); plt.xlabel("ICU LOS (days, log scale)"); plt.ylabel("Stays"); plt.show()

# Survived vs died in ICU
for flag, name in [(0, "Survived ICU"), (1, "Died in ICU")]:
    plt.hist(df.loc[df.died_in_icu == flag, "icu_los_days"], bins=60, range=(0, 30), alpha=0.5, label=name, density=True)
plt.xlabel("ICU LOS (days)"); plt.ylabel("Density"); plt.legend(); plt.show()
