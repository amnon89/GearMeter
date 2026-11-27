# INCOMPLETE: Feral Bear tank (`bear`): stopped at the user's request, 27 Nov 2026

Status: I finished the code study. **Web research has not started.** I fetched no sources: not Icy Veins,
not MythicSim, not Wowhead. Nothing in this file is sourced yet. Every mechanic number below is
either a Classic-era recollection or a value copied from the task brief, and must be checked.

## Code findings (from `UpgradeScout.lua` on `feat/frost-mage`)

- **Templates to follow:** `ProtThreat` / `ProtSurvival` (`UpgradeScout.lua:950-1016`) and
  `PROFILES.protection` (`:1018`). The mix is
  `w[k] = (1-a)*thr[k]/U*1000 + a*surv[k]*1000`, with `a = DB.tankSurvival or mix` (default 45).
  `w.defcap` is defense below the cap. `ItemValue` (`:1946`) prices it through `Caps()`'s third
  return value (`defaultCaps().def`).
- **Shared code to reuse:** `ArmorDR` (`:857`) caps at 75%, uses the game's
  `GetArmorEffectiveness`, and falls back to a K formula. `TankSurvival` (`:865`) is the Shaman
  one: it uses `TANK.mobLevels` and the Toughness and Reincarnation talents, so Bear can't use it.
- **Bear has no parry and no block:** set `parryp`, `parryr`, `blockp`, `blockr` and `blockv` to 0.
  Defense is worth 0.04% each of dodge and miss, plus fewer crits taken. Use ProtSurvival's form
  without the parry and block terms.
- **Armor from items:** `c.armor` comes from `UnitArmor` (effective armor), which already includes
  the form multiplier when you're in Bear Form. Item `armor` (parsed from the "NNN Armor" line)
  should be priced at `armorW * formMul`. The parser can't tell base armor from bonus armor, so
  this is an open item. Don't double-count the multiplier when `c.armor` is read out of form.
- **Incoming swings:** `c.cal.avoid` (`AvoidFrom`, `:4200`) holds `swings`, `perFight`,
  `dodgePct` and `out`. Scale dodge's value by measured exposure, the way Improved Stormstrike
  does (`:835-839`).
- **Context:** `c.cal.ctx`, `fightLen`, `gap`, `b`. Pattern: `PROFILES.frost.encounter` (`:1282`).
- **Existing `PROFILES.feral`** (`:1136`, Cat): base `(ap + 14*wdps)/0.78`. Its threat side can
  reuse the same base. Leave it alone.
- **AUTO** (`:1524`): today it's `DRUID = { "feral", "feral", "feral" }`. My proposal is
  `{ "balance", "feral", "restodruid" }`. That needs coordination with the balance and restodruid
  drafts; neither file existed when I stopped. Bear override, after `local key = map[best]`: if
  the class is DRUID and the key is "feral" and the character is in Bear Form, the key becomes
  "bear". Out of form (caster or Cat), Cat stays the profile unless `/us profile bear` is set.
  The form check: `GetShapeshiftForm()` with `GetShapeshiftFormInfo` and the Bear/Dire Bear spell
  name, or a buff check. The Druid form index order is unverified. Alternative: use the saved
  `tank` gear set.
- **Still needed:** `INFO.bear` is required (the Talents and Math tabs throw without it).
  `WATCH.bear` would track Enrage, Frenzied Regeneration and Lacerate. TREES.DRUID already exists
  (`:513`) and includes Thick Hide, Feral Swiftness, Lacerate, Primal Bite, Natural Reaction and
  Predatory Strikes. TALENT_CHECKS.DRUID has only Natural Instinct; Thick Hide and Feral
  Swiftness should be added. Add `SET_HINT.bear = { "tank", "bear", "def" }` (`:1578`).

## Research still to do (none started)

The Icy Veins Forever feral guide and its stat-priority page, the Icy Veins tank tier list,
MythicSim's Bear sim, and the November 2026 hotfixes. Values to confirm:

- Thick Hide %
- the Bear and Dire Bear armor multiplier
- the Stamina bonus in form
- whether a defense cap exists for druids (440?) and whether any talent provides crit immunity
- Feral Swiftness dodge
- Natural Reaction
- Primal Bite
- Lacerate and Maul threat
- the Skyborne haste racial
- the expertise cap when tanking (14%: dodge + parry from the front)

## Open questions

Everything. Confidence: none yet. No weights have been derived and no comparison table exists.
