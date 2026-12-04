#!/usr/bin/env python3
"""Render cbom.csv into the Markdown view of the CBOM. Standard library only.

Usage:
  cbom_render.py cbom.csv                         # Markdown to stdout
  cbom_render.py cbom.csv --in-place cbom.md      # replace the marked region
  cbom_render.py cbom.csv --sort data-class --class-order "Credentials,Personal,Internal,Public"

cbom.csv is the source of truth. Its columns:
  Fix group, Layer, Location, Algorithm, Key size / mode, Usage, What this means,
  Data class, Client, Server, Conf., Auth., Control, Fix, Target / stopgap

The view has six columns: Algorithm | What this means (with *Data: class.*) |
Conf. | Auth. | Fix (control) | Evidence (the Location). Rows sit under one
"## <Fix group>" heading per group, each with an <a id> anchor.
--sort data-class groups rows under "## <Data class>" instead, most
sensitive class first (the order given by --class-order), then by risk,
with anchors prefixed "class-".

--in-place replaces the text between "<!-- NAME:begin -->" and
"<!-- NAME:end -->" in the given file, where NAME is --marker (default cbom).

Ratings get a marker: 🔴 CRITICAL or High, 🟠 CRITICAL – vendor-blocked,
🟡 stopgap, below target or Medium, 🟢 not at risk or Low.
"""

import argparse
import csv
import re
import sys

COLUMNS = [
    "Fix group", "Layer", "Location", "Algorithm", "Key size / mode", "Usage", "What this means",
    "Data class", "Client", "Server", "Conf.", "Auth.", "Control", "Fix", "Target / stopgap",
]
HEADER = ["Algorithm", "What this means", "Conf.", "Auth.", "Fix (control)", "Evidence"]
MARKERS = ["🔴", "🟠", "🟡", "🟢"]
EMPTY = {"", "—", "-", "n/a"}


def marker(rating):
    r = rating.lower()
    if "vendor-blocked" in r or "vendor blocked" in r:
        return "🟠"
    if r.startswith("critical") or r.startswith("high"):
        return "🔴"
    if "stopgap" in r or "below target" in r or r.startswith("medium"):
        return "🟡"
    if "not at risk" in r or r.startswith("low"):
        return "🟢"
    return ""


def rated(rating):
    rating = rating.strip()
    if not rating or rating[0] in "".join(MARKERS):
        return rating
    m = marker(rating)
    return f"{m} {rating}" if m else rating


def risk(row):
    """Sort key: the more severe of Conf. and Auth., 0 being the most severe."""
    ranks = [MARKERS.index(m) if m in MARKERS else len(MARKERS) for m in (marker(row["Conf."]), marker(row["Auth."]))]
    return min(ranks)


def cell(text):
    return text.strip().replace("|", "\\|").replace("\r", "").replace("\n", "<br>")


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-") or "group"


def row_line(r):
    meaning = r["What this means"].strip()
    if r["Data class"].strip():
        meaning = f"{meaning} *Data: {r['Data class'].strip()}.*".strip()
    fix = r["Fix"].strip()
    if r["Control"].strip() not in EMPTY:
        fix = f"{fix} ({r['Control'].strip()})"
    cells = [r["Algorithm"], meaning, rated(r["Conf."]), rated(r["Auth."]), fix, r["Location"]]
    return "| " + " | ".join(cell(c) for c in cells) + " |"


def render(rows, key, order=None, prefix=""):
    groups = {}
    for r in rows:
        groups.setdefault(r[key].strip() or "Ungrouped", []).append(r)
    names = list(groups)
    if order is not None:
        rank = {name: i for i, name in enumerate(order)}
        names.sort(key=lambda n: rank.get(n, len(rank)))
        for name in names:
            groups[name].sort(key=risk)
    out = []
    for name in names:
        out += [f'<a id="{prefix}{slug(name)}"></a>', "", f"## {name}", ""]
        out += ["| " + " | ".join(HEADER) + " |", "|" + "---|" * len(HEADER)]
        out += [row_line(r) for r in groups[name]]
        out.append("")
    return "\n".join(out)


def read_rows(path):
    with open(path, newline="", encoding="utf-8-sig") as f:
        reader = csv.DictReader(f)
        missing = [c for c in COLUMNS if c not in (reader.fieldnames or [])]
        if missing:
            sys.exit(f"cbom_render: {path} lacks columns: {', '.join(missing)}")
        return [{k: (v or "") for k, v in r.items()} for r in reader]


def replace_region(path, body, name):
    begin, end = f"<!-- {name}:begin -->", f"<!-- {name}:end -->"
    text = open(path, encoding="utf-8").read()
    i, j = text.find(begin), text.find(end)
    if i < 0 or j < i:
        sys.exit(f"cbom_render: {path} has no {begin} ... {end} region")
    text = text[: i + len(begin)] + "\n\n" + body.rstrip() + "\n\n" + text[j:]
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def main():
    p = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    p.add_argument("csv")
    p.add_argument("--in-place", metavar="CBOM_MD")
    p.add_argument("--marker", default="cbom")
    p.add_argument("--sort", choices=["fix-group", "data-class"], default="fix-group")
    p.add_argument("--class-order", default="", help="comma-separated data classes, most sensitive first")
    a = p.parse_args()
    rows = read_rows(a.csv)
    if a.sort == "data-class":
        order = [c.strip() for c in a.class_order.split(",") if c.strip()]
        body = render(rows, "Data class", order, prefix="class-")
    else:
        body = render(rows, "Fix group")
    if a.in_place:
        replace_region(a.in_place, body, a.marker)
    else:
        sys.stdout.write(body)


if __name__ == "__main__":
    main()
