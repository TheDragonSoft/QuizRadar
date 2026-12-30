#!/usr/bin/env python3
"""Generates validated `train.jsonl`, `val.jsonl`, and `test.jsonl` splits for
the QuizRadar Offline Academic Event & Timetable Parser model.

Combines QuizRadar's anonymized gold fixtures (`test/fixtures/corpus/`) with
seeded synthetic examples, deduplicates by user prompt to guarantee zero
train/val/test leakage, and verifies 100% strict schema compliance on every label.
"""

from __future__ import annotations

import argparse
import json
import random
from collections import Counter
from pathlib import Path
from typing import Any, Callable

from schema import validate_output
from seed_corpus import load_seed_records
from synth_generators import (
    gen_announcement,
    gen_egyptian_whatsapp,
    gen_negative_noise,
    gen_ocr_corruption,
    gen_schedule_exception,
    gen_syllabus,
    gen_timetable_ocr,
    gen_untimed_event,
)

CATEGORY_WEIGHTS: list[tuple[str, Callable[[random.Random, int], dict[str, Any]], float]] = [
    ("timetable_ocr", gen_timetable_ocr, 0.20),
    ("ocr_corruption", gen_ocr_corruption, 0.16),
    ("announcement", gen_announcement, 0.16),
    ("whatsapp_egyptian", gen_egyptian_whatsapp, 0.12),
    ("syllabus", gen_syllabus, 0.08),
    ("untimed_events", gen_untimed_event, 0.10),
    ("schedule_exception", gen_schedule_exception, 0.08),
    ("negative_noise", gen_negative_noise, 0.10),
]


def _prompt_fingerprint(rec: dict[str, Any]) -> str:
    return rec["messages"][1]["content"]


def _generate_synthetic_pool(total: int, seed: int) -> list[dict[str, Any]]:
    rng = random.Random(seed)
    records: list[dict[str, Any]] = []
    seen_prompts: set[str] = set()

    for cat_name, fn, weight in CATEGORY_WEIGHTS:
        target = max(1, round(total * weight))
        produced = 0
        attempts = 0
        max_attempts = target * 10
        while produced < target and attempts < max_attempts:
            attempts += 1
            rec = fn(rng, attempts)
            fp = _prompt_fingerprint(rec)
            if fp in seen_prompts:
                continue
            seen_prompts.add(fp)
            rec["id"] = f"syn_{cat_name}_{produced + 1:04d}"
            records.append(rec)
            produced += 1
    return records


def _stratified_split(
    records: list[dict[str, Any]],
    *,
    val_ratio: float,
    test_ratio: float,
    seed: int,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
    rng = random.Random(seed)
    by_cat: dict[str, list[dict[str, Any]]] = {}
    for r in records:
        by_cat.setdefault(r["metadata"]["category"], []).append(r)

    train: list[dict[str, Any]] = []
    val: list[dict[str, Any]] = []
    test: list[dict[str, Any]] = []
    for cat in sorted(by_cat):
        bucket = list(by_cat[cat])
        rng.shuffle(bucket)
        n = len(bucket)
        n_test = max(1, round(n * test_ratio)) if n >= 3 else (1 if n >= 2 else 0)
        n_val = max(1, round(n * val_ratio)) if n >= 4 else 0
        test.extend(bucket[:n_test])
        val.extend(bucket[n_test : n_test + n_val])
        train.extend(bucket[n_test + n_val :])

    rng.shuffle(train)
    rng.shuffle(val)
    rng.shuffle(test)
    return train, val, test


def _write_jsonl(path: Path, records: list[dict[str, Any]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")


def _verify_splits(
    splits: dict[str, list[dict[str, Any]]]
) -> tuple[int, int]:
    """Verifies 100% schema compliance and zero cross-split prompt leakage."""
    all_fps: dict[str, str] = {}
    total_checked = 0
    for split_name, records in splits.items():
        for rec in records:
            total_checked += 1
            fp = _prompt_fingerprint(rec)
            if fp in all_fps:
                raise RuntimeError(
                    f"Data leakage detected between {all_fps[fp]} and {split_name}: {rec['id']}"
                )
            all_fps[fp] = split_name
            label_obj = json.loads(rec["messages"][2]["content"])
            errs = validate_output(label_obj)
            if errs:
                raise RuntimeError(
                    f"Schema validation failed for {rec['id']} in {split_name}: {errs}"
                )
    return total_checked, len(all_fps)


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Generate QuizRadar event parser train/val/test JSONL datasets."
    )
    parser.add_argument(
        "--num-synthetic",
        type=int,
        default=1500,
        help="Total synthetic records to generate across all categories (default: 1500).",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=42,
        help="Deterministic PRNG seed (default: 42).",
    )
    parser.add_argument(
        "--out-dir",
        type=Path,
        default=Path(__file__).resolve().parent / "data",
        help="Output directory for train.jsonl, val.jsonl, and test.jsonl.",
    )
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    seed_records = load_seed_records(repo_root)

    # Keep gold corpus fixtures stratified with higher weight in val/test so real
    # QuizRadar benchmarks are thoroughly evaluated without duplicating into train.
    seed_train, seed_val, seed_test = _stratified_split(
        seed_records, val_ratio=0.20, test_ratio=0.50, seed=args.seed
    )

    synth_records = _generate_synthetic_pool(args.num_synthetic, seed=args.seed + 1)
    # Remove any accidental prompt collision with seed corpus
    seed_fps = {_prompt_fingerprint(r) for r in seed_records}
    synth_records = [r for r in synth_records if _prompt_fingerprint(r) not in seed_fps]

    syn_train, syn_val, syn_test = _stratified_split(
        synth_records, val_ratio=0.10, test_ratio=0.12, seed=args.seed + 2
    )

    train = seed_train + syn_train
    val = seed_val + syn_val
    test = seed_test + syn_test

    rng = random.Random(args.seed + 3)
    rng.shuffle(train)
    rng.shuffle(val)
    rng.shuffle(test)

    splits = {"train": train, "val": val, "test": test}
    total_checked, unique_prompts = _verify_splits(splits)

    for split_name, recs in splits.items():
        _write_jsonl(args.out_dir / f"{split_name}.jsonl", recs)

    print(f"Generated QuizRadar Event Parser dataset in {args.out_dir}")
    print(f"  Seed corpus fixtures : {len(seed_records)}")
    print(f"  Synthetic records    : {len(synth_records)}")
    print(
        f"  Splits               : train={len(train)}, val={len(val)}, test={len(test)}"
    )
    print(
        f"  Validation           : {total_checked}/{total_checked} (100.0%) schema-valid, "
        f"{unique_prompts} unique prompts (0 cross-split leakage)"
    )
    for split_name, recs in splits.items():
        counts = Counter(r["metadata"]["category"] for r in recs)
        summary = ", ".join(f"{k}={v}" for k, v in sorted(counts.items()))
        print(f"  [{split_name}] {summary}")


if __name__ == "__main__":
    main()
