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
