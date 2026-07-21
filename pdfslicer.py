"""Copy selected zero-based inclusive page ranges to ``sliced.pdf``.

Usage: python3.14 pdfslicer.py INPUT.pdf info|START:STOP[:STEP][:BOOKMARK] [...]
Requires the ``pypdf`` package.
"""

from __future__ import annotations

import argparse
import sys
from dataclasses import dataclass
from pathlib import Path

from pypdf import PdfReader, PdfWriter


@dataclass(frozen=True)
class PageSlice:
    start: int
    stop: int
    step: int = 1
    bookmark: str | None = None


def parse_slice(value: str) -> PageSlice:
    """Parse the script's historical colon-separated slice format."""
    parts = value.split(":")
    try:
        if len(parts) == 2:
            return PageSlice(int(parts[0]), int(parts[1]))
        if len(parts) == 3:
            if parts[2].lstrip("-").isdigit():
                result = PageSlice(int(parts[0]), int(parts[1]), int(parts[2]))
            else:
                result = PageSlice(int(parts[0]), int(parts[1]), bookmark=parts[2])
        elif len(parts) == 4:
            result = PageSlice(int(parts[0]), int(parts[1]), int(parts[2]), parts[3] or None)
        else:
            raise ValueError
    except ValueError as exc:
        raise argparse.ArgumentTypeError(f"invalid slice format: {value}") from exc
    if result.step == 0:
        raise argparse.ArgumentTypeError("slice step must not be zero")
    return result


def slice_pdf(input_path: Path, slices: list[PageSlice], output: Path = Path("sliced.pdf")) -> int:
    """Write selected pages and return their count."""
    reader = PdfReader(input_path)
    writer = PdfWriter()
    page_count = 0
    for selection in slices:
        if selection.bookmark:
            print(f"Adding bookmark: {selection.bookmark}")
            writer.add_outline_item(selection.bookmark, page_count)
        end = selection.stop + (1 if selection.step > 0 else -1)
        for index in range(selection.start, end, selection.step):
            if not 0 <= index < len(reader.pages):
                print(f"Warning: skipping page index {index}", file=sys.stderr)
                continue
            writer.add_page(reader.pages[index])
            page_count += 1
    if page_count == 0:
        raise ValueError("the selected ranges contain no valid pages")
    with output.open("wb") as handle:
        writer.write(handle)
    return page_count


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Copy selected page ranges to sliced.pdf.")
    parser.add_argument("path", type=Path, help="input PDF path")
    parser.add_argument("sliceinfo", nargs="+", help="info or one or more slice specifications")
    args = parser.parse_args(argv)
    if not args.path.is_file():
        parser.error(f"file not found: {args.path}")
    try:
        reader = PdfReader(args.path)
        print(f"Total pages: {len(reader.pages)}")
        if args.sliceinfo == ["info"]:
            return 0
        slices = [parse_slice(value) for value in args.sliceinfo]
        count = slice_pdf(args.path, slices)
    except (OSError, ValueError, argparse.ArgumentTypeError) as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    print(f"Written page count: {count}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
