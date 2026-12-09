#!/usr/bin/env python3
"""Puts the release article into a GitHub Release's notes.

Run by .github/workflows/release-article.yml once the article
(site/articles/<version>.{en,ru}.md, written by release_article.py) exists.
Reads the release's current notes and writes them back with the article in
place of the generated change list:

    <!-- glaze-notes:start -->
    <!-- glaze-notes:en -->   English article   <!-- /glaze-notes:en -->
    <!-- glaze-notes:ru       Russian article   /glaze-notes:ru -->
    link to the article on the site
    <!-- glaze-notes:end -->
    ## Android / ## Windows — which file to download, kept as they were

GitHub has no reader language, so the page shows English only: every other
language sits inside an HTML comment, which GitHub does not render. The
app's update sheet reads both kinds of block and shows only the one for its
interface language (UpdateCheckService.releaseArticle); change both
together.

Idempotent: a block from an earlier run is replaced, not added to. On the
first run everything before the first download section goes — the commit
list build-release.yml wrote, or its "Release vX" placeholder.

Standard library only.

Usage:
  release_notes_body.py --version 26.12.4 --body body.md \\
      --en site/articles/26.12.4.en.md --ru site/articles/26.12.4.ru.md \\
      --out notes.md
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

SITE_URL = "https://hydall.github.io/Glaze"
START = "<!-- glaze-notes:start -->"
END = "<!-- glaze-notes:end -->"
DOWNLOADS = re.compile(r"^## (Android|Windows|Linux|iOS|macOS)\b", re.MULTILINE)


def downloads_part(body: str) -> str:
    """What of the current notes stays: the download sections."""
    body = body.replace("\r\n", "\n")
    start, end = body.find(START), body.find(END)
    if start != -1 and end > start:
        return (body[:start] + body[end + len(END):]).strip()
    match = DOWNLOADS.search(body)
    return body[match.start():].strip() if match else ""


def lang_block(lang: str, text: str) -> str:
    """Shown on the release page."""
    return f"<!-- glaze-notes:{lang} -->\n{text.strip()}\n<!-- /glaze-notes:{lang} -->"


def hidden_lang_block(lang: str, text: str) -> str:
    """Inside a comment: only the app sees it. A `-->` in the text would end
    the comment early, so it is escaped; the app turns it back."""
    text = text.strip().replace("-->", "--&gt;")
    return f"<!-- glaze-notes:{lang}\n{text}\n/glaze-notes:{lang} -->"


def build(version: str, body: str, en: str, ru: str) -> str:
    article = "\n\n".join([
        START,
        lang_block("en", en),
        hidden_lang_block("ru", ru),
        f"Full article: {SITE_URL}/articles/{version}/",
        END,
    ])
    rest = downloads_part(body)
    return f"{article}\n\n{rest}\n" if rest else f"{article}\n"


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--body", required=True, type=Path)
    ap.add_argument("--en", required=True, type=Path)
    ap.add_argument("--ru", required=True, type=Path)
    ap.add_argument("--out", required=True, type=Path)
    args = ap.parse_args()

    en = args.en.read_text(encoding="utf-8")
    ru = args.ru.read_text(encoding="utf-8")
    if not en.strip() or not ru.strip():
        print("The article is empty; the release notes are left as they are.", file=sys.stderr)
        return 1
    body = args.body.read_text(encoding="utf-8") if args.body.exists() else ""
    args.out.write_text(build(args.version, body, en, ru), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
