local ADDON_NAME, ns = ...

-- The plate drawn next to the cursor for the hovered unit, in one of two looks:
--
--   * ForeverUI's, when its Nameplates module is on. ForeverUI's own Build and Update draw it,
--     so it matches your ForeverUI plates and settings exactly. If that ever fails (say a
--     ForeverUI update changes them), the Blizzard look is used instead.
--   * Blizzard's otherwise, following the game's nameplate settings (size, class colours,
--     names only for friendly players).
--
-- Health, names and casts can be "secret" on Forever: they may be handed straight to a widget
-- (a status bar fills from one, a font string shows one) but not compared or calculated with.
-- So every value goes to its widget inside a pcall and is only calculated with when plain.

local IsSecret = ns.IsSecret

-- Holds whichever plate is showing and follows the cursor.
local holder = CreateFrame("Frame", "NameplateOnHoverCard", UIParent)
holder:SetFrameStrata("TOOLTIP")
holder:SetSize(1, 1)
holder:EnableMouse(false)
holder:Hide()

local cursorGap = 22
holder:SetScript("OnUpdate", function(self)
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    self:ClearAllPoints()
    self:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", x / scale, y / scale + cursorGap)
end)

local function PlainNumber(value)
    if type(value) == "number" and not IsSecret(value) then return value end
end

-- A plain nil, asked without comparing (comparing a secret throws).
local function Missing(value)
    return not IsSecret(value) and value == nil
end

local function SetText(fontString, value)
    if not pcall(fontString.SetText, fontString, value) then
        fontString:SetText("")
    end
end

local function CVarOn(name)
    local ok, value = pcall(GetCVar, name)
    return ok and value == "1"
end

local function ClassColor(unit)
    local ok, _, classFile = pcall(UnitClass, unit)
    if not ok or type(classFile) ~= "string" or IsSecret(classFile) then return nil end
    local color = (C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(classFile))
        or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile])
    if color then return color.r, color.g, color.b end
end

-- A player of the other faction gets their name coloured by threat, in both looks, but only
-- when their health bar is in their class colour: then the bar no longer says friend or foe,
-- so the name does. Red while they're flagged for PvP or you can attack them; otherwise the
-- yellow the game's own nameplates give their names (the unit's selection colour, the same
-- one the Blizzard look's health bar uses). Everyone else keeps the look's own colour.
local THREAT_COLOR = { 1, 0.25, 0.25 } -- the same red as the other-faction label
local SAFE_COLOR = { 1, 1, 0 }         -- the game's yellow, if the selection colour fails

local function ColorName(fontString, unit, classColoredBar)
    if classColoredBar and ns.OtherFaction(unit) then
        if ns.IsPvPThreat(unit) then
            fontString:SetTextColor(THREAT_COLOR[1], THREAT_COLOR[2], THREAT_COLOR[3])
        elseif not pcall(function() fontString:SetTextColor(UnitSelectionColor(unit, true)) end) then
            fontString:SetTextColor(SAFE_COLOR[1], SAFE_COLOR[2], SAFE_COLOR[3])
        end
    end
end

---------------------------------------------------------------------------
-- ForeverUI's look
---------------------------------------------------------------------------

local function ForeverUINameplates()
    local fui = rawget(_G, "ForeverUI")
    if type(fui) ~= "table" or type(fui.GetModule) ~= "function" then return nil end
    local isRunning = fui.ModuleRunning or fui.IsModuleEnabled
    if not isRunning then return nil end
    local okRun, running = pcall(isRunning, "Nameplates")
    if not okRun or not running then return nil end
    local okGet, module = pcall(fui.GetModule, "Nameplates")
    if okGet and type(module) == "table" and type(module.Build) == "function"
        and type(module.Update) == "function" then
        return module
    end
end

local fuiPlate

local function always() return true, "Nameplate on Hover" end

