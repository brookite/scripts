"""Calculate how long a video takes to watch at a selected playback speed.

Usage: python3.14 videotime_speed_calc.py [DURATION [SPEED]]
DURATION accepts SS, MM:SS, or HH:MM:SS. Missing values are prompted for.
"""

from __future__ import annotations

import argparse


def parse(value: str) -> tuple[int, ...]:
    """Parse a colon-separated duration."""
    parts = tuple(int(part) for part in value.split(":"))
    if not 1 <= len(parts) <= 3 or any(part < 0 for part in parts):
        raise ValueError("duration must be SS, MM:SS, or HH:MM:SS")
    if len(parts) > 1 and any(part >= 60 for part in parts[1:]):
        raise ValueError("minutes and seconds must be below 60")
    return parts


def seconds(time_tuple: tuple[int, ...]) -> int:
    """Convert a duration tuple to seconds."""
    return sum(value * 60**power for power, value in enumerate(reversed(time_tuple)))


def to_time(total_seconds: float) -> tuple[int, int, int]:
    """Convert seconds to an hours, minutes, seconds tuple."""
    rounded = int(total_seconds)
    hours, remainder = divmod(rounded, 3600)
    minutes, secs = divmod(remainder, 60)
    return hours, minutes, secs


def calc(time_string: str, speed: float) -> tuple[int, int, int]:
    """Return playback duration for *time_string* at *speed*."""
    if speed <= 0:
        raise ValueError("speed must be greater than zero")
    return to_time(seconds(parse(time_string)) / speed)


def format_time(value: tuple[int, int, int]) -> str:
    return f"{value[0]}:{value[1]:02d}:{value[2]:02d}"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Calculate playback duration at a selected speed.")
    parser.add_argument("duration", nargs="?", help="SS, MM:SS, or HH:MM:SS")
    parser.add_argument("speed", nargs="?", type=float, help="playback speed (default: 1)")
    args = parser.parse_args(argv)
    duration = args.duration or input("Video duration: ")
    speed = args.speed if args.speed is not None else (
        1.0 if args.duration else float(input("Playback speed: "))
    )
    try:
        result = calc(duration, speed)
    except ValueError as exc:
        parser.error(str(exc))
    print(f"Video duration: {duration}")
    print(f"Playback duration: {format_time(result)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
