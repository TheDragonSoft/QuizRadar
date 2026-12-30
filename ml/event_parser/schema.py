"""Strict I/O schema, deterministic prompt formatting, and validators for the
QuizRadar Offline Academic Event & Timetable Parser model.

Aligned 1:1 with QuizRadar's Dart domain models:
- `lib/core/models/course.dart` (`Course`)
- `lib/core/models/schedule_slot.dart` (`ScheduleSlot`, `WeekParity`)
- `lib/core/models/assessment.dart` + `assessment_enums.dart` (`AssessmentType`)
- `lib/core/models/schedule_exception.dart` (`ScheduleExceptionKind`)
- `lib/core/plan/event_time_classifier.dart` (`EventTimeKind`)
- Honesty Doctrine invariants `INV-01` (no fabricated fields) & `INV-02` (provenance).
"""

from __future__ import annotations

import json
import re
from datetime import date
from typing import Any

SCHEMA_VERSION = "1.0.0"

TASK_TYPES = frozenset(
    {"auto", "timetable_ocr", "announcement", "message", "syllabus"}
)

SLOT_TYPES = frozenset({"Lecture", "Tutorial", "Lab", "Section"})
WEEK_PARITIES = frozenset({"every", "weekA", "weekB"})

ASSESSMENT_TYPES = frozenset(
    {
        "classQuiz",
        "onlineQuiz",
        "midtermExam",
        "finalExam",
        "labAssessment",
        "assignment",
    }
)

EVENT_TIME_KINDS = frozenset({"undated", "timeTba", "dayDeadline", "timedBlock"})

MIDNIGHT_CUTOFF_TYPES = frozenset({"assignment", "onlineQuiz", "labAssessment"})

EXCEPTION_KINDS = frozenset(
    {"cancelled", "rescheduled", "roomChanged", "extraSession"}
)

TOP_LEVEL_KEYS = ("courses", "slots", "assessments", "scheduleExceptions")

SYSTEM_PROMPT = (
    "You are QuizRadar's offline academic parser. Convert raw university timetables, "
    "OCR dumps, Moodle announcements, professor/TA messages, and syllabus excerpts "
    "into a single strict JSON object with exactly four keys: "
    '"courses", "slots", "assessments", and "scheduleExceptions".\n'
    "HONESTY RULES:\n"
    "1. Never fabricate a date, time, room, course, or section not supported by the input "
    "or known_courses schedule. Unknown values MUST be null.\n"
    "2. Repair OCR typos in course codes, rooms, and times ONLY when strongly supported by "
    "known_courses or unambiguous OCR digit/letter patterns (e.g., CSE2S2 -> CSE252).\n"
    "3. Use 0=Sunday..6=Saturday for dayIndex, YYYY-MM-DD for dateIso, and 24-hour HH:MM "
    "for startTime/endTime.\n"
    "4. Set assessment timeKind honestly: undated (no dateIso), timeTba (dateIso without "
    "clock time), dayDeadline (23:55-23:59 cutoff or 00:00 cutoff for assignment/onlineQuiz/"
    "labAssessment), or timedBlock (valid startTime).\n"
    "5. Every assessment and scheduleException must include a concise provenanceNote.\n"
    "6. Ignore non-academic noise, promotions, grade-only posts, and notices strictly for "
    "a different student section; return empty arrays for all four keys.\n"
    "Return ONLY valid minified JSON with no markdown fences or extra text."
)

_ISO_DATE_RE = re.compile(r"^(\d{4})-(\d{2})-(\d{2})$")
_HHMM_RE = re.compile(r"^([01]\d|2[0-3]):([0-5]\d)$")
_COURSE_ID_RE = re.compile(r"^[A-Z0-9][A-Z0-9_-]{1,15}$")


def empty_output() -> dict[str, list[Any]]:
    """Returns a valid empty QuizRadar parser payload."""
    return {
        "courses": [],
        "slots": [],
        "assessments": [],
        "scheduleExceptions": [],
    }


def is_valid_iso_date(value: Any) -> bool:
    """Strictly validates a real YYYY-MM-DD calendar date (mirrors Dart)."""
    if not isinstance(value, str):
        return False
    m = _ISO_DATE_RE.match(value.strip())
    if not m:
        return False
    y, mo, d = int(m.group(1)), int(m.group(2)), int(m.group(3))
    try:
        date(y, mo, d)
        return True
    except ValueError:
        return False


