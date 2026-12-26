# Donify

Donify is an offline-first donation platform for donors, verified NGO partners
and platform administrators. Accounts, NGOs, requests, donations, schedules,
matches, notifications, metrics and the audit trail all live in a local SQLite
database, so every screen works without a backend.

## First administrator

Donify ships without demo accounts or a seeded administrator; no credentials
live in source. On a fresh install the sign-in screen shows **“Set up
administrator”**: enter a name, email and password (8+ characters). That account
is the only one with admin access, it is created once, and later devices are
refused if an administrator already exists in Firestore. When online, a matching
Firebase Auth account is created so the administrator can sign in on any device.

The first-run claim is gated by the owner email in `firestore.rules`
(`isSetupOwner()`, currently `umershakeel.cs@gmail.com`) and requires a verified
email. Use that address on the setup screen, or change the rule and redeploy
before setting up a different owner. The first attempt sends a Firebase
verification email; click the link and submit the form again to finish. This
stops a brand-new or unverified Firebase account from claiming the workspace.

After setup the app opens the admin dashboard automatically. Later, sign in with
the same email and password; the auth gate sends administrators to the admin
workspace and everyone else to their donor or partner dashboard.

## Where the data is shown

- **Admin dashboard** — Overview (metrics and audit trail), Partners (NGO
  profiles and requests), Donations, Schedules, Users, and Data (totals for
  every collection plus the pending upload queue).
- **Firebase Console** — **Firestore Database → `donify_*` collections** holds
  the shared copy of every synced record. This is the place to inspect raw
  documents and fields.
- **On the device** — SQLite is the offline source of truth. The admin views
  read this mirror, so they keep working without a connection.
- A fresh install is empty by design. Data appears as real donors register,
  partners submit NGO profiles and requests, and donations are posted.
- Sample data for development is not seeded in release builds. Tests opt into
  the fixture through `test/support/seeded_database.dart`.

## What works

- **Authentication** — registration for donors and NGO partners, persisted
  sessions, five-attempt lockout, password change, security-question recovery
  and administrator-issued temporary passwords.
- **Donation lifecycle** — draft/queued/matched → awaiting pickup → in transit →
  received → completed, with cancellation. Reserved request quantities are
  released when a donation is cancelled or its handoff window expires.
- **Handoff timer** — accepting a match starts a two-hour window. When it
  expires, the donation returns to the donor's open donations, the NGO
  commitment is released and both sides get an in-app notification.
- **Schedules** — one-time, daily, weekly, biweekly and monthly giving with a
  date, time, category, quantity and optional end date. Donors can pause,
  resume, edit, delete and run schedules manually.
- **Auto-donation rules** — category/urgency/quantity rules with a monthly cap
  and a 24-hour cooldown, evaluated by the in-app automation engine. Each rule
  has one of three modes: **notify only** (a note such as "3 food requests fit
  your rule. Donate now?" and no donation), **draft** (a donation the donor
  reviews and sends), or **auto-queue** (a queued donation at once). The rule
  sheet also shows a live preview of what the rule would do right now; the
  preview writes nothing.
- **Explainable matching** — deterministic ranking by category fit, quantity
  coverage, urgency, distance, deadline pressure and preferred NGO, with the
  reasons shown in the UI.
- **Notifications** — a persistent in-app centre with an unread badge for
  handoffs, schedule runs, account/verification changes and admin password
  resets. No push provider is required.
- **Admin panel** — metrics, NGO verification/rejection/suspension, request
  moderation, donation completion/cancellation/reassignment, schedule oversight,
  user role changes, account suspension, password resets and an audit trail.
- **NGO publishing gate** — an NGO must be verified and active before it can
  publish requests or appear in donor matches.
- **Category fairness cooldown** — after an NGO's request is fulfilled or
  closed, it cannot publish another request in that category for one hour.
  Reopening the request (for example when a handoff expires) lifts the
  cooldown.
- **Firebase sync** — SQLite stays the offline source of truth while Firebase
  Auth, Firestore listeners and a durable outbox replicate users, NGOs,
  requests, donations, schedules, rules, matches, notifications, cooldowns and
  audit entries across devices. See [FIREBASE_SETUP.md](FIREBASE_SETUP.md).

## Architecture

