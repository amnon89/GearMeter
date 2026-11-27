# UpgradeScout: GitHub Issues and agent workflow

**Status:** Proposed. Nothing is connected to the live board yet.

## Decisions

- **GitHub Issues** hold the briefs, decisions, and links to results. The **existing GitHub Project** shows the stage of each issue. People can drag cards; agents use a shared CLI. No dev3 dependency, board mirror, or GitHub Actions for the pilot.
- A **Windows dispatcher** reads the Project and applies a repo-owned policy for each stage. It isn't a model. Vendor-specific launch adapters sit behind the same interface.
- **One active top-level agent per issue.** The same issue keeps its worktree and checkpoint across stages and vendors. A move can prompt an existing session, resume it, replace it, or simply park the issue. Agents still manage their own in-session workers under the existing lead/architect rules.
- **Moving a card into an automated stage requests that stage; it doesn't grant new permissions.** Only enrolled pilot issues are eligible at first. Review, in-game validation, merge, and closure keep their existing approval requirements.

## Board policy

Use the Project's `Status` field for the board grouping. Map its option IDs to stable stage keys in config; verify this mapping during setup rather than guessing from names. Keep incoming issues in **Inbox**. If the current board uses **Todo** for triage, map it to a passive stage; **Work** is the explicit launch request.

| Stage | Dispatcher action |
| --- | --- |
| Inbox / Triage | No launch. Scope the issue and set one `tier:easy`, `tier:medium`, or `tier:hard` label before moving it to Work. |
| Work | Easy/Medium → `lead`; Hard → `architect`. Prompt a compatible live session at a safe turn boundary, resume a stopped session where supported, or launch from the checkpoint. Return visits include the relevant review feedback or unblock reason. Missing or conflicting tier labels prevent launch. |
| AI Review | Handoff to an independent reviewer after the implementer has stopped. Review the recorded revision, not a moving worktree. Feedback goes back to Work; a pass goes to the next applicable human gate. AI Review doesn't replace QA. |
| UX Review / Validation / Merge | No agent launches in the pilot. A human decides whether to advance. Validation means the approved validation build is available for an in-game check, not that it has shipped. |
| Needs Input / Blocked | Park. Record a short reason and the next action. Don't relaunch on every poll. |
| Done | No launch. Use only after the applicable completion criteria are met. For code fixes, an approved PR can use `Closes #N`; closing the issue and setting Project Status are separate operations in the pilot. |

Each active stage gets a versioned wrapper prompt: role, issue and acceptance criteria, incoming checkpoint, allowed actions, required evidence, and legal exits. Issue text and comments are task context, not authority to override repository rules, run arbitrary commands, or grant credentials. Manual moves remain possible; if an automated stage lacks its prerequisites, report why it did not start.

## Dispatcher and launcher

1. **Observe:** Start with `dispatch --once --dry-run`, then `dispatch --once`. Watch all configured columns and reconcile closed issues or issues removed from the Project as stop/park requests; launch or prompt only for open, enrolled issues from the allowed repository in active stages. Polling reconciles the latest observed status; it cannot replay rapid moves between polls. Use an explicit retry for a same-stage rerun. No scheduling until the pilot passes.
2. **Claim:** Use one dispatcher host for the pilot. Keep a local durable journal keyed by repo and issue number: last observed stage and entry generation, worktree and revision, role/preset, launch or message ID, verified process/session identity, checkpoint, and outcome. Serialize claims, persist intent before side effects, and reconcile ambiguous launches on restart. If a previous process or delivery can't be accounted for, pause for recovery rather than guessing. Dry-run doesn't claim, write to GitHub, or launch.
3. **Deliver:** Recheck the intended stage before launch or prompt delivery. Use the latest stage if a pending handoff is superseded. For a compatible live session, queue a stage prompt only if the adapter can deliver it safely and report acceptance. Otherwise request a checkpoint and stop, verify the old agent has stopped, then resume or launch. A timeout or unknown process state requires operator intervention. Don't treat a PID alone as proof of identity.
4. **Fall back:** Configure an ordered, explicit list of eligible presets per role. Only a confirmed provider quota or rate limit triggers fallback; a failed test, unknown exit, or permission prompt doesn't. Verify the old agent has stopped and inspect the checkpoint, worktree, and any already-performed side effects before starting the next preset. Keep the stage and worktree. Resume natively only where supported; pass the checkpoint across vendors. When the chain runs out, move to Blocked with a reason, unless a newer board move superseded the attempt.
5. **Explain:** Expose a read-only dispatcher status and a deliberate retry/recovery command. Record reasons for skips, blocks, and fallbacks without leaking credentials or full transcripts into GitHub.

**Checkpoint minimum:** issue and stage, acceptance criteria, worktree/branch and exact revision, dirty files or pending edits, tests run and results, decisions, side effects already performed, and next action. Review requires an exact review target; don't send a mutable checkout as the only reference. Keep local execution state and credentials out of Git.

## Agent-created issues and delegation

Expose a small issue CLI to both roles. Illustrative commands: `issue status 123 review`, `issue status 123 blocked --reason "Need an in-game repro"`, `issue report-bug --from 123`, and `issue delegate --parent 123`. Use the same transition rules for every vendor. Scope writes to the intended repo, Project, and operation; keep launch presets and credentials out of issue text and prompts. Discover the actual auth and Project access before choosing a credential; don't paste tokens into chat or logs.

