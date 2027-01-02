# UC-06 — Gmail Academic Sync & ICS Calendar Subscriptions (6 Atomic Use Cases)

> **Subsystem:** Gmail & ICS Connectors
> **Goals Served:** `G2`, `G3`, `G4`
> **Owned Modules:** `lib/connectors/gmail/`, `lib/connectors/ics/`, `lib/core/parse/ics_parser.dart`, `lib/platform/google_oauth.dart`

---

## UC-06.1 — Connect Google Account via Native OAuth (Windows PKCE / Android Sign-In) (`P0`)
- **Actors:** Student (Primary), Google OAuth (Secondary)
- **Trigger / Entry Points:** Onboarding Step 2 or Settings → Sources → **Connect Google (Gmail & Optional Drive)**.
- **Preconditions:** Network available; OAuth client configuration present.
- **Main Success Scenario:**
  1. Displays clear scope summary **before** launching OAuth: `"QuizRadar requests read-only Gmail access to detect professor exam notices locally, and optional hidden Drive appDataFolder access for backup. No email ever leaves your device."`
  2. **Windows:** Opens system browser with PKCE (`S256`) and loopback listener on `127.0.0.1:<ephemeral_port>` with explicit CSRF `state` verification.
  3. **Android:** Launches native Android Google Sign-In / AppAuth flow.
  4. Exchanges code for access + refresh tokens, writes both strictly into OS `SecureStore`, saves user's display email in non-secret `kv`.
  5. Queues an initial **non-blocking** Baseline Gmail Sync (`isBaseline = true`, 0 historical alert flood) and reports honest status without blocking navigation.
- **Exception / Failure Paths:**
  - **E1 (User cancels browser / denies permission):** Closes loopback listener cleanly (no hanging port!), shows `"Google sign-in cancelled."`
  - **E2 (State mismatch / invalid callback):** Rejects callback immediately as security error; writes nothing to `SecureStore`.
- **Verification:** `test/google_oauth_test.dart`.

---

## UC-06.2 — Disconnect Google Account & Revoke Local Tokens (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Sources → Google → **Disconnect**.
- **Main Success Scenario:**
  1. Confirms disconnect (preserving local courses/manual items; optionally removing Gmail-only unedited evidence).
  2. Best-effort revokes token with Google revoke endpoint (if online) and unconditionally deletes access & refresh tokens from OS `SecureStore`, plus clears Gmail sync cursor metadata (`gmail_email`, `gmail_last_epoch`, `gmail_seen_ids`, `gmail_history_id`, `gmail_baseline_done`) from non-secret `kv`.
  3. Disables Gmail sync and Google Drive backup toggles cleanly.
- **Verification:** `test/google_oauth_test.dart`.

---

## UC-06.3 — Run Incremental Academic Gmail Sync (Reply Isolation & Spam Filter) (`P0`)
- **Actors:** Student or OS Scheduler (Primary), Google Gmail API (Secondary)
- **Trigger / Entry Points:** Manual Sync, Background Sync, or Settings → Gmail → **Sync Now**.
- **Preconditions:** Google connected; valid access token (auto-refreshed via refresh token if expired).
- **Main Success Scenario:**
  1. Opens `SyncRun(source: 'gmail', status: running)`.
  2. **Incremental History Cursor (`users.history.list`):** On non-baseline syncs when non-secret `kv['gmail_history_id']` is present, queries `GET /history?startHistoryId=<id>&historyTypes=messageAdded` (paginated via `nextPageToken` with minimal `fields` mask). When zero messages were added, finishes in **1 tiny HTTP request** (0 message fetches). On HTTP `404` (expired `historyId`) or baseline/missing cursor, seamlessly falls back to a bounded paginated (`maxPages = 3`, up to 150 messages) read-only `/messages` query scoped to `after:<sinceEpoch>` matching known `Course.instructorEmail` addresses, active course codes/aliases, OR academic keywords (`quiz`, `exam`, `midterm`, `final`, `assignment`, `rescheduled`, `cancelled`, `كويز`, `امتحان`).
  3. **Pre-Fetch Dedupe & Multipart Batch Fetch:** Filters out already-processed `previousSeenIds` *before* any message GET request. Fetches unseen messages using Google's `POST https://www.googleapis.com/batch/gmail/v1` (`multipart/mixed`, up to 50 sub-requests per batch) with partial response `fields` projection (`id,threadId,historyId,labelIds,snippet,payload(mimeType,headers(name,value),body/data,parts(...))`), automatically falling back to bounded concurrent GETs (concurrency 5, deterministic ordering) when the batch endpoint is unavailable, and aborting immediately on `AuthExpired`, HTTP `429`, offline, or `CancelToken`.
  4. **HTML Sanitization & Reply-Chain Isolation:** Strips HTML cleanly and isolates the **newest top-level message** above quote markers (`On ... wrote:`, `-----Original Message-----`, `>`) so an old quoted date from last month never overwrites a professor's new rescheduled date!
  5. **Negative-Signal Spam Filter:** Drops automated newsletters, marketing emails, password resets, and bulk university digests (0% false positives required on Corpus noise fixtures).
  6. Passes surviving academic emails into Announcement Parser (`UC-08.1`) and Reconciliation Engine (`UC-08.3`) with `AssessmentEvidence(source: gmail, sourceUrl: 'https://mail.google.com/mail/u/0/#inbox/<threadId>')` resolved via O(1) ID lookup.
  7. Emits `ChangeKind.professorEmail` events on non-baseline syncs for confirmed course/instructor emails.
  8. Advances `lastGmailSyncEpoch` and non-secret `gmail_history_id` cursor and commits `SyncRun(status: succeeded)`.
