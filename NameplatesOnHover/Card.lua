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
-- The look (db.sparkleStyle), speed (db.sparkleSpeed) and intensity (db.sparkleIntensity) are chosen in the settings page's Glow box.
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
local PING_FEATHER = 1     -- px of soft fade on each side of the line (see NewWave)
local PING_RINGS_BELOW = 3  -- px: lines thinner than this are drawn as fixed rings lit in turn (see StartRings)
local PING_SPLIT_GAMMA = 0.8 -- brightness curve for a line shared between two rings (see LightRings)
local PING_SPEED = 0.6     -- a wave takes this share of the sparks' lap time
local PING_FADE_IN = 0.12  -- share of a wave's life spent fading in (while it already grows)
local PING_CYCLE = 1.8     -- a wave's cycle is this many times its life; the rest is a pause before it starts again

-- Fire: fireballs spinning round the plate in 3D, like a weapon's fire enchant round
-- its blade: it runs along the plate and back while circling it over the top, to the front, under
-- the bottom and round the back, bigger and brighter in front, smaller and dimmer behind, with a
-- fading trail.
local FIRE_TEXTURE = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64" -- a soft round glow
local FIRE_SIZE = 14         -- px, a fireball's glow from the side (bigger in front, smaller behind)
local FIRE_CORE = 0.45       -- its hot centre's size, as a share of the glow
local FIRE_DEPTH = 0.4       -- how much bigger in front, and smaller behind (0.4: 40%)
local FIRE_TURNS = 3         -- turns round the plate for each run along it and back
local FIRE_RUN = 1.5         -- a run along the plate and back takes this many of the sparks' lap times
local FIRE_TRAIL_LENGTH = 0.06 -- the trail's length, as a share of a run
local FIRE_TRAIL_SPACING = 2   -- px between trail copies, about (more copies on bigger plates)
local FIRE_TRAIL_MIN, FIRE_TRAIL_MAX = 6, 40 -- trail copies at the least and most
local FIRE_BALLS = 6           -- fireballs, however many colours
local FIRE_PLANES = 3          -- slants they circle at (FIRE_TILTS for 3), two fireballs to each

-- Flames: a small upside-down fire under the plate (see FlamesUpdate).
local FLAME_HEIGHT = 62      -- px the flames hang below the plate in the middle, at most
local FLAME_TAPER = 1      -- how quickly they shrink towards the ends (higher: sooner)
local FLAME_SIZE = 14         -- px, an ember at the middle as it starts
local FLAME_SPACING = 1.5    -- px of plate for each ember
local FLAME_MIN, FLAME_MAX = 26, 120 -- embers at the least and most
local FLAME_SPEED = 0.1      -- an ember lives this share of the sparks' lap time
local FLAME_WAVER = 1.5      -- px it sways sideways as it drifts
local FLAME_FAN = 0.3        -- share of the plate's width the embers fan out (or in) by at the top, per step of spread
local FLAME_TALL = 0.5       -- how much of the spread step goes into their height too (0.7 to 1.5 times as tall)
local function FlameHeightScale(spread) return 1 + (spread - 1) * FLAME_TALL end
local FLAME_HOT = 0        -- how near white it starts
local FLAME_ABOVE = true     -- true: an upright fire rising from the bar's top; false: hanging from its bottom

-- The looks to choose from. Sparks: texture, and sizes repeating round the ring. isolate: keep the
-- plate's cast bar and title clear of the glow (see ns.IsolatePush). intensity: what the
-- Intensity slider changes, if not how see-through the glow is (see INTENSITY_SCALES).
ns.SPARKLE_STYLES = {
    { key = "stars", label = "Stars", texture = "Interface\\Cooldown\\star4",
      sizes = { 10, 7, 10, 7, 7, 10, 7, 10, 10, 7 }, isolate = true },
    { key = "dots", label = "Dots", texture = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask",
      -- Marching ants: all one size, steady (no twinkle), and fewer, so further apart.
      sizes = { 3 }, steady = true, count = 36, isolate = true },
    { key = "ping", label = "Ping", ping = true, isolate = true, intensity = "line" },
    -- The ping run backwards: waves close in from outside and vanish at the plate's edge.
    { key = "collapse", label = "Collapse", ping = true, reverse = true, isolate = true, intensity = "line" },
    { key = "fire", label = "Orbs", fire = true, intensity = "size" }, -- shown as Orbs (was Fire; the key stays so saved choices keep working)
    -- Intensity also dims it below the default (intensityAlpha, per setting 1 to 5).
    { key = "flames", label = "Emit", -- shown as Emit (was Flames; the key stays so saved choices keep working)
      flames = true, intensity = "spread", intensityAlpha = { 0.4, 0.7, 1, 1, 1 } },
    -- A light sweeping side to side just above the plate, with a fading trail (see RiderUpdate).
    { key = "rider", label = "Rider", rider = true },
    -- Little stars blinking in and out round the plate, each a new one (see SparklesUpdate).
    { key = "sparkles", label = "Sparkles", sparkles = true, isolate = true, intensity = "count" },
}

-- Rider: one light running back and forth along a faint track just above the plate, easing into
-- each end like a pendulum, its trail bunching up as it turns. Each sweep takes the next colour.
local RIDER_GAP = 3          -- px between the plate's top and the light's bottom (more round your target)
local RIDER_WIDTH = 18       -- px, the light's glow across
local RIDER_HEIGHT = 7       -- px, and up and down
local RIDER_CORE = 0.45      -- its bright centre's size, as a share of the glow
local RIDER_TRAIL = 12       -- copies behind it
local RIDER_TRAIL_STEP = 0.012 -- share of a there-and-back between copies
local RIDER_SPEED = 0.2      -- a there-and-back takes this share of the sparks' lap time
local RIDER_TRACK_ALPHA = 0.18 -- the faint line it runs along, at its brightest
local RIDER_TRACK_FADE = 0.3   -- share of the line at each end that fades out to nothing

