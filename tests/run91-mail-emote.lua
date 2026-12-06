-- run91: upgrade emote for mail arrivals (#156 / #154). Taking an attachment (AH buy, single take
-- or Open All) fires no CHAT_MSG_LOOT; TakeInboxItem / AutoLootMailItem are hooked, the link
-- read from GetInboxItemLink, and scored once the item is in the bags.
tinsert = table.insert; UISpecialFrames = {}; MouseIsOver = function() return false end
LOOT_ITEM_SELF = "You receive loot: %s."
LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
-- client mail API mock, installed before the addon loads (as in the client)
local inbox, bags = {}, {}
GetInboxItemLink = function(i, a) return inbox[i] and inbox[i][a] or nil end
GetItemCount = function(l) return bags[tonumber(l:match("item:(%d+)"))] or 0 end
TakeInboxItem = function() end
AutoLootMailItem = function() end
hooksecurefunc = function(name, fn)
  local orig = _G[name]
  _G[name] = function(...) local r = orig(...); fn(...); return r end
end
local H = dofile("./harness.lua")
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
InCombatLockdown = function() return false end
local I, E = H.items, H.equipped
local A = __EC_ALL()
local Q = A.Equip
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run91 FAIL: " .. msg, 0) end end
local function item(id, loc, sub, lines)
  I[tostring(id)] = lines; lines.loc = loc; lines.sub = sub
  return "|cff1eff00|Hitem:" .. id .. ":0|h[" .. id .. "]|h|r"
end
H.set("SHAMAN", "Dwarf", 30, 192, 0)
local plain = item(7757, "INVTYPE_HAND", "Leather", { "Equip: +6 Attack Power.", "+4 Stamina", "+6 Agility" })
local big = item(7758, "INVTYPE_HAND", "Leather", { "+20 Attack Power", "+10 Agility", "+5 Stamina" })
local big2 = item(7759, "INVTYPE_HAND", "Leather", { "+22 Attack Power", "+10 Agility", "+5 Stamina" })
E[10] = plain; A.Invalidate()
local function clear() sent = {}; timers = {} end
local function expire() now = now + 601 end
local function runTimers() local t = timers; timers = {}; for _, x in ipairs(t) do x.fn() end; click() end
local function idOf(l) return tonumber(l:match("item:(%d+)")) end
local function arrive(l) bags[idOf(l)] = (bags[idOf(l)] or 0) + 1 end

-- single take of an AH-bought upgrade: one loot emote, with the link and the tooltip's pct
local r = A.CompareItem(big)
ok(r and r.pct and r.pct >= 1, "setup: big is not an upgrade")
inbox[1] = { big }
clear(); TakeInboxItem(1, 1); arrive(big); runTimers()
ok(#sent == 1, "mail take of an upgrade sent " .. #sent .. " emotes")
ok(sent[1].kind == "EMOTE" and sent[1].text:find(big, 1, true), "emote lacks the link: " .. sent[1].text)
ok(sent[1].text:find(Q.EmotePct(r.pct) .. " upgrade", 1, true), "pct differs from the tooltip: " .. sent[1].text)
ok(Q.Seen()[7758], "mailed upgrade not marked seen (would emote again on equip)")

-- throttle and off switch go through Equip.Emote
clear(); inbox[1] = { big2 }; TakeInboxItem(1, 1); arrive(big2); runTimers()
ok(#sent == 0, "second mail emote inside the throttle")
expire(); DB.upgradeEmote = false
clear(); TakeInboxItem(1, 1); arrive(big2); runTimers()
ok(#sent == 0 and #timers == 0, "mail emote while switched off")
DB.upgradeEmote = true
InCombatLockdown = function() return true end
clear(); TakeInboxItem(1, 1); arrive(big2); runTimers()
ok(#sent == 0, "mail emote in combat")
InCombatLockdown = function() return false end

-- not an upgrade
expire(); clear(); E[10] = big2; A.Invalidate()
inbox[2] = { plain }; TakeInboxItem(2, 1); arrive(plain); runTimers()
ok(#sent == 0, "mail emote for a downgrade")
E[10] = plain; A.Invalidate()

-- gold mail (sold item): no attachment, nothing happens
expire(); clear(); inbox[3] = {}
TakeInboxItem(3, 1); AutoLootMailItem(3); runTimers()
ok(#sent == 0 and #timers == 0, "gold mail emoted or scheduled something")

-- declined COD / full bags: the item never reached the bags
bags[7759] = 0; inbox[4] = { big2 }
clear(); TakeInboxItem(4, 1); runTimers()
ok(#sent == 0, "emote for a mail item that was not taken")
runTimers(); runTimers(); runTimers()
ok(#sent == 0 and #timers == 0, "polling for a never-taken item did not stop")

-- slow server: the item lands after the first look, still one emote
expire(); clear(); bags[7759] = 0
TakeInboxItem(4, 1); runTimers(); ok(#sent == 0, "emoted before the item arrived")
arrive(big2); runTimers()
ok(#sent == 1, "slow-delivery mail item sent " .. #sent)

-- Open All: AutoLootMailItem reads every attachment; still one emote (throttle) and no double count
expire(); clear(); inbox[5] = { big, big2 }
bags[7758], bags[7759] = 0, 0
AutoLootMailItem(5); arrive(big); arrive(big2); runTimers()
ok(#sent == 1, "Open All sent " .. #sent .. " emotes")

-- an uncached item gets the same one retry
expire(); clear(); E[10] = plain; A.Invalidate()
inbox[6] = { big2 }; bags[7759] = 0
local realGII = C_Item.GetItemInfo
C_Item.GetItemInfo = function(l) if l:find("item:7759", 1, true) then return nil end return realGII(l) end
TakeInboxItem(6, 1); arrive(big2); runTimers()
ok(#sent == 0 and #timers == 1, "no retry scheduled for an uncached mail item: " .. #timers)
C_Item.GetItemInfo = realGII
runTimers()
ok(#sent == 1, "retry after load sent " .. #sent)

print("run91: mail emote OK")
