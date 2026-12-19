local ADDON_NAME, ns = ...

-- What this add-on does (SPEC.md is the authority): hover over a unit and its own nameplate shows, in
-- its place above the unit. NOH draws no nameplates itself: it hides and reveals the ones the game or
-- ForeverUI made. A unit the game has no nameplate for shows nothing.

-- Unit categories, mirroring the standard WoW unit divisions.
ns.CATEGORIES = {
    { key = "friendlyPlayer", label = "Friendly Players" },
    { key = "friendlyPet",    label = "Friendly Pets & Minions" },
    { key = "friendlyNPC",    label = "Friendly NPCs" },
    { key = "neutralNPC",     label = "Neutral NPCs" },
    { key = "enemyPlayer",    label = "Enemy Players" },
    { key = "enemyPet",       label = "Enemy Pets & Minions" },
    { key = "enemyNPC",       label = "Enemy NPCs" },
}

-- Friends and family. These add to the unit types above: a group member shows even with
-- Friendly Players off. Each test is defined below, once the safe readers exist.
-- "party" is Party Members: your own group of five, in a party or in a raid (never the whole
-- raid). Until 2026-12-18 it was Group Members (your party or your whole raid), with a separate
-- Raid Subgroup ("raid") tied to it; the two were merged.
-- sparkle: the colour of the stars circling a member's plate (see ns.SparkleColors).
-- colorblind: the colour used instead when the game's colour-blind settings are on (see
-- ns.GlowColor): redgreen for Colorblind Mode or the Protanopia or Deuteranopia filter, tritan for
-- the Tritanopia filter. Each set is three colours told apart by that kind of colour blindness:
-- orange, white and blue for red-green (magenta, green and blue run together there); red, white
-- and cyan for blue-yellow (green and blue run together there).
ns.RELATIONSHIPS = {
    { key = "friends", label = "Friends", short = "Friend",
      sparkle = { 1, 0.35, 1 },
      colorblind = { redgreen = { 1, 0.55, 0.1 }, tritan = { 1, 0.3, 0.4 } } },
    { key = "guild",   label = "Guild Members", short = "Guild",
      sparkle = { 0.3, 1, 0.4 },
      colorblind = { redgreen = { 0.95, 0.95, 0.95 }, tritan = { 0.95, 0.95, 0.95 } } },
    { key = "party",   label = "Party Members", short = "Party",
      sparkle = { 0.15, 0.7, 1 },
      colorblind = { redgreen = { 0.25, 0.55, 1 }, tritan = { 0.2, 0.85, 0.9 } } },
}

-- Which colour-blind palette the game's Accessibility settings call for: "redgreen" while
-- Colorblind Mode (colorblindMode) is on, else nil for the usual colours. The Colorblind Filter
-- is ignored (the user's choice, 2026-12-18): it already corrects colours across the whole
-- screen. (The tritan sets above are unused for now; the item-quality colours come first anyway.)
function ns.ColorblindKind()
    local okMode, mode = pcall(GetCVarBool, "colorblindMode")
    if okMode and mode == true then return "redgreen" end
    return nil
end

-- With the colour-blind settings on, each group takes an item-quality colour, which players can
-- adjust in the game's Accessibility settings (the user's mapping): Guild Uncommon, Friends Epic,
-- Party Rare. The colorblind sets above are the fallback if those colours can't be read.
local GLOW_QUALITY = { guild = 2, friends = 4, party = 3 } -- Enum.ItemQuality: 2 Uncommon, 3 Rare, 4 Epic

-- An item quality's colour as r, g, b (the player's adjusted one where the game has those), or nil.
local function QualityRGB(quality)
    local function Clean(r, g, b)
        if type(r) == "number" and type(g) == "number" and type(b) == "number" then return r, g, b end
    end
    local ok, r, g, b = pcall(function()
        if ColorManager and ColorManager.GetColorDataForItemQuality then
            local data = ColorManager.GetColorDataForItemQuality(quality)
            if data and data.color then return data.color:GetRGB() end
        end
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    ok, r, g, b = pcall(function()
        if C_Item and C_Item.GetItemQualityColor then return C_Item.GetItemQualityColor(quality) end
        return GetItemQualityColor(quality)
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    ok, r, g, b = pcall(function()
        local color = ITEM_QUALITY_COLORS[quality]
        return color.r, color.g, color.b
    end)
    if ok and Clean(r, g, b) then return r, g, b end
    return nil
end

-- Kept per quality and replaced only when its colour changes, so a glow (which compares colour
-- tables) notices a change but isn't repainted every check.
local qualityColors = {}
local function QualityColor(quality)
    local r, g, b = QualityRGB(quality)
    if not r then return nil end
    local color = qualityColors[quality]
    if not color or color[1] ~= r or color[2] ~= g or color[3] ~= b then
        color = { r, g, b }
        qualityColors[quality] = color
    end
    return color
end

-- A group's glow colour ({ r, g, b }), allowing for the game's colour-blind settings. Always one
-- of the same few tables, so a glow can tell when its colours change.
function ns.GlowColor(info)
    local kind = ns.ColorblindKind()
    if not kind then return info.sparkle end
    local quality = GLOW_QUALITY[info.key]
    return (quality and QualityColor(quality)) or (info.colorblind and info.colorblind[kind]) or info.sparkle
end

-- Modifier keys that can be required for hovering to show the plate.
ns.MODIFIERS = {
    { key = "SHIFT", label = "Shift", isDown = IsShiftKeyDown },
    { key = "CTRL",  label = "Control", isDown = IsControlKeyDown },
    { key = "ALT",   label = "Alt", isDown = IsAltKeyDown },
}

-- Bumped when the meaning of saved settings changes, so old values are replaced.
local DB_VERSION = 4

ns.DEFAULTS = {
    version = DB_VERSION,
    enabled = true,
    -- Keys that must all be held for hovering to show the plate. None ticked: hover alone.
    modifiers = {
        SHIFT = false,
        CTRL = false,
        ALT = false,
    },
    -- Ignored: the contexts in which NOH steps aside. None by default (someone installing NOH in a
    -- city would see nothing happen).
    disableInRaid = false,
    disableInDungeon = false,
    disableInCity = false,
    categories = {
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = true,
        enemyPlayer = true,
        enemyPet = true,
        enemyNPC = true,
    },
    -- Each type's combat icon. true: NOH works in combat for it. false: its units' nameplates show
    -- while they're fighting.
    combat = {
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = false,
        enemyPlayer = false,
        enemyPet = false,
        enemyNPC = false,
    },
    -- The game settings NOH has changed or leaves alone (see HOVER_SETTINGS).
    applied = false,
    turnedOn = {},
    distanceWas = {}, -- character GUID -> their own nameplate distance (the game saves it per character)
    leftOff = {},
    autoUnticked = {},
    -- A person in "Groups" hovered in an "Ignored" place gets no plate: Ignored always wins
    -- (the People Win / Places Win choice was removed 2026-12-18).
    relationships = {
        party = true,
        guild = true,
        friends = true,
    },
    -- Always On and Hide Others: members of the ticked groups always show their nameplate, and other
    -- friendly players' (and their pets') are hidden until hovered.
    alwaysOn = false,
    -- Sparkles round the plates of a group's members, for groups with a sparkle colour.
    sparkles = {
        friends = true,
        guild = true,
        party = true,
    },
    -- The Glow box: how fast the sparkles go round (1 slow to 5 fast) and their look (a key in
    -- ns.SPARKLE_STYLES, Card.lua).
    sparkleSpeed = 3,
    sparkleIntensity = 5,
    sparkleSpeeds = {},      -- each look's own speed, by its key (falls back to sparkleSpeed)
    sparkleIntensities = {}, -- and its own intensity (falls back to sparkleIntensity)
    sparkleStyle = "dots",
    -- The settings in their own window (Pop Out) instead of the Options window. Where the window
    -- sits and its size go in window = { point, relativePoint, x, y, width, height }.
    popout = false,
    -- The minimap button: where it sits round the map's edge (degrees, 0 = east, counter-
    -- clockwise) and whether /noh minimap has hidden it.
    minimap = {
        angle = 225,
        hide = false,
    },
    -- Testers box: which experimental features are switched on, by key (see ns.EXPERIMENTS).
    experiments = {},
    -- The last few Lua errors from NOH's own files (tester and dev builds only), newest last,
    -- each { time = <unix time>, message = "<text>" }, for the Report a Problem text.
    testerErrors = {},
}

-- From the .toc, so the version lives in one place.
local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (getMetadata and getMetadata(ADDON_NAME, "Version")) or "?"

---------------------------------------------------------------------------
-- Tester builds (Channel.lua)
---------------------------------------------------------------------------

-- Tester and dev builds show the Testers box on the settings page; the CurseForge zip doesn't.
ns.CHANNEL = ns.CHANNEL or "release"
function ns.IsTesterBuild()
    return ns.CHANNEL ~= "release"
end

-- Features not ready for everyone, switched on one by one in the Testers box. Each entry:
-- { key = "...", label = "...", tooltip = "..." }. Code asks ns.Experiment(key), which is always
-- false in the CurseForge zip. Remove an entry once its feature ships (or is dropped).
ns.EXPERIMENTS = {}

function ns.Experiment(key)
    return ns.IsTesterBuild() and ns.db ~= nil and ns.db.experiments[key] == true
end