```
lib/
  app/            app shell, auth gate, Riverpod providers
  core/           enums, formatting, PBKDF2 hashing, geo, UI helpers, widgets
  data/
    db/           AppDatabase (schema v4, migrations, test fixture, notifications)
    repositories/ auth, ngo, donation, notification, schedule, admin
    sync/         Firebase bootstrap, Firestore sync, outbox + RemoteApi seam
  domain/
    models/       immutable models and joined view objects
    matching/     matching engine
    scheduling/   next-run calculator
    automation/   schedule + auto-rule evaluation
  features/
    auth/         login, registration, recovery, change password
    dashboard/    donor/NGO home, composer, detail, history, impact, schedules
    matching/     match cards
    notifications/ notification centre and bell
    admin/        overview, NGOs, donations, schedules, users
  styles/         colours and text styles
```

Screens watch Riverpod `StreamProvider`s, repositories read and write SQLite,
and `AppDatabase.notifyChanged()` re-emits every watched stream. The UI never
talks to the database directly.

### Offline-first and sync

- The local database is the source of truth. Writes also append a complete row
  to `sync_outbox` and `audit_logs`.
- `SyncService` drains the outbox through a `RemoteApi`. If the backend is not
  configured, `NoopRemoteApi` reports “not configured”, so the outbox grows
  safely while the app stays fully usable.
- Firestore rules require a signed-in user, so uploads wait until Firebase Auth
  has a session; the service listens to the auth state and starts immediately
  after sign-in.
- With Firebase configured, Firestore snapshot listeners apply remote changes
  into SQLite in real time. A launch/resume pull runs in dependency order so
  parent rows exist first. Local writes are uploaded within about a second.
- Conflicts use `updated_at` last-write-wins. Deletions are tombstoned with
  `deleted_at` so an offline device cannot resurrect a removed row.
- Failed pushes stay in the outbox with an incremented attempt count. Sessions
  and password material never sync.
- The project is wired to the Firebase project `donify-c35ab` (Android, iOS and
  web configs are committed). Enable Email/Password in the console once, then
  deploy `firestore.rules`; the full guide is in
  [FIREBASE_SETUP.md](FIREBASE_SETUP.md).

### Security

- Firestore rules treat `role` and `status` as privileged profile fields. A
  signed-in user can edit their own name/contact details but cannot promote
  themselves or reactivate a suspended account. Only the bootstrap
  administrator (or an administrator they promote) can change roles, verify or
  suspend NGOs, or delete NGO rows.
- The first administrator claims `donify_meta/bootstrap` exactly once. The
  document is create-only and restricted to the configured owner email, so a
  new account cannot win the first-run race.
- Passwords and recovery answers are hashed with PBKDF2-HMAC-SHA256, a random
  16-byte salt and a per-user iteration count. Debug/testing uses 12,000
  iterations; release builds use 150,000. Existing hashes are transparently
  upgraded on the next successful sign-in.
- Five failed sign-ins lock the account for five minutes. Suspending an account
  deletes its sessions immediately.
- Password changes and administrator resets invalidate other sessions.
- Recovery answers are normalized to lower case and compared in constant time.
- The database is local to the device; hashes never appear in audit or sync
  payloads.

### Schema migrations

`AppDatabase.schemaVersion` is **9**. Version 1–8 databases are upgraded in
place: security columns, Firebase UIDs, match/notification timestamps, NGO
category cooldowns, sync tombstones, the auto-rule notify mode, and (v9) the
per-factor match breakdown plus the shared `matching_config` row are added. Version 4 removes the demo
workspace that older releases seeded (identified by stable demo ids) and writes
tombstones so it cannot be restored by sync. Real accounts, donations and
notifications created after the upgrade are preserved.

## Running

```bash
flutter pub get
flutter run            # Android / iOS / desktop
flutter run -d chrome  # Web
flutter test
flutter analyze
```

Platform notes:

- **Windows/Linux/macOS** use `sqflite_common_ffi`. Windows desktop builds need
  the Visual Studio “Desktop development with C++” workload; web and tests do
  not.
- **Web** needs `web/sqlite3.wasm` and `web/sqflite_sw.js`. Both are checked in.
  To regenerate them run `dart run sqflite_common_ffi_web:setup`, or compile the
  worker with
  `dart compile js tool/sqflite_sw.dart -o web/sqflite_sw.js`.
- Native desktop/test SQLite is fetched by the `sqlite3` build hook and cached
  in `.dart_tool/hooks_runner`.

### Android release signing

Release builds fall back to the debug key so `flutter build apk --release`
works locally. For store builds:

1. Create an upload keystore, for example
   `keytool -genkey -v -keystore android/keystore/upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`.
2. Copy `android/key.properties.example` to `android/key.properties` and fill in
   the passwords and `storeFile` path.
3. Run `flutter build appbundle --release`.

`key.properties`, `*.jks` and `*.keystore` are Git-ignored.

