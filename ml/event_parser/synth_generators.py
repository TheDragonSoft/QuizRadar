"""Deterministic synthetic academic corpus generators for QuizRadar's local
event & timetable parser model.

Generates diverse, realistic, Honesty-Doctrine-compliant examples covering:
1. Messy multi-column timetable OCR text (EN + AR headers, Week A/B, missing rooms)
2. OCR character corruption + known_courses typo repair (CSE2S2 -> CSE252, etc.)
3. Moodle announcements (explicit/relative dates, DD/MM, section filter, ambiguity)
4. Professor/TA messages (English + light Egyptian university phrasing)
5. Syllabus excerpts (multi-item schedules, TBA dates, 23:59 deadlines)
6. Untimed events & deadlines (undated, timeTba, dayDeadline)
7. Schedule exceptions (cancelled, roomChanged, rescheduled, extraSession)
8. Negative / empty / noisy inputs (receipts, promos, slides, grades-only, blank)
"""

from __future__ import annotations

import random
from datetime import date, timedelta
from typing import Any

from schema import classify_time_kind, empty_output, to_chat_record

COURSE_CATALOG: list[tuple[str, str, list[str], str, str]] = [
    ("CSE241", "Electronic Design Automation", ["EDA"], "Dr. Hany", "hany@eng.uni.edu"),
    ("CSE252", "Computer Architecture", ["CA", "Arch"], "Dr. Tarek", "tarek@eng.uni.edu"),
    ("CSE311", "Database Systems", ["DB", "DBMS"], "Dr. Mona", "mona@eng.uni.edu"),
    ("CSE324", "Computer Networks", ["CN", "Networks"], "Dr. Sherif", "sherif@eng.uni.edu"),
    ("CSE331", "Operating Systems", ["OS"], "Dr. Karim", "karim@eng.uni.edu"),
    ("CSE346", "Software Engineering", ["SE", "SWE"], "Dr. Layla", "layla@eng.uni.edu"),
    ("CSE355", "Artificial Intelligence", ["AI"], "Dr. Nour", "nour@eng.uni.edu"),
    ("CSE362", "Compilers", ["Comp"], "Dr. Adel", "adel@eng.uni.edu"),
    ("CS214", "Data Structures and Algorithms", ["DSA", "DS"], "Dr. Youssef", "youssef@cs.uni.edu"),
    ("CS221", "Discrete Mathematics", ["Discrete"], "Dr. Salma", "salma@cs.uni.edu"),
    ("CS309", "Machine Learning", ["ML"], "Dr. Rami", "rami@cs.uni.edu"),
    ("CS318", "Cybersecurity Fundamentals", ["Sec", "InfoSec"], "Dr. Dina", "dina@cs.uni.edu"),
    ("ECE210", "Signals and Systems", ["Signals"], "Dr. Amr", "amr@eng.uni.edu"),
    ("ECE235", "Digital Logic Design", ["DLD", "Logic"], "Dr. Wael", "wael@eng.uni.edu"),
    ("MATH201", "Linear Algebra", ["LA"], "Dr. Sami", "sami@sci.uni.edu"),
    ("MATH204", "Probability and Statistics", ["Prob", "Stats"], "Dr. Heba", "heba@sci.uni.edu"),
    ("PHY102", "Electromagnetism", ["EM", "Physics"], "Dr. Magdy", "magdy@sci.uni.edu"),
    ("HUM112", "Technical Writing", ["TechWrite"], "Dr. Rania", "rania@hum.uni.edu"),
]

ROOMS = [
    "G202 B", "D204 O", "C212 O", "D113 O", "B204", "C101", "A105",
    "G102", "Lab 1", "Lab 2", "Lab 3", "Hall 4", "E301 O", "F108 B",
]

TIME_BLOCKS = [
    ("08:30", "10:00"),
    ("09:00", "10:30"),
    ("10:30", "12:00"),
    ("11:00", "12:30"),
    ("12:30", "14:00"),
    ("13:00", "14:30"),
    ("14:00", "15:30"),
    ("14:30", "16:00"),
    ("16:00", "17:30"),
]

