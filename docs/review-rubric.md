# Review rubric (read-only reviewer, every PR)

Apply every item to the diff. Each is a yes/no check; a "no" is a finding.
Sources: `CLAUDE.md` (Known footguns, What the game won't give an addon),
`tools/ci/gates.py` (merge gate), `docs/operating-model-plan.md` Task 6.
Check only what the diff touches; don't re-review unchanged code.

## Escalation: risk:high

Label the PR `risk:high` and review it on Opus (not Sonnet) if any of:
- a stat weight moves >15% (relative), or
- the SavedVariables schema changes (`UpgradeScoutDB`, `DEFAULTS`), or
- `InitDB` is touched at all.

## 1. Correctness

- [ ] **Lua 5.1 only?** No `goto`/labels, `//`, `&` `|` `~` `<<` `>>`,
  `<const>`/`<close>`, `_ENV`, `utf8.*`, `table.pack`/`table.unpack`
  (5.1 is `unpack`), `math.type`, `string.pack`.
  Prevents: code that passes the tests (lupa runs Lua 5.4) but fails to
  compile in the WoW client.
- [ ] **No new top-level `local`?** New functions/state hang off `Cal`,
  `Sets`, `Pair`, `Doll` (or one new `do ... end` table), and
  `tests/check_locals.py` stays at or under 190.
  Prevents: the main chunk passing 200 locals and the addon not loading.
- [ ] **Items resolved from their real link?** A link for an owned item comes
  from its location via the container/inventory link APIs (see `LinkAt` in
  the `Sets` block, which decodes the location itself:
  `EquipmentManager_UnpackLocation` doesn't exist on this client). Bare-ID
  `GetItemInfo` is only a last-resort fallback.
  Prevents: random-suffix items ("of the Channeler") scored as the base item.
- [ ] **New pricing reachable for the profile it targets?** No pricing code
  after an early `return` or inside a branch (e.g. tank-threat) that the
  target profile never runs. A test calls the real weight function for that
  profile.
  Prevents: the Improved Stormstrike case, a talent priced at zero for DPS.
- [ ] **State declared before the cache/closure that reads it?** E.g.
  `gearGen` above `charCache`, with a comment saying why the order matters.
  Prevents: cache invalidation that silently does nothing.
- [ ] **Conditional stat lines go to `st._cond`?** Text like "against
  Beasts/Undead" or "while in <zone>" is handled by the general
  `COND_SUFFIX` path in `ParseItem` (disclosed, never scored), not a
  per-item special case, and never lands in the plain stat.
  Prevents: situational stats inflating every comparison.
- [ ] **Literal `|` in WoW text doubled (`||`)?** (`tests/check_pipes.py`)
  Prevents: the game eating option-list text as an escape code.
- [ ] **Crit-per-stat divisors still match `CRIT_PER`?** (`tests/check_crit.py`)
  Prevents: a "correction" to post-TBC values in one place only.

## 2. Profile-math sanity

- [ ] **Every changed weight cites a source?** PR body has a `Source:` or
  `Evidence:` line per weight. The player's own measured data (`Cal`,
  Combat tab, `C_DamageMeter`) outranks guides/sims; a change that moves a
  measured value toward a guide is a finding, not a fix.
  Prevents: unexplained drift in scoring and overwriting real play data.
- [ ] **No single weight moved >15% (relative)?** If one did, the verdict
  is CHANGES_REQUESTED and the PR goes to Blocked for the owner.
  Prevents: large score swings merging unreviewed.
- [ ] **Tests that pin expected scores/weights for the changed profile were
  updated in the same PR?** (golden tests; add one if the profile has none)
  Prevents: a weight change that no test notices.
- [ ] **No feature depends on `COMBAT_LOG_EVENT_UNFILTERED`?** Forever blocks
  it for addons (registering it raises a UI popup). Measurement must use
  `UNIT_COMBAT`, `UNIT_SPELLCAST_SUCCEEDED` or `C_DamageMeter`.
  Prevents: a feature that can't work and pops an error in game.

## 3. SavedVariables compatibility

- [ ] **If `DEFAULTS` or `InitDB` changed: a migration is included** that
  upgrades existing `UpgradeScoutDB` contents in `InitDB`.
  Prevents: old saved files breaking or losing settings after an update.
- [ ] **A fixture test under `tests/` with `migrat` in its filename** loads
  a saved file from the current version, runs `InitDB`, and checks the
  result. (The merge gate looks for exactly that filename pattern.)
  Prevents: a schema change merging with no proof the upgrade works.
- [ ] **No key dropped silently?** Any key `InitDB` clears is either migrated
  into its new home or removed on purpose with a comment saying why and
  since which version (like `plan`/`planRespec`, removed in 0.17).
  Prevents: players losing overrides, sets or measurements without notice.

## 4. Tests added

- [ ] **A regression test in `tests/` (`runNN.lua`) reproduces the exact
  reported item/scenario** (real item text, real profile), not a simplified
  version. See `tests/run50.lua`.
  Prevents: a fix that satisfies a toy test but not the reported bug.
- [ ] **`python tests/run_all.py` passes?** (CI green. On the PC use the
  Python 3.12 path from `CLAUDE.md`; the default `lupa.LuaRuntime()`, never
  `lupa.lua51`.) Harness gaps are fixed by extending `tests/harness.lua`.
  Prevents: merging a red build or a test that only passes on lua51.
- [ ] **`## Version:` in `UpgradeScout.toc` bumped?**
  Prevents: two different builds with the same version in the field.
- [ ] **`README.md` updated if player-visible behavior changed?**
  Prevents: docs describing a tooltip, command or tab that no longer exists.

## 5. Scope

- [ ] **No protected path touched?** `LICENSE`, `.github/**`, `tools/ci/**`,
  any `secrets*` or `.env*` file. Agents never edit these (an agent never
  edits its own gates); any hit is CHANGES_REQUESTED and Blocked.
  Prevents: an agent loosening the merge gate or leaking secrets.
- [ ] **Diff stays within the task?** No unrelated refactors, and nothing
  touching `wowsync` / `.wowsync/` (a separate repo and tool).
  Prevents: hidden changes riding along with an approved one.

## 6. Verdict format

```
APPROVE | CHANGES_REQUESTED
path/to/file:LINE  <what is wrong>  (<rubric item>)
...
```

- First line is exactly `APPROVE` or `CHANGES_REQUESTED`, nothing else.
- Any failed check above means CHANGES_REQUESTED.
- Findings: `file:line`, one line each, terse, at most 10, most severe first.
- Nothing about style, naming or formatting. No praise, no summary.
- The fixer only sees the findings, so each must stand on its own.
