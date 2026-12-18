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
local holder = CreateFrame("Frame", "NameplatesOnHoverCard", UIParent)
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
-- Glow: sparks circling a plate's edge, or ping waves growing out from it, in the groups' colours
---------------------------------------------------------------------------

-- The glow round a plate, in one of several looks. Used on the cursor plate here, on the game's
-- plates (Core.lua) and in the previews on the settings page. ns.SparkleColors picks the colours,
-- one for each group the unit is in with its sparkle on, and every look shares them out equally.
-- The look (db.sparkleStyle) and speed (db.sparkleSpeed) are chosen in the settings page's Glow box.
--   * Sparks (Stars, Dots): one ring circling the edge, all one way, each spark twinkling on its
--     own beat, like the sparkle on a pet's autocast button; the sparks take the colours in turn.
--   * Ping: like sonar, outlines of the plate that start as a solid line at its edge and grow
--     outwards, fading as they go; several overlap, evenly spaced, the colours taking turns.
local SPARK_COUNT = 40     -- sparks in the ring (as many as four rings of ten had)
local SPARK_ALPHA = 0.9
local SPARK_PAD = 5        -- px outside the covered region
ns.SPARK_TARGET_PAD = 10  -- px outside your target's game plate, clear of its selection border
local PING_WAVES = 8      -- waves at a time, however many colours; each new wave takes the next colour
local PING_DISTANCE = 24   -- px a wave grows outwards before it has faded away
local PING_LINE = 1        -- px, the line's thickness
local PING_SPEED = 0.6     -- a wave takes this share of the sparks' lap time
local PING_FADE_IN = 0.12  -- share of a wave's life spent fading in (while it already grows)
local PING_CYCLE = 1.8     -- a wave's cycle is this many times its life; the rest is a pause before it starts again

-- The looks to choose from. Sparks: texture, and sizes repeating round the ring.
ns.SPARKLE_STYLES = {
    { key = "stars", label = "Stars", texture = "Interface\\Cooldown\\star4",
      sizes = { 10, 7, 10, 7, 7, 10, 7, 10, 10, 7 } },
    { key = "dots", label = "Dots", texture = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
      sizes = { 4, 3, 4, 3, 3, 4, 3, 4, 4, 3 } },
    { key = "ping", label = "Ping", ping = true },
    -- The ping run backwards: waves close in from outside and vanish at the plate's edge.
    { key = "collapse", label = "Collapse", ping = true, reverse = true },
}
local STYLE_BY_KEY = {}
for _, style in ipairs(ns.SPARKLE_STYLES) do STYLE_BY_KEY[style.key] = style end
ns.DEFAULT_SPARKLE_STYLE = "dots"

-- Seconds per lap for each speed on the settings page's slider, 1 (slow) to 5 (fast).
local SPEED_PERIODS = { 16, 11, 8, 5.5, 3.5 }
ns.DEFAULT_SPARKLE_SPEED = 3

local function Period()
    local speed = ns.db and tonumber(ns.db.sparkleSpeed) or ns.DEFAULT_SPARKLE_SPEED
    return SPEED_PERIODS[math.min(5, math.max(1, math.floor(speed + 0.5)))]
end

-- A point on the edge of a width x height box, t from 0 to 1 starting at the bottom left and
-- going up the left side.
local function PlaceOnEdge(width, height, t)
    local d = (t % 1) * 2 * (width + height)
    if d < height then return 0, d end
    d = d - height
    if d < width then return d, height end
    d = d - width
    if d < height then return width, height - d end
    return width - (d - height), 0
end

-- The next colour in turn for a wave that is starting, from the colours last given to Cover.
local function NextColor(self)
    self.colorTurn = self.colorTurn % #self.colors + 1
    return self.colors[self.colorTurn]
end

local PaintWave -- below

local function SparkleUpdate(self, elapsed)
    self.clock = self.clock + elapsed
    if self.style.ping then
        -- Each wave grows from the edge outwards and fades, then starts again at the edge.
        self.lap = (self.lap + elapsed / (Period() * PING_SPEED * PING_CYCLE)) % 1
        for _, wave in ipairs(self.activeWaves) do
            local cycle = (self.lap + wave.offset) % 1
            -- Starting again: it takes the next colour, so added or removed colours come in and go
            -- out with new waves.
            if wave.cycle and cycle < wave.cycle then PaintWave(wave, NextColor(self)) end
            wave.cycle = cycle
            local progress = cycle * PING_CYCLE
            if progress >= 1 then progress = 1 end -- waiting to start again: faded out at its widest
            -- Collapse plays the same wave backwards in time: it fades in far out, brightens as it
            -- closes in, and fades out quickly at the edge.
            if self.style.reverse then progress = 1 - progress end
            local grow = progress * PING_DISTANCE
            wave:ClearAllPoints()
            wave:SetPoint("TOPLEFT", self, "TOPLEFT", -grow, grow)
            wave:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", grow, -grow)
            -- A quick fade in as it starts growing, then a slow fade out.
            wave:SetAlpha(math.min(1, progress / PING_FADE_IN) * (1 - progress) ^ 1.5)
        end
        return
    end
    -- Moved on by the speed of the moment, so changing the speed doesn't make the ring jump.
    self.lap = (self.lap + elapsed / Period()) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    for _, spark in ipairs(self.active) do
        local x, y = PlaceOnEdge(width, height, spark.offset + self.lap)
        spark:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        spark:SetAlpha(SPARK_ALPHA * (0.55 + 0.45 * math.sin(self.clock * 5 + spark.phase)))
    end
