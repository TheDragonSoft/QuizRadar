#!/usr/bin/env python3
"""Evaluation harness for the QuizRadar Offline Academic Event & Timetable Parser.

Measures:
- Strict JSON validity, resilient JSON parse rate, and strict schema compliance
- Field-level Precision / Recall / F1 across course codes, event types,
  dates/days, timed vs untimed semantics, and rooms
- OCR typo-repair accuracy (courseId, endTime, room) on corrupted inputs
- Honesty Doctrine (INV-01) zero-fabrication rate on null fields & negative rejection

Supports local OpenAI-compatible servers (llama.cpp `llama-server`, Ollama,
LM Studio, vLLM), pre-saved prediction JSONL files, and built-in dry-run
baselines (`dummy`, `rule_baseline`, `gold`).
"""

from __future__ import annotations

import argparse
import json
import re
import urllib.error
import urllib.request
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path
from typing import Any

from schema import (
    classify_time_kind,
    empty_output,
    extract_json_object,
    is_valid_iso_date,
    validate_output,
)


@dataclass
class PrfCounter:
    tp: int = 0
    fp: int = 0
    fn: int = 0

    def add_multiset(self, gold: list[Any], pred: list[Any]) -> None:
        cg = Counter(gold)
        cp = Counter(pred)
        matched = sum((cg & cp).values())
        self.tp += matched
        self.fp += sum(cp.values()) - matched
        self.fn += sum(cg.values()) - matched

    @property
    def precision(self) -> float:
        return self.tp / (self.tp + self.fp) if (self.tp + self.fp) else 1.0

    @property
    def recall(self) -> float:
        return self.tp / (self.tp + self.fn) if (self.tp + self.fn) else 1.0

    @property
    def f1(self) -> float:
        p, r = self.precision, self.recall
        return (2 * p * r / (p + r)) if (p + r) else 0.0

    def to_dict(self) -> dict[str, Any]:
        return {
            "precision": round(self.precision, 4),
            "recall": round(self.recall, 4),
            "f1": round(self.f1, 4),
            "tp": self.tp,
            "fp": self.fp,
            "fn": self.fn,
        }


def _norm_str(v: Any) -> str:
    return str(v).strip().upper() if v is not None else "NULL"


def _extract_field_bags(obj: dict[str, Any]) -> dict[str, list[tuple[Any, ...]]]:
    """Converts a parser JSON payload into comparable field multisets."""
    courses = obj.get("courses", []) if isinstance(obj.get("courses"), list) else []
    slots = obj.get("slots", []) if isinstance(obj.get("slots"), list) else []
    assessments = (
        obj.get("assessments", []) if isinstance(obj.get("assessments"), list) else []
    )
    exceptions = (
        obj.get("scheduleExceptions", [])
        if isinstance(obj.get("scheduleExceptions"), list)
        else []
    )

    course_codes: list[tuple[Any, ...]] = []
    event_types: list[tuple[Any, ...]] = []
    dates_days: list[tuple[Any, ...]] = []
    times_untimed: list[tuple[Any, ...]] = []
    rooms: list[tuple[Any, ...]] = []

    for c in courses:
        if isinstance(c, dict) and c.get("id"):
            course_codes.append(("course", _norm_str(c.get("id"))))

    for s in slots:
        if not isinstance(s, dict):
            continue
        cid = _norm_str(s.get("courseId"))
        course_codes.append(("slot", cid))
        event_types.append(("slot", cid, _norm_str(s.get("slotType"))))
        dates_days.append(("slot", cid, s.get("dayIndex"), _norm_str(s.get("weekParity"))))
        times_untimed.append(("slot", cid, s.get("dayIndex"), s.get("startTime"), s.get("endTime")))
        if s.get("room") is not None:
            rooms.append(("slot", cid, s.get("dayIndex"), _norm_str(s.get("room"))))

    for a in assessments:
        if not isinstance(a, dict):
            continue
        cid = _norm_str(a.get("courseId"))
        course_codes.append(("assessment", cid))
        event_types.append(("assessment", cid, str(a.get("type"))))
        dates_days.append(("assessment", cid, a.get("dateIso")))
        times_untimed.append(
            ("assessment", cid, a.get("dateIso"), str(a.get("timeKind")), a.get("startTime"))
        )
        if a.get("room") is not None:
            rooms.append(("assessment", cid, a.get("dateIso"), _norm_str(a.get("room"))))

    for ex in exceptions:
        if not isinstance(ex, dict):
            continue
        cid = _norm_str(ex.get("courseId"))
        course_codes.append(("exception", cid))
        event_types.append(("exception", cid, str(ex.get("kind"))))
        dates_days.append(("exception", cid, ex.get("dateIso")))
        times_untimed.append(
            ("exception", cid, ex.get("dateIso"), ex.get("newStartTime"), ex.get("newEndTime"))
        )
        if ex.get("newRoom") is not None:
            rooms.append(("exception", cid, ex.get("dateIso"), _norm_str(ex.get("newRoom"))))

    return {
        "course_code": course_codes,
        "event_type": event_types,
        "date_or_day": dates_days,
        "time_or_untimed": times_untimed,
        "room": rooms,
    }


