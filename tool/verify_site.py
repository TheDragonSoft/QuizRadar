#!/usr/bin/env python3
"""Static site validator for QuizRadar v7.0 (`site/`, `QG-SITE`).

Pure Python 3 stdlib. Audits every HTML, CSS, and JS file under `site/` for:
- Relative link & local asset resolution (zero broken paths, zero root-relative `/...`)
- Zero third-party CDNs, analytics, service workers, or PWA manifests
- Strict CSP (`default-src 'self'`, zero unsafe-inline/eval), referrer=no-referrer, rel="noopener noreferrer"
- Zero inline <script>, <style>, style="", on* handlers, or unsafe JS sinks
- UX/A11y baseline: skip-link, <main id="main">, and <img> alt/width/height
- Strict isolation from Flutter `pubspec.yaml`
"""

from __future__ import annotations

import re
import sys
from html.parser import HTMLParser
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SITE = ROOT / "site"

EXPECTED_PAGES = {
    "index.html",
    "download/index.html",
    "docs/index.html",
    "docs/moodle-setup.html",
    "docs/gmail-and-ics.html",
    "docs/timetable-ocr.html",
    "docs/privacy-honesty.html",
    "docs/troubleshooting.html",
    "changelog/index.html",
}


class PageAuditor(HTMLParser):
    def __init__(self, page: Path) -> None:
        super().__init__()
        self.page = page
        self.errors: list[str] = []
        self.has_csp = False
        self.has_referrer = False
        self.has_main = False
        self.has_skip = False
        self.in_script = False

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        attr = dict(attrs)
        rel_page = self.page.relative_to(ROOT)

        if tag == "style":
            self.errors.append(f"{rel_page}: inline <style> tag forbidden by strict CSP")
        if "style" in attr:
            self.errors.append(f"{rel_page}: inline style attribute forbidden by strict CSP")
        for key in attr:
            if key.lower().startswith("on"):
                self.errors.append(f"{rel_page}: inline event handler '{key}' forbidden by strict CSP")

        if tag == "meta":
            he = (attr.get("http-equiv") or "").lower()
            name = (attr.get("name") or "").lower()
            content = attr.get("content") or ""
            if he == "content-security-policy":
                if "unsafe-inline" in content or "unsafe-eval" in content:
                    self.errors.append(f"{rel_page}: CSP must not allow unsafe-inline or unsafe-eval")
                elif "default-src 'self'" in content:
                    self.has_csp = True
            if name == "referrer" and content == "no-referrer":
                self.has_referrer = True

        if tag == "main" and attr.get("id") == "main":
            self.has_main = True

        if tag == "a":
            href = attr.get("href") or ""
            if href == "#main" and "skip-link" in (attr.get("class") or ""):
                self.has_skip = True
            if attr.get("target") == "_blank":
                rel_tokens = set((attr.get("rel") or "").split())
                if not {"noopener", "noreferrer"}.issubset(rel_tokens):
                    self.errors.append(f"{rel_page}: target=_blank missing rel='noopener noreferrer' on {href}")
            self._check_url(href, "href")

        if tag == "link":
            href = attr.get("href") or ""
            if (attr.get("rel") or "").lower() == "manifest":
                self.errors.append(f"{rel_page}: PWA web manifest forbidden")
            if (attr.get("rel") or "").lower() != "canonical":
                self._check_url(href, "href")

        if tag == "script":
            self.in_script = True
            src = attr.get("src")
            if not src:
                self.errors.append(f"{rel_page}: inline <script> forbidden by strict CSP")
            else:
                self._check_url(src, "src")

        if tag == "img":
            src = attr.get("src") or ""
            self._check_url(src, "src")
            if "alt" not in attr:
                self.errors.append(f"{rel_page}: <img> missing alt attribute ({src})")
            if not attr.get("width") or not attr.get("height"):
                self.errors.append(f"{rel_page}: <img> missing explicit width/height ({src})")

    def handle_endtag(self, tag: str) -> None:
        if tag == "script":
            self.in_script = False

    def handle_data(self, data: str) -> None:
        if self.in_script and data.strip():
            self.errors.append(f"{self.page.relative_to(ROOT)}: inline script body forbidden")

    def _check_url(self, raw: str, kind: str) -> None:
        if not raw or raw.startswith("#") or raw.startswith("mailto:"):
            return
        rel_page = self.page.relative_to(ROOT)
        if raw.startswith("//"):
            self.errors.append(f"{rel_page}: protocol-relative URL forbidden ({raw})")
            return
        if raw.startswith("/"):
            self.errors.append(f"{rel_page}: root-relative URL breaks GitHub Pages subpath ({raw})")
            return
        if raw.startswith("http://") or raw.startswith("https://"):
            if kind == "src" or raw.endswith(".css") or raw.endswith(".js"):
                self.errors.append(f"{rel_page}: third-party CDN asset forbidden ({raw})")
            return
        clean = raw.split("#", 1)[0].split("?", 1)[0]
        target = (self.page.parent / clean).resolve()
        if not target.exists():
            self.errors.append(f"{rel_page}: broken relative path {raw}")


