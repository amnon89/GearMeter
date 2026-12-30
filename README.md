# GearMeter

Gear comparison for **WoW Forever**. Hover any item and GearMeter tells you whether it's an upgrade for your spec, using your actual level, talents and gear:

    GearMeter ([icon] Affliction)
    Upgrade: +1.3% of your score (+12.4)
    vs [Your Current Item]
    hold Shift for breakdown

**Bag marks:** items in your bags that are an upgrade of at least 1% of your score get marked. With Baganator, GearMeter becomes Baganator's upgrade-detection source (its green arrow); you can also enable the "GearMeter: upgrade %" corner in Baganator's icon settings to see the %. With the default bags, a green "+X%" appears on the icon. Change the threshold with `/gm threshold <pct>`.

**Score** turns every stat into one number so different stats can be added up: 1 score = 1 Attack Power for melee specs, 1 spell power for casters. The % shown is the item's share of your total score. Hold **Shift** while hovering to see what each stat difference is worth.

## Supported specs
Enhancement and Elemental Shaman, Feral Druid (cat) and Feral Bear tank, Affliction, Demonology and Destruction Warlock, Assassination, Combat and Subtlety Rogue, Beast Mastery and Survival Hunter, Arms, Fury and Protection Warrior, Arcane, Fire and Frost Mage, Discipline, Holy and Shadow Priest, Holy, Protection and Retribution Paladin, Balance and Restoration Druid, Enhancement tank, shaman Healing.
Racial passives that change stat values are counted automatically (Dwarf hit, Human Spirit, Gnome mana, Orc pet damage).
The profile is picked automatically from your class and the talent tree with the most points. Change it with `/gm profile <name>`.