def _is_empty_payload(obj: dict[str, Any]) -> bool:
    return all(
        isinstance(obj.get(k), list) and len(obj[k]) == 0
        for k in ("courses", "slots", "assessments", "scheduleExceptions")
    )


def _count_null_fabrications(
    gold: dict[str, Any], pred: dict[str, Any]
) -> tuple[int, int]:
    """Counts `(gold_null_fields, fabricated_non_null_fields)` for INV-01 auditing."""
    gold_nulls = 0
    fabricated = 0

    g_slots = gold.get("slots", [])
    p_slots = pred.get("slots", []) if isinstance(pred.get("slots"), list) else []
    p_slot_by_key = {
        (s.get("courseId"), s.get("dayIndex"), s.get("startTime")): s
        for s in p_slots
        if isinstance(s, dict)
    }
    for gs in g_slots:
        if gs.get("room") is None:
            gold_nulls += 1
            ps = p_slot_by_key.get((gs.get("courseId"), gs.get("dayIndex"), gs.get("startTime")))
            if ps is not None and ps.get("room") is not None:
                fabricated += 1

    g_ass = gold.get("assessments", [])
    p_ass = (
        pred.get("assessments", [])
        if isinstance(pred.get("assessments"), list)
        else []
    )
    for idx, ga in enumerate(g_ass):
        pa = p_ass[idx] if idx < len(p_ass) and isinstance(p_ass[idx], dict) else None
        for field in ("dateIso", "startTime", "endTime", "room"):
            if ga.get(field) is None:
                gold_nulls += 1
                if pa is not None and pa.get(field) is not None:
                    fabricated += 1

    return gold_nulls, fabricated


def _check_ocr_repairs(
    repairs: list[dict[str, str]], pred: dict[str, Any]
) -> tuple[int, int]:
    """Checks how many expected OCR typo repairs appear accurately in `pred`."""
    slots = pred.get("slots", []) if isinstance(pred.get("slots"), list) else []
    courses = pred.get("courses", []) if isinstance(pred.get("courses"), list) else []
    matched = 0
    for rep in repairs:
        field = rep.get("field")
        expected = _norm_str(rep.get("repaired"))
        hit = False
        if field == "courseId":
            hit = any(
                isinstance(s, dict) and _norm_str(s.get("courseId")) == expected
                for s in slots
            ) or any(
                isinstance(c, dict) and _norm_str(c.get("id")) == expected
                for c in courses
            )
        elif field in ("startTime", "endTime", "room"):
            hit = any(
                isinstance(s, dict) and _norm_str(s.get(field)) == expected
                for s in slots
            )
        if hit:
            matched += 1
    return matched, len(repairs)


# ---------------------------------------------------------------------------
# Predictors: dummy, rule_baseline, gold, openai-compatible, predictions-file
# ---------------------------------------------------------------------------

