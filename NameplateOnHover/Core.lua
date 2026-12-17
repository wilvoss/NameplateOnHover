local ADDON_NAME, ns = ...

-- What this add-on does: hover over a unit and a small nameplate for it (name, level, health,
-- cast) appears next to your cursor. It draws its own plate rather than revealing the game's,
-- because the game only makes nameplates for up to 40 units within about 60 yards and add-ons
-- can't choose which, so in busy places the unit you hover often has none. It doesn't depend
-- on any other add-on or on the game's nameplate settings.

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
-- The keys are older than the labels: "party" is Group Members (your party, or your whole
-- raid) and "raid" is Raid Subgroup (your own group of five within a raid). coveredBy: greyed
-- out while that one is ticked, since it already includes these people.
ns.RELATIONSHIPS = {
    { key = "friends", label = "Friends", short = "Friend", tooltip = "Your friends list and Battle.net friends." },
    { key = "guild",   label = "Guild Members", short = "Guild" },
    { key = "party",   label = "Group Members", short = "Group",
      tooltip = "Everyone in your party or raid." },
    { key = "raid",    label = "Raid Subgroup", short = "Subgroup", coveredBy = "party",
      tooltip = "Only your own group of five in a raid. Unavailable while Group Members is "
          .. "ticked, since that already includes them." },
}

-- Modifier keys that can be required for hovering to show the plate.
ns.MODIFIERS = {
    { key = "SHIFT", label = "Shift", isDown = IsShiftKeyDown },
    { key = "CTRL",  label = "Ctl", isDown = IsControlKeyDown },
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
    -- Always in effect unless switched off for one of these.
    disableInRaid = false,
    disableInDungeon = false,
    disableInTown = false,
    disableInCombat = false,
    categories = {
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = true,
        enemyPlayer = true,
        enemyPet = true,
        enemyNPC = true,
    },
    -- When a person in "Always Revealed" is hovered in an "Always Ignored" place:
    -- false = Places Win (no plate), true = People Win (plate shows).
    peopleWin = true,
    relationships = {
        party = true,
        raid = true, -- Raid Subgroup: greyed out while Group Members (party) is on
        guild = true,
        friends = true,
    },
    -- The minimap button: where it sits round the map's edge (degrees, 0 = east, counter-
    -- clockwise) and whether /noh minimap has hidden it.
    minimap = {
        angle = 225,
        hide = false,
    },
}

-- From the .toc, so the version lives in one place.
local getMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.VERSION = (getMetadata and getMetadata(ADDON_NAME, "Version")) or "?"

local UPDATE_INTERVAL = 0.05
local PREFIX = "|cff66ccffNameplate on Hover:|r "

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

-- Whether the add-on applies right now, given where the player is and what they are doing.
local function IsActive()
    if not db or not db.enabled then return false end
    if db.disableInCombat and (InCombatLockdown() or Bool(UnitAffectingCombat, "player")) then
        return false
    end
    if db.disableInRaid or db.disableInDungeon then
        local _, instanceType = IsInInstance()
        if db.disableInRaid and instanceType == "raid" then return false end
        if db.disableInDungeon and instanceType == "party" then return false end
    end
    -- A town is anywhere the game counts as resting: a city or an inn.
    if db.disableInTown and IsResting() then return false end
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

-- UnitInRaid gives the unit's raid slot, or nil when it isn't in your raid.
local function InMyRaid(unit)
    local ok, index = pcall(UnitInRaid, unit)
    return ok and type(index) == "number" and not IsSecret(index)
end

local RELATIONSHIP_TESTS = {
    -- Group Members: in your party, or anywhere in your raid.
    party = function(unit) return Bool(UnitInParty, unit) == true or InMyRaid(unit) end,
    -- Raid Subgroup: the party1-4 units are always your own group of five, in a raid too.
    raid = function(unit)
        for i = 1, 4 do
            if Bool(UnitIsUnit, unit, "party" .. i) == true then return true end
        end
        return false
    end,
    guild = function(unit) return Bool(UnitIsInMyGuild, unit) == true end,
    friends = IsGameFriend,
}

-- Its unit type is ticked. A unit the game won't classify is included: it is shown like the rest.
local function TypeEnabled(unit)
    local category = SafeClassify(unit)
    return not category or db.categories[category] == true
end

