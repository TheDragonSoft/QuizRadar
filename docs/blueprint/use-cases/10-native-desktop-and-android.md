# UC-10 — Native Desktop, Android Widget, Background Sync & Appearance (6 Atomic Use Cases)

> **Subsystem:** Native OS Surfaces & Ergonomics
> **Goals Served:** `G1`, `G4`, `G5`
> **Owned Modules:** `lib/platform/background_sync.dart`, `lib/platform/desktop_tray.dart`, `lib/platform/android_widget.dart`, `lib/ui/shell/`, `lib/theme/`

---

## UC-10.1 — Configure & Run Single-Flight Background Sync (`P0`)
- **Actors:** Student (Configuration) & OS Scheduler (Execution)
- **Trigger / Entry Points:** Settings → Background Sync interval (`Off / Manual`, `15 min`, `30 min` default, `60 min`); Windows periodic timer; Android WorkManager periodic worker.
- **Main Success Scenario:**
  1. Changing interval immediately reschedules the Windows timer or Android WorkManager `ExistingPeriodicWorkPolicy.update` with `NetworkType.CONNECTED`.
  2. Every sync invocation acquires a **single-flight mutex lock** with a **coalescing pending queue** — duplicate background timer triggers coalesce cleanly without double runs, while newly connected sources or manual retries queued during an active run execute immediately in a coalesced follow-up pass instead of being silently dropped.
  3. Enabled sources (Moodle, Gmail, ICS feeds) execute their remote network fetches **concurrently**, each with an independent timeout guard (default 60s) backed by its own per-source cooperative HTTP `CancelToken`, while local SQLite reconciliation and commits are serialized through an internal commit lock so concurrent sources never race on DB writes. Disconnecting a single source cancels only that source's token while sibling sources finish cleanly. Courses and Radar reload progressively only when data changes, single-item interactive mutations patch in-memory state with 0 DB reloads, `SecureSecretStore` serves repeated reads from a volatile write-through cache, and exam reminders combine deterministic fingerprint fast-skip with per-ID diffed OS scheduling (`latest_10y` timezone bundle) to eliminate unnecessary IPC churn.
  4. On completion, refreshes `GlanceSnapshot` (Win32 Tray + Android Widget with input-slice & canonical payload diffing) and dispatches Quiet-Hours-aware alerts (`UC-09.4`, `UC-09.5`).
- **Verification:** `test/platform/background_sync_and_diagnostics_test.dart`.

---

## UC-10.2 — Inspect Sync Health Diagnostics & Retry a Single Source (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Settings → **Sync Diagnostics**, or clicking the sync status chip in Radar/Sidebar.
- **Main Success Scenario:**
  1. Displays per-source health card (Moodle, Gmail, each ICS feed): Connected state, last successful sync timestamp, duration (`1.4s`), item counts fetched, and plain-English status (`Healthy`, `Partial`, `Auth Expired`, `Offline`).
  2. Displays chronological table of the last 15 `SyncRun` entries from SQLite `sync_runs` (collapsible error details — strictly redacted of any tokens/headers!).
  3. Provides 1-tap **Retry This Source** button per connector and **Sync All Now** at top. On compact mobile screens (`< 600px`), pushed Settings subpages rebuild reactively from live provider state and display inline status/error banners directly within the active subpage.
- **Verification:** `test/ui/sync_diagnostics_card_test.dart` + golden screenshot.

---

## UC-10.3 — Operate Windows Win32 System Tray & Minimize-to-Tray (`P0`)
- **Actors:** Student (Primary), Windows OS Shell (Secondary)
- **Trigger / Entry Points:** Clicking window close `X` when `minimizeToTray == true`, clicking tray icon, or right-clicking tray context menu.
- **Main Success Scenario:**
  1. **Dynamic Tray Icon States (`assets/brand/tray/`):**
     - `tray_idle.ico`: calm default state.
     - `tray_syncing.ico`: while a sync run is actively executing.
     - `tray_attention.ico`: when `unseenChangeCount > 0` or `conflictedCount > 0` or `authExpired`.
  2. **Hover Tooltip:** Displays honest next-up summary (`"QuizRadar · Next: Software Engineering Quiz 2 (Tomorrow 10:00)"` or `"QuizRadar · Clear sky"`).
  3. **Context Menu:**
     - Read-only status header (`Next: ...` / `Synced 5m ago`)
     - **Open QuizRadar** (restores & focuses window)
     - **Sync Now** (triggers background sync immediately)
     - **Quit QuizRadar** (cleanly disposes tray icon, closes SQLite, exits process with zero lingering zombie window).
  4. Left-clicking tray icon toggles/restores main window cleanly.