EN_DAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
EN_DAYS_SHORT = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
AR_DAYS = ["الأحد", "الإثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"]
AR_SLOT_TYPES = {"Lecture": "محاضرة", "Lab": "معمل", "Tutorial": "سكشن"}
EASTERN_DIGITS = str.maketrans("0123456789", "٠١٢٣٤٥٦٧٨٩")
MONTH_NAMES = [
    "", "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
]


def _day_index_of(d: date) -> int:
    # Python weekday: Mon=0..Sun=6 -> QuizRadar dayIndex: Sun=0..Sat=6
    return (d.weekday() + 1) % 7


def _next_occurrence(ref: date, target_day_index: int, min_days: int = 1) -> date:
    cur = ref + timedelta(days=min_days)
    while _day_index_of(cur) != target_day_index:
        cur += timedelta(days=1)
    return cur


def _sample_roster(rng: random.Random, k: int = 3) -> list[dict[str, Any]]:
    picked = rng.sample(COURSE_CATALOG, k)
    used_days = rng.sample([0, 1, 2, 3, 4], k=min(k, 5))
    roster: list[dict[str, Any]] = []
    for idx, (cid, name, aliases, _, email) in enumerate(picked):
        lec_day = used_days[idx % len(used_days)]
        lec_st, lec_et = rng.choice(TIME_BLOCKS[:5])
        lab_day = (lec_day + 2) % 5
        lab_st, lab_et = rng.choice(TIME_BLOCKS[4:])
        sec = rng.choice(["Group A", "Group B", "Sec 1", "Sec 2", None])
        slots = [
            {
                "dayIndex": lec_day,
                "startTime": lec_st,
                "endTime": lec_et,
                "room": rng.choice(ROOMS[:8]),
                "slotType": "Lecture",
                "group": None,
            },
            {
                "dayIndex": lab_day,
                "startTime": lab_st,
                "endTime": lab_et,
                "room": rng.choice(["Lab 1", "Lab 2", "Lab 3", "G102"]),
                "slotType": "Lab",
                "group": sec,
            },
        ]
        roster.append(
            {
                "id": cid,
                "name": name,
                "aliases": aliases,
                "studentSection": sec,
                "instructorEmail": email,
                "slots": slots,
            }
        )
    return roster


def _corrupt_course_code(code: str, rng: random.Random) -> tuple[str, bool]:
    swaps = {"5": "S", "0": "O", "1": "I", "2": "Z", "8": "B", "6": "G"}
    chars = list(code)
    digit_indices = [i for i, ch in enumerate(chars) if ch in swaps]
    if not digit_indices:
        return code, False
    pos = rng.choice(digit_indices)
    chars[pos] = swaps[chars[pos]]
    return "".join(chars), True


def _corrupt_time(hhmm: str, rng: random.Random) -> tuple[str, bool]:
    mode = rng.choice(["space_s", "o_zero", "l_one", "dot", "compact"])
    if mode == "space_s" and "5" in hhmm:
        idx = hhmm.index("5")
        return hhmm[:idx] + " S" + hhmm[idx + 1 :], True
    if mode == "o_zero" and "0" in hhmm:
        return hhmm.replace("0", "O", 1), True
    if mode == "l_one" and "1" in hhmm:
        return hhmm.replace("1", "l", 1), True
    if mode == "dot":
        return hhmm.replace(":", "."), True
    return hhmm.replace(":", ""), True


def _corrupt_room(room: str, rng: random.Random) -> tuple[str, bool]:
    if room.startswith("D") and room.endswith(" O"):
        return "0" + room[1:-2] + "0", True
    if "0" in room:
        return room.replace("0", "O", 1), True
    if room.endswith(" O"):
        return room.replace(" O", "0"), True
    return room, False


def _corrupt_day(day_idx: int, rng: random.Random) -> str:
    garbles = {
        0: ["Sun", "Sunday", "Sund@y"],
        1: ["Mon", "Mon&y", "Mnday", "Monday"],
        2: ["Tue", "Tues", "Tue5day"],
        3: ["Wed", "Wednesd@y", "Wednesday"],
        4: ["Thu", "Thurs", "rsday", "Thursday"],
        5: ["Fri", "Friday"],
        6: ["Sat", "Saturday"],
    }
    return rng.choice(garbles[day_idx])


