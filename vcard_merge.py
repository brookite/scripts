"""Merge all vCard files in a directory.

Usage: python3.14 vcard_merge.py INPUT_DIR [-o OUTPUT.vcf]
The default output is ``out.vcf``. Requires the ``pyvcard`` package.
"""

from __future__ import annotations

import argparse
import sys
from collections.abc import Iterable
from pathlib import Path

import pyvcard


def merge(root: str | Path, files: Iterable[str], output: str | Path = "out.vcf") -> int:
    """Merge named VCF files under *root* and return the number processed."""
    root_path = Path(root).resolve()
    cards = pyvcard.vCardSet()
    processed = 0
    for name in files:
        path = root_path / name
        if path.suffix.lower() != ".vcf" or not path.is_file():
            continue
        try:
            cards.update(pyvcard.openfile(str(path), encoding="utf-8").vcards())
            processed += 1
        except (OSError, ValueError) as exc:
            print(f"Warning: could not read {path}: {exc}", file=sys.stderr)
    Path(output).write_text(cards.repr_vcard(), encoding="utf-8")
    return processed


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Merge all vCard files in a directory.")
    parser.add_argument("input_dir", type=Path, help="directory containing vCards")
    parser.add_argument("-o", "--output", type=Path, default=Path("out.vcf"))
    args = parser.parse_args(argv)
    if not args.input_dir.is_dir():
        parser.error(f"directory not found: {args.input_dir}")
    try:
        count = merge(args.input_dir, (path.name for path in args.input_dir.iterdir()), args.output)
    except OSError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    if count == 0:
        print("Error: no readable .vcf files found", file=sys.stderr)
        return 1
    print(f"Merged {count} files into {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
