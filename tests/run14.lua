local H = dofile("./harness.lua")
local I, E, T = H.items, H.equipped, H.talents
local RANKS = {["Mental Dexterity"]={3,3},["Toughness"]={5,5},["Improved Stormstrike"]={2,2},["Reverberation"]={5,5},["Concussion"]={5,5},["Improved Reincarnation"]={2,2},["Improved Lightning Shield"]={3,3},["Spirit Weapons"]={1,1},["Stormstrike"]={1,1},["Anticipation"]={3,3},["Flurry"]={5,5}}
local TEXT = {
  ["Mental Dexterity"]="Increases your Attack Power by an amount equal to 100% of your Intellect.",
  ["Toughness"]="Increases your Stamina by 10%.",
  ["Improved Stormstrike"]="When you Stormstrike, you have a 40% chance to gain 50% mana regeneration while casting spells for 15 sec, and Stormstrike's cooldown has a 25% chance to reset each time you Dodge or Parry.",
  ["Reverberation"]="Reduces the cooldown of your Shock spells by 1 sec.",
  ["Concussion"]="Increases the damage done by your Lightning Bolt, Chain Lightning, and Earth Shock spells by 5%.",
  ["Improved Reincarnation"]="Reduces the cooldown of your Reincarnation spell by 20 min, increases your maximum health by 8%, and ...",
  ["Improved Lightning Shield"]="Increases the damage done by your Lightning Shield orbs by 15%.",
  ["Stormstrike"]="Instantly strike for 100% weapon damage",
  ["Flurry"]="Increases your attack speed by 30% for your next 3 swings after dealing a melee critical strike.",
}
local nodes = {}; for n in pairs(RANKS) do nodes[#nodes+1]=n end
C_Traits.GetTreeNodes = function() return nodes end
C_Traits.GetNodeInfo = function(_, n) return { ranksPurchased = RANKS[n][1], maxRanks = RANKS[n][2], entryIDs = { n }, activeEntry = { entryID = n } } end
C_TooltipInfo.GetTraitEntry = function(eid) if TEXT[eid] then return { lines = { { leftText = TEXT[eid] } } } end end
local A = __EC_ALL()
for _, r in ipairs(A.CheckTalents()) do print(r.name, r.status, r.live, r.expected) end