def gen_timetable_ocr(rng: random.Random, idx: int) -> dict[str, Any]:
    """Messy multi-column timetable OCR (EN/AR, Week A/B, missing rooms, multipass)."""
    arabic_mode = rng.random() < 0.25
    multipass = (not arabic_mode) and rng.random() < 0.25
    num_courses = rng.randint(2, 4)
    picked = rng.sample(COURSE_CATALOG, num_courses)

    courses_out = [{"id": c[0], "name": c[1]} for c in picked]
    slots_out: list[dict[str, Any]] = []
    pass1_lines: list[str] = []
    pass2_lines: list[str] = []

    if arabic_mode:
        pass1_lines.append("اليوم الوقت المادة القاعة النوع")
    else:
        pass1_lines.append(rng.choice(["Course ID Course Name", "Code | Subject"]))
    for c in picked:
        pass1_lines.append(f"{c[0]} {c[1]}")
    if not arabic_mode:
        pass1_lines.append(
            rng.choice(
                [
                    "Day Time Slot Course Room Type Group",
                    "Day | From - To | Course | Room | Type",
                ]
            )
        )

    used_keys: set[tuple[str, int, str, str]] = set()
    num_slots = rng.randint(2, 5)
    for _ in range(num_slots):
        c = rng.choice(picked)
        day_idx = rng.choice([0, 1, 2, 3, 4])
        st, et = rng.choice(TIME_BLOCKS)
        key = (c[0], day_idx, st, et)
        if key in used_keys:
            continue
        used_keys.add(key)

        missing_room = rng.random() < 0.25
        room = None if missing_room else rng.choice(ROOMS)
        slot_type = rng.choice(["Lecture", "Lab", "Tutorial"])
        use_parity = (not arabic_mode) and rng.random() < 0.2
        week_parity = rng.choice(["weekA", "weekB"]) if use_parity else "every"
        group = None if (use_parity or arabic_mode or rng.random() < 0.45) else rng.choice(["A", "B", "C"])

        slots_out.append(
            {
                "courseId": c[0],
                "dayIndex": day_idx,
                "startTime": st,
                "endTime": et,
                "room": room,
                "slotType": slot_type,
                "group": group,
                "weekParity": week_parity,
            }
        )

    slots_out.sort(key=lambda s: (s["dayIndex"], s["startTime"], s["courseId"]))
    prev_day: int | None = None
    for s in slots_out:
        day_idx = s["dayIndex"]
        st, et = s["startTime"], s["endTime"]
        room = s["room"]
        slot_type = s["slotType"]
        week_parity = s["weekParity"]
        group = s["group"]
        cid = s["courseId"]

        if arabic_mode:
            t_str = f"{st} إلى {et}".translate(EASTERN_DIGITS)
            room_part = f" {room}" if room else ""
            pass1_lines.append(
                f"{AR_DAYS[day_idx]} {t_str} {cid}{room_part} {AR_SLOT_TYPES[slot_type]}"
            )
        else:
            omit_day = prev_day == day_idx and rng.random() < 0.4
            day_tok = "" if omit_day else f"{rng.choice([EN_DAYS[day_idx], EN_DAYS_SHORT[day_idx]])} "
            sep = rng.choice([" to ", " - ", " – "])
            parity_tok = "" if week_parity == "every" else (" Week A" if week_parity == "weekA" else " Week B")
            grp_tok = f" {group}" if group else ""
            if multipass and room is not None and rng.random() < 0.5:
                pass1_lines.append(f"{day_tok}{st}{sep}{et} {cid} {slot_type}{parity_tok}{grp_tok}")
                pass2_lines.append(f"{day_tok}{st}{sep}{et} {cid} {room} {slot_type}{parity_tok}{grp_tok}")
            else:
                room_part = f" {room}" if room else ""
                line = f"{day_tok}{st}{sep}{et} {cid}{room_part} {slot_type}{parity_tok}{grp_tok}"
                pass1_lines.append(line)
                if multipass:
                    pass2_lines.append(line)
        prev_day = day_idx

    raw_text = (
        f"[OCR Pass 1]\n" + "\n".join(pass1_lines) + "\n\n[OCR Pass 2]\n" + "\n".join(pass2_lines)
        if multipass and pass2_lines
        else "\n".join(pass1_lines)
    )
    output = empty_output()
    output["courses"] = courses_out
    output["slots"] = slots_out
    return to_chat_record(
        record_id=f"syn_tt_{idx:04d}",
        category="timetable_ocr",
        task="timetable_ocr",
        reference_date=None,
        prefer_day_first=True,
        known_courses=[],
        raw_text=raw_text,
        expected_output=output,
    )


