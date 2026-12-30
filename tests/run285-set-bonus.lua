-- Set bonuses count in the comparison: only the thresholds your piece count reaches, gained
-- or lost by the swap.
local H = dofile("./harness.lua")
local I, E = H.items, H.equipped
H.set("SHAMAN","Dwarf",56,300,40)
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, lines) I[tostring(id)] = lines; lines.loc=loc; lines.sub="Mail"; return "|Hitem:"..id..":0|h["..id.."]|h" end
local function set(id, loc, have, active)
  local t = { "Mail", "100 Armor", "Gladiator (" .. have .. "/5)", "  Helm", "  Chain" }
  local b = { "+20 Attack Power.", "+30 Attack Power.", "Chance on hit to gain 5% attack speed for 10 sec.", "+50 Attack Power." }
  for i, text in ipairs(b) do t[#t+1] = (i + 1 <= active and "Set: " or "(" .. (i + 1) .. ") Set: ") .. text end
  return item(id, loc, t)
end
local A = __EC_ALL()
local function plain(id, loc) return item(id, loc, { "Mail", "100 Armor" }) end
local function ap(res) return (res.descCand and res.descCand.ap or 0) - (res.worn.ap or 0) end

local helm, chest, legs = set(1,"INVTYPE_HEAD",0,0), set(2,"INVTYPE_CHEST",0,0), set(3,"INVTYPE_LEGS",0,0)
local p1, p5, p7 = plain(11,"INVTYPE_HEAD"), plain(15,"INVTYPE_CHEST"), plain(17,"INVTYPE_LEGS")

-- one piece worn, a second one: only the 2-piece
E[1], E[5], E[7] = helm, p5, p7
local r = A.CompareItem(chest, "enhancement")
assert(ap(r) == 20, "2-piece gain: " .. ap(r))
assert(#r.setNotes == 1 and r.setNotes[1].gain and r.setNotes[1].n == 2, "one gain note")

-- two worn, a third: only the 3-piece on top
E[5] = chest
r = A.CompareItem(legs, "enhancement")
assert(ap(r) == 30, "3-piece gain: " .. ap(r))

-- three worn (the tooltips drop the numbers), replacing one loses the 3-piece only
E[7] = legs
r = A.CompareItem(p7, "enhancement")
assert(ap(r) == -30, "3-piece loss: " .. ap(r))
assert(r.best < 0, "breaking a set bonus costs score")

-- set piece for set piece keeps the count: nothing changes
local legs2 = set(4,"INVTYPE_LEGS",3,3)
r = A.CompareItem(legs2, "enhancement")
assert(ap(r) == 0 and #r.setNotes == 0, "same count, no change")

-- a proc bonus is reported, not scored
local boots = set(5,"INVTYPE_FEET",3,3)
r = A.CompareItem(boots, "enhancement")
assert(ap(r) == 0 and #r.setNotes == 1 and not r.setNotes[1].counted, "proc listed, not counted")
-- a bonus to one spell is not general crit
local r2 = A.ParseItem(item(9, "INVTYPE_HEAD", { "Mail", "Storm (0/3)", "(2) Set: Increases the critical strike chance of your Lightning Shield by 5%." }))
assert(r2._set.lines[1].stats == nil, "spell-only crit counted as crit")
-- worth of a worn set piece includes the bonus lost by emptying its slot
local function worth(link)
  E[1], E[5], E[7] = link, chest, p7
  A.Invalidate()
  return A.DollData().rows[1].score
end
local bare, asSet = worth(p1), worth(helm)
local same = worth(item(19, "INVTYPE_HEAD", { "Mail", "100 Armor", "+20 Attack Power." }))
assert(asSet > bare and math.abs(asSet - same) < 1e-6, "worth with set bonus: " .. asSet .. " vs " .. same)
print("ok")
-- the reported case: Cord of Elements (The Elements 3/8) swapped for a Bloodmail Belt
-- loses the 3-piece spell bonus, whose line carries no number while active
local function elem(id, loc) return item(id, loc, { "Mail", "100 Armor", "The Elements (3/8)", "  Cord of Elements",
  "Set: +8 All Resistances.", "Set: Increases damage and healing done by magical spells and effects by up to 18.",
  "(4) Set: When struck in melee combat, has a 5% chance of Disarming the attacker for 4 sec.",
  "(6) Set: Restores 8 mana per 5 sec." }) end
E[1], E[5], E[7] = elem(21, "INVTYPE_HEAD"), elem(22, "INVTYPE_CHEST"), p7
E[6] = elem(23, "INVTYPE_WAIST")
local bloodmail = item(24, "INVTYPE_WAIST", { "Mail", "100 Armor", "Bloodmail Regalia (0/5)", "(2) Set: +10 Attack Power." })
r = A.CompareItem(bloodmail, "enhancement")
local lost = (r.worn.sp or 0) - (r.descCand.sp or 0)
assert(lost == 18, "3-piece spell bonus lost: " .. lost)
print("belt case ok: " .. r.best)
do -- 0.3% hit on the worn piece is part of the swap
  local keep = E[6]
  local function belt(id, hit) return item(id, "INVTYPE_WAIST", { "Mail", "100 Armor", "+5 Strength", hit }) end
  local prof = A.PROFILES.enhancement
  local other = belt(31)
  E[6] = belt(32, "Equip: Improves your chance to hit by 0.3%."); A.Invalidate()
  local lose = A.Sets.VsWorn(other, 6, prof)
  E[6] = belt(33); A.Invalidate()
  local even = A.Sets.VsWorn(other, 6, prof)
  assert(lose < even, "losing 0.3% hit should cost score: " .. lose .. " vs " .. even)
  E[6] = keep; A.Invalidate()
end
-- the "you have on now" number and the swap toast go through Equip.Score: same bonus counted
local prof = A.PROFILES.enhancement
local pct, notes = A.Sets.VsWorn(bloodmail, 6, prof)
local same = item(25, "INVTYPE_WAIST", { "Mail", "100 Armor" })
assert(pct and pct < 0, "losing the 3-piece should cost score, got " .. tostring(pct))
assert(math.abs(pct - A.Sets.VsWorn(same, 6, prof)) < 1e-6, "same loss for any non-set belt")
assert(#notes == 1 and not notes[1].gain and notes[1].n == 3, "one lost 3-piece note")
