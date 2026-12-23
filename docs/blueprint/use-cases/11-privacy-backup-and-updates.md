# UC-11 — Privacy, Encrypted Backup, Drive Sync & Updates (6 Atomic Use Cases)

> **Subsystem:** Backup, Data Portability, Security & Updates
> **Goals Served:** `G4`, `G6`
> **Owned Modules:** `lib/connectors/drive_sync/`, `lib/core/backup/encrypted_archive.dart`, `lib/platform/updater.dart`, `lib/ui/settings/`

---

## UC-11.1 — Enable & Sync Personal Backup to Google Drive `appDataFolder` (`P1`)
- **Actors:** Student (Primary), Google Drive API (Secondary)
- **Trigger / Entry Points:** Settings → Backup & Privacy → **Sync via Google Drive (App Data)** toggle, or **Back Up Now**.
- **Preconditions:** Google account connected (`UC-06.1`) with `drive.appdata` scope.
- **Main Success Scenario:**
  1. Builds schema-versioned payload (`formatVersion: 2`): semesters, courses, schedule slots, schedule exceptions, manual assessments, `AssessmentOverride`s, checklist items, custom events, syllabus weights, and non-secret settings.
  2. Runs mandatory **Privacy Scrub Assert** verifying zero tokens, zero OAuth secrets, zero API keys, and zero raw email bodies (unless Student explicitly enabled notes sync).
  3. Uploads single compressed JSON (`quizradar_backup_v2.json`) exclusively into Google Drive's hidden `appDataFolder` (QuizRadar has zero permission to read or list any other Drive files).
  4. Persists `lastDriveBackupIso` and remote file revision ID.
- **Exception / Failure Paths:**
  - **E1 (Offline):** Queues deferred backup cleanly without error spam; shows `"Pending backup when online"`.
- **Verification:** `test/connectors/drive_backup_test.dart`, `test/core/backup_and_security_scrub_test.dart`.

---

## UC-11.2 — Resolve Cross-Device Google Drive Backup Conflict (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** App detects that the remote `appDataFolder` revision was updated by another device (e.g., Windows edited timetable while Android edited a checklist) since last sync.
- **Main Success Scenario:**
  1. Performs deterministic per-entity merge by `updatedAtIso` for non-conflicting records (e.g., new checklist checkmarks on Android + new class slot on Windows merge automatically with zero prompt!).
  2. Only when the **same entity** was modified on both devices with conflicting values, displays a concise comparison sheet showing Local vs Remote counts & timestamps with 3 choices: **Smart Merge (Newest Wins)**, **Keep This Device**, or **Restore Remote Backup**.
  3. Executes chosen resolution atomically inside SQLite transaction and uploads reconciled snapshot.
- **Verification:** `test/connectors/drive_backup_conflict_test.dart`.

---

## UC-11.3 — Export Local Encrypted `.qradar` (AES-GCM) or Plain JSON Backup (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Backup & Privacy → **Export Local Backup**.
- **Inputs & Validation:**
  - Format choice: **Encrypted Archive (`.qradar`, recommended)** requiring passphrase ≥ 8 chars + confirm match, OR **Plain JSON (`.json`)** showing explicit notice (`"Unencrypted file — readable by anyone with file access; contains no passwords or tokens"`).
- **Main Success Scenario:**
  1. Generates scrubbed `formatVersion: 2` JSON payload (same Privacy Scrub Assert as `UC-11.1`).
  2. For `.qradar`: derives 256-bit key via PBKDF2-HMAC-SHA256 (high iteration count + random 16-byte salt + random 12-byte nonce) and encrypts with authenticated AES-256-GCM, writing versioned header + salt + nonce + ciphertext + MAC tag.
  3. Saves via native OS file save dialog (`file_picker` / Android SAF) and confirms file name & size.
