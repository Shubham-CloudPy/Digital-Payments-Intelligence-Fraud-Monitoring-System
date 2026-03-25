SELECT table_name
FROM information_schema.tables
WHERE table_schema = 'public';

-- ============================================================
-- SECTION A: TABLE DEFINITIONS
-- ============================================================

DROP TABLE IF EXISTS fraud_data CASCADE;
CREATE TABLE fraud_data (
    transaction_id       TEXT PRIMARY KEY,
    timestamp            TIMESTAMP,
    agent_type           TEXT,        -- bot | dormant | fraud | impatient | normal
    status               TEXT,        -- success | failed
    fraud_score          NUMERIC(5,2),
    attempt_count        INTEGER,
    attempt_count_capped INTEGER,
    device_fingerprint   TEXT,
    ip_address           TEXT,
    upi_app              TEXT,
    error_code           TEXT,
    is_night_transaction BOOLEAN,
    is_weekend           BOOLEAN,
    hour                 SMALLINT,
    day_of_week          SMALLINT,    -- 0=Mon … 6=Sun
    fraud_reason_count   SMALLINT,
    agent_type_encoded   SMALLINT
);

DROP TABLE IF EXISTS upi_2024 CASCADE;
CREATE TABLE upi_2024 (
    transaction_id       TEXT PRIMARY KEY,
    timestamp            TIMESTAMP,
    sender_bank          TEXT,
    receiver_bank        TEXT,
    transaction_type     TEXT,        -- P2P | P2M | Recharge | Bill
    amount_inr           NUMERIC(12,2),
    fraud_flag           BOOLEAN,
    state                TEXT,
    network_type         TEXT,
    upi_app              TEXT,
    hour_of_day          SMALLINT,
    day_of_week          SMALLINT,
    is_weekend           BOOLEAN,
    is_night             BOOLEAN
);

DROP TABLE IF EXISTS npci_upi CASCADE;
CREATE TABLE npci_upi (
    month_date           DATE PRIMARY KEY,
    month_label          TEXT,
    total_volume_cr      NUMERIC(10,2),
    total_value_cr       NUMERIC(14,2),
    p2p_volume_cr        NUMERIC(10,2),
    p2p_value_cr         NUMERIC(14,2),
    p2m_volume_cr        NUMERIC(10,2),
    p2m_value_cr         NUMERIC(14,2),
    avg_txn_value        NUMERIC(10,2)
);

DROP TABLE IF EXISTS employee_data CASCADE;
CREATE TABLE employee_data (
    employee_id          TEXT PRIMARY KEY,
    name                 TEXT,
    department           TEXT,
    designation          TEXT,
    date_of_joining      DATE,
    tenure_years         NUMERIC(4,1),
    status               TEXT,        -- active | inactive | terminated
    salary               INTEGER,
    work_mode            TEXT,        -- onsite | remote | hybrid
    phone                TEXT,
    adhar_masked         TEXT
);


-- ============================================================
-- SECTION B: INDEXES (Critical for 250K-row performance)
-- ============================================================

-- Beginner note: An index is like a book's table of contents.
-- Without it, PostgreSQL reads every row to find matches.
-- With it, it jumps directly to the right rows.

CREATE INDEX idx_fraud_agent       ON fraud_data(agent_type);
CREATE INDEX idx_fraud_device      ON fraud_data(device_fingerprint);
CREATE INDEX idx_fraud_score       ON fraud_data(fraud_score);
CREATE INDEX idx_fraud_timestamp   ON fraud_data(timestamp);
CREATE INDEX idx_upi_flag          ON upi_2024(fraud_flag);
CREATE INDEX idx_upi_bank          ON upi_2024(sender_bank);
CREATE INDEX idx_upi_state         ON upi_2024(state);
CREATE INDEX idx_upi_timestamp     ON upi_2024(timestamp);
CREATE INDEX idx_emp_dept          ON employee_data(department);
CREATE INDEX idx_emp_status        ON employee_data(status);

-- ============================================================
-- SECTION C: BASIC BUSINESS QUESTIONS (Q1–Q15 from Phase 3)
-- ============================================================

