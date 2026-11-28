#!/usr/bin/env bash
# Push via GitHub issue + @mention (default) or ntfy (if NTFY_TOPIC set) with quiet hours / batching. Env: KIND, TEXT, GH_TOKEN, GH_REPO, NTFY_TOPIC, ALERT_TOKEN (non-PAT token so the mention notifies the owner), OWNER. Text arrives via env only.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
state=$(gh variable get NOTIFY_STATE 2>/dev/null || echo '{}')
quiet=$(gh variable get QUIET_UNTIL 2>/dev/null || echo '')
out=$(NOTIFY_STATE="$state" QUIET_UNTIL="$quiet" python3 "$here/cli.py" notify "$KIND" "${TEXT:-}")
echo "$out"
new=$(echo "$out" | sed -n 's/^STATE=//p')
if [ -n "$new" ]; then gh variable set NOTIFY_STATE --body "$new"; fi
alert=$(echo "$out" | sed -n 's/^GHALERT=//p')
if [ -n "$alert" ]; then
  title=$(echo "$alert" | python3 -c 'import json,sys;print(json.load(sys.stdin)["title"])')
  body=$(echo "$alert" | python3 -c 'import json,sys;print(json.load(sys.stdin)["body"])')
  GH_TOKEN="${ALERT_TOKEN:-$GH_TOKEN}" gh issue create --title "$title" --label alert --body "@${OWNER:-${GH_REPO%%/*}} $body" ||   GH_TOKEN="${ALERT_TOKEN:-$GH_TOKEN}" gh issue create --title "$title" --body "@${OWNER:-${GH_REPO%%/*}} $body"
fi
