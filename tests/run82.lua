-- run82: hit, expertise and defense caps are fixed by the game, not player settings.
-- A player upgrading with saved cap overrides (/gm hitcap 6 from an older version) gets
-- them dropped; the Settings boxes and the /gm hitcap|expcap|defcap commands are gone.
local saved = {}
for _, k in ipairs({ "arms", "fury", "prot", "combat", "frost", "arcane", "fire", "affliction", "destruction",
  "demonology", "survival", "beast", "marks", "enhancement", "elemental", "retribution", "feral", "balance" }) do
  saved[k] = { hit = 1, exp = 1, def = 1 }
end
GearMeterDB = { caps = saved }
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run82 FAIL: " .. msg, 0) end end

ok(GearMeterDB.caps == nil, "saved cap overrides survived load")

local key, prof = A.ActiveProfile()
ok(key and prof, "setup: no active profile")
local function defaults()
  local d = prof.defaultCaps
  if type(d) == "function" then d = d(UnitLevel("player") or 60) end
  return d.hit, d.exp, d.def or 0
end
local dh, de, dd = defaults()
local h, e, d = A.Caps(key, prof)
ok(h == dh and e == de and d == dd, string.format("caps %s/%s/%s, want defaults %s/%s/%s", h, e, d, dh, de, dd))

-- the old commands no longer change anything
A.HandleSlash("hitcap 1"); A.HandleSlash("expcap 1"); A.HandleSlash("defcap 1")
h, e, d = A.Caps(key, prof)
ok(h == dh and e == de and d == dd, "a /gm cap command still changes the caps")

-- Settings: no cap boxes
UI.slash("")
A.SetTab(1); A.RefreshWindow()
ok(_G.GearMeterOptEnabled, "setup: Settings did not build")
for _, n in ipairs({ "GearMeterOptHitCap", "GearMeterOptExpCap", "GearMeterOptDefCap" }) do
  ok(_G[n] == nil, "Settings still has " .. n)
end
ok(_G.GearMeterOptTank, "Settings lost the tank mix box")

-- /gm help no longer lists them
UI.chat = {}
UI.slash("help")
local help = UI.chatText()
for _, w in ipairs({ "/gm hitcap", "/gm expcap", "/gm defcap" }) do
  ok(not help:find(w, 1, true), "/gm help still lists " .. w)
end

print("errors:", #A.Errs())
ok(#A.Errs() == 0, "addon errors: " .. table.concat(A.Errs(), " | "))
print("run82 OK")
