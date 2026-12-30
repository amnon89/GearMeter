-- minimal WoW API mocks
local items = {}       -- itemString -> lines
local equipped = {}    -- slot -> link
local talents = {}
local CLASS, RACE, LEVEL, AP, SP = "SHAMAN", "Dwarf", 19, 192, 0
function CreateFrame() local f = {} ; setmetatable(f,{__index=function(t,k) return function() end end}); f.CreateFontString = function() return CreateFrame() end; return f end
WorldFrame, UIParent = {}, {}
function wipe(t) for k in pairs(t) do t[k]=nil end end
GameTooltip = CreateFrame(); ItemRefTooltip = CreateFrame()
-- look the full item string up first so a random suffix can carry its own stats,
-- then fall back to the bare id, which is how most tests key their items
local function entry(key)
  local full = key:match("item:([%d:%-]*)")
  if full then
    full = full:gsub(":*$", "")
    if items[full] then return items[full] end
  end
  return items[key:match("item:(%d+)")]
end
_G = _G or {}
ShoppingTooltip1 = nil   -- tests set these to fake comparison tooltips
C_TooltipInfo = { GetHyperlink = function(key) local l = {{leftText="name"}}; for _,t in ipairs(entry(key) or {}) do l[#l+1]={leftText=t} end; return {lines=l} end }
-- The client has no global GetItemInfo (#174), so none is defined here: stub id lookups
-- with H.byID, never the global. An id (a number) answers nothing until a test does.
local byID = function() end
C_Item = { GetItemInfo = function(link) if type(link) == "number" then return byID(link) end; local it = entry(link) or items[link:match("item:(%d+)")]; return "n",link,1,1,1,"Armor",it.sub,1,it.loc end }
function GetInventoryItemLink(_, s) return equipped[s] end
function GetSpellBonusDamage() return 0 end
function UnitLevel() return LEVEL end
function UnitAttackPower() return AP, 0, 0 end
RAP = 0
function UnitRangedAttackPower() return RAP, 0, 0 end
function GetSpellBonusDamage() return SP end
function UnitRace() return RACE, RACE end
function UnitClass() return CLASS, CLASS end
function UnitName() return "Tester" end
function GetRealmName() return "PvE" end
function GetTalentInfo() end
GetNumTalents = nil
C_Spell = { GetSpellInfo = function() return nil end }
function IsShiftKeyDown() return false end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) print((m:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))) end }
SlashCmdList = {}
-- trait API mock
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = {1} } end,
  GetTreeNodes = function() local t = {}; for n in pairs(talents) do t[#t+1]=n end; return t end,
  GetNodeInfo = function(_, n) return { ranksPurchased = talents[n], activeEntry = { entryID = n } } end,
  GetEntryInfo = function(_, n) return { definitionID = n } end,
  GetDefinitionInfo = function(n) return { overrideName = n } end,
}
-- The addon's Lua files, in the order GearMeter.toc loads them (paths relative to the repo root).
function AddonFiles()
  local t = {}
  for line in io.lines("../GearMeter.toc") do
    local l = line:gsub("%s+$", "")
    if l:find("%.lua$") and not l:find("^#") then t[#t + 1] = (l:gsub("\\", "/")) end
  end
  return t
end
local addon = loadfile("./ec_test.lua")
local evHandler
local realCF = CreateFrame
CreateFrame = function(...) local f = realCF(); f.SetScript = function(self, what, fn) if what == "OnEvent" then evHandler = fn end end; f.RegisterEvent = function() end; return f end
local ns = {}  -- the addon namespace the client passes every file of the addon
addon("GearMeter", ns)
for _, f in ipairs(AddonFiles()) do  -- Profiles/*.lua, in .toc order, as the client loads them
  if f ~= "GearMeter.lua" then assert(loadfile("../" .. f))("GearMeter", ns) end
end
evHandler(CreateFrame(), "ADDON_LOADED", "GearMeter")

unpack = unpack or table.unpack
local lines
local tt = { AddLine = function(_, s) lines[#lines+1] = (s:gsub("|T.-|t",""):gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r","")) end, Show=function() end, GetItem=function(self) return nil, self.link end }
local captured
TooltipDataProcessor = nil
-- grab AddCompare via the hook path: re-run hook with our tt
local function hover(link)
  lines = {}
  -- call the OnTooltipSetItem hook installed on GameTooltip: our mock frames ignore HookScript, so call slash-less path:
  _G.__EC_TEST(tt, link)
  print(table.concat(lines, "\n"))
end
-- Richer frame mock, installed only when a test asks for it (H.uiMock()), so existing tests
-- behave exactly as before. Frames store scripts/text/checked/shown state, register under
-- their global name, and record font strings so a test can read what the player would read.
local function uiMock()
  local UI = { chat = {}, popups = {}, fontstrings = {}, frames = {}, buttons = {} }
  tinsert = tinsert or table.insert
  UISpecialFrames = UISpecialFrames or {}
  MouseIsOver = MouseIsOver or function() return false end
  PlaySound = PlaySound or function() end
  ACCEPT, CANCEL, YES, NO, OKAY = "Accept", "Cancel", "Yes", "No", "Okay"
  StaticPopupDialogs = StaticPopupDialogs or {}
  function StaticPopup_Show(which, t1, t2, data) UI.popups[#UI.popups + 1] = { which = which, text = t1, text2 = t2, data = data } end
  function StaticPopup_Hide() end
  DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) UI.chat[#UI.chat + 1] = (tostring(m):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end }
  local childText = { Text = true, Left = true, Right = true, Middle = true, Label = true }
  local Frame = {}
  local function newFrame(kind, name, parent)
    local f = setmetatable({ __kind = kind, __name = name, __parent = parent, __shown = true,
      __text = "", __checked = false, __scripts = {}, __hooks = {} }, Frame)
    if name then _G[name] = f end
    UI.frames[#UI.frames + 1] = f
    if kind == "Button" or kind == "CheckButton" then UI.buttons[#UI.buttons + 1] = f end
    return f
  end
  local function fire(f, ev, ...)
    local s = rawget(f, "__scripts")[ev]
    if s then s(f, ...) end
    for _, h in ipairs(rawget(f, "__hooks")[ev] or {}) do h(f, ...) end
  end
  Frame.__index = function(t, k)
    local m = Frame[k]
    if m ~= nil then return m end
    if type(k) ~= "string" then return nil end
    if childText[k] then
      local fs = newFrame("FontString", rawget(t, "__name") and (rawget(t, "__name") .. k) or nil, t)
      UI.fontstrings[#UI.fontstrings + 1] = fs
      rawset(t, k, fs)
      return fs
    end
    -- only capitalised names are methods; lowercase unknown fields must read as nil
    if k:match("^Get") then return function() return 12 end end
    if k:match("^Is") then return function() return false end end
    if k:match("^%u") then return function() end end
    return nil
  end
  function Frame.SetGradientAlpha(self, ...) self.__gradient = { ... } end
  function Frame.SetBackdrop(self, b) self.__backdrop = b end
  function Frame.SetTexture(self, t) self.__texture = t end
  function Frame.GetTexture(self) return self.__texture end
  function Frame.SetHyperlinksEnabled(self, v) self.__hl = v and true or false end
  function Frame.SetScript(self, ev, fn) self.__scripts[ev] = fn end
  function Frame.GetScript(self, ev) return self.__scripts[ev] end
  function Frame.HookScript(self, ev, fn) self.__hooks[ev] = self.__hooks[ev] or {}; table.insert(self.__hooks[ev], fn) end
  function Frame.Show(self) local was = self.__shown; self.__shown = true; if not was then fire(self, "OnShow") end end
  function Frame.Hide(self) local was = self.__shown; self.__shown = false; if was then fire(self, "OnHide") end end
  function Frame.SetShown(self, v) if v then self:Show() else self:Hide() end end
  function Frame.IsShown(self) return self.__shown end
  function Frame.IsVisible(self) return UI.visible(self) end
  function Frame.SetText(self, s) self.__text = s == nil and "" or tostring(s) end
  function Frame.GetText(self) return self.__text end
  function Frame.SetNumber(self, n) self.__text = tostring(n) end
  function Frame.GetNumber(self) return tonumber(self.__text) or 0 end
  function Frame.SetChecked(self, v) self.__checked = v and true or false end
  function Frame.GetChecked(self) return self.__checked end
  function Frame.GetName(self) return self.__name end
  function Frame.GetParent(self) return self.__parent end
  function Frame.GetObjectType(self) return self.__kind end
  -- as in the client: gaining focus fires OnEditFocusGained; ClearFocus fires OnEditFocusLost, but only if it had focus
  function Frame.ClearFocus(self) if self.__focus then self.__focus = false; fire(self, "OnEditFocusLost") end end
  function Frame.SetFocus(self) if not self.__focus then self.__focus = true; fire(self, "OnEditFocusGained") end end
  function Frame.HasFocus(self) return self.__focus or false end
  function Frame.Enable(self) self.__disabled = false end
  function Frame.Disable(self) self.__disabled = true end
  function Frame.SetEnabled(self, v) self.__disabled = not v end
  function Frame.IsEnabled(self) return not self.__disabled end
  function Frame.CreateFontString(self, name)
    local fs = newFrame("FontString", name, self)
    UI.fontstrings[#UI.fontstrings + 1] = fs
    return fs
  end
  function Frame.CreateTexture(self, name) return newFrame("Texture", name, self) end
  CreateFrame = function(kind, name, parent) return newFrame(kind or "Frame", name, parent) end

  -- positions and geometry. UI.points(f) lists every anchor set since the last ClearAllPoints as
  -- { point, rel, relPoint, x, y } (rel defaults to the parent). UI.geom[name] = { left=, right=,
  -- top=, bottom= } feeds GetLeft/GetRight/GetTop/GetBottom/GetWidth/GetHeight/GetCenter; frames
  -- without an entry answer 12 as before.
  UI.geom = {}
  function Frame.ClearAllPoints(self) self.__points = {} end
  function Frame.SetPoint(self, point, a, b, c, d)
    local rel, relPoint, x, y
    if type(a) == "number" then rel, relPoint, x, y = self.__parent, point, a, b
    elseif a == nil then rel, relPoint, x, y = self.__parent, point, 0, 0
    else
      if type(a) == "string" then a = _G[a] end
      rel, relPoint, x, y = a, b or point, c or 0, d or 0
    end
    self.__points = self.__points or {}
    table.insert(self.__points, { point = point, rel = rel, relPoint = relPoint, x = x or 0, y = y or 0 })
  end
  -- sizes a script set (SetSize/SetHeight/SetWidth), read back with rawget(f, "__w") / rawget(f, "__h")
  function Frame.SetSize(self, w, h) self.__sizew, self.__sizeh = w, h end
  function Frame.SetWidth(self, w) self.__sizew = w end
  function Frame.SetHeight(self, h) self.__sizeh = h end
  -- sliders: SetValue fires OnValueChanged like the client does
  function Frame.SetMinMaxValues(self, a, b) self.__min, self.__max = a, b end
  function Frame.GetMinMaxValues(self) return self.__min or 0, self.__max or 0 end
  function Frame.SetValueStep(self, v) self.__step = v end
  function Frame.GetValueStep(self) return self.__step or 0 end
  function Frame.SetValue(self, v)
    if self.__value == v then return end
    self.__value = v; fire(self, "OnValueChanged", v)
  end
  function Frame.GetValue(self) return self.__value or 0 end
  function Frame.SetResizeBounds(self, a, b, c, d) self.__bounds = { a, b, c, d } end
  function Frame.StartSizing(self, point) self.__sizing = point end
  function Frame.StopMovingOrSizing(self) self.__sizing = nil end
  function Frame.SetClampedToScreen(self, v) self.__clamped = v and true or false end
  function Frame.IsClampedToScreen(self) return self.__clamped or false end
  local function g(self) return UI.geom[rawget(self, "__name") or ""] end
  function Frame.GetLeft(self) local t = g(self); return t and t.left or 12 end
  function Frame.GetRight(self) local t = g(self); return t and t.right or 12 end
  function Frame.GetTop(self) local t = g(self); return t and t.top or 12 end
  function Frame.GetBottom(self) local t = g(self); return t and t.bottom or 12 end
  function Frame.GetWidth(self) local t = g(self); return t and (t.right - t.left) or 12 end
  function Frame.GetHeight(self) local t = g(self); return t and (t.top - t.bottom) or 12 end
  function Frame.GetCenter(self) local t = g(self); if t then return (t.left + t.right) / 2, (t.top + t.bottom) / 2 end return 12, 12 end
  function UI.points(f) return f.__points or {} end
  function UI.lastPoint(f) local p = f.__points or {}; return p[#p] end
  -- UIParent is a plain table in the base harness; give it the same geometry answers
  UIParent.GetWidth = function() return 1920 end
  UIParent.GetHeight = function() return 1080 end
  UIParent.GetCenter = function() return 960, 540 end
  UIParent.GetLeft = function() return 0 end
  UIParent.GetRight = function() return 1920 end
  UIParent.GetScale = function() return 1 end
  UIParent.GetEffectiveScale = function() return 1 end

  -- shown = this frame and every ancestor are shown (what the player can see)
  function UI.visible(f)
    while type(f) == "table" do
      if rawget(f, "__shown") == false then return false end
      f = rawget(f, "__parent")
    end
    return true
  end
  -- everything the player can read in the window right now, colour codes stripped
  function UI.text()
    local out = {}
    for _, fs in ipairs(UI.fontstrings) do
      if UI.visible(fs) and fs.__text ~= "" then out[#out + 1] = (fs.__text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    end
    return table.concat(out, "\n")
  end
  function UI.chatText() return table.concat(UI.chat, "\n") end
  function UI.click(f)
    assert(f, "no such button")
    local s = f:GetScript("OnClick")
    assert(s, "button has no OnClick")
    s(f, "LeftButton")
  end
  function UI.check(f, v) assert(f, "no such checkbutton"); f:SetChecked(v); UI.click(f) end
  function UI.commit(box, text)
    assert(box, "no such edit box"); box:SetText(text)
    local s = box:GetScript("OnEnterPressed"); assert(s, "edit box has no OnEnterPressed"); s(box)
  end
  -- what a player does: click into the box, type, press Enter (the handler's ClearFocus then fires OnEditFocusLost)
  function UI.enter(box, text)
    assert(box, "no such edit box"); box:SetFocus(); box:SetText(text)
    local s = box:GetScript("OnEnterPressed"); assert(s, "edit box has no OnEnterPressed"); s(box)
  end
  function UI.commitOnBlur(box, text)
    assert(box, "no such edit box"); box:SetText(text)
    local s = box:GetScript("OnEditFocusLost"); assert(s, "edit box has no OnEditFocusLost"); s(box)
  end
  function UI.buttonWithText(label)
    for _, b in ipairs(UI.buttons) do if b.__text == label then return b end end
  end
  function UI.slash(msg) SlashCmdList.GEARMETER(msg) end
  function UI.lastPopup() return UI.popups[#UI.popups] end
  function UI.accept(p)
    local d = StaticPopupDialogs[p.which]
    assert(d and d.OnAccept, "no OnAccept for " .. tostring(p.which)); d.OnAccept({}, p.data)
  end
  function UI.cancel(p)
    local d = StaticPopupDialogs[p.which]
    if d and d.OnCancel then d.OnCancel({}, p.data) end
  end
  return UI
end
return { items=items, equipped=equipped, talents=talents, hover=hover, uiMock=uiMock,
  byID=function(fn) byID = fn end,
  fire=function(ev, ...) evHandler({}, ev, ...) end,   -- fire an event at the addon's event frame (e.g. PLAYER_LOGIN)
  set=function(cls, race, lvl, ap, sp, rap) CLASS, RACE, LEVEL, AP, SP = cls, race, lvl, ap, sp; RAP = rap or 0 end }