-- Draws the hovered unit with ForeverUI's own code. Its "who gets a plate" rules are about the
-- plates over heads, so they are skipped for this one: you asked for it by hovering.
local function ShowForeverUI(unit)
    local module = ForeverUINameplates()
    if not module then return false end
    if not fuiPlate then
        local ok, plate = pcall(module.Build, holder)
        if not ok or not plate then return false end
        fuiPlate = plate
        plate:SetPoint("BOTTOM", holder, "BOTTOM")
    end
    fuiPlate.unit = unit
    local original = module.ShouldShow
    module.ShouldShow = always
    local ok, shown = pcall(module.Update, fuiPlate)
    module.ShouldShow = original
    if not ok or not shown then
        fuiPlate:Hide()
        return false
    end
    fuiPlate:SetAlpha(1) -- not faded like a plate that isn't your target
    -- ForeverUI's Reason gives no colour key when it paints the bar in the class colour. A
    -- "names only" plate has no bar, so its name keeps ForeverUI's colour.
    local fuiName = rawget(fuiPlate, "name")
    if fuiName and type(module.Reason) == "function" and not rawget(fuiPlate, "nameOnly") then
        local okReason, key, fallback = pcall(module.Reason, unit)
        ColorName(fuiName, unit, okReason and key == nil and not Missing(fallback))
    end
    fuiPlate:Show()
    return true
end

---------------------------------------------------------------------------
-- Blizzard's look
---------------------------------------------------------------------------

-- Built from a recording of the game's own nameplate on this client (/noh dumpplate): the same
-- art (atlases), fonts and proportions, at the size the game's plates are drawn at right now.
-- The plate is never your target here (that one keeps its own plate), so no yellow selection
-- border.

local BAR_WIDTH, BAR_HEIGHT = 124.43, 10.24
local BAR_BG_WIDTH, BAR_BG_HEIGHT = 132.26, 19.27
local LEVEL_WIDTH, LEVEL_HEIGHT = 22.28, 15.06
local LEVEL_GAP = 2 -- between the bar and the level box (the recording had 7)
local CAST_HEIGHT = 4.82
local FRIENDLY_PLAYER_COLOR = { 0.667, 0.667, 1 } -- the game's colour for friendly players

local function Font(fontString, objectName, fallback)
    fontString:SetFontObject(rawget(_G, objectName) or fallback)
end

-- An atlas from the game's own nameplate art, or a plain colour if this client lacks it.
local function Art(texture, atlas, r, g, b, a)
    if not (texture.SetAtlas and pcall(texture.SetAtlas, texture, atlas)) or not texture:GetAtlas() then
        texture:SetColorTexture(r, g, b, a)
    end
end

local blizzard = CreateFrame("Frame", nil, holder)
blizzard:SetPoint("BOTTOM", holder, "BOTTOM")
blizzard:Hide()

