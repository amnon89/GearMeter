tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()

-- Dog Training Gloves (WoW Forever): flat +20 Attack Power, plus a SEPARATE
-- conditional +30 Attack Power that only applies against Beasts. The bug: both
-- lines were matching the generic "^%+(%d+) Attack Power" pattern, summing to
-- unconditional player AP that isn't true against anything that isn't a beast.
local gloves = item(7756, "INVTYPE_HAND", "Leather", {
  "71 Armor",
  "Equip: +20 Attack Power.",
  "Equip: +30 Attack Power against Beasts.",
})
local st = A.ParseItem(gloves)
print("ap (unconditional):", st.ap)
assert(st.ap == 20, "unconditional AP should be exactly 20, got " .. tostring(st.ap))
assert(st._cond and #st._cond == 1, "should have exactly one conditional entry")
assert(st._cond[1].key == "ap" and st._cond[1].amt == 30 and st._cond[1].text == "Beasts",
  "beast-conditional AP should be captured as key=ap amt=30 text=Beasts")
print("conditional:", st._cond[1].key, st._cond[1].amt, st._cond[1].text)

-- make sure the conditional AP never leaks into a score
H.set("SHAMAN","Orc",60,2,0)
A.HandleSlash("profile enhancement")
local key, prof = A.ActiveProfile()
local c = A.GetChar(prof)
local w, D = A.Weights(key, prof, c)
local hc, ec = A.Caps(key, prof)
local v1 = A.ItemValue({ap=20}, {}, c, w, prof, 10, hc, ec)
local v2 = A.ItemValue({ap=20, _cond={{key="ap",amt=30,text="Beasts"}}}, {}, c, w, prof, 10, hc, ec)
print("value with ap=20 only:", v1)
print("value with ap=20 + conditional 30:", v2)
assert(v1 == v2, "conditional AP must not change the score: " .. tostring(v1) .. " vs " .. tostring(v2))

-- other wordings and OTHER stats, not just AP: "when/while fighting X", "while in <zone>",
-- "in <zone> only" -- generalized across any stat the PATTERNS table or a primary stat covers
local function cond1(st2) assert(st2._cond and #st2._cond == 1, "expected exactly one conditional entry"); return st2._cond[1] end

local g2 = item(77562, "INVTYPE_HAND", "Leather", { "Equip: +15 Attack Power when fighting Beasts." })
local st2 = A.ParseItem(g2)
assert(st2.ap == nil, "fully conditional item should have no unconditional ap")
local e2 = cond1(st2)
assert(e2.key == "ap" and e2.amt == 15 and e2.text == "Beasts")

local g3 = item(77563, "INVTYPE_HAND", "Leather", { "Equip: +12 Attack Power while fighting Beasts." })
local e3 = cond1(A.ParseItem(g3))
assert(e3.key == "ap" and e3.amt == 12 and e3.text == "Beasts")

-- Spell Power against a creature type (not Attack Power). "Spell Power" normally
-- fans out to BOTH sp and heal, so two conditional entries is correct here, not one.
local g4 = item(77564, "INVTYPE_TRINKET", "Miscellaneous", { "Equip: +10 Spell Power against Undead." })
local st4 = A.ParseItem(g4)
assert(st4.sp == nil and st4.heal == nil, "spell power against Undead must not count as plain spell power")
assert(st4._cond and #st4._cond == 2, "Spell Power fans out to sp + heal, both conditional")
for _, e in ipairs(st4._cond) do
  assert((e.key == "sp" or e.key == "heal") and e.amt == 10 and e.text == "Undead")
end

-- a primary stat, conditional on being in a zone
local g5 = item(77565, "INVTYPE_HAND", "Leather", { "Equip: +5 Agility while in Westfall." })
local st5 = A.ParseItem(g5)
assert(st5.agi == nil, "zone-conditional Agility must not count as plain Agility")
local e5 = cond1(st5)
assert(e5.key == "agi" and e5.amt == 5 and e5.text == "Westfall")

-- "in <zone> only" phrasing
local g6 = item(77566, "INVTYPE_HAND", "Leather", { "Equip: +8 Critical Strike Rating in Blackrock Depths only." })
local st6 = A.ParseItem(g6)
assert(st6.critr == nil)
local e6 = cond1(st6)
assert(e6.key == "critr" and e6.amt == 8 and e6.text == "Blackrock Depths")

-- make sure a perfectly normal, unconditional item is untouched by any of this
local normal = item(77567, "INVTYPE_HAND", "Leather", { "Equip: +20 Attack Power.", "+5 Agility" })
local stN = A.ParseItem(normal)
assert(stN.ap == 20 and stN.agi == 5 and stN._cond == nil, "unconditional item must parse exactly as before")

print("errors", #A.Errs())
print("OK run50")
