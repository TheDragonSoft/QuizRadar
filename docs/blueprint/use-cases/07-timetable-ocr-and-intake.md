# UC-07 — Timetable Offline OCR, AI Vision & Native Intake (6 Atomic Use Cases)

> **Subsystem:** Timetable Ingestion & Native OS Intake
> **Goals Served:** `G2`, `G3`, `G4`
> **Owned Modules:** `lib/core/ai/`, `lib/platform/offline_ocr*.dart`, `lib/platform/android_share.dart`, `lib/ui/import/`

---

## UC-07.1 — Import Timetable from Image via Fast Offline OCR (`P0`)
- **Actors:** Student (Primary), Local OCR Engine (Secondary — WinRT on Windows / ML Kit on Android)
- **Trigger / Entry Points:** Onboarding Step 2, Schedule → **Import Timetable**, Settings → **Import**, or Native Intake (`UC-07.5` / `UC-07.6`).
- **Preconditions:** Selected image file (PNG, JPG, WebP) readable on device.
- **Main Success Scenario:**
  1. Student picks a timetable screenshot or photo.
  2. System runs **100% on-device offline OCR** (2-pass WinRT OCR on Windows, Google ML Kit on Android) producing bounding-boxed `OcrDocument` — zero bytes sent over network.
  3. `OcrGridDetector` identifies day headers (`Sun`..`Sat` + Arabic day headers) and time axis columns/rows (`08:00`, `8:30 AM`, period slots).
  4. `OcrCellParser` clusters text blocks into cells, extracts course name/code, slot type (`Lecture`/`Lab`/`Tutorial`), room, group, and `Week A`/`Week B` markers.
  5. `OcrConfidenceScorer` tags every extracted slot:
     - `high`: unambiguous day, valid `start < end`, matched course & room.
     - `medium`: missing room (`null` → renders `—`, `INV-01`) or inferred end time.
     - `low`: ambiguous cell overlap, unparseable label, or partial text.
  6. Hands resulting `TimetableDraft` directly to Interactive Preview (`UC-07.3`) — **never** auto-writes to SQLite without user confirmation.
- **Exception / Failure Paths:**
  - **E1 (Blurry/cropped/non-timetable image yielding 0 valid cells):** Displays honest failure (`"Couldn't detect a timetable grid in this image — try a clearer screenshot, add slots manually, or enable AI Vision assist."`) with zero fabricated slots.
  - **E2 (Corrupt or unsupported image format):** Caught gracefully with file-format error message.
- **Verification:** `test/corpus/timetable_ocr_benchmark_test.dart` (10+ bounding-box fixtures ≥ 95% accuracy).

---

## UC-07.2 — Enhance Low-Confidence Import via Optional AI Vision (`P1`)
- **Actors:** Student (Primary), Local AI / BYOK AI Backend (Secondary)
- **Trigger / Entry Points:** Student taps **Enhance with AI Vision** inside Timetable Import Preview (`UC-07.3`) when offline OCR missed cells or produced low confidence.
- **Preconditions:** `aiBackendMode != AiBackendMode.off` (On-Device LiteRT-LM, Local Ollama, or BYOK Gemini key present in `SecureStore`).
- **Main Success Scenario:**
  1. Before sending/running, UI explicitly discloses the active backend (`"Running locally with LiteRT-LM"`, `"Sending to local Ollama at localhost:11434"`, or `"Sending image to your Gemini API key"`).
  2. Sends strict schema-guided extraction prompt to `VisionExtractor` / `EdgeAiService` (with cancel button and proper model lifecycle cleanup on dispose).
  3. `TimetableJsonParser` parses output with resilient JSON recovery (handling truncated streams or trailing commas).
  4. Merges AI output into `TimetableDraft` while preserving honest `null` fields and flagging any partial recovery warning (`"2 cells couldn't be verified — review below"`).
- **Exception / Failure Paths:**
  - **E1 (LiteRT-LM model missing / incompatible GPU/RAM):** Falls back cleanly to offline OCR results with exact model status message; never crashes app or leaks native handles.
  - **E2 (BYOK Gemini invalid key / quota exceeded / offline):** Shows exact plain-English reason and keeps existing offline OCR draft intact.
- **Verification:** `test/core/timetable_json_repair_test.dart`, `test/connectors_and_ai_test.dart`.

---

