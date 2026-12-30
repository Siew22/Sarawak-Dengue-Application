$ErrorActionPreference = "Stop"
$root = "D:\mobile apps development\dengue_sarawak_project"
$utf8 = [System.Text.UTF8Encoding]::new($false)

$readmeContent = @'
# Sarawak Dengue Guard (CSS3344 Technical Report & Project Repository)

[![Flutter Version](https://img.shields.io/badge/Flutter-3.32.8-02569B?logo=flutter)](https://flutter.dev)
[![Dart Version](https://img.shields.io/badge/Dart-3.8.1-0175C2?logo=dart)](https://dart.dev)
[![FastAPI](https://img.shields.io/badge/FastAPI-0.115.x-009688?logo=fastapi)](https://fastapi.tiangolo.com)
[![MySQL](https://img.shields.io/badge/MySQL-8.0-4479A1?logo=mysql&logoColor=white)](https://www.mysql.com/)
[![Docker](https://img.shields.io/badge/Docker-Compose_2.x-2496ED?logo=docker&logoColor=white)](https://www.docker.com/)
[![Vercel Deployment](https://img.shields.io/badge/Vercel-Deployed-000000?logo=vercel&logoColor=white)](https://sarawak-dengue-admin.vercel.app/)
[![Course](https://img.shields.io/badge/Course-CSS3344_Mobile_App_Dev-0F766E)](#1-academic-course-context--project-positioning)

> **CSS3344 Mobile Application Development — Group Assignment Technical Report**  
> **Institution:** University of Technology Sarawak (UTS)  
> **Group:** Group 17 | **Submission Date:** 31 December 2026  
> **Course Lecturer:** Ms. Marcella Peter  
> **Project Title:** Public Health & Disease Outbreak Reporting (Dengue-Focused)  
> **Application Name:** Sarawak Dengue Guard

---

## 📌 1. Academic Course Context & Project Positioning

**Sarawak Dengue Guard** is an end-to-end, decoupled public-health mobile application and web administration prototype tailored specifically to the **12 administrative divisions of Sarawak** (Kuching, Samarahan, Serian, Sri Aman, Betong, Sarikei, Sibu, Mukah, Kapit, Bintulu, Miri, and Limbang). The system unifies official dengue surveillance data, geofuzzed community hazard reporting, volunteer gotong-royong activity coordination with phone calendar integration, local machine-learning-driven district risk assessment, a localized multilingual AI Q&A advisor, sandbox micro-transactions, and an administrative compliance portal with automated A4 PDF audit reporting.

### Disclaimers & Operational Boundaries
- **Non-Diagnostic:** The application is an academic prototype designed for public awareness and educational community reporting. It does **not** diagnose medical conditions, provide clinical triage, or replace the official disease surveillance systems of the Ministry of Health Malaysia (MOH / CPRC).
- **Simulated Financial Services:** All wallet balances, top-up channels (TNG eWallet, GrabPay, Boost, Visa, Mastercard, FPX), Guard Pro subscriptions, and Home Care Kit deliveries run strictly in **Sandbox / Demo Mode**. No actual funds are processed, and only masked card identifiers (`card_last4`) are stored.
- **Privacy Compliance Baseline:** Designed in alignment with the **Personal Data Protection Act 2010 (Act 709 as amended by Act A1727, 2024)** and the **JPDP Data Protection by Design (DPbD) Guideline (30 April 2026)**. Full statutory legal certification has not been obtained.

---

## 🔗 2. Official Project Links & Deliverables (Appendix A)

| Deliverable | Resource / Access Link | Description |
|---|---|---|
| **Vercel Web Admin Portal** | [sarawak-dengue-admin.vercel.app](https://sarawak-dengue-admin.vercel.app/) | Live production desktop administrative single-page application |
| **GitHub Source Repository** | [Siew22/Sarawak-Dengue-Application](https://github.com/Siew22/Sarawak-Dengue-Application) | Consolidated source repository (`.env` excluded via `.gitignore`) |
| **Android Release Binary (APK)** | [Google Drive APK Folder](https://drive.google.com/drive/folders/1_rKm718P22DscVHUPti5EA_tKg6q3Ony?usp=sharing) | Pre-compiled `app-release.apk` (Target SDK 36, Android 15) |
| **Citizen User Manual** | [Canva Interactive Manual (Public)](https://canva.link/od2vgu8mqm9fxco) | Step-by-step visual walkthrough for public mobile features |
| **Administrator User Manual** | [Canva Interactive Manual (Admin)](https://canva.link/akgm6rag0pjw49a) | Operational guide for mobile admin & Vercel web console |
| **Video Demonstration & Proofs** | [Google Drive Project Media](https://drive.google.com/drive/folders/1dXcCK8xkUagPAxcxXpSU_q2BkizJduid) | Video walkthrough, Play Store readiness proof, and test assets |

---

## 👥 3. Project Team & Architectural Responsibilities (Table 1.1)

| Member | Matric ID | Project Role | Architectural & Implementation Ownership |
|---|---|---|---|
| **Chiu Siew Seng** | BCS24020043 | **Project Leader & DevOps Lead** | Orchestrated multi-container Docker Compose services (`dengue_mysql`, `dengue_api`, `dengue_ngrok`), configured Git/GitHub security filters (`.gitignore`, `.dockerignore`, `.env.example`), wired Vercel Web Admin CD pipeline, and supervised cross-layer client-server integration. |
| **Daryl Lam Kang Wei** | BCS24090015 | **Mobile Client & UI/UX Lead** | Architected the Material 3 design system (`app_theme.dart`, `ui_kit.dart`), custom mipmap launcher icons, radar splash animation, interactive GIS map/clinic search, profile/avatar upload, and compiled the release Android binary (`app-release.apk`). |
| **Bryan Kho Wen Wei** | BCS24090016 | **Backend & Database Lead** | Authored FastAPI RESTful endpoints (`main.py`), MySQL 8.0 schema constraints (`init.sql`), dynamic Gmail SMTP engine (`email_service.py`), 2-step Email PIN validation, in-memory Pillow EXIF sanitization, and automated backend test suite (`test_all_backend.py`). |
| **Wong Sze Yuan** | BCS24090056 | **AI, Analytics & QA Lead** | Trained and cross-validated the `GradientBoostingClassifier` outbreak model (`train_model.py`) and multilingual NLP intent classifier (`train_qa_model.py`), developed live 14-day & seasonal `CustomPainter` analytics charts (`analytics_service.py`), and supervised test execution. |
| **Derrick Frederick Chung Shyan Hung** | BCS24090008 | **Web Admin & Security Lead** | Developed the standalone Vercel Web Admin Portal (`web_admin_vercel/index.html`), implemented district-locked Role-Based Access Control (`security.py`), and engineered the ReportLab A4 PDF audit generation and email attachment module (`report_pdf_service.py`). |

---

## 🏛️ 4. System Architecture & Deployment (Figure 1 & Table 2.2)

- **Mobile Client:** Flutter 3.32.8 (Dart 3.8.1), targeting SDK 36 (Android 15), compiled into `app-release.apk`. Connects via HTTPS to FastAPI with JWT session recovery and local `SharedPreferences` caching.
- **Backend API Engine:** FastAPI 0.115.x running on Python 3.12-slim inside Docker, managed via Docker Compose (`dengue_api`).
- **Database Layer:** MySQL 8.0 (`dengue_mysql`) with host port 3311 mapped to container port 3306, holding 20 tables with strict relational foreign keys and `SELECT ... FOR UPDATE` row locks.
- **Gateway & Tunnel:** Fixed public HTTPS tunnel via `ngrok` (`juliette-unattempted-tammara.ngrok-free.dev`) enabling external mobile APK and web client connectivity.
- **Web Admin Hosting:** Static Single-Page Application deployed on Vercel Edge (`sarawak-dengue-admin.vercel.app`), authenticated via Bearer JWT and using blob streams for private photo inspection.
- **Email Delivery:** Dynamic Gmail SMTP supporting port 587 STARTTLS with automated fallback to port 465 SSL, dispatching registration PINs, password change PINs, welcome letters, subscription receipts, cancellation notices, and PDF audit attachments.

### Deployment Rationale: Why Docker + FastAPI over Supabase / Firebase? (Section 2.2)
1. **Python Engine Execution:** Machine learning model inference (`scikit-learn`, `joblib`), in-memory EXIF sanitization (`Pillow`), and dynamic A4 PDF compilation (`ReportLab`) require a native Python execution environment, which Supabase/Firebase cannot run natively in a unified stack.
2. **Relational Transactional Integrity:** Features like the 5-comment auto-lock and wallet balance updates require strict row-level locking (`SELECT ... FOR UPDATE`), which NoSQL document stores (such as Firestore) do not support natively.
3. **Zero Financial Cost:** Local containerization with MySQL 8.0 and FastAPI runs identically across all developer environments with zero ongoing cloud subscription fees during academic prototyping.

---

## 📱 5. Application Features & UI/UX Design (Section 3 & 4)

### Mobile Application (`mobile_app/` — Flutter)
- **Custom App Identity:** Emerald-teal shield launcher icon generated across all 5 Android densities (`mdpi` to `xxxhdpi`), paired with an Android 12+ native splash theme and a Flutter `SplashScreen` featuring animated radar ripples.
- **Onboarding & Permissions:** Dedicated `PermissionOnboardingSheet` introducing why Location, Notifications, Camera, and Photos/Storage access are needed before calling native OS dialogs.
- **Interactive Sarawak Risk Map:** 12 Sarawak divisions with color-coded risk circles, Esri World Street Map default (with OpenStreetMap fallback toggle), cool-slate dark map styling, live `Geolocator` GPS with a blue "You Are Here" dot, and a 560-clinic directory with Google Maps deep-links and honest `"Phone not listed in MOH dataset"` fallbacks.
- **Hazard Reporting & Moderation Feed:** Geofuzzed community reporting (2-decimal rounded public coordinates), Pillow EXIF stripping, approval-gated public photos (`APPROVED` badge), anonymous comments with a 5-comment auto-lock, and abuse flagging.
- **Gotong-Royong Community Tasks:** District-targeted action activities published by administrators with scheduled times, Yes/No RSVP tracking, phone calendar sync (`MethodChannel`), and clean-up completion photo proof submission.
- **Real-Time Analytics:** Live 14-day activity chart (`CustomPainter`), seasonal historical baseline comparison (`dengue2010_2015.csv`), and live model evaluation metrics.
- **Local Multilingual AI Advisor:** Self-trained NLP Q&A assistant supporting English, Bahasa Melayu, and Chinese with typo tolerance and division alias extraction (`kch`, `btu`).
- **Profile & Security Settings:** Avatar upload, dark mode toggle, and a unified 2-step password change flow requiring 6-digit Email PIN verification.
- **Sandbox Wallet & Subscriptions:** Demo wallet balance top-up (TNG eWallet, GrabPay, Boost, Visa, Mastercard, FPX), Guard Pro (`RM 9.90/mo`) checkout, digital receipts, transaction history, and an unsubscribe option (stores masked `card_last4` only).

### Web Administration Portal (`web_admin_vercel/` — Vercel SPA)
- **Overview Dashboard:** Live summary cards, division risk comparison bars, and real-time model evaluation metrics.
- **Hazard Moderation Queue:** Filtered by **Pending**, **Approved**, and **Removed** tabs, with authenticated blob image loading to protect unapproved photos.
- **Community Task Management:** Form supporting poster gallery uploads, PDF attachments, live attendance headcounts, and completion proof approval (awarding `+1.5` RL reward).
- **Payments & Wallet Ledger:** Transaction audit log tracking references, user IDs, payment methods, masked cards, and amounts.
- **A4 PDF Audit Report & Email:** One-click generation of the weekly vector surveillance bulletin with a secondary form enabling manual entry of any recipient email address for immediate SMTP dispatch with attached PDF.
- **Users & Crawler Monitor:** District-locked user role management, manual RSS crawler triggering, and real-time Q-Learning update logs.

---

## 🤖 6. Machine Learning, NLP & Analytics Pipeline (Section 4.5)

1. **Supervised Risk Classifier (`backend/ml/train_model.py`):**
   - Trained on the historical Ministry of Health Malaysia outbreak dataset (`dengue2010_2015.csv`, 9,857 national records, 113 Sarawak records).
   - Evaluated `RandomForest` against `GradientBoostingClassifier` (`n_estimators=100, max_depth=4`), selecting the latter with **80.93% test accuracy** and **0.8085 weighted F1**.
   - Integrates temporal features (cyclical sine/cosine epidemiological week transformations) and monsoon seasonality.
2. **Multilingual NLP Intent Classifier (`backend/ml/train_qa_model.py`):**
   - Classifies user prompts across 9 intent classes: `district_risk`, `highest_risk_ranking`, `find_clinics`, `symptoms_and_prevention`, `news_and_activities`, `rl_and_crawler_status`, `model_and_api_info`, `greetings_and_chitchat`, and `out_of_domain`.
   - Combines word n-grams (1–2) and character boundary n-grams (2–5) using `ComplementNB` ($\alpha=0.3$), yielding **77.27% accuracy** with resilience to typos and district abbreviations (`kch`, `btu`).
3. **Adaptive Reinforcement Learning (`backend/app/rl_service.py`):**
   - Implements Tabular Q-Learning to adjust community report weighting dynamically ($Q(s, a) \leftarrow Q(s, a) + \alpha [r + \gamma \max Q(s', a') - Q(s, a)]$).
   - States represent baseline and activity intensity; actions adjust report multiplier weights between conservative (`0.60x`), balanced (`1.00x`), and aggressive (`1.35x`).
   - Rewards are triggered autonomously upon administrator moderation (+1.0 for valid hazard, -1.2 for spam/fake, +1.5 for verified clean-up completion).
4. **Compliant Web News Crawler (`backend/app/news_sync_service.py`):**
   - Runs on a 3-day background scheduler (`three_day_scheduler_loop`).
   - Checks domain `robots.txt` permissions via `urllib.robotparser` before fetching RSS items from *The Borneo Post*, *Malay Mail*, and *Google News (Sarawak)*.
   - Enforces strict dual-keyword filtering (requiring both dengue and Sarawak locality matches) and extracts OpenGraph cover images.

---

## 🔒 7. Data Protection & Security Controls (PDPA Act A1727 & Table 2.9)

| Security Dimension | Active Implementation in Prototype | Deferred Pre-Release Requirements |
|---|---|---|
| **Passwords & Identity** | `bcrypt` salted hashing (`rounds=12`, `$2b$12$...`); single-use SHA-256 6-digit Email PINs with 10-minute validity; JWT tokens (`HS256`, 24-hour expiry). | Removal of fallback default credential strings from `config.py`. |
| **Geolocation Privacy** | Mobile client fuzzes public coordinates to 2 decimal places (~1.1 km grid resolution); public feeds return author as `"Anonymous"`. | Database-level column encryption at rest; architectural decoupling of raw user IDs from hazard locations. |
| **Photo & File Safety** | In-memory Pillow sanitization completely eliminates camera, device, and GPS EXIF metadata. Public media endpoint (`/api/uploads/public/{filename}`) serves report photos **only if status = 'verified'**. | Formal data retention policy automation with scheduled disk purging. |
| **Financial Privacy** | Sandbox transaction ledger stores only masked `card_last4` (never raw 16-digit card numbers or CVV). | Replacement of demo sandbox with a licensed Malaysian payment gateway (e.g., ToyyibPay / Stripe FPX). |
| **Administrative Access** | Strict district-level RBAC (`security.py`): non-HQ admins receive `403 Forbidden` if attempting to view reports, photos, tasks, or users outside their assigned district. | Dedicated immutable `admin_audit_logs` table recording moderator activity. |
| **Transport & Infrastructure** | Full TLS/HTTPS encryption via ngrok and Vercel edge networks; all secrets (`.env`) excluded from source control via `.gitignore`. | Formal bilingual statutory Privacy Notice and registration consent checkbox. |

---

## 🗄️ 8. Relational Database Schema (Table 4.1 — `sarawak_dengue_db`)

The backend operates on **MySQL 8.0** organized into 20 relational tables:
- `users`: User profiles, role, bcrypt password hash, avatar filename, subscription tier.
- `pending_registrations` & `password_resets`: Expiring single-use SHA-256 hashed 6-digit verification PINs.
- `hazard_reports`: Stagnant water breeding sites with exact GPS, 2-decimal rounded public coordinates, and moderation status.
- `report_comments` & `abuse_reports`: User comments (5-comment limit enforced via `FOR UPDATE` lock) and composite abuse flags.
- `community_tasks` & `task_participants`: Gotong-royong clean-up tasks with gallery banners, PDF circular attachments, and Yes/No RSVP tracking.
- `sarawak_facilities`: 560 imported Sarawak healthcare facilities from official MoH open data (`facilities_master.csv`).
- `dengue_news`, `dengue_resources`, `prevention_guidelines`: Public health advisories, dated snapshots, and crawled news.
- `user_wallets` & `payment_transactions`: Atomic sandbox wallet balances and transaction records storing masked `card_last4`.
- `home_kit_subscriptions` & `council_contracts`: Care pack delivery schedules and municipal B2G demonstrative contracts.
- `rl_q_table`, `rl_learning_logs`, `scheduler_state`, `ai_chat_logs`: Adaptive learning state and crawler audit logs.

---

## 🧪 9. Verification, Testing & Debugged Defects (Table 4.3 & 4.5)

### Test Execution Summary (TC-01 to TC-10)
- **TC-01 to TC-09 (Passed):** Automated backend E2E suites (`test_all_backend.py`: 7/7 suites passed), `flutter analyze` (`0 issues`), physical Android APK testing over `ngrok` (`MY MAXIS`), live Gmail SMTP delivery, and ReportLab A4 PDF export/email.
- **TC-10 (Pending):** Formal external 5-participant Usability Acceptance Testing (`n = 5`, MOV threshold >= 80%) remains **pending prior to public release**; internal real-device UI/UX walkthroughs are complete.

### Key Technical Defects Resolved During Engineering (Table 4.5)
1. **MySQL ENUM Truncation (DataError 1265):** `hazard_reports.status` lacked `'verified'`, causing database rollbacks when admins approved reports. Resolved by executing schema migration to include `'verified'`.
2. **Missing Database Columns (OperationalError 1054):** `community_tasks.task_pdf_filename` was missing in early schemas, breaking activity uploads. Resolved via dynamic schema migration in `_seed_initial_accounts()`.
3. **Cross-District RBAC Leakage:** Non-HQ administrators previously accessed statewide records. Resolved by enforcing server-side `403 Forbidden` checks on all admin routes, photos, and tasks unless `registered_district = 'Sarawak'`.
4. **Flutter Modal Disposal Crash (`_dependents.isEmpty`):** `TextEditingController` instances inside bottom sheets were disposed while modal exit animations were active. Refactored all sheets into dedicated `StatefulWidget` classes disposing controllers in `State.dispose()`.
5. **Hardcoded GPS Coordinates:** Hazard reports and map focus previously defaulted to Kuching coordinates (`1.5533, 110.3592`). Wired the location button to live `Geolocator` GPS with a blue marker and added fallback district centroids.
6. **Docker Build Persistence:** `reportlab` was installed dynamically in ephemeral containers, causing crashes on restart. Added `reportlab>=4.0.0` to `requirements.txt` and rebuilt the base image.
7. **SMTP Execution & Network Port Resilience:** Replaced hardcoded single-port SMTP with a dual-port mechanism (trying `587 STARTTLS`, falling back to `465 SSL`), resolving network blocks on university/mobile networks.
8. **Python Runtime Scope Bugs:** Added missing `import re` and resolved unassigned `scope_tag` variables in `report_pdf_service.py` preventing PDF compilation.

---

## 🚀 10. Future Trends & Cloud Scaling Roadmap (Table 5.1 & 5.2)

- **UAT Limitations:** Current local Docker + free ngrok + Vercel + Gmail SMTP setup is intended for prototype demos and small-scale UAT (`n = 5–20`).
- **Post-Pilot Scaling:** Migration planned to dedicated **AWS EC2 (`t3.small`, Singapore `ap-southeast-1`)** and Amazon SES (~RM 150/mo) for regional pilot testing (50–300 users), scaling to auto-scaled **EC2 (`t3.medium` × 2) + RDS MySQL + S3/CloudFront** (~RM 800/mo) for statewide deployment (1,000+ concurrent users).

---

## ⚙️ 11. Local Setup Instructions

### 1. Backend (Docker Compose)
Copy `backend/.env.example` to `backend/.env` and configure credentials:
    cd backend
    cp .env.example .env
    docker compose up -d --build

- Local API health check: `http://127.0.0.1:8000/api/health`
- Interactive OpenAPI docs: `http://127.0.0.1:8000/docs`
- Local Web Admin portal: `http://127.0.0.1:8000/admin`

### 2. Run Backend E2E Test Suite
    cd backend
    python test_all_backend.py

### 3. Mobile App (Flutter)
    cd mobile_app
    flutter pub get
    flutter analyze
    flutter build apk --release

Output APK: `mobile_app/build/app/outputs/flutter-apk/app-release.apk`

### 4. Web Admin Portal (Vercel)
Deploy `web_admin_vercel/` directly on Vercel with framework preset `Other`.

---

## 📜 12. AI Usage Declaration (Section 6)

We used ChatGPT, Claude, and Gemini (Google AI Studio) to assist with brainstorming, code debugging and patching (Flutter, FastAPI, MySQL, Docker, PowerShell scripts), report structure auditing, diagram drafting, and language polishing.

The output was incorporated selectively into code fixes, architecture and UX diagrams, UI copy refinements, and draft technical report sections. We subsequently modified, tested, and verified the output by running every script and backend patch locally in Docker, passing `test_all_backend.py` (7/7 suites) and `flutter analyze` (0 issues), building and testing `app-release.apk` on a physical Android phone and emulator, verifying live Gmail SMTP delivery and Vercel Web Admin connectivity, and cross-checking all claims, metrics, and limitations against our codebase and records. The group accepts full responsibility for the final deliverables.
'@

[System.IO.File]::WriteAllText((Join-Path $root 'README.md'), ($readmeContent -replace "`r`n","`n"), $utf8)
Write-Host "README.md 写入成功！" -ForegroundColor Green

Set-Location $root
git add README.md
git commit -m "Update complete CSS3344 project README.md"
git push origin main
Write-Host "已成功推送到 GitHub 仓库！" -ForegroundColor Cyan
