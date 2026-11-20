# Donify

Offline-first donation platform for donors, NGO partners and platform admins.
Everything the app needs to run — accounts, NGOs, requests, donations,
schedules, matches, metrics and the audit trail — lives in a local SQLite
database, so the app is fully usable without a backend.

## Demo accounts

| Role | Email | Password |
| --- | --- | --- |
| Donor | `donor@donify.org` | `pass123` |
| NGO partner | `hope_ngo@donify.org` | `pass123` |
| Platform admin | `admin@donify.org` | `admin123` |

The seed also creates extra donors, a pending NGO partner application, a
suspended helper and a second NGO account so the admin flows have something to
review. Seeding is idempotent and only runs on first launch.

## Features

- **Auth and roles** — donors, NGO partners and admins. Passwords are stored as
  PBKDF2-SHA256 hashes with per-user salts, and the session is persisted in the
  database, so relaunching keeps you signed in.
- **Donations** — create one-time donations from the composer, see live,
  explainable NGO matches before saving, then track pickup handoff.
- **Schedules** — one-time, daily, weekly, biweekly and monthly giving with a
  date, time, category, quantity and optional end date. Donors can pause,
  resume, edit and delete them; the admin panel sees all of them.
- **Auto-donation rules** — "when NGO need X is open and I have Y, donate Z"
  style rules with a 24-hour cooldown per rule.
- **Matching** — a deterministic scoring engine that ranks open NGO requests by
  category fit, quantity coverage, urgency, distance, deadline pressure and
  NGO availability, showing a score plus the reasons behind it.
- **Admin panel** — metrics, NGO verification (verify/reject/suspend), request
  moderation, donation status changes/reassignment, schedule oversight with
  "generate now", user role changes and suspension, and an audit trail.

## Architecture

```
lib/
  app/            app shell, auth gate, Riverpod providers
  core/           enums, formatting, hashing, geo, UI helpers, shared widgets
  data/
    db/           AppDatabase (schema, migrations, change notifications), seed
    repositories/ auth, ngo, donation, schedule, admin
    sync/         outbox + RemoteApi seam (no-op by default)
  domain/
    models/       immutable models and view objects
    matching/     matching engine
    scheduling/   next-run calculator
    automation/   schedule + auto-rule evaluation
  features/
    auth/         login, registration
    dashboard/    donor/NGO home, composer, detail, history, impact, schedules
    matching/     match cards
    admin/        overview, NGOs, donations, schedules, users
  styles/         colours and text styles
```

Data flows one way: screens watch Riverpod `StreamProvider`s, repositories read
and write SQLite, and `AppDatabase.notifyChanged()` re-emits every watched
stream. Nothing in the UI talks to the database directly.

### Offline-first and sync

- The local database is the source of truth. Every write also appends to
  `sync_outbox` and to `audit_logs` in the same transaction.
- `SyncService` drains the outbox through a `RemoteApi`. The default
  implementation is `NoopRemoteApi`, which reports "not configured", so the
  outbox simply grows and the UI keeps working. Point `remoteApiProvider` at a
  real implementation to start pushing.
- Failed pushes keep their row, bump `attempts` and never block the UI.

### Automation limitations

Due schedules and auto rules are evaluated:

- at launch,
- when the app returns to the foreground,
- once a minute while the app is in the foreground,
- and from explicit "Run now" buttons.

Runs are idempotent: a schedule run is keyed by `(schedule_id, scheduled_for)`
with a unique index, and auto rules have a 24-hour cooldown recorded in the
audit log. Background execution while the app is terminated is **not**
promised — that would need platform scheduling (WorkManager/BGTaskScheduler) and
a backend to be meaningful.

### Matching

`MatchingService.rank` accepts a donation draft and open requests, and returns
sorted `ScoredMatch` values. It hard-filters unverified/inactive NGOs, closed
requests, category mismatches and anything beyond the search radius, then scores
what remains. Each match carries human-readable `reasons`, which is what the UI
shows. `MatchingService` is an interface-shaped class, so the same call could be
served by a remote model later without touching the screens.

## Running

```bash
flutter pub get
flutter run            # Android / iOS / desktop
flutter run -d chrome  # Web
flutter test           # unit + widget tests
flutter analyze
```

Platform notes:

- **Windows/Linux/macOS** use `sqflite_common_ffi`. Desktop builds need the
  platform toolchain (Developer Mode on Windows for plugin symlinks).
- **Web** needs `web/sqlite3.wasm` and `web/sqflite_sw.js`. Both are checked in;
  to regenerate them run `dart run sqflite_common_ffi_web:setup`, or compile the
  worker yourself with `dart compile js tool/sqflite_sw.dart -o web/sqflite_sw.js`.
- The native SQLite binary for desktop/tests is fetched by the `sqlite3`
  package's build hook on first run; it is cached in `.dart_tool/hooks_runner`.

Tests open an in-memory database (`AppDatabase.open(path: inMemoryDatabasePath)`)
so they never touch the user's data.

## Data model

| Table | Purpose |
| --- | --- |
| `users` | accounts, PBKDF2 hash + salt, role, NGO link, status |
| `ngos` | partner profile, cause category, verification status, location |
| `ngo_requests` | needs with category, quantity, urgency, deadline, status |
| `donations` | donor gifts, assignment, status, schedule/rule provenance |
| `schedules` | recurring or one-time giving plans and their next run |
| `auto_rules` | automation triggers for a donor |
| `matches` | scored donation ↔ NGO request pairs with reasons |
| `sessions` | persisted sign-in |
| `audit_logs` | every administrative and automated change |
| `sync_outbox` | queued writes for a future backend |

Schema version lives in `AppDatabase.schemaVersion`; bump it and add the
migration to `AppDatabase.open` when the schema changes.

## Tests

- `test/widget_test.dart` — donor, NGO and admin sign-in, invalid credentials,
  and session persistence, all against an in-memory database.
- `test/matching_service_test.dart` — ranking, hard filters, preferred NGO
  bonus, score bounds and explanations.
- `test/schedule_calculator_test.dart` — weekly/biweekly/monthly cadence, same
  day handling, one-time expiry and end dates.
- `test/automation_test.dart` — due-schedule materialisation, schedule-run
  idempotency, manual runs, and the audit/outbox trail.
