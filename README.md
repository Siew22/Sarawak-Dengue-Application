# Sarawak Dengue Guard

A dengue awareness and community reporting prototype for 12 administrative divisions of Sarawak, built by Group 17 for CSS3344 Mobile Application Development.

> Academic prototype. It does not diagnose illness, process real payments or replace official Ministry of Health Malaysia systems.

## Features

- Registration and sign-in with email PIN verification, bcrypt password hashing and JWT sessions
- District risk map, device GPS and a healthcare facility directory
- Hazard reporting with camera or gallery photos, EXIF removal and rounded public coordinates
- District-restricted moderation and community activities with RSVP
- Local notifications and an in-app inbox (polling while the app is running)
- Dengue news, prevention guidance and analytics charts
- Local AI advisor (TF-IDF intent classifier, no external LLM)
- Sandbox wallet and subscriptions
- Web Admin Portal with A4 PDF audit reports

## Tech stack

| Layer | Technology |
|---|---|
| Mobile | Flutter (Dart 3.8.1+), Android |
| Backend | FastAPI, Python 3.12 |
| Database | MySQL 8.0 |
| Machine learning | scikit-learn, tabular Q-Learning |
| Hosting | Docker Compose, ngrok, Vercel (web admin) |

## Project structure

```
backend/            FastAPI app, ML training scripts, init.sql, Docker files
mobile_app/         Flutter Android app
web_admin_vercel/   Static web admin portal
```

## Getting started

### Requirements

Docker Desktop, Flutter SDK, an ngrok account with a domain, and a Gmail App Password for email.

### 1. Datasets

The Docker build expects the following folders, which are not committed by default:

```
backend/datasets/moh-data-resources/   MOH facilities_master.csv
backend/datasets/dengueshinyproject/   dengue CSV data used for training and analytics
backend/datasets/huggingface/          data for the intent classifier
```

### 2. Backend

```bash
cd backend
cp .env.example .env
# Edit .env: database passwords, JWT secret, admin account, SMTP and ngrok values
docker compose up -d --build
```

The API runs at `http://localhost:8000`. Use your own strong secrets; never commit `.env`.

### 3. Mobile app

Set `ngrokUrl` in `mobile_app/lib/config/api_config.dart` to your own domain, then:

```bash
cd mobile_app
flutter pub get
flutter run
flutter build apk --release
```

### 4. Web admin

Set `API_BASE` in `web_admin_vercel/index.html` to your backend URL, then deploy that folder to Vercel.

Live portal: https://sarawak-dengue-admin.vercel.app/ (works only while the project backend is running).

## Known limitations

- No formal MVVM/BLoC architecture yet
- No offline content cache
- No nearest-facility ranking yet
- Developer testing only; external user testing is pending
- Historical training data; risk scores are not official outbreak declarations

## Team (Group 17)

| Member | Role |
|---|---|
| Chiu Siew Seng | Project Leader & DevOps |
| Daryl Lam Kang Wei | Mobile Client & UI/UX |
| Bryan Kho Wen Wei | Backend & Database |
| Wong Sze Yuan | AI, Analytics & QA |
| Derrick Frederick Chung Shyan Hung | Web Admin & Security |
