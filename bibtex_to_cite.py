#!/usr/bin/env python3
"""Format BibTeX records as a CSL bibliography with citeproc-py.

Usage:
    python3.14 bibtex_to_cite.py REFERENCES.bib STYLE.csl [--id IDENTIFIER]

Install the dependency first:
    python3.14 -m pip install citeproc-py
"""

from __future__ import annotations

import argparse
import sys
from collections.abc import Iterable
from importlib import import_module
from pathlib import Path
from types import ModuleType
from typing import Protocol


class BibliographySource(Protocol):
    """The subset of a citeproc bibliography source used by this script."""

    def keys(self) -> Iterable[str]: ...

    def __contains__(self, key: object) -> bool: ...


class CitationFactory(Protocol):
    """Construct a citeproc citation."""

    def __call__(self, cites: list[object]) -> object: ...


class CitationItemFactory(Protocol):
    """Construct a citeproc citation item."""

    def __call__(self, key: str) -> object: ...


class BibliographyFactory(Protocol):
    """Construct a citeproc bibliography."""

    def __call__(self, style: object, source: BibliographySource, formatter: object) -> Bibliography: ...


class StyleFactory(Protocol):
    """Construct a CSL style."""

    def __call__(self, filename: str, locale: str | None = None, validate: bool = True) -> object: ...


class BibTeXFactory(Protocol):
    """Construct a citeproc source from a BibTeX file."""

    def __call__(self, filename: str, encoding: str = "ascii") -> BibliographySource: ...


class Formatter(Protocol):
    """Expose citeproc's plain-text formatter."""

    plain: object


class Bibliography(Protocol):
    """The bibliography operations used to render entries."""

    def register(self, citation: object) -> None: ...

    def bibliography(self) -> Iterable[object]: ...


def parse_arguments(argv: list[str] | None = None) -> argparse.Namespace:
    """Parse command-line arguments."""
    parser = argparse.ArgumentParser(
        description="Format BibTeX records as a bibliography using a CSL style."
    )
    parser.add_argument("bibtex_file", type=Path, metavar="REFERENCES.bib", help="input BibTeX file")
    parser.add_argument("csl_file", type=Path, metavar="STYLE.csl", help="CSL style file")
    parser.add_argument(
        "-i",
        "--id",
        dest="record_id",
        metavar="IDENTIFIER",
        help="format only the BibTeX entry with this identifier",
    )
    return parser.parse_args(argv)


def load_citeproc() -> tuple[
    CitationFactory,
    CitationItemFactory,
    BibliographyFactory,
    StyleFactory,
    Formatter,
    BibTeXFactory,
]:
    """Import citeproc-py lazily and explain how to install it when absent."""
    try:
        citeproc_module: ModuleType = import_module("citeproc")
        bibtex_module: ModuleType = import_module("citeproc.source.bibtex")
    except ImportError as error:
        message = "citeproc-py is required. Install it with: python3 -m pip install citeproc-py"
        raise RuntimeError(message) from error
    return (
        citeproc_module.Citation,
        citeproc_module.CitationItem,
        citeproc_module.CitationStylesBibliography,
        citeproc_module.CitationStylesStyle,
        citeproc_module.formatter,
        bibtex_module.BibTeX,
    )


def format_bibliography(bibtex_file: Path, csl_file: Path, record_id: str | None) -> list[str]:
    """Return CSL-formatted bibliography entries, optionally for one BibTeX key."""
    (
        citation_class,
        citation_item_class,
        bibliography_class,
        style_class,
        formatter_module,
        bibtex_class,
    ) = load_citeproc()

    source = bibtex_class(str(bibtex_file), encoding="utf-8")
    selected_id = record_id.lower() if record_id is not None else None
    record_ids = [selected_id] if selected_id is not None else list(source.keys())
    if selected_id is not None and selected_id not in source:
        raise ValueError(f"BibTeX entry not found: {record_id}")
    if not record_ids:
        return []

    style = style_class(str(csl_file), validate=False)
    bibliography = bibliography_class(style, source, formatter_module.plain)
    bibliography.register(citation_class([citation_item_class(identifier) for identifier in record_ids]))
    return [str(entry) for entry in bibliography.bibliography()]


def main(argv: list[str] | None = None) -> int:
    """Run the command-line interface."""
    args = parse_arguments(argv)
    for path in (args.bibtex_file, args.csl_file):
        if not path.is_file():
            print(f"File not found: {path}", file=sys.stderr)
            return 2

    try:
        entries = format_bibliography(args.bibtex_file, args.csl_file, args.record_id)
    except (OSError, RuntimeError, ValueError) as error:
        print(f"Error: {error}", file=sys.stderr)
        return 1

    print("\n".join(entries))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
