-- GearMeter: gear comparison on item tooltips for WoW Forever.
-- Every stat is converted into a "score" for your current character (level,
-- talents, gear, hit). Higher score = better item; the % is the estimated
-- change. A profile per spec holds the formulas; your live character fills
-- them in.

local ADDON = ...
local PREFIX = "|cffe6c36aGearMeter|r"

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
local DB
local InitDB
do -- scoped: only InitDB reads these (main chunk's 200-local cap, see CLAUDE.md)
  local DEFAULTS = {
    enabled   = true,
    manaCare  = 0.03,   -- score per point of mana: 0.005 low, 0.015 med, 0.03 high
    manaAuto  = true,   -- measure it from your own play instead (/gm mana auto|low|med|high)
    scale     = true,   -- ratings worth more below 60 (TBC-style, unverified)
    debug     = false,  -- show parsed item stats in tooltips
    overrides = {},     -- overrides[profile][stat] = weight
    profiles  = {},     -- profiles["Name-Realm"] = profile key (manual choice)
    sets      = {},     -- character -> profile -> equipment set name
    bank      = {},     -- character -> weapon links seen the last time the bank was open
    bags      = true,   -- mark upgrades in bags
    bagThreshold = 1,   -- minimum % score gain to mark an item in bags
    doll = true,        -- numbers, colours and glow on the character pane
    minimap = true,     -- minimap button
    contexts = false,   -- keep solo, dungeon and raid measurements apart (off: one pool, kept in "solo")
    dollMode = "adjusted", -- "adjusted" (for its slot) or "raw" (plain %)  -- tank profile: % of the score that is survival (rest is threat)
    equipDiff = true,     -- on-screen toast after a gear swap (/gm toast on|off)
    equipDiffDur = 8,     -- seconds the toast stays up
    equipDiffLock = true, -- false: the toast can be dragged (/gm toast unlock)
    equipDiffPos = {},    -- { x, y } offset of the toast's top-centre from the screen's top-centre
    upgradeEmote = true,  -- public /e when you loot or first equip an upgrade (/gm emote on|off)
    upgradeEmoteMin = 1,  -- minimum % gain for that emote
    emoteSeen = {},       -- character -> item IDs already equipped or loot-emoted (no second emote)
  }

  function InitDB()
    -- Only GearMeterDB is saved (.toc). Pre-0.29 data from the old addon name is not migrated.
    GearMeterDB = GearMeterDB or {}
    for k, v in pairs(DEFAULTS) do
      if GearMeterDB[k] == nil then
        if type(v) == "table" then GearMeterDB[k] = {} else GearMeterDB[k] = v end
      end
    end
    GearMeterDB.plan, GearMeterDB.planRespec = nil, nil   -- the talent planner was removed in 0.17
    -- older versions stored flat overrides / hitCap: drop them
    for k, v in pairs(GearMeterDB.overrides) do
      if type(v) ~= "table" then GearMeterDB.overrides[k] = nil end
    end
    GearMeterDB.hitCap, GearMeterDB.expCap = nil, nil
    -- hit/expertise/defense caps are fixed by the game: drop old per-profile overrides
    GearMeterDB.caps = nil
    -- the "record combat measurements" setting was removed in 0.29.0 (measuring is the
    -- point of the addon): drop a saved "off" so it can't keep recording switched off
    GearMeterDB.calOn = nil
    DB = GearMeterDB
  end
end

------------------------------------------------------------------------
-- Item parsing (reads the item's tooltip text; enUS client)
------------------------------------------------------------------------
local function ItemStringNoEnchant(link)
  local s = link and link:match("item[%-?%d:]+")
  if not s then return nil end
  -- blank out the enchant field so both items are compared without enchants
  return (s:gsub("^(item:%-?%d+):%-?%d*", "%1:"))
end

local ParseItem
do -- scoped: only ParseItem reads these (main chunk's 200-local cap, see CLAUDE.md)
  local scan = CreateFrame("GameTooltip", "GearMeterScanTip", nil, "GameTooltipTemplate")
  scan:SetOwner(WorldFrame, "ANCHOR_NONE")

  local PRIMARY = {
    ["Strength"] = "str", ["Agility"] = "agi", ["Stamina"] = "sta",
    ["Intellect"] = "int", ["Spirit"] = "spi", ["Armor"] = "armor",
  }

  -- Patterns are tried in order on each line; first match wins.
  -- Add new ones here if /gm debug shows a stat being missed.
  -- real schools, for telling "damage done by Frost spells" from "by magical spells"
  local SCHOOL_WORD = {
    Nature = true, Fire = true, Frost = true, Shadow = true, Arcane = true, Holy = true,
  }

  -- Trailing qualifier clauses that make a stat line situational rather than
  -- always-true: "+30 Attack Power against Beasts", "+5 Agility while in
  -- Westfall", "+10 Spell Power when fighting Undead". Tried in order; the
  -- matched clause is captured (for disclosure) and stripped so the rest of
  -- the line parses normally, but the result is kept out of the plain stat.
  local COND_SUFFIX = {
    "%s+against (%a[%a' ]-)%.?$",
    "%s+when fighting (%a[%a' ]-)%.?$",
    "%s+while fighting (%a[%a' ]-)%.?$",
    "%s+when in (%a[%a' ]-)%.?$",
    "%s+while in (%a[%a' ]-)%.?$",
    "%s+in (%a[%a' ]-) only%.?$",
  }

  local PATTERNS = {
    -- (spell power and healing are handled before this list; see ParseItem)
    -- defensive stats (tank profile)
    { "chance to [Dd]odge[^%%]-by (%d+%.?%d*)%%",     "dodgep" },
    { "chance to [Pp]arry[^%%]-by (%d+%.?%d*)%%",     "parryp" },
    { "chance to [Bb]lock[^%%]-by (%d+%.?%d*)%%",     "blockp" },
    { "block value[^%d]-by (%d+)",                     "blockv" },
    { "[Dd]efense rating by (%d+)",                    "defr" },
    { "[Dd]odge rating by (%d+)",                      "dodger" },
    { "[Pp]arry rating by (%d+)",                      "parryr" },
    { "[Bb]lock rating by (%d+)",                      "blockr" },
    { "^%+(%d+) Defense Rating",                       "defr" },
    { "^%+(%d+) Dodge Rating",                         "dodger" },
    { "^%+(%d+) Parry Rating",                         "parryr" },
    { "^%+(%d+) Block Rating",                         "blockr" },
    { "^%+(%d+) Block Value",                          "blockv" },
    { "Increased Defense %+(%d+)",                     "def" },
    { "^%+(%d+) Defense$",                             "def" },
    { "^%+(%d+) Dodge$",                               "dodger" },
    { "^%+(%d+) Parry$",                               "parryr" },
    -- school-specific spell damage -> sp_Shadow, sp_Fire, ...
    { "damage done by (%a+) spells and effects by up to (%d+)", "school" },
    -- percentages ("Improves your chance to ... by 1%"; Forever writes "by 1.0%" and
    -- "a Critical Strike with Melee and Ranged attacks by 1%")
    { "chance to hit[^%%]-by (%d+%.?%d*)%%",           "hitp" },
    { "[Cc]ritical [Ss]trike[^%%]-by (%d+%.?%d*)%%",  "critp" },
    { "[Ee]xpertise[^%%]-by (%d+%.?%d*)%%",            "expp" },
    { "^%+?(%d+%.?%d*)%% [Ee]xpertise",                "expp" },
    -- ratings
    { "hit rating by (%d+)",                           "hitr" },
    { "critical strike rating by (%d+)",               "critr" },
    { "haste rating by (%d+)",                         "haster" },
    { "expertise rating by (%d+)",                     "expr" },
    { "^%+(%d+) Hit Rating",                           "hitr" },
    { "^%+(%d+) Critical Strike Rating",               "critr" },
    { "^%+(%d+) Crit Rating",                          "critr" },
    { "^%+(%d+) Haste Rating",                         "haster" },
    { "^%+(%d+) Expertise Rating",                     "expr" },
    -- ammo and ranged attack power (before the generic Attack Power patterns)
    { "Adds ([%d%.]+) damage per second",              "ammodps" },
    { "[Rr]anged [Aa]ttack [Pp]ower by (%d+)",         "rap" },
    { "^%+(%d+) Ranged Attack Power",                  "rap" },
    -- power
    { "[Aa]ttack [Pp]ower by (%d+)",                   "ap" },
    { "^%+(%d+) Attack Power",                         "ap" },
    { "spells and effects by up to (%d+)",             "sp" },
    { "[Ss]pell [Pp]ower by (%d+)",                    "sp", "heal" },
    { "^%+(%d+) Spell Power",                          "sp", "heal" },
    { "^%+(%d+) Spell Damage",                         "sp" },
    -- mana / misc
    { "(%d+) mana per 5 sec",                          "mp5" },
    { "^%+(%d+) Mana [Pp]er 5",                        "mp5" },
    { "[Ss]pell [Pp]enetration by (%d+)",              "pierce" },
    { "[Ss]pell [Pp]ierc%a* by (%d+)",                 "pierce" },
    { "^%+(%d+) Spell Pierc",                          "pierce" },
    { "^%+(%d+) Spell Penetration",                    "pierce" },
  }

  local cache = {}
  function ParseItem(link)
    local key = ItemStringNoEnchant(link)
    if not key then return nil end
    if cache[key] then return cache[key] end

    local texts = {}
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
      local data = C_TooltipInfo.GetHyperlink(key)
      for i, line in ipairs((data and data.lines) or {}) do
        if i > 1 then texts[#texts + 1] = line.leftText end
      end
    else
      scan:ClearLines()
      scan:SetOwner(WorldFrame, "ANCHOR_NONE")
      scan:SetHyperlink(key)
      for i = 2, (scan:NumLines() or 0) do
        local fs = _G["GearMeterScanTipTextLeft" .. i]
        texts[#texts + 1] = fs and fs:GetText()
      end
    end
    if #texts == 0 then return nil end -- item not cached yet

    -- st._unscored: the item's special lines (Equip:, Use:, Chance on hit:) that add
    -- nothing to the score, verbatim, for the breakdown panel to list (#147)
    local st, raw, unscored, kept = {}, {}, {}, 0
    for _, t in ipairs(texts) do
      if t and t ~= "" then
        raw[#raw + 1] = t
        local dps = t:match("%(([%d%.]+) damage per second%)")
        local req = t:match("^Requires Level (%d+)")
        local classes = t:match("^Classes: (.+)$")
        local keptBefore = kept
        if req then
          st._req = tonumber(req)
        elseif classes then
          st._classes = classes -- "Paladin, Priest": CompareItem won't score it for anyone else (#183)
        elseif dps then
          st.wdps = tonumber(dps)
        elseif t:match("[Cc]hance on hit") or t:match("[Cc]hance on [%a ]*strike") or t:match("^Equip: When ") then
          st._proc = true -- chance-on-hit effects are not counted
          unscored[#unscored + 1] = t
        elseif t:match("^%(%d") or t:match("Set:") or t:match("^Use:") then
          -- set bonuses and on-use effects are ignored
          if t:match("^Use:") then unscored[#unscored + 1] = t end
        else
          local armor = t:match("^(%d+) Armor$")
          local blockBase = t:match("^(%d+) Block$")
          local sign, val, name = t:match("^([%+%-])(%d+) (%a+)$")
          if armor then
            st.armor = (st.armor or 0) + tonumber(armor)
          elseif blockBase then
            st.blockv = (st.blockv or 0) + tonumber(blockBase)
          elseif sign and PRIMARY[name] then
            local v = tonumber(val) * (sign == "-" and -1 or 1)
            st[PRIMARY[name]] = (st[PRIMARY[name]] or 0) + v
          else
            local line = t:gsub("^Equip: ", "")
            -- A bonus that only applies in some situation (against a creature type,
            -- in a zone, while fighting something) is real, but not true on every
            -- pull: "+30 Attack Power against Beasts", "+10 Spell Power against
            -- Undead", "+5 Agility while in Westfall". Strip the qualifier clause
            -- first and parse what's left exactly as usual; whatever stat it
            -- resolves to then lands in st._cond (disclosed, never scored) instead
            -- of the plain stat, no matter which stat it is.
            local cond, bare = nil, line
            for _, pat in ipairs(COND_SUFFIX) do
              local c = line:match(pat)
              if c then cond, bare = c, (line:gsub(pat, "")); break end
            end
            local function Keep(k, v)
              kept = kept + 1
              if cond then
                st._cond = st._cond or {}
                st._cond[#st._cond + 1] = { key = k, amt = v, text = cond }
              else
                st[k] = (st[k] or 0) + v
              end
            end
            -- a bare primary stat ("+5 Agility") once "Equip: " and any qualifier
            -- clause are stripped; an unconditional one never reaches here (it
            -- already matched the anchored check above on the raw line)
            local bSign, bVal, bName = bare:match("^([%+%-])(%d+) (%a+)$")
            -- Spell power comes in three shapes. A caster wants the damage number, a
            -- healer the healing one, and some items carry both at different values.
            local hBoth, dBoth = bare:match("healing done by up to (%d+) and damage done by up to (%d+)")
            local spBoth = not hBoth and bare:match("damage and healing done by.-by up to (%d+)")
            local healOnly = not hBoth and not spBoth and bare:match("^Increases healing done by up to (%d+)")
            if bSign and PRIMARY[bName] then
              Keep(PRIMARY[bName], tonumber(bVal) * (bSign == "-" and -1 or 1))
            elseif hBoth then
              Keep("heal", tonumber(hBoth))
              Keep("sp", tonumber(dBoth))
            elseif spBoth then
              Keep("sp", tonumber(spBoth))
              Keep("heal", tonumber(spBoth))
            elseif healOnly then
              Keep("heal", tonumber(healOnly))
            else
            for _, p in ipairs(PATTERNS) do
              local a, b = bare:match(p[1])
              if a then
                if p[2] == "school" then
                  -- "damage done by Frost spells" is one school; "damage done by magical
                  -- spells" is every school, and keying that as sp_magical would invent a
                  -- school no profile weights, scoring the item's spell power at zero.
                  if SCHOOL_WORD[a] then
                    Keep("sp_" .. a, tonumber(b))
                  else
                    Keep("sp", tonumber(b))
                  end
                else
                  Keep(p[2], tonumber(a))
                  -- "Spell Power" is one stat for both; a healer needs it counted as healing too
                  if p[3] then Keep(p[3], tonumber(a)) end
                end
                break
              end
            end
            end
            -- an Equip: line nothing above could read (movement speed, a resistance...)
            if kept == keptBefore and t:match("^Equip:") then unscored[#unscored + 1] = t end
          end
        end
      end
    end
    st._raw = raw
    st._unscored = unscored
    cache[key] = st
    return st
  end
end

------------------------------------------------------------------------
-- Talents (WoW Forever uses the modern trait API)
------------------------------------------------------------------------
local talentCache
local function SpellName(spellID)
  if not spellID then return nil end
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(spellID) end
  if GetSpellInfo then return (GetSpellInfo(spellID)) end
end

local TALENT_META = {} -- name -> { entryID, spellID, maxRanks }
local function ReadTalents()
  local ranks = {}
  if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetTreeNodes then
    local configID = C_ClassTalents.GetActiveConfigID()
    local treeIDs = {}
    if configID and C_Traits.GetConfigInfo then
      local info = C_Traits.GetConfigInfo(configID)
      if info and info.treeIDs then treeIDs = info.treeIDs end
    end
    for _, treeID in ipairs(treeIDs) do
      for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
        local node = C_Traits.GetNodeInfo(configID, nodeID)
        local r = node and node.ranksPurchased or 0
        if node then
          local ids = node.entryIDs or (node.activeEntry and { node.activeEntry.entryID }) or {}
          for _, eid in ipairs(ids) do
            local e = C_Traits.GetEntryInfo(configID, eid)
            local d = e and e.definitionID and C_Traits.GetDefinitionInfo(e.definitionID)
            local n = d and (SpellName(d.spellID) or d.overrideName)
            if n and not TALENT_META[n] then
              TALENT_META[n] = { entryID = eid, spellID = d.spellID, maxRanks = node.maxRanks or 1 }
            end
          end
        end
        if r > 0 and node.activeEntry and node.activeEntry.entryID then
          local entry = C_Traits.GetEntryInfo(configID, node.activeEntry.entryID)
          local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
          local name = def and (SpellName(def.spellID) or def.overrideName)
          if name then ranks[name] = math.max(ranks[name] or 0, r) end
        end
      end
    end
  elseif GetTalentInfo and GetNumTalents then -- classic-style fallback
    for tab = 1, (GetNumTalentTabs and GetNumTalentTabs() or 3) do
      for i = 1, (GetNumTalents(tab) or 0) do
        local n, _, _, _, r = GetTalentInfo(tab, i)
        if n and r and r > 0 then ranks[n] = r end
      end
    end
  end
  return ranks
end

local function TalentRank(name)
  if not talentCache then talentCache = ReadTalents() end
  return talentCache[name] or 0
end

local ADDON_VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))
  or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "?"
local talentFactor = {}   -- name -> live / expected (only when the change is certain)
local talentCheck = {}    -- list of { name, status = "ok"|"changed"|"unverified", live, expected }
local CheckTalents
do -- scoped: only CheckTalents reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- Talent values the math relies on, at max rank, as of this version (WoW Forever,
  -- after the Nov 10, 2026 hotfixes). The addon reads the live tooltip of each talent
  -- and warns if the number changed.
  local TALENT_CHECKS = {
    PALADIN = {
      { "Holy Power", "healing bonus of your Holy spells by (%d+)%%", 50 },
      { "Illumination", "(%d+)%% chance to gain Mana", 100 },
      { "Reverence", "Allows (%d+)%% of your Mana", 30 },
      { "Healing Light", "Holy Shock spells by (%d+)%%", 12 },
      { "Boundless Light", "Holy Shock spell by (%d+)%%", 30 },
      { "Infusion of Light", "within 15 sec by ([%d%.]+) sec", 1.0 },
      { "Divine Intellect", "Intellect by (%d+)%%", 10 },
      { "Benediction", "abilities by (%d+)%%", 10 },
      -- retribution (ForeverDB text; unverified until read live)
      { "Divine Strength", "Strength by (%d+)%%", 10 },
      { "Champion of the Light", "(%d+)%% of your Intellect", 60 },
      { "Vengeance", "Holy damage by (%d+)%%", 3 },
      { "Precision", "hit by (%d+)%%", 3 },
    },
    SHAMAN = {
      { "Mental Dexterity", "(%d+)%% of your Intellect", 100 },
      { "Ancestral Knowledge", "Intellect by (%d+)%%", 10 },
      { "Mental Quickness", "(%d+)%% of your Intellect", 30 },
      { "Flurry", "attack speed by (%d+)%%", 30 },
      { "Elemental Devastation", "melee attacks by (%d+)%%", 9 },
      { "Stormstrike", "(%d+)%% weapon damage", 100 },
      { "Elemental Fury", "spells by (%d+)%%", 100 },
      { "Tidal Focus", "hit by (%d+)%%", 5 },
      -- tank profile
      { "Improved Stormstrike", "(%d+)%% chance to reset", 100 },
      { "Reverberation", "Shock spells by ([%d%.]+) sec", 1.0 },
      { "Concussion", "Earth Shock spells by (%d+)%%", 5 },
      { "Toughness", "Stamina by (%d+)%%", 10 },
      { "Improved Reincarnation", "maximum health by (%d+)%%", 8 },
      { "Improved Lightning Shield", "orbs by (%d+)%%", 15 },
    },
    DRUID = {
      { "Natural Instinct", "melee abilities by (%d+)%%", 20 },
    },
    MAGE = {
      { "Ignite", "additional (%d+)%%", 40 },
      { "Critical Mass", "Fire spells by (%d+)%%", 6 },
      { "Precision", "by (%d+)%%", 6 },
      { "Master of Elements", "refund (%d+)%%", 30 },
      { "Arcane Mind", "Intellect by (%d+)%%", 10 },
    },
    WARRIOR = {
      { "Improved Revenge", "Revenge by (%d+)%%", 60 },
      { "Impale", "by (%d+)%%", 20 },
      { "Anticipation", "Defense by (%d+)", 20 },
      { "Cruelty", "by (%d+)%%", 5 },
    },
    WARLOCK = {
      { "Pandemic", "spells by (%d+)%%", 100 },
      { "Ruin", "spells by (%d+)%%", 100 },
      { "Suppression", "hit by (%d+)%%", 5 },
      { "Fel Vitality", "maximum Mana by (%d+)%%", 15 },
      { "Improved Life Tap", "Life Tap spell by (%d+)%%", 20 },
      { "Demonic Embrace", "Stamina by (%d+)%%", 15 },
    },
    ROGUE = {
      { "Precision", "hit by (%d+)%%", 3 },
      { "Dual Wield Specialization", "weapon by (%d+)%%", 50 },
      { "Weapon Expertise", "Parried by (%d+)%%", 2 },
      { "Lethality", "abilities by (%d+)%%", 20 },
    },
    HUNTER = {
      { "Unleashed Fury", "hawks by (%d+)%%", 15 },
      { "Frenzy", "a (%d+)%% attack speed", 30 },
      { "Careful Aim", "(%d+)%% of your Intellect", 100 },
      { "Mortal Shots", "abilities by (%d+)%%", 30 },
      { "Lightning Reflexes", "Agility by (%d+)%%", 15 },
      { "Surefooted", "hit chance by (%d+)%%", 3 },
      { "Ranged Weapon Specialization", "weapons by (%d+)%%", 5 },
    },
  }

  local function TalentTooltipText(meta)
    if C_TooltipInfo and C_TooltipInfo.GetTraitEntry and meta.entryID then
      local ok, data = pcall(C_TooltipInfo.GetTraitEntry, meta.entryID, meta.maxRanks)
      if ok and data and data.lines then
        local t = {}
        for _, l in ipairs(data.lines) do t[#t + 1] = l.leftText or "" end
        local text = table.concat(t, " ")
        if text ~= "" then return text, "trait" end
      end
    end
    local desc
    if C_Spell and C_Spell.GetSpellDescription then desc = C_Spell.GetSpellDescription(meta.spellID)
    elseif GetSpellDescription then desc = GetSpellDescription(meta.spellID) end
    if desc and desc ~= "" then return desc, "spell" end
  end

  function CheckTalents()
    wipe(talentFactor); wipe(talentCheck)
    local _, class = UnitClass("player")
    if not talentCache then talentCache = ReadTalents() end
    for _, chk in ipairs(TALENT_CHECKS[class] or {}) do
      local name, pattern, expected = chk[1], chk[2], chk[3]
      local meta = TALENT_META[name]
      local row = { name = name, expected = expected, status = "unverified" }
      if meta then
        local text, kind = TalentTooltipText(meta)
        local v = text and tonumber(text:match(pattern))
        if v then
          row.live = v
          local maxR = meta.maxRanks
          -- which rank's value is the text showing?
          local shown = text and tonumber(text:match("Rank (%d+)/%d+"))
          local candidates
          if shown and shown > 0 then
            candidates = { shown }          -- the tooltip says which rank it shows
          elseif kind == "trait" then
            candidates = { maxR }           -- we asked for the max rank
          else
            candidates = { 1, maxR }        -- a spell description: rank 1 or max rank
          end
          local ok, atRank = false, maxR
          for _, k in ipairs(candidates) do
            local want = expected * k / maxR
            local tol = math.max(math.min(1, want * 0.1), 0.01)   -- +-1 for whole %, tighter for small values
            if math.abs(v - want) <= tol then ok = true end
          end
          if ok then
            row.status = "ok"
          else
            row.status = "changed"
            atRank = candidates[#candidates]
            -- value scaled to max rank; only trust it when we know which rank was shown
            if #candidates == 1 then
              row.live = v * maxR / atRank
              if row.live >= 5 then row.live = math.floor(row.live + 0.5) end
              talentFactor[name] = row.live / expected
            end
          end
        end
      end
      talentCheck[#talentCheck + 1] = row
    end
    return talentCheck
  end
end

-- The game patching is the one staleness signal the addon can see for itself. Talent
-- numbers are checked separately; this catches everything else, where all the addon can
-- honestly say is that its research predates the build you are now running. Measurements
-- are deliberately NOT cleared: your own play outranks any researched baseline, and a
-- patch does not make what you recorded untrue.
local function BuildNote()
  if not GetBuildInfo then return nil end
  local ok, ver, bld, _, toc = pcall(GetBuildInfo)
  if not ok or not bld then return nil end
  local now = tostring(ver or "?") .. "." .. tostring(bld)
  local was = DB.build
  DB.build = now
  DB.buildToc = toc or DB.buildToc
  if not was or was == now then return nil end
  return was, now
end

local function ChangedTalents()
  local out = {}
  for _, r in ipairs(talentCheck) do
    if r.status == "changed" then out[#out + 1] = r end
  end
  return out
end

-- rank used by the math: real rank, scaled if a talent's value changed since this version
local function TalentRankAdj(name)
  return TalentRank(name) * (talentFactor[name] or 1)
end

local TreePoints
do -- scoped: only TreePoints reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- Talent names per tree, from ForeverTalents' data (CC BY 4.0, Talents Forever).
  local TREES = {
    MAGE = {
      { "Wand Specialization","Improved Channeling","Arcane Resilience","Arcane Subtlety","Magic Absorption","Arcane Concentration","Missile Barrage","Arcane Geometry","Arcane Impact","Arcane Blast","Arcane Shielding","Improved Counterspell","Arcane Meditation","Arcane Wrath","Presence of Mind","Arcane Mind","Arcane Instability","Arcane Power" },
      { "Incineration","Accelerant","Ignite","Flame Throwing","Impact","Burning Soul","Improved Flamestrike","Pyroblast","Improved Fire Blast","Improved Scorch","Improved Fire Ward","Heating Up","Master of Elements","Critical Mass","Blast Wave","Fire Power","Combustion" },
      { "Frost Warding","Improved Frostbolt","Precision","Ice Shards","Frostbite","Improved Frost Nova","Permafrost","Frost Channeling","Improved Blizzard","Ice Lance","Arctic Reach","Ice Block","Shatter","Improved Cone of Cold","Cold Snap","Fingers of Frost","Winter's Chill","Ice Barrier" },
    },
    WARRIOR = {
      { "Improved Heroic Strike","Deflection","Improved Rend","Improved Charge","Improved Tactical Mastery","Improved Overpower","Anger Management","Deep Wounds","Spearing Strike","Two-Handed Weapon Specialization","Impale","Bloodthrill","Sweeping Strikes","Weaponmaster","Improved Slam","Improved Hamstring","Mortal Strike" },
      { "Booming Voice","Cruelty","Lingering Rage","Unbridled Wrath","Furious Precision","Piercing Howl","Blood Craze","Enrage","Dual Wield Specialization","Reckless Swings","Improved Execute","Improved Berserker Rage","Death Wish","Gore Drinker","Improved Intercept","Improved Whirlwind","Flurry","Bloodthirst" },
      { "Improved Bloodrage","Shield Specialization","Iron Will","Anticipation","Improved Revenge","Improved Thunder Clap","Last Stand","Master of Defense","Improved Disarm","Defiance","Improved Sunder Armor","Vanguard","Improved Shield Bash","Improved Shield Wall","Concussion Blow","Focused Rage","Bastion","Shield Slam" },
    },
    SHAMAN = {
      { "Convection","Concussion","Elemental Devastation","Reverberation","Elemental Alacrity","Call of Flame","Elemental Focus","Elemental Warding","Trial by Fire","Eye of the Storm","Earthbound","Elemental Reach","Call of Thunder","Lightning Overload","Elemental Fury","Lightning Mastery" },
      { "Earth's Grasp","Thundering Strikes","Ancestral Knowledge","Guardian Totems","Mental Dexterity","Improved Lightning Shield","Elemental Weapons","Shamanistic Focus","Anticipation","Toughness","Flurry","Stormstrike","Improved Ghost Wolf","Spirit Weapons","Mental Quickness","Improved Stormstrike","Maelstrom Weapon","Rage of the Farseer" },
      { "Improved Healing Wave","Tidal Focus","Mindfulness","Natural Grace","Totemic Focus","Improved Reincarnation","Ancestral Healing","Healing Focus","Water Shield","Tidal Mastery","Restorative Totems","Mana Tide Totem","Healing Way","Nature's Swiftness","Purification","Riptide" },
    },
    DRUID = {
      { "Improved Wrath","Genesis","Moonglow","Improved Moonfire","Nature's Majesty","Nature's Reach","Improved Entangling Roots","Nature's Splendor","Insect Swarm","Vengeance","Improved Starfire","Overgrowth","Nature's Grace","Eclipse","Moonfury","Moonkin Form" },
      { "Ferocity","Furor","Feral Swiftness","Feral Instinct","Brutal Impact","Thick Hide","Shredding Attacks","Savage Fury","Feral Charge","Sharpened Claws","Predatory Strikes","Lacerate","Predatory Discipline","Blood Frenzy","Leader of the Pack","Natural Instinct","Rend and Tear","Natural Reaction","Primal Bite","Shifting Power" },
      { "Nature's Focus","Heart of the Wild","Naturalist","Reflection","Natural Shapeshifter","Subtlety","Gift of Nature","Bloom","Tranquil Spirit","Improved Rejuvenation","Swiftmend","Nature's Swiftness","Living Spirit","Improved Tranquility","Improved Regrowth","Wild Growth" },
    },
    WARLOCK = {
      { "Improved Life Tap","Suppression","Improved Corruption","Grim Reach","Soul Harvest","Improved Drains","Improved Bane of Agony","Fel Concentration","Amplify Curse","Pandemic","Malevolence","Nightfall","Curse of Exhaustion","Siphon Life","Soul Siphon","Shadow Mastery","Wrack" },
      { "Improved Health Funnel","Improved Imp","Demonic Embrace","Unholy Power","Demonic Aegis","Improved Voidwalker","Fel Vitality","Demonic Energies","Improved Sayaad","Demonic Sacrifice","Master Summoner","Decimation","Fel Domination","Demonic Brand","Improved Felhunter","Soul Link","Demonic Knowledge","Master Demonologist","Demonic Pact" },
      { "Destructive Reach","Improved Shadow Bolt","Bane","Molten Skin","Cataclysm","Aftermath","Ruin","Shadowburn","Intensity","Agonizing Flames","Conflagrate","Pyroclasm","Bane of Havoc","Fire and Brimstone","Shadow and Flame","Incinerate" },
    },
    HUNTER = {
      { "Deadly Aspects","Endurance Training","Focused Fire","Improved Aspect of the Monkey","Improved Revive Pet","Pathfinding","Bestial Swiftness","Unleashed Fury","Improved Mend Pet","Ferocity","Summon Hawk","Spirit Bond","Intimidation","Bestial Discipline","Frenzy","Bestial Wrath" },
      { "Hawk Eye","Improved Concussive Shot","Lethal Attacks","Improved Stings","Efficiency","Careful Aim","Rapid Killing","Improved Arcane Shot","Lone Wolf","Trueshot Aura","Mortal Shots","Rapid Recuperation","Barrage","Scatter Shot","Ranged Weapon Specialization","Sniper Shot" },
      { "Improved Tracking","Deflection","Entrapment","Savage Strikes","Survivalist","Improved Wing Clip","Clever Traps","Surefooted","Deterrence","Survival Tactics","Predator's Edge","Counterattack","Resourcefulness","Expose Prey","Survivalist's Discipline","Strider Kick","Lightning Reflexes","Lacerating Strikes" },
    },
    ROGUE = {
      { "Improved Gouge","Remorseless Attacks","Malice","Ruthlessness","Improved Expose Armor","Improved Slice and Dice","Vigor","Blood Splatter","Lethality","Vile Poisons","Cold Blood","Improved Poisons","Relentless Strikes","Venom","Improved Kidney Shot","Seal Fate","Mutilate" },
      { "Coup de Grace","Efficient Strikes","Lightning Reflexes","Puncturing Wounds","Deflection","Precision","Improved Sprint","Endurance","Riposte","Composure","Improved Kick","Flawless Execution","Weapon Expertise","Aggression","Dual Wield Specialization","Blade Flurry","Hack and Slash","Flash of Steel","Adrenaline Rush" },
      { "Setup","Master of Deception","Opportunity","Dirty Deeds","Camouflage","Improved Ambush","Dirty Tricks","Initiative","Premeditation","Serrated Blades","Elusiveness","Ghostly Strike","Quick Getaway","Heightened Senses","Preparation","Hemorrhage","Boot Knife","Death Mark" },
    },
    -- ForeverDB talent calculator, client 1.60.1.71139 (Holy, Protection, Retribution)
    PALADIN = {
      { "Spiritual Focus","Divine Strength","Healing Light","Reverence","Improved Seals","Purifying Power","Divine Favor","Illumination","Holy Conduit","Divine Precision","Infusion of Light","Oath of Light","Consecrated Ground","Holy Shock","Boundless Light","Holy Power","Light's Vigil" },
      { "Divine Intellect","Redoubt","Precision","Guardian's Favor","Sacred Duty","Templar's Bulwark","Improved Hammer of Justice","Shield Specialization","Toughness","Swift Judgement","Improved Righteous Fury","Anticipation","Stoicism","Holy Shield","Reckoning","Iron Creed","Shieldsworn" },
      { "Deflection","Benediction","Improved Judgement","Conviction","Sanctified Judgement","Vindication","Unyielding Faith","Seal of Command","Pursuit of Justice","Eye for an Eye","Sacred Arbiter","Two-Handed Weapon Specialization","Turn Evil","Repentance","Vengeance","Champion of the Light","Unsealed Wrath" },
    },
    -- Forever's priest trees (client 1.60.1.71139 via ForeverDB's talent calculator): 1 Discipline, 2 Holy, 3 Shadow
    PRIEST = {
      { "Power in Light","Wand Specialization","Twin Disciplines","Silent Resolve","Holy Precision","Mental Strength","Martyrdom","Mental Agility","Inner Focus","Improved Power Word: Shield","Meditation","Improved Inner Fire","Improved Mana Burn","Soul Warding","Penance","Renewed Hope","Divine Aegis","Power Infusion" },
      { "Twilight Focus","Improved Renew","Holy Specialization","Spell Warding","Divine Fury","Holy Nova","Blessed Recovery","Inspiration","Holy Reach","Improved Healing","Searing Light","Holy Binding","Litany of Light","Spirit of Redemption","Spiritual Guidance","Spiritual Healing","Prayer of Mending" },
      { "Shadow Focus","Blackout","Spirit Tap","Improved Mind Blast","Improved Shadow Word: Pain","Shadow Reach","Improved Psychic Scream","Mind Flay","Improved Mind Flay","Dark Inspiration","Vampiric Embrace","Shadow Weaving","Silence","Devouring Contagion","Early Demise","Darkness","Shadowform" },
    },
  }

  function TreePoints(class)
    local trees, pts = TREES[class], { 0, 0, 0 }
    if not trees then return pts end
    if not talentCache then talentCache = ReadTalents() end
    for i, list in ipairs(trees) do
      for _, n in ipairs(list) do pts[i] = pts[i] + (talentCache[n] or 0) end
    end
    return pts
  end
end

local function KnowsSpell(name)
  local id
  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(name)
    id = info and info.spellID
  elseif GetSpellInfo then
    id = select(7, GetSpellInfo(name))
  end
  if not id then return false end
  if IsPlayerSpell then return IsPlayerSpell(id) end
  return true
end

------------------------------------------------------------------------
-- Shared helpers
------------------------------------------------------------------------
local function ratingPer(base, level)
  if not DB.scale then return base end
  local L = math.max(10, math.min(60, level or 60))
  return base * math.max(L - 8, 2) / 52
end
-- Agility -> crit, and Intellect -> spell crit, at level 60. Forever uses the vanilla
-- figures, not the 2.0 ones: Hunters need 53 Agility per 1%, not the 33 that every
-- post-TBC table quotes. Both climb with level, so they go through ratingPer like the
-- ratings do. Intellect gives Warriors and Rogues no spell crit at all.
-- Sources: warcraft.wiki.gg crit tables, Tseric's level-60 Intellect figures, and
-- RankedBoost's Forever stat pages.
local CRIT_PER = {
  SHAMAN  = { agi = 20,    int = 59.2 },
  WARRIOR = { agi = 20 },
  DRUID   = { agi = 20,    int = 60 },
  WARLOCK = { agi = 20,    int = 60.6 },
  ROGUE   = { agi = 29 },
  HUNTER  = { agi = 53 },
  MAGE    = { agi = 19.44, int = 59.5 },
  PRIEST  = { agi = 20,    int = 59.5 },
  PALADIN = { agi = 19.77, int = 54 },
}

local function ItemHitPct(st, level)
  if not st then return 0 end
  return (st.hitp or 0) + (st.hitr or 0) / ratingPer(10, level)
end
local function ItemExpPct(st, level)
  if not st then return 0 end
  return (st.expp or 0) + (st.expr or 0) / ratingPer(10, level)
end

------------------------------------------------------------------------
-- Profiles. Each returns weights (score per point) from the live character c.
-- Shared keys: str agi int sta spi ap sp mp5 armor pierce critp critr hitp hitr
-- expp expr haster wdps; casters also sp_<School>. Optional: ohdps, wanddps.
------------------------------------------------------------------------
local ARMOR_W = 0.01

local function casterBase(c, perLevel)
  local D = math.max(c.sp + perLevel * c.level, 20)
  return D, D / 100
end
local function meleeBase(c, weaponTerm)
  local D = math.max(c.ap + 14 * weaponTerm, 50)
  return D, D / 100
end

local PROFILES = {}
-- Combat measurements feed the weights through this (filled in by the Combat section below).
-- For(key) returns what was measured for the context you gear for, or nil.
local CalHook = { For = function() return nil end }
local function Mix(model, measured, blend)
  if not measured then return model end
  return model + (measured - model) * blend
end
-- How much of the time a buff was actually up, blended in by how much data there is.
-- 'assumed' is what the model takes it to be when nothing has been measured.
local function Uptime(c, name, assumed)
  local cal = c.cal
  local v = cal and cal.buffs and cal.buffs[name]
  if v == nil then return assumed end
  return Mix(assumed, v, cal.b or 0)
end

-- Caps. Leveling: mobs your level miss 5% of swings and 4% of spells. Level 60 defaults
-- are for raid bosses (level 63): 8% melee/ranged hit, 6.5% expertise (their dodge, from
-- behind), 17% spell hit. Fixed by the game, so not a setting.
local function MeleeCaps(level)
  if level >= 60 then return { hit = 8, exp = 6.5 } end
  return { hit = 5, exp = 5 }
end
local function RangedCaps(level)
  if level >= 60 then return { hit = 8, exp = 0 } end
  return { hit = 5, exp = 0 }
end
local function SpellCaps(level)
  if level >= 60 then return { hit = 17, exp = 0 } end
  return { hit = 4, exp = 0 }
end
-- +1% spell hit as a fraction of damage: 1 / your current chance to land a spell
local function SpellHitMul(c)
  local miss = (c.level >= 60) and 17 or 4
  return 1 / (1 - (miss - math.min(c.hitNow or 0, miss)) / 100)
end
-- +1% crit as a fraction of damage: the crit bonus, diluted by the crit you already have
local function CritMul(bonus, critNow)
  return bonus / (1 + math.max(critNow or 0, 0) / 100 * bonus)
end

-- Enhancement damage weights. tank = true: one-hander with Rockbiter Weapon
-- (no Windfury), spells are a bigger share (Earth Shock, Fire Nova, Lightning
-- Shield) and more swings mean more Rockbiter threat.
local function EnhWeights(c, manaW, tank)
  local D, p = meleeBase(c, c.wdps)
  local fl, ed, md, ak, mq, mw = c.t("Flurry"), c.t("Elemental Devastation"), c.t("Mental Dexterity"), c.t("Ancestral Knowledge"), c.t("Mental Quickness"), c.t("Maelstrom Weapon")
  local wf, ss = (not tank) and KnowsSpell("Windfury Weapon"), c.t("Stormstrike")
  -- Nov 10, 2026 hotfixes: Mental Dexterity 33/66/100%, Stormstrike 100% weapon damage
  -- on an 8 sec cooldown, Maelstrom Weapon 6-10 procs/min, Windfury Weapon + Totem stack.
  -- Elemental Weapons: Windfury Weapon effect +13/27/40% (live tooltip), so every
  -- Windfury-driven term below is x(1 + wfMul). Its Rockbiter +7/13/20% AP is already in
  -- the live Attack Power (no separate term), and Flametongue/Frostbrand +5/10/15% sit
  -- inside the spell share, so neither is modelled separately.
  local wfMul = ({ [0] = 0, 0.13, 0.27, 0.40 })[c.t("Elemental Weapons")] or 0.40
  local wfK = wf and (1 + wfMul) or 0
  local critPct  = p * (1 + 0.35 * fl / 5 + 0.08 * wfK)
  local hitPct   = p * 1.05 * (1 + 0.08 * fl / 5)
  local spAP     = (tank and 0.7 or 0.4) + 0.15 * mw / 5
  local spellCrit = p * 0.1 + critPct * 0.18 * ed / 3
  local akMul = 1 + 0.02 * ak
  local nat, fire = 0.7, 0.3
  if tank then nat, fire = 0.5, 0.5 end
  if not tank then
    -- Damage = melee (scales with Attack Power) + spells (shocks, Maelstrom Weapon Lightning
    -- Bolts, Lightning Shield, Flametongue). Checked against MythicSim's Enhancement weights.
    local s = 0.2 + 0.03 * mw                      -- spell share of damage
    local s0 = s
    if c.cal and c.cal.spell then s = math.max(0.05, math.min(0.7, Mix(s, c.cal.spell, c.cal.b))) end
    local m = 1 - s
    D = math.max(c.ap + 14 * c.wdps, 50) / m
    p = D / 100
    -- the 0.12 assumes Flurry is up about 60% of the time; measured uptime replaces that
    local fu = Uptime(c, "Flurry", 0.6) / 0.6
    local meleeCrit = p * m * CritMul(1 + 0.12 * fl / 5 * fu + 0.03 * wfK, c.crit)
    spellCrit = p * s * CritMul(0.5 + 0.1 * ed, c.crit)
    local meleeHit = p * (m + 0.6 * s) * 1.05      -- swings that land also feed Maelstrom and Flurry
    local spellHit = p * s * 1.3
    spAP = 0.6 + 0.15 * mw
    local dw = {
      str = 2, ap = 1,
      agi = meleeCrit / 20 + 2 * ARMOR_W,
      int = akMul * (md / 3 + 0.15 * mq * spAP + 15 * manaW + spellCrit / 59.2),
      sp = spAP, sp_Nature = spAP * 0.5, sp_Fire = spAP * 0.5,
      sta = 0.15, spi = 0.175 * 20 * manaW + 0.05, mp5 = manaW * 36,
      wdps = 14 + 0.3 * ss + 1.0 * wfK,
      critp = meleeCrit + spellCrit, critr = (meleeCrit + spellCrit) / ratingPer(14, c.level),
      hitp = meleeHit + spellHit, hitr = (meleeHit + spellHit) / ratingPer(10, c.level),
      expp = meleeHit, expr = meleeHit / ratingPer(10, c.level),
      haster = p * 0.48 / ratingPer(10, c.level),
      pierce = p * 0.185 * s, armor = ARMOR_W,
    }
    -- Improved Stormstrike resets off YOUR dodges and parries, so to a damage build it is
    -- worth exactly as much as things actually swing at you: soloing, where you tank every
    -- pull yourself, that is a lot; with someone else holding aggro it is nothing. The tank
    -- profile prices it from a model (see TankThreat); here it is priced only from the
    -- avoidance counter, and stays at zero until there is enough of it to say. A damage
    -- spec should not be told a tanking talent is good on an assumption.
    local iss = c.t("Improved Stormstrike")
    local meas = c.cal and c.cal.avoid
    if iss > 0 and ss > 0 and meas and meas.swings >= 50 and (c.cal.fightLen or 0) > 0 then
      local speed = 2.5
      if UnitAttackSpeed then
        local ok, v = pcall(UnitAttackSpeed, "player")
        if ok and type(v) == "number" and v > 0 then speed = v end
      end
      local ssHit = speed * ((c.wdps or 0) + (c.ap or 0) / 14)
      local perPct = (meas.perFight / c.cal.fightLen) * 0.01 * 0.5 * iss * 0.8 * ssHit * 14
      local parry = (c.parry or 0) > 0
      dw.dodgep = perPct
      dw.parryp = parry and perPct or nil
      dw.dodger = perPct / ratingPer(12, c.level)
      dw.parryr = parry and perPct / ratingPer(15, c.level) or nil
      dw.agi = dw.agi + perPct / 20
    end
    return dw, D, { spell = s, model = s0, soft = spellHit / (meleeHit + spellHit) }
  end
  local w = {
    str = 2, ap = 1,
    agi = critPct / 20 + (tank and 0 or 2 * ARMOR_W),
    int = akMul * (md / 3 + 0.15 * mq * spAP + 15 * manaW + spellCrit / 59.2),
    sp = spAP, sp_Nature = spAP * nat, sp_Fire = spAP * fire,
    sta = tank and 0 or 0.15, spi = 0.175 * 20 * manaW + 0.05, mp5 = manaW * 36,
    wdps = 14 + 0.3 * ss + 1.0 * wfK, -- ss = Stormstrike rank scaled by its live damage
    critp = critPct, critr = critPct / ratingPer(14, c.level),
    hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
    expp = hitPct * 0.95, expr = hitPct * 0.95 / ratingPer(10, c.level),
    haster = p * (tank and 0.9 or 0.75) / ratingPer(10, c.level),
    pierce = p * 0.185 * 0.2, armor = tank and 0 or ARMOR_W,
  }
  return w, D
end

PROFILES.enhancement = {
  name = "Enhancement", class = "SHAMAN", tree = 2, unit = "Attack Power",
  weapons = "2h", icon = "Spell_Nature_LightningShield",
  defaultCaps = MeleeCaps,
  -- level 60: past the 8% melee cap, hit still helps your spells up to 17%
  softHit = function(c)
    if c.level < 60 then return nil end
    local _, _, x = EnhWeights(c, 0, false)
    return { extra = 9, factor = x.soft }
  end,
  other = function(c)
    local _, _, x = EnhWeights(c, 0, false)
    return x.spell, "Spells"
  end,
  agiCrit = 20, intCrit = 59.2,
  weights = function(c, manaW) return EnhWeights(c, manaW, false) end,
  intAP = function(c) return (1 + 0.02 * c.t("Ancestral Knowledge")) * c.t("Mental Dexterity") / 3 end,
  intAPName = "Mental Dexterity",
}

local TANK = {
  esUse = 0.5,      -- Earth Shock cast on half its cooldowns (mana)
  esThreat = 2,     -- Earth Shock threat = 2x its damage (Classic value; Forever: "high amount of threat")
  esCoef = 0.386,   -- Earth Shock spell power coefficient (Forever data)
  fnTargets = 3,    -- average pack size hit by Fire Nova
  fnUse = 0.5,      -- Fire Nova on half its cooldowns
  fnCoef = 0.143,   -- Fire Nova coefficient since Oct 15
  lsUse = 0.5,      -- Lightning Shield orbs firing half the time (recasts, Water Shield swaps)
  lsCoef = 0.33,    -- Lightning Shield coefficient (estimate, not published)
  phys = 0.85,      -- share of damage taken that is physical (estimate)
  mobLevels = 2,    -- mobs are this many levels above you (dungeon bosses)
}

local TankThreat
do -- scoped: only TankThreat reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- Highest learned rank's base value at your level: { learn level, value }.
  -- Values are Forever's level-60 tooltip numbers (Wowhead Forever data).
  local function RankValue(tbl, L)
    local v = 0
    for _, r in ipairs(tbl) do if L >= r[1] then v = r[2] end end
    return v
  end
  local EARTH_SHOCK = { {4,22},{8,40},{14,71},{24,135},{36,248},{48,391},{60,548} }
  local FIRE_NOVA   = { {12,35},{22,58},{32,134},{42,207},{52,313} }
  local LIGHT_SHIELD = { {8,13},{16,24},{24,40},{32,64},{40,96},{48,134},{56,178} }

  -- Threat part of the tank score. Threat in AP units (14 AP = 1 damage per second),
  -- x 1.3 from Spirit Weapons on everything (cancels out in the %).
  -- Melee with Rockbiter + Earth Shock + Fire Nova + Lightning Shield.
  function TankThreat(c, manaW)
    local lsUp = Uptime(c, "Lightning Shield", TANK.lsUse)
    local w, Dm = EnhWeights(c, manaW, true)
    local L = c.level
    local es = KnowsSpell("Earth Shock") and RankValue(EARTH_SHOCK, L) or 0
    local fn = KnowsSpell("Fire Nova") and RankValue(FIRE_NOVA, L) or 0
    local ls = KnowsSpell("Lightning Shield") and RankValue(LIGHT_SHIELD, L) or 0
    local ils = 1 + 0.05 * c.t("Improved Lightning Shield")
    local T = TANK
    -- per-second threat, converted to AP units (x14)
    local esCD = 6 - 0.2 * c.t("Reverberation")                  -- 5/5: 5 sec cooldown
    local conc = 1 + 0.01 * c.t("Concussion")
    es = es * conc
    local esD = 14 * T.esThreat * es / esCD * T.esUse
    local fnD = 14 * fn * T.fnTargets / 10 * T.fnUse
    local lsD = 14 * ls * ils / 3.5 * lsUp
    local spES = es > 0 and 14 * T.esThreat * T.esCoef * conc / esCD * T.esUse or 0
    local spFN = fn > 0 and 14 * T.fnCoef * T.fnTargets / 10 * T.fnUse or 0
    local spLS = ls > 0 and 14 * T.lsCoef * ils / 3.5 * lsUp or 0
    local D = Dm + esD + fnD + lsD
    local sp = spES + spFN + spLS
    w.sp = sp
    w.sp_Nature = spES + spLS
    w.sp_Fire = spFN
    -- Mental Quickness: Intellect as spell damage
    w.int = w.int + 0.15 * c.t("Mental Quickness") * (1 + 0.02 * c.t("Ancestral Knowledge")) * sp
    -- Forever unifies hit and crit: they also apply to the spell share of your threat
    local spellD = D - Dm
    w.hitp = w.hitp + spellD / 100
    w.hitr = w.hitp / ratingPer(10, L)
    w.expp = w.expp                                               -- expertise is melee only
    w.critp = w.critp + spellD / 100 * 0.5                          -- spell crits: +50%
    w.critr = w.critp / ratingPer(14, L)
    -- Improved Stormstrike: each dodge or parry has a 50% (per rank) chance to reset
    -- Stormstrike. Extra Stormstrikes per second per +1% avoidance, at ~0.5 enemy
    -- swings per second, with Stormstrike on cooldown ~80% of the time.
    local iss = c.t("Improved Stormstrike")
    if iss > 0 and c.t("Stormstrike") > 0 then
      local speed = 2.5
      if UnitAttackSpeed then
        local ok, v = pcall(UnitAttackSpeed, "player")
        if ok and type(v) == "number" and v > 0 then speed = v end
      end
      local ssHit = speed * ((c.wdps or 0) + (c.ap or 0) / 14)      -- 100% weapon damage
      -- Enemy swings per second: 0.5 is the model's guess, but if the avoidance counter has
      -- seen real fights, use what actually swung at you. Killing things that die in three
      -- hits is nothing like standing in melee, and this talent is worth what your exposure
      -- says it is, not what a default assumes.
      local swings = 0.5
      local meas = c.cal and c.cal.avoid
      if meas and meas.swings >= 50 and (c.cal.fightLen or 0) > 0 then
        swings = Mix(0.5, meas.perFight / c.cal.fightLen, c.cal.b or 0)
      end
      local perPct = swings * 0.01 * 0.5 * iss * 0.8 * ssHit * 14    -- AP units per +1%
      local parry = (c.parry or 0) > 0
      w.dodgep = (w.dodgep or 0) + perPct
      w.parryp = (w.parryp or 0) + (parry and perPct or 0)
      w.dodger = (w.dodger or 0) + perPct / ratingPer(12, L)
      w.parryr = (w.parryr or 0) + (parry and perPct / ratingPer(15, L) or 0)
      w.agi = w.agi + perPct / 20
      w.def = (w.def or 0) + perPct * 0.04 * (parry and 2 or 1)
      w.defr = (w.defr or 0) + perPct * 0.04 * (parry and 2 or 1)
    end
    return w, D, { melee = Dm, es = esD, fn = fnD, ls = lsD }
  end
end

-- Survival part of the tank score: how much each stat raises your effective
-- health (damage you can take before dying, after armor and avoidance), as a
-- fraction. Uses your live health, armor, dodge, parry and block.
local function ArmorDR(armor, attackerLevel)
  if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness then
    local ok, v = pcall(C_PaperDollInfo.GetArmorEffectiveness, armor, attackerLevel)
    if ok and type(v) == "number" then return v end
  end
  local K = (attackerLevel < 60) and (400 + 85 * attackerLevel) or (-22167.5 + 467.5 * attackerLevel)
  return math.min(armor / (armor + K), 0.75)
end
local function TankSurvival(c)
  local L = c.level
  local T = TANK
  local tough = 1 + 0.02 * c.t("Toughness")
  local hpPerSta = 10
  if UnitHPPerStamina then
    local ok, v = pcall(UnitHPPerStamina, "player")
    if ok and type(v) == "number" and v > 0 then hpPerSta = v end
  end
  local reinc = 1 + 0.04 * c.t("Improved Reincarnation")          -- +4% max health per rank
  local staHP = hpPerSta * tough * reinc * (c.race == "Tauren" and 1.05 or 1)
  local hp = math.max(c.hp or 0, 100)
  local mob = L + T.mobLevels
  local armor = math.max(c.armor or 0, 0)
  local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
  local armorW = T.phys * (dr1 - dr0) / 100 / (1 - dr0)   -- +1 armor: fraction more effective health
  local parry = (c.parry or 0) > 0
  local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
  local perPct = T.phys * 0.01 / (1 - avoid)               -- +1% dodge/parry
  local avgHit = 20 + 5 * L                                 -- typical mob hit (estimate) for block value
  local blockFrac = c.shield and math.min((c.blockValue or 0) / avgHit, 1) or 0
  local s = {
    sta = staHP / hp,
    armor = armorW,
    agi = 2 * armorW + perPct / 20,                         -- 2 armor + dodge (20 Agility per 1%)
    dodgep = perPct,
    parryp = parry and perPct or 0,
    -- 1 defense = 0.04% dodge, miss, parry (if you can parry), block, and 0.04% fewer crits taken
    -- crits taken count double: a crit is 2 hits at once, the spike that kills tanks
    def = perPct * 0.04 * (2 + (parry and 1 or 0) + 2) + perPct * 0.04 * blockFrac,
    blockp = perPct * blockFrac,
    blockv = c.shield and ((c.block or 0) / 100) * T.phys / (1 - avoid) / avgHit or 0,
  }
  if c.shield then s.str = s.blockv / 20 end                -- 20 Strength = 1 block value
  s.dodger = s.dodgep / ratingPer(12, L)
  s.parryr = s.parryp / ratingPer(15, L)
  s.blockr = s.blockp / ratingPer(5, L)
  s.defr = s.def                                            -- Forever: 1 Defense Rating = 1 defense
  return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = parry }
end

-- Tank score = threat share x (% more threat) + survival share x (% more effective
-- health), x 1000. So 10 score = 1% overall. /gm tank <survival %> sets the mix.
PROFILES.enhtank = {
  name = "Enhancement Tank", class = "SHAMAN", tree = 2, unit = "Attack Power",
  weapons = "tank", tank = true, icon = "Spell_Nature_RockBiter", pctLabel = "overall",
  threatParts = function(c)
    local _, Dt, p = TankThreat(c, DB.manaCare * 2)
    return { { "Melee (Rockbiter)", p.melee, "gold" }, { "Earth Shock", p.es, "teal" }, { "Fire Nova", p.fn, "orange" },
      { "Lightning Shield", p.ls, "blue" } }, Dt,
      "All of it x1.3 from Spirit Weapons. Spell power raises the spell parts; hit and crit help all of it."
  end,
  survival = function(c) return TankSurvival(c) end,
  defaultCaps = { hit = 5, exp = 10 },  -- from the front mobs dodge (5%) and parry (5%)
  agiCrit = 20, intCrit = 59.2,
  weights = function(c, manaW)
    local thr, Dt = TankThreat(c, manaW * 2)        -- mana is a tank's main limit
    local surv = TankSurvival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or 50)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / Dt * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    return w, 1000
  end,
  intAP = function(c) return (1 + 0.02 * c.t("Ancestral Knowledge")) * c.t("Mental Dexterity") / 3 end,
  intAPName = "Mental Dexterity",
}

------------------------------------------------------------------------
-- Protection Warrior. Numbers checked against the wowsims/forever sim, the
-- wowsims-based stat weights (Pre-BiS, defense cap, 5/15/31) and MythicSim's
-- threat weights (0/20/31). See the Talents tab for what is assumed.
------------------------------------------------------------------------
local PROT = {
  revAP = 0.575,      -- Revenge: 22.5% AP, with its threat modifier, per white-AP unit of threat
  revBase = 623,      -- Revenge's base damage in the same units, at level 60
  slamBV = 4.67,      -- Shield Slam: 2x block value every 6 sec, in the same units
  sunderAP = 1.74,    -- Sunder Armor / Heroic Strike threat that scales with Attack Power
  flat = { sunder = 1700, revenge = 1400, slam = 900, other = 800 },  -- flat ability threat at 60
  hit = 0.0124, exp = 0.0248,  -- +1% hit; +1% expertise (takes 1% off dodge and 1% off parry)
  blockUp = 0.7,      -- share of hits blocked with Shield Block kept up
  avoid = 0.25,       -- avoidance vs the same effective health: sims value it low for a warrior
  bossHit = 1700,     -- a level 60 boss hit after armor, for what block value saves
  defEP = 15,         -- 1 defense below the crit cap = 15 Stamina (wowsims stat weights)
}
local function ProtThreat(c)
  local L, P = c.level, PROT
  local f = L / 60
  local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
  local white = c.ap + 14 * c.wdps
  local hasRev, hasSun = KnowsSpell("Revenge"), KnowsSpell("Sunder Armor")
  local hasSlam = c.shield and c.t("Shield Slam") > 0
  local rAP = hasRev and P.revAP * (1 + 0.2 * c.t("Improved Revenge")) or 0
  local rev = hasRev and (rAP * c.ap + P.revBase * f) or 0
  local slam = hasSlam and (P.slamBV * bv + 1003 + (L - 40) * 26) or 0
  local sun = hasSun and P.sunderAP * c.ap or 0
  local flat = f * ((hasSun and P.flat.sunder or 0) + (hasRev and P.flat.revenge or 0)
    + (hasSlam and P.flat.slam or 0) + P.flat.other)
  local U = white + rev + slam + sun + flat
  local dmg = white + rev + slam
  local apW = 1 + rAP + (hasSun and P.sunderAP or 0)
  local critp = 0.01 * dmg * (1 + 0.1 * c.t("Impale")) * 1.4   -- crits also give rage and Deep Wounds
  local hasteP = 0.01 * (white + 0.3 * (U - white))
  local w = {
    ap = apW, wdps = 14, blockv = hasSlam and P.slamBV or 0,
    critp = critp, critr = critp / ratingPer(14, L), agi = critp / 20,
    hitp = P.hit * U, hitr = P.hit * U / ratingPer(10, L),
    expp = P.exp * U, expr = P.exp * U / ratingPer(10, L),
    haster = hasteP / ratingPer(10, L),
    int = 0, spi = 0, sp = 0, mp5 = 0,
  }
  w.str = 2 * apW + w.blockv / 20              -- 1 Strength = 2 AP; 20 Strength = 1 block value
  return w, U, { white = white, rev = rev, slam = slam, sun = sun, flat = flat }
end

local function ProtSurvival(c)
  local L, P = c.level, PROT
  local hpPerSta = 10
  if UnitHPPerStamina then
    local ok, v = pcall(UnitHPPerStamina, "player")
    if ok and type(v) == "number" and v > 0 then hpPerSta = v end
  end
  local staHP = hpPerSta * (c.race == "Tauren" and 1.05 or 1)
  local hp = math.max(c.hp or 0, 100)
  local mob = L + (L >= 60 and 3 or 2)
  local armor = math.max(c.armor or 0, 0)
  local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
  local phys = 0.9
  local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
  local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
  local perPct = P.avoid * phys * 0.01 / (1 - avoid)
  local avgHit = (L >= 60) and P.bossHit or (20 + 5 * L)
  local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
  local blockUp = Uptime(c, "Shield Block", P.blockUp)
  local blocked = c.shield and math.min(1, math.max(blockUp, (c.block or 0) / 100)) or 0
  local blockFrac = math.min(bv / avgHit, 1)
  local s = {
    sta = staHP / hp, armor = armorW,
    agi = 2 * armorW + perPct / 20,
    dodgep = perPct, parryp = perPct,
    blockp = perPct * blockFrac * (1 - blockUp) * 2,       -- Shield Block already covers most hits
    blockv = blocked * phys / avgHit,
  }
  if c.shield then s.str = s.blockv / 20 end
  -- past the crit cap: 0.04% dodge, parry, miss and block per point
  s.def = 0.04 * (3 * perPct + s.blockp)
  s.dodger = s.dodgep / ratingPer(12, L)
  s.parryr = s.parryp / ratingPer(15, L)
  s.blockr = s.blockp / ratingPer(5, L)
  s.defr = s.def
  return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = true }
end

PROFILES.protection = {
  name = "Protection Warrior", class = "WARRIOR", tree = 3, unit = "Attack Power",
  weapons = "tank", tank = true, mix = 45, icon = "Ability_Warrior_DefensiveStance", pctLabel = "overall",
  -- level 60 bosses (63): 8% hit, 6.5% expertise takes dodge off the table. Leveling: 5% / 5%.
  defaultCaps = function(level)
    if level >= 60 then return { hit = 8, exp = 6.5, def = 440 } end
    return { hit = 5, exp = 5, def = 0 }
  end,
  agiCrit = 20,
  weights = function(c)
    local thr, U = ProtThreat(c)
    local surv = ProtSurvival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or 45)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / U * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    -- below the defense cap bosses can crit you: each point is worth 15 Stamina (sim weights)
    w.defcap = math.max(PROT.defEP * a * surv.sta * 1000, w.def)
    return w, 1000
  end,
  threatParts = function(c)
    local _, U, p = ProtThreat(c)
    return { { "White hits", p.white, "gold" }, { "Revenge", p.rev, "teal" }, { "Shield Slam", p.slam, "orange" },
      { "Sunder / Heroic Strike", p.sun, "blue" }, { "Flat ability threat", p.flat, "purple" } }, U,
      "All of it x1.8 from Defensive Stance (and Defiance), which doesn't change what stats are worth. Flat ability threat doesn't grow with gear."
  end,
  survival = function(c) return ProtSurvival(c) end,
}

------------------------------------------------------------------------
-- Fury Warrior: dual-wield, Bloodthirst + Whirlwind, Heroic Strike with spare Rage, Execute
-- below 20%, Deep Wounds. Research and the comparison with published weights:
-- docs/profile-drafts/fury.md (MythicSim's Forever Fury weights, 18/31/2).
--
-- The model works out damage per second (before armor) from the hit table, the Rage budget
-- and the rotation. Each weight is the extra damage from one more point of that stat divided
-- by the extra damage from 1 Attack Power, so weights are in Attack Power units. D = damage /
-- (damage per Attack Power), so D / 100 is the score per +1% damage.
--
-- Rage: Forever normalizes white-hit Rage (3.46 x weapon speed per main-hand hit, 4.5 for a
-- two-hander, half for the off hand, double on a crit), so Rage per second depends on swings
-- landed, not damage. Hit, expertise, crit and haste make Rage; Strength and weapon damage
-- don't. Bloodthirst and Whirlwind are paid first; the rest goes to Heroic Strike, or to
-- Execute in the last 20% of a fight. Short of Rage, Bloodthirst and Whirlwind go out less.
------------------------------------------------------------------------
PROFILES.fury = {
  name = "Fury Warrior", class = "WARRIOR", tree = 2, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Warrior_InnerRage",
  agiCrit = 20,          -- Agility gives warriors crit (20 per 1%) and armor, no Attack Power
  wdpsWhy = "white swings, Heroic Strike and Whirlwind use your weapon; Bloodthirst and Execute don't",
  -- The caps are the hit table of the encounter the weights are for (a dungeon pull at 60 is
  -- level 62 mobs: 6% / 6%, not a boss's 8% / 6.5%).
  defaultCaps = function(level)
    local P = PROFILES.fury
    local h = P.hitTable(level, P.ctxFor(level, CalHook.For("fury")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- Hit tables by target, from wowsims/forever's core (S5 in fury.md; MythicSim uses the same):
  -- per point of the target's defense over your weapon skill (5 a level): miss 5% + 0.1%, or
  -- + 0.2% once more than 10 over (8% at +3); dodge 5% + 0.1% (from behind, no parry); glancing
  -- 10% of white swings + 10% per level above you, for 0.91-0.99 damage at your level, 0.80-0.90
  -- at +2, 0.55-0.75 at +3 (gloss = 1 - average); crit suppression 0.2% (2% at +2, 3% at +3).
  -- bleed: Deep Wounds ignores armor, worth about 20% more on a sundered boss, 15% on mobs (guess).
  tables = {
    boss  = { miss = 8, dodge = 6.5, glance = 0.40, gloss = 0.35, supp = 3, bleed = 1.25 },  -- level 63
    plus2 = { miss = 6, dodge = 6,   glance = 0.30, gloss = 0.15, supp = 2, bleed = 1.15 },  -- dungeon mobs
    same  = { miss = 5, dodge = 5,   glance = 0.10, gloss = 0.05, supp = 0, bleed = 1.15 },  -- your level
  },
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec (sourced for raid: MythicSim's default 3 min; others guesses)
  --   charge Charge opens the fight (9 Rage, +3 per Improved Charge rank), spread over T (guess)
  --   hurt   Rage per second from being hit: you tank your own pulls solo (guess, fury.md U2)
  --   wwT    targets Whirlwind hits (guess: a dungeon pack keeps two in reach on average)
  -- raid:    one level 63 boss, 3 min, raid buffs, nobody hits you, no Charge at the pull.
  -- dungeon: a pull of level 62 mobs, 40 sec, the tank holds them, Whirlwind on packs.
  -- solo:    one mob your level, 25 sec, opened with Charge, it hits you.
  -- Downtime between fights doesn't matter: Rage drains out of combat whatever you wear.
  enc = {
    raid    = { T = 180, charge = false, hurt = 0, wwT = 1 },
    dungeon = { T = 40,  charge = true,  hurt = 0, wwT = 2 },
    solo    = { T = 25,  charge = true,  hurt = 1, wwT = 1 },
  },
  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  hitTable = function(level, ctx)
    local t = PROFILES.fury.tables
    if ctx == "solo" then return t.same end
    if ctx == "raid" and (level or 0) >= 60 then return t.boss end
    return t.plus2                                -- dungeons, and a low-level "raid" (dungeon mobs)
  end,
  encounter = function(c)
    local P, cal = PROFILES.fury, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = P.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, bonus damage }: Heroic Strike ranks 1-9 (rank 9 = +157, the MythicSim engine's)
  HS_RANKS = { {1,11},{8,21},{16,32},{24,44},{32,58},{40,80},{48,111},{56,138},{60,157} },
  -- { level, base damage, damage per extra Rage }: Execute ranks 1-5 (rank 5 = 600 + 15/Rage;
  -- Execute does not scale with Attack Power)
  EXEC_RANKS = { {24,125,3},{32,200,6},{40,325,9},{48,450,12},{56,600,15} },
  -- Assumptions the sources don't fix (fury.md §10)
  assume = {
    execute = 0.2,       -- share of a fight spent under 20% health (Execute range)
    execExtra = 20,      -- Rage an Execute spends beyond its cost
    rsRage = 0.8,        -- Reckless Swings: 20 Rage per 15 sec, pressed on 60% of cooldowns
    ibrRage = 0.083,     -- Improved Berserker Rage, per rank: 10 Rage per 30 sec at 2/2, used half the time
  },

  -- What the model reads off the character. Talents come in through c.t, so a half-built tree works.
  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- a two-hander: Rage x4.5/3.46 a swing and a 3.3 normalized Whirlwind. Read off the main hand
    -- directly; Sets and WEAPON_KIND are declared after PROFILES and aren't visible here.
    local twoH = false
    if not dual then
      local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
      local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
      if l and f then
        local ok, _, _, _, loc = pcall(f, l)
        twoH = (ok and loc == "INVTYPE_2HWEAPON") or false
      end
    end
    -- weapon speeds: read live inside a pcall, so a secret value in combat can't throw.
    -- A saved set uses the worn weapons' speeds.
    local sm, so = twoH and 3.5 or 2.6, 2.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.fury.encounter(c)
    return {
      L = c.level or 60, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, twoH = twoH,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5,
      haste = 1, fu = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, hurt = e.hurt, wwT = e.wwT,
      start = (e.charge and KnowsSpell("Charge")) and (9 + 3 * t("Improved Charge")) or 0,
      ww = KnowsSpell("Whirlwind"),                       -- trained at 36
      bt = t("Bloodthirst"),                              -- 45% of Attack Power + 48, every 6 sec
      fp = t("Furious Precision"),                        -- +10% off-hand hit at 3/3 (off hand only)
      dws = t("Dual Wield Specialization"),               -- +25% off-hand damage, +50% off-hand Rage at 5/5
      fl = t("Flurry"),                                   -- +30% attack speed for 3 swings at 3/3
      uw = t("Unbridled Wrath"),                          -- 60% chance of +1 Rage per weapon hit at 5/5
      imp = t("Impale"),                                  -- ability crits deal 220% at 2/2
      dwd = t("Deep Wounds"),                             -- crits bleed 60% of weapon average damage at 3/3
      iww = t("Improved Whirlwind"),                      -- -2 sec cooldown, +30% to the closest enemy at 2/2
      ihs = t("Improved Heroic Strike"),                  -- -1 Rage per rank
      ie = t("Improved Execute"),                         -- -5 Rage at 2/2
      rs = t("Reckless Swings"), am = t("Anger Management"), ibr = t("Improved Berserker Rage"),
    }
  end,

  -- Damage per second before armor for an input table i. Returns the total, the flat part
  -- (doesn't grow with Attack Power or weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.fury
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L = i.L
    -- the hit table; dual-wielding adds 19% miss to white swings
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local fpHit = 10 * i.fp / 3
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                         -- abilities
    local myO = max(mY - i.hit - fpHit, 0) / 100                -- Whirlwind's off-hand strike
    local mwM = i.dual and max(mY + 19 - i.hit, 0) / 100 or my  -- white main hand
    local mwO = max(mY + 19 - i.hit - fpHit, 0) / 100           -- white off hand
    local ce = max(i.crit - cs, 0) / 100
    -- white swings can't crit past the room the table leaves (the "crit cap")
    local cwM = min(ce, max(1 - mwM - d - g, 0))
    local cwO = min(ce, max(1 - mwO - d - g, 0))
    local cb = 1 + 0.1 * i.imp                                  -- ability crit bonus (Impale)
    local My = (1 - my - d) * (1 + cb * ce)                     -- abilities: hit roll, then crit roll
    local MyO = (1 - myO - d) * (1 + cb * ce)
    local MwM = 1 - mwM - d - gl * g + cwM                      -- white: one roll
    local MwO = 1 - mwO - d - gl * g + cwO
    -- Flurry: every white swing spends a charge, so it's up after a crit in the last 3 swings
    local U = min(1, (1 - (1 - ce) ^ 3) * i.fu)
    local H = (1 + 0.1 * i.fl * U) * i.haste
    local ohm = 0.5 * (1 + 0.05 * i.dws)
    local A = i.A
    local sM = i.sm * (i.Wm + A / 14)
    local sO = i.dual and i.so * (i.Wo + A / 14) * ohm or 0
    local rM = H / i.sm
    local rO = i.dual and H / i.so or 0
    -- Rage per second
    local k2 = i.twoH and 4.5 / 3.46 or 1
    local landM = 1 - mwM - d
    local landO = i.dual and (1 - mwO - d) or 0
    local gen = 3.46 * k2 * H * (landM + cwM)
      + (i.dual and 1.73 * (1 + 0.1 * i.dws) * H * (landO + cwO) or 0)
      + 0.12 * i.uw * (rM * landM + rO * landO)
      + i.am / 3 + (L >= 10 and 1 / 3 or 0)                     -- Anger Management, Bloodrage
      + S.rsRage * i.rs + S.ibrRage * i.ibr
      + i.hurt + i.start / max(i.T, 1)                          -- being hit; Charge at the opening
    local btOn = i.bt > 0
    local btBase = 48 * min(1, L / 60)
    local wwCD = 10 - i.iww
    local spend = (btOn and 5 or 0) + (i.ww and 25 / wwCD or 0)  -- Bloodthirst 30/6s, Whirlwind 25
    local E = gen - spend
    local useK = (E < 0 and spend > 0) and gen / spend or 1      -- short of Rage: fewer of them
    local hsB = 11
    for _, r in ipairs(P.HS_RANKS) do if L >= r[1] then hsB = r[2] end end
    local ex
    for _, r in ipairs(P.EXEC_RANKS) do if L >= r[1] then ex = r end end
    local ef = S.execute
    -- Heroic Strike takes a main-hand swing's place: it costs its Rage plus the Rage that swing would have made
    local hsC = (15 - i.ihs) + 3.46 * k2 * i.sm * (landM + cwM)
    local hsRate = (E > 0) and min(E * (1 - ef) / hsC, rM * (1 - ef)) or 0
    local fh = hsRate / rM
    local MHw = rM * (1 - fh) * sM * MwM
    local HSd = hsRate * (hsB + sM) * My
    local OHw = rO * sO * MwO
    local BTd = btOn and (0.45 * i.bt * A + btBase) * My / 6 * useK or 0
    -- Whirlwind: a normalized strike with each weapon (Forever), +30% to the closest enemy only
    local ns, tgt = i.twoH and 3.3 or 2.4, (1 + 0.15 * i.iww) + (i.wwT - 1)
    local wwM = (i.Wm * i.sm + A / 14 * ns) * tgt
    local wwO = i.dual and (i.Wo * i.so + A / 14 * 2.4) * ohm * tgt or 0
    local WWd = i.ww and (wwM * My + wwO * MyO) / wwCD * useK or 0
    -- Execute: spare Rage in the last 20%, flat damage per Rage
    local EXd = 0
    if E > 0 and ex then
      local cost = 15 - 2.5 * i.ie
      EXd = ef * min(E, 30) * (ex[2] + ex[3] * S.execExtra) / (cost + S.execExtra)
    end
    -- Deep Wounds: each crit adds 20% per rank of that weapon's average damage; it ignores armor
    local ceY = ce * (1 - my - d)
    local critsM = rM * (1 - fh) * cwM + hsRate * ceY
      + (btOn and useK * ceY / 6 or 0) + (i.ww and useK * ceY * i.wwT / wwCD or 0)
    local critsO = rO * cwO + ((i.ww and i.dual) and useK * ce * (1 - myO - d) * i.wwT / wwCD or 0)
    local DWd = 0.2 * i.dwd * tb.bleed * (critsM * i.Wm * i.sm + critsO * i.Wo * i.so)
    local T = MHw + HSd + OHw + BTd + WWd + EXd + DWd
    local flat = hsRate * hsB * My + (btOn and btBase * My / 6 * useK or 0) + EXd
    return T, flat, { white = MHw + OHw, hs = HSd, bt = BTd, ww = WWd, ex = EXd, dw = DWd, rage = E }
  end,

  weights = function(c, manaW)
    local P = PROFILES.fury
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    -- Flurry uptime: the model's figure, or the measured one once there is data (WATCH has Flurry)
    local ce0 = math.max(i.crit - tb.supp, 0) / 100
    local U0 = 1 - (1 - ce0) ^ 3
    if i.fl > 0 and U0 > 0.01 then i.fu = Uptime(c, "Flurry", U0) / U0 end
    local function at(k, v)
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j[k] = v
      return (P.model(j))
    end
    local T0, flat, parts = P.model(i)
    local dA = (at("A", i.A + 10) - T0) / 10                    -- damage per 1 Attack Power
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    -- hit and expertise are priced below their caps; ItemValue stops counting them at the cap
    local capY, dg = tb.miss, tb.dodge
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    else
      -- no off-hand weapon now (a two-hander, or one weapon alone): an off hand's DPS at roughly
      -- the reference ratio, so Pair can still price a dual-wield layout. Dual Wield is trained at 20.
      ohdps = (L >= 20) and wdps * 0.5 * (1 + 0.05 * i.dws) * 1.08 or 0
    end
    -- past the ability cap, white swings still miss up to 19% more (9% for the off hand with
    -- Furious Precision 3/3). One soft band: up to where both hands still gain.
    local soft = false
    if i.dual then
      local extra = math.max(19 - 10 * i.fp / 3, 0)
      local hs = math.min(math.max(i.hit, capY), capY + extra - 1)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = extra, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.furySoft = soft          -- read by softHit below; c is rebuilt per profile and per gear change
    local w = {
      ap = 1,
      str = 2,                                                  -- 2 Attack Power per Strength
      agi = critp / 20 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                     -- Rage, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, flurry = U0 }
  end,

  softHit = function(c)
    if c.furySoft == nil then PROFILES.fury.weights(c, 0) end
    return c.furySoft or nil
  end,

  -- the Character tab's "Where your damage comes from"
  damageParts = function(c)
    local _, _, x = PROFILES.fury.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { "Bloodthirst", p.bt, "orange" }, { "Whirlwind", p.ww, "teal" },
      { "Heroic Strike", p.hs, "blue" }, { "Execute", p.ex, "purple" }, { "Deep Wounds", p.dw, "green" } }, x.dmg,
      "Bloodthirst and Execute don't use your weapon, so weapon DPS is worth less than 14 Attack Power. Hit, expertise, crit and haste also make Rage for more Heroic Strikes."
  end,
}

------------------------------------------------------------------------
-- Arms Warrior: a two-hander, Mortal Strike, Slam (Improved Slam: no swing delay), Overpower
-- from dodges and Bloodthrill (needs Rend up), Spearing Strike, Heroic Strike with spare Rage,
-- Execute below 20%, Deep Wounds, Weaponmaster. Research, sources and the comparison with
-- published weights: docs/profile-drafts/arms.md (MythicSim's Forever Arms weights, 32/18/1).
--
-- Same method and Rage rules as Fury (the hit tables, ctxFor, Heroic Strike and Execute ranks
-- are Fury's): damage per second before armor, each weight the extra damage from one point
-- over the extra damage from 1 Attack Power. Rage pays for Rend, Overpower, Slam, Mortal
-- Strike, Spearing Strike and Whirlwind in that order; what's left goes to Heroic Strike, and
-- in the last 20% of a fight everything goes to Execute. Short of Rage, the last ones drop.
------------------------------------------------------------------------
PROFILES.arms = {
  name = "Arms Warrior", class = "WARRIOR", tree = 1, unit = "Attack Power",
  weapons = "2h", icon = "Ability_Warrior_SavageBlow",
  agiCrit = 20,
  wdpsWhy = "white swings, Mortal Strike, Slam, Overpower and Deep Wounds all use your weapon; Execute doesn't",
  defaultCaps = function(level)
    local F = PROFILES.fury
    local h = F.hitTable(level, F.ctxFor(level, CalHook.For("arms")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- Encounters until the Combat tab has measured yours (T sourced for raid: MythicSim's 3 min;
  -- the rest guesses, as Fury's). tgt: enemies in reach (a dungeon pack keeps two, guess):
  -- Sweeping Strikes and Whirlwind use it.
  enc = {
    raid    = { T = 180, charge = false, hurt = 0, tgt = 1, wf = 0.2 },
    dungeon = { T = 40,  charge = true,  hurt = 0, tgt = 2, wf = 0 },
    solo    = { T = 25,  charge = true,  hurt = 1, tgt = 1, wf = 0 },
  },
  encounter = function(c)
    local P, F, cal = PROFILES.arms, PROFILES.fury, c.cal
    local ctx = F.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = F.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,
  -- { learned at level, bonus damage }. Mortal Strike: ForeverDB's tooltip gives rank 1 (+85);
  -- ranks 2-4 are Classic's (guess). Slam, Overpower, Rend: Classic's ranks (Forever's values
  -- not published). Rend = { level, total damage, seconds }.
  MS_RANKS = { {40,85},{48,110},{54,135},{60,160} },
  SLAM_RANKS = { {30,32},{38,43},{46,68},{54,87} },
  OP_RANKS = { {12,5},{28,15},{44,25},{60,35} },
  REND_RANKS = { {4,15,9},{10,28,12},{20,45,15},{30,66,18},{40,98,21},{50,126,21},{60,147,21} },
  -- Rage costs and cooldowns. Sourced: Overpower 5 Rage, Spearing Strike 15 Rage / 20 sec,
  -- Slam 15 Rage / 15 sec (-2.5 sec per Improved Slam rank), Mortal Strike 6 sec, Whirlwind
  -- 10 sec (SixtySim, ForeverDB). Guesses (Classic): Mortal Strike 30, Rend 10, Overpower 5 sec.
  cost = { ms = 30, slam = 15, op = 5, rend = 10, spear = 15, ww = 25, sweep = 30 },
  assume = {
    execute = 0.2, execExtra = 20, ibrRage = 0.083,   -- as Fury's
    rsRage = 4 * 5 / 15,  -- Reckless Swings on every cooldown: ForeverDB's Arms priority puts it first
    sweepCD = 30,        -- Sweeping Strikes: next 5 melee hits copied, every 30 sec (Classic; guess)
  },
  lookup = function(list, L, i)
    local v
    for _, r in ipairs(list) do if L >= r[1] then v = r end end
    return v and v[i or 2] or 0, v
  end,

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    local twoH, sword = false, false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, loc, _, _, subID = pcall(f, l)
      if ok then
        twoH = loc == "INVTYPE_2HWEAPON"
        sword = subID == 7 or subID == 8 or (subID == nil and type(sub) == "string" and sub:find("Sword") ~= nil)
      end
    end
    if not l then twoH = not dual end   -- nothing to read (a saved set): Arms means a two-hander
    local sm, so = twoH and 3.6 or 2.6, 2.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.arms.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, twoH = twoH,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5,
      haste = 1, fu = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, hurt = e.hurt, tgt = e.tgt, wf = e.wf or 0,
      start = (e.charge and KnowsSpell("Charge")) and (9 + 3 * t("Improved Charge")) or 0,
      ww = KnowsSpell("Whirlwind"),
      ms = t("Mortal Strike"),                            -- weapon (normalized) + 160 at rank 4, 6 sec
      isl = t("Improved Slam"),                           -- Slam: -2.5 sec cooldown and -0.25 sec cast per rank; 2/2: no swing delay
      iop = t("Improved Overpower"),                      -- +25% Overpower crit per rank
      bth = t("Bloodthrill"),                             -- 10% per rank: a main-hand swing on a Rended target allows Overpower
      spear = t("Spearing Strike"),                       -- 75% normalized weapon damage, 15 Rage, 20 sec
      ss = t("Sweeping Strikes"),
      ir = t("Improved Rend"),                            -- +35% Rend at 3/3
      wm = sword and t("Weaponmaster") or 0,              -- swords: 1% per rank of an extra swing per hit
      fl = t("Flurry"), dws = t("Dual Wield Specialization"),
      uw = t("Unbridled Wrath"), imp = t("Impale"), dwd = t("Deep Wounds"),
      ihs = t("Improved Heroic Strike"), ie = t("Improved Execute"),
      rs = t("Reckless Swings"), am = t("Anger Management"), ibr = t("Improved Berserker Rage"),
    }
  end,

  -- Damage per second before armor for input i: total, the flat part, the parts.
  model = function(i)
    local P, F = PROFILES.arms, PROFILES.fury
    local S, tb, C = P.assume, i.tbl, P.cost
    local max, min = math.max, math.min
    local L = i.L
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100
    local mwM = i.dual and max(mY + 19 - i.hit, 0) / 100 or my
    local mwO = max(mY + 19 - i.hit, 0) / 100
    local ce = max(i.crit - cs, 0) / 100
    local cwM = min(ce, max(1 - mwM - d - g, 0))
    local cwO = min(ce, max(1 - mwO - d - g, 0))
    local cb = 1 + 0.1 * i.imp
    local land = 1 - my - d                                     -- a yellow strike lands
    local My = land * (1 + cb * ce)
    local MwM = 1 - mwM - d - gl * g + cwM
    local MwO = 1 - mwO - d - gl * g + cwO
    local U = min(1, (1 - (1 - ce) ^ 3) * i.fu)
    local H = (1 + 0.1 * i.fl * U) * i.haste
    local A = i.A
    local ns = i.twoH and 3.3 or 2.4
    local sM = i.sm * (i.Wm + A / 14)                           -- a main-hand swing (Slam, Heroic Strike)
    local nM = i.Wm * i.sm + A / 14 * ns                        -- a normalized strike (MS, Overpower, Spearing, WW)
    local ohm = 0.5 * (1 + 0.05 * i.dws)
    local sO = i.dual and i.so * (i.Wo + A / 14) * ohm or 0
    local landM = 1 - mwM - d
    local landO = i.dual and (1 - mwO - d) or 0
    -- Slam without Improved Slam 2/2 holds the next swing for its cast (it's only used with 1+)
    local ef = (L >= 24) and S.execute or 0                     -- the Execute phase's share of the fight
    local slamOn = i.isl > 0 and L >= 30
    local slamCD = 15 - 2.5 * i.isl
    local hold = (slamOn and i.isl < 2) and (1 - ef) * (1.5 - 0.25 * i.isl) / slamCD or 0   -- no Slam below 20%
    -- Weaponmaster (sword): an extra main-hand swing per landed white swing, 1% per rank
    -- Windfury Totem in a raid (both SixtySim's and MythicSim's raid sims have it): 20% of landed
    -- main-hand swings add one more, which makes Rage too (Nov 16 hotfix). Its +AP is left out.
    local xw = 1 + (0.01 * i.wm + i.wf) * landM
    local rM = H / i.sm * (1 - hold) * xw
    local rO = i.dual and H / i.so or 0
    local k2 = i.twoH and 4.5 / 3.46 or 1
    local gen = 3.46 * k2 * i.sm * rM * (landM + cwM)
      + (i.dual and 1.73 * (1 + 0.1 * i.dws) * H * (landO + cwO) or 0)
      + 0.12 * i.uw * (rM * landM + rO * landO)
      + i.am / 3 + (L >= 10 and 1 / 3 or 0)
      + S.rsRage * i.rs + S.ibrRage * i.ibr
      + i.hurt + i.start / max(i.T, 1)
    -- the rotation, in priority order, while the target is above 20%
    local R = gen
    local function take(maxRate, cost)
      local r = (maxRate > 0) and min(maxRate, max(R, 0) / cost) or 0
      R = R - r * cost
      return r
    end
    -- Sweeping Strikes first on a pack (30 Rage every 30 sec: Classic's, guess)
    local ssRate = take((i.ss > 0 and i.tgt >= 2) and 1 / S.sweepCD or 0, C.sweep)
    local rend, rendL = P.lookup(P.REND_RANKS, L, 2)
    local rendRate = take(rend > 0 and 1 / rendL[3] or 0, C.rend)
    local rendUp = rendL and min(1, rendRate * rendL[3]) or 0
    -- Overpower: offered by a dodge of any of your attacks, or by Bloodthrill on a Rended target
    local opB = P.lookup(P.OP_RANKS, L)
    local swingsY = (i.ms > 0 and L >= 40 and 1 / 6 or 0) + (slamOn and 1 / slamCD or 0)
    local offers = d * (rM + rO + swingsY) + 0.1 * i.bth * rendUp * rM * landM
    -- 5 sec cooldown; an offer during it waits (the window lasts 5 sec), so after each Overpower
    -- the next comes at the cooldown's end if one was offered meanwhile, else at the next offer
    local opMax = (offers > 1e-9) and 1 / (5 + math.exp(-5 * offers) / offers) or 0
    local opRate = take(opB > 0 and opMax or 0, C.op)
    local slamRate = take(slamOn and 1 / slamCD or 0, C.slam)
    local msRate = take((i.ms > 0 and L >= 40) and 1 / 6 or 0, C.ms)
    local spRate = take((i.spear > 0 and L >= 25) and 1 / 20 or 0, C.spear)
    local wwRate = take((i.ww and i.tgt >= 2) and 1 / 10 or 0, C.ww)   -- Berserker Stance: packs only
    local E = R                                                 -- spare Rage per second (negative: short)
    local hsB = P.lookup(F.HS_RANKS, L)
    local hsC = (15 - i.ihs) + 3.46 * k2 * i.sm * (landM + cwM)
    local hsRate = (E > 0) and min(E / hsC, rM) or 0
    local fh = hsRate / max(rM, 1e-9)
    local up = 1 - ef                                           -- the rotation's share of the fight
    local opCrit = min(1, ce + 0.25 * i.iop)
    local MHw = rM * (1 - fh * up) * sM * MwM
    local OHw = rO * sO * MwO
    local HSd = up * hsRate * (hsB + sM) * My
    local MSb, SLb = P.lookup(P.MS_RANKS, L), P.lookup(P.SLAM_RANKS, L)
    local MSd = up * msRate * (nM + MSb) * My
    local SLd = up * slamRate * (sM + SLb) * My
    local OPd = up * opRate * (nM + opB) * (1 - my) * (1 + cb * opCrit)   -- Overpower can't be dodged
    local SPd = up * spRate * 0.75 * nM * My
    local WWd = up * wwRate * nM * i.tgt * My
    local REd = up * rendRate * rend * (1 + 0.35 * i.ir / 3) * land * tb.bleed
    -- Execute: all Rage in the last 20%, flat damage (no Attack Power)
    local EXd = 0
    local _, ex = P.lookup(F.EXEC_RANKS, L)
    if ef > 0 and ex then
      local cost = 15 - 2.5 * i.ie
      EXd = ef * max(gen, 0) * (ex[2] + ex[3] * S.execExtra) / (cost + S.execExtra) * My
    end
    -- Weaponmaster (sword) from yellow strikes: extra swings, damage only
    local yl = up * (msRate + slamRate + spRate + hsRate + wwRate) * land + up * opRate * (1 - my)
    local XWd = 0.01 * i.wm * yl * sM * MwM
    -- Sweeping Strikes: on two or more targets, the next 5 landed hits copied every 30 sec
    local hits = rM * landM + rO * landO + yl
    local SWd = 0
    if ssRate > 0 and hits > 0 then
      SWd = up * min(1, 5 * ssRate / hits) * (MHw + OHw + HSd + MSd + SLd + OPd + SPd)
    end
    -- Deep Wounds: each crit bleeds 20% per rank of the main hand's average damage; ignores armor
    local critsM = rM * (1 - fh * up) * cwM + ce * yl + up * opRate * (1 - my) * (opCrit - ce) + ce * land * ef * math.max(gen, 0) / (15 - 2.5 * i.ie + S.execExtra)
    local critsO = rO * cwO
    local DWd = 0.2 * i.dwd * tb.bleed * (critsM * i.Wm * i.sm + critsO * i.Wo * i.so)
    local T = MHw + OHw + HSd + MSd + SLd + OPd + SPd + WWd + REd + EXd + XWd + SWd + DWd
    local flat = up * (hsRate * hsB * My + msRate * MSb * My + slamRate * SLb * My + opRate * opB * (1 - my) * (1 + cb * opCrit))
      + REd + EXd
    return T, flat, { white = MHw + OHw + XWd, ms = MSd, slam = SLd, op = OPd, spear = SPd, ww = WWd, rend = REd,
      hs = HSd, ex = EXd, dw = DWd, sweep = SWd, rage = E, gen = gen }
  end,

  weights = function(c, manaW)
    local P = PROFILES.arms
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    local ce0 = math.max(i.crit - tb.supp, 0) / 100
    local U0 = 1 - (1 - ce0) ^ 3
    if i.fl > 0 and U0 > 0.01 then i.fu = Uptime(c, "Flurry", U0) / U0 end
    local function at(k, v)
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j[k] = v
      return (P.model(j))
    end
    local T0, flat, parts = P.model(i)
    local dA = (at("A", i.A + 10) - T0) / 10
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    local capY, dg = tb.miss, tb.dodge
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    else
      ohdps = (L >= 20) and wdps * 0.5 * (1 + 0.05 * i.dws) * 1.08 or 0
    end
    -- dual-wielding: white swings keep missing for 19% past the ability cap
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.armsSoft = soft
    local w = {
      ap = 1, str = 2,
      agi = critp / 20 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                     -- Rage, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, flurry = U0, tgt = i.tgt }
  end,

  softHit = function(c)
    if c.armsSoft == nil then PROFILES.arms.weights(c, 0) end
    return c.armsSoft or nil
  end,

  damageParts = function(c)
    local _, _, x = PROFILES.arms.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { "Mortal Strike", p.ms, "orange" }, { "Slam", p.slam, "teal" },
      { "Overpower", p.op, "blue" }, { "Execute", p.ex, "purple" }, { "Deep Wounds", p.dw, "green" },
      { "Rend", p.rend, "green" }, { "Spearing Strike", p.spear, "teal" }, { "Heroic Strike", p.hs, "blue" },
      { "Whirlwind", p.ww, "orange" }, { "Sweeping Strikes", p.sweep, "gold" } }, x.dmg,
      "Execute doesn't use your weapon or Attack Power. Hit, expertise, crit and haste also make Rage: short of it, Spearing Strike and Heroic Strike are the first to go."
  end,
}

PROFILES.elemental = {
  name = "Elemental", class = "SHAMAN", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_Lightning",
  defaultCaps = SpellCaps, spSchool = 4,
  intCrit = 59.2,
  weights = function(c, manaW)
    local D, p = casterBase(c, 7)
    local ef, ak, mq = c.t("Elemental Fury"), c.t("Ancestral Knowledge"), c.t("Mental Quickness")
    local bonus = 0.5 * (1 + ef / 5)            -- Elemental Fury: +100% crit bonus at 5/5
    local critPct = p * CritMul(bonus, c.crit) + manaW * 20       -- + Water Shield mana on crit
    local hitPct = p * SpellHitMul(c)
    local akMul = 1 + 0.02 * ak
    return {
      sp = 1, sp_Nature = 0.88, sp_Fire = 0.09, sp_Frost = 0.03,
      int = akMul * (15 * manaW + critPct / 59.2 + 0.15 * mq),
      spi = 0.175 * 20 * manaW + 0.05 + (c.t("Mindfulness") > 0 and 10 * manaW or 0),
      mp5 = manaW * 36, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = p * 0.82 / ratingPer(10, c.level),
      pierce = p * 0.185, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }, D
  end,
  talentHit = function(c) return c.t("Tidal Focus") end,
}

------------------------------------------------------------------------
-- Healing (shaman). Written for an off-spec healer: it reads whatever talents
-- you actually have, so it works on Enhancement or Elemental points as well as
-- Restoration ones. Everything below is in "healing power" units: one cast heals
-- for the spell's own base divided by its share of your healing power, plus your
-- healing power. A spell's share is its cast time / 3.5, so Healing Wave's is
-- about 0.86 (Forever keeps the Classic formula).
local HealParts
do -- scoped: only HealParts reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- { level learned, base healing, share of healing power, mana }
  local HEAL_WAVE = { {1,42,0.429,25}, {6,76,0.571,45}, {12,139,0.714,80}, {18,268,0.857,155},
    {24,356,0.857,200}, {32,501,0.857,265}, {40,705,0.857,340}, {48,996,0.857,440},
    {56,1366,0.857,560}, {60,1615,0.857,620} }
  local function HealSpell(c)
    local base, coef, mana = 42, 0.429, 25
    for _, r in ipairs(HEAL_WAVE) do
      if c.level >= r[1] then base, coef, mana = r[2], r[3], r[4] end
    end
    return base, coef, mana
  end

  function HealParts(c)
    local base, coef = HealSpell(c)
    local mul = (1 + 0.02 * c.t("Purification")) * (1 + 0.06 * c.t("Healing Way"))
    local own = base * mul / coef
    local D = own + math.max(c.heal or 0, 0)
    return D, own
  end
end

PROFILES.healing = {
  name = "Healing", class = "SHAMAN", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_MagicImmunity",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  spSchool = 4, intCrit = 59.2,
  healParts = HealParts,
  weights = function(c, manaW)
    local D = HealParts(c)
    local p = D / 100
    -- healing that doesn't grow with your gear (totems, Water Shield) makes healing power worth less
    local scales = (c.cal and c.cal.healScales) or 1
    local mq, ak = c.t("Mental Quickness"), c.t("Ancestral Knowledge")
    -- heals crit for 150%; Tidal Mastery adds crit on heals only
    local critPct = p * CritMul(0.5, (c.crit or 0) + c.t("Tidal Mastery"))
    local w = {
      heal = scales, sp = 0, sp_Nature = 0, sp_Fire = 0, sp_Frost = 0,
      -- Mental Quickness turns 15% of Intellect per rank into healing power
      int = (1 + 0.02 * ak) * (0.15 * mq + critPct / 59.2 + 18 * manaW),
      spi = 0.175 * 25 * manaW + 0.05 + (c.t("Mindfulness") > 0 and 12 * manaW or 0),
      mp5 = manaW * 45,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      haster = p * 0.5 / ratingPer(10, c.level),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as the tank profiles: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    return w, 1000
  end,
}

-- Holy Priest (healer). Derivation: docs/profile-drafts/holypriest.md (Forever client 1.60.1.71139
-- via ForeverDB, 26 Nov 2026). As PROFILES.healing, everything is in healing-power units, then
-- scaled so 10 score = 1% more healing. A priest heals with several spells, each with its own
-- share of healing power, so +1 healing power adds  sum_i s_i * c_i / (b_i + c_i * HP)  of your
-- healing, and D (the healing base) is 1 over that. With one spell it is HealParts' base/share + HP.
-- Mana is priced over how long one full bar has to last in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.holypriest = {
  name = "Holy Priest", class = "PRIEST", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_HolyBolt",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 2 = Holy: every priest heal is Holy, so the sheet's Holy crit already has Holy
  -- Specialization in it (not added again below)
  spSchool = 2, intCrit = 59.5,
  healNote = "Your heals take different shares of your healing power: Heal and Greater Heal about 86% (3 second cast / 3.5), Flash Heal and Prayer of Mending 43%, Renew 100% over 15 sec, Prayer of Healing 29% on each target. Forever cuts a low rank's share 5% a level once you are 12 levels past it (Heal rank 4 keeps about half at 60). The bigger a spell's own base, the less each extra point of healing power adds in %.",

  -- { level learned, average base heal, share of healing power } per rank (client data). Renew's 1.0
  -- is 0.2 on each of 5 ticks. Prayer of Healing rank 5 (649) is a book, so the trainer's rank 4.
  RANKS = {
    ["Lesser Heal"]       = { {1,51,0.429}, {4,94,0.571}, {10,163,0.714} },
    ["Heal"]              = { {16,270,0.857}, {22,375,0.857}, {28,523,0.857}, {34,651,0.857} },
    ["Greater Heal"]      = { {40,844,0.857}, {46,1099,0.857}, {52,1403,0.857}, {58,1782,0.857}, {60,1960,0.857} },
    ["Flash Heal"]        = { {20,194,0.429}, {26,249,0.429}, {32,312,0.429}, {38,383,0.429}, {44,507,0.429}, {50,644,0.429}, {56,825,0.429} },
    ["Renew"]             = { {8,45,1}, {14,75,1}, {20,125,1}, {26,160,1}, {32,205,1}, {38,270,1}, {44,370,1}, {50,510,1}, {56,670,1}, {60,830,1} },
    ["Prayer of Healing"] = { {30,178,0.286}, {40,265,0.286}, {50,401,0.286}, {60,583,0.286} },
    ["Prayer of Mending"] = { {40,172,0.429}, {50,298,0.429}, {60,413,0.429} },
  },
  -- A rank's max level is the level before the next rank; a spell whose last rank is replaced
  -- by another spell has its own (Lesser Heal -> Heal at 16, Heal -> Greater Heal at 40).
  LAST_MAX = { ["Lesser Heal"] = 15, ["Heal"] = 39 },
  -- Forever's low-rank rule (SixtySim method page, 3 Dec 2026, sourced): a rank loses 5% of its
  -- share of healing power for each level you are more than 12 past its max level. At 60: Heal
  -- rank 2 keeps none, rank 3 a quarter, rank 4 55% (SixtySim's Holy and Disc guides agree).
  keep = function(name, idx, L)
    local ranks = PROFILES.holypriest.RANKS[name]
    local nxt = ranks[idx + 1]
    local maxL = nxt and (nxt[1] - 1) or PROFILES.holypriest.LAST_MAX[name]
    if not maxL then return 1 end
    return math.max(0, math.min(1, 1 - 0.05 * (L - maxL - 12)))
  end,

  -- Assumptions: judgment calls (guess) unless marked sourced. holypriest.md explains each one.
  K = {
    -- share of your healing per spell before talents (guess, from the ForeverDB and Forever Hub
    -- priority lists). "main" is the slow big heal: from 40 Greater Heal 0.30 + Heal 0.15; before
    -- that Heal (16+) or Lesser Heal takes all 0.45.
    share = { ["Greater Heal"] = 0.30, ["Heal"] = 0.15, ["Flash Heal"] = 0.15, ["Renew"] = 0.20,
      ["Prayer of Mending"] = 0.12, ["Prayer of Healing"] = 0.08 },
    main = 0.45,
    critEff = 0.6,     -- guess: share of a crit's extra 50% that lands on missing health
    inspN = 4,         -- guess: direct heals on the tank per 15 sec window (Inspiration)
    tankShare = 0.6,   -- guess: share of your healing that goes to the tank
    phys = 0.9,        -- guess: share of the tank's damage taken that is physical
    tankArmor = 110,   -- guess: tank armor per level (6600 at 60)
    mobLevels = 2,     -- guess: the tank's attackers are this many levels above you
    alt = 0.6,         -- guess: share of casts that follow a different heal (Litany of Light)
    binding = 0.25,    -- guess: share of Holy Binding's self-heal that isn't overhealing
    haste = 0.5,       -- guess: haste as a share of throughput with mana no limit
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
  },
  -- How long one full mana bar has to last, until the Combat tab has measured your own fights:
  --   fight  sec in combat per fight      gap   sec out of combat between fights
  --   pulls  fights one full bar covers   out5  share of combat past the five-second rule
  -- raid:    one boss pulled with a full bar, casting throughout; 180 s is the 3-minute window
  --          every profile prices mp5 on (mp5 = 36 x manaW). fight guess (SixtySim runs 1-3 min),
  --          gap/pulls sourced by definition (one pull), out5 guess.
  -- dungeon: 5-man pull, short reset, pull; a bar lasts about three pulls (all guess).
  -- solo:    questing: short fights, long gaps, a drink every other fight or so (all guess).
  -- Measured fight length and gap blend in by cal.b; pulls and out5 are never measured.
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05 },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15 },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30 },
  },
  -- Which encounter: the measured context when solo/dungeon/raid are kept apart (/gm contexts
  -- on), else raid at 60 and solo below it, as PROFILES.frost.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  horizon = function(c)
    local P, cal = PROFILES.holypriest, c.cal
    local K = P.K
    local ctx = P.ctxFor(c.level, cal)
    local E = P.enc[ctx] or P.enc.solo
    local F, G = E.fight, E.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then G = Mix(E.gap, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E.out5 }
  end,

  -- The healing base D, the spells' own part of it, and the shares used. Measured shares
  -- (Combat tab, effective healing per spell) blend in once they cover 30% of your healing.
  parts = function(c)
    local P = PROFILES.holypriest
    local K, L = P.K, c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local hasGH = L >= 40
    local raw = {
      ["Greater Heal"] = hasGH and K.share["Greater Heal"] or 0,
      ["Heal"] = (L >= 16) and (hasGH and K.share["Heal"] or K.main) or 0,
      ["Lesser Heal"] = (L < 16) and K.main or 0,
      ["Flash Heal"] = (L >= 20) and K.share["Flash Heal"] or 0,
      ["Renew"] = (L >= 8) and K.share["Renew"] or 0,
      ["Prayer of Healing"] = (L >= 30) and K.share["Prayer of Healing"] or 0,
      ["Prayer of Mending"] = (L >= 40 and c.t("Prayer of Mending") > 0) and K.share["Prayer of Mending"] or 0,
    }
    -- Divine Fury: Heal and Greater Heal 0.1 sec faster per rank (3.0 -> 2.5), so more of them
    local slow = 3 / (3 - 0.1 * c.t("Divine Fury"))
    raw["Greater Heal"] = raw["Greater Heal"] * slow
    raw["Heal"] = raw["Heal"] * slow
    -- Improved Renew +5% a rank; Twin Disciplines +1% a rank on instants (Renew, Prayer of Mending)
    local twin = 1 + 0.01 * c.t("Twin Disciplines")
    raw["Renew"] = raw["Renew"] * (1 + 0.05 * c.t("Improved Renew")) * twin
    raw["Prayer of Mending"] = raw["Prayer of Mending"] * twin
    -- Holy Binding: Flash Heal on someone else heals you for 50% too (mostly overheal)
    raw["Flash Heal"] = raw["Flash Heal"] * (1 + 0.5 * K.binding * c.t("Holy Binding"))

    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen = 0
      for name in pairs(raw) do seen = seen + (meas[name] or 0) end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for name, v in pairs(raw) do
          raw[name] = Mix(tot > 0 and v / tot or 0, (meas[name] or 0) / seen, cal.b or 0)
        end
      end
    end

    -- only spells with a rank at this level count; shares then add up to 1
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local idx
      for i, r in ipairs(P.RANKS[name]) do if L >= r[1] then idx = i end end
      if idx and v > 0 then use[name] = { v, idx }; tot = tot + v end
    end
    local inv, shares = 0, {}
    for name, e in pairs(use) do
      local r = P.RANKS[name][e[2]]
      local cf = r[3] * P.keep(name, e[2], L)
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * cf / (r[2] + cf * hp)
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares
  end,
  healParts = function(c)
    local D, own = PROFILES.holypriest.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.holypriest
    local K, L = P.K, c.level or 60
    local D, _, sh = P.parts(c)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local crit = math.max(c.crit or 0, 0)

    -- Crit: heals (Renew too, in Forever) crit for 150%, diluted by the crit you have; only the
    -- part on missing health counts. Inspiration: a non-periodic crit gives the target +25% armor
    -- for 15 sec; +1% crit raises the share of time the tank has it by n(1-q)^(n-1) points.
    local critPct = p * CritMul(0.5, crit) * K.critEff
    local insp = c.t("Inspiration")
    if insp > 0 then
      local q = math.min(crit, 95) / 100
      local up = 0.01 * K.inspN * (1 - q) ^ (K.inspN - 1)
      local mob = L + K.mobLevels
      local A = K.tankArmor * L
      local dr0, dr1 = ArmorDR(A, mob), ArmorDR(A * (1 + 0.25 * insp / 3), mob)
      local saved = 1 - (1 - dr1) / (1 - dr0)
      critPct = critPct + D * up * saved * K.tankShare * K.phys
    end

    -- Mana: manaW is healing power per point of mana. Cheaper heals make each point heal more:
    -- Improved Healing -5% a rank (Lesser Heal, Heal, Greater Heal, Prayer of Mending), Litany of
    -- Light refunds 5% a rank when the previous heal was a different one.
    local cheap = (sh["Greater Heal"] or 0) + (sh["Heal"] or 0) + (sh["Lesser Heal"] or 0) + (sh["Prayer of Mending"] or 0)
    local cost = 1 - 0.05 * c.t("Improved Healing") * cheap - 0.05 * c.t("Litany of Light") * K.alt
    local mana = manaW / math.max(cost, 0.5)
    -- Over the horizon H one full bar has to last: Intellect 15 mana once; mp5 H/5; Spirit
    -- 0.125 mana/sec a point, in combat only past the five-second rule (Meditation keeps
    -- 17/33/50% while casting), in the gaps once the rule runs out. Spirit Tap (Shadow,
    -- leveling builds) doubles Spirit after kills (measured uptime, else about 30%).
    local H, E = P.horizon(c)
    local med = 0.5 * math.min(c.t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * c.t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    -- Intellect also gives crit (1% per 59.5 at 60); Mental Strength +2% Intellect a rank
    local intMul = 1 + 0.02 * c.t("Mental Strength")
    local critPerInt = critPct / ratingPer(CRIT_PER.PRIEST.int, L)
    -- haste: more heals per second, worth less the more mana limits you
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPerInt),
      -- Spiritual Guidance: +5% of Spirit as healing power a rank; 0.05 = shorter drinking
      spi = 0.05 * c.t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost }
  end,
}

-- Shadow Priest. Derivation, sources and the sim comparison: docs/profile-drafts/shadow.md (Forever
-- client 1.60.1.71139 via ForeverDB and the Icy Veins Forever database, 26 Nov 2026). Checked
-- against ForeverDB's simulator (9/0/42, 180 s), SixtySim (14/0/37), MythicSim (17/0/34).
-- The model builds the rotation the guides and sims agree on (Shadow Word: Pain and Devouring
-- Plague kept up, Mind Blast and Shadow Word: Death on cooldown, Mind Flay in every gap) per
-- second of fight, split into damage that doesn't grow with spell power (B) and C x spell power.
-- D = spell power + B / C (+ wand time) is your damage in spell power units.
-- Mana: the sims disagree 15x on Intellect (0.26 to 3.85) because some run dry and some don't.
-- So the model works out from your own pool and regen whether one fight's rotation runs dry; if
-- it does, a point of mana is worth the spells it buys back, else /gm mana (manaW) is used. Mana
-- is priced over how long one mana bar lasts in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.shadow = {
  name = "Shadow Priest", class = "PRIEST", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_ShadowWordPain",
  spSchool = 6, intCrit = 59.5,   -- school 6 = Shadow for GetSpellBonusDamage
  -- Shadow Focus: +1% hit with Shadow spells per rank in Forever (was -2% resist in Classic)
  talentHit = function(c) return c.t("Shadow Focus") end,
  -- the hit cap is the miss chance of the encounter the weights are for (as PROFILES.frost)
  defaultCaps = function(level)
    local P = PROFILES.shadow
    return { hit = P.miss(level, P.ctxFor(level, CalHook.For("shadow"))), exp = 0 }
  end,

  -- { level learned, base damage of one cast at Forever's tooltip value, mana cost }.
  -- Base damage: ForeverDB rank tables (client). Costs: Icy Veins Forever DB for the top ranks;
  -- lower ranks use Classic's costs, which the top ranks match exactly (estimate).
  ranks = {
    -- Mind Blast: 1.5 sec cast, 8 sec cooldown, coefficient 0.429 at every rank
    mb  = { {10,39,50},{16,68,80},{22,101,110},{28,151,150},{34,196,185},{40,258,225},{46,324,265},{52,405,310},{58,485,350} },
    -- Shadow Word: Pain: 18 sec, 0.2 per 3 sec tick (1.2 over 18 sec), ticks can crit
    swp = { {4,30,25},{10,60,50},{18,108,95},{26,180,155},{34,288,230},{42,426,305},{50,582,385},{58,762,470} },
    -- Mind Flay (talent): 3 sec channel, 0.167 per tick (0.5 per cast), ticks can crit
    mf  = { {20,63,45},{28,102,70},{36,153,100},{44,225,135},{52,294,165},{60,390,205} },
    -- Devouring Plague (baseline in Forever): 24 sec, 24 sec cooldown, 0.1 per tick (0.8), can crit
    dp  = { {20,128,215},{28,232,350},{36,344,495},{44,488,645},{52,656,810},{60,848,985} },
    -- Shadow Word: Death (baseline, new): instant, 18 sec cooldown, coefficient 0.43
    swd = { {32,295,175},{40,370,205},{48,403,250},{56,448,340} },
    -- Starshards (Night Elf racial, Arcane): 6 sec channel, 30 sec cooldown, 1.0 per cast.
    -- Costs above rank 1 are Classic's (estimate).
    ss  = { {10,162,50},{18,300,85},{26,528,140},{34,762,185},{42,1068,240},{50,1440,300},{58,1800,350} },
  },

  -- Tunables: judgment calls or estimates (guess) unless marked sourced; shadow.md explains each.
  tune = {
    refresh = 0.5,    -- guess: seconds lost re-applying Shadow Word: Pain after it falls off
    dpGap = 3,        -- sourced (SixtySim, 2.0 casts a minute): Devouring Plague every 27 sec, not 24
    mbWait = 0.6,     -- sourced (SixtySim, 7.9 a minute): Mind Blast waits for the Mind Flay channel
    swdGap = 0.75,    -- sourced (SixtySim, 3.2 a minute): Shadow Word: Death on cooldown
    ramp = 0.3,       -- guess: mana 0 = 15% or more to spare, 1 = 15% or more short, linear between
    dotMiss = 0.4,    -- guess: a missed DoT costs a recast (a GCD and part of a tick), not its damage
    wandMax = 0.3,    -- guess: at most 30% of the time is spent wanding when short; the rest is drinking
    consum = 1500,    -- guess: at 60, mana from one potion or rune per raid boss
    darkSac = 1600,   -- sourced (SixtySim): Undead Dark Sacrifice at 60, 1600 mana + your Spirit
  },
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec          G      time out of combat before the next fight, sec
  --   gapW  share of G that refills mana you will need (0 = every fight starts full)
  --   miss  your spell miss chance before hit          tap   Spirit Tap uptime (after kills)
  --   finish share of the time spent finishing mobs with the wand
  --   bow   Blessing of Wisdom mp5 at 60, used only when the game won't say your regen
  -- raid:    one level 63 boss, 3 min (ForeverDB's sim runs 180 s, sourced; SixtySim 1-3 min),
  --          started full, a potion or rune (consum). Spirit Tap rarely procs (adds die).
  -- dungeon: a 5-man pull of level 61-62 mobs, 40 sec, short reset (all guess).
  -- solo:    one mob your level, 25 sec, then 20 sec of walking or drinking (all guess;
  --          tap and finish are the draft's leveling estimates).
  enc = {
    raid    = { T = 180, G = 0,  gapW = 0,   miss = 17, tap = 0.05, finish = 0,    bow = 33 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  tap = 0.15, finish = 0.04, bow = 33 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  tap = 0.35, finish = 0.08, bow = 0 },
  },
  -- Which encounter: the measured context when solo/dungeon/raid are kept apart (/gm contexts
  -- on), else raid at 60 and solo below it, as PROFILES.frost.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.shadow.enc[ctx] or PROFILES.shadow.enc.solo).miss
  end,
  encounter = function(c)
    local P, cal = PROFILES.shadow, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = P.miss(c.level, ctx)
    return e
  end,

  _last = {},         -- last clean live readings (the sheet goes secret in combat)

  -- highest rank learned at level L (the trainer sells every rank at its level)
  Row = function(tbl, L)
    local r
    for _, x in ipairs(tbl) do if L >= x[1] then r = x end end
    return r
  end,

  -- Max mana, mana regen per second while casting, and Spirit, from the character sheet. In
  -- combat the client hands these back as secret numbers that throw on comparison, so the last
  -- clean reading is reused. nil for anything it can't read; the model then estimates it.
  Live = function()
    local last = PROFILES.shadow._last
    local function clean(k, ok, v, allowZero)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number"
        and (v > 0 or (allowZero and v == 0)) then
        last[k] = v
        return v
      end
      return last[k]
    end
    local mana, regen, spi
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      mana = clean("mana", ok, v)
    end
    if GetManaRegen then
      local ok, _, v = pcall(GetManaRegen)       -- (not casting, casting) per second
      regen = clean("regen", ok, v, true)
    end
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 5)
      spi = clean("spi", ok, v)
    end
    return mana, regen, spi
  end,

  weights = function(c, manaW)
    local P = PROFILES.shadow
    local K, T = P.ranks, P.tune
    local L, t = c.level, c.t
    local e = P.encounter(c)
    local gcd = 1.5
    local form = t("Shadowform") > 0
    -- Shadow damage multipliers. They scale every Shadow spell alike, so they only matter
    -- against the wand and Starshards. Shadow Weaving: 2% x 5 stacks, ~95% of a fight at 3/3.
    local gm = (form and 1.1 or 1) * (1 + 0.02 * t("Darkness")) * (1 + 0.032 * t("Shadow Weaving"))
    local td = 1 + 0.01 * t("Twin Disciplines")        -- instants: SW:P, DP, SW:D (+5% at 5/5)
    local bonus = form and 1 or 0.5                    -- Shadowform: Shadow crits deal 200%
    local costMul = form and 0.5 or 1                  -- Shadowform: Shadow spells cost 50% less
    local inst = costMul * (1 - 0.1 * t("Mental Agility") / 3)
    local x = 0.1 * t("Improved Mind Flay")            -- each tick 20% more than the last at 2/2
    local imf = (1 + (1 + x) + (1 + x) * (1 + x)) / 3  -- 3.64 / 3 = +21% per channel
    local hasMF = t("Mind Flay") > 0 and L >= 20

    -- the rotation, per second of fight: time used, damage (B + C x spell power), mana
    local ab, used = {}, 0
    local function add(k, rate, secs, base, coef, mul, cost, arcane)
      ab[#ab + 1] = { k = k, secs = secs * rate, B = base * rate * mul, C = coef * rate * mul,
        cost = cost * rate, arcane = arcane }
      used = used + secs * rate
    end
    local r = P.Row(K.swp, L)
    if r then
      local dur = 18 + 3 * t("Improved Shadow Word: Pain")   -- one more tick per rank
      add("swp", 1 / (dur + T.refresh), gcd, r[2] * dur / 18, 1.2 * dur / 18, gm * td, r[3] * inst)
    end
    r = P.Row(K.dp, L)
    if r then
      add("dp", 1 / (24 + T.dpGap), gcd, r[2], 0.8, gm * td,
        r[3] * inst * (1 - 0.25 * t("Devouring Contagion")))   -- -50% cost at 2/2
    end
    r = P.Row(K.mb, L)
    if r then
      local cd = 8 - 0.5 * t("Improved Mind Blast")            -- 5.5 sec at 5/5
      add("mb", 1 / (1.5 + cd + (hasMF and T.mbWait or 0.3)), 1.5, r[2], 0.429, gm, r[3] * costMul)
    end
    r = P.Row(K.swd, L)
    if r then add("swd", 1 / (18 + T.swdGap), gcd, r[2], 0.429, gm * td, r[3] * inst) end
    if c.race == "NightElf" and KnowsSpell("Starshards") then
      r = P.Row(K.ss, L)
      if r then add("ss", 1 / 31, 6, r[2], 1.0, 1, r[3], true) end   -- Arcane: no Shadow bonuses
    end
    local rest = math.max(0, 1 - used)
    local wandFill, mf = 0, nil
    r = hasMF and P.Row(K.mf, L)
    if r then
      add("mf", rest / 3, 3, r[2] * imf, 0.5 * imf, gm, r[3] * costMul)
      mf = ab[#ab]
    else
      wandFill = rest            -- no Mind Flay yet: the wand fills the gaps
    end

    local B, C, Car, dem, hs = 0, 0, 0, 0, 0
    for _, a in ipairs(ab) do
      B, C, dem = B + a.B, C + a.C, dem + a.cost
      if a.arcane then Car = Car + a.C end
      if a.k ~= "mf" and a.k ~= "ss" then hs = hs + a.secs end   -- time haste can shorten
    end
    local smite = C <= 0                   -- levels 1-3: nothing learned yet but Smite (Holy; rough)
    if smite then C, B = 0.1, 2 * L end
    local SP = math.max(c.sp or 0, 0)
    local Dsp = SP + B / C                 -- spell damage in spell power units

    local sh, tot = {}, 0
    for _, a in ipairs(ab) do sh[a.k] = a.B + a.C * SP; tot = tot + sh[a.k] end
    for k, v in pairs(sh) do sh[k] = v / math.max(tot, 1e-9) end
    local dotShare, arcShare = (sh.swp or 0) + (sh.dp or 0), sh.ss or 0
    local hn = c.hitNow or 0
    local miss = math.max(0, e.miss - hn) / 100
    local HK = (1 - miss) * (1 + (c.crit or 0) / 100 * bonus)

    -- Mana over one fight of T seconds: pool + regen while casting + extras, against the rotation.
    local intMul = (1 + 0.02 * t("Mental Strength")) * (c.race == "Gnome" and 1.05 or 1)
    local medF = 0.5 * t("Meditation") / 3            -- 17/33/50% of regen while casting
    local u = 0
    if t("Spirit Tap") > 0 then u = Uptime(c, "Spirit Tap", e.tap) end
    local diM = 1 + 0.03 * t("Dark Inspiration") * Uptime(c, "Dark Inspiration", 0.95)
    local mana, regen, spi = P.Live()
    local fromSheet = mana ~= nil
    spi = spi or (2.3 * L + 0.2 * SP)                 -- estimate when the sheet can't be read
    local spRegen = spi * diM / 8 + 6.25              -- Spirit/4 + 12.5 per 2 sec, outside the 5 sec rule
    regen = regen or (medF * spRegen + ((L >= 60) and e.bow / 5 or 0))
    local stExtra = u * math.max(0, spRegen - medF * spRegen)   -- Spirit Tap: x2 Spirit, 50% while casting
    if fromSheet and c.gearDelta then mana = mana + 15 * intMul * (c.gearDelta.int or 0) end
    mana = math.max(mana or (22.9 * L + 15 * intMul * (2.2 * L + 0.3 * SP)), 100)   -- base + estimated Int
    local ds = 0
    if (c.race == "Scourge" or c.race == "Undead") and KnowsSpell("Dark Sacrifice") then ds = T.darkSac * L / 60 + spi end
    local consum = (e.ctx == "raid" and L >= 60) and T.consum or 0
    local S = mana + e.T * (regen + stExtra) + consum + ds
    local demand = math.max(dem * e.T, 1)
    local xs = (demand - S) / demand                  -- > 0: one fight runs the bar dry
    local f = math.max(0, math.min(1, 0.5 + xs / T.ramp))
    local cal = c.cal
    if cal and cal.manaScore then f = Mix(f, cal.manaScore, cal.b or 0) end   -- your own fights
    local short = math.max(0, xs)
    local wandExtra = math.min(short, T.wandMax)
    local aC = 1 - wandExtra                          -- share of the rotation you can afford

    local W0 = (c.rdps or 0) * (1 + 0.125 * t("Wand Specialization"))
    local wandTime = wandFill + (1 - wandFill) * wandExtra + e.finish * (1 - wandFill)
    local spellRate = aC * C * HK                     -- damage per second per spell power
    local D = Dsp + wandTime * W0 / spellRate
    -- value of one mana when short: it buys spells instead of wand (or instead of drinking)
    local wandSP = W0 / (C * HK)
    local disp = (short > 0) and math.min(1, T.wandMax / short) or 1
    local mFull = math.max(0, Dsp - wandSP * disp) / S
    local manaV = math.max(manaW, f * mFull)

    -- How long one bar lasts (as PROFILES.frost): raid is one fight started full; solo and
    -- dungeon run n fights on a bar (bar / what a fight costs), each followed by gapW x G
    -- seconds that refill it. Intellect is 15 mana once per bar, mp5 runs the whole horizon,
    -- Spirit runs in combat (Meditation, Spirit Tap, wand time outside the five-second rule)
    -- and in the gaps.
    local net = math.max(1, (dem - regen - stExtra) * e.T)
    local n = e.gapW > 0 and math.max(1, math.min(8, mana / net)) or 1
    local H = n * (e.T + e.gapW * e.G)
    local perSpi = aC * ((1 - u) * medF + u * 2 * math.max(medF, 0.5)) + 0.4 * (1 - aC)

    local critPct = Dsp / 100 * ((1 - arcShare) * CritMul(bonus, c.crit)
      + arcShare * CritMul(0.5, c.crit))
    -- hit, against this encounter's own miss chance; past it hit is worth nothing. A missed DoT
    -- costs a recast, not its damage, unless you are short of mana (the mana is lost too).
    local hitPct = 0
    if hn < e.miss then
      hitPct = Dsp / 100 / (1 - (e.miss - hn) / 100)
        * ((1 - dotShare) + dotShare * (T.dotMiss + (1 - T.dotMiss) * f))
    end
    -- haste only shortens Mind Blast and the GCDs; the time it frees goes to Mind Flay
    local fill = mf and ((mf.B + mf.C * SP) / math.max(rest, 0.01) / C) or wandSP
    local hastePct = 0.01 * hs * fill * (1 - 0.5 * f)

    local w = {
      sp = 1, sp_Shadow = smite and 0 or (C - Car) / C, sp_Arcane = Car / C, sp_Holy = smite and 1 or 0,
      sp_Fire = 0, sp_Frost = 0, sp_Nature = 0,
      int = intMul * (15 * manaV + critPct / ratingPer(59.5, L)),
      spi = manaV * (diM / 8 * n * (e.T * perSpi + e.gapW * e.G) + ((ds > 0) and 1 or 0))
        + 0.016 * t("Spiritual Guidance") + 0.02,
      mp5 = manaV * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      haster = hastePct / ratingPer(10, L),
      pierce = Dsp / 100 * 0.185 * (1 - 0.9 * (sh.swp or 0)),   -- SW:P ticks meet a tenth of resistance
      wanddps = wandTime / spellRate,
      sta = 0.1, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = sh, Dsp = Dsp,
      mana = { pool = mana, supply = S, demand = demand, short = f, value = manaV, regen = regen, wand = wandTime } }
  end,
}

-- Discipline Priest (healer). Derivation: docs/profile-drafts/discipline.md (Forever client
-- 1.60.1.71139 via ForeverDB, 26-27 Nov 2026). Same units as PROFILES.holypriest: healing power,
-- scaled so 10 score = 1% more healing, shields counted as healing. A big share of Disc healing
-- is Power Word: Shield, which takes only 10% of healing power on a 928 absorb, so each point of
-- healing power is worth about 30% less in % than for Holy. Crit is worth more (Divine Aegis,
-- Renewed Hope, Inspiration) and Spirit less (no Spiritual Guidance). No healer sim publishes
-- Disc weights, so the split from Holy rests on this talent logic. The heal ranks and Forever's
-- low-rank rule are PROFILES.holypriest's; only the shield and Penance ranks are Disc's own.
PROFILES.discipline = {
  name = "Discipline Priest", class = "PRIEST", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_PowerWordShield",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 2 = Holy: every priest heal is Holy, so the sheet's Holy crit has Holy Specialization
  spSchool = 2, intCrit = 59.5,
  healNote = "Your healing takes different shares of your healing power: Greater Heal about 86%, Penance 19% on each of its 3 bolts, Renew 100% over 15 sec, but Power Word: Shield only 10% of it on a 928 absorb. The more of your healing is shields, the less each point of healing power adds in %.",

  -- { level learned, base absorb or heal, share of healing power }. Power Word: Shield 0.1 (US
  -- forums; not in client data, discipline.md open question 1). Penance per bolt (3 bolts), 0.19
  -- (wowforeverbuilder / SixtySim). Every other heal: PROFILES.holypriest.RANKS.
  RANKS = {
    ["Power Word: Shield"] = { {6,44,0.1}, {12,86,0.1}, {18,154,0.1}, {24,226,0.1}, {30,291,0.1}, {36,368,0.1}, {42,470,0.1}, {48,591,0.1}, {54,749,0.1}, {60,928,0.1} },
    ["Penance"]            = { {30,133,0.19}, {40,208,0.19}, {50,279,0.19}, {60,425,0.19} },
  },
  ranks = function(name)
    return PROFILES.discipline.RANKS[name] or PROFILES.holypriest.RANKS[name]
  end,

  -- Assumptions: judgment calls (guess) unless marked sourced. discipline.md section 6 explains each.
  K = {
    critEff = 0.6,     -- guess: share of a crit's extra 50% that isn't overheal (as holypriest)
    daEff = 0.8,       -- guess: share of a Divine Aegis shield used before its 12 sec run out
    phys = 0.9,        -- guess: share of the tank's damage that armor reduces (Inspiration)
    tankArmor = 110,   -- guess: tank armor per level (6600 at 60)
    haste = 0.5,       -- guess: haste as a share of throughput with mana no limit (as holypriest)
    -- guess: mana per point of effective healing, relative; only weights the cost talents by
    -- where the mana goes
    mpe = { ["Power Word: Shield"] = 1.0, ["Penance"] = 0.75, ["Renew"] = 0.7, ["Greater Heal"] = 1.05,
      ["Heal"] = 0.9, ["Lesser Heal"] = 0.9, ["Flash Heal"] = 1.2, ["Prayer of Healing"] = 1.0 },
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
  },
  -- Encounters (all guess unless marked). fight/gap/pulls/out5: holypriest's mana horizon
  -- (raid 180 s = mp5 36 x manaW; gap/pulls of raid sourced by definition). Measured fight
  -- length and gap blend in by cal.b; the rest is never measured.
  --   pws pen renew main flash poh: share of effective healing per spell for the reference
  --     31/20/0 build (ForeverDB / ConquestCapped priority lists). "main" is Greater Heal from
  --     40, else Heal from 16, else Lesser Heal. Talents move them from there.
  --   tank: share of your healing on the one being hit (Inspiration)   ws: share of direct
  --     heals on a target with Weakened Soul (Renewed Hope)   n: direct heals on the tank per
  --     15 sec (Penance bolts count)   mob: attacker levels above you   sta, armorW: Stamina,
  --     and armor as a share of ARMOR_W   self: you are the one being hit
  -- party: grouped outdoors; takes effect once a party context records fights.
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05,
                pws = 0.20, pen = 0.14, renew = 0.12, main = 0.42, flash = 0.08, poh = 0.04,
                tank = 0.85, ws = 0.85, n = 7, mob = 3, sta = 0.3, armorW = 0.5 },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15,
                pws = 0.22, pen = 0.16, renew = 0.18, main = 0.30, flash = 0.08, poh = 0.06,
                tank = 0.65, ws = 0.70, n = 6, mob = 2, sta = 0.3, armorW = 0.5 },
    party   = { fight = 20,  gap = 10, pulls = 3, out5 = 0.25,
                pws = 0.30, pen = 0.10, renew = 0.25, main = 0.15, flash = 0.15, poh = 0.05,
                tank = 0.25, ws = 0.40, n = 3, mob = 1, sta = 0.3, armorW = 0.5 },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30,
                pws = 0.45, pen = 0.10, renew = 0.25, main = 0.05, flash = 0.15, poh = 0,
                tank = 1.0, ws = 0.90, n = 4, mob = 0, sta = 0.5, armorW = 1, self = true },
  },

  -- The encounter (holypriest's ctxFor: raid at 60, solo below, cal.ctx with /gm contexts on),
  -- with measured fight length and gap blended in, and the horizon one full bar has to last.
  encounter = function(c)
    local P, cal = PROFILES.discipline, c.cal
    local K = P.K
    local ctx = PROFILES.holypriest.ctxFor(c.level, cal)
    if not P.enc[ctx] then ctx = "solo" end
    local d = P.enc[ctx]
    local E = { ctx = ctx }
    for k, v in pairs(d) do E[k] = v end
    local b = (cal and cal.b) or 0
    if cal and (cal.fightLen or 0) > 0 then E.fight = Mix(d.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then E.gap = Mix(d.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - E.gap) / (K.gapRest - K.gapChain)))
    E.pulls = 1 + (d.pulls - 1) * chain
    E.H = E.pulls * E.fight + (E.pulls - 1) * E.gap
    return E
  end,

  -- The healing base D, the spells' own part of it, and the shares used.
  parts = function(c, E)
    local P = PROFILES.discipline
    local L, t = c.level or 60, c.t
    E = E or P.encounter(c)
    local hp = math.max(c.heal or 0, 0)
    -- talents scale each share relative to the reference 31/20/0 the encounter rows describe
    local td = (1 + 0.01 * t("Twin Disciplines")) / 1.05          -- shield, Renew, Penance
    -- Renewed Hope cuts 1 sec of Weakened Soul per rank per heal on the target: more shields
    -- (half the openings taken)
    local function rate(r) return 1 + 0.5 * r * E.n / 15 end
    local main = (L >= 40 and "Greater Heal") or (L >= 16 and "Heal") or "Lesser Heal"
    -- Divine Fury: Heal and Greater Heal 0.1 sec faster per rank (3.0 -> 2.5 sec)
    local slow = (main == "Lesser Heal") and 1 or (3 / (3 - 0.1 * t("Divine Fury"))) / 1.2
    local raw = {
      ["Power Word: Shield"] = (L >= 6) and E.pws * (1 + 0.2 * t("Improved Power Word: Shield") / 3) / 1.2 * td
        * rate(t("Renewed Hope")) / rate(5) * (0.9 + 0.1 * t("Soul Warding")) or 0,
      ["Penance"] = (L >= 30 and t("Penance") > 0) and E.pen * td or 0,
      ["Renew"] = (L >= 8) and E.renew * (1 + 0.05 * t("Improved Renew")) / 1.15 * td or 0,
      ["Flash Heal"] = (L >= 20) and E.flash or 0,
      ["Prayer of Healing"] = (L >= 30) and E.poh or 0,
    }
    raw[main] = E.main * slow

    -- Your own mix (Combat tab, effective healing per spell) once it covers 30% of your
    -- healing. Divine Aegis is a by-product of crits, not a share. If the meter shows no Power
    -- Word: Shield it is taken to leave absorbs out (unverified, discipline.md 4.6): the
    -- model's shield share is kept and only the split of the rest is measured.
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen, sum = 0, 0
      for name, v in pairs(raw) do seen = seen + (meas[name] or 0); sum = sum + v end
      if seen >= 0.3 and sum > 0 then
        local pws = "Power Word: Shield"
        local keep = ((meas[pws] or 0) > 0) and 0 or raw[pws] / sum
        for name, v in pairs(raw) do
          local m = (name == pws and keep > 0) and keep or (1 - keep) * (meas[name] or 0) / seen
          raw[name] = Mix(v / sum, m, cal.b or 0)
        end
      end
    end

    -- only spells with a rank at this level count; shares then add up to 1. Heals use
    -- holypriest's low-rank rule; the shield and Penance always use their top rank.
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local idx
      for i, r in ipairs(P.ranks(name)) do if L >= r[1] then idx = i end end
      if idx and v > 0 then use[name] = { v, idx }; tot = tot + v end
    end
    local inv, shares = 0, {}
    for name, e in pairs(use) do
      local r = P.ranks(name)[e[2]]
      local cf = r[3] * (P.RANKS[name] and 1 or PROFILES.holypriest.keep(name, e[2], L))
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * cf / (r[2] + cf * hp)
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares
  end,
  healParts = function(c)
    local D, own = PROFILES.discipline.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.discipline
    local K, L, t = P.K, c.level or 60, c.t
    local E = P.encounter(c)
    local D, _, sh = P.parts(c, E)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local function s(n) return sh[n] or 0 end

    -- Crit. A direct heal's crit adds 50% (critEff of it lands) plus a Divine Aegis shield of
    -- 15% of the crit (1.5 x 15% = 22.5% of the heal at 3/3, daEff of it used). Renew crits
    -- for +50% only (periodic: no shield, no Inspiration). Shields can't crit. Renewed Hope
    -- adds 2% crit per rank to Flash, Lesser Heal, Heal, Greater Heal and Penance on a target
    -- with Weakened Soul, which dilutes what one more 1% adds (CritMul).
    local crit = math.max(c.crit or 0, 0)
    local rh = 2 * t("Renewed Hope") * E.ws
    local bD = 0.5 * K.critEff + 0.075 * t("Divine Aegis") * K.daEff
    local bR = 0.5 * K.critEff
    local rhS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Penance")
    local direct = rhS + s("Prayer of Healing")
    local critPct = p * (rhS * CritMul(bD, crit + rh) + s("Prayer of Healing") * CritMul(bD, crit)
      + s("Renew") * CritMul(bR, crit))
    -- Inspiration: a non-periodic crit gives the target +25% armor (3/3) for 15 sec; +1% crit
    -- raises the share of time the tank has it by n(1-q)^(n-1) points. Solo the tank is you.
    local insp = t("Inspiration")
    if insp > 0 and E.tank > 0 then
      local q = math.min(crit + rh, 95) / 100
      local up = 0.01 * E.n * (1 - q) ^ (E.n - 1)
      local A = E.self and math.max(c.armor or 0, 25 * L) or K.tankArmor * L
      local mob = L + E.mob
      local dr0, dr1 = ArmorDR(A, mob), ArmorDR(A * (1 + 0.25 * insp / 3), mob)
      critPct = critPct + D * up * (1 - (1 - dr1) / (1 - dr0)) * E.tank * K.phys * direct
    end

    -- Mana: manaW is healing power per point of mana. Cheaper spells make each point heal more:
    -- Soul Warding -15% and Mental Agility -10% on the shield, Mental Agility on Renew,
    -- Improved Healing -15% on Greater Heal, Heal, Lesser Heal and Penance; weighted by where
    -- the mana goes (K.mpe).
    local save = {
      ["Power Word: Shield"] = 1 - (1 - 0.15 * t("Soul Warding")) * (1 - 0.1 * t("Mental Agility") / 3),
      ["Renew"] = 0.1 * t("Mental Agility") / 3,
      ["Greater Heal"] = 0.05 * t("Improved Healing"), ["Heal"] = 0.05 * t("Improved Healing"),
      ["Lesser Heal"] = 0.05 * t("Improved Healing"), ["Penance"] = 0.05 * t("Improved Healing"),
    }
    local mt, ms = 0, 0
    for name, v in pairs(sh) do mt = mt + v * (K.mpe[name] or 1) end
    for name, v in pairs(sh) do ms = ms + v * (K.mpe[name] or 1) / math.max(mt, 1e-9) * (save[name] or 0) end
    local cost = 1 - ms
    local mana = manaW / math.max(cost, 0.5)

    -- Over the horizon H (one full bar): Intellect 15 mana once; mp5 H/5; Spirit 0.125 mana/sec
    -- a point, in full past the five-second rule and in the gaps, Meditation 17/33/50% of it
    -- while casting, Spirit Tap (leveling builds) doubling it after kills.
    local H = E.H
    local med = 0.5 * math.min(t("Meditation") / 3, 1)
    local tap = 1 + Uptime(c, "Spirit Tap", 0.3) * t("Spirit Tap") / 5
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * med) * tap
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps)
    local intMul = 1 + 0.02 * t("Mental Strength")
    -- haste speeds cast-time heals fully and instants only through the global cooldown
    local castS = s("Greater Heal") + s("Heal") + s("Lesser Heal") + s("Flash Heal") + s("Prayer of Healing")
    local hasteEff = K.haste * (castS + 0.3 * (1 - castS)) * (1 - 0.5 * math.min(manaW / 0.03, 1))

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana + critPct / ratingPer(CRIT_PER.PRIEST.int, L)),
      -- Spiritual Guidance only for Holy-deep hybrids (26/25); 0.05 = shorter drinking
      spi = 0.05 * t("Spiritual Guidance") * scales + spiMana * mana + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = E.sta, armor = ARMOR_W * E.armorW,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only (Weights() only reads x.model, absent here)
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost, critPct = critPct }
  end,
}

PROFILES.feral = {
  name = "Feral (Cat)", class = "DRUID", tree = 2, unit = "Attack Power",
  weapons = "any", icon = "Ability_Racial_BearForm",
  defaultCaps = MeleeCaps,
  other = function() return 0.22, "Bleeds and ability base damage" end,
  agiCrit = 20, agiAP = 1, intCrit = 60,
  -- #179: the paw keeps the weapon's DPS (MythicSim engine forms.rs), but only white swings
  -- and Shred/Claw use it; Rip, Rake and Ferocious Bite don't. MythicSim Feral EP: weapon
  -- damage 3.31 / Attack Power 0.36 = 9.2 AP per weapon DPS.
  wdpsAP = 9.2,
  wdpsWhy = "your paws swing with your weapon's DPS; Rip, Rake and Ferocious Bite don't use it (1 DPS = 9.2 AP)",
  weights = function(c, manaW)
    local wAP = PROFILES.feral.wdpsAP
    local D, p = meleeBase(c, c.wdps * wAP / 14)
    -- about 22% of a cat's damage (bleeds, ability base damage) doesn't grow with Attack Power
    D = D / 0.78; p = D / 100
    local ni, hotw = c.t("Natural Instinct"), c.t("Heart of the Wild")
    local critPct = p * CritMul(1 + 0.1 * ni, c.crit)   -- Natural Instinct: +20% crit bonus at 2/2
    local hitPct = p * 0.52                             -- most of a missed ability's energy comes back
    return {
      str = 2 * (1 + 0.04 * hotw), ap = 1,
      agi = 1 + critPct / 20 + 2 * ARMOR_W,
      int = 15 * manaW * 0.3, spi = 0.02, mp5 = manaW * 8,
      sta = 0.15, wdps = wAP,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      expp = hitPct * 0.97, expr = hitPct * 0.97 / ratingPer(10, c.level),
      haster = p * 0.42 / ratingPer(10, c.level),
      sp = 0, pierce = 0, armor = ARMOR_W * 2,
    }, D
  end,
  strMul = function(c) return 1 + 0.04 * c.t("Heart of the Wild") end,
}

------------------------------------------------------------------------
-- Feral Bear tank. Your score = threat share x (% more threat) + survival share x (% more
-- effective health), x 1000, as PROFILES.protection: 10 points = 1% of your score.
-- No parry, no block: armor (x4.6 from items in Dire Bear Form), Stamina and dodge are the
-- survival side. Threat is white swings, Maul, Primal Bite, Lacerate and Swipe, all of which
-- grow with Attack Power and the paw's weapon DPS. Checked against Method's Forever bear EP
-- table (1 Dec 2026) and ForeverDB's talent text. Derivation: docs/profile-drafts/bear.md.
------------------------------------------------------------------------
PROFILES.bear = {
  name = "Feral Bear tank", class = "DRUID", tree = 2, unit = "Attack Power",
  weapons = "any", tank = true, mix = 45, icon = "Ability_Racial_BearForm", pctLabel = "overall",
  agiCrit = 20,

  -- Hit, expertise and defense caps follow the encounter. A raid boss (63) from the front:
  -- 8% hit, 6.5% expertise (its dodge; parry stays), defense 440 stops its crits.
  defaultCaps = function(level)
    local P = PROFILES.bear
    local E = P.K.enc[P.ctxFor(level, CalHook.For("bear"))] or P.K.enc.solo
    return { hit = E.miss, exp = E.dodge, def = (level >= 60) and E.def or 0 }
  end,

  -- Values the math uses. "sourced" = read from a source in bear.md, "guess" = a judgment call
  -- explained there. Per-level bases are the level 60 value / 60.
  K = {
    speed = 2.5,       -- paw swing in Bear Form, sec; the weapon's DPS rides on it (Method). sourced
    direMul = 4.6,     -- Dire Bear Form (40+): armor from items x4.6 (Method; Classic's +360%). sourced
    bearMul = 2.8,     -- Bear Form (10-39): x2.8 (Classic's +180%). guess
    direLevel = 40, bearLevel = 10,
    hotw = 0.04,       -- Heart of the Wild: +4% Stamina a rank in bear forms (ForeverDB, 20% at 5/5). sourced
    thickHide = 2 / 3, -- Thick Hide: 2 base armor per defense point past 5 x level at 3/3 (ForeverDB). sourced
    -- Maul: replaces a swing, +128 damage at 60 (Classic rank 7; guess), x1.75 threat (wowsims). sourced threat
    maul = { base = 2.13, threat = 1.75, level = 10 },
    -- Primal Bite: a normal swing + 42, x3 threat (ForeverDB, wowsims); 6 sec cooldown. cooldown guess
    bite = { base = 0.7, threat = 3, cd = 6 },
    -- Lacerate: the filler, every 3 sec; its hit deals 10% weapon damage a stack (5 kept up), its
    -- bleed 20 a stack over 15 sec (ForeverDB), all x10/3 threat (wowsims). Per-stack hit and rate guess
    lace = { stack = 0.1, stacks = 5, every = 3, bleed = 20 / 60, dur = 15, threat = 10 / 3 },
    -- Swipe: up to 3 targets, 0.07 AP + 83 at 60 (Classic rank 5 base; AP share guess), x1.75 threat
    swipe = { base = 1.38, ap = 0.07, threat = 1.75, targets = 3, cd = 3, level = 16 },
    flatTPS = 1.5,     -- Demoralizing Roar, Faerie Fire, rage-gain threat a sec per level (60 -> 90). guess
    avoid = 0.15,      -- dodge vs the same effective health: dodge costs a bear Rage (Method EP ~0). guess
    bossHit = 1700,    -- a level 60 boss hit after armor (as PROFILES.protection)
    defEP = 15,        -- 1 defense below the cap = 15 Stamina (wowsims warrior weight, reused). guess
    rageCrit = 0.1,    -- Blood Frenzy 2/2: crits feed Rage, so more Mauls (+10% on crit's value). guess
    -- Encounters (guesses except the boss hit table):
    --   fight: sec      targets: mobs on you      maul: share of swings that are Mauls (Rage)
    --   lace: Lacerate kept up (single target)    swipe: share of GCDs spent on Swipe
    --   miss/dodge/parry: your misses before hit and expertise, from the front     def: crit cap
    enc = {
      raid    = { fight = 180, targets = 1, maul = 0.6, lace = 1,   swipe = 0,   miss = 8, dodge = 6.5, parry = 14, def = 440 },
      dungeon = { fight = 40,  targets = 3, maul = 0.5, lace = 0.3, swipe = 0.8, miss = 6, dodge = 5.5, parry = 5.5, def = 440 },
      solo    = { fight = 25,  targets = 1.2, maul = 0.5, lace = 0.5, swipe = 0.2, miss = 5, dodge = 5, parry = 5, def = 0 },
    },
  },

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60 and
  -- solo below it (as PROFILES.frost). Measured fight length is blended in by cal.b.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  encounter = function(c)
    local P, cal = PROFILES.bear, c.cal
    local ctx = P.ctxFor(c.level, cal)
    if not P.K.enc[ctx] then ctx = "solo" end
    local E = { ctx = ctx }
    for k, v in pairs(P.K.enc[ctx]) do E[k] = v end
    if cal and (cal.fightLen or 0) > 0 then E.fight = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if (c.level or 60) < 60 and ctx == "raid" then E.miss, E.dodge, E.parry = 6, 5.5, 5.5 end   -- low-level "raid" = dungeon mobs
    return E
  end,

  -- Armor from items is multiplied in bear forms. Returns the multiplier at your level.
  formMul = function(level)
    local K = PROFILES.bear.K
    if (level or 0) >= K.direLevel then return K.direMul end
    if (level or 0) >= K.bearLevel then return K.bearMul end
    return 1
  end,
  -- Your form, as the game says it: "bear", "cat", "other" (caster, travel...) or nil (can't tell).
  -- GetShapeshiftFormID: 5 Bear, 8 Dire Bear, 1 Cat; else the active form's spell name.
  Form = function()
    if GetShapeshiftFormID then
      local ok, id = pcall(GetShapeshiftFormID)
      if ok and not (issecretvalue and issecretvalue(id)) then
        if id == 5 or id == 8 then return "bear" elseif id == 1 then return "cat" end
        if type(id) == "number" then return "other" end
      end
    end
    if GetShapeshiftForm and GetShapeshiftFormInfo then
      local ok, i = pcall(GetShapeshiftForm)
      if not ok or type(i) ~= "number" then return nil end
      if i == 0 then return "other" end
      local ok2, a, b, _, d = pcall(GetShapeshiftFormInfo, i)
      if not ok2 then return nil end
      local name = type(b) == "string" and b or nil
      if not name and type(d) == "number" and GetSpellInfo then name = GetSpellInfo(d) end
      if type(name) ~= "string" then name = type(a) == "string" and a or "" end
      if name:find("Bear") then return "bear" elseif name:find("Cat") then return "cat" end
      return "other"
    end
    return nil
  end,

  -- Threat a second from each source, and what one point of each stat adds to it.
  threat = function(c)
    local P = PROFILES.bear
    local K, L = P.K, c.level or 60
    local E = P.encounter(c)
    local f = L / 60
    local ap, wd = math.max(c.ap or 0, 0), math.max(c.wdps or 0, 0)
    local p = math.min(math.max(c.crit or 0, 0), 100) / 100
    local hit, exp = c.hitNow or 0, c.expNow or 0
    local miss, dodge, parry = math.max(E.miss - hit, 0), math.max(E.dodge - exp, 0), math.max(E.parry - exp, 0)
    local land = 1 - (miss + dodge + parry) / 100
    local bonus = 1 + 0.1 * c.t("Natural Instinct")             -- crit damage bonus (+20% at 2/2)
    local cm = 1 + p * bonus
    local sf = 1 + 0.05 * c.t("Savage Fury")                     -- Maul, Swipe +10% at 2/2
    local perSwing = K.speed * (wd + ap / 14)                    -- one paw swing (the abilities normalize to it)
    local dSw = K.speed / 14                                     -- its growth per AP (x 14 per weapon DPS)
    local nSw = 1 / K.speed

    local S = {}
    local function add(name, T, per, crit, haste, flatT)
      -- T: threat/s; per: threat/s per unit of perSwing; flatT: the part no stat raises
      S[#S + 1] = { name = name, T = T, per = per, crit = crit, haste = haste, flat = flatT or 0 }
    end
    -- swings: Mauls replace some of them (Rage permitting)
    local m = (L >= K.maul.level) and E.maul or 0
    local mT = K.maul.threat * sf
    add("white", nSw * (1 - m) * land * cm * perSwing, nSw * (1 - m) * land * cm, true, true)
    local maulFlat = nSw * m * land * cm * mT * K.maul.base * L
    add("maul", nSw * m * land * cm * mT * perSwing + maulFlat, nSw * m * land * cm * mT, true, true, maulFlat)
    -- Primal Bite on cooldown
    if c.t("Primal Bite") > 0 then
      local r = land * cm * K.bite.threat / K.bite.cd
      add("bite", r * (perSwing + K.bite.base * L), r, true, false, r * K.bite.base * L)
    end
    -- Lacerate: the hit (can miss and crit; haste doesn't speed it) and the bleed (flat)
    -- (5 stacks take 15 sec to build: a short fight averages fewer, so fight length matters)
    if c.t("Lacerate") > 0 and E.lace > 0 then
      local la = K.lace
      local ramp = la.stacks * la.every
      local up = (E.fight >= ramp) and (1 - ramp / (2 * E.fight)) or (E.fight / (2 * ramp))
      local r = E.lace * up * la.threat * land * cm * la.stack * la.stacks / la.every
      local bleed = E.lace * up * la.threat * la.bleed * L * la.stacks / la.dur
      add("lace", r * perSwing + bleed, r, true, false, bleed)
    end
    -- Swipe on packs: flat base plus a little AP, up to 3 targets
    if L >= K.swipe.level and E.swipe > 0 then
      local sw = K.swipe
      local fi = 1 + 0.1 * c.t("Feral Instinct")                 -- +30% at 3/3
      local r = E.swipe / sw.cd * math.min(E.targets, sw.targets) * land * cm * sw.threat * sf * fi
      add("swipe", r * (sw.base * L + sw.ap * ap), 0, true, false, r * sw.base * L)
      S[#S].ap = r * sw.ap
    end
    add("flat", K.flatTPS * L, 0, false, false, K.flatTPS * L)

    local U, dPer, dAPx, crit, hitP, hasteP = 0, 0, 0, 0, 0, 0
    for _, s in ipairs(S) do
      U = U + s.T
      dPer = dPer + s.per
      dAPx = dAPx + (s.ap or 0)
      local dmg = s.T - (s.name == "lace" and s.flat or 0) - (s.name == "flat" and s.T or 0)   -- what can miss and crit
      if s.crit then crit = crit + 0.01 * dmg * CritMul(bonus, 100 * p) end
      hitP = hitP + 0.01 * dmg / land
      if s.haste then hasteP = hasteP + 0.01 * s.T end
    end
    crit = crit * (1 + K.rageCrit * c.t("Blood Frenzy") / 2)
    -- expertise: 1% off the boss's dodge and 1% off its parry (from the front), while they last
    local expP = hitP * ((dodge > 0 and 1 or 0) + (parry > 0 and 1 or 0))
    local apW = dPer * dSw + dAPx
    local w = {
      ap = apW, wdps = dPer * K.speed,
      critp = crit, critr = crit / ratingPer(14, L), agi = crit / 20,
      hitp = hitP, hitr = hitP / ratingPer(10, L),
      expp = expP, expr = expP / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      int = 0, spi = 0, mp5 = 0, sp = 0,
    }
    w.str = 2 * apW
    local parts = {}
    for _, s in ipairs(S) do parts[s.name] = s.T end
    return w, math.max(U, 1), { parts = parts, enc = E, land = land, perSwing = perSwing }
  end,

  -- Survival part: effective health from Stamina, armor and dodge. No parry or block. Armor
  -- from items counts x4.6 in Dire Bear Form; Agility's 2 armor doesn't.
  survival = function(c)
    local P = PROFILES.bear
    local K, L = P.K, c.level or 60
    local hpPerSta = 10
    if UnitHPPerStamina then
      local ok, v = pcall(UnitHPPerStamina, "player")
      if ok and type(v) == "number" and v > 0 then hpPerSta = v end
    end
    local staHP = hpPerSta * (1 + K.hotw * c.t("Heart of the Wild")) * (c.race == "Tauren" and 1.05 or 1)
    local mul = P.formMul(L)
    -- Known to be out of form (caster, Cat): the sheet is the caster's, so scale armor and health
    -- to what Bear Form would show (Heart of the Wild's Stamina is most of the health it adds).
    -- A form the game won't tell is taken as the sheet as it is.
    local f = P.Form()
    local out = (f == "cat" or f == "other") and mul > 1
    local hp = math.max(c.hp or 0, 100) * (out and (1 + K.hotw * c.t("Heart of the Wild")) or 1)
    local mob = L + (L >= 60 and 3 or 2)
    local armor = math.max(c.armor or 0, 0)
    if out then
      armor = armor * mul
    elseif c.gear and c.gearDelta and mul > 1 then
      armor = math.max(0, armor + (mul - 1) * (c.gearDelta.armor or 0))   -- a set's item armor, in form
    end
    local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
    local phys = 0.9
    local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
    local avoid = math.min(((c.dodge or 0) + 5) / 100, 0.6)
    local perPct = K.avoid * phys * 0.01 / (1 - avoid)
    local avgHit = (L >= 60) and K.bossHit or (20 + 5 * L)
    local s = {
      sta = staHP / hp,
      armor = armorW * mul,
      agi = 2 * armorW + perPct / 20,
      dodgep = perPct, parryp = 0, blockp = 0, blockv = 0, str = 0,
    }
    -- defense past the crit cap: 0.04% dodge and miss each; Thick Hide adds 2 base armor a point
    s.def = 0.04 * 2 * perPct + K.thickHide * c.t("Thick Hide") * armorW
    s.dodger = s.dodgep / ratingPer(12, L)
    s.parryr, s.blockr = 0, 0
    s.defr = s.def
    return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = staHP, avgHit = avgHit, parry = false, armor = armor, mul = mul }
  end,

  weights = function(c)
    local P = PROFILES.bear
    local thr, U, x = P.threat(c)
    local surv = P.survival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or P.mix)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / U * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    -- below the defense cap bosses can crit you: each point is worth defEP Stamina
    w.defcap = math.max(P.K.defEP * a * surv.sta * 1000, w.def)
    x.U, x.a = U, a
    return w, 1000, x
  end,

  threatParts = function(c)
    local _, U, x = PROFILES.bear.threat(c)
    local p = x.parts
    return { { "White hits", p.white or 0, "gold" }, { "Maul", p.maul or 0, "orange" }, { "Primal Bite", p.bite or 0, "teal" },
      { "Lacerate", p.lace or 0, "purple" }, { "Swipe", p.swipe or 0, "blue" }, { "Roar, Faerie Fire, Rage", p.flat or 0, "green" } }, U,
      "Bear Form's threat bonus multiplies all of it, which doesn't change what stats are worth. Roar, Faerie Fire and Rage-gain threat don't grow with gear."
  end,
}

local function warlockWeights(c, manaW, kind)
  local D, p = casterBase(c, kind == "affliction" and 6 or 7)
  local pandemic, ruin = c.t("Pandemic"), c.t("Ruin")
  local bonus
  if kind == "affliction" then
    bonus = 0.5 * (1 + pandemic / 3)           -- DoTs can crit in Forever; Pandemic +100% at 3/3
  else
    bonus = 0.5 * (1 + ruin / 5)               -- Ruin: +100% at 5/5
  end
  local critPct = p * CritMul(bonus, c.crit)
  if kind ~= "affliction" then critPct = critPct * (1 + 0.04 * c.t("Improved Shadow Bolt")) end  -- crits also put up the Shadow debuff
  -- a missed DoT is recast and costs one cast, not its whole damage
  local hitPct = p * SpellHitMul(c) * (kind == "affliction" and 0.45 or 1)
  local manaMul = 1 + 0.05 * c.t("Fel Vitality")
  local lt = 1 + 0.1 * c.t("Improved Life Tap")
  -- share of damage by school: Affliction is mostly Shadow but Immolate is Fire;
  -- Destruction is mostly Fire with some Shadow (Shadow Bolt, Shadowburn)
  -- Destruction: Shadow Bolt build unless you took Incinerate (the Fire build)
  local fireBuild = kind ~= "affliction" and c.t("Incinerate") > 0
  local affFire = (c.level >= 60) and 0 or 0.15      -- Immolate while leveling; none in the level 60 rotation
  local sh = kind == "affliction" and (1 - affFire) or (fireBuild and 0.35 or 0.78)
  local fi = kind == "affliction" and affFire or (fireBuild and 0.65 or 0.22)
  return {
    sp = 1, sp_Shadow = sh, sp_Fire = fi,
    int = 15 * manaW * manaMul + critPct / 60.6,
    spi = 10 * manaW * lt + 0.05,
    sta = 0.2 * (1 + 0.03 * c.t("Demonic Embrace")),
    mp5 = manaW * 36,
    critp = critPct, critr = critPct / ratingPer(14, c.level),
    hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
    haster = p * (kind == "affliction" and 0.25 or (fireBuild and 0.85 or 0.7)) / ratingPer(10, c.level),
    pierce = p * 0.185, armor = ARMOR_W * 0.5,
    wanddps = c.level < 60 and 0.6 or 0.2,
    str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
  }, D
end

-- Restoration Druid (healer). Derivation, sources and the sim comparison: docs/profile-drafts/restodruid.md
-- (Forever client 1.60.1.71139 via ForeverDB; SixtySim Restoration 1/2/3 min, 28 Nov 2026). As
-- PROFILES.holypriest, everything is in healing-power units, scaled so 10 score = 1% more healing:
-- +1 healing power adds  sum_i s_i * c_i / (b_i + c_i * HP)  of your spells' healing. Bloom heals
-- for your Spirit when a Rejuvenation or Regrowth runs out, so it doesn't grow with healing power
-- (a bigger D) and makes Spirit heal directly. Heal-over-time ticks can crit in Forever.
-- Mana is priced over how long one full bar has to last in the encounter (as PROFILES.frost).
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.restodruid = {
  name = "Restoration Druid", class = "DRUID", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_HealingTouch",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- school 4 = Nature: every druid heal is Nature
  spSchool = 4, intCrit = 60,
  healNote = "Your heals take different shares of your healing power: Healing Touch 100% (rank 10 in a raid, the efficient one), Rejuvenation 80% over 12 sec (100% over 15 with Nature's Splendor), Regrowth 29% at once and 70% over 21 sec, Swiftmend a whole Rejuvenation at once, Wild Growth 23% and Tranquility 34% on each target. Bloom heals for your Spirit, not your healing power. The bigger a spell's own base, the less each extra point of healing power adds in %.",

  -- { level learned, base heal, share of healing power } per rank (ForeverDB spell pages, client
  -- 1.60.1.71139, sourced). Rejuvenation: total over 12 sec, 0.2 a tick x 4. Regrowth: { level,
  -- direct, total over 21 sec }; direct share 0.286 (sourced), 0.1 a tick x 7 (Classic, guess for
  -- Forever). Tranquility: total per target over 10 sec, share 0.335 per target (SixtySim). Wild
  -- Growth: 280 per target (ForeverDB talent text), share 0.231 per target (SixtySim).
  RANKS = {
    ["Healing Touch"] = { {1,44,0.429}, {8,100,0.571}, {14,201,0.714}, {20,362,0.857}, {26,546,1}, {32,707.5,1},
      {38,898,1}, {44,1173,1}, {50,1516,1}, {56,1920,1}, {60,2332,1} },
    ["Rejuvenation"] = { {4,32}, {10,48}, {16,92}, {22,128}, {28,168}, {34,204}, {40,284}, {46,376}, {52,496}, {58,644}, {60,776} },
    ["Regrowth"] = { {12,87,91}, {18,164,154}, {24,235,224}, {30,311,294}, {36,394,364}, {42,504,476}, {48,645,616},
      {54,817,791}, {60,1021,994} },
    ["Tranquility"] = { {30,435}, {40,645}, {50,980}, {60,1425} },
    ["Wild Growth"] = { {40,280} },
  },
  -- Assumptions: judgment calls (guess) unless marked sourced. restodruid.md explains each one.
  K = {
    critEff = 0.6,     -- guess (as holypriest): share of a crit's extra 50% that lands on missing health
    haste = 0.5,       -- guess (as holypriest): haste as a share of throughput with mana no limit
    gapChain = 20,     -- guess: gaps up to this long (sec) are a reset, not a drink
    gapRest = 60,      -- guess: gaps this long or longer mean you drink after every fight
    lag = 3,           -- sourced (the five-second rule): seconds of each gap still inside it
    innervate = 10,    -- sourced (SixtySim): Innervate is 5x Spirit regen for 20 sec, kept while casting: +4 x 0.125 x 20
  },
  -- Per encounter (fight/gap/pulls/out5 as PROFILES.holypriest):
  --   inn    Innervates on yourself per bar     htDown  Healing Touch ranks below the top you cast
  --   mix    share of your spells' healing per spell (Bloom comes on top, from your Spirit)
  -- raid:    SixtySim's single-target mix (1 boss, sourced): HT 56.5 / Regrowth 16.5 / Swiftmend 12.3 /
  --          Rejuvenation 11.6, rescaled without Bloom; HT rank 10 (sourced); one Innervate (guess);
  --          fight 180 s is the 3-minute window every profile prices mp5 on (36 x manaW).
  -- dungeon: Rejuvenation rolled on the group, Wild Growth on cooldown, Tranquility now and then (guess).
  -- solo:    leveling: Regrowth and Rejuvenation on yourself between fights, no Innervate (guess).
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, inn = 1, htDown = 1,
      mix = { ["Healing Touch"] = 0.583, ["Regrowth"] = 0.170, ["Swiftmend"] = 0.127, ["Rejuvenation"] = 0.120 } },
    dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15, inn = 0.5, htDown = 0,
      mix = { ["Healing Touch"] = 0.30, ["Regrowth"] = 0.18, ["Swiftmend"] = 0.12, ["Rejuvenation"] = 0.22,
        ["Wild Growth"] = 0.15, ["Tranquility"] = 0.03 } },
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, inn = 0, htDown = 0,
      mix = { ["Healing Touch"] = 0.40, ["Regrowth"] = 0.30, ["Rejuvenation"] = 0.20, ["Swiftmend"] = 0.10 } },
  },
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  horizon = function(c)
    local P, cal = PROFILES.restodruid, c.cal
    local K = P.K
    local ctx = P.ctxFor(c.level, cal)
    local E = P.enc[ctx] or P.enc.solo
    local F, G = E.fight, E.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E.fight, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then G = Mix(E.gap, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E.out5, inn = E.inn, E = E }
  end,

  -- Spirit from the character sheet (Bloom heals for it). The last clean reading stands in while the
  -- client hands back secret numbers in combat; with none, about 5 per level (guess).
  _last = {},
  Spirit = function(c)
    if c.spi then return c.spi end
    local last = PROFILES.restodruid._last
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 5)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then last.spi = v end
    end
    return last.spi or 5 * (c.level or 60)
  end,

  -- One cast of a spell at your level: base heal, share of healing power, and the multiplier the
  -- talents put on it (only Bloom's share depends on that: Bloom isn't raised by them).
  cast = function(c, name, E)
    local P = PROFILES.restodruid
    local L = c.level or 60
    local key = (name == "Swiftmend") and "Rejuvenation" or name
    local ranks, idx = P.RANKS[key], nil
    for i, r in ipairs(ranks) do if L >= r[1] then idx = i end end
    if not idx then return nil end
    if name == "Healing Touch" and E.htDown > 0 then idx = math.max(1, idx - E.htDown) end
    local r = ranks[idx]
    local splendor = c.t("Nature's Splendor") > 0
    local gift = 1 + 0.02 * c.t("Gift of Nature")
    local gen = 1 + 0.02 * c.t("Genesis")      -- periodic healing
    if key == "Rejuvenation" then
      -- Swiftmend heals for the whole Rejuvenation and leaves it ticking (Forever)
      local ticks = splendor and 5 or 4
      return r[2] * ticks / 4, 0.2 * ticks, gift * gen * (1 + 0.05 * c.t("Improved Rejuvenation"))
    elseif key == "Regrowth" then
      local ticks = splendor and 9 or 7
      local hot = r[3] * ticks / 7
      return r[2] + hot, 0.286 + 0.1 * ticks, gift * (r[2] + hot * gen) / (r[2] + hot)
    elseif key == "Tranquility" then
      return r[2], 0.335, gift * gen
    elseif key == "Wild Growth" then
      return r[2], 0.231, gift * gen
    end
    return r[2], r[3], gift
  end,

  -- The healing base D, the spells' own part of it, the shares, and Bloom: per point of healing
  -- your spells do, Bloom adds bloom = sum over Rejuvenation and Regrowth of share x Spirit / heal
  -- per cast. Bloom doesn't grow with healing power: D = (1 + bloom) / sum_i s_i c_i / (b_i + c_i HP).
  -- Measured shares (Combat tab, effective healing per spell) blend in once they cover 30% of it.
  parts = function(c)
    local P = PROFILES.restodruid
    local L = c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local H, Eh = P.horizon(c)
    local E = Eh.E
    -- every heal you have is in (0 where the encounter's mix leaves it out), so a measured
    -- Wild Growth or Tranquility on a raid boss still blends in
    local raw = {}
    for name in pairs(P.RANKS) do raw[name] = 0 end
    raw["Swiftmend"] = 0
    for name, v in pairs(E.mix) do raw[name] = v end
    if c.t("Swiftmend") == 0 then raw["Swiftmend"] = nil end
    if c.t("Wild Growth") == 0 then raw["Wild Growth"] = nil end
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local seen = 0
      for name in pairs(raw) do seen = seen + (meas[name] or 0) end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for name, v in pairs(raw) do raw[name] = Mix(tot > 0 and v / tot or 0, (meas[name] or 0) / seen, cal.b or 0) end
      end
    end
    local use, tot = {}, 0
    for name, v in pairs(raw) do
      local b, cf, mul = P.cast(c, name, E)
      if b and v > 0 then use[name] = { v, b, cf, mul }; tot = tot + v end
    end
    local spi = P.Spirit(c)
    local critAvg = 1 + 0.5 * math.min(math.max(c.crit or 0, 0), 100) / 100
    local inv, bloom, shares = 0, 0, {}
    for name, e in pairs(use) do
      local s = e[1] / tot
      shares[name] = s
      inv = inv + s * e[3] / (e[2] + e[3] * hp)
      if c.t("Bloom") > 0 and (name == "Rejuvenation" or name == "Regrowth") then
        bloom = bloom + s * spi / ((e[2] + e[3] * hp) * e[4] * critAvg)
      end
    end
    local D = (inv > 0) and math.max((1 + bloom) / inv, 20) or math.max(hp + 100, 20)
    return D, math.max(D - hp, 0), shares, { inv = inv, bloom = bloom, spi = spi, H = H, E = Eh }
  end,
  healParts = function(c)
    local D, own = PROFILES.restodruid.parts(c)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.restodruid
    local K, L = P.K, c.level or 60
    local D, _, sh, px = P.parts(c)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local crit = math.max(c.crit or 0, 0)
    local bShare = px.bloom / (1 + px.bloom)
    -- Crit: heals and HoT ticks crit for 150% (Bloom can't), diluted by the crit you have
    local critPct = p * CritMul(0.5, crit) * K.critEff * (1 - bShare)
    -- Mana: manaW is healing power per point of mana. Tranquil Spirit: -2% a rank on Healing Touch
    -- and Tranquility.
    local cost = 1 - 0.02 * c.t("Tranquil Spirit") * ((sh["Healing Touch"] or 0) + (sh["Tranquility"] or 0))
    local mana = manaW / math.max(cost, 0.5)
    -- Over the horizon H one full bar has to last: Intellect 15 mana once; mp5 H/5; Spirit 0.125 mana
    -- a sec a point, in combat only past the five-second rule (Reflection keeps 50% at 3/3 while
    -- casting), in the gaps once the rule runs out; each Innervate on yourself adds 10 a point.
    local H, E = px.H, px.E
    local refl = 0.5 * math.min(c.t("Reflection") / 3, 1)
    local inCombat = E.pulls * E.fight * (E.out5 + (1 - E.out5) * refl)
    local inGaps = (E.pulls - 1) * math.max(E.gap - K.lag, 0)
    local spiMana = 0.125 * (inCombat + inGaps) + K.innervate * E.inn
    -- Living Spirit +5% Spirit a rank; Heart of the Wild +2% Intellect a rank. Bloom: a point of
    -- Spirit heals bloom / Spirit per point of your spells' healing, in healing power = that / inv.
    local spiMul = 1 + 0.05 * c.t("Living Spirit")
    local intMul = 1 + 0.02 * c.t("Heart of the Wild")
    local bloomSpi = (px.inv > 0 and px.spi > 0) and (px.bloom / px.spi / px.inv) or 0
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))
    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Nature = 0, sp_Arcane = 0, sp_Fire = 0, sp_Frost = 0, sp_Holy = 0, sp_Shadow = 0,
      int = intMul * (15 * mana + critPct / ratingPer(CRIT_PER.DRUID.int, L)),
      -- 0.05 = shorter drinking
      spi = spiMul * (spiMana * mana + bloomSpi) + 0.05,
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: for display/tests only
    return w, 1000, { enc = E.ctx, horizon = H, pulls = E.pulls, fight = E.fight, gap = E.gap,
      shares = sh, D = D, cost = cost, bloom = bShare, spirit = px.spi }
  end,
}

PROFILES.affliction = {
  name = "Affliction", class = "WARLOCK", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_DeathCoil",
  defaultCaps = SpellCaps, spSchool = 6, intCrit = 60.6,
  weights = function(c, m) return warlockWeights(c, m, "affliction") end,
  talentHit = function(c) return c.t("Suppression") end,
}

PROFILES.destruction = {
  name = "Destruction", class = "WARLOCK", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_RainOfFire",
  defaultCaps = SpellCaps, spSchool = 3, intCrit = 60.6,
  weights = function(c, m) return warlockWeights(c, m, "destruction") end,
  talentHit = function(c) return c.t("Suppression") end,
}

-- Demonology Warlock. Spell bases and coefficients: Forever client rows (MythicSim engine data,
-- 1.60.1); demon scaling: MythicSim pets.rs (10% of your spell power as the demon's spell power,
-- 17% as its attack power, your full spell hit and crit, 8/17 of your spell hit as melee hit).
-- Checked against MythicSim (a667dce84, 2/31/18 Shadow), Wowhead (Zephan) and ConquestCapped (Kir).
-- Derivation and sources: docs/profile-drafts/demonology.md. Tables and helpers hang off the profile.
PROFILES.demonology = {
  name = "Demonology", class = "WARLOCK", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Shadow_Metamorphosis",
  spSchool = 6, intCrit = 60.6,   -- school 6 = Shadow for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for (as for Frost).
  defaultCaps = function(level)
    local prof = PROFILES.demonology
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("demonology"))), exp = 0 }
  end,
  -- The demon's damage grows with your spell power, hit and crit, so this profile prices it itself
  -- (and blends in the measured demon share through the spell mix). Weights() leaves D
  -- alone for it (its WARLOCK demon division skips petInD profiles).
  petInD = true,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T, G, gapW  fight length, time out of combat before the next one, share of G spent refilling
  --   miss        your spell miss chance before hit      mmiss  your demon's melee miss chance
  --   aoe         Hellfire / Rain of Fire share           brand  share of Demonic Brand kept up
  --   petUp       share of the fight your demon is out and attacking
  --   ext         mana per sec from outside you (potions, runes, Judgement of Wisdom, regen)
  --   hpTap       share of your health bar each fight spends on Life Tap and gets back in downtime
  -- raid:    level 63 boss, 2.5 min, raid buffs; healers refill the health you tap.  (sims: 2 min)
  -- dungeon: level 61-62 pull, 40 s; packs get Hellfire; no brand on fast trash.        (guess)
  -- solo:    one mob your level, 30 s, 20 s between; your demon tanks; Drain Life fills from 30.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, mmiss = 8, aoe = 0,    brand = 1,   petUp = 1,   ext = 50, hpTap = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  mmiss = 6, aoe = 0.25, brand = 0.5, petUp = 0.9, ext = 20, hpTap = 0.15 },
    solo    = { T = 30,  G = 20, gapW = 1,   miss = 4,  mmiss = 5, aoe = 0,    brand = 1,   petUp = 1,   ext = 0,  hpTap = 0.3, drain = true },
  },
  -- the Combat tab's source labels -> parts; anything else (wand, your own white hits, trinkets,
  -- the Imp's Fire Shield) is "other": doesn't scale. The demon's are labeled "Pet melee" and
  -- "Pet <spell>"; Demonic Brand is listed both ways, as the game may credit it to you or the demon.
  -- Other warlock trees' spells count as the closest part (they scale with spell power too).
  spells = {
    ["Shadow Bolt"] = "sb", ["Death Coil"] = "sb", ["Shadowburn"] = "sb", ["Haunt"] = "sb",
    ["Searing Pain"] = "sear", ["Incinerate"] = "sear", ["Conflagrate"] = "sear", ["Immolate"] = "imm",
    ["Soul Fire"] = "sf", ["Corruption"] = "corr", ["Siphon Life"] = "corr", ["Unstable Affliction"] = "corr",
    ["Bane of Agony"] = "bane", ["Bane of Doom"] = "bane", ["Curse of Agony"] = "bane", ["Curse of Doom"] = "bane",
    ["Drain Life"] = "dl", ["Drain Soul"] = "dl", ["Hellfire"] = "hf", ["Hellfire Effect"] = "hf", ["Rain of Fire"] = "hf",
    ["Seed of Corruption"] = "hf",
    ["Pet melee"] = "pm", ["Pet Torment"] = "pm", ["Pet Shadow Bite"] = "pm", ["Pet Firebolt"] = "pf",
    ["Pet Lash of Pain"] = "pl", ["Pet Demonic Brand"] = "brand", ["Demonic Brand"] = "brand",
  },
  -- Each part's base damage over its coefficient (spell-power units) at level 60. Client rows:
  -- Shadow Bolt 268 / 0.857, Searing Pain 114 / 0.429, Immolate 158 / 0.20 + 55 / 0.13 a tick,
  -- Soul Fire 439 / 1.0, Corruption 73 / 0.20, Bane of Doom 1742 / 4.0, Bane of Agony 46 / 0.133,
  -- Drain Life 51 / 0.10. Demons, in YOUR spell power: Succubus swing (113 + 258 AP / 7) over
  -- 0.17 x 2/14; Lash of Pain 50 / (0.429 x 0.10); Firebolt 45.2 / (0.571 x 0.10); Demonic Brand
  -- 66.5 / 0.078. Lash and Firebolt add 10 x level x Demonic Knowledge/3 (the demon's own bonus).
  B = { sb = 313, sear = 266, immD = 790, immT = 423, sf = 439, corr = 365, doom = 436, agony = 346,
    dl = 510, hf = 2000, pm = 6171, pl = 1166, pf = 792, brand = 853 },
  REF = { sb = 313, sear = 266, immD = 790, immT = 423, sf = 439, corr = 365, bane = 436, dl = 510,
    hf = 2000, pm = 6171, pl = 1766, pf = 1392, brand = 853 },
  -- Damage split on a raid boss at 60, 600 spell power, full talents, 2 min (a timeline built from
  -- the client rows, checked against MythicSim's 2/31/18 Shadow fight log). Demon parts in PET.
  SHADOW = { sb = 0.33, bane = 0.14, corr = 0.13, immD = 0.033, immT = 0.073, sear = 0.077 },
  FIRE   = { sear = 0.315, immD = 0.061, immT = 0.097, sf = 0.132, corr = 0.096, bane = 0.102 },
  PET    = { pm = 0.089, pl = 0.017, pf = 0.112, brandM = 0.109, brandI = 0.085 },

  -- The demon that is out, if the game will say (nil otherwise: dismissed, dead, or no API).
  demon = function()
    if not (UnitExists and UnitCreatureFamily) then return nil end
    local ok, ex = pcall(UnitExists, "pet")
    if not ok or (issecretvalue and issecretvalue(ex)) or not ex then return nil end
    local ok2, f = pcall(UnitCreatureFamily, "pet")
    if not ok2 or (issecretvalue and issecretvalue(f)) or type(f) ~= "string" then return nil end
    if f == "Sayaad" or f == "Incubus" then f = "Succubus" end
    if f == "Succubus" or f == "Imp" or f == "Voidwalker" or f == "Felhunter" then return f end
    return nil
  end,

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60 and
  -- solo below it (with the split off every fight is filed as "solo", so cal.ctx says nothing).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.demonology.enc[ctx] or PROFILES.demonology.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.demonology, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    if (c.level or 0) < 60 and ctx == "raid" then e.mmiss = 6 end
    return e
  end,

  -- Returns the damage shares (demon included), D (+1 spell power = +1/D of ALL your damage, demon
  -- included), the Shadow and Fire parts of what spell power adds, the variant, the demon and the
  -- demon's modeled share (before the measured mix: the Math tab shows it against the measured one).
  parts = function(c, e)
    local prof = PROFILES.demonology
    local t, L, sp = c.t, c.level, math.max(c.sp or 0, 0)
    local cal = c.cal
    -- Variant: Fire = Imp out, Succubus sacrificed; Shadow = Succubus out, Imp sacrificed.
    local live = prof.demon()
    local lean = t("Improved Shadow Bolt") + t("Improved Sayaad") - t("Improved Imp") - t("Aftermath")
    local fire
    if live == "Imp" and t("Demonic Pact") > 0 then fire = true
    elseif live == "Succubus" then fire = false
    else fire = lean < 0 end
    if cal and cal.schools and (cal.b or 0) >= 0.5 and (cal.schools.Fire or 0) > (cal.schools.Shadow or 0) + 0.2 then fire = true end
    local demon = live or (fire and "Imp") or (L >= 20 and "Succubus") or (L >= 10 and "Voidwalker") or "Imp"

    local lv = math.max(L, 8) / 60
    local fo, fp = math.max(lv ^ 1.6, 0.03), lv ^ 1.2     -- own spell ranks / demon creature scaling
    local dk = t("Demonic Knowledge") / 3
    local B = prof.B
    local base = { sb = B.sb * fo, sear = B.sear * fo, immD = B.immD * fo, immT = B.immT * fo, sf = B.sf * fo,
      corr = B.corr * fo, bane = ((e.T >= 60 and L >= 60) and B.doom or B.agony) * fo, dl = B.dl * fo,
      hf = B.hf * fo, pm = B.pm * fp, pl = B.pl * fp + 10 * L * dk, pf = B.pf * fp + 10 * L * dk,
      brand = B.brand * lv }

    -- the reference split, reshaped by the talents you actually have
    local a = { sb = 0, sear = 0, immD = 0, immT = 0, sf = 0, corr = 0, bane = 0, dl = 0, hf = 0,
      pm = 0, pl = 0, pf = 0, brand = 0, other = 0 }
    for k, x in pairs(fire and prof.FIRE or prof.SHADOW) do a[k] = x end
    local dsOn = t("Demonic Sacrifice") > 0 and t("Demonic Pact") > 0
    local msch = (1 + 0.02 * t("Master Demonologist")) / 1.1 * (dsOn and 1 or 1 / 1.15)
    local afp = ({ 0, 3, 7, 10 })[math.min(3, math.floor(t("Agonizing Flames"))) + 1] or 0
    local afd = (1 + afp / 100) / 1.1
    if fire then
      a.sear = a.sear * msch * afd
      a.immD = a.immD * msch * afd * (1 + 0.1 * t("Aftermath")) / 1.5
      a.immT = a.immT * msch * afd
      a.sf = a.sf * msch * afd * math.min(1, t("Decimation") / 2) * (L >= 48 and 1 or 0)
    else
      local isb = (1 + 0.01 * t("Improved Shadow Bolt")) / 1.05      -- 4% a rank, ~25% uptime
      a.sb, a.corr, a.bane = a.sb * msch * afd * isb, a.corr * msch * isb, a.bane * msch * isb
      a.sear = a.sear * afd * (t("Demonic Brand") > 0 and 1 or 0.25)
      a.immD = a.immD * afd * (1 + 0.1 * t("Aftermath"))
      a.immT = a.immT * afd
    end
    if L < 18 then a.sear = 0 end
    local P = prof.PET
    local up = (1 + 0.02 * t("Unholy Power")) / 1.1 * e.petUp
    local br = t("Demonic Brand") / 3 * e.brand
    if demon == "Imp" then
      a.pf = P.pf * (1 + 0.1 * t("Improved Imp")) / 1.3 * up
      a.brand = P.brandI * br * up
    elseif demon == "Succubus" then
      a.pm = P.pm * up
      a.pl = (L >= 20 and P.pl or 0) * (1 + 0.1 * t("Improved Sayaad")) / 1.3 * up
      a.brand = P.brandM * br * up
    else                                                -- Voidwalker or Felhunter: melee only
      a.pm = P.pm * ((demon == "Felhunter") and 0.74 or 0.34) * up
      a.brand = P.brandM * br * up
    end
    -- the same split at your level and spell power: damage ~ (base + spell power)
    for k, b in pairs(base) do a[k] = a[k] * (b + sp) / (prof.REF[k] + 600) end
    -- solo: your demon tanks, you DoT and fill with the wand (below 30) or Drain Life (from 30)
    if e.drain then
      local fk = fire and "sear" or "sb"
      local f = a[fk]
      if L >= 30 then a.dl, a[fk] = 0.6 * f, 0.4 * f else a.other, a[fk] = 0.5 * f, 0.5 * f end
    end
    if e.aoe > 0 and L >= 30 then
      local own = a.sb + a.sear + a.immD + a.immT + a.sf + a.corr + a.bane + a.dl
      a.hf = e.aoe / (1 - e.aoe) * own * (fire and 1 or 0.8)
    end
    local tot = 0
    for _, v in pairs(a) do tot = tot + v end
    tot = math.max(tot, 1e-6)
    local s = {}
    for k, v in pairs(a) do s[k] = v / tot end
    local petModel = s.pm + s.pl + s.pf + s.brand      -- the demon's share before any measured mix

    -- your own mix, demon included, once the Combat tab has seen enough of it
    if cal and cal.srcShare then
      local meas, seen = { sb = 0, sear = 0, imm = 0, sf = 0, corr = 0, bane = 0, dl = 0, hf = 0,
        pm = 0, pl = 0, pf = 0, brand = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        local split = (s.immD + s.immT > 0) and s.immD / (s.immD + s.immT) or 0.3
        meas.immD, meas.immT, meas.imm = meas.imm * split, meas.imm * (1 - split), nil
        for k, v in pairs(meas) do s[k] = Mix(s[k] or 0, v / seen, cal.b or 0) end
      end
    end

    local inv, sh, fi = 0, 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "sb" or k == "corr" or k == "bane" or k == "dl" or (k == "brand" and demon ~= "Imp") then sh = sh + x
      elseif k == "sear" or k == "immD" or k == "immT" or k == "sf" or k == "hf" or k == "brand" then fi = fi + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, sh / inv, fi / inv, fire, demon, petModel
  end,

  weights = function(c, manaW)
    local prof = PROFILES.demonology
    local t, L = c.t, c.level
    local e = prof.encounter(c)
    local s, D, shF, fiF, fire, demon, petModel = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0
    local hn = c.hitNow or 0

    -- Crit. Ruin: Shadow Bolt, Searing Pain, Immolate and Soul Fire crit for 200% at 5/5. DoT ticks
    -- crit for 150% (Pandemic raises it). Your demon crits with your spell crit: its spells and
    -- Demonic Brand for 150%, its swings for 200% (plus ~4% crit of its own). Agonizing Flames adds
    -- 10% crit to Searing Pain, Malevolence 1% a rank to Shadow spells. Shadow variant: each Shadow
    -- Bolt crit puts up Improved Shadow Bolt (+4% a rank to your Shadow damage for 12 s), so crit
    -- also raises its uptime.
    local cr, mal = c.crit or 0, t("Malevolence")
    local afc = ({ 0, 3, 7, 10 })[math.min(3, math.floor(t("Agonizing Flames"))) + 1] or 0
    local bR, bD = 0.5 * (1 + t("Ruin") / 5), 0.5 * (1 + t("Pandemic") / 3)
    local function cm(b, x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local m = math.max(0, e.miss - hn) / 100
    local critFrac = s.sb * cm(bR, mal) + s.sear * cm(bR, afc) + (s.immD + s.immT + s.sf + s.hf) * cm(bR, 0)
      + (s.corr + s.bane + s.dl) * cm(bD, mal) + (s.pl + s.brand) * cm(0.5, 0) + s.pf * cm(0.5, 4.4) + s.pm * cm(1, 4)
    local I = t("Improved Shadow Bolt")
    if I > 0 and s.sb > 0 then
      local k = math.min(6, math.max(0.5, 2.4 * s.sb / 0.33))     -- Shadow Bolts per 12 s
      local pc = math.min(0.99, (cr + mal) / 100 * (1 - m))
      local U = 1 - (1 - pc) ^ k
      local dU = k * (1 - pc) ^ (k - 1) * 0.01 * (1 - m)
      local so = s.sb + s.corr + s.bane + s.dl
      critFrac = critFrac + 100 * 0.04 * I * so * dU / (1 + 0.04 * I * U * so)
    end
    local critPct = p * critFrac

    -- Hit, against this encounter's miss chance. Your demon uses your spell hit for its spells and
    -- 8/17 of it as melee hit; Demonic Brand fires on the demon's hits that land. A missed DoT is
    -- recast and costs about a cast (0.45 of its damage, as for Affliction). Past the miss chance
    -- your own spells gain nothing, but the demon's swings still do until its melee cap.
    local hitPct = 0
    local own = s.sb + s.sear + s.immD + s.sf + s.hf + s.dl + 0.45 * (s.corr + s.bane + s.immT)
      + s.pl + s.pf + (demon == "Imp" and s.brand or 0)
    if hn < e.miss then hitPct = p * own / (1 - (e.miss - hn) / 100) end
    local mm = e.mmiss - 8 / 17 * hn
    if mm > 0 then
      hitPct = hitPct + p * (s.pm + (demon ~= "Imp" and s.brand or 0)) * (8 / 17) / (1 - mm / 100 - 0.065)
    end

    -- Mana over one bar's horizon. Warlock mana comes from Life Tap (420 + Spirit a tap at 60):
    -- Spirit adds to every tap (and, with Demonic Energies, to the Imp's), mp5 runs the horizon,
    -- Intellect is 15 mana per bar. Solo, the health you tap is your second bar: Stamina refills it.
    local pool = 30 * L + 1.2 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = 2.3 * L                                -- mana per sec while casting (145 in MythicSim's log)
    local n = e.gapW > 0 and math.max(1, math.min(8, 2 * pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local ilt = t("Improved Life Tap")
    local perTap = ((L >= 56 and 420 or math.max(20, 7.5 * L)) + 100) * (1 + 0.1 * ilt)
    local taps = math.max(0, (rate - e.ext) * n * e.T - pool) / perTap
    local spiLT = 1 + ((demon == "Imp") and t("Demonic Energies") / 2 or 0)
    local demb = 1 + 0.03 * t("Demonic Embrace")
    -- haste: 1% more casts of your filler (DoT ticks, channels and the demon don't speed up),
    -- and 1% more of the mana a bar's worth of fights costs
    local filler = (fire and s.sear or s.sb) + s.dl
    local hf = math.min(1.2, filler / 0.5)

    local w = {
      sp = 1, sp_Shadow = shF, sp_Fire = fiF,
      int = 15 * manaW * (1 + 0.05 * t("Fel Vitality")) + critPct / ratingPer(60.6, L),
      spi = manaW * (taps * (1 + 0.1 * ilt) * spiLT + 0.125 * n * e.gapW * e.G) + 0.02,
      mp5 = manaW * H / 5,
      sta = 0.2 * demb + manaW * 10 * demb * e.hpTap * n,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      haster = math.max(0.3 * p * hf, p * hf - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other - s.pm - s.pl - s.pf - s.brand), armor = ARMOR_W * 0.5,   -- your demon doesn't pierce
      wanddps = L < 60 and 0.6 or 0.2,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: display/tests (Weights() reads x.pet for the demon note; x.model is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, taps = taps, shares = s,
      variant = fire and "fire" or "shadow", demon = demon, pet = petModel, petUsed = s.pm + s.pl + s.pf + s.brand }
  end,
  talentHit = function(c) return c.t("Suppression") end,   -- 1% a rank
}

-- Fire Mage. Checked against MythicSim (16/32/3) and SixtySim's Fire weights.
PROFILES.fire = {
  name = "Fire Mage", class = "MAGE", tree = 2, unit = "spell power",
  weapons = "caster", icon = "Spell_Fire_FireBolt02",
  defaultCaps = SpellCaps, spSchool = 3, intCrit = 59.5,
  weights = function(c, manaW)
    local D, p = casterBase(c, 7)
    local ignite = 0.08 * c.t("Ignite")                  -- 40% of the crit's damage at 5/5
    local bonus = 0.5 + 1.5 * ignite                     -- a Fire crit hits for 150%, then burns
    -- the model assumes Heating Up is up about half the time; measured uptime replaces that
    local heat = 1 + 0.05 * c.t("Heating Up") * (Uptime(c, "Heating Up", 0.5) / 0.5)
    local fireCrit = c.crit or 0                         -- your sheet crit for Fire already includes Critical Mass
    local critPct = p * CritMul(bonus, fireCrit) * heat + manaW * 10 * c.t("Master of Elements")
    -- a miss also loses its Ignite and its Heating Up stack
    local hitPct = p * SpellHitMul(c) * (1 + 0.1 * c.t("Ignite") / 5 + 0.05 * c.t("Heating Up"))
    local blast = c.t("Arcane Blast") > 0 and 0.12 or 0  -- one Arcane Blast stack kept up: 12% of Intellect
    local intMul = 1 + 0.02 * c.t("Arcane Mind")
    return {
      sp = 1, sp_Fire = 0.92, sp_Arcane = (blast > 0) and 0.08 or 0.02, sp_Frost = 0,
      int = intMul * (15 * manaW + critPct / 59.5 + blast),
      spi = 0.175 * 20 * manaW * 0.5 + 0.05, mp5 = manaW * 36, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = p * 0.7 / ratingPer(10, c.level),         -- faster casts, but mana runs out sooner
      pierce = p * 0.185, armor = ARMOR_W * 0.5,
      wanddps = c.level < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }, D
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,
}

-- Frost Mage. Checked against SixtySim (WoWSims Forever engine 5a8f45e, 17/0/34, 26 Nov 2026),
-- MythicSim (engine a667dce84, 14/5/32, 24-26 Nov 2026) and wowsims/forever's own test weights.
-- Derivation and sources: docs/profile-drafts/frost.md. Its tables and helpers hang off the
-- profile itself (no new top-level local).
PROFILES.frost = {
  name = "Frost Mage", class = "MAGE", tree = 3, unit = "spell power",
  weapons = "caster", icon = "Spell_Frost_FrostBolt02",
  spSchool = 5, intCrit = 59.5,   -- school 5 = Frost for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for, so item hit past it
  -- scores 0 there too (a dungeon pull at 60 is 6%, not a raid boss's 17%).
  defaultCaps = function(level)
    local prof = PROFILES.frost
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("frost"))), exp = 0 }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec            G     time out of combat before the next fight, sec
  --   gapW   how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss   your spell miss chance before hit
  --   frozen share of Frostbolts that land on a target held by Frost Nova (Frostbite adds to it)
  --   lance  Ice Lance share added by those freezes      aoe   Blizzard share (packs)
  -- raid:    one level 63 boss, 2.5 min (the sims run 1-3 min), raid buffs, can't be frozen: Shatter
  --          only through Fingers of Frost charges. You start the fight full; Evocation is in play.
  -- dungeon: a 5-man pull of level 61-62 mobs, 40 sec, some trash freezable, Blizzard on packs.
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; freezable.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, frozen = 0,    lance = 0,    aoe = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  frozen = 0.05, lance = 0.03, aoe = 0.15 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  frozen = 0.10, lance = 0.06, aoe = 0 },
  },
  -- the game meter's spell names -> the parts below; anything else (wand, Holy Smite off-hand,
  -- trinket procs) is "other": damage that does not grow with spell power. Fireball and
  -- Frostfire Bolt (leveling, hybrids) scale like Frostbolt but count as Fire.
  spells = {
    ["Frostbolt"] = "fb", ["Cone of Cold"] = "cc", ["Ice Lance"] = "il", ["Arcane Missiles"] = "am",
    ["Blizzard"] = "bz", ["Arcane Explosion"] = "ae", ["Fire Blast"] = "fx", ["Scorch"] = "fx",
    ["Fireball"] = "fi", ["Frostfire Bolt"] = "fi",
  },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it (the same split the
  -- hit-cap defaults make). With the split off every fight is filed under "solo", so cal.ctx
  -- says nothing about the encounter then. Measured fight length and downtime are blended in by
  -- how much data there is (cal.b) either way.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.frost.enc[ctx] or PROFILES.frost.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.frost, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    return e
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient (Forever client data via wowsims/forever): Frostbolt 475 / 0.814 at 60; Cone of
  -- Cold 343 / (0.129 + 0.07 per Winter's Chill stack); Ice Lance 148 / 0.143; Arcane Missiles
  -- 175 / 0.286 per missile; Blizzard 1168 / 0.336. Lower ranks scale with Frostbolt's.
  -- Returns the shares, D (damage in spell-power units: +1 spell power = +1/D of your damage)
  -- and the Arcane and Fire parts of what spell power adds.
  parts = function(c, e)
    local prof = PROFILES.frost
    local L, sp = c.level, math.max(c.sp or 0, 0)
    local fb = math.max(0.162 * L * L, 5.5 * L)    -- Frostbolt's base / coefficient by rank (fit, 8 to 60)
    local sc = fb / 583
    local wc, fof = c.t("Winter's Chill"), c.t("Fingers of Frost")
    -- Cone of Cold goes out at 5 Winter's Chill stacks: a short fight wastes the last ones.
    -- SixtySim's 20% share is for a 1 min fight (24 casts, factor 0.79).
    local casts = e.T / 2.5
    local fcc = math.min(1.25, math.max(0, (casts - 5) / casts) / 0.79)
    local s = {
      cc = 0.20 * wc / 5 * fcc,
      il = c.t("Ice Lance") > 0 and (0.03 + 0.025 * fof + e.lance) or 0,
      am = 0.135 * c.t("Missile Barrage") / 2,
      bz = L >= 20 and e.aoe * (0.5 + 0.5 * c.t("Improved Blizzard") / 3) or 0,
      ae = 0, fx = 0, fi = 0, other = 0,
    }
    s.fb = 1 - s.cc - s.il - s.am - s.bz
    -- your own spell mix, once the Combat tab has seen enough of it (AoE grinding lands here)
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { fb = 0, cc = 0, il = 0, am = 0, bz = 0, ae = 0, fx = 0, fi = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for k, v in pairs(meas) do s[k] = Mix(s[k] or 0, v / seen, cal.b or 0) end
      end
    end
    local base = { fb = fb, cc = 343 * sc / (0.129 + 0.07 * wc), il = 1038 * sc, am = 612 * sc,
      bz = 3476 * sc, ae = 1750 * sc, fx = 1040 * sc, fi = fb }
    local inv, arc, fire = 0, 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "am" or k == "ae" then arc = arc + x elseif k == "fx" or k == "fi" then fire = fire + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, arc / inv, fire / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.frost
    local L = c.level
    local e = prof.encounter(c)
    local s, D, arc, fire = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0

    -- Crit. Ice Shards: a Frost crit hits for 200% at 5/5 (Arcane Missiles stay at 150% unless
    -- Arcane Mind). Fingers of Frost charges count the target as Frozen, so Shatter's +50% crit
    -- reaches some casts even on a boss: SixtySim's 17/0/34 log shows Frostbolt +11, Cone of
    -- Cold +9.4, Ice Lance +50, Arcane Missiles +15 points of crit over the sheet. Solo, Frost
    -- Nova and Frostbite freezes add to it. More crit already means each extra 1% adds less
    -- (CritMul), and a spell past 100% gains nothing.
    local sh = c.t("Shatter") / 3
    local fofU = c.t("Fingers of Frost") > 0 and math.min(3, Uptime(c, "Fingers of Frost", 0.15) / 0.15) or 0
    local fz = e.frozen * (1 + 0.4 * c.t("Frostbite"))
    local bF = 0.5 * (1 + 0.2 * c.t("Ice Shards"))
    local bA = 0.5 * (1 + 0.2 * c.t("Arcane Mind"))
    local cr = c.crit or 0
    local function cm(b, x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local critPct = p * (s.fb * cm(bF, sh * (11 * fofU + 50 * fz)) + s.cc * cm(bF, 9.4 * sh * fofU)
      + s.il * cm(bF, 50 * sh + 2 * c.t("Incineration"))
      + s.am * cm(bA, 15 * sh * fofU + 2 * c.t("Arcane Impact"))
      + s.bz * cm(bF, 0) + s.ae * cm(bA, 2 * c.t("Arcane Impact")) + s.fx * cm(0.5, 2 * c.t("Incineration"))
      + s.fi * cm(0.5, 0))
      + manaW * 10 * c.t("Master of Elements") * (1 - arc)      -- Fire/Frost crits refund mana (Fire tree)

    -- Hit, against this encounter's own miss chance (17% raid boss, 6% dungeon, 4% your level).
    -- A Frostbolt that misses also adds no Winter's Chill stack, grants no Fingers of Frost and no
    -- Missile Barrage: the procs' net gain over the Frostbolt time they replace comes with it
    -- (Cone of Cold 66%, Ice Lance 53%, Arcane Missiles 30% of their damage). Past the miss
    -- chance hit is worth nothing.
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.miss then
      hitPct = p / (1 - (e.miss - hn) / 100) * (1 - other) * (1 + 0.66 * s.cc + 0.53 * s.il + 0.30 * s.am)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter instead of a fixed 3 min.
    -- Raid: one fight of T seconds, started full. Solo/dungeon: n fights per bar (bar / what a
    -- fight costs), each followed by gapW x G seconds of downtime that refills it. Intellect is
    -- 15 mana per bar (Evocation refills the bar once per 8 min, half counted for Intellect, half
    -- for Spirit). mp5 runs the whole horizon; Spirit runs out of combat and, with Mage Armor
    -- (50%) and Arcane Meditation (17% a point), while casting.
    local pool = 30 * L + 1.2 * L * L                -- a mage's bar by level, when the game won't say
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = 1.8 * L * (1 - 0.05 * c.t("Frost Channeling")) * (1 - 0.02 * c.t("Arcane Concentration"))
      * (1 + 0.5 * s.bz)                             -- mana per sec while casting (108 at 60, SixtySim)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local evo = 0
    if L >= 20 then
      evo = (e.gapW > 0) and math.min(1, H / 480) or math.min(1, math.max(0, (e.T - 60) / 120))
    end
    local armor = (KnowsSpell("Mage Armor") or L >= 60) and ((e.ctx == "solo") and 0.25 or 0.5) or 0
    local castRegen = math.min(1, armor + 0.5 * c.t("Arcane Meditation") / 3)
    local SPI = 0.125                                 -- mana per sec per Spirit (Classic mage rate)

    local w = {
      sp = 1, sp_Frost = 1 - arc - fire, sp_Arcane = arc, sp_Fire = fire,
      int = (1 + 0.02 * c.t("Arcane Mind")) * (15 * manaW * (1 + 0.5 * evo) + critPct / ratingPer(59.5, L)),
      spi = manaW * (SPI * n * (castRegen * e.T + e.gapW * e.G) + 8 * evo) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- haste: 1% more casts is 1% more damage, and 1% more of the mana a bar's worth of fights costs
      haster = math.max(0.3 * p, p * (1 - other) - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = L < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s }
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,   -- 2/4/6% to every school since Oct 28
}

-- Arcane Mage. Checked against SixtySim (WoWSims Forever, 33/15/3 and 32/16/3, 26 Nov 2026) and
-- MythicSim (engine a667dce84, 32/16/3, 24-27 Nov 2026). Derivation: docs/profile-drafts/arcane.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.arcane = {
  name = "Arcane Mage", class = "MAGE", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_MagicalSentry",
  spSchool = 7, intCrit = 59.5,   -- school 7 = Arcane for GetSpellBonusDamage
  -- The hit cap is the miss chance of the encounter the weights are for (as in PROFILES.frost).
  defaultCaps = function(level)
    local prof = PROFILES.arcane
    return { hit = prof.miss(level, prof.ctxFor(level, CalHook.For("arcane"))), exp = 0 }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T      fight length, sec            G     time out of combat before the next fight, sec
  --   gapW   how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss   your spell miss chance before hit
  --   abUp   share of the fight the Arcane Blast buff is up   stk  its stacks while it is up
  --   aoe    Arcane Explosion share      fs  Flamestrike share     opener  Frostbolt share (slow)
  --   pyro   how often you open with a Pyroblast cast before the pull (1 = every fight)
  -- raid:    one level 63 boss, 2.5 min, four stacks kept up (SixtySim: buff up 91% of the fight)
  -- dungeon: 5-man pulls of level 61-62 mobs, 40 sec; trash is Arcane Explosion and Flamestrike
  -- party:   a group outdoors, 20 sec fights, some Arcane Explosion (no context records it yet)
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; 1-3 Arcane Blasts
  --          and let the stacks drop (Icy Veins leveling), Frostbolt to slow
  -- Values are guesses except raid abUp (SixtySim log) and the miss chances. See arcane.md, sec. 4.
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   miss = 17, abUp = 0.91, stk = 3.4, aoe = 0,    fs = 0,    opener = 0,    pyro = 1 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  abUp = 0.5,  stk = 3.0, aoe = 0.40, fs = 0.10, opener = 0,    pyro = 0.3 },
    party   = { T = 20,  G = 10, gapW = 0.5, miss = 4,  abUp = 0.6,  stk = 2.5, aoe = 0.20, fs = 0,    opener = 0.04, pyro = 0 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  abUp = 0.7,  stk = 2.2, aoe = 0,    fs = 0,    opener = 0.08, pyro = 0 },
  },
  -- the game meter's spell names -> the parts below; anything else (wand, Holy Smite off-hand,
  -- trinket procs, Frost Nova) is "other": damage that does not grow with spell power
  spells = {
    ["Arcane Blast"] = "ab", ["Arcane Missiles"] = "am", ["Arcane Wrath"] = "aw", ["Arcane Explosion"] = "ae",
    ["Pyroblast"] = "py", ["Fire Blast"] = "fx", ["Scorch"] = "fx", ["Fireball"] = "fbl", ["Ignite"] = "ig",
    ["Flamestrike"] = "fs", ["Frostbolt"] = "fr", ["Blizzard"] = "bz", ["Cone of Cold"] = "cc",
  },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it. With the split off
  -- every fight is filed under "solo", so cal.ctx says nothing about the encounter then. The
  -- party row takes effect once a party context records fights. Measured fight length and
  -- downtime are blended in by how much data there is (cal.b) either way.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.arcane.enc[ctx] or PROFILES.arcane.enc.solo).miss
  end,
  encounter = function(c)
    local prof, cal = PROFILES.arcane, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    return e
  end,

  -- Your mana bar and your Intellect as the character sheet shows them (Arcane Mind included),
  -- secret-safe, with a by-level guess when the game won't say. A set comparison moves both by
  -- the set's Intellect (x Arcane Mind; 15 mana a point).
  stats = function(c)
    local L = c.level
    local pool, int = 30 * L + 1.2 * L * L, 1.6 * L + 0.075 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if UnitStat then
      local ok, _, v = pcall(UnitStat, "player", 4)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then int = v end
    end
    local d = c.gearDelta and c.gearDelta.int
    if d then
      local gi = d * (1 + 0.02 * c.t("Arcane Mind"))
      int = math.max(0, int + gi)
      pool = math.max(100, pool + 15 * gi)
    end
    return pool, int
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient (Forever client data via wowsims/forever and wowfdb): Arcane Blast 236 / 0.429,
  -- Arcane Missiles 175 / 0.286 a missile, Arcane Wrath (451 + 5% of your mana) / 1.0, Pyroblast
  -- 795 / 1.15, Fire Blast 453 / 0.429, Arcane Explosion 248.5 / 0.143. Lower ranks follow the
  -- Frost draft's Frostbolt fit; Arcane Wrath has its own rank table.
  -- abI is the spell damage one point of sheet Intellect gives through Arcane Blast's stacks.
  -- Returns the shares, D (damage in spell-power units: +1 spell power = +1/D of your damage)
  -- and the Arcane, Fire, Frost and Arcane Wrath parts of what spell power adds.
  parts = function(c, e, pool, int, abI)
    local prof = PROFILES.arcane
    local L = c.level
    local sc = math.max(0.162 * L * L, 5.5 * L) / 583
    local mb = c.t("Missile Barrage")
    local abT = c.t("Arcane Blast") > 0 and L >= 20
    local awT = c.t("Arcane Wrath") > 0 and L >= 25
    local pyT = c.t("Pyroblast") > 0 and L >= 20
    local s = { am = 0, ab = 0, aw = 0, ae = 0, py = 0, fx = 0, fbl = 0, ig = 0, fs = 0, fr = 0, bz = 0, cc = 0, other = 0 }
    local aoe = (L >= 14) and e.aoe or 0
    local fs = (L >= 16) and e.fs or 0
    -- Single target (SixtySim 1 min, Holy Smite taken out): Arcane Missiles on Missile Barrage
    -- 35.7%, Arcane Wrath 26.3%, the pre-pull Pyroblast 4.4% (one cast, so less in longer fights),
    -- Arcane Blast the rest. Past 1 min mana runs short and Fireball fills at four stacks (SixtySim
    -- Arcane share 0.94 -> 0.85). Heating Up (Icy Veins' build) adds Fire Blast on cooldown and a
    -- Pyroblast every third stack. Without Arcane Blast, Missile Barrage procs only from
    -- Fireball/Frostbolt/Wrath (13.5%, as for Frost) and Frostbolt is the filler.
    s.am = (L >= 8) and (0.05 + (abT and 0.307 or 0.085) * mb / 2) or 0
    s.aw = awT and 0.263 or 0
    local pre = pyT and 0.044 * e.pyro * math.min(1, 60 / e.T) or 0
    s.py = pre
    s.fbl = abT and 0.10 * math.max(0, math.min(1, (e.T - 60) / 60)) or 0
    s.fx = 0.005
    if pyT and c.t("Heating Up") > 0 then s.fx = s.fx + 0.06; s.py = s.py + 0.10 end
    s.fr = e.opener
    local rest = math.max(0, 1 - s.am - s.aw - s.py - s.fbl - s.fx - s.fr)
    if abT then s.ab = rest else s.fr = s.fr + rest end
    local st = 1 - aoe - fs                         -- packs: Arcane Explosion and Flamestrike first
    for key, v in pairs(s) do s[key] = v * st end
    s.ae, s.fs = aoe, fs
    pre = pre * st
    -- your own spell mix, once the Combat tab has seen enough of it (AoE grinding lands here)
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { am = 0, ab = 0, aw = 0, ae = 0, py = 0, fx = 0, fbl = 0, ig = 0, fs = 0, fr = 0, bz = 0, cc = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local key = prof.spells[name] or "other"
          meas[key] = meas[key] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for key, v in pairs(meas) do s[key] = Mix(s[key] or 0, v / seen, cal.b or 0) end
        pre = math.min(pre, s.py)
      end
    end
    local wb = (L >= 60 and 451) or (L >= 48 and 300 + 2.4 * (L - 48)) or (L >= 36 and 187 + 2.3 * (L - 36))
      or (120 + 1.4 * math.max(0, L - 25))           -- Arcane Wrath ranks 1-4 (25/36/48/60), + per level
    local base = { ab = 550 * sc, am = 612 * sc, aw = wb + 0.05 * pool, ae = 1738 * sc, py = 691 * sc,
      fx = 1056 * sc, fbl = 620 * sc, ig = 620 * sc, fs = 2000 * sc, fr = 583 * sc, bz = 3476 * sc, cc = 2659 * sc }
    -- spell damage while you fight: the sheet, plus what the Arcane Blast stacks give
    local sp = math.max(c.sp or 0, 0) + abI * int
    local inv, arc, fire, frost, aw = 0, 0, 0, 0, 0
    for key, b in pairs(base) do
      local x = (s[key] or 0) / (b + sp)
      inv = inv + x
      if key == "ab" or key == "am" or key == "aw" or key == "ae" then arc = arc + x
      elseif key == "py" or key == "fx" or key == "fbl" or key == "ig" or key == "fs" then fire = fire + x
      else frost = frost + x end
      if key == "aw" then aw = x end
    end
    inv = math.max(inv, 1e-6)
    s.pre = pre                                      -- the pre-pull Pyroblast: haste doesn't add it
    return s, 1 / inv, arc / inv, fire / inv, frost / inv, aw / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.arcane
    local L = c.level
    local e = prof.encounter(c)
    local pool, int = prof.stats(c)
    -- Arcane Blast: each stack is 12% of your Intellect as spell damage for every spell, 18 sec
    -- from the first stack. Average stacks = stacks while up x measured uptime (Combat tab).
    local abR = (L >= 20) and c.t("Arcane Blast") or 0   -- 1 with the talent; rescaled if the 12% changes
    local stacks = (abR > 0) and e.stk * Uptime(c, "Arcane Blast", e.abUp) or 0
    local abI = 0.12 * abR * stacks
    local s, D, arc, fire, frost, awF = prof.parts(c, e, pool, int, abI)
    local p = D / 100
    local other = s.other or 0

    -- Crit. Arcane Mind: an Arcane crit hits for 200% at 5/5. Fire crits hit for 150% and Ignite
    -- adds 40% of that (as in PROFILES.fire). Incineration adds 2% a point to Arcane Blast and Fire
    -- Blast. The sheet's Arcane crit holds Arcane Impact, which Fire spells don't get (Critical Mass
    -- instead). Pyroblast's DoT and Flamestrike's burn don't crit. With Heating Up a Fire Blast
    -- crit is a second stack, worth half a crit more. More crit already means each 1% adds less.
    local cr = c.crit or 0
    local bA = 0.5 * (1 + 0.2 * c.t("Arcane Mind"))
    local bF = 0.5 + 1.5 * 0.08 * c.t("Ignite")
    local inc = 2 * c.t("Incineration")
    local crF = cr - 2 * c.t("Arcane Impact") + 2 * c.t("Critical Mass")
    local hu = (c.t("Heating Up") > 0 and c.t("Pyroblast") > 0) and 0.5 or 0
    local function cm(b, x) return (x < 100) and CritMul(b, math.max(x, 0)) or 0 end
    local critPct = p * (s.ab * cm(bA, cr + inc) + s.am * cm(bA, cr) + s.aw * cm(bA, cr) + s.ae * cm(bA, cr)
      + s.py * 0.73 * cm(bF, crF) + s.fx * cm(bF + hu, crF + inc) + s.fbl * cm(bF, crF) + s.fs * 0.5 * cm(bF, crF)
      + (s.fr + s.bz + s.cc) * cm(0.5, cr))
      + manaW * 10 * c.t("Master of Elements") * fire          -- Fire crits refund mana (3-target build)

    -- Hit, against this encounter's own miss chance (17% raid boss, 6% dungeon, 4% your level).
    -- A missed Arcane Blast still adds its stack and rolls Missile Barrage (SixtySim), so only the
    -- procs from spells that must land are lost with the miss: Wrath/Fireball's share (1/8 of the
    -- procs with Arcane Blast, all of them without), at the 76% net gain of a free Missiles channel.
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.miss then
      local landed = (abR > 0) and 0.125 or 1
      hitPct = p / (1 - (e.miss - hn) / 100) * (1 - other) * (1 + 0.76 * s.am * landed)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter (as in PROFILES.frost).
    -- Arcane burns more per second than Frost: each Arcane Blast stack adds the base cost again,
    -- and Arcane Explosion is cast every global cooldown. Mage Armor (50%, from 34) and Arcane
    -- Meditation (17% a point) keep up to all of your Spirit regen running while you cast.
    local rate = L * (1.8 + 0.5 * stacks) * (1 - 0.02 * c.t("Arcane Concentration")) * (1 + s.ae + 0.5 * s.fs)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local evo = 0
    if L >= 20 then
      evo = (e.gapW > 0) and math.min(1, H / 480) or math.min(1, math.max(0, (e.T - 60) / 120))
    end
    local armor = (KnowsSpell("Mage Armor") or L >= 60) and 0.5 or 0
    local castRegen = math.min(1, armor + 0.5 * c.t("Arcane Meditation") / 3)
    local SPI = 0.125                                 -- mana per sec per Spirit (6.25 + Spirit/8)
    local intMul = 1 + 0.02 * c.t("Arcane Mind")

    local w = {
      sp = 1, sp_Arcane = arc, sp_Fire = fire, sp_Frost = frost,
      -- Intellect: mana (15 a point, Evocation half counted), crit (59.5 a 1%), Arcane Blast's
      -- stacks (abI spell damage a point) and Arcane Wrath (5% of the 15 mana = 0.75 spell damage
      -- on Wrath only), all x Arcane Mind's +10% Intellect
      int = intMul * (15 * manaW * (1 + 0.5 * evo) + critPct / ratingPer(59.5, L) + abI + 0.75 * awF),
      spi = manaW * (SPI * n * (castRegen * e.T + e.gapW * e.G) + 8 * evo) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- haste: 1% more casts (not the pre-pull Pyroblast), and 1% more of the mana they cost
      haster = math.max(0.3 * p, p * (1 - other) * (1 - (s.pre or 0)) - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = L < 60 and 0.4 or 0.1,
      str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s,
      stacks = stacks, abInt = abI, int = int, pool = pool }
  end,
  talentHit = function(c) return 2 * c.t("Precision") end,   -- 2/4/6% to every school since Oct 28
}

PROFILES.combat = {
  name = "Combat", class = "ROGUE", tree = 2, unit = "Attack Power",
  weapons = "dual", icon = "Ability_BackStab",
  defaultCaps = MeleeCaps,
  agiCrit = 29, agiAP = 1,
  weights = function(c, manaW)
    local dws = c.t("Dual Wield Specialization")
    local ohMul = 0.5 * (1 + 0.25 * dws)        -- off-hand: 50% damage, +50% at 2/2
    local D, p = meleeBase(c, c.wdps + c.ohdps * ohMul)
    -- about three quarters of a rogue's damage can crit for double; Lethality raises ability crits
    local critPct = p * 0.74 * CritMul(1 + 0.1 * c.t("Lethality") * 0.6, c.crit)
    local hitPct = p * 0.75
    local expPct = p * 0.92
    return {
      str = 1, ap = 1,
      agi = 1 + critPct / 29 + 2 * ARMOR_W,
      sta = 0.15, wdps = 16, ohdps = 14 * ohMul,
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      expp = expPct, expr = expPct / ratingPer(10, c.level),
      haster = p * 0.52 / ratingPer(10, c.level),
      int = 0, spi = 0.02, mp5 = 0, sp = 0, pierce = 0, armor = ARMOR_W,
    }, D
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = { extra = 19, factor = 0.4 },       -- dual-wield white hits miss more
}

-- Assassination Rogue (#234). Research and derivation: docs/profile-drafts/assassination.md.
-- Mutilate (daggers) builds combo points, Eviscerate spends them, Slice and Dice stays up; Instant
-- Poison on the main hand and Deadly Poison on the off hand do a large share of the damage (Nature:
-- armor doesn't reduce it). Venom: each Shank makes poisons hit 30% harder and land 20% more often
-- for 6 sec. Checked against WoWSims' Forever "Asn Muti" weights (wowforeverbislist.com, S1).
PROFILES.assassination = {
  name = "Assassination Rogue", class = "ROGUE", tree = 1, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Rogue_ShadowStrikes",
  agiCrit = 29, agiAP = 1,
  wdpsWhy = "white swings, Mutilate and Shank use your weapons; poisons and Eviscerate don't",
  -- caps = the hit table of the encounter the weights are for (Fury's tables: level 63 boss
  -- 8% / 6.5%, level 62 dungeon mobs 6% / 6%, your level 5% / 5%)
  defaultCaps = function(level)
    local P = PROFILES.assassination
    local h = PROFILES.fury.hitTable(level, P.ctxFor(level, CalHook.For("assassination")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T    fight length, sec (raid: WoWSims' and MythicSim's 3 min default, sourced; others guesses)
  --   arm  share of physical damage left after the target's armor (guesses: a raid boss under
  --        Sunder Armor, Faerie Fire and Curse of Recklessness keeps ~10%; mobs ~30%). Poisons
  --        are Nature damage and ignore armor, so armor moves weight from weapons to poisons.
  -- Every fight opens with a full Energy bar (+Vigor), spread over T.
  enc = {
    raid    = { T = 180, arm = 0.90 },
    dungeon = { T = 40,  arm = 0.70 },
    solo    = { T = 25,  arm = 0.70 },
  },
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  encounter = function(c)
    local P, cal = PROFILES.assassination, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = PROFILES.fury.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, value }: rank tables. Eviscerate = average 5-combo-point damage, Sinister
  -- Strike = bonus damage, Instant Poison = average hit, Deadly Poison = one stack over 12 sec.
  -- Level 60 ranks are the 1.12 client's; Forever's rank 1 poisons (13-17, 24) from warcraft.wiki.gg;
  -- the ranks between are interpolated (guess).
  EVIS = { {1,28},{8,58},{16,128},{24,208},{32,318},{40,478},{48,618},{56,758},{60,958} },
  SS   = { {1,3},{6,6},{14,10},{22,15},{30,22},{38,33},{46,52},{54,68} },
  IP   = { {20,15},{28,30},{36,50},{44,72},{52,100},{60,130} },
  DP   = { {30,24},{38,52},{46,80},{54,108},{60,136} },
  rank = function(t, L)
    local v = 0
    for _, r in ipairs(t) do if L >= r[1] then v = r[2] end end
    return v
  end,
  -- What the sources don't fix (assassination.md, open questions)
  assume = {
    snd = 0.2,           -- Slice and Dice: +20% attack speed (1.12; Forever's tooltip unread)
    sndCP = 2,           -- Slice and Dice refreshed with 2 combo points (one Mutilate)
    evisAP = 0.03,       -- Eviscerate: 3% of Attack Power per combo point (TBC's; Forever says it scales)
    -- Forever's poisons scale with Attack Power and crit (Method, Warcraft Tavern), by how much isn't
    -- published: these three are fitted so the reference lands on WoWSims' crit and haste weights
    ipAP = 0.15,         -- Instant Poison: share of Attack Power per hit (fitted)
    dpAP = 0.06,         -- Deadly Poison: share of Attack Power per stack over 12 sec (fitted)
    poisonCrit = 1,      -- poison crits do double damage, like melee (fitted; 0.5 puts crit 20% low)
  },

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- Mutilate needs a dagger in the main hand; Sets and WEAPON_KIND come after PROFILES, so the
    -- main hand is read here (a saved set's own link first)
    local dagger = false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, _, _, _, subID = pcall(f, l)
      dagger = (ok and (sub == "Daggers" or subID == 15)) or false
    end
    -- weapon speeds: the game reports them hasted by Slice and Dice (and in-fight buffs), which the
    -- model adds itself. Read out of combat only, Slice and Dice taken back out; in combat (or when the
    -- game gives a secret value) the last clean reading stands.
    local P = PROFILES.assassination
    local fight = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
    if UnitAttackSpeed and not fight then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      -- a hidden buff (nil) can't be taken out: keep the last reading
      local has = CalHook.HasBuff and CalHook.HasBuff("player", "Slice and Dice")
      if ok and a and has ~= nil then
        local k = has and (1 + P.assume.snd) or 1
        P._sm, P._so = a * k, b and b * k or nil
      end
    end
    local sm, so = P._sm or 1.8, P._so or 1.5
    local e = P.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, dagger = dagger,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5, haste = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, arm = e.arm,
      mut = (t("Mutilate") > 0 and dagger and dual) and 1 or 0,   -- 90% weapon damage + 40, both weapons, 2 combo points
      shank = (L >= 24 and dual) and 1 or 0,               -- off hand, 50% weapon damage, 10 sec, +15 Energy
      snd = (L >= 10) and 1 or 0,
      sndUp = Uptime(c, "Slice and Dice", 1),             -- measured once the Combat tab has some
      venomUp = Uptime(c, "Venom", 0.6),                   -- 6 sec of every 10 (Shank on cooldown)
      venom = t("Venom"),                                  -- after Shank: poisons +30% damage, +20% chance, 6 sec
      vile = t("Vile Poisons"),                            -- +4% poison damage a rank
      ipoi = t("Improved Poisons"),                        -- +2% poison chance a rank
      leth = t("Lethality"),                               -- +10% builder crit damage a rank
      pw = t("Puncturing Wounds"),                         -- +5% Mutilate crit a rank
      sf = t("Seal Fate"),                                 -- builder crit: 33% a rank of an extra combo point
      rs = t("Relentless Strikes"),                        -- 4% per combo point a rank: 25 Energy back
      ruth = t("Ruthlessness"),                            -- 20% a rank: a finisher leaves a combo point
      isnd = t("Improved Slice and Dice"),                 -- +15% duration a rank
      agg = t("Aggression"),                               -- +5% Sinister Strike and Eviscerate a rank
      fe = t("Flawless Execution"),                        -- Eviscerate -15 Energy
      es = t("Efficient Strikes"),                         -- Sinister Strike -3 / -5 Energy
      dws = t("Dual Wield Specialization"),                -- +25% off-hand damage a rank
      vigor = t("Vigor"),                                  -- +5 max Energy a rank
    }
  end,

  -- Damage per second for an input table i: the total, the flat part (grows with neither Attack
  -- Power nor weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.assassination
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L, A = i.L, i.A
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                       -- abilities
    local mw = i.dual and max(mY + 19 - i.hit, 0) / 100 or my -- white swings
    local land, landW = 1 - my - d, 1 - mw - d
    local ce = max(i.crit - cs, 0) / 100
    local cw = min(ce, max(1 - mw - d - g, 0))                -- white crits fit in what the table leaves
    local Mw = 1 - mw - d - gl * g + cw
    local ohm = 0.5 * (1 + 0.25 * i.dws)
    local H = (1 + S.snd * i.snd * i.sndUp) * i.haste
    local rM, rO = H / i.sm, i.dual and H / i.so or 0
    local wM = i.Wm * i.sm + A / 14 * i.sm                    -- one main-hand swing
    local wO = i.Wo * i.so + A / 14 * i.so
    local white = rM * wM * Mw + rO * wO * ohm * Mw
    -- builder: Mutilate (both weapons, normalized 1.7, +20% on a poisoned target) or Sinister Strike
    local poisoned = (L >= 20) and 1.2 or 1
    local bCost, bDmg, bFlat, cpb, nMH, nOH
    local lk = 1 + 0.1 * i.leth
    if i.mut > 0 then
      local cm = min(ce + 0.05 * i.pw, 1)
      local mh = 0.9 * (i.Wm * i.sm + A / 14 * 1.7) + 40
      local oh = (0.9 * (i.Wo * i.so + A / 14 * 1.7) + 40) * ohm
      bDmg = (mh + (i.dual and oh or 0)) * poisoned * (1 + lk * cm) * land
      bFlat = (40 + (i.dual and 40 * ohm or 0)) * poisoned * (1 + lk * cm) * land
      bCost = 60
      cpb = land * (2 + i.sf / 3 * (1 - (1 - cm) ^ (i.dual and 2 or 1)))
      nMH, nOH = land, i.dual and land or 0
    else
      local ssB = P.rank(P.SS, L)
      local norm = i.sm < 2 and 1.7 or 2.4
      local k = (1 + 0.05 * i.agg) * (1 + lk * ce) * land
      bDmg = (i.Wm * i.sm + A / 14 * norm + ssB) * k
      bFlat = ssB * k
      bCost = 45 - ({ 0, 3, 5 })[min(i.es, 2) + 1]
      cpb = land * (1 + i.sf / 3 * ce)
      nMH, nOH = land, 0
    end
    -- finishers: Eviscerate at 5 combo points, Slice and Dice kept up
    local r = 0.2 * i.ruth                                    -- combo points a finisher leaves behind
    local evB = P.rank(P.EVIS, L)
    local evK = (1 + 0.05 * i.agg) * (1 + ce) * land
    local evD = (evB + S.evisAP * 5 * A) * evK
    local evC = (35 - 15 * i.fe) - 5 * 0.04 * i.rs * 25
    local sCP = S.sndCP
    local sDur = (6 + 3 * sCP) * (1 + 0.15 * i.isnd)
    local s = i.snd * i.sndUp / sDur
    local sC = 25 - sCP * 0.04 * i.rs * 25
    -- Energy a second: 10 (haste speeds it up in Forever, Icy Veins S4), Shank's +15 for 5 every
    -- 10 sec, the opening bar over the fight
    local R = 10 * i.haste + i.shank * 1 + (100 + 5 * i.vigor) / max(i.T, 1)
    -- x builders a second make x * cpb combo points: s * (sCP - r) go to Slice and Dice, the rest to
    -- Eviscerates at (5 - r) each. Energy: x * bCost + e * evC + s * sC = R.
    local need = max(sCP - r, 0)
    local x = (R - s * sC + s * need * evC / (5 - r)) / (bCost + cpb * evC / (5 - r))
    x = max(x, 0)
    local e = max(x * cpb - s * need, 0) / (5 - r)
    local B, EV = x * bDmg, e * evD
    local SH = i.shank * 0.1 * 0.5 * (i.Wo * i.so + A / 14 * (i.so < 2 and 1.7 or 2.4)) * ohm * (1 + ce) * (1 - d)
    -- poisons: Instant on the main hand (from 20), Deadly on the off hand (from 30; Instant before)
    local vU = (i.venom > 0 and i.shank > 0) and i.venomUp or 0
    local pk = (1 + 0.04 * i.vile) * (1 + S.poisonCrit * ce)
    local function chance(p) return (1 - vU) * p + vU * (p + 0.2) * 1.3 end   -- damage-weighted
    local function apps(p) return (1 - vU) * p + vU * (p + 0.2) end
    local hM = rM * landW + x * nMH
    local hO = rO * landW + x * nOH + i.shank * 0.1 * (1 - d)
    local ipD = (L >= 20) and P.rank(P.IP, L) + S.ipAP * A or 0
    local pI = 0.2 + 0.02 * i.ipoi
    local IPd = hM * ipD * chance(pI) * pk
    local DPd, dpFlat = 0, 0
    if L >= 30 then
      local stacks = min(5, hO * apps(0.3 + 0.02 * i.ipoi) * 12)
      local per = (P.rank(P.DP, L) + S.dpAP * A) / 12
      DPd = stacks * per * (1 + 0.3 * vU) * pk
      dpFlat = stacks * P.rank(P.DP, L) / 12 * (1 + 0.3 * vU) * pk
    else
      IPd = IPd + hO * ipD * chance(pI) * pk
    end
    local phys = (white + B + EV + SH) * i.arm
    local T = phys + IPd + DPd
    local ipFlat = (ipD > 0) and IPd * P.rank(P.IP, L) / ipD or 0
    local flat = (bFlat * x + evB * evK * e) * i.arm + ipFlat + dpFlat
    return T, flat, { white = white * i.arm, mut = B * i.arm, evis = EV * i.arm, shank = SH * i.arm,
      ip = IPd, dp = DPd, poison = (IPd + DPd) / max(T, 1e-9), builders = x, evisc = e }
  end,

  weights = function(c, manaW)
    local P = PROFILES.assassination
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    local function at(k, v)
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j[k] = v
      return (P.model(j))
    end
    local T0, flat, parts = P.model(i)
    local dA = (at("A", i.A + 10) - T0) / 10
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    local capY, dg = tb.miss, tb.dodge
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    else
      ohdps = (L >= 10) and wdps * 0.5 * (1 + 0.25 * i.dws) or 0
    end
    -- past the ability cap, dual-wield white swings miss up to 19% more
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.asnSoft = soft
    local w = {
      ap = 1, str = 1,                                       -- rogues: 1 Attack Power per Strength
      agi = 1 + critp / 29 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                  -- Energy, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, mutilate = i.mut > 0 }
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = function(c)
    if c.asnSoft == nil then PROFILES.assassination.weights(c, 0) end
    return c.asnSoft or nil
  end,
  damageParts = function(c)
    local _, _, x = PROFILES.assassination.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { x.mutilate and "Mutilate" or "Sinister Strike", p.mut, "orange" },
      { "Eviscerate", p.evis, "purple" }, { "Shank", p.shank, "blue" },
      { "Instant Poison", p.ip, "green" }, { "Deadly Poison", p.dp, "teal" } }, x.dmg,
      "Poisons are Nature damage: armor doesn't reduce them, and they grow with Attack Power and crit but not with weapon DPS."
  end,
}

-- Subtlety Rogue (#236). Research and derivation: docs/profile-drafts/subtlety.md.
-- Hemorrhage builds combo points (145% weapon damage with a dagger in the main hand) and makes
-- the target take 15% more from Rupture and Garrote; Rupture is kept up at 5 combo points, Death
-- Mark (5 points, every 10 sec) stores part of your damage and releases it 6 sec later, capped;
-- Eviscerate takes the rest. Ghostly Strike every 20 sec lets Garrote be cast out of Stealth.
-- Bleeds ignore armor; Serrated Blades ignores 9% of it for the rest. Checked against WoWSims'
-- Forever "Subtlety Hemo" weights (12/8/31, wowforeverbislist.com, S1).
PROFILES.subtlety = {
  name = "Subtlety Rogue", class = "ROGUE", tree = 3, unit = "Attack Power",
  weapons = "dual", icon = "Ability_Stealth",
  agiCrit = 29, agiAP = 1,
  wdpsWhy = "white swings, Hemorrhage, Ghostly Strike and Shank use your weapons; bleeds, poisons, Eviscerate and Death Mark don't",
  -- caps = the hit table of the encounter the weights are for (Fury's tables: level 63 boss
  -- 8% / 6.5%, level 62 dungeon mobs 6% / 6%, your level 5% / 5%)
  defaultCaps = function(level)
    local F = PROFILES.fury
    local h = F.hitTable(level, F.ctxFor(level, CalHook.For("subtlety")))
    return { hit = h.miss, exp = h.dodge }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T    fight length, sec (raid: WoWSims' 3 min default, sourced; others guesses)
  --   arm  share of physical damage left after the target's armor (guesses, as Assassination's:
  --        a debuffed raid boss keeps ~10%, mobs ~30%). Bleeds ignore armor.
  -- Every fight opens with a full Energy bar (+Vigor), spread over T. Rupture and Death Mark
  -- need a target that lives: a 25 sec solo mob still gets one Rupture (16 sec at 5 points).
  enc = {
    raid    = { T = 180, arm = 0.90 },
    dungeon = { T = 40,  arm = 0.70 },
    solo    = { T = 25,  arm = 0.70 },
  },
  encounter = function(c)
    local P, F, cal = PROFILES.subtlety, PROFILES.fury, c.cal
    local ctx = F.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    if ctx == "raid" and (c.level or 0) < 60 then d = P.enc.dungeon end   -- a low-level "raid" is dungeon pulls
    local e = { ctx = ctx, tbl = F.hitTable(c.level, ctx) }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    return e
  end,

  -- { learned at level, value }. Eviscerate = average at 5 combo points, Sinister Strike = bonus
  -- damage, Instant Poison = average hit, Deadly Poison = one stack over 12 sec: Assassination's
  -- tables (1.12 at 60, Forever's rank 1 poisons, interpolated between). Rupture = total at 5
  -- combo points over 16 sec: Forever's rank 1 (87, warcraft.wiki.gg), the rest Classic-shaped
  -- guesses. Garrote = total over 18 sec: Classic's ranks (guess).
  EVIS = { {1,28},{8,58},{16,128},{24,208},{32,318},{40,478},{48,618},{56,758},{60,958} },
  SS   = { {1,3},{6,6},{14,10},{22,15},{30,22},{38,33},{46,52},{54,68} },
  IP   = { {20,15},{28,30},{36,50},{44,72},{52,100},{60,130} },
  DP   = { {30,24},{38,52},{46,80},{54,108},{60,136} },
  RUPT = { {20,87},{28,150},{36,230},{44,330},{52,450},{60,580} },
  GAR  = { {14,144},{22,204},{30,282},{38,354},{46,462},{54,576} },
  rank = function(t, L)
    local v = 0
    for _, r in ipairs(t) do if L >= r[1] then v = r[2] end end
    return v
  end,
  -- What the sources don't fix (subtlety.md, open questions)
  assume = {
    snd = 0.2,           -- Slice and Dice: +20% attack speed (1.12; Forever's tooltip unread), as Assassination
    sndCP = 2,           -- Slice and Dice refreshed with 2 combo points (as few as possible: Method)
    evisAP = 0.03,       -- Eviscerate: 3% of Attack Power per combo point (TBC's), as Assassination
    ruptAP = 0.24,       -- Rupture at 5 combo points: 24% of Attack Power over its 16 sec (TBC's; guess)
    garAP = 0.18,        -- Garrote: 18% of Attack Power over 18 sec (TBC's; guess)
    ipAP = 0.15, dpAP = 0.06, poisonCrit = 1,   -- Assassination's fitted poison values
    dmStore = 0.6,       -- Death Mark at 5 combo points: stores 60% of your damage for 6 sec (bleeds twice) ...
    dmCap = 578, dmCapAP = 0.04,   -- ... released, at most 578 + 4% of Attack Power (warcraft.wiki.gg, Forever)
  },

  input = function(c)
    local t = c.t
    local dual = (c.dualWield and (c.ohdps or 0) > 0) or false
    -- Hemorrhage and Ghostly Strike hit harder with a dagger in the main hand. Sets and WEAPON_KIND
    -- come after PROFILES, so the main hand is read here (a saved set's own link first)
    local dagger = false
    local l = (c.gear and c.gear[16]) or GetInventoryItemLink("player", 16)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if l and f then
      local ok, _, _, sub, _, _, _, subID = pcall(f, l)
      dagger = (ok and (sub == "Daggers" or subID == 15)) or false
    end
    -- weapon speeds: read live inside a pcall, so a secret value in combat can't throw
    local sm, so = 1.8, 1.5
    if UnitAttackSpeed then
      local ok, a, b = pcall(function()
        local x, y = UnitAttackSpeed("player")
        return (x and x > 0) and x + 0 or nil, (y and y > 0) and y + 0 or nil
      end)
      if ok and a then sm = a end
      if ok and b then so = b end
    end
    local e = PROFILES.subtlety.encounter(c)
    local L = c.level or 60
    return {
      L = L, A = math.max(c.ap or 0, 0),
      Wm = c.wdps or 0, Wo = dual and (c.ohdps or 0) or 0,
      sm = sm, so = so, dual = dual, dagger = dagger,
      hit = c.hitNow or 0, exp = c.expNow or 0, crit = c.crit or 5, haste = 1,
      tbl = e.tbl, T = e.T, ctx = e.ctx, arm = e.arm,
      hemo = t("Hemorrhage"),                              -- 35 Energy, 100% weapon damage (145% dagger), 1 combo point
      gs = t("Ghostly Strike"),                            -- 40 Energy, 20 sec, 125% (180% dagger), 1 combo point; Garrote out of Stealth
      sb = t("Serrated Blades"),                           -- ignore 3% armor and +10% Rupture a rank
      opp = t("Opportunity"),                              -- +4% Garrote, Ambush and Backstab a rank
      init = t("Initiative"),                              -- Garrote: an extra combo point (certain at 3/3)
      dd = t("Dirty Deeds"),                               -- Garrote -10 Energy a rank (Classic's; guess) and from the front
      bk = t("Boot Knife"),                                -- Shank: 20% a rank to add 2 combo points
      dm = (t("Death Mark") > 0 and L >= 40) and 1 or 0,
      shank = (L >= 24 and dual) and 1 or 0,               -- off hand, 50% weapon damage, 10 sec, +15 Energy
      snd = (L >= 10) and 1 or 0,
      leth = t("Lethality"),                               -- +10% builder crit damage a rank
      rs = t("Relentless Strikes"),                        -- 4% per combo point a rank: 25 Energy back
      ruth = t("Ruthlessness"),                            -- 20% a rank: a finisher leaves a combo point
      isnd = t("Improved Slice and Dice"),                 -- +15% duration a rank
      es = t("Efficient Strikes"),                         -- Sinister Strike -3 / -5 Energy
      dws = t("Dual Wield Specialization"),                -- +25% off-hand damage a rank
      vigor = t("Vigor"),                                  -- +5 max Energy a rank
    }
  end,

  -- Damage per second for an input table i: the total, the flat part (grows with neither Attack
  -- Power nor weapon damage), and the parts.
  model = function(i)
    local P = PROFILES.subtlety
    local S, tb = P.assume, i.tbl
    local max, min = math.max, math.min
    local L, A = i.L, i.A
    local mY, dg, g, gl, cs = tb.miss, tb.dodge, tb.glance, tb.gloss, tb.supp
    local d = max(dg - i.exp, 0) / 100
    local my = max(mY - i.hit, 0) / 100                       -- abilities
    local mw = i.dual and max(mY + 19 - i.hit, 0) / 100 or my -- white swings
    local land, landW = 1 - my - d, 1 - mw - d
    local ce = max(i.crit - cs, 0) / 100
    local cw = min(ce, max(1 - mw - d - g, 0))
    local Mw = 1 - mw - d - gl * g + cw
    local ohm = 0.5 * (1 + 0.25 * i.dws)
    -- armor: Serrated Blades ignores 3% of it a rank; bleeds ignore all of it
    local arm = 1 - (1 - i.arm) * (1 - 0.03 * i.sb)
    local H = (1 + S.snd * i.snd) * i.haste
    local rM, rO = H / i.sm, i.dual and H / i.so or 0
    local white = rM * (i.Wm + A / 14) * i.sm * Mw + rO * (i.Wo + A / 14) * i.so * ohm * Mw
    local norm = i.dagger and 1.7 or 2.4
    local nM = i.Wm * i.sm + A / 14 * norm                    -- one normalized main-hand strike
    local lk = 1 + 0.1 * i.leth
    -- builder: Hemorrhage, else Sinister Strike
    local bCost, bHit, bFlat
    if i.hemo > 0 then
      local k = (i.dagger and 1.45 or 1) * (1 + lk * ce) * land
      bHit, bFlat, bCost = nM * k, 0, 35
    else
      local ssB = P.rank(P.SS, L)
      local k = (1 + lk * ce) * land
      bHit, bFlat = (nM + ssB) * k, ssB * k
      bCost = 45 - ({ 0, 3, 5 })[min(i.es, 2) + 1]
    end
    -- Ghostly Strike every 20 sec, and the Garrote it allows (Method's rotation)
    local gsR = (i.gs > 0) and 1 / 20 or 0
    local GSd = gsR * nM * (i.dagger and 1.8 or 1.25) * (1 + ce) * land
    local garB = P.rank(P.GAR, L)
    local gaR = (gsR > 0 and garB > 0) and gsR or 0
    local shR = i.shank * 0.1
    local fixE = gsR * 40 + gaR * (50 - 10 * min(i.dd, 2))
    local cpF = gsR * land + gaR * land * (1 + i.init / 3) + shR * (1 - d) * 0.2 * i.bk * 2
    -- finishers: Slice and Dice at 2 points, Rupture kept up at 5, Death Mark at 5 every 10 sec, Eviscerate the rest
    local r = 0.2 * i.ruth
    local rsBack = 5 * 0.04 * i.rs * 25                       -- Relentless Strikes on a 5-point finisher
    local sCP = S.sndCP
    local sDur = (6 + 3 * sCP) * (1 + 0.15 * i.isnd)
    local s = i.snd / sDur
    local sC = (25 - sCP * 0.04 * i.rs * 25) / max(land, 0.01)
    local need = max(sCP - r, 0)
    local ruR = (L >= 20) and 1 / 16 or 0
    local dmR = i.dm / 10
    -- a finisher that misses or is dodged keeps its combo points but not its Energy: it is cast
    -- again, so a missed finisher costs Energy, not damage
    local evC = (35 - rsBack) / max(land, 0.01)
    local fin5 = (25 - rsBack) / max(land, 0.01)              -- Rupture and Death Mark
    -- Energy a second: 10 (haste speeds it up in Forever, as Assassination), Shank's +15 for 5
    -- every 10 sec, the opening bar over the fight
    local R = 10 * i.haste + shR * 10 + (100 + 5 * i.vigor) / max(i.T, 1)
    -- x builders a second; F 5-point finishers a second take what Slice and Dice leaves.
    -- Energy: x * bCost + fixE + s * sC + F * avgC = R, F = (x * land + cpF - s * need) / (5 - r)
    local avgC, x, F, ru, dm, ev = fin5, 0, 0, 0, 0, 0
    for _ = 1, 8 do
      x = (R - fixE - s * sC - avgC * (cpF - s * need) / (5 - r)) / (bCost + avgC * land / (5 - r))
      x = max(x, 0)
      F = max(x * land + cpF - s * need, 0) / (5 - r)
      ru = min(ruR, F)
      dm = min(dmR, F - ru)
      ev = F - ru - dm
      avgC = (F > 0) and ((ru + dm) * fin5 + ev * evC) / F or fin5
    end
    -- bleeds: no armor, no crit; Hemorrhage's debuff (+15% Rupture and Garrote, 15 sec) by uptime
    local hU = (i.hemo > 0) and min(1, x * land * 15) or 0
    local bleedK = 1 + 0.15 * hU
    -- the last Rupture and Garrote of a fight run past it: about half their length is lost per fight
    local Tf = max(i.T, 1)
    local ruptB = P.rank(P.RUPT, L)
    local ruK = max(0, 1 - 8 / Tf) * (1 + 0.1 * i.sb) * bleedK
    local gaK = max(0, 1 - 9 / Tf) * (1 + 0.04 * i.opp) * bleedK * land
    local RUd = ru * (ruptB + S.ruptAP * A) * ruK
    local GAd = gaR * (garB + S.garAP * A) * gaK
    local evB = P.rank(P.EVIS, L)
    local evK = 1 + ce
    local EVd = ev * (evB + S.evisAP * 5 * A) * evK
    local Bd = x * bHit
    local SHd = shR * 0.5 * (i.Wo * i.so + A / 14 * (i.so < 2 and 1.7 or 2.4)) * ohm * (1 + ce) * (1 - d)
    -- poisons: Instant on the main hand (from 20), Deadly on the off hand (from 30; Instant before)
    local pk = 1 + S.poisonCrit * ce
    local hM = rM * landW + (x + gsR) * land
    local hO = rO * landW + shR * (1 - d)
    local ipD = (L >= 20) and P.rank(P.IP, L) + S.ipAP * A or 0
    local IPd = hM * ipD * 0.2 * pk
    local DPd, dpFlat = 0, 0
    if L >= 30 then
      -- each landed application adds a stack (up to 5) and refreshes them all for 12 sec, so the
      -- stacks only fall off after 12 sec without one; the first 5 / rate sec ramp up
      local ra = hO * 0.3
      local stacks = (ra > 0) and 5 * (1 - math.exp(-12 * ra)) * max(0, 1 - 2.5 / (ra * max(i.T, 1))) or 0
      DPd = stacks * (P.rank(P.DP, L) + S.dpAP * A) / 12 * pk
      dpFlat = stacks * P.rank(P.DP, L) / 12 * pk
    else
      IPd = IPd + hO * ipD * 0.2 * pk
    end
    local phys = (white + Bd + GSd + EVd + SHd) * arm
    local bleed = RUd + GAd
    -- Death Mark: 60% of 6 sec of damage stored (bleeds twice), released up to its cap. The
    -- tooltip says the cap grows with crit too: taken as one crit roll on the release (guess).
    local DMd = 0
    if dm > 0 then
      local stored = S.dmStore * 6 * (phys + IPd + DPd + 2 * bleed)
      local cap = (S.dmCap + S.dmCapAP * A) * (1 + ce)
      DMd = dm * min(stored, cap)
    end
    local T = phys + bleed + IPd + DPd + DMd
    local ipFlat = (ipD > 0) and IPd * P.rank(P.IP, L) / ipD or 0
    local flat = (bFlat * x + evB * evK * ev) * arm + ru * ruptB * ruK
      + gaR * garB * gaK + ipFlat + dpFlat + dm * S.dmCap * (1 + ce)
    return T, flat, { white = white * arm, builder = Bd * arm, gs = GSd * arm, evis = EVd * arm, shank = SHd * arm,
      rupt = RUd, gar = GAd, dm = DMd, ip = IPd, dp = DPd, builders = x, ruptures = ru, marks = dm, evisc = ev,
      hemoUp = hU }
  end,

  weights = function(c, manaW)
    local P = PROFILES.subtlety
    local i = P.input(c)
    local L, tb = i.L, i.tbl
    local function at(k, v)
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j[k] = v
      return (P.model(j))
    end
    local T0, flat, parts = P.model(i)
    local dA = (at("A", i.A + 10) - T0) / 10
    if not (dA > 0) then dA = 1 / 14 end
    local D = math.max(T0 / dA, 50)
    local capY, dg = tb.miss, tb.dodge
    local h0, e0 = math.min(i.hit, capY - 1), math.min(i.exp, dg - 1)
    local hitp = (at("hit", h0 + 1) - at("hit", h0)) / dA
    local expp = (at("exp", e0 + 1) - at("exp", e0)) / dA
    local critp = (at("crit", i.crit + 1) - T0) / dA
    local hasteP = (at("haste", 1.01) - T0) / dA
    local wdps = (at("Wm", i.Wm + 1) - T0) / dA
    local ohdps
    if i.dual then
      ohdps = (at("Wo", i.Wo + 1) - T0) / dA
    elseif L >= 10 then
      -- one weapon: what an off hand would add (white swings, Shank, Deadly Poison), priced on a
      -- dual-wield copy holding a 1.5 sec off hand of 80% the main hand's DPS
      local j = {}
      for a, b in pairs(i) do j[a] = b end
      j.dual, j.so, j.Wo, j.shank = true, 1.5, 0.8 * i.Wm, (L >= 24) and 1 or 0
      local o0 = P.model(j)
      j.Wo = j.Wo + 1
      ohdps = math.max((P.model(j) - o0) / dA, 0)
    else
      ohdps = 0
    end
    -- past the ability cap, dual-wield white swings miss up to 19% more
    local soft = false
    if i.dual then
      local hs = math.min(math.max(i.hit, capY), capY + 18)
      local gain = (at("hit", hs + 1) - at("hit", hs)) / dA
      soft = { extra = 19, factor = (hitp > 0) and math.max(0, gain / hitp) or 0 }
    end
    c.subSoft = soft
    local w = {
      ap = 1, str = 1,                                       -- rogues: 1 Attack Power per Strength
      agi = 1 + critp / 29 + 2 * ARMOR_W,
      wdps = wdps, ohdps = ohdps,
      critp = critp, critr = critp / ratingPer(14, L),
      hitp = hitp, hitr = hitp / ratingPer(10, L),
      expp = expp, expr = expp / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, spi = 0.02,
      int = 0, mp5 = 0, sp = 0, pierce = 0,                  -- Energy, not mana
    }
    return w, D, { soft = soft or nil, flat = (T0 > 0) and flat / T0 or 0, parts = parts, dmg = T0,
      enc = i.ctx, T = i.T, miss = capY, dodge = dg, hemo = i.hemo > 0, dagger = i.dagger }
  end,
  talentHit = function(c) return c.t("Precision") end,
  talentExp = function(c) return c.t("Weapon Expertise") end,
  softHit = function(c)
    if c.subSoft == nil then PROFILES.subtlety.weights(c, 0) end
    return c.subSoft or nil
  end,
  damageParts = function(c)
    local _, _, x = PROFILES.subtlety.weights(c, 0)
    local p = x.parts
    return { { "White swings", p.white, "gold" }, { x.hemo and "Hemorrhage" or "Sinister Strike", p.builder, "orange" },
      { "Rupture", p.rupt, "green" }, { "Garrote", p.gar, "green" }, { "Death Mark", p.dm, "purple" },
      { "Eviscerate", p.evis, "purple" }, { "Ghostly Strike", p.gs, "blue" }, { "Shank", p.shank, "blue" },
      { "Instant Poison", p.ip, "teal" }, { "Deadly Poison", p.dp, "teal" } }, x.dmg,
      "Rupture and Garrote ignore armor and can't crit; Death Mark's release is capped, so past the cap more damage doesn't add to it."
  end,
}

PROFILES.beastmastery = {
  name = "Beast Mastery", class = "HUNTER", tree = 1, unit = "ranged Attack Power",
  weapons = "hunter", icon = "Ability_Hunter_BeastTaming",
  defaultCaps = RangedCaps,
  agiCrit = 53, agiAP = 2, apLabel = "RAP", intCrit = 60,
  -- Model: your damage = your shots + your pet. In Forever the pet gets 10% of your
  -- Attack Power and 100% of your crit chance (not your hit).
  petShare = function(c)
    if c.t("Lone Wolf") > 0 then return 0 end
    -- hunters get their pet at level 10 (Tame Beast quest)
    if c.level < 10 or not (KnowsSpell("Call Pet") or KnowsSpell("Tame Beast")) then return 0 end
    local petMul = (1 + 0.03 * c.t("Unleashed Fury")) * (c.race == "Orc" and 1.05 or 1)
      * (c.t("Bestial Wrath") > 0 and 1.075 or 1) * (1 + 0.012 * c.t("Frenzy"))
    local huntMul = 1 + 0.01 * c.t("Ranged Weapon Specialization")
    return 0.4 * petMul / (0.4 * petMul + 0.6 * huntMul)
  end,
  weights = function(c, manaW)
    local prof = PROFILES.beastmastery
    local s = prof.petShare(c)
    if c.cal and c.cal.pet and s > 0 then s = math.max(0, math.min(0.8, Mix(s, c.cal.pet, c.cal.b))) end
    local Dh = math.max(c.rap + 14 * (c.rdps + c.ammodps), 50)
    -- fraction of total damage per 1 RAP: your shots + 10% of it for the pet
    -- (pet damage base assumed ~0.8x yours)
    local u = ((1 - s) + s * 0.1 / 0.8) / Dh
    local function pct(frac) return 0.01 * frac / u end
    local lr = 1 + 0.03 * c.t("Lightning Reflexes")
    local critMult = (1 - s) * (1 + 0.024 * c.t("Mortal Shots")) + s * (1 + 0.1 * c.t("Frenzy"))
    local critPct = pct(critMult)
    local hitPct = pct((1 - s) * 1.02)
    local rdpsW = 14 * (1 - s) / Dh / u
    local bd = c.t("Bestial Discipline")
    return {
      rap = 1, ap = 1,
      agi = 2 * lr + critPct / 53 * lr + 2 * ARMOR_W,
      str = 0.02,
      int = 15 * manaW + 0.2 * c.t("Careful Aim"),
      critp = critPct, critr = critPct / ratingPer(14, c.level),
      hitp = hitPct, hitr = hitPct / ratingPer(10, c.level),
      haster = pct((1 - s) * 0.6) / ratingPer(10, c.level),
      rangeddps = rdpsW, ammodps = rdpsW,
      mp5 = manaW * 36, spi = 0.175 * 20 * manaW + 0.05 + 5 * manaW * bd,
      sta = 0.15, armor = ARMOR_W,
      wdps = 0, ohdps = 0, sp = 0, pierce = 0, expp = 0, expr = 0,
    }, 1 / u
  end,
  intAP = function(c) return 0.2 * c.t("Careful Aim") end,
  intAPName = "Careful Aim",
  talentHit = function(c) return c.t("Surefooted") end,
}

-- Survival Hunter. Forever made Survival a melee spec (Predator's Edge, Strider Kick, Expose
-- Prey, Lacerating Strikes) that still owns every Hunter shot, so its damage comes from two
-- weapons and two attack powers at once:
--   your shots      scale with ranged AP (2 per Agility) and the ranged weapon;
--   your melee      scales with melee AP (1 per Agility, 1 per Strength) and the main hand
--                   (off-hand white swings too when you dual wield);
--   pet, hawks      scale with your ranged AP (pet: 10% of the higher AP; hawks: 80% of RAP);
--   fire traps      scale with 13% of the higher of the two attack powers.
-- How much of your damage is melee is the one number everything turns on. It is read off your
-- talents (how much of the melee kit you took, and whether you play it in melee: dual wield or
-- Summon Hawk), and blended with what the damage meter measured once there is enough of it.
-- Score unit: one point of "+Attack Power" on an item, which in Forever raises melee AND ranged
-- attack power, so ap = 1 and D is your damage in those units. Mana is priced over how long one
-- mana bar lasts in the encounter: a measured 180 s raid boss gives mp5 = 36 x manaW exactly.
-- Checked against MythicSim's Survival (weave) weights (26 Nov 2026, engine a667dce) and
-- SixtySim's weave and melee breakdowns (engine 5a8f45e). Derivation: docs/profile-drafts/survival.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.survival = {
  name = "Survival", class = "HUNTER", tree = 3, unit = "Attack Power",
  -- "dual": a main hand and an off hand are both scored, the two-hander vs one-hand + off-hand
  -- layout comparison runs, and the ranged slot is scored through w.rangeddps.
  weapons = "dual", icon = "Ability_Hunter_SwiftStrike",
  -- The caps are the encounter's: a raid boss 8% hit / 6.5% dodge, a dungeon pull at 60 less,
  -- a mob your level 5% / 5% (and every encounter below 60).
  defaultCaps = function(level)
    local P = PROFILES.survival
    local hit, dodge = P.caps(level, P.ctxFor(level, CalHook.For("survival")))
    return { hit = hit, exp = dodge }
  end,
  agiCrit = 53, agiAP = 1, apLabel = "melee AP",
  agiRAP = 2, intAPLabel = "melee and ranged AP",   -- shown next to Agility / Careful Aim's Intellect
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec          G     time out of combat before the next fight, sec
  --   gapW  how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   hit   the target's miss chance (your hit cap)     dodge  its dodge (your expertise cap)
  -- raid:    a level 63 boss, 2.5 min (the sims run 1-3 min), started full. hit/dodge sourced
  --          (MythicSim, SixtySim). dungeon: a 5-man pull of level 61-62 mobs, 40 sec (guess,
  --          as Frost's). solo: one mob your level, 25 sec, then 20 sec drinking or walking
  --          (guess); 5% / 5% sourced (the leveling caps every melee profile uses).
  enc = {
    raid    = { T = 150, G = 0,  gapW = 0,   hit = 8, dodge = 6.5 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, hit = 6, dodge = 5.5 },
    solo    = { T = 25,  G = 20, gapW = 1,   hit = 5, dodge = 5 },
  },
  -- Which encounter the weights are for: the gear context when solo, dungeon and raid are kept
  -- apart (/gm contexts on), else raid at 60 and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  caps = function(level, ctx)
    local P = PROFILES.survival
    local d = ((level or 0) >= 60 and P.enc[ctx]) or P.enc.solo   -- below 60 mobs are about your level
    return d.hit, d.dodge
  end,
  encounter = function(c)
    local P, cal = PROFILES.survival, c.cal
    local ctx = P.ctxFor(c.level, cal)
    local d = P.enc[ctx] or P.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.hit, e.dodge = P.caps(c.level, ctx)
    return e
  end,

  -- The model's assumptions, in one place. Each is derived in docs/profile-drafts/survival.md.
  S = {
    meleeBase   = 0.12,   -- share of your own damage that is melee with no melee talents (Raptor Strike while the pet tanks)
    weaveMelee  = 0.24,   -- added by the full melee kit played as a weave (two-hander, shooting between): 0.36 in all
    fullMelee   = 0.78,   -- added by the full melee kit played in melee (dual wield or Summon Hawk): 0.90 in all
    mixW = 0.56, mixA = 0.24, mixS = 0.20,   -- of your shots: weapon-based (Auto, Multi, Aimed) / Arcane Shot / Serpent Sting
    arcFlat  = 2170,      -- Arcane Shot: 217 + 10% RAP, so its base is 2170 RAP-equivalents (rank 8)
    serpFlat = 3700,      -- Serpent Sting: 555 + 15% RAP over 15 sec (rank 9)
    trapFlat = 5308,      -- Immolation Trap: 690 + 13% of the higher AP (rank 5)
    spec2h = 0.62, specDW = 0.40,   -- share of melee damage from specials (Raptor, Mongoose, Strider, Lacerating)
    normOfSpec   = 0.55,  -- of the specials, the normalized ones (Strider Kick, Mongoose Bite, its bleed)
    raptorOfSpec = 0.45,  -- of the specials, Raptor Strike, which gets Predator's Edge twice (2.69x crits at 5/5)
    ohWhite   = 0.26,     -- off-hand white share of melee damage per unit of off-hand multiplier (0.195 at 5/5 PE)
    autoHaste = 0.35,     -- share of your shots that haste speeds up (Auto Shot, net of the weave's walking)
    hawk      = 0.106,    -- two hawks' share of damage before Unleashed Fury (SixtySim melee: 12.2% at 5/5)
    hawkFlat  = 700,      -- a hawk swing's flat part, in owner-RAP equivalents (wowsims/forever hawk.go fit)
    trap      = 0.025,    -- Immolation Trap's share in the weave (SixtySim: 2.4% fire)
    misc      = 0.03,     -- sappers, weapon-enchant and item procs at 60 (0.01 while leveling)
    petBase   = 0.38,     -- pet's share with no melee talents (BM's model uses 0.4 for a ranged hunter)
    petOfHunter = 0.8,    -- the pet's base relative to yours (same as PROFILES.beastmastery)
    manaRate  = 0.6,      -- mana a second in combat per level (36 at 60: Arcane Shot alone is ~30; guess)
    spiRegen  = 0.1,      -- mana a second per Spirit out of casting (Classic hunter rate)
  },
  -- damage-meter source names (as Cal stores them) for the measured melee/ranged split
  MELEE_SRC = { ["Melee (white hits)"] = true, ["Raptor Strike"] = true, ["Mongoose Bite"] = true,
    ["Strider Kick"] = true, ["Lacerating Strikes"] = true, ["Wing Clip"] = true, ["Counterattack"] = true,
    ["Windfury Attack"] = true, ["Windfury Totem"] = true },
  RANGED_SRC = { ["Auto Shot"] = true, ["Shoot"] = true, ["Arcane Shot"] = true, ["Serpent Sting"] = true,
    ["Multi-Shot"] = true, ["Aimed Shot"] = true, ["Sniper Shot"] = true, ["Volley"] = true },
  TRAP_SRC = { ["Immolation Trap"] = true, ["Explosive Trap"] = true },

  -- Where the damage comes from, and how much each attack power moves it.
  -- measured = true blends in the damage meter (c.cal); false gives the pure model.
  parts = function(c, measured)
    local prof = PROFILES.survival
    local S = prof.S
    local L = c.level
    local f = (math.max(L, 1) / 60) ^ 1.5          -- ability base damage climbs with rank (fits Arcane / Serpent ranks)
    local PE, SK, EP = c.t("Predator's Edge"), c.t("Strider Kick"), c.t("Expose Prey")
    local UF = c.t("Unleashed Fury")
    -- how much of the melee kit is talented: 0 with none, 1 with Predator's Edge 5/5,
    -- Strider Kick and Expose Prey 2/2 (every 60 build takes all three)
    local weave = math.min(1, (PE + 5 * SK + 2.5 * EP) / 15)
    local inMelee = c.dualWield or c.t("Summon Hawk") > 0
    local mf = S.meleeBase + (inMelee and S.fullMelee or S.weaveMelee) * weave
    local mfModel = mf
    -- pet: none with Lone Wolf or before the level 10 Tame Beast quest
    local s = 0
    if c.t("Lone Wolf") == 0 and L >= 10 and (KnowsSpell("Call Pet") or KnowsSpell("Tame Beast")) then
      local petMul = (1 + 0.03 * UF) * (c.race == "Orc" and 1.05 or 1)
        * (c.t("Bestial Wrath") > 0 and 1.075 or 1) * (1 + 0.012 * c.t("Frenzy"))
      s = S.petBase * petMul / (S.petBase * petMul + (1 - S.petBase) * (1 + 0.4 * weave))
    end
    local h = c.t("Summon Hawk") > 0 and S.hawk * (1 + 0.03 * UF) or 0
    -- Immolation Trap from level 16; Clever Traps +15% a rank, Survivalist's Discipline 20% shorter cooldown a rank
    local t = 0
    if L >= 16 then
      t = S.trap * (1 + 0.15 * c.t("Clever Traps")) * (1 + 0.5 * c.t("Survivalist's Discipline")) * (0.4 + 0.6 * weave)
    end
    local misc = (L >= 60) and S.misc or 0.01
    local mfMeas
    local cal = measured and c.cal
    if cal then
      local b = cal.b or 0
      if cal.srcShare then
        local mel, rng, hwk, trp = 0, 0, 0, 0
        for name, share in pairs(cal.srcShare) do
          if type(share) == "number" and type(name) == "string" then
            if prof.MELEE_SRC[name] then mel = mel + share
            elseif prof.RANGED_SRC[name] then rng = rng + share
            elseif prof.TRAP_SRC[name] then trp = trp + share
            elseif name:find("Hawk") then hwk = hwk + share end
          end
        end
        if mel + rng > 0.05 then
          mfMeas = mel / (mel + rng)
          mf = math.max(0.03, math.min(0.97, Mix(mf, mfMeas, b)))
        end
        if h > 0 or hwk > 0.005 then h = math.max(0, math.min(0.4, Mix(h, hwk, b))) end
        if trp > 0.005 then t = math.max(0, math.min(0.3, Mix(t, trp, b))) end
      end
      if cal.pet and s > 0 then s = math.max(0, math.min(0.8, Mix(s, cal.pet, b))) end
    end
    local own = math.max(0.3, 1 - s - h - t - misc)
    local m, r = own * mf, own * (1 - mf)

    -- specials' share of melee: fewer white swings with a two-hander and Raptor replacing one
    local y = (c.dualWield and S.specDW or S.spec2h) * (0.5 + 0.5 * weave)
    -- off hand: 50% damage, +10% a rank of Predator's Edge (75% at 5/5)
    local ohMul = 0.5 * (1 + 0.1 * PE)
    local ohF = c.dualWield and S.ohWhite * ohMul or 0

    -- elasticities: the fraction of each part one point of its attack power adds
    local Dauto = math.max(c.rap + 14 * ((c.rdps or 0) + (c.ammodps or 0)), 50)
    local eR = S.mixW / Dauto + S.mixA / math.max(S.arcFlat * f + c.rap, 50)
      + S.mixS / math.max(S.serpFlat * f + c.rap, 50)
    local flatM = 100 * f                            -- Raptor's 70 and Mongoose's 57, as AP
    local baseMH = math.max(c.ap + 14 * (c.wdps or 0) + flatM, 50)
    local baseOH = math.max(c.ap + 14 * (c.ohdps or 0) + flatM, 50)
    local eM = (1 - ohF) / baseMH + ohF / baseOH
    local eH = 1 / math.max(c.rap + S.hawkFlat * f, 50)
    local rapHigh = c.rap >= c.ap                    -- the pet and the traps follow the higher one
    local eT = 1 / (S.trapFlat * f + math.max(c.ap, c.rap, 1))
    local ePet = 0.1 / (S.petOfHunter * (rapHigh and Dauto or baseMH))
    local side = t * eT + s * ePet
    local fR = r * eR + h * eH + (rapHigh and side or 0)
    local fM = m * eM + (rapHigh and 0 or side)
    local hitDep = r + m + h + 0.08 * s              -- pets take 8% of your hit, hawks all of it
    return { m = m, r = r, s = s, h = h, t = t, misc = misc, own = own, mf = mf, mfModel = mfModel, mfMeas = mfMeas,
      weave = weave, y = y, ohMul = ohMul, ohF = ohF, Dauto = Dauto, baseMH = baseMH, baseOH = baseOH,
      fR = fR, fM = fM, fAP = math.max(fR + fM, 1e-6), hitDep = hitDep,
      whiteHit = m * (1 - y) / math.max(hitDep, 0.01) }
  end,

  -- the pet's share as the model sees it (the Combat tab and the calibration note compare it)
  petShare = function(c) return PROFILES.survival.parts(c, false).s end,
  -- dual wield: white swings miss 19% more than specials, so hit keeps paying for them
  softHit = function(c)
    if not c.dualWield then return nil end
    return { extra = 19, factor = PROFILES.survival.parts(c, true).whiteHit }
  end,

  weights = function(c, manaW)
    local prof = PROFILES.survival
    local S = prof.S
    local e = prof.encounter(c)
    local x = prof.parts(c, true)
    local L = c.level
    local D = 1 / x.fAP
    local p = D / 100
    local m, r, s, h, y = x.m, x.r, x.s, x.h, x.y
    -- crit: each part with its own crit bonus. Shots: Mortal Shots +6% a rank (Auto Shot and
    -- Serpent Sting included). Specials: Predator's Edge +6% a rank, twice on Raptor Strike
    -- (2.69x at 5/5), and Savage Strikes +2% crit a rank on them. White swings and the pet: 2x.
    -- Hawks take half your crit.
    local pe = 1 + 0.06 * c.t("Predator's Edge")
    local bS = S.raptorOfSpec * pe * pe + (1 - S.raptorOfSpec) * pe
    local bR = 1 + 0.06 * c.t("Mortal Shots")
    local cr = c.crit or 5
    local critFrac = r * CritMul(bR, cr)
      + m * (y * CritMul(bS, cr + 2 * c.t("Savage Strikes")) + (1 - y) * CritMul(1, cr))
      + s * CritMul(1, cr) + h * 0.5 * CritMul(1, cr / 2)
    local critPct = p * critFrac
    -- hit: everything you roll (shots, swings, specials, hawks; the pet only 8%) below the cap
    local hitMul = 1 / (1 - math.max(e.hit - (c.hitNow or 0), 0) / 100)
    local hitPct = p * x.hitDep * hitMul
    -- expertise: melee only (shots are not dodged), hawks inherit yours
    local expPct = p * (m + h) / (1 - e.dodge / 100)
    -- haste: Auto Shot (part of it lost to the weave's walking) and white swings
    local hastePct = p * (r * S.autoHaste + m * (1 - y))

    -- Mana, priced over how long one mana bar lasts in this encounter instead of a fixed 3 min.
    -- Raid: one fight of T seconds, started full. Solo/dungeon: n fights per bar (bar / what a
    -- fight costs), each followed by gapW x G seconds of downtime that refills it. Intellect is
    -- 15 mana per bar; mp5 runs the whole horizon; Spirit runs out of combat and, with
    -- Bestial Discipline, while fighting. Resourcefulness (melee abilities and traps 30% cheaper
    -- a rank) stretches the bar over more fights.
    local pool = 25 * L + 0.75 * L * L               -- a hunter's bar by level, when the game won't say
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local rate = S.manaRate * L * (1 - 0.15 * c.t("Resourcefulness"))
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local fightRegen = math.min(1, 0.28 * c.t("Bestial Discipline"))

    local lr = 1 + 0.03 * c.t("Lightning Reflexes")  -- 15% Agility at 5/5
    -- weapons: main hand feeds white swings and Raptor (14 AP a DPS) and the normalized
    -- specials (a little more, slow weapon vs 3.3 / 2.4 normalized speed); off hand only its
    -- white swings, priced even while you hold a two-hander so the layout comparison works
    local mhNorm = 1 + 0.15 * S.normOfSpec * y
    local wdpsW = m * (1 - x.ohF) * 14 * mhNorm / x.baseMH / x.fAP
    local ohW = m * S.ohWhite * x.ohMul * 14 / (c.dualWield and x.baseOH or x.baseMH) / x.fAP
    local rdpsW = r * S.mixW * 14 / x.Dauto / x.fAP
    local w = {
      ap = 1,                                         -- items' Attack Power feeds both
      rap = x.fR / x.fAP,
      str = x.fM / x.fAP,                             -- 1 Strength = 1 melee AP
      agi = lr * ((x.fM + 2 * x.fR) / x.fAP + critPct / ratingPer(53, L)) + 2 * ARMOR_W,
      int = 15 * manaW + 0.2 * c.t("Careful Aim"),   -- Careful Aim: Intellect to melee and ranged AP
      spi = manaW * S.spiRegen * n * (fightRegen * e.T + e.gapW * e.G) + 0.05,
      mp5 = manaW * H / 5,
      sta = 0.15 + 0.05 * x.mf, armor = ARMOR_W * (1 + x.mf),  -- melee takes hits
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      expp = expPct, expr = expPct / ratingPer(10, L),
      haster = hastePct / ratingPer(10, L),
      wdps = wdpsW, ohdps = ohW, rangeddps = rdpsW, ammodps = rdpsW,
      sp = 0, pierce = 0,
    }
    -- third value: the split, for the Character tab and tests. Deliberately no `model` key:
    -- Weights() reads x.model as the Enhancement spell share and would print a wrong note.
    return w, D, { melee = m, ranged = r, pet = s, hawks = h, traps = x.t, misc = x.misc,
      meleeModel = x.mfModel, meleeMeasured = x.mfMeas,
      enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H }
  end,

  intAP = function(c) return 0.2 * c.t("Careful Aim") end,
  intAPName = "Careful Aim",
  -- Describe() shows 2 x strMul AP per Strength for an "Attack Power" profile; a hunter gets 1
  strMul = function() return 0.5 end,
  talentHit = function(c) return c.t("Surefooted") end,   -- 1% hit a rank, 3% at 3/3
}

-- Holy Paladin (healer). Same scale as PROFILES.healing: weights in healing-power units, then
-- 10 score = 1% more healing. Four heals, each with its own base, coefficient and share of
-- your healing, so one point of healing power adds  sum_i share_i / (B_i + healing power)
-- of your healing, with B_i = (base_i + Oath bonus on the Oath target) / coef_i. D is 1 over
-- that sum. Mana is priced over how long one full bar has to last in the encounter (the
-- horizon): a measured 180 s raid boss gives mp5 = 36 x manaW exactly. Checked against
-- SixtySim (Holy, 1/2/3 min, 28 Nov 2026) and MythicSim. Derivation: docs/profile-drafts/holypaladin.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.holypaladin = {
  name = "Holy Paladin", class = "PALADIN", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Holy_HolyBolt",
  pctLabel = "healing", healing = true,
  defaultCaps = function() return { hit = 0, exp = 0 } end,
  -- 2 = Holy: every paladin heal is Holy, so GetChar reads the Holy crit (Conviction included)
  spSchool = 2, intCrit = 54,
  -- TabCharacter shows this instead of its Healing Wave sentence
  healNote = "Holy Light takes 71% of your healing power, Flash of Light and Holy Shock 43%, Light's Vigil 14% on each of the five it heals. Oath of Light's flat bonus on your tank adds to the spells' own base, so the more of your healing lands on the Oath target, the less each point of healing power adds in %.",

  -- { level learned, average base heal, share of healing power, base mana cost }, highest
  -- trainer rank at your level. Holy Light rank 9 (60, 1495-1665, 660 mana) is a book, so the
  -- trainer's rank 8 is used, as SixtySim does. Light's Vigil: heal per party member (5 of them).
  RANKS = {
    HL  = { {1,43,0.714,35}, {6,83,0.714,60}, {14,155,0.714,110}, {22,287,0.714,190}, {30,452,0.714,275},
            {38,646,0.714,365}, {46,899,0.714,465}, {54,1217,0.714,580} },
    FoL = { {20,46,0.429,35}, {26,66,0.429,50}, {34,101,0.429,70}, {42,151,0.429,90}, {50,223,0.429,115},
            {58,303,0.429,140} },
    HS  = { {30,114,0.429,160}, {40,156,0.429,225}, {48,230,0.429,275}, {56,320,0.429,325} },
    LV  = { {40,324,0.143,730}, {50,514,0.143,1000}, {60,704,0.143,1340} },
  },
  -- the game meter's heal names -> the parts above; anything else (Lay on Hands, Seal of Light,
  -- potions) counts only through the measured share of these four
  NAMES = { ["Holy Light"] = "HL", ["Flash of Light"] = "FoL", ["Holy Shock"] = "HS",
    ["Light's Vigil"] = "LV", ["Light's Vigil Heal"] = "LV" },

  -- Assumptions: judgment calls, each explained in holypaladin.md section 6.
  K = {
    -- share of your healing from each spell before talents, per encounter. Guides make Flash of
    -- Light the main heal; the sims (SixtySim, MythicSim) cast Holy Light almost only. This is
    -- between them; the Combat tab's measured mix replaces it.
    mix = {
      raid    = { HL = 0.45, FoL = 0.38, HS = 0.07, LV = 0.10 },
      dungeon = { HL = 0.38, FoL = 0.37, HS = 0.08, LV = 0.17 },
      party   = { HL = 0.38, FoL = 0.37, HS = 0.08, LV = 0.17 },
      solo    = { HL = 0.45, FoL = 0.45, HS = 0.10, LV = 0 },
    },
    oath    = { HL = 0.70, FoL = 0.50, HS = 0.10, LV = 0 },     -- share of each spell's healing on the Oath target
    oathPer = { HL = 6.67, FoL = 1.92, HS = 3.83, LV = 0 },     -- Oath bonus per level (400 / 115 / 230 at 60, client rows)
    critEff = { HL = 0.55, FoL = 0.70, HS = 0.65, LV = 0.45 },  -- share of a crit's extra that isn't overhealing
    castT   = { HL = 2.5, FoL = 1.5, HS = 1.5, LV = 1.5 },      -- seconds per cast (the Vigil's Holy Shock is in HS)
    lvTargets = 5,
    haste = 0.5,     -- haste as a share of throughput when mana is no limit (SixtySim: 0.62 at 1 min, 0.22 at 2-3)
    spi = 0.125,     -- mana per second per Spirit (6.25 + Spirit/8: measured on a Forever shaman, SixtySim's paladin rule)
    ioWaste = 0.25,  -- share of Infusion of Light procs lost to one already up (measured uptime replaces it)
    cannibal = { solo = 0.5, party = 0.3, dungeon = 0.2, raid = 0 },  -- Undead: Cannibalize uses per full bar
    -- Encounter patterns, for how long one full bar has to last. Measured fight length and gap
    -- blend in by cal.b; pulls, out5 and duty are never measured.
    --   fight: sec in combat per fight   gap: sec out of combat between fights
    --   pulls: fights one bar covers     out5: share of combat past the five-second rule
    --   duty: share of combat time spent casting heals
    enc = {
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, duty = 0.85 },  -- one boss, bar full at the pull
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.15, duty = 0.70 },  -- pull, short reset, pull; drink every ~3
      party   = { fight = 25,  gap = 15, pulls = 3, out5 = 0.25, duty = 0.55 },  -- group quests (needs the party context)
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.40, duty = 0.40 },  -- questing: mostly melee, heal yourself
    },
    gapChain = 20,   -- gaps up to this long (sec) are a reset: pulls chain fully
    gapRest = 60,    -- gaps this long or longer are a drink after every fight (pulls = 1)
    lag = 3,         -- seconds of each gap still inside the five-second rule
  },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it (as PROFILES.frost).
  -- With the split off every fight is filed under "solo", so cal.ctx says nothing then. The
  -- party row takes effect once a party context records fights.
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,

  -- The encounter and how long one full bar has to last (the horizon).
  horizon = function(c)
    local K = PROFILES.holypaladin.K
    local cal = c.cal
    local ctx = PROFILES.holypaladin.ctxFor(c.level, cal)
    if not K.enc[ctx] then ctx = "solo" end
    local E0 = K.enc[ctx]
    local b = (cal and cal.b) or 0
    local F, G = E0.fight, E0.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E0.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then G = Mix(E0.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight, so it only has to last one
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E0.pulls - 1) * chain
    local H = pulls * F + (pulls - 1) * G
    return H, { ctx = ctx, fight = F, gap = G, pulls = pulls, out5 = E0.out5, duty = E0.duty,
      measured = (cal and (cal.fightLen or 0) > 0) and true or false }
  end,

  -- Mana spent over the horizon: one full bar plus what you regenerate. Secret-safe reads of
  -- the live bar and regen rates, with by-level fallbacks (guesses) when the game won't say.
  budget = function(c, E)
    local K, L = PROFILES.holypaladin.K, c.level or 60
    local pool = 20 * L + 2.2 * L * L                  -- ~9100 at 60, ~2600 at 30
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * c.gearDelta.int) end
    local base, cast = 0.6 * L, 0.35 * L               -- mana per sec out of / while casting (guess)
    if GetManaRegen then
      local ok, b2, c2 = pcall(GetManaRegen)
      if ok and not (issecretvalue and (issecretvalue(b2) or issecretvalue(c2)))
        and type(b2) == "number" and type(c2) == "number" and b2 > 0 then base, cast = b2, c2 end
    end
    local regen = E.pulls * E.fight * (E.out5 * base + (1 - E.out5) * cast)
      + (E.pulls - 1) * math.max(E.gap - K.lag, 0) * base
    return pool + regen
  end,

  -- The healing base D, the spells' own part of it, the shares, and per-spell cast rates
  -- (casts per second of fight) and mana shares, for the crit and mana terms.
  parts = function(c, E)
    local P = PROFILES.holypaladin
    local K, L = P.K, c.level or 60
    local hp = math.max(c.heal or 0, 0)
    local mix = K.mix[E.ctx] or K.mix.solo
    -- Light's Vigil is set off by a Holy Shock, so it needs both talents
    local has = { HL = true, FoL = L >= 20, HS = c.t("Holy Shock") > 0, LV = c.t("Light's Vigil") > 0 and c.t("Holy Shock") > 0 }
    local light = 1 + 0.04 * c.t("Healing Light")      -- 4% a rank: Holy Light, Flash of Light, Holy Shock
    local oathOn = c.t("Oath of Light") > 0
    local raw, sp = {}, {}
    for name, list in pairs(P.RANKS) do
      local r
      for _, x in ipairs(list) do if L >= x[1] then r = x end end
      -- a spell the default mix leaves out (Light's Vigil solo) still takes its measured share
      if r and has[name] then
        local oath = oathOn and K.oathPer[name] * L * K.oath[name] or 0
        local B = (r[2] + oath) / r[3]
        raw[name] = (mix[name] or 0) * ((name == "LV") and 1 or light)
        sp[name] = { B = B, cost = r[4], heal = ((name == "LV") and K.lvTargets or light) * r[3] * (B + hp) }
      end
    end
    -- what you actually cast, once there is enough of it (effective healing per spell)
    local cal = c.cal
    local meas = cal and cal.healShare
    if meas then
      local m, seen = {}, 0
      for nm, v in pairs(meas) do
        local k = P.NAMES[nm]
        if k and raw[k] and type(v) == "number" then m[k] = (m[k] or 0) + v; seen = seen + v end
      end
      if seen >= 0.3 then
        local tot = 0
        for _, v in pairs(raw) do tot = tot + v end
        for k, v in pairs(raw) do raw[k] = Mix(tot > 0 and v / tot or 0, (m[k] or 0) / seen, cal.b or 0) end
      end
    end
    local tot = 0
    for _, v in pairs(raw) do tot = tot + v end
    local s, inv = {}, 0
    for k, v in pairs(raw) do
      if v > 0 and tot > 0 then s[k] = v / tot; inv = inv + s[k] / (sp[k].B + hp) end
    end
    local D = (inv > 0) and math.max(1 / inv, 20) or math.max(hp + 100, 20)
    -- casts follow from healing share / heal size; time and mana follow from casts
    local cn, tT, mT = {}, 0, 0
    for k, v in pairs(s) do
      cn[k] = v / sp[k].heal
      tT = tT + cn[k] * K.castT[k]
      mT = mT + cn[k] * sp[k].cost
    end
    local cps, ms = {}, {}
    for k in pairs(s) do
      cps[k] = (tT > 0) and E.duty * cn[k] / tT or 0
      ms[k] = (mT > 0) and cn[k] * sp[k].cost / mT or 0
    end
    return D, math.max(D - hp, 0), s, cps, ms
  end,

  healParts = function(c)
    local P = PROFILES.holypaladin
    local _, E = P.horizon(c)
    local D, own = P.parts(c, E)
    return D, own
  end,

  weights = function(c, manaW)
    local P = PROFILES.holypaladin
    local K, L = P.K, c.level or 60
    local H, E = P.horizon(c)
    local D, _, s, cps, ms = P.parts(c, E)
    local p = D / 100
    local scales = (c.cal and c.cal.healScales) or 1
    local cr = math.max(c.crit or 0, 0)

    -- Crit chance per spell: the sheet's Holy crit; Boundless Light +15% a rank on Holy Shock
    -- heals that don't land on your Oath target.
    local crit = {}
    for k in pairs(s) do
      local x = cr
      if k == "HS" then x = x + 15 * c.t("Boundless Light") * (1 - K.oath.HS) end
      crit[k] = math.min(x, 100)
    end
    -- Holy Power: the crit heal grows 10% a rank, 150% -> 225% at 5/5 (both sims and the
    -- client aura type; the "bonus x 1.5 = 175%" reading is open, holypaladin.md section 8)
    local bonus = 1.5 * (1 + 0.1 * c.t("Holy Power")) - 1
    local direct = 0
    for k, v in pairs(s) do
      if crit[k] < 100 then direct = direct + v * CritMul(bonus, crit[k]) * K.critEff[k] end
    end
    direct = p * direct

    -- Mana efficiency. Illumination: a crit Holy Light, Flash of Light or Holy Shock returns
    -- 50% of its base cost (20% chance a rank); the Vigil's heal has no cost to refund (MythicSim).
    -- Benediction: -2% a rank on instants (Holy Shock). Cheaper heals make every mana point heal more.
    local illum = c.t("Illumination") / 5
    local elig, refund = 0, 0
    for _, k in ipairs({ "HL", "FoL", "HS" }) do
      if ms[k] then
        elig = elig + ms[k]
        refund = refund + 0.5 * illum * ms[k] * crit[k] / 100
      end
    end
    local cost = 1 - refund - 0.02 * c.t("Benediction") * (ms.HS or 0)
    local mana = manaW / math.max(cost, 0.5)
    local M = P.budget(c, E)
    -- +1% crit returns 0.5% x Illumination of all the heal mana spent over the horizon
    local illumCrit = 0.005 * illum * elig * M * mana

    -- Haste: more heals per second, worth less the more mana limits you
    local hasteEff = K.haste * (1 - 0.5 * math.min(manaW / 0.03, 1))
    -- Infusion of Light: Flash of Light and Holy Shock crits take 0.5 sec a rank off the next
    -- Holy Light. +1% crit frees 0.01 x (their casts per sec) x 0.5 x rank of casting time.
    local io = (s.HL and 1 or 0) * c.t("Infusion of Light")
    local ioUse = 1 - Uptime(c, "Infusion of Light", K.ioWaste)
    local iolCrit = p * ((cps.FoL or 0) + (cps.HS or 0)) * 0.5 * io * ioUse * hasteEff

    local critPct = direct + illumCrit + iolCrit

    -- What each stat adds to one full bar over the horizon H:
    --   Intellect: 15 mana (the pool); Divine Intellect +2% a rank; Undead Cannibalize refills
    --     35% of the bar per use. Plus crit at the class rate (CRIT_PER.PALADIN, as GetChar).
    --   mp5: H / 5 mana.   Spirit: 0.125 mana/s, in combat past the five-second rule, Reverence
    --     keeps 15% a rank of it while casting, and in the gaps after the rule runs out.
    local rev = 0.15 * c.t("Reverence")
    local spiMana = K.spi * (E.pulls * E.fight * (E.out5 + (1 - E.out5) * rev)
      + (E.pulls - 1) * math.max(E.gap - K.lag, 0))
    local cann = (c.race == "Scourge" or c.race == "Undead") and (K.cannibal[E.ctx] or 0) or 0
    local intMul = 1 + 0.02 * c.t("Divine Intellect")

    local w = {
      heal = scales,
      -- spell damage alone doesn't heal ("+X Spell Power" lines also carry heal, which counts)
      sp = 0, sp_Holy = 0, sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0,
      int = intMul * (15 * mana * (1 + 0.35 * cann) + critPct / ratingPer(CRIT_PER.PALADIN.int, L)),
      spi = spiMana * mana + 0.05,      -- 0.05: shorter drinking once the bar is empty (every healer)
      mp5 = mana * H / 5,
      critp = critPct, critr = critPct / ratingPer(14, L),
      haster = p * hasteEff / ratingPer(10, L),
      sta = 0.3, armor = ARMOR_W * 0.5,
      str = 0, agi = 0, ap = 0, wdps = 0, wanddps = 0,
      hitp = 0, hitr = 0, expp = 0, expr = 0, pierce = 0,
    }
    -- same scale as PROFILES.healing: 10 score = 1% more healing
    for k, v in pairs(w) do w[k] = v / D * 1000 end
    -- third value: diagnostics only (Weights reads x.model / x.spell, which stay nil)
    return w, 1000, { horizon = H, enc = E, shares = s, casts = cps, manaShares = ms, D = D,
      budget = M, cost = cost, critBonus = bonus,
      crit = { direct = direct, illumination = illumCrit, infusion = iolCrit } }
  end,
}

-- Retribution Paladin. Two branches, because points can't tell them apart (12/8/31 takes Seal of
-- Command and Unsealed Wrath both):
--   command:    a slow two-hander with Seal of Command (ForeverDB's sim: white 48%, Seal of Command
--               29%, Holy Strike 18% at 60). Nearly all damage grows with weapon damage and AP.
--   righteous:  Seal of Righteousness, alone or twisted with Seal of Fury through Unsealed Wrath, on a
--               fast weapon, and the spell-power Shockadin (SixtySim's 12/8/31 setup). Half or more of
--               the damage grows with spell damage.
-- The branch is the Combat tab's measured seal damage once there is enough, else no Seal of Command
-- talent / a fast main hand (under 2.4 sec) / Holy Shock taken.
-- Unit: Attack Power. Your score = your damage, with each part's own base: weapon parts grow with
-- AP + 14 x weapon DPS, Holy spell parts with their base / spell-damage coefficient + spell damage.
-- Mana is priced over how long one mana bar lasts (as PROFILES.holypaladin): a measured 180 s raid
-- fight gives mp5 = 36 x manaW exactly. Derivation and source tables: docs/profile-drafts/retribution.md.
-- Its tables and helpers hang off the profile itself (no new top-level local).
PROFILES.retribution = {
  name = "Retribution Paladin", class = "PALADIN", tree = 3, unit = "Attack Power",
  weapons = "2h", icon = "Spell_Holy_AuraOfLight",
  agiCrit = 19.77, intCrit = 54, spSchool = 2,   -- school 2 = Holy for GetSpellBonusDamage
  -- The hit cap is the encounter's melee miss chance (8% on a raid boss); expertise its dodge.
  defaultCaps = function(level)
    local P = PROFILES.retribution
    local e = P.rowFor(level, P.ctxFor(level, CalHook.For("retribution")))
    return { hit = e.miss, exp = e.dodge }
  end,
  -- past the melee cap, hit still lands Consecration and Exorcism up to the spell miss chance
  softHit = function(c)
    local _, _, x = PROFILES.retribution.weights(c, 0)
    if not x or x.soft <= 0 then return nil end
    return { extra = x.spellMiss - x.miss, factor = x.soft }
  end,

  -- What each kind of encounter looks like until the Combat tab has measured your own.
  --   fight/gap/pulls/out5: as PROFILES.holypaladin (sec in combat, sec between fights, fights one
  --     bar covers, share of combat past the five-second rule)
  --   miss/dodge/spellMiss: % before hit/expertise (raid: a level 63 boss, from behind; sourced)
  --   chain: fights Vengeance's 30 sec stacks carry through (gaps shorter than 30 sec; guess)
  enc = {
    raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.10, miss = 8, dodge = 6.5, spellMiss = 17, chain = 1 },
    dungeon = { fight = 40,  gap = 15, pulls = 3, out5 = 0.15, miss = 6, dodge = 5.6, spellMiss = 6,  chain = 3 },  -- guess
    solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, miss = 5, dodge = 5,   spellMiss = 4,  chain = 2 },  -- guess
  },
  -- Share of your damage per part, per branch and encounter.
  -- command raid: ForeverDB's level 60 sim (180 s, best gear), sourced; dungeon/solo: guesses
  -- (Consecration on packs; ForeverDB's 20-29 leveling sim for solo).
  -- righteous raid: SixtySim 1 boss 1 min log (28 Nov 2026), sourced; "other" = consumables and
  -- trinket procs that don't grow with your gear. dungeon: SixtySim 3-boss shares, guess; solo: guess.
  mix = {
    command = {
      raid    = { white = 0.48, soc = 0.29, hs = 0.18, jud = 0.03, cons = 0.02 },
      dungeon = { white = 0.42, soc = 0.25, hs = 0.15, jud = 0.03, cons = 0.15 },
      solo    = { white = 0.50, soc = 0.24, hs = 0.17, jud = 0.05, cons = 0.04 },
    },
    righteous = {
      raid    = { white = 0.178, sor = 0.253, fury = 0.103, jud = 0.138, cons = 0.092, hs = 0.072, how = 0.046, other = 0.117 },
      dungeon = { white = 0.16, sor = 0.22, fury = 0.09, jud = 0.12, cons = 0.22, hs = 0.06, how = 0.02, other = 0.11 },
      solo    = { white = 0.30, sor = 0.30, jud = 0.15, cons = 0.08, hs = 0.12, how = 0.05 },
    },
  },
  -- Each part:  w = share that grows with weapon damage and AP (the rest grows with spell damage),
  --   B = base / spell-damage coefficient at 60 (spell part), crit = extra damage of a crit
  --   (1 = a 200% crit; SixtySim's crit per 1% above its haste per 1% says seals and Judgement crit
  --   for 200%), tbl = attack table: "m" melee (dodge, haste), "r" ranged/no dodge, "s" spell
  --   L = level learned (guess where not sourced).
  -- Seal of Command: 70% of weapon damage as Holy (ForeverDB; the Classic rule). Judgement of
  -- Righteousness 0.429, Hammer of Wrath 433/0.429, Consecration 384/0.33, Holy Strike 50% weapon
  -- + 93 Holy at 0.21 (SixtySim). Seal of Righteousness / Seal of Fury: no published base, so B is
  -- fitted to SixtySim's spell damage = 4.2 AP (retribution.md section 4).
  PARTS = {
    white = { w = 1,    crit = 1,   tbl = "m", L = 1 },
    soc   = { w = 1,    crit = 1,   tbl = "m", L = 1 },
    fury  = { w = 0,    crit = 1,   tbl = "m", L = 1,  B = 1700 },
    sor   = { w = 0,    crit = 1,   tbl = "m", L = 1,  B = 1700 },
    hs    = { w = 0.75, crit = 1,   tbl = "m", L = 1,  B = 443 },
    jud   = { w = 0,    crit = 1,   tbl = "r", L = 4,  B = 475 },
    how   = { w = 0,    crit = 1,   tbl = "r", L = 44, B = 1009 },
    cons  = { w = 0,    crit = 0.5, tbl = "s", L = 20, B = 1160 },
    exo   = { w = 0,    crit = 0.5, tbl = "s", L = 20, B = 1245 },
    shock = { w = 0,    crit = 0.5, tbl = "s", L = 1,  B = 700 },
  },
  -- the game meter's spell names -> parts; anything else (trinkets, oils) is "other"
  NAMES = {
    ["Auto Attack"] = "white", ["Melee"] = "white", ["Attack"] = "white", ["Melee Attack"] = "white",
    ["Seal of Command"] = "soc", ["Seal of Righteousness"] = "sor", ["Seal of Fury"] = "fury",
    ["Judgement"] = "jud", ["Judgement of Command"] = "jud", ["Judgement of Righteousness"] = "jud",
    ["Judgement of Fury"] = "jud", ["Holy Strike"] = "hs", ["Consecration"] = "cons",
    ["Hammer of Wrath"] = "how", ["Exorcism"] = "exo", ["Holy Wrath"] = "exo", ["Holy Shock"] = "shock",
    ["Windfury Attack"] = "white",   -- Windfury Totem's extra swings (SixtySim counts them with white)
  },
  K = {
    fast = 2.4,        -- main hand faster than this (sec): the righteous branch (SixtySim's 2.0 Pummeler)
    shock = 0.10,      -- Holy Shock's share when taken (Shockadin, MythicSim 23/0/28; guess)
    events = 0.55,     -- crit-capable hits per sec at 60, for Vengeance's ramp (guess, by weapon below)
    spi = 0.125,       -- mana per sec per Spirit (as PROFILES.holypaladin)
    lag = 3,           -- seconds of each gap still inside the five-second rule
  },

  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  -- a "raid" below 60 is dungeon mobs (as PROFILES.frost)
  rowFor = function(level, ctx)
    local P = PROFILES.retribution
    if (level or 0) < 60 and ctx == "raid" then return P.enc.dungeon end
    return P.enc[ctx] or P.enc.solo
  end,
  encounter = function(c)
    local P, cal = PROFILES.retribution, c.cal
    local ctx = P.ctxFor(c.level, cal)
    if not P.enc[ctx] then ctx = "solo" end
    local d = P.rowFor(c.level, ctx)
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    local b = (cal and cal.b) or 0
    if cal and (cal.fightLen or 0) > 0 then e.fight = Mix(d.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then e.gap = Mix(d.gap, math.max(0, math.min(180, cal.gap)), b) end
    -- long gaps are drinks: the bar starts full every fight (holypaladin's rule)
    local chain = math.max(0, math.min(1, (60 - e.gap) / 40))
    e.pulls = 1 + (d.pulls - 1) * chain
    e.H = e.pulls * e.fight + (e.pulls - 1) * e.gap
    if e.gap >= 30 then e.chain = 1 end
    return e
  end,

  -- Which branch: measured seal damage first, then the gear and talents.
  branch = function(c)
    local cal = c.cal
    local m = cal and cal.srcShare
    if m and (cal.b or 0) >= 0.3 then
      local soc = m["Seal of Command"] or 0
      local sor = (m["Seal of Righteousness"] or 0) + (m["Seal of Fury"] or 0)
      if soc + sor > 0.05 then return (sor > soc) and "righteous" or "command" end
    end
    if c.t("Seal of Command") == 0 or c.t("Holy Shock") > 0 then return "righteous" end
    if c.speed and c.speed < PROFILES.retribution.K.fast then return "righteous" end
    return "command"
  end,

  -- The shares, then D (damage in AP units: +1 AP = +1/D of your damage), what 1 spell damage is
  -- worth in AP, and the shares by attack table.
  parts = function(c, e, br)
    local P = PROFILES.retribution
    local L = c.level or 60
    local base = P.mix[br][e.ctx] or P.mix[br].solo
    local s = {}
    for k, v in pairs(base) do
      local part = P.PARTS[k]
      if k == "other" or (part and L >= part.L and not (k == "soc" and c.t("Seal of Command") == 0)) then s[k] = v end
    end
    -- without the talent, Seal of Command's share is Seal of Righteousness's
    if base.soc and not s.soc then s.sor = (s.sor or 0) + base.soc end
    if c.t("Holy Shock") > 0 then
      s.shock = P.K.shock
      s.white = math.max(0, (s.white or 0) - P.K.shock)
    end
    -- what you actually do, once the Combat tab has seen enough of it
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = {}, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = P.NAMES[name] or "other"
          meas[k] = (meas[k] or 0) + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        for k in pairs(meas) do if not s[k] then s[k] = 0 end end
        for k, v in pairs(s) do s[k] = Mix(v, (meas[k] or 0) / seen, cal.b or 0) end
      end
    end
    local tot = 0
    for _, v in pairs(s) do tot = tot + v end
    if tot <= 0 then s, tot = { white = 1 }, 1 end
    for k, v in pairs(s) do s[k] = v / tot end
    -- weapon parts: per AP; spell parts: per spell damage, base scaled by level (guess: ~L^1.6)
    local wb = math.max((c.ap or 0) + 14 * (c.wdps or 0), 50)
    local sc = math.max(0.1, (L / 60) ^ 1.6)
    local sp = math.max(c.sp or 0, 0)
    local gAP, gSP = 0, 0
    for k, v in pairs(s) do
      local part = P.PARTS[k]
      if part then
        gAP = gAP + v * part.w / wb
        if part.w < 1 then gSP = gSP + v * (1 - part.w) / (part.B * sc + sp) end
      end
    end
    gAP = math.max(gAP, 1e-6)
    return s, 1 / gAP, gSP / gAP
  end,

  -- Vengeance: each crit adds 1% a rank for 30 sec, up to 5 stacks. Average bonus over Tv seconds
  -- of fighting when crits come k per second (linear ramp, then full).
  veng = function(rank, k, Tv)
    local a = 0.01 * rank
    if rank <= 0 or k <= 0 then return 0 end
    if k * Tv <= 5 then return a * k * Tv / 2 end
    return a * 5 * (1 - 5 / k / (2 * Tv))
  end,

  weights = function(c, manaW)
    local P = PROFILES.retribution
    local L = c.level or 60
    -- the swing speed the game reports is hasted (Pummeler, Flurry): read it out of combat only and
    -- keep the last clean reading for combat, so a haste buff doesn't flip the branch mid-fight
    if not c.speed then
      local fight = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player"))
      if UnitAttackSpeed and not fight then
        local ok, v = pcall(UnitAttackSpeed, "player")
        if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then P._speed = v end
      end
      c.speed = P._speed
    end
    -- scoring another set: Champion of the Light's share of that set's Intellect is spell damage too
    if c.gearDelta and c.gearDelta.int and not c.cotlDone then
      c.sp = math.max(0, (c.sp or 0) + 0.12 * c.t("Champion of the Light") * c.gearDelta.int)
      c.cotlDone = true
    end
    local e = P.encounter(c)
    local br = P.branch(c)
    local s, D, spAP = P.parts(c, e, br)
    local p = D / 100
    local cr = math.max(c.crit or 0, 0)

    local function sum(f)
      local t = 0
      for k, v in pairs(s) do
        local part = P.PARTS[k]
        if part and f(part, k) then t = t + v end
      end
      return t
    end
    local melee = sum(function(x) return x.tbl ~= "s" end)
    local spell = sum(function(x) return x.tbl == "s" end)
    local dodgeable = sum(function(x) return x.tbl == "m" end)
    local swing = (s.white or 0) + (s.soc or 0) + (s.sor or 0) + (s.fury or 0)   -- grows with swings

    -- Crit: each part's crit bonus, diluted by the crit you have; plus Vengeance's stacks, which
    -- matter while they ramp up (short fights, low crit) and hardly once they stay at 5.
    local direct = 0
    for k, v in pairs(s) do
      local part = P.PARTS[k]
      if part and cr < 100 then direct = direct + v * CritMul(part.crit, cr) end
    end
    local vr = c.t("Vengeance")
    local rate = P.K.events * math.min(1, L / 60 + 0.3)
    local Tv = e.fight * e.chain
    local v0 = P.veng(vr, rate * cr / 100, Tv)
    local v1 = P.veng(vr, rate * (cr + 1) / 100, Tv)
    local critPct = p * direct + D * (v1 - v0) / (1 + v0)

    -- Hit: melee parts and Judgement up to the melee miss chance; Consecration and Exorcism up to
    -- the spell miss chance (softHit carries that part past the melee cap).
    -- Each is the value of 1% under its cap; Caps() and softHit decide how much of an item's hit fits.
    local hn = c.hitNow or 0
    local sv = (hn < e.spellMiss) and p * spell / (1 - (e.spellMiss - hn) / 100) or 0
    local hitPct = p * melee / (1 - math.max(e.miss - hn, 0) / 100) + sv
    local soft = (hitPct > 0) and sv / hitPct or 0
    -- Expertise: melee swings and Holy Strike can be dodged; Judgement is ranged
    local en = c.expNow or 0
    local expPct = p * dodgeable / (1 - math.max(e.dodge - en, 0) / 100)

    -- Mana over one bar (holypaladin's horizon): Intellect 15 mana, mp5 H / 5, Spirit in the
    -- gaps and past the five-second rule.
    local spiMana = P.K.spi * (e.pulls * e.fight * e.out5 + (e.pulls - 1) * math.max(e.gap - P.K.lag, 0))
    local intMul = 1 + 0.02 * c.t("Divine Intellect")
    -- Champion of the Light: 12% of Intellect a rank as spell damage
    local cotl = 0.12 * c.t("Champion of the Light")

    local w = {
      ap = 1, str = 2 * (1 + 0.02 * c.t("Divine Strength")),
      agi = critPct / ratingPer(19.77, L) + 2 * ARMOR_W,
      int = intMul * (15 * manaW + critPct / ratingPer(54, L) + cotl * spAP),
      spi = spiMana * manaW + 0.02, mp5 = manaW * e.H / 5,
      sp = spAP, sp_Holy = spAP, sp_Fire = 0, sp_Frost = 0, sp_Nature = 0, sp_Shadow = 0, sp_Arcane = 0,
      heal = 0, wdps = 14, ohdps = 0,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      expp = expPct, expr = expPct / ratingPer(10, L),
      haster = p * swing / ratingPer(10, L),
      sta = 0.15, armor = ARMOR_W, pierce = 0,
    }
    return w, D, { branch = br, enc = e.ctx, horizon = e.H, shares = s, miss = e.miss, spellMiss = e.spellMiss,
      soft = soft, spAP = spAP, D = D, venge = v0 }
  end,
  talentHit = function(c) return c.t("Precision") end,   -- Protection tier: +1% hit a rank
  -- Champion of the Light: Intellect as spell damage, for the Weights tab and item lines
  intSP = function(c) return 0.12 * c.t("Champion of the Light") end,
  intSPName = "Champion of the Light",
}


------------------------------------------------------------------------
-- Protection Paladin. Your score = threat share x (% more threat) + survival share x
-- (% more effective health), x 1000, as PROFILES.protection: 10 points = 1% of your score.
-- Righteous Fury multiplies Holy threat only, so spell damage is the paladin's main threat
-- stat. Checked against SixtySim's threat weights (28 Nov 2026) and ForeverDB's talents and
-- armory builds (client 1.60.1.71139). Derivation: docs/profile-drafts/protpaladin.md.
------------------------------------------------------------------------
PROFILES.protpaladin = {
  name = "Protection Paladin", class = "PALADIN", tree = 2, unit = "Attack Power",
  weapons = "tank", tank = true, mix = 45, icon = "Spell_Holy_DevotionAura", pctLabel = "overall",
  spSchool = 2,              -- 2 = Holy: GetChar reads your Holy spell damage
  agiCrit = 19.77, intCrit = 54,
  talentHit = function(c) return c.t("Precision") end,   -- +1% hit a rank (Protection tier 2)

  -- Hit, expertise and defense caps follow the encounter the weights are for. A raid boss
  -- (63): 8% melee hit, 6.5% expertise (its dodge; parry stays), defense 440. Spells (Holy
  -- Shield, Consecration) need 17% against it: hit past 8% keeps the spells' share of its
  -- value (softHit).
  defaultCaps = function(level)
    local P = PROFILES.protpaladin
    local E = P.K.enc[P.ctxFor(level, CalHook.For("protpaladin"))] or P.K.enc.solo
    return { hit = E.miss, exp = E.dodge, def = (level >= 60) and E.def or 0 }
  end,
  softHit = function(c)
    local x = c.protHit
    if not x or x.spell <= 0 or x.full <= 0 then return nil end
    return { extra = math.max(x.smiss - x.miss, 0), factor = x.spell / x.full }
  end,

  -- Values the math uses. "sourced" = read from a source in protpaladin.md, "guess" = a
  -- judgment call explained there. Per-level bases are the level 60 value / 60.
  K = {
    rf = 1.9,          -- Righteous Fury: Holy threat +90% (ForeverDB tooltip; MythicSim: Holy school only). sourced
    rfLevel = 16,      -- Righteous Fury learned (classic trainer level). guess
    speed = 2.7,       -- main-hand swing, sec (a one-hander tank weapon). guess
    -- Seal of Fury: 35 Holy a swing at 58 (rank 7, ForeverDB), 10% of spell damage (SixtySim). sourced
    seal = { base = 0.6, coef = 0.1 },
    -- Holy Strike: 50% weapon damage + 81-105 Holy at 60 (ForeverDB), ~0.21 of spell damage
    -- (SixtySim: 0.429 through its 50% share), 10 sec cooldown, Shieldsworn -4 sec. The
    -- whole strike counts as Holy (guess: the client calls it a Holy attack). sourced, school guess
    strike = { wpn = 0.5, norm = 2.4, base = 1.55, coef = 0.21, cd = 10, level = 4, cost = 0 },
    -- Holy Shield: +30% block, 4 charges, 10 sec; 221 Holy per block at 60 (MythicSim, rank 4)
    -- with 20% more threat; 240 mana. Spell damage share 0.05 a proc (classic's; guess)
    shield = { base = 3.68, coef = 0.05, charges = 4, cd = 10, block = 0.30, threat = 1.2, cost = 4.0 },
    -- Consecration: 8 sec, 0.042 spell damage a tick x 8 (SixtySim); 384 over 8 sec at 60 and
    -- 565 mana (classic rank 5; guess), hits up to 4 targets
    cons = { base = 6.4, coef = 0.336, dur = 8, cost = 9.4, level = 20, targets = 4 },
    -- Judgement: 0.429 of spell damage (SixtySim), 10 sec, -1 sec a rank of Improved
    -- Judgement; base 120 at 60 and its mana are guesses. Swift Judgement: one more a minute
    judge = { base = 2.0, coef = 0.429, cd = 10, level = 4, cost = 1.3 },
    reck = 0.08,       -- Reckoning: 8% a rank chance of an extra swing per block (40% at 5/5, ForeverDB). sourced
    ssMana = 0.02,     -- Shield Specialization: 2% of max mana a rank per block, once per 3 sec (ForeverDB). sourced
    ssICD = 3,
    hsUp = 0.75,       -- Holy Shield up (charges last ~8 of every 10 sec on a boss); the Combat tab measures it. guess
    avoid = 0.5,       -- dodge/parry vs the same effective health (warrior: 0.25; no rage to lose). guess
    bossHit = 1700,    -- a level 60 boss hit after armor, for what block value saves (as PROFILES.protection)
    defEP = 15,        -- 1 defense below the cap = 15 Stamina (wowsims warrior weight, reused). guess
    spi = 0.125,       -- mana a sec per Spirit outside the five-second rule (as holypaladin)
    lag = 3, gapChain = 20, gapRest = 60,
    -- Encounters (all guesses except the boss table, which is SixtySim's):
    --   fight, gap: sec in and out of combat      pulls: fights one mana bar covers
    --   out5: share of combat past the five-second rule    targets: mobs on you
    --   swing: sec between swings at you from one mob    cons: share of the fight Consecration is down
    --   miss/dodge/parry: your melee misses before hit and expertise; smiss: spell miss
    --   def: the defense that stops crits
    enc = {
      raid    = { fight = 180, gap = 0,  pulls = 1, out5 = 0.05, targets = 1,   swing = 2.0, cons = 0.9,
                  miss = 8, dodge = 6.5, parry = 14, smiss = 17, def = 440 },
      dungeon = { fight = 40,  gap = 20, pulls = 3, out5 = 0.10, targets = 3,   swing = 2.0, cons = 0.9,
                  miss = 6, dodge = 5.5, parry = 5.5, smiss = 6, def = 440 },
      solo    = { fight = 25,  gap = 25, pulls = 2, out5 = 0.30, targets = 1.3, swing = 2.0, cons = 0.3,
                  miss = 5, dodge = 5, parry = 5, smiss = 4, def = 0 },
    },
  },

  -- Which encounter: the gear context you score for with /gm contexts on, else raid at 60
  -- and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,

  -- The encounter and how long one full mana bar has to last (as PROFILES.holypaladin).
  horizon = function(c)
    local K = PROFILES.protpaladin.K
    local cal = c.cal
    local ctx = PROFILES.protpaladin.ctxFor(c.level, cal)
    if not K.enc[ctx] then ctx = "solo" end
    local E0 = K.enc[ctx]
    local b = (cal and cal.b) or 0
    local F, G = E0.fight, E0.gap
    if cal and (cal.fightLen or 0) > 0 then F = Mix(E0.fight, math.max(8, math.min(600, cal.fightLen)), b) end
    if cal and cal.gap then G = Mix(E0.gap, math.max(0, math.min(180, cal.gap)), b) end
    local chain = math.max(0, math.min(1, (K.gapRest - G) / (K.gapRest - K.gapChain)))
    local pulls = 1 + (E0.pulls - 1) * chain
    local E = { ctx = ctx, fight = F, gap = G, pulls = pulls }
    for k, v in pairs(E0) do if E[k] == nil then E[k] = v end end
    return pulls * F + (pulls - 1) * G, E
  end,

  -- Threat per second from each source, and what one point of each stat adds to it.
  threat = function(c, manaW)
    local P = PROFILES.protpaladin
    local K, L = P.K, c.level or 60
    local H, E = P.horizon(c)
    local ap, sp, wd = math.max(c.ap or 0, 0), math.max(c.sp or 0, 0), math.max(c.wdps or 0, 0)
    local p = math.min(math.max(c.crit or 0, 0), 100) / 100
    local hit, exp = c.hitNow or 0, c.expNow or 0
    local missM, missS = math.max(E.miss - hit, 0), math.max(E.smiss - hit, 0)
    local dodge, parry = math.max(E.dodge - exp, 0), math.max(E.parry - exp, 0)
    local landM = 1 - (missM + dodge + parry) / 100       -- swings, Holy Strike: from the front
    local landR = 1 - (missM + dodge) / 100               -- Judgement: a ranged attack, can't be parried
    local landS = 1 - missS / 100                          -- Holy Shield, Consecration, seal: one spell roll
    local h = (L >= K.rfLevel) and K.rf or 1               -- Righteous Fury on Holy threat
    local shield = c.shield and c.t("Holy Shield") > 0

    -- Swings at you and blocks: block chance with Holy Shield up, as a share of all swings
    local swings = E.targets / E.swing
    local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
    local hsUp = shield and Uptime(c, "Holy Shield", K.hsUp) or 0
    local blk = c.shield and math.min(1 - avoid, P.baseBlock(c) / 100 + K.shield.block * hsUp) or 0
    local blocks = swings * blk
    local procCap = K.shield.charges / K.shield.cd
    local strikeCD = K.strike.cd - 4 * c.t("Shieldsworn")
    local strikes = (L >= K.strike.level) and 1 / strikeCD or 0
    local sworn = (shield and c.t("Shieldsworn") > 0) and strikes * landM or 0
    local hsProcs = shield and (math.min(blocks, procCap) + sworn) or 0
    local reckRate = math.min(blocks * K.reck * c.t("Reckoning"), 1 / 1.5)   -- extra swings: at most one per 1.5 sec
    local nSw = 1 / K.speed + reckRate                     -- swings a sec, Reckoning's extra ones included

    -- each source: T threat/s; dAP, dSP, dW per point; crit kind and bonus; hit kind; haste
    local S = {}
    local function add(name, T, dAP, dSP, dW, crit, bonus, hitKind, haste)
      S[#S + 1] = { name = name, T = T, ap = dAP, sp = dSP, w = dW, crit = crit, bonus = bonus, hit = hitKind, haste = haste }
    end
    local cm, cs = 1 + p, 1 + 0.5 * p                      -- melee crits x2, spell crits x1.5
    local perSwing = K.speed * (wd + ap / 14)
    add("white", nSw * perSwing * landM * cm, nSw * K.speed / 14 * landM * cm, 0, nSw * K.speed * landM * cm, "m", 1, "m", true)
    local sealDmg = K.seal.base * L + K.seal.coef * sp
    -- the seal rides on a landed swing, then makes its own spell roll: hit kind "ms" (both)
    add("seal", nSw * landM * landS * sealDmg * h * cs, 0, nSw * landM * landS * K.seal.coef * h * cs, 0, "s", 0.5, "ms", true)
    local ic = 1 + 0.1 * c.t("Iron Creed")
    local sk = K.strike
    local stDmg = sk.wpn * sk.norm * (wd + ap / 14) + sk.base * L + sk.coef * sp
    local stMul = strikes * landM * ic * h * cm
    add("strike", stMul * stDmg, stMul * sk.wpn * sk.norm / 14, stMul * sk.coef, stMul * sk.wpn * sk.norm, "m", 1, "m", false)
    local hs = K.shield
    local hsMul = hsProcs * landS * hs.threat * h * cs
    add("shield", hsMul * (hs.base * L + hs.coef * sp), 0, hsMul * hs.coef, 0, "s", 0.5, "s", false)
    local co = K.cons
    local coMul = (L >= co.level) and E.cons * math.min(E.targets, co.targets) / co.dur * landS * h or 0
    add("cons", coMul * (co.base * L + co.coef * sp), 0, coMul * co.coef, 0, nil, 0, "s", false)
    local ju = K.judge
    local juRate = (L >= ju.level) and (1 / (ju.cd - c.t("Improved Judgement")) + c.t("Swift Judgement") / 60) or 0
    local juMul = juRate * landR * h * cm
    add("judge", juMul * (ju.base * L + ju.coef * sp), 0, juMul * ju.coef, 0, "m", 1, "r", false)

    local U, dAP, dSP, dW, critM, critS, hitM, hitS, expP, hasteP = 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
    for _, s in ipairs(S) do
      U = U + s.T; dAP = dAP + s.ap; dSP = dSP + s.sp; dW = dW + s.w
      local cr = s.crit and 0.01 * s.T * CritMul(s.bonus, 100 * p) or 0
      if s.crit == "m" then critM = critM + cr elseif s.crit == "s" then critS = critS + cr end
      if s.hit == "s" or s.hit == "ms" then
        if hit < E.smiss then hitS = hitS + 0.01 * s.T / landS end   -- spells already at their cap: none
      end
      if s.hit ~= "s" then
        hitM = hitM + 0.01 * s.T / (s.hit == "r" and landR or landM)
        -- expertise: 1% off the mob's dodge, and off its parry for what can be parried
        expP = expP + 0.01 * s.T * ((dodge > 0 and 1 or 0) + ((s.hit ~= "r" and parry > 0) and 1 or 0)) / (s.hit == "r" and landR or landM)
      end
      if s.haste then hasteP = hasteP + 0.01 * s.T end
    end
    -- +1% block: more Holy Shield procs (until its charges run out), Reckoning swings and their seals
    local blockP = 0
    if c.shield and blk < 1 - avoid then
      local more = 0.01 * swings
      if shield and blocks < procCap then blockP = blockP + more * landS * hs.threat * h * cs * (hs.base * L + hs.coef * sp) end
      if reckRate < 1 / 1.5 then blockP = blockP + more * K.reck * c.t("Reckoning") * landM * (perSwing * cm + landS * sealDmg * h * cs) end
    end
    -- hit past the melee cap still helps the spells (softHit): keep both parts for ItemValue
    c.protHit = { full = hitM + hitS, spell = hitS, miss = E.miss, smiss = E.smiss }

    -- Mana: priced over one bar (horizon H), in spell damage: 1 mana = manaW spell damage, x how
    -- much of your spending Shield Specialization's block refunds leave uncovered (need).
    local pool = 20 * L + 1.5 * L * L                      -- ~6600 at 60 (guess, the sheet replaces it)
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    local spend = (coMul > 0 and E.cons * co.cost * L / co.dur or 0) + (shield and hs.cost * L / hs.cd or 0)
      + juRate * ju.cost * L + strikes * sk.cost * L
    local refund = K.ssMana * c.t("Shield Specialization") * pool
      * math.min(blocks + ((c.t("Shieldsworn") > 0 and c.shield) and strikes * landM or 0), 1 / K.ssICD)
    local need = (spend > 0) and math.max(0, math.min(1, 1 - refund / spend)) or 0
    local mana = manaW * need * dSP
    local spiMana = K.spi * (E.pulls * E.fight * E.out5 + (E.pulls - 1) * math.max(E.gap - K.lag, 0))
    local intMul = 1 + 0.02 * c.t("Divine Intellect")

    local agiCrit = ratingPer(CRIT_PER.PALADIN.agi, L)
    local w = {
      ap = dAP, wdps = dW, sp = dSP, sp_Holy = dSP,
      sp_Shadow = 0, sp_Fire = 0, sp_Nature = 0, sp_Frost = 0, sp_Arcane = 0, heal = 0,
      critp = critM + critS, critr = (critM + critS) / ratingPer(14, L),
      agi = critM / agiCrit,
      int = intMul * (15 * mana + critS / ratingPer(CRIT_PER.PALADIN.int, L)),
      spi = mana * spiMana, mp5 = mana * H / 5,
      hitp = hitM + hitS, hitr = (hitM + hitS) / ratingPer(10, L),
      expp = expP, expr = expP / ratingPer(10, L),
      haster = hasteP / ratingPer(10, L),
      blockp = blockP, blockr = blockP / ratingPer(5, L),
    }
    w.str = (2 * dAP) * (1 + 0.02 * c.t("Divine Strength"))
    local parts = {}
    for _, s in ipairs(S) do parts[s.name] = s.T end
    return w, math.max(U, 1), { parts = parts, horizon = H, enc = E, need = need, spend = spend, refund = refund,
      blocks = blocks, hsProcs = hsProcs, land = { m = landM, r = landR, s = landS } }
  end,

  -- Block chance without Holy Shield: the sheet's, less the 30% Holy Shield adds while it is up
  -- (the model adds Holy Shield by its uptime). A hidden buff (in combat) keeps the last state seen.
  hsSeen = false,
  baseBlock = function(c)
    local P = PROFILES.protpaladin
    local b = c.block or 5
    local has = CalHook.HasBuff and CalHook.HasBuff("player", "Holy Shield")
    if has ~= nil then P.hsSeen = has end
    if c.t("Holy Shield") > 0 and P.hsSeen then b = b - 100 * P.K.shield.block end
    return math.max(b, 0)
  end,

  -- Survival part: as PROFILES.protection's, with Holy Shield for Shield Block and the
  -- paladin's own talents (Toughness is armor from items here, not Stamina).
  survival = function(c)
    local K, L = PROFILES.protpaladin.K, c.level or 60
    local hpPerSta = 10
    if UnitHPPerStamina then
      local ok, v = pcall(UnitHPPerStamina, "player")
      if ok and type(v) == "number" and v > 0 then hpPerSta = v end
    end
    local hp = math.max(c.hp or 0, 100)
    local mob = L + (L >= 60 and 3 or 2)
    local armor = math.max(c.armor or 0, 0)
    local dr0, dr1 = ArmorDR(armor, mob), ArmorDR(armor + 100, mob)
    local phys = 0.9
    local armorW = phys * (dr1 - dr0) / 100 / (1 - dr0)
    local avoid = math.min(((c.dodge or 0) + (c.parry or 0) + 5) / 100, 0.6)
    local perPct = K.avoid * phys * 0.01 / (1 - avoid)
    local avgHit = (L >= 60) and K.bossHit or (20 + 5 * L)
    local bv = c.shield and (c.blockTotal or c.blockValue or 0) or 0
    local hsUp = (c.shield and c.t("Holy Shield") > 0) and Uptime(c, "Holy Shield", K.hsUp) or 0
    local blocked = c.shield and math.min(1 - avoid, PROFILES.protpaladin.baseBlock(c) / 100 + K.shield.block * hsUp) or 0
    local blockFrac = math.min(bv / avgHit, 1)
    local s = {
      sta = hpPerSta / hp,
      armor = armorW * (1 + 0.02 * c.t("Toughness")),   -- Toughness: +2% armor from items a rank
      agi = 2 * armorW + perPct / 20,
      dodgep = perPct, parryp = perPct,
      blockp = c.shield and perPct * blockFrac or 0,
      blockv = blocked * phys / avgHit / (1 - avoid),
    }
    s.str = c.shield and s.blockv / 20 or 0                 -- 20 Strength = 1 block value
    s.def = 0.04 * (3 * perPct + s.blockp)                  -- past the crit cap: dodge, parry, miss, block
    s.dodger = s.dodgep / ratingPer(12, L)
    s.parryr = s.parryp / ratingPer(15, L)
    s.blockr = s.blockp / ratingPer(5, L)
    s.defr = s.def
    return s, { hp = hp, mob = mob, dr = dr0, avoid = avoid, staHP = hpPerSta, avgHit = avgHit, parry = true }
  end,

  weights = function(c, manaW)
    local P = PROFILES.protpaladin
    local thr, U, x = P.threat(c, manaW)
    local surv = P.survival(c)
    local a = math.max(0, math.min(100, DB.tankSurvival or P.mix)) / 100
    local w = {}
    for k, v in pairs(thr) do w[k] = (w[k] or 0) + (1 - a) * v / U * 1000 end
    for k, v in pairs(surv) do w[k] = (w[k] or 0) + a * v * 1000 end
    -- below the defense cap bosses can crit you: each point is worth defEP Stamina
    w.defcap = math.max(P.K.defEP * a * surv.sta * 1000, w.def)
    x.U, x.a = U, a
    return w, 1000, x
  end,

  threatParts = function(c)
    local _, U, x = PROFILES.protpaladin.threat(c, DB.manaCare)
    local p = x.parts
    return { { "White hits", p.white, "gold" }, { "Seal of Fury", p.seal, "orange" }, { "Holy Strike", p.strike, "teal" },
      { "Holy Shield", p.shield, "blue" }, { "Consecration", p.cons, "purple" }, { "Judgement", p.judge, "green" } }, U,
      "Righteous Fury: Holy threat x1.9, white hits x1. That is why spell damage is your best threat stat."
  end,
}

-- Balance Druid. Checked against MythicSim (Rust engine 89a501bf7, the 38/0/13 board reference,
-- one level 63 boss, 2 min, pinned 3 Dec 2026: per spell power, hit rating 1.16, haste rating
-- 1.00, crit rating 0.71, Intellect 0.21, Arcane 0.62 / Nature 0.38). The spell mix is its
-- wowsims fixture production-balance-druid (41/0/10, 2 min, 3000 runs). Derivation and the
-- Forever talent changes of 25 Nov 2026: docs/profile-drafts/balance.md. Its tables and helpers
-- hang off the profile itself (no new top-level local).
PROFILES.balance = {
  name = "Balance Druid", class = "DRUID", tree = 1, unit = "spell power",
  weapons = "caster", icon = "Spell_Nature_StarFall",
  spSchool = 7, intCrit = 60,   -- school 7 = Arcane (Starfire and Moonfire, the larger share)
  -- The hit cap is the encounter's miss chance less 1: a spell never lands more than 99% of the
  -- time (16% on a raid boss, as MythicSim has it; 5% on dungeon mobs, 3% on your level).
  defaultCaps = function(level)
    local prof = PROFILES.balance
    return { hit = prof.cap(level, prof.ctxFor(level, CalHook.For("balance"))), exp = 0 }
  end,
  -- What each kind of encounter looks like until the Combat tab has measured your own:
  --   T     fight length, sec            G     time out of combat before the next fight, sec
  --   gapW  how much of G goes to getting back mana you will need (0 = every fight starts full)
  --   miss  your spell miss chance before hit
  --   sf wr mfd mft is hu: damage share of Starfire, Wrath, Moonfire's hit, Moonfire's DoT, Insect
  --   Swarm, Hurricane
  -- raid:    one level 63 boss, 2 min, both DoTs up, Wrath to bank Eclipse, Starfire on the charges.
  --          Sourced: the wowsims fixture (Starfire 54.6%, Moonfire 5.0% + 13.1%, Insect Swarm
  --          15.0%, Wrath 12.2%) and MythicSim's 2 min boss.
  -- dungeon: 5-man pulls of level 61-62 mobs, 40 sec, Hurricane on packs. Guess.
  -- solo:    one mob of your level, 25 sec, then 20 sec of walking or drinking; mostly Wrath, a
  --          Starfire to open, Moonfire, Insect Swarm. Guess (Icy Veins' leveling advice).
  enc = {
    raid    = { T = 120, G = 0,  gapW = 0,   miss = 17, sf = 0.55, wr = 0.12, mfd = 0.05, mft = 0.13, is = 0.15, hu = 0 },
    dungeon = { T = 40,  G = 15, gapW = 0.5, miss = 6,  sf = 0.38, wr = 0.14, mfd = 0.07, mft = 0.11, is = 0.12, hu = 0.18 },
    solo    = { T = 25,  G = 20, gapW = 1,   miss = 4,  sf = 0.15, wr = 0.50, mfd = 0.14, mft = 0.11, is = 0.10, hu = 0 },
  },
  -- the game meter's spell names -> the parts below (Moonfire's hit and DoT share one name);
  -- anything else (forms' melee, Thorns, Entangling Roots, trinket procs) is "other"
  spells = { ["Starfire"] = "sf", ["Wrath"] = "wr", ["Moonfire"] = "mf", ["Insect Swarm"] = "is", ["Hurricane"] = "hu" },

  -- Which encounter the weights are for: the gear context you score for when solo, dungeon and
  -- raid are kept apart (/gm contexts on), else raid at 60 and solo below it (as PROFILES.frost).
  ctxFor = function(level, cal)
    return (cal and DB.contexts and cal.ctx) or (((level or 0) >= 60) and "raid" or "solo")
  end,
  miss = function(level, ctx)
    if (level or 0) < 60 and ctx == "raid" then return 6 end   -- a low-level "raid" is dungeon mobs
    return (PROFILES.balance.enc[ctx] or PROFILES.balance.enc.solo).miss
  end,
  cap = function(level, ctx) return PROFILES.balance.miss(level, ctx) - 1 end,
  encounter = function(c)
    local prof, cal = PROFILES.balance, c.cal
    local ctx = prof.ctxFor(c.level, cal)
    local d = prof.enc[ctx] or prof.enc.solo
    local e = { ctx = ctx }
    for k, v in pairs(d) do e[k] = v end
    if cal and (cal.fightLen or 0) > 0 then e.T = Mix(d.T, math.max(8, math.min(600, cal.fightLen)), cal.b or 0) end
    if cal and cal.gap then e.G = Mix(d.G, math.max(0, math.min(180, cal.gap)), cal.b or 0) end
    e.miss = prof.miss(c.level, ctx)
    e.cap = e.miss - 1
    return e
  end,

  -- Your damage, split by spell. Each spell's own base is its base damage / its spell-power
  -- coefficient at 60: Starfire rank 7 533 / 1.0, Wrath rank 8 251 / 0.571, Moonfire rank 10
  -- 212 / 0.15 on hit and 384 / 0.52 over the DoT, Insect Swarm rank 5 186 / 0.948, Hurricane
  -- rank 3 1340 / 0.333 a target. Lower ranks scale with PROFILES.frost's Frostbolt fit.
  -- Spells you don't have yet (Moonfire 4, Starfire 20, Hurricane 40, the Insect Swarm talent)
  -- hand their share to Starfire and Wrath. Returns the shares, D (damage in spell-power units:
  -- +1 spell power = +1/D of your damage) and the Arcane part of what spell power adds.
  parts = function(c, e)
    local prof = PROFILES.balance
    local L, sp = c.level, math.max(c.sp or 0, 0)
    local s = { sf = e.sf, wr = e.wr, mfd = e.mfd, mft = e.mft, is = e.is, hu = e.hu, other = 0 }
    local free = 0
    if L < 4 then free = free + s.mfd + s.mft; s.mfd, s.mft = 0, 0 end
    if L < 20 or c.t("Insect Swarm") == 0 then free = free + s.is; s.is = 0 end
    if L < 40 then free = free + s.hu; s.hu = 0 end
    if L < 20 then s.wr = s.wr + s.sf; s.sf = 0 end
    local f = s.sf + s.wr
    if f > 0 then s.sf, s.wr = s.sf + free * s.sf / f, s.wr + free * s.wr / f else s.wr = free end
    -- your own spell mix, once the Combat tab has seen enough of it
    local cal = c.cal
    if cal and cal.srcShare then
      local meas, seen = { sf = 0, wr = 0, mf = 0, is = 0, hu = 0, other = 0 }, 0
      for name, v in pairs(cal.srcShare) do
        if type(v) == "number" then
          local k = prof.spells[name] or "other"
          meas[k] = meas[k] + v
          seen = seen + v
        end
      end
      if seen > 0.5 then
        local b = cal.b or 0
        local mf = s.mfd + s.mft
        local hitPart = (mf > 0) and s.mfd / mf or 0.28
        for _, k in ipairs({ "sf", "wr", "is", "hu", "other" }) do s[k] = Mix(s[k], meas[k] / seen, b) end
        mf = Mix(mf, meas.mf / seen, b)
        s.mfd, s.mft = mf * hitPart, mf * (1 - hitPart)
      end
    end
    local sc = math.max(0.162 * L * L, 5.5 * L) / 583
    local base = { sf = 533 * sc, wr = 440 * sc, mfd = 1413 * sc, mft = 738 * sc, is = 196 * sc, hu = 4020 * sc }
    local inv, arc = 0, 0
    for k, b in pairs(base) do
      local x = (s[k] or 0) / (b + sp)
      inv = inv + x
      if k == "sf" or k == "mfd" or k == "mft" then arc = arc + x end
    end
    inv = math.max(inv, 1e-6)
    return s, 1 / inv, arc / inv
  end,

  weights = function(c, manaW)
    local prof = PROFILES.balance
    local L = c.level
    local e = prof.encounter(c)
    local s, D, arc = prof.parts(c, e)
    local p = D / 100
    local other = s.other or 0
    local dot = s.mfd + s.mft + s.is
    local fill = s.sf + s.wr + s.hu
    local ecl = math.min(3, c.t("Eclipse"))
    local iw = c.t("Improved Wrath")

    -- Haste speeds every cast and the global cooldown, not the DoT ticks: the time it frees goes
    -- to Starfire and Wrath. The DoTs' recasts (Moonfire every 12 sec, Insect Swarm every 12, +1
    -- tick each with Nature's Splendor) hold their global cooldowns of the fight.
    local spl = c.t("Nature's Splendor")
    local mfOn, isOn = (s.mfd + s.mft) > 0, s.is > 0
    local gcdDot = (mfOn and 1.5 / (12 + 3 * spl) or 0) + (isOn and 1.5 / (12 + 2 * spl) or 0)
    local fillT = math.max(0.3, 1 - gcdDot)
    local hasteV = p * fill / fillT                     -- 1% haste, in spell power

    -- Crit. Vengeance: +20% crit bonus a rank on every Balance spell, ticks included (a crit
    -- hits for 200% at 5/5). Improved Moonfire +5% crit a point on Moonfire; Eclipse +7/13/20%
    -- crit on Wrath (25 Nov). Nature's Grace: a crit from a cast (not a tick) gives 10% cast
    -- speed for 3 sec, worth what that haste buys (the fixture: up 23% of a boss fight).
    local b = 0.5 * (1 + 0.2 * c.t("Vengeance"))
    local cr = c.crit or 0
    local function cm(x) return (cr + x < 100) and CritMul(b, cr + x) or 0 end
    local wrX = ({ 7, 13, 20 })[ecl] or 0
    local mfX = 5 * c.t("Improved Moonfire")
    local fsf = (s.sf + s.wr > 0) and s.sf / (s.sf + s.wr) or 0
    local csf = 3.5 - 0.1 * iw - ((ecl > 0) and 0.5 or 0)   -- Starlight Wrath and Eclipse's charges
    local cwr = 2.0 - 0.1 * iw
    local casts = fillT / (fsf * csf + (1 - fsf) * cwr) + (mfOn and 1 / (12 + 3 * spl) or 0)
    local ng = 0
    if c.t("Nature's Grace") > 0 then
      ng = hasteV * 0.3 * casts * (1 - Uptime(c, "Nature's Grace", 0.23))
    end
    local critPct = p * (s.sf * cm(0) + s.wr * cm(wrX) + (s.mfd + s.mft) * cm(mfX) + (s.is + s.hu) * cm(0)) + ng

    -- Hit, against this encounter's miss chance, up to 1% short of it (99% is the most a spell
    -- lands). A missed Starfire, Wrath or Hurricane is lost; a missed DoT costs its recast (about
    -- 60% of what the cast deals). A Wrath that misses banks no Eclipse charges either: about 1 sec
    -- of Starfire casting lost with it, as much again as the Wrath itself (at 3/3).
    local hn = c.hitNow or 0
    local hitPct = 0
    if hn < e.cap then
      hitPct = p / (1 - (e.miss - hn) / 100) * (fill + 0.6 * dot + (ecl / 3) * s.wr)
    end

    -- Mana, priced over how long one mana bar lasts in this encounter (as PROFILES.frost).
    -- About 2 mana a level a second while casting (Starfire rank 7 is 340 a 2.5 sec cast at 60);
    -- Moonglow -3% a rank, Improved Wrath -10% a rank on Wrath, Omen of Clarity a free Starfire
    -- now and then (twice as often in Moonkin Form). Spirit: 0.1 mana/sec a point out of combat,
    -- and Reflection's 5% a rank of it while casting. Intellect: 15 mana and 1/60% crit, Heart of
    -- the Wild +4% Intellect a rank.
    local pool = 30 * L + 1.2 * L * L
    if UnitPowerMax then
      local ok, v = pcall(UnitPowerMax, "player", 0)
      if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then pool = v end
    end
    local intMul = 1 + 0.04 * c.t("Heart of the Wild")
    if c.gearDelta and c.gearDelta.int then pool = math.max(100, pool + 15 * intMul * c.gearDelta.int) end
    local wrT = fillT * (1 - fsf) * cwr / (fsf * csf + (1 - fsf) * cwr)   -- Wrath's share of casting time
    local rate = 2.0 * L * (1 - 0.03 * c.t("Moonglow")) * (1 - 0.1 * iw * wrT)
      * (1 - 0.065 * (1 + c.t("Moonkin Form"))) * (1 + 0.5 * s.hu)
    local n = e.gapW > 0 and math.max(1, math.min(8, pool / (rate * e.T))) or 1
    local H = n * (e.T + e.gapW * e.G)
    local castRegen = math.min(1, 0.05 * c.t("Reflection"))
    local SPI = 0.1

    local w = {
      sp = 1, sp_Arcane = arc, sp_Nature = 1 - arc, sp_Fire = 0, sp_Frost = 0,
      int = intMul * (15 * manaW + critPct / ratingPer(60, L)),
      spi = manaW * SPI * n * (castRegen * e.T + e.gapW * e.G) + 0.02,
      mp5 = manaW * H / 5, sta = 0.1,
      critp = critPct, critr = critPct / ratingPer(14, L),
      hitp = hitPct, hitr = hitPct / ratingPer(10, L),
      -- 1% more casts, and 1% more of the mana a bar's worth of fights costs
      haster = math.max(0.3 * p * fill, hasteV - manaW * 0.01 * rate * n * e.T) / ratingPer(10, L),
      pierce = p * 0.185 * (1 - other), armor = ARMOR_W * 0.5,
      wanddps = 0, str = 0, agi = 0, ap = 0, wdps = 0, expp = 0, expr = 0,
    }
    -- third value: for display/tests only (Weights() only reads x.model, which is absent here)
    return w, D, { enc = e.ctx, T = e.T, G = e.G, bars = n, horizon = H, shares = s, miss = e.miss,
      cap = e.cap, arcane = arc, hasteV = hasteV, ng = ng }
  end,
  talentHit = function(c) return 2 * c.t("Nature's Reach") end,   -- 2/4% spell hit
}

for k, p in pairs(PROFILES) do p.key = k end
local ORDER = { "enhancement", "enhtank", "healing", "protection", "fury", "arms", "elemental", "balance", "feral", "bear", "affliction", "demonology", "destruction", "assassination", "combat", "subtlety", "beastmastery", "survival", "arcane", "fire", "frost", "discipline", "holypriest", "shadow", "holypaladin", "retribution", "protpaladin", "restodruid" }

local function CharKey()
  return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
end

local function ShieldEquipped()
  local l = GetInventoryItemLink("player", 17)
  if not l then return false end
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not f then return false end
  local ok, _, _, _, equipLoc = pcall(f, l)
  return ok and equipLoc == "INVTYPE_SHIELD"
end

local ActiveProfile
do -- scoped: only ActiveProfile reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- class -> tree index -> profile key (most points decides)
  local AUTO = {
    SHAMAN  = { "elemental", "enhancement", "healing" },
    DRUID   = { "balance", "feral", "restodruid" },
    WARLOCK = { "affliction", "demonology", "destruction" },
    ROGUE   = { "assassination", "combat", "subtlety" },
    HUNTER  = { "beastmastery", "beastmastery", "survival" },   -- Marksmanship has no profile yet
    WARRIOR = { "arms", "fury", "protection" },
    MAGE    = { "arcane", "fire", "frost" },
    PALADIN = { "holypaladin", "protpaladin", "retribution" },
    PRIEST  = { "discipline", "holypriest", "shadow" },
  }

  -- Equipped gear leans healer: healing + Intellect + mp5 outweigh AP + Strength +
  -- Agility. "damage and healing" items count once (as healing). Ties go melee.
  local function HealGeared()
    local heal, melee = 0, 0
    for s = 1, 18 do
      local l = GetInventoryItemLink("player", s)
      local st = l and ParseItem(l)
      if st then
        heal = heal + (st.heal or 0) + (st.int or 0) + 4 * (st.mp5 or 0)
        melee = melee + (st.ap or 0) + (st.str or 0) + (st.agi or 0)
      end
    end
    return heal > melee
  end

  -- A Feral druid tanks in Bear Form. The form last seen, per character: Bear Form makes
  -- it the bear profile, Cat Form the cat one; caster or travel form keeps the last (you
  -- look at gear in town out of form). Saved, so a /reload doesn't flip it.
  local function BearSeen()
    DB.bearForm = DB.bearForm or {}
    local ck, f = CharKey(), PROFILES.bear.Form()
    if f == "bear" then DB.bearForm[ck] = true elseif f == "cat" then DB.bearForm[ck] = nil end
    return DB.bearForm[ck] == true
  end

  -- Righteous Fury, as last seen: in combat the game can hide buffs (HasBuff gives nil),
  -- and the profile must not flip mid-fight because of that
  -- A change flips the profile, so the cached bag marks and pane numbers are redone (after
  -- this call returns: the refresh itself asks ActiveProfile again).
  local rfSeen = false
  local function RighteousFury()
    local has = CalHook.HasBuff and CalHook.HasBuff("player", "Righteous Fury")
    if has ~= nil and has ~= rfSeen then
      rfSeen = has
      local inv = CalHook.Invalidate
      if inv then
        if C_Timer and C_Timer.After then C_Timer.After(0, inv) else pcall(inv) end
      end
    end
    return rfSeen
  end

  function ActiveProfile()
    local _, class = UnitClass("player")
    local manual = DB.profiles[CharKey()]
    if manual and PROFILES[manual] then return manual, PROFILES[manual], true end
    local map = AUTO[class]
    if not map then return nil end
    local pts = TreePoints(class)
    local best = 1
    for i = 2, 3 do if pts[i] > pts[best] then best = i end end
    if pts[best] == 0 then
      -- no talents yet: pick the class's main damage profile
      -- (a priest levels by dealing damage: Shadow;
      -- a paladin under 10 melees with Seal of Righteousness: Retribution;
      -- a druid has no Cat Form before 20 and levels on Wrath: Balance)
      best = (class == "SHAMAN" and 2) or (class == "WARLOCK" and 1) or (class == "HUNTER" and 1)
        or (class == "PRIEST" and 3) or (class == "PALADIN" and 3) or (class == "DRUID" and 1) or 2
    end
    local key = map[best]
    -- a warrior with a shield on is tanking, whatever the talents say
    if class == "WARRIOR" and ShieldEquipped() then key = "protection" end
    -- a paladin with a shield and Righteous Fury on is tanking, whatever the talents say.
    -- The shield alone doesn't say it: Holy paladins wear one too (as shamans, #119).
    if class == "PALADIN" and key ~= "protpaladin" and ShieldEquipped() and RighteousFury() then key = "protpaladin" end
    if not key then return nil end
    -- Enhancement with a shield equipped = tanking, unless the gear is healing gear:
    -- shamans heal with a shield too, so the shield alone doesn't say which (#119)
    if key == "enhancement" and ShieldEquipped() then key = HealGeared() and "healing" or "enhtank" end
    -- Heart of the Wild is Restoration tier 1: a leveling cat or bear can have most points there.
    -- Under 31 points in Restoration, only with healing gear on (#232); else the class's Feral profile
    if key == "restodruid" and pts[3] < 31 and not HealGeared() then key = map[2] end
    -- a Feral druid (or that leveling cat/bear) in Bear Form is tanking
    if class == "DRUID" and key == "feral" and BearSeen() then key = "bear" end
    return key, PROFILES[key], false
  end
end

local function Caps(key, prof)
  local d = prof.defaultCaps
  if type(d) == "function" then d = d(UnitLevel("player") or 60) end
  if prof.tank and prof.class == "SHAMAN" and (UnitLevel("player") or 0) >= 60 then d = { hit = 8, exp = 6.5 } end
  return d.hit, d.exp, d.def or 0
end

------------------------------------------------------------------------
-- Character snapshot
------------------------------------------------------------------------
local SLOT_IDS = { 1,2,3,5,6,7,8,9,10,11,12,13,14,15,16,17,18 }

------------------------------------------------------------------------
-- Equipment sets. Scoring a healing item against the damage gear you happen to
-- be wearing is the wrong comparison, so each profile is judged against the set
-- saved for it. Grouped behind one name: Lua allows only 200 locals per file.
------------------------------------------------------------------------
local Sets = {}
do
  local SET_HINT = {
    healing    = { "heal", "resto", "holy" },
    holypaladin = { "heal", "holy" },
    restodruid = { "heal", "resto" },
    retribution = { "ret", "dps", "damage", "dmg" },
    balance    = { "balance", "boomkin", "moonkin", "dps", "damage", "dmg" },
    holypriest = { "heal", "holy" },
    discipline = { "heal", "disc", "shield" },
    -- before the name's "priest", which would also match a set called "Priest heal"
    shadow     = { "shadow", "dps", "damage", "dmg" },
    enhtank    = { "tank", "prot", "def", "shield" },
    protection = { "tank", "prot", "def", "shield" },
    protpaladin = { "tank", "prot", "def", "shield" },
    -- before the name's "warrior", which would also match a set called "Warrior tank"
    fury       = { "fury", "dps", "damage", "dmg" },
    bear       = { "tank", "bear", "def" },
    assassination = { "assa", "mutilate", "dps", "damage", "dmg" },
    subtlety   = { "sub", "hemo", "dps", "damage", "dmg" },
    arms       = { "arms", "dps", "damage", "dmg" },
  }
  local DMG_HINT = { "dps", "damage", "dmg" }
  -- item IDs from a set that the client had not loaded yet. GET_ITEM_INFO_RECEIVED fires
  -- for every item the game loads anywhere, so only these are worth re-scoring for.
  Sets.pending = {}

  function Sets.Awaited(id)
    if not id or not Sets.pending[id] then return false end
    Sets.pending[id] = nil
    return true
  end

  function Sets.All()
    local out = {}
    local E = C_EquipmentSet
    if not E or not E.GetEquipmentSetIDs then return out end
    local ok, ids = pcall(E.GetEquipmentSetIDs)
    if not ok or type(ids) ~= "table" then return out end
    for _, id in ipairs(ids) do
      local ok2, nm = pcall(E.GetEquipmentSetInfo, id)
      if ok2 and type(nm) == "string" then out[#out + 1] = { id = id, name = nm, low = nm:lower() } end
    end
    return out
  end

  -- which set a profile is judged against: your choice first, else a name match
  function Sets.For(key)
    local all = Sets.All()
    if #all == 0 then return nil end
    local mine = DB.sets and DB.sets[CharKey()]
    local want = mine and mine[key]
    if want then
      for _, e in ipairs(all) do if e.low == want:lower() then return e end end
      return nil
    end
    local prof = PROFILES[key]
    local hints = {}
    for _, h in ipairs(SET_HINT[key] or {}) do hints[#hints + 1] = h end
    if prof then
      for word in prof.name:lower():gmatch("%a+") do
        if #word > 3 and word ~= "mage" then hints[#hints + 1] = word end
      end
      if not prof.tank and not prof.healing then
        for _, h in ipairs(DMG_HINT) do hints[#hints + 1] = h end
      end
    end
    for _, h in ipairs(hints) do
      for _, e in ipairs(all) do if e.low:find(h, 1, true) then return e end end
    end
    return nil
  end

  local function BaseID(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
  end

  -- Where the set's item actually sits, as a real link. This matters more than it looks:
  -- a link built from a bare item ID is the BASE item, so a random suffix ("of the
  -- Channeler") and everything it grants is silently dropped, and the set is scored as a
  -- much weaker item than the one you own.
  local function LinkAt(loc)
    -- Decoded here, not with EquipmentManager_UnpackLocation: that helper lives in the
    -- Wrath FrameXML and does not exist on this (Vanilla) client, so relying on it lost
    -- every set item in your bags. Layout (same on every client): flag bits PLAYER
    -- 0x100000, BAGS 0x200000, BANK 0x400000; below them bag << 8 | slot.
    if type(loc) ~= "number" or loc < 0 then return nil end
    local function flag(f) return math.floor(loc / f) % 2 == 1 end
    local player, bags, bank = flag(0x100000), flag(0x200000), flag(0x400000)
    local v = loc % 0x100000
    local bag, slot = math.floor(v / 256), v % 256
    if not bags then slot = v end
    if bags and bank then bag = bag + (ITEM_INVENTORY_BANK_BAG_OFFSET or NUM_BAG_SLOTS or 4) end
    if bags then
      local get = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
      if get then
        local ok2, l = pcall(get, bag, slot)
        if ok2 and l then return l end
      end
    elseif (player or bank) and slot then
      local ok2, l = pcall(GetInventoryItemLink, "player", slot)
      if ok2 and l then return l end
    end
    return nil
  end

  -- slot -> item link for that set
  function Sets.Gear(setID)
    local E = C_EquipmentSet
    if not E or not E.GetItemIDs then return nil end
    local ok, ids = pcall(E.GetItemIDs, setID)
    if not ok or type(ids) ~= "table" then return nil end
    local locs
    if E.GetItemLocations then
      local ok2, l = pcall(E.GetItemLocations, setID)
      if ok2 and type(l) == "table" then locs = l end
    end
    local out, any, missing = {}, false, 0
    for slot, id in pairs(ids) do
      if type(slot) == "number" and type(id) == "number" and id > 0 then
        -- the real item first, suffix and all: where the set says it is, and failing that
        -- the slot it is already in, which is the same item when the set is worn
        local link = locs and LinkAt(locs[slot]) or nil
        if not link then
          local worn = GetInventoryItemLink("player", slot)
          if worn and BaseID(worn) == id then link = worn end
        end
        -- no location to go on: the copy in your bags is still the real item, suffix included
        if not link then
          local CC = C_Container
          local num = (CC and CC.GetContainerNumSlots) or GetContainerNumSlots
          local get = (CC and CC.GetContainerItemLink) or GetContainerItemLink
          for bg = 0, (num and get) and (NUM_BAG_SLOTS or 4) or -1 do
            local okN, n = pcall(num, bg)
            for s = 1, (okN and type(n) == "number") and n or 0 do
              local okL, l = pcall(get, bg, s)
              if okL and l and BaseID(l) == id then link = l; break end
            end
            if link then break end
          end
        end
        if not link then local _, l = GetItemInfo(id); link = l end
        if link then
          out[slot] = link; any = true
        else
          -- the item is in the bank or has not been seen this session, so the client has
          -- no data for it. Ask for it; GET_ITEM_INFO_RECEIVED drops the caches and the
          -- next hover is right. Until then the slot is reported, never quietly filled
          -- from what you are wearing.
          missing = missing + 1
          Sets.pending[id] = true
          if C_Item and C_Item.RequestLoadItemDataByID then
            pcall(C_Item.RequestLoadItemDataByID, id)
          end
        end
      end
    end
    if not any then return nil, missing end
    return out, missing
  end

  -- a slot the set doesn't name falls back to what you are wearing, which is what
  -- the game would leave there anyway
  function Sets.Link(slot, gear)
    return (gear and gear[slot]) or GetInventoryItemLink("player", slot)
  end
end

local function GetChar(prof, gear)
  local c = { t = TalentRankAdj }
  -- In combat the client hands the character sheet back as secret numbers, which throw
  -- on any arithmetic or comparison. Each reading goes through num(): a clean number is
  -- remembered, a secret one is replaced by the last clean reading of the same thing.
  local last = CalHook.sheet or {}
  CalHook.sheet = last
  local function num(k, v)
    if issecretvalue and issecretvalue(v) then return last[k] end
    if type(v) == "number" then last[k] = v end
    return v
  end
  c.gear = gear
  c.level = num("level", UnitLevel("player"))
  local base, pos, neg = UnitAttackPower("player")
  base, pos, neg = num("apB", base), num("apP", pos), num("apN", neg)
  c.ap = (base or 0) + (pos or 0) + (neg or 0)
  c.heal = 0
  if GetSpellBonusHealing then
    local ok, v = pcall(GetSpellBonusHealing)
    if ok then v = num("heal", v) end
    if ok and type(v) == "number" then c.heal = v end
  end
  c.sp = 0
  if GetSpellBonusDamage then
    local ok, v = pcall(GetSpellBonusDamage, prof.spSchool or 2)
    if ok then v = num("sp" .. (prof.spSchool or 2), v) end
    if ok and v then c.sp = v end
  end
  c.rap = 0
  if UnitRangedAttackPower then
    local ok, b2, p2, n2 = pcall(UnitRangedAttackPower, "player")
    if ok then b2, p2, n2 = num("rapB", b2), num("rapP", p2), num("rapN", n2) end
    if ok and b2 then c.rap = b2 + (p2 or 0) + (n2 or 0) end
  end
  local rl = Sets.Link(18, gear)
  local rSt = rl and ParseItem(rl)
  c.rdps = (rSt and rSt.wdps) or 0
  local al = Sets.Link(0, gear)
  local aSt = al and ParseItem(al)
  c.ammodps = (aSt and aSt.ammodps) or 0
  local mh = Sets.Link(16, gear)
  local oh = Sets.Link(17, gear)
  local mhSt = mh and ParseItem(mh)
  local ohSt = oh and ParseItem(oh)
  c.wdps = (mhSt and mhSt.wdps) or 0
  c.ohdps = (ohSt and ohSt.wdps) or 0
  c.dualWield = c.ohdps > 0
  c.shield = gear and ((ohSt and ohSt.blockv ~= nil) or false) or ((not gear) and ShieldEquipped()) or false
  c.blockValue = (c.shield and ohSt and ohSt.blockv) or 0
  -- total block value (shield + Strength + gear) and defense skill, for warriors
  if c.shield and GetShieldBlock then
    local ok, v = pcall(GetShieldBlock)
    if ok then v = num("blockTotal", v) end
    if ok and type(v) == "number" and v > 0 then c.blockTotal = v end
  end
  if UnitDefense then
    local ok, b, m = pcall(UnitDefense, "player")
    if ok then b, m = num("defB", b), num("defM", m) end
    if ok and type(b) == "number" then c.defense = b + (type(m) == "number" and m or 0) end
  end
  c.hp = num("hp", UnitHealthMax and UnitHealthMax("player")) or 0
  if UnitArmor then
    local ok, _, eff = pcall(UnitArmor, "player")
    if ok then eff = num("armor", eff) end
    c.armor = ok and eff or 0
  end
  local function pct(f)
    if not f then return 0 end
    local ok, v = pcall(f)
    if ok then v = num(f, v) end
    return (ok and v) or 0
  end
  c.dodge, c.parry, c.block = pct(GetDodgeChance), pct(GetParryChance), pct(GetBlockChance)
  c.cal = CalHook.For(prof.key)
  -- crit you already have (Forever: one crit chance for melee, ranged and spells)
  c.crit = pct(GetCritChance)
  if prof.unit == "spell power" and GetSpellCritChance then
    local ok, v = pcall(GetSpellCritChance, prof.spSchool or 2)
    if ok then v = num("scrit" .. (prof.spSchool or 2), v) end
    if ok and type(v) == "number" and v > c.crit then c.crit = v end
  end
  if c.crit <= 0 then c.crit = 5 + c.level / 6 end

  -- The character sheet describes the gear you have on. For another set, move the
  -- stats that items state outright; see the note in CharFor for what is left alone.
  if gear then
    local d = { sp = 0, heal = 0, armor = 0, sta = 0, ap = 0, str = 0, agi = 0, int = 0, critp = 0, critr = 0 }
    for _, sl in ipairs(SLOT_IDS) do
      local a2 = Sets.Link(sl, gear)
      local b2 = GetInventoryItemLink("player", sl)
      if a2 ~= b2 then
        local A2 = (a2 and ParseItem(a2)) or {}
        local B2 = (b2 and ParseItem(b2)) or {}
        for k in pairs(d) do d[k] = d[k] + ((A2[k] or 0) - (B2[k] or 0)) end
      end
    end
    local hpPer = 10
    if UnitHPPerStamina then
      local ok, v = pcall(UnitHPPerStamina, "player")
      if ok then v = num("hpPer", v) end
      if ok and type(v) == "number" and v > 0 then hpPer = v end
    end
    c.sp = math.max(0, c.sp + d.sp)
    c.heal = math.max(0, (c.heal or 0) + d.heal + d.sp)
    c.armor = math.max(0, (c.armor or 0) + d.armor)
    c.hp = math.max(1, (c.hp or 0) + d.sta * hpPer)
    c.ap = math.max(0, c.ap + d.ap)
    -- Crit from the set: what the items state outright, plus what their Agility or
    -- Intellect buys at this class's rate. A caster profile reads its crit off Intellect
    -- and a physical one off Agility, which is the same split the game makes.
    local critAdd = d.critp + d.critr / ratingPer(14, c.level)
    local cp = CRIT_PER[prof.class]
    if cp then
      if prof.unit == "spell power" and cp.int then
        critAdd = critAdd + d.int / ratingPer(cp.int, c.level)
      elseif cp.agi then
        critAdd = critAdd + d.agi / ratingPer(cp.agi, c.level)
      end
    end
    c.crit = math.max(0, c.crit + critAdd)
    c.gearDelta = d
  end

  local _, race = UnitRace("player")
  c.race = race
  c.hitNow = ((race == "Dwarf") and 1 or 0) + (prof.talentHit and prof.talentHit(c) or 0)
  c.expNow = prof.talentExp and prof.talentExp(c) or 0
  local gearDef, gearBV = 0, 0
  for _, s in ipairs(SLOT_IDS) do
    local l = Sets.Link(s, gear)
    local st = l and ParseItem(l)
    c.hitNow = c.hitNow + ItemHitPct(st, c.level)
    c.expNow = c.expNow + ItemExpPct(st, c.level)
    if st then gearDef = gearDef + (st.def or 0) + (st.defr or 0) end
    if st and st.blockv and s ~= 17 then gearBV = gearBV + st.blockv end
  end
  if gear then c.defense = nil; c.blockTotal = nil end   -- the sheet describes worn gear, not this set
  if not c.defense then c.defense = 5 * c.level + gearDef + 4 * c.t("Anticipation") end
  if c.shield and not c.blockTotal then
    local str = num("str", UnitStat and select(2, UnitStat("player", 1)) or 0)
    -- Strength adds block value for warriors and paladins (20 Strength = 1)
    c.blockTotal = c.blockValue + gearBV + ((prof.class == "WARRIOR" or prof.class == "PALADIN") and (str or 0) / 20 or 0)
  end
  return c
end

local Weights
do -- scoped: only Weights reads these (main chunk's 200-local cap, see CLAUDE.md)
  local MAGIC = { "Nature", "Fire", "Frost", "Shadow", "Arcane" }
  function Weights(key, prof, c)
    local cal = c.cal
    -- how much mana matters: measured from your own play unless you set it yourself
    local manaW, manaAuto = DB.manaCare, false
    if cal and cal.care and DB.manaAuto ~= false then manaW, manaAuto = cal.care, true end
    c.manaUsed, c.manaAuto = manaW, manaAuto
    local w, D, x = prof.weights(c, manaW)
    c.calNotes = nil
    if cal then
      local notes = {}
      if manaAuto then
        notes[#notes + 1] = { "How much mana limits you", DB.manaCare / 0.03, cal.care / 0.03, manaW / 0.03 }
      end
      for _, b in ipairs({ { "Shield Block", 0.7 }, { "Holy Shield", 0.75 }, { "Flurry", 0.6 }, { "Heating Up", 0.5 }, { "Fingers of Frost", 0.15 }, { "Lightning Shield", 0.5 } }) do
        local u = cal.buffs and cal.buffs[b[1]]
        -- a profile that works out its own uptime (Fury's Flurry follows crit) reports it as x.<name>
        local model = (b[1] == "Flurry" and x and x.flurry) or b[2]
        if u and math.abs(u - model) >= 0.05 then
          notes[#notes + 1] = { b[1] .. " up", model, u, Mix(model, u, cal.b or 0) }
        end
      end
      if cal.healScales and prof.healing and cal.healScales < 0.995 then
        notes[#notes + 1] = { "Healing that grows with your gear", 1, cal.healScales, cal.healScales }
      end
      -- which school your spell damage really is
      if cal.schools and not prof.tank and (w.sp or 0) > 0 then
        for _, S in ipairs(MAGIC) do
          local k = "sp_" .. S
          local model, meas = (w[k] or 0) / w.sp, cal.schools[S] or 0
          if model > 0 or meas > 0.005 then
            local used = Mix(model, meas, cal.b)
            w[k] = w.sp * used
            if math.abs(meas - model) >= 0.02 then notes[#notes + 1] = { S .. " share of your spell damage", model, meas, used } end
          end
        end
      end
      -- a warlock's demon: its damage doesn't grow with your gear, so every item is a smaller % of the total
      -- (a profile that prices its demon itself, petInD, blends the measured share into its own mix)
      if prof.class == "WARLOCK" and cal.pet and cal.pet > 0.005 then
        local model = (prof.petInD and x and x.pet) or 0
        local used = Mix(model, cal.pet, cal.b)
        if not prof.petInD then D = D / (1 - math.min(used, 0.8)) end
        notes[#notes + 1] = { "Demon's share of your damage", model, cal.pet, used }
      end
      if x and x.model and cal.spell then notes[#notes + 1] = { "Spells' share of your damage", x.model, cal.spell, x.spell } end
      if prof.petShare and cal.pet then
        local model = prof.petShare(c)
        if model > 0 then notes[#notes + 1] = { "Pet's share of your damage", model, cal.pet, Mix(model, cal.pet, cal.b) } end
      end
      c.calNotes = notes
    end
    if c.race == "Human" and w.spi then w.spi = w.spi * 1.1 end
    if c.race == "Gnome" and w.int then w.int = w.int + 15 * DB.manaCare * 0.05 end
    for k, v in pairs(DB.overrides[key] or {}) do w[k] = v end
    return w, D
  end
end

------------------------------------------------------------------------
-- Valuing an item in a slot
------------------------------------------------------------------------
local SKIP = { _proc = true, _raw = true, _req = true, _cond = true, _classes = true, hitp = true, hitr = true, expp = true, expr = true }

local function CappedGain(itemPct, wornPct, nowPct, cap)
  local rest = nowPct - wornPct
  local gain = math.min(cap, rest + itemPct) - rest
  if gain < 0 then gain = 0 end
  if gain > itemPct then gain = itemPct end
  return gain
end

local function ItemDef(st) return st and ((st.def or 0) + (st.defr or 0)) or 0 end
local function ItemValue(st, worn, c, w, prof, slot, hitCap, expCap)
  local total, parts = 0, {}
  local defCap = w.defcap and select(3, Caps(prof.key, prof)) or 0
  for k, v in pairs(st) do
    if type(v) == "number" and not SKIP[k] and not (w.defcap and (k == "def" or k == "defr")) then
      local wk = w[k]
      if k == "wdps" then
        if slot == 17 then wk = w.ohdps or 0
        elseif slot == 18 then wk = w.rangeddps or w.wanddps or 0 end
      end
      if wk then
        local val = v * wk
        total = total + val
        parts[k] = (parts[k] or 0) + val
      end
    end
  end
  local itemHit, wornHit = ItemHitPct(st, c.level), ItemHitPct(worn, c.level)
  local hitGain = CappedGain(itemHit, wornHit, c.hitNow, hitCap)
  local hitVal = hitGain * (w.hitp or 0)
  local soft = prof.softHit
  if type(soft) == "function" then soft = soft(c) elseif soft and not c.dualWield then soft = nil end
  if soft then
    local extraCap = hitCap + soft.extra
    local softGain = CappedGain(itemHit, wornHit, c.hitNow, extraCap) - hitGain
    hitVal = hitVal + math.max(softGain, 0) * (w.hitp or 0) * soft.factor
  end
  parts.hit = hitVal
  parts.exp = CappedGain(ItemExpPct(st, c.level), ItemExpPct(worn, c.level), c.expNow, expCap) * (w.expp or 0)
  total = total + parts.hit + parts.exp
  if w.defcap then
    -- defense: full value up to the crit cap, then only its avoidance
    local d = ItemDef(st)
    local under = CappedGain(d, ItemDef(worn), c.defense or 0, defCap)
    parts.def = under * w.defcap + (d - under) * (w.def or 0)
    total = total + parts.def
  end
  return total, parts
end

-- what a stat difference does, e.g. "+4 Agility (+0.20% crit)"
local function Describe(k, a, b, c, prof)
  local function diff(key) return (a[key] or 0) - (b[key] or 0) end
  local L = c.level
  local n = diff(k)
  if k == "rap" then return string.format("%+d Ranged Attack Power", n) end
  if k == "ammodps" then return string.format("%+.1f ammo DPS", n) end
  if k:match("^sp_") then return string.format("%+d %s spell damage", n, k:sub(4))
  elseif k == "wdps" then
    if prof.weapons == "hunter" then return string.format("%+.1f weapon DPS", n) end
    return string.format("%+.1f weapon DPS", n)
  elseif k == "str" then
    local ap = n * (prof.unit == "Attack Power" and (prof.class == "ROGUE" and 1 or 2 * (prof.strMul and prof.strMul(c) or 1)) or 0)
    if ap ~= 0 then return string.format("%+d Strength (%+d AP)", n, math.floor(ap + 0.5)) end
    return string.format("%+d Strength", n)
  elseif k == "agi" then
    local parts = {}
    if prof.agiAP then parts[#parts + 1] = string.format("%+d %s", math.floor(n * prof.agiAP + 0.5), prof.apLabel or "AP") end
    if prof.agiRAP then parts[#parts + 1] = string.format("%+d ranged AP", math.floor(n * prof.agiRAP + 0.5)) end
    if prof.agiCrit then parts[#parts + 1] = string.format("%+.2f%% crit", n / prof.agiCrit) end
    if #parts > 0 then return string.format("%+d Agility (%s)", n, table.concat(parts, ", ")) end
    return string.format("%+d Agility", n)
  elseif k == "int" then
    local parts = {}
    if prof.intAP and prof.intAP(c) > 0 then parts[#parts + 1] = string.format("%+d %s", math.floor(n * prof.intAP(c) + 0.5), prof.intAPLabel or prof.apLabel or "AP") end
    if prof.intSP and prof.intSP(c) > 0 then parts[#parts + 1] = string.format("%+d spell damage", math.floor(n * prof.intSP(c) + 0.5)) end
    parts[#parts + 1] = string.format("%+d mana", n * 15)
    if prof.intCrit and prof.unit == "spell power" then parts[#parts + 1] = string.format("%+.2f%% spell crit", n / prof.intCrit) end
    return string.format("%+d Intellect (%s)", n, table.concat(parts, ", "))
  elseif k == "critr" then return string.format("%+d crit rating (%+.2f%% crit)", n, n / ratingPer(14, L))
  elseif k == "critp" then return string.format("%+.1f%% crit", n)
  elseif k == "haster" then return string.format("%+d haste rating (%+.2f%% haste)", n, n / ratingPer(10, L))
  elseif k == "hit" then return string.format("%+.2f%% hit (counted up to cap)", ItemHitPct(a, L) - ItemHitPct(b, L))
  elseif k == "exp" then return string.format("%+.2f%% expertise (counted up to cap)", ItemExpPct(a, L) - ItemExpPct(b, L))
  elseif k == "ap" then return string.format("%+d Attack Power", n)
  elseif k == "sp" then return string.format("%+d spell damage", n)
  elseif k == "sta" then return string.format("%+d Stamina", n)
  elseif k == "spi" then return string.format("%+d Spirit", n)
  elseif k == "mp5" then return string.format("%+d mana per 5", n)
  elseif k == "armor" then return string.format("%+d armor", n)
  elseif k == "pierce" then return string.format("%+d spell pierce", n)
  elseif k == "dodgep" then return string.format("%+.1f%% dodge", n)
  elseif k == "parryp" then return string.format("%+.1f%% parry", n)
  elseif k == "blockp" then return string.format("%+.1f%% block", n)
  elseif k == "blockv" then return string.format("%+d block value", n)
  elseif k == "def" then return string.format("%+d defense", n)
  elseif k == "dodger" then return string.format("%+d dodge rating (%+.2f%% dodge)", n, n / ratingPer(12, L))
  elseif k == "parryr" then return string.format("%+d parry rating (%+.2f%% parry)", n, n / ratingPer(15, L))
  elseif k == "blockr" then return string.format("%+d block rating (%+.2f%% block)", n, n / ratingPer(5, L))
  elseif k == "defr" then return string.format("%+d defense", n)
  end
  return k
end

------------------------------------------------------------------------
-- Tooltip
------------------------------------------------------------------------
local ARMOR_SLOTS = {
  INVTYPE_HEAD={1}, INVTYPE_NECK={2}, INVTYPE_SHOULDER={3}, INVTYPE_CHEST={5},
  INVTYPE_ROBE={5}, INVTYPE_WAIST={6}, INVTYPE_LEGS={7}, INVTYPE_FEET={8},
  INVTYPE_WRIST={9}, INVTYPE_HAND={10}, INVTYPE_FINGER={11,12},
  INVTYPE_TRINKET={13,14}, INVTYPE_CLOAK={15},
  INVTYPE_RELIC={18}, INVTYPE_RANGED={18}, INVTYPE_RANGEDRIGHT={18}, INVTYPE_THROWN={18},
  INVTYPE_AMMO={0},
}
local WEAPON_KIND = {
  INVTYPE_2HWEAPON = "2h", INVTYPE_WEAPON = "1h", INVTYPE_WEAPONMAINHAND = "mh",
  INVTYPE_WEAPONOFFHAND = "oh", INVTYPE_SHIELD = "oh", INVTYPE_HOLDABLE = "oh",
}
-- weapon / off-hand subtypes each class can equip (GetItemInfo subType, enUS)
local WEAPON_OK = {
  MAGE    = { ["Staves"]=1, ["Daggers"]=1, ["One-Handed Swords"]=1, ["Wands"]=1, ["Miscellaneous"]=1 },
  WARRIOR = { ["One-Handed Swords"]=1, ["Two-Handed Swords"]=1, ["One-Handed Maces"]=1, ["Two-Handed Maces"]=1,
              ["One-Handed Axes"]=1, ["Two-Handed Axes"]=1, ["Daggers"]=1, ["Fist Weapons"]=1, ["Polearms"]=1, ["Staves"]=1,
              ["Bows"]=1, ["Crossbows"]=1, ["Guns"]=1, ["Thrown"]=1, ["Shields"]=1, ["Miscellaneous"]=1 },
  SHAMAN  = { ["Staves"]=1, ["One-Handed Maces"]=1, ["Two-Handed Maces"]=1, ["One-Handed Axes"]=1,
              ["Two-Handed Axes"]=1, ["Daggers"]=1, ["Fist Weapons"]=1, ["Shields"]=1, ["Totems"]=1, ["Miscellaneous"]=1 },
  DRUID   = { ["Staves"]=1, ["One-Handed Maces"]=1, ["Two-Handed Maces"]=1, ["Daggers"]=1,
              ["Fist Weapons"]=1, ["Polearms"]=1, ["Idols"]=1, ["Miscellaneous"]=1 },
  ROGUE   = { ["Daggers"]=1, ["One-Handed Swords"]=1, ["One-Handed Maces"]=1, ["One-Handed Axes"]=1,
              ["Fist Weapons"]=1, ["Bows"]=1, ["Crossbows"]=1, ["Guns"]=1, ["Thrown"]=1, ["Miscellaneous"]=1 },
  WARLOCK = { ["Daggers"]=1, ["One-Handed Swords"]=1, ["Staves"]=1, ["Wands"]=1, ["Miscellaneous"]=1 },
  PALADIN = { ["One-Handed Swords"]=1, ["Two-Handed Swords"]=1, ["One-Handed Maces"]=1, ["Two-Handed Maces"]=1,
              ["One-Handed Axes"]=1, ["Two-Handed Axes"]=1, ["Polearms"]=1, ["Shields"]=1, ["Librams"]=1, ["Miscellaneous"]=1 },
  PRIEST  = { ["Daggers"]=1, ["One-Handed Maces"]=1, ["Staves"]=1, ["Wands"]=1, ["Miscellaneous"]=1 },
  HUNTER  = { ["Bows"]=1, ["Guns"]=1, ["Crossbows"]=1, ["Thrown"]=1, ["One-Handed Axes"]=1, ["Two-Handed Axes"]=1,
              ["One-Handed Swords"]=1, ["Two-Handed Swords"]=1, ["Polearms"]=1, ["Staves"]=1, ["Daggers"]=1,
              ["Fist Weapons"]=1, ["Miscellaneous"]=1, ["Arrow"]=1, ["Bullet"]=1 },
}

local ARMOR_OK = {
  MAGE = { Cloth = 1 },
  WARRIOR = { Cloth = 1, Leather = 1, Mail = 1, Plate = 40 },
  SHAMAN = { Cloth = 1, Leather = 1, Mail = 40 },
  DRUID = { Cloth = 1, Leather = 1 },
  ROGUE = { Cloth = 1, Leather = 1 },
  HUNTER = { Cloth = 1, Leather = 1, Mail = 40 },
  WARLOCK = { Cloth = 1 },
  PALADIN = { Cloth = 1, Leather = 1, Mail = 1, Plate = 40 },
  PRIEST = { Cloth = 1 },
}

-- returns list of slots to compare against, or nil + reason
local function SlotsFor(equipLoc, prof)
  if ARMOR_SLOTS[equipLoc] then return ARMOR_SLOTS[equipLoc] end
  local kind = WEAPON_KIND[equipLoc]
  if not kind then return nil end
  -- a two-hander and a one-hander + off-hand are rival layouts, so neither is "skipped"
  -- any more: the layout comparison in CompareItem weighs them against each other
  if prof.weapons == "2h" then
    if kind == "2h" then return { 16 } end
    if kind == "oh" then return { 17 } end
    return { 16 }
  elseif prof.weapons == "tank" then
    if kind == "2h" then return { 16 } end
    if equipLoc == "INVTYPE_SHIELD" then return { 17 } end
    if kind == "oh" then return { 17 } end
    return { 16 }
  elseif prof.weapons == "hunter" then
    if kind == "2h" or kind == "mh" then return { 16 } end
    if kind == "1h" then return { 16, 17 } end
    return { 17 }
  elseif prof.weapons == "dual" then
    if kind == "2h" then return { 16 } end
    if kind == "1h" then return { 16, 17 } end
    if kind == "mh" then return { 16 } end
    return { 17 }
  else -- caster / any
    if kind == "2h" then return { 16 } end
    if kind == "oh" then return { 17 } end
    return { 16 }
  end
end

local function color(d)
  if d > 0.05 then return "|cff6fd17a" elseif d < -0.05 then return "|cffe3725f" end
  return "|cffe6c36a"
end

local IconOf
do -- scoped: only IconOf reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- Talent-tree icons, as shown at the top of each tree in the talent window
  -- (verified against the WoW Forever talent calculator).
  local function TreeIcon(prof) return "Interface\\Icons\\" .. prof.icon end
  function IconOf(prof)
    if not prof then return "" end
    return "|T" .. TreeIcon(prof) .. ":16:16:0:0|t"
  end
end
-- "GearMeter (<icon> Feral Cat)": one header for the item tooltip and the bag-upgrades
-- window. With tt it adds a blank line and the header; without, it only returns the text.
local function Header(tt, prof)
  local text = "|cffe6c36aGearMeter|r |cff999999(" .. IconOf(prof) .. " " .. prof.name .. ")|r"
  if tt then
    tt:AddLine(" ")
    tt:AddLine(text)
  end
  return text
end

-- Every profile this class has, in display order
local function ClassProfiles()
  local _, class = UnitClass("player")
  local list = {}
  for _, k in ipairs(ORDER) do
    local pr = PROFILES[k]
    if pr and pr.class == class then list[#list + 1] = k end
  end
  return list
end

-- Breakdown panel: a small tooltip under the hovered one, shown while Shift is held
local bd = CreateFrame("GameTooltip", "GearMeterBreakdownTip", UIParent, "GameTooltipTemplate")
-- At the default strata an ordinary window - the quest log, the map - draws straight
-- through this panel and leaves it a washed-out ghost. Tooltips belong on top.
pcall(bd.SetFrameStrata, bd, "TOOLTIP")
local bdRows, bdOwner, bdBuilt, bdProf, bdLink, bdAnySet
local CompareRef   -- set once CompareItem exists, further down
local function SetBreakdown(owner, rows, prof, link)
  bdOwner, bdRows, bdProf, bdLink, bdBuilt = owner, rows, prof, link, false
  bd:Hide()
end
-- Make the panel exactly as wide as the tooltip it hangs under (it used to size to its own
-- longest row and stick out past it), wrapping any row that no longer fits, then take the
-- height from the wrapped lines. The game re-fits a tooltip to its text on Show, so this
-- runs after Show and again whenever the owner's width changes.
bd.GMSync = function()
  local w = bdOwner and bdOwner.GetWidth and bdOwner:GetWidth()
  if not w or w < 60 then return end
  -- widths are in each frame's own scale; carry the owner's width over to ours
  local os_, bs = bdOwner.GetEffectiveScale and bdOwner:GetEffectiveScale(), bd:GetEffectiveScale()
  if os_ and bs and bs > 0 then w = w * os_ / bs end
  bd.gmWidth = bdOwner:GetWidth()
  bd:SetWidth(w)
  local h = 20
  for i = 1, bd:NumLines() or 0 do
    local l, r = _G["GearMeterBreakdownTipTextLeft" .. i], _G["GearMeterBreakdownTipTextRight" .. i]
    if l then
      local hasR = r and r:IsShown() and (r:GetText() or "") ~= ""
      local rw = hasR and (r:GetStringWidth() or 0) + 12 or 0
      -- The game placed the value for the panel's natural (wider) size, so after the
      -- narrowing above it hung outside the right edge (#146). Pin it to the edge.
      if hasR and r.ClearAllPoints then
        r:ClearAllPoints()
        r:SetPoint("TOP", l, "TOP", 0, 0)
        r:SetPoint("RIGHT", bd, "RIGHT", -10, 0)
        if r.SetJustifyH then r:SetJustifyH("RIGHT") end
      end
      l:SetWidth(math.max(40, w - 20 - rw))
      if l.SetWordWrap then l:SetWordWrap(true) end
      h = h + math.max(l:GetStringHeight() or 0, (r and r:IsShown()) and r:GetStringHeight() or 0) + 2
    end
  end
  bd:SetHeight(h)
end
-- Put the panel where it covers neither the item tooltip nor the game's comparison tooltips
-- (#158): below the lowest of them if the panel fits above the screen's bottom edge, else
-- above the highest if it fits under the top edge, else beside them. Runs after the lines
-- are added, since the height is only known then.
bd.GMPlace = function()
  local function geo(f)
    if not (f and f.IsShown and f:IsShown() and f.GetLeft) then return end
    local l, b = f:GetLeft(), f:GetBottom()
    if not (l and b) then return end
    local r = f.GetRight and f:GetRight() or nil
    local t = f.GetTop and f:GetTop() or nil
    return l, b, r, t
  end
  local left, bottom, right, top, minLeft
  local l, b, r, t = geo(bdOwner)
  if not l then return end   -- no geometry: keep the fallback anchor under the owner
  left, bottom, right, top = l, b, r, t
  minLeft = l
  for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3" }) do
    l, b, r, t = geo(_G[n])
    if l then
      minLeft, bottom = math.min(minLeft, l), math.min(bottom, b)
      if r then right = math.max(right or r, r) end
      if t then top = math.max(top or t, t) end
    end
  end
  local h = bd.GetHeight and bd:GetHeight() or 0
  local sh = UIParent.GetHeight and UIParent:GetHeight() or 0
  bd:ClearAllPoints()
  if bottom - 2 - h >= 0 or not top or sh <= 0 then
    bd:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, bottom - 2)
  elseif top + 2 + h <= sh then
    bd:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left, top + 2)
  else
    local ow = UIParent.GetWidth and UIParent:GetWidth() or 0
    local oTop = bdOwner.GetTop and bdOwner:GetTop() or top
    if right and ow > 0 and right + 2 + (bd:GetWidth() or 0) > ow then
      bd:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", minLeft - 2, oTop)
    elseif right then
      bd:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right + 2, oTop)
    else
      bd:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", minLeft - 2, oTop)
    end
  end
end
-- Pulled out of the OnUpdate below so it can be exercised directly
local function BuildBreakdown()
  bdAnySet = false
  bd.gmWidth = nil
  bd:SetOwner(bdOwner, "ANCHOR_NONE")
  bd:ClearAllPoints()
  -- Sit below EVERYTHING the game has put up, not just the item tooltip. When you hover a
  -- ring with both finger slots full, the game adds its own comparison tooltips beside the
  -- item; anchoring to the item alone put this panel underneath them, and they drew over
  -- its right-hand column so the other-profile scores were half hidden.
  -- Placement needs the panel's height, which is known only once the lines are in, so it
  -- happens at the end (bd.GMPlace); park it under the owner meanwhile.
  bd:SetPoint("TOPLEFT", bdOwner, "BOTTOMLEFT", 0, -2)
  -- and if something still lands on top of it, be the one on top
  bd:SetFrameStrata("TOOLTIP")
  bd:SetFrameLevel((bdOwner.GetFrameLevel and bdOwner:GetFrameLevel() or 0) + 10)
  bd:AddLine(IconOf(bdProf) .. " |cffe6c36aGearMeter breakdown|r")
  if #bdRows == 0 then bd:AddLine("|cff999999no stat differences|r") end
  for _, r in ipairs(bdRows) do
    bd:AddDoubleLine(r[3], string.format("%s%+.1f|r", color(r[2]), r[2]), .9, .9, .9)
  end
  -- the item's effects the score can't read, so it's clear what the number leaves out (#147)
  local st = bdLink and ParseItem(bdLink)
  if st and st._unscored and #st._unscored > 0 then
    bd:AddLine(" ")
    bd:AddLine("|cffe6c36aNot counted in the score|r")
    for _, t in ipairs(st._unscored) do bd:AddLine("|cff999999" .. t .. "|r", nil, nil, nil, true) end
  end
  -- the same item judged by your class's other profiles, so switching isn't needed
  if bdLink and CompareRef then
    local head = false
    for _, k in ipairs(ClassProfiles()) do
      if k ~= (bdProf and bdProf.key) then
        local pr = PROFILES[k]
        local r = CompareRef(bdLink, k)
        if r and r.set then bdAnySet = true end
        if not head then
          bd:AddLine(" ")
          bd:AddLine("|cffe6c36aThe same item on your other profiles|r")
          head = true
        end
        if r and r.best then
          bd:AddDoubleLine(IconOf(pr) .. " " .. pr.name
            .. ((r.set and not r.onYou) and (" |cff999999vs " .. r.set.name .. "|r") or ""),
            string.format("%s%+.1f%%|r", color(r.best), r.pct), .9, .9, .9)
        else
          bd:AddDoubleLine(IconOf(pr) .. " " .. pr.name, "|cff999999not usable here|r", .9, .9, .9)
        end
      end
    end
  end
  if bdAnySet then
    bd:AddLine(" ")
    bd:AddLine("|cff999999Each profile is judged against its own equipment set where you have one.|r")
  end
  bd:Show()
  bd.GMSync()
  bd.GMPlace()
end

local watcher = CreateFrame("Frame")
bd.GMTick = function()
  local show = bdOwner and bdRows and bdOwner:IsShown() and IsShiftKeyDown()
  if show then
    if not bdBuilt then BuildBreakdown(); bdBuilt = true
    elseif bdOwner.GetWidth and bdOwner:GetWidth() ~= bd.gmWidth then bd.GMSync(); bd.GMPlace() end
  elseif bd:IsShown() then
    bd:Hide(); bdBuilt = false
  end
end
watcher:SetScript("OnUpdate", bd.GMTick)

local STAT_NAMES = {
  wdps="Weapon DPS", ohdps="Off-hand DPS", wanddps="Wand DPS", rangeddps="Ranged weapon DPS",
  ammodps="Ammo DPS", rap="Ranged Attack Power", str="Strength", agi="Agility",
  int="Intellect", sta="Stamina", spi="Spirit", ap="Attack Power", sp="Spell damage",
  critp="Crit %", critr="Crit rating", hitp="Hit %", hitr="Hit rating", expp="Expertise %",
  expr="Expertise rating", haster="Haste rating", mp5="Mana per 5", pierce="Spell pierce", armor="Armor",
  sp_Shadow="Shadow damage", sp_Fire="Fire damage", sp_Nature="Nature damage", sp_Frost="Frost damage",
  sp_Arcane="Arcane damage", heal="Spell healing",
  def="Defense", defcap="Defense (below cap)", defr="Defense rating", dodgep="Dodge %", dodger="Dodge rating", parryp="Parry %",
  parryr="Parry rating", blockp="Block %", blockr="Block rating", blockv="Block value",
}
local STAT_ORDER = { "rangeddps","ammodps","wdps","ohdps","wanddps","rap","str","agi","int","ap","heal","sp","sp_Shadow","sp_Fire","sp_Nature",
  "sp_Frost","critr","critp","hitr","hitp","expr","expp","haster","sta","spi","mp5","pierce","armor",
  "defcap","def","defr","dodgep","dodger","parryp","parryr","blockp","blockr","blockv" }

-- Shared validity check used by the tooltip and the Explain tab.
-- Returns slots, equipLoc, wearNote  or  nil, message (message nil = stay silent).
local function CheckItem(link, prof)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local _, _, _, _, _, _, subType, _, equipLoc = getInfo(link)
  if not equipLoc or equipLoc == "" then return nil, nil, "not equippable" end
  local slots, reason = SlotsFor(equipLoc, prof)
  if not slots then
    if reason then return nil, reason, reason end
    return nil, nil, "this slot isn't compared"
  end
  local _, class = UnitClass("player")
  local armorOK = ARMOR_OK[class]
  local wearNote
  if armorOK and ARMOR_SLOTS[equipLoc] and ({ Cloth=1, Leather=1, Mail=1, Plate=1 })[subType] then
    local need = armorOK[subType]
    if not need then return nil, nil, "your class can't wear " .. subType end
    if need > 1 and UnitLevel("player") < need then
      wearNote = "can't wear " .. subType .. " until " .. need
    end
  end
  -- weapons the class can't equip (e.g. axes for warlocks)
  local wok = WEAPON_OK[class]
  if wok and (WEAPON_KIND[equipLoc] or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_RANGEDRIGHT"
      or equipLoc == "INVTYPE_THROWN" or equipLoc == "INVTYPE_RELIC") and subType and not wok[subType] then
    -- only skip when the subtype is a known weapon type, so unknown/new types still compare
    local known = false
    for _, list in pairs(WEAPON_OK) do if list[subType] then known = true end end
    for _, t in ipairs({ "Two-Handed Swords", "Polearms", "Bows", "Guns", "Crossbows", "Wands", "Librams", "Idols", "Totems", "Shields", "Fishing Poles" }) do
      if t == subType then known = true end
    end
    if known then return nil, nil, "your class can't use " .. subType end
  end
  -- the equipped item itself
  local key = ItemStringNoEnchant(link)
  for _, slot in ipairs(slots) do
    local wl = GetInventoryItemLink("player", slot)
    if wl and ItemStringNoEnchant(wl) == key then return nil, nil, "this item is already equipped" end
  end
  return slots, equipLoc, wearNote
end

-- Compare an item with what's equipped. Returns a result table, or nil + reason
-- (reason "silent" = say nothing).
local charCache = {}
-- bumped whenever gear changes, so the per-profile cache below lets go. Declared here
-- and not beside InvalidateUpgrades: CharFor has to close over the same variable.
local gearGen = 0
local function CharFor(key, prof)
  local e = charCache[key]
  local now = GetTime and GetTime() or 0
  if e and e.gen == gearGen and (now - e.at) < 10 then return e.c, e.w, e.D, e.hit, e.exp, e.set end
  local set = Sets.For(key)
  local gear, missing
  if set then gear, missing = Sets.Gear(set.id) end
  -- none of the set readable: fall back to worn gear whole rather than mixing the two,
  -- but remember the name so the panes can say why the numbers are not the set's
  local unread = (set and not gear) and set.name or nil
  if not gear then set = nil end
  local c = GetChar(prof, gear)
  local w, D = Weights(key, prof, c)
  -- Strength turns into Attack Power at a rate this profile already states, so a second
  -- pass can take the set's Strength into account. Agility, Intellect and crit are not
  -- re-derived: the character sheet is the only place they come from, so the weights for
  -- a set you are not wearing stay approximate. The item comparison itself is exact.
  if c.gearDelta and (w.ap or 0) > 0 and math.abs(c.gearDelta.str or 0) > 0.5 then
    local add = c.gearDelta.str * ((w.str or 0) / w.ap)
    if math.abs(add) > 0.5 then
      c.ap = math.max(0, c.ap + add)
      w, D = Weights(key, prof, c)
    end
  end
  local hit, expc = Caps(key, prof)
  c.setName = set and set.name or nil
  c.setMissing = (set and missing and missing > 0) and missing or nil
  c.setUnread = unread
  if set then set.missing = c.setMissing end
  charCache[key] = { gen = gearGen, at = now, c = c, w = w, D = D, hit = hit, exp = expc, set = set }
  return c, w, D, hit, expc, set
end

------------------------------------------------------------------------
-- Weapon layouts. A two-hander and a main-hand + off-hand are rival layouts, not rival
-- slots, so judging one item at a time gets it wrong in both directions: an off-hand
-- looks free while you are holding a staff, and a one-hander is never weighed against
-- the two-hander it would replace. This values a whole layout, and finds the partner
-- the other hand would need. One name at file scope, as Lua caps a chunk at 200 locals.
------------------------------------------------------------------------
local Pair = {}
do
  -- what the other hand can legally take. Forever's shaman tree has no Dual Wield, so
  -- for every profile but the dual-wield ones the partner is a shield or a held off-hand
  -- item, never a second weapon.
  local function canDual(prof)
    return prof.weapons == "dual" or prof.weapons == "hunter"
  end

  function Pair.Fits(link, want, prof)
    if not link then return false end
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local ok, _, _, _, _, _, _, subType, _, equipLoc = pcall(getInfo, link)
    if not ok or not equipLoc then return false end
    local kind = WEAPON_KIND[equipLoc]
    if not kind then return false end
    local wok = WEAPON_OK[select(2, UnitClass("player"))]
    if wok and subType and not wok[subType] and subType ~= "Shields" then return false end
    if want == "mh" then return kind == "mh" or kind == "1h" end
    if kind == "oh" then return true end
    return canDual(prof) and (kind == "1h" or kind == "mh")
  end

  -- every item that could fill the other hand, widest source first: what the bank held
  -- when you last had it open, then your bags, then what you already have on
  function Pair.Pool(want, prof)
    local out, seen = {}, {}
    local function add(link, where)
      if not link or seen[link] then return end
      seen[link] = true
      if Pair.Fits(link, want, prof) then out[#out + 1] = { link = link, where = where } end
    end
    local remembered = DB.bank and DB.bank[CharKey()]
    for _, l in ipairs(remembered or {}) do add(l, "bank") end
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local getLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    if numSlots and getLink then
      for bag = 0, 4 do
        local n = numSlots(bag) or 0
        for slot = 1, n do add(getLink(bag, slot), "bags") end
      end
    end
    for _, sl in ipairs({ 16, 17 }) do add(GetInventoryItemLink("player", sl), "equipped") end
    return out
  end

  -- remember the bank while it is open; the client cannot read it once it closes
  function Pair.RememberBank()
    local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local getLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
    if not (numSlots and getLink) then return end
    local out = {}
    local bags = { -1 }
    for b = 5, 11 do bags[#bags + 1] = b end
    for _, bag in ipairs(bags) do
      local n = numSlots(bag) or 0
      for slot = 1, n do
        local l = getLink(bag, slot)
        if l and WEAPON_KIND[select(9, (C_Item and C_Item.GetItemInfo or GetItemInfo)(l))] then
          out[#out + 1] = l
        end
      end
    end
    DB.bank = DB.bank or {}
    DB.bank[CharKey()] = out
  end

  -- one stat table for a whole layout. Off-hand weapon damage is its own weight, so it
  -- is moved to that key rather than added to the main hand's.
  function Pair.Stats(mh, oh)
    local t = {}
    for k, v in pairs(mh or {}) do
      if type(v) == "number" and k:sub(1, 1) ~= "_" then t[k] = (t[k] or 0) + v end
    end
    for k, v in pairs(oh or {}) do
      if type(v) == "number" and k:sub(1, 1) ~= "_" then
        local key = (k == "wdps") and "ohdps" or k
        t[key] = (t[key] or 0) + v
      end
    end
    if (mh and mh._proc) or (oh and oh._proc) then t._proc = true end
    return t
  end
end

local function CompareItem(link, forceKey)
  local key, prof = ActiveProfile()
  if forceKey then key, prof = forceKey, PROFILES[forceKey] end
  if not prof then return nil, "silent" end
  local slots, equipLoc, wearNote = CheckItem(link, prof)
  if not slots then
    if wearNote == "this item is already equipped" then return nil, "equipped", prof end
    -- armor or a weapon your class can't use: say so rather than nothing (#183)
    if wearNote and wearNote:find("^your class can't") then return nil, wearNote, prof end
    return nil, equipLoc or "silent", prof
  end
  local cand = ParseItem(link)
  if not cand then return nil, "notloaded" end
  -- "Classes: Paladin, Priest" and you are neither: no score, a note instead (#183)
  if cand._classes then
    local me, listed = (UnitClass("player") or ""):lower(), false
    -- English class names, as the tooltip lists them (the addon reads English tooltips)
    for nm in cand._classes:gmatch("[^,]+") do
      if nm:match("^%s*(.-)%s*$"):lower() == me then listed = true end
    end
    if not listed then return nil, "your class can't use this item", prof end
  end
  local c, w, D, hitCap, expCap, usedSet = CharFor(key, prof)
  local gear = c.gear

  local best, bestParts, bestWornParts, bestWornLink, bestWorn, bestSlot, bestOnYou, bestC
  local candKey = ItemStringNoEnchant(link)
  -- a ring, trinket or one-hander that is the set's item for one slot only ever replaces
  -- what is in that slot: in the other one the set already counts it
  if gear then
    for _, slot in ipairs(slots) do
      if gear[slot] and ItemStringNoEnchant(gear[slot]) == candKey then slots = { slot }; break end
    end
  end
  for _, slot in ipairs(slots) do
    local wornLink = Sets.Link(slot, gear)
    local cs, onYou = c, nil
    -- The hovered item IS the set's item for this slot (it waits in your bags while
    -- something else is worn): against itself it always reads 0%, so judge it against what
    -- you have on. The set's hit/expertise/defense include this item, so rebase them to the
    -- set with the worn item in its place (#182). The weights stay the set's (Strength to
    -- AP, crit), as everywhere else a set is judged; only the capped stats are rebased.
    if gear and gear[slot] and ItemStringNoEnchant(gear[slot]) == candKey then
      wornLink, onYou = GetInventoryItemLink("player", slot), true
    end
    local worn = (wornLink and ParseItem(wornLink)) or {}
    if onYou then
      cs = setmetatable({
        hitNow = c.hitNow - ItemHitPct(cand, c.level) + ItemHitPct(worn, c.level),
        expNow = c.expNow - ItemExpPct(cand, c.level) + ItemExpPct(worn, c.level),
        defense = (c.defense or 0) - ItemDef(cand) + ItemDef(worn),
      }, { __index = c })
    end
    local vNew, pNew = ItemValue(cand, worn, cs, w, prof, slot, hitCap, expCap)
    local vOld, pOld = ItemValue(worn, worn, cs, w, prof, slot, hitCap, expCap)
    if slot == 16 and WEAPON_KIND[equipLoc] == "2h" then -- 2H replaces both hands
      local oh = Sets.Link(17, gear)
      local ohSt = oh and ParseItem(oh)
      if ohSt then
        local v2, p2 = ItemValue(ohSt, ohSt, cs, w, prof, 17, hitCap, expCap)
        vOld = vOld + v2
        for k, v in pairs(p2) do pOld[k] = (pOld[k] or 0) + v end
      end
    end
    local d = vNew - vOld
    if not best or d > best then
      best, bestParts, bestWornParts, bestWornLink, bestWorn, bestSlot, bestOnYou, bestC = d, pNew, pOld, wornLink, worn, slot, onYou, cs
    end
  end
  -- Layout comparison. Taking a one-hander or an off-hand while a two-hander is in your
  -- hands costs you that two-hander and leaves the other hand to fill, which judging one
  -- slot at a time misses entirely: an off-hand scored against an empty slot 17 looks
  -- free. Price the whole layout instead, and find the partner the other hand needs.
  local pairInfo, descCand
  local kind = WEAPON_KIND[equipLoc]
  if kind and kind ~= "2h" and prof.weapons ~= "hunter" then
    local mhLink, ohLink = Sets.Link(16, gear), Sets.Link(17, gear)
    local mhSt = mhLink and ParseItem(mhLink)
    local twoHanded = mhSt and mhLink and WEAPON_KIND[select(9, ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(mhLink))] == "2h"
    if twoHanded then
      local want = (kind == "oh") and "mh" or "oh"
      local oldC = Pair.Stats(mhSt, ohLink and ParseItem(ohLink))
      local vOld, pOldL = ItemValue(oldC, oldC, c, w, prof, 16, hitCap, expCap)
      local bestP, bestPLink, bestPWhere, bestPParts, bestPStats
      for _, e in ipairs(Pair.Pool(want, prof)) do
        local st = ParseItem(e.link)
        if st then
          local mh = (want == "mh") and st or cand
          local oh = (want == "mh") and cand or st
          local newC = Pair.Stats(mh, oh)
          local vN, pN = ItemValue(newC, oldC, c, w, prof, 16, hitCap, expCap)
          if not bestP or (vN - vOld) > bestP then
            bestP, bestPLink, bestPWhere, bestPParts, bestPStats = vN - vOld, e.link, e.where, pN, newC
          end
        end
      end
      -- The hovered item with the other hand left bare. This is a real layout but almost
      -- never the one anyone would choose: for an off-hand it means walking around with
      -- no weapon. It is the fallback only when nothing can partner the item.
      local aloneNew = Pair.Stats((kind == "oh") and nil or cand, (kind == "oh") and cand or nil)
      local aN, aParts = ItemValue(aloneNew, oldC, c, w, prof, 16, hitCap, expCap)
      best, bestParts, bestWornParts, bestWornLink, bestWorn, bestOnYou, bestC = aN - vOld, aParts, pOldL, mhLink, mhSt, nil, c
      -- the breakdown lines describe the whole layout against the whole layout; comparing
      -- the hovered item alone would label a -8.4 weapon DPS change as -23.7
      descCand, bestWorn = aloneNew, oldC
      -- Score the realistic layout, win or lose: quoting the bare-handed number when a
      -- partner is sitting in your bags overstates the loss. The partner is always named
      -- below, loudly when it wins and quietly when it does not, so the figure is never
      -- one that silently assumes a swap you were not told about.
      if bestP and bestP > best then
        best, bestParts, descCand = bestP, bestPParts, bestPStats
        pairInfo = { link = bestPLink, where = bestPWhere, want = want, replaces = mhLink, wins = bestP > 0 }
      end
    end
  end

  local tooLow = cand._req and cand._req > c.level
  return {
    best = best, pct = best / D * 100, D = D, parts = bestParts, wornParts = bestWornParts,
    -- c is the character the score was taken against (rebased for onYou), so the breakdown's
    -- "x% of your cap" lines match the number above them
    wornLink = bestWornLink, worn = bestWorn, cand = cand, c = bestC or c, prof = prof,
    wearNote = wearNote, tooLow = tooLow, slot = bestSlot, set = usedSet, pair = pairInfo,
    descCand = descCand, onYou = bestOnYou,
  }
end

CompareRef = CompareItem

local DollSlotInfo -- set in the character pane section
local function AddCompare(tt, link)
  if not DB or not DB.enabled or not link then return end
  local r, reason, rprof = CompareItem(link)
  if not r and reason == "equipped" and rprof and DollSlotInfo then
    local ok, info, d = pcall(DollSlotInfo, link)
    if ok and info then
      Header(tt, rprof)
      tt:AddLine(string.format("Worth %.1f%% of your score (%.1f)%s", info.pct, info.score, info.weapon and " vs. fighting unarmed" or ""), 1, 1, 1)
      local up = d.ups[info.slot]
      -- verdict badge (replaces the old panel legend), placed directly above the
      -- "bag item beats it" line so the verdict and its reason read together.
      -- Colours match TIER_COL and the bag-upgrade green in the Doll section,
      -- repeated here because those are declared later in the file than this function.
      if up or info.tier == 1 then
        tt:AddLine("|cffc0473a! Upgrade|r")
      elseif info.tier == 2 then
        tt:AddLine("|T" .. "Interface\\Buttons\\UI-CheckBox-Check:14:14|t |cffd4a03aKeep|r")
      elseif info.tier == 3 then
        tt:AddLine("|T" .. "Interface\\RaidFrame\\ReadyCheck-Ready:14:14|t |cff4fbf5fKeep|r")
      end
      if up then tt:AddLine(string.format("|cff7fe08aa bag item beats it: %+.1f%%|r", up.pct)) end
      tt:Show()
      return
    end
  end
  if not r then
    if reason and reason ~= "silent" and reason ~= "notloaded" and reason ~= "equipped" and rprof then
      Header(tt, rprof)
      tt:AddLine("|cff999999" .. reason .. "|r")
      tt:Show()
    end
    return
  end
  local prof, c, cand = r.prof, r.c, r.cand
  local best, bestParts, bestWornParts, bestWornLink, bestWorn, wearNote =
    r.best, r.parts, r.wornParts, r.wornLink, r.worn, r.wearNote
  local pct = r.pct
  Header(tt, prof)
  local label = (best > 0.05 and "Upgrade") or (best < -0.05 and "Downgrade") or "Sidegrade"
  tt:AddLine(string.format("%s%s: %+.1f%% of your score (%+.1f)|r", color(best), label, pct, best))
  -- say WHERE the baseline came from. Without this the line reads "vs [Headbasher]"
  -- while you are visibly holding a staff, which looks like the addon comparing the
  -- wrong item rather than comparing against the set this profile is judged on.
  if bestWornLink then
    tt:AddLine("|cff999999vs " .. bestWornLink
      .. ((r.onYou and "|cff7a715f  what you have on|r")
        or (r.set and ("|cff7a715f  your " .. r.set.name .. " set|r")) or "") .. "|r")
    local onYou = GetInventoryItemLink("player", r.slot or 0)
    if r.set and onYou and ItemStringNoEnchant(onYou) ~= ItemStringNoEnchant(bestWornLink) then
      tt:AddLine("|cff7a715f   (you have " .. onYou .. "|cff7a715f on right now)|r")
    end
  else
    tt:AddLine("|cff999999(empty slot)|r")
  end
  -- the pairing only shows when it actually beats leaving the other hand empty, and it
  -- names both items, because "+5%" that quietly assumes a second swap is a lie
  if r.pair then
    local where = (r.pair.where == "bank" and "in your bank")
      or (r.pair.where == "bags" and "in your bags") or "already on you"
    if r.pair.wins then
      tt:AddLine("|cff7fe08apaired with " .. r.pair.link .. "|cff7fe08a (" .. where .. ")|r")
      tt:AddLine("|cff7a715f   both together beat " .. (r.pair.replaces or "your two-hander") .. "|r")
    else
      -- quieter, but still said: the score above is for the pair, not for this item alone
      tt:AddLine("|cff7a715fscored paired with " .. r.pair.link .. "|cff7a715f (" .. where .. ")|r")
    end
  end
  if wearNote then tt:AddLine("|cff999999" .. wearNote .. "|r") end
  if r.tooLow then tt:AddLine("|cff999999requires level " .. cand._req .. "|r") end
  if cand._proc then tt:AddLine("|cff999999this item's chance-on-hit effect is not counted|r") end
  if bestWorn and bestWorn._proc then tt:AddLine("|cff999999your current item's chance-on-hit effect is not counted|r") end
  for _, e in ipairs(cand._cond or {}) do
    tt:AddLine("|cff999999+" .. e.amt .. " " .. (STAT_NAMES[e.key] or e.key) .. " " .. e.text .. " only, not counted|r")
  end
  if bestWorn then
    for _, e in ipairs(bestWorn._cond or {}) do
      tt:AddLine("|cff999999your current item's +" .. e.amt .. " " .. (STAT_NAMES[e.key] or e.key) .. " " .. e.text .. " only, not counted|r")
    end
  end

  local keys, rows = {}, {}
  for k in pairs(bestParts) do keys[k] = true end
  for k in pairs(bestWornParts) do keys[k] = true end
  for k in pairs(keys) do
    local d = (bestParts[k] or 0) - (bestWornParts[k] or 0)
    if math.abs(d) >= 0.05 then rows[#rows + 1] = { k, d, Describe(k, r.descCand or cand, bestWorn or {}, c, prof) } end
  end
  table.sort(rows, function(a, b) return math.abs(a[2]) > math.abs(b[2]) end)
  SetBreakdown(tt, rows, prof, link)
  -- same item judged with your measurements from the other contexts, when the verdict flips
  if c.cal and CalHook.Others then
    for _, ctx in ipairs(CalHook.Others(prof.key, c.cal.ctx)) do
      CalHook.force = ctx
      local ok, r2 = pcall(CompareItem, link)
      CalHook.force = nil
      if ok and r2 and math.abs(r2.best) > 0.05 and math.abs(best) > 0.05 and (r2.best > 0) ~= (best > 0) then
        tt:AddLine(string.format("|cff999999%s:|r %s%s (%+.1f%%)|r", ctx:gsub("^%l", string.upper), color(r2.best),
          r2.best > 0 and "upgrade" or "downgrade", r2.pct))
      end
    end
  end
  tt:AddLine("|cff999999hold Shift for breakdown" .. (#ClassProfiles() > 1 and " and your other profiles" or "") .. "|r")

  if DB.debug then
    tt:AddLine("|cff999999parsed:|r", .7, .7, .7)
    for _, k in ipairs(STAT_ORDER) do
      if cand[k] then tt:AddLine(STAT_NAMES[k] .. ": " .. cand[k], .7, .7, .7) end
    end
  end
  tt:Show()
end

local errShown, errLog = {}, {}
local function SafeCall(where, fn, ...)
  local ok, err = pcall(fn, ...)
  if ok then return err end
  if not ok then
    table.insert(errLog, 1, string.format("%s %s%s: %s", date and date("%H:%M:%S") or "",
      where, (InCombatLockdown and InCombatLockdown()) and " (in combat)" or "", tostring(err)))
    if #errLog > 10 then errLog[11] = nil end
    if not errShown[where] then
      errShown[where] = true
      DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. " |cffe3725ferror in " .. where .. ":|r " .. tostring(err) .. " |cff999999(/gm errors for details)|r")
    end
  end
end

------------------------------------------------------------------------
-- Upgrade marks on bag items
------------------------------------------------------------------------
local upgradeCache = {}
-- % damage gain for an item, false if it isn't a usable upgrade, nil if unknown yet
local function BagUpgradePct(link)
  if not DB or not DB.enabled or not DB.bags or not link then return false end
  local v = upgradeCache[link]
  if v ~= nil then return v end
  local ok, r, reason = pcall(CompareItem, link)
  if not ok then return nil end
  if not r then
    if reason == "notloaded" then return nil end
    v = false
  elseif r.tooLow or r.wearNote then
    v = false -- can't equip it yet
  else
    v = r.pct
  end
  upgradeCache[link] = v
  return v
end
local function IsBagUpgrade(link)
  local v = BagUpgradePct(link)
  if v == nil then return nil end
  return v ~= false and v >= (DB.bagThreshold or 1)
end

local RefreshBags -- set below
local ScheduleDollRef -- set in the character pane section
local function InvalidateUpgrades()
  gearGen = gearGen + 1
  wipe(upgradeCache)
  if ScheduleDollRef then pcall(ScheduleDollRef) end
  if RefreshBags then pcall(RefreshBags) end
end

-- Baganator: register as its "upgrade detection" source (its own arrow), plus an
-- optional corner widget that shows the % (enable it in Baganator's Icons settings).
local function HookBaganator()
  local api = Baganator and Baganator.API
  if not api then return false end
  if api.RegisterUpgradePlugin then
    pcall(api.RegisterUpgradePlugin, "GearMeter", "gearmeter", function(link) return IsBagUpgrade(link) end)
  end
  if api.RegisterCornerWidget then
    pcall(api.RegisterCornerWidget, "GearMeter: upgrade %", "gearmeter_pct",
      function(corner, details)
        local link = details and details.itemLink
        if not link then return false end
        local v = BagUpgradePct(link)
        if v == nil then return nil end
        if v and v >= (DB.bagThreshold or 1) then corner:SetText(string.format("+%.0f%%", v)); return true end
        return false
      end,
      function(button)
        local fs = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
        fs:SetTextColor(0.44, 0.82, 0.48)
        fs.sizeFont = true
        return fs
      end)
  end
  RefreshBags = function()
    if api.RequestItemButtonsRefresh then api.RequestItemButtonsRefresh() end
  end
  return true
end

-- Default Blizzard bags: a small green "+X%" on the item icon.
local function MarkButton(button, bag, slot)
  if not button or not bag or not slot then return end
  local link = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)
    or (GetContainerItemLink and GetContainerItemLink(bag, slot))
  local mark = button.GearMeterMark
  local v = link and BagUpgradePct(link)
  if v and v >= (DB.bagThreshold or 1) then
    if not mark then
      mark = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
      mark:SetPoint("TOPLEFT", 2, -2)
      mark:SetTextColor(0.44, 0.82, 0.48)
      button.GearMeterMark = mark
    end
    mark:SetText(string.format("+%.0f%%", v)); mark:Show()
  elseif mark then
    mark:Hide()
  end
end
local function MarkFrame(frame)
  if not frame or not frame.IsShown or not frame:IsShown() then return end
  if frame.EnumerateValidItems then
    for _, button in frame:EnumerateValidItems() do
      MarkButton(button, button.GetBagID and button:GetBagID() or frame:GetID(), button:GetID())
    end
  else
    local name = frame:GetName()
    for i = 1, (frame.size or 36) do
      local button = name and _G[name .. "Item" .. i]
      if button then MarkButton(button, frame:GetID(), button:GetID()) end
    end
  end
end
local function HookDefaultBags()
  if hooksecurefunc and ContainerFrame_Update then
    hooksecurefunc("ContainerFrame_Update", function(f) SafeCall("bags", MarkFrame, f) end)
  end
  local frames = { ContainerFrameCombinedBags }
  for i = 1, 13 do frames[#frames + 1] = _G["ContainerFrame" .. i] end
  for _, f in ipairs(frames) do
    if f and f.UpdateItems then hooksecurefunc(f, "UpdateItems", function(self) SafeCall("bags", MarkFrame, self) end) end
  end
  RefreshBags = function()
    for _, f in ipairs(frames) do if f then SafeCall("bags", MarkFrame, f) end end
  end
end

local function HookTooltips()
  local targets = { [GameTooltip] = true, [ItemRefTooltip] = true }
  for tt in pairs(targets) do
    pcall(tt.HookScript, tt, "OnTooltipCleared", function(self)
      if bdOwner == self then SetBreakdown(nil, nil, nil) end
    end)
    tt:HookScript("OnHide", function(self)
      if bdOwner == self then SetBreakdown(nil, nil, nil) end
    end)
  end
  if TooltipDataProcessor and Enum and Enum.TooltipDataType and TooltipDataProcessor.AddTooltipPostCall then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
      if not targets[tt] then return end
      SafeCall("tooltip", function() local _, link = tt:GetItem(); AddCompare(tt, link) end)
    end)
  else
    for tt in pairs(targets) do
      tt:HookScript("OnTooltipSetItem", function(self)
        SafeCall("tooltip", function() local _, link = self:GetItem(); AddCompare(self, link) end)
      end)
    end
  end
end

------------------------------------------------------------------------
-- Explanations shown in the /gm window (per profile)
------------------------------------------------------------------------
local INFO = {
  beastmastery = {
    talents = {
      { "Unleashed Fury", 5, "+3% pet damage per rank: the pet is a bigger share of your damage" },
      { "Frenzy", 5, "pet crits speed it up, so crit (which your pet inherits) is worth more" },
      { "Bestial Wrath", 1, "+50% pet damage for 18 sec (averaged over its cooldown)" },
      { "Ferocity", 5, "flat pet crit; doesn't change what stats are worth" },
      { "Focused Fire", 2, "+1% damage per rank for you and your pet; doesn't change the balance" },
      { "Careful Aim", 5, "each rank turns 20% of your Intellect into Attack Power" },
      { "Mortal Shots", 5, "+6% ranged crit damage bonus per rank, so crit is worth more" },
      { "Ranged Weapon Specialization", 5, "+1% ranged damage per rank: your shots are a bigger share" },
      { "Lightning Reflexes", 5, "+3% Agility per rank" },
      { "Surefooted", 3, "+1% hit per rank, counted toward your hit cap" },
      { "Bestial Discipline", 2, "mana regen while casting, so Spirit is worth more" },
      { "Lone Wolf", 1, "no pet: all of your damage is your own shots" },
    },
    notes = {
      "Your damage = your shots + your pet. The pet gets 10% of your Attack Power and 100% of your crit chance, but not your hit (WoW Forever pet scaling).",
      "Pet share starts at 40% of your damage and grows with Unleashed Fury, Bestial Wrath, Frenzy and Orc Command.",
      "Agility = 2 ranged Attack Power + crit (53 Agility per 1%). Strength only gives melee Attack Power, which barely matters.",
      "Ranged weapon DPS: 14 ranged Attack Power = 1 DPS of Auto Shot. Ammo DPS counts the same way (and must match your weapon: arrows for bows, bullets for guns).",
      "Crit helps both you and your pet; hit and haste only help your own shots.",
      "Melee weapons are compared on their stats only (their DPS doesn't matter for Beast Mastery).",
      "Expertise isn't counted for hunters.",
    },
  },
  survival = {
    talents = {
      { "Predator's Edge", 5, "+6% crit damage per rank on Raptor Strike, Mongoose Bite, Strider Kick and Wing Clip (Raptor Strike gets it twice), and +10% off-hand damage per rank: crit is worth more, and so is the off hand" },
      { "Strider Kick", 1, "the melee kit: with Predator's Edge and Expose Prey it decides how much of your damage is melee, and so what Strength, melee weapons and expertise are worth" },
      { "Expose Prey", 2, "lets you Mongoose Bite off your landed hits: part of the melee kit" },
      { "Savage Strikes", 2, "+2% crit per rank on your melee abilities: each extra 1% crit adds a little less there" },
      { "Lightning Reflexes", 5, "+3% Agility per rank" },
      { "Surefooted", 3, "+1% hit per rank, counted toward your hit cap" },
      { "Resourcefulness", 2, "melee abilities and traps cost 30% less mana per rank: one mana bar lasts more fights" },
      { "Clever Traps", 2, "+15% fire trap damage per rank: traps are a bigger share" },
      { "Survivalist's Discipline", 2, "shorter trap cooldown: traps are a bigger share" },
      { "Careful Aim", 5, "each rank turns 20% of your Intellect into melee and ranged Attack Power" },
      { "Mortal Shots", 5, "+6% crit damage bonus per rank on your shots, so crit is worth more" },
      { "Summon Hawk", 1, "two hawks that use your ranged Attack Power, hit and expertise; also means you play in melee" },
      { "Unleashed Fury", 5, "+3% pet and hawk damage per rank" },
      { "Bestial Discipline", 2, "mana regen while fighting, so Spirit is worth more" },
      { "Lone Wolf", 1, "no pet: all of your damage is your own (and your hawks')" },
    },
    notes = {
      "Chosen automatically with most points in Survival, or with /gm profile survival.",
      "Your score = your damage in Attack Power units: your shots (ranged AP, ranged weapon), your melee (melee AP, main hand and off hand), your pet, hawks and traps, each over its own base. One point of Attack Power on an item raises both melee and ranged Attack Power. About 3,100 at 60 in pre-raid gear.",
      "How much of your damage is melee decides Strength, melee weapons and expertise. It comes from your talents: none of the melee kit (Predator's Edge, Strider Kick, Expose Prey) is 12% of your own damage; the full kit played as a weave with a two-hander is 36%; dual wielding or with Summon Hawk it is 90%. Once the Combat tab has 5 minutes of yours, your own split replaces those.",
      "Agility = 2 ranged AP + 1 melee AP + crit (53 per 1%). Strength = 1 melee AP. Ranged weapon DPS: 14 ranged AP = 1 DPS of Auto Shot (ammo counts the same).",
      "The weights are for one kind of fight: a raid boss at 60 (2.5 min, 8% to hit, 6.5% dodge) or one mob your level below 60 (25 sec fights, 20 sec between them, 5% and 5%). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Hit and expertise past those are worth 0; dual-wielded white swings miss 19% more, so hit keeps some value past the cap.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights, scaled by /gm mana (or measured).",
      "Checked against MythicSim's Survival weave weights (0/20/31, 26 Nov 2026): Agility, crit, Intellect, haste, ranged AP and weapon damage within 10%. Expertise is 31% lower and Strength 18% higher than MythicSim; the two sims disagree on how much of a weave is melee.",
      "Not modeled: Aspect of the Beast, Deadly Aspects' speed procs, Windfury Totem procs, armor penetration, raid buffs. While you hold a two-hander, a one-hander + off-hand pair is priced with your weave's melee share, not a full melee build's.",
    },
  },
  enhancement = {
    talents = {
      { "Mental Dexterity", 3, "each rank turns 33% of your Intellect into Attack Power (100% at 3/3, since the Nov 10 hotfix)" },
      { "Ancestral Knowledge", 5, "+2% Intellect per rank" },
      { "Mental Quickness", 2, "15% of your Intellect as spell damage per rank" },
      { "Flurry", 5, "melee crit worth more: crits speed up your next swings" },
      { "Elemental Devastation", 3, "spell crits give melee crit, so spell crit from Intellect is worth more" },
      { "Maelstrom Weapon", 5, "spell damage worth a bit more (6-10 instant Lightning Bolts per minute)" },
      { "Stormstrike", 1, "weapon DPS worth +0.3 more (100% weapon damage every 8 sec)" },
      { "Elemental Weapons", 3, "Windfury Weapon +13/27/40%: the weapon DPS and crit Windfury adds are worth that much more" },
      { "Thundering Strikes", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Damage = melee + spells. Melee base = Attack Power + 14 x weapon DPS; spells (shocks, Maelstrom Weapon Lightning Bolts, Lightning Shield, Flametongue) are 20% of your damage, 35% with Maelstrom Weapon 5/5. The % shown on items is of the total.",
      "Checked against MythicSim's Enhancement weights at 60 (17/31/3). Per 1 Attack Power there: Strength 2.2, spell damage 1.37, Intellect 1.96, Agility 1.43, 1% crit 37, 1% haste 21.5, 1% expertise 40.6.",
      "Hit: up to the melee cap it helps swings and spells; at level 60, between 8% and 17% it still helps your spells (about a third of the value).",
      "Caps: while leveling 5% hit and 5% expertise (mobs your level). At level 60 they are for raid bosses: 8% hit, 6.5% expertise from behind. Past the cap they score 0.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Strength = 2 AP. Agility gives shamans no AP, only crit (20 Agility per 1%).",
      "Windfury Weapon, once learned, adds +1.0 to weapon DPS and 8% to crit value (it now stacks with Windfury Totem).",
      "Values reflect the Nov 10, 2026 hotfixes (Mental Dexterity 100%, Stormstrike and Maelstrom Weapon nerfed).",
      "Spell damage: 0.6 Attack Power per point, 1.35 with Maelstrom Weapon 5/5. Nature and Fire each count half.",
      "One-handers and off-hands are skipped: the build uses a two-handed weapon.",
    },
  },
  protection = {
    talents = {
      { "Shield Slam", 1, "damage and threat from block value (2 damage per point): block value and Strength are worth more" },
      { "Improved Revenge", 3, "+20% Revenge damage per rank: Attack Power worth more" },
      { "Impale", 2, "+10% crit damage per rank: crit worth more" },
      { "Anticipation", 5, "+4 Defense per rank: counted toward your defense cap" },
      { "Defiance", 3, "more threat with a shield; multiplies everything, so it doesn't change what stats are worth" },
      { "Bastion", 5, "+2% damage per rank with a shield; multiplies everything" },
      { "Cruelty", 5, "flat crit; doesn't change what stats are worth" },
      { "Deflection", 5, "flat parry (read live from your character)" },
      { "Shield Specialization", 5, "flat block chance; little value because Shield Block already covers most hits" },
    },
    notes = {
      "Chosen automatically with most points in Protection, or any time a warrior has a shield equipped (or /gm profile protection). Two-handers and off-hand weapons are skipped.",
      "Score = threat part + survival part. Default 45% survival / 55% threat, which is where the wowsims-based stat weights sit; /gm tank <survival %> changes it (more survival for progression, less when you outgear the content). 10 points = 1% of your score.",
      "Threat: white hits + Revenge (22.5% of Attack Power) + Shield Slam (2x block value every 6 sec) + Sunder Armor / Heroic Strike (scale with Attack Power in Forever) + flat ability threat that gear doesn't change. Checked against MythicSim's threat weights for 0/20/31: per point, expertise > Strength > crit > haste > block value > Agility > Attack Power.",
      "Hit is worth 1.24% threat per 1% up to the cap, expertise 2.48% per 1% (it removes a dodge and a parry). Caps at 60 vs bosses: 8% hit, 6.5% expertise. While leveling: 5% and 5%. Past the cap they score 0.",
      "Defense: at level 60, each point below 440 is worth 15 Stamina (the wowsims weight), because below it bosses can crit you. Past 440 it only counts as avoidance (0.04% dodge, parry, miss, block per point). Below level 60 there is no cap to chase.",
      "Survival: Stamina and armor at full value (effective health). Dodge and parry count at a quarter of their on-paper value, the way the sims weigh them for a warrior: avoidance is streaky and costs rage. Block value assumes Shield Block is kept up (about 70% of hits blocked).",
      "Not modeled: armor penetration, weapon speed (slow main hands are slightly better for Heroic Strike), Shield Wall / Last Stand, and magic damage.",
    },
  },
  fury = {
    talents = {
      { "Bloodthirst", 1, "45% of Attack Power + 48 every 6 sec: Attack Power is worth more than weapon damage" },
      { "Flurry", 3, "+10% attack speed per rank after a crit: crit also means more swings and more Rage" },
      { "Dual Wield Specialization", 5, "+5% off-hand damage and +10% off-hand Rage per rank" },
      { "Furious Precision", 3, "+3.3% off-hand hit per rank: off-hand white swings miss less (not counted toward the hit cap)" },
      { "Unbridled Wrath", 5, "12% chance per rank of +1 Rage per weapon hit: hit and haste make more Rage" },
      { "Impale", 2, "+10% ability crit damage per rank: crit worth more" },
      { "Deep Wounds", 3, "crits bleed 20% of the weapon's average damage per rank: crit and weapon damage worth more" },
      { "Improved Whirlwind", 2, "-1 sec Whirlwind cooldown and +15% damage to the closest enemy per rank" },
      { "Improved Heroic Strike", 3, "-1 Rage per rank: spare Rage goes further" },
      { "Reckless Swings", 1, "+20 Rage every 15 sec (counted as used 60% of the time)" },
      { "Improved Charge", 2, "+3 Rage per rank when you Charge: counted in dungeons and solo, where fights open with it" },
      { "Cruelty", 5, "flat crit; doesn't change what stats are worth" },
      { "Enrage", 5, "+10% physical damage after being hit: multiplies everything" },
      { "Death Wish", 1, "+20% physical damage for 30 sec: multiplies everything" },
    },
    notes = {
      "Chosen automatically with most points in Fury, and on a warrior with no talents yet (or /gm profile fury). A shield equipped switches to Protection.",
      "The weights are for one kind of fight: a raid boss at 60 (level 63, 3 min, 8% to hit, 6.5% dodged) or one mob your level below 60 (25 sec, opened with Charge, it hits you: 5% / 5%). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead (a dungeon is level 62 mobs, 6% / 6%, Whirlwind on packs). Once the Combat tab has 5 minutes of yours, your own fight length replaces the default.",
      "Your score = your damage (white swings with both hands, Bloodthirst, Whirlwind with both weapons, Heroic Strike with spare Rage, Execute below 20%, Deep Wounds) in Attack Power units: what it would take in Attack Power alone. About 2350 at 60 in pre-raid gear. 10 points = 1% of your score.",
      "Rage comes from swings that land, not from how hard they hit: hit, expertise, crit and haste make Rage, Strength and weapon DPS don't. Spare Rage goes to Heroic Strike (or Execute). Intellect and mana score 0.",
      "Caps: the hit table of the fight (8% hit and 6.5% expertise on a raid boss). Past the hit cap, dual-wield white swings keep missing for 19% more (9% with Furious Precision 3/3); hit there counts at a reduced rate.",
      "Crit cap: white swings can't crit past 100% - miss - dodge - glancing (about 36% on the character sheet with 7% hit on a raid boss). Past it, crit only helps abilities and is worth about a third less.",
      "Checked against MythicSim's Forever Fury weights at 60 (per 1%, Strength = 1): expertise 15.3, hit 13.3, haste 8.7, Attack Power 0.45; the model is within 5% on these. Crit is 18.9 at 30% crit (MythicSim 14.3 near the crit cap).",
      "Weapon DPS: main hand worth about 7 Attack Power per DPS and off hand about 5, less than the usual 14 because Bloodthirst and Execute don't use your weapon.",
      "Not modeled: Windfury Totem, Recklessness, weapon skill, armor penetration, Cleave. Warrior Strength is 2 Attack Power; Blessing of Kings would add 10%.",
    },
  },
  arms = {
    talents = {
      { "Mortal Strike", 1, "weapon damage + 160 every 6 sec: weapon damage and Attack Power both count" },
      { "Improved Slam", 2, "Slam every 10 sec that no longer holds your swing; without it Slam isn't used" },
      { "Bloodthrill", 2, "10% per rank: a main-hand swing on a target with your Rend allows Overpower" },
      { "Improved Overpower", 2, "+25% Overpower crit per rank" },
      { "Spearing Strike", 1, "75% weapon damage every 20 sec, if there's Rage for it" },
      { "Weaponmaster", 5, "with a sword: 1% per rank of an extra swing per hit; axe crit is already on your character sheet; mace armor ignore multiplies everything" },
      { "Impale", 2, "+10% ability crit damage per rank: crit worth more" },
      { "Deep Wounds", 3, "crits bleed 20% of the weapon's average damage per rank: crit and weapon damage worth more" },
      { "Improved Rend", 3, "+35% Rend at 3/3" },
      { "Sweeping Strikes", 1, "the next 5 hits copied to a second enemy: counted in dungeons (two in reach)" },
      { "Unbridled Wrath", 5, "12% chance per rank of +1 Rage per weapon hit" },
      { "Anger Management", 1, "1 Rage every 3 sec" },
      { "Improved Heroic Strike", 3, "-1 Rage per rank: spare Rage goes further" },
      { "Two-Handed Weapon Specialization", 3, "+6% damage with a two-hander: multiplies everything" },
      { "Cruelty", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Chosen automatically with most points in Arms (or /gm profile arms). A shield equipped switches to Protection.",
      "The weights are for one kind of fight: a raid boss at 60 (level 63, 3 min, 8% to hit, 6.5% dodged) or one mob your level below 60 (25 sec, opened with Charge, it hits you: 5% / 5%). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead (a dungeon is level 62 mobs, 6% / 6%, two in reach for Sweeping Strikes and Whirlwind). Once the Combat tab has 5 minutes of yours, your own fight length replaces the default.",
      "Your score = your damage (white swings, Mortal Strike, Slam, Overpower, Spearing Strike, Rend, Heroic Strike with spare Rage, Execute below 20%, Deep Wounds) in Attack Power units: what it would take in Attack Power alone. 10 points = 1% of your score.",
      "Rage comes from swings that land, not from how hard they hit: hit, expertise, crit and haste make Rage, Strength and weapon DPS don't. Rage goes to Rend, Overpower, Slam, Mortal Strike, Spearing Strike, Whirlwind, then Heroic Strike; short of it, the last ones drop. Intellect and mana score 0.",
      "Caps: the hit table of the fight (8% hit and 6.5% expertise on a raid boss).",
      "Checked against MythicSim's Forever Arms weights at 60 (32/18/1, per 1%, Strength = 1): crit 16.1, expertise 11.0, haste 8.5, Agility 0.87, Attack Power 0.45. SixtySim and ForeverDB disagree with each other by more than that (see docs/profile-drafts/arms.md).",
      "Not modeled: Recklessness, Death Wish, weapon skill, armor penetration (Weaponmaster with a mace), Blessing of Kings. Weaponmaster follows the weapon you wear: a sword's extra swings stay in the weights when you look at an axe, and an axe's crit (on your character sheet) when you look at a sword. Mortal Strike's Rage cost and the Slam, Overpower and Rend ranks are Classic's until Forever's are published.",
    },
  },
  fire = {
    talents = {
      { "Ignite", 5, "crits burn for 8% more per rank (40% at 5/5): crit is worth more" },
      { "Critical Mass", 3, "+2% Fire crit per rank; flat, but the crit you have lowers the value of more" },
      { "Heating Up", 1, "crits shorten your next Pyroblast: crit and hit worth a bit more" },
      { "Master of Elements", 3, "crits refund 10% of the spell's mana per rank: crit worth more when mana matters" },
      { "Precision", 3, "+2% hit per rank for all spells, counted toward your hit cap" },
      { "Arcane Blast", 1, "one stack kept up turns 12% of your Intellect into spell damage" },
      { "Arcane Mind", 5, "+2% Intellect per rank" },
      { "Fire Power", 3, "more Fire damage per burn on the target; multiplies everything, so it doesn't change what stats are worth" },
      { "Improved Scorch", 3, "Fire Vulnerability; multiplies everything" },
    },
    notes = {
      "Chosen automatically with most points in Fire (or /gm profile fire). With more points in Arcane than in Fire, the Arcane profile is used instead.",
      "Your score = spell power + 7 x level (an estimate of your spells' base damage, in spell power).",
      "Crit: a Fire crit hits for 150% and Ignite adds 40% of that, so a crit is about 2.1 normal hits.",
      "Hit: a miss also loses its Ignite and its Heating Up stack, so 1% hit is worth about 20% more than 1% of your damage.",
      "Haste counts 0.7% damage per 1%: faster casts, but your mana runs out sooner. The two sims disagree here (SixtySim 8-10 spell damage per 1%, MythicSim about 0).",
      "School damage: Fire 92%, Arcane 8% with Arcane Blast (2% without), Frost 0.",
      "Checked against MythicSim (16/32/3) and SixtySim at 60: per 1 spell damage, 1% hit 12.8-15.3, 1% crit 10.6-11.7, Intellect 0.29-0.47, Fire damage 0.88-0.96, spell piercing 2.2-3.9. Sims assume short raid fights; /gm mana low matches that.",
      "Hit cap: 4% while leveling (mobs your level). At level 60 it is 17% for raid bosses (level 63). Each 1% hit is worth 1 / your chance to land a spell, so it is worth more the further you are from the cap.",
      "Not modeled: Combustion, Frostfire Bolt hybrids, AoE (Flamestrike) fights.",
    },
  },
  arcane = {
    talents = {
      { "Arcane Blast", 1, "each cast gives 12% of your Intellect as spell damage for every spell, up to 4 stacks for 18 sec: Intellect is worth almost a point of spell damage" },
      { "Arcane Mind", 5, "+10% Intellect, and Arcane crits hit for 200% instead of 150%: crit and Intellect are worth much more" },
      { "Arcane Wrath", 1, "hits as if 5% of your mana were extra spell damage: Intellect is worth more" },
      { "Missile Barrage", 2, "Arcane Blast (and half as often Wrath and Fireball) makes your next Arcane Missiles free and twice as fast: about a third of your damage" },
      { "Arcane Impact", 3, "+2% crit per rank on Arcane spells; flat, but the crit you have lowers the value of more" },
      { "Arcane Instability", 3, "+1% damage and crit per rank; multiplies, so it barely changes what stats are worth" },
      { "Arcane Power", 1, "+30% damage and mana cost for 15 sec; multiplies everything" },
      { "Presence of Mind", 1, "one instant cast every 3 min; doesn't change what stats are worth" },
      { "Arcane Meditation", 3, "with Mage Armor all your Spirit regen keeps running while you cast: Spirit is worth more" },
      { "Arcane Concentration", 5, "free casts: haste costs a bit less mana" },
      { "Precision", 3, "+2% hit per rank for all spells, counted toward your hit cap" },
      { "Incineration", 5, "+2% crit per rank on Arcane Blast and Fire Blast" },
      { "Heating Up", 1, "Fire Blast and Pyroblast join the rotation: more of your damage is Fire" },
      { "Ignite", 5, "Fire crits burn for 40% more: crit worth more on your Fire spells" },
    },
    notes = {
      "Chosen automatically with most points in Arcane (or /gm profile arcane). With more points in Fire, the Fire profile is used.",
      "The weights are for one kind of fight: a raid boss at 60 (2.5 min, 17% to hit, four Arcane Blast stacks kept up) or one mob your level below 60 (25 sec fights, 20 sec between them, a few stacks). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead (a dungeon pull is Arcane Explosion on trash). Once the Combat tab has 5 minutes of yours, your own fight length, downtime, spell mix and Arcane Blast uptime replace those.",
      "Your score = your spells' own base damage over their spell power coefficients, weighted by how much of your damage each one is (Arcane Missiles about 36%, Arcane Wrath 26%, Arcane Blast 26-33%, Fire spells the rest on a raid boss).",
      "Intellect is close to a point of spell damage: Arcane Blast's stacks turn about 37% of it into spell damage, Arcane Wrath adds 5% of your mana, and it gives mana and crit (all +10% from Arcane Mind).",
      "Crit: an Arcane crit hits for 200% with Arcane Mind, so 1% crit is about 0.75% damage at 60 (half that before Arcane Mind).",
      "Hit: a missed Arcane Blast still adds its stack, so 1% hit is about 1.1% damage on a boss. Hit past the target's miss chance is worth 0 (solo at 60, Precision alone caps you).",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights. Arcane spends mana faster than the other specs, so haste costs more of it. How much mana matters at all is /gm mana (or measured).",
      "Checked against SixtySim and MythicSim at 60 (raid boss): per 1 spell damage, 1% hit 15.3-18.0, 1% crit 9.4-11.2, 1% haste 6.6-12.3, Intellect 0.93-1.05, Arcane damage 0.56-0.94. Sims assume a short raid fight; /gm mana low is closest to SixtySim's 1-2 min fights.",
      "Not modeled: Arcane Power and Presence of Mind timing, mana gems and potions, the Revelation enchant, overkill on dying mobs, and the Holy Smite off-hand (measured as 'other' once seen).",
    },
  },
  frost = {
    talents = {
      { "Ice Shards", 5, "Frost crits hit for 200% at 5/5 instead of 150%: crit is worth twice as much" },
      { "Shatter", 3, "+50% crit on Frozen targets; on a boss only through Fingers of Frost charges, so the crit you have lowers what more adds" },
      { "Fingers of Frost", 2, "chills can treat the target as Frozen for your next 2 spells: Ice Lance and Shatter on bosses" },
      { "Winter's Chill", 5, "every Frostbolt that lands adds a stack; 5 stacks power up your next Cone of Cold. Hit is worth more: a miss is a lost stack" },
      { "Improved Cone of Cold", 3, "+35% Cone of Cold; multiplies, so it doesn't change what stats are worth" },
      { "Ice Barrier", 1, "more Frost damage while it's up; multiplies everything Frost" },
      { "Precision", 3, "+2% hit per rank for all spells, counted toward your hit cap" },
      { "Missile Barrage", 2, "Frostbolt makes your next Arcane Missiles free and faster: about 13% of your damage is Arcane" },
      { "Arcane Meditation", 3, "part of your Spirit regen keeps running while you cast: Spirit is worth more" },
      { "Frost Channeling", 3, "-5% Frost spell cost per rank: haste costs less mana" },
      { "Incineration", 5, "+2% crit per rank on Ice Lance and Fire Blast" },
      { "Frostbite", 3, "chills can freeze (not bosses): more of your casts are Shatter crits while leveling" },
    },
    notes = {
      "Chosen automatically with most points in Frost (or /gm profile frost).",
      "The weights are for one kind of fight: a raid boss at 60 (2.5 min, can't be frozen, 17% to hit) or one mob your level below 60 (25 sec fights, 20 sec between them, 4% to hit). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Once the Combat tab has 5 minutes of yours, your own fight length, downtime and spell mix replace those.",
      "Your score = your spells' own base damage over their spell power coefficients, weighted by how much of your damage each one is (Frostbolt about 55%, Cone of Cold 20%, Arcane Missiles 13%, Ice Lance 8% on a raid boss).",
      "Crit: a Frost crit hits for 200% with Ice Shards. Shatter's +50% only reaches casts on a Frozen target (Fingers of Frost charges on a boss, Frost Nova and Frostbite solo), and the crit you already have lowers what more adds.",
      "Hit: a missed Frostbolt also loses its Winter's Chill stack and its proc chances, so 1% hit is worth about 1.3% damage on a boss. Hit past the target's miss chance is worth 0 (solo at 60, Precision alone caps you).",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights, not a fixed 3 minutes. How much mana matters at all is /gm mana (or measured).",
      "Frost damage counts 86% of spell damage with Missile Barrage (Arcane Missiles are the rest), 100% without it.",
      "Checked against SixtySim and MythicSim at 60 (raid boss): per 1 spell damage, 1% hit 11.4-17.0, 1% haste 10.9-12.5, 1% crit 8.5-9.1, Frost damage 0.85-0.86. Sims assume a short raid fight; /gm mana low matches that.",
      "Not modeled: overkill on dying mobs, Evocation timing, Cold Snap, trinkets and the Holy Smite off-hand (measured as 'other' once seen), Blizzard's coefficient (an estimate).",
    },
  },
  restodruid = {
    talents = {
      { "Bloom", 1, "a Rejuvenation or Regrowth that runs out heals for your Spirit: Spirit heals directly, not only through mana" },
      { "Living Spirit", 3, "+15% Spirit at 3/3: every Spirit point counts 1.15" },
      { "Reflection", 3, "50% of your Spirit regen keeps running while you cast at 3/3: Spirit is worth more in a fight" },
      { "Heart of the Wild", 5, "+10% Intellect at 5/5" },
      { "Nature's Splendor", 1, "Rejuvenation 15 sec, Regrowth 27 sec: their whole heal takes more of your healing power, Swiftmend too" },
      { "Swiftmend", 1, "heals for a whole Rejuvenation and leaves it ticking: about an eighth of your healing on a raid boss" },
      { "Wild Growth", 1, "your group heal (23% of healing power on each target): part of a dungeon mix" },
      { "Gift of Nature", 5, "+10% healing; multiplies, so it barely changes what stats are worth (Bloom isn't raised by it)" },
      { "Genesis", 5, "+10% periodic healing (Balance tier 1); multiplies" },
      { "Improved Rejuvenation", 3, "+15% Rejuvenation; multiplies" },
      { "Tranquil Spirit", 5, "-10% mana on Healing Touch and Tranquility: each point of mana heals more" },
      { "Naturalist", 5, "Healing Touch 0.5 sec faster; already in the assumed spell mix" },
    },
    notes = {
      "Chosen automatically with most points in Restoration (or /gm profile restodruid).",
      "Score measures your healing output. 10 points = 1% of your score. Heals can't miss: hit scores 0.",
      "Your heals: Healing Touch (rank 10 on a raid boss), Regrowth, Swiftmend and Rejuvenation, about 58/17/13/12 on a raid boss; in a dungeon Rejuvenation on the group, Wild Growth and some Tranquility join in. Once the game's meter has measured yours, your own mix replaces that.",
      "Crit: heals and heal-over-time ticks crit for 150% in Forever (Bloom can't). Part of a crit's extra is overhealing, counted at 60%.",
      "Spirit: Bloom heals for your Spirit each time a Rejuvenation or Regrowth runs out, Living Spirit adds 15%, Reflection keeps half its regen while you cast, and Innervate is 5x Spirit regen for 20 sec.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights (a 3 min boss, or about three dungeon pulls), not a fixed 3 minutes. How much mana matters at all is /gm mana (or measured).",
      "Checked against SixtySim (1 boss, 3 min, per 1 healing power): mp5 2.50, Spirit 1.62, Intellect 1.39, crit rating 0.70, haste rating 0.28. SixtySim runs out of mana and counts no overhealing; /gm mana high with no overhealing is closest.",
      "Spell damage alone doesn't heal and scores 0; '+X Spell Power' lines count in full as healing.",
      "Not modeled: Nature's Swiftness, Nature's Grace, Clearcasting, Rebirth, downranking past Healing Touch rank 10, Tranquility's channel time.",
    },
  },
  holypaladin = {
    talents = {
      { "Holy Power", 5, "crit heals for 225% instead of 150% at 5/5: crit is one of your best stats per point" },
      { "Illumination", 5, "crit Holy Light, Flash of Light and Holy Shock return half their base cost: crit also saves mana" },
      { "Infusion of Light", 2, "Flash of Light and Holy Shock crits make the next Holy Light 1 sec faster" },
      { "Boundless Light", 2, "+30% crit on Holy Shock heals away from your Oath target, so crit adds less to Holy Shock" },
      { "Oath of Light", 1, "adds 400 to Holy Light, 115 to Flash of Light, 230 to Holy Shock on your tank at 60: a bigger base, so healing power adds a little less in %" },
      { "Healing Light", 3, "+12% Holy Light, Flash of Light, Holy Shock; multiplies, so it barely changes what stats are worth" },
      { "Reverence", 2, "30% of your Spirit regen keeps running while you cast: without it Spirit is worth little in a fight" },
      { "Divine Intellect", 5, "+10% Intellect (Protection tier 1)" },
      { "Benediction", 5, "-10% mana on instants (Holy Shock)" },
      { "Light's Vigil", 1, "your group heal: big base, small share of healing power (14% per target)" },
      { "Conviction", 3, "+6% crit (read live from your character)" },
      { "Divine Favor", 1, "one sure crit every 2 min; not priced" },
    },
    notes = {
      "Chosen automatically with most points in Holy (or /gm profile holypaladin).",
      "Score measures your healing output. 10 points = 1% of your score. Heals can't miss: hit scores 0.",
      "Your heals: Holy Light (71% of healing power), Flash of Light and Holy Shock (43%), Light's Vigil (14% on each of five). The mix is 45/38/7/10 on a raid boss and 38/37/8/17 in a dungeon until the game's meter has measured yours.",
      "Crit: with Holy Power a crit heals for 225%, Illumination refunds half its base cost and Infusion of Light speeds up your next Holy Light. Part of a crit's extra is overhealing, counted at 45-70% by spell.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights (a 3 min boss, or about three dungeon pulls), not a fixed 3 minutes. How much mana matters at all is /gm mana (or measured).",
      "Spirit is your weakest mana stat: only Reverence's 30% runs while you cast.",
      "Spell damage alone doesn't heal and scores 0; '+X Spell Power' lines count in full as healing.",
      "Not modeled: Divine Favor, Lay on Hands, seal and Judgement mana (flat), Blessing of Wisdom (flat), downranking, Holy Light rank 9 (a book).",
    },
  },
  retribution = {
    talents = {
      { "Seal of Command", 1, "your seal deals 70% weapon damage as Holy: with a slow two-hander nearly all your damage grows with weapon damage and Attack Power. Without it the weights assume Seal of Righteousness (spell damage counts far more)" },
      { "Vengeance", 3, "crits stack +3% damage (5 stacks, 30 sec): crit is worth more while the stacks ramp up (short fights, low crit)" },
      { "Champion of the Light", 5, "60% of your Intellect as spell damage: Intellect is worth more on Seal of Righteousness" },
      { "Divine Strength", 5, "+10% Strength: Strength is 2.2 Attack Power" },
      { "Precision", 3, "+3% hit, counted toward your hit cap" },
      { "Two-Handed Weapon Specialization", 3, "+6% Physical and Holy damage; multiplies everything, so it doesn't change what stats are worth" },
      { "Unsealed Wrath", 1, "lets you twist Seal of Righteousness with Seal of Fury; read from your measured seal damage" },
      { "Holy Shock", 1, "Shockadin: weights use the Seal of Righteousness (spell damage) branch with Holy Shock about 10% of your damage" },
      { "Divine Intellect", 5, "+10% Intellect (Protection tier 1)" },
      { "Conviction", 3, "+6% crit (read live from your character)" },
    },
    notes = {
      "Chosen automatically with most points in Retribution, or with no talents yet (or /gm profile retribution).",
      "Your score = your damage. 10 points = 1% of your score. Weapon parts (swings, Seal of Command, most of Holy Strike) grow with Attack Power + 14 x weapon DPS; Holy spell parts (Judgement, Consecration, Seal of Righteousness, Hammer of Wrath) grow with spell damage from their own base.",
      "Two builds: Seal of Command on a slow two-hander (white 48%, Seal of Command 29%, Holy Strike 18% on a raid boss), or Seal of Righteousness / Seal of Fury twisting and the Shockadin on a fast weapon, where spell damage is worth about 4 Attack Power. The Combat tab's measured seal damage picks the build; before that, no Seal of Command talent, Holy Shock, or a main hand under 2.4 sec means Righteousness.",
      "The weights are for one kind of fight: a raid boss at 60 (3 min, 8% to hit, 6.5% dodge, 17% for Consecration) or one mob your level below 60. With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Your own fight length, downtime and spell mix replace those once measured.",
      "Crit: seals, Judgement and swings crit for 200%, Consecration for 150%. Vengeance adds to crit while its stacks build. Hit past 8% still lands Consecration up to 17% on a boss.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights (a 3 min boss, or a few pulls), not a fixed 3 minutes. How much mana matters at all is /gm mana (or measured).",
      "Checked at 60 against ForeverDB (Seal of Command, per Attack Power: haste rating 2.49, Strength 2.4, crit rating 2.13) and SixtySim (Righteousness twisting, 1 boss 1 min: spell damage 4.2, crit rating 4.1, haste rating 4.4, Int 3.2, Agility 2.8 Attack Power).",
      "Not modeled: Seal of Righteousness's own base (fitted to SixtySim), weapon speed beyond picking the build, armor penetration, Blessing of Kings, Seal of the Crusader, Repentance and stun-only Judgement of Command damage.",
    },
  },
  protpaladin = {
    talents = {
      { "Holy Shield", 1, "+30% block, and each block deals Holy damage with 20% more threat: block chance and spell damage are worth more" },
      { "Shieldsworn", 1, "Holy Strike every 6 sec instead of 10, and each one fires Holy Shield and Shield Specialization too" },
      { "Iron Creed", 3, "+10% Holy Strike threat a rank" },
      { "Reckoning", 5, "40% chance of an extra swing after a block: block chance adds threat" },
      { "Shield Specialization", 2, "blocks give back 4% of your mana (once per 3 sec): on a boss your mana barely runs out, so mana stats score little" },
      { "Precision", 3, "+3% hit, counted toward your hit cap" },
      { "Anticipation", 5, "+20 Defense: counted toward your defense cap" },
      { "Toughness", 5, "+10% armor from items: armor on gear is worth more" },
      { "Improved Righteous Fury", 3, "9% less damage taken; multiplies everything, so it doesn't change what stats are worth" },
      { "Improved Judgement", 2, "Judgement every 8 sec instead of 10" },
      { "Swift Judgement", 1, "one more Judgement a minute" },
      { "Divine Intellect", 5, "+10% Intellect" },
      { "Redoubt", 5, "block chance procs; flat, read live from your character" },
    },
    notes = {
      "Chosen automatically with most points in Protection, or when a paladin has a shield on and Righteous Fury up (a Holy paladin with a shield and no Righteous Fury stays Holy). Or /gm profile protpaladin.",
      "Your score = threat part + survival part. Default 45% survival / 55% threat, as for a Protection Warrior; /gm tank <survival %> changes it. 10 points = 1% of your score.",
      "Threat: white hits, Seal of Fury on each swing, Holy Strike, Holy Shield on each block, Consecration and Judgement. Righteous Fury multiplies Holy threat by 1.9 and white hits not at all, so spell damage is your best threat stat, then crit and haste. Checked against SixtySim's threat weights (Nov 2026): expertise > spell damage > crit > haste > Agility > hit > Strength > Attack Power.",
      "Hit: your swings and Holy Strike stop missing a raid boss at 8%; Holy Shield and Consecration need 17%. Past 8% hit keeps only the spells' part of its value. Expertise takes 1% off the boss's dodge and parry per 1% (cap 6.5%, its dodge).",
      "Defense: at level 60 each point below 440 is worth 15 Stamina, because below it bosses can crit you. Past 440 it only counts as avoidance. Below 60 there is no cap to chase.",
      "Survival: Stamina and armor at full value (effective health). Dodge and parry count at half their on-paper value: avoidance is streaky, and an avoided swing also gives no Holy Shield or Reckoning. Block value counts on the hits Holy Shield blocks.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts (a 3 min boss, about three dungeon pulls), less whatever Shield Specialization's block refunds cover. On a boss with 2/2 that is nearly all of it.",
      "Encounter: raid at 60 (one boss), solo below 60; /gm contexts on scores for the context you pick. A dungeon pull is three mobs on you, so Consecration and blocks count for more there.",
      "Not modeled: Templar's Bulwark, Divine Protection and Lay on Hands, Redoubt's procs (read live from your block chance), weapon speed, magic damage, and the threat of taunts.",
    },
  },
  discipline = {
    talents = {
      { "Improved Power Word: Shield", 3, "+20% shield absorb: more of your healing is shield, which takes only 10% of your healing power, so each point of healing power adds a little less in %" },
      { "Penance", 1, "three bolts with 19% of your healing power each, on a 12 sec cooldown: a big, cheap part of your healing from level 30" },
      { "Renewed Hope", 5, "+10% crit on heals cast on a target with Weakened Soul (most of your tank heals) and a shield sooner: more shields, and the extra crit lowers what more crit adds" },
      { "Divine Aegis", 3, "a crit heal also leaves a shield of 15% of it: crit is worth about half as much again" },
      { "Inspiration", 3, "crit heals give the target +25% armor: crit is worth more while you heal a tank" },
      { "Meditation", 3, "half your Spirit regen keeps running while you cast: Spirit is worth much more with it" },
      { "Mental Strength", 5, "+2% Intellect per rank: more mana and crit" },
      { "Soul Warding", 1, "Power Word: Shield 15% cheaper and sooner off cooldown" },
      { "Mental Agility", 3, "-10% mana on instants (shield, Renew)" },
      { "Improved Healing", 3, "-15% mana on Greater Heal, Heal and Penance" },
      { "Twin Disciplines", 5, "+5% to the shield, Renew and Penance; multiplies, so it barely changes what stats are worth" },
      { "Divine Fury", 5, "faster Greater Heal: it becomes a bigger share of your healing" },
      { "Inner Focus", 1, "one free spell every 3 min; not priced (it doesn't change what a point of a stat is worth)" },
      { "Power Infusion", 1, "+20% for 15 sec; multiplies everything, not priced" },
    },
    notes = {
      "Chosen automatically with most points in Discipline (or /gm profile discipline).",
      "Score measures your healing output, shields included. 10 points = 1% of your score. Heals never miss, so hit and expertise score 0.",
      "Your shield is a big part of your healing but takes only 10% of your healing power, so a point of healing power is worth less in % than for a Holy priest (about +28 healing per 1% at 60, Holy about +20).",
      "No sim publishes Discipline healing weights: the split from Holy rests on talent logic (shield share, Divine Aegis, Renewed Hope, no Spiritual Guidance), checked against SixtySim's structure and the guides' stat orders.",
      "Crit pays three ways: +50% on the heal, a Divine Aegis shield of 15% of it, and Inspiration armor on the tank. Renew can crit too, for the 50% only.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts: a raid boss at 60 (3 min), one mob at a time below 60 (25 sec fights, 25 sec between them), or with /gm contexts on a dungeon (three 40 sec pulls per bar). Your measured fight length and downtime replace those. How much mana matters at all is /gm mana (or measured).",
      "Intellect is above Spirit for Discipline (no Spiritual Guidance); mp5 is the best mana stat per point.",
      "Once the Combat tab has seen your heals, your own spell mix replaces the assumed one. If the game's meter shows no shields, the assumed shield share is kept.",
      "Not modeled: overhealing per spell (one assumed rate), Power Infusion, Inner Focus, Holy Nova, downranked Heal or Lesser Heal past level 40.",
    },
  },
  holypriest = {
    talents = {
      { "Spiritual Guidance", 5, "+5% of your Spirit as healing power per rank: at 5/5 a quarter of every Spirit point is healing power, whatever your mana" },
      { "Meditation", 3, "half your Spirit regen keeps running while you cast at 3/3: Spirit is worth much more with it" },
      { "Inspiration", 3, "your direct-heal crits give the target +25% armor for 15 sec: on a tank, crit saves healing as well as adding it" },
      { "Improved Healing", 3, "-5% mana per rank on Lesser Heal, Heal, Greater Heal and Prayer of Mending: every mana stat heals more" },
      { "Litany of Light", 2, "refunds 5% of the base cost per rank when the heal before was a different one" },
      { "Divine Fury", 5, "Heal and Greater Heal 0.1 sec faster per rank: more of your healing comes from them" },
      { "Improved Renew", 3, "+5% Renew per rank: a bigger Renew share, whose own base is small, so healing power adds more" },
      { "Twin Disciplines", 5, "+1% per rank to instant heals (Renew, Prayer of Mending)" },
      { "Mental Strength", 5, "+2% Intellect per rank: more mana and crit" },
      { "Holy Binding", 1, "Flash Heal on someone else heals you too (mostly overheal; a quarter counted)" },
      { "Prayer of Mending", 1, "adds Prayer of Mending to your heals from level 40" },
      { "Spiritual Healing", 3, "+10% healing; multiplies every heal, so it doesn't change what stats are worth" },
    },
    notes = {
      "Chosen automatically with most points in Holy; or /gm profile holypriest. A priest with no talents yet gets Shadow.",
      "Score measures your healing output. 10 points = 1% of your score. Heals never miss, so hit and expertise score 0.",
      "Healing base = your heals' own base over their share of healing power, weighted by how much of your healing each is (from 40: Greater Heal 30%, Renew 20%, Heal, Flash Heal 15% each, Prayer of Mending 12%, Prayer of Healing 8%; the highest rank your level allows). Once the Combat tab has seen your heals, your own mix replaces those.",
      "Forever cuts a low rank's share of healing power 5% a level once you are 12 levels past it, so Heal rank 4 keeps about half its share at 60.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts: a raid boss at 60 (3 min), one mob at a time below 60 (25 sec fights, 25 sec between them), or with /gm contexts on a dungeon (three 40 sec pulls per bar). Your measured fight length and downtime replace those. How much mana matters at all is /gm mana (or measured).",
      "Spirit counts three ways: Spiritual Guidance's healing power, regen while casting (Meditation) and between pulls. Intellect is mana once plus crit.",
      "Crit: +50% per crit, 60% of it on missing health, plus Inspiration's armor on the tank. The crit you already have lowers what more adds.",
      "Checked against the draft's published lists (Icy Veins, ConquestCapped, Wowhead, SixtySim): per point mp5 > healing power > Intellect ~ Spirit > crit at /gm mana high.",
      "Not modeled: overhealing per spell (one assumed rate), Inner Focus, Holy Nova, Power Infusion, which rank you actually cast.",
    },
  },
  shadow = {
    talents = {
      { "Shadowform", 1, "Shadow crits hit for 200% and your Shadow spells cost half: crit is worth twice as much, and mana goes twice as far" },
      { "Shadow Focus", 5, "+1% hit with Shadow spells per rank, counted toward your hit cap" },
      { "Meditation", 3, "half your Spirit regen keeps running while you cast at 3/3: the difference between running dry and not on a long boss" },
      { "Spirit Tap", 5, "double Spirit for 15 sec after a kill: Spirit is worth more while leveling (measured uptime once seen)" },
      { "Dark Inspiration", 5, "+3% Spirit per rank while up: more regen" },
      { "Mind Flay", 1, "your filler from 20; without it the wand fills the gaps and wand damage counts more" },
      { "Improved Mind Flay", 2, "each Mind Flay tick deals more than the last (+21% a channel at 2/2)" },
      { "Improved Mind Blast", 5, "Mind Blast cooldown 0.5 sec shorter per rank: more Mind Blasts" },
      { "Improved Shadow Word: Pain", 2, "one more Shadow Word: Pain tick per rank" },
      { "Devouring Contagion", 2, "-25% Devouring Plague cost per rank" },
      { "Mental Agility", 3, "-10% mana on instants at 3/3 (Shadow Word: Pain, Devouring Plague, Shadow Word: Death)" },
      { "Mental Strength", 5, "+2% Intellect per rank: more mana and crit" },
      { "Darkness", 5, "+2% Shadow damage per rank; multiplies, so it barely changes what stats are worth" },
      { "Shadow Weaving", 3, "+2% Shadow damage taken per stack, 5 stacks; multiplies Shadow, not the wand or Starshards" },
      { "Wand Specialization", 5, "+5% wand damage per rank: wand damage per second counts more" },
    },
    notes = {
      "Chosen automatically with most points in Shadow, and on a priest with no talents yet (or /gm profile shadow).",
      "The weights are for one kind of fight: a raid boss at 60 (3 min, 17% to hit, started full with a potion) or one mob your level below 60 (25 sec fights, 20 sec between them, 4% to hit). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Once the Combat tab has 5 minutes of yours, your own fight length and downtime replace those.",
      "Your score = your rotation (Shadow Word: Pain and Devouring Plague kept up, Mind Blast and Shadow Word: Death on cooldown, Mind Flay in between) in spell power units: its own base damage over its spell power, plus spell power. About 860 at 60.",
      "Crit: every Shadow spell crits, ticks included; with Shadowform a crit hits for 200%. Hit: a missed Mind Blast or Mind Flay is lost; a missed DoT costs a recast. Hit past the target's miss chance is worth 0.",
      "Mana: the model works out from your own mana bar and regen while casting whether a fight's rotation runs dry. If it does, Intellect, Spirit and mana per 5 are worth the spells they buy back (Intellect can pass a point of spell power); if not, /gm mana (or measured) sets them. Priced over how long one mana bar lasts in your fights.",
      "Haste only shortens Mind Blast and the global cooldown; the time it frees goes to Mind Flay, so it is worth little.",
      "Checked against ForeverDB's sim (no Meditation, 3 min: per spell power, Intellect 3.85, hit rating 1.39, haste rating 0.43; the model gives 2.4, 1.4 and 0.2 there) and SixtySim, MythicSim and DistillNote with Meditation (hit rating 0.9-1.2, crit rating 0.9-1.0, Intellect about 0.26).",
      "Not modeled: Vampiric Embrace, Inner Focus, Power Infusion, Shadow Word: Death's backlash, trinkets, which rank you actually cast.",
    },
  },  healing = {
    talents = {
      { "Mental Quickness", 2, "15% of your Intellect per rank becomes healing power as well as spell damage: with it, Intellect is one of your best stats" },
      { "Ancestral Knowledge", 5, "+2% Intellect per rank: more mana, more crit, and more healing through Mental Quickness" },
      { "Thundering Strikes", 5, "+1% crit per rank with all spells, heals included (read live from your character)" },
      { "Mindfulness", 3, "half your mana regeneration keeps running while you cast: Spirit is worth much more with it" },
      { "Tidal Focus", 5, "-1% mana per rank on heals" },
      { "Purification", 5, "+2% healing per rank; multiplies the spell's own base, so it lowers what each point of healing power adds in %" },
      { "Tidal Mastery", 5, "+1% crit per rank on heals only" },
      { "Improved Healing Wave", 5, "faster Healing Wave; more healing per second, but not per point of gear" },
      { "Healing Way", 3, "+6% Healing Wave per stack on the target" },
    },
    notes = {
      "Pick it by hand with /gm profile healing; it is chosen automatically only with most points in Restoration. Your damage talents stay where they are, so this is the profile for healing on a damage build.",
      "Score measures your healing output. 10 points = 1% of your score. Heals never miss, so hit and expertise score 0 and the hit cap is ignored.",
      "One cast heals for the spell's own base plus your healing power times the spell's share of it. Healing Wave's share is about 86% (3 second cast / 3.5, Forever keeps the Classic formula), and the addon uses the highest rank your level allows.",
      "+healing and +spell power both count. An item that reads 'healing by up to 48 and damage by up to 16' scores the 48; an item with spell damage only scores nothing here.",
      "Intellect is worth more than it looks: mana, spell crit, and with Mental Quickness 2/2 another 30% of it straight into healing power.",
      "Mana weights (Intellect, Spirit, mana per 5) are a judgment call, not sim output: there is no published Forever resto sim to check them against. /gm mana low||med||high moves them - 'low' for short fights where you never run dry, 'high' for long ones.",
      "Stamina and armor count: a healer who dies heals nothing. Crit counts at +50% per crit, diluted by the crit you already have.",
      "Not modeled: Chain Heal and overhealing, Healing Stream Totem, downranking, or which spell you actually cast. The Measurements tab can't help here either - the game's meter reports damage, not healing.",
    },
  },
  enhtank = {
    talents = {
      { "Spirit Weapons", 1, "parry (counted as survival) and +30% threat with Rockbiter Weapon; the 30% doesn't change what stats are worth" },
      { "Toughness", 5, "+2% Stamina per rank, so Stamina is worth more" },
      { "Anticipation", 3, "flat dodge; makes more avoidance slightly more valuable" },
      { "Mental Dexterity", 3, "each rank turns 33% of your Intellect into Attack Power" },
      { "Ancestral Knowledge", 5, "+2% Intellect per rank" },
      { "Mental Quickness", 2, "15% of your Intellect as spell damage per rank" },
      { "Flurry", 5, "melee crit worth more: more swings = more Rockbiter threat" },
      { "Elemental Devastation", 3, "spell crits give melee crit" },
      { "Maelstrom Weapon", 5, "spell damage worth a bit more" },
      { "Stormstrike", 1, "weapon DPS worth +0.3 more" },
    },
    notes = {
      "Chosen automatically when you're Enhancement with a shield equipped (or /gm profile enhtank). Two-handers and off-hand items other than shields are skipped.",
      "Score = threat part + survival part. Default 50/50; /gm tank <survival %> changes it (e.g. /gm tank 70 for harder dungeons). 10 points = 1% of your score.",
      "Threat (all of it x1.3 from Spirit Weapons with Rockbiter, which doesn't change what stats are worth): melee with Rockbiter Weapon (no Windfury) + Earth Shock (2x threat, 38.6% of spell power, cast on half its cooldowns) + Fire Nova (14.3% of spell power, 3 targets, half its cooldowns) + Lightning Shield orbs.",
      "Spell power therefore counts for much more than for DPS: your shocks, Fire Nova and Lightning Shield are a big share of your threat. The Character tab shows the split at your level.",
      "Survival = effective health: damage you can take before dying, after armor and avoidance. Uses your live health, armor, dodge, parry and block, against mobs 2 levels above you.",
      "Stamina = 10 health (+2% per Toughness rank, +4% health per Improved Reincarnation rank). Agility = 2 armor + 1% dodge per 20. Armor uses the game's own armor formula.",
      "Talent values (Improved Stormstrike reset chance, Reverberation, Concussion, Toughness, Improved Reincarnation, Improved Lightning Shield) are read from your own talent tooltips at login; if Blizzard changes them, the math follows.",
      "Forever ratings: 12 dodge, 15 parry, 5 block = 1% (level 60). 1 Defense Rating = 1 defense = 0.04% dodge, miss, parry, block and 0.04% fewer crits taken; fewer crits count double (spike damage). Strength adds block value (20 = 1) with a shield.",
      "Hit and crit help your spells' threat too (one Hit and one Crit stat in Forever). Reverberation shortens Earth Shock's cooldown and Concussion raises its damage, so both raise spell power's value.",
      "Expertise cap is 10% while leveling: from the front, mobs both dodge and parry. At level 60 they are 8% hit and 6.5% expertise (raid bosses).",
      "Mana counts double: it's a Shaman tank's main limit.",
      "Estimates: how often you cast Earth Shock and Fire Nova, pack size, Lightning Shield's coefficient, 85% physical damage taken, typical mob hit 20 + 5 x level (block value).",
      "Improved Stormstrike: each dodge or parry has a 50% chance per rank to reset Stormstrike (every one at 2/2), so dodge, parry, Agility and defense also add threat (enemy swings ~0.5 per sec, estimate).",
      "Not counted: Stoneskin Totem, Stormstrike's +20% to your next Earth Shock.",
    },
  },
  elemental = {
    talents = {
      { "Elemental Fury", 5, "+20% crit damage bonus per rank, so crit is worth more" },
      { "Ancestral Knowledge", 5, "+2% Intellect per rank" },
      { "Mental Quickness", 2, "15% of your Intellect as spell damage per rank" },
      { "Tidal Focus", 5, "+1% hit per rank, counted toward your hit cap" },
      { "Mindfulness", 3, "mana regen while casting, so Spirit is worth more" },
    },
    notes = {
      "Your score = spell power + 7 x level (an estimate of your spells' base damage, in spell power).",
      "School damage: Nature counts 88%, Fire 9%, Frost 3%.",
      "Checked against MythicSim's Elemental weights at 60 (31/11/9): per 1 spell damage, 1% hit 13.2, 1% haste 9.6, 1% crit 9.7, Nature damage 0.88. Sims assume a 2-minute raid fight where mana hardly matters; /gm mana low matches that.",
      "Hit cap: 4% while leveling (mobs your level). At level 60 it is 17% for raid bosses (level 63). Each 1% hit is worth 1 / your chance to land a spell, so it is worth more the further you are from the cap.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Intellect = 15 mana + spell crit (59.2 Intellect per 1%).",
      "Water Shield returns mana on spell crits, so crit also has a small mana value.",
    },
  },
  balance = {
    talents = {
      { "Nature's Reach", 2, "+2% spell hit per rank, counted toward your hit cap" },
      { "Vengeance", 5, "+20% crit bonus per rank on every Balance spell, DoT ticks too: a crit hits for 200% at 5/5" },
      { "Eclipse", 3, "each Wrath that lands banks 2 faster Starfires, and Wrath gets +7/13/20% crit: a missed Wrath costs about twice its own damage, so hit is worth more" },
      { "Nature's Grace", 1, "a crit from a cast gives 10% cast speed for 3 sec: crit also buys haste (measured uptime once seen)" },
      { "Improved Wrath", 5, "Starlight Wrath: Wrath and Starfire 0.1 sec faster and Wrath 10% cheaper per rank" },
      { "Improved Moonfire", 2, "+5% crit on Moonfire per point" },
      { "Insect Swarm", 1, "a Nature DoT, about 15% of your damage on a boss: more of your spell damage is Nature" },
      { "Nature's Splendor", 1, "one more tick on Moonfire and Insect Swarm: fewer recasts, more time for Starfire" },
      { "Moonglow", 3, "-3% mana cost per rank" },
      { "Moonkin Form", 1, "Omen of Clarity procs twice as often: cheaper casting" },
      { "Heart of the Wild", 5, "+4% Intellect per rank: more mana and crit" },
      { "Reflection", 3, "5% of your Spirit regen per rank keeps running while you cast" },
    },
    notes = {
      "Chosen automatically with most points in Balance, and on a druid with no talents yet (or /gm profile balance).",
      "Your score = your rotation (Moonfire and Insect Swarm kept up, Wrath to bank Eclipse, Starfire on the charges) in spell power units: each spell's own base damage over its spell power, plus spell power. About 1100 at 60 with 600 spell power. 10 points = 1% of your score.",
      "The weights are for one kind of fight: a raid boss at 60 (2 min, 16% to hit) or one mob your level below 60 (25 sec fights, 20 sec between them, 3% to hit). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Your own fight length, downtime and spell mix replace those once measured.",
      "Spell damage: Starfire and Moonfire are Arcane (about 62% of what spell damage adds on a boss), Wrath, Insect Swarm and Hurricane Nature. Arcane-only or Nature-only spell damage counts for that part only.",
      "Crit: every spell crits, DoT ticks too; with Vengeance a crit hits for 200%. Nature's Grace adds the haste a crit buys. Hit: a missed Starfire or Wrath is lost, a missed Wrath also loses its Eclipse charges, a missed DoT costs a recast. Hit past 1% short of the target's miss chance is worth 0.",
      "Haste: speeds every cast, not the DoT ticks; the time it frees goes to Starfire and Wrath.",
      "Mana: Intellect, Spirit and mana per 5 are priced over how long one mana bar lasts in your fights (a 2 min boss, or a few pulls), not a fixed 3 minutes. How much mana matters at all is /gm mana (or measured).",
      "Checked at 60 against MythicSim (38/0/13, one boss, 2 min; per spell power: hit rating 1.16, haste rating 1.00, crit rating 0.71, Intellect 0.21, Arcane 0.62 / Nature 0.38).",
      "Not modeled: Dreamstate, Innervate, Faerie Fire, Moonkin Aura's raid value, Improved Starfire's stun, Omen of Clarity beyond mana, which rank you actually cast.",
    },
  },
  feral = {
    talents = {
      { "Heart of the Wild", 5, "+4% Strength per rank in Cat Form" },
      { "Natural Instinct", 2, "+10% crit damage bonus per rank, so crit is worth more" },
      { "Sharpened Claws", 2, "flat crit; doesn't change what stats are worth" },
      { "Predatory Strikes", 3, "flat Attack Power by level; doesn't change what stats are worth" },
    },
    notes = {
      "Assumes Cat Form damage. In Bear Form the Feral Bear tank profile takes over (it stays until you go Cat Form again).",
      "Your score = (Attack Power + 9.2 x weapon DPS) / 0.78: about 22% of a cat's damage (bleeds, ability base damage) doesn't grow with Attack Power.",
      "Weapon DPS: Cat Form swings with your weapon's DPS (one swing a second), so the weapon isn't just a stat stick. Only white swings and Shred/Claw use it; Rip, Rake and Ferocious Bite grow with Attack Power alone, so 1 weapon DPS = 9.2 Attack Power (MythicSim: weapon damage 3.31 per Agility), not the 14 other melee get.",
      "Checked against MythicSim's Feral weights at 60 (9/32/10): per 1 Agility, Strength 0.89, 1% crit 10.9, 1% hit 6.9, 1% expertise 6.7, 1% haste 5.5, Attack Power 0.36. Hit and expertise are worth less than for other melee because most of a missed ability's energy comes back.",
      "Caps: while leveling 5% hit and 5% expertise (mobs your level). At level 60 they are for raid bosses: 8% hit, 6.5% expertise from behind. Past the cap they score 0.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Strength = 2 AP. Agility = 1 AP + crit (20 Agility per 1%).",
    },
  },
  bear = {
    talents = {
      { "Heart of the Wild", 5, "+4% Stamina per rank in bear forms, so Stamina is worth more" },
      { "Thick Hide", 3, "base armor, plus 2 armor per Defense point past 5 x your level at 3/3: Defense is worth a little armor too" },
      { "Natural Instinct", 2, "+10% crit damage bonus per rank, so crit is worth more" },
      { "Savage Fury", 2, "+5% Maul and Swipe damage per rank" },
      { "Feral Instinct", 3, "+10% Swipe damage per rank (dungeon packs)" },
      { "Primal Bite", 1, "a swing + 42 at triple threat every 6 sec: a big share of your threat" },
      { "Lacerate", 1, "the filler: its hit and bleed at x3.3 threat" },
      { "Blood Frenzy", 2, "crits give Rage for more Mauls, so crit is worth a little more" },
      { "Predatory Strikes", 3, "flat Attack Power by level; doesn't change what stats are worth" },
      { "Natural Reaction", 5, "flat dodge and Rage on dodge; read live from your character" },
    },
    notes = {
      "Chosen automatically for a Feral druid in Bear Form. It stays after you leave Bear Form (you look at gear in town in caster form) until you go Cat Form, which picks Feral (Cat) again. Or /gm profile bear.",
      "Your score = threat part + survival part. Default 45% survival / 55% threat, as for a Protection Warrior; /gm tank <survival %> changes it. 10 points = 1% of your score.",
      "Threat: white swings, Maul, Primal Bite, Lacerate and, on packs, Swipe. All of it grows with Attack Power and with the paw's weapon DPS (14 AP per 1 DPS, swings of 2.5 sec). Lacerate's bleed, Demoralizing Roar and Faerie Fire don't grow with gear.",
      "Hit: 8% against a raid boss. Expertise takes 1% off the boss's dodge and 1% off its parry (you hit it from the front), so it is worth twice hit; the cap shown is its dodge, 6.5%.",
      "Armor: armor on items counts x4.6 in Dire Bear Form (x2.8 in Bear Form below 40), so it is your best survival stat per point after Stamina. Agility's 2 armor isn't multiplied. Out of form the sheet's armor is scaled up to the form's for the math.",
      "Defense: at level 60 each point below 440 is worth 15 Stamina, because below it bosses can crit you. Past 440 it counts as dodge, miss and Thick Hide's armor. Below 60 there is no cap to chase.",
      "Dodge counts at a fraction of its on-paper value: a dodged hit gives you no Rage (Method's sims value dodge near 0). You can't parry or block in bear forms.",
      "No mana in Bear Form: Intellect, Spirit and mana per 5 score 0.",
      "Encounter: raid at 60 (one boss, Lacerate and Primal Bite), solo below 60; /gm contexts on scores for the context you pick. A dungeon pull is three mobs on you, so Swipe counts there.",
      "Checked at 60 against Method's Forever bear EP table (Dec 2026): per Attack Power, Strength 2.2, weapon DPS 14, 1% hit 40, 1% expertise 78, 1% crit 24, 1% haste 15; Stamina first on the survival side.",
      "Not modeled: Frenzied Regeneration, Barkskin, Enrage's armor loss, Feral Combat skill (no item stat for it), magic damage and the threat of taunts.",
    },
  },
  affliction = {
    talents = {
      { "Pandemic", 3, "+33% crit damage bonus per rank on DoTs and drains (DoTs can crit in Forever)" },
      { "Suppression", 5, "+1% hit per rank, counted toward your hit cap" },
      { "Fel Vitality", 3, "+5% mana per rank, so Intellect's mana is worth more" },
      { "Improved Life Tap", 2, "more mana per Life Tap, so Spirit is worth more" },
      { "Demonic Embrace", 5, "+3% Stamina per rank" },
      { "Malevolence", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Your score = spell power + 6 x level (an estimate of your spells' base damage, in spell power).",
      "School damage: Shadow 85%, Fire 15% (Immolate) while leveling; all Shadow at level 60.",
      "Checked against MythicSim's Affliction weights at 60 (35/11/5): per 1 spell damage, 1% crit 9.7, 1% hit 5.2, 1% haste 2.2. Hit counts about half as much as for other casters: a missed DoT is recast and costs one cast, not its whole damage. Haste is low because DoTs don't tick faster.",
      "Hit cap: 4% while leveling (mobs your level). At level 60 it is 17% for raid bosses (level 63). Each 1% hit is worth 1 / your chance to land a spell, so it is worth more the further you are from the cap.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Intellect = 15 mana + spell crit (60.6 Intellect per 1%).",
      "Wand DPS counts while leveling (0.6 per DPS, 0.2 at 60), since the wand is your filler.",
    },
  },
  demonology = {
    talents = {
      { "Demonic Pact", 1, "keeps your Demonic Sacrifice bonus with a different demon out: you get +15% to one school AND your demon's damage" },
      { "Demonic Sacrifice", 1, "Imp sacrificed: +15% Shadow; Succubus sacrificed: +15% Fire. Multiplies, so it shapes which school damage is worth more" },
      { "Master Demonologist", 5, "+10% to the school of the demon you keep out (Succubus Shadow, Imp Fire), for you and the demon" },
      { "Demonic Knowledge", 3, "spell power equal to your level for you and your demon (already in your character sheet)" },
      { "Demonic Brand", 3, "Searing Pain brands the target: your demon's next hits add 65-68 + 7.8% of your spell power. Hit counts for more: the brand fires on the demon's hits that land" },
      { "Ruin", 5, "Shadow Bolt, Searing Pain, Immolate and Soul Fire crit for 200%: crit is worth more" },
      { "Improved Shadow Bolt", 5, "Shadow variant: each Shadow Bolt crit gives +20% Shadow damage for 12 s, so crit is worth more again" },
      { "Decimation", 2, "below 35%: Fire variant casts fast, free Soul Fire; Shadow variant's Shadow Bolts hit harder" },
      { "Unholy Power", 5, "+10% demon damage" },
      { "Soul Link", 1, "+3% damage for you and the demon; it takes 30% of the damage you take" },
      { "Fel Vitality", 3, "+15% mana for you and the demon: Intellect's mana is worth more" },
      { "Demonic Energies", 2, "your Life Taps fill the demon's mana too: with the Imp out, Spirit is worth more" },
      { "Malevolence", 5, "+1% crit a rank on Shadow spells (leveling builds)" },
      { "Suppression", 5, "+1% hit a rank, counted toward your hit cap" },
    },
    notes = {
      "Chosen automatically with most points in Demonology (or /gm profile demonology).",
      "Two variants: Shadow (Succubus out, Imp sacrificed, Shadow Bolt filler) and Fire (Imp out, Succubus sacrificed, Searing Pain filler, Soul Fire in the execute). Picked from the demon that is out, else from your talents (Improved Shadow Bolt / Improved Sayaad vs Improved Imp / Aftermath).",
      "Your demon is about a fifth of your damage on a raid boss and about two fifths while leveling. It uses your spell hit and crit, and 10% of your spell power (17% as attack power), so hit and crit count for both of you while spell power mostly counts for you.",
      "The weights are for one kind of fight: a raid boss at 60 (2.5 min, 17% to hit) or one mob your level below 60 (your demon tanks, you DoT and Drain Life). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead. Once the Combat tab has 5 minutes of yours, your fight length, downtime and spell mix (demon included) replace those.",
      "Shadow damage counts about 78% of spell damage in the Shadow variant and Fire about 73% in the Fire variant; the other school about a fifth.",
      "Mana: Life Tap is your mana. Spirit adds to every tap, Intellect is 15 mana a bar, mana per 5 runs the whole horizon. Solo, the health you tap is a second bar, so Stamina is worth more.",
      "Checked at 60 against MythicSim (1% hit 13, crit 10.8, haste 8.7, Shadow 0.79, Fire 0.18 per spell damage, Shadow build) and Wowhead / ConquestCapped (hit about 10; crit about 10 Shadow, 7 Fire; haste 7 Shadow, 6 Fire).",
      "Not modeled: Doom/Agony timing, cooldown stacking, the demon dying, Soul Fire travel time, trinkets, and your demon's melee hit past your spell hit cap.",
    },
  },
  destruction = {
    talents = {
      { "Ruin", 5, "+20% crit damage bonus per rank, so crit is worth more" },
      { "Suppression", 5, "+1% hit per rank, counted toward your hit cap" },
      { "Fel Vitality", 3, "+5% mana per rank, so Intellect's mana is worth more" },
      { "Improved Life Tap", 2, "more mana per Life Tap, so Spirit is worth more" },
      { "Demonic Embrace", 5, "+3% Stamina per rank" },
    },
    notes = {
      "Your score = spell power + 7 x level (an estimate of your spells' base damage, in spell power).",
      "School damage: Shadow Bolt build Shadow 78%, Fire 22%. With the Incinerate talent (Fire build): Fire 65%, Shadow 35%, and haste is worth more.",
      "Checked against MythicSim's Destruction weights at 60 (20/0/31 Shadow Bolt): per 1 spell damage, 1% hit 11.4, 1% crit 11.8, 1% haste 7.9, Shadow damage 0.77, Fire damage 0.21.",
      "Hit cap: 4% while leveling (mobs your level). At level 60 it is 17% for raid bosses (level 63). Each 1% hit is worth 1 / your chance to land a spell, so it is worth more the further you are from the cap.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Intellect = 15 mana + spell crit (60.6 Intellect per 1%).",
      "Wand DPS counts while leveling (0.6 per DPS, 0.2 at 60).",
    },
  },
  assassination = {
    talents = {
      { "Mutilate", 1, "90% weapon damage + 40 with both weapons, +20% on a poisoned target: needs a dagger in the main hand (else Sinister Strike)" },
      { "Venom", 1, "Shank makes poisons hit 30% harder and land 20% more often for 6 sec: poisons worth more" },
      { "Vile Poisons", 5, "+4% poison damage per rank" },
      { "Improved Poisons", 5, "+2% chance per rank to apply a poison" },
      { "Seal Fate", 3, "builder crits add a combo point: crit also means more Eviscerates" },
      { "Lethality", 2, "+10% Mutilate and Sinister Strike crit damage per rank: crit worth more" },
      { "Puncturing Wounds", 3, "+5% Mutilate crit per rank" },
      { "Relentless Strikes", 5, "finishers give Energy back: more Mutilates" },
      { "Ruthlessness", 3, "finishers leave a combo point behind" },
      { "Improved Slice and Dice", 3, "Slice and Dice lasts longer: less Energy spent on it" },
      { "Aggression", 3, "+5% Eviscerate and Sinister Strike damage per rank" },
      { "Flawless Execution", 1, "Eviscerate costs 15 less Energy" },
      { "Dual Wield Specialization", 2, "+25% off-hand damage per rank" },
      { "Precision", 3, "+1% hit per rank, counted toward your hit cap" },
      { "Malice", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Chosen automatically with most points in Assassination (or /gm profile assassination).",
      "The weights are for one kind of fight: a raid boss at 60 (level 63, 3 min, 8% to hit, 6.5% dodged) or one mob your level below 60 (25 sec, 5% / 5%). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead (a dungeon is level 62 mobs, 6% / 6%). Once the Combat tab has 5 minutes of yours, your own fight length replaces the default.",
      "Your score = your damage (white swings, Mutilate, Eviscerate at 5 combo points, Shank, Instant Poison on the main hand, Deadly Poison on the off hand) in Attack Power units: what it would take in Attack Power alone. About 2700 at 60 in pre-raid gear. 10 points = 1% of your score.",
      "Poisons are about 40% of it. They are Nature damage, so a boss's armor doesn't reduce them, and they grow with Attack Power and crit but not weapon DPS: a point of weapon DPS is worth about 5 Attack Power in the main hand and 2.5 in the off hand, not 14.",
      "Energy: haste speeds up Energy as well as swings (Forever), so it buys more Mutilates too. Hit and expertise also make more combo points (a missed Mutilate gives none). Intellect and mana score 0.",
      "Caps: the hit table of the fight (8% hit and 6.5% expertise on a raid boss). Past the hit cap, dual-wield white swings keep missing for 19% more; hit there counts at a reduced rate.",
      "Checked against WoWSims' Forever Assassination weights at 60 (31/19/1, per 1 Attack Power): Agility 2.06, 1% crit 28.3, 1% hit 28, 1% expertise 27.7, 1% haste 19.3. The model is within 15% on each.",
      "Not modeled: Rupture, Envenom, Cold Blood's burst, Remorseless Attacks, armor penetration, Felstriker-style procs. A Mutilate build holding a sword prices it with Sinister Strike (Mutilate needs a dagger).",
    },
  },
  combat = {
    talents = {
      { "Dual Wield Specialization", 2, "+25% off-hand damage per rank, so off-hand DPS is worth more" },
      { "Precision", 3, "+1% hit per rank, counted toward your hit cap" },
      { "Weapon Expertise", 2, "+1% expertise per rank, counted toward your expertise cap" },
      { "Lethality", 2, "bigger ability crits, so crit is worth more" },
      { "Malice", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Your score = Attack Power + 14 x (main-hand DPS + off-hand DPS x off-hand factor).",
      "Main-hand DPS is worth 16 (abilities use it); off-hand DPS 7 to 10.5 depending on Dual Wield Specialization.",
      "Agility = 1 AP + crit (29 Agility per 1%). Strength = 1 AP.",
      "Hit above the cap still counts at 40% (dual-wield auto attacks miss more), up to +19%.",
      "Checked against MythicSim's Combat weights at 60 (21/30/0): per 1 Attack Power, Agility 1.81, 1% expertise 28, 1% hit 22.8, 1% crit 18.8, 1% haste 16.",
      "Caps: while leveling 5% hit and 5% expertise (mobs your level). At level 60 they are for raid bosses: 8% hit, 6.5% expertise from behind. Past the cap they score 0.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Two-handers are skipped: the build dual-wields.",
    },
  },
  subtlety = {
    talents = {
      { "Hemorrhage", 1, "the builder: 100% weapon damage, 145% with a dagger in the main hand; the target takes 15% more from Rupture and Garrote (else Sinister Strike)" },
      { "Ghostly Strike", 1, "every 20 sec: 125% weapon damage (180% with a main-hand dagger), and Garrote without Stealth" },
      { "Serrated Blades", 3, "ignores 3% of armor and +10% Rupture damage per rank" },
      { "Death Mark", 1, "a 5-point finisher every 10 sec: stores 60% of your damage for 6 sec, released up to 578 + 4% of Attack Power" },
      { "Boot Knife", 5, "Shank: 20% per rank to add 2 combo points" },
      { "Opportunity", 5, "+4% Garrote damage per rank" },
      { "Initiative", 3, "Garrote adds a combo point (certain at 3/3)" },
      { "Dirty Deeds", 2, "Garrote costs less Energy (10 per rank, guess)" },
      { "Ruthlessness", 3, "finishers leave a combo point behind" },
      { "Relentless Strikes", 5, "finishers give Energy back" },
      { "Improved Slice and Dice", 3, "Slice and Dice lasts longer: less Energy spent on it" },
      { "Lethality", 2, "+10% Hemorrhage and Sinister Strike crit damage per rank: crit worth more" },
      { "Efficient Strikes", 2, "Sinister Strike costs less (only without Hemorrhage)" },
      { "Precision", 3, "+1% hit per rank, counted toward your hit cap" },
      { "Malice", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Chosen automatically with most points in Subtlety (or /gm profile subtlety).",
      "The weights are for one kind of fight: a raid boss at 60 (level 63, 3 min, 8% to hit, 6.5% dodged) or one mob your level below 60 (25 sec, 5% / 5%). With /gm contexts on, /gm gear solo, dungeon or raid picks the fight instead (a dungeon is level 62 mobs, 6% / 6%). Once the Combat tab has 5 minutes of yours, your own fight length replaces the default.",
      "Your score = your damage (white swings, Hemorrhage, Ghostly Strike, Garrote, Rupture at 5 combo points, Death Mark, Shank, Eviscerate with what's left, Instant Poison on the main hand, Deadly Poison on the off hand) in Attack Power units: what it would take in Attack Power alone. About 2600 at 60 in pre-raid gear. 10 points = 1% of your score.",
      "Rupture and Garrote are about a quarter of it. They ignore armor and don't crit, so crit is worth less than for Assassination; hit and expertise are worth more (a missed builder gives no combo point).",
      "Energy: haste speeds up Energy as well as swings (Forever), so it buys more Hemorrhages. Combo points run short before Death Mark's cooldown does, so anything that lands more builders feeds Death Mark. Intellect and mana score 0.",
      "Caps: the hit table of the fight (8% hit and 6.5% expertise on a raid boss). Past the hit cap, dual-wield white swings keep missing for 19% more; hit there counts at a reduced rate.",
      "Checked against WoWSims' Forever Subtlety weights at 60 (12/8/31 Hemorrhage, per 1 Attack Power): expertise 24.2, hit 21.2, crit 22.8, haste 14.3 per 1%, Agility 1.93. The model is within 20% on each but haste (about 30% high: the Energy from haste). Raid confidence is low to medium: Subtlety is mostly played in PvP and its raid numbers are thin.",
      "Not modeled: Ambush and Premeditation openers, Backstab, Setup, Preparation and Vanish resets, armor penetration, Felstriker-style procs. Rupture's and Garrote's level 60 ranks are guesses.",
    },
  },
}

------------------------------------------------------------------------
-- The /gm window

------------------------------------------------------------------------
-- Character pane: what each equipped item is worth, upgrade glow
------------------------------------------------------------------------
local function HexRGB(h)
  return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end
local SLOT_BUTTONS = {
  [1] = "CharacterHeadSlot", [2] = "CharacterNeckSlot", [3] = "CharacterShoulderSlot", [15] = "CharacterBackSlot",
  [5] = "CharacterChestSlot", [9] = "CharacterWristSlot", [10] = "CharacterHandsSlot", [6] = "CharacterWaistSlot",
  [7] = "CharacterLegsSlot", [8] = "CharacterFeetSlot", [11] = "CharacterFinger0Slot", [12] = "CharacterFinger1Slot",
  [13] = "CharacterTrinket0Slot", [14] = "CharacterTrinket1Slot", [16] = "CharacterMainHandSlot",
  [17] = "CharacterSecondaryHandSlot", [18] = "CharacterRangedSlot",
}
local DOLL_SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [15] = "Back", [5] = "Chest", [9] = "Wrist", [10] = "Hands",
  [6] = "Waist", [7] = "Legs", [8] = "Feet", [11] = "Ring 1", [12] = "Ring 2", [13] = "Trinket 1", [14] = "Trinket 2",
  [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
-- share of a full item's stats each slot normally gets (head/chest/legs = 1)
local SLOT_BUDGET = { [1] = 1, [5] = 1, [7] = 1, [3] = 0.75, [10] = 0.75, [6] = 0.75, [8] = 0.75,
  [2] = 0.56, [9] = 0.56, [15] = 0.56, [11] = 0.56, [12] = 0.56, [13] = 0.7, [14] = 0.7, [17] = 0.56, [18] = 0.32 }
local TIER_COL = { "c0473a", "d4a03a", "4fbf5f" }

local function SlotUsed(prof, slot, c)
  if slot <= 15 and slot ~= 4 then return true end
  if slot == 16 then return true end
  local _, class = UnitClass("player")
  if slot == 17 then
    local mh = GetInventoryItemLink("player", 16)
    if mh then
      local getInfo = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
      local ok, _, _, _, loc = pcall(getInfo, mh)
      if ok and loc == "INVTYPE_2HWEAPON" then return false end
    end
    return prof.weapons == "dual" or prof.weapons == "tank" or prof.weapons == "caster"
  end
  if slot == 18 then return class == "HUNTER" or class == "WARLOCK" or class == "MAGE" or class == "PRIEST" or class == "ROGUE" or class == "WARRIOR" end
  return false
end



------------------------------------------------------------------------
-- Character-pane overlay. One name at file scope: Lua caps a file at 200
-- locals, and the helpers in here are only needed by each other.
------------------------------------------------------------------------
local Doll = {}
do
-- Doll.data is the cache, cleared with the upgrade cache
function Doll.Data()
  if Doll.data then return Doll.data end
  local key, prof = ActiveProfile()
  if not prof then return nil end
  local c = GetChar(prof)
  local w, D = Weights(key, prof, c)
  local hitCap, expCap = Caps(key, prof)
  local mode = DB.dollMode or "adjusted"
  local rows, ranked, pending = {}, {}, false
  for _, slot in ipairs(DOLL_SLOTS) do
    local link = GetInventoryItemLink("player", slot)
    if link then
      local st = ParseItem(link)
      if st then
        -- worth = what you'd lose with this slot empty (hit/expertise past the cap count 0)
        local c2 = setmetatable({ hitNow = c.hitNow - ItemHitPct(st, c.level), expNow = c.expNow - ItemExpPct(st, c.level) }, { __index = c })
        local v = ItemValue(st, {}, c2, w, prof, slot, hitCap, expCap)
        local weapon = slot == 16 or ((slot == 17 or slot == 18) and (st.wdps or 0) > 0)
        local r = { slot = slot, link = link, score = v, pct = v / D * 100, budget = SLOT_BUDGET[slot] or 0.56, weapon = weapon }
        r.adj = r.pct / r.budget
        rows[slot] = r
        if not weapon then ranked[#ranked + 1] = r end
      else
        pending = true
      end
    elseif SlotUsed(prof, slot, c) then
      rows[slot] = { slot = slot, empty = true }
    end
  end
  local function val(r) return mode == "raw" and r.pct or r.adj end
  -- weakest first; only used to split slots into weak/ok/strong tiers
  table.sort(ranked, function(a, b) return val(a) < val(b) end)
  local n = #ranked
  for i, r in ipairs(ranked) do
    r.rank = i
    r.tier = (i <= n / 3 and 1) or (i <= 2 * n / 3 and 2) or 3
  end
  -- bag upgrades: best one per slot
  local ups, list = {}, {}
  local numSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  local getLink = (C_Container and C_Container.GetContainerItemLink) or GetContainerItemLink
  if numSlots and getLink then
    for bag = 0, 4 do
      for i = 1, (numSlots(bag) or 0) do
        local link = getLink(bag, i)
        if link then
          local ok, r = pcall(CompareItem, link)
          if ok and r and r.slot and not r.tooLow and not r.wearNote and r.pct >= (DB.bagThreshold or 1) then
            local cur = ups[r.slot]
            if not cur or r.pct > cur.pct then ups[r.slot] = { link = link, pct = r.pct, slot = r.slot } end
          end
        end
      end
    end
  end
  for _, u in pairs(ups) do list[#list + 1] = u end
  table.sort(list, function(a, b) return a.pct > b.pct end)
  Doll.data = { rows = rows, ranked = ranked, ups = ups, upList = list, D = D, prof = prof, mode = mode, pending = pending, val = val }
  return Doll.data
end

-- for the equipped-item tooltip
DollSlotInfo = function(link)
  local d = Doll.Data()
  if not d then return nil end
  local key = ItemStringNoEnchant(link)
  for slot, r in pairs(d.rows) do
    if r.link and ItemStringNoEnchant(r.link) == key then return r, d end
  end
end

-- declared before DollOverlay: the slot-button hover hooks below close over it
local function SetEdges(f, hex)
  if not hex then for i = 1, 4 do f.edges[i]:Hide() end return end
  local r, g, b = HexRGB(hex)
  for i = 1, 4 do f.edges[i]:SetColorTexture(r, g, b, 1); f.edges[i]:Show() end
end

Doll.frames = {}
local function DollOverlay(slot)
  local f = Doll.frames[slot]
  if f then return f end
  local btn = _G[SLOT_BUTTONS[slot]]
  if not btn then return nil end
  f = CreateFrame("Frame", nil, btn)
  f:SetAllPoints(btn)
  f:SetFrameLevel(btn:GetFrameLevel() + 5)
  f.edges = {}
  for i = 1, 4 do f.edges[i] = f:CreateTexture(nil, "OVERLAY") end
  f.edges[1]:SetPoint("TOPLEFT"); f.edges[1]:SetPoint("TOPRIGHT"); f.edges[1]:SetHeight(2)
  f.edges[2]:SetPoint("BOTTOMLEFT"); f.edges[2]:SetPoint("BOTTOMRIGHT"); f.edges[2]:SetHeight(2)
  f.edges[3]:SetPoint("TOPLEFT"); f.edges[3]:SetPoint("BOTTOMLEFT"); f.edges[3]:SetWidth(2)
  f.edges[4]:SetPoint("TOPRIGHT"); f.edges[4]:SetPoint("BOTTOMRIGHT"); f.edges[4]:SetWidth(2)
  f.glow = f:CreateTexture(nil, "OVERLAY")
  f.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
  f.glow:SetBlendMode("ADD")
  f.glow:SetPoint("CENTER")
  f.glow:SetSize(btn:GetWidth() * 1.9, btn:GetHeight() * 1.9)
  f.glow:SetVertexColor(0.3, 1, 0.4)
  f.pct = f:CreateFontString(nil, "OVERLAY")
  f.pct:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
  f.pct:SetPoint("BOTTOM", 0, 2)
  f.up = f:CreateFontString(nil, "OVERLAY")
  f.up:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 10, "OUTLINE")
  f.up:SetPoint("TOPLEFT", 2, -2)
  f.up:SetTextColor(0.5, 1, 0.55)
  -- traffic-light borders: hovering ANY slot lights every slot's border
  -- (f.hex is the color Doll.Refresh last computed for each); leaving turns all off
  f.btn = btn
  f.hex = false -- false, not nil: "no color yet" must be a stored value
  SetEdges(f, nil)
  btn:HookScript("OnEnter", function() Doll.Light(true) end)
  btn:HookScript("OnLeave", function() Doll.Light(false) end)
  Doll.frames[slot] = f
  return f
end

function Doll.Light(on)
  for _, fr in pairs(Doll.frames) do SetEdges(fr, (on and fr.hex) or nil) end
end

local function RefreshDollPanel(d) end -- set below

function Doll.Refresh()
  if not PaperDollFrame or not PaperDollFrame:IsVisible() then return end
  local on = DB and DB.enabled and DB.doll
  local d = on and Doll.Data()
  local hovered = false
  for _, slot in ipairs(DOLL_SLOTS) do
    local f = DollOverlay(slot)
    if f then
      if f.btn:IsMouseOver() then hovered = true end
      local r = d and d.rows[slot]
      if not r then
        f.hex = false
        f:Hide()
      else
        f:Show()
        local up = d.ups[slot]
        if r.empty then
          f.hex = false; f.pct:SetText("") -- empty slots never get a coloured border
        else
          f.hex = (up and "4fbf5f") or (not r.weapon and TIER_COL[r.tier]) or false
          -- what this item is worth, not a change: no "+" (a negative keeps its "-") (#181)
          f.pct:SetText(string.format("%.1f%%", math.abs(r.pct) < 0.05 and 0 or r.pct))
          f.pct:SetTextColor(1, 1, 1)
        end
        f.glow:SetShown(up ~= nil)
        f.up:SetText(up and string.format("+%.1f%%", up.pct) or "")
      end
    end
  end
  Doll.Light(hovered)
  RefreshDollPanel(d)
end

local function BuildDollPanel()
  if Doll.panel or not PaperDollFrame then return end
  local p = CreateFrame("Frame", "GearMeterDollPanel", PaperDollFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
  p:SetSize(230, 10)  -- height set dynamically in RefreshDollPanel
  local anchor = CharacterFrame or PaperDollFrame
  -- saved drag offsets from before the panel moved under the window were measured from the
  -- window's top-right corner; they mean something else now, so drop them once
  if DB.dollPanelAnchor ~= "below" then DB.dollPanelX, DB.dollPanelY, DB.dollPanelAnchor = nil, nil, "below" end
  local function place()
    p:ClearAllPoints()
    -- default: directly below the character window, left edges aligned, so it reads as
    -- part of it; Doll.Fit flips it flush beside the window when below runs off-screen
    p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", DB.dollPanelX or 0, DB.dollPanelY or 0)
  end
  p.place = place
  place()
  -- drag to move; the spot is remembered (relative to the character window)
  p:SetMovable(true); p:EnableMouse(true); p:SetClampedToScreen(true)
  p:RegisterForDrag("LeftButton")
  p:SetScript("OnDragStart", p.StartMoving)
  p:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local l, t = self:GetLeft(), self:GetTop()
    local ar, at = anchor:GetLeft(), anchor:GetBottom()
    if l and t and ar and at then
      local scale = self:GetEffectiveScale() / anchor:GetEffectiveScale()
      DB.dollPanelX = math.floor(l * scale - ar + 0.5)
      DB.dollPanelY = math.floor(t * scale - at + 0.5)
    end
    place()
  end)
  if p.SetBackdrop then
    p:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
      tile = true, tileSize = 16, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })  -- the character frame's thick bronze edge
  end
  p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.title:SetPoint("TOPLEFT", 12, -10)
  p.title:SetText("GearMeter")
  -- upgrades section directly below the title
  p.upH = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.upH:SetPoint("TOPLEFT", 12, -28); p.upH:SetText("Upgrades in your bags")
  p.ups = {}
  for i = 1, 4 do
    local y = -46 - (i - 1) * 30
    local row = {}
    row.name = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.name:SetPoint("TOPLEFT", 12, y)
    row.name:SetWidth(150); row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
    row.slot = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall"); row.slot:SetPoint("TOPLEFT", 12, y - 12)
    row.val = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); row.val:SetPoint("TOPRIGHT", -10, y)
    row.val:SetTextColor(0.5, 1, 0.55)
    p.ups[i] = row
  end
  Doll.panel = p
end

-- Below the character window by default; if that would run off the bottom of the screen
-- (and the player hasn't dragged it elsewhere) sit flush against its right edge instead.
function Doll.Fit(p)
  if DB.dollPanelX or DB.dollPanelY then return end
  local anchor = CharacterFrame or PaperDollFrame
  local bottom = anchor.GetBottom and anchor:GetBottom()
  local h = p:GetHeight()
  if type(bottom) ~= "number" or type(h) ~= "number" then return end
  local scale = (p.GetEffectiveScale and anchor.GetEffectiveScale) and p:GetEffectiveScale() / anchor:GetEffectiveScale() or 1
  p:ClearAllPoints()
  if bottom - h * scale >= 0 then
    p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, 0)
  else
    p:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 0, 0)
  end
end

RefreshDollPanel = function(d)
  if not (DB and DB.enabled and DB.doll) then if Doll.panel then Doll.panel:Hide() end return end
  BuildDollPanel()
  local p = Doll.panel
  if not p then return end
  p:Show()
  if not d then p.title:SetText("GearMeter: no profile"); return end
  p.title:SetText(Header(nil, d.prof))
  local nShown = 0
  for i = 1, 4 do
    local row, u = p.ups[i], d.upList[i]
    if u then
      row.name:SetText(u.link); row.slot:SetText(SLOT_NAMES[u.slot] or ""); row.val:SetText(string.format("+%.1f%%", u.pct))
      row.name:Show(); row.slot:Show(); row.val:Show()
      nShown = nShown + 1
    else
      row.name:Hide(); row.slot:Hide(); row.val:Hide()
    end
  end
  if #d.upList == 0 then
    p.ups[1].name:SetText("|cff999999none above +" .. tostring(DB.bagThreshold or 1) .. "%|r"); p.ups[1].name:Show()
    nShown = 1
  end
  -- dynamic height: header at 28 + 18 to the first row, 30 per row, 16 bottom pad
  local rowCount = math.max(nShown, 1)
  local h = 46 + rowCount * 30 + 16
  p:SetHeight(h)
  Doll.Fit(p)
end

local dollPendingRefresh = false
function Doll.Schedule()
  Doll.data = nil
  if dollPendingRefresh then return end
  if not PaperDollFrame or not PaperDollFrame:IsVisible() then return end
  dollPendingRefresh = true
  local function run() dollPendingRefresh = false; SafeCall("character pane", Doll.Refresh) end
  if C_Timer and C_Timer.After then C_Timer.After(0.15, run) else run() end
end

ScheduleDollRef = Doll.Schedule
function Doll.Hook()
  if not PaperDollFrame then return end
  PaperDollFrame:HookScript("OnShow", Doll.Schedule)
  local f = CreateFrame("Frame")
  for _, e in ipairs({ "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "UNIT_INVENTORY_CHANGED" }) do pcall(f.RegisterEvent, f, e) end
  f:SetScript("OnEvent", Doll.Schedule)
end

------------------------------------------------------------------------
end

local GOLD, GRAY, WHITE, GREEN = "|cffe6c36a", "|cff999999", "|cffffffff", "|cff6fd17a"
local function H(t) return "\n" .. GOLD .. t .. "|r\n" end

local function Why(k, prof, c, hitCap, expCap)
  local L = c.level
  if k == "wdps" then
    if prof.wdpsWhy then return prof.wdpsWhy end
    return "damage added to every weapon swing (14 AP = 1 DPS)"
  end
  if k == "ohdps" then return "off-hand weapon damage, reduced by the off-hand penalty" end
  if k == "wanddps" then return "wand damage while leveling" end
  if k == "rangeddps" then return "Auto Shot and shot damage (14 ranged AP = 1 DPS)" end
  if k == "ammodps" then return "added to your ranged weapon's DPS" end
  if k == "rap" then return "your shots' main stat" end
  if k == "str" then return prof.weapons == "hunter" and "melee Attack Power only (barely matters)" or "Attack Power from Strength" end
  if k == "agi" then
    local t = {}
    if prof.agiAP then t[#t + 1] = prof.agiAP .. " " .. (prof.apLabel or "AP") end
    if prof.agiRAP then t[#t + 1] = prof.agiRAP .. " ranged AP" end
    if prof.agiCrit then t[#t + 1] = "crit (" .. prof.agiCrit .. " per 1%)" end
    t[#t + 1] = "2 armor"
    return table.concat(t, " + ")
  end
  if k == "int" then
    local ap = prof.intAP and prof.intAP(c) > 0 and (" + Attack Power (" .. (prof.intAPName or "talent") .. ")") or ""
    if prof.intSP and prof.intSP(c) > 0 then ap = ap .. " + spell damage (" .. (prof.intSPName or "talent") .. ")" end
    return "mana" .. ap .. ((prof.intCrit and prof.unit == "spell power") and " + spell crit" or "")
  end
  if k == "ap" then
    if prof.class == "HUNTER" then return "Attack Power on items counts for ranged too" end
    return "Attack Power" .. (prof.unit == "Attack Power" and "" or " (unused by this spec)")
  end
  if k == "heal" then return "how much more your heals land for" end
  if k == "sp" then
    if prof.healing then return "spell damage only: it doesn't heal, so it scores 0 here" end
    return prof.unit == "spell power" and "spell damage" or "partial: spells are part of your damage"
  end
  if k:match("^sp_") then return k:sub(4) .. "-only spell damage, by share of your damage" end
  if k == "critp" then return "value of +1% crit" end
  if k == "critr" then return string.format("%.1f rating = 1%% crit at your level", ratingPer(14, L)) end
  if k == "hitp" then return string.format("value of +1%% hit, only up to your cap (%.1f%% of %.1f%%)", c.hitNow, hitCap) end
  if k == "hitr" then return string.format("%.1f rating = 1%% hit, only up to your cap", ratingPer(10, L)) end
  if k == "expp" then return string.format("fewer dodges, only up to your cap (%.1f%% of %.1f%%)", c.expNow, expCap) end
  if k == "expr" then return string.format("%.1f rating = 1%% expertise", ratingPer(10, L)) end
  if k == "haster" then return string.format("%.1f rating = 1%% haste", ratingPer(10, L)) end
  if k == "mp5" or k == "spi" then return "mana regeneration (mana importance setting)" end
  if k == "sta" then return prof.pctLabel and "health, more effective health" or "survival: fewer deaths and less eating (judgment call)" end
  if k == "armor" then return prof.pctLabel and "less physical damage taken" or "survival (judgment call)" end
  if k == "pierce" then return "ignores enemy resistances" end
  if k == "dodgep" or k == "parryp" then return "avoidance: fewer hits taken" end
  if k == "dodger" then return string.format("%.1f rating = 1%% dodge", ratingPer(12, L)) end
  if k == "parryr" then return string.format("%.1f rating = 1%% parry", ratingPer(15, L)) end
  if k == "def" then return "0.04% dodge, miss, parry and block per point, and fewer crits taken" end
  if k == "defr" then return "1 Defense Rating = 1 defense in Forever" end
  if k == "blockp" or k == "blockr" or k == "blockv" then return "blocked hits lose your block value (shield only)" end
  return ""
end

local function TalentValue(name, v)
  if not v then return "?" end
  if name == "Reverberation" then return string.format("%.1f sec", v) end
  return string.format("%d%%", math.floor(v + 0.5))
end
local COL = { gold = "e6c36a", green = "4fbf5f", orange = "e08a3a", blue = "4a9eff", red = "c0473a", gray = "7a715f", teal = "3fb8a8", purple = "9b7fd4" }
local function Pct(x) return math.floor(x * 100 + 0.5) end
local function CapBar(label, now, cap)
  if cap <= 0 then return nil end
  local done = now >= cap - 0.005
  return string.format("@@bar~%s~%.3f~%s~%s", label, now / cap, done and COL.green or COL.blue,
    done and string.format("|cff7fe08acapped|r (%.1f%%)", cap) or string.format("%.1f / %.1f%%", now, cap))
end

local TabCharacter
do -- scoped: only TabCharacter reads these (main chunk's 200-local cap, see CLAUDE.md)
  -- Racial passives that change what a stat is worth (WoW Forever, from game data).
  -- Flat bonuses (Human +1% crit, Skyborne +2% haste) don't change weights; Dwarf +1% hit
  -- counts toward the hit cap; Orc Command (+5% pet damage) is in the hunter pet share.
  local RACIALS = {
    Human    = "Ruthless +1% crit (flat), The Human Spirit +10% Spirit (Spirit worth 10% more)",
    Dwarf    = "Artisan's Precision +1% hit (counted toward your hit cap)",
    NightElf = "Elune's Light +10% crit for 15 sec (cooldown, not counted)",
    Gnome    = "Expansive Mind +5% max mana (Intellect's mana worth 5% more)",
    Orc      = "Command +5% pet damage (hunter pet share); Blood Fury cooldown not counted",
    Scourge  = "no stat-related racials",
    Tauren   = "Endurance +5% health (no stat effect)",
    Troll    = "Berserking cooldown (not counted)",
    Skyborne = "Wind Blessed +2% haste (flat)",
  }

  -- measured: lines from Cal.DamageSplit (Cal is declared below this block, so the caller passes them)
  function TabCharacter(key, prof, manual, c, D, hitCap, expCap, measured, w)
    local _, class = UnitClass("player")
    local pts = TreePoints(class)
    local mc = c.manaUsed or DB.manaCare
    local manaName = ((mc <= 0.008 and "low") or (mc <= 0.02 and "medium") or "high")
      .. (c.manaAuto and " (measured from your play)" or "")
    local t = {}
    if c.level < 10 then
      t[#t + 1] = string.format("%s%s|r %s(%s; talents unlock at level 10)|r", WHITE, prof.name, GRAY, manual and "set manually" or "chosen by class")
    else
      t[#t + 1] = string.format("%s%s|r %s(%s, talents %d / %d / %d)|r", WHITE, prof.name, GRAY, manual and "set manually" or "chosen automatically", pts[1], pts[2], pts[3])
    end
    -- the numbers below describe the gear this profile is judged against, which is
    -- its own equipment set when you keep one, so say which
    if c.setUnread then
      t[#t + 1] = string.format("|cffff8080Your '%s' set isn't loaded|r %s(in the bank, most likely), so these are the stats you have on. Visit the bank once and it will use the set.|r", c.setUnread, GRAY)
    end
    if c.setName then
      -- prominent on purpose: swapping worn pieces does not move these numbers, which looks like a bug
      t[#t + 1] = string.format("|cffffd100These numbers are your '%s' equipment set, not the gear you have on.|r %sSwapping pieces here won't change them until you save the swap into that set (or change which set this profile uses: /gm gearset, or the Settings tab).|r", c.setName, GRAY)
      if c.setMissing then
        t[#t + 1] = string.format("|cffff8080%d slot%s of that set the game hasn't loaded yet|r %s(it is in the bank, most likely). Those slots are missing from these numbers. Visit the bank once, or reopen this in a moment.|r",
          c.setMissing, c.setMissing == 1 and "" or "s", GRAY)
      end
    end
    t[#t + 1] = ""

    -- stat chips
    local chips = { "Level=" .. c.level }
    if prof.weapons == "hunter" then
      chips[#chips + 1] = "Ranged AP=" .. c.rap
      chips[#chips + 1] = string.format("Ranged DPS=%.1f", c.rdps)
    elseif prof.healing then
      chips[#chips + 1] = "Healing power=" .. (c.heal or 0)
      chips[#chips + 1] = string.format("Mana=%d", UnitPowerMax and UnitPowerMax("player", 0) or 0)
      chips[#chips + 1] = "Health=" .. (c.hp or 0)
    elseif prof.unit == "spell power" then
      chips[#chips + 1] = "Spell power=" .. c.sp
      chips[#chips + 1] = string.format("Mana=%d", UnitPowerMax and UnitPowerMax("player", 0) or 0)
    else
      chips[#chips + 1] = "Attack Power=" .. c.ap
      chips[#chips + 1] = string.format("Weapon DPS=%.1f", c.wdps)
      if prof.class == "HUNTER" then
        chips[#chips + 1] = "Ranged AP=" .. c.rap
        chips[#chips + 1] = string.format("Ranged DPS=%.1f", c.rdps)
      end
    end
    if prof.tank then
      chips[#chips + 1] = "Health=" .. (c.hp or 0)
      chips[#chips + 1] = "1% of your score=10"
    else
      chips[#chips + 1] = string.format("1%% of your score=%.1f", D / 100)
    end
    t[#t + 1] = "@@chips~" .. table.concat(chips, ";")

    -- where the value comes from
    if prof.tank then
      local list, Dt, note = prof.threatParts(c)
      local seg = {}
      for _, e in ipairs(list) do
        if e[2] > 0 then seg[#seg + 1] = string.format("%s:%.4f:%s", e[1], e[2] / Dt, COL[e[3]]) end
      end
      t[#t + 1] = H("Where your threat comes from")
      t[#t + 1] = "@@stack~" .. table.concat(seg, ";")
      t[#t + 1] = GRAY .. note .. "|r"
      local sv = (DB.tankSurvival or prof.mix or 50) / 100
      t[#t + 1] = H("Score mix")
      t[#t + 1] = string.format("@@stack~Survival:%.3f:%s;Threat:%.3f:%s", sv, COL.green, 1 - sv, COL.gold)
      t[#t + 1] = GRAY .. "Change it with /gm tank <survival %>.|r"
    elseif prof.weapons == "hunter" then
      local share = prof.petShare(c)
      t[#t + 1] = H("Where your damage comes from")
      if share > 0 then
        t[#t + 1] = string.format("@@stack~Your shots:%.3f:%s;Pet:%.3f:%s", 1 - share, COL.blue, share, COL.orange)
        t[#t + 1] = GRAY .. "Crit helps both. Hit and haste only help your shots.|r"
      else
        t[#t + 1] = string.format("@@stack~Your shots:1:%s", COL.blue)
        t[#t + 1] = GRAY .. (c.level < 10 and "No pet yet: hunters get one at level 10. Until then all your damage is your own, and the weights count it that way."
          or "No pet counted (Lone Wolf, or Tame Beast not learned yet).") .. "|r"
      end
    elseif prof.key == "survival" then
      local x = prof.parts(c, true)
      t[#t + 1] = H("Your score: " .. math.floor(D + 0.5))
      local seg = {}
      for _, e in ipairs({ { "Your shots", x.r, COL.blue }, { "Melee", x.m, COL.gold }, { "Pet", x.s, COL.orange },
        { "Hawks", x.h, COL.green }, { "Traps", x.t, COL.purple }, { "Other", math.max(1 - x.r - x.m - x.s - x.h - x.t, 0), COL.gray } }) do
        if e[2] > 0.0005 then seg[#seg + 1] = string.format("%s:%.3f:%s", e[1], e[2], e[3]) end
      end
      t[#t + 1] = "@@stack~" .. table.concat(seg, ";")
      t[#t + 1] = GRAY .. "Where your damage comes from. Ranged AP moves your shots, pet and hawks; Strength only your melee. Hit helps everything but the pet.|r"
    elseif prof.healing then
      local Dh, own = prof.healParts(c)
      t[#t + 1] = H("Where one heal comes from")
      t[#t + 1] = string.format("@@stack~Your healing power:%.3f:%s;The spell's own base:%.3f:%s",
        math.max(Dh - own, 0) / Dh, COL.purple, own / Dh, COL.gray)
      t[#t + 1] = GRAY .. (prof.healNote or "Healing Wave takes about 86% of your healing power per cast (its 3 second cast / 3.5). The bigger the spell's own base, the less each extra point of healing power adds in %.") .. "|r"
    elseif prof.damageParts then
      local list, Dt, note = prof.damageParts(c)
      local seg = {}
      for _, e in ipairs(list) do
        if e[2] > 0 and Dt > 0 then seg[#seg + 1] = string.format("%s:%.4f:%s", e[1], e[2] / Dt, COL[e[3]]) end
      end
      t[#t + 1] = H("Where your damage comes from")
      t[#t + 1] = "@@stack~" .. table.concat(seg, ";")
      t[#t + 1] = GRAY .. note .. "|r"
    elseif prof.unit == "spell power" then
      local base = math.max(D - c.sp, 0)
      t[#t + 1] = H("Your score: " .. math.floor(D + 0.5))
      t[#t + 1] = string.format("@@stack~Spell power:%.3f:%s;Spells' base damage:%.3f:%s", c.sp / D, COL.purple, base / D, COL.gray)
      t[#t + 1] = GRAY .. "The bigger the base, the less each extra point of spell power adds in %.|r"
    else
      local oShare, oLabel = 0, nil
      if prof.other then oShare, oLabel = prof.other(c) end
      local wpart = math.max(D * (1 - oShare) - c.ap, 0)
      t[#t + 1] = H("Your score: " .. math.floor(D + 0.5))
      local wAP = prof.wdpsAP or 14
      t[#t + 1] = string.format("@@stack~Attack Power:%.3f:%s;Weapon DPS x%s:%.3f:%s", c.ap / D, COL.gold,
        wAP == math.floor(wAP) and string.format("%d", wAP) or string.format("%.1f", wAP), wpart / D, COL.orange)
        .. (oLabel and string.format(";%s:%.3f:%s", oLabel, oShare, COL.purple) or "")
      t[#t + 1] = GRAY .. "Crit, hit and haste are valued as a % of this base.|r"
    end
    -- type check: callers pass Caps(...) last, whose third return (defense cap) lands here
    -- the measured split is for damage dealers; tank and healer profiles don't show it (#185)
    if type(measured) == "table" and not prof.tank and not prof.healing then
      for _, line in ipairs(measured) do t[#t + 1] = line end
    end
    -- what used to live on the Weights tab (#186, #187)
    if type(w) == "table" then
      t[#t + 1] = H("Recommended stat priority right now")
      t[#t + 1] = Doll.Priority(prof, c, w, hitCap, expCap)
      local notes = Doll.CalNotes(c)
      if notes then t[#t + 1] = notes end
    end

    -- caps
    t[#t + 1] = H("Caps")
    t[#t + 1] = CapBar("Hit", c.hitNow, hitCap)
    local eb = CapBar("Expertise", c.expNow, expCap)
    if eb then t[#t + 1] = eb end
    t[#t + 1] = GRAY .. "Includes gear, talents and racials. Stats past the cap score 0.|r"

    -- tank defenses
    if prof.tank then
      local _, d = prof.survival(c)
      local _, _, defCap = Caps(key, prof)
      if defCap > 0 and c.defense then
        local done = c.defense >= defCap
        t[#t + 1] = string.format("@@bar~Defense~%.3f~%s~%s", math.min(c.defense / defCap, 1), done and COL.green or COL.blue,
          done and string.format("|cff7fe08acapped|r (%d): bosses can't crit you", defCap) or string.format("%d / %d: bosses can still crit you", c.defense, defCap))
      end
      t[#t + 1] = H("Defenses")
      t[#t + 1] = string.format("@@bar~Armor~%.3f~%s~%d%% less physical (vs %d)", d.dr / 0.75, COL.gold, Pct(d.dr), d.mob)
      local dodge, parry = (c.dodge or 0) / 100, ((c.parry or 0) > 0 and c.parry or 0) / 100
      t[#t + 1] = string.format("@@stack~Dodge:%.4f:%s;Parry:%.4f:%s;Miss:%.4f:%s;Hit you:%.4f:%s",
        dodge, COL.green, parry, COL.teal, 0.05, COL.blue, math.max(1 - dodge - parry - 0.05, 0), "3a3222")
      t[#t + 1] = string.format("%sBlock %.1f%%%s. Health %d.|r", GRAY, c.block or 0,
        c.shield and string.format(" (block value %d)", c.blockTotal or c.blockValue or 0) or " (no shield)", d.hp)
    end

    t[#t + 1] = H("Racials")
    t[#t + 1] = (c.race or "?") .. ": " .. (RACIALS[c.race or ""] or "none that affect stats")
    t[#t + 1] = H("Settings")
    t[#t + 1] = string.format("Mana importance: %s\nRatings scale with level: %s\nBag upgrade marks: %s (at least +%s%%)\nCharacter pane numbers: %s (/gm doll)\nWeight overrides for this profile: %d",
      manaName, DB.scale and "on" or "off", DB.bags and "on" or "off", tostring(DB.bagThreshold or 1),
      DB.doll and "on" or "off", (function() local n = 0; for _ in pairs(DB.overrides[key] or {}) do n = n + 1 end; return n end)())
    return table.concat(t, "\n")
  end
end

local function Priority(prof, c, w, hitCap, expCap)
  local t = {}
  local function chain(keys)
    local list = {}
    for _, k in ipairs(keys) do if w[k] and w[k] > 0.02 then list[#list + 1] = k end end
    table.sort(list, function(a, b) return w[a] > w[b] end)
    local out = {}
    for _, k in ipairs(list) do out[#out + 1] = string.format("%s%s|r %s(%.2f)|r", WHITE, STAT_NAMES[k], GRAY, w[k]) end
    return table.concat(out, " > ")
  end
  local n = 0
  local function line(txt) n = n + 1; t[#t + 1] = string.format("%d. %s", n, txt) end
  if (w.rangeddps or 0) > 0 then
    line("Ranged weapon DPS first when choosing a bow, gun or crossbow " .. GRAY .. "(1 DPS = " .. string.format("%.1f", w.rangeddps) .. " score)|r")
  end
  if prof.unit == "Attack Power" and (w.wdps or 0) > 0 then
    line("Weapon DPS first when choosing a weapon " .. GRAY .. "(1 DPS = " .. string.format("%.1f", w.wdps) .. " score)|r")
  end
  if (w.hitp or 0) > 0 then
    if c.hitNow < hitCap then
      line(string.format("Hit until %.1f%% %s(you have %.2f%%; worth %.2f per 1%%)|r", hitCap, GRAY, c.hitNow, w.hitp))
    else
      line(string.format("Hit: %scapped at %.1f%%, ignore it|r", GREEN, hitCap))
    end
  end
  if (w.expp or 0) > 0 and expCap > 0 then
    if c.expNow < expCap then
      line(string.format("Expertise until %.1f%% %s(you have %.2f%%)|r", expCap, GRAY, c.expNow))
    else
      line(string.format("Expertise: %scapped at %.1f%%, ignore it|r", GREEN, expCap))
    end
  end
  local primary = chain({ "str", "agi", "int", "spi", "sta" })
  if primary ~= "" then line("Primary stats: " .. primary) end
  local power = chain({ "heal", "sp", "sp_Shadow", "sp_Fire", "sp_Nature", "sp_Frost", "rap", "ap" })
  if power ~= "" then line((prof.healing and "Healing power: " or "Power: ") .. power) end
  local ratingKeys = { "critr", "haster" }
  if c.hitNow < hitCap then ratingKeys[#ratingKeys + 1] = "hitr" end
  if c.expNow < expCap then ratingKeys[#ratingKeys + 1] = "expr" end
  local ratings = chain(ratingKeys)
  if ratings ~= "" then line("Ratings: " .. ratings) end
  t[#t + 1] = GRAY .. (prof.healing
    and "Compare stats within the same line. Heals never miss, so hit and expertise are worth nothing here."
    or "Compare stats within the same line: an item rarely has as much hit as it has Strength. Hit and expertise above your cap are worth nothing.") .. "|r"
  return table.concat(t, "\n")
end

Doll.Priority = Priority

-- "Adjusted to how you play" block, or nil when nothing was adjusted
function Doll.CalNotes(c)
  if not (c.calNotes and #c.calNotes > 0) then return nil end
  local t = {}
  t[#t + 1] = H("Adjusted to how you play (" .. c.cal.ctx .. ", " .. math.floor(c.cal.time / 60) .. " min of combat)")
  for _, n in ipairs(c.calNotes) do
    t[#t + 1] = string.format("%s: model %d%%, measured %s%d%%|r, used %s%d%%|r", n[1], Pct(n[2]), WHITE, Pct(n[3]), GOLD, Pct(n[4]))
  end
  t[#t + 1] = GRAY .. (c.cal.b < 1 and string.format("Measurements count %d%% so far; fully after 30 minutes of combat. ", Pct(c.cal.b)) or "")
    .. "Crit, hit and haste values stay model-based. /gm log apply off for the model only.|r"
  return table.concat(t, "\n")
end

-- "Score per point of each stat" (heading included): the Weights tab and the Character tab's collapsed section
function Doll.ScoreList(key, prof, c, w, hitCap, expCap)
  local t = {}
  t[#t + 1] = H("Score per point of each stat")
  t[#t + 1] = GRAY .. "Sorted from most to least valuable. * = your manual override.|r\n"
  local list = {}
  for _, k in ipairs(STAT_ORDER) do if w[k] and w[k] > 0 then list[#list + 1] = k end end
  table.sort(list, function(a, b) return w[a] > w[b] end)
  local ov = DB.overrides[key] or {}
  for _, k in ipairs(list) do
    t[#t + 1] = string.format("%s%-6.2f|r %s%s|r%s  %s- %s|r", GREEN, w[k], WHITE, STAT_NAMES[k], ov[k] and "*" or "", GRAY, Why(k, prof, c, hitCap, expCap))
  end
  t[#t + 1] = "\n" .. GRAY .. "Percent stats (Crit %, Hit %) are per 1%. Ratings are per point. Hit and expertise only count up to your cap.|r"
  return table.concat(t, "\n")
end

local function TabWeights(key, prof, c, w, hitCap, expCap)
  local t = {}
  t[#t + 1] = H("Recommended stat priority right now")
  t[#t + 1] = Priority(prof, c, w, hitCap, expCap)
  local notes = Doll.CalNotes(c)
  if notes then t[#t + 1] = notes end
  t[#t + 1] = Doll.ScoreList(key, prof, c, w, hitCap, expCap)
  return table.concat(t, "\n")
end

local function TabTalents(key, prof)
  local info = INFO[key]
  local t = {}
  CheckTalents()
  if UnitLevel("player") < 10 then
    t[#t + 1] = H("Talents")
    t[#t + 1] = "Talents unlock at level 10. Until then the weights use no talents; the list below shows what will change the math once you take them."
  end
  t[#t + 1] = H("Talents that change the math (" .. prof.name .. ")")
  for _, row in ipairs(info.talents) do
    local r = TalentRank(row[1])
    local col = r > 0 and GREEN or GRAY
    t[#t + 1] = string.format("%s%s %d/%d|r\n   %s", col, row[1], r, row[2], row[3])
  end
  t[#t + 1] = "\n" .. GRAY .. "Talents with no rank are still listed: the weights change as soon as you take them.|r"
  t[#t + 1] = H("All talents read from your character")
  if not talentCache then talentCache = ReadTalents() end
  local list = {}
  for n, r in pairs(talentCache) do list[#list + 1] = n .. " " .. r end
  table.sort(list)
  t[#t + 1] = #list > 0 and table.concat(list, ", ") or (GRAY .. "none yet|r")
  return table.concat(t, "\n")
end

local function TabMath(key, prof)
  local info = INFO[key]
  local t = {}
  t[#t + 1] = H("How the score is calculated")
  t[#t + 1] = "1. Read both items' stats from their tooltips (without enchants).\n2. Multiply each stat by its score per point (Weights tab).\n3. Hit and expertise: only the part that fits under your cap counts, based on what the rest of your gear already gives.\n4. Score of new item minus score of current item = the number in the tooltip.\n5. Rings and trinkets: compared with your weaker one. Two-handers: compared with main hand + off hand."
  t[#t + 1] = H(prof.name .. " specifics")
  for _, n in ipairs(info.notes) do t[#t + 1] = "- " .. n end
  t[#t + 1] = H("Shared rules")
  t[#t + 1] = "- Crit: +1% crit = 1% more damage, times your crit damage bonus (talents raise it).\n- Hit: +1% hit = about 1% more damage while under the cap.\n- Ratings: 10 hit, 14 crit, 10 haste, 10 expertise per 1% at level 60" .. (DB.scale and ", fewer below 60 (assumed TBC-style scaling, unverified for Forever)" or "") .. ".\n- Mana stats (Intellect's mana, Spirit, mana per 5) depend on the mana importance setting.\n- Stamina and armor have small survival values; set them to 0 with /gm set sta 0 to judge on damage only."
  t[#t + 1] = H("Estimates (least certain)")
  t[#t + 1] = "- Your total score, especially for casters (spell power + a per-level base).\n- How much crit, haste and hit are worth relative to your total score.\n- School shares (for example how much of Affliction's damage is Fire).\nClose calls of a few score can go either way; trust large differences."
  return table.concat(t, "\n")
end

-- Full calculation for one item, stat by stat
local function FindItemLink(text)
  if not text or text == "" then return nil end
  local link = text:match("|H(item:[^|]+)|h") and text
  if link then return link end
  local name = text:gsub("^%s+", ""):gsub("%s+$", ""):lower()
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local _, l = getInfo(text)
  if l then return l end
  local function match(l2) return l2 and l2:match("%[(.-)%]") and l2:match("%[(.-)%]"):lower() == name end
  for s2 = 1, 19 do local l2 = GetInventoryItemLink("player", s2); if match(l2) then return l2 end end
  local C = C_Container
  for bag = 0, 4 do
    local n = (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
    for slot = 1, n do
      local l2 = (C and C.GetContainerItemLink and C.GetContainerItemLink(bag, slot)) or (GetContainerItemLink and GetContainerItemLink(bag, slot))
      if match(l2) then return l2 end
    end
  end
end

local function ExplainItem(link)
  local key, prof = ActiveProfile()
  if not prof then return "No profile for your class." end
  local slots, equipLoc, why = CheckItem(link, prof)
  if not slots then
    return H("Not compared") .. link .. "\n\nGearMeter doesn't compare this item for " .. prof.name .. ": " .. (why or "unknown reason") .. ".\nThis is the same check the tooltip uses."
  end
  local cand = ParseItem(link)
  if not cand then return "The game hasn't loaded this item yet. Hover it once and try again." end
  local c, w, D, hitCap, expCap, usedSet = CharFor(key, prof)
  local gear = usedSet and Sets.Gear(usedSet.id)

  local best, bestSlot, bestWorn, bestWornLink
  for _, slot in ipairs(slots) do
    local wl = Sets.Link(slot, gear)
    local worn = (wl and ParseItem(wl)) or {}
    local vNew = ItemValue(cand, worn, c, w, prof, slot, hitCap, expCap)
    local vOld = ItemValue(worn, worn, c, w, prof, slot, hitCap, expCap)
    if not best or vNew - vOld > best then best, bestSlot, bestWorn, bestWornLink = vNew - vOld, slot, worn, wl end
  end

  local t = {}
  t[#t + 1] = H("Item")
  t[#t + 1] = link .. "\nvs " .. (bestWornLink or "(empty slot)") .. string.format("  %s(slot %d)|r", GRAY, bestSlot)
  t[#t + 1] = "Profile " .. prof.name
  t[#t + 1] = H("Stat by stat:  (new - current) x score per point")
  local keys = {}
  local function used(k) return not SKIP[k] and not (w.defcap and (k == "def" or k == "defr")) end
  for k, v in pairs(cand) do if type(v) == "number" and used(k) then keys[k] = true end end
  for k, v in pairs(bestWorn) do if type(v) == "number" and used(k) then keys[k] = true end end
  local order, total = {}, 0
  for k in pairs(keys) do order[#order + 1] = k end
  table.sort(order)
  for _, k in ipairs(order) do
    local a, b = cand[k] or 0, bestWorn[k] or 0
    local wk = w[k]
    local note = ""
    if k == "wdps" then
      if bestSlot == 17 then wk = w.ohdps or 0; note = " (off-hand)" elseif bestSlot == 18 then wk = w.rangeddps or w.wanddps or 0; note = " (ranged weapon)" end
    end
    if wk and a ~= b then
      local v = (a - b) * wk
      total = total + v
      t[#t + 1] = string.format("%s%s|r%s: (%g - %g) x %.2f = %s%+.1f|r", WHITE, STAT_NAMES[k] or k, note, a, b, wk, color(v), v)
    elseif not wk and a ~= b then
      t[#t + 1] = string.format("%s%s|r: not used by this profile (0)", GRAY, STAT_NAMES[k] or k)
    end
  end
  -- hit and expertise with caps
  local function capped(label, itemPct, wornPct, now, cap, weight, soft)
    if itemPct == 0 and wornPct == 0 then return end
    local rest = now - wornPct
    local gNew = CappedGain(itemPct, wornPct, now, cap)
    local v = (gNew - math.min(wornPct, math.max(cap - rest, 0))) * weight
    t[#t + 1] = string.format("%s%s|r: new %.2f%%, current %.2f%%. Rest of your gear and talents give %.2f%%, cap %.1f%%,", WHITE, label, itemPct, wornPct, rest, cap)
    t[#t + 1] = string.format("   so %.2f%% vs %.2f%% counts: (%.2f - %.2f) x %.2f = %s%+.1f|r",
      gNew, math.min(wornPct, math.max(cap - rest, 0)), gNew, math.min(wornPct, math.max(cap - rest, 0)), weight, color(v), v)
    total = total + v
  end
  capped("Hit", ItemHitPct(cand, c.level), ItemHitPct(bestWorn, c.level), c.hitNow, hitCap, w.hitp or 0)
  capped("Expertise", ItemExpPct(cand, c.level), ItemExpPct(bestWorn, c.level), c.expNow, expCap, w.expp or 0)
  if w.defcap and (ItemDef(cand) ~= 0 or ItemDef(bestWorn) ~= 0) then
    local _, _, defCap = Caps(key, prof)
    local dN, dO, now = ItemDef(cand), ItemDef(bestWorn), c.defense or 0
    local rest = now - dO
    local uN, uO = CappedGain(dN, dO, now, defCap), CappedGain(dO, dO, now, defCap)
    local v = (uN - uO) * w.defcap + ((dN - uN) - (dO - uO)) * (w.def or 0)
    t[#t + 1] = string.format("%sDefense|r: new %d, current %d. Without this slot you have %d, cap %d,", WHITE, dN, dO, rest, defCap)
    t[#t + 1] = string.format("   below the cap: (%d - %d) x %.2f; past it: (%d - %d) x %.2f = %s%+.1f|r",
      uN, uO, w.defcap, dN - uN, dO - uO, w.def or 0, color(v), v)
    total = total + v
  end
  if WEAPON_KIND[equipLoc] == "2h" then
    local oh = GetInventoryItemLink("player", 17)
    local ohSt = oh and ParseItem(oh)
    if ohSt then
      local v2 = ItemValue(ohSt, ohSt, c, w, prof, 17, hitCap, expCap)
      total = total - v2
      t[#t + 1] = string.format("%sOff-hand you'd remove|r %s: %s%+.1f|r", WHITE, oh, color(-v2), -v2)
    end
  end
  t[#t + 1] = H("Result")
  t[#t + 1] = string.format("Total: %s%+.1f score|r", color(total), total)
  if prof.pctLabel then
    t[#t + 1] = string.format("10 points = 1%% of your score, so %+.1f points = %s%+.1f%% of your score|r", total, color(total), total / D * 100)
  else
    t[#t + 1] = string.format("Your score is %.0f, so %+.1f / %.0f = %s%+.1f%% of your score|r", D, total, D, color(total), total / D * 100)
  end
  if cand._proc or bestWorn._proc then t[#t + 1] = GRAY .. "A chance-on-hit effect on one of the items is not counted.|r" end
  for _, e in ipairs(cand._cond or {}) do
    t[#t + 1] = GRAY .. (STAT_NAMES[e.key] or e.key) .. " that only applies " .. e.text .. " is not counted (it isn't there otherwise).|r"
  end
  for _, e in ipairs(bestWorn._cond or {}) do
    t[#t + 1] = GRAY .. "your current item's " .. (STAT_NAMES[e.key] or e.key) .. " that only applies " .. e.text .. " is not counted (it isn't there otherwise).|r"
  end
  t[#t + 1] = "\n" .. GRAY .. "Each score per point comes from the Weights tab; why each stat is worth that is in the Math tab.|r"
  return table.concat(t, "\n")
end

------------------------------------------------------------------------
-- Combat measurements (phase 1: record and show only; weights don't use them yet)
-- Per character / profile / context:  DB.cal[char][profile][solo|dungeon|raid]
--
-- WoW Forever forbids the combat log to addons: even registering its event raises
-- the "blocked from an action only available to the Blizzard UI" popup. NEVER
-- register it. Damage comes from the game's own meter (C_DamageMeter), which is
-- readable only out of combat: after each fight we read the Overall totals for
-- the player and add the difference since the previous read.
------------------------------------------------------------------------
local Cal = {}
do
  local SCHOOL_COL = { Physical = "e6c36a", Fire = "e08a3a", Nature = "4fbf5f", Frost = "4a9eff", Shadow = "9b7fd4", Arcane = "d47fc4", Holy = "f0e08a", Other = "7a715f" }
  -- the meter gives no damage school, so the common spells of the supported specs are listed here
  local SCHOOLS = {
    Physical = { "Stormstrike", "Windfury Attack", "Windfury Weapon", "Raptor Strike", "Mongoose Bite", "Multi-Shot", "Aimed Shot", "Wing Clip",
      "Strider Kick", "Lacerating Strikes", "Counterattack", "Summon Hawk",
      "Claw", "Bite", "Gore", "Furious Howl", "Sinister Strike", "Eviscerate", "Backstab", "Mutilate", "Shank", "Rupture", "Garrote", "Ambush", "Hemorrhage", "Ghostly Strike", "Death Mark", "Shred", "Ferocious Bite", "Rake", "Rip", "Mangle", "Cleave",
      "Shield Slam", "Revenge", "Heroic Strike", "Sunder Armor", "Thunder Clap", "Rend", "Deep Wounds", "Execute", "Concussion Blow",
      "Shield Bash", "Overpower", "Hamstring", "Mortal Strike", "Bloodthirst", "Whirlwind", "Slam", "Mocking Blow", "Pummel", "Spearing Strike" },
    Nature = { "Earth Shock", "Lightning Bolt", "Chain Lightning", "Lightning Shield", "Serpent Sting", "Lightning Breath", "Scorpid Poison", "Wrath", "Thorns", "Instant Poison", "Deadly Poison",
      "Insect Swarm", "Hurricane", "Entangling Roots" },
    Fire = { "Flame Shock", "Fire Nova", "Fire Nova Totem", "Searing Totem", "Magma Totem", "Flametongue Attack", "Flametongue Weapon", "Immolate", "Searing Pain",
      "Conflagrate", "Rain of Fire", "Hellfire", "Soul Fire", "Firebolt", "Fire Shield", "Immolation Trap", "Explosive Trap", "Fire Breath", "Incinerate",
      "Fireball", "Pyroblast", "Scorch", "Fire Blast", "Flamestrike", "Blast Wave", "Ignite", "Frostfire Bolt" },
    Frost = { "Frost Shock", "Frostbrand Attack", "Frostbrand Weapon", "Frostbolt", "Cone of Cold", "Frost Nova", "Blizzard", "Ice Lance" },
    Shadow = { "Shadow Bolt", "Corruption", "Curse of Agony", "Curse of Doom", "Bane of Agony", "Bane of Doom", "Bane of Havoc", "Drain Life", "Drain Soul", "Siphon Life", "Death Coil", "Shadowburn",
      "Lash of Pain", "Unstable Affliction", "Haunt", "Wrack", "Dark Pact", "Shadow Bite", "Torment", "Suffering", "Seed of Corruption",
      "Mind Flay", "Mind Blast", "Shadow Word: Pain", "Devouring Plague", "Shadow Word: Death", "Shadowguard", "Touch of Weakness" },
    Arcane = { "Arcane Shot", "Volley", "Arcane Blast", "Arcane Missiles", "Arcane Explosion", "Arcane Wrath", "Starshards", "Starfire", "Moonfire" },
    Holy = { "Smite", "Holy Fire", "Holy Nova", "Penance",
      "Seal of Command", "Seal of Righteousness", "Seal of Fury", "Judgement", "Judgement of Command",
      "Judgement of Righteousness", "Judgement of Fury", "Holy Strike", "Consecration", "Hammer of Wrath",
      "Exorcism", "Holy Wrath", "Holy Shock" },
  }
  local SCHOOL_OF = {}
  for school, list in pairs(SCHOOLS) do for _, n in ipairs(list) do SCHOOL_OF[n] = school end end
  -- cast by your demon but reported under your name
  local PET_OWNED = { ["Fire Shield"] = true }
  local WHITE_HIT = { ["Auto Attack"] = true, ["Melee"] = true, ["Attack"] = true, ["Melee Attack"] = true }
  local RANGED_AUTO = { ["Auto Shot"] = true, ["Shoot"] = true, ["Shoot Bow"] = true, ["Shoot Gun"] = true, ["Shoot Crossbow"] = true }
  local WATCH = {
    enhancement = { { "player", "Flurry" }, { "player", "Elemental Devastation" } },
    enhtank = { { "player", "Flurry" }, { "player", "Lightning Shield" } },
    protection = { { "player", "Shield Block" }, { "player", "Enrage" } },
    fury = { { "player", "Flurry" }, { "player", "Enrage" } },
    assassination = { { "player", "Slice and Dice" }, { "player", "Venom" } },
    subtlety = { { "player", "Slice and Dice" } },
    arms = { { "player", "Enrage" }, { "player", "Sweeping Strikes" } },
    fire = { { "player", "Heating Up" }, { "player", "Combustion" }, { "player", "Clearcasting" } },
    frost = { { "player", "Fingers of Frost" }, { "player", "Missile Barrage" }, { "player", "Clearcasting" } },
    arcane = { { "player", "Arcane Blast" }, { "player", "Missile Barrage" }, { "player", "Clearcasting" }, { "player", "Arcane Power" } },
    affliction = { { "player", "Shadow Trance" } },
    demonology = { { "player", "Decimation" }, { "pet", "Demonic Brand" } },
    holypaladin = { { "player", "Infusion of Light" } },
    restodruid = { { "player", "Innervate" }, { "player", "Clearcasting" } },
    retribution = { { "player", "Vengeance" } },
    balance = { { "player", "Eclipse" }, { "player", "Nature's Grace" }, { "player", "Clearcasting" } },
    protpaladin = { { "player", "Holy Shield" }, { "player", "Redoubt" } },
    holypriest = { { "player", "Spirit Tap" } },
    discipline = { { "player", "Spirit Tap" } },
    shadow = { { "player", "Spirit Tap" }, { "player", "Dark Inspiration" } },
    beastmastery = { { "pet", "Frenzy" }, { "pet", "Bestial Wrath" }, { "player", "Rapid Fire" } },
    survival = { { "player", "Rapid Fire" }, { "player", "Quick Strikes" } },
    bear = { { "player", "Enrage" }, { "player", "Frenzied Regeneration" } },
  }
  local function secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
  local state = { inCombat = false, tick = 0, meter = "not read yet", reads = 0 }
  Cal.state = state

  local function Context()
    local inInst, kind = false, nil
    if IsInInstance then inInst, kind = IsInInstance() end
    local ctx
    if not inInst then ctx = "solo"
    elseif kind == "party" then ctx = "dungeon"
    elseif kind == "raid" then ctx = "raid" end
    -- battlegrounds and arenas aren't recorded; with the split off every fight pools in "solo"
    if ctx and not DB.contexts then return "solo" end
    return ctx
  end
  Cal.Context = Context

  local function Store(create)
    local key = ActiveProfile()
    local ctx = Context()
    if not key or not ctx then return nil end
    DB.cal = DB.cal or {}
    local ck = CharKey()
    local a = DB.cal[ck]; if not a then if not create then return nil end a = {}; DB.cal[ck] = a end
    local b = a[key]; if not b then if not create then return nil end b = {}; a[key] = b end
    local s = b[ctx]
    if not s then
      if not create then return nil end
      s = { time = 0, fights = 0, src = {}, samples = 0, manaLow = 0, manaEnd = 0, manaEndN = 0, buffs = {},
            manaStart = 0, manaStartN = 0, heal = {} }
      b[ctx] = s
    end
    s.src = s.src or {}
    s.heal = s.heal or {}
    return s, key, ctx
  end
  Cal.Store = Store

  local function Clean(name) return (tostring(name or "?"):gsub("[~;:=|]", " ")) end

  local function SpellName(id)
    local n
    if C_Spell and C_Spell.GetSpellName then n = C_Spell.GetSpellName(id)
    elseif C_Spell and C_Spell.GetSpellInfo then local i = C_Spell.GetSpellInfo(id); n = i and i.name
    elseif GetSpellInfo then n = GetSpellInfo(id) end
    return n or ("spell " .. tostring(id))
  end

  -- Overall totals for the player from the game's meter; nil while they're hidden (in combat)
  -- Forever's meter reports more than damage; find the healing total if it is offered
  local function HealType()
    if state.healType ~= nil then return state.healType or nil end
    local M = Enum and Enum.DamageMeterType
    state.healType = false
    if type(M) == "table" then
      for k, v in pairs(M) do
        if type(k) == "string" and k:lower():find("heal") and type(v) == "number" then state.healType = v; break end
      end
    end
    return state.healType or nil
  end

  local function ReadMeter(current, kind)
    local DM = C_DamageMeter
    if not (DM and DM.GetCombatSessionSourceFromType) then state.meter = "this client has no built-in damage meter"; return nil end
    if DM.IsDamageMeterAvailable then
      local ok, avail, reason = pcall(DM.IsDamageMeterAvailable)
      if ok and avail == false then state.meter = "the game's damage meter is unavailable (" .. tostring(reason) .. ")"; return nil end
    end
    local T = Enum and Enum.DamageMeterSessionType
    local M = Enum and Enum.DamageMeterType
    local ok, src = pcall(DM.GetCombatSessionSourceFromType, current and ((T and T.Current) or 1) or ((T and T.Overall) or 0), kind or (M and M.DamageDone) or 0, UnitGUID("player"))
    if not ok then state.meter = "the game refused the read"; return nil, true end
    if src == nil then state.meter = "ok"; return {} end
    local ok2, snap = pcall(function()
      if secret(src) then return false end
      local spells = src.combatSpells
      if spells == nil then return {} end
      if secret(spells) then return false end
      local out = {}
      for _, sp in ipairs(spells) do
        local id, amt, cn = sp.spellID, sp.totalAmount, sp.creatureName
        if secret(id) or secret(amt) or secret(cn) then return false end
        if type(amt) == "number" and id ~= nil then
          cn = (type(cn) == "string" and cn ~= "") and cn or nil
          local k = tostring(id) .. "/" .. (cn or "")
          local e = out[k]
          if e then e.amt = e.amt + amt else out[k] = { amt = amt, id = id, cn = cn } end
        end
      end
      return out
    end)
    if not ok2 or snap == false then state.meter = "still hidden (combat)"; return nil, true end
    state.meter = "ok"
    return snap
  end

  local function Apply(snap)
    local prev = state.snap
    -- an empty reading right after a non-empty one is the meter not being ready, not a reset:
    -- ignore it (a real reset shows up at the next fight as totals that went down)
    if prev and next(prev) ~= nil and next(snap) == nil then return end
    state.snap = snap
    if not prev then return end -- first read after login: baseline only, so nothing is counted twice
    local s = Store(true)
    if not s then return end
    -- a meter reset (by you or a meter addon) makes totals drop: start over from zero
    local pt, nt = 0, 0
    for _, e in pairs(prev) do pt = pt + e.amt end
    for _, e in pairs(snap) do nt = nt + e.amt end
    if nt < pt then prev = {} end
    -- The login baseline came back empty but this reading holds more than the fight that just
    -- ended: the meter still carries damage from before this login (possibly another character's).
    -- Count only the last fight.
    if pt == 0 and nt > 0 and (state.seen or 0) <= 1 then
      local cur = ReadMeter(true)
      local ct = 0
      if cur then for _, e in pairs(cur) do ct = ct + e.amt end end
      if cur and ct > 0 and nt > ct * 1.1 then
        prev = {}
        for k, e in pairs(snap) do prev[k] = { amt = e.amt - ((cur[k] and cur[k].amt) or 0) } end
        state.carry = (state.carry or 0) + 1
      end
    end
    local petName = UnitName and UnitName("pet")
    for k, e in pairs(snap) do
      local d = e.amt - ((prev[k] and prev[k].amt) or 0)
      if d > 0 then
        local name = SpellName(e.id)
        local kind = (not e.cn and "me") or ((petName and e.cn == petName) and "pet" or "guardian")
        if kind == "me" and PET_OWNED[name] then kind = "pet" end
        local school = SCHOOL_OF[name]
        local label
        if WHITE_HIT[name] and kind == "guardian" and tostring(e.cn):find("Totem") then
          -- a totem's "attack" is its spell (Searing Totem shoots fire)
          school = tostring(e.cn):find("Searing") and "Fire" or (tostring(e.cn):find("Magma") and "Fire") or "Nature"
          label = e.cn
        elseif WHITE_HIT[name] then
          school = "Physical"
          label = (kind == "me" and "Melee (white hits)") or (kind == "pet" and "Pet melee") or (e.cn .. " melee")
        elseif RANGED_AUTO[name] then
          school = "Physical"; label = name
        else
          label = (kind == "me" and name) or (kind == "pet" and ("Pet " .. name)) or (e.cn .. " " .. name)
        end
        label = Clean(label)
        local r = s.src[label]
        if not r then
          r = { d = 0, school = school or "Other", kind = kind }
          if kind == "me" and not WHITE_HIT[name] and not RANGED_AUTO[name] then r.proc = not KnowsSpell(name) end
          s.src[label] = r
        end
        r.d = r.d + d
      end
    end
  end

  -- healing is recorded the same way: totals only, so take the difference each time
  local function ApplyHeal(snap)
    local prev = state.healSnap
    if prev and next(prev) ~= nil and next(snap) == nil then return end
    state.healSnap = snap
    if not prev then return end
    local s = Store(true)
    if not s then return end
    local pt, nt = 0, 0
    for _, e in pairs(prev) do pt = pt + e.amt end
    for _, e in pairs(snap) do nt = nt + e.amt end
    if nt < pt then prev = {} end
    for k, e in pairs(snap) do
      local d = e.amt - ((prev[k] and prev[k].amt) or 0)
      if d > 0 then
        local name = Clean(SpellName(e.id))
        local label = e.cn and (Clean(e.cn) .. " " .. name) or name
        local r = s.heal[label]
        if not r then r = { h = 0 }; s.heal[label] = r end
        r.h = r.h + d
      end
    end
  end

  local function TryRead(attempt)
    if state.inCombat then return end -- the next fight's end will pick up everything
    local snap, retry = ReadMeter()
    if snap then
      state.reads = state.reads + 1
      Apply(snap)
      Doll.LiveSoon()
      local ht = HealType()
      if ht then
        local hsnap = ReadMeter(false, ht)
        if hsnap then ApplyHeal(hsnap) end
      end
    elseif retry and attempt < 5 and C_Timer and C_Timer.After then
      C_Timer.After(2, function() SafeCall("combat meter", TryRead, attempt + 1) end)
    end
  end
  Cal.TryRead = TryRead

  -- true / false, or nil when the game won't say. On WoW Forever AuraUtil.FindAuraByName
  -- throws (its data provider lacks GetAuraDataBySpellName), which once left every buff
  -- uptime empty. And in combat the game hides buffs: a hidden buff reads exactly like a
  -- missing one, so "not up" is only believed when the game says this aura isn't hidden.
  local function HasBuff(unit, name)
    if not UnitExists or not UnitExists(unit) then return false end
    local P = C_Secrets and C_Secrets.ShouldSpellAuraBeSecret
    if P then
      local ok, hid = pcall(P, name)
      if not ok or secret(hid) or hid ~= false then return nil end
    end
    local UA = C_UnitAuras
    if UA and UA.GetAuraDataBySpellName then
      local ok, aura = pcall(UA.GetAuraDataBySpellName, unit, name, "HELPFUL")
      if ok and not secret(aura) then return aura ~= nil end
    end
    if UnitBuff then
      local ok, found = pcall(function()
        for i = 1, 40 do
          local n = UnitBuff(unit, i)
          if n == nil then return false end
          if secret(n) then return nil end
          if n == name then return true end
        end
        return false
      end)
      if ok and found ~= nil then return found end
    end
    if AuraUtil and AuraUtil.FindAuraByName then
      local ok, a = pcall(AuraUtil.FindAuraByName, name, unit, "HELPFUL")
      if ok and not secret(a) then return a ~= nil end
    end
    return nil
  end

  local function ManaFrac()
    local max = UnitPowerMax and UnitPowerMax("player", 0) or 0
    local cur = UnitPower and UnitPower("player", 0) or 0
    if secret(max) or secret(cur) then return nil end
    if not max or max <= 0 then return nil end
    return cur / max
  end

  local function Tick()
    local s, key = Store(true)
    if not s then return end
    s.samples = s.samples + 1
    local okm, m = pcall(ManaFrac)
    if okm and m and m < 0.2 then s.manaLow = s.manaLow + 1 end
    for _, wb in ipairs(WATCH[key] or {}) do
      local ok, has = pcall(HasBuff, wb[1], wb[2])
      -- only samples the game actually answered count, so a hidden buff isn't read as 0% uptime
      if ok and has ~= nil then
        s.buffN = s.buffN or {}
        s.buffN[wb[2]] = (s.buffN[wb[2]] or 0) + 1
        if has then s.buffs[wb[2]] = (s.buffs[wb[2]] or 0) + 1 end
      end
    end
  end

  local function FightStart()
    state.inCombat = true
    local now = GetTime and GetTime() or 0
    state.start = now
    local s = Store(true)
    if s then
      local okm, m = pcall(ManaFrac)
      if okm and m then s.manaStart = s.manaStart + m; s.manaStartN = s.manaStartN + 1 end
      -- time spent out of combat before this fight, capped so a break or a flight path
      -- doesn't read as "waiting for mana"
      if state.endAt and now > state.endAt then
        s.down = (s.down or 0) + math.min(now - state.endAt, 180)
        s.downN = (s.downN or 0) + 1
      end
    end
  end

  local function FightEnd()
    if not state.inCombat then return end
    state.inCombat = false
    state.seen = (state.seen or 0) + 1
    local s = Store(true)
    if s then
      s.time = s.time + math.max(0, (GetTime and GetTime() or 0) - (state.start or 0))
      -- past 3 hours, halve everything: recent play counts more than old play (new talents, new level)
      if s.time > 10800 then
        s.time, s.fights = s.time / 2, math.floor(s.fights / 2)
        for _, e in pairs(s.src or {}) do e.d = e.d / 2 end
        for _, k in ipairs({ "samples", "manaLow", "manaEnd", "manaEndN", "manaStart", "manaStartN", "down", "downN", "lb" }) do
          if type(s[k]) == "number" then s[k] = s[k] / 2 end
        end
        for k, v in pairs(s.buffs or {}) do if type(v) == "number" then s.buffs[k] = v / 2 end end
        for k, v in pairs(s.buffN or {}) do if type(v) == "number" then s.buffN[k] = v / 2 end end
        for _, e in pairs(s.heal or {}) do e.h = e.h / 2 end
      end
      s.fights = s.fights + 1
      local okm, m = pcall(ManaFrac)
      if okm and m then s.manaEnd = s.manaEnd + m; s.manaEndN = s.manaEndN + 1 end
    end
    state.endAt = GetTime and GetTime() or 0
    if C_Timer and C_Timer.After then
      C_Timer.After(1.5, function() SafeCall("combat meter", TryRead, 1) end)
    else
      TryRead(5)
    end
  end

  -- Avoidance and swing counting. The combat log is forbidden, but UNIT_COMBAT is a
  -- plain unit event the game still sends: for "player" it reports every incoming swing
  -- as WOUND / DODGE / PARRY / BLOCK / MISS, and for "target" it reports what lands on
  -- your target, which solo is your own damage. That turns dodge from a number on your
  -- character sheet, which says nothing about whether it ever fires, into something
  -- counted. Improved Stormstrike is priced off exactly this.
  local AV_IN  = { DODGE = "dodge", PARRY = "parry", BLOCK = "block", MISS = "miss", WOUND = "hit" }
  local AV_OUT = { DODGE = "dodged", PARRY = "parried", MISS = "missed", WOUND = "hit" }
  Cal.OUT_V = 2 -- s.out version: 2 = counted solo only

  -- true when every hit on your target is yours: not in an instance, no group, no pet
  function Cal.Solo()
    if IsInInstance and IsInInstance() then return false end
    if IsInGroup and IsInGroup() then return false end
    if GetNumGroupMembers and (GetNumGroupMembers() or 0) > 0 then return false end
    if UnitExists and UnitExists("pet") then return false end
    -- a damaging fire totem hits your target too, and isn't a pet
    if GetTotemInfo then
      local ok, have, name = pcall(GetTotemInfo, 1)
      if ok and have and type(name) == "string" and not secret(name)
        and (name:find("Searing") or name:find("Magma") or name:find("Fire Nova")) then return false end
    end
    return true
  end

  local function Avoid(unit, action, descriptor, amount)
    local s = Store(true)
    if not s then return end
    if unit == "player" then
      local k = AV_IN[action]
      if not k then return end
      s.av = s.av or {}
      s.av[k] = (s.av[k] or 0) + 1
      -- the probe records one raw sample so an unexpected action name is visible
      if not AV_IN[action] then s.avRaw = tostring(action) end
    elseif unit == "target" then
      local k = AV_OUT[action]
      if not k then return end
      -- UNIT_COMBAT on "target" is every hit that lands on the mob, from anyone. Only solo
      -- (no instance, no group, no pet) is it all yours, so nothing else is counted.
      if not Cal.Solo() then return end
      -- counts from before this rule may hold other players' hits: start over once
      if s.outV ~= Cal.OUT_V then s.out, s.outV = nil, Cal.OUT_V end
      s.out = s.out or {}
      if k == "hit" then
        local crit = (descriptor == "CRITICAL")
        s.out[crit and "crit" or "hit"] = (s.out[crit and "crit" or "hit"] or 0) + 1
        -- in combat the amount is a secret number: count the hit, leave the biggest alone
        if type(amount) == "number" and not secret(amount) then
          if amount > (s.out.max or 0) then s.out.max = amount end
          if crit and amount > (s.out.maxCrit or 0) then s.out.maxCrit = amount end
        end
      else
        s.out[k] = (s.out[k] or 0) + 1
      end
    end
  end
  Cal.Avoid = Avoid

  -- Raw event trace. Windfury's two extra swings look exactly like any other swing in
  -- UNIT_COMBAT, which carries no spell at all, so attributing damage to the proc needs a
  -- separate proc event to pair swings against. This records both streams side by side so
  -- we can see whether that pairing actually holds before building a counter on top of it.
  local trace, traceOn = {}, false
  local function Trace(kind, a, b, c2)
    if not traceOn then return end
    trace[#trace + 1] = { t = (GetTime and GetTime()) or 0, kind = kind, a = a, b = b, c = c2 }
    if #trace > 300 then table.remove(trace, 1) end
  end
  Cal.Trace = Trace
  function Cal.TraceSet(on) traceOn = on and true or false; if on then trace = {} end end
  function Cal.TraceOn() return traceOn end
  function Cal.TraceDump()
    if #trace == 0 then return { "nothing recorded - /gm trace on, fight something, then /gm trace" } end
    local out, t0 = {}, trace[1].t
    for _, e in ipairs(trace) do
      out[#out + 1] = string.format("%6.2f  %-10s %-10s %-10s %s",
        e.t - t0, e.kind, tostring(e.a), tostring(e.b), tostring(e.c or ""))
    end
    return out
  end

  -- what was actually counted, for one context's store
  local function AvoidFrom(s)
    if not s or not s.av then return nil end
    local a = s.av
    local swings = (a.dodge or 0) + (a.parry or 0) + (a.block or 0) + (a.miss or 0) + (a.hit or 0)
    if swings < 1 then return nil end
    return {
      swings = swings, dodge = a.dodge or 0, parry = a.parry or 0, block = a.block or 0,
      miss = a.miss or 0, hit = a.hit or 0,
      dodgePct = (a.dodge or 0) / swings * 100,
      parryPct = (a.parry or 0) / swings * 100,
      avoidPct = ((a.dodge or 0) + (a.parry or 0)) / swings * 100,
      perFight = swings / math.max(s.fights or 1, 1),
      out = s.out,
    }
  end
  Cal.AvoidFrom = AvoidFrom
  function Cal.Avoidance() return AvoidFrom(Store(false)) end

  -- what the meter is willing to tell us about a spell, so we stop guessing
  function Cal.Probe()
    local out = { "UNIT_COMBAT: " .. (Cal.sawUnitCombat and "firing" or "not seen yet")
      .. (Cal.unitEvent and "" or " (registration failed)") }
    local DM = C_DamageMeter
    if not (DM and DM.GetCombatSessionSourceFromType) then
      out[#out + 1] = "no built-in damage meter on this client"
      return out
    end
    local T, M = Enum and Enum.DamageMeterSessionType, Enum and Enum.DamageMeterType
    local ok, src = pcall(DM.GetCombatSessionSourceFromType, (T and T.Overall) or 0, (M and M.DamageDone) or 0, UnitGUID("player"))
    if not ok or src == nil then out[#out + 1] = "the meter returned nothing (read it out of combat)"; return out end
    local ok2, keys = pcall(function()
      local sp = src.combatSpells and src.combatSpells[1]
      if not sp then return { "(no spells recorded yet)" } end
      local names = {}
      for k, v in pairs(sp) do names[#names + 1] = tostring(k) .. " = " .. tostring(v) end
      table.sort(names)
      return names
    end)
    out[#out + 1] = "fields on one spell entry:"
    for _, k in ipairs((ok2 and keys) or { "(hidden - try again out of combat)" }) do out[#out + 1] = "   " .. k end
    return out
  end

  function Cal.Hook()
    if Cal.frame then return end
    local f = CreateFrame("Frame")
    Cal.frame = f
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(f.RegisterEvent, f, e) end
    -- UNIT_COMBAT is NOT the combat log and is not blocked. Registered for two units only
    -- so it costs nothing while other people's fights go on around you.
    if f.RegisterUnitEvent then
      Cal.unitEvent = pcall(f.RegisterUnitEvent, f, "UNIT_COMBAT", "player", "target")
      -- a Windfury proc is a spell cast even though the damage arrives as plain swings
      pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
    else
      Cal.unitEvent = pcall(f.RegisterEvent, f, "UNIT_COMBAT")
    end
    f:SetScript("OnEvent", function(_, e, unit, action, descriptor, amount)
      if not (DB and DB.enabled) then return end
      if e == "UNIT_COMBAT" then
        Cal.sawUnitCombat = true
        Trace("swing", unit, action .. (descriptor == "CRITICAL" and "+crit" or ""), secret(amount) and "secret" or amount)
        SafeCall("avoidance", Avoid, unit, action, descriptor, amount)
        return
      end
      if e == "UNIT_SPELLCAST_SUCCEEDED" then
        Trace("cast", unit, SpellName(descriptor) or tostring(descriptor))
        -- every Lightning Bolt you cast, kept with the rest of this context's data. This event
        -- carries no cast time, so a Maelstrom Weapon instant bolt can't be told from a hard
        -- cast here: this counts them all.
        if unit == "player" and not secret(descriptor) then
          SafeCall("combat meter", function()
            local n = SpellName(descriptor)
            if not secret(n) and n == "Lightning Bolt" then
              local s = Store(true)
              if s then s.lb = (s.lb or 0) + 1 end
            end
          end)
        end
        return
      end
      if e == "PLAYER_REGEN_DISABLED" then SafeCall("combat meter", FightStart)
      elseif e == "PLAYER_REGEN_ENABLED" then
        SafeCall("combat meter", FightEnd)
      end
    end)
    f:SetScript("OnUpdate", function(_, elapsed)
      if not state.inCombat or not (DB and DB.enabled) then return end
      state.tick = state.tick + (elapsed or 0)
      if state.tick >= 0.5 then state.tick = 0; SafeCall("combat meter", Tick) end
    end)
    -- baseline, so damage from before this login isn't counted again
    if C_Timer and C_Timer.After then
      C_Timer.After(6, function() if DB then SafeCall("combat meter", TryRead, 1) end end)
    end
  end

  local CTXS = { "solo", "dungeon", "raid" }
  local function CtxStore(key, ctx)
    local a = DB.cal and DB.cal[CharKey()]
    return a and a[key] and a[key][ctx]
  end
  -- the context your scores are for: your choice (/gm gear), else where you have fought the most
  function Cal.GearCtx(key)
    if not DB.contexts then return "solo", false end
    local pick = DB.gearFor and DB.gearFor[CharKey()]
    if pick then return pick, false end
    local best, bt = "solo", 0
    for _, ctx in ipairs(CTXS) do
      local s = CtxStore(key, ctx)
      if s and (s.time or 0) > bt then best, bt = ctx, s.time end
    end
    return best, true
  end
  local MIN_TIME, FULL_TIME = 300, 1800   -- nothing under 5 minutes, full weight from 30
  -- healing that barely grows with your gear
  local HEAL_SCALE = { ["Healing Stream Totem"] = 0.1, ["Water Shield"] = 0, ["Mana Spring Totem"] = 0,
    ["Lay on Hands"] = 0, ["Seal of Light"] = 0, ["Judgement of Light"] = 0 }

  -- How much mana really limits you. Fight length is NOT part of this on purpose:
  -- blowing your bar to kill something fast is a short fight AND a mana problem.
  -- What counts is whether you run dry and have to sit and get it back.
  local function ManaScore(s)
    if (s.manaEndN or 0) < 5 or (s.samples or 0) < 10 then return nil end
    local endAvg = s.manaEnd / s.manaEndN
    local startAvg = (s.manaStartN or 0) >= 3 and (s.manaStart / s.manaStartN) or endAvg
    local lowShare = s.manaLow / s.samples
    local function clamp(x) return math.max(0, math.min(1, x)) end
    local drain = clamp(1 - endAvg / 0.8)          -- ending full = 0, ending empty = 1
    local low = clamp(lowShare / 0.25)             -- time spent scraping the bottom
    local refill = clamp(math.max(0, startAvg - endAvg) / 0.4)  -- mana you had to get back between fights
    local score = 0.45 * drain + 0.3 * low + 0.25 * refill
    return score, { endAvg = endAvg, startAvg = startAvg, low = lowShare,
      down = (s.downN or 0) > 0 and (s.down / s.downN) or nil }
  end
  Cal.ManaScore = ManaScore

  local function Measure(key, ctx)
    local s = CtxStore(key, ctx)
    if not s or (s.time or 0) < MIN_TIME then return nil end
    local me, spell, pet, total, schools = 0, 0, 0, 0, {}
    for name, e in pairs(s.src or {}) do
      local school = (e.school == "Other" and SCHOOL_OF[name]) or e.school
      local kind = (e.kind == "me" and PET_OWNED[name]) and "pet" or e.kind
      total = total + e.d
      if kind == "pet" then pet = pet + e.d
      elseif kind == "me" then
        me = me + e.d
        if school ~= "Physical" and school ~= "Other" then
          spell = spell + e.d
          schools[school] = (schools[school] or 0) + e.d
        end
      end
    end
    local healTotal, healScales = 0, 0
    for name, e in pairs(s.heal or {}) do
      healTotal = healTotal + e.h
      healScales = healScales + e.h * (HEAL_SCALE[name] == nil and 1 or HEAL_SCALE[name])
    end
    -- a healer may do almost no damage, so healing alone is enough to have something to say
    if (total <= 0 or me <= 0) and healTotal <= 0 then return nil end
    local m = { ctx = ctx, time = s.time, b = math.min(1, s.time / FULL_TIME),
      fightLen = s.time / math.max(s.fights or 1, 1),
      gap = (s.downN or 0) >= 3 and (s.down / s.downN) or nil,
      avoid = AvoidFrom(s) }
    if total > 0 and me > 0 then
      m.pet, m.spell = pet / total, spell / me
      m.srcShare = {}
      for name, e in pairs(s.src or {}) do m.srcShare[name] = e.d / total end
      if spell > 0 then
        m.schools = {}
        for k, v in pairs(schools) do m.schools[k] = v / spell end
      end
    end
    if healTotal > 0 then
      m.healScales = healScales / healTotal
      m.healShare = {}
      for name, e in pairs(s.heal) do m.healShare[name] = e.h / healTotal end
    end
    if (s.samples or 0) > 0 then
      m.buffs = {}
      for k, v in pairs(s.buffs or {}) do
        local n = s.buffN and s.buffN[k]
        if n and n > 0 then m.buffs[k] = math.min(1, v / n) end
      end
    end
    local score, parts = ManaScore(s)
    if score then
      m.manaScore, m.manaParts = score, parts
      m.care = 0.005 + score * 0.025          -- the same range /gm mana low..high covers
    end
    return m
  end
  CalHook.HasBuff = HasBuff   -- ActiveProfile: a paladin with Righteous Fury on is tanking
  -- ActiveProfile: Righteous Fury on or off changes a paladin's profile, so cached scores go
  Cal.Invalidate = InvalidateUpgrades
  CalHook.Invalidate = function() return Cal.Invalidate() end
  CalHook.For = function(key)
    if not key or DB.calApply == false then return nil end
    return Measure(key, CalHook.force or Cal.GearCtx(key))
  end
  CalHook.Others = function(key, mine)
    local t = {}
    if not DB.contexts then return t end
    for _, ctx in ipairs(CTXS) do
      if ctx ~= mine and Measure(key, ctx) then t[#t + 1] = ctx end
    end
    return t
  end

  function Cal.Reset(all)
    if all then DB.cal = {}; DB.calShared = nil; return end
    local ck = CharKey()
    if DB.cal and DB.cal[ck] then DB.cal[ck] = nil end
  end

  local function Time(t)
    if t >= 3600 then return string.format("%.1f h", t / 3600) end
    return string.format("%d min", math.floor(t / 60 + 0.5))
  end

  -- the store the Measurements tab shows (and the Character tab's damage split reads)
  local function ViewStore(key)
    local split = DB.contexts and true or false
    local ctx = split and (DB.calView or (Cal.GearCtx and Cal.GearCtx(key)) or Context()) or "solo"
    return DB.cal and DB.cal[CharKey()] and DB.cal[CharKey()][key] and DB.cal[CharKey()][key][ctx], ctx, split
  end

  -- sources recorded before GearMeter knew their damage type. The scoring reads the
  -- stored sources, so this one-time cleanup runs whichever tab reads them first.
  local function FixSources(s)
    local renames = {}
    for name, e in pairs(s.src or {}) do
      if e.school == "Other" and SCHOOL_OF[name] then e.school = SCHOOL_OF[name] end
      if e.kind == "me" and PET_OWNED[name] then e.kind = "pet" end
      if e.kind == "guardian" and name:find("Totem") and name:find(" melee$") then renames[#renames + 1] = name end
    end
    for _, name in ipairs(renames) do
      local e, new = s.src[name], name:gsub(" melee$", "")
      e.school = (new:find("Searing") or new:find("Magma")) and "Fire" or "Nature"
      if s.src[new] then s.src[new].d = s.src[new].d + e.d else s.src[new] = e end
      s.src[name] = nil
    end
  end

  -- Character tab: measured damage split, and what the math assumes. Returns lines.
  function Cal.DamageSplit(key, prof, c)
    local t = { H("Where your damage really comes from") }
    local s = ViewStore(key)
    if s then FixSources(s) end
    local total, groups = 0, {}
    for name, e in pairs(s and s.src or {}) do
      total = total + e.d
      local g
      if e.kind == "pet" then g = "Pet"
      elseif e.kind == "guardian" then g = "Totems and guardians"
      elseif name == "Melee (white hits)" then g = "White hits"
      elseif e.school == "Physical" then g = "Weapon attacks"
      elseif e.school == "Other" then g = "Other"
      else g = e.school .. " spells" end
      groups[g] = (groups[g] or 0) + e.d
    end
    if total <= 0 then
      t[#t + 1] = GRAY .. "No damage measured yet. It's read from the game's meter about 2 seconds after a fight ends.|r"
      return t
    end
    local order, segs = {}, {}
    for g, d in pairs(groups) do order[#order + 1] = { g, d } end
    table.sort(order, function(a, b) return a[2] > b[2] end)
    local gcol = { ["White hits"] = COL.gold, ["Weapon attacks"] = COL.orange, Pet = COL.teal, ["Totems and guardians"] = "b08a5a", Other = COL.gray }
    for _, g in ipairs(order) do
      local col = gcol[g[1]] or SCHOOL_COL[(g[1]:gsub(" spells", ""))] or COL.blue
      segs[#segs + 1] = string.format("%s:%.4f:%s", g[1], g[2] / total, col)
    end
    t[#t + 1] = "@@stack~" .. table.concat(segs, ";")
    if prof.petShare then
      t[#t + 1] = string.format("Pet share: measured %s%d%%|r, the math assumes %d%%", WHITE, Pct((groups.Pet or 0) / total), Pct(prof.petShare(c)))
    end
    if key == "affliction" or key == "destruction" then
      local sh, fi = groups["Shadow spells"] or 0, groups["Fire spells"] or 0
      if sh + fi > 0 then
        t[#t + 1] = string.format("Shadow / Fire: measured %s%d / %d|r, the math assumes %s", WHITE, Pct(sh / (sh + fi)), Pct(fi / (sh + fi)), (key == "affliction" and (c.level >= 60 and "100 / 0" or "85 / 15")) or (c.t("Incinerate") > 0 and "35 / 65" or "78 / 22"))
      end
    end
    if prof.unit == "Attack Power" then
      local spell = 0
      for g, d in pairs(groups) do if g:find(" spells") or g == "Totems and guardians" then spell = spell + d end end
      t[#t + 1] = string.format("Spells and totems are %s%d%%|r of your damage %s(this sets how much spell power and Intellect are worth)|r", WHITE, Pct(spell / total), GRAY)
    end
    if groups.Other then
      t[#t + 1] = GRAY .. "\"Other\" = sources GearMeter can't place in a damage type yet.|r"
    end
    return t
  end

  -- the Measurements tab
  function Cal.Tab(key, prof, c)
    local t = {}
    local s, ctx, split = ViewStore(key)
    t[#t + 1] = H("Measurements (" .. prof.name .. (split and (", " .. ctx) or "") .. ")")
    t[#t + 1] = "GearMeter measures how you actually play and adjusts your weights to it (/gm log apply off for the model only)."

    -- Avoidance, counted rather than read off the character sheet. The sheet's dodge %
    -- says what would happen if something swung at you; this says what actually did.
    -- Read from the store this tab shows, so every section is about the same play.
    local a = s and Cal.AvoidFrom(s)
    if a then
      t[#t + 1] = H("What actually hit you")
      t[#t + 1] = string.format("%d incoming attacks, %.1f per fight.", a.swings, a.perFight)
      t[#t + 1] = string.format("@@chips~dodged=%d (%.1f%%);parried=%d (%.1f%%);blocked=%d;they missed=%d;landed=%d",
        a.dodge, a.dodgePct, a.parry, a.parryPct, a.block, a.miss, a.hit)
      local sheet = (c and c.dodge or 0) + (c and c.parry or 0)
      if sheet > 0 then
        t[#t + 1] = string.format("%sYour character sheet says %.1f%% dodge + parry; you actually avoided %.1f%%.|r",
          GRAY, sheet, a.avoidPct)
      end
      if a.avoidPct < 0.5 and a.swings >= 50 then
        t[#t + 1] = "|cfff0a35aAlmost nothing is swinging at you, so talents that key off dodging or parrying (Improved Stormstrike) are worth close to nothing as you play now.|r"
      end
    elseif Cal.sawUnitCombat == false then
      t[#t + 1] = "\n" .. GRAY .. "No avoidance counted yet - fight something and come back.|r"
    end

    -- your own hits: counted only solo (see Cal.Avoid); counts from before that rule may
    -- hold other players' hits, so only the current version is shown
    local o = s and s.outV == Cal.OUT_V and s.out
    local landed = o and ((o.crit or 0) + (o.hit or 0)) or 0
    t[#t + 1] = H("Your own hits (solo only)")
    if landed > 0 then
      local avoided = (o.missed or 0) + (o.dodged or 0) + (o.parried or 0)
      t[#t + 1] = string.format("@@chips~swings=%d;crit=%.1f%%;biggest hit=%d;biggest crit=%d;missed/dodged/parried=%d",
        landed + avoided, (o.crit or 0) / landed * 100, o.max or 0, o.maxCrit or 0, avoided)
    else
      t[#t + 1] = "Nothing counted yet."
    end
    t[#t + 1] = GRAY .. "Counted only outside dungeons and raids, with no group, pet or fire totem out: the game doesn't say whose hit landed on your target, so anyone else's would count as yours. Swings include your spell hits; the game doesn't tell them apart here.|r"

    do
      local g, auto = Cal.GearCtx(key)
      local gs = CtxStore(key, g)
      local gt = gs and gs.time or 0
      local state2 = (DB.calApply == false and "|cfff0a35aoff|r")
        or (gt < MIN_TIME and string.format("|cfff0a35anot yet: %d of 5 minutes of %scombat|r", math.floor(gt / 60), split and (g .. " ") or ""))
        or (gt < FULL_TIME and string.format("|cfff0a35apartly (%d%%): full weight after 30 minutes|r", math.floor(gt / FULL_TIME * 100)))
        or "|cff7fe08afully|r"
      if split then
        t[#t + 1] = string.format("\nItem scores are for: %s%s|r%s. Measurements applied: %s", WHITE, g,
          auto and " (where you have fought the most)" or "", state2)
        t[#t + 1] = GRAY .. "Pick with the buttons above (or /gm gear). Scores don't change with where you are standing. This tab shows the measurements for your pick. The Weights tab lists what was adjusted.|r"
      else
        t[#t + 1] = "\nMeasurements applied: " .. state2
        t[#t + 1] = GRAY .. "Every fight counts together, wherever you fight. The Weights tab lists what was adjusted.|r"
      end
    end
    local disclaimer = GRAY .. "Not measurable in WoW Forever: your hits in a group, and procs per swing (the game doesn't give addons per-hit data).|r"
    if not s or s.time <= 0 then
      t[#t + 1] = "\nNothing recorded yet for this profile here. Go fight something, then come back."
      t[#t + 1] = "\n" .. disclaimer
      return table.concat(t, "\n")
    end
    local conf = (s.time < 300 and "|cffe3725flow: under 5 min|r") or (s.time < 1800 and "|cfff0a35aok|r") or "|cff7fe08agood|r"
    t[#t + 1] = ""
    t[#t + 1] = string.format("@@chips~Combat time=%s;Fights=%d;Avg fight=%d sec", Time(s.time), s.fights,
      s.fights > 0 and math.floor(s.time / s.fights + 0.5) or 0)
    t[#t + 1] = "Confidence: " .. conf .. GRAY .. "  (30+ minutes of combat gives stable numbers)|r"

    FixSources(s)

    t[#t + 1] = "\n" .. disclaimer
    return table.concat(t, "\n")
  end
end



local TABS = { "Settings", "Character", "Weights", "Talents", "Math", "Measurements", "Explain" }
local win, winText, winScrollChild, tabButtons, currentTab = nil, nil, nil, {}, 1

-- Text layout: each line is its own text block so bullets ("- ") and numbered
-- lines ("1. ") get a hanging indent, and leading spaces indent the whole line.
local fsPool, fsUsed = {}, 0
local function NewFS(font)
  fsUsed = fsUsed + 1
  local fs = fsPool[fsUsed]
  if not fs then
    fs = winScrollChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    if fs.SetSpacing then fs:SetSpacing(2) end
    fsPool[fsUsed] = fs
  end
  fs:SetFontObject(font or GameFontHighlight)
  fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
  fs:SetWidth(0)
  fs:ClearAllPoints(); fs:Show()
  return fs
end
-- solid-color rectangles for the gauges
local texPool, texUsed = {}, 0
local function NewTex(hex, layer, x, y, w, h, alpha)
  texUsed = texUsed + 1
  local t = texPool[texUsed]
  if not t then t = winScrollChild:CreateTexture(nil, "ARTWORK"); texPool[texUsed] = t end
  t:SetDrawLayer(layer or "ARTWORK")
  local r, g, b = HexRGB(hex)
  t:SetColorTexture(r, g, b, alpha or 1)
  t:ClearAllPoints()
  t:SetPoint("TOPLEFT", x, y)
  t:SetSize(math.max(w, 0.1), h)
  t:Show()
  return t
end
local WIDTH = 540

-- Widget lines inside tab text (one per line, fields separated by "~"):
--   @@chips~Label=Value;Label=Value     a row of stat boxes
--   @@bar~Label~fraction~hexcolor~value text
--   @@stack~Label:fraction:hexcolor;...  a stacked share bar with a legend
--   @@dot~hexcolor~text                  a status dot with text
local function Widget(kind, args, y)
  if kind == "chips" then
    local items = {}
    for pair in (args[1] or ""):gmatch("[^;]+") do
      local l, v = pair:match("^(.-)=(.*)$")
      if l then items[#items + 1] = { l, v } end
    end
    local n = math.max(#items, 1)
    local gap = 8
    local w = (WIDTH - 4 - gap * (n - 1)) / n
    for i, it in ipairs(items) do
      local x = 4 + (i - 1) * (w + gap)
      NewTex("3a3222", "BACKGROUND", x - 1, y + 1, w + 2, 44)
      NewTex("1d1a14", "BORDER", x, y, w, 42)
      local v = NewFS(GameFontHighlightLarge)
      v:SetPoint("TOPLEFT", x + 8, y - 6); v:SetWidth(w - 12); v:SetText(it[2])
      local l = NewFS(GameFontDisableSmall)
      l:SetPoint("TOPLEFT", x + 8, y - 27); l:SetWidth(w - 12); l:SetText(it[1])
    end
    return y - 52
  elseif kind == "bar" then
    local label, frac, hex, val = args[1], tonumber(args[2]) or 0, args[3] or "4a9eff", args[4] or ""
    frac = math.max(0, math.min(1, frac))
    local lw, vw = 120, 130
    local tw = WIDTH - lw - vw - 12
    local l = NewFS(); l:SetPoint("TOPLEFT", 4, y - 1); l:SetWidth(lw); l:SetText(label)
    NewTex("2a2418", "BORDER", 4 + lw, y - 2, tw, 12)
    if frac > 0 then NewTex(hex, "ARTWORK", 4 + lw, y - 2, tw * frac, 12) end
    local v = NewFS(); v:SetPoint("TOPLEFT", 4 + lw + tw + 10, y - 1); v:SetWidth(vw); v:SetText(val)
    return y - 20
  elseif kind == "stack" then
    local segs = {}
    for seg in (args[1] or ""):gmatch("[^;]+") do
      local l, f, hex = seg:match("^(.-):([%d%.]+):(%x+)$")
      if l then segs[#segs + 1] = { l, tonumber(f), hex } end
    end
    local total = 0
    for _, sg in ipairs(segs) do total = total + sg[2] end
    if total <= 0 then return y end
    local x, tw = 4, WIDTH - 8
    NewTex("2a2418", "BORDER", 4, y, tw, 14)
    for _, sg in ipairs(segs) do
      local w = tw * sg[2] / total
      if w >= 0.5 then NewTex(sg[3], "ARTWORK", x, y, w, 14) end
      x = x + w
    end
    -- legend: color square + label, wrapping to a new row when needed
    local lx, ly = 4, y - 22
    for _, sg in ipairs(segs) do
      local l = NewFS()
      l:SetText(string.format("%s %d%%", sg[1], math.floor(sg[2] / total * 100 + 0.5)))
      local lw = l:GetStringWidth() or 60
      if lx > 4 and lx + 14 + lw > WIDTH then lx, ly = 4, ly - 18 end
      NewTex(sg[3], "ARTWORK", lx, ly - 3, 9, 9)
      l:SetPoint("TOPLEFT", lx + 14, ly)
      lx = lx + 14 + lw + 22
    end
    return ly - 22
  elseif kind == "dot" then
    local hex, text = args[1] or "999999", args[2] or ""
    NewTex(hex, "ARTWORK", 8, y - 4, 7, 7)
    local l = NewFS(); l:SetPoint("TOPLEFT", 22, y); l:SetWidth(WIDTH - 22); l:SetText(text)
    return y - l:GetStringHeight() - 4
  end
  return y
end

local function Layout(text, y)
  for line in (text .. "\n"):gmatch("(.-)\n") do
    if line == "" then
      y = y - 6
    elseif line:sub(1, 2) == "@@" then
      local parts = {}
      for f in (line:sub(3) .. "~"):gmatch("(.-)~") do parts[#parts + 1] = f end
      local kind = table.remove(parts, 1)
      y = Widget(kind, parts, y)
    else
      local lead, body = line:match("^(%s*)(.*)$")
      local indent = 4 + #lead * 4
      local mark, rest = body:match("^(%-) (.*)$")
      if not mark then mark, rest = body:match("^(%d+%.) (.*)$") end
      if mark then
        local m = NewFS()
        m:SetPoint("TOPLEFT", indent, y); m:SetWidth(20)
        m:SetText(mark == "-" and "\226\128\162" or mark)
        local fs = NewFS()
        fs:SetPoint("TOPLEFT", indent + 18, y); fs:SetWidth(WIDTH - indent - 18)
        fs:SetText(rest)
        y = y - math.max(fs:GetStringHeight(), m:GetStringHeight()) - 3
      else
        local fs = NewFS()
        fs:SetPoint("TOPLEFT", indent, y); fs:SetWidth(WIDTH - indent)
        fs:SetText(body)
        y = y - fs:GetStringHeight() - 3
      end
    end
  end
  return y
end
local function ShowText(text)
  for i = 1, fsUsed do fsPool[i]:Hide() end
  fsUsed = 0
  for i = 1, texUsed do texPool[i]:Hide() end
  texUsed = 0
  local y = text == "" and 2 or Layout(text, -4)
  -- Settings block (Settings tab) and stat-weight editor (Weights) sit under the text; their
  -- heights come from win.SyncSettings / win.SyncWeights, run by RefreshWindow just before
  local showS = currentTab == 1 and type(win.settingsH) == "number"
  local showW = (currentTab == 3 or currentTab == 2) and type(win.weightH) == "number"
  if win.settings then win.settings:SetShown(showS) end
  if win.weightEd then win.weightEd:SetShown(showW) end
  if showS then
    y = y - 6
    win.settings:ClearAllPoints(); win.settings:SetPoint("TOPLEFT", 4, y)
    y = y - win.settingsH
  elseif showW then
    y = y - 6
    win.weightEd:ClearAllPoints(); win.weightEd:SetPoint("TOPLEFT", 4, y)
    y = y - win.weightH
  end
  winScrollChild:SetHeight(-y + 20)
end

local function RefreshWindow()
  if not win then return end
  local key, prof, manual = ActiveProfile()
  local text, swt, swc, swh, swe
  if currentTab == 1 then
    text = "" -- the Settings frame is the whole tab (ShowText places it)
  elseif not prof then
    text = H("No profile") .. "GearMeter doesn't have a profile for your class yet. Supported: Enhancement and Elemental Shaman, Feral Druid, Affliction and Destruction Warlock, Combat Rogue, Beast Mastery Hunter."
  else
    talentCache = nil
    local c, w, D, hitCap, expCap = CharFor(key, prof)
    swt, swc, swh, swe = w, c, hitCap, expCap
    if currentTab == 2 then text = TabCharacter(key, prof, manual, c, D, hitCap, expCap, Cal.DamageSplit(key, prof, c), w)
    elseif currentTab == 3 then text = TabWeights(key, prof, c, w, hitCap, expCap)
    elseif currentTab == 4 then text = TabTalents(key, prof)
    elseif currentTab == 5 then text = TabMath(key, prof)
    elseif currentTab == 6 then text = Cal.Tab(key, prof, c)
    else
      local link = win.explainLink
      text = link and ExplainItem(link) or (H("Explain an item") .. "Shift-click an item (in your bags, character window, loot, chat or a vendor) while this tab is open, or type its name in the box above and press Enter.")
    end
  end
  local explain = currentTab == #TABS
  local gearTab = (currentTab == 6) and prof ~= nil and DB.contexts and true or false
  if win.explainBox then
    win.explainBox:SetShown(explain)
    win.scroll:SetPoint("TOPLEFT", 14, (explain or gearTab) and -92 or -60)
  end
  if win.gearRow then
    win.gearRow:SetShown(gearTab)
    if gearTab then
      local g, auto = Cal.GearCtx(key)
      for _, b in ipairs(win.gearRow.buttons) do
        local on = (auto and b.opt == "auto") or (not auto and b.opt == g)
        -- Auto shows what it picked
        b:SetText((b.opt == "auto" and auto) and ("Auto: " .. g) or b.label)
        if on then b:LockHighlight() else b:UnlockHighlight() end
      end
    end
  end
  if type(win.SyncSettings) == "function" and win.settings then
    if currentTab == 1 then win.SyncSettings(key, prof) end
    if currentTab == 3 then win.SyncWeights(key, prof, swt)
    elseif currentTab == 2 and swt then win.SyncWeights(key, prof, swt, swc, swh, swe) end
  end
  ShowText(text)
  for i, b in ipairs(tabButtons) do
    if b.usSideTab == true then
      b:SetChecked(i == currentTab)
    elseif b.usTopTab == true then
      if i == currentTab then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
    elseif i == currentTab then b:LockHighlight() else b:UnlockHighlight() end
  end
  if type(win.pageTitle) == "table" then win.pageTitle:SetText(TABS[currentTab] or "") end
end

-- The Character tab redraws itself while it is open (#184): gear, talents, level, buffs,
-- fight results. Coalesced so a burst of aura events is one redraw.
local livePending = false
function Doll.LiveSoon()
  if livePending or not win or not win:IsShown() or currentTab ~= 2 then return end
  livePending = true
  local function run()
    livePending = false
    -- the client updates stats a beat after the event that caused it, and CharFor holds a
    -- read for 10 seconds: drop it so the redraw reads the numbers as they are now
    wipe(charCache)
    if win and win:IsShown() and currentTab == 2 then SafeCall("window", RefreshWindow) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(1, run) else run() end
end

-- WoW Forever's control art, as Questie's options draw it (Modules/Options/QuestieOptionsControls.lua): the red
-- 128-RedButton atlas in left/centre/right slices for buttons, checkbox-minimal / checkmark-minimal for checkboxes.
-- Applied over the classic templates in place (their text, Enable/Disable and LockHighlight keep working), and only
-- when the client has the atlases; otherwise the control keeps its classic look. On Doll (the UI module) to keep the
-- main chunk's local count down.
do
  local function hasAtlas(name)
    if type(C_Texture) ~= "table" or type(C_Texture.GetAtlasInfo) ~= "function" then return false end
    local okA, info = pcall(C_Texture.GetAtlasInfo, name)
    return okA and type(info) == "table"
  end
  local function slices(b, suffix, h)
    -- the art is 128 tall with 114 / 292 wide ends; scale them to the button's height (and width, if narrow)
    local w = b:GetWidth() or 0
    local l, r = math.floor(114 * h / 128), math.floor(292 * h / 128)
    if w > 0 and l + r > w then local k = w / (l + r); l, r = math.floor(l * k), math.floor(r * k) end
    local left = b:CreateTexture(nil, "BACKGROUND")
    left:SetPoint("LEFT", b, "LEFT", 0, 0); left:SetSize(l, h); left:SetAtlas("128-RedButton-Left" .. suffix, false)
    local right = b:CreateTexture(nil, "BACKGROUND")
    right:SetPoint("RIGHT", b, "RIGHT", 0, 0); right:SetSize(r, h); right:SetAtlas("128-RedButton-Right" .. suffix, false)
    local mid = b:CreateTexture(nil, "BACKGROUND")
    mid:SetPoint("LEFT", left, "RIGHT", 0, 0); mid:SetPoint("RIGHT", right, "LEFT", 0, 0); mid:SetHeight(h)
    mid:SetAtlas("_128-RedButton-Center" .. suffix, false)
    if mid.SetHorizTile then mid:SetHorizTile(true) end
    return { left, mid, right }
  end
  local function show(set, on) for _, t in ipairs(set) do t:SetShown(on) end end
  function Doll.ForeverButton(b)
    if not (b and hasAtlas("128-RedButton-Left") and hasAtlas("_128-RedButton-Center")) then return end
    -- hide the classic art: its scripts keep swapping these textures, so fade rather than hide them
    for _, k in ipairs({ "Left", "Middle", "Right" }) do
      if type(b[k]) == "table" and b[k].SetAlpha then b[k]:SetAlpha(0) end
    end
    for _, g in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetDisabledTexture" }) do
      local t = type(b[g]) == "function" and b[g](b)
      if type(t) == "table" and t.SetAlpha then t:SetAlpha(0) end
    end
    local h = b:GetHeight() or 22
    local normal, pressed, disabled = slices(b, "", h), slices(b, "-Pressed", h), slices(b, "-Disabled", h)
    local function paint(self)
      local on = self:IsEnabled()
      show(disabled, not on); show(pressed, on and self.usPressed == true); show(normal, on and self.usPressed ~= true)
    end
    if b.SetHighlightAtlas and hasAtlas("128-RedButton-Highlight") then b:SetHighlightAtlas("128-RedButton-Highlight") end
    b:HookScript("OnMouseDown", function(self, btn) if btn == "LeftButton" then self.usPressed = true; paint(self) end end)
    b:HookScript("OnMouseUp", function(self) self.usPressed = nil; paint(self) end)
    b:HookScript("OnEnable", paint); b:HookScript("OnDisable", paint)
    b:HookScript("OnShow", paint)
    paint(b)
  end
  function Doll.ForeverCheck(cb)
    if not (cb and hasAtlas("checkbox-minimal") and hasAtlas("checkmark-minimal")) then return end
    local function set(getter, atlas, blend, alpha)
      local t = type(cb[getter]) == "function" and cb[getter](cb)
      if type(t) == "table" and t.SetAtlas then
        t:SetAtlas(atlas, false); t:SetTexCoord(0, 1, 0, 1)
        if blend then t:SetBlendMode(blend) end
        if alpha then t:SetAlpha(alpha) end
      end
    end
    set("GetNormalTexture", "checkbox-minimal")
    set("GetPushedTexture", "checkbox-minimal")
    set("GetHighlightTexture", "checkbox-minimal", "ADD", 0.35)
    set("GetCheckedTexture", "checkmark-minimal")
    set("GetDisabledCheckedTexture", hasAtlas("checkmark-minimal-disabled") and "checkmark-minimal-disabled" or "checkmark-minimal")
  end
end

local function BuildWindow()
  -- WoW Forever's own look (what ForeverGold and Questie use): the client's Mainline PortraitFrameTemplate (gold-tinted
  -- metal NineSlice border, rock background, round portrait, red close button) with PanelTopTabButtonTemplate tabs.
  -- Used only when the client says it knows the template; otherwise the classic frame below, as before.
  local function known(t)
    if type(C_XMLUtil) ~= "table" or type(C_XMLUtil.GetTemplateInfo) ~= "function" then return false end
    local okT, info = pcall(C_XMLUtil.GetTemplateInfo, t)
    return okT and type(info) == "table"
  end
  local ok, f
  if known("PortraitFrameTemplate") then
    ok, f = pcall(CreateFrame, "Frame", "GearMeterFrame", UIParent, "PortraitFrameTemplate")
    if ok and f then
      f.usForever = true
      if f.SetTitle then f:SetTitle("GearMeter") end
      if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, "Interface\\AddOns\\GearMeter\\Media\\GearMeter-icon") end
      -- Questie's Forever background (QuestieOptionsWindow.lua): the template's Bg as a dark brown at 85%
      if type(f.Bg) == "table" and f.Bg.SetColorTexture then f.Bg:SetColorTexture(30 / 255, 23 / 255, 18 / 255, 0.85) end
      if type(f.NineSlice) == "table" and f.NineSlice.SetBorderColor then pcall(f.NineSlice.SetBorderColor, f.NineSlice, 1, 0.84, 0.45, 1) end
      -- the template's close goes through HideUIPanel; this window isn't a managed panel
      if type(f.CloseButton) == "table" then f.CloseButton:SetScript("OnClick", function() f:Hide() end) end
    end
  end
  if not (ok and f) then
    ok, f = pcall(CreateFrame, "Frame", "GearMeterFrame", UIParent, "BasicFrameTemplateWithInset")
  end
  if not ok or not f then
    f = CreateFrame("Frame", "GearMeterFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32, insets = { left = 8, right = 8, top = 8, bottom = 8 } })
    end
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  f:SetSize(640, 500)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "GearMeterFrame") -- Escape closes it

  if f.usForever ~= true then
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -6)
    title:SetText("GearMeter")
  end

  local sideTabs = f.usForever == true and known("LargeSideTabButtonTemplate")
  local topTabs = not sideTabs and f.usForever == true and known("PanelTopTabButtonTemplate") and type(PanelTemplates_TabResize) == "function"
    and type(PanelTemplates_SelectTab) == "function" and type(PanelTemplates_DeselectTab) == "function"
  if topTabs then f:SetWidth(700) end -- the top-tab row starts right of the portrait and needs the room
  if sideTabs then
    -- the open tab's name as the page heading under the title bar (the side tabs are icons only)
    f.pageTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.pageTitle:SetPoint("TOP", f, "TOP", 0, -32)
  end
  local TAB_ICONS = { "INV_Misc_Note_01", "INV_Chest_Chain_05", "INV_Ingot_03", "INV_Misc_Book_11", "INV_Scroll_03",
    "INV_Sword_04", "INV_Misc_QuestionMark" }
  for i, name in ipairs(TABS) do
    local b
    if sideTabs then
      -- Forever side tabs (as ForeverGold): square icon tabs down the window's right edge, the name on hover
      local okS, s = pcall(CreateFrame, "Frame", nil, f, "LargeSideTabButtonTemplate")
      if okS and s and type(s.SetChecked) == "function" and type(s.SetCustomOnMouseUpHandler) == "function" and type(s.Icon) == "table" then
        b = s
        b.usSideTab = true
        b.Icon:SetTexture("Interface\\Icons\\" .. (TAB_ICONS[i] or "INV_Misc_QuestionMark"))
        if type(b.SetFillToInterior) == "function" then pcall(b.SetFillToInterior, b, true) end
        b:EnableMouse(true)
        if i == 1 then b:SetPoint("TOPLEFT", f, "TOPRIGHT", 0, -48) else b:SetPoint("TOPLEFT", tabButtons[i - 1], "BOTTOMLEFT", 0, -2) end
        b:SetCustomOnMouseUpHandler(function(_, button, upInside)
          if button == "LeftButton" and upInside then currentTab = i; SafeCall("window", RefreshWindow) end
        end)
        b:HookScript("OnEnter", function(self)
          GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(name); GameTooltip:Show()
        end)
        b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        b:SetChecked(false)
        tabButtons[i] = b
      elseif okS and s then
        s:Hide()
      end
    end
    if b then
      -- side tab already wired
    elseif topTabs then
      -- Forever top tabs: a row right of the portrait, sized to their labels by the client's helper
      b = CreateFrame("Button", nil, f, "PanelTopTabButtonTemplate")
      b.usTopTab = true
      b:SetText(name)
      pcall(PanelTemplates_TabResize, b, 0, nil, 64)
      if i == 1 then b:SetPoint("TOPLEFT", f, "TOPLEFT", 58, -26) else b:SetPoint("LEFT", tabButtons[i - 1], "RIGHT", 2, 0) end
    else
      b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
      b:SetSize(80, 22)
      b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14 - (#TABS - i) * 82, -28)
      b:SetText(name)
    end
    if b.usSideTab ~= true then -- a side tab is a Frame: it has no OnClick and is wired above
      b:SetScript("OnClick", function() currentTab = i; SafeCall("window", RefreshWindow) end)
      tabButtons[i] = b
    end
  end

  -- Forever: a plain ScrollFrame driven by the client's MinimalScrollBar (Questie's options scroll bar),
  -- right of the text; otherwise the classic scroll frame template with its own bar
  local scroll
  if f.usForever == true and known("MinimalScrollBar") and type(ScrollUtil) == "table"
    and type(ScrollUtil.InitScrollFrameWithScrollBar) == "function" then
    scroll = CreateFrame("ScrollFrame", "GearMeterScroll", f)
    local okB, bar = pcall(CreateFrame, "EventFrame", "GearMeterScrollBar", f, "MinimalScrollBar")
    if okB and bar and pcall(ScrollUtil.InitScrollFrameWithScrollBar, scroll, bar) then
      bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 8, 0)
      bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 8, 0)
      scroll.usBar = bar
      if not scroll:GetScript("OnMouseWheel") then -- the wheel, if the client's helper didn't wire it
        scroll:EnableMouseWheel(true)
        scroll:SetScript("OnMouseWheel", function(self, delta)
          local range = self:GetVerticalScrollRange() or 0
          self:SetVerticalScroll(math.max(0, math.min(range, self:GetVerticalScroll() - delta * 40)))
        end)
      end
    else
      if okB and bar then bar:Hide() end
      scroll:Hide()
      scroll = nil
    end
  end
  if not scroll then
    scroll = CreateFrame("ScrollFrame", f.usForever == true and "GearMeterScrollClassic" or "GearMeterScroll", f, "UIPanelScrollFrameTemplate")
  end
  scroll:SetPoint("TOPLEFT", 14, -60)
  scroll:SetPoint("BOTTOMRIGHT", -32, 32)
  f.scroll = scroll

  -- Explain tab: item name box; shift-clicking an item fills it
  local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  box:SetSize(400, 22); box:SetPoint("TOPLEFT", 22, -62); box:SetAutoFocus(false)
  box:SetScript("OnEnterPressed", function(self)
    local l = FindItemLink(self:GetText())
    win.explainLink = l
    if not l then ShowText(H("Not found") .. "Couldn't find that item. Check the spelling, or shift-click the item instead."); return end
    self:ClearFocus(); SafeCall("window", RefreshWindow)
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.explainBox = box

  -- Measurements tab: which kind of play your item scores are for
  local gear = CreateFrame("Frame", nil, f)
  gear:SetSize(560, 24); gear:SetPoint("TOPLEFT", 18, -60)
  local gl = gear:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  gl:SetPoint("LEFT", 4, 0); gl:SetText("Score items for:")
  gear.buttons = {}
  local prev
  for i, opt in ipairs({ { "auto", "Auto" }, { "solo", "Solo" }, { "dungeon", "Dungeons" }, { "raid", "Raids" } }) do
    local b = CreateFrame("Button", nil, gear, "UIPanelButtonTemplate")
    b:SetSize(100, 22); Doll.ForeverButton(b)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("LEFT", gl, "RIGHT", 10, 0) end
    b:SetText(opt[2])
    b:SetScript("OnClick", function()
      DB.gearFor = DB.gearFor or {}
      DB.gearFor[CharKey()] = (opt[1] ~= "auto") and opt[1] or nil
      DB.calView = nil
      InvalidateUpgrades()
      SafeCall("window", RefreshWindow)
    end)
    b.opt, b.label = opt[1], opt[2]
    gear.buttons[i] = b
    prev = b
  end
  gear:Hide()
  f.gearRow = gear

  local function TakeLink(l)
    if not (l and l:find("item:")) then return end
    if not (win and win:IsShown() and currentTab == #TABS) then return end
    box:SetText(l:match("%[(.-)%]") or "")
    box:ClearFocus()
    win.explainLink = l
    SafeCall("window", RefreshWindow)
  end
  if hooksecurefunc then
    if ChatEdit_InsertLink then hooksecurefunc("ChatEdit_InsertLink", TakeLink) end
    if HandleModifiedItemClick then
      hooksecurefunc("HandleModifiedItemClick", function(l) if IsShiftKeyDown() then TakeLink(l) end end)
    end
  end
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(550, 400)
  scroll:SetScrollChild(child)
  winScrollChild = child

  ----------------------------------------------------------------------
  -- Settings (Settings tab) and the stat-weight editor (Weights tab).
  -- No setting logic lives here: every control runs the matching slash command
  -- (f.Run), so the window and chat can never disagree. Widgets are laid out by
  -- f.SyncSettings / f.SyncWeights on every RefreshWindow; ShowText places the frames.
  ----------------------------------------------------------------------
  -- quiet: HandleSlash's Print stays silent while a control drives it (SlashCmdList wraps
  -- the handler in SafeCall, so quiet is always reset). The slash handler is looked up at
  -- click time because HandleSlash is defined after this function.
  f.Run = function(msg)
    f.quiet = true
    SlashCmdList.GEARMETER(msg)
    f.quiet = false
    SafeCall("window", RefreshWindow)
  end
  if StaticPopupDialogs then
    StaticPopupDialogs["GEARMETER_CONFIRM"] = {
      text = "%s", button1 = YES or "Yes", button2 = NO or "No",
      OnAccept = function(_, data) if type(data) == "function" then data() end end,
      timeout = 0, whileDead = 1, hideOnEscape = 1, showAlert = 1, preferredIndex = 3,
    }
  end
  local function Confirm(text, fn)
    if StaticPopup_Show then StaticPopup_Show("GEARMETER_CONFIRM", text, nil, fn) end
  end
  local function Fmt(n) return type(n) == "number" and string.format("%.10g", n) or "" end -- caps can be nil for some profiles
  local function Trim(t) return ((t or ""):match("^%s*(.-)%s*$")) end
  local function Num(t) -- a number >= 0, or nil
    local n = tonumber(Trim(t))
    if n and n == n and n >= 0 and n < 1e9 then return n end
  end
  local function Lbl(parent, text, font, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetJustifyH("LEFT"); fs:SetWidth(width or (WIDTH - 8)); fs:SetText(text)
    return fs
  end
  local function Btn(parent, name, text, w, fn, h)
    local b = CreateFrame("Button", name, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h or 22); b:SetText(text); b:SetScript("OnClick", fn)
    Doll.ForeverButton(b)
    return b
  end
  local function Pos(parent, w, x, y) w:ClearAllPoints(); w:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y) end
  local function Box(parent, name, w, get, commit)
    local b = CreateFrame("EditBox", name, parent, "InputBoxTemplate")
    b:SetSize(w, 20); b:SetAutoFocus(false)
    b.get = get
    b:SetScript("OnEnterPressed", function(self)
      commit(self, self:GetText())
      -- ClearFocus fires OnEditFocusLost right away; committing a second time there would
      -- see the box already reset and undo what Enter did (e.g. wipe a rejection message)
      self.skip = true; self:ClearFocus(); self.skip = nil
    end)
    b:SetScript("OnEditFocusLost", function(self)
      if self.skip then self.skip = nil; return end
      commit(self, self:GetText())
    end)
    b:SetScript("OnEditFocusGained", function(self) self.skip = nil end)
    b:SetScript("OnEscapePressed", function(self)
      self.skip = true -- the ClearFocus below fires OnEditFocusLost; don't commit a cancelled edit
      self:SetText(self.get()); self:ClearFocus()
    end)
    return b
  end
  local function NumCommit(cmd)
    return function(self, text)
      local n = Num(text)
      if n then f.Run(cmd .. " " .. Fmt(n)) else self:SetText(self.get()) end
    end
  end

  local s = CreateFrame("Frame", nil, child)
  s:SetSize(WIDTH, 400); s:Hide()
  f.settings = s

  local function Check(name, text, get, fn, tip)
    local cb = CreateFrame("CheckButton", name, s, "UICheckButtonTemplate")
    cb:SetSize(24, 24); Doll.ForeverCheck(cb)
    cb:SetScript("OnClick", function(self) fn(self:GetChecked() and true or false) end)
    cb.tip = tip
    cb:SetScript("OnEnter", function(self)
      if not self.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(text, 1, 1, 1)
      GameTooltip:AddLine(self.tip, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local l = Lbl(s, text, nil, 230)
    l:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.get = get; cb.lbl = l
    return cb
  end
  local function OnOff(v) return v and "on" or "off" end
  local checks = {
    Check("GearMeterOptEnabled", "GearMeter enabled", function() return DB.enabled end, function(v) f.Run(OnOff(v)) end, "Turns every GearMeter tooltip line, mark and number on or off. Same as /gm on and /gm off."),
    Check("GearMeterOptBags", "Upgrade marks on bag items", function() return DB.bags end, function(v) f.Run("bags " .. OnOff(v)) end, "Marks items in your bags that would be an upgrade for your spec, with the percentage."),
    Check("GearMeterOptDoll", "Numbers on the character pane", function() return DB.doll end, function(v) f.Run("doll " .. OnOff(v)) end, "Shows each equipped item's score next to its slot on the character pane."),
    Check("GearMeterOptMinimap", "Minimap button", function() return DB.minimap ~= false end, function(v) f.Run("minimap " .. OnOff(v)) end, "Shows the GearMeter button on the minimap. Click it to open this window."),
    Check("GearMeterOptScale", "Ratings worth more below 60", function() return DB.scale end, function(v) f.Run("scale " .. OnOff(v)) end, "Ratings like crit and hit are worth more at lower levels. On, GearMeter scales their value by your level; at level 60 it changes nothing."),
    Check("GearMeterOptCalApply", "Adjust weights to measurements", function() return DB.calApply ~= false end, function(v) f.Run("log apply " .. OnOff(v)) end, "Lets GearMeter nudge your stat weights toward what it measured in your own fights. Off, weights stay at the model's values; the measurements are still recorded."),
    Check("GearMeterOptEmote", "Emote upgrades", function() return DB.upgradeEmote ~= false end, function(v) f.Run("emote " .. OnOff(v)) end, "Sends a public emote when you loot or first equip a real upgrade. At most one every 10 minutes, never in combat."),
    Check("GearMeterOptToast", "Gear-swap toast", function() return DB.equipDiff ~= false end, function(v) f.Run("toast " .. OnOff(v)) end, "Pops up a small card with the score change when you swap a piece of gear."),
    Check("GearMeterOptToastLock", "Unlock the toast to move it", function() return DB.equipDiffLock == false end, function(v) f.Run(v and "toast unlock" or "toast lock") end, "Unlocks the gear-swap toast so you can drag it where you want it. Untick to lock it in place."),
    -- the solo/dungeon/raid split (DB.contexts, default off) is hidden on purpose: no box here,
    -- not in /gm help or the README. /gm contexts on brings it back.
  }
  local dollReset = Btn(s, "GearMeterOptDollReset", "Reset character pane position", 220, function() f.Run("doll reset") end, 30)

  local function Row(label, name, w, scoring, get, commit)
    return { lbl = Lbl(s, label, nil, 290), box = Box(s, name, w, get, commit), scoring = scoring }
  end
  -- a slider row: the same shape as a box row (lbl, scoring, get) with the slider in r.box and its value beside it
  local function SliderRow(label, name, scoring, lo, hi, step, get, cmd)
    local sl = CreateFrame("Slider", name, s, "OptionsSliderTemplate")
    sl:SetSize(150, 16); sl:SetMinMaxValues(lo, hi); sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    for _, k in ipairs({ "Low", "High", "Text" }) do
      local fs = _G[name .. k]; if fs and fs.Hide then fs:Hide() end
    end
    local val = Lbl(s, "", "GameFontNormalSmall", 50)
    sl.get, sl.val = get, val
    sl:SetScript("OnValueChanged", function(self, v)
      v = math.floor(v / step + 0.5) * step
      val:SetText(Fmt(v))
      if not self.syncing then f.Run(cmd .. " " .. Fmt(v)) end
    end)
    return { lbl = Lbl(s, label, nil, 290), box = sl, scoring = scoring, slider = true }
  end
  local setRow
  local rows = {
    SliderRow("Mark bag upgrades of at least (% of score)", "GearMeterOptThreshold", false, 0, 20, 0.5,
      function() return DB.bagThreshold or 1 end, "threshold"),
    SliderRow("Tank score: % survival (rest is threat)", "GearMeterOptTank", true, 0, 100, 5,
      function() local _, p = ActiveProfile(); return p and (DB.tankSurvival or p.mix or 50) or 0 end, "tank"),
  }
  -- the box shows your own choice, else the set picked by name; leaving the picked name
  -- as it is must not turn it into a manual choice
  local function SetChoice(k)
    local mine = DB.sets and DB.sets[CharKey()]
    return mine and mine[k]
  end
  setRow = Row("Equipment set", "GearMeterOptGearSet", 200, true,
    function()
      local k = ActiveProfile()
      if not k then return "" end
      local g = Sets.For(k)
      return SetChoice(k) or (g and g.name) or ""
    end,
    function(self, text)
      local k = ActiveProfile()
      if not k then return end
      text = Trim(text)
      local mine = SetChoice(k)
      if text == "" then
        if mine then f.Run("gearset " .. k .. " auto") else self:SetText(self.get()) end
        return
      end
      if text:lower() == (mine or self.get()):lower() then return end
      f.Run("gearset " .. k .. " " .. text)
    end)
  rows[#rows + 1] = setRow

  -- groups of buttons: the active one is highlighted
  local function Group(label, scoring, w, per, specs)
    local g = { lbl = Lbl(s, label, "GameFontNormal", 300), btns = {}, scoring = scoring, w = w, per = per }
    for i, sp in ipairs(specs) do
      local b = Btn(s, sp[1], sp[2], w, function() f.Run(sp[3]) end)
      b.opt, b.label = sp[4], sp[2]
      g.btns[i] = b
    end
    return g
  end
  -- a dropdown: a button showing the current choice, a menu of option buttons under it. Each option runs
  -- its command and closes the menu (f.Run refreshes the window, which redraws the button text).
  f.dropAll = {}
  local function Drop(label, name, scoring, w, specs)
    local d = { lbl = Lbl(s, label, nil, 290), scoring = scoring, w = w, opts = {}, open = false, all = f.dropAll }
    f.dropAll[#f.dropAll + 1] = d
    d.btn = Btn(s, name, "", w, function()
      local was = d.open
      for _, o in ipairs(d.all) do o.open = false end -- one menu at a time
      d.open = not was; SafeCall("window", RefreshWindow)
    end, 24)
    d.menu = CreateFrame("Frame", nil, s, BackdropTemplateMixin and "BackdropTemplate" or nil)
    d.menu:SetFrameStrata("DIALOG"); d.menu:SetSize(w + 8, #specs * 24 + 8)
    if d.menu.SetBackdrop then d.menu:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      d.menu:SetBackdropColor(0, 0, 0, 1)
    end
    d.menu:Hide()
    for i, sp in ipairs(specs) do
      local b = Btn(d.menu, sp[1], sp[2], w, function() d.open = false; f.Run(sp[3]) end, 22)
      b:SetPoint("TOPLEFT", d.menu, "TOPLEFT", 4, -4 - (i - 1) * 24)
      b.opt, b.label = sp[4], sp[2]
      d.opts[i] = b
    end
    return d
  end
  local profSpecs = { { "GearMeterOptProfile_auto", "Auto", "profile auto", "auto" } }
  for _, k in ipairs(ClassProfiles()) do
    profSpecs[#profSpecs + 1] = { "GearMeterOptProfile_" .. k, PROFILES[k].name, "profile " .. k, k }
  end
  local gProf = Drop("Profile (which spec scores your gear)", "GearMeterOptProfile", true, 200, profSpecs)
  local gGear = Group("Score items for", true, 130, 4, {
    { "GearMeterOptGear_auto", "Auto", "gear auto", "auto" }, { "GearMeterOptGear_solo", "Solo", "gear solo", "solo" },
    { "GearMeterOptGear_dungeon", "Dungeons", "gear dungeon", "dungeon" }, { "GearMeterOptGear_raid", "Raids", "gear raid", "raid" } })
  local gMana = Drop("How much mana matters", "GearMeterOptMana", false, 200, {
    { "GearMeterOptMana_auto", "Auto", "mana auto", "auto" }, { "GearMeterOptMana_low", "Low", "mana low", "low" },
    { "GearMeterOptMana_med", "Medium", "mana med", "med" }, { "GearMeterOptMana_high", "High", "mana high", "high" } })
  -- vertical rhythm of the Settings tab: a row of checkboxes or boxes, a row of buttons, and the
  -- gap above each section (group heading, the boxes, the reset button, the footer)
  local SP = { check = 28, row = 30, button = 28, section = 14 }
  local function PlaceGroup(g, show, y)
    g.lbl:SetShown(show)
    for _, b in ipairs(g.btns) do b:SetShown(show) end
    if not show then return y end
    y = y - SP.section
    Pos(s, g.lbl, 4, y); y = y - 20
    for i, b in ipairs(g.btns) do
      Pos(s, b, 4 + ((i - 1) % g.per) * (g.w + 4), y - math.floor((i - 1) / g.per) * SP.button)
    end
    return y - math.ceil(#g.btns / g.per) * SP.button
  end
  -- lays a dropdown row out: heading on the left, the button at x=300, the open menu under it
  local function PlaceDrop(d, show, y)
    d.lbl:SetShown(show); d.btn:SetShown(show)
    d.menu:SetShown(show and d.open)
    if not show then return y end
    y = y - SP.section
    Pos(s, d.lbl, 4, y - 4); Pos(s, d.btn, 300, y)
    if d.open then
      Pos(s, d.menu, 296, y - 26)
      f.menuBottom = -(y - 26) + #d.opts * 24 + 8
    end
    return y - SP.row
  end
  local function Light(b, on) if on then b:LockHighlight() else b:UnlockHighlight() end end

  -- info icon beside the bag-marks box (Baganator only): Baganator draws the marks itself, and only once
  -- the player turns them on there, so the tooltip says where
  local bagHelp = CreateFrame("Button", "GearMeterOptBagsHelp", s)
  bagHelp:SetSize(16, 16)
  -- the client's own info icon, as WoW Forever's ForeverForge addon uses it
  bagHelp:SetNormalTexture("Interface\\FriendsFrame\\InformationIcon")
  bagHelp:SetHighlightTexture("Interface\\FriendsFrame\\InformationIcon-Highlight", "ADD")
  bagHelp.tip = "To see the marks, enable GearMeter in Baganator's settings: pick it as the upgrade source for the arrow,"
    .. " and turn on the \"GearMeter: upgrade %\" corner icon for the number."
  bagHelp:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Using Baganator", 1, 1, 1)
    GameTooltip:AddLine(self.tip, nil, nil, nil, true)
    GameTooltip:Show()
  end)
  bagHelp:SetScript("OnLeave", function() GameTooltip:Hide() end)
  local note = Lbl(s, GRAY .. "Type /gm help for all commands.|r")

  -- danger zone: a checkbox (off every time the window opens, never saved) reveals the buttons;
  -- each button only asks, and the command runs when the player accepts
  f.dangerOpen = false
  local dangerCheck = Check("GearMeterOptDanger", "Danger Zone", function() return f.dangerOpen end, function(v)
    f.dangerOpen = v
    SafeCall("window", RefreshWindow)
  end, "Shows the buttons that delete data: your combat measurements and your manual stat weights. Each one asks you to confirm first.")
  local function ProfName() local _, p = ActiveProfile(); return p and p.name or "this profile" end
  local dangers = {
    { "GearMeterOptDangerCalChar", "Clear this character's measurements", "log reset", function()
      return "Delete all combat measurements recorded for this character? Your weights go back to the model's values until new data is gathered. This can't be undone." end },
    { "GearMeterOptDangerCalAll", "Clear every character's measurements", "log resetall", function()
      return "Delete the combat measurements of ALL your characters? Their weights go back to the model's values until new data is gathered. This can't be undone." end },
    { "GearMeterOptDangerOverrides", "Clear manual weights (this profile)", "reset", function()
      return "Remove every stat weight you set by hand for " .. ProfName() .. "? They go back to GearMeter's calculated values. This can't be undone." end },
  }
  local dangerBtns = {}
  for i, d in ipairs(dangers) do
    dangerBtns[i] = Btn(s, d[1], d[2], 300, function()
      Confirm(d[4](), function() f.Run(d[3]) end)
    end, 30)
  end

  f.SyncSettings = function(key, prof)
    local y = 0
    for i, cb in ipairs(checks) do
      Pos(s, cb, (i % 2 == 1) and 0 or 270, y)
      cb:SetChecked(cb.get() and true or false)
      if i % 2 == 0 or i == #checks then y = y - SP.check end
    end
    local bag = (Baganator and Baganator.API) and true or false
    bagHelp:SetShown(bag)
    if bag then
      local l = GearMeterOptBags.lbl
      bagHelp:ClearAllPoints(); bagHelp:SetPoint("LEFT", l, "LEFT", (l:GetStringWidth() or 0) + 4, 0)
    end
    y = y - SP.section + 6
    if prof then
      setRow.lbl:SetText("Equipment set for " .. prof.name
        .. (SetChoice(key) and " (your choice; blank = match by name)" or " (matched by name)"))
    end
    for _, r in ipairs(rows) do
      local show = prof ~= nil or not r.scoring
      r.lbl:SetShown(show); r.box:SetShown(show)
      if r.slider and not show then r.box.val:Hide() end
      if show then
        -- a label that wraps (the equipment-set one) gets the room it needs
        local lh = r.lbl:GetStringHeight() or 12
        Pos(s, r.lbl, 4, y - 4); Pos(s, r.box, 300, y)
        if r.slider then
          r.box.syncing = true; r.box:SetValue(tonumber(r.box.get()) or 0); r.box.syncing = nil
          r.box.val:SetText(Fmt(tonumber(r.box.get()) or 0)); r.box.val:SetShown(show)
          Pos(s, r.box.val, 456, y - 2)
        elseif not r.box:HasFocus() then r.box:SetText(r.box.get()) end
        y = y - math.max(SP.row, lh + 14)
      end
    end
    f.menuBottom = 0
    y = PlaceDrop(gProf, prof ~= nil, y)
    if prof then
      local forced = DB.profiles[CharKey()]
      gProf.btn:SetText(prof.name)
      for _, b in ipairs(gProf.opts) do
        b:SetText((b.opt == "auto" and not forced) and ("Auto: " .. prof.name) or b.label)
        Light(b, (b.opt == "auto" and not forced) or b.opt == forced)
        if b.opt == (forced or "auto") then gProf.btn:SetText(b:GetText()) end
      end
    end
    y = PlaceGroup(gGear, prof ~= nil and DB.contexts and true or false, y)
    if prof and key and DB.contexts then
      local g, auto = Cal.GearCtx(key)
      for _, b in ipairs(gGear.btns) do
        b:SetText((b.opt == "auto" and auto) and ("Auto: " .. g) or b.label)
        Light(b, (auto and b.opt == "auto") or (not auto and b.opt == g))
      end
    end
    y = PlaceDrop(gMana, true, y)
    local mc = DB.manaCare or 0.03
    local auto = DB.manaAuto ~= false
    for _, b in ipairs(gMana.opts) do
      local on = (b.opt == "auto" and auto) or (not auto and ((b.opt == "low" and mc <= 0.005)
        or (b.opt == "med" and mc > 0.005 and mc <= 0.015) or (b.opt == "high" and mc > 0.015)))
      Light(b, on)
      if on then gMana.btn:SetText(b.label) end
    end
    y = y - SP.section
    Pos(s, dollReset, 4, y); y = y - 30 - SP.section
    Pos(s, note, 4, y); y = y - note:GetStringHeight() - 10
    Pos(s, dangerCheck, 0, y)
    dangerCheck:SetChecked(f.dangerOpen and true or false)
    y = y - SP.check
    for i, b in ipairs(dangerBtns) do
      b:SetShown(f.dangerOpen)
      if f.dangerOpen then Pos(s, b, 20, y); y = y - 34 end
    end
    f.settingsH = math.max(-y + 4, f.menuBottom + 4)
    s:SetHeight(f.settingsH)
  end

  -- Weights tab: locked until the player confirms, then one box per stat
  local we = CreateFrame("Frame", nil, child)
  we:SetSize(WIDTH, 100); we:Hide()
  f.weightEd = we
  f.weightsUnlocked, f.weightsAll = false, false
  local whead = Lbl(we, GOLD .. "Edit stat weights|r", "GameFontNormal", 300)
  local wwarn = Lbl(we, GRAY .. "Manual weights replace GearMeter's calculated values for this profile until you clear them.|r", nil, WIDTH - 12)
  local wEdit = Btn(we, "GearMeterWeightsEdit", "Edit weights...", 150, function()
    Confirm("Manual weights replace GearMeter's calculated values for this profile until you clear them, and every item score and upgrade mark follows your numbers. Unlock the editor?",
      function() f.weightsUnlocked = true; SafeCall("window", RefreshWindow) end)
  end)
  local wLock = Btn(we, "GearMeterWeightsLock", "Lock", 80, function()
    f.weightsUnlocked = false; SafeCall("window", RefreshWindow)
  end)
  local wClearAll = Btn(we, "GearMeterWeightsClearAll", "Clear all manual weights", 190, function()
    Confirm("Remove every stat weight you set by hand for " .. ProfName() .. "? They go back to GearMeter's calculated values. This can't be undone.",
      function() f.Run("reset") end)
  end)
  local wAll = CreateFrame("CheckButton", "GearMeterWeightsAll", we, "UICheckButtonTemplate")
  wAll:SetSize(24, 24); Doll.ForeverCheck(wAll)
  wAll:SetScript("OnClick", function(self) f.weightsAll = self:GetChecked() and true or false; SafeCall("window", RefreshWindow) end)
  local wAllLbl = Lbl(we, "Show every stat", nil, 130)
  wAllLbl:SetPoint("LEFT", wAll, "RIGHT", 2, 0)
  -- Character tab (#188, #189): the adjust-weights switch, then the same editor behind a toggle
  local cAdj = CreateFrame("CheckButton", "GearMeterCharCalApply", we, "UICheckButtonTemplate")
  cAdj:SetSize(24, 24); Doll.ForeverCheck(cAdj)
  cAdj:SetScript("OnClick", function(self) f.Run("log apply " .. (self:GetChecked() and "on" or "off")) end)
  local cAdjLbl = Lbl(we, "Adjust weights to measurements", nil, 300)
  cAdjLbl:SetPoint("LEFT", cAdj, "RIGHT", 2, 0)
  f.weightsOpen = false
  local cToggle = Btn(we, "GearMeterCharWeightsToggle", "Score per point and edit weights", 250, function()
    f.weightsOpen = not f.weightsOpen; SafeCall("window", RefreshWindow)
  end)
  local cList = Lbl(we, "", nil, WIDTH - 12)
  local wrows = {}
  for _, k in ipairs(STAT_ORDER) do
    local r = { k = k }
    r.name = Lbl(we, STAT_NAMES[k] or k, nil, 200)
    r.star = Lbl(we, "", "GameFontNormal", 14)
    r.box = Box(we, "GearMeterWeight_" .. k, 70, function() return r.cur or "" end, function(self, text)
      if not f.weightsUnlocked then return end
      text = Trim(text)
      if text == r.cur then return end -- left the box without changing it: don't pin the calculated value
      if text == "" then f.Run("unset " .. k); return end
      local n = Num(text)
      if n then f.Run("set " .. k .. " " .. Fmt(n)) else self:SetText(r.cur or "") end
    end)
    r.clear = Btn(we, "GearMeterWeightClear_" .. k, "Default", 70, function()
      if f.weightsUnlocked then f.Run("unset " .. k) end
    end)
    wrows[#wrows + 1] = r
  end

  f.SyncWeights = function(key, prof, w, c, hitCap, expCap)
    if not (prof and w) then f.weightH = nil; return end
    local un = f.weightsUnlocked
    local y = 0
    local onChar = c ~= nil -- Character tab: collapsible; the Weights tab shows it all
    for _, o in ipairs({ cAdj, cAdjLbl, cToggle, cList }) do o:SetShown(onChar and (o ~= cList or f.weightsOpen)) end
    if onChar then
      cAdj:SetChecked(DB.calApply ~= false)
      Pos(we, cAdj, 0, y); y = y - 28
      Pos(we, cToggle, 4, y); y = y - 28
      if f.weightsOpen then cToggle:LockHighlight() else cToggle:UnlockHighlight() end
      if not f.weightsOpen then
        for _, o in ipairs({ whead, wwarn, wEdit, wLock, wClearAll, wAll, wAllLbl }) do o:SetShown(false) end
        for _, r in ipairs(wrows) do r.name:SetShown(false); r.star:SetShown(false); r.box:SetShown(false); r.clear:SetShown(false) end
        f.weightH = -y + 4
        we:SetHeight(f.weightH)
        return
      end
      cList:SetText(Doll.ScoreList(key, prof, c, w, hitCap, expCap))
      Pos(we, cList, 4, y); y = y - cList:GetStringHeight() - 8
    end
    whead:SetShown(true); wwarn:SetShown(true)
    Pos(we, whead, 4, y); y = y - 20
    Pos(we, wwarn, 4, y); y = y - wwarn:GetStringHeight() - 6
    wEdit:SetShown(not un)
    for _, o in ipairs({ wLock, wClearAll, wAll, wAllLbl }) do o:SetShown(un) end
    if not un then
      Pos(we, wEdit, 4, y); y = y - 28
    else
      Pos(we, wAll, 0, y); Pos(we, wLock, 190, y); Pos(we, wClearAll, 276, y)
      wAll:SetChecked(f.weightsAll)
      y = y - 28
    end
    local ov = DB.overrides[key] or {}
    for _, r in ipairs(wrows) do
      local k = r.k
      local show = un and ((w[k] and w[k] > 0) or ov[k] ~= nil or f.weightsAll)
      show = show and true or false
      r.name:SetShown(show); r.star:SetShown(show); r.box:SetShown(show); r.clear:SetShown(show)
      if show then
        r.cur = string.format("%.2f", ov[k] ~= nil and ov[k] or w[k] or 0)
        r.star:SetText(ov[k] ~= nil and "*" or "")
        Pos(we, r.name, 4, y - 3); Pos(we, r.box, 210, y); Pos(we, r.star, 288, y - 3); Pos(we, r.clear, 306, y)
        if not r.box:HasFocus() then r.box:SetText(r.cur) end
        y = y - 26
      end
    end
    f.weightH = -y + 4
    we:SetHeight(f.weightH)
  end

  f:Hide() -- new frames start visible; start hidden so the first /gm opens it
  f:SetScript("OnShow", function()
    f.dangerOpen = false; gProf.open, gMana.open = false, false; f.weightsUnlocked = false -- risky controls start closed every time
    SafeCall("window", RefreshWindow)
  end)
  win = f
end

local function ToggleWindow()
  if not win then BuildWindow() end
  if win:IsShown() then win:Hide() else win:Show(); RefreshWindow() end
end

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
-- win.quiet: the window's own controls run slash commands without chatter (see BuildWindow, f.Run)
local function Print(msg)
  if win and win.quiet then return end
  DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. " " .. msg)
end

local function PrintStatus()
  local key, prof, manual = ActiveProfile()
  if not prof then Print("no profile for your class or talent tree yet."); return end
  local _, class = UnitClass("player")
  local pts = TreePoints(class)
  local c, w, _, hitCap, expCap, usedSet = CharFor(key, prof)
  Print(string.format("profile: %s (%s)  talents %d/%d/%d", prof.name, manual and "manual" or "auto", pts[1], pts[2], pts[3]))
  if usedSet then Print(string.format("judged against your '%s' equipment set", usedSet.name)) end
  Print(string.format("level %d, AP %d, spell power %d, weapon DPS %.1f%s, hit %.2f%% (cap %.1f), expertise %.2f%% (cap %.1f)",
    c.level, c.ap, c.sp, c.wdps, c.dualWield and string.format(" / off-hand %.1f", c.ohdps) or "", c.hitNow, hitCap, c.expNow, expCap))
  local list = {}
  for _, k in ipairs(STAT_ORDER) do if w[k] and w[k] > 0 then list[#list + 1] = { k, w[k] } end end
  table.sort(list, function(a, b) return a[2] > b[2] end)
  local out = {}
  local ov = DB.overrides[key] or {}
  for _, r in ipairs(list) do
    out[#out + 1] = string.format("%s %.2f%s", STAT_NAMES[r[1]], r[2], ov[r[1]] and "*" or "")
  end
  Print("score per point: " .. table.concat(out, ", "))
end

local MANA = { low = 0.005, med = 0.015, medium = 0.015, high = 0.03 }

------------------------------------------------------------------------
-- Minimap button (uses LibDBIcon when another addon provides it, so minimap
-- button collectors can gather it; otherwise draws its own)
------------------------------------------------------------------------
local MINIMAP_ICON = "Interface\\AddOns\\GearMeter\\Media\\GearMeter-icon"
local minimapBtn, minimapLib

local function MinimapTooltip(tt)
  local key, prof = ActiveProfile()
  tt:AddLine("|cffe6c36aGearMeter|r " .. ADDON_VERSION)
  if prof then tt:AddLine("Profile: " .. prof.name, 1, 1, 1) end
  tt:AddLine(" ")
  tt:AddLine("|cff7fe08aLeft-click|r open the GearMeter window", 0.8, 0.8, 0.8)
  tt:AddLine(string.format("|cff7fe08aRight-click|r character pane numbers: %s", (DB and DB.doll) and "on" or "off"), 0.8, 0.8, 0.8)
  if #ClassProfiles() > 1 then
    tt:AddLine("|cff7fe08aShift-click|r pick which profile scores your gear", 0.8, 0.8, 0.8)
  end
  tt:AddLine("|cff7fe08aDrag|r move this button", 0.8, 0.8, 0.8)
end


-- Shift-click the minimap button: pick which profile scores your gear
local profMenu
-- WoW Forever has no global MouseIsOver (#174): ask the frame itself, fall back to the global
function Doll.IsOver(f)
  if type(f.IsMouseOver) == "function" then return f:IsMouseOver() and true or false end
  if type(MouseIsOver) == "function" then return MouseIsOver(f) and true or false end
  return false
end
local function SetProfile(k)
  DB.profiles[CharKey()] = k      -- nil means auto
  InvalidateUpgrades()
  local _, p = ActiveProfile()
  Print(k and ("profile set to " .. (PROFILES[k] and PROFILES[k].name or k) .. " for this character")
    or ("profile: auto (" .. (p and p.name or "none") .. ")"))
  if win and win:IsShown() then SafeCall("window", RefreshWindow) end
end

local function BuildProfileMenu()
  local f = CreateFrame("Frame", "GearMeterProfileMenu", UIParent,
    BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetFrameStrata("DIALOG")
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    f:SetBackdropBorderColor(0.45, 0.4, 0.3)
  end
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOP", 0, -9)
  f.title:SetText("Score my gear for")
  f.buttons = {}
  -- close it once the pointer has been away for a moment
  f:SetScript("OnUpdate", function(self, el)
    self.t = (self.t or 0) + el
    if self.t < 0.25 then return end
    self.t = 0
    if Doll.IsOver(self) or (minimapBtn and Doll.IsOver(minimapBtn)) then self.away = 0
    else
      self.away = (self.away or 0) + 1
      if self.away >= 6 then self:Hide() end
    end
  end)
  if UISpecialFrames then tinsert(UISpecialFrames, "GearMeterProfileMenu") end
  return f
end

local function ToggleProfileMenu()
  if profMenu and profMenu:IsShown() then profMenu:Hide(); return end
  local keys = ClassProfiles()
  if #keys == 0 then Print("no profile for your class yet"); return end
  profMenu = profMenu or BuildProfileMenu()
  local f = profMenu
  local cur = DB.profiles[CharKey()]
  local _, autoProf = ActiveProfile()
  local entries = { { nil, "Auto" .. (cur == nil and autoProf and (": " .. autoProf.name) or "") } }
  for _, k in ipairs(keys) do entries[#entries + 1] = { k, PROFILES[k].name } end
  local wide = 150
  for i, e in ipairs(entries) do
    local b = f.buttons[i]
    if not b then
      b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
      b:SetSize(wide, 22); Doll.ForeverButton(b)
      b:SetPoint("TOP", f, "TOP", 0, -28 - (i - 1) * 24)
      f.buttons[i] = b
    end
    b.key = e[1]
    b:SetText(e[2])
    b:SetScript("OnClick", function(self) SetProfile(self.key); f:Hide() end)
    if (cur or false) == (e[1] or false) then b:LockHighlight() else b:UnlockHighlight() end
    b:Show()
  end
  for i = #entries + 1, #f.buttons do f.buttons[i]:Hide() end
  f:SetSize(wide + 24, 36 + #entries * 24)
  f:ClearAllPoints()
  if minimapBtn then
    f:SetPoint("TOPRIGHT", minimapBtn, "BOTTOMLEFT", 8, 0)
  else
    f:SetPoint("CENTER")
  end
  f.away = 0
  f:Show()
end

local function MinimapClick(button)
  if IsShiftKeyDown() then
    SafeCall("profile menu", ToggleProfileMenu)
  elseif button == "RightButton" then
    DB.doll = not DB.doll
    Doll.data = nil
    SafeCall("character pane", Doll.Refresh)
    Print("character pane numbers " .. (DB.doll and "on" or "off"))
  else
    SafeCall("window", ToggleWindow)
  end
end

local function PlaceMinimapButton()
  if not minimapBtn then return end
  local a = math.rad(DB.minimapAngle or 220)
  local r = (Minimap:GetWidth() / 2) + 10
  local x, y = math.cos(a), math.sin(a)
  -- square minimaps (some UI addons): push to the edge of the square
  if GetMinimapShape and GetMinimapShape() == "SQUARE" then
    local m = math.max(math.abs(x), math.abs(y))
    x, y = x / m * 0.95, y / m * 0.95
  end
  minimapBtn:ClearAllPoints()
  minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x * r, y * r)
end

local function CreateMinimapButton()
  -- shared library route (minimap button bags, SexyMap, ElvUI, etc.)
  local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
  local DBI = LibStub and LibStub("LibDBIcon-1.0", true)
  if LDB and DBI then
    local obj = LDB:NewDataObject("GearMeter", {
      type = "launcher", icon = MINIMAP_ICON, label = "GearMeter",
      OnClick = function(_, button) MinimapClick(button) end,
      OnTooltipShow = function(tt) MinimapTooltip(tt) end,
    })
    DB.minimapLib = DB.minimapLib or { hide = DB.minimap == false }
    DBI:Register("GearMeter", obj, DB.minimapLib)
    minimapLib = DBI
    return
  end
  if not Minimap then return end
  local b = CreateFrame("Button", "GearMeterMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetSize(20, 20); bg:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(MINIMAP_ICON)
  icon:SetSize(20, 20); icon:SetPoint("TOPLEFT", 7, -5)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53); border:SetPoint("TOPLEFT")
  b:SetScript("OnClick", function(_, button) MinimapClick(button) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    MinimapTooltip(GameTooltip)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      px, py = px / scale, py / scale
      DB.minimapAngle = math.deg((math.atan2 or math.atan)(py - my, px - mx))
      PlaceMinimapButton()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  minimapBtn = b
  PlaceMinimapButton()
  if DB.minimap == false then b:Hide() end
end

local function SetMinimapShown(show)
  DB.minimap = show
  if minimapLib then
    DB.minimapLib = DB.minimapLib or {}
    DB.minimapLib.hide = not show
    if show then minimapLib:Show("GearMeter") else minimapLib:Hide("GearMeter") end
  elseif minimapBtn then
    minimapBtn:SetShown(show)
  end
end

-- Declared before HandleSlash (which the /gm toast branch captures); filled in below.
local Equip = { window = 0.3, retryDelay = 1, history = {}, keep = 20 }

local function HandleSlash(msg)
  local cmd, a, b = (msg or ""):lower():match("^(%S*)%s*(%S*)%s*(%S*)")
  local key, prof = ActiveProfile()
  local function PrintHelp()
    Print("commands:")
    for line in ([[/gm  open this window
/gm help  this list
/gm status  print profile and weights in chat
/gm profile auto||]] .. table.concat(ORDER, "||") .. [[

/gm probe  what the game's damage meter will tell us
/gm trace on||off  record raw swing and cast events, then /gm trace to read them
/gm gearset  which equipment set each profile is judged against
/gm gearset <profile> <set name>||auto  bind one by hand, or back to matching by name
/gm log apply on||off  adjust weights to your combat measurements
/gm mana auto||low||med||high  how much mana matters (auto = measured from whether you actually run dry)
/gm scale on||off  ratings worth more below 60
/gm set <stat> <value>, /gm unset <stat>, /gm reset  weight overrides
/gm bags on||off  upgrade marks on bag items
/gm threshold <pct>  minimum % gain to mark an item
/gm tank <0-100>  tank profile: % survival vs threat (default 50; Protection Warrior 45)
/gm doll on||off||reset  character pane numbers, reset the panel position
/gm toast on||off||lock||unlock||reset  the gear-swap toast
/gm emote on||off||<pct>||test  public /e when you loot or first equip an upgrade (default +1%, one per 10 min)
/gm minimap on||off  show or hide the minimap button
/gm log reset||resetall  combat measurements (Measurements tab)
/gm talents  re-read the talent data
/gm debug  show the stats read from each item
/gm errors  show recent errors
/gm on||off]] .. "\n"):gmatch("(.-)\n") do
      if line ~= "" then Print(line) end
    end
  end
  if cmd == "on" or cmd == "off" then
    DB.enabled = (cmd == "on"); Print(DB.enabled and "enabled" or "disabled")
  elseif cmd == "profile" then
    if a == "" then
      Print("profile: " .. (prof and prof.name or "none") .. ". Options: auto, " .. table.concat(ORDER, ", "))
    elseif a == "auto" then
      DB.profiles[CharKey()] = nil; InvalidateUpgrades(); local _, p = ActiveProfile(); Print("profile: auto (" .. (p and p.name or "none") .. ")")
    elseif PROFILES[a] then
      DB.profiles[CharKey()] = a; Print("profile set to " .. PROFILES[a].name .. " for this character")
      InvalidateUpgrades()
    else
      Print("unknown profile. Options: auto, " .. table.concat(ORDER, ", "))
    end
  elseif cmd == "mana" and MANA[a] then
    DB.manaCare = MANA[a]; DB.manaAuto = false; InvalidateUpgrades()
    Print("mana importance: " .. a .. " (set by hand; /gm mana auto goes back to measuring it)")
  elseif cmd == "mana" and a == "auto" then
    DB.manaAuto = true; InvalidateUpgrades()
    Print("mana importance: measured from your own play where there is enough data")
  elseif cmd == "scale" and (a == "on" or a == "off") then
    DB.scale = (a == "on"); Print("rating level scaling " .. a)
  elseif cmd == "debug" then
    DB.debug = not DB.debug; Print("debug " .. (DB.debug and "on" or "off"))
  elseif cmd == "set" and key then
    local stat = nil
    for k in pairs(STAT_NAMES) do if k:lower() == a then stat = k end end
    if stat and tonumber(b) then
      DB.overrides[key] = DB.overrides[key] or {}
      DB.overrides[key][stat] = tonumber(b); Print(prof.name .. ": " .. STAT_NAMES[stat] .. " set to " .. b)
    else Print("usage: /gm set <stat> <value>") end
    InvalidateUpgrades()
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "unset" and key then
    for k in pairs(STAT_NAMES) do if k:lower() == a and DB.overrides[key] then DB.overrides[key][k] = nil end end
    Print(prof.name .. ": " .. a .. " back to calculated")
    InvalidateUpgrades()
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "reset" and key then
    DB.overrides[key] = nil; Print(prof.name .. ": all overrides cleared")
    InvalidateUpgrades()
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "bags" and (a == "on" or a == "off") then
    DB.bags = (a == "on"); InvalidateUpgrades(); Print("bag upgrade marks " .. a)
  elseif cmd == "log" or cmd == "combat" then
    if a == "reset" then Cal.Reset(false); Print("combat measurements cleared for this character")
    elseif a == "resetall" then Cal.Reset(true); Print("all combat measurements cleared")
    elseif (a == "solo" or a == "dungeon" or a == "raid") and not DB.contexts then
      Print("solo, dungeons and raids count together; /gm contexts on to keep them apart")
    elseif a == "solo" or a == "dungeon" or a == "raid" then DB.calView = a; Print("Measurements tab shows: " .. a)
    elseif a == "auto" then DB.calView = nil; Print("Measurements tab shows what you score items for")
    elseif a == "apply" then
      if b == "on" or b == "off" then DB.calApply = (b == "on") else DB.calApply = (DB.calApply == false) end
      InvalidateUpgrades()
      Print("measurements " .. (DB.calApply == false and "are not applied: scores use the model only" or "are applied to your weights"))
    else Print("/gm log reset||resetall||solo||dungeon||raid||auto||apply on||off") end
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "gearset" then
    DB.sets = DB.sets or {}
    local mine = DB.sets[CharKey()] or {}
    DB.sets[CharKey()] = mine
    local pk = a and a:lower()
    local rest = (msg or ""):match("^%s*%S+%s+%S+%s+(.+)$")
    if pk and PROFILES[pk] then
      if rest and rest:lower() ~= "auto" then
        mine[pk] = rest
        Print(PROFILES[pk].name .. " is judged against your '" .. rest .. "' equipment set")
      else
        mine[pk] = nil
        local g = Sets.For(pk)
        Print(PROFILES[pk].name .. ": set picked by name (" .. (g and g.name or "none matched") .. ")")
      end
      InvalidateUpgrades()
    else
      local sets, names = Sets.All(), {}
      for _, e in ipairs(sets) do names[#names + 1] = e.name end
      Print("equipment sets: " .. (#names > 0 and table.concat(names, ", ") or "none saved"))
      for _, k in ipairs(ClassProfiles()) do
        local g = Sets.For(k)
        local note = ""
        if g then
          local _, miss = Sets.Gear(g.id)
          if miss and miss > 0 then
            note = string.format(" |cffff8080(%d slot%s not loaded yet)|r", miss, miss == 1 and "" or "s")
          end
        end
        Print("  " .. PROFILES[k].name .. ": " .. (g and (g.name .. (mine[k] and " (your choice)" or " (matched by name)"))
          or "what you are wearing") .. note)
      end
      Print("/gm gearset <profile> <set name>, or /gm gearset <profile> auto")
    end
  elseif cmd == "trace" then
    local a = (msg or ""):match("^%s*%S+%s+(%S+)")
    if a == "on" then
      Cal.TraceSet(true); Print("tracing raw combat events - fight something, then /gm trace")
    elseif a == "off" then
      Cal.TraceSet(false); Print("trace off")
    else
      for _, l in ipairs(Cal.TraceDump()) do Print(l) end
      if Cal.TraceOn() then Print("(still recording - /gm trace off to stop)") end
    end
  elseif cmd == "probe" then
    for _, line in ipairs(Cal.Probe()) do Print(line) end
  elseif cmd == "gear" then
    DB.gearFor = DB.gearFor or {}
    if a == "solo" or a == "dungeon" or a == "raid" then DB.gearFor[CharKey()] = a
    elseif a == "auto" then DB.gearFor[CharKey()] = nil
    else Print("/gm gear solo||dungeon||raid||auto  which kind of play your item scores are for") end
    if not DB.contexts then
      Print("solo, dungeons and raids count together; /gm contexts on to keep them apart")
    elseif key then
      local g, auto = Cal.GearCtx(key)
      Print("item scores are for: " .. g .. (auto and " (where you have fought the most)" or ""))
    end
    InvalidateUpgrades()
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "contexts" then
    if a == "on" or a == "off" then DB.contexts = (a == "on") else DB.contexts = not DB.contexts end
    DB.calView = nil
    Print(DB.contexts and "solo, dungeon and raid measurements are kept apart (/gm gear picks which one scores items)"
      or "solo, dungeon and raid measurements count together")
    InvalidateUpgrades()
    if win and win:IsShown() then SafeCall("window", RefreshWindow) end
  elseif cmd == "minimap" then
    if a == "on" or a == "off" then SetMinimapShown(a == "on") else SetMinimapShown(DB.minimap == false) end
    Print("minimap button " .. (DB.minimap == false and "hidden" or "shown"))
  elseif cmd == "doll" then
    if a == "reset" then
      DB.dollPanelX, DB.dollPanelY = nil, nil
      if Doll.panel and Doll.panel.place then Doll.panel.place() end
    elseif a == "on" or a == "off" then DB.doll = (a == "on")
    else DB.doll = not DB.doll end
    Doll.data = nil; SafeCall("character pane", Doll.Refresh)
    Print(string.format("character pane: %s", DB.doll and "on" or "off"))
  elseif cmd == "toast" then
    if a == "on" or a == "off" then DB.equipDiff = (a == "on")
    elseif a == "lock" or a == "unlock" then
      DB.equipDiffLock = (a == "lock")
      if a == "unlock" then DB.equipDiff = true end -- nothing to drag while the toast is off
    elseif a == "reset" then DB.equipDiffPos = {}; Equip.Place()
    else Print("/gm toast on||off||lock||unlock||reset  the gear-swap toast (drag it when unlocked)") end
    if Equip.frame then Equip.ApplyLock() end
    if a == "lock" or a == "off" then Equip.HideToast() end
    if a == "unlock" then
      -- stays up while unlocked so it can be placed
      Equip.ShowToast(Equip.last or Equip.Sample())
      Equip.toastGen = (Equip.toastGen or 0) + 1
    end
    Print(string.format("equip toast: %s, %s", DB.equipDiff and "on" or "off", DB.equipDiffLock == false and "unlocked" or "locked"))
  elseif cmd == "emote" then
    if a == "on" or a == "off" then DB.upgradeEmote = (a == "on")
    elseif tonumber(a) then DB.upgradeEmoteMin = math.max(0, tonumber(a))
    elseif a == "test" then
      if not Equip.EmoteTest() then Print("emote test: nothing equipped to show") end
    else Print("/gm emote on||off||<pct>||test  public /e when you loot or first equip an upgrade") end
    Print(string.format("upgrade emote: %s, at least +%s%%, at most one per 10 minutes",
      DB.upgradeEmote == false and "off" or "on", tostring(DB.upgradeEmoteMin or 1)))
  elseif cmd == "tank" and tonumber(a) then
    DB.tankSurvival = math.max(0, math.min(100, tonumber(a))); InvalidateUpgrades()
    Print(string.format("tank score: %d%% survival, %d%% threat", DB.tankSurvival, 100 - DB.tankSurvival))
  elseif cmd == "threshold" and tonumber(a) then
    DB.bagThreshold = tonumber(a); InvalidateUpgrades(); Print("bags mark upgrades of at least +" .. a .. "% of your score")
  elseif cmd == "errors" then
    if #errLog == 0 then Print("no errors this session") end
    for _, e in ipairs(errLog) do Print("|cffe3725f" .. e .. "|r") end
  elseif cmd == "talents" then
    talentCache = nil; TalentRank("")
    local list = {}
    for n, r in pairs(talentCache) do list[#list + 1] = n .. " " .. r end
    table.sort(list)
    Print(#list .. " talents read: " .. table.concat(list, ", "))
  elseif cmd == "status" or cmd == "weights" then
    PrintStatus()
  elseif cmd == "" or cmd == "window" or cmd == "show" then
    ToggleWindow()
  elseif cmd == "help" then
    PrintHelp()
  else
    PrintHelp() -- "help" and anything unknown
  end
end

SLASH_GEARMETER1 = "/gm"
SLASH_GEARMETER2 = "/gearmeter"
SlashCmdList.GEARMETER = function(msg)
  SafeCall("command", HandleSlash, msg)
  -- a typed command shows up in the open window right away (the window's own controls
  -- refresh in win.Run, so skip it while they drive the handler)
  if win and win:IsShown() and not win.quiet then SafeCall("window", RefreshWindow) end
end

------------------------------------------------------------------------
-- Equip diff: what a gear change did to your score (engine only; the toast reads
-- Equip.last or hooks Equip.onDiff). A silent per-slot snapshot taken at login and
-- zoning is the "before"; PLAYER_EQUIPMENT_CHANGED events within Equip.window coalesce
-- into one record scored against that snapshot, so each entry's pct is the one the
-- tooltip quoted before the swap. No combat log. One name at file scope (200-local cap).
-- Record: { entries = { {slot, oldLink, newLink, pct, parts, oldParts, enchantOnly} },
--           pct, profKey, D, alt = { {profKey, pct, D} } }
------------------------------------------------------------------------
do
  -- shirt (4) and tabard (19) are not in SLOT_IDS, so they are never read or diffed
  function Equip.Read()
    local t = {}
    for _, s in ipairs(SLOT_IDS) do t[s] = GetInventoryItemLink("player", s) or false end
    return t
  end

  -- after login/reload the client loads item links late: a slot that goes empty -> link inside
  -- this window is the gear finishing loading, not a swap (#159)
  Equip.graceSecs = 30
  -- quiet: login/zoning. The client re-fires equipment events while the world loads;
  -- everything up to the next flush only refreshes the snapshot.
  function Equip.Snapshot(quiet)
    Equip.snap = Equip.Read()
    Equip.snapProf = (ActiveProfile())   -- the profile the pre-swap tooltip used
    Equip.retried = nil
    if quiet then Equip.quiet = true; Equip.grace = (GetTime and GetTime() or 0) + Equip.graceSecs; Equip.Schedule() end
  end

  function Equip.Schedule(delay)
    if Equip.pending then return end
    Equip.pending = true
    local function run() Equip.pending = false; SafeCall("equip diff", Equip.Flush) end
    if C_Timer and C_Timer.After then C_Timer.After(delay or Equip.window, run) else run() end
  end

  function Equip.Changed(slot)
    if slot == 4 or slot == 19 then return end
    if not Equip.snap then Equip.Snapshot(); return end   -- nothing to compare against yet
    Equip.Schedule()
  end

  local function weaponKind(link)
    if not link then return nil end
    local ok, _, _, _, _, _, _, _, _, loc = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, link)
    return ok and WEAPON_KIND[loc] or nil
  end

  -- one profile's view of the change, judged on the snapshot gear
  function Equip.Score(old, cur, slots, key, prof)
    local gear = {}
    for s, l in pairs(old) do if l then gear[s] = l end end
    local c = GetChar(prof, gear)
    local w, D = Weights(key, prof, c)
    -- the sheet now describes the new gear; same Strength pass as CharFor
    if c.gearDelta and (w.ap or 0) > 0 and math.abs(c.gearDelta.str or 0) > 0.5 then
      local add = c.gearDelta.str * ((w.str or 0) / w.ap)
      if math.abs(add) > 0.5 then
        c.ap = math.max(0, c.ap + add)
        w, D = Weights(key, prof, c)
      end
    end
    local hit, expc = Caps(key, prof)
    local waiting = false
    local function parse(l)
      if not l then return {} end
      local st = ParseItem(l)
      if not st then waiting = true end
      return st or {}
    end
    local entries, done = {}, {}
    local function add(slot, oSt, nSt, e)
      local vN, pN = ItemValue(nSt, oSt, c, w, prof, slot, hit, expc)
      local vO, pO = ItemValue(oSt, oSt, c, w, prof, slot, hit, expc)
      e.slot, e.pct, e.parts, e.oldParts = slot, (vN - vO) / D * 100, pN, pO
      entries[#entries + 1] = e
    end
    -- a two-hander against a main-hand + off-hand is one layout change, not two slots
    local hands = false
    for _, s in ipairs(slots) do if s == 16 or s == 17 then hands = true end end
    if hands and (weaponKind(old[16] or nil) == "2h" or weaponKind(cur[16] or nil) == "2h") then
      local oSt = Pair.Stats(parse(old[16] or nil), parse(old[17] or nil))
      local nSt = Pair.Stats(parse(cur[16] or nil), parse(cur[17] or nil))
      add(16, oSt, nSt, { oldLink = old[16] or nil, newLink = cur[16] or nil, oldLink2 = old[17] or nil,
        newLink2 = cur[17] or nil, layout = true, enchantOnly = false })
      done[16], done[17] = true, true
    end
    for _, s in ipairs(slots) do
      if not done[s] then
        local ol, nl = old[s] or nil, cur[s] or nil
        add(s, parse(ol), parse(nl), { oldLink = ol, newLink = nl,
          enchantOnly = (ol and nl and ItemStringNoEnchant(ol) == ItemStringNoEnchant(nl)) or false })
      end
    end
    if waiting then return nil, true end
    local total = 0
    for _, e in ipairs(entries) do total = total + e.pct end
    return { entries = entries, pct = total, profKey = key, D = D, alt = {} }
  end

  -- up to `max` stat-delta lines for one entry, e.g. "+12 Agility", biggest score
  -- contribution first. Zero deltas and conditional (_cond) stats never appear; an
  -- enchant-only change is the single line "Enchant".
  local PART_OF = { hitp = "hit", hitr = "hit", expp = "exp", expr = "exp", def = "def", defr = "def", defcap = "def" }
  function Equip.StatLines(e, max)
    if e.enchantOnly then return { "Enchant" } end
    local function stats(a, b)
      local sa, sb = a and ParseItem(a) or {}, b and ParseItem(b) or {}
      if b or e.layout then return Pair.Stats(sa, sb) end
      return sa
    end
    local nSt, oSt
    if e.layout then
      nSt, oSt = stats(e.newLink, e.newLink2), stats(e.oldLink, e.oldLink2)
    else
      nSt, oSt = (e.newLink and ParseItem(e.newLink)) or {}, (e.oldLink and ParseItem(e.oldLink)) or {}
    end
    local rank = {}
    for i, k in ipairs(STAT_ORDER) do rank[k] = i end
    local rows, seen = {}, {}
    for _, src in ipairs({ nSt, oSt }) do
      for k, v in pairs(src) do
        if type(v) == "number" and not seen[k] and STAT_NAMES[k] then
          seen[k] = true
          local d = (nSt[k] or 0) - (oSt[k] or 0)
          if math.abs(d) > 1e-9 then
            local pk = PART_OF[k] or k
            local contrib = math.abs(((e.parts or {})[pk] or 0) - ((e.oldParts or {})[pk] or 0))
            rows[#rows + 1] = { k = k, d = d, c = contrib }
          end
        end
      end
    end
    table.sort(rows, function(a, b)
      if math.abs(a.c - b.c) > 1e-9 then return a.c > b.c end
      return (rank[a.k] or 999) < (rank[b.k] or 999)
    end)
    local out = {}
    for i = 1, math.min(max or 5, #rows) do
      local r = rows[i]
      local num = math.abs(r.d - math.floor(r.d + 0.5)) < 1e-9 and string.format("%+d", math.floor(r.d + 0.5)) or string.format("%+.1f", r.d)
      out[i] = num .. " " .. STAT_NAMES[r.k]
    end
    return out
  end

  function Equip.Diff(old, cur, key)
    local changed = {}
    for _, s in ipairs(SLOT_IDS) do if old[s] ~= cur[s] then changed[#changed + 1] = s end end
    -- an item that only moved (rings 11<->12, trinkets 13<->14) changed nothing
    local moved = {}
    for i, a in ipairs(changed) do
      for j = i + 1, #changed do
        local b = changed[j]
        if old[a] == cur[b] and old[b] == cur[a] then moved[a], moved[b] = true, true end
      end
    end
    local slots = {}
    for _, s in ipairs(changed) do if not moved[s] then slots[#slots + 1] = s end end
    if #slots == 0 then return nil end
    local prof = key and PROFILES[key]
    if not prof then key, prof = ActiveProfile() end
    if not prof then return nil end
    local rec, waiting = Equip.Score(old, cur, slots, key, prof)
    if not rec then return nil, waiting end
    for _, k in ipairs(ClassProfiles()) do
      if k ~= key then
        local r2 = Equip.Score(old, cur, slots, k, PROFILES[k])
        if r2 then rec.alt[#rec.alt + 1] = { profKey = k, pct = r2.pct, D = r2.D } end
      end
    end
    return rec
  end

  function Equip.Flush()
    local cur = Equip.Read()
    if not Equip.snap or Equip.quiet then Equip.quiet = nil; Equip.Snapshot(); return end
    if Equip.grace and (GetTime and GetTime() or 0) < Equip.grace then
      for _, s in ipairs(SLOT_IDS) do if Equip.snap[s] == false and cur[s] then Equip.snap[s] = cur[s] end end
    end
    local rec, waiting = Equip.Diff(Equip.snap, cur, Equip.snapProf)
    -- an item the client has not loaded yet: wait once for it, then let the change go
    if waiting and not Equip.retried then Equip.retried = true; Equip.Schedule(Equip.retryDelay); return end
    Equip.Snapshot()
    if not rec then return end
    Equip.last = rec
    table.insert(Equip.history, rec)
    if #Equip.history > Equip.keep then table.remove(Equip.history, 1) end
    if Equip.onDiff then SafeCall("equip diff", Equip.onDiff, rec) end
    if Equip.EmoteEquip then SafeCall("emote", Equip.EmoteEquip, rec) end
    return rec
  end

  -- On-screen toast. A plain Frame (no secure template), so it shows in combat. Held
  -- on the existing Equip table: no new top-level local.
  local function pctColor(p)
    if math.abs(p) < 0.1 then return "ff9d9d9d" end
    return p > 0 and "ff4fbf5f" or "ffe3725f"
  end
  local function pctText(p)
    if math.abs(p) < 0.05 then p = 0 end
    return string.format("%+.1f%%", p)
  end
  function Equip.ClampPos(x, y)
    local w = UIParent.GetWidth and UIParent:GetWidth() or 1920
    local h = UIParent.GetHeight and UIParent:GetHeight() or 1080
    x = math.max(-w / 2, math.min(w / 2, tonumber(x) or 0))
    y = math.max(-h, math.min(0, tonumber(y) or Equip.DEFY))
    return x, y
  end
  Equip.DEFY = -200   -- default distance below the top edge (#207: clear of the screen top)
  Equip.ANIM = 0.5    -- fade-in and count-up seconds (#210)
  function Equip.Place()
    local f = Equip.frame
    if not f then return end
    local p = DB and DB.equipDiffPos or {}
    local x, y = Equip.ClampPos(p.x or 0, p.y or Equip.DEFY)
    f:ClearAllPoints()
    f:SetPoint("TOP", UIParent, "TOP", x, y)
  end
  function Equip.Frame()
    if Equip.frame then return Equip.frame end
    local f = CreateFrame("Frame", "GearMeterEquipDiff", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(320, 120)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    -- no border, no icon (#208, #211): a horizontal black gradient, clear at the edges, 50% in the middle
    f.bgL = f:CreateTexture(nil, "BACKGROUND")
    f.bgR = f:CreateTexture(nil, "BACKGROUND")
    if type(f.bgL) == "table" and f.bgL.SetPoint then
      for _, t in ipairs({ f.bgL, f.bgR }) do t:SetTexture("Interface\\Buttons\\WHITE8X8") end
      f.bgL:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); f.bgL:SetPoint("BOTTOMRIGHT", f, "BOTTOM", 0, 0)
      f.bgR:SetPoint("TOPLEFT", f, "TOP", 0, 0); f.bgR:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
      if f.bgL.SetGradientAlpha then
        f.bgL:SetGradientAlpha("HORIZONTAL", 0, 0, 0, 0, 0, 0, 0, 0.5)
        f.bgR:SetGradientAlpha("HORIZONTAL", 0, 0, 0, 0.5, 0, 0, 0, 0)
      elseif f.bgL.SetGradient and CreateColor then
        f.bgL:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.5))
        f.bgR:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0.5), CreateColor(0, 0, 0, 0))
      else -- no gradient API: a flat translucent black, never the opaque white WHITE8X8 default
        for _, t in ipairs({ f.bgL, f.bgR }) do if t.SetVertexColor then t:SetVertexColor(0, 0, 0, 0.3) end end
      end
    end
    -- three lines (#209): new item, "replaces", old item
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", f, "TOP", 0, -10)
    f.title:SetWidth(300)
    f.repl = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.repl:SetPoint("TOP", f.title, "BOTTOM", 0, -2)
    f.old = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.old:SetPoint("TOP", f.repl, "BOTTOM", 0, -2)
    f.old:SetWidth(300)
    if f.SetHyperlinksEnabled then f:SetHyperlinksEnabled(true) end
    f:SetScript("OnHyperlinkEnter", function(self, link)
      if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetHyperlink(link); GameTooltip:Show() end
    end)
    f:SetScript("OnHyperlinkLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f:SetScript("OnHyperlinkClick", function(_, link, text, button)
      if SetItemRef then SetItemRef(link, text, button) end
    end)
    f.delta = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.delta:SetPoint("TOP", f.old, "BOTTOM", 0, -6)
    f.stats = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.stats:SetPoint("TOP", f.delta, "BOTTOM", 0, -4)
    f.alt = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.alt:SetPoint("TOP", f.stats, "BOTTOM", 0, -4)
    f:SetScript("OnUpdate", function(self, dt) Equip.Anim(self, dt) end)
    f:SetScript("OnDragStart", function(self)
      if DB and DB.equipDiffLock == false then self:StartMoving() end
    end)
    f:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      local cx = self:GetCenter()
      local pcx = UIParent:GetCenter()
      local x, y = Equip.ClampPos((cx or pcx) - pcx, (self:GetTop() or UIParent:GetHeight()) - UIParent:GetHeight())
      DB.equipDiffPos = { x = x, y = y }
      Equip.Place()
    end)
    f:Hide()
    Equip.frame = f
    Equip.Place()
    return f
  end
  function Equip.ApplyLock()
    local f = Equip.frame
    if f then f:EnableMouse(true) end -- links need the mouse; dragging is gated on the lock
  end
  -- fade in and count the percent up from 0 over Equip.ANIM seconds (#210); a sample toast has no percent
  function Equip.DeltaText(f, p)
    f.delta:SetText("|c" .. pctColor(f.pct) .. pctText(p) .. (f.pct >= 0.1 and " upgrade" or "") .. "|r")
  end
  function Equip.Anim(f, dt)
    if not f.animT then return end
    f.animT = f.animT + (dt or 0)
    local k = math.min(1, f.animT / Equip.ANIM)
    if f.animFade then f:SetAlpha(k) end
    if f.pct then Equip.DeltaText(f, f.pct * k) end
    if k >= 1 then f.animT = nil end
  end
  function Equip.HideToast()
    Equip.toastGen = (Equip.toastGen or 0) + 1
    if Equip.frame then Equip.frame.animT = nil; Equip.frame:Hide() end
  end
  local function nameOf(link)
    return link or "(empty)"
  end
  -- what an unlocked toast shows before any swap: two equipped items, else a plain hint
  function Equip.Sample()
    local got = {}
    for _, l in pairs(Equip.Read()) do if l then got[#got + 1] = l end end
    table.sort(got)
    if #got >= 2 then return { sample = true, newLink = got[1], oldLink = got[2] } end
    return { sample = true }
  end
  function Equip.ShowToast(rec)
    if not DB or DB.equipDiff == false or not rec then return end
    if not rec.sample and not (rec.entries and rec.entries[1]) then return end
    local f = Equip.Frame()
    f.pct = nil
    if rec.sample then
      f.title:SetText(rec.newLink or ""); f.repl:SetText(rec.newLink and "replaces" or ""); f.old:SetText(rec.oldLink or "")
      f.delta:SetText("|cff9d9d9dDrag to move|r")
      f.stats:SetText(""); f.alt:SetText("")
      f:SetHeight(rec.newLink and 90 or 50)
    else
    local e = rec.entries[1]
    f.title:SetText(nameOf(e.newLink))
    f.repl:SetText("replaces")
    f.old:SetText(nameOf(e.oldLink) .. (#rec.entries > 1 and string.format(" (+%d more)", #rec.entries - 1) or ""))
    f.pct = rec.pct
    Equip.DeltaText(f, rec.pct)
    local sl = {}
    for _, l in ipairs(Equip.StatLines(e, 5)) do sl[#sl + 1] = l end
    f.stats:SetText(table.concat(sl, "\n"))
    local al = {}
    for _, a in ipairs(rec.alt or {}) do
      local pr = PROFILES[a.profKey]
      al[#al + 1] = ((pr and pr.name) or a.profKey) .. ": |c" .. pctColor(a.pct) .. pctText(a.pct) .. "|r"
    end
    f.alt:SetText(table.concat(al, "\n"))
    f:SetHeight(92 + 14 * #sl + 14 * #al)
    end
    Equip.ApplyLock()
    Equip.Place()
    if UIFrameFadeRemoveFrame then pcall(UIFrameFadeRemoveFrame, f) end -- cancel a running fade-out
    f.animT, f.animFade = 0, true
    f:SetAlpha(0)
    if f.pct then Equip.DeltaText(f, 0) end
    f:Show()
    -- a new toast replaces the old one: bump the generation so the old timer is a no-op
    Equip.toastGen = (Equip.toastGen or 0) + 1
    local gen = Equip.toastGen
    local function done()
      if gen ~= Equip.toastGen or DB.equipDiffLock == false then return end
      f.animT = nil -- a short duration must not leave the fade-in fighting the fade-out
      if UIFrameFadeOut then
        UIFrameFadeOut(f, 0.5, 1, 0)
        if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if gen == Equip.toastGen then f:Hide() end end) else f:Hide() end
      else f:Hide() end
    end
    local dur = tonumber(DB.equipDiffDur) or 8
    if C_Timer and C_Timer.After then C_Timer.After(dur, done) else done() end
  end
  Equip.onDiff = Equip.ShowToast
end

------------------------------------------------------------------------
-- Upgrade emote (#135): a public /e when you loot (or take from the mailbox, #156), or equip for the first time, an item
-- that beats the equipped one by at least DB.upgradeEmoteMin %. The pct is the tooltip's
-- (CompareItem for loot, the equip diff's entry for an equip, both on the active profile).
-- WoW Forever blocks SendChatMessage "EMOTE" outside a hardware event (#162: "Interface
-- action failed because of an AddOn"), so the emote is held (one, newest wins, Equip.emoteHold
-- seconds) and sent from the player's next key press (a keyboard frame that propagates every
-- key) or world click (WorldFrame OnMouseDown). Never in combat: capture goes off on
-- PLAYER_REGEN_DISABLED and nothing is sent until combat ends. At most one per
-- Equip.emoteEvery seconds (wall clock, so /reload can't reset it), counted from the send.
-- Held on Equip: no new top-level local.
------------------------------------------------------------------------
do
  Equip.emoteEvery = 600
  Equip.emoteHold = 60
  -- only: "loot" or "equip" restricts a template to that trigger
  Equip.EMOTES = {
    { only = "loot",  text = "just looted {item} \226\128\148 GearMeter says it's a {pct} upgrade!" },
    { only = "equip", text = "equips {item}: a {pct} upgrade for {spec}, per GearMeter." },
    { text = "found a {pct} upgrade: {item}, scored by GearMeter." },
    { text = "does a little dance: {item} is a {pct} upgrade (GearMeter)." },
    { text = "upgrades again! {item}, a {pct} upgrade by GearMeter's math." },
    { text = "checks the numbers: {item} is a {pct} upgrade. Thanks, GearMeter." },
  }

  -- "+2.3%" under 10, "+12%" from 10 up
  function Equip.EmotePct(p)
    if p < 9.95 then return string.format("+%.1f%%", p) end
    return string.format("+%d%%", math.floor(p + 0.5))
  end

  -- pick: a template index (tests); nil picks at random among those that fit `kind`.
  -- Returns nil when `pick` doesn't fit `kind`.
  function Equip.EmoteText(kind, link, pct, spec, pick)
    local fit = {}
    for i, t in ipairs(Equip.EMOTES) do
      if not t.only or t.only == kind then fit[#fit + 1] = i end
    end
    local i = pick
    if i then
      local t = Equip.EMOTES[i]
      if not t or (t.only and t.only ~= kind) then return nil end
    else
      i = fit[math.random(#fit)]
    end
    local v = { item = link or "", pct = Equip.EmotePct(pct), spec = spec or "my spec" }
    return (Equip.EMOTES[i].text:gsub("{(%a+)}", function(k) return v[k] end))
  end

  local function clock() return (time and time()) or (GetTime and GetTime()) or 0 end

  -- force (/gm emote test): ignores the off switch, threshold, throttle and combat
  function Equip.Emote(kind, link, pct, force)
    if not DB or not link or type(pct) ~= "number" then return end
    if not force then
      if DB.enabled == false or DB.upgradeEmote == false then return end
      if pct < (tonumber(DB.upgradeEmoteMin) or 1) then return end
      if InCombatLockdown and InCombatLockdown() then return end
      local last = tonumber(DB.upgradeEmoteLast)
      local now = clock()
      if last and now >= last and now - last < Equip.emoteEvery then return end
    end
    local _, prof = ActiveProfile()
    local text = Equip.EmoteText(kind, link, pct, prof and prof.name)
    -- /gm emote test runs from a typed command, itself a hardware event: send now
    if force then Equip.emotePending = nil; Equip.EmoteArm(); return Equip.EmoteSend(link, text) end
    Equip.emotePending = { link = link, text = text, at = clock() }
    Equip.emoteGen = (Equip.emoteGen or 0) + 1
    local gen = Equip.emoteGen
    Equip.EmoteArm()
    if C_Timer and C_Timer.After then
      C_Timer.After(Equip.emoteHold, function()
        if gen ~= Equip.emoteGen then return end
        Equip.emotePending = nil
        SafeCall("emote", Equip.EmoteArm)
      end)
    end
    return text, true
  end

  -- the send itself; only here do the throttle start and the item count as seen
  function Equip.EmoteSend(link, text)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send or not text then return end
    if not pcall(send, text, "EMOTE") then return end
    DB.upgradeEmoteLast = clock()
    -- the drop already had its emote: putting it on later is not news
    local id = link and tonumber(link:match("item:(%d+)"))
    if id then Equip.Seen()[id] = true end
    return text
  end

  -- from a key press or world click (hardware events): send the pending emote, if still due
  function Equip.EmoteFlush()
    local p = Equip.emotePending
    if not p or not DB then return end
    if InCombatLockdown and InCombatLockdown() then return end
    Equip.emotePending = nil
    Equip.EmoteArm()
    if clock() - p.at > Equip.emoteHold then return end
    if DB.enabled == false or DB.upgradeEmote == false then return end
    return Equip.EmoteSend(p.link, p.text)
  end

  -- keyboard capture on only while an emote is pending and out of combat. The frame propagates
  -- every key, so movement and bindings still reach the game. A client without
  -- SetPropagateKeyboardInput gets no keyboard frame (it would swallow keys): click only.
  function Equip.EmoteArm()
    local want = Equip.emotePending ~= nil
    if want and not Equip.emoteMouse and WorldFrame and WorldFrame.HookScript then
      Equip.emoteMouse = true
      WorldFrame:HookScript("OnMouseDown", function() SafeCall("emote", Equip.EmoteFlush) end)
    end
    local f = Equip.emoteKeys
    if f == nil and want and CreateFrame and not (InCombatLockdown and InCombatLockdown()) then
      f = CreateFrame("Frame")
      if f and f.SetPropagateKeyboardInput and f.EnableKeyboard then
        f:EnableKeyboard(false)
        f:SetPropagateKeyboardInput(true)
        f:SetScript("OnKeyDown", function() SafeCall("emote", Equip.EmoteFlush) end)
      else f = false end
      Equip.emoteKeys = f
      Equip.emoteKeysOn = false
    end
    if not f then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if Equip.emoteKeysOn ~= want then
      f:EnableKeyboard(want)
      Equip.emoteKeysOn = want
    end
  end

  -- PLAYER_REGEN_DISABLED fires before the lockdown: drop capture while we still may
  function Equip.EmoteCombat(entering)
    local f = Equip.emoteKeys
    if entering then
      if f and Equip.emoteKeysOn then pcall(f.EnableKeyboard, f, false); Equip.emoteKeysOn = false end
    else
      Equip.EmoteArm()
    end
  end

  -- Lua patterns for your own loot line, from the client's localized format strings
  -- ("You receive loot: %s." / "...: %sx%d."); the multiple form is tried first
  function Equip.LootPats()
    if Equip.lootPats then return Equip.lootPats end
    local pats = {}
    for _, g in ipairs({ LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_SELF }) do
      if type(g) == "string" and g ~= "" then
        local p = g:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")
        p = p:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
        p = p:gsub("\001", "(.+)"):gsub("\002", "%%d+")
        pats[#pats + 1] = "^" .. p .. "$"
      end
    end
    Equip.lootPats = pats
    return pats
  end

  function Equip.LootLink(msg)
    if type(msg) ~= "string" then return nil end
    for _, p in ipairs(Equip.LootPats()) do
      local s = msg:match(p)
      if s then return s:match("|c%x+|H[i]tem:.-|h|r") or (s:find("item:", 1, true) and s) or nil end
    end
  end

  -- shared by loot lines and mail: score `link` against what's worn and emote an upgrade.
  -- retried: an item the client hasn't loaded yet gets one second try
  function Equip.EmoteItem(link, retried)
    if not DB or DB.upgradeEmote == false or not link then return end
    local r, why = CompareItem(link)
    if not r then
      -- an uncached item fails CheckItem's GetItemInfo first and comes back "silent"
      local okI, info = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, link)
      if (why == "notloaded" or not okI or not info) and not retried and C_Timer and C_Timer.After then
        C_Timer.After(1, function() SafeCall("emote", Equip.EmoteItem, link, true) end)
      end
      return
    end
    if r.tooLow or r.wearNote or not r.pct then return end
    return Equip.Emote("loot", link, r.pct)
  end

  function Equip.EmoteLoot(msg)
    if not DB or DB.upgradeEmote == false then return end
    return Equip.EmoteItem(Equip.LootLink(msg))
  end

  -- Mail (#156): taking an attachment fires no loot line. Capture the link before the item
  -- leaves the mail, then score it once it is in the bags. A bag count that did not rise
  -- (declined COD, full bags) means it was never taken.
  local function itemCount(link)
    return GetItemCount and GetItemCount(link) or nil
  end
  function Equip.MailTake(index, attach, all)
    if not DB or DB.upgradeEmote == false or not GetInboxItemLink or not (C_Timer and C_Timer.After) then return end
    Equip.mailPending = Equip.mailPending or {}
    local first, last = attach or 1, attach or 1
    if all then first, last = 1, 12 end
    for a = first, last do
      local link = GetInboxItemLink(index, a)
      if link and link:find("item:", 1, true) then
        local id = tonumber(link:match("item:(%d+)"))
        if id and not Equip.mailPending[id] then
          Equip.mailPending[id] = true
          local before = itemCount(link)
          -- the server may take a few seconds to deliver: look up to 3 times, 1.5 s apart
          local tries = 0
          local function look()
            tries = tries + 1
            local now = itemCount(link)
            if before and now and now <= before then
              if tries < 3 then C_Timer.After(1.5, look) else Equip.mailPending[id] = nil end
              return
            end
            Equip.mailPending[id] = nil
            SafeCall("emote", Equip.EmoteItem, link)
          end
          C_Timer.After(1.5, look)
        end
      end
    end
  end
  if hooksecurefunc then
    if TakeInboxItem then
      hooksecurefunc("TakeInboxItem", function(i, a) SafeCall("emote", Equip.MailTake, i, a) end)
    end
    if AutoLootMailItem then
      hooksecurefunc("AutoLootMailItem", function(i) SafeCall("emote", Equip.MailTake, i, nil, true) end)
    end
  end

  local function idOf(link) return link and tonumber(link:match("item:(%d+)")) end
  -- per character: an alt's first equip of an item ID the main wore still counts
  function Equip.Seen()
    DB.emoteSeen = DB.emoteSeen or {}
    local k = CharKey()
    DB.emoteSeen[k] = type(DB.emoteSeen[k]) == "table" and DB.emoteSeen[k] or {}
    return DB.emoteSeen[k]
  end

  -- every piece in an equip diff gets marked seen; the best not-seen-before upgrade emotes
  function Equip.EmoteEquip(rec)
    if not DB or not rec or not rec.entries then return end
    local seen = Equip.Seen()
    local best
    for _, e in ipairs(rec.entries) do
      for _, l in ipairs({ e.newLink or false, e.newLink2 or false }) do
        local id = l and idOf(l)
        if id then
          if not seen[id] and l == e.newLink and not e.enchantOnly and (not best or e.pct > best.pct) then best = e end
          seen[id] = true
        end
      end
    end
    if best then return Equip.Emote("equip", best.newLink, best.pct) end
  end

  -- gear worn at login is not a first equip
  function Equip.SeedSeen()
    if not DB then return end
    local seen = Equip.Seen()
    for _, s in ipairs(SLOT_IDS) do
      local id = idOf(GetInventoryItemLink("player", s))
      if id then seen[id] = true end
    end
  end

  -- /gm emote test: a real equipped item, a sample number
  function Equip.EmoteTest()
    local links = {}
    for _, s in ipairs(SLOT_IDS) do
      local l = GetInventoryItemLink("player", s)
      if l then links[#links + 1] = l end
    end
    if #links == 0 then return nil end
    return Equip.Emote("equip", links[math.random(#links)], 4.2, true)
  end
end

------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
for _, e in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_ENTERING_WORLD" }) do
  pcall(ev.RegisterEvent, ev, e)
end
pcall(ev.RegisterEvent, ev, "PLAYER_EQUIPMENT_CHANGED")
-- a set in the bank arrives late; when its items load, re-score with them
pcall(ev.RegisterEvent, ev, "GET_ITEM_INFO_RECEIVED")
-- the client cannot read the bank once it closes, so take a copy while it is open
pcall(ev.RegisterEvent, ev, "BANKFRAME_OPENED")
pcall(ev.RegisterEvent, ev, "PLAYERBANKSLOTS_CHANGED")
pcall(ev.RegisterEvent, ev, "EQUIPMENT_SETS_CHANGED")
pcall(ev.RegisterEvent, ev, "PLAYER_LOGIN")
pcall(ev.RegisterEvent, ev, "CHAT_MSG_LOOT")
-- a pending upgrade emote drops keyboard capture for combat (#162)
pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_DISABLED")
pcall(ev.RegisterEvent, ev, "PLAYER_REGEN_ENABLED")
-- a Feral druid's Bear / Cat Form picks the bear or cat profile
pcall(ev.RegisterEvent, ev, "UPDATE_SHAPESHIFT_FORM")
-- buffs, rating changes and the end of a fight move the Character tab's numbers too
do
  local lf = CreateFrame("Frame")
  for _, e in ipairs({ "UNIT_AURA", "UNIT_STATS", "UNIT_ATTACK_POWER", "UNIT_RANGED_ATTACK_POWER", "COMBAT_RATING_UPDATE", "PLAYER_DAMAGE_DONE_MODS", "PLAYER_REGEN_ENABLED" }) do pcall(lf.RegisterEvent, lf, e) end
  lf:SetScript("OnEvent", function(_, event, unit)
    if event:sub(1, 5) == "UNIT_" and unit ~= "player" then return end
    Doll.LiveSoon()
  end)
end
ev:SetScript("OnEvent", function(self, event, name)
  if event == "PLAYER_LOGIN" then
    if not HookBaganator() then SafeCall("bags", HookDefaultBags) end
    SafeCall("character pane", Doll.Hook)
    SafeCall("minimap button", CreateMinimapButton)
    SafeCall("combat meter", Cal.Hook)
    -- the one-spell on-screen readout was removed in 0.27.0; drop what it saved
    DB.track, DB.trackBy, DB.trackLegacy, DB.trackX, DB.trackY = nil, nil, nil, nil, nil
    -- Unlock is a move-it-now mode: no toast is up after a /reload, so start locked (#163)
    DB.equipDiffLock = true
    local function check()
      SafeCall("talent check", function()
        talentCache = nil
        CheckTalents()
        -- changes the math adjusted for on its own are silent; only warn about the ones it couldn't
        local parts = {}
        for _, r in ipairs(ChangedTalents()) do
          if not talentFactor[r.name] then
            parts[#parts + 1] = string.format("%s is now %s (expected %s)", r.name, TalentValue(r.name, r.live), TalentValue(r.name, r.expected))
          end
        end
        if #parts > 0 then
          DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. " |cffff8040Talent changes detected:|r " .. table.concat(parts, "; ")
            .. ". |cffff8040GearMeter " .. ADDON_VERSION .. " needs an update|r; the math can't adjust for these, so some numbers may be off.")
        end
        local was, now = BuildNote()
        if was then
          DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. " |cffff8040The game updated|r (build " .. was .. " -> " .. now
            .. "). GearMeter " .. ADDON_VERSION .. " was researched against the older one, so the profile"
            .. " baselines may be behind. Your own combat measurements are kept and still override them."
            .. " ")
        end
        InvalidateUpgrades()
      end)
    end
    if C_Timer and C_Timer.After then C_Timer.After(5, check) else check() end
    return
  end
  if event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    SafeCall("bank", Pair.RememberBank)
    InvalidateUpgrades()
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" then
    -- fires constantly (vendors, the auction house, other players' gear). Only an item
    -- one of your sets was waiting on is worth dropping the caches for.
    if Sets.Awaited(name) then InvalidateUpgrades() end
    return
  end
  if event == "CHAT_MSG_LOOT" then SafeCall("emote", Equip.EmoteLoot, name); return end
  if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
    SafeCall("emote", Equip.EmoteCombat, event == "PLAYER_REGEN_DISABLED"); return
  end
  if event == "UPDATE_SHAPESHIFT_FORM" then
    -- re-score only when the form flips the profile (druids shift all the time)
    local ck = CharKey()
    local was = DB.bearForm and DB.bearForm[ck]
    SafeCall("form", ActiveProfile)
    if (DB.bearForm and DB.bearForm[ck]) ~= was then InvalidateUpgrades() end
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    SafeCall("equip diff", Equip.Snapshot, true)
    SafeCall("emote", Equip.SeedSeen)
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then SafeCall("equip diff", Equip.Changed, name) end
  if event ~= "ADDON_LOADED" then talentCache = nil; InvalidateUpgrades(); Doll.LiveSoon(); return end
  if name == ADDON then
    InitDB()
    HookTooltips()
    self:UnregisterEvent("ADDON_LOADED")
    talentCache = nil
  end
end)
