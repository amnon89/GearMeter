# Profile model queue

Three drafts run at a time, to stay under the 5-hour usage limit (raised from two on 2026-11-27). Each agent follows `BRIEF.md`.
When a draft finishes, the next one in the queue starts. The session IDs belong to agents that
were already launched once and stopped on the limit before writing anything; resume them
instead of starting new ones.

| # | Key | Model | Status | Session |
|---|---|---|---|---|
| 1 | arcane | Arcane Mage | landed (#220) | ses_de5bdaf7affeuO8Do69mXL7w8k |
| 2 | demonology | Demonology Warlock | landed (#221) | ses_de5bd9632ffed2ugXhGna3t9w9 |
| 3 | discipline | Discipline Priest | landed (#223) | ses_de5bdc9a7ffeGuGUPRneu6K2B9 |
| 4 | holypaladin | Holy Paladin (owns TREES.PALADIN) | landed (#225) | ses_de5bd7f30ffeDZB4ttbl1Zu5up |
| 5 | protpaladin | Protection Paladin | landed (#228) | ses_de5bd62b5ffeepBnmJ6tQFymZ4 |
| 6 | retribution | Retribution Paladin (+ Shockadin branch) | landed (#229) | ses_de5bd49b0ffeqxO8XX7ki7G2Mg |
| 7 | balance | Balance Druid | landed (#230) | ses_de45dfcfeffeEqCFzuGIcNa4Kh |
| 8 | bear | Feral Bear tank | landed (#231) | ses_de45cd4daffertn7joG1VwWfw0 |
| 9 | restodruid | Restoration Druid | landed (#232) | new |
| 10 | arms | Arms Warrior | landed (#233) | new |
| 11 | assassination | Assassination Rogue | landed (#234) | new |
| 12 | subtlety | Subtlety Rogue | landed (#236) | new |

## Revisions needed before landing

The drafts below predate the per-encounter rule in `BRIEF.md`. They still price mana on the
fixed 3-minute window, so each needs a revision pass before it lands:

- (none left)

Other fixes found by later drafts:

- (holypriest's Heal rank 4 fix: done when it landed, see below.)

## Open decisions

- **Default context with no data.** The healer drafts (holypriest, discipline) default to
  dungeon. The brief, frost, arcane, demonology and holypaladin (landed) default to raid at 60
  and solo below it. Pick one rule.
- **Party row.** discipline and arcane add a `party` encounter row. It only takes effect once
  the party context exists (phase 2 of the context-weights plan).
- **Priest with no talents (levels 1-9):** decided: Shadow (tree 3), live since #224. Discipline has its
  own profile since #223.

## Landed

- bear: landed on main (#231, `tests/run231-bear.lua`). The draft stopped before research; built from
  `bear.md` (Method's Forever bear EP table, ForeverDB talents, wowsims threat multipliers). Threat/survival mix as
  protection (45% survival); `enc` raid 180 s / dungeon 40 s (three mobs, Swipe) / solo 25 s, `ctxFor` raid at 60 /
  solo below, measured fight length blended with `Mix` (Lacerate's 15 s stack ramp). No mana in Bear Form, so the
  mana-bar rule doesn't apply (as fury). Auto-pick: Feral + the last form seen (Bear/Dire Bear -> bear, Cat -> feral,
  caster keeps it; saved per character), `UPDATE_SHAPESHIFT_FORM` re-scores on a flip. Not done: TALENT_CHECKS rows
  (live tooltips first), Feral Combat skill (no item stat), Classic vs TBC armor constant in `ArmorDR`'s fallback.
- balance: landed on main (#230, `tests/run230-balance.lua`). The draft stopped mid-research; finished from
  MythicSim's engine (89a501bf7): the spell mix of its wowsims fixture `production-balance-druid` (2 min boss:
  Starfire 55%, Moonfire 5 + 13%, Insect Swarm 15%, Wrath 12%) and the 25 Nov talent changes (Starlight Wrath,
  Eclipse +20% Wrath crit, Nature's Reach 2 ranks = 4%). Frost's `ctxFor`/`enc` with a one-bar horizon (raid
  120 s). Hit cap = the encounter's miss chance less 1 (99% max land chance: 16% raid, as MythicSim), not the
  17% the other casters use. Against MythicSim's 38/0/13 weights: hit rating 1.19 vs 1.16, haste 0.87 vs 1.00,
  crit 0.70 vs 0.71, Arcane share 0.67 vs 0.62. `AUTO.DRUID[1]` and the 0-talent druid -> balance (no Cat Form
  before 20). Not done: TALENT_CHECKS rows (live tooltips first), Dreamstate, Innervate.
- survival: landed on main (#227, `tests/run102-survival.lua`). Revised from the draft: mana is priced over one
  mana bar per encounter (frost's `enc`/`ctxFor`/`encounter`; raid 150 s, dungeon 40 s, solo 25 s + 20 s), so a
  measured 180 s raid gives mp5 = 36 x manaW and the draft's Resourcefulness multiplier on Intellect/mp5 became
  a cheaper mana rate (more fights per bar). Caps follow the encounter (raid 8 / 6.5, dungeon 6 / 5.5 guess,
  solo and below 60 5 / 5). Character tab shows a shots/melee/pet/hawks/traps stack; `other` dropped.
  Not done: TALENT_CHECKS rows (Predator's Edge, Expose Prey, Savage Strikes) wait for the live tooltips.
- frost: landed on main (#219, `tests/run95-frost.lua`). Reference implementation for the per-encounter
  `enc` pattern. One change from the draft: `cal.ctx` picks the encounter only with `/gm contexts on`;
  with the split off every fight is filed as "solo", so the level default (raid at 60) stands.
- arcane: landed on main (#220, `tests/run96-arcane.lua`), on the frost pattern: `ctxFor` gates `cal.ctx` on
  `/gm contexts on`, and `defaultCaps` follows the encounter's miss chance (the draft used `SpellCaps`
  and `c.ctx`). The `party` row is kept, inert until a party context records fights. Not done:
  draft block [6] (TALENT_CHECKS rows; needs the live tooltips read first) and the optional
  Arcane Blast uptime note in `Weights()` (its 0.91 is the raid default only).
- demonology: landed on main (#221, `tests/run97-demonology.lua`). Follows frost's `ctxFor`/`miss`
  (encounter only from `cal.ctx` with `/gm contexts on`; the hit cap follows the encounter). Weights()
  skips its WARLOCK demon division for `petInD` profiles. The spell map uses the Combat tab's labels (`Pet melee`,
  `Pet <spell>`) so measured demon damage stays the demon's. Two draft items not carried: the §10.4
  "+1% hit ring scores about 1 solo/dungeon" (the demon's melee hit past your spell cap isn't scored:
  `Caps()` stops item hit at the spell cap), and §10.9's "Hellfire mix raises `sp_Fire` above 0.4"
  (the draft's own formula gives 0.37; the test checks > 0.3). TALENT_CHECKS rows wait for live tooltips.
- holypaladin: landed on main (#225, `tests/run99-holypaladin.lua`). Owns the Paladin groundwork:
  `TREES.PALADIN`, `AUTO.PALADIN = { "holypaladin", false, false }` (0 points -> tree 3, no profile until
  retribution lands), `WEAPON_OK`/`ARMOR_OK` (plate from 40), TALENT_CHECKS rows, HEAL_SCALE rows. Changes
  from the draft: context follows frost's `ctxFor` (raid at 60, solo below, not dungeon; `CalHook.Ctx`
  not added), Light's Vigil needs Holy Shock too, `prof.healNote` replaces the Healing Wave sentence in
  the Character tab. Numbers rerun in Lua: identical to the JS mirror at 60.
- holypriest: landed on main (#222, `tests/run98-holypriest.lua`). Follows frost's `ctxFor` (raid at 60,
  solo below; `cal.ctx` only with `/gm contexts on`), not the draft's dungeon default and `CalHook.Ctx`;
  measured fight/gap blend with `Mix`. Applies Forever's low-rank rule (SixtySim method page: 5% of the
  coefficient lost per level past the rank's max level + 12): D at the reference is 2110, not 1970.
  Owns the PRIEST groundwork: `TREES.PRIEST`, WEAPON_OK/ARMOR_OK, `AUTO.PRIEST` (Disc -> holypriest
  until #223, Shadow -> none until #224), the 0-talent Shadow slot (holypriest fallback until #224),
  `SCHOOLS.Holy`, `prof.healNote` in TabCharacter. Not done: the draft's `TALENT_CHECKS.PRIEST` rows
  (needs the live tooltips read first, as arcane).
- discipline: landed on main (#223, `tests/run100-discipline.lua`). Follows holypriest's `ctxFor` (raid at 60,
  solo below; `cal.ctx` only with `/gm contexts on`), not the draft's dungeon default and `CalHook.Ctx`.
  Reuses holypriest's heal `RANKS` and low-rank rule (`keep`); only Power Word: Shield and Penance ranks
  are its own. `party` row kept, inert. `AUTO.PRIEST[1] = "discipline"`, `SET_HINT`, `WATCH` (Spirit Tap),
  Penance in `SCHOOLS.Holy`. Numbers match the draft's §1 table at raid and dungeon. Not done: the
  draft's TALENT_CHECKS rows (live tooltips first) and its `HealType()` / Absorbs change (verify in game).
- shadow: landed on main (#224, `tests/run101-shadow.lua`). Revised from the draft: mana priced over one
  bar per encounter (frost's `enc`/`ctxFor`/`miss`; raid 180 s, dungeon 40 s, solo 25 s), the run-dry
  check made per fight (raid gives the draft's M1/M3 numbers unchanged), hit against the encounter's miss
  chance with `defaultCaps` following it, `finish`/`tap`/`bow` moved into the `enc` rows. `AUTO.PRIEST`
  tree 3 -> shadow, and the 0-talent fallback is Shadow (the holypriest stand-in removed). SCHOOLS gains
  the priest Shadow spells and Starshards; WATCH Spirit Tap and Dark Inspiration; SET_HINT `shadow`/`dps`.
  ForeverDB cross-check in the test: hit rating 1.41 vs 1.39, Intellect 2.36 vs 3.85, haste 0.16 vs 0.43.
  Not done: TALENT_CHECKS rows (needs live tooltips, as arcane) and the optional GetChar sheet fields.
- fury: landed on main (#226, `tests/run226-fury.lua`). Revised from the draft: per-encounter hit table
  (`enc` raid 180 s / dungeon 40 s / solo 25 s, `ctxFor` raid at 60 / solo below, measured fight length
  blended with `Mix`); raid = level 63 boss (8% / 6.5%, 40% glancing), dungeon = level 62 mobs (6% / 6%,
  30% glancing, Whirlwind on two targets), solo = your level (5% / 5%), with `defaultCaps` following it.
  Fight length prices Charge's opening Rage (dungeon and solo); Rage from being hit only solo. No mana:
  Intellect, Spirit and mp5 stay 0, so the mana-bar rule doesn't apply. `AUTO.WARRIOR` tree 2 -> fury
  (also the 0-talent pick), `WATCH.fury` (Flurry, Enrage), `SET_HINT.fury`, `INFO.fury`, a
  `damageParts` stack on the Character tab, and the Flurry calibration note uses the model's own uptime.
  Raid numbers are the draft's unchanged (D 2352, crit 18.9, exp 14.9, hit 13.8, haste 8.5 per Str).
  Not done: TALENT_CHECKS rows (live tooltips first) and armor penetration (new stat key).
- retribution: landed on main (#229, `tests/run102-retribution.lua`). No draft existed; built from research in
  `retribution.md`. Two branches in one profile: Seal of Command (ForeverDB's sim: haste rating 2.49, Strength 2.4,
  crit rating 2.13 per AP, all within 10%) and Seal of Righteousness twisting / Shockadin (SixtySim 1 boss 1 min,
  within 10% except Intellect +31% and hit past 8% about half). Branch from measured seal damage, else no Seal of
  Command talent / Holy Shock / main hand under 2.4 sec. Frost's `ctxFor`/`enc` with holypaladin's one-bar horizon;
  hit cap = the encounter's melee miss, Consecration's spell hit past it through `softHit`. `AUTO.PALADIN[3]` and the
  0-talent paladin -> retribution. TALENT_CHECKS rows from ForeverDB text (unverified until read live). Not done:
  Seal of Righteousness/Fury bases (fitted), Blessing of Kings, armor penetration.
- protpaladin: landed on main (#228, `tests/run102-protpaladin.lua`). Researched and built in one pass (no prior
  draft): `protpaladin.md`. Threat + survival on `DB.tankSurvival` (default 45), as protection; frost's
  `ctxFor`/`enc` (raid at 60, solo below), caps follow the encounter, `softHit` keeps the spells' share of hit
  between 8% and 17%. Mana over one bar in spell damage, times what Shield Specialization's block refunds leave
  uncovered. `AUTO.PALADIN[2] = "protpaladin"`; any paladin with a shield and Righteous Fury up is tanking
  (`CalHook.HasBuff`; a hidden buff keeps the last pick). WATCH Holy Shield and Redoubt, SET_HINT tank. Not done:
  TALENT_CHECKS rows (live tooltips first), Holy Shield's spell damage share and Consecration's base (guesses).
- restodruid: landed on main (#232, `tests/run232-restodruid.lua`). No draft existed; built from research in
  `restodruid.md` (ForeverDB spell ranks and talents, SixtySim's 11/0/40 benchmark). Holypriest's shares-and-bases D,
  plus Bloom (heals for your Spirit when a Rejuvenation or Regrowth runs out: grows D, adds a direct Spirit value),
  HoT ticks crit, Healing Touch rank 10 in a raid (SixtySim). Mana over one bar (raid 180 s, dungeon 3 x 40 s, solo
  25 s), Reflection 50% at 3/3, one Innervate per raid bar. Per-encounter spell mix (raid sourced, dungeon and solo
  guess). `AUTO.DRUID[3] = "restodruid"`, `WATCH` (Innervate, Clearcasting), `SET_HINT`. Not done: TALENT_CHECKS rows
  (live tooltips first), Regrowth's HoT share (Classic 0.1 a tick, unverified), Wild Growth's base past rank 1.
- arms: landed on main (#233, `tests/run233-arms.lua`). No draft existed; built from research in `arms.md`. Fury's
  hit tables, `ctxFor`, Heroic Strike and Execute ranks; its own `enc` (raid 180 s with Windfury Totem, dungeon 40 s
  two targets, solo 25 s). Rage pays Rend > Overpower > Slam > Mortal Strike > Spearing Strike > Whirlwind (packs)
  in order, spare to Heroic Strike, all to Execute below 20%. Within 20% of MythicSim on crit, haste, Agility and AP
  (after Kings); expertise 35% low (each dodge offers an Overpower). Not done: Forever's Mortal Strike cost and the
  Slam/Overpower/Rend ranks (Classic's used), mace Weaponmaster armor ignore, TALENT_CHECKS rows.
- assassination: landed (#234, `tests/run234-assassination.lua`). No draft existed; built from research in
  `assassination.md`. Fury's `hitTable` and `ctxFor` rule (raid at 60, solo below; `cal.ctx` only with
  `/gm contexts on`), measured fight length blended with `Mix`. Energy model: Mutilate (dagger main hand; else
  Sinister Strike) builds, Eviscerate at 5 spends, Slice and Dice kept up, Shank every 10 s; haste speeds Energy
  (Forever). Poisons (Instant main hand, Deadly off hand, Venom after Shank) are Nature and skip armor. Their
  Attack Power and crit scaling isn't published: fitted to WoWSims' crit and haste weights. No mana: Intellect,
  Spirit, mp5 = 0. `AUTO.ROGUE[1] = "assassination"`, `WATCH` (Slice and Dice, Venom), `SET_HINT`, SCHOOLS gains
  Mutilate, Shank, Rupture, Garrote, Ambush. Not done: TALENT_CHECKS rows (live tooltips first), Rupture/Envenom,
  Forever's poison coefficients (measure in game).
- subtlety: landed on main (#236, `tests/run236-subtlety.lua`). No draft existed; built from research in `subtlety.md`
  (WoWSims' "Subtlety Hemo" 12/8/31 weights, warcraft.wiki.gg's Forever tooltips). Assassination's Energy-and-combo-point
  shape (#234), standalone (its own tables): Hemorrhage (145% with a main-hand dagger) or Sinister Strike, Ghostly Strike + Garrote every
  20 s, Shank with Boot Knife, Rupture kept up at 5, Death Mark (capped release) with what's left, Eviscerate last.
  Bleeds ignore armor and don't crit; a missed finisher costs Energy, not combo points. Fury's hit tables and `ctxFor`.
  Within 20% of WoWSims on crit, hit, expertise and Agility; haste +30% (Energy from haste). Deadly Poison stacks are
  refreshed by each application (5 stacks once rolling), not `rate x 12`. Not done: Rupture/Garrote level 60 ranks
  (guesses), Coup de Grace and Blood Splatter (Forever text unread), Ambush/Backstab, TALENT_CHECKS rows.
