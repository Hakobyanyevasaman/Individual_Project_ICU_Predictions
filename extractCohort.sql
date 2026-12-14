--Use ICD codes to extract all the lung cancer types
SELECT icd_version, icd_code, long_title
FROM `physionet-data.mimiciv_3_1_hosp.d_icd_diagnoses`
WHERE (icd_version = 9 AND STARTS_WITH (icd_code, '162'))
      OR (icd_version = 10 AND STARTS_WITH (icd_code, 'C34'))
ORDER BY icd_version, icd_code;


--Create a table of all the patients with lung cancer admissions
CREATE OR REPLACE TABLE `individualproject2026-27.lung_cancer.lc_icu_stays` AS
WITH lc_admissions AS (
  -- first isolate hospital admissions with at least one lung cancer code
  SELECT
    hadm_id,
    MIN(seq_num) AS lc_best_seq_num,  -- 1, meaning the primary diagnosis was lung cancer 
    STRING_AGG(DISTINCT icd_code ORDER BY icd_code) AS lc_icd_codes, --group all the codes together making a single comma-separated string
    MAX(icd_version) AS icd_version --did the diagnosis use icd-9 or icd-10
  FROM `physionet-data.mimiciv_3_1_hosp.diagnoses_icd`
  WHERE (icd_version = 9  AND STARTS_WITH(icd_code, '162'))
     OR (icd_version = 10 AND STARTS_WITH(icd_code, 'C34'))
  GROUP BY hadm_id
)
SELECT
  ie.subject_id,
  ie.hadm_id,
  ie.stay_id,
  pat.gender,
  pat.anchor_age + (EXTRACT(YEAR FROM adm.admittime) - pat.anchor_year) AS age,
  adm.race,
  adm.insurance,
  adm.admission_type,
  ie.first_careunit,
  adm.admittime,
  adm.dischtime,
  adm.deathtime,
  pat.dod,
  ie.intime,
  ie.outtime,
  ie.los AS icu_los_days,
  DATETIME_DIFF(adm.dischtime, adm.admittime, HOUR) / 24 AS hosp_los_days,
  adm.discharge_location,
  adm.hospital_expire_flag,
  lc.lc_icd_codes,
  lc.icd_version,
  lc.lc_best_seq_num,
  ROW_NUMBER() OVER (PARTITION BY ie.subject_id ORDER BY ie.intime) AS icu_stay_number,
  COUNT(*) OVER (PARTITION BY ie.subject_id) AS n_lc_icu_stays
FROM `physionet-data.mimiciv_3_1_icu.icustays` AS ie
JOIN lc_admissions AS lc
  ON ie.hadm_id = lc.hadm_id
JOIN `physionet-data.mimiciv_3_1_hosp.admissions` AS adm
  ON ie.hadm_id = adm.hadm_id
JOIN `physionet-data.mimiciv_3_1_hosp.patients` AS pat
  ON ie.subject_id = pat.subject_id;

--Flowchart numbers: This gives the numbers for a patient-selection flowchart.
WITH s AS (SELECT * FROM `individualproject2026-27.lung_cancer.lc_icu_stays`)
SELECT 1 AS step, 'ICU stays in a lung cancer admission' AS description, COUNT(*) AS n FROM s
UNION ALL
SELECT 2, 'Patients with at least one such stay', COUNT(DISTINCT subject_id) FROM s
UNION ALL
SELECT 3, 'Patients aged 18 or over', COUNT(DISTINCT subject_id) FROM s WHERE age >= 18
UNION ALL
SELECT 4, 'Keep first ICU stay per patient', COUNT(*) FROM s WHERE age >= 18 AND icu_stay_number = 1
UNION ALL
SELECT 5, 'Alternative: drop patients with repeat stays', COUNT(*) FROM s WHERE age >= 18 AND n_lc_icu_stays = 1
UNION ALL -- we keep patients who have been admitted to icu once only. We drop all the patients who have been ever readmitted.
SELECT 6, 'Optional: first stay lasted 24 h or more', COUNT(*) FROM s WHERE age >= 18 AND icu_stay_number = 1 AND icu_los_days >= 1
ORDER BY step;


