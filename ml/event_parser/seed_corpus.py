"""Converts QuizRadar's anonymized gold fixtures under `test/fixtures/corpus/`
into strict ChatML records conforming to `ml/event_parser/schema.py`.

Zero credentials or personal data are ever read or emitted; only the committed
anonymized unit-test fixtures are used.
"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Any

from schema import classify_time_kind, empty_output, to_chat_record

ANNOUNCEMENT_KNOWN_COURSES: list[dict[str, Any]] = [
    {
        "id": "CS312",
        "name": "Software Engineering",
        "aliases": ["SE", "SWE"],
        "studentSection": "Group B",
        "instructorEmail": "layla@uni.edu",
        "slots": [
            {
                "dayIndex": 2,
                "startTime": "09:00",
                "endTime": "10:30",
                "room": "B204",
                "slotType": "Lecture",
                "group": None,
            },
            {
                "dayIndex": 2,
                "startTime": "14:00",
                "endTime": "16:00",
                "room": "Lab 2",
                "slotType": "Lab",
                "group": "Group B",
            },
        ],
    },
    {
        "id": "CS304",
        "name": "Operating Systems",
        "aliases": ["OS"],
        "studentSection": None,
        "instructorEmail": "karim@uni.edu",
        "slots": [
            {
                "dayIndex": 3,
                "startTime": "13:00",
                "endTime": "14:30",
                "room": "C101",
                "slotType": "Lecture",
                "group": None,
            }
        ],
    },
    {
        "id": "MATH201",
        "name": "Linear Algebra",
        "aliases": ["LA"],
        "studentSection": None,
        "instructorEmail": "sami@uni.edu",
        "slots": [
            {
                "dayIndex": 4,
                "startTime": "09:00",
                "endTime": "10:30",
                "room": "A101",
                "slotType": "Lecture",
                "group": None,
            },
            {
                "dayIndex": 4,
                "startTime": "13:00",
                "endTime": "14:30",
                "room": "A202",
                "slotType": "Lecture",
                "group": None,
            },
        ],
    },
]

EMAIL_KNOWN_COURSES = [c for c in ANNOUNCEMENT_KNOWN_COURSES if c["id"] != "MATH201"]


def _slot_end_for(
    known_courses: list[dict[str, Any]],
    course_id: str | None,
    start_time: str | None,
) -> str | None:
    if not course_id or not start_time:
        return None
    for course in known_courses:
        if course["id"] == course_id:
            for slot in course.get("slots", []):
                if slot["startTime"] == start_time:
                    return slot["endTime"]
    return None


def _slot_type_for_proposal(subject: str, body: str) -> str:
    lower = f"{subject} {body}".lower()
    if "lab" in lower or "معمل" in lower:
        return "Lab"
    if "tutorial" in lower or "tut" in lower or "سكشن" in lower:
        return "Tutorial"
    return "Lecture"


def _timetable_gold_map() -> dict[str, dict[str, Any]]:
    """Exact gold labels for the 10 committed timetable corpus fixtures."""
    return {
        "01_dense_msa_grid.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CSE241", "name": "Electronic Design Automation"},
                    {"id": "CSE252", "name": "Computer Architecture"},
                ],
                "slots": [
                    {
                        "courseId": "CSE241",
                        "dayIndex": 0,
                        "startTime": "08:30",
                        "endTime": "10:00",
                        "room": "G202 B",
                        "slotType": "Lecture",
                        "group": "A",
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CSE252",
                        "dayIndex": 0,
                        "startTime": "10:30",
                        "endTime": "12:00",
                        "room": "D204 O",
                        "slotType": "Lab",
                        "group": "B",
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CSE241",
                        "dayIndex": 2,
                        "startTime": "12:30",
                        "endTime": "14:00",
                        "room": "C212 O",
                        "slotType": "Tutorial",
                        "group": "A",
                        "weekParity": "every",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "02_missing_rooms_honesty.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [{"id": "CS312", "name": "Database Systems"}],
                "slots": [
                    {
                        "courseId": "CS312",
                        "dayIndex": 1,
                        "startTime": "09:00",
                        "endTime": "10:30",
                        "room": None,
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CS312",
                        "dayIndex": 3,
                        "startTime": "11:00",
                        "endTime": "12:30",
                        "room": None,
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "every",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "03_noisy_ocr_tokens.json": {
            "category": "ocr_corruption",
            "known_courses": [
                {
                    "id": "CSE252",
                    "name": "Computer Architecture",
                    "aliases": [],
                    "studentSection": None,
                    "instructorEmail": None,
                    "slots": [],
                }
            ],
            "ocr_repairs": [
                {"field": "courseId", "raw": "CSE2S2", "repaired": "CSE252"},
                {"field": "endTime", "raw": "1 S:30", "repaired": "15:30"},
                {"field": "room", "raw": "01130", "repaired": "D113 O"},
            ],
            "output": {
                "courses": [{"id": "CSE252", "name": "Computer Architecture"}],
                "slots": [
                    {
                        "courseId": "CSE252",
                        "dayIndex": 1,
                        "startTime": "14:00",
                        "endTime": "15:30",
                        "room": "D113 O",
                        "slotType": "Lecture",
                        "group": "A",
                        "weekParity": "every",
                    }
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "04_week_a_b_parity.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CS312", "name": "Database Systems"},
                    {"id": "CS315", "name": "Operating Systems"},
                ],
                "slots": [
                    {
                        "courseId": "CS312",
                        "dayIndex": 2,
                        "startTime": "10:00",
                        "endTime": "11:30",
                        "room": "G202 B",
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "weekA",
                    },
                    {
                        "courseId": "CS315",
                        "dayIndex": 2,
                        "startTime": "10:00",
                        "endTime": "11:30",
                        "room": "G204 B",
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "weekB",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "05_same_day_overlap_detected.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CS312", "name": "Database Systems"},
                    {"id": "CS315", "name": "Operating Systems"},
                ],
                "slots": [
                    {
                        "courseId": "CS312",
                        "dayIndex": 1,
                        "startTime": "10:00",
                        "endTime": "11:30",
                        "room": "C201 O",
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CS315",
                        "dayIndex": 1,
                        "startTime": "11:00",
                        "endTime": "12:30",
                        "room": "D104 O",
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "every",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "06_inferred_day_propagation.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CS312", "name": "Database Systems"},
                    {"id": "CS315", "name": "Operating Systems"},
                ],
                "slots": [
                    {
                        "courseId": "CS312",
                        "dayIndex": 4,
                        "startTime": "08:30",
                        "endTime": "10:00",
                        "room": "C212 O",
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CS315",
                        "dayIndex": 4,
                        "startTime": "10:30",
                        "endTime": "12:00",
                        "room": "D204 O",
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "every",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "07_arabic_day_headers.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [{"id": "CS312", "name": "Database Systems"}],
                "slots": [
                    {
                        "courseId": "CS312",
                        "dayIndex": 0,
                        "startTime": "09:00",
                        "endTime": "10:30",
                        "room": "B204",
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    },
                    {
                        "courseId": "CS312",
                        "dayIndex": 2,
                        "startTime": "11:00",
                        "endTime": "12:30",
                        "room": "G102",
                        "slotType": "Lab",
                        "group": None,
                        "weekParity": "every",
                    },
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "08_multipass_room_recovery.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CSE241", "name": "Electronic Design Automation"}
                ],
                "slots": [
                    {
                        "courseId": "CSE241",
                        "dayIndex": 0,
                        "startTime": "08:30",
                        "endTime": "10:00",
                        "room": "G202 B",
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    }
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "09_unknown_legend_course.json": {
            "category": "timetable_ocr",
            "known_courses": [],
            "ocr_repairs": [],
            "output": {
                "courses": [
                    {"id": "CS312", "name": "Database Systems"},
                    {"id": "PHY101", "name": "PHY101"},
                ],
                "slots": [
                    {
                        "courseId": "PHY101",
                        "dayIndex": 3,
                        "startTime": "09:00",
                        "endTime": "10:30",
                        "room": "B105 O",
                        "slotType": "Lecture",
                        "group": None,
                        "weekParity": "every",
                    }
                ],
                "assessments": [],
                "scheduleExceptions": [],
            },
        },
        "10_non_timetable_receipt.json": {
            "category": "negative_noise",
            "known_courses": [],
            "ocr_repairs": [],
            "output": empty_output(),
        },
    }


def load_seed_records(repo_root: Path) -> list[dict[str, Any]]:
    """Loads all anonymized gold corpus fixtures from `test/fixtures/corpus/`."""
    corpus_dir = repo_root / "test" / "fixtures" / "corpus"
    records: list[dict[str, Any]] = []
    records.extend(_load_timetable_seeds(corpus_dir / "timetables"))
    records.extend(
        _load_message_seeds(
            corpus_dir / "announcements",
            known_courses=ANNOUNCEMENT_KNOWN_COURSES,
            task="announcement",
            prefix="seed_ann",
        )
    )
    records.extend(
        _load_message_seeds(
            corpus_dir / "emails",
            known_courses=EMAIL_KNOWN_COURSES,
            task="message",
            prefix="seed_email",
        )
    )
    return records


def _load_timetable_seeds(tt_dir: Path) -> list[dict[str, Any]]:
    gold_map = _timetable_gold_map()
    out: list[dict[str, Any]] = []
    for path in sorted(tt_dir.glob("*.json")):
        if path.name not in gold_map:
            continue
        raw = json.loads(path.read_text(encoding="utf-8"))
        passes = raw["passes"]
        if len(passes) == 1:
            raw_text = "\n".join(passes[0])
        else:
            blocks = [
                f"[OCR Pass {idx + 1}]\n" + "\n".join(lines)
                for idx, lines in enumerate(passes)
            ]
            raw_text = "\n\n".join(blocks)
        spec = gold_map[path.name]
        out.append(
            to_chat_record(
                record_id=f"seed_tt_{path.stem}",
                category=spec["category"],
                task="timetable_ocr",
                reference_date=None,
                prefer_day_first=True,
                known_courses=spec["known_courses"],
                raw_text=raw_text,
                expected_output=spec["output"],
                ocr_repairs=spec["ocr_repairs"],
                source_fixture=f"test/fixtures/corpus/timetables/{path.name}",
            )
        )
    return out


def _load_message_seeds(
    folder: Path,
    *,
    known_courses: list[dict[str, Any]],
    task: str,
    prefix: str,
) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for path in sorted(folder.glob("*.json")):
        data = json.loads(path.read_text(encoding="utf-8"))
        exp = data["expected"]
        if exp.get("skippedStale"):
            # Staleness cutoff (>60d) is handled deterministically pre-LLM.
            continue
        em = data["email"]
        raw_text = (
            f"From: {em['from']}\n"
            f"Subject: {em['subject']}\n"
            f"Date: {em['date']}\n\n"
            f"{em['body']}"
        )
        output = empty_output()
        category = "negative_noise"

        if exp.get("proposals", 0) == 1:
            category = "schedule_exception"
            cid = _infer_course_id_from_text(
                f"{em['subject']} {em['body']}", known_courses
            )
            kind = exp["proposalKind"]
            output["scheduleExceptions"].append(
                {
                    "courseId": cid,
                    "slotType": _slot_type_for_proposal(em["subject"], em["body"]),
                    "dateIso": exp["proposalDateIso"],
                    "kind": kind,
                    "newRoom": exp.get("proposalNewRoom"),
                    "newStartTime": None,
                    "newEndTime": None,
                    "provenanceNote": f"Parsed {kind} notice relative to {data['ref_date']}",
                }
            )
        elif exp.get("count", 0) == 1:
            cid = exp.get("courseId")
            atype = exp["type"]
            d_iso = exp.get("dateIso")
            st = exp.get("startTime")
            et = _slot_end_for(known_courses, cid, st)
            room = exp.get("room")
            tk = classify_time_kind(d_iso, st, et, atype)
            if tk in {"undated", "timeTba", "dayDeadline"}:
                category = "untimed_events"
            else:
                category = "announcement" if task == "announcement" else "message"
            title = _clean_title(em["subject"], cid, atype)
            prov = (
                "Date TBA per announcement"
                if d_iso is None
                else (
                    "Explicit date; time/room not specified"
                    if st is None
                    else f"Resolved against {cid} timetable slot"
                )
            )
            output["assessments"].append(
                {
                    "courseId": cid,
                    "title": title,
                    "type": atype,
                    "dateIso": d_iso,
                    "startTime": st,
                    "endTime": et,
                    "room": room,
                    "timeKind": tk,
                    "provenanceNote": prov,
                }
            )

        out.append(
            to_chat_record(
                record_id=f"{prefix}_{path.stem}",
                category=category,
                task=task,
                reference_date=data["ref_date"],
                prefer_day_first=bool(data.get("prefer_day_first", True)),
                known_courses=known_courses,
                raw_text=raw_text,
                expected_output=output,
                source_fixture=f"test/fixtures/corpus/{folder.name}/{path.name}",
            )
        )
    return out


def _infer_course_id_from_text(
    text: str, known_courses: list[dict[str, Any]]
) -> str:
    upper = text.upper()
    for c in known_courses:
        if c["id"].upper() in upper or c["name"].upper() in upper:
            return str(c["id"])
    return str(known_courses[0]["id"])


def _clean_title(subject: str, course_id: str | None, atype: str) -> str:
    title = subject.strip()
    for prefix in ("Re:", "RE:", "Fwd:", "FWD:"):
        if title.startswith(prefix):
            title = title[len(prefix) :].strip()
    if course_id and title.upper().startswith(course_id.upper()):
        rest = title[len(course_id) :].lstrip(" -–—:")
        if rest:
            title = rest
    return title or atype
