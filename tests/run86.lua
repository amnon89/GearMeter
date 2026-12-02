-- run86: the solo/dungeon/raid split is hidden completely (solo by default): no Settings
-- box, nothing in /gm help. It still works for whoever types /gm contexts on.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run86 FAIL: " .. msg, 0) end end

ok(DB.contexts == false, "split is not off by default")
UI.slash("")
A.SetTab(1); A.RefreshWindow()
ok(_G.GearMeterOptGearSet, "setup: Settings did not build")
ok(_G.GearMeterOptContexts == nil, "Settings still has the solo/dungeon/raid box")

UI.chat = {}
UI.slash("help")
local help = UI.chatText()
for _, w in ipairs({ "/gm contexts", "/gm gear ", "dungeon" }) do
  ok(not help:find(w, 1, true), "/gm help still mentions " .. w)
end

A.HandleSlash("contexts on")
ok(DB.contexts == true, "/gm contexts on no longer turns the split on")
A.RefreshWindow()
ok(UI.visible(GearMeterOptGear_solo), "split on: Score items for stays hidden")
A.HandleSlash("contexts off")

ok(#A.Errs() == 0, "addon errors: " .. table.concat(A.Errs(), " | "))
print("run86 OK")
