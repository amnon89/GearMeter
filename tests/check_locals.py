# Lua caps a chunk's main function at 200 locals. The addon has hit that ceiling
# before; this reports the headroom so it is noticed in the suite, not in game.
import re, sys
# Each file is its own chunk with its own ceiling (GearMeter.lua and every Profiles/*.lua).
import os
worst = 0
for path in sys.argv[1:]:
    n = 0
    for line in open(path, encoding="utf-8"):
        m = re.match(r'^local\s+(?:function\s+(\w+)|([\w\s,]+?)\s*(?:=|$))', line)
        if m:
            n += 1 if m.group(1) else len([x for x in m.group(2).split(',') if x.strip()])
    print(f"{os.path.basename(path)}: top-level locals {n}/200 ({200-n} free)")
    worst = max(worst, n)
if worst > 190:
    print("WARNING: close to the limit. Group related helpers behind one name, as"
          " Cal, Sets and Doll do, instead of adding another top-level local.")
    sys.exit(1)