-- ── Q1: Agent failure rates with statistical summary ─────────

SELECT
    agent_type,
    COUNT(*)                                      AS total_transactions,
    SUM(CASE WHEN status = 'failed' THEN 1 END)   AS failed_count,
    ROUND(100.0 * SUM(CASE WHEN status = 'failed' THEN 1 END) / COUNT(*), 1)
                                                  AS failure_rate_pct,
    ROUND(AVG(fraud_score), 2)                    AS avg_fraud_score,
    ROUND(PERCENTILE_CONT(0.5) WITHIN GROUP
          (ORDER BY fraud_score), 2)              AS median_fraud_score,
    ROUND(STDDEV(fraud_score), 2)                 AS stddev_fraud_score
FROM fraud_data_20251225_004640
GROUP BY agent_type
ORDER BY failure_rate_pct DESC;

-- ── Q2: Fraud score by hour with risk window classification ──

SELECT
    hour,
    COUNT(*)                                      AS transaction_count,
    ROUND(AVG(fraud_score), 2)                    AS avg_fraud_score,
    MAX(fraud_score)                              AS max_fraud_score,
    COUNT(CASE WHEN fraud_score > 30 THEN 1 END)  AS suspicious_count,
    CASE
        WHEN hour BETWEEN 0  AND 5  THEN 'Late Night (HIGH RISK)'
        WHEN hour BETWEEN 12 AND 14 THEN 'Noon Window (HIGH RISK)'
        WHEN hour BETWEEN 22 AND 23 THEN 'Late Evening (MEDIUM RISK)'
        ELSE 'Normal Hours'
    END                                           AS risk_window
FROM fraud_data
GROUP BY hour
ORDER BY avg_fraud_score DESC;

-- ── Q3: UPI app comparison — platform-agnostic fraud? ────────

SELECT
    upi_app,
    COUNT(*)                                              AS total_txns,
    SUM(CASE WHEN status = 'failed' THEN 1 END)           AS failed_count,
    ROUND(100.0 * SUM(CASE WHEN status = 'failed'
                           THEN 1 END) / COUNT(*), 1)     AS failure_rate_pct,
    ROUND(AVG(fraud_score), 2)                            AS avg_fraud_score
FROM fraud_data
GROUP BY upi_app
ORDER BY failure_rate_pct DESC;

-- ── Q4: High-volume device fingerprints ──────────────────────

SELECT
    device_fingerprint,
    COUNT(*)                                              AS total_txns,
    COUNT(DISTINCT ip_address)                            AS unique_ips,
    SUM(CASE WHEN fraud_score > 30 THEN 1 END)            AS suspicious_txns,
    ROUND(AVG(fraud_score), 1)                            AS avg_fraud_score,
    CASE
        WHEN COUNT(*) > 200 AND
             COUNT(DISTINCT ip_address) = 1 AND
             AVG(fraud_score) > 50 THEN '🚨 BLOCK IMMEDIATELY'
        WHEN COUNT(*) > 100 AND
             COUNT(DISTINCT ip_address) = 1 THEN '⚠️  INVESTIGATE'
        ELSE '👁  MONITOR'
    END                                                   AS recommended_action
FROM fraud_data
GROUP BY device_fingerprint
HAVING COUNT(*) >= 10
ORDER BY suspicious_txns DESC
LIMIT 20;

-- ── Q5: attempt_count vs fraud_score correlation ─────────────

SELECT
    CASE
        WHEN attempt_count_capped BETWEEN 0  AND 10  THEN '1–10'
        WHEN attempt_count_capped BETWEEN 11 AND 50  THEN '11–50'
        WHEN attempt_count_capped BETWEEN 51 AND 100 THEN '51–100'
        ELSE '100+'
    END                                                   AS attempt_bucket,
    COUNT(*)                                              AS txn_count,
    ROUND(AVG(fraud_score), 2)                            AS avg_fraud_score,
    ROUND(AVG(CASE WHEN status = 'failed' THEN 1.0
                   ELSE 0.0 END) * 100, 1)                AS failure_rate_pct