-- It is someone you know and that box is ticked.
local function PersonEnabled(unit)
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if db.relationships[info.key] and RELATIONSHIP_TESTS[info.key](unit) then
            return true
        end
    end
    return false
end

-- A player from the other faction, attackable or not: their faction's name ("Alliance"), or nil.
local function OtherFaction(unit)
    if Bool(UnitIsPlayer, unit) ~= true then return nil end
    local okTheirs, theirs, theirsName = pcall(UnitFactionGroup, unit)
    local okMine, mine = pcall(UnitFactionGroup, "player")
    if not (okTheirs and okMine) or IsSecret(theirs) or IsSecret(theirsName) or IsSecret(mine) then return nil end
    if (theirs == "Alliance" or theirs == "Horde") and theirs ~= mine then return theirsName or theirs end
end
ns.OtherFaction = OtherFaction -- the plate colours their names by threat

-- Flagged for PvP, or you can attack them: their name and faction label go red, not yellow.
function ns.IsPvPThreat(unit)
    return Bool(UnitIsPVP, unit) == true or Bool(UnitCanAttack, "player", unit) == true
end

-- The colour code for an other-faction label: red for a PvP threat, otherwise the yellow the
-- game's own nameplates give their names (their selection colour; plain yellow if it's secret).
local function FactionColorCode(unit)
    if ns.IsPvPThreat(unit) then return "|cffff4040" end
    local ok, r, g, b = pcall(UnitSelectionColor, unit, true)
    if ok and r and not (IsSecret(r) or IsSecret(g) or IsSecret(b)) then
        return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255)
    end
    return "|cffffff00"
end