def parse_clock_minutes(value: Any) -> int | None:
    """Strictly parses 24-hour HH:MM into minutes since midnight, or None."""
    if not isinstance(value, str):
        return None
    m = _HHMM_RE.match(value.strip())
    if not m:
        return None
    return int(m.group(1)) * 60 + int(m.group(2))


def classify_time_kind(
    date_iso: str | None,
    start_time: str | None,
    end_time: str | None,
    assessment_type: str,
) -> str:
    """Mirrors `classifyAssessmentTime` in `lib/core/plan/event_time_classifier.dart`."""
    if not is_valid_iso_date(date_iso):
        return "undated"
    start_min = parse_clock_minutes(start_time)
    if start_min is None:
        return "timeTba"
    end_min = parse_clock_minutes(end_time)
    if end_min is not None and end_min > start_min:
        return "timedBlock"
    if start_min >= 1435:  # 23:55-23:59
        return "dayDeadline"
    if start_min == 0 and assessment_type in MIDNIGHT_CUTOFF_TYPES:
        return "dayDeadline"
    return "timedBlock"


def build_user_prompt(
    *,
    raw_text: str,
    task: str = "auto",
    reference_date: str | None = None,
    prefer_day_first: bool = True,
    known_courses: list[dict[str, Any]] | None = None,
) -> str:
    """Builds the deterministic user prompt sent to the local parser model."""
    if task not in TASK_TYPES:
        raise ValueError(f"Unsupported task type: {task!r}")
    payload = {
        "task": task,
        "reference_date": reference_date,
        "prefer_day_first": prefer_day_first,
        "known_courses": known_courses or [],
        "raw_text": raw_text,
    }
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":"))


def to_chat_record(
    *,
    record_id: str,
    category: str,
    raw_text: str,
    expected_output: dict[str, Any],
    task: str = "auto",
    reference_date: str | None = None,
    prefer_day_first: bool = True,
    known_courses: list[dict[str, Any]] | None = None,
    ocr_repairs: list[dict[str, str]] | None = None,
    source_fixture: str | None = None,
) -> dict[str, Any]:
    """Creates a ChatML training/eval JSONL record and validates its label."""
    errors = validate_output(expected_output)
    if errors:
        raise ValueError(
            f"Record {record_id!r} failed schema validation: {'; '.join(errors)}"
        )
    user_content = build_user_prompt(
        raw_text=raw_text,
        task=task,
        reference_date=reference_date,
        prefer_day_first=prefer_day_first,
        known_courses=known_courses,
    )
    assistant_content = json.dumps(
        expected_output, ensure_ascii=False, separators=(",", ":")
    )
    return {
        "id": record_id,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT},
            {"role": "user", "content": user_content},
            {"role": "assistant", "content": assistant_content},
        ],
        "metadata": {
            "schema_version": SCHEMA_VERSION,
            "category": category,
            "task": task,
            "reference_date": reference_date,
            "ocr_repairs": ocr_repairs or [],
            "source_fixture": source_fixture,
        },
    }


def extract_json_object(raw_text: str) -> tuple[dict[str, Any] | None, bool]:
    """Parses model output; returns `(obj, was_strict_json)`.

    First attempts strict `json.loads`. If that fails, applies resilient extraction
    (stripping markdown fences and surrounding text), mirroring
    `lib/core/ai/timetable_json_parser.dart`.
    """
    text = raw_text.strip()
    if not text:
        return None, False
    try:
        parsed = json.loads(text)
        if isinstance(parsed, dict):
            return parsed, True
    except json.JSONDecodeError:
        pass

    cleaned = re.sub(r"^```(?:json)?\s*|\s*```$", "", text, flags=re.IGNORECASE).strip()
    first = cleaned.find("{")
    last = cleaned.rfind("}")
    if first == -1 or last <= first:
        return None, False
    candidate = cleaned[first : last + 1]
    candidate = re.sub(r",\s*([\]}])", r"\1", candidate)
    try:
        parsed = json.loads(candidate)
        if isinstance(parsed, dict):
            return parsed, False
    except json.JSONDecodeError:
        return None, False
    return None, False