-- Sparkles: little stars that blink in and out round the plate, each one new, in a new place:
-- none is shown twice. As many at a time as fit the plate's size (one for every
-- SPARKLES_SPACING px round it), each lasting a little while (SPARKLES_LIFE of the Speed
-- slider's lap, give or take), the colours taking turns.
local SPARKLES_TEXTURE = "Interface\\Cooldown\\star4"
local SPARKLES_SPACING = 22     -- px of the ring for each star showing at once
local SPARKLES_MIN, SPARKLES_MAX = 4, 72
local SPARKLES_LIFE = 0.11      -- a star lasts this share of the lap (about 0.9 s at Speed 3)
local SPARKLES_LIFE_SPREAD = 0.5 -- give or take this share of that
local SPARKLES_SIZE_MIN, SPARKLES_SIZE_MAX = 7, 13 -- px, at its brightest
local SPARKLES_JITTER = 4       -- px it may land off the ring, in or out
local STYLE_BY_KEY = {}
for _, style in ipairs(ns.SPARKLE_STYLES) do STYLE_BY_KEY[style.key] = style end
ns.DEFAULT_SPARKLE_STYLE = "dots"

-- Seconds per lap for each speed on the settings page's slider, 1 (slow) to 5 (fast).
local SPEED_PERIODS = { 16, 11, 8, 5.5, 3.5 }
ns.DEFAULT_SPARKLE_SPEED = 3

-- How see-through the glow is for each Intensity on the slider, 1 (faint) to 5 (full).
local INTENSITY_ALPHAS = { 0.3, 0.5, 0.7, 0.85, 1 }
ns.DEFAULT_SPARKLE_INTENSITY = 5

-- Speed and Intensity are kept for each look (db.sparkleSpeeds[key], db.sparkleIntensities[key]),
-- falling back to the one value all looks shared before (db.sparkleSpeed, db.sparkleIntensity),
-- then the default. kind: "speed" or "intensity". Returns a whole number from 1 to 5.
local GLOW_SETTINGS = {
    speed = { "sparkleSpeeds", "sparkleSpeed", ns.DEFAULT_SPARKLE_SPEED },
    intensity = { "sparkleIntensities", "sparkleIntensity", ns.DEFAULT_SPARKLE_INTENSITY },
}
-- Looks whose Intensity means something else (style.intensity) change that by a multiplier from
-- these, picked by the slider, and stay fully opaque. 3, the middle, is the look as it was
-- designed, and their default; the shared value from before doesn't apply to them.
local INTENSITY_SCALES = {
    line = { 1 / 3, 2 / 3, 1, 4 / 3, 5 / 3 }, -- Ping and Collapse: the line's whole width, fades included: 1 to 5 px
    size = { 0.6, 0.8, 1, 1.25, 1.5 },   -- Fire: the fireballs' size
    spread = { 0.4, 0.7, 1, 1.5, 2 },    -- Flames: how far they spread sideways as they rise
    count = { 0.4, 0.7, 1, 1.4, 1.8 },   -- Sparkles: how many at once
}
local INTENSITY_SCALE_DEFAULT = 3

function ns.GetGlowSetting(kind, styleKey)
    local info, db = GLOW_SETTINGS[kind], ns.db
    local value = db and type(db[info[1]]) == "table" and tonumber(db[info[1]][styleKey])
    local style = STYLE_BY_KEY[styleKey]
    if kind == "intensity" and style and style.intensity then
        value = value or INTENSITY_SCALE_DEFAULT
    end
    value = value or (db and tonumber(db[info[2]])) or info[3]
    return math.min(5, math.max(1, math.floor(value + 0.5)))
end

-- The multiplier a look's Intensity gives its own measure (style.intensity), 1 for the others.
local function IntensityScale(styleKey)
    local style = STYLE_BY_KEY[styleKey]
    local scales = style and style.intensity and INTENSITY_SCALES[style.intensity]
    return scales and scales[ns.GetGlowSetting("intensity", styleKey)] or 1
end

-- How far Ping and Collapse waves travel by Intensity, 1 to 5 (and so how far apart the lines
-- sit): closer for thin lines, further for thick ones, but less than the width changes.
local PING_DISTANCE_SCALES = { 0.6, 0.8, 1, 1.2, 1.4 }
local function PingDistanceScale(styleKey)
    return PING_DISTANCE_SCALES[ns.GetGlowSetting("intensity", styleKey)] or 1
end

function ns.SetGlowSetting(kind, styleKey, value)
    local info, db = GLOW_SETTINGS[kind], ns.db
    if not db or not styleKey then return end
    if type(db[info[1]]) ~= "table" then db[info[1]] = {} end
    db[info[1]][styleKey] = value
end

-- How see-through the glow is: by the Intensity slider, unless the look uses it for something
-- else (then fully opaque).
local function Intensity(styleKey)
    local style = STYLE_BY_KEY[styleKey]
    if style and style.intensityAlpha then
        return style.intensityAlpha[ns.GetGlowSetting("intensity", styleKey)] or 1
    end
    if style and style.intensity then return 1 end
    return INTENSITY_ALPHAS[ns.GetGlowSetting("intensity", styleKey)]
end

local function Period(styleKey)
    return SPEED_PERIODS[ns.GetGlowSetting("speed", styleKey)]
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

-- Every picture a glow draws is made here. The game normally loads a picture's file in the
-- background the first time it's needed and draws nothing until it's ready, so a glow picked for the
-- first time could take seconds to show. This asks for it to be loaded at once instead.
function ns.GlowTexture(parent, sublevel)
    local texture = parent:CreateTexture(nil, "OVERLAY", nil, sublevel or 0)
    if texture.SetBlockingLoadsRequested then pcall(texture.SetBlockingLoadsRequested, texture, true) end
    return texture
end

local PaintWave, LayoutWave, PixelSize, StartRings, LightRings, FinishRings, HideRings -- below

-- Where a fireball is at t (a share of its run, plus its own offset) on a width x height box:
-- x along the plate, easing round at the ends; y round it; depth 1 in front, -1 behind.
-- tilt: the slant of its circle round the plate, in radians (0: straight up and down). A slanted
-- circle sways sideways too, so the run along the plate is kept that far in from the ends.
local function FirePoint(width, height, t, offset, tilt)
    local radius = height / 2
    local sway = radius * math.abs(math.sin(tilt))
    local run = (t + offset) % 1
    local x = sway + (1 - math.cos(2 * math.pi * run)) / 2 * math.max(0, width - 2 * sway)
    local angle = 2 * math.pi * (FIRE_TURNS * t + offset)
    local round = math.sin(angle) * radius
    return x + round * math.sin(tilt), radius + round * math.cos(tilt), math.cos(angle)
end

-- Each colour's fireballs circle at their own slant, in degrees, spread evenly either side of
-- upright like the rings of an atom: one colour upright, two crossing, three a fan, and so on.
local FIRE_TILTS = {
    { 0 },
    { -30, 30 },
    { -40, 0, 40 },
    { -45, -15, 15, 45 },
}
local function FireTilt(color, colors)
    local tilts = FIRE_TILTS[colors]
    local degrees = tilts and tilts[color] or (-45 + 90 * (color - 1) / math.max(1, colors - 1))
    return math.rad(degrees)
end

-- How many trail copies a fireball gets on a box this size: enough to keep them about
-- FIRE_TRAIL_SPACING px apart along the same length of trail (FIRE_TRAIL_LENGTH of a run), so a
-- big plate's fireballs, which move further in the same time, get more copies, not wider gaps.
local function TrailCopies(width, height)
    local path = 2 * width + 2 * math.pi * (height / 2) * FIRE_TURNS -- px in one run, roughly
    local copies = math.ceil(FIRE_TRAIL_LENGTH * path / FIRE_TRAIL_SPACING)
    return math.max(FIRE_TRAIL_MIN, math.min(FIRE_TRAIL_MAX, copies))
end

-- A glow texture for a fireball, in its colour.
local function NewFirePart(self, ball, sublevel)
    local part = ns.GlowTexture(self, sublevel)
    part:SetTexture(FIRE_TEXTURE)
    part:SetBlendMode("ADD")
    if ball.color then part:SetVertexColor(ball.color[1], ball.color[2], ball.color[3]) end
    part:Hide()
    return part
end

local function FireUpdate(self, elapsed)
    self.lap = (self.lap + elapsed / (Period(self.style.key) * FIRE_RUN)) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    local copies = TrailCopies(width, height)
    local gap = FIRE_TRAIL_LENGTH / copies
    -- Many copies overlap more, so each is dimmer, keeping the trail about as bright.
    local trailAlpha = math.min(1, math.sqrt(FIRE_TRAIL_MIN / copies))
    local fireSize = FIRE_SIZE * IntensityScale(self.style.key) -- Intensity: the fireballs' size
    for _, ball in ipairs(self.activeBalls) do
        -- A flame's flicker: two quick waves out of step.
        local flicker = 0.85 + 0.15 * math.sin(self.clock * 23 + ball.phase) * math.sin(self.clock * 7)
        for k = 1, math.max(copies + 1, #ball.parts) do
            local part = ball.parts[k]
            if k <= copies + 1 then
                if not part then
                    part = NewFirePart(self, ball, k == 1 and 2 or 1)
                    ball.parts[k] = part
                end
                local x, y, depth = FirePoint(width, height, self.lap - (k - 1) * gap, ball.offset, ball.tilt)
                local near = (depth + 1) / 2                -- 0 behind, 1 in front
                local fade = 1 - (k - 1) / (copies + 1)    -- the trail thins and fades
                local size = fireSize * (1 + FIRE_DEPTH * depth) * (0.4 + 0.6 * fade)
                local alpha = (0.25 + 0.75 * near) * fade * flicker
                part:SetSize(size, size)
                part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                part:SetAlpha(k == 1 and alpha or alpha * trailAlpha)
                part:Show()
                if k == 1 then
                    local core = size * FIRE_CORE * flicker
                    ball.core:SetSize(core, core)
                    ball.core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
                    ball.core:SetAlpha(alpha)
                end
            elseif part then
                part:Hide()
            end
        end
    end
end

-- One fireball: its glow, and its trail (made as needed), in its colour, and a hot centre near
-- white.
local function NewFireball(self)
    local ball = { parts = {}, phase = math.random() * 2 * math.pi }
    ball.core = NewFirePart(self, ball, 3)
    return ball
end

local function ShowFireball(ball, color, shown)
    if color then ball.color = color end
    for _, part in ipairs(ball.parts) do
        if color then part:SetVertexColor(color[1], color[2], color[3]) end
        if not shown then part:Hide() end -- FireUpdate shows the ones in use
    end
    if color then
        -- The centre burns hotter: most of the way to white.
        ball.core:SetVertexColor(color[1] + (1 - color[1]) * 0.6, color[2] + (1 - color[2]) * 0.6,
            color[3] + (1 - color[3]) * 0.6)
    end
    ball.core:SetShown(shown)
end

-- Flames: a small fire hanging upside down under the plate, like a fireplace's flames turned over:
-- tallest in the middle and tapering to nothing at the ends. Embers start at the plate's bottom
-- edge, hot (near white), and drift down, shrinking, wavering and fading into their colour.
local function FlameShape(u) -- 0 at the ends, 1 in the middle
    return math.sin(math.pi * u) ^ FLAME_TAPER
end

-- A new ember's place along the plate, more of them towards the middle.
local function NewEmber(ember)
    ember.u = 0.5 + (math.random() + math.random() - 1) * 0.5
    ember.phase = math.random() * 2 * math.pi
    ember.reach = 0.7 + 0.3 * math.random() -- how far down this one gets, of the most there
end

local function FlamesUpdate(self, elapsed)
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    local colors = self.colors
    if not colors or #colors == 0 then return end
    local count = math.max(FLAME_MIN, math.min(FLAME_MAX, math.floor(width / FLAME_SPACING)))
    local step = elapsed / (Period(self.style.key) * FLAME_SPEED)
    -- Intensity: how far they spread sideways as they rise (fanning out from the middle, and swaying).
    local spread = IntensityScale(self.style.key)
    local tall = FlameHeightScale(spread) -- and how tall they rise
    local pad = self.pad or SPARK_PAD
    -- Where the embers start: the covered region's top edge (rising) or bottom edge (hanging).
    local start, direction = pad, -1
    if FLAME_ABOVE then start, direction = height - pad, 1 end
    for i = 1, math.max(count, #self.embers) do
        local ember = self.embers[i]
        if i <= count then
            if not ember then
                ember = ns.GlowTexture(self)
                ember:SetTexture(FIRE_TEXTURE)
                ember:SetBlendMode("ADD")
                NewEmber(ember)
                ember.life = (i - 1) / count -- spread out, so they don't all start together
                self.embers[i] = ember
            end
            ember.life = ember.life + step
            if ember.life >= 1 then
                ember.life = ember.life % 1
                NewEmber(ember)
            end
            local life, shape = ember.life, FlameShape(ember.u)
            local color = colors[(i - 1) % #colors + 1]
            -- Hot at the plate, its own colour further down.
            local hot = (1 - life) ^ 2 * FLAME_HOT
            ember:SetVertexColor(color[1] + (1 - color[1]) * hot, color[2] + (1 - color[2]) * hot,
                color[3] + (1 - color[3]) * hot)
            local x = ember.u * width + (ember.u - 0.5) * width * (spread - 1) * FLAME_FAN * life
                + math.sin(self.clock * 6 + ember.phase) * FLAME_WAVER * spread * life
            local y = start + direction * life * FLAME_HEIGHT * tall * shape * ember.reach
            local size = FLAME_SIZE * (0.45 + 0.55 * shape) * (1 - 0.6 * life)
            ember:SetSize(size, size)
            ember:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
            ember:SetAlpha(math.min(1, life / 0.15) * (1 - life) * (0.5 + 0.5 * shape))
            ember:Show()
        elseif ember then
            ember:Hide()
        end
    end
end

-- Marching sparks (Stars, Dots) are equally far apart everywhere: the settings page's previews, the
-- cursor plate, game plates, bare names. The gap is the one the look's full count has round a
-- standard plate, so a ring takes as many as fit its own size: fewer round a name, more round a
-- bigger plate. Measured in the ring's own units, like the sparks, so its scale doesn't matter.
local SPARK_STANDARD_RING = 394 -- px round the preview's Blizzard plate (149 x 28), with SPARK_PAD
local SPARK_MAX = 160         -- sparks a ring may grow to
local SPARK_HYSTERESIS = 0.75 -- in colour sets: how far off the count must be before it changes

-- Shows count sparks spread evenly round the ring, the colours (self.colors) taking turns; hides
-- the rest. Makes more sparks if the ring has too few.
local function LaySparks(self, count)
    local colors = self.colors or {}
    local n = math.max(1, #colors)
    for i = #self.sparks + 1, count do
        local spark = ns.GlowTexture(self)
        spark:SetBlendMode("ADD")
        spark.phase = math.random() * 2 * math.pi
        local style = self.style
        if style and style.texture then
            spark:SetTexture(style.texture)
            local size = style.sizes[(i - 1) % #style.sizes + 1]
            spark:SetSize(size, size)
        end
        self.sparks[i] = spark
    end
    wipe(self.active)
    for i, spark in ipairs(self.sparks) do
        if i <= count and colors[1] then
            local color = colors[(i - 1) % n + 1]
            spark.offset = (i - 1) / count
            spark:SetVertexColor(color[1], color[2], color[3])
            spark:Show()
            self.active[#self.active + 1] = spark
        else
            spark:Hide()
        end
    end
end

local function MatchSpacing(self, width, height)
    local perimeter = 2 * (width + height)
    if perimeter <= 0 or not self.style then return end
    local current = #self.active
    local n = math.max(1, self.colors and #self.colors or 1)
    local exact = perimeter * (self.style.count or SPARK_COUNT) / SPARK_STANDARD_RING
    if current > 0 and math.abs(exact - current) < n * SPARK_HYSTERESIS then return end
    local want = math.min(SPARK_MAX, math.max(n, math.floor(exact + 0.5)))
    want = math.max(n, want - want % n)
    if want ~= current then LaySparks(self, want) end
end

-- Rider's track, light and trail, made on first use.
local function RiderParts(self)
    if self.rider then return self.rider end
    local rider = { trail = {}, track = {} }
    -- The track in three pieces: fading in at the left end, solid, fading out at the right.
    for i = 1, 3 do
        local piece = ns.GlowTexture(self, 0)
        piece:SetTexture("Interface\\Buttons\\WHITE8X8")
        piece:SetBlendMode("ADD")
        rider.track[i] = piece
    end
    for k = 1, RIDER_TRAIL + 1 do
        local part = ns.GlowTexture(self, k == 1 and 2 or 1)
        part:SetTexture(FIRE_TEXTURE)
        part:SetBlendMode("ADD")
        rider.trail[k] = part
    end
    rider.core = ns.GlowTexture(self, 3)
    rider.core:SetTexture(FIRE_TEXTURE)
    rider.core:SetBlendMode("ADD")
    self.rider = rider
    return rider
end

local function ShowRider(self, shown)
    if not shown and not self.rider then return end
    local rider = RiderParts(self)
    for _, piece in ipairs(rider.track) do piece:SetShown(shown) end
    rider.core:SetShown(shown)
    for _, part in ipairs(rider.trail) do part:SetShown(shown) end
end

-- The track takes the light's colour of the moment, fading out at both ends.
local function PaintTrack(rider, r, g, b)
    local left, middle, right = rider.track[1], rider.track[2], rider.track[3]
    middle:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    local clear = CreateColor(r, g, b, 0)
    local solid = CreateColor(r, g, b, RIDER_TRACK_ALPHA)
    -- No gradients in this client: the ends just stay solid.
    if not pcall(left.SetGradient, left, "HORIZONTAL", clear, solid) then
        left:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    end
    if not pcall(right.SetGradient, right, "HORIZONTAL", solid, clear) then
        right:SetVertexColor(r, g, b, RIDER_TRACK_ALPHA)
    end
end

-- Where the light is along the track (0 left, 1 right) at a point in its there-and-back (t),
-- slowing into each end.
local function RiderPosition(t)
    return (1 - math.cos(2 * math.pi * (t % 1))) / 2
end

-- The light's colour at a moment, counted in sweeps (one end to the other) since it started.
-- Each sweep has its colour, the colours taking turns; round each turn it blends smoothly from
-- one into the next over RIDER_BLEND of a sweep, centred on the turn, so it changes as it slows
-- and turns. Each copy in the trail takes the colour of its own moment, so the old colour trails
-- behind the new one.
local RIDER_BLEND = 0.5
local function RiderColor(colors, sweeps)
    local n = #colors
    local function At(i) return colors[i % n + 1] end
    if n == 1 then return colors[1][1], colors[1][2], colors[1][3] end
    local turn = math.floor(sweeps + 0.5) -- the nearest turn
    local d = sweeps - turn
    if math.abs(d) >= RIDER_BLEND / 2 then
        local c = At(math.floor(sweeps))
        return c[1], c[2], c[3]
    end
    local t = (d + RIDER_BLEND / 2) / RIDER_BLEND
    t = t * t * (3 - 2 * t) -- eased in and out
    local a, b = At(turn - 1), At(turn)
    return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

local function RiderUpdate(self, elapsed)
    -- Counted in sweeps, two to a there-and-back, so the colour knows which sweep it's in; the
    -- position only needs where in the there-and-back it is.
    self.riderSweeps = ((self.riderSweeps or self.lap * 2)
        + 2 * elapsed / (Period(self.style.key) * RIDER_SPEED)) % 1e6
    self.lap = (self.riderSweeps / 2) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    local colors = self.colors
    if not width or not height or not colors or not colors[1] then return end
    local rider = RiderParts(self)
    -- The frame covers the plate plus pad all round; the track runs along the plate's top, a
    -- little above it (further round your target, clear of its selection border).
    local pad = self.pad or SPARK_PAD
    local left, run = pad, math.max(0, width - 2 * pad)
    local y = height - pad + RIDER_GAP + (pad - SPARK_PAD) + RIDER_HEIGHT / 2
    local fade = math.max(1, run * RIDER_TRACK_FADE)
    local solid = math.max(1, run - 2 * fade)
    local x = left
    for i, piece in ipairs(rider.track) do
        local length = i == 2 and solid or fade
        piece:ClearAllPoints()
        piece:SetPoint("LEFT", self, "BOTTOMLEFT", x, y)
        piece:SetSize(length, 1)
        x = x + length
    end
    for k, part in ipairs(rider.trail) do
        local back = (k - 1) * RIDER_TRAIL_STEP -- in there-and-backs
        local x = left + run * RiderPosition(self.lap - back)
        local fade = (1 - (k - 1) / (RIDER_TRAIL + 1)) ^ 1.5
        local r, g, b = RiderColor(colors, self.riderSweeps - 2 * back)
        part:SetVertexColor(r, g, b)
        part:SetSize(RIDER_WIDTH * (0.5 + 0.5 * fade), RIDER_HEIGHT * (0.6 + 0.4 * fade))
        part:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        part:SetAlpha(fade)
        if k == 1 then
            PaintTrack(rider, r, g, b)
            -- The centre: the colour, most of the way to white.
            rider.core:SetVertexColor(0.6 + 0.4 * r, 0.6 + 0.4 * g, 0.6 + 0.4 * b)
            rider.core:SetSize(RIDER_WIDTH * RIDER_CORE, RIDER_HEIGHT * RIDER_CORE)
            rider.core:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        end
    end
end

-- One Sparkles star: a four-pointed star in its colour with a near-white glint at its heart, like
-- a magic wand's sparkle.
local function NewTwinkle(self)
    local star = ns.GlowTexture(self, 1)
    star:SetTexture(SPARKLES_TEXTURE)
    star:SetBlendMode("ADD")
    local glint = ns.GlowTexture(self, 2)
    glint:SetTexture(SPARKLES_TEXTURE)
    glint:SetBlendMode("ADD")
    star:Hide()
    glint:Hide()
    return { star = star, glint = glint }
end

-- Starts a star afresh: a new place round the ring (and a little in or out), size, turn,
-- lifetime and colour. age: how far into its life it starts (so the first ones don't all start
-- together).
local function SpawnTwinkle(self, twinkle, width, height, age)
    local x, y = PlaceOnEdge(width, height, math.random())
    twinkle.x = x + (math.random() * 2 - 1) * SPARKLES_JITTER
    twinkle.y = y + (math.random() * 2 - 1) * SPARKLES_JITTER
    twinkle.size = SPARKLES_SIZE_MIN + math.random() * (SPARKLES_SIZE_MAX - SPARKLES_SIZE_MIN)
    twinkle.turn = math.random() * math.pi / 2        -- a four-pointed star repeats every quarter turn
    twinkle.spin = (math.random() < 0.5 and -1 or 1) * (0.6 + math.random() * 0.6) -- radians over its life
    local life = Period(self.style.key) * SPARKLES_LIFE
    twinkle.life = life * (1 + (math.random() * 2 - 1) * SPARKLES_LIFE_SPREAD)
    twinkle.age = (age or 0) * twinkle.life
    local color = NextColor(self)
    twinkle.star:SetVertexColor(color[1], color[2], color[3])
    twinkle.glint:SetVertexColor(0.75 + 0.25 * color[1], 0.75 + 0.25 * color[2], 0.75 + 0.25 * color[3])
end

local function ShowSparkles(self, shown)
    for _, twinkle in ipairs(self.twinkles or {}) do
        if not shown then
            twinkle.star:Hide()
            twinkle.glint:Hide()
            twinkle.age = nil -- respawned when shown again
        end
    end
end

local function SparklesUpdate(self, elapsed)
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height or not self.colors or not self.colors[1] then return end
    self.twinkles = self.twinkles or {}
    -- Intensity: how many at once.
    local count = math.floor(2 * (width + height) / SPARKLES_SPACING * IntensityScale(self.style.key) + 0.5)
    count = math.max(SPARKLES_MIN, math.min(SPARKLES_MAX, count))
    for i = 1, math.max(count, #self.twinkles) do
        local twinkle = self.twinkles[i]
        if i <= count then
            if not twinkle then
                twinkle = NewTwinkle(self)
                self.twinkles[i] = twinkle
            end
            if not twinkle.age then
                SpawnTwinkle(self, twinkle, width, height, math.random())
            else
                twinkle.age = twinkle.age + elapsed
                if twinkle.age >= twinkle.life then SpawnTwinkle(self, twinkle, width, height) end
            end
            -- Pops in quickly, then shrinks and fades away more slowly, turning a little.
            local t = twinkle.age / twinkle.life
            local grow = t < 0.25 and (t / 0.25) or (1 - (t - 0.25) / 0.75)
            grow = grow * grow * (3 - 2 * grow) -- eased
            local size = twinkle.size * (0.2 + 0.8 * grow)
            local rotation = twinkle.turn + twinkle.spin * t
            twinkle.star:SetSize(size, size)
            twinkle.star:SetPoint("CENTER", self, "BOTTOMLEFT", twinkle.x, twinkle.y)
            if twinkle.star.SetRotation then twinkle.star:SetRotation(rotation) end
            twinkle.star:SetAlpha(grow)
            twinkle.star:Show()
            twinkle.glint:SetSize(size * 0.45, size * 0.45)
            twinkle.glint:SetPoint("CENTER", self, "BOTTOMLEFT", twinkle.x, twinkle.y)
            if twinkle.glint.SetRotation then -- crossed with the star: an eight-pointed glint
                twinkle.glint:SetRotation(rotation + math.pi / 4)
            end
            twinkle.glint:SetAlpha(grow * grow)
            twinkle.glint:Show()
        elseif twinkle then
            twinkle.star:Hide()
            twinkle.glint:Hide()
            twinkle.age = nil
        end
    end
end

local function SparkleUpdate(self, elapsed)
    self.clock = self.clock + elapsed
    -- The Intensity slider, read each frame so moving it shows at once; alphaScale: the settings
    -- page's previews dim while NOH is off.
    self:SetAlpha(Intensity(self.style and self.style.key) * (self.alphaScale or 1))
    if self.style.fire then return FireUpdate(self, elapsed) end
    if self.style.flames then return FlamesUpdate(self, elapsed) end
    if self.style.rider then return RiderUpdate(self, elapsed) end
    if self.style.sparkles then return SparklesUpdate(self, elapsed) end
    if self.style.ping then
        -- Each wave grows from the edge outwards and fades, then starts again at the edge.
        self.lap = (self.lap + elapsed / (Period(self.style.key) * PING_SPEED * PING_CYCLE)) % 1
        -- Intensity: the line's thickness.
        local scale = IntensityScale(self.style.key)
        local line = (PING_LINE + 2 * PING_FEATHER) * scale
        local reach = PING_DISTANCE * PingDistanceScale(self.style.key)
        -- Thin lines (under PING_RINGS_BELOW px) aren't moved at all: fixed rings, one screen
        -- pixel apart, light up as each wave passes over them (see StartRings).
        local rings = line < PING_RINGS_BELOW and StartRings(self, reach)
        if not rings then HideRings(self) end
        for _, wave in ipairs(self.activeWaves) do
            -- Again if the width changed.
            if wave.line ~= line then LayoutWave(wave, line) end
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
            -- Intensity: thinner lines travel less far, so they sit closer together (always
            -- PING_WAVES of them; none come or go).
            local grow = progress * reach
            -- A quick fade in as it starts growing, then a slow fade out.
            local alpha = math.min(1, progress / PING_FADE_IN) * (1 - progress) ^ 1.5
            if rings then
                wave:SetAlpha(0)
                LightRings(self, grow, line, alpha, wave.color)
            else
                wave:ClearAllPoints()
                wave:SetPoint("TOPLEFT", self, "TOPLEFT", -grow, grow)
                wave:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", grow, -grow)
                wave:SetAlpha(alpha)
            end
        end
        if rings then FinishRings(self) end
        return
    end
    -- Moved on by the speed of the moment, so changing the speed doesn't make the ring jump.
    self.lap = (self.lap + elapsed / Period(self.style.key)) % 1
    local ok, width, height = pcall(self.GetSize, self)
    width, height = ok and PlainNumber(width), ok and PlainNumber(height)
    if not width or not height then return end
    MatchSpacing(self, width, height)
    for _, spark in ipairs(self.active) do
        local x, y = PlaceOnEdge(width, height, spark.offset + self.lap)
        spark:SetPoint("CENTER", self, "BOTTOMLEFT", x, y)
        if self.style.steady then
            spark:SetAlpha(SPARK_ALPHA)
        else
            spark:SetAlpha(SPARK_ALPHA * (0.55 + 0.45 * math.sin(self.clock * 5 + spark.phase)))
        end
    end
end

-- Gives every spark the look's texture and sizes, if the look has changed.
local function ApplyStyle(self)
    local key = self.fixedStyle or (ns.db and ns.db.sparkleStyle) or ns.DEFAULT_SPARKLE_STYLE
    local style = STYLE_BY_KEY[key] or STYLE_BY_KEY[ns.DEFAULT_SPARKLE_STYLE]
    if self.style == style then return end
    self.style = style
    if style.ping or style.fire or style.flames or style.rider or style.sparkles then return end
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
local PING_SIDES = {
    -- side, the two corners it runs between, the gradient's direction, and whether the
    -- gradient's first colour (bottom or left) is on the outside.
    { "TOP", "TOPLEFT", "TOPRIGHT", "VERTICAL", false },
    { "BOTTOM", "BOTTOMLEFT", "BOTTOMRIGHT", "VERTICAL", true },
    { "LEFT", "TOPLEFT", "BOTTOMLEFT", "HORIZONTAL", true },
    { "RIGHT", "TOPRIGHT", "BOTTOMRIGHT", "HORIZONTAL", false },
}

-- The size of one screen pixel in frame's units, or nil if it can't be read.
function PixelSize(frame)
    local okScreen, _, physicalHeight = pcall(GetPhysicalScreenSize)
    local okScale, scale = pcall(frame.GetEffectiveScale, frame)
    physicalHeight, scale = okScreen and PlainNumber(physicalHeight), okScale and PlainNumber(scale)
    if not physicalHeight or physicalHeight <= 0 or not scale or scale <= 0 then return nil end
    return 768 / (physicalHeight * scale)
end

-- Thin lines as fixed rings. A line under PING_RINGS_BELOW px can't move smoothly: the game draws
-- a pixel only if a shape covers its centre, so a thin moving line either flickers or, snapped,
-- steps a pixel at a time (very visible at slow speeds). Instead, rings one screen pixel thick
-- and one apart sit round the plate, snapped to the pixel grid, and never move; each frame every
-- wave lights the rings it covers by how much of each it covers (its brightness shared between
-- two rings as it crosses from one to the next). Brightness changes smoothly, so the waves glide.

-- Ring k: one pixel (p) thick, its outer edge k - 1 pixels outside the glow's frame.
local function PlaceRing(self, ring, k, p)
    local d = (k - 1) * p -- ring 1 is the frame's own edge, like a wave that hasn't grown yet
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", self, "TOPLEFT", -d, d)
    ring:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", d, -d)
    local top, bottom, left, right = unpack(ring.strips)
    top:ClearAllPoints()
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(p)
    bottom:ClearAllPoints()
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    bottom:SetHeight(p)
    left:ClearAllPoints()
    left:SetPoint("TOPLEFT", 0, -p)
    left:SetPoint("BOTTOMLEFT", 0, p)
    left:SetWidth(p)
    right:ClearAllPoints()
    right:SetPoint("TOPRIGHT", 0, -p)
    right:SetPoint("BOTTOMRIGHT", 0, p)
    right:SetWidth(p)
end

local function NewRing(self)
    local ring = CreateFrame("Frame", nil, self)
    ring.strips = {}
    for i = 1, 4 do
        local strip = ns.GlowTexture(ring)
        strip:SetTexture("Interface\\Buttons\\WHITE8X8")
        if strip.SetSnapToPixelGrid then
            strip:SetSnapToPixelGrid(true)
            strip:SetTexelSnappingBias(0)
        end
        ring.strips[i] = strip
    end
    ring:Hide()
    return ring
end

-- Readies the rings for a wave reach px long, all dark; returns false (draw moving lines
-- instead) if the screen's pixel size can't be read.
function StartRings(self, reach)
    local p = PixelSize(self)
    if not p then return false end
    self.rings = self.rings or {}
    self.ringLight, self.ringBest, self.ringTint = self.ringLight or {}, self.ringBest or {}, self.ringTint or {}
    -- Enough to cover the furthest a wave gets, plus one for a line part over the last.
    local count = math.ceil(reach / p) + 2
    local moved = self.ringPixel ~= p
    self.ringPixel, self.ringCount = p, count
    for k = 1, count do
        local ring = self.rings[k]
        if not ring then
            ring = NewRing(self)
            self.rings[k] = ring
            PlaceRing(self, ring, k, p)
        elseif moved then
            PlaceRing(self, ring, k, p)
        end
        self.ringLight[k], self.ringBest[k] = 0, 0
    end
    return true
end

-- Lights the rings a wave covers: its line runs from grow - line to grow px outside the frame;
-- ring k covers (k - 2) * p to (k - 1) * p.
function LightRings(self, grow, line, alpha, color)
    if alpha <= 0 or not color then return end
    local p, count = self.ringPixel, self.ringCount
    local inner, outer = grow - line, grow
    local first = math.max(1, math.floor(inner / p) + 2)
    local last = math.min(count, math.ceil(outer / p) + 1)
    for k = first, last do
        local cover = (math.min(outer, (k - 1) * p) - math.max(inner, (k - 2) * p)) / p
        if cover > 0 then
            -- A little over half each when shared, as two half-lit pixels look dimmer than one.
            local light = math.min(1, cover) ^ PING_SPLIT_GAMMA * alpha
            self.ringLight[k] = self.ringLight[k] + light
            if light > self.ringBest[k] then self.ringBest[k], self.ringTint[k] = light, color end
        end
    end
end

-- Shows each ring at the brightness the waves gave it, in the colour of the brightest; hides the
-- dark ones and any past the count.
function FinishRings(self)
    for k, ring in ipairs(self.rings) do
        local light = k <= self.ringCount and math.min(1, self.ringLight[k]) or 0
        if light > 0.004 then
            local color = self.ringTint[k]
            if ring.color ~= color then
                ring.color = color
                for _, strip in ipairs(ring.strips) do strip:SetVertexColor(color[1], color[2], color[3], 1) end
            end
            ring:SetAlpha(light)
            ring:Show()
        else
            ring:Hide()
        end
    end
end

function HideRings(self)
    if not self.rings then return end
    for _, ring in ipairs(self.rings) do ring:Hide() end
end

-- Places a wave's strips for a line total px wide in all: a solid core with a soft fade either
-- side (PING_FEATHER).
function LayoutWave(wave, total)
    wave.line = total
    local feather = math.min(PING_FEATHER, total / 2)
    local widths = { feather, math.max(0, total - 2 * feather), feather }
    for _, strip in ipairs(wave.strips) do
        local offset = 0
        for k = 1, strip.part - 1 do offset = offset + widths[k] end
        local width = widths[strip.part]
        -- Each part is a ring of its own, offset in from the wave's edge on all four sides, so
        -- the sides meet squarely at the corners: the top and bottom run the ring's full width,
        -- and the left and right fit between them, neither poking out nor leaving a gap.
        local left = strip.cornerA:find("LEFT") and 1 or -1  -- inwards across
        local top = strip.cornerA:find("TOP") and -1 or 1    -- inwards down or up
        local endA, endB = 0, 0
        if not strip.across then endA, endB = -(offset + width), offset + width end
        local xA = left * offset
        local yA = strip.across and top * offset or endA
        local xB = strip.across and -offset or left * offset
        local yB = strip.across and top * offset or endB
        strip:ClearAllPoints()
        strip:SetPoint(strip.cornerA, wave, strip.cornerA, xA, yA)
        strip:SetPoint(strip.cornerB, wave, strip.cornerB, xB, yB)
        -- A core of no width (a line 2 px or thinner) is hidden: a zero size can draw oddly.
        strip:SetShown(width > 0.01)
        if strip.across then strip:SetHeight(math.max(0.01, width)) else strip:SetWidth(math.max(0.01, width)) end
    end
end

local function NewWave(self)
    local wave = CreateFrame("Frame", nil, self)
    wave.strips = {}
    for _, side in ipairs(PING_SIDES) do
        local sideName, cornerA, cornerB, orientation, outsideFirst = unpack(side)
        -- From the outside in: the outer fade, the line, the inner fade.
        for part, kind in ipairs({ "out", "line", "in" }) do
            local strip = ns.GlowTexture(wave)
            strip:SetTexture("Interface\\Buttons\\WHITE8X8")
            if strip.SetSnapToPixelGrid then
                strip:SetSnapToPixelGrid(false)
                strip:SetTexelSnappingBias(0)
            end
            strip.part, strip.cornerA, strip.cornerB = part, cornerA, cornerB
            strip.side = sideName
            strip.across = orientation == "VERTICAL" -- top and bottom run across the full width
            strip.orientation = orientation
            -- Which end of the gradient is clear: the outside one for the outer fade, the inside
            -- one for the inner fade; neither for the line.
            if kind == "out" then strip.clearFirst = outsideFirst
            elseif kind == "in" then strip.clearFirst = not outsideFirst end
            wave.strips[#wave.strips + 1] = strip
        end
    end
    LayoutWave(wave, PING_LINE + 2 * PING_FEATHER)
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
local function SparkleCover(self, region, colors, pad, bar)
    pad = pad or SPARK_PAD
    ApplyStyle(self)
    -- Flames hang under the health bar alone (bar), not the name, level, auras or cast bar.
    if self.style.flames then region, pad = bar or region, 0 end
    self.pad = pad
    self:ClearAllPoints()
    self:SetPoint("TOPLEFT", region, "TOPLEFT", -pad, pad)
    self:SetPoint("BOTTOMRIGHT", region, "BOTTOMRIGHT", pad, -pad)
    local n = math.max(1, #colors)
    local ping, fire, flames, rider = self.style.ping, self.style.fire, self.style.flames, self.style.rider
    local sparkCount = math.min(SPARK_COUNT, self.style.count or SPARK_COUNT)
    local count = ping and PING_WAVES or sparkCount - sparkCount % n
    -- A different set of colours from last time (a sparkle switched on or off): every wave is
    -- coloured again at once, rather than waiting for the old colours to fade out.
    local changed = not self.colors or #self.colors ~= #colors
    for i = 1, #colors do
        if changed then break end
        changed = self.colors[i] ~= colors[i]
    end
    if changed then self.colors, self.colorTurn = { unpack(colors) }, 0 end
    wipe(self.activeWaves)
    -- The ring keeps the count it has (SparkleUpdate sets it from its size), unless the colours changed and it no longer shares out evenly.
    if not ping and not fire and not flames and #self.active > 0
            and #self.active % n == 0 then
        count = #self.active
    end
    LaySparks(self, (ping or fire or flames or rider or self.style.sparkles) and 0 or count)
    ShowRider(self, rider and true or false)
    ShowSparkles(self, self.style.sparkles and true or false)
    if not ping then HideRings(self) end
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
    -- Fire: FIRE_BALLS fireballs, spaced evenly round the run, on FIRE_PLANES slants in turn, the
    -- colours shared out evenly among them in turn.
    wipe(self.activeBalls)
    local balls = fire and FIRE_BALLS or 0
    for i = 1, math.max(balls, #self.balls) do
        local ball = self.balls[i]
        if i <= balls then
            if not ball then
                ball = NewFireball(self)
                self.balls[i] = ball
            end
            ball.offset = (i - 1) / balls
            ball.tilt = FireTilt((i - 1) % FIRE_PLANES + 1, FIRE_PLANES)
            ShowFireball(ball, colors[(i - 1) % n + 1], true)
            self.activeBalls[#self.activeBalls + 1] = ball
        elseif ball then
            ShowFireball(ball, nil, false)
        end
    end
    if not flames then
        for _, ember in ipairs(self.embers) do ember:Hide() end -- FlamesUpdate shows the ones in use
    end
    self:Show()
end

-- ForeverUI's plate's health bar, by the names it might have (none confirmed); else the plate
-- itself, which is mostly its bar.
function ns.ForeverHealthBar(fuiPlate)
    for _, key in ipairs({ "health", "healthBar", "HealthBar", "bar", "Health" }) do
        local bar = rawget(fuiPlate, key)
        if type(bar) == "table" and bar.GetObjectType then return bar end
    end
    return fuiPlate
end

-- How far past the covered region a look draws at most, in px (with the usual pad): the ping's
-- waves at their furthest, or half the biggest spark. designed: at the look's default Intensity
-- (3, the look as designed) rather than its current one; the settings page sizes its previews by
-- that, so they keep one size and a glow turned up past it is clipped.
function ns.SparkleReach(styleKey, designed)
    local style = STYLE_BY_KEY[styleKey]
    if not style then return SPARK_PAD end
    local scale = designed and 1 or IntensityScale(style.key)
    local pingScale = designed and 1 or PingDistanceScale(style.key)
    if style.ping then return SPARK_PAD + PING_DISTANCE * pingScale end
    if style.fire then return SPARK_PAD + FIRE_SIZE * scale * (1 + FIRE_DEPTH) / 2 end
    if style.flames then
        return SPARK_PAD + FLAME_HEIGHT * FlameHeightScale(scale) + FLAME_SIZE / 2
    end
    if style.rider then return math.max(SPARK_PAD, RIDER_GAP + RIDER_HEIGHT) end
    if style.sparkles then return SPARK_PAD + SPARKLES_JITTER + SPARKLES_SIZE_MAX / 2 end
    local biggest = 0
    for _, size in ipairs(style.sizes or {}) do biggest = math.max(biggest, size) end
    return SPARK_PAD + biggest / 2
end

-- Isolating looks (isolate = true) keep the plate's cast bar and title clear of the glow: those
-- are pushed further away by how far the glow reaches past the plate. ns.IsolatePush gives that
-- distance for a look (the chosen one unless given; pad: the glow's gap from the plate, if not
-- the usual), 0 for a look that doesn't isolate.
function ns.IsolatePush(styleKey, pad)
    local style = STYLE_BY_KEY[styleKey or (ns.db and ns.db.sparkleStyle) or ns.DEFAULT_SPARKLE_STYLE]
    if not style or not style.isolate then return 0 end
    return ns.SparkleReach(style.key) + ((pad or SPARK_PAD) - SPARK_PAD)
end

-- Moves a ForeverUI plate's cast bar and title push px further below it (0: back where ForeverUI
-- puts them; it anchors them once, when it builds the plate). Not a Blizzard frame, so no taint.
local foreverPush = setmetatable({}, { __mode = "k" })
function ns.IsolateForeverPlate(plate, push)
    push = push or 0
    if not plate or (foreverPush[plate] or 0) == push then return end
    foreverPush[plate] = push
    local castBar, title = rawget(plate, "cast"), rawget(plate, "title")
    if castBar and castBar.SetPoint then
        castBar:ClearAllPoints()
        castBar:SetPoint("TOPLEFT", plate, "BOTTOMLEFT", 0, -4 - push)
    end
    if title and title.SetPoint then
        title:ClearAllPoints()
        title:SetPoint("TOP", plate, "BOTTOM", 0, -1 - push)
    end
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
    frame.balls, frame.activeBalls = {}, {}
    frame.embers = {}
    for i = 1, SPARK_COUNT do
        local spark = ns.GlowTexture(frame)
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
cursorSparkle:SetFrameLevel(holder:GetFrameLevel() + 100) -- over everything on the plate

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

-- Whether ForeverUI's nameplates are running (the settings page watches it for its previews).
function ns.ForeverUIPlatesOn() return ForeverUINameplates() ~= nil end

local fuiPlate

local function always() return true, "Nameplates on Hover" end

-- The scale the game draws a plate at when it isn't shrinking it: what every cursor plate uses, so
-- they're all one size. Never copy a live plate's scale: the game changes it from unit to unit and
-- moment to moment (down to nameplateMinScale with distance, far smaller for the minor units it
-- "simplifies", bigger for your target), and copying it made some hovered plates tiny.
local function ScaleSetting(cvar)
    local ok, value = pcall(GetCVar, cvar)
    value = ok and PlainNumber(tonumber(value))
    return value and value > 0 and value or 1
end
local function FullPlateScale() -- relative to UIParent
    return ScaleSetting("nameplateGlobalScale") * ScaleSetting("nameplateMaxScale")
end

-- ForeverUI's plates over heads sit on the game's plate frames and take on their scale, so the
-- cursor one sits on a frame at the game's full plate scale.
local fuiHolder = CreateFrame("Frame", nil, holder)
fuiHolder:SetPoint("BOTTOM")
fuiHolder:SetSize(1, 1)

-- Draws the hovered unit with ForeverUI's own code. Its "who gets a plate" rules are about the
-- plates over heads, so they are skipped for this one: you asked for it by hovering.
local function ShowForeverUI(unit)
    local module = ForeverUINameplates()
    if not module then return false end
    if not fuiPlate then
        local ok, plate = pcall(module.Build, fuiHolder)
        if not ok or not plate then return false end
        fuiPlate = plate
        plate:SetPoint("BOTTOM", fuiHolder, "BOTTOM")
    end
    fuiHolder:SetScale(FullPlateScale())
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
local castPush = 0 -- px the cast bar sits further down, clear of an isolating glow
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

-- Names only: just the name's text. The name's own box won't do: it's as wide as the missing health
-- bar, with the text centred in it. If the game won't measure the text, that box is used after all.
-- helper must be at the name's scale.
function ns.FitName(helper, name)
    local width, height = Measure(name, "GetStringWidth"), Measure(name, "GetStringHeight")
    if not (width and height and width > 0 and height > 0) then return name end
    local box = Measure(name, "GetWidth")
    if box and box > 0 then width = math.min(width, box) end -- a long name is cut off at its box
    helper:ClearAllPoints()
    helper:SetPoint("CENTER", name, "CENTER")
    helper:SetSize(width, height)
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

-- The size the game draws its own plates at, measured from real ones: the bar's width and height,
-- and the name's font size, all before scaling (the scale is FullPlateScale's). The game can size
-- friends, enemies, players and NPCs differently, so each kind keeps its own, in db.plateSizes, so
-- hovering matches even when no game plate is on screen.
local SIZE_CHECK = 1 -- seconds between looks at the plates on screen
local lastSizeCheck
-- A plate drawn smaller than this share of full size is simplified, or still growing as it
-- appears. Its sizes are rounded to too few pixels to go by, so it isn't measured.
local SMALLEST_MEASURED = 0.7

local function PlateKind(unit)
    return (ns.Bool(UnitIsFriend, "player", unit) == true and "friendly" or "other")
        .. (ns.Bool(UnitIsPlayer, unit) == true and "Player" or "NPC")
end

local function Positive(object, method)
    local ok, value = pcall(function() return object[method](object) end)
    value = ok and PlainNumber(value)
    return value and value > 0 and value or nil
end

-- One plate's size, or nil if it has no bar showing, is drawn tiny, or the game won't say. A plate
-- NOH has made invisible (Always On) still has its size.
local function MeasurePlate(plate)
    local frame = rawget(plate, "UnitFrame")
    if not frame or (frame.IsForbidden and frame:IsForbidden()) then return nil end
    local container = rawget(frame, "HealthBarsContainer")
    local bar = rawget(frame, "healthBar") or (container and rawget(container, "healthBar"))
    if not bar or ns.Bool(bar.IsShown, bar) ~= true then return nil end
    local scale = Positive(bar, "GetEffectiveScale")
    local size = { width = Positive(bar, "GetWidth"), height = Positive(bar, "GetHeight") }
    if not (scale and size.width and size.height) then return nil end
    if scale < SMALLEST_MEASURED * FullPlateScale() * UIParent:GetEffectiveScale() then return nil end
    local gameName = rawget(frame, "name")
    if gameName then
        local ok, _, fontSize = pcall(gameName.GetFont, gameName)
        fontSize = ok and PlainNumber(fontSize)
        local nameScale = Positive(gameName, "GetEffectiveScale")
        if fontSize and fontSize > 0 then
            size.font = fontSize * (Positive(gameName, "GetTextScale") or 1) * (nameScale or scale) / scale
        end
    end
    return size
end

-- Remembers the size of each kind of plate on screen: the widest of its kind. Called from
-- Core.lua's check of the plates.
local function NotePlateSizes()
    local now = GetTime()
    if not ns.db or (lastSizeCheck and now - lastSizeCheck < SIZE_CHECK) then return end
    lastSizeCheck = now
    local sizes = type(ns.db.plateSizes) == "table" and ns.db.plateSizes or {}
    ns.db.plateSizes = sizes
    sizes.base = nil -- the last plate's scale, kept until 2026-12-19
    local found = {}
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local frame = not (plate.IsForbidden and plate:IsForbidden()) and rawget(plate, "UnitFrame")
        local unit = frame and (rawget(plate, "namePlateUnitToken")
            or not (frame.IsForbidden and frame:IsForbidden()) and rawget(frame, "unit"))
        local size = unit and MeasurePlate(plate)
        if size then
            local kind = PlateKind(unit)
            if not found[kind] or size.width > found[kind].width then found[kind] = size end
        end
    end
    for kind, size in pairs(found) do sizes[kind] = size end
end

-- For Report a Problem: the scale cursor plates use, and each plate on screen's, as shares of the
-- normal interface scale.
function ns.PlateScaleLines()
    local lines = { ("full %.2f (nameplateGlobalScale %s, nameplateMaxScale %s, nameplateMinScale %s)"):format(
        FullPlateScale(), ScaleSetting("nameplateGlobalScale"), ScaleSetting("nameplateMaxScale"),
        ScaleSetting("nameplateMinScale")) }
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local frame = not (plate.IsForbidden and plate:IsForbidden()) and rawget(plate, "UnitFrame")
        local unit = frame and rawget(plate, "namePlateUnitToken")
        local scale = Positive(plate, "GetEffectiveScale")
        if unit and scale then
            lines[#lines + 1] = ("%s %.2f"):format(PlateKind(unit), scale / UIParent:GetEffectiveScale())
        end
    end
    return lines
end

-- The size for this unit's plate: its own game plate's if it has one (invisible or not), else the
-- last seen of its kind, else of the nearest kind; nil if none was ever seen.
local KIND_ORDER = {
    friendlyPlayer = { "friendlyPlayer", "friendlyNPC", "otherPlayer", "otherNPC" },
    friendlyNPC = { "friendlyNPC", "friendlyPlayer", "otherNPC", "otherPlayer" },
    otherPlayer = { "otherPlayer", "otherNPC", "friendlyPlayer", "friendlyNPC" },
    otherNPC = { "otherNPC", "otherPlayer", "friendlyNPC", "friendlyPlayer" },
}
local function PlateSize(unit)
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local size = ok and plate and not (plate.IsForbidden and plate:IsForbidden()) and MeasurePlate(plate)
    if size then return size end
    local sizes = ns.db and ns.db.plateSizes
    if type(sizes) ~= "table" then return nil end
    for _, kind in ipairs(KIND_ORDER[PlateKind(unit)]) do
        if type(sizes[kind]) == "table" then return sizes[kind] end
    end
end

-- Sizes the cursor plate to match; the recorded sizes if there's nothing to match.
local function FitToGame(unit)
    local size = PlateSize(unit) or {}
    local width, height = size.width or BAR_WIDTH, size.height or BAR_HEIGHT
    blizzard:SetScale(FullPlateScale())
    health:SetSize(width, height)
    healthBg:SetSize(width + BAR_BG_WIDTH - BAR_WIDTH - BG_SHRINK, height + BAR_BG_HEIGHT - BAR_HEIGHT - BG_SHRINK)
    cast:SetWidth(width)
    Font(name, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
    if size.font then
        local file, _, flags = name:GetFont()
        if file then pcall(name.SetFont, name, file, size.font, flags) end
    end
    return width, height
end

local function ShowBlizzard(unit)
    local barWidth, barHeight = FitToGame(unit)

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

    local width = barWidth + BAR_BG_WIDTH - BAR_WIDTH + LEVEL_WIDTH * 2 + 14
    name:SetWidth(width)
    local total = name:GetStringHeight()
    if not nameOnly then
        total = total + 6 + barHeight + (BAR_BG_HEIGHT - BAR_HEIGHT) / 2
        if cast:IsShown() then total = total + 7 + castPush + CAST_HEIGHT + 1 + cast.text:GetStringHeight() end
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
        local below = 2 + castPush -- clear of an isolating glow (castPush is its reach)
        local title = rawget(fuiPlate, "title")
        if title and title:IsShown() then below = math.max(below, title:GetStringHeight() * fuiHolder:GetScale() + 3 + castPush) end
        local castBar = rawget(fuiPlate, "cast")
        if castBar and castBar:IsShown() then below = math.max(below, castBar:GetHeight() * fuiHolder:GetScale() + 6 + castPush) end
        groupLabel:SetPoint("TOP", fuiPlate, "BOTTOM", 0, -below)
    else
        -- The plate is drawn at the game's plate scale; the label at normal size. Without a cast
        -- bar the glow wraps the bottom of the bar, so an isolating one pushes the label clear of
        -- it (castPush, its reach); a cast bar is pushed out of the glow already, and the label
        -- sits under that.
        local push = cast:IsShown() and 0 or castPush
        groupLabel:SetPoint("TOP", blizzard, "TOP", 0, -(blizzardHeight * blizzard:GetScale() + 2 + push))
        groupLabel:Show()
        return groupLabel:GetStringHeight() + 4 + push
    end
    groupLabel:Show()
    return groupLabel:GetStringHeight() + 4
end

---------------------------------------------------------------------------
-- Used by Core.lua
---------------------------------------------------------------------------

ns.Card = { NotePlateSizes = NotePlateSizes }

function ns.Card.ShowFor(unit)
    local labels = ns.GroupLabels(unit)
    -- An isolating glow pushes the cast bar (and ForeverUI's title) down out of its way.
    local colors = ns.SparkleColors(unit)
    castPush = colors and ns.IsolatePush() or 0
    cast:ClearAllPoints()
    cast:SetPoint("TOP", health, "BOTTOM", 0, -7 - castPush)
    if ShowForeverUI(unit) then
        blizzard:Hide()
        ns.IsolateForeverPlate(fuiPlate, castPush)
        -- ForeverUI hangs its cast bar under the plate; keep it, and the label, off the cursor.
        cursorGap = 48 + castPush + PlaceGroupLabel(labels, "ForeverUI")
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
    -- (just the name if names only); the cast bar too unless the glow pushed it out of the way.
    if colors then
        local region = ns.Card.style == "ForeverUI" and fuiPlate
            or (health:IsShown()
                and ns.FitBounds(cursorBounds, health, name, levelFrame, LEVEL_GAP,
                    castPush == 0 and CURSOR_EXTRAS or nil) or ns.FitName(cursorBounds, name))
        local bar = ns.Card.style == "ForeverUI" and ns.ForeverHealthBar(fuiPlate)
            or (health:IsShown() and health or region)
        cursorSparkle:Cover(region, colors, nil, bar)
    else
        cursorSparkle:Hide()
    end
    holder:Show()
end

function ns.Card.Hide()
    holder:Hide()
end

-- The same label under game plates (the game's or ForeverUI's): every plate
-- on screen of a ticked group's member, and the one you hover when it already has a plate, since
-- NOH then draws no plate of its own. Each is NOH's own frame anchored under the plate's parts: nothing of the
-- plate itself is changed. One per plate, from a pool.
local gameLabels, spareGameLabels = {}, {}

local function Visible(region)
    if type(region) ~= "table" or not region.IsVisible then return false end
    local ok, shown = pcall(region.IsVisible, region)
    return ok and shown == true
end

-- A region's bottom edge on screen (in physical pixels: its bottom times its scale), or nil if
-- it isn't plain.
local function ScreenBottom(region, scale)
    local ok, bottom = pcall(region.GetBottom, region)
    if not ok or not PlainNumber(bottom) then return nil end
    return bottom * scale
end

-- Something the game actually draws: a visible texture that isn't see-through, or a visible font
-- string with text in it (secret text counts, it still shows).
local function DrawnRegion(region)
    if not Visible(region) then return false end
    local okType, kind = pcall(region.GetObjectType, region)
    if not okType then return false end
    if kind == "FontString" then
        local ok, text = pcall(region.GetText, region)
        return ok and (IsSecret(text) or (text ~= nil and text ~= ""))
    end
    if kind == "Texture" then
        local ok, alpha = pcall(region.GetAlpha, region)
        return ok and (IsSecret(alpha) or (type(alpha) == "number" and alpha > 0.05))
    end
    return false
end

ns.DrawnRegion = DrawnRegion -- for HasShownPlate in Core.lua

-- The lowest drawn bottom edge under frame (its regions and those of its visible children, a few
-- levels down), in physical pixels; lowest so far passed in. Hidden children are skipped whole.
local function LowestDrawn(frame, depth, lowest)
    local okScale, scale = pcall(frame.GetEffectiveScale, frame)
    scale = okScale and PlainNumber(scale) or nil
    if scale then
        local okRegions, regions = pcall(function() return { frame:GetRegions() } end)
        for _, region in ipairs(okRegions and regions or {}) do
            if DrawnRegion(region) then
                local bottom = ScreenBottom(region, scale)
                if bottom and (not lowest or bottom < lowest) then lowest = bottom end
            end
        end
    end
    if depth > 0 then
        local okKids, kids = pcall(function() return { frame:GetChildren() } end)
        for _, child in ipairs(okKids and kids or {}) do
            if Visible(child) then lowest = LowestDrawn(child, depth - 1, lowest) end
        end
    end
    return lowest
end

-- How far below the health bar's bottom (in UIParent px, the label's units) the lowest drawn
-- part of a game plate reaches, 0 if nothing is lower; nil if it can't be measured.
local LOWEST_DEPTH = 4
local function LowestDrawnDrop(unitFrame, bar)
    local okScale, barScale = pcall(bar.GetEffectiveScale, bar)
    barScale = okScale and PlainNumber(barScale) or nil
    local barBottom = barScale and ScreenBottom(bar, barScale)
    if not barBottom then return nil end
    local lowest = LowestDrawn(unitFrame, LOWEST_DEPTH, nil)
    if not lowest or lowest >= barBottom then return 0 end
    return (barBottom - lowest) / UIParent:GetEffectiveScale()
end

-- Labels under the game's own (engine-drawn) plates: off since 2026-12-18, the user's decision,
-- because they still ran into the cast bar. true brings them back (measured by LowestDrawnDrop).
-- ForeverUI's plates, whose parts NOH knows, keep theirs.
local ENGINE_PLATE_LABELS = false

-- The lowest part of a game plate the label goes under, and the gap below it.
local function GameLabelAnchor(plate)
    local fui = rawget(plate, "foreverPlate")
    if Visible(fui) then
        local below, title, castBar = 2, rawget(fui, "title"), rawget(fui, "cast")
        if Visible(title) then
            local ok, h = pcall(title.GetStringHeight, title)
            if ok and PlainNumber(h) then below = math.max(below, h + 3) end
        end
        if Visible(castBar) then
            local ok, h = pcall(castBar.GetHeight, castBar)
            if ok and PlainNumber(h) then below = math.max(below, h + 6) end
        end
        return fui, below
    end
    -- The game's own plates: off (ENGINE_PLATE_LABELS). Their layout can't be fully read, so the
    -- label still ran into their cast bar.
    if not ENGINE_PLATE_LABELS then return nil end
    local unitFrame = rawget(plate, "UnitFrame")
    if not unitFrame or (unitFrame.IsForbidden and unitFrame:IsForbidden()) then return nil end
    local container = rawget(unitFrame, "HealthBarsContainer")
    local bar = rawget(unitFrame, "healthBar") or (container and rawget(container, "healthBar"))
    if Visible(bar) then
        -- Under the lowest thing the game draws on its plate (cast bar, spell name, anything
        -- else), whatever this client calls it: hung from the health bar, as far below it as that.
        local drop = LowestDrawnDrop(unitFrame, bar)
        if drop then return bar, drop + 3 end
    end
    -- Measuring failed: the cast bar by the names other clients use, else the health bar.
    local castBar = rawget(unitFrame, "castBar") or rawget(unitFrame, "CastBar")
    if Visible(castBar) then return castBar, 2 end
    if Visible(bar) then return bar, 3 end
    return nil
end

function ns.Card.HideGameLabel(plate)
    local frame = plate and gameLabels[plate]
    if not frame then return end
    gameLabels[plate] = nil
    frame:Hide()
    frame:ClearAllPoints()
    spareGameLabels[#spareGameLabels + 1] = frame
end

-- Shows text under the plate, push px further down to clear an isolating glow (ns.IsolatePush;
-- the glow wraps the game plate's cast bar, and ForeverUI's title and cast bar move down by the
-- same amount, so the whole gap grows by it). Returns whether it could (not without text, or
-- with nothing to hang it on).
function ns.Card.ShowGameLabel(plate, text, push)
    local anchor, below
    if text and plate and not (plate.IsForbidden and plate:IsForbidden()) then
        anchor, below = GameLabelAnchor(plate)
        if anchor then below = below + (push or 0) end
    end
    if not anchor then
        ns.Card.HideGameLabel(plate)
        return false
    end
    local frame = gameLabels[plate]
    if not frame then
        frame = table.remove(spareGameLabels)
        if not frame then
            frame = CreateFrame("Frame", nil, UIParent)
            frame:SetFrameStrata("BACKGROUND")
            frame:SetSize(1, 1)
            frame:EnableMouse(false)
            frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            frame.text:SetTextColor(0.55, 0.8, 1)
            frame.text:SetPoint("TOP")
        end
        gameLabels[plate] = frame
    end
    frame.text:SetText(text)
    frame:ClearAllPoints()
    if not pcall(frame.SetPoint, frame, "TOP", anchor, "BOTTOM", 0, -below) then
        ns.Card.HideGameLabel(plate)
        return false
    end
    frame:Show()
    return true
end

function ns.Card.IsShown()
    return holder:IsShown()
end

---------------------------------------------------------------------------
-- Sample plates for the settings page's Glow previews
---------------------------------------------------------------------------

-- A small plate for your own character in the look the hover plate uses right now: ForeverUI's
-- when its nameplates run, else the game's (the same art as the Blizzard look above). Returns an
-- object; sample:Refresh(grey) picks the look (in greyscale if grey) and returns what the glow
-- wraps, the health bar alone (for Flames), and the plate's width and height.
local SAMPLE_NAME_HEIGHT = 12 -- px, about the nameplate font's height

-- Greyscale for a sample plate (the Glow box while no group has its sparkle on): every texture
-- desaturated and every colour (vertex and text) turned into its brightness, through frame and
-- all its children. Turning it off gives each texture its own desaturation back, and its colour
-- too unless something (the plate's own painter) has repainted it since.
local greyed = setmetatable({}, { __mode = "k" }) -- region -> what it was, and the grey it was given
local function Brightness(r, g, b) return 0.299 * r + 0.587 * g + 0.114 * b end
local function IsGrey(r, g, b, y)
    return math.abs(r - y) < 0.01 and math.abs(g - y) < 0.01 and math.abs(b - y) < 0.01
end
local function GreyRegion(region, on)
    local isText = region.GetTextColor and region.SetTextColor
    local isTexture = not isText and region.SetDesaturated and region.GetVertexColor
    if not isText and not isTexture then return end
    local getColor = isText and region.GetTextColor or region.GetVertexColor
    local setColor = isText and region.SetTextColor or region.SetVertexColor
    local ok, r, g, b, a = pcall(getColor, region)
    if not ok or type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    local saved = greyed[region]
    if on then
        if not saved then
            saved = { r = r, g = g, b = b, a = a }
            if isTexture and region.IsDesaturated then saved.desaturated = region:IsDesaturated() end
            greyed[region] = saved
        elseif not IsGrey(r, g, b, saved.grey) then
            saved.r, saved.g, saved.b, saved.a = r, g, b, a -- repainted since: that colour is its own now
        end
        local y = Brightness(saved.r, saved.g, saved.b)
        saved.grey = y
        if isTexture then pcall(region.SetDesaturated, region, true) end
        pcall(setColor, region, y, y, y, a)
    elseif saved then
        greyed[region] = nil
        if isTexture then pcall(region.SetDesaturated, region, saved.desaturated and true or false) end
        if IsGrey(r, g, b, saved.grey) then pcall(setColor, region, saved.r, saved.g, saved.b, saved.a) end
    end
end
local function Greyscale(frame, on)
    if not frame then return end
    for _, region in ipairs({ frame:GetRegions() }) do GreyRegion(region, on) end
    for _, child in ipairs({ frame:GetChildren() }) do Greyscale(child, on) end
end

function ns.NewPreviewPlate(parent)
    local sample = {}

    -- The game's look: your name over a health bar, your level in its box to the right.
    local blizz = CreateFrame("Frame", nil, parent)
    blizz:SetSize(BAR_WIDTH + LEVEL_GAP + LEVEL_WIDTH, SAMPLE_NAME_HEIGHT + 6 + BAR_HEIGHT)
    blizz:SetPoint("CENTER")
    local bar = CreateFrame("StatusBar", nil, blizz)
    bar:SetSize(BAR_WIDTH, BAR_HEIGHT)
    bar:SetPoint("BOTTOMLEFT")
    if not pcall(bar.SetStatusBarTexture, bar, "UI-HUD-CoolDownManager-Bar") then
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    end
    local barArt = bar:GetStatusBarTexture()
    if barArt and barArt.SetAtlas then pcall(barArt.SetAtlas, barArt, "UI-HUD-CoolDownManager-Bar") end
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(1)
    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetSize(BAR_BG_WIDTH - BG_SHRINK, BAR_BG_HEIGHT - BG_SHRINK)
    barBg:SetPoint("CENTER")
    Art(barBg, "UI-HUD-CoolDownManager-Bar-BG", 0, 0, 0, 0.8)
    barBg:SetAlpha(BG_ALPHA)
    local sampleName = blizz:CreateFontString(nil, "OVERLAY")
    Font(sampleName, "SystemFont_NamePlate_Outlined", "GameFontNormalSmall")
    sampleName:SetPoint("BOTTOM", bar, "TOP", 0, 6)
    sampleName:SetWordWrap(false)
    local level = CreateFrame("Frame", nil, blizz)
    level:SetSize(LEVEL_WIDTH, LEVEL_HEIGHT)
    level:SetPoint("LEFT", bar, "RIGHT", LEVEL_GAP, 0)
    local levelArt = level:CreateTexture(nil, "BACKGROUND")
    levelArt:SetAllPoints()
    Art(levelArt, "UI-HUD-Nameplates-LevelIndicator", 0, 0, 0, 0.8)
    local sampleLevel = level:CreateFontString(nil, "OVERLAY")
    Font(sampleLevel, "SystemFont_NamePlateLevel", "GameFontNormalSmall")
    sampleLevel:SetPoint("CENTER")
    sampleLevel:SetTextColor(1, 0.82, 0)

    local fui -- ForeverUI's own plate, built on first use

    function sample:Refresh(grey)
        local module = ForeverUINameplates()
        if module then
            if not fui then
                local ok, plate = pcall(module.Build, parent)
                if ok and plate then
                    fui = plate
                    fui:ClearAllPoints()
                    fui:SetPoint("CENTER")
                end
            end
            if fui and type(module.PaintPreview) == "function" then
                -- ForeverUI's own preview painter (what its settings page uses): made-up numbers,
                -- no unit, its normal size. Feeding it a real unit instead went through its
                -- nameplate rules and scale.
                local okLevel, level = pcall(UnitLevel, "player")
                local ok = pcall(module.PaintPreview, fui, {
                    name = UnitName("player") or "Player",
                    level = okLevel and type(level) == "number" and tostring(level) or "",
                    percent = 100, colour = "friendlyColor", note = "friendly",
                })
                if ok then
                    fui:SetAlpha(1)
                    Greyscale(fui, grey)
                    fui:Show()
                    blizz:Hide()
                    local width, height = PlainNumber(fui:GetWidth()), PlainNumber(fui:GetHeight())
                    return fui, ns.ForeverHealthBar(fui), width or blizz:GetWidth(), height or blizz:GetHeight()
                end
                fui:Hide()
            elseif fui then
                fui:Hide()
            end
        end
        -- ForeverUI's nameplates switched off (or never on): its plate, if built, must go too.
        if fui and not module then fui:Hide() end
        -- The game's look, in your own colours: white name, the bar in your class colour if the
        -- game colours friendly players' bars by class, else its friendly-player blue.
        SetText(sampleName, UnitName("player") or "Player")
        sampleName:SetTextColor(1, 1, 1)
        local r, g, b = ClassColor("player")
        if r and CVarOn("nameplateShowFriendlyClassColor") then
            bar:SetStatusBarColor(r, g, b)
        else
            bar:SetStatusBarColor(unpack(FRIENDLY_PLAYER_COLOR))
        end
        local okLevel, value = pcall(UnitLevel, "player")
        SetText(sampleLevel, okLevel and value or "")
        Greyscale(blizz, grey)
        blizz:Show()
        return blizz, bar, blizz:GetWidth(), blizz:GetHeight()
    end

    return sample
end
