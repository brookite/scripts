"""Calculate body mass index and related weight/height reports.

Usage:
    python3.14 bmi_calc.py bmi 75 180
    python3.14 bmi_calc.py height 180
    python3.14 bmi_calc.py weight 75

The functions in this module can also be imported by other Python programs.
"""

from __future__ import annotations

import argparse
import enum


class BMIClass(enum.IntEnum):
    """BMI categories ordered from lowest to highest."""

    VERY_UNDERWEIGHT = 1
    UNDERWEIGHT = 2
    NORMAL = 3
    OVERWEIGHT = 4
    OBESE_1 = 5
    OBESE_2 = 6
    OBESE_3 = 7


def _positive_number(value: str) -> float:
    number = float(value)
    if number <= 0:
        raise argparse.ArgumentTypeError("value must be greater than zero")
    return number


def bmi(kg: float, cm: float) -> float:
    """Return BMI for a weight in kilograms and height in centimetres."""
    if kg <= 0 or cm <= 0:
        raise ValueError("weight and height must be greater than zero")
    metres = cm / 100
    return kg / metres**2


def classify(value: float) -> BMIClass:
    """Classify a BMI value."""
    if value < 16:
        return BMIClass.VERY_UNDERWEIGHT
    if value < 18.5:
        return BMIClass.UNDERWEIGHT
    if value < 25:
        return BMIClass.NORMAL
    if value < 30:
        return BMIClass.OVERWEIGHT
    if value < 35:
        return BMIClass.OBESE_1
    if value < 40:
        return BMIClass.OBESE_2
    return BMIClass.OBESE_3


def get_info_by_height(height_cm: float) -> tuple[int, float, int, int]:
    """Return healthy-weight bounds, midpoint, and obesity threshold."""
    if height_cm <= 0:
        raise ValueError("height must be greater than zero")
    healthy = [kg for kg in range(30, 150) if classify(bmi(kg, height_cm)) is BMIClass.NORMAL]
    obese = [kg for kg in range(30, 150) if classify(bmi(kg, height_cm)) is BMIClass.OBESE_1]
    if not healthy or not obese:
        raise ValueError("height is outside the supported report range")
    minimum, maximum = min(healthy), max(healthy)
    return minimum, (minimum + maximum) / 2, maximum, min(obese)


def get_info_by_weight(weight_kg: float) -> list[tuple[BMIClass, int]]:
    """Return category transitions for heights from 60 through 229 cm."""
    if weight_kg <= 0:
        raise ValueError("weight must be greater than zero")
    transitions: list[tuple[BMIClass, int]] = []
    previous = classify(bmi(weight_kg, 60))
    for height in range(61, 230):
        current = classify(bmi(weight_kg, height))
        if previous != current:
            transitions.append((current, height))
        previous = current
    return transitions


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Calculate body mass index and related reports.")
    commands = parser.add_subparsers(dest="command", required=True)

    bmi_parser = commands.add_parser("bmi", help="calculate BMI and its category")
    bmi_parser.add_argument("kg", type=_positive_number, help="weight in kilograms")
    bmi_parser.add_argument("cm", type=_positive_number, help="height in centimetres")

    height_parser = commands.add_parser("height", help="show a weight report for a height")
    height_parser.add_argument("cm", type=_positive_number, help="height in centimetres")

    weight_parser = commands.add_parser("weight", help="show category transitions for a weight")
    weight_parser.add_argument("kg", type=_positive_number, help="weight in kilograms")
    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if args.command == "bmi":
            value = bmi(args.kg, args.cm)
            print(f"BMI: {value:.2f}")
            print(f"Category: {classify(value).name.replace('_', ' ').title()}")
        elif args.command == "height":
            minimum, average, maximum, obese = get_info_by_height(args.cm)
            print(f"Minimum healthy weight: {minimum} kg")
            print(f"Average healthy weight: {average:.1f} kg")
            print(f"Maximum healthy weight: {maximum} kg")
            print(f"Obesity starts at: {obese} kg")
        else:
            for category, height in get_info_by_weight(args.kg):
                name = category.name.replace("_", " ").title()
                print(f"{height} cm: {name}")
    except ValueError as exc:
        build_parser().error(str(exc))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