--Extracted the cohort based on the flowchart.
CREATE OR REPLACE TABLE `individualproject2026-27.lung_cancer.cohort` AS
SELECT * EXCEPT (icu_stay_number),
  -- outcomes
  hospital_expire_flag AS died_in_hospital,
  IF(dod IS NOT NULL AND DATE_DIFF(dod, DATE(intime), DAY) <= 28, 1, 0) AS died_within_28d, --patients who died within 28 days of ICU admission
  -- time to events, in hours, measured from ICU admission
  DATETIME_DIFF(outtime, intime, HOUR) AS hours_to_icu_discharge,
  DATETIME_DIFF(COALESCE(deathtime, dischtime), intime, HOUR) AS hours_to_hosp_end, --dischtime is sometimes recorded a little later than deathtime due to administrative paperwork delays after a patient passes away.
  -- time already spent in hospital before reaching the ICU
  DATETIME_DIFF(intime, admittime, HOUR) AS hours_hosp_before_icu
FROM `individualproject2026-27.lung_cancer.lc_icu_stays`
WHERE age >= 18;



--descr5iptive statistics
SELECT
  COUNT(*) AS n_patients,
  ROUND(AVG(age), 1) AS age_mean,
  ROUND(STDDEV(age), 1) AS age_sd,
  APPROX_QUANTILES(age, 4) AS age_min_q1_median_q3_max,
  ROUND(100 * COUNTIF(gender = 'F') / COUNT(*), 1) AS pct_female,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital,
  ROUND(100 * AVG(died_within_28d), 1) AS pct_died_within_28d,
  APPROX_QUANTILES(ROUND(icu_los_days, 1), 4) AS icu_los_days_quartiles,
  APPROX_QUANTILES(ROUND(hosp_los_days, 1), 4) AS hosp_los_days_quartiles,
  ROUND(100 * COUNTIF(lc_best_seq_num = 1) / COUNT(*), 1) AS pct_lung_cancer_main_diagnosis,
  ROUND(100 * COUNTIF(icd_version = 9) / COUNT(*), 1) AS pct_coded_icd9
FROM `individualproject2026-27.lung_cancer.cohort`;

SELECT died_in_hospital,
  ROUND(AVG(age), 1) AS age_mean,
  ROUND(STDDEV(age), 1) AS age_sd,
  APPROX_QUANTILES(age, 4) AS age_min_q1_median_q3_max,
  ROUND(100 * COUNTIF(gender = 'F') / COUNT(*), 1) AS pct_female,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital,
  ROUND(100 * AVG(died_within_28d), 1) AS pct_died_within_28d,
  APPROX_QUANTILES(ROUND(icu_los_days, 1), 4) AS icu_los_days_quartiles,
  APPROX_QUANTILES(ROUND(hosp_los_days, 1), 4) AS hosp_los_days_quartiles,
  ROUND(100 * COUNTIF(lc_best_seq_num = 1) / COUNT(*), 1) AS pct_lung_cancer_main_diagnosis,
  ROUND(100 * COUNTIF(icd_version = 9) / COUNT(*), 1) AS pct_coded_icd9
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY died_in_hospital;


--percentages of cohorts of death grouped by race, gender, insurance, discharge_location, 
SELECT insurance,
  COUNT(*) AS n,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_cohort,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY insurance
ORDER BY n DESC;

SELECT gender,
  COUNT(*) AS n,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_cohort,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY gender
ORDER BY n DESC;

SELECT race,
  COUNT(*) AS n,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_cohort,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY race
ORDER BY n DESC;


