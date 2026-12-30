-- GearMeter: gear comparison on item tooltips for WoW Forever.
-- Every stat is converted into a "score" for your current character (level,
-- talents, gear, hit). Higher score = better item; the % is the estimated
-- change. A profile per spec holds the formulas; your live character fills
-- them in.

local ADDON, ns = ...
local PREFIX = "|cffe6c36aGearMeter|r"

------------------------------------------------------------------------
-- Settings
------------------------------------------------------------------------
local DB
local InitDB
do -- scoped: only InitDB reads these (main chunk's 200-local cap, see docs/engineering.md)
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
    -- the "record combat measurements" setting was removed in 0.30.0 (measuring is the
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
do -- scoped: only ParseItem reads these (main chunk's 200-local cap, see docs/engineering.md)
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

  -- reads one stat line into st; returns how many stats it kept
  local function ReadStat(t, st)
    local kept = 0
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
      -- "hit with ranged weapons" (Sash of the Grand Hunt) does nothing for anyone but
      -- a Hunter; keeping nothing lists the line as not counted
      local rangedOnly = bare:match("with [Rr]anged [WwAa]") and not bare:match("[Mm]elee")
        and select(2, UnitClass("player")) ~= "HUNTER"
      if rangedOnly then
        -- not scored
      elseif bSign and PRIMARY[bName] then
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
    end
    return kept
  end

  -- what a set bonus adds, in the same stat keys as an item; nil if it is a proc,
  -- situational, or anything else the score can't read
  local function SetStats(text)
    if text:match("[Cc]hance on") or text:match(" a chance ") or text:match("for %d+ sec") or text:match("^When ") then return nil end
    -- a bonus to one spell ("crit chance of your Lightning Shield") is not a character stat
    if text:match("^Your ") or text:match(" of your %u") then return nil end
    local out = {}
    ReadStat(text, out)
    out._cond = nil
    return next(out) and out or nil
  end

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
    local st, raw, unscored = {}, {}, {}
    for _, t in ipairs(texts) do
      if t and t ~= "" then
        -- thousands separators: "1,200 Armor" is 1200 (digit groups only, so "5, 10" is left alone)
        local prev
        repeat prev = t; t = t:gsub("(%d),(%d%d%d)", "%1%2") until t == prev
        if t:match("^Unique") then st._unique = true end
        local setName, have = t:match("^(.-) %((%d+)/%d+%)$")
        if setName then st._set = { name = setName, have = tonumber(have), lines = {} } end
        raw[#raw + 1] = t
        local dps = t:match("%(([%d%.]+) damage per second%)")
        local req = t:match("^Requires Level (%d+)")
        local classes = t:match("^Classes: (.+)$")
        if req then
          st._req = tonumber(req)
        elseif classes then
          st._classes = classes -- "Paladin, Priest": CompareItem won't score it for anyone else (#183)
        elseif dps then
          st.wdps = tonumber(dps)
        elseif t:match("^%(%d") or t:match("Set:") or t:match("^Use:") then
          -- set bonuses and on-use effects are ignored (before the proc check: a set
          -- bonus that says "Chance on hit" is not the item's own effect)
          if t:match("^Use:") then unscored[#unscored + 1] = t end
          local n, text = t:match("^%((%d+)%) Set: (.+)$")
          if not text then text = t:match("^Set: (.+)$") end
          if text and st._set then
            n = tonumber(n)
            st._set.lines[#st._set.lines + 1] = { n = n, text = text, stats = SetStats(text) }
            -- a bonus you already have loses its "(2)" in the tooltip: remember the number
            if n and DB then
              DB.setAt = DB.setAt or {}
              DB.setAt[st._set.name] = DB.setAt[st._set.name] or {}
              DB.setAt[st._set.name][text] = n
            end
          end
        elseif t:match("[Cc]hance on hit") or t:match("[Cc]hance on [%a ]*strike") or t:match("^Equip: When ") then
          st._proc = true -- chance-on-hit effects are not counted
          unscored[#unscored + 1] = t
        else
          if ReadStat(t, st) == 0 and t:match("^Equip:") then unscored[#unscored + 1] = t end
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
  -- talents renamed on 25 Nov 2026: profiles keep the old name, the client reports the new one
  return talentCache[name]
    or talentCache[({ ["Improved Wrath"] = "Starlight Wrath", ["Improved Moonfire"] = "Moon and Stars" })[name] or name] or 0
end

local ADDON_VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version"))
  or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "?"
local talentFactor = {}   -- name -> live / expected (only when the change is certain)
local talentCheck = {}    -- list of { name, status = "ok"|"changed"|"unverified", live, expected }
local CheckTalents
do -- scoped: only CheckTalents reads these (main chunk's 200-local cap, see docs/engineering.md)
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
do -- scoped: only TreePoints reads these (main chunk's 200-local cap, see docs/engineering.md)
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
      { "Improved Wrath","Starlight Wrath","Genesis","Moonglow","Improved Moonfire","Moon and Stars","Nature's Majesty","Nature's Reach","Improved Entangling Roots","Nature's Splendor","Insect Swarm","Vengeance","Improved Starfire","Overgrowth","Nature's Grace","Eclipse","Moonfury","Dreamstate","Moonkin Form" },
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

local function ArmorDR(armor, attackerLevel)
  if C_PaperDollInfo and C_PaperDollInfo.GetArmorEffectiveness then
    local ok, v = pcall(C_PaperDollInfo.GetArmorEffectiveness, armor, attackerLevel)
    if ok and type(v) == "number" then return v end
  end
  local K = (attackerLevel < 60) and (400 + 85 * attackerLevel) or (-22167.5 + 467.5 * attackerLevel)
  return math.min(armor / (armor + K), 0.75)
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
    -- spell share of damage. Dec 2026: each Maelstrom stack adds 3% a rank to Lightning Bolt, so
    -- the Maelstrom part (3% a rank) is x(1 + 15% a rank), assuming bolts go out at 5 stacks
    local bolt = PROFILES.enhancement.mwBolt * mw * 5      -- extra damage of a 5-stack bolt
    local lb = 0.03 * mw * bolt
    local s = (0.2 + 0.03 * mw + lb) / (1 + lb)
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
    spAP = 0.6 + 0.15 * mw * (1 + bolt)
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
        if ok and not (issecretvalue and issecretvalue(v)) and type(v) == "number" and v > 0 then speed = v end
      end
      local ssHit = speed * ((c.wdps or 0) + (c.ap or 0) / 14)
      -- A reset only pays while Stormstrike is still on its 8 sec cooldown, so extra
      -- Stormstrikes per sec saturate: R / (1 + 8R), and the value of one more % of
      -- dodge is that curve's slope, 1 / (1 + 8R)^2. Linear pricing put one % of dodge
      -- at ~120 (crit is ~16) once enough mobs were swinging at you.
      local swingRate = meas.perFight / c.cal.fightLen
      local chance = math.min(1, 0.5 * iss) * 0.8
      local R = swingRate * ((meas.avoidPct or 0) / 100) * chance
      local perPct = swingRate * 0.01 * chance * ssHit * 14 / ((1 + 8 * R) ^ 2)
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

-- The spec profiles live in Profiles/<key>.lua, which GearMeter.toc loads after this file.
-- They reach PROFILES and the helpers above through the addon namespace. DB is assigned at
-- ADDON_LOADED, after they load, so they get a read-through view of it.
ns.PROFILES = PROFILES
ns.ARMOR_W = ARMOR_W
ns.CRIT_PER = CRIT_PER
ns.CalHook = CalHook
ns.CritMul = CritMul
ns.EnhWeights = EnhWeights
ns.KnowsSpell = KnowsSpell
ns.MeleeCaps = MeleeCaps
ns.Mix = Mix
ns.RangedCaps = RangedCaps
ns.SpellCaps = SpellCaps
ns.SpellHitMul = SpellHitMul
ns.Uptime = Uptime
ns.casterBase = casterBase
ns.meleeBase = meleeBase
ns.ratingPer = ratingPer
ns.ArmorDR = ArmorDR
ns.DB = setmetatable({}, { __index = function(_, k) return DB[k] end })

setmetatable(PROFILES, { __newindex = function(t, k, p) p.key = k; rawset(t, k, p) end })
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
do -- scoped: only ActiveProfile reads these (main chunk's 200-local cap, see docs/engineering.md)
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
        if not link then
          local okI, _, l = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, id)
          if okI then link = l end
        end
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

  -- the piece count a bonus line needs, or nil if no tooltip has said yet
  local function Threshold(set, line)
    if line.n then return line.n end
    local known = DB.setAt and DB.setAt[set.name]
    if known and known[line.text] then return known[line.text] end
    -- active lines carry no number; when there is one for every count from 2 to what
    -- you wear, they can only be 2, 3, 4... in the order listed
    local bare, mine = 0, nil
    for _, l in ipairs(set.lines) do
      if not l.n then bare = bare + 1; if l == line then mine = bare end end
    end
    if bare == set.have - 1 then return mine + 1 end
  end

  -- pieces of each set in a layout ({[slot] = link}); two copies of one item count once
  local function Count(layout)
    local n, sets, seen = {}, {}, {}
    for slot = 1, 19 do
      local link = layout[slot]
      local st = link and ParseItem(link)
      local set = st and st._set
      local id = set and (link:match("item:(%d+)") or link)
      if set and not seen[id] then
        seen[id] = true
        n[set.name] = (n[set.name] or 0) + 1
        sets[set.name] = set
      end
    end
    return n, sets
  end

  -- the context's gear with some slots changed (false = emptied)
  function Sets.Layout(gear, changes)
    local t = {}
    for slot = 1, 19 do
      local link = changes[slot]
      if link == nil then link = Sets.Link(slot, gear) end
      t[slot] = link or nil
    end
    return t
  end

  -- stats gained and lost, and a note per bonus that switches on or off
  function Sets.Delta(before, after)
    local gain, loss, notes = {}, {}, {}
    local nb, sb = Count(before)
    local na, sa = Count(after)
    local names = {}
    for name in pairs(sb) do names[#names + 1] = name end
    for name in pairs(sa) do if not sb[name] then names[#names + 1] = name end end
    table.sort(names)
    for _, name in ipairs(names) do
      local set = sb[name] or sa[name]
      local b, a = nb[name] or 0, na[name] or 0
      for _, line in ipairs(set.lines) do
        local need = Threshold(set, line)
        if need then
          if (b >= need) ~= (a >= need) then
            local to = a >= need and gain or loss
            for k, v in pairs(line.stats or {}) do
              if type(v) == "number" then to[k] = (to[k] or 0) + v end
            end
            notes[#notes + 1] = { gain = a >= need, name = name, n = need, text = line.text, counted = line.stats ~= nil }
          end
        elseif a ~= b then
          notes[#notes + 1] = { unknown = true, name = name, text = line.text }
        end
      end
    end
    return gain, loss, notes
  end

  -- an item's stats with a set bonus's added, leaving the parsed (cached) table alone
  function Sets.Plus(st, add)
    if not next(add) then return st end
    local t = {}
    for k, v in pairs(st) do t[k] = v end
    for k, v in pairs(add) do t[k] = (t[k] or 0) + v end
    return t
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
    c.gearSame = true   -- wearing the set: nothing to warn about
    for _, sl in ipairs(SLOT_IDS) do
      local a2 = Sets.Link(sl, gear)
      local b2 = GetInventoryItemLink("player", sl)
      if a2 ~= b2 then
        c.gearSame = false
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
do -- scoped: only Weights reads these (main chunk's 200-local cap, see docs/engineering.md)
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
-- tonumber() that refuses inf/nan (some clients parse them), so they never get saved
local function FiniteNum(v)
  local n = tonumber(v)
  if n == nil or n ~= n or n == math.huge or n == -math.huge then return nil end
  return n
end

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
    -- Enhancement prices Agility's dodge too once Improved Stormstrike has measured swings
    if prof.class == "SHAMAN" and c.t and c.t("Improved Stormstrike") > 0 and c.t("Stormstrike") > 0
       and c.cal and c.cal.avoid and (c.cal.avoid.swings or 0) >= 50 then
      parts[#parts + 1] = string.format("%+.2f%% dodge", n / 20)
    end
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
  elseif k == "heal" then return string.format("%+d healing", n)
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
  elseif k == "heal" then return string.format("%+d healing", n)
  elseif k == "ohdps" then return string.format("%+.1f off-hand DPS", n)
  elseif k == "rangeddps" then return string.format("%+.1f ranged weapon DPS", n)
  elseif k == "wanddps" then return string.format("%+.1f wand DPS", n)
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
    -- A shield tank profile describes you with a shield on: a two-hander or held off-hand
    -- takes it off and leaves the profile, so scoring one here prices a layout this
    -- profile isn't for (a 2H read as a threat upgrade for Enhancement Tank).
    if kind == "2h" then return nil, "two-handers aren't scored for shield tanks" end
    if equipLoc == "INVTYPE_SHIELD" then return { 17 } end
    if kind == "oh" then return nil, "only shields are scored for the off hand" end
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
do -- scoped: only IconOf reads these (main chunk's 200-local cap, see docs/engineering.md)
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
    -- each frame reports in its own scale: bring all into the panel's
    local k = (f.GetEffectiveScale and f:GetEffectiveScale() or 1) / (bd.GetEffectiveScale and bd:GetEffectiveScale() or 1)
    return l * k, b * k, r and r * k, t and t * k
  end
  local left, bottom, right, top, minLeft
  local l, b, r, t = geo(bdOwner)
  if not l then return end   -- no geometry: keep the fallback anchor under the owner
  left, bottom, right, top = l, b, r, t
  minLeft = l
  local ownLeft, ownRight = left, right
  for _, n in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2", "ShoppingTooltip3" }) do
    l, b, r, t = geo(_G[n])
    if l then
      minLeft = math.min(minLeft, l)
      if r then right = math.max(right or r, r) end
      if t then top = math.max(top or t, t) end
      -- only a comparison tooltip in the panel's own column pushes it further down;
      -- a tall one off to the side left a gap under the item
      if not r or (l < ownRight - 1 and r > ownLeft + 1) then bottom = math.min(bottom, b) end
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
    else
      if bdOwner.GetWidth and bdOwner:GetWidth() ~= bd.gmWidth then bd.GMSync() end
      bd.GMPlace()   -- the game's comparison tooltips can show or move after the panel was built
    end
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

-- Shared validity check used by the tooltip.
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
  -- Unique-equipped: one copy anywhere is "equipped". Otherwise a bag copy is only "already
  -- equipped" when every slot it could go in holds it (a second ring/trinket/weapon is a real choice)
  local cs = ParseItem(link)
  local unique = cs and cs._unique
  local filled = 0
  for _, slot in ipairs(slots) do
    local wl = GetInventoryItemLink("player", slot)
    if wl and ItemStringNoEnchant(wl) == key then filled = filled + 1 end
  end
  -- hovering the equipped copy itself also lands here, so a bag copy only counts when the
  -- character holds more copies than the slots filled (item counts include worn ones)
  local counter = GetItemCount or (C_Item and C_Item.GetItemCount)
  local id = tonumber(tostring(link):match("item:(%d+)"))
  local bagCopy = false
  if counter and id then
    local ok, have = pcall(counter, id)
    bagCopy = ok and type(have) == "number" and have > filled
  end
  if filled > 0 and (unique or filled == #slots or not bagCopy) then return nil, nil, "this item is already equipped" end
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
  local descCand, setNotes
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
    local changes = { [slot] = link }
    if slot == 16 and WEAPON_KIND[equipLoc] == "2h" then changes[17] = false end
    local gain, loss, notes = Sets.Delta(Sets.Layout(gear, { [slot] = wornLink or false }), Sets.Layout(gear, changes))
    local newSt, oldSt = Sets.Plus(cand, gain), Sets.Plus(worn, loss)
    local vNew, pNew = ItemValue(newSt, oldSt, cs, w, prof, slot, hitCap, expCap)
    local vOld, pOld = ItemValue(oldSt, oldSt, cs, w, prof, slot, hitCap, expCap)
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
      best, bestParts, bestWornParts, bestWornLink, bestWorn, bestSlot, bestOnYou, bestC = d, pNew, pOld, wornLink, oldSt, slot, onYou, cs
      descCand, setNotes = newSt, notes
    end
  end
  -- Layout comparison. Taking a one-hander or an off-hand while a two-hander is in your
  -- hands costs you that two-hander and leaves the other hand to fill, which judging one
  -- slot at a time misses entirely: an off-hand scored against an empty slot 17 looks
  -- free. Price the whole layout instead, and find the partner the other hand needs.
  local pairInfo
  local kind = WEAPON_KIND[equipLoc]
  if kind and kind ~= "2h" and prof.weapons ~= "hunter" then
    local mhLink, ohLink = Sets.Link(16, gear), Sets.Link(17, gear)
    local mhSt = mhLink and ParseItem(mhLink)
    local twoHanded = mhSt and mhLink and WEAPON_KIND[select(9, ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(mhLink))] == "2h"
    if twoHanded then
      local want = (kind == "oh") and "mh" or "oh"
      local oldC = Pair.Stats(mhSt, ohLink and ParseItem(ohLink))
      -- one layout against the two-hander, set bonuses included
      local function price(newSt, mh, oh)
        local gain, loss, notes = Sets.Delta(Sets.Layout(gear, { [16] = mhLink, [17] = ohLink or false }),
          Sets.Layout(gear, { [16] = mh or false, [17] = oh or false }))
        local n, o = Sets.Plus(newSt, gain), Sets.Plus(oldC, loss)
        local vN, pN = ItemValue(n, o, c, w, prof, 16, hitCap, expCap)
        local vO, pO = ItemValue(o, o, c, w, prof, 16, hitCap, expCap)
        return { d = vN - vO, parts = pN, oldParts = pO, new = n, old = o, notes = notes }
      end
      local bestP, bestPLink, bestPWhere
      for _, e in ipairs(Pair.Pool(want, prof)) do
        local st = ParseItem(e.link)
        if st then
          local mh = (want == "mh") and st or cand
          local oh = (want == "mh") and cand or st
          local r = price(Pair.Stats(mh, oh), (want == "mh") and e.link or link, (want == "mh") and link or e.link)
          if not bestP or r.d > bestP.d then bestP, bestPLink, bestPWhere = r, e.link, e.where end
        end
      end
      -- The hovered item with the other hand left bare. This is a real layout but almost
      -- never the one anyone would choose: for an off-hand it means walking around with
      -- no weapon. It is the fallback only when nothing can partner the item.
      local aloneNew = Pair.Stats((kind == "oh") and nil or cand, (kind == "oh") and cand or nil)
      local alone = price(aloneNew, (kind ~= "oh") and link or nil, (kind == "oh") and link or nil)
      local function take(r)
        best, bestParts, bestWornParts, descCand, bestWorn, setNotes = r.d, r.parts, r.oldParts, r.new, r.old, r.notes
      end
      take(alone)
      bestWornLink, bestOnYou, bestC = mhLink, nil, c
      -- the breakdown lines describe the whole layout against the whole layout; comparing
      -- the hovered item alone would label a -8.4 weapon DPS change as -23.7
      -- Score the realistic layout, win or lose: quoting the bare-handed number when a
      -- partner is sitting in your bags overstates the loss. The partner is always named
      -- below, loudly when it wins and quietly when it does not, so the figure is never
      -- one that silently assumes a swap you were not told about.
      if bestP and bestP.d > best then
        take(bestP)
        pairInfo = { link = bestPLink, where = bestPWhere, want = want, replaces = mhLink, wins = bestP.d > 0 }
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
    descCand = descCand, onYou = bestOnYou, setNotes = setNotes,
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
        tt:AddLine("|T" .. "Interface\\AddOns\\GearMeter\\Media\\GearMeter-upgrade:16:16|t|cffca4835Upgrade|r")
      elseif info.tier == 2 then
        tt:AddLine("|T" .. "Interface\\AddOns\\GearMeter\\Media\\GearMeter-keep:16:16|t|cffc28d29Keep|r")
      elseif info.tier == 3 then
        tt:AddLine("|T" .. "Interface\\AddOns\\GearMeter\\Media\\GearMeter-keep-green:16:16|t|cff3cb145Keep|r")
      end
      if up then tt:AddLine(string.format("|cff7fe08aa bag item beats it: %+.1f%%|r", up.pct)) end
      -- why the slot percentages on the character pane do not add up to 100 (#268)
      tt:AddLine("Item percentages will not add up to 100: base stats, level and talents score too, and stats like crit and caps overlap.", 0.6, 0.6, 0.6, true)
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
  local worn   -- the swap against the worn item, when the headline is against the set's
  if bestWornLink then
    tt:AddLine("|cff999999vs " .. bestWornLink
      .. ((r.onYou and "|cff7a715f  what you have on|r")
        or (r.set and ("|cff7a715f  your " .. r.set.name .. " set|r")) or "") .. "|r")
    local onYou = GetInventoryItemLink("player", r.slot or 0)
    worn = nil
    if r.set and onYou and ItemStringNoEnchant(onYou) ~= ItemStringNoEnchant(bestWornLink) then
      -- the swap you would actually make, scored as the gear-swap toast scores it. Without the
      -- number the tooltip (against the set) and the toast (against what you wore) look like
      -- they disagree about the same two items.
      local p, notes
      if Sets.VsWorn then p, notes, worn = Sets.VsWorn(link, r.slot, prof) end
      if p then
        if math.abs(p) < 0.05 then p = 0 end
        tt:AddLine(string.format("|cff7a715f   vs %s|cff7a715f you have on now:|r %s%+.1f%%|r", onYou, color(p), p))
        for _, n in ipairs(notes or {}) do
          if not n.unknown then
            tt:AddLine(string.format("|cff7a715f      %s %s (%d) set bonus%s|r", n.gain and "gains" or "loses", n.name, n.n,
              n.counted and "" or " (not scored)"))
          end
        end
      else
        tt:AddLine("|cff7a715f   (you have " .. onYou .. "|cff7a715f on right now)|r")
      end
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
  for _, n in ipairs(r.setNotes or {}) do
    if n.unknown then
      tt:AddLine("|cff999999" .. n.name .. " bonus not counted (pieces needed unknown): " .. n.text .. "|r", nil, nil, nil, true)
    else
      tt:AddLine(string.format("%s%s %s (%d) set bonus%s:|r |cff999999%s|r", n.gain and "|cff6fd17a" or "|cffe3725f",
        n.gain and "gains" or "loses", n.name, n.n, n.counted and "" or ", not counted", n.text), nil, nil, nil, true)
    end
  end
  for _, e in ipairs(cand._cond or {}) do
    tt:AddLine("|cff999999+" .. e.amt .. " " .. (STAT_NAMES[e.key] or e.key) .. " " .. e.text .. " only, not counted|r")
  end
  if bestWorn then
    for _, e in ipairs(bestWorn._cond or {}) do
      tt:AddLine("|cff999999your current item's +" .. e.amt .. " " .. (STAT_NAMES[e.key] or e.key) .. " " .. e.text .. " only, not counted|r")
    end
  end

  -- the breakdown is of the swap you would make: against what you wear when that isn't the set's item
  local newParts, oldParts, newSt, oldSt = bestParts, bestWornParts, r.descCand or cand, bestWorn or {}
  if worn then newParts, oldParts, newSt, oldSt = worn.parts, worn.oldParts, worn.newSt, worn.oldSt end
  local keys, rows = {}, {}
  for k in pairs(newParts) do keys[k] = true end
  for k in pairs(oldParts) do keys[k] = true end
  for k in pairs(keys) do
    local d = (newParts[k] or 0) - (oldParts[k] or 0)
    if math.abs(d) >= 0.05 then rows[#rows + 1] = { k, d, Describe(k, newSt, oldSt, c, prof) } end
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
      { "Maelstrom Weapon", 5, "spell damage worth more (6-10 instant Lightning Bolts per minute, +3% damage per rank per stack; +1-9% spell hit)" },
      { "Stormstrike", 1, "weapon DPS worth +0.3 more (100% weapon damage every 8 sec)" },
      { "Elemental Weapons", 3, "Windfury Weapon +13/27/40%: the weapon DPS and crit Windfury adds are worth that much more" },
      { "Thundering Strikes", 5, "flat crit; doesn't change what stats are worth" },
    },
    notes = {
      "Damage = melee + spells. Melee base = Attack Power + 14 x weapon DPS; spells (shocks, Maelstrom Weapon Lightning Bolts, Lightning Shield, Flametongue) are 20% of your damage, about 42% with Maelstrom Weapon 5/5. The % shown on items is of the total.",
      "Checked against MythicSim's Enhancement weights at 60 (17/31/3). Per 1 Attack Power there: Strength 2.2, spell damage 1.37, Intellect 1.96, Agility 1.43, 1% crit 37, 1% haste 21.5, 1% expertise 40.6.",
      "Hit: up to the melee cap it helps swings and spells; at level 60, between 8% and 17% it still helps your spells (about a third of the value). Maelstrom Weapon's own spell hit (9% at 5/5) takes that much off the 17%.",
      "Caps: while leveling 5% hit and 5% expertise (mobs your level). At level 60 they are for raid bosses: 8% hit, 6.5% expertise from behind. Past the cap they score 0.",
      "Crit is valued with the crit you already have: the more crit, the less each extra 1% adds in %.",
      "Strength = 2 AP. Agility gives shamans no AP, only crit (20 Agility per 1%).",
      "Windfury Weapon, once learned, adds +1.0 to weapon DPS and 8% to crit value (it now stacks with Windfury Totem).",
      "Values reflect the Nov 10, 2026 hotfixes (Mental Dexterity 100%, Stormstrike and Maelstrom Weapon nerfed).",
      "Spell damage: 0.6 Attack Power per point, about 1.9 with Maelstrom Weapon 5/5. Nature and Fire each count half.",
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
      { "Bastion", 5, "+2% physical damage per rank with a shield; multiplies almost everything" },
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
      { "Enrage", 5, "30% chance of +2-10% physical damage after a hit, +5-25% after a crit taken: multiplies everything" },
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
      { "Mortal Strike", 1, "150% weapon damage + 160 every 6 sec: weapon damage and Attack Power both count" },
      { "Improved Slam", 2, "Slam every 10 sec that no longer holds your swing; without it Slam isn't used" },
      { "Bloodthrill", 2, "10% per rank: a main-hand swing on a target with your Rend allows Overpower" },
      { "Improved Overpower", 2, "+25% Overpower crit per rank" },
      { "Spearing Strike", 1, "75% weapon damage every 15 sec, and it gives 15 Rage" },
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
      "Rage comes from swings that land, not from how hard they hit: hit, expertise, crit and haste make Rage, Strength and weapon DPS don't. Rage goes to Rend, Overpower, Slam, Mortal Strike, Whirlwind, then Heroic Strike (Spearing Strike is free and gives Rage); short of it, the last ones drop. Intellect and mana score 0.",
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
      { "Illumination", 5, "crit Holy Light, Flash of Light and Holy Shock return 70% of their base cost: crit also saves mana" },
      { "Infusion of Light", 2, "Flash of Light and Holy Shock crits make the next Holy Light 1 sec faster" },
      { "Boundless Light", 2, "+30% crit on Holy Shock heals away from your Oath target, so crit adds less to Holy Shock" },
      { "Oath of Light", 1, "adds 600 to Holy Light, 350 to Flash of Light, 600 to Holy Shock on your tank at 60: a bigger base, so healing power adds a little less in %" },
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
      "Threat: white hits, Seal of Fury on each swing, Holy Strike, Holy Shield on each block, Consecration and Judgement. Righteous Fury multiplies all threat by 1.8 and Holy threat by another 1.9, so spell damage is your best threat stat, then crit and haste. Checked against SixtySim's threat weights (Nov 2026): expertise > spell damage > crit > haste > Agility > hit > Strength > Attack Power.",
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
      { "Soul Warding", 1, "Power Word: Shield 60% cheaper and sooner off cooldown" },
      { "Mental Agility", 3, "-10% mana on instants (shield, Renew)" },
      { "Improved Healing", 3, "-15% mana on Greater Heal, Heal and Penance" },
      { "Twin Disciplines", 5, "+5% to the shield, Renew and Penance; multiplies, so it barely changes what stats are worth" },
      { "Divine Fury", 5, "faster Greater Heal: it becomes a bigger share of your healing" },
      { "Inner Focus", 1, "one free spell every 3 min; not priced (it doesn't change what a point of a stat is worth)" },
      { "Power Infusion", 1, "+20% for 15 sec on the target and you; multiplies everything, not priced" },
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
      { "Improved Mind Flay", 2, "each Mind Flay tick deals more than the last (+27% a channel at 2/2)" },
      { "Improved Mind Blast", 5, "Mind Blast cooldown 0.5 sec shorter per rank: more Mind Blasts" },
      { "Improved Shadow Word: Pain", 2, "one more Shadow Word: Pain tick per rank" },
      { "Devouring Contagion", 2, "-25% Devouring Plague cost per rank" },
      { "Mental Agility", 3, "-10% mana on instants at 3/3 (Shadow Word: Pain, Devouring Plague, Shadow Word: Death)" },
      { "Mental Strength", 5, "+2% Intellect per rank: more mana and crit" },
      { "Darkness", 5, "+2% Shadow damage per rank; multiplies, so it barely changes what stats are worth" },
      { "Shadow Weaving", 3, "+3% Shadow damage per stack, 5 stacks; multiplies Shadow, not the wand or Starshards" },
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
      { "Tidal Focus", 5, "-2% mana per rank on heals (doubled by the Dec 16, 2026 tuning)" },
      { "Purification", 5, "Healing Wave and Chain Heal cast 0.1 sec faster per rank, and +2% healing per rank; multiplies the spell's own base, so it lowers what each point of healing power adds in %" },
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
      { "Thick Hide", 3, "1/2/3 base armor per level (read live), plus 2 armor per Defense point past 5 x your level at 3/3: Defense is worth a little armor too" },
      { "Natural Instinct", 2, "+10% crit damage bonus per rank, so crit is worth more" },
      { "Savage Fury", 2, "+5% Maul and Swipe damage per rank" },
      { "Feral Instinct", 3, "+10% Swipe damage per rank (dungeon packs)" },
      { "Primal Bite", 1, "a swing + 42 at x2.1 threat every 6 sec: a big share of your threat" },
      { "Lacerate", 1, "the filler: 20% weapon damage a stack at x1.5 threat, its bleed at x2.3" },
      { "Blood Frenzy", 2, "crits give Rage for more Mauls, so crit is worth a little more" },
      { "Predatory Strikes", 3, "flat Attack Power by level; doesn't change what stats are worth" },
      { "Natural Reaction", 5, "+2% dodge per rank and Rage on dodge; read live from your character" },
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
      { "Mutilate", 1, "100% weapon damage + 40 with both weapons, +50% on a poisoned target: needs a dagger in the main hand (else Sinister Strike)" },
      { "Venom", 1, "Shank makes poisons hit 30% harder and land 20% more often for 6 sec: poisons worth more" },
      { "Vile Poisons", 5, "+4% poison damage per rank" },
      { "Improved Poisons", 5, "+2% chance per rank to apply a poison" },
      { "Seal Fate", 3, "builder crits add a combo point: crit also means more Eviscerates" },
      { "Lethality", 2, "+10% Mutilate and Sinister Strike crit damage per rank: crit worth more" },
      { "Puncturing Wounds", 3, "+5% Mutilate crit per rank" },
      { "Relentless Strikes", 5, "finishers give Energy back: more Mutilates" },
      { "Ruthlessness", 3, "finishers leave a combo point behind" },
      { "Improved Slice and Dice", 3, "Slice and Dice lasts longer: less Energy spent on it" },
      { "Aggression", 3, "+10% Eviscerate and Sinister Strike damage per rank" },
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
      { "Hemorrhage", 1, "the builder: 145% weapon damage, 210% with a dagger in the main hand; the target takes 40% more from Rupture and Garrote (else Sinister Strike)" },
      { "Ghostly Strike", 1, "every 20 sec: 125% weapon damage (180% with a main-hand dagger), and Garrote without Stealth" },
      { "Serrated Blades", 3, "ignores 3% of armor and +10% Rupture damage per rank" },
      { "Death Mark", 1, "a 5-point finisher every 10 sec: stores 60% of your damage for 6 sec, released up to 867 + 6% of Attack Power" },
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
        -- worth = what you'd lose with this slot empty, set bonuses it switches off included
        -- (hit/expertise past the cap count 0)
        local _, lost = Sets.Delta(Sets.Layout(nil, {}), Sets.Layout(nil, { [slot] = false }))
        st = Sets.Plus(st, lost)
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
    -- the toast look: gold-tinted tooltip border, addon-window brown at 85%
    p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    p:SetBackdropColor(30 / 255, 23 / 255, 18 / 255, 0.85)
    p:SetBackdropBorderColor(0.8, 0.6, 0.22) -- the addon window's gold border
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
local TabCharacter
do -- scoped: only TabCharacter reads these (main chunk's 200-local cap, see docs/engineering.md)
  -- measured: lines from Cal.DamageSplit (Cal is declared below this block, so the caller passes them)
  function TabCharacter(key, prof, manual, c, D, hitCap, expCap, measured, w)
    local _, class = UnitClass("player")
    local pts = TreePoints(class)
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
    if c.setName and (not c.gearSame or c.setMissing) then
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
      t[#t + 1] = string.format("@@stack~Attack Power:%.3f:%s;Weapon DPS:%.3f:%s", c.ap / D, COL.gold,
        wpart / D, COL.orange)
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
      -- in combat `have` is a secret boolean: testing it throws, so skip the check (as for a secret name)
      if ok and not secret(have) and have and type(name) == "string" and not secret(name)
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
    local gcol = { ["White hits"] = COL.gold, ["Weapon attacks"] = COL.red, Pet = COL.teal, ["Totems and guardians"] = "b08a5a", Other = COL.gray }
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
      -- shield classes keep the box at 0; anyone else only if something was blocked
      local _, class = UnitClass("player")
      local shield = class == "WARRIOR" or class == "PALADIN" or class == "SHAMAN"
      t[#t + 1] = string.format("@@chips~dodged=%d (%.1f%%);parried=%d (%.1f%%)%s;they missed=%d;landed=%d",
        a.dodge, a.dodgePct, a.parry, a.parryPct, (shield or a.block > 0) and (";blocked=" .. a.block) or "", a.miss, a.hit)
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
      -- amounts are secret in combat, so there may be no biggest to show: no box rather than "0"
      local big = (o.max and string.format(";biggest hit=%d", o.max) or "")
        .. (o.maxCrit and string.format(";biggest crit=%d", o.maxCrit) or "")
      t[#t + 1] = string.format("@@chips~swings=%d;crit=%.1f%%%s;avoided=%d",
        landed + avoided, (o.crit or 0) / landed * 100, big, avoided)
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
        t[#t + 1] = GRAY .. "Pick with the buttons above (or /gm gear). Scores don't change with where you are standing. This tab shows the measurements for your pick. The Character tab lists what was adjusted.|r"
      else
        t[#t + 1] = "\nMeasurements applied: " .. state2
        t[#t + 1] = GRAY .. "Every fight counts together, wherever you fight. The Character tab lists what was adjusted.|r"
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



local TABS = { "Settings", "Character", "Measurements" }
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
local WIDTH = 540 -- content width; grows with the window (Doll.MakeResizable), never below 540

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
      local pct = math.floor(sg[2] / total * 100 + 0.5)
      if pct > 0 then   -- a "0%" entry says nothing
        local l = NewFS()
        l:SetText(string.format("%s %d%%", sg[1], pct))
        local lw = l:GetStringWidth() or 60
        if lx > 4 and lx + 14 + lw > WIDTH then lx, ly = 4, ly - 18 end
        NewTex(sg[3], "ARTWORK", lx, ly - 3, 9, 9)
        l:SetPoint("TOPLEFT", lx + 14, ly)
        lx = lx + 14 + lw + 22
      end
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
        -- a section heading (H(): a whole line in gold) gets extra room above it
        if y < -8 and body:find("^|cffe6c36a") and body:find("|r$") then y = y - 10 end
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
  win.lastText = text
  local y = text == "" and 2 or Layout(text, -4)
  -- Settings block (Settings tab) and stat-weight editor (Weights) sit under the text; their
  -- heights come from win.SyncSettings / win.SyncWeights, run by RefreshWindow just before
  local showS = currentTab == 1 and type(win.settingsH) == "number"
  local showW = currentTab == 2 and type(win.weightH) == "number"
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
  -- a scroll bar only when the tab's content is taller than the window shows
  local sc = win.scroll
  local bar = sc and (sc.usBar or sc.ScrollBar or _G[(sc.GetName and sc:GetName() or "") .. "ScrollBar"])
  if type(bar) == "table" and type(bar.SetShown) == "function" then
    local fits = (-y + 20) <= ((sc.GetHeight and sc:GetHeight()) or 0) + 1
    bar:SetShown(not fits)
    if fits and sc.SetVerticalScroll then sc:SetVerticalScroll(0) end
  end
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
    elseif currentTab == 3 then text = Cal.Tab(key, prof, c)
    end
  end
  local gearTab = (currentTab == 3) and prof ~= nil and DB.contexts and true or false
  win.scroll:SetPoint("TOPLEFT", 14, gearTab and -92 or -60)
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
    if currentTab == 2 and swt then win.SyncWeights(key, prof, swt, swc, swh, swe) end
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

-- The window resizes by its bottom-right corner; the size is saved (DB.windowSize). On Doll (the UI
-- module) to keep the main chunk's local count down.
do
  -- min width: what the Settings rows and the gear-pick buttons need; below the min height they scroll
  local function bounds(minW)
    local maxW, maxH = 1000, 1000
    if UIParent and type(UIParent.GetWidth) == "function" then maxW = math.min(maxW, math.floor((UIParent:GetWidth() or 1024) * 0.95)) end
    if UIParent and type(UIParent.GetHeight) == "function" then maxH = math.min(maxH, math.floor((UIParent:GetHeight() or 768) * 0.92)) end
    return minW, math.min(360, maxH), math.max(minW, maxW), maxH
  end
  local function reflow(f, w)
    WIDTH = math.max(540, math.floor(w - 100))
    winScrollChild:SetWidth(WIDTH + 10)
    f.settings:SetWidth(WIDTH)
    f.weightEd:SetWidth(WIDTH)
    f.weightWarn:SetWidth(WIDTH - 12)
  end
  function Doll.MakeResizable(f, minW, defW, defH)
    local loW, loH, hiW, hiH = bounds(minW)
    local saved = type(DB.windowSize) == "table" and DB.windowSize or {}
    local w = math.max(loW, math.min(hiW, tonumber(saved.w) or defW))
    local h = math.max(loH, math.min(hiH, tonumber(saved.h) or defH))
    f:SetSize(w, h)
    reflow(f, w)
    if type(f.SetResizable) ~= "function" or type(f.StartSizing) ~= "function" then return end
    f:SetResizable(true)
    if type(f.SetResizeBounds) == "function" then
      f:SetResizeBounds(loW, loH, hiW, hiH)
    elseif type(f.SetMinResize) == "function" and type(f.SetMaxResize) == "function" then
      f:SetMinResize(loW, loH); f:SetMaxResize(hiW, hiH)
    end
    local grip = CreateFrame("Button", "GearMeterResize", f)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -5, 5)
    if type(f.GetFrameLevel) == "function" and grip.SetFrameLevel then grip:SetFrameLevel(f:GetFrameLevel() + 10) end
    local art = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
    grip:SetNormalTexture(art .. "Up")
    grip:SetPushedTexture(art .. "Down")
    grip:SetHighlightTexture(art .. "Highlight")
    local sizing = false
    local function stop()
      if not sizing then return end
      sizing = false
      f:StopMovingOrSizing()
      local nw, nh = f:GetWidth(), f:GetHeight()
      DB.windowSize = { w = math.floor(math.max(loW, math.min(hiW, nw)) + 0.5), h = math.floor(math.max(loH, math.min(hiH, nh)) + 0.5) }
      reflow(f, DB.windowSize.w)
      SafeCall("window", RefreshWindow)
    end
    grip:SetScript("OnMouseDown", function(_, button)
      if button ~= "LeftButton" then return end
      -- pin the top-left corner: the window starts anchored by its centre, which would grow both ways
      local left, top = f:GetLeft(), f:GetTop()
      if left and top then f:ClearAllPoints(); f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top) end
      sizing = true
      f:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", stop)
    f:HookScript("OnHide", stop) -- Escape in the middle of a drag
    -- while dragging, lay the tab's text out again at the new width; the full redraw waits for the release
    f:HookScript("OnSizeChanged", function(self, nw)
      if not sizing then return end
      reflow(self, nw)
      SafeCall("window", ShowText, self.lastText or "")
    end)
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
      -- title left-aligned just right of the portrait, like ForeverGold's, not centred
      do
        local tt = (f.GetTitleText and f:GetTitleText()) or (type(f.TitleContainer) == "table" and f.TitleContainer.TitleText) or f.TitleText
        if type(tt) == "table" and tt.ClearAllPoints and tt.SetPoint then
          tt:ClearAllPoints()
          tt:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -5)
          if tt.SetJustifyH then tt:SetJustifyH("LEFT") end
        end
      end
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
  -- tall enough that Settings and Measurements show everything without scrolling (#268); capped to the screen
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetMovable(true); f:EnableMouse(true)
  f:SetClampedToScreen(true)   -- can't be dragged off screen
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
  -- the side tabs hang outside the right edge: keep them on screen too
  if sideTabs and f.SetClampRectInsets then f:SetClampRectInsets(0, 55, 0, 0) end
  local topTabs = not sideTabs and f.usForever == true and known("PanelTopTabButtonTemplate") and type(PanelTemplates_TabResize) == "function"
    and type(PanelTemplates_SelectTab) == "function" and type(PanelTemplates_DeselectTab) == "function"
  if sideTabs then
    -- the open tab's name as the page heading under the title bar (the side tabs are icons only)
    f.pageTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.pageTitle:SetPoint("TOP", f, "TOP", 0, -32)
  end
  local TAB_ICONS = { "INV_Misc_Note_01", "INV_Chest_Chain_05", "INV_Sword_04" }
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

  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(550, 400)
  scroll:SetScrollChild(child)
  winScrollChild = child

  ----------------------------------------------------------------------
  -- Settings (Settings tab) and the stat-weight editor (Character tab).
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

  -- Character tab weights: locked until the player confirms, then one box per stat
  local we = CreateFrame("Frame", nil, child)
  we:SetSize(WIDTH, 100); we:Hide()
  f.weightEd = we
  f.weightsUnlocked, f.weightsAll = false, false
  local whead = Lbl(we, GOLD .. "Edit stat weights|r", "GameFontNormal", 300)
  local wwarn = Lbl(we, GRAY .. "Manual weights replace GearMeter's calculated values for this profile until you clear them.|r", nil, WIDTH - 12)
  f.weightWarn = wwarn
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
  local cToggle = Btn(we, "GearMeterCharWeightsToggle", "Edit stat weights", 250, function()
    f.weightsOpen = not f.weightsOpen; SafeCall("window", RefreshWindow)
  end)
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
    local onChar = c ~= nil -- Character tab: collapsible;
    for _, o in ipairs({ cAdj, cAdjLbl, cToggle }) do o:SetShown(onChar) end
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
  -- 680 is tall enough that Settings and Measurements show everything without scrolling (#268); the
  -- top-tab row starts right of the portrait and needs the wider window
  Doll.MakeResizable(f, topTabs and 700 or 600, topTabs and 700 or 640, 680)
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
local MINIMAP_ICON = "Interface\\AddOns\\GearMeter\\Media\\GearMeter-minimap"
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
  icon:SetSize(16, 16); icon:SetPoint("TOPLEFT", 9, -5)
  icon:SetTexCoord(0, 1, 0, 1)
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
    if stat and FiniteNum(b) then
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
    elseif FiniteNum(a) then DB.upgradeEmoteMin = math.max(0, tonumber(a))
    elseif a == "test" then
      if not Equip.EmoteTest() then Print("emote test: nothing equipped to show") end
    else Print("/gm emote on||off||<pct>||test  public /e when you loot or first equip an upgrade") end
    Print(string.format("upgrade emote: %s, at least +%s%%, at most one per 10 minutes",
      DB.upgradeEmote == false and "off" or "on", tostring(DB.upgradeEmoteMin or 1)))
  elseif cmd == "tank" and FiniteNum(a) then
    DB.tankSurvival = math.max(0, math.min(100, tonumber(a))); InvalidateUpgrades()
    Print(string.format("tank score: %d%% survival, %d%% threat", DB.tankSurvival, 100 - DB.tankSurvival))
  elseif cmd == "threshold" and FiniteNum(a) then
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
    -- set bonuses the swap switches on or off, counted once, on the first entry
    local gain, loss, notes = Sets.Delta(old, cur)
    local function add(slot, oSt, nSt, e)
      nSt, oSt = Sets.Plus(nSt, gain), Sets.Plus(oSt, loss)
      gain, loss = {}, {}
      local vN, pN = ItemValue(nSt, oSt, c, w, prof, slot, hit, expc)
      local vO, pO = ItemValue(oSt, oSt, c, w, prof, slot, hit, expc)
      e.slot, e.pct, e.parts, e.oldParts = slot, (vN - vO) / D * 100, pN, pO
      e.newSt, e.oldSt = nSt, oSt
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
    return { entries = entries, pct = total, profKey = key, D = D, alt = {}, setNotes = notes }
  end

  -- the hovered item against what is in `slot` right now, in %: the number the toast shows
  -- if you equip it. nil when it can't be said for this item alone (one hand of a pair
  -- while a two-hander is on) or an item isn't loaded yet.
  function Sets.VsWorn(link, slot, prof)
    local old, cur = Equip.Read(), {}
    for s, l in pairs(old) do cur[s] = l end
    cur[slot] = link
    local slots = { slot }
    if slot == 16 or slot == 17 then
      if weaponKind(link) == "2h" then cur[17] = false; slots = { 16, 17 }
      elseif weaponKind(old[16] or nil) == "2h" then return nil end
    end
    local rec = Equip.Score(old, cur, slots, prof.key, prof)
    if rec then return rec.pct, rec.setNotes, rec.entries[1] end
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
    Equip.pad = 0
    Equip.tpl = nil
    local f = CreateFrame("Frame", "GearMeterEquipDiff", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(320, 120)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    -- WoW look (feedback: the flat gradient was modern but didn't fit the game): the dark dialog
    -- backdrop and gold-tinted tooltip border the other panels use. No icon (#208).
    if f.SetBackdrop then
      -- the toast look: gold-tinted tooltip border, addon-window brown at 85%
      f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      f:SetBackdropColor(30 / 255, 23 / 255, 18 / 255, 0.85)
      f:SetBackdropBorderColor(0.8, 0.6, 0.22) -- the addon window's gold border
    end
    -- three lines (#209): new item, "replaces", old item
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", f, "TOP", 0, -14 - (Equip.pad or 0))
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
    f.delta:SetPoint("TOP", f.old, "BOTTOM", 0, -12)
    f.div = f:CreateTexture(nil, "ARTWORK")
    if type(f.div) == "table" and f.div.SetTexture then
      f.div:SetTexture("Interface\\Common\\UI-TooltipDivider-Transparent")
      f.div:SetSize(260, 8)
      f.div:SetPoint("TOP", f.old, "BOTTOM", 0, -3)
    end
    f.stats = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- whose score the big number is: the lines at the bottom name theirs, this one didn't
    f.who = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.who:SetPoint("TOP", f.delta, "BOTTOM", 0, -2)
    f.stats:SetPoint("TOP", f.who, "BOTTOM", 0, -4)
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
      f.who:SetText(""); f.stats:SetText(""); f.alt:SetText("")
      f:SetHeight((rec.newLink and 100 or 56) + (Equip.pad or 0))
    else
    local e = rec.entries[1]
    f.title:SetText(nameOf(e.newLink))
    f.repl:SetText("replaces")
    f.old:SetText(nameOf(e.oldLink) .. (#rec.entries > 1 and string.format(" (+%d more)", #rec.entries - 1) or ""))
    f.pct = rec.pct
    Equip.DeltaText(f, rec.pct)
    local mine = PROFILES[rec.profKey]
    f.who:SetText(mine and ("on your " .. mine.name .. " profile") or "")
    local sl = {}
    for _, l in ipairs(Equip.StatLines(e, 5)) do sl[#sl + 1] = l end
    f.stats:SetText(table.concat(sl, "\n"))
    local al = {}
    for _, a in ipairs(rec.alt or {}) do
      local pr = PROFILES[a.profKey]
      al[#al + 1] = ((pr and pr.name) or a.profKey) .. ": |c" .. pctColor(a.pct) .. pctText(a.pct) .. "|r"
    end
    f.alt:SetText(table.concat(al, "\n"))
    f:SetHeight(104 + (mine and 14 or 0) + (Equip.pad or 0) + 14 * #sl + 14 * #al)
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
    -- the client cannot read a closed bank: rescanning then would overwrite the copy with {}
    local closed = event == "PLAYERBANKSLOTS_CHANGED" and BankFrame and BankFrame.IsShown and not BankFrame:IsShown()
    if not closed then SafeCall("bank", Pair.RememberBank) end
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