## UC-07.3 — Review & Edit Timetable Import Preview (Confidence Flags & Overlap Check) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Completion of `UC-07.1`, `UC-07.2`, or ICS class import (`UC-06.4`).
- **Main Success Scenario:**
  1. **Needs Review Section (Top):** Lists all `low`/`medium` confidence slots first with amber badge explaining *why* (e.g., `"Room not detected"`, `"Time range uncertain"`).
  2. **Course Auto-Matching:** Maps each extracted course token against existing active-semester courses (by code/alias/fuzzy name) showing `"Matches existing: Software Engineering (Moodle)"` or `"New course"` (editable full subject name, color, section).
  3. **Inline Slot Editing:** Student can edit any slot's course, day, start/end time, room, type, parity, or remove bogus slots; can also tap `+ Add missing slot`.
  4. **Live Overlap Guard:** Highlights any two preview slots colliding on the same day/time/parity before commit.
- **Verification:** `test/ui/timetable_import_preview_test.dart` + Desktop/Mobile goldens.

---

## UC-07.4 — Commit Timetable Import (Merge vs Replace Active Semester) (`P0`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Student taps **Import X Slots** in Preview (`UC-07.3`).
- **Inputs & Validation:** Every remaining slot must have a valid course and `endTime > startTime`; student selects mode:
  - **Merge with current schedule** (default): adds new courses/slots and skips exact duplicates (`same course + day + start + end + parity`).
  - **Replace active semester schedule**: explicitly warns `"Replaces 14 existing weekly slots in Spring 2027 (keeps your grades and Moodle assessments)"` and requires explicit toggle/confirmation.
- **Main Success Scenario:**
  1. Commits courses and slots inside a single atomic SQLite transaction.
  2. Re-runs `ConflictDetector` (`UC-08.6`) and refreshes Schedule & Android Widget.
  3. Shows summary toast (`"Imported 5 courses and 16 weekly slots"`).
- **Alternative Flows:**
  - **A1 (Cancel preview):** Closes without touching SQLite.
- **Verification:** `test/core/timetable_commit_merge_replace_test.dart`.

---

## UC-07.5 — Receive Shared Content via Android Share Sheet (`P1`)
- **Actors:** Student (Primary), Android OS Share Intent (Secondary)
- **Trigger / Entry Points:** Student shares an image, `.ics` file, or plain text (e.g., WhatsApp/Telegram announcement) to QuizRadar from any Android app.
- **Main Success Scenario:**
  1. `ShareIntentBridge` captures payload (supporting both warm app resume and cold start — queuing payload until SQLite & Riverpod initialize).
  2. **Image (`image/*`):** Opens Timetable Import (`UC-07.1`) with option `"This is an announcement screenshot"` if Student wants text extraction instead of grid parsing.
  3. **Calendar (`text/calendar` / `.ics`):** Opens ICS Import Preview (`UC-06.4`).
  4. **Plain text (`text/plain`):** Runs Announcement Parser (`UC-08.1`) immediately and opens **Quick Add from Shared Text** sheet pre-filled with detected course, title, type, date, time, room, and `provenanceNote` for 1-tap save.
- **Exception / Failure Paths:**
  - **E1 (Unsupported MIME type, e.g., video/audio/ZIP):** Shows clear toast `"QuizRadar accepts timetable images, .ics files, or announcement text."`
- **Verification:** `test/platform/native_intake_routing_test.dart`, `test/android_native_and_release_test.dart`.

---

## UC-07.6 — Receive Content via Desktop Drag-and-Drop or Clipboard Paste (`P1`)
- **Actors:** Student (Primary)
- **Trigger / Entry Points:** Student drags an image or `.ics` file onto the Windows QuizRadar window, OR presses `Ctrl+V` anywhere outside a text input field when clipboard holds an image or announcement text.
- **Main Success Scenario:**
  1. Drag hover shows a calm Celestial Observatory drop overlay (`"Drop timetable image or .ics calendar to import"`).
  2. Dropping or pasting routes through the exact same `ImportIntake` dispatcher as `UC-07.5`: image → Timetable OCR (`UC-07.1`), `.ics` → ICS Preview (`UC-06.4`), text → Quick Add from Announcement (`UC-08.1`).
- **Exception / Failure Paths:**
  - **E1 (`Ctrl+V` pressed while focused inside a TextField):** Performs normal text paste — never hijacks user typing!
- **Verification:** `test/platform/native_intake_routing_test.dart`.
