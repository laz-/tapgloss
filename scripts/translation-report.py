#!/usr/bin/env python3
"""Turns the SAVED lines of a test log into a summary of where the test
translations came from: Apple (recorded on a Mac), Argos Translate, or nowhere."""

import sys
from collections import defaultdict

NAMES = {"apple": "Apple, saved earlier", "argos": "Argos Translate stand-in", "none": "No translation"}

rows = defaultdict(dict)
with open(sys.argv[1], encoding="utf-8", errors="replace") as log:
    for line in log:
        if line.startswith("SAVED "):
            origin, where, text, answer = (part.strip() for part in line[6:].split("|", 3))
            rows[origin][where, text] = answer

print("## Where the test translations came from\n")
for origin, name in NAMES.items():
    print(f"- {name}: {len(rows[origin])}")
if rows["unused"]:
    print(f"- Saved but no longer on any test screen: {len(rows['unused'])}")
if rows["argos"] or rows["none"]:
    print("\nRun the sync-translations workflow to replace the stand-ins with Apple's translations.")
for origin in ("none", "argos", "apple", "unused"):
    if rows[origin]:
        print(f"\n<details><summary>{NAMES.get(origin, 'No longer used')}</summary>\n\n| Screen | Text | Translation |\n|---|---|---|")
        for (where, text), answer in sorted(rows[origin].items()):
            print(f"| {where} | {text} | {answer} |")
        print("\n</details>")
if rows["none"]:
    texts = len({text for _, text in rows["none"]})
    print(f"::warning::{texts} test texts have no translation, see the summary", file=sys.stderr)
