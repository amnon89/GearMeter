#!/usr/bin/env python3
"""Discord #bug-reports forum posts -> GitHub issues (`bug`, `inbox`), run by discord-bugs.yml.

Each forum thread without an issue yet becomes one issue (dedupe: the hidden marker
`<!-- discord-thread:<id> -->` in the issue body), then the bot replies in the thread with the
issue link. Untrusted Discord text only ever goes into the issue body file / the JSON of an API
request, never into a command line.

`--delete-closed` (run on `issues: closed`): deletes the thread named by the marker in env
ISSUE_BODY.

Needs env DISCORD_BOT_TOKEN, DISCORD_BUG_CHANNEL (forum channel id), and `gh` (GH_TOKEN, GH_REPO).
Missing token or channel: prints a note and exits 0. Pure logic is unit-tested in
tests/test_discord_bugs.py with fake Discord / GitHub callables.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

API = "https://discord.com/api/v10"
MARK = "<!-- discord-thread:%s -->"
MARK_RE = re.compile(r"<!-- discord-thread:(\d+) -->")


def discord_api(token):
    """Returns call(method, path, body=None) -> parsed JSON for the Discord REST API."""
    def call(method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        for attempt in range(3):
            req = urllib.request.Request(API + path, data=data, method=method, headers={
                "Authorization": "Bot " + token,
                "Content-Type": "application/json",
                "User-Agent": "DiscordBot (https://github.com/amnon89/GearMeter, 1)",
            })
            try:
                with urllib.request.urlopen(req, timeout=30) as r:
                    return json.loads(r.read() or b"null")
            except urllib.error.HTTPError as e:
                if e.code == 429 and attempt < 2:
                    time.sleep(min(float(json.loads(e.read() or b"{}").get("retry_after", 1)), 30))
                    continue
                raise
    return call


def list_threads(call, channel):
    """Active and archived threads of forum `channel`, newest data first, deduped by id."""
    info = call("GET", f"/channels/{channel}")
    guild = info["guild_id"]
    seen, out = set(), []

    def add(threads):
        for t in threads:
            if t.get("parent_id") == channel and t["id"] not in seen:
                seen.add(t["id"])
                out.append(t)

    add(call("GET", f"/guilds/{guild}/threads/active")["threads"])
    before = None
    while True:
        page = call("GET", f"/channels/{channel}/threads/archived/public?limit=100"
                    + (f"&before={before}" if before else ""))
        add(page["threads"])
        if not page.get("has_more") or not page["threads"]:
            break
        before = page["threads"][-1]["thread_metadata"]["archive_timestamp"]
    return guild, out


def defuse(text):
    """Keep Discord text from pinging GitHub users/teams or forging a dedupe marker."""
    return text.replace("@", "@​").replace("<!--", "<!​--")


def build_issue(thread, starter, guild):
    """(title, body) for a thread; `starter` is its first message (or None)."""
    author = (starter or {}).get("author", {})
    name = author.get("global_name") or author.get("username") or "unknown"
    text = (starter or {}).get("content", "").strip() or "(no text)"
    title = defuse(thread["name"].strip() or "Discord bug report")[:200]
    body = (f"{defuse(text)}\n\n---\nReported on Discord by {defuse(name)}: "
            f"https://discord.com/channels/{guild}/{thread['id']}\n\n{MARK % thread['id']}\n")
    return title, body


def sync(call, channel, filed, create_issue):
    """Files an issue per thread whose id is not in `filed`; replies in the thread.
    create_issue(title, body) -> issue url. Returns the list of new issue urls."""
    guild, threads = list_threads(call, channel)
    made = []
    for t in sorted(threads, key=lambda t: int(t["id"])):
        if t["id"] in filed:
            continue
        try:
            starter = call("GET", f"/channels/{t['id']}/messages/{t['id']}")
        except urllib.error.HTTPError:
            starter = None
        url = create_issue(*build_issue(t, starter, guild))
        filed.add(t["id"])
        made.append(url)
        try:
            call("POST", f"/channels/{t['id']}/messages", {
                "content": f"Thanks, this is now tracked as {url}",
                "allowed_mentions": {"parse": []}})
        except urllib.error.HTTPError as e:
            print(f"reply to thread {t['id']} failed: {e}", file=sys.stderr)
    return made


def delete_thread(call, channel, body):
    """Deletes the Discord thread named by the marker in a closed issue's body. No marker, thread
    already gone (404) or not inside forum `channel` -> no-op. Other HTTP errors raise."""
    found = MARK_RE.findall(body or "")
    if not found:
        return False
    tid = found[0]
    try:
        if call("GET", f"/channels/{tid}").get("parent_id") != channel:
            print(f"thread {tid} is not in the bug channel; not deleting.")
            return False
        call("DELETE", f"/channels/{tid}")
    except urllib.error.HTTPError as e:
        if e.code == 404:
            return False
        raise
    return True


def gh_filed():
    out = subprocess.run(["gh", "issue", "list", "--state", "all",
                          "--limit", "1000", "--json", "body"],
                         check=True, capture_output=True, text=True).stdout
    return {m for i in json.loads(out) for m in MARK_RE.findall(i["body"] or "")}


def gh_create(title, body):
    with tempfile.NamedTemporaryFile("w", suffix=".md", delete=False, encoding="utf-8") as f:
        f.write(body)
    try:
        return subprocess.run(["gh", "issue", "create", "--title", title, "--body-file", f.name,
                               "--label", "bug", "--label", "inbox"],
                              check=True, capture_output=True, text=True).stdout.strip()
    finally:
        os.unlink(f.name)


def main():
    token = os.environ.get("DISCORD_BOT_TOKEN")
    channel = os.environ.get("DISCORD_BUG_CHANNEL")
    if not token or not channel:
        print("DISCORD_BOT_TOKEN or DISCORD_BUG_CHANNEL not set; skipping.")
        return 0
    if "--delete-closed" in sys.argv[1:]:
        print("deleted thread" if delete_thread(discord_api(token), channel,
                                                os.environ.get("ISSUE_BODY")) else "nothing to delete")
        return 0
    made = sync(discord_api(token), channel, gh_filed(), gh_create)
    print(f"filed {len(made)} new issue(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
