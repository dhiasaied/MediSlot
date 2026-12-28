# MediSlot

**Keep the slot. Prepare the visit. Fill the gap.**

![MediSlot schedule](docs/screenshots/office-schedule.png)

## Overview

MediSlot helps medical practices lose fewer appointments. Patients book, prepare and move their visits in a mobile app. The care team works in a web back-office that estimates which visits may be missed, adapts reminders, refills freed slots and prepares a summary for the doctor.

> [!IMPORTANT]
> MediSlot never gives a medical diagnosis. Urgency levels are a triage aid that staff review and can override. All bundled people, visits and results are synthetic, and the project has not been validated for clinical use.

## Project Objectives

- Reduce missed appointments with reminders that match the no-show estimate.
- Offer freed slots to waiting patients without phone calls.
- Test overbooking in a simulation before a second place is opened.
- Give clinicians a clear summary of what the patient said.
- Keep a person in charge of urgent, sensitive or uncertain cases.

## Features

### Patient app

| Feature | What it does |
| --- | --- |
| Booking | Search by name or specialty, choose a time, move or cancel a visit |
| Pre-visit questionnaire | A guided conversation; a reported danger sign shows emergency guidance |
| Waiting list | Requests an earlier time, with a held offer to accept or pass on |
| Messages | Reminders and confirmations in the app, with optional push delivery |
| Privacy | Copy of stored data, reminder preference, password change |

### Back-office

| Page | What it does |
| --- | --- |
| Schedule | One rail per practitioner, visit details, check-in, booking and cancellation |
| Triage | Urgency estimate with its reasons, visit summary, staff decision |
| Waiting list | People waiting, offers, and a log of each agent decision |
| Reminders | Planned messages and a list of patients worth calling |
| Overbooking | Simulation of a day, then approval by a person |
| Patients and Practice | Records, practitioners, specialties, schedules, team and clinic settings |
| Prediction model | Quality measures, calibration and influence of each input |
| Audit log | Who did what, and when |

### Agents and prediction

- **No-show prediction:** features such as booking delay and attendance history, with candidate models compared and tracked in MLflow.
- **Reminder agent:** one to four messages depending on the estimate, outside night hours.
- **Waiting-list agent:** ranks people by priority, waiting time and preferred practitioner. The no-show estimate is never part of the ranking.
- **Questionnaire and summary:** deterministic rules, with the source shown beside each summary line. An optional Claude reader can add a warning but can never lower an urgency level.

## Technologies Used

| Area | Technologies |
| --- | --- |
| Patient app | Flutter, Dart, Riverpod, go_router |
| Back-office | Flutter Web, Dart, Riverpod, go_router |
| API | Python, FastAPI, SQLAlchemy, Alembic |
| Database | PostgreSQL |
| Machine learning | scikit-learn, pandas, NumPy, MLflow |
| Notifications | Firebase Cloud Messaging (optional) |
| Language model | Anthropic Claude (optional, off by default) |
| Security | Argon2, JWT, Fernet encryption |
| Quality | pytest, Ruff, flutter_test |

## UI/UX Design

The identity comes from an appointment card kept in its pocket. Booked visits sit in a dark rail, while free places stay light and open.

- **Colour selector:** a ring of 48 hues, a strength control, ready-made colours, and light, dark or automatic brightness. The choice repaints every screen and is remembered.
- **Readability:** automated tests check text contrast across the generated palettes. Warning colours do not follow the chosen hue.
- **Typeface:** Atkinson Hyperlegible Next, bundled with its licence.
- **Motion:** short transitions that respect the reduced-motion setting.

## Project Architecture

```mermaid
flowchart LR
  P[Patient app] --> A[FastAPI]
  B[Back-office] --> A
  C[medislot_core] -. shared by .-> P
  C -. shared by .-> B
  A --> D[(PostgreSQL)]
  A --> G[Agents]
  G --> M[No-show model]
  W[Background worker] --> G
  G -. optional .-> F[Firebase]
  G -. optional .-> L[Claude]
  T[Training] --> M
  T --> R[MLflow]
```

Each installation serves one clinic. The worker runs inside the API process and uses a database lock, so only one process handles each round.

## Installation

Requirements: Python 3.11 or later and Flutter with Dart 3.6 or later. The `dev` extra includes a private PostgreSQL server for local work.

```powershell
cd backend
python -m venv .venv
.venv\Scripts\Activate.ps1
pip install -e ".[ml,dev]"
copy .env.example .env
```

On macOS or Linux, activate with `source .venv/bin/activate` and copy with `cp`.

```powershell
cd packages/medislot_core
flutter pub get
cd ../../apps/patient
flutter pub get
cd ../backoffice
flutter pub get
```

## Getting Started

**1. Start PostgreSQL** and leave it running:

```powershell
cd backend
python -m medislot.devdb
```

**2. Prepare the data and start the API** in a second terminal, with the virtual environment active:

```powershell
cd backend
alembic upgrade head
python -m medislot.seed
uvicorn medislot.main:app --port 5400
```

A trained model is included. To train again, run `python -m medislot.ml.train`.

**3. Build and serve both apps** from the project root:

```powershell
cd apps/patient
flutter build web
cd ../backoffice
flutter build web
cd ../..
python tool/serve_web.py
```

| Service | Address |
| --- | --- |
| API documentation | http://localhost:5400/docs |
| Patient app, web preview | http://localhost:5405 |
| Back-office | http://localhost:5406 |

