# QuizRadar Integration Plan — Offline Event & Timetable Parser Model

This document specifies how the fine-tuned `quizradar-event-parser` model (`Q4_K_M` GGUF, ~400 MB for 0.5B or ~986 MB for 1.5B) plugs into QuizRadar on **Windows Desktop** and **Android** with:

- **Zero API keys required** (no `gemini.key`, no cloud account)
- **Strict Honesty Doctrine (`INV-01`, `INV-02`)** enforced in Dart after every inference
- **Zero installer bloat** (optional on-demand download, never bundled in APK/MSIX)
- **Zero disruption** to existing Flutter builds, LOC limits (`<= 300 LOC/file`), or CI tests

---

## 1. Deterministic-First Escalation Chain

QuizRadar already ships fast, zero-download native parsers. The fine-tuned local model slots in cleanly as an **offline intelligence tier** between the deterministic parsers and optional BYOK Gemini:

```text
Timetable Image Intake
  1. OfflineOcrService (WinRT OCR on Windows / ML Kit on Android) -> raw row lines
  2. TimetableOcrParser (deterministic multi-pass regex/grid parser)
     ├─ High-confidence & non-empty -> Review Sheet directly (< 50 ms)
     └─ Empty OR needsReview slots (OCR typos / messy layout)
        └─► Local Event Parser Model (passes known_courses + raw OCR lines)
              └─ Strict Dart validator (re-checks INV-01 & scores confidence)
                 └─ Fallback: LiteRT-LM Vision or BYOK Gemini (only if user opted in)

Announcements / Pasted Messages / Syllabus Text Intake
  1. AnnouncementParser (deterministic EN/AR regex + slot resolver)
     ├─ Matched cleanly -> Radar / Proposal card (< 10 ms)
     └─ Unparsed pasted WhatsApp/syllabus/messy message OR low-confidence ambiguity
        └─► Local Event Parser Model (passes known_courses + reference_date + raw_text)
              └─ Strict Dart validator -> Review & Confirm before SQLite commit
```

**Why deterministic-first?**
- 80%+ of clean emails, Moodle feeds, and crisp timetables resolve in **< 20 ms** at 0 MB extra RAM.
- The local 0.5B–1.5B model only wakes up when OCR tokens are corrupted (`CSE2S2` -> `CSE252`), layouts are irregular, or students paste messy WhatsApp/syllabus text.

---

## 2. Two Deployment Paths (Immediate vs Embedded Native)

### Path A — Immediate Local Server (Zero Dart Changes Required Today)
QuizRadar already supports `AiBackendMode.localOpenAi` (`lib/core/models/app_settings.dart`) with strict loopback URL validation (`VisionExtractor.validateLocalEndpoint`).
1. Load `quizradar-event-parser-q4_k_m.gguf` via Ollama (`ollama create quizradar-parser -f Modelfile`) or `llama.cpp`'s `llama-server --host 127.0.0.1 --port 11434`.
2. Benchmark it with `ml/event_parser/evaluate.py --backend openai --base-url http://127.0.0.1:11434/v1 --model quizradar-parser`.
3. Add a thin `LocalTextParserClient` (`<= 150 LOC`) calling `/v1/chat/completions` on loopback for pasted announcements/syllabus text and OCR repair.

### Path B — Embedded In-App Runtime (Windows x64 + Android arm64, Optional Download)

| Runtime Option | Format | Windows x64 | Android arm64 | Notes |
|---|---|---|---|---|
| **`llama.cpp` via FFI** (`llama_cpp_dart` / `fllama`) *(Recommended)* | **GGUF `Q4_K_M`** | Native DLL (CPU / Vulkan) | Native `.so` (ARM NEON) | Direct output of `train_colab_qlora.ipynb`; smallest footprint (~400 MB–986 MB); grammar-constrained JSON decoding (`GBNF`) guarantees 100% valid JSON syntax! |
| **LiteRT-LM** *(Already in `pubspec.yaml`)* | `.litertlm` / `.task` | Supported via `flutter_edge_ai_litertlm` | Supported via `flutter_edge_ai_litertlm` | Reuses existing `EdgeAiService` downloader if fine-tuned weights are converted via AI Edge Torch / MediaPipe bundler. |
| **ONNX Runtime GenAI** | INT4 ONNX | DirectML / CPU | NNAPI / CPU | Viable alternative; slightly larger packaging overhead than `llama.cpp`. |

