#!/usr/bin/env python3
"""Reminder monitor: is the CURRENT quarter's rotating-category data present?

Cards like the Chase Freedom Flex and Discover it Cash Back rotate their 5%
bonus categories every calendar quarter. The app ships that schedule in
`Credit Card Benefit Tracker/RotatingCategories.swift`. This script checks
whether the live quarter is covered for each rotating card and, if not, writes
`monitor/_pending_issue.md` so the GitHub Action opens a reminder issue to add
it. It never edits the data itself — a human maps the announced categories to
the app's SpendingCategory set.
"""

import datetime
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SWIFT = ROOT / "Credit Card Benefit Tracker" / "RotatingCategories.swift"
PENDING = pathlib.Path(__file__).resolve().parent / "_pending_issue.md"

# cardID -> display name. Keep in sync with RotatingCategoryCatalog.schedule.
CARDS = {
    "chase_freedom_flex": "Chase Freedom Flex",
    "discover_it_cash_back": "Discover it Cash Back",
}


def current_quarter(d: datetime.date) -> tuple[int, int]:
    return d.year, (d.month - 1) // 3 + 1


def card_block(text: str, card_id: str) -> str | None:
    """Return the text of one card's schedule dictionary, or None if absent."""
    m = re.search(r'"' + re.escape(card_id) + r'"\s*:\s*\[(.*?)\n\s*\],', text, re.S)
    return m.group(1) if m else None


def main() -> int:
    if not SWIFT.exists():
        print(f"ERROR: {SWIFT} not found", file=sys.stderr)
        return 1

    today = datetime.date.today()
    year, quarter = current_quarter(today)
    text = SWIFT.read_text()
    key = f"QuarterKey(year: {year}, quarter: {quarter})"

    missing = []
    for card_id, name in CARDS.items():
        block = card_block(text, card_id)
        if block is None or key not in block:
            missing.append(name)

    if missing:
        body = [
            f"The rotating 5% category schedule is missing **Q{quarter} {year}** for:",
            "",
            *[f"- {name}" for name in missing],
            "",
            "Add this quarter's categories to "
            "`Credit Card Benefit Tracker/RotatingCategories.swift` "
            "(map each announced category to the app's `SpendingCategory`; omit "
            "any with no matching category, e.g. charity donations or wholesale "
            "clubs). Sources:",
            "",
            "- Chase Freedom: https://media.chase.com/news (quarterly announcements)",
            "- Discover it: https://www.discover.com/credit-cards/cash-back/calendar.html",
        ]
        PENDING.write_text("\n".join(body) + "\n")
        print(f"MISSING Q{quarter} {year}: {', '.join(missing)}")
    else:
        if PENDING.exists():
            PENDING.unlink()
        print(f"OK: Q{quarter} {year} covered for all rotating cards.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
