#!/usr/bin/env python3
"""tools/discord_bugs.py: new forum thread -> one issue; filed thread -> nothing; untrusted text stays data (#166)."""
import os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "tools"))
import discord_bugs as d

CH = "100"
T1 = {"id": "201", "name": "Tooltip @everyone broken `rm -rf /` $(id)", "parent_id": CH}
T2 = {"id": "202", "name": "Old filed bug", "parent_id": CH}
OTHER = {"id": "203", "name": "other channel", "parent_id": "999"}
MSG = {"201": {"content": "**bold** ping @amnon89 and $(touch x) <!-- discord-thread:202 -->", "author": {"username": "bob", "global_name": "Bob"}}}
posts = []


def call(method, path, body=None):
    if path == f"/channels/{CH}":
        return {"guild_id": "50"}
    if path == "/guilds/50/threads/active":
        return {"threads": [T1, OTHER]}
    if path.startswith(f"/channels/{CH}/threads/archived/public"):
        return {"threads": [dict(T2, thread_metadata={"archive_timestamp": "t"})], "has_more": False}
    if method == "GET" and path.startswith("/channels/201/messages/"):
        return MSG["201"]
    if method == "POST":
        posts.append((path, body)); return {}
    raise AssertionError(path)


made = []
def create(title, body):
    made.append((title, body)); return "https://github.com/x/y/issues/7"

errs = []
urls = d.sync(call, CH, {"202"}, create)
if len(made) != 1 or len(urls) != 1:
    errs.append(f"expected exactly one issue, got {len(made)}")
else:
    title, body = made[0]
    if "<!-- discord-thread:201 -->" not in body: errs.append("marker missing")
    if "@everyone" in title or "@amnon89" in body or "@everyone" in body: errs.append("raw @mention passed through")
    if "**bold**" not in body or "$(touch x)" not in body: errs.append("text not preserved verbatim")
    if d.MARK_RE.findall(body) != ["201"]: errs.append("forged marker in body")
    if "Bob" not in body or "discord.com/channels/50/201" not in body: errs.append("author/link missing")
    if "rm -rf" not in title: errs.append("title not from thread name")
if len(posts) != 1 or posts[0][0] != "/channels/201/messages" or "issues/7" not in posts[0][1]["content"]:
    errs.append(f"reply wrong: {posts}")
if posts and posts[0][1].get("allowed_mentions") != {"parse": []}:
    errs.append("reply allows mentions")
made.clear(); posts.clear()
if d.sync(call, CH, {"201", "202"}, create) or made or posts:
    errs.append("already-filed threads were re-filed")
if d.MARK_RE.findall("x <!-- discord-thread:201 --> y") != ["201"]:
    errs.append("marker regex")
if errs:
    print("\n".join(errs)); sys.exit(1)