def gen_ocr_corruption(rng: random.Random, idx: int) -> dict[str, Any]:
    """Heavy OCR corruption paired with `known_courses` context for typo repair."""
    num_courses = rng.randint(1, 3)
    picked = rng.sample(COURSE_CATALOG, num_courses)
    known = [
        {
            "id": c[0],
            "name": c[1],
            "aliases": c[2],
            "studentSection": None,
            "instructorEmail": None,
            "slots": [],
        }
        for c in picked
    ]
    courses_out = [{"id": c[0], "name": c[1]} for c in picked]
    slots_out: list[dict[str, Any]] = []
    repairs: list[dict[str, str]] = []
    lines: list[str] = []

    if rng.random() < 0.6:
        for c in picked:
            lines.append(f"{c[0]} {c[1]}")

    used_keys: set[tuple[str, int, str, str]] = set()
    for _ in range(rng.randint(1, 3)):
        c = rng.choice(picked)
        day_idx = rng.choice([0, 1, 2, 3, 4])
        st, et = rng.choice(TIME_BLOCKS)
        key = (c[0], day_idx, st, et)
        if key in used_keys:
            continue
        used_keys.add(key)

        room = rng.choice(["D113 O", "D204 O", "C212 O", "G202 B", "B204", "E301 O"])
        slot_type = rng.choice(["Lecture", "Lab", "Tutorial"])
        group = rng.choice(["A", "B", None])

        bad_code, c_changed = _corrupt_course_code(c[0], rng)
        bad_et, t_changed = _corrupt_time(et, rng)
        bad_room, r_changed = _corrupt_room(room, rng)
        if c_changed:
            repairs.append({"field": "courseId", "raw": bad_code, "repaired": c[0]})
        if t_changed:
            repairs.append({"field": "endTime", "raw": bad_et, "repaired": et})
        if r_changed:
            repairs.append({"field": "room", "raw": bad_room, "repaired": room})

        day_tok = _corrupt_day(day_idx, rng)
        grp_tok = f" {group}" if group else ""
        lines.append(f"{day_tok} {st} to {bad_et} {bad_code} {bad_room} {slot_type}{grp_tok}")
        slots_out.append(
            {
                "courseId": c[0],
                "dayIndex": day_idx,
                "startTime": st,
                "endTime": et,
                "room": room,
                "slotType": slot_type,
                "group": group,
                "weekParity": "every",
            }
        )

    output = empty_output()
    output["courses"] = courses_out
    output["slots"] = slots_out
    return to_chat_record(
        record_id=f"syn_ocr_{idx:04d}",
        category="ocr_corruption",
        task="timetable_ocr",
        reference_date=None,
        prefer_day_first=True,
        known_courses=known,
        raw_text="\n".join(lines),
        expected_output=output,
        ocr_repairs=repairs,
    )