-- The groups this unit is in, as a short list for under the plate ("Friend, Guild"), or nil.
-- Every group that applies is named, ticked under Always Revealed or not. A player from the
-- other faction gets their faction's name, red or yellow like their name. "Subgroup" only means something in a raid,
-- and there it replaces "Group" for your own five.
function ns.GroupLabels(unit)
    local inRaid = Bool(IsInRaid) == true
    local applies = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do
        applies[info.key] = RELATIONSHIP_TESTS[info.key](unit)
            and (not info.coveredBy or inRaid)
    end
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if info.coveredBy and applies[info.key] then applies[info.coveredBy] = false end
    end
    local names = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do
        if applies[info.key] then names[#names + 1] = info.short end
    end
    local faction = OtherFaction(unit)
    if faction then names[#names + 1] = FactionColorCode(unit) .. faction .. "|r" end
    return #names > 0 and table.concat(names, ", ") or nil
end

-- How visible a plate must be to count as shown. Faded ones still count (ForeverUI fades
-- non-targets to 60% and units out of range to 35%); one nearly invisible behind a wall doesn't.
local SHOWN_ALPHA = 0.25

local function IsVisibleFrame(frame)
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return false end
    local ok, visible, alpha = pcall(function() return frame:IsVisible(), frame:GetEffectiveAlpha() end)
    return ok and visible and not IsSecret(alpha) and alpha >= SHOWN_ALPHA
end

-- The game is set to draw friendly players as just their name. A name isn't a nameplate.
local function GameNameOnly(unit)
    local ok, value = pcall(GetCVar, "nameplateShowOnlyNameForFriendlyPlayerUnits")
    return ok and value == "1" and Bool(UnitIsPlayer, unit) == true
        and Bool(UnitIsFriend, "player", unit) == true
end

-- The unit already has a nameplate on screen, ForeverUI's or the game's, so NOH's would be a
-- second one. This looks at the plates themselves rather than at anyone's settings, so it
-- follows the game's nameplate options and ForeverUI's rules (Only show my target, its name
-- lists, its plate limit) without having to know them.
local function HasShownPlate(unit)
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not ok or not plate then return false end
    -- Friendly plates in dungeons and raids are locked away from add-ons, so they can't be
    -- looked at. The game only makes one to show it, so count it as shown.
    if plate.IsForbidden and plate:IsForbidden() then return true end
    local fuiPlate = rawget(plate, "foreverPlate")
    if IsVisibleFrame(fuiPlate) then
        return not rawget(fuiPlate, "nameOnly")
    end
    local frame = rawget(plate, "UnitFrame")
    if frame and frame.IsForbidden and frame:IsForbidden() then return true end
    return IsVisibleFrame(frame) and not GameNameOnly(unit)
end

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

local function ShouldShow()
    local inWorld = MouseoverInWorld()
    if not db.enabled or not IsModifierHeld() or not inWorld or HasShownPlate("mouseover") then
        return false
    end
    -- In an "Always Ignored" place: nothing shows, unless people are set to win there.
    if not IsActive() then
        return db.peopleWin and PersonEnabled("mouseover")
    end
    return TypeEnabled("mouseover") or PersonEnabled("mouseover")
end

---------------------------------------------------------------------------
-- Updating
---------------------------------------------------------------------------

function ns.Refresh()
    if not db then return end
    if ShouldShow() then
        ns.Card.ShowFor("mouseover")
    else
        ns.Card.Hide()
    end
end

-- The on/off switch: /noh toggle, the key binding, and the Enable checkbox all use this.
function ns.SetEnabled(on)
    db.enabled = on and true or false
    ns.Refresh()
    if ns.RefreshOptions then ns.RefreshOptions() end
    if ns.RefreshMinimapButton then ns.RefreshMinimapButton() end
end

function NameplateOnHover_Toggle()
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
        ("plate showing: %s, look: %s, unit already has a plate: %s"):format(
            tostring(ns.Card.IsShown()), tostring(ns.Card.style), tostring(HasShownPlate("mouseover"))),
        "mouse is over: " .. ns.DescribeMouseFocus(),
        "ForeverUI tooltip: " .. ns.DescribeTooltip(),
    }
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
    local saved = NameplateOnHoverDB or {}
    if saved.version ~= DB_VERSION then
        -- Settings from earlier versions that no longer exist.
        saved.showTarget, saved.manageCVars, saved.lastDebug = nil, nil, nil
        saved.version = DB_VERSION
    end
    -- A /noh dumpplate recording only needs to reach disk once; don't carry it around.
    saved.plateDump = nil
    -- Modifier-key overrides existed briefly; they are gone.
    saved.modifierShowsAll, saved.ignoreWithModifier = nil, nil
    -- The group line under the plate was a choice once; it is always shown now.
    saved.showGroupLabels = nil
    -- One modifier key ("NONE", "SHIFT"...) became a set of them.
    if saved.modifier ~= nil then
        if type(saved.modifiers) ~= "table" then saved.modifiers = {} end
        if saved.modifier ~= "NONE" then saved.modifiers[saved.modifier] = true end
        saved.modifier = nil
    end
    -- Your own character was an option once; the game never reports it as hovered.
    if type(saved.categories) == "table" then saved.categories.self = nil end
    NameplateOnHoverDB = CopyDefaults(ns.DEFAULTS, saved)
    return NameplateOnHoverDB
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        events:UnregisterEvent("ADDON_LOADED")
        local ok, err = pcall(function()
            db = LoadSettings()
            ns.db = db
            ns.CreateOptions()
            ns.CreateMinimapButton()
            HookTooltip()
        end)
        if ok then
            print(PREFIX .. "|cff66ff66Loaded v" .. ns.VERSION .. "|r (" .. (db.enabled and "on" or "off")
                .. "). /noh for settings, /noh toggle to switch on or off.")
        else
            print(PREFIX .. "|cffff6666Failed to load v" .. ns.VERSION .. ":|r " .. tostring(err))
        end
    else
        if event == "UPDATE_MOUSEOVER_UNIT" then mouseoverFromUI = false end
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
-- fonts, sizes, anchors) into NameplateOnHoverDB.plateDump, written to disk on /reload. Used
-- to make the Blizzard-look hover plate match the real thing. Only reads; changes nothing.

local MAX_DEPTH = 5

local function Safe(fn, ...)
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
end

local function Num(value)
    if type(value) ~= "number" or ns.IsSecret(value) then return tostring(value) end
    return ("%.2f"):format(value)
end

local function Name(object)
    if not object then return "nil" end
    return Safe(object.GetDebugName, object) or Safe(object.GetName, object) or tostring(object)
end