FROM fraud_data
GROUP BY attempt_bucket
ORDER BY attempt_bucket;


-- ── Q6–Q7: UPI NPCI market growth ────────────────────────────

SELECT
    EXTRACT(YEAR FROM month_date)                         AS year,
    ROUND(SUM(total_volume_cr), 0)                        AS total_vol_cr,
    ROUND(SUM(total_value_cr) / 1000, 0)                  AS total_val_thousand_cr,
    ROUND(
        100.0 * (SUM(total_volume_cr) -
                 LAG(SUM(total_volume_cr))
                 OVER (ORDER BY EXTRACT(YEAR FROM month_date)))
              / NULLIF(LAG(SUM(total_volume_cr))
                       OVER (ORDER BY EXTRACT(YEAR FROM month_date)), 0)
    , 1)                                                  AS yoy_growth_pct
FROM npci_upi
GROUP BY EXTRACT(YEAR FROM month_date)
ORDER BY year;

-- P2M tipping point month
SELECT
    month_label,
    ROUND(p2p_volume_cr, 1)                               AS p2p_vol,
    ROUND(p2m_volume_cr, 1)                               AS p2m_vol,
    ROUND(p2m_volume_cr - p2p_volume_cr, 1)               AS p2m_lead,
    CASE WHEN p2m_volume_cr > p2p_volume_cr
         THEN '✅ P2M LEADS' ELSE '— P2P leads' END        AS status
FROM npci_upi
ORDER BY month_date;


-- ── Q8–Q10: HR workforce analysis ────────────────────────────

SELECT
    department,
    COUNT(*)                                              AS total_staff,
    SUM(CASE WHEN status = 'active'     THEN 1 END)       AS active,
    SUM(CASE WHEN status = 'terminated' THEN 1 END)       AS terminated,
    ROUND(100.0 * SUM(CASE WHEN status = 'active'
                           THEN 1 END) / COUNT(*), 1)     AS active_rate_pct,
    ROUND(100.0 * SUM(CASE WHEN status = 'terminated'
                           THEN 1 END) / COUNT(*), 1)     AS termination_rate_pct,
    ROUND(AVG(CASE WHEN status = 'active'
                   THEN salary END))                      AS avg_active_salary
FROM employee_data
GROUP BY department
ORDER BY active_rate_pct;

-- Loyal employees with 3+ years tenure
SELECT name, designation, department, tenure_years, salary,
       'PRIORITY RETENTION — DO NOT LOSE'               AS flag
FROM employee_data
WHERE status = 'active'
  AND tenure_years >= 3
ORDER BY tenure_years DESC;


-- ── Q11–Q14: 2024 UPI transaction risk ───────────────────────

-- Fraud by transaction type
SELECT
    transaction_type,
    COUNT(*)                                              AS total_txns,
    SUM(fraud_flag::INT)                                  AS fraud_count,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3)     AS fraud_rate_pct,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END), 0)
                                                          AS avg_fraud_amt,
    ROUND(AVG(CASE WHEN NOT fraud_flag THEN amount_inr END), 0)
                                                          AS avg_clean_amt,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END) -
          AVG(CASE WHEN NOT fraud_flag THEN amount_inr END), 0)
                                                          AS fraud_premium_rs
FROM upi_2024
GROUP BY transaction_type
ORDER BY fraud_rate_pct DESC;

-- Geographic fraud: top states
SELECT
    state,
    COUNT(*)                                              AS total_txns,
    SUM(fraud_flag::INT)                                  AS fraud_count,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3)     AS fraud_rate_pct,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END), 0)
                                                          AS avg_fraud_amt
FROM upi_2024
GROUP BY state
ORDER BY fraud_count DESC
LIMIT 15;

-- Peak fraud windows: day × hour heatmap
SELECT
    TO_CHAR(timestamp, 'Dy')                              AS day_name,
    EXTRACT(HOUR FROM timestamp)::INT                     AS hour_of_day,
    COUNT(*)                                              AS total_txns,
    SUM(fraud_flag::INT)                                  AS fraud_count,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 4)     AS fraud_rate_pct
