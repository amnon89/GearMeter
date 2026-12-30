# Globals that the test harness defines (or a stock client has) but WoW Forever lacks.
# A call to one passes every test and throws in game (#174: MouseIsOver). Each entry
# needs a guarded wrapper; the wrapper's own guarded use is allowed.
import re, sys
MISSING = ["MouseIsOver", "GetItemInfo"]
bad = []
for path in sys.argv[1:]:
    for n, line in enumerate(open(path, encoding="utf-8"), 1):
        code = line.split("--")[0]
        for g in MISSING:
            if re.search(r'(?<![\w.:])%s\s*\(' % g, code) and 'type(%s)' % g not in code and 'return %s(' % g not in code:
                bad.append(f"{path} line {n}: bare call to {g}, which WoW Forever does not have: {line.strip()}")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