## Install
1. Unzip so you get a folder called `GearMeter` containing `GearMeter.toc`, `GearMeter.lua` and the `Profiles` and `Media` folders.
2. Put that folder in your WoW Forever AddOns folder:
   - Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`
   - Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
3. Restart the game (a /reload doesn't pick up new addons).
4. If the AddOns list says "out of date" or "incompatible", tick **Load out of date AddOns**.

**Upgrading from UpgradeScout** (this addon's name before 0.29): delete the old `UpgradeScout` folder from AddOns so the two don't both load. Settings and measurements from before 0.29 are no longer migrated. If you still have `UpgradeScout.lua` in `WTF\Account\<account>\SavedVariables\` (or a character's `SavedVariables` folder), you can delete it by hand. The chat command is now `/gm` (or `/gearmeter`); `/us` and `/scout` are gone.

## Learn how it works
Type `/gm` to open the GearMeter window (tall enough that Settings and Measurements show everything without scrolling; the Character tab may scroll). Drag the bottom-right corner to resize it: text and gauges widen with it, a short window scrolls, and the size is remembered. Hovering an equipped item shows what share of your score it is; those shares do not add up to 100%, because base stats, level and talents score too and stats like crit and caps overlap. The tabs:
- **Settings**: every option (see below)
- **Character**: your detected profile, stats, the recommended stat priority right now, how your measurements adjusted the weights, and (for damage profiles) where your damage really comes from. It updates while open. An "Edit stat weights" button opens the weight editor, and an "Adjust weights to measurements" box (same as the Settings one) turns measured adjustments on or off
- **Measurements**: what the game's damage meter showed of how you play, and what it changed (see below)

## Settings
The **Settings** tab holds every option, so you rarely need chat commands: tick boxes for the addon, bag marks, character pane numbers, minimap button, level scaling and combat measurements (hover a box for what it does); sliders for the bag-mark threshold and tank mix; a box for the equipment set (press Enter or click away to apply; bad input is ignored); dropdowns for the profile and mana importance; and a button for resetting the character pane panel position. Changes made by chat commands show up in the window too.

The **Danger Zone** checkbox at the bottom (off every time you open the window) reveals the buttons that delete data: clearing combat measurements (this character or all) and clearing manual weights. Each one asks you to confirm first, in plain words, and can't be undone.

The **Character** tab's "Edit stat weights" button opens an editor for individual stat weights. It starts locked; you confirm once to unlock it (it locks again whenever the window is reopened). Type a number to override a stat, clear the box or press Default to go back to the calculated value, or Clear all to drop every override for the profile.

`/gm help` lists every chat command, including the diagnostics (`debug`, `trace`, `probe`, `errors`) that have no button.

## Commands
- `/gm`: open the window
- `/gm help`: list all commands
- `/gm status`: print profile and weights in chat
- `/gm profile auto|enhancement|enhtank|healing|protection|elemental|feral|bear|affliction|destruction|assassination|combat|subtlety|beastmastery|fire|holypaladin|retribution|protpaladin|balance` (or Shift-click the minimap button)
- `/gm gearset`: which equipment set each profile is judged against
- `/gm gearset <profile> <set name>|auto`: bind one by hand, or give it back to name matching
- `/gm toast on|off|lock|unlock|reset`: the gear-swap toast. After you change a piece of gear, a borderless panel with a soft dark band (clear at the edges, 50% black in the middle), set well down from the top centre of the screen, shows three lines (the new item, "replaces", the old item), the score change in colour ("+2.1% upgrade" in green, a loss in red, grey under 0.1%), the biggest stat changes and one line per other profile. It works in combat, fades in with the percent counting up from 0, fades out after a few seconds, and a new swap replaces it. Both item names are real links: hover for the tooltip, shift-click to put one in chat. Unlock it to drag it (a sample with two of your equipped items shows until your first swap); the position is saved, and it locks again at login or /reload. The Options window has a checkbox for the toast and one to unlock it.
- `/gm emote on|off|<pct>|test`: the upgrade emote, on by default. When you loot an item (or take one from the mailbox, like an auction house buy), or equip one for the first time, that beats what you wear in that slot by at least 1% (the number the tooltip shows for your profile; change the 1% with `/gm emote <pct>`, there is no box for it in Settings), GearMeter sends a public emote nearby players see, e.g. *just looted [Item] — GearMeter says it's a +3.2% upgrade!* The game only lets an addon emote on your own input, so it is sent with your next key press or click in the world (keys still work as usual); if you don't press anything within 60 seconds it is dropped. At most one every 10 minutes, never in combat, never for an item that isn't an upgrade. `/gm emote test` sends one right away with an item you're wearing and a sample +4.2%, even when the emote is off. The Settings tab has an "Emote upgrades" checkbox.
- `/gm mana auto|low|med|high`: how much mana matters to you
- `/gm combat`: the Measurements tab in chat
- `/gm log apply on|off`: whether measurements feed the weights
- `/gm scale on|off`: whether ratings are worth more below 60
- `/gm set <stat> <value>`, `/gm unset <stat>`, `/gm reset`: override weights (stats: str agi int sta spi ap sp critr critp hitr hitp expr expp haster mp5 pierce armor wdps)
- `/gm bags on|off`, `/gm threshold <pct>`: bag upgrade marks
- `/gm debug`: show the stats it read from each item
- `/gm errors`: show recent errors (send these if something breaks)
- `/gm on|off`

## Talent data check
On login, GearMeter reads the in-game tooltip of every talent its math uses and compares the numbers with the values it was built for. If Blizzard changed one (like the Nov 10 Mental Dexterity nerf), the math switches to the new value on its own, silently. Only if it can't adjust (it can't tell which rank the tooltip shows) do you get a chat warning that the addon needs an update.

## Notes
- English game client only (it reads tooltip text).
- Percentage equip stats count, in either wording: "Improves your chance to hit by 1.0%", "...a Critical Strike with Melee and Ranged attacks by 1%", and dodge, parry and block chance. Hit is counted only up to your hit cap.
- Enchants, set bonuses, "Use:" effects and chance-on-hit procs aren't counted. Hold **Shift** and the breakdown lists, greyed under "Not counted in the score", every "Equip:", "Use:" and "Chance on hit:" line on the item that adds nothing to the number.
- Any stat that only applies in some situation isn't counted, whichever stat it is: "+N Attack Power against/when/while fighting Beasts" (Dog Training Gloves), "+N Spell Power against Undead", "+N Agility while in Westfall", "+N Critical Strike Rating in X only". These are real, but not true on every pull, so counting them as flat and always-on would overstate the item outside that situation. The tooltip and breakdown both call this out when it applies.
- Small differences of a few score are close calls; large ones are reliable.

## Enhancement tank
With a shield equipped as Enhancement, GearMeter switches to the **Enhancement Tank** profile automatically (or `/gm profile enhtank`), unless your equipped gear is healing gear (more healing, Intellect and mp5 than attack power, Strength and Agility): then it picks **Healing**, since shamans heal with a shield too. Its score mixes threat and survival (effective health); `/gm tank <survival %>` sets the mix (default 50). 10 points = 1% of your score.

## Protection Warrior
Chosen automatically with most points in Protection, or whenever a warrior has a shield on. Score = 45% survival + 55% threat by default (`/gm tank <survival %>`); 10 points = 1% of your score.

Checked against the wowsims-based stat weights (Pre-BiS, defense cap, 5/15/31) and MythicSim's threat weights (0/20/31). At level 60, per 1 Stamina: Strength 0.47, Agility 0.48, block value 0.53, crit 6 per 1%, hit 9.9 per 1% (cap 8%), expertise 19.7 per 1% (cap 6.5%), Defense 15 per point up to 440 and 0.26 after.

- Stamina is 15 health a point since the Dec 1, 2026 hotfix. The addon reads this from the game and only
  falls back to a built-in number if the game won't answer; that fallback is now 15 too.
- The defense cap is 440 at level 60 (raid bosses can't crit you). Below level 60 there is no defense cap.
- Leveling caps are 5% hit and 5% expertise.
- Dodge and parry count at a quarter of their on-paper value, as the sims weigh them. Block value assumes Shield Block is kept up.

## Arms Warrior
Chosen automatically with most points in Arms, or with `/gm profile arms`. A shield equipped switches to Protection. Checked against MythicSim's Forever Arms weights (32/18/1), SixtySim and ForeverDB at level 60 against a raid boss. Per 1% vs 1 Strength with a 66 DPS two-handed axe (30% crit, 8% hit): crit 19.2, haste 10.8, expertise 7.2 (cap 6.5%), hit 22 below the 8% cap; Agility 0.97, Attack Power 0.5; weapon DPS 8.8. MythicSim (with Blessing of Kings): crit 16.1, expertise 11.0, haste 8.5, Agility 0.87.

- Mortal Strike hits for 150% weapon damage plus its flat bonus since the Dec 16, 2026 tuning (was 100%),
  so weapon DPS and Attack Power are worth a little more than the sim figures above.
- Your damage is white swings, Mortal Strike, Slam (with Improved Slam), Overpower, Spearing Strike, Rend, Heroic Strike with spare Rage, Execute below 20% and Deep Wounds. Rage pays for them in that order (Spearing Strike is free and gives 15 Rage every 15 sec); short of Rage, Whirlwind and Heroic Strike go first, and hit, crit and haste are worth more.
- Expertise is worth less than the sims say: every dodge also offers an Overpower, so fewer dodges mean fewer Overpowers.
- Weaponmaster with a sword adds extra swings; with an axe its crit is already on your character sheet; a mace's armor ignore isn't modeled.
- With no measurements the weights are for a raid boss at 60 (3 min, Windfury Totem in the raid) and one mob your level below 60 (25 sec, opened with Charge). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight (a dungeon is level 62 mobs, two in reach for Sweeping Strikes and Whirlwind).
- A set named "arms" or "dps" is used for this profile before one that only says "warrior".

## Feral Bear tank
Chosen automatically for a Feral druid in Bear or Dire Bear Form, or `/gm profile bear`. It stays when you leave Bear Form (caster form in town) until you go Cat Form, which picks Feral (cat) again. Score = 45% survival + 55% threat by default (`/gm tank <survival %>`); 10 points = 1% of your score.

Checked against Method's Forever bear EP table (1 Dec 2026). At level 60 on a raid boss, per 1 Stamina: Strength 0.53, Agility 0.50, Attack Power 0.27, weapon DPS 3.7, armor on items 0.14, hit 9.4 per 1% (cap 8%), expertise 18.8 per 1% (cap 6.5%), crit 7.7 per 1%, haste 3.0 per 1%, Defense 15 per point up to 440 and 0.15 after. Threat per Attack Power: Strength 2, weapon DPS 14, 1% hit 35, 1% expertise 71 (Method: 2.2, 14.1, 40, 78).

- The Dec 2026 tuning cut Maul, Primal Bite and Lacerate threat and doubled Lacerate's weapon damage; the figures above are from before it.
- Threat is white swings, Maul, Primal Bite, Lacerate and, on dungeon packs, Swipe. Your paws swing every 2.5 sec with your weapon's DPS, so 1 weapon DPS = 14 Attack Power.
- Armor on items counts x4.6 in Dire Bear Form (x2.8 in Bear Form below 40); Agility's armor doesn't. Heart of the Wild adds 20% Stamina in bear forms. No parry or block.
- Expertise takes 1% off a boss's dodge and its parry (you face it), so it is worth twice hit.
- Dodge counts low: a dodged hit gives no Rage. Intellect, Spirit and mp5 score 0.
- With no measurements the weights are for a raid boss at 60 and one mob your level below 60. With `/gm contexts on`, `/gm gear dungeon` scores for three mobs on you, where Swipe counts.

## Fury Warrior
Chosen automatically with most points in Fury, and on a warrior with no talents yet, or with `/gm profile fury`. A shield equipped switches to Protection. Checked against MythicSim's Forever Fury weights (18/31/2) at level 60 against a raid boss. Per 1% vs 1 Strength in pre-raid gear (30% crit, 6.8% hit): crit 18.9, expertise 14.9 (cap 6.5%), hit 13.8 (cap 8%), haste 8.5; Agility 0.96, Attack Power 0.5; main-hand DPS 3.6, off-hand DPS 2.4. MythicSim: expertise 15.3, hit 13.3, haste 8.7.

- Your damage is white swings with both hands, Bloodthirst, Whirlwind with both weapons, Heroic Strike with spare Rage, Execute below 20% and Deep Wounds. Rage comes from swings that land, so hit, expertise, crit and haste also buy more Heroic Strikes.
- Past the 8% hit cap, dual-wield white swings still miss: hit keeps some value for 19% more (9% with Furious Precision 3/3).
- Past about 36% crit on the sheet (raid boss, 7% hit), white swings can't crit more often and crit is worth about a third less.
- With no measurements the weights are for a raid boss at 60 (3 min) and one mob your level below 60 (25 sec, opened with Charge). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight (a dungeon is level 62 mobs: 6% hit and 6% expertise caps, Whirlwind on packs).
- A set named "fury" or "dps" is used for this profile before one that only says "warrior".

## Assassination Rogue
Chosen automatically with most points in Assassination, or with `/gm profile assassination`. Checked against WoWSims' Forever Assassination weights (31/19/1 Mutilate) at level 60 against a raid boss. Per 1 Attack Power in pre-raid gear (28% crit, 6% hit, 1400 AP): crit 27.4, hit 31.5 (cap 8%), expertise 31.8 (cap 6.5%), haste 21.5 per 1%; Agility 1.96, Strength 1; main-hand DPS 5.0, off-hand DPS 2.5. WoWSims: crit 28.3, hit 28, expertise 27.7, haste 19.3, Agility 2.06.

- Your damage is white swings, Mutilate (Sinister Strike without a dagger in the main hand or before Mutilate), Eviscerate at 5 combo points, Shank, Instant Poison on the main hand and Deadly Poison on the off hand. Poisons are about 40% of it at 60.
- Poisons are Nature damage: armor doesn't reduce them, and they grow with Attack Power and crit but not with weapon DPS, so a point of weapon DPS is worth about 5 Attack Power (main hand), not 14.
- Haste speeds up Energy as well as swings, so it also buys more Mutilates. Hit and expertise make combo points too: a missed Mutilate gives none.
- Past the 8% hit cap, dual-wield white swings still miss: hit keeps some value for 19% more.
- With no measurements the weights are for a raid boss at 60 (3 min) and one mob your level below 60 (25 sec). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight (a dungeon is level 62 mobs: 6% hit and 6% expertise caps).
- A set named "assa", "mutilate" or "dps" is used for this profile before one that only says "rogue".

## Subtlety Rogue
Chosen automatically with most points in Subtlety, or with `/gm profile subtlety`. Checked against WoWSims' Forever Subtlety weights (12/8/31 Hemorrhage) at level 60 against a raid boss. Per 1 Attack Power in pre-raid gear (28% crit, 6% hit, 1400 AP, daggers): expertise 26.5 (cap 6.5%), hit 25.2 (cap 8%), crit 19.7, haste 18.8 per 1%; Agility 1.70, Strength 1; main-hand DPS 6.3, off-hand DPS 2.2. WoWSims: expertise 24.2, hit 21.2, crit 22.8, haste 14.3, Agility 1.93. Raid confidence is low to medium: Subtlety is mostly a PvP spec.

- Your damage is white swings, Hemorrhage (Sinister Strike without it), Ghostly Strike and the Garrote it allows every 20 sec, Rupture kept up at 5 combo points, Death Mark, Shank, Eviscerate with what's left, Instant Poison on the main hand and Deadly Poison on the off hand.
- A dagger in the main hand makes Hemorrhage 210% weapon damage and Ghostly Strike 180%.
- Rupture and Garrote ignore armor and don't crit, so crit is worth less than for Assassination. Hit and expertise make combo points: a missed Hemorrhage gives none.
- Haste speeds up Energy as well as swings. Past the 8% hit cap, dual-wield white swings still miss: hit keeps some value for 19% more.
- With no measurements the weights are for a raid boss at 60 (3 min) and one mob your level below 60 (25 sec). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight (a dungeon is level 62 mobs: 6% hit and 6% expertise caps).
- A set named "sub", "hemo" or "dps" is used for this profile before one that only says "rogue".

## Fire Mage
Chosen automatically with most points in Fire. Checked against MythicSim (16/32/3) and SixtySim at level 60.
The Dec 22, 2026 tuning raised Fire base damage (Fireball +13%, Scorch +12%, Pyroblast +11% on impact,
Fire Blast +9%) without touching any spell power coefficient, so more of each cast is base damage and
crit, hit and haste are worth a little more per point than the figures below. Both sims still publish
pre-tuning weights, so the comparison numbers have not been re-checked against them yet. Per 1 spell damage: 1% hit about 14.7 (cap 17% vs raid bosses, Precision counted), 1% crit about 10.6 (a Fire crit plus Ignite is about 2.1 hits), 1% haste about 8, Intellect 0.38, Fire damage 0.92, spell piercing 2.1. With more points in Arcane than in Fire, the Arcane profile is used instead.

## Arcane Mage
Chosen automatically with most points in Arcane (the usual 32/16/3 Arcane-Fire build lands here). Checked against SixtySim (33/15/3, 32/16/3) and MythicSim (32/16/3) at level 60 against a raid boss. Per 1 spell damage: 1% hit about 15.4 (cap 17%, Precision counted), 1% haste about 12.3 at `/gm mana low`, 1% crit about 10.3 (Arcane Mind makes an Arcane crit 200%), Intellect about 0.9 (Arcane Blast turns 12% of it into spell damage a stack), Arcane damage 0.88 (Pyroblast and Fireball are the rest), spell piercing 2.6.

- The Dec 22, 2026 tuning raised Arcane Blast, Missiles and Wrath, Fireball, Pyroblast and Fire Blast base damage; the figures above are from before it (Frost too, for Arcane Missiles).
- With no measurements the weights are for a raid boss at 60 (2.5 min fights, Arcane Blast stacks kept up) and for one mob your level below 60 (25 sec fights, 20 sec between them, a few stacks). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead; a dungeon pull counts Arcane Explosion and Flamestrike on trash.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts in those fights. Once the Measurements tab has 5 minutes of yours, your own fight length, downtime, spell mix and Arcane Blast uptime take over.
- Intellect is worth less away from raids: fewer Arcane Blast stacks are up.

## Frost Mage
Chosen automatically with most points in Frost. Checked against SixtySim (17/0/34) and MythicSim (14/5/32) at level 60 against a raid boss. Per 1 spell damage: 1% hit about 16 (cap 17%, Precision counted; a miss also loses its Winter's Chill stack and proc chances), 1% haste about 11.7 at `/gm mana low`, 1% crit about 8.9 (Ice Shards makes a Frost crit 200%), Frost damage 0.86 (Arcane Missiles from Missile Barrage are the rest), spell piercing 2.3.

- With no measurements the weights are for a raid boss at 60 (2.5 min fights) and for one mob your level below 60 (25 sec fights, 20 sec between them). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts in those fights, not a fixed 3 minutes. Once the Measurements tab has 5 minutes of yours, your own fight length, downtime and spell mix take over.
- At 60, hit only matters against raid bosses: Precision alone covers dungeon and same-level mobs.

## Demonology Warlock
Chosen automatically with most points in Demonology. The demon is priced as part of your damage: it uses your spell hit and crit and 10% of your spell power, so hit and crit count for both of you. Checked against MythicSim (2/31/18 Shadow), Wowhead and ConquestCapped at level 60 against a raid boss. Per 1 spell damage, Shadow variant (Succubus out): 1% crit about 10.2, 1% hit about 8.5 (cap 17%, Suppression counted), 1% haste about 6.2 at `/gm mana low`, Shadow damage 0.78, Fire 0.20. Fire variant (Imp out): 1% hit about 9.8, crit about 7.5, Fire damage 0.73.

- Pet auto attacks do 20% less since the Dec 2026 tuning; the figures above are from before it.
- The variant comes from the demon you have out, else from your talents (Improved Shadow Bolt / Improved Sayaad vs Improved Imp / Aftermath).
- With no measurements the weights are for a raid boss at 60 and for one mob your level below 60 (your demon tanks, you DoT and Drain Life; the demon is about 40% of your damage at 30). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead.
- Life Tap is your mana: Spirit adds to every tap, and solo the health you tap is a second bar, so Stamina is worth more than Spirit while leveling.

## Holy Priest
Chosen automatically with most points in Holy, or with `/gm profile holypriest`. 10 points = 1% of your score; heals never miss, so hit and expertise score 0.

- Your healing is split across your heals (from 40: Greater Heal, Renew, Heal, Flash Heal, Prayer of Mending, Prayer of Healing), each with its own base and share of healing power. Once the Measurements tab has seen your heals, your own mix takes over.
- Forever cuts a low rank's share of healing power 5% a level once you are 12 levels past it, so Heal rank 4 keeps about half its share at 60.
- With no measurements the weights are for a raid boss at 60 (3 min) and for one mob at a time below 60 (25 sec fights, 25 sec between them). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead (a dungeon is three 40 sec pulls per mana bar).
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts in those fights. Spirit counts Spiritual Guidance's healing power, regen while casting (Meditation) and between pulls.
- At 60 against a raid boss, per point of healing power at `/gm mana high`: mp5 about 1.27, Intellect 0.75, Spirit 0.72, crit rating 0.67 (Inspiration included), haste rating 0.53, Stamina 0.3.

## Discipline Priest
Chosen automatically with most points in Discipline, or with `/gm profile discipline`. 10 points = 1% of your score, shields included; heals never miss, so hit and expertise score 0. No sim publishes Discipline healing weights, so the split from Holy rests on the talents: checked against SixtySim's crit structure and the guides' stat orders.

- The Dec 2026 tuning raised low-rank shields, doubled Penance's base healing and made Soul Warding a 60% discount; the figures below are from before it.
- Power Word: Shield is a big part of your healing but takes only 10% of your healing power, so a point of healing power is worth less in % than for Holy (about +28 healing per 1% at 60, Holy about +20).
- Crit is worth more than for Holy: a crit heal also leaves a Divine Aegis shield, Renewed Hope adds crit on shielded targets, and Inspiration armors the tank.
- Intellect is above Spirit (no Spiritual Guidance). Intellect, Spirit and mp5 are priced over how long one mana bar lasts, as for Holy: a raid boss at 60, one mob at a time below 60, or with `/gm contexts on` a dungeon.
- Once the Measurements tab has seen your heals, your own spell mix takes over. If the game's meter shows no shields, the assumed shield share is kept.
- At 60 against a raid boss, per point of healing power at `/gm mana high`: mp5 about 1.26, crit rating 0.91, Intellect 0.81, haste rating 0.50, Spirit 0.46, Stamina 0.3.

## Shadow Priest
Chosen automatically with most points in Shadow, and on a priest with no talents yet (levels 1-9), or with `/gm profile shadow`. Checked against ForeverDB's simulator (9/0/42, 3 min), SixtySim (14/0/37) and MythicSim (17/0/34) at level 60 against a raid boss. Per 1 spell damage, with Meditation and `/gm mana low`: hit rating about 1.29 (cap 17%, Shadow Focus counted), crit rating 0.86 (every Shadow spell crits, ticks included; 200% in Shadowform), haste rating 0.36, Intellect 0.31, spell piercing 2.24.

- The Dec 2026 tuning raised Shadow Weaving (3% a stack) and Improved Mind Flay (18/25%); the figures above are from before it.
- Your damage is your rotation: Shadow Word: Pain and Devouring Plague kept up, Mind Blast and Shadow Word: Death on cooldown, Mind Flay in between (the wand before Mind Flay). Night Elves' Starshards count as Arcane.
- Mana decides Intellect. GearMeter reads your mana bar and regen while casting and works out whether a fight's rotation runs dry. If it does, Intellect, Spirit and mp5 are worth the spells they buy back: without Meditation Intellect can pass 2 spell damage (ForeverDB's sim says 3.85). If not, `/gm mana` (or your measured mana) sets them.
- With no measurements the weights are for a raid boss at 60 (3 min) and for one mob your level below 60 (25 sec fights, 20 sec between them, some wand finishing). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead. Intellect, Spirit and mp5 are priced over how long one mana bar lasts in those fights.
- A set named "shadow" or "dps" is used for this profile before one that only says "priest".

## Survival Hunter
Chosen automatically with most points in Survival, or with `/gm profile survival`. Checked against MythicSim's Survival weave (0/20/31, two-hander, Lone Wolf) at level 60 against a raid boss: per point of Agility, crit rating about 0.77, Intellect 0.63, expertise rating 0.47, haste rating 0.44, mp5 0.39, ranged AP 0.23, Strength 0.20; within 10% of MythicSim except expertise (lower) and Strength (higher), where the sims disagree on how much of a weave is melee.

- Your damage is split into your shots, your melee, your pet, hawks and traps, and each stat moves its own part: ranged AP your shots, pet and hawks; Strength only your melee; Attack Power on items both. Agility gives 2 ranged AP, 1 melee AP and crit.
- How much of it is melee comes from your talents: none of the melee kit (Predator's Edge, Strider Kick, Expose Prey) is about 12% of your own damage, the full kit weaved with a two-hander 36%, dual wielding or with Summon Hawk 90%. Once the Measurements tab has seen 5 minutes of yours, your own split takes over.
- Main hand, off hand and ranged weapon are all scored, and a two-hander is compared with a one-hander + off-hand pair. Dual-wielded white swings miss 19% more, so hit keeps some value past 8% when you dual wield.
- With no measurements the weights are for a raid boss at 60 (2.5 min, 8% hit, 6.5% expertise) and one mob your level below 60 (5% / 5%). With `/gm contexts on`, `/gm gear solo|dungeon|raid` picks the fight instead. Intellect, Spirit and mp5 are priced over how long one mana bar lasts in those fights.

## Checked against sims
Every damage profile's level 60 weights are compared with MythicSim's published stat weights (the Character tab shows the weights it ends up with). What that changed in 0.12:
- Level 60 caps are for raid bosses: 8% hit and 6.5% expertise for melee and hunters, 17% spell hit for casters. Leveling caps are unchanged (5% / 5% / 4%). Caps are fixed by the game, so they aren't settings.
- Crit is valued with the crit you already have; spell hit by your real chance to land a spell.
- Enhancement counts its spell damage (20-35% of the total), so spell damage and Intellect are worth more and the % shown on items is of all your damage.
- Affliction: hit and haste worth less. Destruction: Shadow Bolt build by default, Fire build with Incinerate. Feral and Combat: hit, expertise and haste re-tuned.
- Feral: Cat Form swings with your weapon's DPS, but Rip, Rake and Ferocious Bite don't use it, so 1 weapon DPS counts as 9.2 Attack Power (MythicSim), not 14. Weapons score lower for cats and the Character tab's weapon slice is smaller.
- Sims assume short raid fights where mana hardly matters; `/gm mana low` matches them.

## Healing (shaman)
Written for an off-spec healer: it reads the talents you actually have, so it works on Enhancement or Elemental points, not just Restoration ones. Chosen automatically with most points in Restoration, or with Enhancement points, a shield and healing gear on; otherwise pick it with `/gm profile healing`, which sticks even with a shield on.

- 10 points = 1% of your score. Heals never miss, so hit and expertise score 0.
- One cast heals for the spell's own base plus your healing power times the spell's share of it (Healing Wave's is about 86% — its 3 second cast / 3.5). The highest Healing Wave rank your level allows sets the base.
- `+healing` and `+spell power` both count; spell damage on its own scores nothing.
- Intellect is strong with Mental Quickness 2/2: 30% of it becomes healing power, on top of mana and spell crit.
- Mana weights are a judgment call, not sim output — there is no published Forever resto sim. `/gm mana low|normal|high` moves them.
- Not modeled: Chain Heal, overhealing, Healing Stream Totem, downranking. The Measurements tab can't help either: the game's meter reports damage, not healing.

## Holy Paladin
Chosen automatically with most points in Holy (31/5/15, 34/5/12 and the like), or `/gm profile holypaladin`. Checked against SixtySim's Holy weights for 1, 2 and 3 minute boss fights (within 15% per stat at 3 min, same order) and MythicSim's engine. Per 1 healing power, a level 60 Holy paladin on a raid boss at `/gm mana high`: mp5 about 1.2, crit rating 1.1, Intellect 0.9, haste rating 0.5, Spirit 0.3.
- 10 points = 1% of your score. Heals never miss, so hit and expertise score 0; spell damage on its own scores nothing.
- Four heals, each with its own share of healing power: Holy Light 71%, Flash of Light and Holy Shock 43%, Light's Vigil 14% on each of five. The mix is a guess (45/38/7/10 on a raid boss) until the game's meter has measured yours.
- Crit: Holy Power makes a crit heal 225%, Illumination refunds half a crit heal's base cost, Infusion of Light speeds up the next Holy Light. Part of a crit's extra is counted as overhealing.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts: a 3 minute boss at 60, a few short fights below it (`/gm contexts on` and `/gm gear solo|dungeon|raid` pick the fight). Spirit is the weakest mana stat: only Reverence's 30% keeps running while you cast.
## Retribution Paladin
Chosen automatically with most points in Retribution (12/8/31 and the like) or with no talents yet, or `/gm profile retribution`. Scores are in Attack Power; 10 points = 1% of your score.
- Two builds that talents can't tell apart. **Seal of Command** on a slow two-hander: nearly all your damage grows with weapon damage and Attack Power. Per 1 Attack Power at 60 on a raid boss: haste rating 2.5, Strength 2.2, crit rating 1.9, weapon DPS 14; spell damage about 0.5. **Seal of Righteousness** (twisting with Seal of Fury, or the Shockadin): spell damage is worth about 4.4 Attack Power, Intellect about 4 (Champion of the Light), crit and haste rating about 4.2-4.5.
- The build comes from your measured seal damage once the Measurements tab has some; before that, no Seal of Command talent, Holy Shock, or a main hand faster than 2.4 sec means Seal of Righteousness.
- Checked against ForeverDB's Seal of Command sim (haste, Strength, crit within 10%) and SixtySim's twisting sim (expertise, haste, spell damage, crit, Agility within 10%; Intellect 30% over SixtySim's own number).
- Hit: 8% on a raid boss; past that, hit still lands Consecration up to 17%, worth a little. Expertise counts against the boss's 6.5% dodge.
- Crit: seals, Judgement and swings crit for 200%. Vengeance makes crit worth more while its stacks build: short fights and low crit.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts (a 3 minute boss at 60, a few short fights below it).
- Not modeled: Blessing of Kings (Strength reads 2.2 Attack Power, not 2.4), armor penetration, Seal of the Crusader.

## Protection Paladin
Chosen automatically with most points in Protection (0/35/16 and the like), or when a paladin has a shield on and Righteous Fury up, whatever the talents (a Holy paladin with a shield and no Righteous Fury stays Holy). Or `/gm profile protpaladin`. Your score = 45% survival + 55% threat by default (`/gm tank <survival %>`); 10 points = 1% of your score.

Righteous Fury multiplies all threat by 1.8 and Holy threat by another 1.9, so spell damage is your main threat stat: Holy Shield, Seal of Fury, Holy Strike, Consecration and Judgement all grow with it. Checked against SixtySim's threat weights (Nov 2026). At level 60 on a raid boss, per 1 spell damage of threat: expertise rating 1.8, crit rating 0.6, Strength 0.6, haste rating 0.4, Agility 0.3, Attack Power 0.3.

- Caps at 60 vs bosses: 8% hit for swings, Holy Strike and Judgement, 17% for Holy Shield and Consecration (hit past 8% keeps only that part of its value), 6.5% expertise, Defense 440 (each point below it is worth 15 Stamina). Below 60: 5% hit, 5% expertise, no defense cap.
- Block chance adds threat (more Holy Shield hits and Reckoning swings) as well as survival. Dodge and parry count at half their on-paper value.
- Mana stats are priced over one mana bar, less what Shield Specialization's block refunds give back: with 2/2 on a boss they score little.
- A dungeon pull counts three mobs on you, so Consecration and blocks are worth more there (`/gm contexts on`, `/gm gear dungeon`).

## Balance Druid
Chosen automatically with most points in Balance (38/0/13, 41/0/10 and the like), on a druid with no talents yet (no Cat Form before 20, you level on Wrath), or `/gm profile balance`. Scores are in spell power; 10 points = 1% of your score.
- Per spell power at 60 on a raid boss: hit rating about 1.2, haste rating 0.9, crit rating 0.7, Intellect 0.2-0.3. Checked against MythicSim's 38/0/13 sim (hit 1.16, haste 1.00, crit 0.71, Intellect 0.21), within 15%.
- Spell damage: Starfire and Moonfire are Arcane (about 62-67% of what spell damage adds on a boss), Wrath, Insect Swarm and Hurricane Nature. School-only spell damage counts for its part only; your measured spell mix replaces the split.
- Hit cap: 16% on a raid boss (a spell lands 99% at most), 5% on dungeon mobs, 3% on your level. Nature's Reach gives 4%. A missed Wrath also loses its Eclipse charges, so hit is worth a little more than one cast.
- Crit: every spell crits, DoT ticks too; with Vengeance for 200%. Nature's Grace counts the haste a crit buys.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts (a 2 minute boss at 60, a few short fights below it). Spirit only counts while casting through Reflection.
- Not modeled: Dreamstate, Innervate, Moonkin Aura's value to the raid.
- The 25 Nov 2026 hotfix renamed Improved Wrath to Starlight Wrath and Improved Moonfire to Moon and Stars; the profile reads either name.

## Restoration Druid
Chosen automatically with most points in Restoration (11/0/40, 18/0/33 and the like), or `/gm profile restodruid`. 10 points = 1% of your score; heals never miss, so hit and expertise score 0, and spell damage on its own scores nothing. Checked against SixtySim's Restoration weights (1 boss, 3 min): with SixtySim's own mana pressure and no overhealing, Spirit, Intellect and crit land within 15% in the same order (mp5 > Spirit > Intellect > healing power > crit).
- Your heals: Healing Touch (rank 10 on a raid boss), Regrowth, Swiftmend and Rejuvenation, about 58/17/13/12 on a raid boss (SixtySim's mix); in a dungeon Rejuvenation on the group, Wild Growth and some Tranquility join in. Heal-over-time ticks crit in Forever. Once the game's meter has seen your heals, your own mix takes over.
- Spirit is your best mana stat: Bloom heals for your Spirit whenever a Rejuvenation or Regrowth runs out, Living Spirit adds 15%, Reflection keeps half its regen while you cast, and Innervate is 5x Spirit regen for 20 sec.
- Intellect, Spirit and mp5 are priced over how long one mana bar lasts: a 3 minute boss at 60, a few short fights below it (`/gm contexts on` and `/gm gear solo|dungeon|raid` pick the fight).
- At 60 against a raid boss, per point of healing power at `/gm mana high`: mp5 about 1.1, Spirit 0.9, haste rating 0.65, Intellect 0.6, crit rating 0.5, Stamina 0.3.

## Picking a profile, and seeing all of them at once
- **Shift-click the minimap button** for a menu of every profile your class has, plus Auto. The icon's tooltip lists all its clicks.
- **Items you can't use** show a note instead of a score: "your class can't wear Plate", "your class can't use Two-Handed Axes", or "your class can't use this item" for class-only items ("Classes: Paladin").
- **Hold Shift over an item** and the breakdown panel now also scores that item on your class's other profiles, so a healing ring can show its healing value without leaving your damage profile. Profiles that can't use the item say so instead of scoring it.
- Each profile's character and weights are cached, so showing four of them costs about the same as showing one.

## Equipment sets
If you keep equipment sets, each profile is judged against **its own set** rather than
whatever you happen to be wearing. Scoring a healing ring against your damage gear is the
wrong comparison: it reads your spell power from a mace you would never heal in.

- Sets are matched by name. Anything with *heal*, *resto* or *holy* in it goes to the
  healing profile; *tank*, *prot*, *def* or *shield* to Enhancement Tank and Protection;
  *dps*, *damage* or *dmg* to the damage profiles. Your profile's own words count too, so
  a set called "Enhancement" finds the Enhancement profile.
- `/gm gearset` lists your sets and which profile picked which.
- `/gm gearset <profile> <set name>` binds one by hand, and `/gm gearset <profile> auto`
  gives it back to the name matching.
- A slot your set doesn't name falls back to what you are wearing, which is what the game
  would leave there anyway. With no set that matches, the profile uses your worn gear and
  nothing changes.
- The tooltip's Shift breakdown shows which set each profile used, and the Character tab
  says so at the top when the numbers are not from the gear you have on.
- **What is read from the set itself:** every item's stats, hit, expertise, defense, block
  value, spell power, healing, armor, Stamina, Attack Power, and any crit the items state
  outright (percent or rating). Strength becomes Attack Power at the rate the profile
  already states. Hit and expertise matter most here because they have a hard cap, and
  both are rebuilt from the set's own items rather than carried over.
- **Crit from the set is now derived in full**, including what its Agility or Intellect
  buys at your class's own rate. A caster profile reads crit off Intellect and a physical
  one off Agility, the same split the game makes. Forever uses the vanilla figures, not
  the 2.0 ones, which matters most for Hunters (53 Agility per 1% crit at 60, not the 33
  every post-TBC table quotes):

  | Class | Agility per 1% crit | Intellect per 1% spell crit |
  |---|---|---|
  | Warrior | 20 | — |
  | Rogue | 29 | — |
  | Hunter | 53 | — |
  | Shaman | 20 | 59.2 |
  | Druid | 20 | 60 |
  | Warlock | 20 | 60.6 |
  | Mage | 19.44 | 59.5 |
  | Priest | 20 | 59.5 |
  | Paladin | 19.77 | 54 |

  All of these scale down below level 60, like the ratings do.
- **Still read from the character sheet, not the set:** your mana pool, and your dodge and
  parry percentages. Enchants are stripped from every item, worn gear included, so
  comparisons are enchant-blind on both sides.
- The character pane overlay is the exception: it annotates the items you actually have
  equipped, so it stays on your worn gear.
- **Random-suffix items** ("of the Channeler", "of the Whale") are resolved from where the
  item actually sits, not from its item ID. An ID alone names only the *base* item, so
  everything the suffix grants would be invisible and the set would be scored as a far
  weaker item than you own. If the set's item is the one already in that slot, the worn
  link is used, since it is the same item with its full stats.
- **Hovering the set's own item** while it waits in your bags and something else is worn
  in that slot compares it against what you have on (the tooltip says "what you have on"),
  not against itself, which would always read 0%. Hit, expertise and defense caps are
  counted as the set with your worn item in that slot.
- **Sets left in the bank.** The game only knows an item's stats once it has loaded it, and
  a set sitting in the bank often hasn't been. GearMeter asks the game to load it and
  says so meanwhile — `/gm gearset` marks the set "N slots not loaded yet" and the
  Character tab says the same in red. It never quietly fills an unreadable slot from the
  gear you have on, because a baseline that is half one set and half another is worse than
  either. If none of the set can be read it uses your worn gear whole and tells you. When
  the data arrives the scores refresh on their own; visiting the bank once makes it stick.

## Two-handers versus main-hand + off-hand
A two-hander and a one-hander + off-hand are rival **layouts**, not rival slots. Judging
one slot at a time got this wrong in both directions: an off-hand scored against an empty
slot 17 looked free while you were holding a staff, and profiles flatly refused to compare
the other layout at all ("one-hander/off-hand, skipped (2H build)").

Now the whole layout is priced:

- Hovering a one-hander or off-hand while you hold a two-hander searches for the partner
  the other hand would need, and scores **both together** against the two-hander.
- The partner is looked for in what your bank held the last time you had it open, then
  your bags, then what you already have on. The tooltip says which.
- The score always assumes the **realistic** layout. Quoting the bare-handed number —
  an off-hand with no weapon in your main hand — would wildly overstate the loss when a
  main-hand is sitting in your bags. The partner is always named: loudly when the pair
  beats your two-hander, quietly ("scored paired with X") when it does not, so the figure
  is never one that silently assumes a swap you were not told about.
- The Shift breakdown describes the whole layout against the whole layout, so a swap that
  costs you 8.4 weapon DPS says 8.4, not the two-hander's full 23.7.
- Forever's shaman tree has no Dual Wield talent, so for Enhancement (and every profile
  but the dual-wield ones) the partner is a shield or a held off-hand item, never a second
  weapon. A strong main-hand plus a statted shield really can beat a weak two-hander, and
  the addon will now tell you so.
- Hovering a two-hander already accounted for losing your off-hand, and still does.

The bank is only readable while the bank window is open — the client drops it otherwise —
so GearMeter takes a copy each time you visit and uses that afterwards.

## What actually hit you (and what you hit)
The combat log is closed to addons in Forever, but UNIT_COMBAT is a plain unit event and
still works. It reports every incoming swing as a dodge, parry, block, miss or hit, so the
Measurements tab can show what *happened* rather than what your character sheet says *would*
happen. A 4.5% dodge chance tells you nothing about whether anything is swinging at you.

- **Incoming:** attacks taken per fight, and how many you dodged, parried, blocked, or
  that simply missed. Compared against your sheet's dodge + parry so the gap is visible.
- **Your own hits**, counted on your current target: swings, crit rate, biggest hit,
  biggest crit, and how often the mob avoided you. Counted only solo (outside dungeons
  and raids, no group, no pet out): the game doesn't say whose hit landed on your target,
  so in a group everyone's hits would count as yours. Counts from earlier versions,
  which could hold other players' hits, are dropped.
- **Improved Stormstrike is priced from this.** It resets off *your* dodges and parries, so
  to a damage build it is worth exactly as much as things actually swing at you. With no
  measurement the damage profiles value it at zero rather than assuming you are tanking;
  the tank profiles still price it from their own model.

`/gm probe` reports what the game's damage meter is willing to tell us.

## When the game patches
The addon records the game build it last saw. When that changes it says so at login, names
the old and new build, and points you at the Character tab — the profile baselines were
researched against the older one. Talent renames and value changes are detected separately
and reported the same way.

Your own combat measurements are **not** cleared by a patch and still override the
researched baseline. A patch does not make what you recorded about your own play untrue.

## Mana, buffs and healing measured from your play
Phase 3 of the dynamic weights. These are recorded after each fight and feed the weights.

- **Mana.** How much mana limits you is measured, not set: mana left when a fight ends, time spent under 20%, and how much you had to get back before the next fight. Fight length is deliberately *not* part of it — blowing your bar to kill something fast is a short fight and a mana problem at the same time. `/gm mana auto` (default) or `low|med|high` to pin it yourself.
- **Buff uptime.** Measured Shield Block uptime sets what block value is worth to a Protection Warrior (it used to be a hardcoded 70%), and Flurry, Lightning Shield and Heating Up do the same for their profiles.
- **Healing.** If the game's meter reports healing on your client, healing that doesn't grow with your gear (totems, Water Shield) lowers what healing power is worth.
- **Fight length and the gap between fights** are recorded (the Measurements tab shows combat time, fights and time per fight). Mana deliberately does not use them: a fast kill that empties your bar is a short fight and a mana problem at once.

The Character tab lists model vs measured vs used for every one of these.

## Weights that follow how you play
GearMeter records where your damage comes from, per character. From 0.13 those measurements adjust your weights:

- **What is adjusted:** which school your spell damage is (Shadow / Fire / Nature ...), your pet's or demon's share, and for Enhancement the spell share. Crit, hit and haste values stay model-based (the game's meter has no hit or crit counts).
- **When:** nothing under 5 minutes of combat, then gradually, fully from 30 minutes. Past 3 hours old data is halved, so recent play counts more.
- The Character tab lists model vs measured vs used. `/gm log apply off` goes back to the model only.

## Character pane
Open your character window (C): each equipped slot shows how much of your score you'd lose if it were empty, as a plain "12.3%" (a negative one, an item that costs you more than it gives, shows "-1.2%"), and mousing over any slot lights coloured borders on all of them at once (red = weak, amber = ok, green = strong; weapons and empty slots aren't coloured). Borders stay off until you hover. A green glow and "+X%" mean a bag item beats that slot. The panel under the window (beside it if there is no room below) lists bag upgrades, with the same "GearMeter ([icon] spec)" title as the tooltip (drag it to move it). Hovering an equipped item shows a verdict: red **! Upgrade** (weak slot, or a bag item beats it), or a yellow/green ✓ **Keep**. How slots are ranked weak/ok/strong:
- **Adjusted**: each item vs. what its slot normally gives (a wrist is about half of a chest), so it shows which slot is most worth replacing.
- **Raw**: plain % of your score; small slots usually come last.
Hovering an equipped item shows what it's worth: N% of your score (M points). `/gm doll on|off|adjusted|raw`.

## Minimap button
Left-click opens the GearMeter window, right-click turns the character pane numbers on or off, drag moves it around the minimap. Works with minimap button collector addons. `/gm minimap off` hides it. The icon is a plain gold gauge with a needle on a dark field, so it stays readable at minimap size.

## Measurements tab
GearMeter measures how you actually play (damage sources from the game's own damage meter after each fight, buff uptime, mana) and adjusts your weights to it. The tab shows what hit you, your own hits (solo only), whether item scores are adjusted yet, and combat time, fights and time per fight with a confidence level. The measured damage split ("Where your damage really comes from": white hits, weapon attacks, spells by school, pet, totems, next to what the math assumes) is in the Character tab. `/gm log reset` clears this character.

## License
MIT — see [LICENSE](LICENSE).
