# The Agility/Intellect-per-1%-crit figures now live in two places: the CRIT_PER table
# (used to derive crit from an equipment set) and the divisors inside each profile's own
# weight function (used to score items). They must agree. Forever uses the vanilla
# figures, so Hunter is 53 and not the 33 that every post-TBC table prints -- exactly the
# kind of value a future patch pass could "correct" in one place and not the other.
import re, sys
src = "\n".join(open(p, encoding="utf-8").read() for p in sys.argv[1:])  # CRIT_PER and the profiles

tbl = re.search(r'local CRIT_PER = \{(.*?)\n\}', src, re.S).group(1)
allowed = set()
for m in re.finditer(r'(agi|int)\s*=\s*([\d.]+)', tbl):
    allowed.add(float(m.group(2)))
print("CRIT_PER values:", sorted(allowed))

used, bad = set(), []
for n, line in enumerate(src.split('\n'), 1):
    if line.strip().startswith('--'):
        continue
    for m in re.finditer(r'(?:critPct|spellCrit|meleeCrit|critp)\s*/\s*([\d.]+)', line):
        v = float(m.group(1))
        used.add(v)
        if v not in allowed:
            bad.append((n, v, line.strip()[:70]))

print("divisors used in profile weights:", sorted(used))
if 33.0 in used:
    bad.append((0, 33.0, "Hunter 2.0-era value 33 found; Forever uses the vanilla 53"))
for n, v, t in bad:
    print(f"  MISMATCH line {n}: /{v} is not in CRIT_PER -> {t}")
print("ok" if not bad else "FAIL")
sys.exit(1 if bad else 0)
