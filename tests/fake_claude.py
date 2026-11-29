#!/usr/bin/env python3
"""Stand-in for `claude -p --output-format stream-json --verbose` in worker tests.
Mode comes from env GM_FAKE_MODE: write | blocked | approve | changes | slow | sleep | grandchild |
ratelimit | noresult | garbage. argv, cwd, GM_CARD_RUN and the prompt (read from
stdin) are recorded as JSON in the file named by GM_FAKE_ARGV. GM_FAKE_COUNT
(optional) gets one line appended per run; GM_FAKE_PIDFILE gets the grandchild's
pid in mode `grandchild`."""
import json
import os
import sys
import time

prompt = sys.stdin.buffer.read().decode("utf-8")
mode = os.environ.get("GM_FAKE_MODE", "write")
rec = os.environ.get("GM_FAKE_ARGV")
if rec:
    with open(rec, "w") as f:
        json.dump({"argv": sys.argv[1:], "cwd": os.getcwd(), "gm_card_run": os.environ.get("GM_CARD_RUN"),
                   "prompt": prompt}, f)
count = os.environ.get("GM_FAKE_COUNT")
if count:
    with open(count, "a") as f:
        f.write("run\n")


def emit(**ev):
    print(json.dumps(ev), flush=True)


def init():
    emit(type="system", subtype="init", session_id="s1", tools=[])


def tool(name, inp, out=5):
    emit(type="assistant", message={"role": "assistant", "usage": {
        "input_tokens": 10, "cache_creation_input_tokens": 100, "output_tokens": out},
        "content": [{"type": "text", "text": "working"}, {"type": "tool_use", "id": "t1", "name": name, "input": inp}]})
    time.sleep(0.15)
    emit(type="user", message={"role": "user", "content": [{"type": "tool_result", "tool_use_id": "t1", "content": "ok"}]})


def result(**kw):
    d = {"type": "result", "subtype": "success", "is_error": False, "num_turns": 2, "total_cost_usd": 0.01,
         "usage": {"input_tokens": 10, "output_tokens": 5}}
    d.update(kw)
    emit(**d)


if mode == "write":
    init()
    tool("Write", {"file_path": "hello.txt", "content": "hello\n"})
    with open("hello.txt", "w") as f:
        f.write("hello\n")
    result(result="did it\nRESULT: DONE built hello.txt")
elif mode == "blocked":
    init()
    result(result="RESULT: BLOCKED which file?")
elif mode == "approve":
    init()
    result(result="looks fine\nRESULT: APPROVE")
elif mode == "changes":
    init()
    result(result="RESULT: CHANGES fix the typo")
elif mode == "slow":
    init()
    for i in range(4):
        tool("Read", {"file_path": "f%d.txt" % i})
        time.sleep(0.15)
    result(result="RESULT: BLOCKED slow done")
elif mode == "sleep":
    init()
    tool("Bash", {"command": "sleep 3600"})
    time.sleep(3600)
elif mode == "grandchild":
    import subprocess
    gc = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(3600)"])
    with open(os.environ["GM_FAKE_PIDFILE"], "w") as f:
        f.write(str(gc.pid))
    init()
    time.sleep(3600)
elif mode == "ratelimit":
    init()
    result(is_error=True, api_error_status=429, result="You've hit your limit")
    sys.exit(1)
elif mode == "noresult":
    init()
    tool("Read", {"file_path": "x"})
elif mode == "garbage":
    print("<<not json>>")
