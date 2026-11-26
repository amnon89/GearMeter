-- run74: on WoW Forever the window's buttons and checkboxes use the Forever control art, as Questie's options do:
-- the red 128-RedButton atlas (normal / pressed / disabled) over the classic button art, checkbox-minimal and
-- checkmark-minimal on checkboxes. A client without those atlases keeps the classic look (the rest of the suite).
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function fail(msg) error("run74 FAIL: " .. msg, 0) end
local function ok(c, msg) if not c then fail(msg) end end

local ATLAS = {}
for _, s in ipairs({ "", "-Pressed", "-Disabled" }) do
  ATLAS["128-RedButton-Left" .. s] = true; ATLAS["128-RedButton-Right" .. s] = true; ATLAS["_128-RedButton-Center" .. s] = true
end
ATLAS["128-RedButton-Highlight"] = true
ATLAS["checkbox-minimal"] = true; ATLAS["checkmark-minimal"] = true; ATLAS["checkmark-minimal-disabled"] = true
C_Texture = { GetAtlasInfo = function(name) if ATLAS[name] then return { width = 1, height = 1 } end end }

-- textures that remember their atlas and alpha
local function tex(f)
  local t = CreateFrame("Texture", nil, f)
  t.SetAtlas = function(self, a) rawset(self, "__atlas", a) end
  t.SetAlpha = function(self, a) rawset(self, "__alpha", a) end
  t.SetBlendMode = function(self, m) rawset(self, "__blend", m) end
  return t
end
local base = CreateFrame
CreateFrame = function(kind, name, parent, template)
  local f = base(kind, name, parent, template)
  if kind == "Button" or kind == "CheckButton" then
    local made = {}
    rawset(f, "__made", made)
    f.CreateTexture = function(self) local t = tex(self); made[#made + 1] = t; return t end
    f.SetHighlightAtlas = function(self, a) rawset(self, "__hl", a) end
  end
  if template == "UIPanelButtonTemplate" then
    f.Left, f.Middle, f.Right = tex(f), tex(f), tex(f)
  elseif template == "UICheckButtonTemplate" then
    local n, c, h = tex(f), tex(f), tex(f)
    rawset(f, "__n", n); rawset(f, "__c", c); rawset(f, "__h", h)
    f.GetNormalTexture = function() return n end
    f.GetCheckedTexture = function() return c end
    f.GetHighlightTexture = function() return h end
  end
  return f
end

UI.slash("")
local win = UpgradeScoutFrame
ok(win and win:IsShown(), "/us did not open the window")

-- a Combat "Score items for:" button
local b = win.gearRow and win.gearRow.buttons and win.gearRow.buttons[2]
ok(b, "no Combat score-mode button")
ok(rawget(b.Left, "__alpha") == 0 and rawget(b.Middle, "__alpha") == 0 and rawget(b.Right, "__alpha") == 0,
  "the classic button art is still showing")
local by = {}
for _, t in ipairs(rawget(b, "__made")) do if rawget(t, "__atlas") then by[rawget(t, "__atlas")] = t end end
for _, a in ipairs({ "128-RedButton-Left", "_128-RedButton-Center", "128-RedButton-Right",
  "128-RedButton-Left-Pressed", "128-RedButton-Left-Disabled" }) do
  ok(by[a], "button is missing the " .. a .. " art")
end
ok(rawget(b, "__hl") == "128-RedButton-Highlight", "button has no Forever highlight")
local function shown(a) return by[a]:IsShown() == true end
ok(shown("128-RedButton-Left") and not shown("128-RedButton-Left-Pressed") and not shown("128-RedButton-Left-Disabled"),
  "an idle button does not show the normal red art only")
rawget(b, "__hooks").OnMouseDown[1](b, "LeftButton")
ok(shown("128-RedButton-Left-Pressed") and not shown("128-RedButton-Left"), "a pressed button does not show the pressed art")
rawget(b, "__hooks").OnMouseUp[1](b, "LeftButton")
ok(shown("128-RedButton-Left") and not shown("128-RedButton-Left-Pressed"), "a released button does not go back to normal")
b:Disable(); rawget(b, "__hooks").OnDisable[1](b)
ok(shown("128-RedButton-Left-Disabled") and not shown("128-RedButton-Left"), "a disabled button does not show the disabled art")
b:Enable(); rawget(b, "__hooks").OnEnable[1](b)

-- the button still works: clicking it still sets the score mode
UI.click(b)
ok(UpgradeScoutDB.gearFor and next(UpgradeScoutDB.gearFor) ~= nil, "clicking the skinned button no longer sets the score mode")

-- a settings checkbox
local cb = _G.UpgradeScoutOptEnabled
ok(cb, "no UpgradeScoutOptEnabled checkbox")
ok(rawget(rawget(cb, "__n"), "__atlas") == "checkbox-minimal", "checkbox box is not checkbox-minimal")
ok(rawget(rawget(cb, "__c"), "__atlas") == "checkmark-minimal", "checkbox tick is not checkmark-minimal")
ok(rawget(rawget(cb, "__h"), "__blend") == "ADD", "checkbox hover is not an additive glow")
local wAll = _G.UpgradeScoutWeightsAll
ok(wAll and rawget(rawget(wAll, "__n"), "__atlas") == "checkbox-minimal", "the Weights 'show all' checkbox is not skinned")

print("run74 OK")
