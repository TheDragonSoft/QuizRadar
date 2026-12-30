# QuizRadar Offline Academic Event & Timetable Parser (ML Pipeline)

Standalone dataset generator, evaluation harness, and Google Colab QLoRA fine-tuning pipeline for a compact **0.5B–1.5B** local model (`~400 MB–990 MB` quantized `Q4_K_M` GGUF) that parses raw academic inputs into strict JSON matching QuizRadar's Dart domain models — with **zero API key (`gemini.key`) required** and full compliance with QuizRadar's **Honesty Doctrine (`INV-01`, `INV-02`)**.

## Directory Layout

```text
ml/event_parser/
├── README.md                  # I/O contract, quickstart, and model sizing
├── INTEGRATION.md             # Windows + Android runtime & fallback architecture
├── schema.py                  # Strict I/O contract, prompt builder, and validators
├── seed_corpus.py             # Anonymized converter for test/fixtures/corpus/
├── synth_generators.py        # Seeded synthetic generators (OCR, EN/AR, untimed, noise)
├── generate_dataset.py        # Stratified split generator (train/val/test JSONL)
├── evaluate.py                # Eval harness (JSON validity, F1, Honesty, OCR repair)
├── train_colab_qlora.ipynb    # Ready-to-run Colab T4 QLoRA + GGUF Q4_K_M export
└── data/                      # Generated validated JSONL splits (train/val/test)
```

---

## Model Tiers & Memory Footprint

| Tier (`MODEL_PRESETS`) | Base Model | GGUF `Q4_K_M` Size | Runtime RAM / VRAM | Best For |
|---|---|---|---|---|
| **`0.5b`** *(Compact)* | `Qwen2.5-0.5B-Instruct` | **~398 MB** | **~750 MB** | Budget Android devices / minimal download |
| **`1.5b`** *(Balanced · Default)* | `Qwen2.5-1.5B-Instruct` | **~986 MB** | **~1.4 GB** | Windows + modern Android (best EN/AR + strict JSON + OCR repair tradeoff) |
| **`3b`** *(Pro)* | `Qwen2.5-3B-Instruct` | **~1.9 GB** | **~2.6 GB** | Windows desktops & flagship Android (maximum messy OCR / multilingual accuracy) |

All three tiers fit comfortably under **4 GB VRAM** and run cleanly on CPU-only laptops and Android arm64 phones via `llama.cpp`. The Colab notebook trains all three sequentially in one run (~15–20 min total on an L4) and emits a release `manifest.json` with SHA-256 checksums and side-by-side eval metrics.

---

## Strict I/O Contract (`schema.py`)

### Input (User Message JSON)

```json
{
  "task": "auto",
  "reference_date": "2027-03-10",
  "prefer_day_first": true,
  "known_courses": [
    {
      "id": "CSE252",
      "name": "Computer Architecture",
      "aliases": ["CA"],
      "studentSection": "Group B",
      "instructorEmail": "dr.tarek@uni.edu",
      "slots": [
        {
          "dayIndex": 1,
          "startTime": "14:00",
          "endTime": "15:30",
          "room": "D113 O",
          "slotType": "Lecture",
          "group": "A"
        }
      ]
    }
  ],
  "raw_text": "Mon&y 14:00 to 1 S:30 CSE2S2 01130 Lecture A"
}
```

- `task`: `"auto" | "timetable_ocr" | "announcement" | "message" | "syllabus"`
- `reference_date`: `"YYYY-MM-DD"` or `null` (used for relative phrases like `"next Tuesday"` or `"الاسبوع الجاي"`)
- `prefer_day_first`: `true` for DD/MM numeric dates (e.g. `12/04` -> `April 12`)
- `known_courses`: optional student course roster & slots injected so the model repairs OCR typos (`CSE2S2` -> `CSE252`), resolves aliases (`SWE` -> `CS312`), resolves relative slot dates, and filters out other sections.

### Output (Strict Minified JSON)

Every response contains **exactly four top-level arrays**:

```json
{
  "courses": [
    {"id": "CSE252", "name": "Computer Architecture"}
  ],
  "slots": [
    {
      "courseId": "CSE252",
      "dayIndex": 1,
      "startTime": "14:00",
      "endTime": "15:30",
      "room": "D113 O",
      "slotType": "Lecture",
      "group": "A",
      "weekParity": "every"
    }
  ],
  "assessments": [
    {
      "courseId": "CS312",
      "title": "Quiz 2",
      "type": "classQuiz",
      "dateIso": "2027-03-23",
      "startTime": "09:00",
      "endTime": "10:30",
      "room": "B204",
      "timeKind": "timedBlock",
      "provenanceNote": "Resolved from Tuesday Lecture slot"
    }
  ],
  "scheduleExceptions": [
    {
      "courseId": "CS312",
      "slotType": "Lab",
      "dateIso": "2027-03-16",
      "kind": "roomChanged",
      "newRoom": "C105",
      "newStartTime": null,
      "newEndTime": null,
      "provenanceNote": "Lab moved to Room C105 per TA notice"
    }
  ]
}
```

### QuizRadar Domain Alignment & Invariants

- **`dayIndex`**: `0=Sunday .. 6=Saturday` (matches `ScheduleSlot.dayIndex`).
- **`slotType`**: `"Lecture" | "Tutorial" | "Lab" | "Section" | null`.
- **`weekParity`**: `"every" | "weekA" | "weekB"` (matches `WeekParity`).
- **`assessments[].type`**: `"classQuiz" | "onlineQuiz" | "midtermExam" | "finalExam" | "labAssessment" | "assignment"` (exact `AssessmentType` enum).
- **`assessments[].timeKind`**: `"undated" | "timeTba" | "dayDeadline" | "timedBlock"` (exact `EventTimeKind` logic from `lib/core/plan/event_time_classifier.dart`).
- **`scheduleExceptions[].kind`**: `"cancelled" | "rescheduled" | "roomChanged" | "extraSession"` (exact `ScheduleExceptionKind` enum).
- **Honesty Doctrine (`INV-01`)**: Unknown `dateIso`, `startTime`, `endTime`, `room`, `group`, or `courseId` MUST be `null` — never invented.
- **Provenance (`INV-02`)**: Every emitted assessment and schedule exception carries a non-empty `provenanceNote`.
- **Negative/Noise Inputs**: Receipts, newsletters, grade-only posts, slides-uploaded notices, and other-section announcements emit empty arrays for all four keys.

---

## Quickstart (Local Python 3.10+, Standard Library Only)

```bash
# 1. Generate validated train/val/test JSONL splits (seeded from QuizRadar corpus + synthetic)
python3 ml/event_parser/generate_dataset.py

# 2. Dry-run the evaluation harness on the built-in heuristic baseline
python3 ml/event_parser/evaluate.py --dataset ml/event_parser/data/test.jsonl --backend rule_baseline

# 3. Verify harness scoring sanity on gold labels (should be 100% across all metrics)
python3 ml/event_parser/evaluate.py --dataset ml/event_parser/data/test.jsonl --backend gold

# 4. Evaluate your fine-tuned GGUF served via Ollama or llama-server
python3 ml/event_parser/evaluate.py \
  --dataset ml/event_parser/data/test.jsonl \
  --backend openai \
  --base-url http://127.0.0.1:11434/v1 \
  --model quizradar-parser
```

## Next Step: Train on Google Colab (L4 or Free T4 GPU)

Open `ml/event_parser/train_colab_qlora.ipynb` in Google Colab (Runtime -> Change runtime type -> **L4 GPU** or **T4 GPU**), upload `ml/event_parser/data/{train,val,test}.jsonl`, and run all cells to produce `quizradar-event-parser-q4_k_m.gguf`. On an L4/A100 (`>= 20 GB VRAM` + BF16), the notebook automatically upgrades to **16-bit BF16 LoRA (`r=32`, `batch=8`)** for faster, cleaner training; on a T4 it automatically falls back to **4-bit QLoRA (`r=16`, `batch=4`)**.