FROM upi_2024
GROUP BY day_name, hour_of_day
ORDER BY fraud_rate_pct DESC
LIMIT 20;


-- ============================================================
-- SECTION D: ADVANCED POSTGRESQL — WINDOW FUNCTIONS & CTEs
-- (This is what separates junior from senior SQL analysts)
-- ============================================================

-- ── D1: Running total of UPI volume month-over-month ─────────
--
-- What is a window function?
-- Imagine you want the running total of sales each month.
-- A GROUP BY would collapse all rows. A window function
-- keeps every row but adds a cumulative calculation alongside it.
-- The OVER(ORDER BY ...) clause defines the "window" of rows.

SELECT
    month_label,
    ROUND(total_volume_cr, 1)                             AS monthly_vol,
    ROUND(SUM(total_volume_cr)
          OVER (ORDER BY month_date), 1)                  AS running_total,
    ROUND(LAG(total_volume_cr)
          OVER (ORDER BY month_date), 1)                  AS prev_month_vol,
    ROUND(total_volume_cr -
          LAG(total_volume_cr)
          OVER (ORDER BY month_date), 1)                  AS mom_change,
    ROUND(100.0 * (total_volume_cr -
          LAG(total_volume_cr) OVER (ORDER BY month_date))
          / NULLIF(LAG(total_volume_cr)
                   OVER (ORDER BY month_date), 0), 1)     AS mom_growth_pct
FROM npci_upi
ORDER BY month_date;


-- ── D2: Rank devices by fraud risk using DENSE_RANK ──────────

WITH device_risk AS (
    SELECT
        device_fingerprint,
        COUNT(*)                                          AS total_txns,
        COUNT(DISTINCT ip_address)                        AS unique_ips,
        ROUND(AVG(fraud_score), 1)                        AS avg_score,
        SUM(CASE WHEN fraud_score > 30 THEN 1 END)        AS suspicious_txns,
        -- Composite risk score: higher = more dangerous
        (AVG(fraud_score) * 0.5 +
         CASE WHEN COUNT(DISTINCT ip_address) = 1
              THEN 20 ELSE 0 END +
         COUNT(*) * 0.1)                                  AS composite_risk
    FROM fraud_data
    GROUP BY device_fingerprint
    HAVING COUNT(*) >= 5
)
SELECT
    device_fingerprint,
    total_txns,
    unique_ips,
    avg_score,
    suspicious_txns,
    ROUND(composite_risk, 1)                              AS composite_risk_score,
    DENSE_RANK() OVER (ORDER BY composite_risk DESC)      AS risk_rank,
    NTILE(4) OVER (ORDER BY composite_risk DESC)          AS risk_quartile
    -- risk_quartile: 1 = top 25% most dangerous
FROM device_risk
ORDER BY risk_rank
LIMIT 25;


-- ── D3: 3-month rolling average fraud rate (trend smoothing) ─
--
-- Raw monthly fraud rates are noisy (random fluctuation).
-- A rolling average smooths out the noise so you can see
-- the true underlying trend — widely used in financial analysis.