-- Name, centred above the bar.
local name = blizzard:CreateFontString(nil, "OVERLAY")
Font(name, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
name:SetPoint("TOP", 0, 0)
name:SetJustifyH("CENTER")
name:SetWordWrap(false)

-- Health bar, on its background frame.
local health = CreateFrame("StatusBar", nil, blizzard)
health:SetSize(BAR_WIDTH, BAR_HEIGHT)
health:SetPoint("TOP", name, "BOTTOM", 0, -6)
if not pcall(health.SetStatusBarTexture, health, "UI-HUD-CoolDownManager-Bar") then
    health:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
end
local barTexture = health:GetStatusBarTexture()
if barTexture and barTexture.SetAtlas then pcall(barTexture.SetAtlas, barTexture, "UI-HUD-CoolDownManager-Bar") end
-- The background's built-in inner shadow read too strong, too big and too deep at full size
-- and strength, so it's drawn smaller and fainter than the recording.
local BG_SHRINK = 4    -- px off its width and height
local BG_ALPHA = 0.55
local healthBg = health:CreateTexture(nil, "BACKGROUND")
healthBg:SetSize(BAR_BG_WIDTH - BG_SHRINK, BAR_BG_HEIGHT - BG_SHRINK)
healthBg:SetPoint("CENTER")
Art(healthBg, "UI-HUD-CoolDownManager-Bar-BG", 0, 0, 0, 0.8)
healthBg:SetAlpha(BG_ALPHA)

-- Level, in its small box to the right of the bar.
local levelFrame = CreateFrame("Frame", nil, blizzard)
levelFrame:SetSize(LEVEL_WIDTH, LEVEL_HEIGHT)
levelFrame:SetPoint("LEFT", health, "RIGHT", LEVEL_GAP, 0)
local levelIcon = levelFrame:CreateTexture(nil, "BACKGROUND")
levelIcon:SetAllPoints()
Art(levelIcon, "UI-HUD-Nameplates-LevelIndicator", 0, 0, 0, 0.8)
local levelText = levelFrame:CreateFontString(nil, "OVERLAY")
Font(levelText, "SystemFont_NamePlateLevel", "GameFontNormalSmall")
levelText:SetPoint("CENTER")
levelText:SetTextColor(1, 0.82, 0) -- the game writes it in gold
local levelSkull = levelFrame:CreateTexture(nil, "OVERLAY")
levelSkull:SetSize(12.65, 12.65)
levelSkull:SetPoint("CENTER")
Art(levelSkull, "UI-HUD-Nameplates-LevelIndicator-Skull", 1, 0, 0, 1)
levelSkull:Hide()

-- Cast bar under the health bar, the spell's name under that.
local cast = CreateFrame("StatusBar", nil, blizzard)
cast:SetSize(BAR_WIDTH, CAST_HEIGHT)
cast:SetPoint("TOP", health, "BOTTOM", 0, -7)
if not pcall(cast.SetStatusBarTexture, cast, "UI-CastingBar-Full-Standard") then
    cast:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    cast:SetStatusBarColor(1, 0.7, 0)
end
local castTexture = cast:GetStatusBarTexture()
if castTexture and castTexture.SetAtlas then pcall(castTexture.SetAtlas, castTexture, "UI-CastingBar-Full-Standard") end
local castBg = cast:CreateTexture(nil, "BACKGROUND")
castBg:SetAllPoints()
Art(castBg, "UI-CastingBar-Background", 0, 0, 0, 0.8)
cast.text = cast:CreateFontString(nil, "OVERLAY")
Font(cast.text, "SystemFont_NamePlateCastBar", "GameFontHighlightSmall")
cast.text:SetPoint("TOP", cast, "BOTTOM", 0, -1)
cast:Hide()

local function UpdateCast(unit)
    local reverse = false
    local ok, spell, _, _, startMS, endMS = pcall(UnitCastingInfo, unit)
    if not ok or Missing(spell) then
        reverse = true
        ok, spell, _, _, startMS, endMS = pcall(UnitChannelInfo, unit)
    end
    local start, finish = PlainNumber(startMS), PlainNumber(endMS)
    if not ok or IsSecret(spell) or spell == nil or not start or not finish or finish <= start then
        -- No cast, or one the game keeps secret (we can't time it): no cast bar.
        cast:Hide()
        return
    end
    local now = GetTime() * 1000
    cast:SetMinMaxValues(start, finish)
    cast:SetValue(reverse and (finish - (now - start)) or now)
    SetText(cast.text, spell)
    cast:Show()
end

-- The level box: shown when the unit's level differs from yours (as the game does), with a
-- skull for "??".
local function UpdateLevel(unit)
    local okLevel, level = pcall(UnitLevel, unit)
    local okMine, mine = pcall(UnitLevel, "player")
    level, mine = okLevel and PlainNumber(level), okMine and PlainNumber(mine)
    if not level then
        levelFrame:Hide()
    elseif level <= 0 then
        levelText:SetText("")
        levelSkull:Show()
        levelFrame:Show()
    else
        levelSkull:Hide()
        levelText:SetText(level)
        levelFrame:SetShown(level ~= mine)
    end
end

-- Draw at the size the game's own plates are drawn at right now (they follow the game's
-- nameplate size setting); 1 when there is no plate to measure.
local lastScale = 1
local function PlateScale()
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local frame = rawget(plate, "UnitFrame")
        if frame and not (frame.IsForbidden and frame:IsForbidden()) then
            local ok, scale = pcall(frame.GetEffectiveScale, frame)
            if ok and PlainNumber(scale) and scale > 0 then
                lastScale = scale / UIParent:GetEffectiveScale()
                break
            end
        end
    end
    return lastScale
end

local function ShowBlizzard(unit)
    blizzard:SetScale(PlateScale())

    local isPlayer = ns.Bool(UnitIsPlayer, unit) == true
    local isFriend = ns.Bool(UnitIsFriend, "player", unit) == true
    local classR, classG, classB
    if isPlayer then classR, classG, classB = ClassColor(unit) end

    local okName, value = pcall(UnitName, unit)
    SetText(name, okName and value or "")

    -- "Names only" for friendly players, if the game is set to it.
    local nameOnly = isPlayer and isFriend and CVarOn("nameplateShowOnlyNameForFriendlyPlayerUnits")
    if nameOnly and classR and CVarOn("nameplateUseClassColorForFriendlyPlayerUnitNames") then
        name:SetTextColor(classR, classG, classB)
    else
        name:SetTextColor(1, 1, 1)
    end
    -- The same test the health bar's colour uses below.
    local classColoredBar = classR and CVarOn(isFriend and "nameplateShowFriendlyClassColor" or "nameplateShowClassColor")
    ColorName(name, unit, classColoredBar and not nameOnly)
    health:SetShown(not nameOnly)

    if not nameOnly then
        local okMax, maximum = pcall(UnitHealthMax, unit)
        local okCur, current = pcall(UnitHealth, unit)
        if okMax and okCur then
            if not pcall(health.SetMinMaxValues, health, 0, maximum) then
                pcall(health.SetMinMaxValues, health, 0, 100)
            end
            pcall(health.SetValue, health, current)
        end
        -- The game's colours: class colour if it is set to that for this side, light blue for
        -- other friendly players, grey for a mob someone else tagged, otherwise friend/foe.
        if classColoredBar then
            health:SetStatusBarColor(classR, classG, classB)
        elseif isPlayer and isFriend then
            health:SetStatusBarColor(unpack(FRIENDLY_PLAYER_COLOR))
        elseif not isPlayer and ns.Bool(UnitPlayerControlled, unit) == false
            and ns.Bool(UnitIsTapDenied, unit) == true then
            health:SetStatusBarColor(0.9, 0.9, 0.9)
        elseif not pcall(function() health:SetStatusBarColor(UnitSelectionColor(unit, true)) end) then
            health:SetStatusBarColor(0.6, 0.6, 0.6)
        end
        UpdateLevel(unit)
        UpdateCast(unit)
    else
        levelFrame:Hide()
        cast:Hide()
    end

    local width = BAR_BG_WIDTH + LEVEL_WIDTH * 2 + 14
    name:SetWidth(width)
    local total = name:GetStringHeight()
    if not nameOnly then
        total = total + 6 + BAR_HEIGHT + (BAR_BG_HEIGHT - BAR_HEIGHT) / 2
        if cast:IsShown() then total = total + 7 + CAST_HEIGHT + 1 + cast.text:GetStringHeight() end
    end
    blizzard:SetSize(width, total)
    blizzard:Show()
    return total
end

---------------------------------------------------------------------------
-- Group labels: "Friend, Guild" on a line under the plate
---------------------------------------------------------------------------

-- Under the plate, where a pet's owner would go. No brackets and its own colour, so it isn't
-- mistaken for an owner or an NPC title.
local groupLabel = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
groupLabel:SetTextColor(0.55, 0.8, 1)
groupLabel:Hide()

-- Places the label under whichever plate is showing; returns the height it adds.
local function PlaceGroupLabel(text, style, blizzardHeight)
    if not text then
        groupLabel:Hide()
        return 0
    end
    groupLabel:SetText(text)
    groupLabel:ClearAllPoints()
    if style == "ForeverUI" then
        -- Below anything ForeverUI hangs under its plate (an NPC title, the cast bar).
        local below = 2
        local title = rawget(fuiPlate, "title")
        if title and title:IsShown() then below = math.max(below, title:GetStringHeight() + 3) end
        local castBar = rawget(fuiPlate, "cast")
        if castBar and castBar:IsShown() then below = math.max(below, castBar:GetHeight() + 6) end
        groupLabel:SetPoint("TOP", fuiPlate, "BOTTOM", 0, -below)
    else
        -- The plate is drawn at the game's plate scale; the label at normal size.
        groupLabel:SetPoint("TOP", blizzard, "TOP", 0, -(blizzardHeight * blizzard:GetScale() + 2))
    end
    groupLabel:Show()
    return groupLabel:GetStringHeight() + 4
end

---------------------------------------------------------------------------
-- Used by Core.lua
---------------------------------------------------------------------------

ns.Card = {}

function ns.Card.ShowFor(unit)
    local labels = ns.GroupLabels(unit)
    if ShowForeverUI(unit) then
        blizzard:Hide()
        -- ForeverUI hangs its cast bar under the plate; keep it, and the label, off the cursor.
        cursorGap = 48 + PlaceGroupLabel(labels, "ForeverUI")
        ns.Card.style = "ForeverUI"
    else
        if fuiPlate then fuiPlate:Hide() end
        local height = ShowBlizzard(unit)
        local extra = PlaceGroupLabel(labels, "Blizzard", height)
        blizzard:SetHeight(height + extra / blizzard:GetScale())
        cursorGap = 22
        ns.Card.style = "Blizzard"
    end
    holder:Show()
end

function ns.Card.Hide()
    holder:Hide()
end

function ns.Card.IsShown()
    return holder:IsShown()
end