def _predict_dummy(_: dict[str, Any]) -> str:
    return json.dumps(empty_output(), separators=(",", ":"))


def _predict_gold(record: dict[str, Any]) -> str:
    return record["messages"][2]["content"]


_DAY_MAP = {
    "sun": 0, "sunday": 0, "mon": 1, "monday": 1, "mony": 1, "mnday": 1,
    "tue": 2, "tues": 2, "tuesday": 2, "wed": 3, "wednesday": 3,
    "thu": 4, "thurs": 4, "thursday": 4, "rsday": 4,
    "fri": 5, "friday": 5, "sat": 6, "saturday": 6,
    "الاحد": 0, "الأحد": 0, "الاثنين": 1, "الإثنين": 1, "الثلاثاء": 2,
    "الاربعاء": 3, "الأربعاء": 3, "الخميس": 4, "الجمعة": 5, "السبت": 6,
}
_AR_DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")


def _predict_rule_baseline(record: dict[str, Any]) -> str:
    """Lightweight regex baseline so dry-run demonstrates realistic metrics."""
    user = json.loads(record["messages"][1]["content"])
    raw = str(user.get("raw_text", "")).translate(_AR_DIGITS)
    known = user.get("known_courses", [])
    known_ids = {c["id"].upper(): c for c in known if isinstance(c, dict) and c.get("id")}
    out = empty_output()

    # 1. Detect timetable lines
    courses_found: dict[str, str] = {}
    prev_day: int | None = None
    for line in raw.splitlines():
        s = line.strip()
        if not s or s.startswith("[OCR Pass"):
            continue
        m_leg = re.match(r"^([A-Za-z]{2,5}\d{2,4})\s+([A-Za-z][A-Za-z\s&]{3,})$", s)
        if m_leg and not re.search(r"\d{1,2}[:.]\d{2}", m_leg.group(2)):
            cid = m_leg.group(1).upper()
            courses_found.setdefault(cid, m_leg.group(2).strip())
            continue

        # Repair simple time corruptions like `1 S:30` or `1230` or `14.30`
        s_time = re.sub(r"\b([012])\s+S:(\d{2})\b", r"\g<1>5:\2", s)
        s_time = re.sub(r"\b(\d{2})\.(\d{2})\b", r"\1:\2", s_time)
        m_t = re.search(
            r"\b(\d{1,2}:\d{2})\s*(?:to|[-–—]|إلى|الى)\s*(\d{1,2}:\d{2}|\d{4})\b",
            s_time,
            flags=re.IGNORECASE,
        )
        if not m_t:
            continue
        st = m_t.group(1).zfill(5)
        et_raw = m_t.group(2)
        et = f"{et_raw[:2]}:{et_raw[2:]}" if len(et_raw) == 4 and ":" not in et_raw else et_raw.zfill(5)

        first_tok = re.sub(r"[^a-z\u0621-\u064a]", "", s.split()[0].lower())
        day_idx = _DAY_MAP.get(first_tok, prev_day)
        if day_idx is None:
            continue
        prev_day = day_idx

        # Course code (exact or 1-char OCR fix against known/legend)
        cid_match = None
        all_known = set(known_ids.keys()) | set(courses_found.keys())
        for tok in re.findall(r"\b[A-Za-z]{2,5}[0-9SOIZBG]{2,4}\b", s):
            cand = tok.upper()
            if cand in all_known:
                cid_match = cand
                break
            fixed = (
                cand[:3]
                + cand[3:]
                .replace("S", "5")
                .replace("O", "0")
                .replace("I", "1")
                .replace("Z", "2")
                .replace("B", "8")
                .replace("G", "6")
            )
            if fixed in all_known:
                cid_match = fixed
                break
        if cid_match is None:
            m_plain = re.search(r"\b([A-Z]{2,5}\d{2,4})\b", s)
            cid_match = m_plain.group(1) if m_plain else None
        if not cid_match:
            continue

        if cid_match in known_ids:
            courses_found.setdefault(cid_match, known_ids[cid_match]["name"])
        else:
            courses_found.setdefault(cid_match, cid_match)

        slot_type = None
        low = s.lower()
        if "lab" in low or "معمل" in s:
            slot_type = "Lab"
        elif "tut" in low or "سكشن" in s:
            slot_type = "Tutorial"
        elif "lec" in low or "محاضرة" in s:
            slot_type = "Lecture"

        m_room = re.search(r"\b([A-Z]\d{3}\s+[OB]|[A-Z]\d{3})\b", s.replace(cid_match, " "))
        room = m_room.group(1) if m_room else None
        parity = "weekA" if "week a" in low else ("weekB" if "week b" in low else "every")
        out["slots"].append(
            {
                "courseId": cid_match,
                "dayIndex": day_idx,
                "startTime": st,
                "endTime": et,
                "room": room,
                "slotType": slot_type,
                "group": None,
                "weekParity": parity,
            }
        )

    if out["slots"]:
        out["courses"] = [{"id": k, "name": v} for k, v in courses_found.items()]
        return json.dumps(out, ensure_ascii=False, separators=(",", ":"))

    # 2. Very simple announcement/assessment fallback (explicit ISO date only)
    low = raw.lower()
    if any(w in low for w in ("slides", "career fair", "discount", "office hours", "total", "egp")):
        return json.dumps(out, ensure_ascii=False, separators=(",", ":"))
    matched_cid = next((cid for cid in known_ids if cid in raw.upper()), None)
    m_iso = re.search(r"\b(20\d{2}-\d{2}-\d{2})\b", raw)
    d_iso = m_iso.group(1) if (m_iso and is_valid_iso_date(m_iso.group(1))) else None
    if matched_cid and any(w in low for w in ("quiz", "midterm", "final", "assignment", "sheet", "كويز", "ميدتيرم", "شيت")):
        if "midterm" in low or "ميدتيرم" in raw:
            atype, title = "midtermExam", "Midterm Exam"
        elif "final" in low:
            atype, title = "finalExam", "Final Exam"
        elif "online quiz" in low:
            atype, title = "onlineQuiz", "Online Quiz"
        elif "assignment" in low or "sheet" in low or "شيت" in raw:
            atype, title = "assignment", "Assignment"
        else:
            atype, title = "classQuiz", "Quiz"
        st = "23:59" if (d_iso is not None and "23:59" in raw) else None
        tk = classify_time_kind(d_iso, st, None, atype)
        out["assessments"].append(
            {
                "courseId": matched_cid,
                "title": title,
                "type": atype,
                "dateIso": d_iso,
                "startTime": st,
                "endTime": None,
                "room": None,
                "timeKind": tk,
                "provenanceNote": "Baseline regex match",
            }
        )
    return json.dumps(out, ensure_ascii=False, separators=(",", ":"))