- **Postconditions & Invariants:** Automated security test confirms exporting while Moodle token, Google OAuth token, and Gemini API key are stored in `SecureStore` produces **zero occurrences** of any secret substring in the exported file!
- **Verification:** `test/core/backup_and_security_scrub_test.dart`.

---

## UC-11.4 — Restore Local Backup or Legacy `v4`/`v6` Archive (Atomic Preview & Rollback) (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Backup & Privacy → **Restore Backup**, or Onboarding Step 2 → **Restore Backup**.
- **Main Success Scenario:**
  1. Student selects a `.qradar` or `.json` file.
  2. If `.qradar`, prompts for passphrase and authenticates AES-GCM tag before parsing.
  3. Detects schema version (`v4`, `v6`, or `v7/formatVersion: 2`); if legacy `v4`/`v6`, runs deterministic upgrader in memory (`test/fixtures/v4_backup.json` verified).
  4. Displays **Restore Preview**: exact counts (`2 semesters, 6 courses, 18 slots, 14 manual/overridden assessments, 22 checklist items`) and mode selector (**Merge into current data** vs **Replace local data**).
  5. Student confirms → executes entire restore inside a single SQLite transaction (automatic full rollback if any error occurs); cancels & reschedules OS reminders; refreshes UI/Tray/Widget.
- **Exception / Failure Paths:**
  - **E1 (Wrong passphrase or tampered/corrupted `.qradar`):** AES-GCM authentication fails cleanly with `"Incorrect passphrase or corrupted backup file"` — zero DB writes.
  - **E2 (Unknown future `formatVersion > 2`):** Shows `"This backup was created by a newer version of QuizRadar — update the app to restore it."`
- **Verification:** `test/core/backup_and_security_scrub_test.dart` (round-trip encrypted, wrong passphrase, tampered bytes, legacy `v4_backup.json` migration).

---

## UC-11.5 — Check for Updates via GitHub Releases & Verify Semver/Channel (`P1`)
- **Actors:** Student or System (Primary), GitHub Releases API (Secondary)
- **Trigger / Entry Points:** Settings → Updates → **Check Now**, or passive once-per-24h check on app launch (toggleable in Settings).
- **Main Success Scenario:**
  1. Calls `GET https://api.github.com/repos/TheDragonSoft/QuizRadar/releases/latest` (or `/releases` if user opted into pre-release channel) with 10s timeout.
  2. Parses strict semver (`major.minor.patch`) and compares against running `pubspec.yaml` version.
  3. Ignores draft & pre-release tags unless Student explicitly enabled `"Include pre-releases"`.
  4. If newer version exists: displays version badge (`v7.1.0`), release date, markdown release highlights, matching OS asset size, and optional SHA-256 checksum from `SHA256SUMS.txt`.
  5. If current: displays `"You're on the latest version (v7.0.0)"`.
- **Exception / Failure Paths:**
  - **E1 (Offline or GitHub API HTTP 403 rate limit):** Passive check fails silently; manual check displays `"Couldn't reach GitHub Releases right now — check again later."`
- **Verification:** `test/platform/updater_semver_test.dart`, `test/security_and_updater_test.dart`.

---

## UC-11.6 — Launch Safe Platform Update Download (Windows x64 / Android APK) (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Update available card → **Download Update** or **View Release Notes**.
- **Main Success Scenario:**
  1. Selects exact asset matching current OS & architecture (`QuizRadar-vX.Y.Z-windows-x64.zip` / `.exe` on Windows; `QuizRadar-vX.Y.Z-android-arm64.apk` on Android).
  2. Validates download URL host strictly (`https://github.com/TheDragonSoft/QuizRadar/...` or `https://objects.githubusercontent.com/...`) before launching (`INV` security check — rejects arbitrary redirect hosts).
  3. Opens download URL or the static website Download page (`site/download/`) in external browser so the OS handles download & signature/checksum verification cleanly.
- **Verification:** `test/platform/updater_semver_test.dart`.
