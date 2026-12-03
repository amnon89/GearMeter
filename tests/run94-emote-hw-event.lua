-- run94: upgrade emote waits for a hardware event (#162). WoW Forever blocks
-- SendChatMessage(..., "EMOTE") from an event handler ("Interface action failed because of an
-- AddOn"), so a loot/mail/equip upgrade queues the text and sends it from the player's next key
-- press (a keyboard frame that propagates every key) or world click (WorldFrame OnMouseDown hook).
-- One pending, newest wins, gone after 60 s; never sent in combat; /gm emote test stays immediate.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
local H = dofile("./harness.lua")
local UI = H.uiMock()
-- record keyboard calls on every frame the addon makes from here on
local kb = {}
local mockCF = CreateFrame
CreateFrame = function(...)
  local f = mockCF(...)
  rawset(f, "EnableKeyboard", function(self, v) kb[#kb + 1] = { f = self, call = "EnableKeyboard", v = v }; rawset(self, "__kb", v and true or false) end)
  rawset(f, "SetPropagateKeyboardInput", function(self, v) kb[#kb + 1] = { f = self, call = "Propagate", v = v }; rawset(self, "__prop", v and true or false) end)
  return f
end
local wf = {}
WorldFrame = { HookScript = function(_, ev, fn) wf[ev] = wf[ev] or {}; table.insert(wf[ev], fn) end }
local timers = {}
C_Timer = { After = function(d, fn) timers[#timers + 1] = { d = d, fn = fn } end }
local now = 100000
time = function() return now end
local sent = {}
C_ChatInfo = { SendChatMessage = function(text, kind) sent[#sent + 1] = { text = text, kind = kind } end }
local combat = false
InCombatLockdown = function() return combat end
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run94 FAIL: " .. msg, 0) end end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|cff1eff00|Hitem:" .. id .. ":0|h[" .. id .. "]|h|r"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", "Leather", { "Equip: +6 Attack Power.", "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", "Leather", { "+20 Attack Power", "+10 Agility", "+5 Stamina" })
local big2 = item(7759, "INVTYPE_HAND", "Leather", { "+22 Attack Power", "+10 Agility", "+5 Stamina" })
E[10] = plain; A.Invalidate()
local function loot(link) H.fire("CHAT_MSG_LOOT", LOOT_ITEM_SELF:format(link), "", "", "", "Tester") end
local function clear() sent = {}; timers = {} end
local function expire() now = now + 601 end
local function keys() return rawget(Q, "emoteKeys") end
local function press(key)
  local f = keys(); if not f or not f.__kb then return end   -- a frame without keyboard gets no keys
  local s = f:GetScript("OnKeyDown"); if s then s(f, key or "W") end
end
local function click()
  for _, fn in ipairs(wf.OnMouseDown or {}) do fn(WorldFrame, "LeftButton") end
end
local function idOf(l) return tonumber(l:match("item:(%d+)")) end

local r = A.CompareItem(big)
ok(r and r.pct and r.pct >= 1, "setup: big is not an upgrade")

-- the event itself sends nothing: queued, keyboard capture on, every key propagated
clear(); loot(big)
ok(#sent == 0, "loot upgrade sent from the event handler (blocked in game): " .. #sent)
ok(keys() and keys().__kb == true, "no keyboard capture while an emote is pending")
ok(keys().__prop == true, "keyboard frame does not propagate keys to the game")
ok(wf.OnMouseDown and #wf.OnMouseDown == 1, "WorldFrame OnMouseDown not hooked")
ok(DB.upgradeEmoteLast == nil, "throttle started before the emote was sent")
ok(not Q.Seen()[idOf(big)], "item marked seen before its emote was sent")

-- next key press sends exactly once, then capture is released
press("W")
ok(#sent == 1 and sent[1].kind == "EMOTE" and sent[1].text:find(big, 1, true), "key press did not send the emote: " .. #sent)
ok(sent[1].text:find("GearMeter", 1, true), "emote lost the GearMeter text")
ok(DB.upgradeEmoteLast == now, "throttle not started on send")
ok(Q.Seen()[idOf(big)], "sent loot emote did not mark the item seen")
ok(keys().__kb == false, "keyboard capture left on after sending")
press("W"); click()
ok(#sent == 1, "a second input sent again: " .. #sent)
ok(keys().__prop == true, "propagation switched off")

-- a world click sends too
expire(); clear(); Q.Seen()[idOf(big2)] = nil
loot(big2); ok(#sent == 0, "mail/loot sent before input")
click()
ok(#sent == 1 and sent[1].text:find(big2, 1, true), "world click did not send: " .. #sent)

-- newest wins: two upgrades before any input send one emote, for the second
expire(); clear()
loot(big); loot(big2)
press()
ok(#sent == 1 and sent[1].text:find(big2, 1, true) and not sent[1].text:find(big, 1, true), "newest did not win: " .. tostring(sent[1] and sent[1].text))

-- expiry: 60 s without input drops it and releases the keyboard
expire(); clear()
loot(big)
ok(keys().__kb == true, "not armed")
now = now + 61
press(); click()
ok(#sent == 0, "expired emote still sent")
ok(DB.upgradeEmoteLast < now - 60, "expired emote started the throttle")
-- the 60 s timer also releases capture without any input
expire(); clear(); loot(big)
ok(#timers == 1 and timers[1].d == 60, "no 60 s expiry timer: " .. #timers)
timers[1].fn()
ok(keys().__kb == false, "expiry timer left keyboard capture on")
press(); click(); ok(#sent == 0, "sent after the expiry timer")

-- combat: capture off on entering, nothing sent while in combat, back on after
expire(); clear(); loot(big)
H.fire("PLAYER_REGEN_DISABLED"); combat = true
ok(keys().__kb == false, "keyboard capture kept in combat")
click(); press()
ok(#sent == 0, "emote sent in combat")
combat = false; H.fire("PLAYER_REGEN_ENABLED")
ok(keys().__kb == true, "capture not restored after combat")
click()
ok(#sent == 1, "pending emote lost by combat: " .. #sent)
-- no keyboard calls while locked down
expire(); clear(); loot(big)
H.fire("PLAYER_REGEN_DISABLED"); combat = true
local nkb = #kb
now = now + 61; timers[1].fn()
ok(#kb == nkb, "keyboard API touched in combat")
combat = false; H.fire("PLAYER_REGEN_ENABLED")
press(); click(); ok(#sent == 0, "expired-in-combat emote sent")
ok(keys().__kb == false, "capture on with nothing pending")

-- switched off while pending: dropped
expire(); clear(); loot(big)
DB.upgradeEmote = false; click()
ok(#sent == 0, "sent after the emote was switched off")
DB.upgradeEmote = true

-- /gm emote test still sends at once (the slash command is itself a hardware event)
expire(); clear()
UI.slash("emote test")
ok(#sent == 1, "/gm emote test did not send immediately: " .. #sent)

-- equip path queues too
expire(); clear(); Q.Seen()[idOf(big2)] = nil
E[10] = plain; Q.Snapshot(); E[10] = big2; Q.Flush()
ok(#sent == 0, "equip emote sent from the event")
press()
ok(#sent == 1 and sent[1].text:find(big2, 1, true), "equip emote not sent on key press")

print("run94: emote on hardware event OK")