def gen_announcement(rng: random.Random, idx: int) -> dict[str, Any]:
    """Moodle announcements: explicit dates, relative dates, DD/MM, online quizzes."""
    roster = _sample_roster(rng, k=3)
    course = rng.choice(roster)
    ref = date(2027, rng.choice([2, 3, 4, 10, 11]), rng.randint(1, 20))
    variant = rng.choice(["relative_slot", "explicit_dmy", "online_quiz", "alias_match"])
    lec_slot = course["slots"][0]
    lab_slot = course["slots"][1]

    output = empty_output()
    if variant == "relative_slot":
        use_lab = rng.random() < 0.45
        slot = lab_slot if use_lab else lec_slot
        target = _next_occurrence(ref, slot["dayIndex"], min_days=4)
        atype = "labAssessment" if use_lab else rng.choice(["classQuiz", "midtermExam"])
        num = rng.randint(1, 4)
        title = f"Lab Assessment {num}" if use_lab else (f"Quiz {num}" if atype == "classQuiz" else "Midterm Exam")
        day_name = EN_DAYS[slot["dayIndex"]]
        where = "lab" if use_lab else "lecture"
        raw_text = (
            f"From: {course['instructorEmail']}\n"
            f"Subject: {course['id']} {title}\n\n"
            f"Reminder: {course['name']} {title.lower()} will be held next {day_name} during the {where}."
        )
        st, et, room = slot["startTime"], slot["endTime"], slot["room"]
        prov = f"Resolved next {day_name} against {course['id']} {slot['slotType']} slot"
    elif variant == "explicit_dmy":
        target = ref + timedelta(days=rng.randint(5, 25))
        atype = rng.choice(["midtermExam", "finalExam", "classQuiz"])
        title = {"midtermExam": "Midterm Exam", "finalExam": "Final Exam", "classQuiz": f"Quiz {rng.randint(1, 5)}"}[atype]
        dmy = f"{target.day:02d}/{target.month:02d}/{target.year}"
        has_time = rng.random() < 0.6
        if has_time:
            st, et = rng.choice(TIME_BLOCKS)
            room = rng.choice(ROOMS[:6])
            raw_text = (
                f"Subject: {course['name']} - {title}\n"
                f"{title} for {course['id']} is scheduled on {dmy} from {st} to {et} in Room {room}."
            )
            prov = "Explicit DD/MM date, time, and room in announcement"
        else:
            st, et, room = None, None, None
            raw_text = (
                f"Subject: {course['id']} {title}\n"
                f"Please note that the {title.lower()} will take place on {dmy}. Exact room and time will follow."
            )
            prov = "Explicit DD/MM date; time and room not stated"
    elif variant == "online_quiz":
        target = ref + timedelta(days=rng.randint(2, 12))
        num = rng.randint(1, 5)
        atype = "onlineQuiz"
        title = f"Online Quiz {num}"
        st, et, room = "23:59", None, None
        raw_text = (
            f"Subject: {course['id']} {title}\n"
            f"The Moodle quiz closes on {target.day} {MONTH_NAMES[target.month]} {target.year} at 23:59. "
            f"Link: https://lms.uni.edu/mod/quiz/view.php?id={rng.randint(100, 999)}"
        )
        prov = "Explicit Moodle online quiz deadline"
    else:
        alias = course["aliases"][0]
        target = _next_occurrence(ref, lec_slot["dayIndex"], min_days=2)
        num = rng.randint(1, 4)
        atype = "classQuiz"
        title = f"Quiz {num}"
        st, et, room = lec_slot["startTime"], lec_slot["endTime"], lec_slot["room"]
        raw_text = (
            f"Subject: {alias} {title}\n"
            f"Heads up everyone, {alias} {title} is on {target.isoformat()} during our regular lecture."
        )
        prov = f"Matched alias {alias} to {course['id']} and lecture slot"

    tk = classify_time_kind(target.isoformat(), st, et, atype)
    output["assessments"].append(
        {
            "courseId": course["id"],
            "title": title,
            "type": atype,
            "dateIso": target.isoformat(),
            "startTime": st,
            "endTime": et,
            "room": room,
            "timeKind": tk,
            "provenanceNote": prov,
        }
    )
    return to_chat_record(
        record_id=f"syn_ann_{idx:04d}",
        category="announcement",
        task="announcement",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=output,
    )


