-- docs/profile-drafts/balance.lua: the 27 Nov skeleton, kept as found. SUPERSEDED: the profile
-- landed as PROFILES.balance in GearMeter.lua (#230); see balance.md, "Derivation, 3 Dec".
-- Only the rows outside PROFILES are proposed below, as comments.

------------------------------------------------------------------------
-- [1] the profile: NOT WRITTEN YET (plan in balance.md, "Model plan")
------------------------------------------------------------------------
-- PROFILES.balance = {
--   name = "Balance", class = "DRUID", tree = 1, unit = "spell power",
--   weapons = "caster", icon = "Spell_Nature_StarFall",
--   defaultCaps = SpellCaps, spSchool = 7, intCrit = 60,   -- 7 = Arcane, the larger share at 60
--   enc = { raid = {...}, dungeon = {...}, solo = {...} },  -- TODO
--   encounter = function(c) ... end,                        -- TODO: same rule as PROFILES.frost
--   parts = function(c, e) ... end,                         -- TODO: Wrath / Starfire / Moonfire / Insect Swarm / Hurricane
--   weights = function(c, manaW) ... end,                   -- TODO
--   talentHit = function(c) return ?? * c.t("Nature's Reach") end,  -- TODO: per-rank value unverified (4% total per Icy Veins)
-- }

------------------------------------------------------------------------
-- [2] AUTO (proposed; coordinate with the bear and restodruid drafts)
------------------------------------------------------------------------
--     DRUID   = { "balance", "feral", "restodruid" },  -- use false for restodruid if it lands later
-- Bear: in ActiveProfile, after picking the key, the same way the warrior shield check works:
--     if key == "feral" and <in Bear Form> then key = "bear" end
-- No talents yet: the fallback (`or 2`) keeps Feral. Since leveling is often Balance, choosing
-- tree 1 for DRUID is a product call.

------------------------------------------------------------------------
-- [3] ORDER: put "balance" before "feral" (tree order inside the class)
------------------------------------------------------------------------

------------------------------------------------------------------------
-- [4] SCHOOLS: add Moonfire and Starfire to Arcane; add Insect Swarm and Hurricane to Nature
--     (Wrath is already under Nature).
-- [5] WATCH.balance = { { "player", "Eclipse" }, { "player", "Nature's Grace" }, { "player", "Clearcasting" } }
-- [6] INFO.balance: required before landing (TODO).
-- [7] TALENT_CHECKS.DRUID: TODO, after reading the live tooltips (Vengeance "by (%d+)%%" 100?).
------------------------------------------------------------------------