def validate_output(obj: Any) -> list[str]:
    """Validates a decoded parser output dict against the strict QuizRadar contract."""
    errors: list[str] = []
    if not isinstance(obj, dict):
        return ["Top-level output must be a JSON object."]

    expected_keys = set(TOP_LEVEL_KEYS)
    actual_keys = set(obj.keys())
    if actual_keys != expected_keys:
        missing = sorted(expected_keys - actual_keys)
        extra = sorted(actual_keys - expected_keys)
        errors.append(f"Top-level keys mismatch (missing={missing}, extra={extra}).")
        return errors

    for key in TOP_LEVEL_KEYS:
        if not isinstance(obj[key], list):
            errors.append(f"'{key}' must be a list.")
    if errors:
        return errors

    _validate_courses(obj["courses"], errors)
    _validate_slots(obj["slots"], errors)
    _validate_assessments(obj["assessments"], errors)
    _validate_exceptions(obj["scheduleExceptions"], errors)
    return errors


def _validate_courses(courses: list[Any], errors: list[str]) -> None:
    seen: set[str] = set()
    for i, item in enumerate(courses):
        if not isinstance(item, dict):
            errors.append(f"courses[{i}] must be an object.")
            continue
        cid = item.get("id")
        name = item.get("name")
        if not isinstance(cid, str) or not _COURSE_ID_RE.match(cid):
            errors.append(f"courses[{i}].id invalid: {cid!r}")
        elif cid in seen:
            errors.append(f"courses[{i}].id duplicated: {cid!r}")
        else:
            seen.add(cid)
        if not isinstance(name, str) or not name.strip():
            errors.append(f"courses[{i}].name must be non-empty string.")


def _validate_slots(slots: list[Any], errors: list[str]) -> None:
    req_keys = {
        "courseId",
        "dayIndex",
        "startTime",
        "endTime",
        "room",
        "slotType",
        "group",
        "weekParity",
    }
    for i, item in enumerate(slots):
        if not isinstance(item, dict):
            errors.append(f"slots[{i}] must be an object.")
            continue
        if set(item.keys()) != req_keys:
            errors.append(f"slots[{i}] keys mismatch: {sorted(item.keys())}")
            continue
        cid = item["courseId"]
        if not isinstance(cid, str) or not _COURSE_ID_RE.match(cid):
            errors.append(f"slots[{i}].courseId invalid: {cid!r}")
        day = item["dayIndex"]
        if not isinstance(day, int) or isinstance(day, bool) or not (0 <= day <= 6):
            errors.append(f"slots[{i}].dayIndex invalid: {day!r}")
        st = parse_clock_minutes(item["startTime"])
        et = parse_clock_minutes(item["endTime"])
        if st is None or et is None or et <= st:
            errors.append(
                f"slots[{i}] invalid time range: {item['startTime']!r}-{item['endTime']!r}"
            )
        if item["room"] is not None and (
            not isinstance(item["room"], str) or not item["room"].strip()
        ):
            errors.append(f"slots[{i}].room must be non-empty string or null.")
        if item["slotType"] is not None and item["slotType"] not in SLOT_TYPES:
            errors.append(f"slots[{i}].slotType invalid: {item['slotType']!r}")
        if item["group"] is not None and (
            not isinstance(item["group"], str) or not item["group"].strip()
        ):
            errors.append(f"slots[{i}].group must be non-empty string or null.")
        if item["weekParity"] not in WEEK_PARITIES:
            errors.append(f"slots[{i}].weekParity invalid: {item['weekParity']!r}")


