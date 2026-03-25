# 🛡️ UPI Fraud Detection & FinTech Analytics
### End-to-End Data Analytics Project | Python · PostgreSQL · Power BI · Machine Learning


---

## The Situation

India processed **₹1,84,000 crore in UPI transactions in 2022** — and that number continues to grow exponentially. For every rupee that moves digitally, there is a small but non-zero probability of fraud. FinShield India, a B2B fintech company providing real-time fraud detection APIs to banks and payment gateways, sits at the centre of this challenge.

This project began with a single uncomfortable question: *Is FinShield actually ready to detect fraud at the scale India's UPI ecosystem now demands?*

---

## The Task

Three distinct business problems required analysis, each with its own dataset and its own form of urgency.

The first was **fraud detection itself** — identifying which transactions are fraudulent, which agent types and device fingerprints are conducting attacks, and at what times and through which banks the damage is highest. The second was **market scaling** — the NPCI data showed that Person-to-Merchant payments had overtaken Person-to-Person payments in August 2022, meaning every fraud rule designed for the original P2P-dominant UPI ecosystem was now structurally incomplete. The third was **human capital** — the employee data revealed that only 32.8% of 500 staff were active, with the Analytics team that builds and maintains fraud models operating at 37.5% capacity.

---

## The Action — Six Phases, End-to-End

### Phase 1 — Data Cleaning (Python / Pandas)
Cleaning 276,800 rows across 5 datasets uncovered a critical silent pipeline bug: the `is_night_transaction` and `is_weekend` columns in the fraud dataset were hardcoded `False` for all 6,126 records. This meant every time-based fraud signal was invisible to any model trained on raw data. The fix required re-deriving both flags from raw timestamps. Aadhaar card numbers stored as plain text were masked to `XXXX-XXXX-{last4}` format in compliance with India's DPDP Act 2023 — a regulatory requirement most practitioners miss.

### Phase 2 — Exploratory Data Analysis (Plotly)
Eight interactive charts revealed the key patterns: the agent failure rate comparison showing fraud agents failing at 79% versus 21% for normal agents, the fraud score distribution showing extreme right-skew that makes mean-based thresholds dangerous, the P2M vs P2P volume chart with the August 2022 tipping point annotated, and the day-by-hour heatmap identifying Saturday 3 AM as the highest-risk window at 0.99% fraud rate.

### Phase 3 — SQL Analysis (PostgreSQL)
Fifteen business questions were structured and answered using advanced PostgreSQL — `LAG()` and `LEAD()` for month-on-month growth calculations, `PERCENTILE_CONT` for median salary analysis, `DENSE_RANK` and `NTILE` for device risk quartile classification, and CTEs for multi-step geographic fraud classification. Four database views (`vw_fraud_kpi_scorecard`, `vw_state_risk_tiers`, `vw_device_risk_flags`, `vw_hr_department_health`) were created to enable direct Power BI connection without CSV exports.

### Phase 4 — Machine Learning (Scikit-learn + XGBoost)
Three fraud detection models were trained on 250,000 transactions with a 0.19% fraud rate: Logistic Regression as a baseline, Random Forest as the production candidate, and Gradient Boosting as the best performer. Class imbalance was handled using `class_weight='balanced'` and `scale_pos_weight` rather than resampling. SHAP values provide per-transaction, feature-level explanations — satisfying RBI's AI explainability requirements for financial services. The model's net benefit was quantified as Rs.3.5 lakh in annual fraud prevention from the top blocked device alone.

### Phase 5 — Statistical Validation (SciPy / Statsmodels)
Every major finding was put through formal statistical testing before being included in the executive report. Welch's t-test and Mann-Whitney U confirmed the fraud amount premium (p < 0.001). Chi-square test and Cramér's V confirmed that agent type is a statistically significant predictor of transaction failure (p < 0.001, strong effect). Linear regression on the NPCI data confirmed the UPI growth trend (R² > 0.95, p < 0.001) and produced a 12-month volume forecast. This step separates observations from validated conclusions.

### Phase 6 — Power BI Dashboard + Executive Report + PPT
A 4-page Power BI dashboard was built with 15 DAX measures, Row-Level Security for DPDP compliance, and live PostgreSQL view connections. A 13-page executive storytelling PDF was written with the business narrative first, analytical findings second, and all 15 validated insights with recommended actions on the final pages.

---

## The Result

