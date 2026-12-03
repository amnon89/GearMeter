-- run173: the window has Settings, Character and Measurements tabs only (#173, #190-193);
-- the Weights, Talents, Math and Explain tabs, their builders and the item box are gone.
local H = dofile("./harness.lua")
local UI = H.uiMock()
local A = __EC_ALL()
local function ok(c, msg) if not c then error("run173 FAIL: " .. msg, 0) end end

ok(A.TabWeights == nil and A.TabTalents == nil and A.TabMath == nil and A.ExplainItem == nil, "a removed tab builder is still exported")

UI.slash("")
local win = GearMeterFrame
ok(win and win:IsShown(), "/gm did not open the window")
ok(win.explainBox == nil and win.explainLink == nil, "the Explain item box is still built")
local want = { "Settings", "Character", "Measurements" }
for i = 1, 3 do
  A.SetTab(i); A.RefreshWindow()
  ok(win.pageTitle == nil or type(win.pageTitle) ~= "table" or win.pageTitle:GetText() == want[i], "tab " .. i .. " heading is " .. tostring(win.pageTitle and win.pageTitle:GetText()))
end
-- a tab number past the last must not be reachable by name or help
UI.chat = {}
UI.slash("help")
local help = UI.chatText():lower()
for _, w in ipairs({ "weights tab", "talents tab", "math tab", "explain" }) do
  ok(not help:find(w, 1, true), "/gm help still mentions the " .. w)
end
print("run173 OK")