### Continuous integration

The workflow at the workspace root (`.github/workflows/ci.yml`) runs
`flutter analyze`, the full test suite and a release web build from
`flutter_application_1/`.

## Data model

| Table | Purpose |
| --- | --- |
| `users` | account, PBKDF2 hash/salt/iterations, lockout, recovery question, role, NGO link |
| `ngos` | partner profile, cause category, verification status, location |
| `ngo_requests` | needs with category, quantity, urgency, deadline, status |
| `donations` | gifts, assignment, lifecycle status, handoff expiry, provenance |
| `schedules` | recurring or one-time giving plans and their next run |
| `auto_rules` | category/urgency/distance triggers for a donor with a notify/draft/queue mode |
| `matches` | scored donation ↔ NGO request pairs with reasons and a factor breakdown |
| `matching_config` | one shared row with the five match weights |
| `sessions` | persisted sign-in |
| `notifications` | per-user in-app notifications and read state |
| `audit_logs` | administrative and automated changes |
| `ngo_category_cooldowns` | one-hour same-category publishing block per NGO |
| `sync_tombstones` | deleted remote rows that must not be resurrected |
| `sync_outbox` | queued writes for Firebase or another backend |

## Match scoring

Every donation ↔ NGO request pair gets a score from 0 to 100. The score is a
weighted sum of five factors, each stored between 0 and 1 in
`matches.factors`:

| Factor | Default weight | How it is measured |
| --- | --- | --- |
| Distance | 30% | Haversine km, full marks at 0 km, 0 at 10 km |
| Category | 25% | 1 when the categories are the same, else 0 |
| Quantity | 20% | 1 when the offer equals the remaining need, less for a much bigger or smaller offer |
| Urgency | 15% | Request urgency (70%) plus how close the needed-by date is (30%) |
| Reliability | 10% | Share of the partner's assigned donations that completed; 0.6 for a new partner |

Hard filters run before scoring: only open requests, verified and active
partners, no partner inside a category cooldown, no partner farther than 10 km,
and (by default) the same category.

Weights live in the single `matching_config` row and are editable on
**Admin → Matching**. They are saved as shares that add up to 100%, so the score
keeps its 0–100 scale. The same screen lists the newest stored matches with
their factor breakdown, and the Overview card shows the average of those
scores.

Matching runs on the device. Two limits follow from that, both accepted for a
zero-cost deployment: a signed-in client could write its own score, and a
partner can recompute the score itself, so a false score gains nothing; and
there is no server push, so a partner sees a new donation when the app opens or
is online. Real server-side ranking, top-5 notification order and the AI
explanations need Cloud Functions, which need the paid Blaze plan.

## Reading text into a donation

At the top of **Post a donation**, the donor can type one line in their own
words, for example “20 kg of rice and 5 gently used blankets”. The app reads it
into a list of items. The donor taps **Use** on one item to fill the title,
category, quantity, unit, condition and description, checks the fields, then
presses **Post donation**. Nothing posts by itself, and each item becomes its
own donation.

There are two readers, in this order:

1. **AI reader (optional).** The sentence goes to a small Cloudflare Worker
   (`worker/gemini-parse`) that calls Gemini with a key stored inside the
   Worker, with a keyless Workers AI backup on the free Cloudflare allowance.
   Neither key nor account detail is in the app, so a copied build cannot leak
   it. See `worker/gemini-parse/README.md` for the free setup steps.
2. **Local word list.** If no endpoint is set, the call fails, or the answer is
   unusable, `DonationTextParser` reads the text on the device. It knows common
   goods in the six categories, digits and number words (“a dozen”), units, and
   the three condition words. It never guesses a category: text with no known
   item gives an empty list and the donor fills the form by hand.

Enable the AI reader at build time:

```bash
flutter build web --release \
  --dart-define=DONIFY_AI_URL=https://donify-parse.donify35.workers.dev/parse
```

Without that flag the app is fully local. The Worker accepts 3–600 characters,
returns at most 5 items, drops any item with an unknown category, and the app
re-checks every field before it fills the form.

The free tier has no bank card, but it has limits: 100,000 Worker requests per
day, a daily Workers AI allowance, and a daily Gemini quota per model when a
key is stored. Google may use free-tier Gemini prompts to improve its products.
The app tells the donor when the AI reader is on. The sentence leaves the
phone only in that mode.

## Automation limits