- **Exception / Failure Paths:**
  - **E1 (`minimizeToTray == false`):** Window close `X` exits cleanly on first click.
- **Verification:** `test/tray_and_background_sync_test.dart`, `test/platform/tray_widget_and_palette_test.dart`.

---

## UC-10.4 — Navigate Desktop via `Ctrl+K` Command Palette & Keyboard Shortcuts (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** `Ctrl+K` (or clicking search bar in Desktop sidebar), plus global desktop shortcuts (`Ctrl+1`..`Ctrl+4`, `Ctrl+R`, `Ctrl+N`, `Esc`).
- **Main Success Scenario:**
  1. `Ctrl+K` opens the focused Command Palette overlay with instant fuzzy search across:
     - **Assessments** (by title, course full name, course code, room)
     - **Courses** (by full name, code, aliases)
     - **Schedule Slots** (by course, day, room)
     - **Actions** (`Sync all sources`, `Add manual assessment`, `Add course`, `Import timetable`, `Switch semester`, `Switch theme: Solar Dawn / Obsidian Night / Pitch Black`, `Jump to Today`).
  2. Keyboard arrows (`↑`/`↓`) highlight results, `Enter` executes/navigates immediately, `Esc` dismisses cleanly restoring focus.
  3. Global shortcuts (`Ctrl+1` Radar, `Ctrl+2` Schedule, `Ctrl+3` Courses, `Ctrl+4` Settings, `Ctrl+R` Sync, `Ctrl+N` New Assessment) work anywhere outside text-editing fields.
- **Verification:** `test/platform/tray_widget_and_palette_test.dart` + golden screenshot.

---

## UC-10.5 — Glance & Deep-Link from Android Home-Screen Widget (`P0`)
- **Actors:** Student (Primary), Android Launcher AppWidget Host (Secondary)
- **Trigger / Entry Points:** Student adds QuizRadar widget to Android home screen; automatic push refresh after every sync, assessment edit, or schedule exception.
- **Main Success Scenario:**
  1. Flutter serializes a compact, privacy-safe `GlanceSnapshot` JSON (zero tokens, zero raw email bodies) containing: active semester name, today's next remaining class (accounting for exceptions), next 3 upcoming assessments (Full Subject Name, title, countdown, urgency level), and `lastSyncedIso`.
  2. Native Android widget (`QuizRadarWidgetProvider`) renders the snapshot cleanly with `Solar Dawn` / `Obsidian Night` adaptive styling.
  3. Tapping any assessment row launches QuizRadar directly to that item's Detail Inspector; tapping the header opens Radar; tapping the refresh button triggers sync.
- **Alternative Flows:**
  - **A1 (Nothing upcoming):** Renders calm `"Clear sky — nothing upcoming"` (never empty error box).
- **Verification:** `test/android_native_and_release_test.dart`, `test/platform/tray_widget_and_palette_test.dart`.

---

## UC-10.6 — Switch Celestial Observatory Theme & Respect Reduced Motion (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Onboarding Step 1, Settings → Appearance, or Command Palette (`Switch theme`).
- **Main Success Scenario:**
  1. Student selects `Solar Dawn` (Light), `Obsidian Night` (Dark), or `Pitch Black` (OLED).
  2. Theme switches instantaneously across all screens, custom sky painter, and persisted `kv['themeMode']` (zero restart required).
  3. When OS `MediaQuery.disableAnimations == true`, disables celestial sky drift/twinkle and snaps transitions cleanly.
- **Postconditions & Invariants:** Zero hardcoded hex colors bypass `ObservatoryColors`; all text meets WCAG AA ≥ 4.5:1 across all 3 themes.
- **Verification:** `test/theme/theme_tokens_and_motion_test.dart`.
