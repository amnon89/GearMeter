local H = dofile("./harness.lua")
tinsert = table.insert; tremove = table.remove; wipe = function(t) for k in pairs(t) do t[k]=nil end return t end
UISpecialFrames = {}
local I, E, T = H.items, H.equipped, H.talents
GetItemInfoInstant = function(link) local id = link:match("item:(%d+)"); return tonumber(id), "Armor", I[id].sub, I[id].loc end
local function item(id, loc, sub, lines) I[tostring(id)] = lines; I[tostring(id)].loc=loc; I[tostring(id)].sub=sub; return "|Hitem:"..id..":0|h["..id.."]|h" end
local A = __EC_ALL()
local function clean(x) return (tostring(x):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end
GetSpellBonusHealing = function() return 180 end
function GetCritChance() return 12 end
-- the user: Enhancement talents, healing
for k,v in pairs({["Mental Quickness"]=2,["Ancestral Knowledge"]=5,["Thundering Strikes"]=5,["Mindfulness"]=3,["Tidal Focus"]=5,["Mental Dexterity"]=3,Flurry=5,Stormstrike=1}) do T[k]=v end
H.set("SHAMAN","Dwarf",40,500,90)
E[16] = item(1,"INVTYPE_WEAPONMAINHAND","One-Handed Maces",{"Main Hand","(20.0 damage per second)","Equip: Increases damage and healing done by magical spells and effects by up to 20."})
E[17] = item(2,"INVTYPE_SHIELD","Shields",{"Shield","800 Armor","+5 Stamina"})
A.HandleSlash("profile healing")
local key, prof, man = A.ActiveProfile(); print("profile:", key, "manual:", tostring(man))
local c = A.GetChar(prof); local w, D = A.Weights(key, prof, c); local hc, ec = A.Caps(key, prof)
print(string.format("D=%.0f heal=%d caps hit=%s exp=%s", D, c.heal, tostring(hc), tostring(ec)))
for _, k in ipairs({"heal","int","spi","mp5","critp","sta","haster","critr","armor","sp","hitp"}) do
  print(string.format("  %-7s %7.2f score  (%5.2f per point of healing)", k, w[k] or 0, (w[k] or 0)/w.heal)) end
-- parsing check on the three item shapes
local a = item(10,"INVTYPE_FINGER","Miscellaneous",{"Finger","Equip: Increases healing done by up to 48 and damage done by up to 16 for all magical spells and effects."})
local b = item(11,"INVTYPE_FINGER","Miscellaneous",{"Finger","Equip: Increases damage and healing done by magical spells and effects by up to 22."})
local d = item(12,"INVTYPE_FINGER","Miscellaneous",{"Finger","Equip: Increases healing done by up to 55."})
local e = item(13,"INVTYPE_FINGER","Miscellaneous",{"Finger","Equip: Increases damage done by magical spells and effects by up to 30."})
for _, L in ipairs({a,b,d,e}) do local st = A.ParseItem(L); print(string.format("  parsed: heal=%s sp=%s", tostring(st.heal or 0), tostring(st.sp or 0))) end
E[11] = d
print("--- tooltip: +healing ring vs equipped"); H.hover(b)
print(clean(A.TabCharacter(key, prof, man, c, D, hc, ec)):sub(1,700))
print("--- weights tab"); print(clean(A.TabWeights(key, prof, c, w, hc, ec)):sub(1,500))
print("--- explain"); print(clean(A.ExplainItem(b)):sub(1,420))
print("errors", #A.Errs()); for _, e2 in ipairs(A.Errs()) do print(e2) end
