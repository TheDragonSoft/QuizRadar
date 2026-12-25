#!/usr/bin/env python3
"""QuizRadar — Test Shard Integrity Gate (`QG-SHARDS`).

Ensures every `test/suites/**/*_suite.dart` file is imported and invoked by
exactly one `test/shard_*_test.dart` entrypoint, and prevents stray unsharded
`*_test.dart` files from silently reintroducing per-file Flutter compile tax.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TEST_DIR = ROOT / "test"
SUITES_DIR = TEST_DIR / "suites"

IMPORT_RE = re.compile(
    r"""import\s+['"](suites/[^'"]+_suite\.dart)['"]\s+as\s+([a-zA-Z_][a-zA-Z0-9_]*)\s*;"""
)
CALL_RE = re.compile(r"\b([a-zA-Z_][a-zA-Z0-9_]*)\.main\b")
BLOCK_COMMENT_RE = re.compile(r"/\*.*?\*/", re.DOTALL)
LINE_COMMENT_RE = re.compile(r"//[^\n]*")


def _strip_comments(source: str) -> str:
    return LINE_COMMENT_RE.sub("", BLOCK_COMMENT_RE.sub("", source))


def main() -> int:
    errors: list[str] = []

    suite_files = sorted(
        p.relative_to(TEST_DIR).as_posix()
        for p in SUITES_DIR.rglob("*_suite.dart")
    )
    if not suite_files:
        errors.append("No *_suite.dart files found under test/suites/.")

    all_test_files = sorted(
        p.relative_to(TEST_DIR).as_posix()
        for p in TEST_DIR.rglob("*_test.dart")
    )
    shard_files = [
        rel for rel in all_test_files if re.fullmatch(r"shard_[a-z0-9_]+_test\.dart", rel)
    ]
    stray_test_files = [rel for rel in all_test_files if rel not in shard_files]

    if not shard_files:
        errors.append("No test/shard_*_test.dart entrypoints found.")
    for stray in stray_test_files:
        errors.append(
            f"Unsharded test file `test/{stray}`: move to `test/suites/..._suite.dart` "
            "and register it in a `test/shard_*_test.dart` entrypoint."
        )

    registered: dict[str, list[str]] = {}
    for shard in shard_files:
        text = _strip_comments((TEST_DIR / shard).read_text(encoding="utf-8"))
        called_aliases = set(CALL_RE.findall(text))
        for suite_rel, alias in IMPORT_RE.findall(text):
            registered.setdefault(suite_rel, []).append(shard)
            if alias not in called_aliases:
                errors.append(
                    f"`test/{shard}` imports `{suite_rel}` as `{alias}` but never invokes `{alias}.main`."
                )

    suite_set = set(suite_files)
    reg_set = set(registered.keys())

    for missing in sorted(suite_set - reg_set):
        errors.append(f"Unregistered suite `test/{missing}`: import and invoke it in a shard.")
    for unknown in sorted(reg_set - suite_set):
        errors.append(f"Shard imports missing suite `test/{unknown}`.")
    for suite_rel, shards in sorted(registered.items()):
        if len(shards) > 1:
            errors.append(
                f"Duplicate suite registration for `test/{suite_rel}` in: {', '.join(shards)}."
            )

    if errors:
        for err in errors:
            print(f"FAIL: {err}", file=sys.stderr)
        return 1

    print(
        f"OK: {len(suite_files)} test suites registered cleanly across "
        f"{len(shard_files)} shard entrypoints."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