def _predict_openai(
    record: dict[str, Any],
    *,
    base_url: str,
    model: str,
    api_key: str,
    timeout: int,
    temperature: float,
    max_tokens: int,
) -> str:
    url = base_url.rstrip("/") + "/chat/completions"
    body = json.dumps(
        {
            "model": model,
            "temperature": temperature,
            "max_tokens": max_tokens,
            "messages": record["messages"][:2],
        }
    ).encode("utf-8")
    headers = {"Content-Type": "application/json"}
    if api_key:
        headers["Authorization"] = f"Bearer {api_key}"
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            payload = json.loads(resp.read().decode("utf-8"))
        return str(payload["choices"][0]["message"]["content"])
    except urllib.error.URLError as exc:
        raise RuntimeError(f"OpenAI-compatible endpoint request failed ({url}): {exc}") from exc


def evaluate_dataset(
    records: list[dict[str, Any]],
    predictions: dict[str, str],
) -> dict[str, Any]:
    total = len(records)
    strict_json_ok = 0
    resilient_json_ok = 0
    schema_ok = 0
    neg_total = 0
    neg_correct = 0
    total_gold_nulls = 0
    total_fabricated = 0
    ocr_repaired = 0
    ocr_total = 0

    field_metrics: dict[str, PrfCounter] = {
        "course_code": PrfCounter(),
        "event_type": PrfCounter(),
        "date_or_day": PrfCounter(),
        "time_or_untimed": PrfCounter(),
        "room": PrfCounter(),
    }
    cat_stats: dict[str, dict[str, Any]] = defaultdict(
        lambda: {"total": 0, "schema_ok": 0, "exact": 0}
    )

    for rec in records:
        rid = rec["id"]
        cat = rec["metadata"]["category"]
        gold = json.loads(rec["messages"][2]["content"])
        raw_pred = predictions.get(rid, "")

        cat_stats[cat]["total"] += 1
        parsed, was_strict = extract_json_object(raw_pred)
        if parsed is not None:
            resilient_json_ok += 1
            if was_strict:
                strict_json_ok += 1
            errs = validate_output(parsed)
            if not errs:
                schema_ok += 1
                cat_stats[cat]["schema_ok"] += 1
        else:
            parsed = empty_output()

        if _is_empty_payload(gold):
            neg_total += 1
            if _is_empty_payload(parsed):
                neg_correct += 1

        gold_bags = _extract_field_bags(gold)
        pred_bags = _extract_field_bags(parsed)
        all_exact = True
        for key, counter in field_metrics.items():
            counter.add_multiset(gold_bags[key], pred_bags[key])
            if Counter(gold_bags[key]) != Counter(pred_bags[key]):
                all_exact = False
        if all_exact and validate_output(parsed) == []:
            cat_stats[cat]["exact"] += 1

        g_nulls, fab = _count_null_fabrications(gold, parsed)
        total_gold_nulls += g_nulls
        total_fabricated += fab

        repairs = rec["metadata"].get("ocr_repairs", [])
        if repairs:
            m_rep, t_rep = _check_ocr_repairs(repairs, parsed)
            ocr_repaired += m_rep
            ocr_total += t_rep

    return {
        "total_examples": total,
        "strict_json_rate": round(strict_json_ok / total, 4) if total else 0.0,
        "resilient_json_rate": round(resilient_json_ok / total, 4) if total else 0.0,
        "schema_valid_rate": round(schema_ok / total, 4) if total else 0.0,
        "honesty_zero_fabrication_rate": (
            round((total_gold_nulls - total_fabricated) / total_gold_nulls, 4)
            if total_gold_nulls
            else 1.0
        ),
        "fabricated_fields": total_fabricated,
        "total_gold_null_fields": total_gold_nulls,
        "negative_rejection_rate": (
            round(neg_correct / neg_total, 4) if neg_total else 1.0
        ),
        "ocr_repair_accuracy": (
            round(ocr_repaired / ocr_total, 4) if ocr_total else None
        ),
        "ocr_repairs_matched": ocr_repaired,
        "ocr_repairs_total": ocr_total,
        "fields": {k: v.to_dict() for k, v in field_metrics.items()},
        "categories": {
            cat: {
                "total": s["total"],
                "schema_valid_rate": round(s["schema_ok"] / s["total"], 4),
                "exact_match_rate": round(s["exact"] / s["total"], 4),
            }
            for cat, s in sorted(cat_stats.items())
        },
    }


