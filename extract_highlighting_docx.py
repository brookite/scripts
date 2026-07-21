"""Print highlighted text fragments from a Word document.

Usage: python3.14 extract_highlighting_docx.py DOCUMENT.docx
Requires the ``python-docx`` package.
"""

from __future__ import annotations

import argparse
import sys
from pathlib import Path

from docx import Document


def extract_highlighted_text(path: str | Path) -> list[str]:
    """Return non-empty highlighted runs from a DOCX file."""
    document = Document(path)
    return [
        text
        for paragraph in document.paragraphs
        for run in paragraph.runs
        if run.font.highlight_color is not None and (text := run.text.strip())
    ]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Print highlighted text from a DOCX file.")
    parser.add_argument("document", type=Path, help="input DOCX path")
    args = parser.parse_args(argv)
    if not args.document.is_file():
        parser.error(f"file not found: {args.document}")
    try:
        fragments = extract_highlighted_text(args.document)
    except (OSError, ValueError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    print(f"Highlighted fragments: {len(fragments)}\n")
    print(*fragments, sep="\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