SELECT discharge_location,
  COUNT(*) AS n,
  ROUND(100 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS pct_of_cohort,
  ROUND(100 * AVG(died_in_hospital), 1) AS pct_died_in_hospital
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY discharge_location
ORDER BY n DESC;


--which lung cancer do the patients have grouped by the icd codes
SELECT
  TRIM(code) AS icd_code, --trim gets rid of spaces in a string
  d.long_title,
  COUNT(*) AS n_patients
FROM `individualproject2026-27.lung_cancer.cohort` AS c
CROSS JOIN UNNEST(SPLIT(c.lc_icd_codes, ',')) AS code
JOIN `physionet-data.mimiciv_3_1_hosp.d_icd_diagnoses` AS d
  ON d.icd_code = TRIM(code) AND d.icd_version = c.icd_version
GROUP BY icd_code, d.long_title
ORDER BY n_patients DESC;


--n_event_within_first_24h matters for my 24-hour prediction idea: patients who die or leave within 24 hours of ICU admission cannot be predicted "at 24 hours", so i will likely exclude them.
SELECT
  died_in_hospital,
  COUNT(*) AS n,
  APPROX_QUANTILES(hours_to_icu_discharge, 4) AS hours_to_icu_discharge_quartiles,
  APPROX_QUANTILES(hours_to_hosp_end, 4) AS hours_to_death_or_discharge_quartiles,
  APPROX_QUANTILES(hours_hosp_before_icu, 4) AS hours_in_hospital_before_icu_quartiles,
  COUNTIF(hours_to_hosp_end <= 24) AS n_event_within_first_24h
FROM `individualproject2026-27.lung_cancer.cohort`
GROUP BY died_in_hospital;


CREATE OR REPLACE TABLE `individualproject2026-27.lung_cancer.chartevents_cohort` AS
SELECT ce.stay_id, ce.charttime, ce.itemid, ce.valuenum, ce.valueuom
FROM `physionet-data.mimiciv_3_1_icu.chartevents` AS ce
JOIN `individualproject2026-27.lung_cancer.cohort` AS c
  ON ce.stay_id = c.stay_id;

CREATE OR REPLACE TABLE `individualproject2026-27.lung_cancer.labevents_cohort` AS
SELECT
  c.stay_id,
  le.subject_id,
  le.hadm_id,
  le.charttime,   -- when the sample was taken
  le.storetime,   -- when the result became available
  le.itemid,
  le.valuenum,
  le.valueuom,
  le.flag         -- 'abnormal' or empty
FROM `physionet-data.mimiciv_3_1_hosp.labevents` AS le
JOIN `individualproject2026-27.lung_cancer.cohort` AS c
  ON le.subject_id = c.subject_id
 AND le.charttime >= DATETIME_SUB(c.admittime, INTERVAL 24 HOUR)
 AND le.charttime <= c.dischtime;


SELECT COUNT(*) AS n_rows,
       COUNT(DISTINCT stay_id) AS n_stays
FROM `individualproject2026-27.lung_cancer.chartevents_cohort`;



 -- ICU measurements, first 24 h of the ICU stay
SELECT
  v.itemid,
  d.label,
  d.category,
  COUNT(DISTINCT v.stay_id) AS n_patients,
  ROUND(100 * COUNT(DISTINCT v.stay_id) / (SELECT COUNT(*) FROM `individualproject2026-27.lung_cancer.cohort`), 1) AS pct_patients
FROM `individualproject2026-27.lung_cancer.chartevents_cohort` AS v
JOIN `individualproject2026-27.lung_cancer.cohort` AS c
  ON v.stay_id = c.stay_id
JOIN `physionet-data.mimiciv_3_1_icu.d_items` AS d
  ON v.itemid = d.itemid
WHERE v.charttime >= c.intime
  AND v.charttime < DATETIME_ADD(c.intime, INTERVAL 24 HOUR)
GROUP BY v.itemid, d.label, d.category
ORDER BY n_patients DESC
LIMIT 100;


-- Labs, from 6 h before to 24 h after ICU admission (a common 'first day' window)
SELECT
  l.itemid,
  d.label,
  d.fluid,
  COUNT(DISTINCT l.stay_id) AS n_patients,
  ROUND(100 * COUNT(DISTINCT l.stay_id) / (SELECT COUNT(*) FROM `individualproject2026-27.lung_cancer.cohort`), 1) AS pct_patients
FROM `individualproject2026-27.lung_cancer.labevents_cohort` AS l
JOIN `individualproject2026-27.lung_cancer.cohort` AS c
  ON l.stay_id = c.stay_id
JOIN `physionet-data.mimiciv_3_1_hosp.d_labitems` AS d
  ON l.itemid = d.itemid
WHERE l.charttime >= DATETIME_SUB(c.intime, INTERVAL 6 HOUR)
  AND l.charttime < DATETIME_ADD(c.intime, INTERVAL 24 HOUR)
GROUP BY l.itemid, d.label, d.fluid
ORDER BY n_patients DESC
LIMIT 100;


SELECT
  v.itemid,
  DIV(DATETIME_DIFF(v.charttime, c.intime, HOUR), 24) + 1 AS icu_day,
  COUNT(DISTINCT v.stay_id) AS n_patients_measured,
  COUNT(*) AS n_measurements
FROM `individualproject2026-27.lung_cancer.chartevents_cohort` AS v
JOIN `individualproject2026-27.lung_cancer.cohort` AS c
  USING (stay_id)
WHERE v.itemid IN (220045, 220050, 220179, 220210, 220277, 223761, 223762)
  AND v.charttime >= c.intime
  AND v.charttime < LEAST(c.outtime, DATETIME_ADD(c.intime, INTERVAL 7 DAY))
GROUP BY v.itemid, icu_day
ORDER BY v.itemid, icu_day;


CREATE OR REPLACE TABLE `individualproject2026-27.lung_cancer.note_timing` AS
WITH notes AS (
  SELECT note_id, hadm_id, note_type, charttime, storetime
  FROM `physionet-data.mimiciv_note.discharge`
  UNION ALL
  SELECT note_id, hadm_id, note_type, charttime, storetime
  FROM `physionet-data.mimiciv_note.radiology`
)
SELECT
  c.subject_id,
  c.stay_id,
  n.note_id,
  n.note_type,             -- 'DS' = discharge summary, 'RR' = radiology report
  n.charttime,
  n.storetime,
  COALESCE(n.storetime, n.charttime) AS available_time,
  DATETIME_DIFF(COALESCE(n.storetime, n.charttime), c.intime, HOUR)    AS hrs_from_icu_admit,
  DATETIME_DIFF(COALESCE(n.storetime, n.charttime), c.outtime, HOUR)   AS hrs_from_icu_discharge,
  DATETIME_DIFF(COALESCE(n.storetime, n.charttime), c.dischtime, HOUR) AS hrs_from_hosp_discharge
FROM `individualproject2026-27.lung_cancer.cohort` AS c
JOIN notes AS n
  ON n.hadm_id = c.hadm_id;


SELECT
  note_type,
  COUNT(*) AS n_notes,
  COUNT(DISTINCT stay_id) AS n_patients_with_note,
  COUNTIF(storetime IS NULL) AS n_missing_storetime,
  APPROX_QUANTILES(hrs_from_icu_admit, 4)      AS hrs_from_icu_admit_quartiles,
  APPROX_QUANTILES(hrs_from_icu_discharge, 4)  AS hrs_from_icu_discharge_quartiles,
  APPROX_QUANTILES(hrs_from_hosp_discharge, 4) AS hrs_from_hosp_discharge_quartiles,
  ROUND(100 * COUNTIF(hrs_from_icu_admit BETWEEN 0 AND 24) / COUNT(*), 1) AS pct_in_first_24h_of_icu,
  ROUND(100 * COUNTIF(hrs_from_icu_discharge < 0) / COUNT(*), 1)          AS pct_before_icu_discharge,
  ROUND(100 * COUNTIF(hrs_from_hosp_discharge < 0) / COUNT(*), 1)         AS pct_before_hosp_discharge
FROM `individualproject2026-27.lung_cancer.note_timing`
GROUP BY note_type;