WITH monthly_fraud AS (
    SELECT
        DATE_TRUNC('month', timestamp)                    AS month,
        COUNT(*)                                          AS total_txns,
        SUM(fraud_flag::INT)                              AS fraud_count,
        ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 4) AS monthly_fraud_rate
    FROM upi_2024
    GROUP BY DATE_TRUNC('month', timestamp)
)
SELECT
    TO_CHAR(month, 'Mon YYYY')                            AS month_label,
    total_txns,
    fraud_count,
    monthly_fraud_rate,
    ROUND(AVG(monthly_fraud_rate)
          OVER (ORDER BY month
                ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 4)
                                                          AS rolling_3mo_avg
FROM monthly_fraud
ORDER BY month;


-- ── D4: Employee salary percentiles by department ────────────
--
-- PERCENTILE_CONT is a PostgreSQL function for calculating
-- percentiles (e.g., the salary value at which 50% of employees
-- earn less). This is more informative than just mean/max.

SELECT
    department,
    COUNT(*)                                              AS headcount,
    ROUND(PERCENTILE_CONT(0.25) WITHIN GROUP
          (ORDER BY salary))                              AS p25_salary,
    ROUND(PERCENTILE_CONT(0.50) WITHIN GROUP
          (ORDER BY salary))                              AS median_salary,
    ROUND(PERCENTILE_CONT(0.75) WITHIN GROUP
          (ORDER BY salary))                              AS p75_salary,
    ROUND(AVG(salary))                                    AS mean_salary,
    MAX(salary) - MIN(salary)                             AS salary_range
FROM employee_data
WHERE status = 'active'
GROUP BY department
ORDER BY median_salary DESC;


-- ── D5: State-level fraud clustering with CASE tiers ─────────
--
-- Two-tier geographic risk model: one for volume risk (many frauds),
-- one for value risk (high-amount frauds). Using a CTE to compute
-- stats first, then classify in the outer query.

WITH state_stats AS (
    SELECT
        state,
        COUNT(*)                                          AS total_txns,
        SUM(fraud_flag::INT)                              AS fraud_count,
        ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3) AS fraud_rate,
        ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END), 0)
                                                          AS avg_fraud_amt,
        SUM(CASE WHEN fraud_flag THEN amount_inr END)     AS total_fraud_value
    FROM upi_2024
    GROUP BY state
),
ranked AS (
    SELECT *,
        PERCENT_RANK() OVER (ORDER BY fraud_count)        AS count_pct_rank,
        PERCENT_RANK() OVER (ORDER BY avg_fraud_amt)      AS amt_pct_rank
    FROM state_stats
)
SELECT
    state,
    total_txns,
    fraud_count,
    fraud_rate,
    avg_fraud_amt,
    ROUND(total_fraud_value / 100000.0, 2)                AS total_fraud_lakhs,
    CASE
        WHEN count_pct_rank >= 0.75 AND amt_pct_rank >= 0.75
            THEN '🔴 TIER 1 — VOLUME + VALUE RISK'
        WHEN count_pct_rank >= 0.75
            THEN '🟠 TIER 2 — HIGH VOLUME RISK'
        WHEN amt_pct_rank >= 0.75
            THEN '🟡 TIER 3 — HIGH VALUE RISK'
        ELSE 'TIER 4 — STANDARD MONITORING'
    END                                                   AS risk_tier
FROM ranked
ORDER BY fraud_count DESC;


-- ── D6: Cohort analysis — fraud by transaction amount bucket ─

WITH amount_buckets AS (
    SELECT *,
        CASE
            WHEN amount_inr < 500   THEN 'A: < Rs.500'
            WHEN amount_inr < 1000  THEN 'B: Rs.500–1000'
            WHEN amount_inr < 2000  THEN 'C: Rs.1000–2000'
            WHEN amount_inr < 5000  THEN 'D: Rs.2000–5000'
            ELSE                         'E: Rs.5000+'
        END                                               AS amount_tier
    FROM upi_2024
)
SELECT
    amount_tier,
    COUNT(*)                                              AS total_txns,
    SUM(fraud_flag::INT)                                  AS fraud_count,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3)     AS fraud_rate_pct,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END))  AS avg_fraud_amt,
    ROW_NUMBER() OVER (ORDER BY SUM(fraud_flag::INT) DESC)
                                                          AS fraud_count_rank
FROM amount_buckets
GROUP BY amount_tier
ORDER BY amount_tier;


-- ── D7: Tenure cohort — who is the attrition risk? ───────────