Due schedules, stale handoffs and auto rules are evaluated at launch, on resume,
once a minute while the app is in the foreground, and from explicit “Run now”
buttons. Runs are idempotent: schedule runs are keyed by
`(schedule_id, scheduled_for)` with a unique index, and auto rules use a 24-hour
cooldown recorded in the audit log (`automation.queued` or
`automation.notified`). A notify-only rule sends at most one note per rule per
day, and that note does not use the monthly donation limit. Execution while the app is fully terminated
is **not** promised; that needs platform background scheduling and a backend.

## Tests

- `test/widget_test.dart` — donor, NGO and admin sign-in, invalid credentials,
  no demo shortcuts and session persistence against an in-memory database.
- `test/auth_test.dart` — account sign-in, lockout, password change, recovery,
  admin reset, NGO registration, duplicate email rejection and a clean
  production start.
- `test/lifecycle_test.dart` — handoff expiry/release, drop-off, receipt,
  completion, cancellation, match acceptance and notification read state.
- `test/migration_test.dart` — v1 → v3 schema migration without losing accounts.
- `test/sync_test.dart` — last-write-wins, tombstones, cooldown sync, prompt
  upload after a write and outbox replay against an in-memory remote.
- `test/cooldown_test.dart` — one-hour category block, close/fulfil triggers and
  release when a request reopens.
- `test/matching_service_test.dart` — the five factors, their weights, hard
  filters (unverified, inactive, closed, cooling down, 10 km), ranking, preferred
  NGO tie-break, score bounds and explanations.
- `test/match_weights_test.dart` — default and stored weights, scaling to 100%,
  fallbacks, JSON round trip and the cached values.
- `test/donation_text_parser_test.dart` — the local word list: numbers, units,
  several items in one sentence, titles, conditions, category guesses and text
  it cannot read.
- `test/donation_parse_service_test.dart` — AI answer mapping, request shape
  with no key on the device, and fallback to the word list on error, bad JSON
  or unusable items.
- `test/schedule_calculator_test.dart` — cadence, same-day handling, one-time
  expiry and end dates.
- `test/automation_test.dart` — due-schedule materialisation, idempotency, manual
  runs and the audit/outbox trail.

## Live-backend verification

The project `donify-c35ab` is wired in and was exercised end to end:

- The demo accounts and demo workspace were removed from both the app and the
  live project. A fresh Firestore workspace starts empty; the first
  administrator is created through the sign-in screen.
- Download path verified by editing a request title in Firestore: the open app
  updated the donor feed within seconds through the snapshot listener.
- Synced user documents contain profile fields only — no password hash, salt,
  recovery answer or lockout counter.

## Deploy (web)

`firebase.json` now serves the Flutter web build from Firebase Hosting with a
single-page rewrite.

```bash
flutter build web --release \
  --dart-define=DONIFY_AI_URL=https://donify-parse.donify35.workers.dev/parse
firebase deploy --only hosting --project donify-c35ab
firebase deploy --only firestore:rules --project donify-c35ab   # optional
```

The deployed site is **https://donify-c35ab.web.app**. Open it once and use
**Set up administrator** to create the administrator with your own credentials.

For Android release builds, copy `android/key.properties.example` to
`android/key.properties`, point it at an upload keystore and build
`flutter build appbundle --release`. Without that file Gradle falls back to the
debug signing key.

## Known limitations

- **Operational collections are still client-authoritative.** Role and status
  changes, NGO verification and NGO deletion are enforced by rules, but any
  signed-in partner can still write donations, schedules, requests, matches,
  notifications and audit entries. A production launch should move those writes
  behind Cloud Functions or a trusted server.
- **Notifications and audit entries are advisory.** They are scoped by local
  ids rather than Firebase uids, so a signed-in partner could forge one. Do not
  use the audit log as a legal or billing record.
- **No App Check.** Firebase App Check is not enabled, so a leaked API key can
  be used outside the app. Add App Check before a public launch.
- **Administrator provisioning is first-run.** The setup button is client-side
  and refuses to create a second admin only when Firestore is reachable; a
  device that is offline while provisioning can still create a local admin that
  will not sync. For a public deployment, provision once from a trusted device
  while online.
- **No demo accounts ship in release builds.** A fresh install is empty; use
  the first-run administrator setup, then register real donors and partners.
- **Notifications are in-app only.** There is no push/FCM delivery, so nothing
  arrives while the app is closed.
- **Background work stops with the app.** Sync and the automation scheduler run
  on launch, on resume, every 30 seconds in the foreground and on demand — not
  while the process is terminated.
- **The Firebase project is committed** (`donify-c35ab`). Point the app at your
  own project with `flutterfire configure` before publishing a fork.
- iOS and Windows builds were not compiled here (no macOS host and the Windows
  C++ workload is missing on this machine).


