# Board setup (Task 5) — not executed

`gh` was not logged in during Phase C, so the existing board (github.com/users/amnon89/projects/2) was never read or changed.
Run once `gh auth login` (scopes: repo, project) is done; keep it in this order so nothing is lost.

1. Snapshot: `gh project item-list 2 --owner amnon89 --format json --limit 500 > board-before.json`; `gh project field-list 2 --owner amnon89 --format json`.
2. Map every existing item before touching statuses (write the mapping into this file and have the user approve it):
   Todo/Backlog -> Backlog; Ready -> Ready; In Progress -> In progress; In review/PR open -> In review; anything waiting on the user -> Blocked (needs Amnon); Done/closed -> Done.
3. Only then add/rename Status options to: Triage (bugs awaiting sorting), Backlog, Planning (planner/orchestrator is turning it into task issues), Ready, In progress, In review, Blocked (needs Amnon), Done. NOTE: `tools/ci/cli.py` STATUSES uses the name `Blocked`; if the option is renamed to "Blocked (needs Amnon)", change STATUSES (cli.py) and the `board-move ... Blocked` calls, or keep the short name and put the explanation in the option description.
4. Add fields: Shift (online/offline), Model, Effort (low/medium/high), Est. tokens.
   - `In column` (text): how long the card has been in its current Status column (`24s`, `2m`, `4h`, `1d`, `3w`, `2M`, `6Y`). Must exist on the project; the poller fills it and rewrites it only when the label changes. If it is missing the poller skips it and logs one `age_error` per run.
5. Create labels: `shift:auto`, `risk:high`, `revert`, `fix-forward`.
6. Secrets/vars (repo Settings): PROJECT_PAT (one classic PAT, scopes `repo` + `project`; fine-grained can't edit user-owned Projects), CLAUDE_CODE_OAUTH_TOKEN (`claude setup-token`), CF_API_KEY (NTFY_TOPIC optional: default alerts are GitHub issues @-mentioning you, filed by the Actions bot); variables CF_PROJECT_ID, and AUTOMATION_ENABLED=true last (every publishing/merging workflow is a no-op until then).
7. Test card walk: `python tools/ci/cli.py board-move <card> "In progress" --dry-run`, then real, through every status; force Blocked and confirm the alert issue/mention reaches your phone via the GitHub app in under 5 minutes.

## Writing a card

- Scope: comma-separated exact repo paths (no globs, no prose). A trailing `(note)` is dropped, but keep notes in the Goal.
- Depends on: `#<number>` list (comma or `;` separated). A card title also resolves, but numbers are safer.
- Est. tokens is required; the poller blocks the card at claim time without it.
- Before moving a card to Ready, run `python tools/agent/board.py check-cards`. It is read-only, lints every open card like the poller does, and prints `all cards ok` or one `#<n> <title>: <error>` line per problem (exit 1).
- A dependency on an open card is fine (the card waits); a dependency on an unknown number or an unmatched title is reported.
