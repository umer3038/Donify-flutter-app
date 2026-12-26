# Firebase sync setup

Donify is offline-first: every screen reads from SQLite, and Firebase is the
shared replication layer. The app works exactly as before when Firebase is not
configured. Once it is configured, changes are uploaded from a durable outbox
and remote changes are streamed back into SQLite in real time.

## 1. Current state of this workspace

The app is already bound to the Firebase project **`donify-c35ab`**:

| Item | Status |
| --- | --- |
| `lib/firebase_options.dart` | Real Android, iOS and Web options |
| `android/app/google-services.json` | Present (`org.donify.app`) |
| `ios/Runner/GoogleService-Info.plist` | Present and added to the Runner resources |
| `android/settings.gradle.kts` + `android/app/build.gradle.kts` | `com.google.gms.google-services` plugin wired |
| `.firebaserc` | Defaults to `donify-c35ab` |
| Firestore database | Created (Native mode) |
| `firestore.rules` | Deployed |
| Email/Password provider | Enabled and verified with a real sign-in |

### Email/Password sign-in

Email/Password is enabled in the console, so the CLI Admin API now returns
`INVALID_LOGIN_CREDENTIALS` for unknown emails instead of
`CONFIGURATION_NOT_FOUND`.

If you ever point the app at a new project, enable it first:

1. Open <https://console.firebase.google.com/project/donify-c35ab/authentication/providers>
2. **Get started** if prompted → **Email/Password → Enable → Save**.
3. Under **Authentication → Settings → Authorized domains**, add every host the
   web build is served from (`localhost` is pre-authorised).

Until a provider is enabled, the app still works — it stays on local SQLite and
the outbox keeps every write queued.

### Google sign-in (web)

The web build offers **Continue with Google** on the sign-in and registration
screens. It uses Firebase's popup flow, so it must be enabled once in the
console:

1. Open <https://console.firebase.google.com/project/donify-c35ab/authentication/providers>
2. **Add new provider → Google → Enable → Save**.
3. Pick a project support email, then save.
4. Confirm the hosting domain is listed under **Authentication → Settings →
   Authorized domains** (`donify-c35ab.web.app` and `localhost`).

Behaviour:

- A brand-new Google user is created as an active **donor**.
- An existing email/password or NGO account that signs in with Google keeps its
  role and status; the Google uid is linked to the shared profile.
- If the email is already linked to a different Firebase credential, the app
  asks the person to use their password instead of silently merging accounts.
- Google sign-in is web-only for now. The mobile builds keep the email/password
  flow until the native Google SDK is added.

## 2. Regenerating the configuration

If you add platforms or rotate apps, from `flutter_application_1/`:

```bash
dart pub global activate flutterfire_cli
flutterfire configure --project donify-c35ab
```

That overwrites `lib/firebase_options.dart` and the native config files with
fresh values. The committed files already match this project, so it is only
needed after console changes.

### Android and iOS extras

The Gradle plugin is already registered (`com.google.gms.google-services`
`4.4.4` in `android/settings.gradle.kts`, applied in
`android/app/build.gradle.kts`). The iOS plist is part of the Runner target, so
`flutter build ios` bundles it. Run `pod install` inside `ios/` after pulling
new plugins.

## 3. Deploying the security rules

```bash
firebase deploy --only firestore:rules --project donify-c35ab
```

The rules make `role` and `status` privileged: a signed-in user can edit their
own profile but cannot promote themselves, and only an administrator can verify
or suspend NGOs. The first administrator is claimed once through
`donify_meta/bootstrap`, and that claim is restricted to the owner email in
`isSetupOwner()` (currently `umershakeel.cs@gmail.com`) with a verified email
address. Change that address and redeploy the rules before handing the workspace
to a different owner.

Operational collections (donations, schedules, requests, matches, notifications
and audit entries) are still writable by any signed-in partner. Move those
writes behind Cloud Functions or a trusted server before a public launch.

## 4. Deploy the web app

`firebase.json` serves the Flutter web build from Firebase Hosting with a
single-page rewrite:

```bash
flutter build web --release \
  --dart-define=DONIFY_AI_URL=https://donify-parse.donify35.workers.dev/parse
firebase deploy --only hosting --project donify-c35ab
```

Live URL: **https://donify-c35ab.web.app**. Open it once and create the
administrator from the sign-in screen using the owner email configured in
`firestore.rules`.

## 5. Build and run

```bash
flutter pub get
flutter run -d chrome
```

On first launch after an upgrade, existing installs migrate SQLite to the
current schema (v10: Firebase UID, cooldowns, tombstones, demo cleanup, user
directory) without losing real accounts or content. The old demo workspace is
removed and tombstoned so it cannot be restored by sync.

## How sync works

- **Collections:** `donify_users`, `donify_ngos`, `donify_ngo_requests`,
  `donify_donations`, `donify_schedules`, `donify_auto_rules`,
  `donify_matches`, `donify_notifications`, `donify_audit_logs`,
  `donify_cooldowns`.