end

-- Gives every spark the look's texture and sizes, if the look has changed.
local function ApplyStyle(self)
    local key = self.fixedStyle or (ns.db and ns.db.sparkleStyle) or ns.DEFAULT_SPARKLE_STYLE
    local style = STYLE_BY_KEY[key] or STYLE_BY_KEY[ns.DEFAULT_SPARKLE_STYLE]
    if self.style == style then return end
    self.style = style
    if style.ping then return end
    for i, spark in ipairs(self.sparks) do
        spark:SetTexture(style.texture)
        local size = style.sizes[(i - 1) % #style.sizes + 1]
        spark:SetSize(size, size)
    end
end

-- One ping wave: an outline drawn inside its own frame's edge. Each side is a solid line with a
-- soft 1 px fade on either side, and none of it snaps to the pixel grid: a hard 1 px line jumps
-- from pixel to pixel as the wave grows by fractions of one, and comes and goes at UI scales
-- under 1, which flickers. The fades blend the line smoothly across pixels instead.
local PING_FEATHER = 1 -- px of fade on each side of the line
local PING_SIDES = {
    -- side, the two corners it runs between, the gradient's direction, and whether the
    -- gradient's first colour (bottom or left) is on the outside.
    { "TOP", "TOPLEFT", "TOPRIGHT", "VERTICAL", false },
    { "BOTTOM", "BOTTOMLEFT", "BOTTOMRIGHT", "VERTICAL", true },
    { "LEFT", "TOPLEFT", "BOTTOMLEFT", "HORIZONTAL", true },
    { "RIGHT", "TOPRIGHT", "BOTTOMRIGHT", "HORIZONTAL", false },
}

local function NewWave(self)
    local wave = CreateFrame("Frame", nil, self)
    wave.strips = {}
    for _, side in ipairs(PING_SIDES) do
        local name, cornerA, cornerB, orientation, outsideFirst = unpack(side)
        local across = orientation == "VERTICAL" -- top and bottom run across the full width
        -- From the outside in: the outer fade, the line, the inner fade.
        local offset = 0
        for _, part in ipairs({ { "out", PING_FEATHER }, { "line", PING_LINE }, { "in", PING_FEATHER } }) do
            local kind, width = part[1], part[2]
            local strip = wave:CreateTexture(nil, "OVERLAY")
            strip:SetTexture("Interface\\Buttons\\WHITE8X8")
            if strip.SetSnapToPixelGrid then
                strip:SetSnapToPixelGrid(false)
                strip:SetTexelSnappingBias(0)
            end
            -- Each part is a ring of its own, offset in from the wave's edge on all four sides,
            -- so the sides meet squarely at the corners: the top and bottom run the ring's full
            -- width, and the left and right fit between them, neither poking out nor leaving a
            -- gap.
            local left = cornerA:find("LEFT") and 1 or -1  -- inwards across
            local top = cornerA:find("TOP") and -1 or 1    -- inwards down or up
            local endA, endB = 0, 0
            if not across then endA, endB = -(offset + width), offset + width end
            local xA = left * offset
            local yA = across and top * offset or endA
            local xB = across and -offset or left * offset
            local yB = across and top * offset or endB
            strip:SetPoint(cornerA, wave, cornerA, xA, yA)
            strip:SetPoint(cornerB, wave, cornerB, xB, yB)
            if across then strip:SetHeight(width) else strip:SetWidth(width) end
            strip.orientation = orientation
            -- Which end of the gradient is clear: the outside one for the outer fade, the inside
            -- one for the inner fade; neither for the line.
            if kind == "out" then strip.clearFirst = outsideFirst
            elseif kind == "in" then strip.clearFirst = not outsideFirst end
            wave.strips[#wave.strips + 1] = strip
            offset = offset + width
        end
    end
    wave:Hide()
    return wave
end

-- Colours a wave's strips, if the colour has changed.
function PaintWave(wave, color)
    if wave.color == color then return end
    wave.color = color
    local r, g, b = color[1], color[2], color[3]
    local solid, clear = CreateColor(r, g, b, 1), CreateColor(r, g, b, 0)
    for _, strip in ipairs(wave.strips) do
        if strip.clearFirst == nil then
            strip:SetVertexColor(r, g, b, 1)
        elseif strip.clearFirst then
            strip:SetGradient(strip.orientation, clear, solid)
        else
            strip:SetGradient(strip.orientation, solid, clear)
        end
    end
end

-- Puts the glow round region in colors ({ { r, g, b }, ... }), shared out equally: the ring uses
-- the most sparks up to SPARK_COUNT that divide evenly (39 for three colours); the ping, always
-- PING_WAVES waves, each taking the next colour as it starts. pad: px outside region (SPARK_PAD unless given).
local function SparkleCover(self, region, colors, pad)
    pad = pad or SPARK_PAD
    ApplyStyle(self)
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
    self:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
    local n = math.max(1, #colors)
    local ping = self.style.ping
    local count = ping and PING_WAVES or SPARK_COUNT - SPARK_COUNT % n
    -- A different set of colours from last time (a sparkle switched on or off): every wave is
    -- coloured again at once, rather than waiting for the old colours to fade out.
    local changed = not self.colors or #self.colors ~= #colors
    for i = 1, #colors do
        if changed then break end
        changed = self.colors[i] ~= colors[i]
    end
    if changed then self.colors, self.colorTurn = { unpack(colors) }, 0 end
    wipe(self.active)
    wipe(self.activeWaves)
    for i, spark in ipairs(self.sparks) do
        if not ping and i <= count then
            local color = colors[(i - 1) % n + 1]
            spark.offset = (i - 1) / count
            spark:SetVertexColor(color[1], color[2], color[3])
            spark:Show()
            self.active[#self.active + 1] = spark
        else
            spark:Hide()
        end
    end
    local fresh = {} -- new waves, still to be coloured
    for i = 1, math.max(ping and count or 0, #self.waves) do
        local wave = self.waves[i]
        if ping and i <= count then
            if not wave then
                wave = NewWave(self)
                self.waves[i] = wave
            end
            wave.offset = (i - 1) / count
            if changed or not wave.color then fresh[#fresh + 1] = wave end
            wave:Show()
            self.activeWaves[#self.activeWaves + 1] = wave
        elseif wave then
            wave:Hide()
        end
    end
    -- Coloured in turn (new waves, or all of them when the colours changed) from the furthest out (the next to start again) to the nearest, so the
    -- colours keep their order as the waves come round.
    table.sort(fresh, function(a, b) return (self.lap + a.offset) % 1 > (self.lap + b.offset) % 1 end)
    for _, wave in ipairs(fresh) do PaintWave(wave, NextColor(self)) end
    self:Show()
end

-- How far past the covered region a look draws at most, in px (with the usual pad): the ping's
-- waves at their furthest, or half the biggest spark. The settings page sizes its previews by it.
function ns.SparkleReach(styleKey)
    local style = STYLE_BY_KEY[styleKey]
    if not style then return SPARK_PAD end
    if style.ping then return SPARK_PAD + PING_DISTANCE end
    local biggest = 0
    for _, size in ipairs(style.sizes or {}) do biggest = math.max(biggest, size) end
    return SPARK_PAD + biggest / 2
end

-- fixedStyle: a look's key, to always use that one (the settings page's previews); otherwise it
-- follows the chosen look.
function ns.NewSparkle(parent, fixedStyle)
    local frame = CreateFrame("Frame", nil, parent)
    frame:EnableMouse(false)
    frame.clock = math.random() * 10 -- so plates side by side don't sparkle in step
    frame.lap = math.random()
    frame.colorTurn = 0
    frame.fixedStyle = fixedStyle
    frame.sparks, frame.active = {}, {}
    frame.waves, frame.activeWaves = {}, {}
    for i = 1, SPARK_COUNT do
        local spark = frame:CreateTexture(nil, "OVERLAY")
        spark:SetBlendMode("ADD")
        spark.phase = math.random() * 2 * math.pi
        spark:Hide()
        frame.sparks[i] = spark
    end
    frame.Cover = SparkleCover
    frame:SetScript("OnUpdate", SparkleUpdate)
    frame:Hide()
    return frame
end

local cursorSparkle = ns.NewSparkle(holder)
cursorSparkle:SetFrameLevel(holder:GetFrameLevel() + 20) -- over the plate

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

local function always() return true, "Nameplates on Hover" end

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

-- The sparkle goes round the whole of a Blizzard-style plate: its name, health bar and level box,
-- and whatever else is showing above or below them (auras, cast bar, the spell's name). They
-- aren't one frame, so helper (a plain frame) is sized and placed round them, measured in the
-- bar's own units: from the bottom of the lowest part to the top of the highest, and from the
-- bar's left to the level box's right, wider wherever a part is wider (parts are centred over the
-- bar). Anything the game won't measure (secret) falls back to the sizes recorded from a real plate.
--   bar, name, level: the regions (name and level may be nil); levelGap: px between bar and level.
--   extras: optional { above = { { region, gap[, "content"] }, ... }, below = { ... } }, stacked
--   outwards from the name (above) or the bar (below) in that order; hidden ones are skipped.
--   "content": a container measured by what's in it (ContentHeight), and left out while empty.
local NAME_GAP = 6 -- between the name and the bar, as in the recording

local function Measure(region, method)
    if not region then return nil end
    local ok, value = pcall(region[method], region)
    return ok and PlainNumber(value) or nil
end

local function IsDrawn(region)
    if not region then return false end
    local ok, shown = pcall(region.IsVisible, region)
    return ok and not IsSecret(shown) and shown == true
end

-- For a container such as the auras: the height of what's actually in it (its tallest visible
-- piece with a picture, an aura's icon, so one row), or nil when nothing in it is showing. The
-- container itself keeps its full size even when empty, which left a big gap above the name.
local function ContentHeight(frame, depth)
    local tallest
    local okKids, kids = pcall(function() return { frame:GetChildren() } end)
    for _, child in ipairs(okKids and kids or {}) do
        if IsDrawn(child) then
            local okRegions, regions = pcall(function() return { child:GetRegions() } end)
            for _, region in ipairs(okRegions and regions or {}) do
                if region.GetTexture and IsDrawn(region) then
                    local okTexture, texture = pcall(region.GetTexture, region)
                    if okTexture and (IsSecret(texture) or texture ~= nil) then
                        local height = Measure(child, "GetHeight")
                        if height and height > 0 then tallest = math.max(tallest or 0, height) end
                        break
                    end
                end
            end
            if depth > 0 then
                local inner = ContentHeight(child, depth - 1)
                if inner then tallest = math.max(tallest or 0, inner) end
            end
        end
    end
    return tallest
end

-- A part's width and height: a font string by its text, anything else by its frame.
local function SizeOf(region)
    local isText = region.GetStringWidth ~= nil
    return Measure(region, isText and "GetStringWidth" or "GetWidth") or 0,
        Measure(region, isText and "GetStringHeight" or "GetHeight") or 0
end

function ns.FitBounds(helper, bar, name, level, levelGap, extras)
    local barWidth = Measure(bar, "GetWidth") or BAR_WIDTH
    local barHeight = Measure(bar, "GetHeight") or BAR_HEIGHT
    local left, right, top, bottom = 0, barWidth, barHeight, 0
    local function Widen(width)
        if width > barWidth then
            left = math.min(left, -(width - barWidth) / 2)
            right = math.max(right, (barWidth + width) / 2)
        end
    end
    if IsDrawn(level) then
        right = right + levelGap + (Measure(level, "GetWidth") or LEVEL_WIDTH)
    end
    if IsDrawn(name) then
        top = top + NAME_GAP + (Measure(name, "GetStringHeight") or 12)
        Widen(Measure(name, "GetStringWidth") or 0)
    end
    for _, part in ipairs(extras and extras.above or {}) do
        if part[3] == "content" then
            -- A container (the auras): only as tall as what's in it, and only if anything is.
            local height = IsDrawn(part[1]) and ContentHeight(part[1], 2)
            if height then top = top + part[2] + height end
        elseif IsDrawn(part[1]) then
            local width, height = SizeOf(part[1])
            top = top + part[2] + height
            Widen(width)
        end
    end
    for _, part in ipairs(extras and extras.below or {}) do
        if IsDrawn(part[1]) then
            local width, height = SizeOf(part[1])
            bottom = bottom - part[2] - height
            Widen(width)
        end
    end
    helper:ClearAllPoints()
    helper:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", left, bottom)
    helper:SetSize(right - left, top - bottom)
    return helper
end

-- Round the cursor plate's Blizzard look; in its scale, since it's a child of it. Its cast bar
-- hangs 7 px under the bar, the spell's name 1 px under that.
local cursorBounds = CreateFrame("Frame", nil, blizzard)
local CURSOR_EXTRAS = { below = { { cast, 7 }, { cast.text, 1 } } }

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
    -- Group sparkle round the plate: ForeverUI's box, or the Blizzard look's name, bar and level
    -- (just the name if names only).
    local colors = ns.SparkleColors(unit)
    if colors then
        local region = ns.Card.style == "ForeverUI" and fuiPlate
            or (health:IsShown()
                and ns.FitBounds(cursorBounds, health, name, levelFrame, LEVEL_GAP, CURSOR_EXTRAS) or name)
        cursorSparkle:Cover(region, colors)
    else
        cursorSparkle:Hide()
    end
    holder:Show()
end

function ns.Card.Hide()
    holder:Hide()
end

function ns.Card.IsShown()
    return holder:IsShown()
end
