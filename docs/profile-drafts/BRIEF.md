# Brief for profile-model agents

You are acting as the architect (senior engineer) for UpgradeScout, a World of Warcraft: Forever
addon. It scores gear on item tooltips with a per-spec stat-weight model. The weights are the
addon's main strength, so being thorough matters more than being fast.

Repository: this worktree (`C:\Users\Amnon\.local\share\opencode\worktree\ea7eb2\frost-mage`,
branch `feat/frost-mage`).

## Hard rules

- Write only your two files, `docs/profile-drafts/<key>.lua` and `docs/profile-drafts/<key>.md`.
  Other agents are writing sibling drafts in the same folder at the same time; never touch their
  files.
- Don't edit `UpgradeScout.lua`, `UpgradeScout.toc`, `README.md`, `tests/`, `tools/` or any other
  existing file. Don't commit, push or deploy.
- Don't run shell commands: a permission prompt would hang you. Use read, grep and glob for the
  code, and websearch and webfetch for research.
- Read `CLAUDE.md` first. It covers the footguns, including the 200-local ceiling and early
  returns that skip pricing.

## The reference implementation: `PROFILES.frost`

It's live in `UpgradeScout.lua` (grep `PROFILES.frost`), and its draft and derivation are in
`docs/profile-drafts/frost.md`. Follow its pattern:

- **Per-encounter defaults** in an `enc` table on the profile: `raid`, `dungeon`, `solo`, plus
  `party` if it matters for your spec. Pick the context from `c.cal.ctx`, else raid at level 60
  and solo below it. Blend measured `c.cal.fightLen` and `c.cal.gap` in with `Mix(..., cal.b)`.
- **Mana:** don't price it on a hard-coded fight length. The old `mp5 = manaW * 36` is a fixed
  3-minute window. Price Intellect, Spirit and mp5 over how long one mana bar lasts in the
  encounter. The raid context with a measured 180 s fight should give back exactly 36.
- **Hit:** work out the hit value against the encounter's own miss chance. Item hit is also capped
  outside the profile, by `Caps()` / `defaultCaps`.
- **Measured shares:** use `c.cal.srcShare`, `c.cal.schools`, `c.cal.pet` and `Uptime()` where they
  fit.
- **No new top-level locals:** tables and helpers hang off the profile itself.
- **No early return** that skips pricing on a path the profile runs.

Also read `docs/context-weights-plan.md`. Your encounter defaults will later move into a shared
`Cal.ENC` table, so state them explicitly and mark each value as a guess or as sourced.

## Code study (read these)

- Helpers around lines 560-650: `ratingPer`, `CRIT_PER`, `casterBase`, `meleeBase`, `CritMul`,
  `SpellHitMul`, the caps functions, `Mix`, `Uptime`, `ARMOR_W`.
- Every existing `PROFILES` entry, especially the ones nearest your spec, plus `ORDER` and
  `AUTO` / `ActiveProfile`.
- `GetChar`: what the character table `c` holds (`c.t(talent)`, `c.hitNow`, `c.crit`, `c.sp`,
  `c.heal`, `c.ap`, `c.wdps`, `c.ohdps`, `c.gearDelta`, ...).
- `ParseItem`: which stat keys exist. Use only those; anything new is an open item.
- `Weights()`, around line 1700: what it does after `prof.weights` (school remix, pet share,
  racials, overrides).
- `TREES` (around line 497): the talent-name lists per class. PALADIN and PRIEST are missing; see
  your task for who defines them.
- The tables keyed by profile: `INFO.<key>` (**required**: the Talents and Math tabs throw an
  error without it), `WATCH.<key>` (buffs whose uptime the Combat tab measures), `SCHOOLS`
  (spell names per school), `TALENT_CHECKS`.

## Research (thorough)

Use Forever-specific sources wherever possible: Wowhead Forever, Icy Veins Forever (guide and
stat-priority pages), MythicSim (tier lists, Quick Sim stat weights, its open-source engine
`github.com/sage3648/mythicsim-forever-engine`), wowsims/forever, SixtySim, ForeverDB,
Warcraft Tavern, ConquestCapped.

- Read the actual pages with webfetch, not just search snippets.
- Gather:
  - talents and the standard builds, with ranks;
  - spell coefficients and base values;
  - the rotation and the damage or healing breakdown;
  - published stat weights with numbers;
  - caps;
  - the November 2026 hotfixes;
  - relevant racials;
  - how the spec plays in solo leveling and in dungeons, not just raids.
- Record where sources disagree and which source you trust, and why.

## Model

- Derive each weight from mechanics; never copy EP values.
- Read talents through `c.t("Exact Forever Talent Name")`, so partial builds and leveling work.
- Sanity-check against published weights: pick a stated level-60 reference character, normalize
  to the primary stat, and tabulate the result against every source. Explain any gap over 15%.
  Then show how the weights move between raid, dungeon and solo, and at level 30.

## Deliverables

**`docs/profile-drafts/<key>.lua`:**
- the drop-in `PROFILES.<key> = { ... }` block;
- any change to a shared helper, as a clear before and after that proves the existing profiles'
  numbers don't change;
- as comments: the `AUTO` line, the `ORDER` position, `INFO.<key>`, `WATCH.<key>`, `TREES` and
  `TALENT_CHECKS` rows.

**`docs/profile-drafts/<key>.md`:**
- sources, with URLs and dates;
- mechanics;
- the derivation of each weight;
- the comparison tables;
- the encounter-context table;
- open questions and your confidence;
- proposed acceptance criteria in player terms, for example "a Holy paladin at 60 sees ...".
  Describe them only; don't write anything into `tests/`.

**Final reply, under 25 lines:**
- the files you wrote;
- the comparison summary;
- your top 3 uncertainties;
- every change needed outside `PROFILES`;
- any decision the user must make.