- **Writes:** repositories write SQLite first and append a complete row to
  `sync_outbox`. The uploader drains the outbox on launch, on resume, within
  about a second of any local write, every 30 seconds as a safety net, and on
  the admin **Sync now** button.
- **First run:** a production install starts empty — no demo accounts or
  content are uploaded. Rows appear as real users register, partners publish
  requests and donors give. Before uploading, the client fetches the remote
  document and skips the write when Firestore already holds a newer version, so
  a second device can never reset live data.
- **Reads:** Firestore snapshot listeners apply each document into SQLite.
  A launch/resume pull runs in dependency order (users → NGOs → requests →
  donations …) so foreign keys exist before child rows.
- **Conflicts:** every document carries `updated_at`. The newest timestamp
  wins, both on pull and before a push.
- **Deletes:** queued as tombstones (`deleted_at`) so an offline device cannot
  resurrect deleted schedules, rules or notifications.
- **Sessions and credentials never sync.** Password hashes, salts, recovery
  answers and lockout counters stay in the device SQLite database. Firebase
  Auth holds the shared credential.

## Authentication

- New accounts are created in Firebase Auth when it is configured; the local
  SQLite row mirrors the profile (name, role, NGO link, status).
- Local PBKDF2 sign-in remains the offline fallback. If the local password is
  stale, the app attempts Firebase Auth and refreshes the local hash on success.
- Accounts created before Firebase was enabled are linked on their next online
  sign-in. The app sends a verification email, and the Firebase uid is written
  to the shared profile only after the address is verified, so a pre-Firebase
  profile cannot be claimed by someone who only knows its email.
- On a new device, the first sign-in for an account created elsewhere uses
  Firebase Auth and downloads the profile before opening the dashboard.
- **No demo accounts ship in release builds.** A fresh install is empty; use
  the first-run administrator setup, then register real donors and partners.
- **No administrator is seeded.** A fresh install shows **Set up
  administrator** on the sign-in screen. Use the owner email configured in
  `firestore.rules`; when online, the chosen email/password becomes a Firebase
  Auth account and the profile is mirrored to Firestore. The first attempt
  sends a verification email — click the link and submit the form again to
  finish. The first setup also claims `donify_meta/bootstrap`, which Firestore
  uses to authorise role and NGO changes. After that, other devices are told
  that an administrator already exists.
- Self-service password changes update Firebase when a session is present.
  Administrator resets apply locally and also trigger a Firebase password
  reset email when Firebase is configured.

## NGO verification and category cooldown

- Registration creates an NGO with `verification_status = pending`.
- Pending NGOs can browse but cannot publish requests, receive donations or
  appear in donor matching.
- An administrator must verify the NGO from **Admin → NGOs**.
- When a request is fulfilled (by accepted donations) or closed, the same NGO
  cannot publish another request in that category for **one hour**. The
  cooldown is stored in `ngo_category_cooldowns` and syncs to every device.
- If the request reopens because a handoff expired or a donation was cancelled,
  the cooldown is removed automatically.

## Sync gating

Firestore rules require a signed-in user, so the outbox is drained only once
Firebase Auth reports a session. `SyncService` listens to the auth state and
starts uploading/pulling as soon as sign-in succeeds — no restart needed. Rows
queued before sign-in simply stay in `sync_outbox`.

## Troubleshooting

| Symptom | Check |
| --- | --- |
| Sync count stays flat after login | Email/Password provider not enabled in the Firebase console (see step 1). |
| `permission-denied` in logs | Deploy `firestore.rules`; confirm the user is signed in to Firebase. |
| Sign-in works offline, not online | The Firebase account may use a different password; change it while online or use password recovery. |
| Sync count does not drop | Inspect `sync_outbox.last_error` in the admin panel; usually rules or network. |
| Admin setup cannot claim the workspace | Use the owner email in `firestore.rules` (`isSetupOwner()`), or change it and redeploy. If a failed attempt left an orphaned `donify_meta/bootstrap`, delete that document in the Firebase console (clients cannot delete it) and retry. |
| Setup says the owner email already exists | Delete the unverified account under **Authentication → Users** in the Firebase console, then submit the form again. An unverified account cannot claim the workspace. |
| Web sign-in fails with `auth/unauthorized-domain` | Add the host (for example `localhost`) under Firebase **Authentication → Settings → Authorized domains**. |
| Windows build fails with symlink error | Enable Windows **Developer Mode** so Flutter can create plugin links. |

## Verification

`flutter analyze`, `flutter test` (115 tests) and `flutter build web --release`
pass. Against `donify-c35ab`, the following were confirmed with real network
calls:

- Firebase initialises on web; the JS SDK loads with no console errors.
- The demo accounts and demo workspace were removed from the app and the live
  project. A fresh Firestore workspace starts empty.
- Editing a request document in Firestore updates the running app within
  seconds via the snapshot listener.
- Synced user documents contain profile fields only (no hashes or answers).

Still device-dependent: a two-phone test, push-style background sync while the
app is terminated, and App Store / Play Console signing.