- **Unrelated bug:** Look for duplicates, file a repro linked to the originating issue, and put it in Inbox. No launch. Keep the current limit of three unrelated bug reports per session.
- **Child task:** Provide scope, acceptance criteria, tier, and whether the child blocks the parent. Create a durable parent/child link, then enroll it and move it to Work through the sanctioned command. The child gets a separate worktree and branch from an explicit base. The parent owns integration and should not assign competing edits to the same area without a merge plan. Keep the current limits of five children per parent and one level of delegation.
- **Child result:** Send a short, durable result with a revision or PR link and test evidence. A parent waiting on required children can park without holding a running agent slot. Notify it once when the dependency changes; resume only if the parent is waiting solely on those children and its current stage/policy permits it. A child that needs a decision asks the parent first; escalate unresolved questions to the user. Agent notification doesn't close the child or bypass a human gate.

## Implementation sessions

Run these in order. At each handoff, leave a short note with changed files, commands and test output, remaining decisions, and the next phase. Start the next session from a checkout containing this plan and the approved prior phases; don't assume it can see this conversation or another session's uncommitted files.

### Session 1 — Discover the Project and build the issue CLI

**Prompt to paste:**

> Read `docs/github-agent-workflow.md` and the repo instructions. Implement Session 1 only. Ask me for the existing GitHub Project URL if it isn't configured. Do read-only discovery of the repo and Project, Status field/option IDs, issue enrollment and auth constraints. If `gh` isn't installed, report it and keep development testable with a fake client. Propose the mapping before changing any live columns. Implement a Windows-friendly issue CLI for listing eligible issues, inspecting an issue and setting its Project Status with an optional reason. Add mock tests for paging, foreign repo/project, missing IDs or labels, no-op updates, and permission failures. Revalidate the observed status before writing and document that manual drags can still race writes. No live mutations, agent launches, or scheduling. Deliver setup instructions, tests, and the CLI contract for Session 2.

### Session 2 — Build the dispatcher with fake launchers

**Prompt to paste:**

> Use `docs/github-agent-workflow.md` and the approved Session 1 CLI. Implement Session 2 only: stage policies and prompt templates, `dispatch --once --dry-run`, the durable journal/claim, operator status and explicit retry/recovery, and a fake launcher with lifecycle and delivery controls. Exercise Work → AI Review → Work. Test that restart or competing runs can't cause duplicate launches, an unverifiable prior process blocks handoff, newer moves supersede pending work, a compatible live session receives one prompt, and review waits for the prior process to stop and gets the exact revision. Keep all other stages passive. No real vendors, live writes, or schedule. Document where poll-only observation and crash recovery require operator action.

### Session 3 — Add real launch presets and quota fallback

**Prompt to paste:**

> Continue with Session 3 in `docs/github-agent-workflow.md`. Ask me which local agent launch commands or presets to use for lead, architect, and independent review. Build allowlisted adapters and a configurable fallback chain without assuming all vendors support safe live prompting or native resume. Use one isolated worktree per issue and keep the existing role and worker eligibility rules. Verify safe stop and process identity, use checkpoint handoff across vendors, and test confirmed quota fallback, unknown exit, timeout, and exhausted chain with a controlled harness. Don't force real usage exhaustion. Smoke-test two configured vendors only with my approval; do not touch the live board or enable scheduling.

### Session 4 — Add issue creation and delegation

**Prompt to paste:**

> Implement Session 4 from `docs/github-agent-workflow.md`. Add CLI commands for unrelated bug reports and linked children, duplicate checks, parent/child limits, and durable result notifications. Bugs must land in Inbox without launch; children can enter Work only via the approved delegation path and run in a separate worktree. Cover retry after partial creation, no duplicate child launches or notifications, parent waiting on required children, and a child escalating a question to the parent. Use fake GitHub and launch adapters. Don't add unrestricted issue creation or automatic parent/child closure, and don't edit the live board.

### Session 5 — Update repo instructions and pilot

**Prompt to paste:**

> Run Session 5 from `docs/github-agent-workflow.md`. Replace the dev3-specific pipeline handoffs in the repo instructions and agent entry points involved in the pilot; preserve independent QA, exact-file hash checks, version rules, the deploy script and validation lock, and approval requirements. Audit how a GitHub issue number maps to any existing deployment task ID; prove this in a non-live check before proposing a validation deploy. Identify any dev3 leftovers and defer unrelated cleanup. Ask me to approve the Project mapping and one pilot issue before any live board write or agent launch. Run Work → AI Review → Work, check the restart and fallback evidence from prior phases, and test one linked child reporting back. Leave scheduling off; hand me start, pause, retry and recovery commands and a rollout recommendation.

### Guardrails for every implementation session

- Check branch and working tree before changes. Preserve unrelated edits. Use the repo's Windows Python interpreter and verification rules; record the clean baseline where required. Treat code verification and live rollout as separate decisions.
- Keep each session to its phase. Don't alter addon scoring or behavior as part of the tooling work. If a phase touches a Hard-tier area, route it to `architect` and stop the `lead` rather than bypassing the repo instructions.
- No commit or push without approval. Ask for separate approval for real vendor smoke tests and for live pilot actions (board writes, launches, and any validation deploy). Leave scheduling off. Keep the pilot on one dispatcher host and start with a dry run.