def main() -> int:
    errors: list[str] = []
    discovered = {str(p.relative_to(SITE)).replace("\\", "/") for p in SITE.rglob("*.html")}
    for missing in sorted(EXPECTED_PAGES - discovered):
        errors.append(f"Missing expected page: site/{missing}")

    for rel in sorted(discovered):
        p = SITE / rel
        auditor = PageAuditor(p)
        auditor.feed(p.read_text(encoding="utf-8"))
        errors.extend(auditor.errors)
        if not auditor.has_csp:
            errors.append(f"site/{rel}: missing strict Content-Security-Policy meta tag")
        if not auditor.has_referrer:
            errors.append(f"site/{rel}: missing referrer=no-referrer meta tag")
        if not auditor.has_main:
            errors.append(f"site/{rel}: missing <main id=\"main\"> landmark")
        if not auditor.has_skip:
            errors.append(f"site/{rel}: missing skip-to-main-content link")

    for js in SITE.rglob("*.js"):
        body = js.read_text(encoding="utf-8")
        for bad in ("innerHTML", "outerHTML", "insertAdjacentHTML", "document.write", "eval(", "serviceWorker"):
            if bad in body:
                errors.append(f"{js.relative_to(ROOT)}: forbidden sink or SW API '{bad}'")

    for css in SITE.rglob("*.css"):
        body = css.read_text(encoding="utf-8")
        if re.search(r"@import\s+['\"]?https?://", body, re.IGNORECASE):
            errors.append(f"{css.relative_to(ROOT)}: remote CSS @import forbidden")
        for m in re.finditer(r"url\(\s*['\"]?([^)'\"]+)['\"]?\s*\)", body):
            ref = m.group(1).strip()
            if ref.startswith("http://") or ref.startswith("https://") or ref.startswith("//"):
                errors.append(f"{css.relative_to(ROOT)}: remote CSS url() forbidden ({ref})")
            elif not ref.startswith("data:"):
                target = (css.parent / ref.split("#", 1)[0].split("?", 1)[0]).resolve()
                if not target.exists():
                    errors.append(f"{css.relative_to(ROOT)}: broken local CSS url({ref})")

    for forbidden in ("manifest.webmanifest", "manifest.json", "sw.js", "service-worker.js"):
        if list(SITE.rglob(forbidden)):
            errors.append(f"Forbidden PWA artifact found under site/: {forbidden}")

    pubspec = (ROOT / "pubspec.yaml").read_text(encoding="utf-8")
    if "site/" in pubspec:
        errors.append("pubspec.yaml must not bundle site/")

    if errors:
        print("Site verification FAILED:")
        for e in errors:
            print(f"  - {e}")
        return 1

    print(f"OK: Verified all {len(discovered)} static pages, assets, CSS urls, CSP, a11y baseline, and Flutter isolation.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