WITH tenure_cohorts AS (
    SELECT *,
        CASE
            WHEN tenure_years < 1   THEN '0–1 yr (New joiners)'
            WHEN tenure_years < 2   THEN '1–2 yr (Early tenure)'
            WHEN tenure_years < 3   THEN '2–3 yr (Building tenure)'
            WHEN tenure_years < 5   THEN '3–5 yr (Established)'
            ELSE                         '5+ yr (Loyal staff)'
        END                                               AS tenure_bucket
    FROM employee_data
)
SELECT
    tenure_bucket,
    COUNT(*)                                              AS total,
    SUM(CASE WHEN status = 'active'     THEN 1 END)       AS active,
    SUM(CASE WHEN status = 'terminated' THEN 1 END)       AS terminated,
    ROUND(100.0 * SUM(CASE WHEN status = 'terminated'
                           THEN 1 END) / COUNT(*), 1)     AS termination_pct,
    ROUND(AVG(CASE WHEN status = 'active' THEN salary END))
                                                          AS avg_active_salary
FROM tenure_cohorts
GROUP BY tenure_bucket
ORDER BY tenure_bucket;


-- ── D8: Bank-pair fraud concentration matrix ─────────────────
--
-- Which sender-bank to receiver-bank combinations have
-- the highest fraud rates? Useful for setting bank-pair rules.

SELECT
    sender_bank,
    receiver_bank,
    COUNT(*)                                              AS total_txns,
    SUM(fraud_flag::INT)                                  AS fraud_count,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3)     AS fraud_rate_pct,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END), 0)
                                                          AS avg_fraud_amt
FROM upi_2024
GROUP BY sender_bank, receiver_bank
HAVING SUM(fraud_flag::INT) >= 3       -- only pairs with 3+ frauds
ORDER BY fraud_count DESC
LIMIT 20;


-- ── D9: P2M share trend — monthly shift from P2P to P2M ──────

SELECT
    month_label,
    ROUND(p2m_volume_cr, 1)                               AS p2m_vol,
    ROUND(p2p_volume_cr, 1)                               AS p2p_vol,
    ROUND(100.0 * p2m_volume_cr /
          NULLIF(p2m_volume_cr + p2p_volume_cr, 0), 1)    AS p2m_share_pct,
    ROUND(100.0 * p2m_volume_cr /
          NULLIF(p2m_volume_cr + p2p_volume_cr, 0) -
          LAG(100.0 * p2m_volume_cr /
              NULLIF(p2m_volume_cr + p2p_volume_cr, 0))
          OVER (ORDER BY month_date), 2)                  AS p2m_share_mom_change
FROM npci_upi
ORDER BY month_date;


-- ── D10: Full executive fraud risk scorecard ─────────────────
--
-- A single-query dashboard row — every key metric in one place.
-- This is the kind of query that feeds a Power BI KPI card.

SELECT
    'FinShield India — Fraud Risk Scorecard (2024)'       AS report_name,
    TO_CHAR(CURRENT_DATE, 'DD-Mon-YYYY')                  AS report_date,

    -- Volume metrics
    COUNT(*)                                              AS total_transactions,
    SUM(fraud_flag::INT)                                  AS total_frauds,
    ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 4)     AS overall_fraud_rate_pct,

    -- Amount metrics
    ROUND(SUM(CASE WHEN fraud_flag THEN amount_inr END))  AS total_fraud_value_rs,
    ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END))  AS avg_fraud_txn_value,
    ROUND(AVG(CASE WHEN NOT fraud_flag THEN amount_inr END))
                                                          AS avg_clean_txn_value,

    -- Risk windows
    ROUND(100.0 * SUM(CASE WHEN EXTRACT(DOW FROM timestamp) IN (0,6)
                           AND EXTRACT(HOUR FROM timestamp) BETWEEN 0 AND 5
                           AND fraud_flag THEN 1 ELSE 0 END)
          / NULLIF(SUM(CASE WHEN EXTRACT(DOW FROM timestamp) IN (0,6)
                            AND EXTRACT(HOUR FROM timestamp) BETWEEN 0 AND 5
                            THEN 1 ELSE 0 END), 0), 4)    AS weekend_night_fraud_rate,

    -- Top risk state
    (SELECT state FROM upi_2024
     GROUP BY state ORDER BY SUM(fraud_flag::INT) DESC
     LIMIT 1)                                             AS top_fraud_state

FROM upi_2024;