- **Exception / Failure Paths:**
  - **E1 (Access token expired & refresh returns `invalid_grant`):** Transitions to `AuthExpired` (`UC-05.5` single-notification recovery pattern) without touching local data.
  - **E2 (HTTP 429 rate limit — top-level or per-part inside batch):** Saves partial results for completed messages, preserves cursor, marks `SyncRun(status: partialSuccess)`, backs off cleanly.
  - **E3 (Expired `historyId` HTTP 404):** Seamlessly falls back to `after:<sinceEpoch>` `/messages` search without surfacing an error.
- **Verification:** `test/suites/connectors/gmail_and_ics_resilience_suite.dart`, `test/suites/connectors/gmail_history_batch_perf_suite.dart`, `test/suites/corpus/email_corpus_benchmark_suite.dart`.

---

## UC-06.4 — Subscribe to Remote ICS Feed URL or Import Local `.ics` File (`P1`)
- **Actors:** Student (Primary), ICS Provider (Secondary)
- **Trigger / Entry Points:** Settings → Sources → **+ Add ICS Calendar**, Onboarding Step 2, or Native Intake (`UC-07.5` / `UC-07.6`).
- **Inputs & Validation:**
  - Remote URL (`http://`, `https://`, or `webcal://` — automatically normalized `webcal://` → `https://`) + optional friendly label (e.g., `"Moodle Calendar"`), OR local `.ics` file picker.
  - Duplicate feed URL check prevents subscribing twice to the exact same feed.
- **Main Success Scenario:**
  1. System fetches & parses `.ics` payload (`UC-06.6`) with 15s timeout and validates it contains `BEGIN:VCALENDAR`.
  2. Displays compact preview: `"Found 12 assessments and 4 recurring classes."` Student confirms whether to import assessments only (default) or also recurring class slots.
  3. For remote URLs: persists feed subscription (`id`, `label`, `url`, `enabled: true`, `lastSyncedIso`, plus optional non-secret HTTP cache validators `etag`, `lastModified`, `contentSha256`) and reconciles events with `isBaseline = true`.
  4. For local `.ics` files: runs one-time import & reconciliation cleanly.
- **Exception / Failure Paths:**
  - **E1 (Not a valid ICS file / HTML login page):** Shows `"This link didn't return a valid .ics calendar file."`
- **Verification:** `test/connectors/ics_subscription_test.dart`.

---

## UC-06.5 — Manage, Pause, Retry or Remove ICS Subscriptions (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → Sources → ICS Feeds list.
- **Main Success Scenario:**
  1. Displays each subscribed feed with friendly name, host domain, last sync timestamp, item count, and last error (if any).
  2. Student can **Toggle Active/Paused**, **Sync Feed Now**, **Rename**, or **Remove Feed** (with option to keep or prune ICS-exclusive assessments while never touching corroborated Moodle/Manual items).
- **Verification:** `test/connectors/ics_subscription_test.dart`.

---

## UC-06.6 — Parse & Reconcile ICS Events (Timezones, DST, `RRULE` & `STATUS:CANCELLED`) (`P1`)
- **Actors:** System (Primary)
- **Trigger / Entry Points:** ICS feed sync or local `.ics` import.
- **Main Success Scenario:**
  1. Sends conditional HTTP headers (`Accept-Encoding: gzip`, `If-None-Match: <etag>`, `If-Modified-Since: <lastModified>`) when cached validators are present. On **HTTP 304 Not Modified**, skips parsing and reconciliation completely, updates `lastSyncedIso`, preserves `lastItemCount`/cache validators, clears `lastError`, and increments `unchangedFeedCount`.
  2. On HTTP 200, computes SHA-256 of the response body (`contentSha256`). If it matches the stored hash (for servers without ETag/304 support), skips parsing and reconciliation while refreshing `lastSyncedIso` and response `ETag`/`Last-Modified`. When all enabled feeds are unchanged (0 incoming assessments, cancellations, or recurring slots), `SyncRunRecorder` skips `reconcileAndPersist` completely (0 DB assessment/evidence reads & writes) and batches any new recurring slots.
  3. Unfolds RFC 5545 multi-line continuations (`\r\n ` / `\r\n\t`) and decodes escaped commas/newlines (`\,`, `\n`).
  4. Resolves `DTSTART` / `DTEND` accurately across UTC (`Z`), IANA `TZID`, Windows timezone aliases (e.g., `Egypt Standard Time`, `Eastern Standard Time`), and DST transitions into local date & 24h time.
  5. **All-Day Event Honesty (`INV-01`):** `VALUE=DATE` sets `dateIso` and strictly keeps `startTime = null`, `endTime = null` (never fabricates `00:00`).
  6. Expands `RRULE` (`FREQ=WEEKLY`, `BYDAY`, `UNTIL`, `COUNT`, respecting `EXDATE`) bounded strictly to the active `Semester` date window (or next 180 days if semester dates unset).
  7. Detects `STATUS:CANCELLED` events and flags matching evidence as cancelled/conflicted rather than leaving stale exams active.
  8. Matches course codes/names in `SUMMARY` / `CATEGORIES` / `DESCRIPTION` and routes assessments into `ReconciliationEngine` (`UC-08.3`) so a Moodle ICS feed + Moodle API never produce duplicate assessments!
- **Verification:** `test/suites/corpus/ics_corpus_benchmark_suite.dart` (10+ Gold Corpus fixtures), `test/suites/connectors/ics_drive_caching_perf_suite.dart`.