**Recommended choice:** `llama.cpp` FFI with GGUF `Q4_K_M` + optional GBNF grammar constraining output to `schema.py`'s exact 4-key JSON structure.

---

## 3. Clean Dart Module Boundaries (All `<= 300 LOC`)

When ready to wire into `lib/`, mirror the exact testable driver pattern already proven by `EdgeAiDriver` / `EdgeAiService`:

```text
lib/core/ai/
├── local_parser_driver.dart      # Abstract LocalParserDriver + LiveLlamaDriver (serialized lock, 120s timeout)
├── local_parser_service.dart     # Catalog of 0.5B / 1.5B GGUF models, SHA-256 verification, download/delete
├── event_parser_prompt.dart      # Mirrors ml/event_parser/schema.py SYSTEM_PROMPT + buildUserPrompt
└── event_parser_json.dart        # Strict Dart validator mapping 4-key JSON -> Course, ScheduleSlot, Assessment, ScheduleChangeProposal
```

### Mandatory Safety & Honesty Guards in `event_parser_json.dart`
1. **Strict Schema Gate:** Reject malformed times, invalid calendar dates (`!isValidIsoDate`), or `endTime <= startTime` — reuse `isValidIsoDate` and `parseStrictClockMinutes` from `lib/core/plan/event_time_classifier.dart`.
2. **INV-01 Zero Fabrication:** Convert empty strings/`"null"`/`"TBA"`/`"—"` to Dart `null`; never backfill missing rooms or clock times unless matched unambiguously to a `known_courses` slot.
3. **INV-02 Provenance & Confidence:** Every parsed `Assessment` is tagged `ConfidenceTier.inferred` with a non-empty `provenanceNote` (defaulting to `"Extracted on-device from pasted text"` if omitted).
4. **Never Auto-Commit Blindly:** Timetable drafts flow into the existing `TimetableDraft` review screen (`UC-07.3`), and parsed announcements/exceptions present a 1-tap confirmation card before touching SQLite.

---

## 4. Model Distribution, Storage & Privacy

- **Host on GitHub Releases / Hugging Face** as ungated `.gguf` files using the `manifest.json` emitted by `train_colab_qlora.ipynb` (baking exact **SHA-256 checksums** and file sizes into `LocalParserService.curatedModels`, mirroring `EdgeVisionModel`).
- **Storage location:** App support directory (`getApplicationSupportDirectory()/models/event_parser/`), excluded from Google Drive backups and local SQLite exports.
- **Settings UI:** Reuse the existing Settings → AI import section with a clean three-tier picker (`Compact 0.5B · ~400 MB`, `Balanced 1.5B · ~990 MB` *(Recommended)*, `Pro 3B · ~1.9 GB`), live progress bar, cancel button, and one-tap **Delete model** to reclaim space.
- **Privacy Guarantee:** 100% offline inference; zero telemetry, zero prompts logged to disk, zero `gemini.key` needed.

---

## 5. CI & Test Isolation Plan

- Keep `ml/event_parser/` completely outside `lib/` and `test/` so `./tool/check_loc.sh`, `flutter analyze`, and `flutter test` remain unaffected.
- In Flutter unit tests, inject a `FakeLocalParserDriver` (just like `EdgeAiService(driver: fakeDriver)`) and skip native FFI initialization whenever `Platform.environment.containsKey('FLUTTER_TEST')`.
- Reuse a subset of `ml/event_parser/data/test.jsonl` expected outputs as Dart unit tests for `event_parser_json.dart` so Python and Dart schema validators stay locked in parity.