def gen_egyptian_whatsapp(rng: random.Random, idx: int) -> dict[str, Any]:
    """Professor/TA WhatsApp & Telegram messages (English + Egyptian Arabic)."""
    roster = _sample_roster(rng, k=3)
    course = rng.choice(roster)
    ref = date(2027, rng.choice([2, 3, 4, 10, 11]), rng.randint(1, 20))
    lec = course["slots"][0]
    lab = course["slots"][1]
    style = rng.choice(["ar_quiz_next_week", "ar_sheet_due", "en_wa_quiz", "ar_midterm_explicit"])

    output = empty_output()
    if style == "ar_quiz_next_week":
        target = _next_occurrence(ref, lec["dayIndex"], min_days=5)
        num = rng.randint(1, 4)
        atype = "classQuiz"
        title = f"Quiz {num}"
        st, et, room = lec["startTime"], lec["endTime"], lec["room"]
        raw_text = (
            f"يا شباب كويز {num} لمادة {course['id']} ({course['name']}) "
            f"الاسبوع الجاي يوم {AR_DAYS[lec['dayIndex']]} في المحاضرة."
        )
        prov = f"Resolved Arabic next-week notice to {course['id']} Lecture slot"
    elif style == "ar_sheet_due":
        target = ref + timedelta(days=rng.randint(3, 14))
        num = rng.randint(1, 6)
        atype = "assignment"
        title = f"Sheet {num}"
        st, et, room = None, None, None
        d_ar = target.isoformat() if rng.random() < 0.5 else f"{target.day:02d}/{target.month:02d}/{target.year}".translate(EASTERN_DIGITS)
        raw_text = f"اخر موعد تسليم شيت {num} لمادة {course['name']} ({course['id']}) يوم {d_ar}."
        prov = "Explicit Arabic sheet submission date; time not specified"
    elif style == "en_wa_quiz":
        target = _next_occurrence(ref, lab["dayIndex"], min_days=2)
        num = rng.randint(1, 3)
        atype = "labAssessment"
        title = f"Lab Quiz {num}"
        st, et, room = lab["startTime"], lab["endTime"], lab["room"]
        raw_text = (
            f"Hi guys, quick heads up: {course['id']} lab quiz {num} is on "
            f"{target.day} {MONTH_NAMES[target.month]} in our usual lab."
        )
        prov = f"Resolved to {course['id']} Lab slot"
    else:
        target = ref + timedelta(days=rng.randint(7, 21))
        atype = "midtermExam"
        title = "Midterm Exam"
        st, et = rng.choice(TIME_BLOCKS[:4])
        room = rng.choice(["Hall 4", "C101", "B204"])
        raw_text = (
            f"تنبيه هام: امتحان الميدتيرم لمادة {course['id']} يوم {target.isoformat()} "
            f"الساعة {st} حتى {et} في قاعة {room}."
        )
        prov = "Explicit Arabic midterm date, time, and hall"

    tk = classify_time_kind(target.isoformat(), st, et, atype)
    output["assessments"].append(
        {
            "courseId": course["id"],
            "title": title,
            "type": atype,
            "dateIso": target.isoformat(),
            "startTime": st,
            "endTime": et,
            "room": room,
            "timeKind": tk,
            "provenanceNote": prov,
        }
    )
    return to_chat_record(
        record_id=f"syn_wa_{idx:04d}",
        category="whatsapp_egyptian",
        task="message",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=output,
    )


def gen_syllabus(rng: random.Random, idx: int) -> dict[str, Any]:
    """Multi-event syllabus excerpts mixing timed exams, day deadlines, and TBA items."""
    roster = _sample_roster(rng, k=2)
    course = roster[0]
    ref = date(2027, 2, 15)
    d1 = date(2027, 3, rng.randint(5, 20))
    d2 = date(2027, 4, rng.randint(5, 20))

    output = empty_output()
    output["courses"].append({"id": course["id"], "name": course["name"]})
    output["assessments"].extend(
        [
            {
                "courseId": course["id"],
                "title": "Assignment 1",
                "type": "assignment",
                "dateIso": d1.isoformat(),
                "startTime": "23:59",
                "endTime": None,
                "room": None,
                "timeKind": "dayDeadline",
                "provenanceNote": "Syllabus milestone deadline at 23:59",
            },
            {
                "courseId": course["id"],
                "title": "Midterm Exam",
                "type": "midtermExam",
                "dateIso": d2.isoformat(),
                "startTime": None,
                "endTime": None,
                "room": None,
                "timeKind": "timeTba",
                "provenanceNote": "Syllabus date stated; time and room TBA",
            },
            {
                "courseId": course["id"],
                "title": "Final Exam",
                "type": "finalExam",
                "dateIso": None,
                "startTime": None,
                "endTime": None,
                "room": None,
                "timeKind": "undated",
                "provenanceNote": "Syllabus lists Final Exam with Date TBA",
            },
        ]
    )
    raw_text = (
        f"Course Syllabus — {course['id']}: {course['name']}\n"
        f"- Assignment 1 (10%): Due {d1.isoformat()} by 23:59 on Moodle\n"
        f"- Midterm Exam (25%): {d2.day} {MONTH_NAMES[d2.month]} {d2.year} (time & hall TBA)\n"
        f"- Final Exam (40%): Date TBA by registrar"
    )
    return to_chat_record(
        record_id=f"syn_syl_{idx:04d}",
        category="syllabus",
        task="syllabus",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=output,
    )