To run the patient app on an Android emulator:

```powershell
cd apps/patient
flutter run --dart-define=API_URL=http://10.0.2.2:5400
```

**Demo accounts.** The password is `medislot-demo` for all of them.

| Role | Email |
| --- | --- |
| Patient | `patient@medislot.example` |
| Reception | `reception@medislot.example` |
| Nurse | `nurse@medislot.example` |
| Doctor | `doctor@medislot.example` |
| Administrator | `admin@medislot.example` |

**Tests:**

```powershell
cd backend
pytest
```

Run `flutter test` in `packages/medislot_core`, `apps/patient` and `apps/backoffice`.

## Project Structure

```text
medislot/
├── apps/
│   ├── patient/          Flutter app for patients
│   └── backoffice/       Flutter Web app for staff
├── packages/
│   └── medislot_core/    Theme, widgets, models and API client
├── backend/
│   ├── medislot/
│   │   ├── agents/       Questionnaire, triage, summary, reminders, waiting list
│   │   ├── api/          HTTP routes
│   │   ├── ml/           Synthetic data, training, prediction, simulation
│   │   └── services/     Booking, scheduling, push, audit
│   ├── migrations/       Database schema
│   ├── artifacts/        Trained model and its model card
│   └── tests/
├── docs/screenshots/
└── tool/                 Icon generator and local web server
```

## Configuration

Settings are read from `backend/.env` or the environment.

| Variable | Purpose |
| --- | --- |
| `MEDISLOT_ENVIRONMENT` | `development` or `production` |
| `MEDISLOT_DATABASE_URL` | PostgreSQL connection |
| `MEDISLOT_SECRET_KEY` | Signs access tokens; required in production |
| `MEDISLOT_DATA_KEY` | Encrypts clinical text; required in production |
| `MEDISLOT_TIMEZONE` | Clinic time zone, `Africa/Tunis` by default |
| `MEDISLOT_EMERGENCY_NUMBER` | Number shown to patients, `190` by default |
| `MEDISLOT_CORS_ORIGINS` | Allowed web addresses |
| `MEDISLOT_FIREBASE_CREDENTIALS` | Path to a Firebase service-account file |
| `MEDISLOT_LLM_PROVIDER` | `off` or `anthropic` |

The apps read the API address from `--dart-define=API_URL=...`.

**Push notifications.** Set the service-account path above and build the patient app with `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID` and `FIREBASE_PROJECT_ID` as Dart defines. Without them, messages stay in the app.

**Claude reader.** Install the `llm` extra, set `MEDISLOT_LLM_PROVIDER=anthropic`, then sign in on the machine that runs the API:

```bash
ant auth login   # or set ANTHROPIC_API_KEY, ant CLI: https://platform.claude.com/docs/en/cli-sdks-libraries/cli/quickstart
```

This sends the patient's sentence to Anthropic, without a name or identifier added. The default model requires 30-day data retention.

## Screenshots & Preview

| Welcome | Earlier slot | Booking | Colours | Dark theme |
| --- | --- | --- | --- | --- |
| ![Welcome](docs/screenshots/patient-welcome.png) | ![Offer](docs/screenshots/patient-offer.png) | ![Booking](docs/screenshots/patient-booking.png) | ![Colours](docs/screenshots/patient-colours.png) | ![Dark theme](docs/screenshots/patient-dark.png) |

| Triage | Waiting list |
| --- | --- |
| ![Triage](docs/screenshots/office-triage.png) | ![Waiting list](docs/screenshots/office-waiting-list.png) |

| Overbooking | Prediction model |
| --- | --- |
| ![Overbooking](docs/screenshots/office-overbooking.png) | ![Prediction model](docs/screenshots/office-model.png) |

## Video Presentation

No video is available yet.

## Performance & Optimization

- Estimates can be scored in batches.
- Reminder delivery works in groups of up to 200 messages.
- Row locks and unique indexes prevent two people from taking the same place.
- Icon fonts are reduced to the icons in use during release builds.

The included model reaches a ROC AUC of 0.715 and an average precision of 0.356 on later **synthetic** visits, where about 18% are missed. These figures say nothing about real patients.

## Responsive Design

The patient app is tested at small-phone, phone and tablet sizes, including large text. The back-office moves from a labelled side menu to icons, then to a drawer; on phones the schedule becomes a list.

## Security

- Role-based access for patients, reception, nurses, doctors and administrators.
- Reception and administrators see urgency levels, not questionnaire answers. Doctors only read their own patients.
- Clinical free text is encrypted in the database.
- Passwords use Argon2, refresh tokens rotate, and reuse of an old token is detected.
- Sign-in attempts are limited, and sensitive actions are written to the audit log.
- Production refuses to start with the development keys.

## Future Improvements

- Validate the prediction model on approved local data.
- Add web push delivery with a service worker.
- Offer French and Arabic interfaces.
- Test the patient app on physical Android and iOS devices.
- Add calendar export for confirmed visits.

## Author
Dhia Eddine Saied - Full Stack Developer and UI/UX Designer

* GitHub: [@dhiasaied](https://github.com/dhiasaied)
* LinkedIn: [saied-dhia](https://www.linkedin.com/in/saied-dhia)
* TikTok: [@devdhia](https://www.tiktok.com/@devdhia)

## License
© Dhia Eddine Saied — All Rights Reserved.
