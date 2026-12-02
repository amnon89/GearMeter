**GearMeter** tells you whether an item is an upgrade for your spec. Hover any item in WoW Forever and the tooltip shows a score and the estimated damage change against what you have equipped. It uses your actual level, talents and gear.

## What you get

**Tooltip score** for the hovered item against your equipped one. Hold **Shift** for a stat-by-stat breakdown.

**Bag marks** on items that are at least a 1% upgrade (threshold adjustable). Works with Baganator (its upgrade arrow and a corner % readout) and with the default bags.

**A window (`/gm`)** that explains the math instead of hiding it: your detected profile, current stat weights and recommended stat priority, which talents change the numbers, and a per-item Explain tab. Every option is in its Settings tab.

**Talent and racial aware.** Talents that change stat values and racial passives are counted automatically.

**Manual overrides** for any stat weight, if you disagree with the model.

## Reading the tooltip

    Upgrade: +12.4 score (+1.3% dmg)
    vs [your current item]

Every stat on both items is converted into one number, the **score**, so different stats can be added up. Higher is better. The % is the estimated change: damage for damage specs, overall tank value for the tank profile, healing for healers. Hold **Shift** while hovering to see what each stat difference does and how much score it is worth.

## Supported specs

Enhancement and Elemental Shaman, Shaman Healing, Enhancement tank, Feral Druid (cat), Affliction and Destruction Warlock, Combat Rogue, Beast Mastery Hunter, Protection Warrior, Fire Mage. More specs are coming.

The profile is picked from your class plus the talent tree with the most points (most points in Affliction = Affliction profile). Talents outside that tree still count where they matter. Force a profile with `/gm profile <name>`.

## What is not counted

**Enchants** (they stay on your old item), **set bonuses**, **"Use:" effects** and **chance-on-hit procs**. The tooltip tells you when an item has one.

**Hit and expertise above your cap.**

Items your class can't wear or wield are skipped.

## How it works, honestly

Each stat is turned into one number using per-spec weights that are checked against published sim weights. The conversions (Strength to AP, rating to %, talent effects) come from WoW Forever's talent data and stat guides. Where WoW Forever lets an addon measure anything (avoidance, crit and hit outcomes), your own play refines them. The game does not give addons a combat log, so everything else is modeled, and the window's Math tab labels which parts are estimates.

Big differences are reliable; a few score either way is a close call.

## Install

Unzip into `Interface/AddOns/` so you have `GearMeter/GearMeter.toc`. Restart the game (a /reload doesn't pick up new addons), and tick **Load out of date AddOns** if it is flagged. Type `/gm` to open the window, or `/gm help` for all commands.
