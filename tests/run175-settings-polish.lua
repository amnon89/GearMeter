-- run175: Settings window polish (Amit feedback, #175 / #194-#201): no spec line at the window
-- bottom, tooltips on checkboxes, sliders for the bag-upgrade % and Tank score, dropdowns for
-- Profile and mana, taller reset/danger buttons, Danger Zone as a checkbox in plain yellow.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local DB = GearMeterDB
local function ok(c, msg) if not c then error("run175 FAIL: " .. msg, 0) end end

-- a tooltip that records what it was told
local tip = { lines = {} }
GameTooltip = { SetOwner = function() end, Show = function() end, Hide = function() tip.title = nil; tip.lines = {} end,
  SetText = function(_, t) tip.title = t end, AddLine = function(_, t) tip.lines[#tip.lines + 1] = t end }

UI.slash("")
ok(GearMeterFrame and GearMeterFrame:IsShown(), "setup: /gm did not open the window")
A.SetTab(1); A.RefreshWindow()

-- #194: no spec line pinned to the bottom of the window
ok(GearMeterFrame.profileLabel == nil, "the spec line (profileLabel) is still on the window")

-- #195: every checkbox has a hover tooltip; the two named ones say something useful
local function tipOf(cb)
  local s = cb:GetScript("OnEnter"); ok(s, (cb.__name or "?") .. " has no OnEnter tooltip")
  tip.title = nil; tip.lines = {}; s(cb)
  local t = table.concat(tip.lines, " ") .. " " .. (tip.title or "")
  local l = cb:GetScript("OnLeave"); ok(l, (cb.__name or "?") .. " has no OnLeave"); l(cb)
  return t
end
for _, n in ipairs({ "Enabled", "Bags", "Doll", "Minimap", "Scale", "CalApply", "Emote", "Toast", "ToastLock", "Danger" }) do
  local cb = _G["GearMeterOpt" .. n]; ok(cb, "no checkbox GearMeterOpt" .. n)
  ok(#tipOf(cb) > 12, "checkbox " .. n .. " has an empty tooltip")
end
ok(tipOf(GearMeterOptScale):find("60", 1, true), "scale tooltip does not mention level 60")
ok(tipOf(GearMeterOptCalApply):lower():find("measure", 1, true), "calibration tooltip does not mention measurements")

-- #196: sliders replace the two number boxes
local th, tk = GearMeterOptThreshold, GearMeterOptTank
ok(th.__kind == "Slider" and tk.__kind == "Slider", "threshold/tank controls are not sliders")
local lo, hi = th:GetMinMaxValues(); ok(lo == 0 and hi > 1 and th:GetValueStep() > 0, "threshold slider range/step not set")
lo, hi = tk:GetMinMaxValues(); ok(lo == 0 and hi == 100 and tk:GetValueStep() > 0, "tank slider range/step not set")
th:SetValue(3); ok(DB.bagThreshold == 3, "dragging the threshold slider to 3 left " .. tostring(DB.bagThreshold))
tk:SetValue(70); ok(DB.tankSurvival == 70, "dragging the tank slider to 70 left " .. tostring(DB.tankSurvival))
UI.slash("threshold 4"); ok(th:GetValue() == 4, "slider did not follow /gm threshold 4")
UI.slash("tank 30"); ok(tk:GetValue() == 30, "slider did not follow /gm tank 30")
DB.bagThreshold = 2; A.RefreshWindow()
ok(th:GetValue() == 2 and DB.bagThreshold == 2, "refresh moved the threshold slider into a command")

-- #197 / #198: dropdowns for Profile and mana importance
local function menuOf(d) return d.__menu end
local prof, mana = GearMeterOptProfile, GearMeterOptMana
ok(prof and mana, "no GearMeterOptProfile / GearMeterOptMana dropdown button")
ok(UI.visible(prof) and UI.visible(mana), "dropdown buttons not visible")
ok(not UI.visible(GearMeterOptProfile_auto) and not UI.visible(GearMeterOptMana_low), "options are visible before the dropdown opens")
UI.click(prof); ok(UI.visible(GearMeterOptProfile_auto), "profile dropdown did not open")
local other
for _, k in ipairs(A.ClassProfiles()) do if _G["GearMeterOptProfile_" .. k] then other = k; break end end
UI.click(_G["GearMeterOptProfile_" .. other])
ok(DB.profiles["Tester-PvE"] == other, "picking a profile did not set it")
ok(not UI.visible(GearMeterOptProfile_auto), "profile dropdown stayed open after a pick")
ok(prof:GetText():find(A.PROFILES[other].name, 1, true), "dropdown button does not show the chosen profile: " .. prof:GetText())
UI.click(mana); UI.click(GearMeterOptMana_high)
ok(DB.manaAuto == false and DB.manaCare > 0.015, "picking High mana did not set it")
ok(mana:GetText():find("High", 1, true), "mana dropdown does not show High: " .. mana:GetText())

UI.click(prof); UI.click(mana)
ok(not UI.visible(GearMeterOptProfile_auto) and UI.visible(GearMeterOptMana_low), "opening one dropdown did not close the other")
UI.click(mana)

-- #199: taller reset-position and danger buttons
ok(rawget(GearMeterOptDollReset, "__sizeh") >= 28, "reset-position button is not taller than 22")

-- #200 / #201: Danger Zone is a checkbox; off on every open; its buttons in plain yellow
local dz = GearMeterOptDanger
local btns = { GearMeterOptDangerCalChar, GearMeterOptDangerCalAll, GearMeterOptDangerOverrides }
ok(dz.__kind == "CheckButton" and not dz:GetChecked(), "Danger Zone is not an unticked checkbox")
ok(GearMeterOptDangerToggle == nil, "the old toggle button is still there")
for _, b in ipairs(btns) do ok(not UI.visible(b), "danger button visible while the box is unticked") end
UI.check(dz, true)
for _, b in ipairs(btns) do
  ok(UI.visible(b), "danger button hidden after ticking the box")
  ok(not b:GetText():find("|c", 1, true), "danger button text is coloured: " .. b:GetText())
  ok(rawget(b, "__sizeh") >= 28, "danger button is not taller than 22")
end
UI.slash(""); UI.slash(""); A.RefreshWindow()
ok(not dz:GetChecked(), "Danger Zone box stayed ticked after reopening")
for _, b in ipairs(btns) do ok(not UI.visible(b), "danger button visible after reopening") end
print("run175 OK")
