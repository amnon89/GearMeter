"""tools/map.py must keep finding the definitions agents navigate by, with ranges that
contain them. If the source layout changes so an entry is missed, this fails."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import map as gmap  # noqa: E402

with open(gmap.SRC, encoding="utf-8") as f:
    lines = f.read().splitlines()
found = {name: (s, e) for s, e, _, name in gmap.entries(lines)}

fails = []
for name in ["InitDB", "ParseItem", "LinkAt", "PROFILES", "Cal", "do: ParseItem scope"]:
    if name not in found:
        fails.append(f"map.py lost {name}")
        continue
    s, e = found[name]
    if not (1 <= s <= e <= len(lines)):
        fails.append(f"{name}: bad range {s}-{e}")
    elif not name.startswith("do:") and name.split(".")[-1] not in lines[s - 1]:
        fails.append(f"{name}: line {s} does not define it")

if fails:
    print("\n".join(fails))
    sys.exit(1)