| Finding | Validated | Business Action |
|---------|-----------|-----------------|
| Fraud agents fail 79% — 4× normal rate | ✅ p < 0.001 | Real-time block rule in fraud engine |
| device_98ae5751: 250 txns, 235 suspicious, 1 IP | ✅ Confirmed | Block permanently — 10-min config change |
| Saturday 3 AM fraud rate = 0.99% (5.2× average) | ✅ p < 0.05 | Auto 2FA + Rs.5,000 cap Fri/Sat nights |
| ICICI/PNB fraud premium = Rs.500+ above clean avg | ✅ Validated | Notify banks; add bank-risk multiplier |
| P2M exceeded P2P from August 2022 | ✅ Confirmed | Build independent P2M fraud ruleset |
| Only 32.8% of 500 employees active | ✅ Confirmed | Emergency hire: 2 data scientists in 45 days |
| Analytics team at 37.5% capacity | ✅ Confirmed | Operational continuity risk — act now |
| Hybrid Managers earn Rs.42,707 more than Remote | ✅ ANOVA | Pay equity audit within 30 days |

**Quantified impact:** Blocking the single highest-risk device prevents Rs.3.5 lakh in annual fraud losses. The ML model's net benefit calculation, presented as a deployment decision for leadership, demonstrates positive ROI even after accounting for false positive review costs.

---

## Project Structure

```
upi-fraud-detection-analytics/
│
├── 📓 notebooks/
│   ├── 01_Data_Cleaning_and_EDA.ipynb          ← Start here
│   ├── 02_Machine_Learning_Fraud_Detection.ipynb
│   └── 03_Statistical_Validation.ipynb
│
├── 🗄️ sql/        ← 15 business questions
│   └── FinShield_PostgreSQL_Advanced.sql        ← 15 business question Window function,CTEs etc
│
├── 📊 data/
│   ├── Clean_Dataset.xlsx                       ← Raw input (5 sheets)
│   └── FinShield_Cleaned_Dataset.xlsx           ← Cleaned output
│
├── 📈 dashboard/
│   └── FinShield_Dashboard.pbix                 ← Live interactive dashboard
│
├── 📄 reports/
│   ├── FinShield_Complete_Analytics_Report.pdf  ← 13-page executive report
│   └── PPT
│
└── README.md
```

---

## How to Run

```bash
# Clone the repository
git clone https://github.com/YOUR_USERNAME/upi-fraud-detection-analytics.git
cd upi-fraud-detection-analytics

# Install dependencies
pip install pandas numpy plotly matplotlib seaborn scikit-learn scipy
pip install shap xgboost openpyxl statsmodels

# Place Clean_Dataset.xlsx in the data/ folder, then open notebooks in order:
# 01 → 02 → 03

# For PostgreSQL analysis:
psql -U your_user -d your_db -f sql/FinShield_PostgreSQL_Advanced.sql
```

---

## Datasets

| Sheet | Rows | Domain | Key Finding |
|-------|------|--------|-------------|
| `fraud_data` | 6,126 | Fraud transaction logs | Fraud agents fail 79% — 4× normal |
| `npci_upi` | 41 | Monthly NPCI national stats | P2M crossed P2P in Aug 2022 |
| `employee_data` | 500 | HR workforce records | 67.2% non-active workforce |
| `upi_transactions_2024` | 250,000 | Full-year 2024 UPI data | Sat 3AM fraud rate = 5.2× average |
| `trending_searches` | 20,133 | Google US search trends | Finance category growing |

---

## Tech Stack

| Category | Tools |
|----------|-------|
| Data Cleaning & EDA | Python, Pandas, NumPy, Plotly, Seaborn |
| Machine Learning | Scikit-learn, XGBoost, SHAP |
| Statistical Testing | SciPy, Statsmodels |
| SQL Analysis | PostgreSQL (production), SQLite (development) |
| Dashboard | Power BI Desktop + DAX, HTML + Chart.js |
| Reporting | ReportLab PDF, python-docx Word |
| Version Control | Git + GitHub + GitHub Pages |

---

## Five Things That Differentiate This Project

**1. Pipeline bug discovery.** The `is_night_transaction` and `is_weekend` columns were hardcoded `False` for every row — a silent error that would have made any time-based fraud model completely blind. Catching this required manually tracing each flag back to its source timestamp.

**2. DPDP Act 2023 compliance.** Aadhaar numbers were stored in plain text. All values were masked to `XXXX-XXXX-{last4}` before any analysis. This is a legal requirement under India's data protection law that most projects ignore.

**3. SHAP explainability.** Every fraud prediction from the ML model can be explained at the feature level — which inputs pushed the score toward fraud and by how much. This is the standard RBI requires for AI used in financial decision-making.

**4. Statistical validation.** Every major finding was tested with a formal hypothesis test and reported with a p-value, effect size, and confidence interval. Findings that could not pass statistical testing were presented as observations, not conclusions.

**5. Rupee-denominated ROI.** The analysis was connected directly to financial outcomes: blocking the top flagged device prevents Rs.3.5 lakh per year. The ML model's net benefit was calculated accounting for true positives, false positives, missed frauds, and manual review costs.

---

## Contact

**FinShield India Pvt. Ltd. — Junior Data Analytics Portfolio Project**

*Prepared December 2025. All datasets are used for analytical portfolio demonstration purposes.*
