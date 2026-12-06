-- run89: upgrade emote (#135). Looting (your own CHAT_MSG_LOOT, matched with the localized
-- LOOT_ITEM_SELF / LOOT_ITEM_SELF_MULTIPLE globals) or first-equipping an item that beats the
-- equipped one by >= upgradeEmoteMin % sends one public /e naming GearMeter and "+N% upgrade".
-- On by default, at most one per 10 minutes, never for a non-upgrade, never in combat, never
-- when switched off; /gm emote test sends one on demand.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local H = dofile("./harness.lua")
local UI = H.uiMock()
-- the emote waits for the next world click (#162); a test click right after each trigger
local wf = {}
WorldFrame = { HookScript = function(_, ev, fn) wf[ev] = wf[ev] or {}; table.insert(wf[ev], fn) end }
local function click() for _, fn in ipairs(wf.OnMouseDown or {}) do fn(WorldFrame, "LeftButton") end end
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end }
local now = 100000
time = function() return now end
local sent = {}
C_ChatInfo = { SendChatMessage = function(text, kind) sent[#sent + 1] = { text = text, kind = kind } end }
SendChatMessage = function() error("used the deprecated global instead of C_ChatInfo.SendChatMessage") end
InCombatLockdown = function() return false end
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run89 FAIL: " .. msg, 0) end end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|cff1eff00|Hitem:" .. id .. ":0|h[" .. id .. "]|h|r"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", "Leather", { "Equip: +6 Attack Power.", "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", "Leather", { "+20 Attack Power", "+10 Agility", "+5 Stamina" })
local big2 = item(7759, "INVTYPE_HAND", "Leather", { "+22 Attack Power", "+10 Agility", "+5 Stamina" })
local big3 = item(7760, "INVTYPE_HAND", "Leather", { "+21 Attack Power", "+10 Agility", "+5 Stamina" })
local function loot(link, n)
  local msg = n and LOOT_ITEM_SELF_MULTIPLE:format(link, n) or LOOT_ITEM_SELF:format(link)
  H.fire("CHAT_MSG_LOOT", msg, "", "", "", "Tester")
  click()
end
local function clear() sent = {} end
local function expire() now = now + 601 end

-- defaults
ok(DB.upgradeEmote == true, "upgradeEmote is not on by default")
ok(DB.upgradeEmoteMin == 1, "upgradeEmoteMin default is not 1: " .. tostring(DB.upgradeEmoteMin))

-- "+N% upgrade": one decimal under 10, a whole number from 10 up
ok(Q.EmotePct(2.345) == "+2.3%", "2.345 -> " .. Q.EmotePct(2.345))
ok(Q.EmotePct(1) == "+1.0%", "1 -> " .. Q.EmotePct(1))
ok(Q.EmotePct(12.4) == "+12%", "12.4 -> " .. Q.EmotePct(12.4))
ok(Q.EmotePct(9.97) == "+10%", "9.97 -> " .. Q.EmotePct(9.97))

-- templates: every one says "+N% upgrade" and GearMeter; loot wording only on loot, equip only on equip
local n = #Q.EMOTES
ok(n == 6, "expected 6 templates, got " .. n)
local seen = { loot = {}, equip = {} }
for _, kind in ipairs({ "loot", "equip" }) do
  for i = 1, n do
    local t = Q.EmoteText(kind, big, 12.4, "Enhancement", i)
    if t then
      seen[kind][i] = true
      ok(t:find("+12% upgrade", 1, true), kind .. " template " .. i .. " lacks '+12% upgrade': " .. t)
      ok(t:find("GearMeter", 1, true), kind .. " template " .. i .. " lacks GearMeter: " .. t)
      ok(t:find("|Hitem:", 1, true), kind .. " template " .. i .. " lacks the item link: " .. t)
      ok(not t:find("%s", 1, true) and not t:find("{", 1, true), kind .. " template " .. i .. " has a placeholder left: " .. t)
      if kind == "loot" then ok(not t:find("^equips"), "equip wording on loot: " .. t) end
      if kind == "equip" then ok(not t:find("^just looted"), "loot wording on equip: " .. t) end
    end
  end
end
ok(seen.loot[1] and not seen.equip[1], "template 1 (just looted) must be loot-only")
ok(seen.equip[2] and not seen.loot[2], "template 2 (equips) must be equip-only")
for i = 3, 6 do ok(seen.loot[i] and seen.equip[i], "template " .. i .. " must fit both") end
ok(Q.EmoteText("equip", big, 3.21, "Enhancement", 2) == "equips " .. big .. ": a +3.2% upgrade for Enhancement, per GearMeter.",
  "template 2 text: " .. tostring(Q.EmoteText("equip", big, 3.21, "Enhancement", 2)))
ok(Q.EmoteText("loot", big, 3.21, "Enhancement", 1) == "just looted " .. big .. " \226\128\148 GearMeter says it's a +3.2% upgrade!",
  "template 1 text: " .. tostring(Q.EmoteText("loot", big, 3.21, "Enhancement", 1)))
local rnd = Q.EmoteText("loot", big, 5, "Enhancement")
ok(rnd and rnd:find("+5.0% upgrade", 1, true), "random pick: " .. tostring(rnd))

-- loot pattern: built from the localized globals, self only, single and multiple
ok(Q.LootLink(LOOT_ITEM_SELF:format(big)) == big, "single loot not matched")
ok(Q.LootLink(LOOT_ITEM_SELF_MULTIPLE:format(big, 3)) == big, "multiple loot not matched")
ok(Q.LootLink("Bob receives loot: " .. big .. ".") == nil, "someone else's loot matched")
local en1, en2 = LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE
LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "Vous recevez le butin : %s.", "Vous recevez le butin : %sx%d."
Q.lootPats = nil
ok(Q.LootLink("Vous recevez le butin : " .. big .. ".") == big, "localized (frFR) loot not matched")
ok(Q.LootLink("You receive loot: " .. big .. ".") == nil, "English matched on a French client: pattern is hardcoded")
LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = en1, en2
Q.lootPats = nil

-- loot an upgrade: one public emote with the item link and the tooltip's pct
E[10] = plain
A.Invalidate()
local r = A.CompareItem(big)
ok(r and r.pct and r.pct >= 1, "setup: big is not a >=1% upgrade over plain: " .. tostring(r and r.pct))
clear(); loot(big)
ok(#sent == 1, "loot upgrade sent " .. #sent .. " emotes")
ok(sent[1].kind == "EMOTE", "not an EMOTE: " .. tostring(sent[1].kind))
ok(sent[1].text:find(big, 1, true), "emote lacks the item link: " .. sent[1].text)
ok(sent[1].text:find(Q.EmotePct(r.pct) .. " upgrade", 1, true), "emote pct differs from the tooltip's " .. Q.EmotePct(r.pct) .. ": " .. sent[1].text)
ok(not sent[1].text:find("^equips"), "equip wording on loot")

-- throttle: one per 10 minutes, automatic or not
clear(); loot(big2)
ok(#sent == 0, "second emote inside 10 min")
now = now + 599; loot(big2)
ok(#sent == 0, "emote at 9m59s")
now = now + 2; loot(big2, 2)
ok(#sent == 1, "no emote after 10 min (multiple-loot message)")

-- threshold
expire(); clear()
DB.upgradeEmoteMin = r.pct + 1
loot(big)
ok(#sent == 0, "emote below upgradeEmoteMin")
DB.upgradeEmoteMin = 1

-- never for a non-upgrade, never someone else's loot, never in combat
E[10] = big2; A.Invalidate(); clear()
loot(plain)
ok(#sent == 0, "emote for a downgrade")
E[10] = plain; A.Invalidate()
H.fire("CHAT_MSG_LOOT", "Bob receives loot: " .. big .. ".", "", "", "", "Bob")
ok(#sent == 0, "emote for someone else's loot")
InCombatLockdown = function() return true end
loot(big)
ok(#sent == 0, "emote in combat")
InCombatLockdown = function() return false end
loot(big)
ok(#sent == 1, "a skipped (combat) emote must not start the throttle")

-- off switch
expire(); clear()
DB.upgradeEmote = false
loot(big)
ok(#sent == 0, "emote while switched off")
DB.upgradeEmote = true

-- an item that already had its loot emote does not emote again when first equipped
expire(); clear()
E[10] = plain; Q.Snapshot(); E[10] = big
Q.Flush(); click()
ok(#sent == 0, "loot-emoted item emoted again on equip")

-- first equip: equip wording, once per item ID
expire(); clear()
E[10] = plain; Q.Snapshot(); E[10] = big3
Q.Flush(); click()
ok(#sent == 1, "first equip of an upgrade sent " .. #sent .. " emotes")
ok(sent[1].text:find(big3, 1, true), "equip emote lacks the link: " .. sent[1].text)
ok(not sent[1].text:find("^just looted"), "loot wording on equip: " .. sent[1].text)
expire(); clear()
Q.Snapshot(); E[10] = plain; Q.Flush(); click()     -- back to the worse pair: a downgrade
ok(#sent == 0, "emote on a downgrade swap")
expire(); clear()
Q.Snapshot(); E[10] = big3; Q.Flush(); click()      -- big3 again: not its first equip
ok(#sent == 0, "emote on a repeat equip")
ok(DB.emoteSeen and DB.emoteSeen["Tester-PvE"] and DB.emoteSeen["Tester-PvE"][7760],
  "equipped item ID not saved per character in SavedVariables")
-- gear worn at login counts as already seen
E[10] = big2
H.fire("PLAYER_ENTERING_WORLD")
ok(Q.Seen()[7759], "gear worn at login not marked seen")
-- another character has its own list
DB.emoteSeen["Tester-PvE"] = nil
ok(not Q.Seen()[7760], "seen list not per character")

-- /gm emote: on/off/threshold, and test (real equipped item, ignores throttle, threshold and off)
UI.slash("emote off"); ok(DB.upgradeEmote == false, "/gm emote off")
UI.slash("emote 2.5"); ok(DB.upgradeEmoteMin == 2.5, "/gm emote 2.5 -> " .. tostring(DB.upgradeEmoteMin))
clear(); now = now + 1
DB.upgradeEmoteLast = now
UI.slash("emote test")
ok(#sent == 1, "/gm emote test sent " .. #sent)
ok(sent[1].kind == "EMOTE" and sent[1].text:find("|Hitem:", 1, true), "test emote lacks an equipped item link: " .. tostring(sent[1].text))
-- random template pick: every test emote must show the item (CI flaked on the itemless one)
for _ = 1, 60 do
  clear(); UI.slash("emote test")
  ok(sent[1] and sent[1].text:find("|Hitem:", 1, true), "test emote lacks an equipped item link: " .. tostring(sent[1] and sent[1].text))
end
UI.slash("emote on"); ok(DB.upgradeEmote == true, "/gm emote on")
DB.upgradeEmoteMin = 1

-- settings window: a checkbox and a threshold box
UI.slash("")
A.SetTab(1); A.RefreshWindow()
local cb = _G.GearMeterOptEmote
ok(cb, "no GearMeterOptEmote checkbox in settings")
UI.check(cb, false); ok(DB.upgradeEmote == false, "unticking the emote box did not switch it off")
UI.check(cb, true); ok(DB.upgradeEmote == true, "ticking the emote box did not switch it on")
ok(not _G.GearMeterOptEmoteMin, "emote threshold row should be gone from settings")
local lbl = cb.lbl
ok(lbl and lbl:GetText() == "Emote upgrades", "emote checkbox label: " .. tostring(lbl and lbl:GetText()))

-- an item the client hasn't cached yet (GetItemInfo nil): retried once a second later
DB.upgradeEmote = true; DB.upgradeEmoteMin = 1
expire(); clear(); timers = {}
E[10] = plain; A.Invalidate()
local realGII = C_Item.GetItemInfo
C_Item.GetItemInfo = function(l) if l:find("item:7760", 1, true) then return nil end return realGII(l) end
loot(big3)
ok(#sent == 0, "uncached item emoted before it loaded")
ok(#timers == 1, "no retry scheduled for an uncached item: " .. #timers)
C_Item.GetItemInfo = realGII
timers[1].fn(); click()
ok(#sent == 1, "retry after the item loaded sent " .. #sent)

print("run89: upgrade emote OK")