def gen_untimed_event(rng: random.Random, idx: int) -> dict[str, Any]:
    """Explicitly tests undated (Date TBA), timeTba (date only), and dayDeadline (23:59 / 00:00)."""
    roster = _sample_roster(rng, k=2)
    course = roster[0]
    ref = date(2027, 3, rng.randint(1, 20))
    kind = rng.choice(["undated", "timeTba", "dayDeadline_2359", "dayDeadline_0000"])
    num = rng.randint(1, 5)
    output = empty_output()

    if kind == "undated":
        atype = rng.choice(["classQuiz", "midtermExam", "assignment"])
        title = f"Quiz {num}" if atype == "classQuiz" else ("Midterm Exam" if atype == "midtermExam" else f"Project Phase {num}")
        raw_text = (
            f"Subject: {course['id']} {title} scope\n"
            f"{title} will cover Chapters 1–4. Exact date and room are TBA."
        )
        d_iso, st, et, room = None, None, None, None
        prov = "Date and time explicitly TBA"
    elif kind == "timeTba":
        target = ref + timedelta(days=rng.randint(4, 18))
        atype = rng.choice(["assignment", "midtermExam", "finalExam"])
        title = f"Assignment {num}" if atype == "assignment" else ("Midterm Exam" if atype == "midtermExam" else "Final Exam")
        raw_text = (
            f"Subject: {course['id']} {title}\n"
            f"{title} is scheduled for {target.isoformat()}. Time will be announced later."
        )
        d_iso, st, et, room = target.isoformat(), None, None, None
        prov = "Explicit date; clock time TBA"
    elif kind == "dayDeadline_2359":
        target = ref + timedelta(days=rng.randint(2, 14))
        atype = "assignment"
        title = f"Lab Report {num}"
        raw_text = (
            f"Subject: {course['id']} {title} deadline\n"
            f"Upload {title} on Moodle before {target.isoformat()} 23:59."
        )
        d_iso, st, et, room = target.isoformat(), "23:59", None, None
        prov = "End-of-day 23:59 submission deadline"
    else:
        target = ref + timedelta(days=rng.randint(2, 14))
        atype = "assignment"
        title = f"Homework {num}"
        raw_text = (
            f"Subject: {course['id']} {title}\n"
            f"Submission cutoff for {title} is midnight (00:00) on {target.isoformat()}."
        )
        d_iso, st, et, room = target.isoformat(), "00:00", None, None
        prov = "Midnight 00:00 assignment cutoff"

    tk = classify_time_kind(d_iso, st, et, atype)
    output["assessments"].append(
        {
            "courseId": course["id"],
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
    return to_chat_record(
        record_id=f"syn_unt_{idx:04d}",
        category="untimed_events",
        task="announcement",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=output,
    )


def gen_schedule_exception(rng: random.Random, idx: int) -> dict[str, Any]:
    """Cancellations, room changes, reschedules, and extra sessions."""
    roster = _sample_roster(rng, k=2)
    course = roster[0]
    ref = date(2027, 3, rng.randint(1, 20))
    target = ref + timedelta(days=1)
    kind = rng.choice(["cancelled", "roomChanged", "rescheduled", "extraSession"])
    slot_type = rng.choice(["Lecture", "Lab", "Tutorial"])
    output = empty_output()

    new_room: str | None = None
    ns: str | None = None
    ne: str | None = None
    if kind == "cancelled":
        raw_text = rng.choice(
            [
                f"Subject: {course['id']} {slot_type} tomorrow\nTomorrow's {course['name']} {slot_type.lower()} is cancelled.",
                f"يا شباب محاضرة {course['id']} بكره ملغية." if slot_type == "Lecture" else f"Tomorrow's {course['id']} {slot_type.lower()} is canceled due to maintenance.",
            ]
        )
        prov = f"{slot_type} cancelled for {target.isoformat()}"
    elif kind == "roomChanged":
        new_room = rng.choice(["C105", "G208 B", "Hall 2", "Lab 4"])
        raw_text = (
            f"Subject: {course['id']} room update\n"
            f"Tomorrow's {slot_type.lower()} ({target.isoformat()}) is moved to {new_room}."
        )
        prov = f"{slot_type} room changed to {new_room}"
    elif kind == "rescheduled":
        ns, ne = rng.choice(TIME_BLOCKS[3:])
        raw_text = (
            f"Subject: {course['id']} {slot_type} rescheduled\n"
            f"Our {slot_type.lower()} on {target.isoformat()} has been moved to {ns}-{ne}."
        )
        prov = f"{slot_type} rescheduled to {ns}-{ne}"
    else:
        ns, ne = rng.choice(TIME_BLOCKS)
        new_room = rng.choice(["Hall 4", "B204", "C101"])
        raw_text = (
            f"Subject: {course['id']} extra revision {slot_type.lower()}\n"
            f"We will hold an extra {slot_type.lower()} on {target.isoformat()} from {ns} to {ne} in {new_room}."
        )
        prov = f"Extra {slot_type} added on {target.isoformat()}"

    output["scheduleExceptions"].append(
        {
            "courseId": course["id"],
            "slotType": slot_type,
            "dateIso": target.isoformat(),
            "kind": kind,
            "newRoom": new_room,
            "newStartTime": ns,
            "newEndTime": ne,
            "provenanceNote": prov,
        }
    )
    return to_chat_record(
        record_id=f"syn_exc_{idx:04d}",
        category="schedule_exception",
        task="announcement",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=output,
    )


def gen_negative_noise(rng: random.Random, idx: int) -> dict[str, Any]:
    """Receipts, promos, slides uploaded, grades-only, wrong-section, empty/garbled."""
    roster = _sample_roster(rng, k=2)
    course = roster[0]
    course["studentSection"] = "Group B"
    ref = date(2027, 3, rng.randint(1, 20))
    noise_kind = rng.choice(
        [
            "slides",
            "grades_ar",
            "promo",
            "receipt",
            "wrong_section",
            "office_hours",
            "empty_garble",
        ]
    )
    if noise_kind == "slides":
        raw_text = f"Subject: {course['id']} Lecture {rng.randint(2, 9)} slides\nHi all, Lecture slides and sample code are now uploaded on Moodle."
    elif noise_kind == "grades_ar":
        raw_text = f"درجات كويز {rng.randint(1, 3)} لمادة {course['id']} نزلت على المودل بالتوفيق."
    elif noise_kind == "promo":
        raw_text = "Subject: Campus Career Fair & Student Discount!\nRegister now for free resume reviews and 50% off exam prep apps."
    elif noise_kind == "receipt":
        raw_text = "CAIRO ROASTERS\nCappuccino Medium 85.00 EGP\nVAT 11.90 EGP\nTotal 96.90 EGP\nThank you!"
    elif noise_kind == "wrong_section":
        raw_text = f"Subject: {course['id']} Quiz 2 (Group A ONLY)\nReminder: Group A students have Quiz 2 tomorrow at 10:00. Group B is not included."
    elif noise_kind == "office_hours":
        raw_text = f"Subject: {course['id']} Office Hours\nMy office hours this week are Wednesday 11:00–12:00 in Room E201."
    else:
        raw_text = rng.choice(["   ", "### --- ??? 000", "ok thanks dr 👍"])

    return to_chat_record(
        record_id=f"syn_neg_{idx:04d}",
        category="negative_noise",
        task="auto",
        reference_date=ref.isoformat(),
        prefer_day_first=True,
        known_courses=roster,
        raw_text=raw_text,
        expected_output=empty_output(),
    )
