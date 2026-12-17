local ADDON_NAME, ns = ...

-- Unit categories, mirroring the standard WoW nameplate/unit divisions.
-- "cvar" is the Blizzard nameplate CVar that must be on for plates of that type to exist at all.
ns.CATEGORIES = {
    { key = "self",           label = "Yourself (Personal Resource Display)", cvar = "nameplateShowSelf" },
    { key = "friendlyPlayer", label = "Friendly Players",                     cvar = "nameplateShowFriends" },
    { key = "friendlyPet",    label = "Friendly Pets & Minions",              cvar = "nameplateShowFriendlyMinions" },
    { key = "friendlyNPC",    label = "Friendly NPCs",                        cvar = "nameplateShowFriendlyNPCs" },
    { key = "neutralNPC",     label = "Neutral NPCs",                         cvar = "nameplateShowEnemies" },
    { key = "enemyPlayer",    label = "Enemy Players",                        cvar = "nameplateShowEnemies" },
    { key = "enemyPet",       label = "Enemy Pets & Minions",                 cvar = "nameplateShowEnemyMinions" },
    { key = "enemyNPC",       label = "Enemy NPCs",                           cvar = "nameplateShowEnemies" },
}

-- Key that must be held for hovering to reveal a plate. "NONE" means hover alone is enough.
ns.MODIFIERS = {
    { key = "NONE",  label = "None" },
    { key = "SHIFT", label = "Shift", isDown = IsShiftKeyDown },
    { key = "CTRL",  label = "Control", isDown = IsControlKeyDown },
    { key = "ALT",   label = "Alt", isDown = IsAltKeyDown },
}

ns.DEFAULTS = {
    enabled = true,
    showTarget = true,
    modifier = "NONE",
    manageCVars = true,
    categories = {
        self = false,
        friendlyPlayer = true,
        friendlyPet = true,
        friendlyNPC = true,
        neutralNPC = false,
        enemyPlayer = false,
        enemyPet = false,
        enemyNPC = false,
    },
}

local UPDATE_INTERVAL = 0.1

local plates = {} -- [nameplate] = category key (false if it could not be classified)
local db

local function IsSecret(value)
    return issecretvalue ~= nil and issecretvalue(value)
end

local function ClassifyUnit(unit)
    if UnitIsUnit(unit, "player") then
        return "self"
    end
    local isPlayer = UnitIsPlayer(unit)
    local isPet = not isPlayer and UnitPlayerControlled(unit)
    if UnitIsFriend("player", unit) then
        return isPlayer and "friendlyPlayer" or isPet and "friendlyPet" or "friendlyNPC"
    end
    if isPlayer then
        return "enemyPlayer"
    end
    if isPet then
        return "enemyPet"
    end
    local reaction = UnitReaction(unit, "player")
    if not IsSecret(reaction) and reaction == 4 then
        return "neutralNPC"
    end
    return "enemyNPC"
end

-- Unit queries can return restricted ("secret") values in some contexts; if classification
-- fails for any reason the plate is simply left alone.
local function SafeClassify(unit)
    local ok, category = pcall(ClassifyUnit, unit)
    return ok and category or false
end

local function GetPlate(unit)
    if UnitExists(unit) then
        return C_NamePlate.GetNamePlateForUnit(unit)
    end
end

local function SetPlateShown(plate, shown)
    local frame = plate.UnitFrame
    if frame and not (frame.IsForbidden and frame:IsForbidden()) then
        frame:SetAlpha(shown and 1 or 0)
    end
end

local function IsModifierHeld()
    for _, info in ipairs(ns.MODIFIERS) do
        if info.key == db.modifier then
            return not info.isDown or info.isDown()
        end
    end
    return true
end

function ns.Update()
    if not db then return end
    local hovered = IsModifierHeld() and GetPlate("mouseover")
    local target = db.showTarget and GetPlate("target")
    for plate, category in pairs(plates) do
        local hoverOnly = db.enabled and category and db.categories[category]
        SetPlateShown(plate, not hoverOnly or plate == hovered or plate == target)
    end
end

function ns.RescanPlates()
    wipe(plates)
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken
        if unit then
            plates[plate] = SafeClassify(unit)
        end
    end
    ns.Update()
end

-- Hover-only plates still need Blizzard's nameplates turned on for that unit type.
-- We only ever turn CVars on, never off, and CVar changes are blocked in combat.
local pendingCVars = false
function ns.ApplyCVars()
    if not db or not db.enabled or not db.manageCVars then return end
    if InCombatLockdown() then
        pendingCVars = true
        return
    end
    pendingCVars = false
    for _, info in ipairs(ns.CATEGORIES) do
        if db.categories[info.key] then
            pcall(C_CVar.SetCVar, info.cvar, "1")
        end
    end
end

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

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UNIT_FACTION")
events:RegisterEvent("MODIFIER_STATE_CHANGED")

events:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        NameplateOnHoverDB = CopyDefaults(ns.DEFAULTS, NameplateOnHoverDB or {})
        db = NameplateOnHoverDB
        ns.db = db
        ns.CreateOptions()
        events:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.ApplyCVars()
        ns.RescanPlates()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingCVars then ns.ApplyCVars() end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local plate = C_NamePlate.GetNamePlateForUnit(arg1)
        if plate then
            plates[plate] = SafeClassify(arg1)
            ns.Update()
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local plate = C_NamePlate.GetNamePlateForUnit(arg1)
        if plate then
            plates[plate] = nil
            SetPlateShown(plate, true) -- plates are recycled; never leave one hidden
        end
    elseif event == "UNIT_FACTION" then
        -- Reaction can change (e.g. duels, mind control), so reclassify that plate.
        local plate = arg1 and C_NamePlate.GetNamePlateForUnit(arg1)
        if plate and plates[plate] ~= nil then
            plates[plate] = SafeClassify(arg1)
            ns.Update()
        end
    else
        ns.Update()
    end
end)

-- There is no event for the mouse leaving a unit, so poll while the game runs.
local elapsedSinceUpdate = 0
events:SetScript("OnUpdate", function(_, elapsed)
    elapsedSinceUpdate = elapsedSinceUpdate + elapsed
    if elapsedSinceUpdate >= UPDATE_INTERVAL then
        elapsedSinceUpdate = 0
        ns.Update()
    end
end)
