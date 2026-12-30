#!/usr/bin/env python3
"""QuizRadar Performance Benchmark Runner & Before/After Comparator.

Usage:
  python3 tool/perf_bench.py --write-baseline docs/perf/baseline.json
  python3 tool/perf_bench.py --compare docs/perf/baseline.json
  python3 tool/perf_bench.py --compare docs/perf/baseline.json --domain algorithms
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
METRIC_PREFIX = "PERF_METRIC::"


def run_bench(domain_filter: str | None) -> dict[str, dict]:
    env = os.environ.copy()
    env["PERF_BENCH"] = "1"
    env["PATH"] = f"{Path.home() / 'flutter' / 'bin'}:{env.get('PATH', '')}"

    cmd = ["flutter", "test", "--no-pub", "test/shard_perf_test.dart"]
    if domain_filter:
        suite_map = {
            "db": "perf/perf_db",
            "algorithms": "perf/perf_algorithms",
            "sync": "perf/perf_sync_connectors",
            "startup_platform": "perf/perf_startup_platform",
            "ui": "perf/perf_ui_rendering",
        }
        if domain_filter in suite_map:
            cmd.extend(["--plain-name", suite_map[domain_filter]])

    proc = subprocess.run(
        cmd,
        cwd=ROOT,
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        raise SystemExit(proc.returncode)

    metrics: dict[str, dict] = {}
    for line in proc.stdout.splitlines():
        idx = line.find(METRIC_PREFIX)
        if idx == -1:
            continue
        raw = line[idx + len(METRIC_PREFIX) :].strip()
        try:
            item = json.loads(raw)
        except json.JSONDecodeError:
            continue
        metrics[item["id"]] = item
    return metrics


def format_delta(before: float, after: float, unit: str) -> str:
    if before == 0 and after == 0:
        return "0% (unchanged)"
    if after == 0:
        return f"eliminated ({before:g} -> 0 {unit})"
    if before == 0:
        return f"+{after:g} {unit}"
    ratio = before / after
    pct = ((before - after) / before) * 100.0
    if ratio >= 1.05:
        return f"**{ratio:.2f}x faster** (-{pct:.1f}%)"
    if ratio <= 0.95:
        return f"{1.0 / ratio:.2f}x slower (+{-pct:.1f}%)"
    return f"~same ({pct:+.1f}%)"


def print_single_table(metrics: dict[str, dict]) -> None:
    print("| Metric | Domain | Value | Unit |")
    print("|---|---|---:|---|")
    for mid in sorted(metrics.keys()):
        m = metrics[mid]
        print(f"| `{mid}` | {m['domain']} | {m['value']} | {m['unit']} |")


def print_compare_table(
    baseline: dict[str, dict], current: dict[str, dict], domain_filter: str | None
) -> None:
    print("| Metric | Domain | Before | After | Improvement |")
    print("|---|---|---:|---:|---|")
    keys = sorted(set(current.keys()))
    for mid in keys:
        cur = current[mid]
        if domain_filter and cur["domain"] != domain_filter:
            continue
        base = baseline.get(mid)
        if base is None:
            print(
                f"| `{mid}` | {cur['domain']} | — | {cur['value']} {cur['unit']} | new |"
            )
            continue
        delta = format_delta(float(base["value"]), float(cur["value"]), cur["unit"])
        print(
            f"| `{mid}` | {cur['domain']} | {base['value']} {base['unit']} | "
            f"{cur['value']} {cur['unit']} | {delta} |"
        )


def main() -> int:
    parser = argparse.ArgumentParser(description="Run QuizRadar performance benchmarks.")
    parser.add_argument("--write-baseline", type=Path, help="Write baseline JSON to path.")
    parser.add_argument("--compare", type=Path, help="Compare against baseline JSON path.")
    parser.add_argument(
        "--domain",
        choices=["db", "algorithms", "sync", "startup_platform", "ui"],
        help="Run only one benchmark domain.",
    )
    args = parser.parse_args()

    metrics = run_bench(args.domain)
    if not metrics:
        print("No PERF_METRIC lines emitted.", file=sys.stderr)
        return 1

    if args.write_baseline:
        args.write_baseline.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "capturedAtUtc": datetime.now(timezone.utc).isoformat(),
            "metrics": metrics,
        }
        args.write_baseline.write_text(
            json.dumps(payload, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )
        print(f"Wrote {len(metrics)} baseline metrics to {args.write_baseline}\n")
        print_single_table(metrics)
        return 0

    if args.compare:
        raw = json.loads(args.compare.read_text(encoding="utf-8"))
        baseline = raw.get("metrics", raw)
        print_compare_table(baseline, metrics, args.domain)
        return 0

    print_single_table(metrics)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
