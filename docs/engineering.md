# GearMeter engineering reference

Read on demand; CLAUDE.md points here. Moved out of CLAUDE.md so it isn't loaded into
every session.

## Navigating the source

Each spec's profile is its own file, `Profiles/<key>.lua` (`PROFILES.fury` is
`Profiles/fury.lua`); work on one spec reads only that file. The .toc loads them after
`GearMeter.lua`, which owns `PROFILES` and passes it and the shared helpers (`ratingPer`,
`Mix`, `CalHook`, `ArmorDR`, ...) through the addon namespace: each profile file starts
with `local _, ns = ...` and imports what it uses. A new shared helper is exported in the
`ns.*` block (search `ns.PROFILES = PROFILES`). `DB` is assigned at ADDON_LOADED, after
the profiles load, so they get a read-through view of it (`ns.DB`). A new profile is a new
file plus one `Profiles\<key>.lua` line in `GearMeter.toc`.

`GearMeter.lua` is the rest: one 6.6k-line file organized into tables (`Cal`, `Sets`,
`Pair`, `Doll`) and `do ... end` blocks. Don't read it whole and don't grep it blind:

```
python tools/map.py              # every definition with its line range
python tools/map.py Cal ParseItem
```

Then read only the range you'll change.

## The 200-local ceiling

Lua 5.1 (the client's Lua) caps a chunk's main function at 200 locals. Each file is its
own chunk. `GearMeter.lua` sits close to the cap (157 after the profiles moved out) and has
hit it twice. `tests/check_locals.py` checks every file and fails past 190.

Don't add a top-level `local`. Hang new code off an existing table
(`function Cal.MyNewThing() ... end`). If no table fits, add one `do ... end` block that
declares exactly one new top-level local (a table) and defines everything as fields on it,
like `Pair` or `Cal.Track`. Over 200, the addon doesn't load at all.

## Testing

`python tests/run_all.py` rebuilds a harness from the live source (`tests/build.py`
appends test-only exports, `__EC_ALL()`, to a copy, never to the shipped file), runs every
`tests/run*.lua` with a real Lua runtime, then the static checks. Quiet by default; `-v`
shows each test's output.

- Needs `lupa`. Use `lupa.LuaRuntime()` (Lua 5.4/5.5), not `lupa.lua51`: lua51 once
  tolerated a chunk over the 200-local ceiling that the real client rejects.
- `tests/harness.lua` mocks the WoW API. Extend it rather than reaching for game globals.
- A bug's regression test reproduces the exact reported item/scenario where practical
  (see `tests/run50.lua`, Dog Training Gloves). A simplified repro is easy to pass
  without fixing the real case.
- New test files: next free `runNN.lua` number.
- **Never take an expected value from the addon's own output**, for any class. Check tuned
  numbers against Blizzard's published patch notes (source URL in a comment) and work expected
  results out by hand in the test, without calling the code under test. What can't be derived
  (estimates, shares, sim comparisons) is labeled unverified in the test and listed in the PR.
  Don't loosen or reorder an assertion to make it pass. Sim comparisons made before a tuning
  run on the pre-tuning constants (`tests/pretune.lua`).

## Known footguns (already paid for once)

- **Random-suffix items.** `GetItemInfo(id)` on a bare ID returns the base item and loses
  the suffix ("...of the Channeler"). Resolve the real link from the item's location:
  `LinkAt` decodes the location bits and calls the container/inventory link APIs. Never
  `EquipmentManager_UnpackLocation` (Wrath FrameXML, absent here; it once lost every set
  item in bags). `GetItemInfo` is last-resort only.
- **Install verification by size.** Two `.toc` versions were once byte-identical in size.
  Compare installs by SHA-256, never size or mtime.
- **Weight function that returns early.** Improved Stormstrike was priced at zero for
  Enhancement DPS because its pricing sat after a `return` the DPS branch never reached.
  Test pricing through the real weight function for that profile, not the model alone.
- **Cache key declared after the cache that reads it.** `gearGen` was once declared after
  the per-profile cache that closed over it, so invalidation was a silent no-op. Declare
  state right before what captures it, with a comment saying why.
- **Conditional stat lines** (`+30 Attack Power against Beasts`, `... while in
  Westfall`). `ParseItem` / `COND_SUFFIX` strip the qualifier and route the value to
  `st._cond` (disclosed, never scored). Keep this general, never per item. See
  `tests/run50.lua`.

## What the game won't give an addon

WoW Forever blocks `COMBAT_LOG_EVENT_UNFILTERED` for addons entirely (registering raises
a UI popup). No per-swing combat log, ever. Don't propose features that assume one.

- `UNIT_COMBAT` (`RegisterUnitEvent(frame, "UNIT_COMBAT", "player", "target")`) reports
  DODGE/PARRY/BLOCK/MISS/WOUND for player and target, with no spell name. `Cal.Avoid` and
  the Combat tab's "what actually hit you" are built on it.
- Attributing a proc means correlating `UNIT_COMBAT` timing with
  `UNIT_SPELLCAST_SUCCEEDED`; reliability unconfirmed. `Cal.Trace` gathers evidence, it
  isn't a finished feature.
- Per-spell damage totals: `C_DamageMeter.GetCombatSessionSourceFromType` (`Cal.Probe`).

## Install and machines

- Install only with `tools/deploy.ps1` (hash-checked), never by copying into AddOns.
  `tools/rollback.ps1` undoes an install.
- Unrelated to `wowsync` (a separate private repo that syncs installed WTF/AddOns between
  the two machines). Don't put this repo in `.wowsync/` or point its origin there.
- PC: run Python as `C:\Users\Amnon\AppData\Local\Programs\Python\Python312\python.exe`
  (`python`/`python3` resolve to 3.15 without `lupa`, or the Store stub).
- Mac: `~/dev/wow/forever/GearMeter`. PC: `C:\Users\Amnon\GearMeter`.

## Where bug reports come from

Players post in the Discord `#bug-reports` forum. `.github/workflows/discord-bugs.yml` (every 15 min,
`tools/discord_bugs.py`) opens one `bug` + `inbox` issue per thread, marked
`<!-- discord-thread:<id> -->` for dedupe, and replies in the thread with the link. Needs secret
`DISCORD_BOT_TOKEN` and variable `DISCORD_BUG_CHANNEL`; skips cleanly without them.