local function Points(region)
    local out = {}
    for i = 1, (Safe(region.GetNumPoints, region) or 0) do
        local point, relativeTo, relativePoint, x, y = Safe(region.GetPoint, region, i)
        out[#out + 1] = ("%s>%s:%s(%s,%s)"):format(tostring(point), Name(relativeTo),
            tostring(relativePoint), Num(x), Num(y))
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
        tostring(Safe(region.IsShown, region)), Num(Safe(region.GetWidth, region)),
        Num(Safe(region.GetHeight, region)), tostring(Safe(region.GetDrawLayer, region)), Points(region))
    if kind == "Texture" then
        local r, g, b, a = Safe(region.GetVertexColor, region)
        local l, t, rr, bb = Safe(region.GetTexCoord, region)
        base = base .. (" atlas=%s file=%s coords=%s,%s,%s,%s color=%s,%s,%s,%s blend=%s"):format(
            tostring(Safe(region.GetAtlas, region)), tostring(Safe(region.GetTexture, region)),
            Num(l), Num(t), Num(rr), Num(bb), Num(r), Num(g), Num(b), Num(a),
            tostring(Safe(region.GetBlendMode, region)))
    elseif kind == "FontString" then
        local file, size, flags = Safe(region.GetFont, region)
        local r, g, b = Safe(region.GetTextColor, region)
        local text = Safe(region.GetText, region)
        base = base .. (" font=%s size=%s flags=%s color=%s,%s,%s fontObject=%s justify=%s text=%s"):format(
            tostring(file), Num(size), tostring(flags), Num(r), Num(g), Num(b),
            Name(Safe(region.GetFontObject, region)), tostring(Safe(region.GetJustifyH, region)),
            ns.IsSecret(text) and "secret" or tostring(text))
    end
    lines[#lines + 1] = base
end

local function DumpFrame(lines, indent, key, frame, depth)
    if Safe(frame.IsForbidden, frame) then
        lines[#lines + 1] = indent .. (key or "-") .. " (protected, can't be read)"
        return
    end
    local kind = Safe(frame.GetObjectType, frame) or "?"
    local line = ("%s%s [%s] %s shown=%s size=%sx%s scale=%s alpha=%s level=%s at %s"):format(indent,
        key or "-", kind, Name(frame), tostring(Safe(frame.IsShown, frame)), Num(Safe(frame.GetWidth, frame)),
        Num(Safe(frame.GetHeight, frame)), Num(Safe(frame.GetScale, frame)), Num(Safe(frame.GetAlpha, frame)),
        tostring(Safe(frame.GetFrameLevel, frame)), Points(frame))
    if kind == "StatusBar" then
        local texture = Safe(frame.GetStatusBarTexture, frame)
        local r, g, b = Safe(frame.GetStatusBarColor, frame)
        line = line .. (" barTexture=%s barAtlas=%s barColor=%s,%s,%s"):format(
            tostring(texture and Safe(texture.GetTexture, texture)),
            tostring(texture and Safe(texture.GetAtlas, texture)), Num(r), Num(g), Num(b))
    end
    lines[#lines + 1] = line
    if depth >= MAX_DEPTH then return end

    local keys = KeysOf(frame)
    local inner = indent .. "  "
    local okRegions, regions = pcall(function() return { frame:GetRegions() } end)
    for _, region in ipairs(okRegions and regions or {}) do
        DumpRegion(lines, inner, keys[region], region)
    end
    local okChildren, children = pcall(function() return { frame:GetChildren() } end)
    for _, child in ipairs(okChildren and children or {}) do
        DumpFrame(lines, inner, keys[child], child, depth + 1)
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
    local prefix = "|cff66ccffNameplate on Hover:|r "
    local plate, unit = FindPlate()
    if not plate then
        print(prefix .. "the game isn't drawing any nameplates right now, so there's nothing to read. Stand near"
            .. " a unit whose game nameplate is showing (an enemy usually works) and try again.")
        return
    end
    local okName, name = pcall(UnitName, unit)
    local lines = {
        date("%Y-%m-%d %H:%M:%S"),
        ("unit: %s (%s)"):format(unit, okName and not ns.IsSecret(name) and tostring(name) or "?"),
        "UIParent scale: " .. Num(UIParent:GetEffectiveScale()),
    }
    DumpFrame(lines, "", "nameplate", plate, 0)
    ns.db.plateDump = lines
    print(prefix .. ("recorded the nameplate of %s (%d lines). /reload to save it to disk.")
        :format(okName and not ns.IsSecret(name) and tostring(name) or unit, #lines))
end
