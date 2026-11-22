@CLAUDE.md

## Windows (the PC)

Run Python with this exact interpreter path, e.g.:

    C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe tests/run_all.py

Not `python3`, `python`, or `py`:

- `python3` / `python` resolve to Python 3.15, which has no `lupa` wheel, or to
  the Microsoft Store stub.
- The `py` launcher isn't on the PATH of OpenCode's shell.

Python 3.12 at that path has `lupa` installed. The permission allow rules in
`opencode.json` match this exact command text, so use it verbatim.