def _print_report(report: dict[str, Any], backend: str) -> None:
    print(f"\n=== QuizRadar Event Parser Evaluation ({backend}) ===")
    print(f"Examples evaluated       : {report['total_examples']}")
    print(f"Strict JSON valid        : {report['strict_json_rate']*100:6.2f}%")
    print(f"Resilient JSON valid     : {report['resilient_json_rate']*100:6.2f}%")
    print(f"Strict Schema compliant  : {report['schema_valid_rate']*100:6.2f}%")
    print(
        f"Honesty (INV-01 no-fab)  : {report['honesty_zero_fabrication_rate']*100:6.2f}% "
        f"(fabricated={report['fabricated_fields']}/{report['total_gold_null_fields']} null fields)"
    )
    print(f"Negative rejection       : {report['negative_rejection_rate']*100:6.2f}%")
    if report["ocr_repair_accuracy"] is not None:
        print(
            f"OCR typo-repair accuracy : {report['ocr_repair_accuracy']*100:6.2f}% "
            f"({report['ocr_repairs_matched']}/{report['ocr_repairs_total']})"
        )
    print("\nField-Level Precision / Recall / F1:")
    print(f"  {'Field':<18} {'Prec':>8} {'Rec':>8} {'F1':>8}   (TP / FP / FN)")
    for fname, m in report["fields"].items():
        print(
            f"  {fname:<18} {m['precision']*100:7.2f}% {m['recall']*100:7.2f}% "
            f"{m['f1']*100:7.2f}%   ({m['tp']} / {m['fp']} / {m['fn']})"
        )
    print("\nPer-Category Exact Match:")
    for cat, s in report["categories"].items():
        print(
            f"  {cat:<20} n={s['total']:<4} schema={s['schema_valid_rate']*100:6.2f}% "
            f"exact={s['exact_match_rate']*100:6.2f}%"
        )


