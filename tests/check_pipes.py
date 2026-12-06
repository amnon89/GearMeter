#!/usr/bin/env python3
"""In WoW text, '|' starts an escape (|c colour, |r reset, |h link, |t, |n).
A literal pipe in an option list must be doubled or the game eats the next
few characters: "/gm profile ...|combat|beastmastery" lost its own text."""
import re, sys
bad = []
for path in sys.argv[1:]:
    for n, line in enumerate(open(path, encoding="utf-8"), 1):
        # ignore Lua comments (a -- that is not inside a string)
        q, cut = 0, len(line)
        i = 0
        while i < len(line) - 1:
            ch = line[i]
            if ch == '"' and (i == 0 or line[i-1] != '\\'):
                q ^= 1
            elif ch == '-' and line[i+1] == '-' and not q:
                cut = i
                break
            i += 1
        line = line[:cut]
        for m in re.finditer(r'(?<![|\\])\|([A-Za-z][A-Za-z0-9]+)', line):
            tok = m.group(1)
            if re.match(r'^c[0-9a-fA-F]{8}', tok):      # |cffRRGGBB colour code
                continue
            if tok[0] in 'rhHtTnA' and len(tok) == 1:   # bare terminator
                continue
            # a real escape is followed by a non-letter; an option list is not
            if tok[0] in 'rhHtTnA' and not tok[1:].isalpha():
                continue
            s, e = max(0, m.start() - 45), m.end() + 10
            bad.append((path, n, tok, line[s:e].strip()))
for path, n, tok, ctx in bad:
    print(f"{path} line {n}: |{tok}   ...{ctx}")
print(f"{len(bad)} unescaped pipe(s)")
sys.exit(1 if bad else 0)
