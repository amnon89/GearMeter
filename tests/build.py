import os, re
HERE = os.path.dirname(os.path.abspath(__file__))
src = open(os.path.join(HERE, '..', 'UpgradeScout.lua')).read()
a = 'local errShown, errLog = {}, {}'
assert src.count(a) == 1
src = src.replace(a, 'function __EC_TEST(tt, link) return AddCompare(tt, link) end\n' + a)
EXPORTS = """
function __EC_ALL() return { Cal=Cal, PROFILES=PROFILES, ItemValue=ItemValue, ParseItem=ParseItem,
  TabWeights=TabWeights, TabTalents=TabTalents, ClassProfiles=ClassProfiles, Pair=Pair, AddCompare=AddCompare, Sets=Sets, CompareItem=CompareItem,
  MinimapClick=MinimapClick, ResetTalents=function() talentCache=nil end,
  Errs=function() return errLog end, DollData=Doll.Data, HandleSlash=HandleSlash, ActiveProfile=ActiveProfile,
  GetChar=GetChar, Weights=Weights, Caps=Caps, TabCharacter=TabCharacter, ExplainItem=ExplainItem,
  Invalidate=InvalidateUpgrades, SetTab=function(i) currentTab=i end, ToggleWindow=ToggleWindow,
  RefreshWindow=RefreshWindow, PrintStatus=PrintStatus, CheckTalents=CheckTalents,
  MinimapTooltip=MinimapTooltip, CreateMinimapButton=CreateMinimapButton,
  HookDoll=Doll.Hook, Equip=Equip, RefreshDoll=Doll.Refresh, TabMath=TabMath,
  Frames=function() return Doll.frames end, Stats=function() return STAT_NAMES end,
  MinimapTip=function() local t={lines={}} function t:AddLine(x) self.lines[#self.lines+1]=x end
    MinimapTooltip(t) return table.concat(t.lines,"\\n") end,
  ProfMenuShown=function() return profMenu and profMenu:IsShown() end,
  ProfMenuLabels=function() local t={} for i,b in ipairs(profMenu and profMenu.buttons or {}) do
    if b:IsShown() then t[#t+1]=b:GetText() end end return table.concat(t," | ") end,
  ProfMenuClick=function(i) local b=profMenu.buttons[i]; b:GetScript("OnClick")(b) end,
  BDRows=function() return bdRows end,
  BDCapture=function(link, prof, owner, placed, rows, noMin)
    local out = {}
    bd.AddLine = function(_, x, _, _, _, wrap)
      out[#out+1] = tostring(x)
      if placed and tostring(x):find("%S") and not wrap then placed.unwrapped = (placed.unwrapped or 0) + 1 end
    end
    if placed then
      bd.SetWidth = function(_, w) placed.width = w; placed.seq[#placed.seq+1] = "W" end
      bd.SetMinimumWidth = function(_, w) placed.minWidth = w end
      if noMin then bd.SetMinimumWidth = nil end
    end
    local nlines = 0
    if placed then
      placed.seq, placed.fs = {}, {}
      bd.NumLines = function() return nlines end
      local a1 = bd.AddLine
      bd.AddLine = function(s, ...) nlines = nlines + 1; return a1(s, ...) end
    end
    bd.AddDoubleLine = function(_, l, r)
      out[#out+1] = tostring(l) .. "   " .. tostring(r)
      if placed then
        nlines = nlines + 1
        local i = nlines
        local L = { text = tostring(l) }
        function L:GetText() return self.text end
        function L:SetWordWrap(v) self.wrap = v end
        function L:SetWidth(w) self.width = w; placed.seq[#placed.seq+1] = "L" .. i end
        local R = { text = tostring(r) }
        function R:GetText() return self.text end
        function R:GetWidth() return 80 end
        _G["UpgradeScoutBreakdownTipTextLeft" .. i], _G["UpgradeScoutBreakdownTipTextRight" .. i] = L, R
        placed.fs[i] = L
      end
    end
    bd.Show = function() if placed then placed.seq[#placed.seq+1] = "show" end end
    bd.IsShown = function() return false end
    if placed then
      bd.SetPoint = function(_, _, _, _, x, y) placed.x, placed.y = x, y end
      bd.SetFrameStrata = function(_, v) placed.strata = v end
      bd.SetFrameLevel = function(_, v) placed.level = v end
    end
    owner = owner or setmetatable({ IsShown = function() return true end }, { __index = function() return function() end end })
    SetBreakdown(owner, rows or {}, prof, link)
    BuildBreakdown()
    return table.concat(out, "\\n")
  end,
} end
"""
open(os.path.join(HERE, 'ec_test.lua'), 'w').write(src + EXPORTS)