def main() -> None:
    parser = argparse.ArgumentParser(description="Evaluate QuizRadar Event Parser models.")
    parser.add_argument(
        "--dataset",
        type=Path,
        default=Path(__file__).resolve().parent / "data" / "test.jsonl",
        help="Path to JSONL evaluation dataset.",
    )
    parser.add_argument(
        "--backend",
        choices=["dummy", "rule_baseline", "gold", "openai", "predictions"],
        default="rule_baseline",
        help="Predictor backend to evaluate.",
    )
    parser.add_argument("--base-url", default="http://127.0.0.1:11434/v1")
    parser.add_argument("--model", default="quizradar-parser")
    parser.add_argument("--api-key", default="")
    parser.add_argument("--timeout", type=int, default=60)
    parser.add_argument("--temperature", type=float, default=0.0)
    parser.add_argument("--max-tokens", type=int, default=1024)
    parser.add_argument("--predictions-file", type=Path, default=None)
    parser.add_argument("--save-predictions", type=Path, default=None)
    parser.add_argument("--report-json", type=Path, default=None)
    parser.add_argument("--limit", type=int, default=0, help="Evaluate first N examples (0=all).")
    args = parser.parse_args()

    records = [
        json.loads(line)
        for line in args.dataset.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    if args.limit > 0:
        records = records[: args.limit]

    predictions: dict[str, str] = {}
    if args.backend == "predictions":
        if args.predictions_file is None:
            raise SystemExit("--predictions-file is required for --backend predictions")
        for line in args.predictions_file.read_text(encoding="utf-8").splitlines():
            if not line.strip():
                continue
            item = json.loads(line)
            predictions[item["id"]] = item["raw_output"]
    else:
        for rec in records:
            if args.backend == "dummy":
                pred = _predict_dummy(rec)
            elif args.backend == "gold":
                pred = _predict_gold(rec)
            elif args.backend == "rule_baseline":
                pred = _predict_rule_baseline(rec)
            else:
                pred = _predict_openai(
                    rec,
                    base_url=args.base_url,
                    model=args.model,
                    api_key=args.api_key,
                    timeout=args.timeout,
                    temperature=args.temperature,
                    max_tokens=args.max_tokens,
                )
            predictions[rec["id"]] = pred

    if args.save_predictions is not None:
        args.save_predictions.parent.mkdir(parents=True, exist_ok=True)
        with args.save_predictions.open("w", encoding="utf-8") as fh:
            for rec in records:
                fh.write(
                    json.dumps(
                        {"id": rec["id"], "raw_output": predictions[rec["id"]]},
                        ensure_ascii=False,
                    )
                    + "\n"
                )

    report = evaluate_dataset(records, predictions)
    _print_report(report, args.backend)

    if args.report_json is not None:
        args.report_json.parent.mkdir(parents=True, exist_ok=True)
        args.report_json.write_text(
            json.dumps(report, indent=2, ensure_ascii=False) + "\n",
            encoding="utf-8",
        )


if __name__ == "__main__":
    main()