-- Lua errors from NOH's own files, kept for the Report a Problem text (tester and dev builds
-- only). The game's error handler is wrapped, not replaced: every error still goes on to it.
-- An add-on that sets its own handler later (an error catcher) takes over, and then nothing is
-- kept here; that's fine, it has the errors.
local MAX_TESTER_ERRORS = 5
local pendingErrors = {} -- caught before the saved settings load
local function KeepError(message)
    local list = ns.db and ns.db.testerErrors or pendingErrors
    list[#list + 1] = { time = time(), message = message }
    while #list > MAX_TESTER_ERRORS do table.remove(list, 1) end
end
if ns.IsTesterBuild() and geterrorhandler and seterrorhandler then
    local previous = geterrorhandler()
    seterrorhandler(function(message, ...)
        local text = tostring(message)
        if text:find("NameplatesOnHover", 1, true) then pcall(KeepError, text) end
        if previous then return previous(message, ...) end
    end)
end
ns.KeepError = function(message) if ns.IsTesterBuild() then pcall(KeepError, message) end end
local function MovePendingErrors()
    for _, entry in ipairs(pendingErrors) do KeepError(entry.message) end
    pendingErrors = {}
end

-- Saved settings worth putting in a report: everything but the big recordings.
local REPORT_SKIP = { plateDump = true, probeResult = true, testerErrors = true, window = true,
    distanceWas = true }
local function Describe(value, depth)
    if type(value) ~= "table" then return tostring(value) end
    if depth > 2 then return "{...}" end
    local keys = {}
    for k in pairs(value) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do
        parts[#parts + 1] = tostring(k) .. "=" .. Describe(value[k], depth + 1)
    end
    return "{" .. table.concat(parts, ", ") .. "}"
end

-- The text testers copy into a message about a problem: what build, what client, which settings,
-- and the last errors.
function ns.ReportText()
    local lines = {}
    -- A line holding a value the game keeps secret can't be joined into the report, so it's
    -- replaced (the plate recording made some before 2026-12-18).
    local function Add(line)
        if ns.IsSecret(line) then line = "  (a line with a value the game keeps secret)" end
        lines[#lines + 1] = line
    end
    Add("Nameplates on Hover v" .. ns.VERSION .. " (" .. ns.CHANNEL
        .. (ns.BUILD and (" build " .. ns.BUILD) or "") .. ")")
    local okBuild, gameVersion, gameBuild, _, interface = pcall(GetBuildInfo)
    if okBuild then
        Add(("Game: %s (%s), interface %s, %s"):format(tostring(gameVersion), tostring(gameBuild),
            tostring(interface), tostring(GetLocale and GetLocale() or "?")))
    end
    local okFui, fuiVersion = false, nil
    if getMetadata then okFui, fuiVersion = pcall(getMetadata, "ForeverUI", "Version") end
    Add("ForeverUI: " .. ((okFui and type(fuiVersion) == "string") and ("v" .. fuiVersion) or "not found")
        .. (ns.ForeverUIPlatesOn and (", nameplates " .. (select(2, pcall(ns.ForeverUIPlatesOn)) == true
            and "on" or "off")) or ""))
    Add("Time: " .. date("%Y-%m-%d %H:%M:%S"))
    if ns.db then
        local keys = {}
        for k in pairs(ns.db) do if not REPORT_SKIP[k] then keys[#keys + 1] = k end end
        table.sort(keys)
        Add("")
        Add("Settings:")
        for _, k in ipairs(keys) do Add("  " .. k .. " = " .. Describe(ns.db[k], 1)) end
        local errors = ns.db.testerErrors
        Add("")
        if type(errors) == "table" and #errors > 0 then
            Add("Recent errors (newest last):")
            for _, entry in ipairs(errors) do
                Add("  [" .. date("%Y-%m-%d %H:%M", entry.time or 0) .. "] " .. tostring(entry.message))
            end
        else
            Add("Recent errors: none")
        end
        -- A plate recording (/noh dumpplate, dropped at the next login) or probe results, when
        -- there are any, so a tester asked to make one only has to send the report.
        for _, recording in ipairs({ { "plateDump", "Plate recording" }, { "probeResult", "Probe results" } }) do
            local recorded = ns.db[recording[1]]
            if type(recorded) == "table" and #recorded > 0 then
                Add("")
                Add(recording[2] .. ":")
                for _, line in ipairs(recorded) do
                    if ns.IsSecret(line) then Add(line) else Add("  " .. tostring(line)) end
                end
            end
        end
    end
    local okSettings, gameSettings = pcall(ns.GameSettingsLine)
    if okSettings then
        Add("")
        Add("Game nameplate settings: " .. gameSettings)
    end
    local okHovers, hovers = pcall(ns.RecentHoverLines)
    if okHovers and #hovers > 0 then
        Add("")
        Add("Last units hovered (newest last):")
        for _, line in ipairs(hovers) do Add("  " .. line) end
    end
    local okScales, scales = pcall(ns.PlateScaleLines)
    if okScales then
        Add("")
        Add("Plate scales:")
        for _, line in ipairs(scales) do Add("  " .. line) end
    end
    return table.concat(lines, "\n")
end

local UPDATE_INTERVAL = 0.05
local PREFIX = "|cff66ccffNameplates on Hover:|r "

local db

---------------------------------------------------------------------------
-- Reading unit info safely
---------------------------------------------------------------------------

-- Forever can return "secret" values that throw when tested. Ask first, then test.
function ns.IsSecret(value)
    if not issecretvalue then return false end
    local ok, secret = pcall(issecretvalue, value)
    return not ok or secret == true
end
local IsSecret = ns.IsSecret

local function Bool(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if not ok or IsSecret(value) then return nil end
    return value and true or false
end
ns.Bool = Bool

local function ClassifyUnit(unit)
    if Bool(UnitExists, unit) ~= true then return false end
    if Bool(UnitIsUnit, unit, "player") then
        return "self"
    end
    local isPlayer = Bool(UnitIsPlayer, unit)
    if isPlayer == nil then return false end
    local isPet = not isPlayer and Bool(UnitPlayerControlled, unit)
    local isFriend = Bool(UnitIsFriend, "player", unit)
    if isFriend == nil then return false end
    if isFriend then
        return isPlayer and "friendlyPlayer" or isPet and "friendlyPet" or "friendlyNPC"
    end
    if isPlayer then return "enemyPlayer" end
    if isPet then return "enemyPet" end
    local ok, reaction = pcall(UnitReaction, unit, "player")
    if ok and not IsSecret(reaction) and reaction == 4 then
        return "neutralNPC"
    end
    return "enemyNPC"
end

-- false when the game won't say (e.g. some units in a group).
local function SafeClassify(unit)
    local ok, category = pcall(ClassifyUnit, unit)
    return ok and category or false
end
-- Every ticked modifier key is held (true when none are ticked).
local function IsModifierHeld()
    for _, info in ipairs(ns.MODIFIERS) do
        if db.modifiers[info.key] and not info.isDown() then
            return false
        end
    end
    return true
end

-- The major cities, by the game's map and area numbers. Inns and smaller towns don't count.
local CITY_MAPS = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local CITY_AREAS = {
    1519, -- Stormwind City
    1537, -- Ironforge
    1657, -- Darnassus
    1637, -- Orgrimmar
    1638, -- Thunder Bluff
    1497, -- Undercity
}
local cityNames -- the areas' names in the game's language -> true

local function InCity()
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if ok and map and not IsSecret(map) and CITY_MAPS[map] then return true end
    -- The map can be the zone round the city near its edges, so the zone's name counts as well.
    if not cityNames then
        cityNames = {}
        for _, area in ipairs(CITY_AREAS) do
            local okName, name = pcall(C_Map.GetAreaInfo, area)
            if okName and type(name) == "string" and not IsSecret(name) then cityNames[name] = true end
        end
    end
    local zone = GetRealZoneText()
    return type(zone) == "string" and not IsSecret(zone) and cityNames[zone] == true
end

-- Whether the add-on applies right now, given where the player is and what they are doing.
local function IsActive()
    if not db or not db.enabled then return false end
    if db.disableInRaid or db.disableInDungeon then
        local _, instanceType = IsInInstance()
        if db.disableInRaid and instanceType == "raid" then return false end
        if db.disableInDungeon and instanceType == "party" then return false end
    end
    if db.disableInCity and InCity() then return false end
    return true
end

-- The mouse is on a unit in the 3D world (or on a nameplate there), not on a unit frame,
-- raid frame or other piece of the interface, which already shows that unit.
local function MouseOverWorld()
    local focus
    if GetMouseFoci then
        local foci = GetMouseFoci()
        focus = foci and foci[1]
    elseif GetMouseFocus then
        focus = GetMouseFocus()
    end
    if not focus or focus == WorldFrame then return true end
    for _ = 1, 20 do
        if focus.IsForbidden and focus:IsForbidden() then return true end -- protected nameplates
        if focus == WorldFrame then return true end
        if focus == UIParent then return false end
        local ok, parent = pcall(focus.GetParent, focus)
        if not ok or not parent then return false end
        focus = parent
    end
    return false
end

-- For /noh debug: the frame under the mouse and its parents, e.g. "WorldFrame" or
-- "SomeFrame < UIParent".
function ns.DescribeMouseFocus()
    local focus
    if GetMouseFoci then
        local foci = GetMouseFoci()
        focus = foci and foci[1]
    elseif GetMouseFocus then
        focus = GetMouseFocus()
    end
    local names = {}
    for _ = 1, 6 do
        if not focus then break end
        if focus.IsForbidden and focus:IsForbidden() then
            names[#names + 1] = "(protected frame)"
            break
        end
        local ok, frameName = pcall(focus.GetDebugName or focus.GetName, focus)
        names[#names + 1] = ok and frameName or "?"
        local okParent, parent = pcall(focus.GetParent, focus)
        focus = okParent and parent or nil
    end
    return #names > 0 and table.concat(names, " < ") or "nothing"
end

-- A plain string from a value that may be secret, or nil.
local function PlainString(value)
    if type(value) == "string" and not IsSecret(value) then return value end
end

local function IsGameFriend(unit)
    if Bool(UnitIsPlayer, unit) ~= true then return false end
    local ok, guid = pcall(UnitGUID, unit)
    guid = ok and PlainString(guid)
    if not guid then return false end
    if C_FriendList and C_FriendList.IsFriend and Bool(C_FriendList.IsFriend, guid) then
        return true
    end
    if C_BattleNet and C_BattleNet.GetAccountInfoByGUID then
        local okInfo, info = pcall(C_BattleNet.GetAccountInfoByGUID, guid)
        if okInfo and type(info) == "table" and not IsSecret(info.isFriend) and info.isFriend then
            return true
        end
    end
    return false
end

local RELATIONSHIP_TESTS = {
    -- Party Members: the party1-4 units are always your own group of five, in a raid too. Outside
    -- a raid UnitInParty (what Group Members used) counts as well; in a raid it would take in
    -- the whole raid.
    party = function(unit)
        for i = 1, 4 do
            if Bool(UnitIsUnit, unit, "party" .. i) == true then return true end
        end
        return Bool(IsInRaid) ~= true and Bool(UnitInParty, unit) == true
    end,
    guild = function(unit) return Bool(UnitIsInMyGuild, unit) == true end,
    friends = IsGameFriend,
}

-- /noh glow: a few random friendly players whose plates are on screen sparkle as your target would,
-- in the settings page preview's colours, to try the look out.
-- Until it's turned off nobody else counts as in a group, so exactly the number asked for glow. Not saved.
local testSparkle = false
local testPlates = {} -- plate -> true for the ones picked (see PickTestPlates)

local function IsTestUnit(unit)
    if not testSparkle then return false end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    return ok and plate and testPlates[plate] or false
end

local RELATIONSHIP_BY_KEY = {}
for _, info in ipairs(ns.RELATIONSHIPS) do RELATIONSHIP_BY_KEY[info.key] = info end

-- The order the sparkles were switched on (group keys, earliest first), kept in db.sparkleOrder:
-- the colours take turns round the ring in this order. Tidied
-- so it holds exactly the groups whose sparkle is on; any missing (an old save, the defaults) go
-- on the end in the settings page's order.
local function TidySparkleOrder()
    local order = type(db.sparkleOrder) == "table" and db.sparkleOrder or {}
    local tidy, seen = {}, {}
    for _, key in ipairs(order) do
        if db.sparkles[key] and not seen[key] then
            seen[key] = true
            tidy[#tidy + 1] = key
        end
    end
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if info.sparkle and db.sparkles[info.key] and not seen[info.key] then
            tidy[#tidy + 1] = info.key
        end
    end
    db.sparkleOrder = tidy
end

-- Switches a group's sparkle on (to the outside) or off. Used by the settings page.
function ns.SetSparkle(key, on)
    db.sparkles[key] = on and true or false
    if type(db.sparkleOrder) == "table" then
        for i = #db.sparkleOrder, 1, -1 do
            if db.sparkleOrder[i] == key then table.remove(db.sparkleOrder, i) end
        end
        if on then db.sparkleOrder[#db.sparkleOrder + 1] = key end
    end
    TidySparkleOrder()
end

-- The sparkle colours for this unit's plate, as a list, or nil: one for each group it is in that
-- is ticked and has its sparkle on, in the order the sparkles were switched on. They share the
-- ring of stars equally.
-- isMember: optional test (group key) to use in place of the usual ones; game plates pass one,
-- because the Party Members test (UnitIsUnit with party1-4) doesn't work on a plate's unit.

-- The colours the settings page's previews (and /noh glow) sparkle in, as a list, or nil (no
-- sparkle): the groups that are ticked and have their sparkle on, in the order the sparkles were
-- switched on (as a plate in all of them would show).
function ns.PreviewSparkleColors()
    if not db then return nil end
    if type(db.sparkleOrder) ~= "table" then TidySparkleOrder() end
    local colors = {}
    for _, key in ipairs(db.sparkleOrder) do
        local info = RELATIONSHIP_BY_KEY[key]
        if info and info.sparkle and db.relationships[key] and db.sparkles[key] then
            colors[#colors + 1] = ns.GlowColor(info)
        end
    end
    return #colors > 0 and colors or nil
end

function ns.SparkleColors(unit, isMember)
    if not db or not unit then return nil end
    if IsTestUnit(unit) then return ns.PreviewSparkleColors() end
    if testSparkle then return nil end -- only the test's picks glow
    if type(db.sparkleOrder) ~= "table" then TidySparkleOrder() end
    local colors = {}
    for _, key in ipairs(db.sparkleOrder) do
        local info = RELATIONSHIP_BY_KEY[key]
        if info and info.sparkle and db.relationships[key] and db.sparkles[key] then
            local member
            if isMember then member = isMember(key) else member = RELATIONSHIP_TESTS[key](unit) end
            if member then colors[#colors + 1] = ns.GlowColor(info) end
        end
    end
    return #colors > 0 and colors or nil
end

-- How visible a plate must be for a glow to go round it. Faded ones still count (ForeverUI fades
-- non-targets to 60% and units out of range to 35%); one nearly invisible behind a wall doesn't.
local SHOWN_ALPHA = 0.25

-- plate -> its glow, for the game plates NOH is marking (see "Glows on game plates" below).
local sparkles = {}

-- After the mouse leaves a unit frame (the target frame, its buffs, a raid frame), the game
-- keeps that frame's unit as mouseover for a moment, so crossing the gap between two pieces of
-- the interface looks like hovering the unit in the world and the plate flashes. A mouseover
-- picked up over the interface is ignored until the game names a new one (UPDATE_MOUSEOVER_UNIT)
-- or the mouse has stayed on the world for STALE_MOUSEOVER_TIME.
local STALE_MOUSEOVER_TIME = 0.25
local mouseoverFromUI, worldSince = false, nil

local function MouseoverInWorld()
    if Bool(UnitExists, "mouseover") ~= true then
        mouseoverFromUI = false
        return false
    end
    if not MouseOverWorld() then
        mouseoverFromUI, worldSince = true, nil
        return false
    end
    if mouseoverFromUI then
        worldSince = worldSince or GetTime()
        if GetTime() - worldSince < STALE_MOUSEOVER_TIME then return false end
        mouseoverFromUI = false
    end
    return true
end

-- What the mouse is revealing right now, worked out by ns.Refresh and used by MarkPlate:
--   plate: the game's nameplate of the unit under the mouse in the world, or nil
--   reveal: hovering shows its nameplate, if it's hidden
--   groups: the ticked groups that unit is in (key -> true); their members' nameplates show too
--   atCursor: NOH draws its nameplate at the cursor (Card.lua), and hides the one over its head
--   signature: changes whenever any of that does
local NO_HOVER = { groups = {}, signature = "" }
local hover = NO_HOVER

-- The last few units hovered in the world, for Report a Problem: whether the game had a nameplate for
-- each, and what became of it. Kept in memory only; players aren't named.
local recentHovers, HOVERS_KEPT = {}, 6
local function NoteHover(now)
    local function Ask(fn, ...)
        local ok, value = pcall(fn, ...)
        if not ok then return "error" end
        if IsSecret(value) then return "secret" end
        return value
    end
    local guid = Ask(UnitGUID, "mouseover")
    local entry = recentHovers[#recentHovers]
    if not entry or entry.guid ~= guid then
        for i = #recentHovers, 1, -1 do
            if recentHovers[i].guid == guid then table.remove(recentHovers, i) end
        end
        entry = { guid = guid }
        recentHovers[#recentHovers + 1] = entry
        if #recentHovers > HOVERS_KEPT then table.remove(recentHovers, 1) end
    end
    local target = Bool(UnitIsUnit, "mouseover", "target") == true
    local look = "none"
    if now.plate then
        local frame = rawget(now.plate, "UnitFrame")
        look = frame and ("shown %s, opacity %s"):format(tostring(Ask(frame.IsVisible, frame)),
            tostring(Ask(frame.GetEffectiveAlpha, frame))) or "no game frame"
    end
    -- What it was like before it was selected is the useful part, so that's kept apart.
    local quest = C_QuestLog and C_QuestLog.UnitIsRelatedToActiveQuest
    entry[target and "selected" or "hovered"] = ("%s, %s %s%s: nameplate %s, hovering reveals it %s (%s); "
        .. "interactive %s, active quest %s, name counts as showing %s"):format(
        tostring(SafeClassify("mouseover") or "unknown type"), tostring(Ask(UnitClassification, "mouseover")),
        tostring(Ask(UnitCreatureType, "mouseover")), target and ", your target" or "",
        now.plate and "exists" or "doesn't exist", tostring(now.reveal == true),
        (now.atCursor and "drawn at the cursor; over its head: " or "") .. look,
        tostring(UnitIsInteractable and Ask(UnitIsInteractable, "mouseover")), tostring(quest and Ask(quest, "mouseover")),
        tostring(not now.plate and Ask(ns.HasNameInstead, "mouseover")))
end

function ns.RecentHoverLines()
    local lines = {}
    for _, entry in ipairs(recentHovers) do
        if entry.hovered then lines[#lines + 1] = entry.hovered end
        if entry.selected then lines[#lines + 1] = entry.selected end
    end
    return lines
end

local function ReadHover()
    local inWorld = MouseoverInWorld() -- asked every time: it keeps track of the mouse
    if not inWorld or not IsActive() then return NO_HOVER end
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, "mouseover")
    local now = { plate = ok and plate or nil, groups = {} }
    local parts = { tostring(now.plate) }
    if IsModifierHeld() then
        for _, info in ipairs(ns.RELATIONSHIPS) do
            if db.relationships[info.key] and RELATIONSHIP_TESTS[info.key]("mouseover") then
                now.groups[info.key] = true
                parts[#parts + 1] = info.key
            end
        end
        now.reveal = true -- every type: Reveal For only decides what's hidden until then
        parts[#parts + 1] = "reveal"
        now.atCursor = ns.BelongsAtCursor(now)
        if now.atCursor then parts[#parts + 1] = "cursor" end
    end
    now.signature = table.concat(parts, " ")
    pcall(NoteHover, now)
    return now
end

---------------------------------------------------------------------------
-- Updating
---------------------------------------------------------------------------

local cursorError -- told once
function ns.Refresh()
    if not db then return end
    local now = ReadHover()
    local ok, err = true, nil
    if now.atCursor then ok, err = pcall(ns.Card.ShowFor, "mouseover") end -- every time: its health and cast change
    if not now.atCursor or not ok then ns.Card.Hide() end
    if not ok then
        now.atCursor = false -- then the one over its head shows instead
        if not cursorError then
            cursorError = true
            ns.KeepError("cursor nameplate: " .. tostring(err))
        end
    end
    local changed = now.signature ~= hover.signature
    hover = now
    if changed then ns.MarkPlates() end
end

-- The on/off switch: /noh toggle, the key binding, and the Enable checkbox all use this.
function ns.SetEnabled(on)
    db.enabled = on and true or false
    ns.SyncSettings() -- the game settings NOH turned on go off and on with it
    ns.Refresh()
    ns.MarkPlates() -- glows and hidden plates change at once
    if ns.RefreshOptions then ns.RefreshOptions() end
    if ns.RefreshMinimapButton then ns.RefreshMinimapButton() end
end

function NameplatesOnHover_Toggle()
    if not db then return end
    ns.SetEnabled(not db.enabled)
    print(PREFIX .. (db.enabled and "|cff66ff66on|r" or "|cffff6666off|r"))
end

-- /noh debug: what the add-on sees right now.
function ns.Debug()
    local okName, name = pcall(UnitName, "mouseover")
    local lines = {
        ("on: %s, active here: %s, modifier held: %s"):format(
            tostring(db.enabled), tostring(IsActive()), tostring(IsModifierHeld())),
        ("unit under the mouse: %s (%s), type: %s, in the world: %s"):format(
            tostring(Bool(UnitExists, "mouseover")), okName and not IsSecret(name) and tostring(name) or "?",
            tostring(SafeClassify("mouseover")), tostring(MouseOverWorld())),
        ("its nameplate exists: %s, hovering reveals it: %s, at the cursor: %s"):format(
            tostring(hover.plate ~= nil), tostring(hover.reveal == true), tostring(hover.atCursor == true)),
        "mouse is over: " .. ns.DescribeMouseFocus(),
        "ForeverUI tooltip: " .. ns.DescribeTooltip(),
        "your target: " .. ns.DescribeTargetGlow(),
    }
    for _, line in ipairs(ns.DescribeFriendlyPlates()) do lines[#lines + 1] = line end
    for _, line in ipairs(lines) do print(PREFIX .. line) end
end

---------------------------------------------------------------------------
-- ForeverUI's tooltip at the cursor
---------------------------------------------------------------------------

-- ForeverUI can put the game's tooltip at the cursor ("Where they show: At the cursor"). For a
-- unit in the world that lands on top of NOH's plate, so while NOH is on, that tooltip is
-- hidden. Unit frames, items, spells and the rest keep theirs, and so does the game's corner.
local function ForeverUITooltipAtCursor()
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" then return false end
    local isRunning = fui.ModuleRunning or fui.IsModuleEnabled
    if type(isRunning) ~= "function" then return false end
    local okRun, running = pcall(isRunning, "Tooltips")
    if not okRun or not running then return false end
    local modules = type(fui.db) == "table" and fui.db.modules
    local settings = type(modules) == "table" and modules.Tooltips
    return type(settings) == "table" and settings.anchor == "cursor"
end
ns.ForeverUITooltipAtCursor = ForeverUITooltipAtCursor -- the settings page explains it

-- Whether the tooltip is one to hide, and why (for /noh debug). It is for the unit under the
-- mouse in the 3D world: the game anchors those to UIParent, and ForeverUI keeps that owner
-- when it moves them to the cursor. The tooltip may not know its unit yet when it first
-- shows, so a unit under the mouse is enough.
local function TooltipVerdict(tooltip)
    if not (db and db.enabled) then return false, "left alone: NOH is off" end
    if not ForeverUITooltipAtCursor() then return false, "left alone: ForeverUI's tooltips aren't at the cursor" end
    local okOwner, owner = pcall(tooltip.GetOwner, tooltip)
    if not okOwner or owner ~= UIParent then return false, "left alone: not a tooltip for the world" end
    local okUnit, _, unit = pcall(tooltip.GetUnit, tooltip)
    local hasUnit = okUnit and (IsSecret(unit) or unit ~= nil)
    if not hasUnit and Bool(UnitExists, "mouseover") ~= true then return false, "left alone: not for a unit" end
    if not MouseOverWorld() then return false, "left alone: the mouse isn't over the world" end
    return true, "hidden"
end

-- What NOH last decided about a world tooltip that was showing, for /noh debug.
local lastVerdict, lastVerdictTime

-- Hides ForeverUI's tooltip if it is one to hide. Called whenever it shows, whenever it is
-- filled with a unit, and from the polling loop: the game can refill a tooltip that is already
-- open (moving straight to another unit, or back onto one while its tooltip fades), and then
-- it never "shows", so no single moment catches every case.
local function CheckTooltip(tooltip)
    if tooltip ~= GameTooltip or not tooltip:IsShown() then return end
    local hide, reason = TooltipVerdict(tooltip)
    lastVerdict, lastVerdictTime = reason, GetTime()
    if hide then tooltip:Hide() end
end

-- /noh debug: what NOH last decided about ForeverUI's tooltip, and how long ago.
function ns.DescribeTooltip()
    if not lastVerdict then return "nothing checked yet" end
    return ("%s (%.1f s ago)"):format(lastVerdict, GetTime() - lastVerdictTime)
end

local function HookTooltip()
    -- Hooks rather than writing onto GameTooltip, to keep it free of taint.
    GameTooltip:HookScript("OnShow", CheckTooltip)
    local unitType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and unitType then
        pcall(TooltipDataProcessor.AddTooltipPostCall, unitType, CheckTooltip)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = type(dst[k]) == "table" and dst[k] or {}
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

local function LoadSettings()
    local saved = NameplatesOnHoverDB or {}
    if saved.version ~= DB_VERSION then
        -- Settings from earlier versions that no longer exist.
        saved.showTarget, saved.manageCVars, saved.lastDebug = nil, nil, nil
        saved.version = DB_VERSION
    end
    -- A /noh dumpplate recording only needs to reach disk once; don't carry it around. A /noh
    -- probe result stays until the next probe or /noh reset, so a second /reload doesn't lose it.
    saved.plateDump = nil
    -- Modifier-key overrides existed briefly; they are gone.
    saved.modifierShowsAll, saved.ignoreWithModifier = nil, nil
    -- The group line under the plate, and its setting, are gone.
    saved.showGroupLabels = nil
    -- Which game settings NOH turned on used to be kept for one only. Friendly player nameplates count
    -- as NOH's while Always On is ticked: unticking it has always undone them.
    if type(saved.turnedOn) ~= "table" then
        saved.turnedOn = {}
        if saved.turnedOnShowAll then saved.turnedOn.nameplateShowAll = true end
        if saved.alwaysOn or saved.onlyGroups then saved.turnedOn.nameplateShowFriendlyPlayers = true end
    end
    saved.turnedOnShowAll = nil
    -- Until 2026-12-19 those were on exactly while NOH was.
    if saved.applied == nil then saved.applied = saved.enabled ~= false and next(saved.turnedOn) ~= nil end
    -- Ignored > Towns (anywhere resting) became Cities (the major ones).
    if saved.disableInCity == nil then saved.disableInCity = saved.disableInTown end
    saved.disableInTown = nil
    saved.disableInCombat = nil -- Ignored > Combat became a combat icon for each unit type
    -- One modifier key ("NONE", "SHIFT"...) became a set of them.
    if saved.modifier ~= nil then
        if type(saved.modifiers) ~= "table" then saved.modifiers = {} end
        if saved.modifier ~= "NONE" then saved.modifiers[saved.modifier] = true end
        saved.modifier = nil
    end
    -- Your own character was an option once; the game never reports it as hovered.
    if type(saved.categories) == "table" then saved.categories.self = nil end
    -- The first Always On (and the per-group reveal choices before it) changed the game's settings
    -- by itself. Today's is a new choice (alwaysOn), so the old one isn't carried over.
    if saved.onlyGroups then saved.alwaysOn = true end -- its name for part of 2026-12-19
    saved.onlyGroups = nil
    saved.revealAlways, saved.friendsMode, saved.revealModes = nil, nil, nil
    -- People Win / Places Win (Override Behavior) is gone: Ignored places always win.
    saved.peopleWin = nil
    -- Raid Subgroup ("raid") was merged into Party Members ("party") on 2026-12-18: Party
    -- Members is ticked if either was, and its sparkle is on if either one's was.
    for _, set in ipairs({ "relationships", "sparkles" }) do
        local values = saved[set]
        if type(values) == "table" then
            if values.raid then values.party = true end
            values.raid = nil
        end
    end
    if type(saved.sparkleOrder) == "table" then
        for i = #saved.sparkleOrder, 1, -1 do
            if saved.sparkleOrder[i] == "raid" then table.remove(saved.sparkleOrder, i) end
        end
    end
    NameplatesOnHoverDB = CopyDefaults(ns.DEFAULTS, saved)
    return NameplatesOnHoverDB
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("CVAR_UPDATE") -- the colour-blind settings change the glow colours (ns.GlowColor)
-- The adjustable item-quality colours (used for the glows with colour-blind settings on); these
-- events may not exist on every client, so a failure to register is ignored.
pcall(events.RegisterEvent, events, "COLOR_OVERRIDE_UPDATED")
pcall(events.RegisterEvent, events, "COLOR_OVERRIDES_RESET")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        events:UnregisterEvent("ADDON_LOADED")
        local ok, err = pcall(function()
            db = LoadSettings()
            ns.db = db
            MovePendingErrors()
            TidySparkleOrder()
            ns.CreateOptions()
            ns.CreateMinimapButton()
            HookTooltip()
            -- A probe cut short by a crash or disconnect left settings switched on.
            ns.RestoreProbeSettings()
            ns.RestoreOldSettings()
        end)
        if ok then
            print(PREFIX .. "|cff66ff66Loaded v" .. ns.VERSION .. "|r (" .. (db.enabled and "on" or "off")
                .. "). /noh for settings, /noh toggle to switch on or off.")
        else
            print(PREFIX .. "|cffff6666Failed to load v" .. ns.VERSION .. ":|r " .. tostring(err))
            if ns.IsTesterBuild() then pcall(KeepError, "load failed: " .. tostring(err)) end
        end
    elseif event == "COLOR_OVERRIDE_UPDATED" or event == "COLOR_OVERRIDES_RESET" then
        if db and ns.RefreshOptions then pcall(ns.RefreshOptions) end
    elseif event == "CVAR_UPDATE" then
        -- Only the colour-blind settings matter here: repaint the settings page (its sparkle
        -- buttons and previews); plates pick the new colours up on their next check.
        local name = type(arg1) == "string" and arg1:lower() or ""
        if name:find("colorblind") and db and ns.RefreshOptions then pcall(ns.RefreshOptions) end
    else
        if event == "UPDATE_MOUSEOVER_UNIT" then mouseoverFromUI = false end
        if event == "PLAYER_ENTERING_WORLD" then ns.SettleSettings() end
        if event == "PLAYER_REGEN_ENABLED" and db then
            if db.probeRestore and not ns.IsProbing() then ns.RestoreProbeSettings() end
            ns.RestoreOldSettings()
            ns.SyncSettings()
        end
        ns.Refresh()
    end
end)

-- There is no event for the mouse leaving a unit, so poll while the game runs.
local elapsedSinceUpdate = 0
events:SetScript("OnUpdate", function(_, elapsed)
    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    if elapsedSinceUpdate >= UPDATE_INTERVAL then
        elapsedSinceUpdate = 0
        ns.Refresh()
        CheckTooltip(GameTooltip)
    end
end)

---------------------------------------------------------------------------
-- Recording the game's nameplate
---------------------------------------------------------------------------

-- /noh dumpplate: records how the game builds one of its own nameplates (frames, textures,
-- fonts, sizes, anchors) into NameplatesOnHoverDB.plateDump, written to disk on /reload. Used
-- to make the Blizzard-look hover plate match the real thing. Only reads; changes nothing.

local MAX_DEPTH = 5
local dumpFailures = 0 -- parts of the last recording that couldn't be read
local DumpPart

local function Safe(fn, ...)
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
end

-- Any value as text for the recording. A secret value stays secret when turned into text, and a
-- secret line can't be joined into the report (or read at all), so secrets are written as "secret".
local function Str(value)
    if ns.IsSecret(value) then return "secret" end
    return tostring(value)
end

local function Num(value)
    if type(value) ~= "number" or ns.IsSecret(value) then return Str(value) end
    return ("%.2f"):format(value)
end

local function Name(object)
    if not object then return "nil" end
    return Str(Safe(object.GetDebugName, object) or Safe(object.GetName, object) or object)
end

local function Points(region)
    local out = {}
    -- The game keeps some plates' anchor count secret; a secret can't be a loop limit.
    local count = Safe(region.GetNumPoints, region)
    if type(count) ~= "number" or ns.IsSecret(count) then return "(anchors secret)" end
    for i = 1, count do
        local point, relativeTo, relativePoint, x, y = Safe(region.GetPoint, region, i)
        out[#out + 1] = ("%s>%s:%s(%s,%s)"):format(Str(point), Name(relativeTo),
            Str(relativePoint), Num(x), Num(y))
    end
    return table.concat(out, " ")
end

-- The names a frame gives its children and regions (its parentKeys), so the dump says
-- "healthBar" rather than just "a StatusBar".
local function KeysOf(frame)
    local keys = {}
    for key, value in pairs(frame) do
        if type(key) == "string" and type(value) == "table" and type(rawget(value, 0)) == "userdata" then
            keys[value] = key
        end
    end
    return keys
end

local function DumpRegion(lines, indent, key, region)
    local kind = Safe(region.GetObjectType, region) or "?"
    local base = ("%s%s [%s] shown=%s size=%sx%s layer=%s at %s"):format(indent, key or "-", kind,
        Str(Safe(region.IsShown, region)), Num(Safe(region.GetWidth, region)),
        Num(Safe(region.GetHeight, region)), Str(Safe(region.GetDrawLayer, region)), Points(region))
    if kind == "Texture" then
        local r, g, b, a = Safe(region.GetVertexColor, region)
        local l, t, rr, bb = Safe(region.GetTexCoord, region)
        base = base .. (" atlas=%s file=%s coords=%s,%s,%s,%s color=%s,%s,%s,%s blend=%s"):format(
            Str(Safe(region.GetAtlas, region)), Str(Safe(region.GetTexture, region)),
            Num(l), Num(t), Num(rr), Num(bb), Num(r), Num(g), Num(b), Num(a),
            Str(Safe(region.GetBlendMode, region)))
    elseif kind == "FontString" then
        local file, size, flags = Safe(region.GetFont, region)
        local r, g, b = Safe(region.GetTextColor, region)
        local text = Safe(region.GetText, region)
        base = base .. (" font=%s size=%s flags=%s color=%s,%s,%s fontObject=%s justify=%s text=%s"):format(
            Str(file), Num(size), Str(flags), Num(r), Num(g), Num(b),
            Name(Safe(region.GetFontObject, region)), Str(Safe(region.GetJustifyH, region)),
            ns.IsSecret(text) and "secret" or Str(text))
    end
    lines[#lines + 1] = base
end

-- One region or frame of the dump. A part that can't be read (a value the game keeps secret, say)
-- gets a line saying why instead of stopping the whole recording.
function DumpPart(lines, indent, dump, key, object, ...)
    local ok, err = pcall(dump, lines, indent, key, object, ...)
    if not ok then
        lines[#lines + 1] = ("%s%s (couldn't be read: %s)"):format(indent, Str(key or "-"), Str(err))
        dumpFailures = dumpFailures + 1
    end
end

local function DumpFrame(lines, indent, key, frame, depth)
    if Safe(frame.IsForbidden, frame) then
        lines[#lines + 1] = indent .. (key or "-") .. " (protected, can't be read)"
        return
    end
    local kind = Safe(frame.GetObjectType, frame) or "?"
    local line = ("%s%s [%s] %s shown=%s size=%sx%s scale=%s alpha=%s level=%s at %s"):format(indent,
        key or "-", kind, Name(frame), Str(Safe(frame.IsShown, frame)), Num(Safe(frame.GetWidth, frame)),
        Num(Safe(frame.GetHeight, frame)), Num(Safe(frame.GetScale, frame)), Num(Safe(frame.GetAlpha, frame)),
        Str(Safe(frame.GetFrameLevel, frame)), Points(frame))
    if kind == "StatusBar" then
        local texture = Safe(frame.GetStatusBarTexture, frame)
        local r, g, b = Safe(frame.GetStatusBarColor, frame)
        line = line .. (" barTexture=%s barAtlas=%s barColor=%s,%s,%s"):format(
            Str(texture and Safe(texture.GetTexture, texture)),
            Str(texture and Safe(texture.GetAtlas, texture)), Num(r), Num(g), Num(b))
    end
    lines[#lines + 1] = line
    if depth >= MAX_DEPTH then return end

    local okKeys, keys = pcall(KeysOf, frame)
    if not okKeys then keys = {} end
    local inner = indent .. "  "
    local okRegions, regions = pcall(function() return { frame:GetRegions() } end)
    for _, region in ipairs(okRegions and regions or {}) do
        DumpPart(lines, inner, DumpRegion, keys[region], region)
    end
    local okChildren, children = pcall(function() return { frame:GetChildren() } end)
    for _, child in ipairs(okChildren and children or {}) do
        DumpPart(lines, inner, DumpFrame, keys[child], child, depth + 1)
    end
end

-- Your target's plate if it has one, otherwise the first plate the game will let us read.
local function FindPlate()
    local plate = Safe(C_NamePlate.GetNamePlateForUnit, "target")
    if plate then return plate, "target" end
    for _, candidate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        local frame = rawget(candidate, "UnitFrame")
        local unit = rawget(candidate, "namePlateUnitToken") or (frame and rawget(frame, "unit"))
        return candidate, unit or "player"
    end
end

function ns.DumpPlate()
    local prefix = "|cff66ccffNameplates on Hover:|r "
    local plate, unit = FindPlate()
    if not plate then
        print(prefix .. "the game isn't drawing any nameplates right now, so there's nothing to read. Stand near"
            .. " a unit whose game nameplate is showing (an enemy usually works) and try again.")
        return
    end
    local okName, name = pcall(UnitName, unit)
    local lines = {
        date("%Y-%m-%d %H:%M:%S"),
        ("unit: %s (%s)"):format(unit, okName and not ns.IsSecret(name) and Str(name) or "?"),
        "UIParent scale: " .. Num(UIParent:GetEffectiveScale()),
    }
    dumpFailures = 0
    DumpPart(lines, "", DumpFrame, "nameplate", plate, 0)
    ns.db.plateDump = lines
    print(prefix .. ("recorded the nameplate of %s (%d lines%s). Report a Problem (/noh, Testers) includes it.")
        :format(okName and not ns.IsSecret(name) and Str(name) or unit, #lines,
            dumpFailures > 0 and (", " .. dumpFailures .. " parts couldn't be read") or ""))
end

---------------------------------------------------------------------------
-- Probing friendly nameplates
---------------------------------------------------------------------------

-- /noh probe: a test for lighting up a whole group from one hover. NOH would let the game make
-- friendly plates, hide them, and use them only as screen positions. This checks whether that can
-- work here: it switches friendly plates on for a moment (then Always Show Nameplates too, if it's
-- off), counts the plates it can read for each group, and puts both settings back. Out of combat
-- only; the game won't change nameplate settings in combat. The results go to chat and to
-- NameplatesOnHoverDB.probeResult, written to disk on /reload.

local PROBE_CVARS = { "nameplateShowFriends", "nameplateShowAll", "nameplateShowOnlyNameForFriendlyPlayerUnits" }
local PROBE_LOOKUPS = {
    "nameplateShowFriends", "nameplateShowFriendlyPlayers", "nameplateShowFriendlyNPCs", "nameplateShowFriendlyNpcs",
    "nameplateShowEnemies", "nameplateShowAll", "nameplateShowOnlyNameForFriendlyPlayerUnits",
    "nameplateMinAlpha", "nameplateMaxAlpha", "nameplateSelectedAlpha", "nameplateNotSelectedAlpha",
    "nameplateOccludedAlphaMult",
}
local PROBE_WAIT = 0.6 -- seconds for the game to make the plates after a setting changes
local PROBE_NAMES = 12 -- the most names listed per step
local probing = false

function ns.IsProbing() return probing end

local function ReadCVar(cvar)
    local ok, value = pcall(GetCVar, cvar)
    if ok and not IsSecret(value) then return value end
end

local function WriteCVar(cvar, value)
    local ok = pcall(SetCVar, cvar, value)
    return ok and ReadCVar(cvar) == value
end

-- Puts back the settings saved under db[key] before they were changed. They're saved in the DB
-- first, so a crash or a disconnect is undone on the next load. In combat the game refuses, so
-- it waits.
local function RestoreSaved(key)
    local saved = db and db[key]
    if type(saved) ~= "table" then return true end
    if InCombatLockdown() then return false end
    local done = true
    for cvar, value in pairs(saved) do
        if ReadCVar(cvar) == value or WriteCVar(cvar, value) then
            saved[cvar] = nil
        else
            done = false
        end
    end
    if done then db[key] = nil end
    return done
end

function ns.RestoreProbeSettings() return RestoreSaved("probeRestore") end
-- Until 2026-12-18 NOH switched Always Show Nameplates on for Groups, saving the player's own
-- values here. If that version never got to put them back (a crash), this does, once.
function ns.RestoreOldSettings() return RestoreSaved("trackerRestore") end

-- The game settings NOH's features need before there are nameplates to reveal, each with what needs
-- it: unit types under Reveal For, "group" (Group Focus), or "any" of them. sub: one of several that
-- together cover a type. minor: only for the game's minor units ("minus", such as many low-level
-- animals), so it being off doesn't mean the type is (ForeverUI turns it off). NOH turns them on by itself (Sync, below) and remembers which in
-- db.turnedOn, so it can put them back when it steps aside. Settings this client doesn't have read as
-- nil and are skipped.
local HOVER_SETTINGS = {
    { cvar = "nameplateShowAll", name = "Always Show Nameplates", any = true, group = true },
    { cvar = "nameplateShowFriendlyPlayers", name = "Friendly Player Nameplates", friendlyPlayer = true,
      friendlyPet = true, group = true },
    { cvar = "nameplateShowFriendlyPlayerPets", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyPlayerMinions", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyPlayerGuardians", name = "nameplates for friendly pets and minions", friendlyPet = true, sub = true },
    { cvar = "nameplateShowFriendlyNpcs", name = "nameplates for friendly NPCs", friendlyNPC = true },
    { cvar = "nameplateShowEnemies", name = "nameplates for enemies", neutralNPC = true, enemyPlayer = true,
      enemyPet = true, enemyNPC = true },
    { cvar = "nameplateShowEnemyMinus", name = "nameplates for minor enemies", neutralNPC = true, enemyNPC = true, minor = true },
    { cvar = "nameplateShowEnemyPets", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
    { cvar = "nameplateShowEnemyMinions", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
    { cvar = "nameplateShowEnemyGuardians", name = "nameplates for enemy pets and minions", enemyPet = true, sub = true },
}

-- For Report a Problem: each setting's value now.
function ns.GameSettingsLine()
    local parts = {}
    for _, info in ipairs(HOVER_SETTINGS) do
        parts[#parts + 1] = info.cvar:gsub("^nameplateShow", "") .. " " .. tostring(ReadCVar(info.cvar))
    end
    for _, name in ipairs({ "FriendlyPlayerName", "FriendlyPetName", "EnemyPlayerName", "EnemyPetName", "NPC",
        "HostleNPC", "InteractiveNPC", "FriendlySpecialNPCName", "NonCombatCreatureName", "ForceHideMinus" }) do
        parts[#parts + 1] = "name " .. name .. " " .. tostring(ReadCVar("UnitName" .. name))
    end
    parts[#parts + 1] = "distance " .. tostring(ReadCVar("nameplateMaxDistance"))
    return table.concat(parts, ", ")
end

function ns.AnyGroupTicked()
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if db.relationships[info.key] then return true end
    end
    return false
end

-- Always On only counts while a group is ticked (unticking the last one unticks it: ns.SetGroup).
local function AlwaysOnWanted()
    return IsActive() and db.alwaysOn and ns.AnyGroupTicked()
end

-- db.applied: the settings in db.turnedOn are on now. They're off while NOH steps aside (it's off, or
--   the player is in an Ignored context).
-- db.leftOff: settings the player turned off; NOH leaves them until they tick the type again or click
--   Fix Now.
-- db.autoUnticked: types unticked because the player turned their setting off, for Fix Now.
local SETTLE_TIME = 1    -- seconds after a loading screen before NOH touches or watches the settings:
                         -- the game may not know yet where you are, and ForeverUI writes its own
local UNHIDE_DELAY = 0.3 -- seconds for the game to take nameplates away after a setting goes off
local settledAt          -- when that time is up; nil before the first loading screen ends
local checkAll = true    -- the next Sync turns on what's missing even if nothing else changed
local unhideAt = 0       -- what NOH was hiding stays hidden until then
local lastSettings = {}  -- each setting's value when last looked at
local toldRefused = {}

local function Settled()
    return settledAt ~= nil and GetTime() >= settledAt and not probing
        and not db.probeRestore and not db.trackerRestore
end

-- Turns on those that wanted(info) picks and that are off, and remembers it did.
local function TurnOn(wanted)
    local refused = {}
    for _, info in ipairs(HOVER_SETTINGS) do
        if wanted(info) and not db.leftOff[info.cvar] and ReadCVar(info.cvar) == "0" then
            if WriteCVar(info.cvar, "1") then
                db.turnedOn[info.cvar] = true
            elseif not toldRefused[info.cvar] then
                toldRefused[info.cvar] = true
                refused[#refused + 1] = info.name
            end
        end
        lastSettings[info.cvar] = ReadCVar(info.cvar)
    end
    if #refused > 0 then
        print(PREFIX .. "|cffff6666the game didn't accept the change to " .. table.concat(refused, " and ")
            .. ".|r Try it in the game's own nameplate options.")
    end
end

-- Whether anything ticked needs the setting.
local function Needed(info)
    local group = ns.AnyGroupTicked()
    if info.group and group then return true end
    for _, category in ipairs(ns.CATEGORIES) do
        if db.categories[category.key] and (info.any or info[category.key]) then return true end
    end
    return false
end

-- Turns the settings NOH needs on when it starts working, and puts the player's own back when it steps
-- aside. The game refuses changes in combat, so then it waits; the timer below tries again.
local function Sync()
    if not Settled() or InCombatLockdown() then return end
    -- ForeverUI turns these on from its own rules at every login and reload, so the ones the player turned
    -- off are turned off again.
    if checkAll and db.enabled and ns.ForeverUINameplates() then
        for cvar in pairs(db.leftOff) do
            if ReadCVar(cvar) ~= "0" then WriteCVar(cvar, "0") end
            lastSettings[cvar] = ReadCVar(cvar)
        end
    end
    local want = IsActive()
    if want == db.applied and not (want and checkAll) then
        checkAll = false
        return
    end
    checkAll = false
    if want then
        db.applied = true
        TurnOn(Needed)
        return
    end
    for _, info in ipairs(HOVER_SETTINGS) do
        if db.turnedOn[info.cvar] then
            WriteCVar(info.cvar, "0")
            lastSettings[info.cvar] = ReadCVar(info.cvar)
        end
    end
    db.applied = false
    unhideAt = GetTime() + UNHIDE_DELAY
end

-- How far away nameplates appear (nameplateMaxDistance), the user's design: the game's default in major
-- cities, dungeons and raids, where the game's 40 nameplates run out, and the farthest everywhere else.
-- The player's own comes back when NOH steps aside. While ForeverUI draws the nameplates the distance is
-- its setting, so it's left alone. Written only when the place calls for a different one, so a change the
-- player makes themselves lasts until then. Run by the timer below.
local DISTANCE = { cvar = "nameplateMaxDistance", farthest = 100, fallback = 41, interval = 1 } -- 100: the top of ForeverUI's slider
function DISTANCE.Default()
    local getDefault = (C_CVar and C_CVar.GetCVarDefault) or GetCVarDefault
    return tonumber(getDefault and Safe(getDefault, DISTANCE.cvar)) or DISTANCE.fallback
end

function DISTANCE.Restore()
    local me = PlainString(Safe(UnitGUID, "player"))
    local was = me and db.distanceWas[me]
    DISTANCE.set = nil
    if not was then return end
    db.distanceWas[me] = nil
    local now = tonumber(ReadCVar(DISTANCE.cvar))
    if now == DISTANCE.farthest or now == DISTANCE.Default() then pcall(SetCVar, DISTANCE.cvar, tostring(was)) end
end

function DISTANCE.Update()
    if GetTime() < (DISTANCE.nextCheck or 0) or not Settled() or InCombatLockdown() then return end
    DISTANCE.nextCheck = GetTime() + DISTANCE.interval
    local me, now = PlainString(Safe(UnitGUID, "player")), tonumber(ReadCVar(DISTANCE.cvar))
    if not me or not now then return end
    if ns.ForeverUIPlatesOn and Safe(ns.ForeverUIPlatesOn) then
        db.distanceWas[me], DISTANCE.set = nil, nil
        return
    end
    if not IsActive() then return DISTANCE.Restore() end
    local _, instance = IsInInstance()
    local crowded = instance == "party" or instance == "raid" or InCity()
    local want = crowded and DISTANCE.Default() or DISTANCE.farthest
    if want == DISTANCE.set then return end
    -- Already at the farthest: left over from ForeverUI, most likely, so the default counts as the player's.
    db.distanceWas[me] = db.distanceWas[me] or (now < DISTANCE.farthest and now or DISTANCE.Default())
    DISTANCE.set = want
    if now ~= want then pcall(SetCVar, DISTANCE.cvar, tostring(want)) end
end

-- NOH has stepped aside, but the settings it turned on aren't off yet (combat), or only just.
local function SteppingAside()
    return not IsActive() and (db.applied or GetTime() < unhideAt)
end

-- The game has none of a type's nameplates on: the setting over all of them is off, or every one of
-- its sub-settings is.
local function TypeIsOff(key)
    local subs, subsOn = 0, 0
    for _, info in ipairs(HOVER_SETTINGS) do
        local value = info[key] and not info.minor and ReadCVar(info.cvar)
        if value and info.sub then
            subs = subs + 1
            if value ~= "0" then subsOn = subsOn + 1 end
        elseif value == "0" then
            return true
        end
    end
    return subs > 0 and subsOn == 0
end

-- Notices when the player (or another add-on) changes one of the settings during play: from then on
-- it's their choice, not NOH's. Turned off, the types it covers are unticked under Reveal For, and if
-- Group Focus needs it a chat message says so, once. Run by the timer, before Sync.
local function WatchSettings()
    if not Settled() or checkAll then return end
    local lost, unticked = {}, false
    for _, info in ipairs(HOVER_SETTINGS) do
        local cvar = info.cvar
        local value, last = ReadCVar(cvar), lastSettings[cvar]
        lastSettings[cvar] = value
        if value and last and (value == "0") ~= (last == "0") then
            db.turnedOn[cvar] = nil
            db.leftOff[cvar] = value == "0" or nil
            for _, category in ipairs(ns.CATEGORIES) do
                local key = category.key
                if info.minor then
                    break -- says nothing about the whole type
                elseif info[key] and value ~= "0" then
                    db.autoUnticked[key] = nil
                elseif info[key] and db.categories[key] and TypeIsOff(key) then
                    db.categories[key] = false
                    db.autoUnticked[key] = true
                    unticked = true
                end
            end
            if value == "0" and info.group and IsActive() and ns.AnyGroupTicked() then lost[#lost + 1] = info.name end
        end
    end
    if unticked and ns.RefreshOptions then ns.RefreshOptions() end
    if #lost > 0 then
        print(PREFIX .. "|cffffd100the game's " .. table.concat(lost, " and ") .. (#lost > 1 and " are" or " is")
            .. " now off,|r so Group Focus can't show your groups' nameplates. To turn "
            .. (#lost > 1 and "them" or "it") .. " back on, type /noh and click Fix Now.")
    end
end

-- What keeps Group Focus from working: the names of the settings it needs that are off. Empty while no
-- group is ticked, and while NOH has stepped aside (they're meant to be off then).
-- onlyAlwaysOn: only if Always On is ticked.
function ns.Conflicts(onlyAlwaysOn)
    local names = {}
    if not db or not db.applied or not Settled() or not IsActive() or not ns.AnyGroupTicked()
        or (onlyAlwaysOn and not db.alwaysOn) then
        return names
    end
    for _, info in ipairs(HOVER_SETTINGS) do
        if info.group and ReadCVar(info.cvar) == "0" then names[#names + 1] = info.name end
    end
    return names
end

-- The player asked for these after all, so NOH no longer leaves them off. Turned on now if NOH is
-- working; otherwise when it next does.
local function AskFor(wanted)
    db.trackerRestore = nil -- the player's new choice replaces anything still waiting to be put back
    for _, info in ipairs(HOVER_SETTINGS) do
        if wanted(info) then
            db.leftOff[info.cvar] = nil
            toldRefused[info.cvar] = nil
        end
    end
    if db.applied and IsActive() and not InCombatLockdown() then TurnOn(wanted) end
end

local function GroupNeeds(info) return info.group end

-- The Fix Now button. The types that turning a setting off had unticked are ticked again, so the
-- nameplates coming back stay hidden until hovered.
function ns.FixConflicts()
    if InCombatLockdown() then return end -- the page is locked then anyway
    AskFor(GroupNeeds)
    for _, info in ipairs(HOVER_SETTINGS) do
        for key in pairs(db.categories) do
            if info.group and info[key] and db.autoUnticked[key] and not TypeIsOff(key) then
                db.categories[key] = true
                db.autoUnticked[key] = nil
            end
        end
    end
    ns.MarkPlates()
end

-- A Reveal For checkbox. Ticking it turns the type's nameplates on in the game; unticking it leaves
-- the game's settings alone.
function ns.SetType(key, on)
    db.categories[key] = on and true or false
    db.autoUnticked[key] = nil
    if on then AskFor(function(info) return info.any or info[key] end) end
    ns.MarkPlates()
end

-- A type's combat icon. On: NOH works in combat for it.
function ns.SetCombat(key, on)
    db.combat[key] = on and true or false
    ns.MarkPlates()
end

-- The Always On checkbox. Ticking it turns on the game settings it needs; unticking it leaves them.
function ns.SetAlwaysOn(on)
    db.alwaysOn = on and true or false
    if db.alwaysOn then AskFor(GroupNeeds) end
    ns.MarkPlates()
end

-- A group's checkbox. Always On can't be on with no group ticked.
function ns.SetGroup(key, on)
    db.relationships[key] = on and true or false
    if not ns.AnyGroupTicked() then db.alwaysOn = false end
    ns.MarkPlates()
end

ns.SyncSettings = Sync

-- After a loading screen (PLAYER_ENTERING_WORLD).
function ns.SettleSettings()
    settledAt = GetTime() + SETTLE_TIME
    lastSettings = {} -- whatever changed meanwhile wasn't a choice made during play
    checkAll = true
end

-- /noh reset: the player's own game settings back, before NOH forgets which those were. (The page
-- reloads next; nothing is turned on again before that.)
function ns.ForgetTurnedOn()
    for cvar in pairs(db.turnedOn) do WriteCVar(cvar, "0") end
    DISTANCE.Restore()
    db.turnedOn = {}
    settledAt = nil
end

-- The nameplate is only out because NOH turned a game setting on: the player's own settings wouldn't
-- show it. With only Always Show Nameplates turned on, an enemy that's fighting keeps its nameplate,
-- as the game shows those without that setting.
local function BroughtOut(unit)
    local mine = db.turnedOn
    if next(mine) == nil then return false end
    local category = SafeClassify(unit)
    for _, info in ipairs(HOVER_SETTINGS) do
        if mine[info.cvar] and category and info[category]
            and (not info.minor or PlainString(Safe(UnitClassification, unit)) == "minus") then
            return true
        end
    end
    return mine.nameplateShowAll == true
        and not (Bool(UnitCanAttack, "player", unit) == true and Bool(UnitAffectingCombat, unit) == true)
end

-- NOH hides this unit's nameplate until it's wanted: its type is ticked, unless it's fighting and the
-- type's combat icon is off. A unit the game won't classify is left alone.
local function HiddenByType(unit)
    local category = SafeClassify(unit)
    if not category or not db.categories[category] then return false end
    if db.combat[category] then return true end
    local fighting = Bool(UnitAffectingCombat, unit)
    if fighting == nil then fighting = InCombatLockdown() end -- the game won't say: go by you
    return not fighting
end

-- While probing, every plate the probe brings out is drawn invisible (alpha 0), so switching the
-- settings doesn't flash every nearby plate on screen. It's also the trick the real feature would
-- rely on, so the counts report whether it held. Plates already on screen are left alone.
-- The game sets the alpha of its base plate frame itself every frame (setting it to 0 didn't
-- hold: 37 of 40 plates still showed on 2026-12-17), so what's hidden is what's drawn inside
-- it: the game's own plate (UnitFrame) and ForeverUI's (foreverPlate). Their owners set their
-- alpha too (ForeverUI fades plates), so a hook on SetAlpha notes the alpha they wanted and puts
-- it back to 0, and it's reapplied every frame as well. The wanted alphas come back a moment
-- after the settings, once the game has taken the extra plates away.
local keepShown, hiddenAlpha = {}, {}
local hookedAlpha = setmetatable({}, { __mode = "k" })
local settingZero = false
local hider = CreateFrame("Frame")
hider:Hide()

local function ZeroAlpha(frame)
    settingZero = true
    pcall(frame.SetAlpha, frame, 0)
    settingZero = false
end

-- Hooks can't be removed, so this does nothing unless the frame is hidden right now.
local function OnSetAlpha(frame, alpha)
    if settingZero or hiddenAlpha[frame] == nil then return end
    hiddenAlpha[frame] = alpha
    ZeroAlpha(frame)
end

local function HideFrame(frame)
    if not frame or Safe(frame.IsForbidden, frame) then return end
    if hiddenAlpha[frame] == nil then hiddenAlpha[frame] = Safe(frame.GetAlpha, frame) or 1 end
    if not hookedAlpha[frame] then
        hookedAlpha[frame] = true
        pcall(hooksecurefunc, frame, "SetAlpha", OnSetAlpha)
    end
    ZeroAlpha(frame)
end

local function UnhideFrame(frame)
    local alpha = frame and hiddenAlpha[frame]
    if alpha == nil then return end
    hiddenAlpha[frame] = nil
    pcall(frame.SetAlpha, frame, alpha)
end

local function PlateUnit(plate)
    local frame = rawget(plate, "UnitFrame")
    return rawget(plate, "namePlateUnitToken") or (frame and not (frame.IsForbidden and frame:IsForbidden())
        and rawget(frame, "unit"))
end

local function IsFriendlyPlayer(unit)
    return unit and Bool(UnitIsPlayer, unit) == true and Bool(UnitIsFriend, "player", unit) == true
        and Bool(UnitIsUnit, unit, "player") ~= true
end

-- A friendly player's plate is left showing when it's only their name, which takes the place of
-- the name over their head. The game's plate is names-only through the probe's setting;
-- ForeverUI's only with its own "names only" choice, so a full ForeverUI plate is still hidden.
local function HidePlate(plate)
    if not plate or keepShown[plate] or Safe(plate.IsForbidden, plate) then return end
    local unitFrame, fuiPlate = rawget(plate, "UnitFrame"), rawget(plate, "foreverPlate")
    if IsFriendlyPlayer(PlateUnit(plate)) then
        UnhideFrame(unitFrame)
        if fuiPlate and not rawget(fuiPlate, "nameOnly") then HideFrame(fuiPlate) else UnhideFrame(fuiPlate) end
        return
    end
    HideFrame(unitFrame)
    HideFrame(fuiPlate)
end

hider:SetScript("OnEvent", function(_, _, unit)
    HidePlate(Safe(C_NamePlate.GetNamePlateForUnit, unit))
end)
hider:SetScript("OnUpdate", function()
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do HidePlate(plate) end
end)

local function StartHiding()
    wipe(keepShown)
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do keepShown[plate] = true end
    hider:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    hider:Show()
end

local function StopHiding()
    C_Timer.After(UNHIDE_DELAY, function()
        hider:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
        hider:Hide()
        local wanted = hiddenAlpha
        hiddenAlpha = {}
        for frame, alpha in pairs(wanted) do pcall(frame.SetAlpha, frame, alpha) end
        wipe(keepShown)
    end)
end

local function CanBeSeen(frame)
    if not frame or Safe(frame.IsForbidden, frame) then return false end
    local alpha = Safe(frame.GetEffectiveAlpha, frame)
    return Safe(frame.IsVisible, frame) and type(alpha) == "number" and not IsSecret(alpha) and alpha > 0
end

-- Plates the probe brought out that can still be seen, split into friendly players (meant to
-- show, as names) and the rest (meant to be hidden: the hiding didn't hold for these).
local function SeenDespiteHiding()
    local names, others = 0, 0
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        if not keepShown[plate]
                and (CanBeSeen(rawget(plate, "UnitFrame")) or CanBeSeen(rawget(plate, "foreverPlate"))) then
            if IsFriendlyPlayer(PlateUnit(plate)) then names = names + 1 else others = others + 1 end
        end
    end
    return names, others
end

-- Whether ForeverUI is drawing the plates for this probe, and the choices that change what a
-- friendly player's plate looks like.
-- Who could have had a plate, to set the counts against: so a 0 reads as "nobody there" or
-- "there, but missed". Group members "in sight" are close enough for the game to draw them
-- (UnitIsVisible); friends and guildmates can only be placed by zone, from the friends list
-- and guild roster. Anything the game won't say is left out.
local function InThisZone(zone)
    zone = PlainString(zone)
    return zone ~= nil and (zone == Safe(GetRealZoneText) or zone == Safe(GetZoneText))
end

-- Friends online in WoW, and how many of them are in this zone. A Battle.net friend who's also on
-- your character friends list counts twice.
local function CountFriendsOnline()
    local friends, friendsHere = 0, 0
    if C_FriendList and C_FriendList.GetNumFriends then
        for i = 1, Safe(C_FriendList.GetNumFriends) or 0 do
            local info = Safe(C_FriendList.GetFriendInfoByIndex, i)
            if type(info) == "table" and info.connected == true and not IsSecret(info.connected) then
                friends = friends + 1
                if InThisZone(info.area) then friendsHere = friendsHere + 1 end
            end
        end
    end
    -- Battle.net friends playing this game, by their characters' zones.
    if C_BattleNet and C_BattleNet.GetFriendAccountInfo and BNGetNumFriends then
        for i = 1, Safe(BNGetNumFriends) or 0 do
            local info = Safe(C_BattleNet.GetFriendAccountInfo, i)
            local game = type(info) == "table" and type(info.gameAccountInfo) == "table" and info.gameAccountInfo
            if game and game.isOnline == true and not IsSecret(game.isOnline)
                    and PlainString(game.clientProgram) == (BNET_CLIENT_WOW or "WoW") then
                friends = friends + 1
                if InThisZone(game.areaName) then friendsHere = friendsHere + 1 end
            end
        end
    end
    return friends, friendsHere
end

-- Guildmates online (not counting you), and how many of them are in this zone.
local function CountGuildOnline()
    local guild, guildHere = 0, 0
    if Bool(IsInGuild) == true then
        local me = PlainString(Safe(UnitName, "player"))
        for i = 1, Safe(GetNumGuildMembers) or 0 do
            -- pcall rather than Safe: Safe only passes on five values, and online is the ninth.
            local ok, name, _, _, _, _, zone, _, _, online = pcall(GetGuildRosterInfo, i)
            name = ok and PlainString(name)
            if name and not IsSecret(online) and online == true and name:match("^[^%-]+") ~= me then
                guild = guild + 1
                if InThisZone(zone) then guildHere = guildHere + 1 end
            end
        end
    end
    return guild, guildHere
end

local function DescribeWhoIsAround()
    local group, groupInSight, subgroupInSight = 0, 0, 0
    local inRaid = Bool(IsInRaid) == true
    local count = inRaid and (Safe(GetNumGroupMembers) or 0) or 4
    for i = 1, count do
        local unit = (inRaid and "raid" or "party") .. i
        if Bool(UnitExists, unit) == true and Bool(UnitIsUnit, unit, "player") ~= true then
            group = group + 1
            if Bool(UnitIsVisible, unit) == true then groupInSight = groupInSight + 1 end
        end
    end
    for i = 1, 4 do
        if Bool(UnitIsVisible, "party" .. i) == true then subgroupInSight = subgroupInSight + 1 end
    end

    local guild, guildHere = CountGuildOnline()
    local friends, friendsHere = CountFriendsOnline()
    return ("Group %d (%d in sight), Party in sight %d, Guild %d online (%d in this zone), Friends %d online"
        .. " in WoW (%d in this zone)"):format(group, groupInSight, subgroupInSight, guild, guildHere,
        friends, friendsHere)
end

local function DescribeForeverUIPlates()
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" then return "not loaded" end
    local isRunning = fui.ModuleRunning or fui.IsModuleEnabled
    local okRun, running = pcall(isRunning or error, "Nameplates")
    if not okRun then return "loaded, couldn't tell if its nameplates are on" end
    if not running then return "loaded, nameplates off (the game draws them)" end
    local modules = type(fui.db) == "table" and fui.db.modules
    local settings = type(modules) == "table" and type(modules.Nameplates) == "table" and modules.Nameplates or {}
    return ("drawing the nameplates; friendly players: %s, names only: %s"):format(
        tostring(settings.showFriendly), tostring(settings.friendlyNameOnly))
end

-- One line per step: how many plates there are, how many are friendly players, how many of
-- those have a readable screen position, and how many fall in each group.
local function CountPlates(step)
    local readable = Safe(C_NamePlate.GetNamePlates) or {}
    local all = Safe(C_NamePlate.GetNamePlates, true) or readable
    local friendly, positioned, secretPos, fuiShown = 0, 0, 0, 0
    local groups, names = {}, {}
    for _, plate in ipairs(readable) do
        local unit = PlateUnit(plate)
        if IsFriendlyPlayer(unit) then
            friendly = friendly + 1
            -- Reading where a plate is isn't needed to draw at it (anchoring to it works without
            -- that, as ForeverUI does), but it says what the game allows.
            local okPos, x, y = pcall(plate.GetCenter, plate)
            if okPos and (IsSecret(x) or IsSecret(y) or (x and y)) then
                if IsSecret(x) or IsSecret(y) then
                    secretPos = secretPos + 1
                else
                    positioned = positioned + 1
                end
            end
            -- Shown rather than visible: the probe hides the plates it brings out.
            local fuiPlate = rawget(plate, "foreverPlate")
            if fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) then fuiShown = fuiShown + 1 end
            local labels = {}
            for _, info in ipairs(ns.RELATIONSHIPS) do
                if RELATIONSHIP_TESTS[info.key](unit) then
                    groups[info.key] = (groups[info.key] or 0) + 1
                    labels[#labels + 1] = info.short
                end
            end
            if #labels > 0 and #names < PROBE_NAMES then
                local okName, name = pcall(UnitName, unit)
                names[#names + 1] = (okName and PlainString(name) or "?") .. " (" .. table.concat(labels, ", ") .. ")"
            end
        end
    end
    local counts = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do
        counts[#counts + 1] = info.short .. " " .. (groups[info.key] or 0)
    end
    local lines = {
        ("%s: %d plates (%d protected), %d friendly players (position readable %d, secret %d), %d drawn by ForeverUI")
            :format(step, #all, #all - #readable, friendly, positioned, secretPos, fuiShown),
        "    by group: " .. table.concat(counts, ", "),
    }
    if hider:IsShown() then
        lines[#lines + 1] = ("    extra plates showing: %d friendly players (meant to, as names), %d others (meant to be hidden)")
            :format(SeenDespiteHiding())
    end
    if #names > 0 then lines[#lines + 1] = "    " .. table.concat(names, "; ") end
    return lines
end

-- showResults (/noh probe -r): open the results window when it finishes.
function ns.Probe(showResults)
    if probing or hider:IsShown() then
        print(PREFIX .. "a probe is already running.")
        return
    end
    if testSparkle or db.enabled then
        print(PREFIX .. "turn NOH and /noh glow off to probe; they hide nameplates too.")
        return
    end
    if InCombatLockdown() then
        print(PREFIX .. "the game won't change nameplate settings in combat. Try again out of combat.")
        return
    end
    if not ns.RestoreProbeSettings() then
        print(PREFIX .. "|cffff6666couldn't put back the settings from the last probe.|r Try again in a moment.")
        return
    end

    local original = {}
    for _, cvar in ipairs(PROBE_CVARS) do original[cvar] = ReadCVar(cvar) end
    local _, instanceType = IsInInstance()
    local subgroup = 0
    for i = 1, 4 do
        if Bool(UnitExists, "party" .. i) == true then subgroup = subgroup + 1 end
    end
    local lines = {
        date("%Y-%m-%d %H:%M:%S"),
        ("where: %s (%s), resting: %s; group: %d others (%d in your subgroup), raid: %s"):format(
            tostring(Safe(GetZoneText) or "?"), tostring(instanceType), tostring(Bool(IsResting)),
            math.max((Safe(GetNumGroupMembers) or 0) - 1, 0), subgroup, tostring(Bool(IsInRaid))),
        ("settings: Always Show Nameplates %s, friendly players as names %s"):format(
            tostring(original.nameplateShowAll), tostring(original.nameplateShowOnlyNameForFriendlyPlayerUnits)),
    }
    -- nameplateShowFriends doesn't exist on this client (it read as nil on 2026-12-17) and the
    -- client won't list its settings, so these are read by name: which exist, and their values.
    -- The alpha ones matter because setting them to 0 might hide new plates from their very
    -- first frame, which hiding them after they appear can't.
    local found, missing = {}, {}
    for _, cvar in ipairs(PROBE_LOOKUPS) do
        local value = ReadCVar(cvar)
        if value then found[#found + 1] = cvar .. " " .. value else missing[#missing + 1] = cvar end
    end
    lines[#lines + 1] = "ForeverUI: " .. DescribeForeverUIPlates()
    lines[#lines + 1] = "around you: " .. DescribeWhoIsAround()
    lines[#lines + 1] = "settings found: " .. (#found > 0 and table.concat(found, ", ") or "none")
    lines[#lines + 1] = "settings missing: " .. (#missing > 0 and table.concat(missing, ", ") or "none")
    for _, line in ipairs(CountPlates("as you play")) do lines[#lines + 1] = line end

    -- One step: everyone gets a plate, and friendly players' plates are just their names. Run 2
    -- hid every new plate, and the names of everyone nearby vanished with them (a unit with a plate
    -- has no separate name over its head). Names-only plates should look like the usual names,
    -- so only the other plates are hidden.
    local steps = {}
    if original.nameplateShowAll ~= "1" or original.nameplateShowOnlyNameForFriendlyPlayerUnits ~= "1" then
        steps[#steps + 1] = { label = "Always Show Nameplates on, friendly players as names",
            set = { nameplateShowAll = "1", nameplateShowOnlyNameForFriendlyPlayerUnits = "1" } }
    end
    if #steps == 0 then
        lines[#lines + 1] = "both settings are already on, so there was nothing to switch."
    end

    -- Saved before anything changes, so it can always be undone.
    db.probeRestore = {}
    for _, step in ipairs(steps) do
        for cvar in pairs(step.set) do db.probeRestore[cvar] = original[cvar] end
    end

    local function Finish(stopped)
        if stopped then lines[#lines + 1] = "stopped early: " .. stopped end
        local restored = ns.RestoreProbeSettings()
        StopHiding()
        lines[#lines + 1] = restored and "settings put back."
            or "|cffff6666settings not put back yet|r (in combat?); NOH will do it as soon as it can."
        probing = false
        db.probeResult = lines
        -- Just the outcome in chat; the full results are for reading from disk.
        local outcome = stopped and "|cffff6666probe stopped early|r (" .. stopped .. ")"
            or "|cff66ff66probe finished|r"
        print(PREFIX .. outcome .. (restored and "" or ", settings not put back yet")
            .. ". /noh results shows them; /reload writes them to disk.")
        if showResults and ns.ShowResults then ns.ShowResults() end
    end

    local function RunStep(index)
        local step = steps[index]
        if not step then return Finish() end
        if InCombatLockdown() then return Finish("combat started") end
        for cvar, value in pairs(step.set) do
            if not WriteCVar(cvar, value) then
                lines[#lines + 1] = step.label .. ": the game didn't accept " .. cvar .. " = " .. value
            end
        end
        C_Timer.After(PROBE_WAIT, function()
            if InCombatLockdown() then return Finish("combat started") end
            -- An error here must still put the settings back.
            local ok, err = pcall(function()
                -- ForeverUI also writes nameplateShowFriends; see whether anything switched it back.
                for cvar, value in pairs(step.set) do
                    local now = ReadCVar(cvar)
                    if now ~= value then
                        lines[#lines + 1] = ("%s: %s went back to %s"):format(step.label, cvar, tostring(now))
                    end
                end
                for _, line in ipairs(CountPlates(step.label)) do lines[#lines + 1] = line end
            end)
            if not ok then return Finish("error: " .. tostring(err)) end
            RunStep(index + 1)
        end)
    end

    probing = true
    StartHiding()
    RunStep(1)
end

---------------------------------------------------------------------------
-- Glows on game plates
---------------------------------------------------------------------------

-- Any nameplate on screen, whoever put it there (the game or ForeverUI), glows if its unit is in
-- a ticked group whose glow is on. NOH only marks the plates it finds: it never brings plates
-- out or changes the game's nameplate settings by itself, and hides some only with Always On
-- (below). Friendly plates in dungeons and
-- raids are locked away from add-ons, so those can't be marked.

local MARK_INTERVAL = 0.1  -- seconds between checks of the plates on screen

-- The glows (ns.NewSparkle is in Card.lua) are NOH's own frames anchored to the plate (see
-- SparkleRegion for what they go round). Kept in sparkles, declared near the top.
local spareSparkles = {}

local function ReleaseSparkle(plate)
    local sparkle = sparkles[plate]
    if not sparkle then return end
    ns.IsolateForeverPlate(rawget(plate, "foreverPlate"), 0) -- its cast bar and title back home
    sparkles[plate] = nil
    sparkle:Hide()
    sparkle:ClearAllPoints()
    sparkle:SetParent(UIParent)
    for _, key in ipairs({ "foreverBounds", "barBounds" }) do -- see ForeverBounds
        local helper = sparkle[key]
        if helper then
            helper.part = nil
            helper:Hide() -- stops its OnUpdate
        end
    end
    spareSparkles[#spareSparkles + 1] = sparkle
end

-- The game plate's level box: found by its art (the atlas the recording showed). Remembered per
-- plate frame once found (the game reuses them); while not found, looked for again every few
-- seconds, in case the game builds it later.
local LEVEL_ATLAS = "UI-HUD-Nameplates-LevelIndicator"
local GAME_LEVEL_GAP = 7  -- between the game's bar and level box, as recorded

-- The other parts of a game plate the sparkle goes round: its auras above the name and its cast
-- bar under the health bar, under whichever names this client uses for them (not confirmed;
-- /noh dumpplate shows the real ones). Gaps in px, guessed.
local GAME_ABOVE = { -- containers: measured by the auras in them, left out while empty
    { "AurasFrame", 4, "content" }, { "BuffFrame", 4, "content" }, { "aurasFrame", 4, "content" },
}
local GAME_BELOW = { { "castBar", 3 }, { "CastBar", 3 } }

local function GameExtras(unitFrame)
    local extras = { above = {}, below = {} }
    for side, list in pairs({ above = GAME_ABOVE, below = GAME_BELOW }) do
        for _, candidate in ipairs(list) do
            local region = rawget(unitFrame, candidate[1])
            if type(region) == "table" and region.IsVisible then
                extras[side][#extras[side] + 1] = { region, candidate[2], candidate[3] }
                break -- one of each
            end
        end
    end
    return extras
end
local LEVEL_RETRY = 2     -- seconds before looking again for a level box that wasn't found
local levelBoxes = setmetatable({}, { __mode = "k" }) -- plate frame -> the box, or when it wasn't found

-- Every region or child of a frame (Safe keeps only the first five values).
local function AllOf(frame, method)
    local results = { pcall(frame[method], frame) }
    if not table.remove(results, 1) then return {} end
    return results
end

local function FindLevelBox(frame, depth)
    for _, region in ipairs(AllOf(frame, "GetRegions")) do
        local atlas = region.GetAtlas and Safe(region.GetAtlas, region)
        if atlas and not IsSecret(atlas) and atlas == LEVEL_ATLAS then return region end
    end
    if depth > 0 then
        for _, child in ipairs(AllOf(frame, "GetChildren")) do
            local found = FindLevelBox(child, depth - 1)
            if found then return found end
        end
    end
end

local function LevelBox(unitFrame)
    local known = levelBoxes[unitFrame]
    if type(known) == "number" and GetTime() - known < LEVEL_RETRY then return nil end
    if known and type(known) ~= "number" then return known end
    local found = FindLevelBox(unitFrame, 5)
    levelBoxes[unitFrame] = found or GetTime()
    return found
end

-- What the sparkle goes round: ForeverUI's plate box (its name is inside it), or the game's name,
-- auras, health bar, level box and cast bar together (ns.FitBounds, with a helper frame at the
-- plate's scale), or just the name's text when there's no bar (friendly players as names only), or
-- the plate's own frame if neither can be found. Also returns true when it's just the name.
local function BoundsHelper(sparkle, region) -- at region's scale
    local helper = sparkle.bounds
    if not helper then
        helper = CreateFrame("Frame", nil, UIParent)
        sparkle.bounds = helper
    end
    local scale = Safe(region.GetEffectiveScale, region)
    if type(scale) ~= "number" or IsSecret(scale) then scale = nil end
    helper:SetScale(scale and scale > 0 and scale / UIParent:GetEffectiveScale() or 1)
    return helper
end

-- A helper round a part of ForeverUI's plate, centred on it, extra px bigger on each side. The glow
-- isn't anchored to the part itself: ForeverUI enlarges your target's plate with SetScale, and the
-- glow stayed the size it was (the user saw it, 2026-12-19). ForeverUI changes the size in one step,
-- so the helper glides to it, every frame. The part itself if its size can't be read.
local GLIDE_RATE = 18 -- per second: most of the way in about 0.15 s

local function ForeverSize(part, sides) -- in UIParent's units; sides: px added at each side, in the part's
    local width, height = Safe(part.GetWidth, part), Safe(part.GetHeight, part)
    local scale = Safe(part.GetEffectiveScale, part)
    if IsSecret(width) or IsSecret(height) or IsSecret(scale) or type(width) ~= "number"
        or type(height) ~= "number" or type(scale) ~= "number" or width <= 0 or height <= 0 or scale <= 0 then
        return nil
    end
    scale = scale / UIParent:GetEffectiveScale()
    return (width + 2 * (sides or 0)) * scale, height * scale
end

local function GlideBounds(helper, elapsed)
    local width, height = ForeverSize(helper.part, helper.sides)
    if not width then return end
    width, height = width + 2 * helper.extra, height + 2 * helper.extra
    local step = elapsed and helper.width and 1 - math.exp(-GLIDE_RATE * elapsed) or 1
    helper.width = step < 1 and helper.width + (width - helper.width) * step or width
    helper.height = step < 1 and helper.height + (height - helper.height) * step or height
    helper:SetSize(helper.width, helper.height)
end

-- sides: how far your target's arrows stick out at each side (ns.ForeverArrowReach).
local function ForeverBounds(sparkle, part, key, extra, sides)
    if not ForeverSize(part) then return part end
    local helper = sparkle[key]
    if not helper then
        helper = CreateFrame("Frame", nil, UIParent)
        helper:SetScript("OnUpdate", GlideBounds)
        sparkle[key] = helper
    end
    helper.extra, helper.sides = extra or 0, sides or 0
    if helper.part ~= part or not sparkle:IsShown() then -- newly glowing: the right size at once
        helper.part = part
        helper:ClearAllPoints()
        helper:SetPoint("CENTER", part, "CENTER")
        GlideBounds(helper)
    end
    helper:Show()
    return helper
end

local function SparkleRegion(plate, sparkle)
    local fuiPlate = rawget(plate, "foreverPlate")
    if fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) then return fuiPlate end
    local unitFrame = rawget(plate, "UnitFrame")
    if unitFrame then
        local container = rawget(unitFrame, "HealthBarsContainer")
        local bar = rawget(unitFrame, "healthBar") or (container and rawget(container, "healthBar"))
        if bar and Safe(bar.IsShown, bar) then
            return ns.FitBounds(BoundsHelper(sparkle, bar), bar, rawget(unitFrame, "name"), LevelBox(unitFrame),
                GAME_LEVEL_GAP, GameExtras(unitFrame))
        end
        local name = rawget(unitFrame, "name")
        if name and Bool(name.IsVisible, name) == true then
            return ns.FitName(BoundsHelper(sparkle, name), name), true
        end
    end
    return plate
end

-- The plate's health bar alone, for the Flames look: ForeverUI's if its plate is shown, else the
-- game's; nil if neither is shown.
local function PlateHealthBar(plate)
    local fuiPlate = rawget(plate, "foreverPlate")
    if fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) then return ns.ForeverHealthBar(fuiPlate) end
    local unitFrame = rawget(plate, "UnitFrame")
    local container = unitFrame and rawget(unitFrame, "HealthBarsContainer")
    local bar = unitFrame and (rawget(unitFrame, "healthBar") or (container and rawget(container, "healthBar")))
    if bar and Safe(bar.IsShown, bar) then return bar end
    return nil
end

-- Your target's nameplate is in front of every other nameplate and its glow (the user's rule). What's
-- drawn inside the plate (ForeverUI's frame, else the game's) is moved to a high frame level, and put
-- back when it's no longer your target.
local TARGET_LEVEL = 2000
local BELOW_TARGET = 1900 -- the highest another plate's glow goes
local raised -- { plate, frame, level it had }

local function LowerTarget()
    if not raised then return end
    local was = raised
    raised = nil
    pcall(was.frame.SetFrameLevel, was.frame, was.level)
end

-- plate: your target's, or nil for none.
local function RaiseTarget(plate)
    local frame
    if plate and db.enabled and not Safe(plate.IsForbidden, plate) then
        local fuiPlate = rawget(plate, "foreverPlate")
        frame = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) and fuiPlate or rawget(plate, "UnitFrame")
        if frame and Safe(frame.IsForbidden, frame) then frame = nil end
    end
    if raised and raised.frame ~= frame then LowerTarget() end
    if not frame then return end
    local level = Safe(frame.GetFrameLevel, frame)
    if IsSecret(level) or type(level) ~= "number" then return end
    if not raised then raised = { plate = plate, frame = frame, level = level } end
    if level ~= TARGET_LEVEL then pcall(frame.SetFrameLevel, frame, TARGET_LEVEL) end
end

-- Each glow belongs to its own unit's nameplate and is drawn at that plate's depth, just over its
-- parts, so a plate in front of that one is in front of its glow too. It's a child of the plate: as a
-- child of UIParent it was drawn over every plate, whatever its level. It keeps its own size and
-- brightness rather than the plate's. Flames go higher, over everything on the plate.
local FLAMES_ABOVE = 50 -- frame levels over the plate's highest part
local function LayerSparkle(sparkle, plate, bar)
    if sparkle:GetParent() ~= plate then
        sparkle:SetParent(plate)
        sparkle:SetIgnoreParentAlpha(true)
        sparkle:SetIgnoreParentScale(true)
    end
    sparkle:SetScale(UIParent:GetEffectiveScale())
    local top = 0
    for _, frame in ipairs({ plate, rawget(plate, "UnitFrame") or plate, rawget(plate, "foreverPlate") or plate, bar }) do
        local level = frame.GetFrameLevel and Safe(frame.GetFrameLevel, frame)
        if type(level) == "number" and not IsSecret(level) and level > top then top = level end
    end
    local strata = Safe(plate.GetFrameStrata, plate)
    if type(strata) == "string" and not IsSecret(strata) then pcall(sparkle.SetFrameStrata, sparkle, strata) end
    local above = sparkle.style and sparkle.style.flames and FLAMES_ABOVE or 1
    local isTarget = raised and raised.plate == plate
    sparkle:SetFrameLevel(math.min(isTarget and 9000 or BELOW_TARGET, top + above))
end

local function ShowSparkle(plate, colors, pad)
    local sparkle = sparkles[plate]
    if not sparkle then
        sparkle = table.remove(spareSparkles)
        if not sparkle then
            sparkle = ns.NewSparkle(UIParent)
        end
        sparkles[plate] = sparkle
    end
    local bar = PlateHealthBar(plate)
    local region, justName = SparkleRegion(plate, sparkle)
    if justName then pad = nil end -- no selection border to clear, so your target's hugs the name too
    local fuiPlate = rawget(plate, "foreverPlate")
    local fuiShown = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate)
    if fuiShown then
        -- Your target's wider gap goes into the helper, so it glides too.
        local isTarget = plate == Safe(C_NamePlate.GetNamePlateForUnit, "target")
        local helper = ForeverBounds(sparkle, fuiPlate, "foreverBounds", (pad or ns.SPARK_PAD) - ns.SPARK_PAD,
            isTarget and ns.ForeverArrowReach(fuiPlate) or 0)
        local onPlate = helper == fuiPlate
        sparkle:Cover(helper, colors, onPlate and pad or nil, bar and ForeverBounds(sparkle, bar, "barBounds"))
    else
        sparkle:Cover(region, colors, pad, bar)
    end
    LayerSparkle(sparkle, plate, bar)
    -- An isolating glow pushes a ForeverUI plate's cast bar and title out of its way. (The game's
    -- own plates' parts are Blizzard frames: moving them would taint, so the glow wraps them.)
    if fuiShown then ns.IsolateForeverPlate(fuiPlate, ns.IsolatePush(nil, pad)) end
end

-- For /noh debug: your target's glow and the ForeverUI plate it goes round, in screen units.
function ns.DescribeTargetGlow()
    local plate = Safe(C_NamePlate.GetNamePlateForUnit, "target")
    if not plate then return "your target has no nameplate" end
    local function Size(frame)
        if not frame then return "none" end
        local width, height = Safe(frame.GetWidth, frame), Safe(frame.GetHeight, frame)
        local scale = Safe(frame.GetEffectiveScale, frame)
        for _, value in ipairs({ width or false, height or false, scale or false }) do
            if IsSecret(value) then return "secret" end
            if type(value) ~= "number" then return "unknown" end
        end
        return ("%.0f x %.0f (scale %.2f)"):format(width * scale, height * scale, scale)
    end
    local sparkle = sparkles[plate]
    return ("glow %s, ForeverUI plate %s"):format(Size(sparkle), Size(rawget(plate, "foreverPlate")))
end

-- Nameplates NOH hides: the game's and ForeverUI's frames inside the plate are kept at alpha 0, the way
-- the probe does it. Its name is hidden with it: in the game, a unit with a nameplate has no name over its
-- head, and NOH follows that (the user's rule, SPEC.md 2.11).
local hiddenPlates = {}             -- plate -> true while its unit is hidden

-- NOH is working (or stepping aside: its game settings aren't off yet), and no probe is running.
local function HidingPossible()
    return (IsActive() or SteppingAside()) and not probing and not hider:IsShown()
end

-- Always On is hiding others: only while the game's Friendly Player Nameplates is on; off, there's
-- nothing of it to hide.
local function HidingWanted()
    return AlwaysOnWanted() and ReadCVar("nameplateShowFriendlyPlayers") ~= "0" and HidingPossible()
end

local function ConcealPlate(plate)
    hiddenPlates[plate] = true
    HideFrame(rawget(plate, "UnitFrame"))
    HideFrame(rawget(plate, "foreverPlate"))
end

-- Asks the frames rather than hiddenPlates: the game can move a hidden frame to another plate.
local function RevealPlate(plate)
    if probing or hider:IsShown() then return end
    hiddenPlates[plate] = nil
    local frame = rawget(plate, "UnitFrame")
    -- ForeverUI keeps the game's own invisible, even where it shows nothing itself.
    if frame and hiddenAlpha[frame] ~= nil and rawget(plate, "foreverPlate") and ns.ForeverUINameplates() then
        hiddenAlpha[frame] = 0
    end
    UnhideFrame(frame)
    UnhideFrame(rawget(plate, "foreverPlate"))
end

-- Every frame: owners set alpha too (ForeverUI builds its plate a moment after the game's), so
-- hidden plates are hidden again.
local function KeepConcealed()
    for plate in pairs(hiddenPlates) do
        HideFrame(rawget(plate, "UnitFrame"))
        HideFrame(rawget(plate, "foreverPlate"))
    end
end

-- Nameplates kept at full opacity, however much the game or ForeverUI fades them: the one under the
-- mouse, and any that show because of hovering. The game fades the base plate, so what's drawn inside
-- it stops following that; ForeverUI fades its own plate. Both are put back afterwards.
local solidFrames = {} -- plate -> the frame kept opaque
local solidAlpha = {}  -- that frame -> the alpha its owner wants for it
local settingSolid = false
local hookedSolid = setmetatable({}, { __mode = "k" })

local function SetSolid(frame)
    settingSolid = true
    pcall(frame.SetAlpha, frame, 1)
    settingSolid = false
end

local function ReleaseSolid(plate)
    local frame = solidFrames[plate]
    if not frame then return end
    local alpha = solidAlpha[frame]
    solidFrames[plate], solidAlpha[frame] = nil, nil
    if frame.SetIgnoreParentAlpha then pcall(frame.SetIgnoreParentAlpha, frame, false) end
    pcall(frame.SetAlpha, frame, alpha)
end

local function KeepSolid(plate)
    local fuiPlate = rawget(plate, "foreverPlate")
    -- While ForeverUI draws the plates, the game's own is meant to stay invisible, even where ForeverUI
    -- shows nothing (its Hide pets, say).
    local frame = fuiPlate and Safe(fuiPlate.IsShown, fuiPlate) and fuiPlate
        or not (fuiPlate and ns.ForeverUINameplates()) and rawget(plate, "UnitFrame") or nil
    if frame and Safe(frame.IsForbidden, frame) then frame = nil end
    if frame == solidFrames[plate] then return end
    ReleaseSolid(plate)
    if not frame then return end
    if not hookedSolid[frame] then
        hookedSolid[frame] = true
        pcall(hooksecurefunc, frame, "SetAlpha", function(self, alpha)
            if settingSolid or solidAlpha[self] == nil then return end
            solidAlpha[self] = alpha
            SetSolid(self)
        end)
    end
    local ok, alpha = pcall(frame.GetAlpha, frame)
    if not ok then alpha = 1 end -- (a secret alpha can be put back, but not tested)
    solidFrames[plate], solidAlpha[frame] = frame, alpha
    if frame.SetIgnoreParentAlpha then pcall(frame.SetIgnoreParentAlpha, frame, true) end
    SetSolid(frame)
end

-- ForeverUI hides some plates by its own rules (Only show my target, its lists, its plate limit).
-- Those rules don't apply to a nameplate that hovering, selecting or Always On shows, so while a plate is in
-- forced, ForeverUI is told to show it.
local forced = {} -- ForeverUI plate -> true
local wrappedModule
local function ForceForever(plate, on)
    local fuiPlate = rawget(plate, "foreverPlate")
    if not fuiPlate or (not on and not forced[fuiPlate]) then return end
    local module = ns.ForeverUINameplates()
    if not module then
        forced[fuiPlate] = nil
        return
    end
    if wrappedModule ~= module and type(module.ShouldShow) == "function" then
        wrappedModule = module
        local original = module.ShouldShow
        module.ShouldShow = function(unit, ...)
            for frame in pairs(forced) do
                if unit and rawget(frame, "unit") == unit then return true, "Nameplates on Hover" end
            end
            return original(unit, ...)
        end
    end
    local was = forced[fuiPlate]
    forced[fuiPlate] = on and true or nil
    -- Asked again if ForeverUI's plate limit has hidden it since.
    if rawget(fuiPlate, "unit") and (on ~= (was or false) or (on and Safe(fuiPlate.IsShown, fuiPlate) == false)) then
        pcall(module.Update, fuiPlate)
    end
end

local function RevealAll()
    if probing or hider:IsShown() then return end
    for plate in pairs(hiddenPlates) do RevealPlate(plate) end
    while next(hiddenAlpha) do UnhideFrame((next(hiddenAlpha))) end
end

-- What's true for every plate right now. Plates are compared as frames: asking whether a plate's
-- unit is your target can come back secret.
-- subgroup: the plates of party1-4, your own five (Party Members); the UnitIsUnit test can't be
-- used on a plate's unit (it found nobody in run 5).
local function Situation()
    local now = {
        target = Safe(C_NamePlate.GetNamePlateForUnit, "target"),
        self = Safe(C_NamePlate.GetNamePlateForUnit, "player"),
        subgroup = {},
        hiding = HidingWanted(),
        active = IsActive(),
        canHide = HidingPossible(),
    }
    for i = 1, 4 do
        local plate = Safe(C_NamePlate.GetNamePlateForUnit, "party" .. i)
        if plate then now.subgroup[plate] = true end
    end
    return now
end

-- Something of the plate can be seen. ForeverUI can leave a unit with no plate at all (Only show
-- my target), and the game's can be nearly invisible behind a wall: nothing to glow round then.
-- An alpha the game keeps secret counts as seen.
local function PlateOnScreen(plate)
    for _, frame in ipairs({ rawget(plate, "foreverPlate") or false, rawget(plate, "UnitFrame") or false }) do
        if frame and not Safe(frame.IsForbidden, frame) and Bool(frame.IsVisible, frame) == true then
            local alpha = Safe(frame.GetEffectiveAlpha, frame)
            if IsSecret(alpha) or (type(alpha) == "number" and alpha >= SHOWN_ALPHA) then return true end
        end
    end
    return false
end

-- Decides whether a plate shows, and gives it the glow it should have, or takes it away. Never your own
-- plate. Plates picked by /noh glow count as a group member's, with the preview's glow.
-- A friendly unit whose nameplate the game has locked away from add-ons (dungeons and raids) while it's
-- on: NOH can't hide it, so it stays over the unit's head.
local function LockedFriend(unit, plate)
    if not plate then plate = Safe(C_NamePlate.GetNamePlateForUnit, unit, true) end -- true: locked ones too
    if plate and Safe(plate.IsForbidden, plate) == true then return true end
    if plate or Bool(UnitIsFriend, "player", unit) ~= true then return false end
    -- In case the game didn't name it: go by the settings.
    local _, kind = IsInInstance()
    if (kind ~= "party" and kind ~= "raid") or ReadCVar("nameplateShowAll") == "0" then return false end
    local category = SafeClassify(unit)
    for _, info in ipairs(HOVER_SETTINGS) do
        if category and info[category] and ReadCVar(info.cvar) ~= "0" then return true end
    end
    return false
end

-- The unit's type has its nameplates off in the game, and the game shows its name over its head instead
-- (Names, in the game's options): the name is enough, so hovering adds nothing (SPEC.md 2.15). Where
-- the settings can't tell whether this unit's name shows, the answer is no, so hovering still works.
local NAME_SETTINGS = { friendlyPlayer = "UnitNameFriendlyPlayerName", friendlyPet = "UnitNameFriendlyPetName",
    enemyPlayer = "UnitNameEnemyPlayerName", enemyPet = "UnitNameEnemyPetName" }
local CRITTER = 8 -- the game's number for that creature type
function ns.HasNameInstead(unit)
    local category = SafeClassify(unit)
    if not category or not TypeIsOff(category) then return false end
    if NAME_SETTINGS[category] then return ReadCVar(NAME_SETTINGS[category]) == "1" end
    -- The rest are NPCs.
    if ReadCVar("UnitNameForceHideMinus") == "1" and PlainString(Safe(UnitClassification, unit)) == "minus" then
        return false
    end
    local ok, _, creature = pcall(UnitCreatureType, unit)
    if ok and not IsSecret(creature) and creature == CRITTER then
        return ReadCVar("UnitNameNonCombatCreatureName") == "1"
    end
    if ReadCVar("UnitNameNPC") == "1" then return true end
    if category == "enemyNPC" then return ReadCVar("UnitNameHostleNPC") == "1" end -- (the game's spelling)
    -- Which NPCs the Quest choice names, the game has no known way to ask.
    return ReadCVar("UnitNameInteractiveNPC") == "1" and Bool(UnitIsInteractable, unit) == true
end

-- Whether the unit under the mouse gets its nameplate at the cursor (SPEC.md 1.1 and 2.1): only if none
-- would be showing over its head without the hover. One that only shows because someone else in its group
-- was hovered a moment ago doesn't count as showing. now is what ReadHover has found so far.
function ns.BelongsAtCursor(now)
    if not now.reveal or Bool(UnitIsUnit, "mouseover", "player") == true then return false end
    local plate = now.plate
    if LockedFriend("mouseover", plate) then return false end
    if not plate then return not ns.HasNameInstead("mouseover") end
    -- The selected unit's is always showing. Nor while NOH can't hide the one there (a probe is running).
    if plate == Safe(C_NamePlate.GetNamePlateForUnit, "target") or not HidingPossible() then return false end
    if HidingWanted() then
        if next(now.groups) or IsTestUnit("mouseover") then return false end -- Always On shows it
        local person = Bool(UnitIsPlayer, "mouseover") == true or Bool(UnitPlayerControlled, "mouseover") == true
        if person and Bool(UnitIsFriend, "player", "mouseover") == true then return true end
    end
    if HiddenByType("mouseover") then return true end
    -- NOH isn't hiding it. ForeverUI may be, by its own rules.
    local fuiPlate = ns.ForeverUINameplates() and rawget(plate, "foreverPlate")
    return fuiPlate and not forced[fuiPlate] and Safe(fuiPlate.IsShown, fuiPlate) == false or false
end

local function MarkPlate(plate, now)
    if not plate or Safe(plate.IsForbidden, plate) then return end
    local unit = plate == now.target and "target" or PlateUnit(plate)
    local test = testSparkle and testPlates[plate]
    if not unit then
        ReleaseSolid(plate)
        ReleaseSparkle(plate)
        return
    end
    local own = plate == now.self
    local isPlayer = Bool(UnitIsPlayer, unit) == true
    local wanted = test or (db.enabled and not own and isPlayer)
    local function Member(key)
        if testSparkle then return false end -- only the test's picks, so their number is the one asked for
        return (key == "party" and now.subgroup[plate]) or RELATIONSHIP_TESTS[key](unit)
    end
    local member = test          -- in a ticked group
    local revealed = hover.plate == plate and hover.reveal -- hovering it, or someone in its group
    if wanted then
        for _, info in ipairs(ns.RELATIONSHIPS) do
            if db.relationships[info.key] and Member(info.key) then
                member = true
                revealed = revealed or hover.groups[info.key]
            end
        end
    end
    local always = now.hiding and member
    -- Shown at the cursor instead, so not here as well.
    local atCursor = hover.atCursor and hover.plate == plate and now.canHide and not own and plate ~= now.target
    local hide = atCursor
    if not hide and now.canHide and not own and plate ~= now.target and not revealed and not always then
        local friendlyPerson = (isPlayer or Bool(UnitPlayerControlled, unit) == true)
            and Bool(UnitIsFriend, "player", unit) == true
        if now.active then
            hide = (now.hiding and friendlyPerson) or HiddenByType(unit)
        else
            hide = BroughtOut(unit) -- stepping aside: only what the player's own settings wouldn't show
        end
    end
    -- The selected unit always shows its nameplate, whatever its type and whether that's ticked.
    local selected = plate == now.target and now.active
    if not own then ForceForever(plate, (revealed or always or selected) and not atCursor and true or false) end
    if hide then
        ReleaseSolid(plate)
        ReleaseSparkle(plate)
        ConcealPlate(plate)
        return
    end
    RevealPlate(plate)
    if not own and (revealed or hover.plate == plate) then KeepSolid(plate) else ReleaseSolid(plate) end
    if not wanted or not PlateOnScreen(plate) then
        ReleaseSparkle(plate)
        return
    end
    local colors = ns.SparkleColors(unit, Member)
    if colors then
        ShowSparkle(plate, colors, (test or plate == now.target) and ns.SPARK_TARGET_PAD or nil)
    else
        ReleaseSparkle(plate)
    end
end

-- For /noh debug: what decides whether friendly players show a nameplate, a name or nothing.
function ns.DescribeFriendlyPlates()
    local settings = {}
    for _, cvar in ipairs({ "nameplateShowAll", "nameplateShowFriendlyPlayers", "nameplateShowOnlyNameForFriendlyPlayerUnits",
        "UnitNameFriendlyPlayerName", "nameplateShowFriendlyNpcs" }) do
        settings[#settings + 1] = cvar .. " " .. tostring(ReadCVar(cvar))
    end
    local all, players, hidden, forever, game = 0, 0, 0, 0, 0
    local glowing, picks, groups, subgroup = 0, 0, {}, Situation().subgroup
    for _ in pairs(sparkles) do glowing = glowing + 1 end
    for _ in pairs(testPlates) do picks = picks + 1 end
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        all = all + 1
        if not Safe(plate.IsForbidden, plate) and IsFriendlyPlayer(PlateUnit(plate)) then
            players = players + 1
            for _, info in ipairs(ns.RELATIONSHIPS) do
                if (info.key == "party" and subgroup[plate]) or RELATIONSHIP_TESTS[info.key](PlateUnit(plate)) then
                    groups[info.key] = (groups[info.key] or 0) + 1
                end
            end
            if hiddenPlates[plate] then hidden = hidden + 1 end
            if CanBeSeen(rawget(plate, "foreverPlate")) then forever = forever + 1 end
            if CanBeSeen(rawget(plate, "UnitFrame")) then game = game + 1 end
        end
    end
    return {
        "game settings: " .. table.concat(settings, ", "),
        ("Always On and Hide Others: %s (hiding others now: %s), turned on by NOH: %s (on now: %s), left off: %s"):format(
            tostring(db.alwaysOn), tostring(HidingWanted()), Describe(db.turnedOn, 1), tostring(db.applied),
            Describe(db.leftOff, 1)),
        ("nameplates: %d, friendly players %d (hidden by NOH %d; showing: ForeverUI %d, game %d)"):format(
            all, players, hidden, forever, game),
        ("glowing: %d, picked by /noh glow %d; nearby friends %d, guild %d, party %d"):format(
            glowing, picks, groups.friends or 0, groups.guild or 0, groups.party or 0),
    }
end

-- /noh glow 5 picks five friendly players with a plate on screen, at random, and keeps those five until
-- it's typed again (the user's rule): someone who leaves is never replaced, and glows again when they're
-- back. With fewer about, people who arrive are picked until there have been five. It remembers people,
-- not plates.
local TEST_COUNT = 5 -- when /noh glow is given no number
local testCount = TEST_COUNT
local testPeople, testPeopleCount = {}, 0 -- who was picked (see TestPerson) -> true, and how many so far

-- Who a plate is for: their GUID, or the plate itself if the game keeps that secret (then they're
-- forgotten when the plate goes).
local function TestPerson(plate, unit)
    local guid = Safe(UnitGUID, unit)
    if IsSecret(guid) or type(guid) ~= "string" then return plate end
    return guid
end

local function PickTestPlates()
    local picked, others = {}, {}
    if db.enabled and testSparkle then -- nothing glows while NOH is off
        for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
            local unit = not Safe(plate.IsForbidden, plate) and PlateUnit(plate)
            if unit and IsFriendlyPlayer(unit) then
                local person = TestPerson(plate, unit)
                if testPeople[person] then
                    picked[plate] = true
                elseif hiddenPlates[plate] or PlateOnScreen(plate) then
                    others[#others + 1] = { plate = plate, person = person }
                end
            end
        end
        while testPeopleCount < testCount and #others > 0 do
            local new = table.remove(others, math.random(#others))
            testPeopleCount = testPeopleCount + 1
            testPeople[new.person] = true
            picked[new.plate] = true
        end
    end
    testPlates = picked
end

local function MarkPlates()
    PickTestPlates()
    pcall(ns.Card.NotePlateSizes)
    local now, onScreen = Situation(), {}
    if not now.canHide then RevealAll() end
    RaiseTarget(now.target ~= now.self and now.target or nil)
    for _, plate in ipairs(Safe(C_NamePlate.GetNamePlates) or {}) do
        onScreen[plate] = true
        MarkPlate(plate, now)
    end
    -- Plates the game has taken away.
    for plate in pairs(sparkles) do
        if not onScreen[plate] then ReleaseSparkle(plate) end
    end
    for plate in pairs(hiddenPlates) do
        if not onScreen[plate] then hiddenPlates[plate] = nil end
    end
    for plate in pairs(solidFrames) do
        if not onScreen[plate] then ReleaseSolid(plate) end
    end
end

ns.MarkPlates = MarkPlates

-- Turns /noh glow on or off. With a number it turns on (or stays on) with a fresh pick of that
-- many; 0 turns it off. Returns whether it is now on, how many players it picked, and how many it
-- is after.
function ns.ToggleTestSparkle(number)
    if number then testSparkle = number > 0 else testSparkle = not testSparkle end
    testCount = number or TEST_COUNT
    testPlates, testPeople, testPeopleCount = {}, {}, 0
    if db then MarkPlates() end
    local count = 0
    for _ in pairs(testPlates) do count = count + 1 end
    return testSparkle, count, testCount
end

-- The events mark a plate as soon as it appears, and clear it before the game hands it to someone
-- else; the check on a timer catches everything else (your target, groups, fading, settings).
local marker = CreateFrame("Frame")
marker:RegisterEvent("NAME_PLATE_UNIT_ADDED")
marker:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
marker:RegisterEvent("PLAYER_TARGET_CHANGED") -- so the glow follows the plate's new size at once
marker:SetScript("OnEvent", function(_, event, unit)
    if event == "PLAYER_TARGET_CHANGED" then
        if db then
            ns.Refresh() -- selecting the hovered unit puts its nameplate back over its head
            MarkPlates()
        end
        return
    end
    local plate = db and Safe(C_NamePlate.GetNamePlateForUnit, unit)
    if not plate then return end
    if event == "NAME_PLATE_UNIT_ADDED" then
        if hover.atCursor then ns.Refresh() end -- it may be the hovered unit's
        MarkPlate(plate, Situation())
    else
        if hover.plate == plate then hover = NO_HOVER end
        if raised and raised.plate == plate then LowerTarget() end
        ReleaseSolid(plate)
        local fuiPlate = rawget(plate, "foreverPlate")
        if fuiPlate then forced[fuiPlate] = nil end
        testPlates[plate] = nil -- the next unit to get this plate wasn't picked
        testPeople[plate] = nil -- only there if the game kept their GUID secret
        ReleaseSparkle(plate)
        -- Its frames stay hidden (OnSetAlpha) until the game hands them to someone, and
        -- MarkPlate decides again.
        hiddenPlates[plate] = nil
    end
end)

local sinceMark = 0
marker:SetScript("OnUpdate", function(_, elapsed)
    KeepConcealed()
    sinceMark = sinceMark + elapsed
    if sinceMark < MARK_INTERVAL or not db then return end
    sinceMark = 0
    WatchSettings()
    Sync()
    DISTANCE.Update()
    if ns.RefreshMinimapWarning then ns.RefreshMinimapWarning() end
    MarkPlates()
end)
