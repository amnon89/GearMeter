@CLAUDE.md

## Windows (the PC)

Run the tests with `py -3.12 tests/run_all.py`, not `python3`. On the PC,
`python3` resolves to Python 3.15, which has no `lupa` wheel; Python 3.12 has
`lupa` installed.
