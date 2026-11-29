import pathlib
import sys

p = pathlib.Path(__file__).resolve().parent.parent / "docs" / "launcher-smoke.md"
text = p.read_text(encoding="utf-8")
if text.strip() != "launcher smoke ok":
    print("FAIL: unexpected content: %r" % text)
    sys.exit(1)
print("launcher smoke ok")