def _validate_assessments(assessments: list[Any], errors: list[str]) -> None:
    req_keys = {
        "courseId",
        "title",
        "type",
        "dateIso",
        "startTime",
        "endTime",
        "room",
        "timeKind",
        "provenanceNote",
    }
    for i, item in enumerate(assessments):
        if not isinstance(item, dict):
            errors.append(f"assessments[{i}] must be an object.")
            continue
        if set(item.keys()) != req_keys:
            errors.append(f"assessments[{i}] keys mismatch: {sorted(item.keys())}")
            continue
        cid = item["courseId"]
        if cid is not None and (
            not isinstance(cid, str) or not _COURSE_ID_RE.match(cid)
        ):
            errors.append(f"assessments[{i}].courseId invalid: {cid!r}")
        if not isinstance(item["title"], str) or not item["title"].strip():
            errors.append(f"assessments[{i}].title must be non-empty string.")
        atype = item["type"]
        if atype not in ASSESSMENT_TYPES:
            errors.append(f"assessments[{i}].type invalid: {atype!r}")
        d_iso = item["dateIso"]
        if d_iso is not None and not is_valid_iso_date(d_iso):
            errors.append(f"assessments[{i}].dateIso invalid: {d_iso!r}")
        st = item["startTime"]
        et = item["endTime"]
        st_m = parse_clock_minutes(st) if st is not None else None
        et_m = parse_clock_minutes(et) if et is not None else None
        if st is not None and st_m is None:
            errors.append(f"assessments[{i}].startTime invalid: {st!r}")
        if et is not None and et_m is None:
            errors.append(f"assessments[{i}].endTime invalid: {et!r}")
        if d_iso is None and (st is not None or et is not None):
            errors.append(f"assessments[{i}] cannot have times when dateIso is null.")
        if st is None and et is not None:
            errors.append(f"assessments[{i}] cannot have endTime without startTime.")
        if st_m is not None and et_m is not None and et_m <= st_m:
            errors.append(f"assessments[{i}] endTime must exceed startTime.")
        expected_tk = classify_time_kind(d_iso, st, et, str(atype))
        if item["timeKind"] not in EVENT_TIME_KINDS or item["timeKind"] != expected_tk:
            errors.append(
                f"assessments[{i}].timeKind={item['timeKind']!r} expected {expected_tk!r}"
            )
        if item["room"] is not None and (
            not isinstance(item["room"], str) or not item["room"].strip()
        ):
            errors.append(f"assessments[{i}].room must be non-empty string or null.")
        prov = item["provenanceNote"]
        if not isinstance(prov, str) or not prov.strip():
            errors.append(f"assessments[{i}].provenanceNote required (INV-02).")


def _validate_exceptions(exceptions: list[Any], errors: list[str]) -> None:
    req_keys = {
        "courseId",
        "slotType",
        "dateIso",
        "kind",
        "newRoom",
        "newStartTime",
        "newEndTime",
        "provenanceNote",
    }
    for i, item in enumerate(exceptions):
        if not isinstance(item, dict):
            errors.append(f"scheduleExceptions[{i}] must be an object.")
            continue
        if set(item.keys()) != req_keys:
            errors.append(
                f"scheduleExceptions[{i}] keys mismatch: {sorted(item.keys())}"
            )
            continue
        cid = item["courseId"]
        if not isinstance(cid, str) or not _COURSE_ID_RE.match(cid):
            errors.append(f"scheduleExceptions[{i}].courseId invalid: {cid!r}")
        if item["slotType"] is not None and item["slotType"] not in SLOT_TYPES:
            errors.append(
                f"scheduleExceptions[{i}].slotType invalid: {item['slotType']!r}"
            )
        if not is_valid_iso_date(item["dateIso"]):
            errors.append(
                f"scheduleExceptions[{i}].dateIso invalid: {item['dateIso']!r}"
            )
        if item["kind"] not in EXCEPTION_KINDS:
            errors.append(f"scheduleExceptions[{i}].kind invalid: {item['kind']!r}")
        if item["newRoom"] is not None and (
            not isinstance(item["newRoom"], str) or not item["newRoom"].strip()
        ):
            errors.append(
                f"scheduleExceptions[{i}].newRoom must be non-empty string or null."
            )
        ns = item["newStartTime"]
        ne = item["newEndTime"]
        ns_m = parse_clock_minutes(ns) if ns is not None else None
        ne_m = parse_clock_minutes(ne) if ne is not None else None
        if ns is not None and ns_m is None:
            errors.append(f"scheduleExceptions[{i}].newStartTime invalid: {ns!r}")
        if ne is not None and ne_m is None:
            errors.append(f"scheduleExceptions[{i}].newEndTime invalid: {ne!r}")
        if ns_m is not None and ne_m is not None and ne_m <= ns_m:
            errors.append(
                f"scheduleExceptions[{i}] newEndTime must exceed newStartTime."
            )
        prov = item["provenanceNote"]
        if not isinstance(prov, str) or not prov.strip():
            errors.append(
                f"scheduleExceptions[{i}].provenanceNote required (INV-02)."
            )
