#!/usr/bin/env python3
"""Line map of GearMeter.lua: where each top-level definition starts and ends.

    python tools/map.py            all entries
    python tools/map.py Cal Pair   only entries whose name contains one of the words

Read the map, then read only the line range you need. It is generated from the
source each time, so it can't go stale.

An entry is a top-level `local function`, `function`, `local NAME = {`, `do` block
(named by its comment), or a table-qualified function at any indent
(`function Cal.Track(`, `Cal.X = function(`). Its range runs to the line before
the next entry.
"""
import os
import re
import sys

SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "GearMeter.lua")

PATTERNS = [
    (re.compile(r"^local function ([\w.:]+)"), "fn"),
    (re.compile(r"^function ([\w.:]+)"), "fn"),
    (re.compile(r"^\s*function ([A-Z]\w*[.:][\w.:]+)"), "fn"),
    (re.compile(r"^\s*([A-Z]\w*\.[\w.]+)\s*=\s*function"), "fn"),
    (re.compile(r"^  (?:local )?function (\w+)\("), "fn"),  # defined one level inside a do block
    (re.compile(r"^local ([\w, ]+?)\s*=\s*\{"), "tbl"),
    (re.compile(r"^do\b\s*(?:--\s*(.*))?"), "do"),
]


def entries(lines):
    out = []
    for i, line in enumerate(lines, 1):
        for rx, kind in PATTERNS:
            m = rx.match(line)
            if m:
                name = (m.group(1) or "").strip() if kind == "do" else m.group(1).strip()
                if kind == "do":
                    scoped = re.search(r"only (\w+) reads", name)
                    name = "do: " + (scoped.group(1) + " scope" if scoped else name[:60] or "(no comment)")
                out.append([i, None, kind, name])
                break
    for a, b in zip(out, out[1:]):
        a[1] = b[0] - 1
    if out:
        out[-1][1] = len(lines)
    return out


def main(words):
    with open(SRC, encoding="utf-8") as f:
        lines = f.read().splitlines()
    for start, end, kind, name in entries(lines):
        if words and not any(w.lower() in name.lower() for w in words):
            continue
        print(f"{start:5}-{end:<5} {kind:3} {name}")


if __name__ == "__main__":
    main(sys.argv[1:])