-- ============================================================
-- SECTION E: VIEWS FOR POWER BI INTEGRATION
-- ============================================================
--
-- Views are saved queries. Power BI can connect to PostgreSQL
-- and load these views directly as tables — no CSV export needed.

CREATE OR REPLACE VIEW vw_fraud_kpi_scorecard AS
    SELECT
        DATE_TRUNC('month', timestamp)               AS month,
        COUNT(*)                                     AS total_txns,
        SUM(fraud_flag::INT)                         AS fraud_count,
        ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 4) AS fraud_rate_pct,
        ROUND(SUM(CASE WHEN fraud_flag THEN amount_inr END)) AS fraud_value_rs,
        ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END)) AS avg_fraud_amt
    FROM upi_2024
    GROUP BY DATE_TRUNC('month', timestamp);

CREATE OR REPLACE VIEW vw_state_risk_tiers AS
    SELECT
        state,
        COUNT(*)                                     AS total_txns,
        SUM(fraud_flag::INT)                         AS fraud_count,
        ROUND(100.0 * SUM(fraud_flag::INT) / COUNT(*), 3) AS fraud_rate_pct,
        ROUND(AVG(CASE WHEN fraud_flag THEN amount_inr END)) AS avg_fraud_amt,
        CASE
            WHEN SUM(fraud_flag::INT) >= 60
                 AND AVG(CASE WHEN fraud_flag THEN amount_inr END) >= 1500
                 THEN 'TIER 1'
            WHEN SUM(fraud_flag::INT) >= 60 THEN 'TIER 2'
            WHEN AVG(CASE WHEN fraud_flag THEN amount_inr END) >= 1500
                 THEN 'TIER 3'
            ELSE 'TIER 4'
        END                                          AS risk_tier
    FROM upi_2024
    GROUP BY state;

CREATE OR REPLACE VIEW vw_device_risk_flags AS
    SELECT
        device_fingerprint,
        COUNT(*)                                     AS total_txns,
        COUNT(DISTINCT ip_address)                   AS unique_ips,
        ROUND(AVG(fraud_score), 1)                   AS avg_fraud_score,
        SUM(CASE WHEN fraud_score > 30 THEN 1 END)   AS suspicious_txns,
        CASE WHEN COUNT(*) > 200
              AND COUNT(DISTINCT ip_address) = 1
              AND AVG(fraud_score) > 50 THEN 'BLOCK'
             WHEN COUNT(*) > 100
              AND COUNT(DISTINCT ip_address) = 1 THEN 'INVESTIGATE'
             ELSE 'MONITOR' END                      AS recommended_action
    FROM fraud_data
    GROUP BY device_fingerprint
    HAVING COUNT(*) >= 10;

CREATE OR REPLACE VIEW vw_hr_department_health AS
    SELECT
        department,
        COUNT(*)                                     AS total_staff,
        SUM(CASE WHEN status = 'active'     THEN 1 END) AS active,
        SUM(CASE WHEN status = 'terminated' THEN 1 END) AS terminated,
        ROUND(100.0 * SUM(CASE WHEN status = 'active'
                               THEN 1 END) / COUNT(*), 1) AS active_rate_pct,
        ROUND(AVG(CASE WHEN status = 'active' THEN salary END)) AS avg_active_salary
    FROM employee_data
    GROUP BY department;

-- End of file
-- ============================================================
-- QUICK REFERENCE: KEY POSTGRESQL FEATURES USED IN THIS FILE
-- ============================================================
-- PERCENTILE_CONT   → Exact median and quartile values
-- LAG / LEAD        → Previous / next row values (month-over-month)
-- SUM() OVER        → Running totals without GROUP BY collapsing
-- DENSE_RANK()      → Rank with no gaps for tied values
-- NTILE(4)          → Split into quartiles (or any N groups)
-- PERCENT_RANK()    → Relative position within the dataset (0–1)
-- DATE_TRUNC        → Round timestamp to month / week / day
-- HAVING            → Filter on aggregated values (after GROUP BY)
-- CTE (WITH clause) → Break complex queries into readable steps
-- CREATE VIEW       → Save a query as a reusable virtual table
-- ============================================================
