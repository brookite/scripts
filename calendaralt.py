"""Find years that use the same calendar as a target year.

Usage: python3.14 calendaralt.py [YEAR [START END]]
The default target is the current year and the default range is 1900..2100.
"""

from __future__ import annotations

import argparse
import calendar
import datetime as dt


def leap(year: int) -> bool:
    """Return whether *year* is a leap year."""
    return calendar.isleap(year)


def same_calendars(current: int, start: int, end: int) -> list[int]:
    """Return years in ``range(start, end)`` with the same calendar."""
    if start >= end:
        raise ValueError("START must be less than END")
    first_weekday = dt.date(current, 1, 1).weekday()
    return [
        year
        for year in range(start, end)
        if year != current
        and leap(year) == leap(current)
        and dt.date(year, 1, 1).weekday() == first_weekday
    ]


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Find years that use the same calendar.")
    parser.add_argument("year", type=int, nargs="?", default=dt.datetime.now().year)
    parser.add_argument("start", type=int, nargs="?", default=1900)
    parser.add_argument("end", type=int, nargs="?", default=2101)
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        matching = same_calendars(args.year, args.start, args.end)
    except ValueError as exc:
        parser.error(str(exc))
    if leap(args.year):
        print(f"{args.year} is a leap year")
    print("Same calendars:")
    print(*matching)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
