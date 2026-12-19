--[[  ]]local ADDON_NAME, ns = ...

-- A hand-built settings page (a "canvas" in the game's Settings panel), so the on/off switch
-- can sit on its own at the top with its state spelled out.

local WIDTH = 560          -- widest the boxes' contents get in the Options window
local POPOUT_WIDTH = 1200  -- and in the pop-out window, which they fill as it is resized
local MIN_WIDTH = 260      -- narrowest
local TWO_COLUMNS_MIN = 480 -- below this, columns stack into one
-- Spacing is kept tight so the whole page fits the Options window without scrolling.
local GAP = 2               -- between rows
local SCROLL_BOTTOM_SPACE = 32 -- px of empty page under the last box in the scrolling area
local BOX_PAD = 12
local BOX_PAD_X = 18        -- inside a box's left and right edges (50% more than BOX_PAD, the user's request)
-- A yellow warning triangle (the game's own is orange), on the settings page and the minimap button.
local WARNING_TEXTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\Warning"
local BUTTON_HEIGHT = 28    -- every red button, with a little room above and below its text (the user's request)
local POP_BUTTON_WIDTH = 90 -- Pop Out / Dock, and Fix Now to match
local PLAIN_PAD = 4         -- above and below the rows of a box with no border
local BOX_GAP = 10
local BOX_BG_INSET = 3      -- the box background stops this far inside the border's outer edge
local NOTICE_WIDTH = 300 -- px, the Fix Now box (the user's choice)
local PAGE_LEFT = 12         -- left edge of the title, the boxes and the modifier row
local COLUMN_GAP = 20
local STACKED_GAP = 18      -- between columns stacked one under the other
local LINE_HEIGHT = 1.2     -- all wrapping text: lines this many times the font's size apart

local panel, content, scroll
local page   -- everything on the settings page; sits in the Options window or in its own (pop-out)
local window -- the pop-out window, made on first use
local docked -- what the Options page shows while the settings are popped out
local fixed            -- the top of the page, which doesn't scroll
local header           -- the title, description and version at the top of the page
local boxes = {}       -- each box: a frame plus its rows, top to bottom
local refreshers = {}
local scrollRules      -- thin lines at the scrolling area's top and bottom, and the top one's shadow
local scrollBar        -- NOH's own scroll bar (the template's is kept, but invisible)
-- NOH's scroll bar: a channel with a thumb in it, no arrows, in the 30 px right of the scroll frame.
local BAR_WIDTH = 10            -- px, the channel and the thumb
local BAR_X = 10                -- px from the scroll frame's right edge to the channel
local BAR_THUMB_MIN = 24        -- px, the shortest the thumb gets
local BAR_THUMB_INSET = 2       -- px between the thumb and the channel's sides
local BAR_WHEEL_STEP = 40       -- px per mouse wheel notch over the bar, if the template's can't be used
local BAR_CHANNEL = { 0, 0, 0, 0.35 }          -- inside the channel
local BAR_THUMB = { 0.45, 0.45, 0.47, 1 }
local BAR_THUMB_LIT = { 0.53, 0.53, 0.55, 1 }    -- while hovered or dragged (was 0.7, too strong)
local SHADOW_ROWS = 6         -- px, the shadow under the top line
local SHADOW_ALPHA = 0.45     -- its darkness right under the line
local SHADOW_TAPER = 24       -- px over which its ends fade in, at the top
local SHADOW_TAPER_STEP = 10  -- and that much more on each row down, so it narrows

-- NOH's scroll bar. The template's own bar redraws its arrows and thumb whenever the scroll range
-- changes, and with the page re-laid out on load and on every resize that left parts of it
-- missing now and then; so it is kept (the scroll frame is left exactly as the template makes it)
-- but invisible and unclickable, and this one is drawn beside it. It reads only the scroll frame's
-- offset and range, and scrolls through the template's bar (so the two never disagree), or the
-- scroll frame if that bar is missing.
local function ScrollTo(offset)
    local range = tonumber(scroll:GetVerticalScrollRange()) or 0
    offset = math.max(0, math.min(range, offset))
    local gameBar = rawget(scroll, "ScrollBar")
    if gameBar and gameBar.SetValue then gameBar:SetValue(offset) else scroll:SetVerticalScroll(offset) end
end

-- Sizes and places the thumb: as tall as the share of the page in view, as far down as the page is
-- scrolled. Hidden while everything fits.
local function UpdateScrollBar()
    if not scrollBar then return end
    local range = tonumber(scroll:GetVerticalScrollRange()) or 0
    local view = scroll:GetHeight() or 0
    local track = (scrollBar:GetHeight() or 0) - 2 * BAR_THUMB_INSET
    if range <= 0.5 or view <= 0 or track <= 0 then
        scrollBar.thumb:Hide()
        scrollBar:SetAlpha(0)
        scrollBar:EnableMouse(false)
        return
    end
    scrollBar:SetAlpha(1)
    scrollBar:EnableMouse(true)
    local thumbHeight = math.min(track, math.max(BAR_THUMB_MIN, track * view / (view + range)))
    local offset = math.max(0, math.min(range, tonumber(scroll:GetVerticalScroll()) or 0))
    local thumb = scrollBar.thumb
    thumb:SetHeight(thumbHeight)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOP", scrollBar, "TOP", 0, -(BAR_THUMB_INSET + (track - thumbHeight) * offset / range))
    thumb:Show()
end

local function CreateScrollBar()
    -- The template's bar: invisible and unclickable, as before the Glow box made the page scroll.
    local gameBar = rawget(scroll, "ScrollBar")
    if gameBar then
        gameBar:SetAlpha(0)
        gameBar:EnableMouse(false)
        for _, key in ipairs({ "ScrollUpButton", "ScrollDownButton" }) do
            local button = rawget(gameBar, key)
            if button then button:EnableMouse(false) end
        end
    end

    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", BAR_X, 0)
    bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", BAR_X, 0)
    bar:SetWidth(BAR_WIDTH)
    bar:SetFrameLevel(scroll:GetFrameLevel() + 10)
    scrollBar = bar
    -- The channel: a see-through dark strip.
    local channel = bar:CreateTexture(nil, "BACKGROUND")
    channel:SetAllPoints()
    channel:SetColorTexture(BAR_CHANNEL[1], BAR_CHANNEL[2], BAR_CHANNEL[3], BAR_CHANNEL[4])

    local thumb = CreateFrame("Frame", nil, bar)
    thumb:SetWidth(BAR_WIDTH - 2 * BAR_THUMB_INSET) -- sits inside the outline, with a gap
    thumb:SetFrameLevel(bar:GetFrameLevel() + 1)
    thumb:EnableMouse(true)
    local thumbFill = thumb:CreateTexture(nil, "ARTWORK")
    thumbFill:SetAllPoints()
    bar.thumb = thumb

    local hovered, dragging = false, false
    local function ColourThumb()
        local colour = (hovered or dragging) and BAR_THUMB_LIT or BAR_THUMB
        thumbFill:SetColorTexture(colour[1], colour[2], colour[3], colour[4])
    end
    ColourThumb()
    local function CursorY()
        local _, y = GetCursorPosition()
        return y / bar:GetEffectiveScale()
    end

    -- Dragging the thumb: the page moves as far, in its own terms, as the thumb does in the track.
    local startY, startOffset
    thumb:SetScript("OnEnter", function() hovered = true ColourThumb() end)
    thumb:SetScript("OnLeave", function() hovered = false ColourThumb() end)
    thumb:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        dragging, startY = true, CursorY()
        startOffset = tonumber(scroll:GetVerticalScroll()) or 0
        ColourThumb()
    end)
    thumb:SetScript("OnMouseUp", function()
        dragging = false
        ColourThumb()
    end)
    thumb:SetScript("OnUpdate", function()
        if not dragging then return end
        if not IsMouseButtonDown("LeftButton") then
            dragging = false
            ColourThumb()
            return
        end
        local range = tonumber(scroll:GetVerticalScrollRange()) or 0
        local travel = bar:GetHeight() - 2 * BAR_THUMB_INSET - thumb:GetHeight()
        if range <= 0 or travel <= 0 then return end
        ScrollTo(startOffset + (startY - CursorY()) * range / travel)
    end)

    -- Clicking the channel above or below the thumb moves a page's height that way.
    bar:EnableMouse(true)
    bar:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        local offset = tonumber(scroll:GetVerticalScroll()) or 0
        local view = scroll:GetHeight() or 0
        local thumbTop = thumb:GetTop()
        if thumbTop and CursorY() > thumbTop then
            ScrollTo(offset - view)
        else
            ScrollTo(offset + view)
        end
    end)
    -- The mouse wheel over the bar scrolls as it does over the page.
    bar:EnableMouseWheel(true)
    bar:SetScript("OnMouseWheel", function(_, delta)
        local wheel = scroll:GetScript("OnMouseWheel")
        if wheel then
            wheel(scroll, delta)
        else
            ScrollTo((tonumber(scroll:GetVerticalScroll()) or 0) - delta * BAR_WHEEL_STEP)
        end
    end)
    bar:SetScript("OnSizeChanged", UpdateScrollBar)
    bar:SetScript("OnShow", UpdateScrollBar)
    UpdateScrollBar()
end

-- Shows the top line while there's more above to scroll back to, and the bottom one while there's
-- more below. NOH's scroll bar follows along.
local function UpdateScrollRules()
    UpdateScrollBar()
    if not scrollRules then return end
    local offset = tonumber(scroll:GetVerticalScroll()) or 0
    local range = tonumber(scroll:GetVerticalScrollRange()) or 0
    scrollRules.top:SetShown(offset > 0.5)
    scrollRules.shadow:SetShown(offset > 0.5)
    scrollRules.bottom:SetShown(range - offset > 0.5)
end

-- Names shown in the game's Key Bindings screen (Bindings.xml).
BINDING_HEADER_NAMEPLATEONHOVER = "Nameplates on Hover"
BINDING_NAME_NAMEPLATEONHOVER_TOGGLE = "Turn on / off"

local function RefreshPage()
    if not page or not page:IsVisible() then return end
    for _, refresh in ipairs(refreshers) do
        refresh()
    end
    -- Fit the page to the space it has: as wide as WIDTH allows (POPOUT_WIDTH in the pop-out
    -- window, so it fills the window as it is resized), and narrow enough that the two-column
    -- parts drop to one column instead of being squeezed.
    local widest = ns.db and ns.db.popout and POPOUT_WIDTH or WIDTH
    local available = scroll:GetWidth()
    if not available or available <= 0 then available = PAGE_LEFT + widest + BOX_PAD * 2 + 4 end
    local width = math.max(MIN_WIDTH, math.min(widest, available - PAGE_LEFT - 4 - BOX_PAD * 2))
    local twoColumns = width >= TWO_COLUMNS_MIN

    -- Stacks rows down a frame from the given offsets at the given width; returns the height.
    local function Stack(rows, parent, x, top, rowWidth)
        local inner = top
        for _, row in ipairs(rows) do
            row:SetWidth(rowWidth)
            if row.OnWidth then row.OnWidth(rowWidth) end
            if row.columns then
                local first, second = row.columns[1], row.columns[2]
                if twoColumns then
                    -- Side by side, the row as tall as the taller column.
                    local columnWidth = (rowWidth - COLUMN_GAP) / 2
                    first.frame:ClearAllPoints()
                    first.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    second.frame:ClearAllPoints()
                    second.frame:SetPoint("TOPLEFT", row, "TOPLEFT", columnWidth + COLUMN_GAP, 0)
                    first.frame:SetWidth(columnWidth)
                    second.frame:SetWidth(columnWidth)
                    row:SetHeight(math.max(Stack(first.rows, first.frame, 0, 0, columnWidth),
                        Stack(second.rows, second.frame, 0, 0, columnWidth)))
                else
                    -- One column: the second under the first.
                    local firstHeight = Stack(first.rows, first.frame, 0, 0, rowWidth)
                    local secondHeight = Stack(second.rows, second.frame, 0, 0, rowWidth)
                    first.frame:ClearAllPoints()
                    first.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
                    second.frame:ClearAllPoints()
                    second.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(firstHeight + STACKED_GAP))
                    first.frame:SetWidth(rowWidth)
                    second.frame:SetWidth(rowWidth)
                    row:SetHeight(firstHeight + STACKED_GAP + secondHeight)
                end
            end
            if row:IsShown() then
                row:ClearAllPoints()
                row:SetPoint("TOPLEFT", parent, "TOPLEFT", x, inner)
                inner = inner - row:GetHeight() - GAP
            end
        end
        return -(inner - top) - GAP
    end

    -- The fixed top: title and description, then its boxes. The scrolling area: the rest.
    local boxWidth = width + BOX_PAD * 2
    -- The title and description (with its ForeverUI note) stop short of the Pop Out / Dock button
    -- at the top right, wrapping if they need to, so the button stays clear.
    local popRoom = header.popButton and (header.popButton:GetWidth() + 12) or 0
    local textWidth = boxWidth - header.indent - 8 - popRoom
    local title = header.on.text
    title:SetWidth(textWidth)
    header.on:SetSize(header.indent + math.min(title:GetStringWidth(), textWidth), title:GetStringHeight())
    header.description:SetWidth(textWidth)
    local yFixed = -(8 + header.on:GetHeight() + 8 + header.description:GetStringHeight() + 4)
    if header.conflict:IsShown() then
        header.conflict:ClearAllPoints()
        -- Centered over the boxes; narrower only if they are.
        local noticeWidth = math.min(boxWidth, NOTICE_WIDTH)
        header.conflict:SetPoint("TOPLEFT", fixed, "TOPLEFT", PAGE_LEFT + (boxWidth - noticeWidth) / 2, yFixed - 6)
        yFixed = yFixed - 6 - header.conflict.Fit(noticeWidth) - 4
    end
    local yScroll = -4
    -- Places a box at the given spot and width; returns its height.
    local function PlaceBox(box, x, y, frameWidth)
        box.frame:ClearAllPoints()
        box.frame:SetPoint("TOPLEFT", box.container, "TOPLEFT", x, y)
        box.frame:SetWidth(frameWidth)
        local padY = box.plain and PLAIN_PAD or BOX_PAD
        local padX = box.padX or (box.plain and 0 or BOX_PAD_X)
        -- As much room under the rows as to their left (the user's request).
        local padBottom = box.plain and PLAIN_PAD or BOX_PAD_X
        local height = Stack(box.rows, box.frame, padX, -padY, frameWidth - padX * 2)
            + padY + padBottom
        box.frame:SetHeight(height)
        return height
    end
    for _, box in ipairs(boxes) do
        -- The right box of a pair is placed along with its left.
        if not box.pairedWith then
            local inFixed = box.container == fixed
            local y = (inFixed and yFixed or yScroll) + (box.tuck or 0)
            local left, full = PAGE_LEFT, boxWidth
            local height
            if box.partner and twoColumns then
                -- Side by side, both as tall as the taller.
                local half = (full - BOX_GAP) / 2
                height = math.max(PlaceBox(box, left, y, half),
                    PlaceBox(box.partner, left + half + BOX_GAP, y, half))
                box.frame:SetHeight(height)
                box.partner.frame:SetHeight(height)
            elseif box.partner then
                -- One under the other.
                y = y - PlaceBox(box, left, y, full) - BOX_GAP
                height = PlaceBox(box.partner, left, y, full)
            else
                height = PlaceBox(box, left, y, full)
            end
            y = y - height - BOX_GAP
            if inFixed then yFixed = y else yScroll = y end
        end
    end
    fixed:SetHeight(-yFixed - BOX_GAP + 4)
    -- The Pop Out / Dock button, top right, in line with the boxes' right edge.
    if header.popButton then
        header.popButton:ClearAllPoints()
        header.popButton:SetPoint("TOPRIGHT", fixed, "TOPLEFT", PAGE_LEFT + boxWidth, -8)
        header.popButton:SetText(ns.db.popout and "Dock" or "Pop Out")
    end
    -- SCROLL_BOTTOM_SPACE of empty page under the last box, so scrolled to the bottom it has room
    -- to breathe.
    content:SetSize(PAGE_LEFT + boxWidth + 4, -yScroll + SCROLL_BOTTOM_SPACE)
    if scrollRules then
        scrollRules.top:SetWidth(boxWidth)
        scrollRules.bottom:SetWidth(boxWidth)
    end
    UpdateScrollRules()
end
ns.RefreshOptions = RefreshPage

---------------------------------------------------------------------------
-- Boxes
---------------------------------------------------------------------------

-- The boxes copy the border of the Options window's own category list (on the left), with a
-- fully opaque background. That list's look isn't published anywhere add-ons can name it, so
-- it is copied from the live frame the first time the page opens; a plain border is the
-- fallback if the list can't be found.
local function CategoryList()
    local settingsPanel = rawget(_G, "SettingsPanel")
    return settingsPanel and rawget(settingsPanel, "CategoryList") or nil
end

local function CopyBorder(frame)
    local list = CategoryList()
    if not list then return false end
    local copied = false

    -- A nine-slice border (the usual way Blizzard draws framed panels).
    local nine = rawget(list, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local ours = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        ours:SetAllPoints()
        if pcall(NineSliceUtil.ApplyLayoutByName, ours, layoutType) then
            copied = true
        else
            ours:Hide()
        end
    end

    -- Textures drawn straight on the list and anchored only to it (its background and edges).
    for _, region in ipairs({ list:GetRegions() }) do
        local points = region:IsObjectType("Texture") and region:GetNumPoints() or 0
        local anchoredToList = points > 0
        for i = 1, points do
            local _, relativeTo = region:GetPoint(i)
            if relativeTo ~= list then anchoredToList = false end
        end
        local atlas = anchoredToList and region.GetAtlas and region:GetAtlas()
        local file = anchoredToList and not atlas and region:GetTexture()
        if atlas or file then
            local copy = frame:CreateTexture(nil, region:GetDrawLayer())
            if atlas then copy:SetAtlas(atlas) else copy:SetTexture(file) end
            copy:SetTexCoord(region:GetTexCoord())
            for i = 1, points do
                local point, _, relativePoint, x, yOffset = region:GetPoint(i)
                copy:SetPoint(point, frame, relativePoint, x, yOffset)
            end
            local r, g, b = region:GetVertexColor()
            copy:SetVertexColor(r, g, b, 1) -- opaque, whatever the original's alpha
            copied = true
        end
    end
    return copied
end

local function StyleBox(frame)
    if frame.styled then return end
    frame.styled = true
    -- The opaque background, under whatever border is copied on top. Inset so it stays inside
    -- the border: the border art has empty space around its outer edge.
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", BOX_BG_INSET, -BOX_BG_INSET)
    bg:SetPoint("BOTTOMRIGHT", -BOX_BG_INSET, BOX_BG_INSET)
    bg:SetColorTexture(0.06, 0.06, 0.07, 1)
    local ok, copied = pcall(CopyBorder, frame)
    if not ok or not copied then
        -- Fallback: a plain thin border.
        local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
        edge:SetAllPoints()
        edge:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12 })
        edge:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    end
end

local currentBox

-- plain: same spacing as a box, but no background or border, and no padding at the sides.
-- Afterwards, padX on the box sets its side padding and tuck moves it up by that much.
-- container: where the box goes, the scrolling area unless given (the fixed top).
local function StartBox(plain, container)
    container = container or content
    local frame = CreateFrame("Frame", nil, container)
    frame:SetWidth(WIDTH + BOX_PAD * 2)
    currentBox = { frame = frame, rows = {}, plain = plain, container = container }
    boxes[#boxes + 1] = currentBox
end

-- Like StartBox, but this box sits to the right of the one before it: side by side when there
-- is room, one under the other when there isn't (RefreshPage decides).
local function StartPartnerBox()
    local left = currentBox
    StartBox()
    left.partner = currentBox
    currentBox.pairedWith = left
end

-- While set, new rows go into this column instead of straight into the box.
local currentColumn

local function AddRow(height)
    local target = currentColumn or currentBox
    local row = CreateFrame("Frame", nil, target.frame)
    row:SetSize(target.width or WIDTH, height)
    target.rows[#target.rows + 1] = row
    return row
end

-- Two columns in the current box: side by side when there is room, one under the other when
-- there isn't (RefreshPage decides). Call the returned function with 1 or 2 to send the rows
-- that follow into that column, and with nil to go back to full width.
local function AddColumns()
    local row = AddRow(10)
    local width = (WIDTH - COLUMN_GAP) / 2
    row.columns = {}
    for i = 1, 2 do
        local frame = CreateFrame("Frame", nil, row)
        frame:SetSize(width, 10)
        row.columns[i] = { frame = frame, rows = {}, width = width }
    end
    return function(i) currentColumn = i and row.columns[i] or nil end
end

-- The settings are locked in combat. ns.inCombat is kept by the watcher at the end of CreateOptions:
-- the game says combat is starting just before InCombatLockdown turns true.
local function Locked()
    return ns.inCombat or InCombatLockdown()
end

-- Everything under the description is greyed out and unclickable while the add-on is off, or in combat.
local function PageEnabled()
    return ns.db.enabled and not Locked()
end

-- The Glow box is greyed out and unclickable too while no group is ticked with its sparkle on: its
-- previews then show one grey sparkle on greyscale sample plates.
local function GlowEnabled()
    return PageEnabled() and ns.PreviewSparkleColors() ~= nil
end

-- Returns a function that greys the text out (false) or gives it back its own colour (true).
local function Greyable(fs)
    local r, g, b = fs:GetTextColor()
    return function(enabled)
        if enabled then fs:SetTextColor(r, g, b) else fs:SetTextColor(0.5, 0.5, 0.5) end
    end
end

-- NOH's own tooltip: a plain frame with the game tooltip's border and background, a white title
-- and blue body text. It's built by hand rather than from the game's tooltip, because that one
-- lays out its own lines and size and so ignored the width and the gap under the title. It
-- stays put just above the control it's for, starting a little to the left of it. Every tooltip has the same width.
local BODY_FONT = "GameTooltipText" -- the body text's font object
local BODY_GAP = 4                  -- between the title and the body (the game's 2, plus 2)
local TOOLTIP_PAD = 10              -- inside the border, as in the game's tooltip
local TOOLTIP_GAP = 4               -- between the tooltip and the control under it
local TOOLTIP_REACH = 8             -- how far it starts to the left of the control's left edge
local BLUE = { 0, 0x77 / 255, 1 }   -- #0077FF
local BLUE_CODE = "|cff0077ff"
-- The old Modifier Keys tooltip (removed 2026-12-18): what every NOH tooltip's width is measured by.
local MEASURE_TITLE = "Modifier Keys"
local MEASURE_TEXT = "Hold the selected keys to see nameplates on hover. With none selected, "
    .. "hovering is enough."
local ownTooltip
local standardWidth

-- The width the game's own tooltip gives that text, plus 4 px, then 20% wider.
-- Measured once, with a hidden game tooltip.
local function StandardWidth()
    if standardWidth then return standardWidth end
    local measure = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate")
    measure:SetOwner(UIParent, "ANCHOR_NONE")
    measure:SetText(MEASURE_TITLE)
    measure:AddLine(MEASURE_TEXT, 1, 1, 1, true)
    measure:Show()
    local width = measure:GetWidth()
    measure:Hide()
    standardWidth = (((width and width > 50) and width or 260) + 4) * 1.2
    return standardWidth
end

-- The border and background, copied from the game's tooltip so it looks the same (including
-- any restyling by another add-on) but with a fully opaque background; the classic tooltip
-- look if that can't be copied.
local function StyleTooltip(frame)
    local nine = rawget(GameTooltip, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local ours = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        ours:SetAllPoints()
        ours:SetFrameLevel(frame:GetFrameLevel())
        if pcall(NineSliceUtil.ApplyLayoutByName, ours, layoutType) then
            local center = rawget(nine, "Center")
            if center and ours.SetCenterColor then
                local r, g, b = center:GetVertexColor()
                ours:SetCenterColor(r, g, b, 1) -- fully opaque
            end
            return
        end
        ours:Hide()
    end
    local edge = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    edge:SetAllPoints()
    edge:SetFrameLevel(frame:GetFrameLevel())
    edge:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })
    edge:SetBackdropColor(0.09, 0.09, 0.19, 1) -- fully opaque
end

local function ShowTooltip(owner, title, text)
    if not ownTooltip then
        ownTooltip = CreateFrame("Frame", nil, UIParent)
        ownTooltip:SetFrameStrata("TOOLTIP")
        ownTooltip:SetClampedToScreen(true)
        StyleTooltip(ownTooltip)
        -- The text sits on its own layer above the border and background.
        local textLayer = CreateFrame("Frame", nil, ownTooltip)
        textLayer:SetAllPoints()
        textLayer:SetFrameLevel(ownTooltip:GetFrameLevel() + 5)
        local head = textLayer:CreateFontString(nil, "OVERLAY", "GameTooltipHeaderText")
        head:SetPoint("TOPLEFT", TOOLTIP_PAD, -TOOLTIP_PAD)
        head:SetJustifyH("LEFT")
        head:SetTextColor(1, 1, 1)
        local body = textLayer:CreateFontString(nil, "OVERLAY", BODY_FONT)
        body:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -BODY_GAP)
        body:SetJustifyH("LEFT")
        body:SetWordWrap(true)
        body:SetTextColor(BLUE[1], BLUE[2], BLUE[3])
        -- 2 points smaller than the game's tooltip text (the user's request).
        local file, size, flags = body:GetFont()
        if file and size then
            size = size - 2
            body:SetFont(file, size, flags)
        end
        body:SetSpacing((size or 12) * (LINE_HEIGHT - 1))
        ownTooltip.head, ownTooltip.body = head, body
    end
    local head, body = ownTooltip.head, ownTooltip.body
    local width = StandardWidth()
    head:SetWidth(width - TOOLTIP_PAD * 2)
    body:SetWidth(width - TOOLTIP_PAD * 2)
    head:SetText(title)
    body:SetText(text)
    ownTooltip:SetSize(width, TOOLTIP_PAD + head:GetStringHeight() + BODY_GAP
        + body:GetStringHeight() + TOOLTIP_PAD)

    ownTooltip:ClearAllPoints()
    -- Under the control instead if there's no room for it above.
    local top = (owner:GetTop() or 0) * owner:GetEffectiveScale()
    local needed = (ownTooltip:GetHeight() + TOOLTIP_GAP) * ownTooltip:GetEffectiveScale()
    if top + needed <= UIParent:GetTop() * UIParent:GetEffectiveScale() then
        ownTooltip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", -TOOLTIP_REACH, TOOLTIP_GAP)
    else
        ownTooltip:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", -TOOLTIP_REACH, -TOOLTIP_GAP)
    end
    ownTooltip:Show()
end

local function HideTooltip()
    if ownTooltip then ownTooltip:Hide() end
end

local function Text(parent, font, r, g, b)
    local fs = parent:CreateFontString(nil, "ARTWORK", font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    local _, size = fs:GetFont()
    fs:SetSpacing((size or 12) * (LINE_HEIGHT - 1))
    if r then fs:SetTextColor(r, g, b) end
    return fs
end

-- The game's standard red button, with its text centered in it from top to bottom: the template is made
-- for a lower button, and can leave the text off center in a taller one.
local function RedButton(parent)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetHeight(BUTTON_HEIGHT)
    button:SetText(" ") -- so its text exists
    local text = button:GetFontString()
    if text then
        text:ClearAllPoints()
        text:SetPoint("CENTER", button, "CENTER", 0, 0)
        text:SetJustifyV("MIDDLE")
    end
    return button
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

-- A checkbox with its label, and an optional line of smaller text under it.
-- available: optional function; while it returns false the checkbox is greyed out and
-- unclickable, but still shows its own tick.
local function AddCheckbox(label, note, get, set, font, tooltip, available)
    local row = AddRow(28)
    local box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    box:SetSize(26, 26)
    box:SetPoint("TOPLEFT")
    if box.Text then box.Text:SetText("") end

    -- Wraps when the row is narrow (a column), and the row grows to fit.
    local text = Text(row, font or "GameFontHighlight")
    text:SetPoint("LEFT", box, "RIGHT", 4, 0)
    text:SetWidth(row:GetWidth() - 32)
    text:SetText(label)

    local small = Text(row, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
    small:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 30, 0)
    small:SetWidth(row:GetWidth() - 40)

    local function ShowNote()
        local message = type(note) == "function" and note() or note
        small:SetText(message or "")
        local top = math.max(28, text:GetStringHeight() + 10)
        row:SetHeight(message and message ~= "" and (top + small:GetStringHeight() + 2) or top)
    end

    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        ns.Refresh()
        RefreshPage()
    end)

    local SetTextEnabled = Greyable(text)
    refreshers[#refreshers + 1] = function()
        local enabled = PageEnabled() and (not available or available())
        box:SetChecked(get())
        box:SetEnabled(enabled)
        SetTextEnabled(enabled)
        ShowNote()
    end
    box:SetMotionScriptsWhileDisabled(true) -- the tooltip still shows while greyed out
    ShowNote()
    -- Only the checkbox and the label's text count as the toggle, not the empty space after it.
    local emptyRight = 0
    row.OnWidth = function(width)
        text:SetWidth(width - 32 - (row.reserved or 0)) -- reserved: for a button at the right edge
        small:SetWidth(width - 40)
        ShowNote()
        emptyRight = math.max(0, width - 30 - text:GetStringWidth())
        row:SetHitRectInsets(0, emptyRight, 0, 0)
    end

    -- The checkbox and its label act as one toggle: clicking the label clicks the box, hovering
    -- either lights the box, and the optional tooltip shows for both.
    local function Enter()
        if box:IsEnabled() then box:LockHighlight() end
        if tooltip then ShowTooltip(row, label, tooltip) end
    end
    -- Moving between the label and the checkbox stays inside the toggle: no flicker.
    local function Leave()
        if row:IsMouseOver(0, 0, 0, -emptyRight) then return end
        box:UnlockHighlight()
        if tooltip then HideTooltip() end
    end
    row:EnableMouse(true)
    row:SetScript("OnEnter", Enter)
    row:SetScript("OnLeave", Leave)
    row:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and box:IsEnabled() then box:Click() end
    end)
    box:SetScript("OnEnter", Enter)
    box:SetScript("OnLeave", Leave)

    row.box = box
    row.text = text
    return row
end

-- enabled: what decides whether it is greyed out, if not PageEnabled.
local function AddHeader(label, description, enabled)
    enabled = enabled or PageEnabled
    local row = AddRow(24)
    local text = Text(row, "GameFontNormal")
    -- 1 point bigger than the game's normal font.
    local fontFile, fontSize, fontFlags = text:GetFont()
    if fontFile and fontSize then text:SetFont(fontFile, fontSize + 1, fontFlags) end
    text:SetPoint("BOTTOMLEFT", 0, 4)
    text:SetText(label)
    local SetTextEnabled = Greyable(text)
    refreshers[#refreshers + 1] = function() SetTextEnabled(enabled()) end

    -- A short description under the title: smaller, and soft grey, not bright white.
    -- description: text, or a function returning it (updated whenever the page refreshes).
    if description then
        local noteRow = AddRow(14)
        local note = Text(noteRow, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
        note:SetPoint("TOPLEFT", 0, 0)
        local function Describe()
            note:SetText(type(description) == "function" and description() or description)
        end
        Describe()
        noteRow.OnWidth = function(width)
            note:SetWidth(width)
            noteRow:SetHeight(note:GetStringHeight() + 8) -- 8 px of space below it
        end
        local SetNoteEnabled = Greyable(note)
        refreshers[#refreshers + 1] = function()
            Describe()
            SetNoteEnabled(enabled())
        end
    end
    row.text = text
    return row
end

-- A small checkbox and label that sit in a line with others; clicking either toggles it.
-- radio: a round button (one of a set) instead of a checkbox. font: the label's, if not the usual.
local function InlineToggle(parent, label, get, set, radio, font)
    local toggle = CreateFrame("Frame", nil, parent)
    local box = CreateFrame("CheckButton", nil, toggle,
        radio and "UIRadioButtonTemplate" or "UICheckButtonTemplate")
    local size = radio and 16 or 26
    box:SetSize(size, size)
    box:SetPoint("LEFT", radio and 5 or 0, 0)
    if box.Text then box.Text:SetText("") end
    if box.text then box.text:SetText("") end
    local text = Text(toggle, font or "GameFontHighlight")
    text:SetPoint("LEFT", box, "RIGHT", radio and 7 or 2, 0)
    text:SetText(label)
    toggle:SetSize(28 + text:GetStringWidth() + 2, 26)

    box:SetScript("OnClick", function(self)
        set(self:GetChecked() and true or false)
        ns.Refresh()
        RefreshPage()
    end)
    local function Leave()
        if not toggle:IsMouseOver() then box:UnlockHighlight() end
    end
    toggle:EnableMouse(true)
    toggle:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" and box:IsEnabled() then box:Click() end
    end)
    local function Enter()
        if box:IsEnabled() then box:LockHighlight() end
    end
    toggle:SetScript("OnEnter", Enter)
    toggle:SetScript("OnLeave", Leave)
    box:SetScript("OnEnter", Enter)
    box:SetScript("OnLeave", Leave)

    -- Greyed out and unclickable when disabled.
    function toggle.SetToggleEnabled(enabled)
        box:SetEnabled(enabled)
        if not enabled then box:UnlockHighlight() end
        if enabled then text:SetTextColor(1, 1, 1) else text:SetTextColor(0.5, 0.5, 0.5) end
    end

    refreshers[#refreshers + 1] = function() box:SetChecked(get()) end
    toggle.box = box
    toggle.text = text
    return toggle
end

-- "Require:" (was "Modifier Keys:"; gold, like a section title) followed by Shift, Control and Alt on one
-- line. All ticked keys must be held together. Returns the row and how wide the keys are.
local function AddModifierToggles()
    local db = ns.db
    local row = AddRow(28)
    local text = Text(row, "GameFontNormal")
    text:SetPoint("LEFT", row, "TOPLEFT", 0, -14) -- centred in the first line, if the row grows
    text:SetWordWrap(false)
    text:SetText("Require:")
    local SetTextEnabled = Greyable(text)

    -- The keys follow the label on the same line.
    local previous = text
    local toggles = {}
    local keysWidth = text:GetStringWidth()
    for _, info in ipairs(ns.MODIFIERS) do
        local toggle = InlineToggle(row, info.label,
            function() return db.modifiers[info.key] end,
            function(on) db.modifiers[info.key] = on end)
        local gap = previous == text and 12 or 18
        toggle:SetPoint("LEFT", previous, "RIGHT", gap, 0)
        keysWidth = keysWidth + gap + toggle:GetWidth()
        previous = toggle
        toggles[#toggles + 1] = toggle
    end

    refreshers[#refreshers + 1] = function()
        SetTextEnabled(PageEnabled())
        for _, toggle in ipairs(toggles) do toggle.SetToggleEnabled(PageEnabled()) end
    end
    return row, keysWidth
end

-- A group's sparkle switch: a little cluster of stars (like the sparkles emoji, which the game's
-- fonts can't draw) at the far right of the group's row, greyed out and unclickable while the
-- group is unticked. In the
-- group's sparkle colour while on. While off they look pressed into the page: very dark, shading
-- lighter towards the bottom of each star (lit from below, inside the star only), so they can't be
-- mistaken for a pale colour like the party blue.
local STAR_ATLAS = "PetJournal-FavoritesIcon"
local STAR_OFF = { top = 0.03, bottom = 0.22 }       -- grey levels, shaded top to bottom
local STAR_DISABLED = { top = 0.02, bottom = 0.1 }   -- the whole page greyed out
local STAR_OFF_HOVER = 0.1                           -- added to both while the mouse is over it
local STARS = {
    -- size, x, y from the cluster's bottom left
    { 18, 0, 0 },
    { 11, 13, 11 },
    { 9, 15, 0 },
}

local function Star(parent, size, x, y, layer)
    local star = parent:CreateTexture(nil, layer or "ARTWORK")
    star:SetSize(size, size)
    star:SetPoint("BOTTOMLEFT", x, y)
    if not (star.SetAtlas and pcall(star.SetAtlas, star, STAR_ATLAS)) or not star:GetAtlas() then
        star:SetTexture("Interface\\Common\\ReputationStar")
        star:SetTexCoord(0, 0.5, 0, 0.5)
    end
    star:SetDesaturated(true) -- coloured by SetVertexColor
    return star
end

-- How the glow switches' tooltips name each group, after "member of".
local GLOW_GROUP_NAMES = { friends = "Friends", guild = "your guild", party = "your party" }

local function AddSparkleToggle(row, info)
    local db = ns.db
    local button = CreateFrame("Button", nil, row)
    button:SetSize(24, 22)
    button:SetPoint("RIGHT", row, "TOPRIGHT", -2, -13) -- level with the checkbox
    button:SetMotionScriptsWhileDisabled(true)
    local stars = {}
    for _, s in ipairs(STARS) do stars[#stars + 1] = Star(button, s[1], s[2], s[3]) end

    local function Paint()
        local ticked = db.relationships[info.key] and true or false
        local on = ticked and db.sparkles[info.key] and PageEnabled()
        local usable = ticked and PageEnabled()
        local hovered = usable and button:IsMouseOver()
        if on then
            local bright = hovered and 1.15 or 1
            local color = ns.GlowColor(info)
            local r, g, b = color[1] * bright, color[2] * bright, color[3] * bright
            for _, star in ipairs(stars) do
                star:SetVertexColor(math.min(1, r), math.min(1, g), math.min(1, b))
            end
        else
            local shade = usable and STAR_OFF or STAR_DISABLED
            local lift = hovered and STAR_OFF_HOVER or 0
            local bottom, top = shade.bottom + lift, shade.top + lift
            for _, star in ipairs(stars) do
                if not pcall(star.SetGradient, star, "VERTICAL", CreateColor(bottom, bottom, bottom, 1),
                        CreateColor(top, top, top, 1)) then
                    local middle = (bottom + top) / 2 -- no gradients on this client: flat dark
                    star:SetVertexColor(middle, middle, middle)
                end
            end
        end
    end
    local function Explain() -- no tooltip while disabled (the user's request)
        if not button:IsEnabled() then return end
        ShowTooltip(button, "Focus Glow", (db.sparkles[info.key] and "Apply a highlight to each member of "
            or "Don't highlight members of ") .. (GLOW_GROUP_NAMES[info.key] or info.label) .. ".")
    end
    button:SetScript("OnClick", function()
        ns.SetSparkle(info.key, not db.sparkles[info.key])
        ns.Refresh()
        RefreshPage()
        Explain() -- it says what's chosen now
    end)
    button:SetScript("OnEnter", function()
        Paint()
        Explain()
    end)
    button:SetScript("OnLeave", function()
        Paint()
        HideTooltip()
    end)
    refreshers[#refreshers + 1] = function()
        -- Unticked groups keep their switch, greyed out and unclickable (it was hidden until the
        -- user asked for it disabled instead).
        button:SetEnabled(PageEnabled() and db.relationships[info.key] and true or false)
        if not button:IsEnabled() and button:IsMouseOver() then HideTooltip() end
        Paint()
    end
    Paint()
end

-- A unit type's combat icon, at the far right of its row: two crossed swords while NOH works in combat
-- for that type, with a red NO symbol over them while it doesn't. Dimmed and unclickable while the type is
-- unticked, still showing its own setting.
local COMBAT_ICON = 26 -- px
local NO_TEXTURE = "Interface\\AddOns\\NameplatesOnHover\\Media\\No" -- a plain circle and diagonal, white, with smooth edges
-- The brightest red in the game's standard button (UI-Panel-Button-Up): 165, 8, 8.
local NO_RED = { 165 / 255, 8 / 255, 8 / 255 }
local function AddCombatToggle(row, info)
    local db = ns.db
    row.reserved = COMBAT_ICON + 8
    local button = CreateFrame("Button", nil, row)
    button:SetSize(COMBAT_ICON + 2, COMBAT_ICON + 2)
    button:SetPoint("RIGHT", row, "TOPRIGHT", -2, -13) -- level with the checkbox
    button:SetMotionScriptsWhileDisabled(true)
    local swords = button:CreateTexture(nil, "ARTWORK")
    swords:SetSize(COMBAT_ICON, COMBAT_ICON)
    swords:SetPoint("CENTER", 1.2, 0.8) -- turned, the art is off centre: a pommel stuck out of the NO circle
    swords:SetTexture("Interface\\CharacterFrame\\UI-StateIcon") -- the game's own in-combat icon
    swords:SetTexCoord(0.5, 1, 0, 0.49)
    swords:SetRotation(math.rad(-22)) -- clockwise (the user's choice)
    local no = button:CreateTexture(nil, "OVERLAY")
    no:SetAllPoints()
    no:SetTexture(NO_TEXTURE)
    if no.SetSnapToPixelGrid then -- drawn where it falls, so the edges stay smooth
        no:SetSnapToPixelGrid(false)
        no:SetTexelSnappingBias(0)
    end

    local function Paint()
        local on = db.combat[info.key]
        local usable = button:IsEnabled()
        local hovered = usable and button:IsMouseOver()
        no:SetShown(not on)
        if usable then no:SetVertexColor(NO_RED[1], NO_RED[2], NO_RED[3]) else no:SetVertexColor(0.5, 0.5, 0.5) end
        swords:SetDesaturated(not on or not usable)
        button:SetAlpha(usable and 1 or 0.35)
        swords:SetAlpha((hovered or not usable) and 1 or 0.85) -- only the swords, so the red stays true
    end
    local function Explain() -- no tooltip while disabled (the user's request)
        if not button:IsEnabled() then return end
        ShowTooltip(button, "Combat", (db.combat[info.key] and "Use" or "Don't use") .. " NOH for "
            .. info.label .. " in combat.")
    end
    button:SetScript("OnClick", function()
        ns.SetCombat(info.key, not db.combat[info.key])
        RefreshPage()
        Explain() -- it says what's chosen now
    end)
    button:SetScript("OnEnter", function()
        Paint()
        Explain()
    end)
    button:SetScript("OnLeave", function()
        Paint()
        HideTooltip()
    end)
    refreshers[#refreshers + 1] = function()
        button:SetEnabled(PageEnabled() and db.categories[info.key] and true or false)
        if not button:IsEnabled() and button:IsMouseOver() then HideTooltip() end
        Paint()
    end
    Paint()
end

-- At the top of the page, under the description, a box with a dark red outline: why it's there, in
-- white beside a warning icon, and the Fix Now button under that, at the right. Shown only while a
-- game nameplate setting that's off keeps Group Focus from working
-- (ns.Conflicts); RefreshPage places it and makes room for it.
local NOTICE_GAP = 8 -- px between the button and the text
local NOTICE_ICON = 20    -- px, in a column of its own to the left of the text
local NOTICE_ICON_GAP = 8 -- px between the two
local function AddConflictNotice()
    local notice = CreateFrame("Frame", nil, fixed, "BackdropTemplate")
    notice:Hide()
    notice:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = BOX_BG_INSET, right = BOX_BG_INSET, top = BOX_BG_INSET, bottom = BOX_BG_INSET },
    })
    notice:SetBackdropColor(0.102, 0.053, 0.06, 1) -- the other boxes' near-black with a little red
    notice:SetBackdropBorderColor(0.75, 0.04, 0.04, 1) -- the border art is gray, so it comes out darker
    local button = RedButton(notice)
    button:SetText("Fix Now")
    button:SetSize(POP_BUTTON_WIDTH, BUTTON_HEIGHT)
    button:SetPoint("BOTTOMRIGHT", -BOX_PAD, BOX_PAD)
    local why = Text(notice, "GameFontHighlightSmall", 1, 1, 1)
    why:SetPoint("TOPLEFT", BOX_PAD + NOTICE_ICON + NOTICE_ICON_GAP, -BOX_PAD)
    local icon = notice:CreateTexture(nil, "ARTWORK")
    icon:SetSize(NOTICE_ICON, NOTICE_ICON)
    icon:SetPoint("TOPLEFT", BOX_PAD, -BOX_PAD)
    icon:SetTexture(WARNING_TEXTURE)
    button:SetScript("OnClick", function()
        ns.FixConflicts()
        RefreshPage()
    end)
    refreshers[#refreshers + 1] = function()
        local names = ns.Conflicts()
        notice:SetShown(#names > 0)
        button:SetEnabled(not Locked())
        if #names == 0 then return end
        why:SetText("Group Focus can't work while the game's " .. table.concat(names, " and ")
            .. (#names > 1 and " settings are off." or " setting is off."))
    end
    -- Fits it to the width; returns its height.
    function notice.Fit(width)
        why:SetWidth(width - BOX_PAD * 2 - NOTICE_ICON - NOTICE_ICON_GAP)
        local height = BOX_PAD * 2 + button:GetHeight() + NOTICE_GAP + math.max(NOTICE_ICON, why:GetStringHeight())
        notice:SetSize(width, height)
        return height
    end
    return notice
end

-- The Always On checkbox (checkRow, its row) while those settings keep it from working: its label is
-- red, and its tooltip says why.
local function AddConflictWarning(checkRow)
    local function Explain()
        local names = ns.Conflicts(true)
        if #names == 0 then return end
        ShowTooltip(checkRow, "Group Focus Can't Work",
            "Turned off in the game's options: " .. table.concat(names, ", ") .. ". Click Fix Now at the top of "
            .. "the page to turn " .. (#names > 1 and "them" or "it") .. " on.")
    end
    -- After the checkbox's own tooltip, replacing it.
    for _, frame in ipairs({ checkRow, checkRow.box }) do frame:HookScript("OnEnter", Explain) end
    local had = false
    refreshers[#refreshers + 1] = function()
        local conflict = #ns.Conflicts(true) > 0
        -- Began or ended under the mouse (a click on the checkbox): the tooltip follows.
        if conflict ~= had and (checkRow.box:IsMouseOver() or checkRow.text:IsMouseOver()) then
            checkRow:GetScript("OnEnter")(checkRow)
            Explain() -- GetScript may leave out the hook above
        end
        had = conflict
        -- The game's warning red. The checkbox's own refresher, run just before, sets the usual colour.
        if conflict then checkRow.text:SetTextColor(1, 0.125, 0.125) end
    end
end

-- Each Glow preview card's own sliders, under its sample: its look's Speed and Intensity, from 1
-- to 5, each a small gold label, a slider and the chosen number. Every look keeps its own (see
-- ns.GetGlowSetting in Card.lua); moving one changes that look at once.
local GLOW_SLIDERS = {
    { label = "Speed", kind = "speed" },
    { label = "Intensity", kind = "intensity" },
}
local CARD_SLIDER_ROW = 22   -- px, one slider's line
local CARD_SLIDER_PAD = 4    -- px round the sliders inside the card (halved from 8, the user's request)
local CARD_EDGE_PAD = 4      -- px of extra room at the card's top and bottom edges (the user's request)
local CARD_SLIDERS_HEIGHT = CARD_SLIDER_PAD * 2 + CARD_SLIDER_ROW * #GLOW_SLIDERS + CARD_EDGE_PAD
local CARD_INSET = 12         -- px in from the card's left and right edges for its name and sliders
local CARD_LABEL_WIDTH = 52  -- px for the labels, so the sliders line up

-- Adds the sliders to card, for the look styleKey, at its bottom. Returns a function to fit them
-- to the card's width.
local function AddCardSliders(card, styleKey)
    local fits = {}
    for i, info in ipairs(GLOW_SLIDERS) do
        local y = -(CARD_SLIDER_PAD + (i - 1) * CARD_SLIDER_ROW + CARD_SLIDER_ROW / 2)
        local label = Text(card, "GameFontNormalSmall")
        label:SetWordWrap(false)
        label:SetText(info.label)
        label:SetPoint("LEFT", card, "BOTTOMLEFT", CARD_INSET, CARD_SLIDERS_HEIGHT + y)
        local SetLabelEnabled = Greyable(label)

        local slider = CreateFrame("Slider", nil, card, "BackdropTemplate")
        slider:SetOrientation("HORIZONTAL")
        slider:SetHeight(15)
        slider:SetPoint("LEFT", card, "BOTTOMLEFT", CARD_INSET + CARD_LABEL_WIDTH,
            CARD_SLIDERS_HEIGHT + y)
        slider:SetMinMaxValues(1, 5)
        slider:SetValueStep(1)
        slider:SetObeyStepOnDrag(true)
        slider:SetHitRectInsets(0, 0, -5, -5)
        -- The game's classic slider look: a sunken track and a round thumb.
        slider:SetBackdrop({
            bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
            edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
            tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 3, right = 3, top = 6, bottom = 6 },
        })
        slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        local thumb = slider:GetThumbTexture()
        if thumb then thumb:SetSize(28, 28) end
        local number = Text(card, "GameFontHighlightSmall")
        number:SetPoint("LEFT", slider, "RIGHT", 6, 0)
        number:SetWordWrap(false)

        slider:SetScript("OnValueChanged", function(_, value)
            value = math.floor(value + 0.5)
            number:SetText(value)
            if ns.GetGlowSetting(info.kind, styleKey) ~= value then
                ns.SetGlowSetting(info.kind, styleKey, value)
                -- The cards don't re-fit: they're sized for each look at its default Intensity,
                -- and a glow turned up past that is clipped (the user's choice).
            end
        end)
        refreshers[#refreshers + 1] = function()
            local enabled = GlowEnabled()
            local value = ns.GetGlowSetting(info.kind, styleKey)
            slider:SetValue(value)
            number:SetText(value)
            if enabled then slider:Enable() else slider:Disable() end
            if thumb then thumb:SetDesaturated(not enabled) end
            SetLabelEnabled(enabled)
            if enabled then number:SetTextColor(1, 1, 1) else number:SetTextColor(0.5, 0.5, 0.5) end
        end
        fits[#fits + 1] = function(width)
            slider:SetWidth(math.max(30, width - CARD_INSET * 2 - CARD_LABEL_WIDTH - 16))
        end
    end
    return function(width)
        for _, Fit in ipairs(fits) do Fit(width) end
    end
end

-- The colours the previews sparkle in (see ns.PreviewSparkleColors in Core.lua): with no group
-- ticked with its sparkle on, one grey sparkle, as if one group's were on, on greyscale plates.
-- Returns the colours and whether they are the grey stand-in.
local PREVIEW_GREY = { { 0.6, 0.6, 0.6 } }
local function PreviewColors()
    local colors = ns.PreviewSparkleColors()
    if colors then return colors, false end
    return PREVIEW_GREY, true
end

-- The Glow box's looks, side by side: each a sample plate for your own character, in the look the
-- hover plate uses now (ForeverUI's or the game's, ns.NewPreviewPlate in Card.lua), with that
-- look's sparkle running round it. Clicking a sample picks it; the chosen one has a gold border
-- and a lighter background, and the others light up a little under the mouse.
local PREVIEW_NARROWEST = 0.75 -- a card can shrink to this share of its full width, losing padding at
                               -- its sides (the sample plate keeps its width)
local PREVIEW_MARGIN = 6 -- px between a sample's glow at its widest and its card's edge
local PREVIEW_GAP = 18 -- px between cards (was 12)

-- How big a card is round a plateWidth x plateHeight sample: room at the sides for the look that
-- reaches furthest, and half that above and below (the user's choice, to fit more on screen; a
-- wide glow can run into the name or the sliders).
local function PreviewCardSize(plateWidth, plateHeight)
    local reach = 0
    for _, style in ipairs(ns.SPARKLE_STYLES) do reach = math.max(reach, ns.SparkleReach(style.key, true)) end
    local edge = 2 * (reach + PREVIEW_MARGIN)
    return plateWidth + edge, plateHeight + edge / 2
end
local CHOSEN_BORDER = BLUE -- the tooltips' body text blue (was the game's gold)
-- The cards' corners: how far each pixel row at the top (and, mirrored, the bottom) is cut in from
-- the sides, outermost row first. Empty means square corners (the user's request); { 2, 1 } was the
-- old rounded look, a radius of about 4 px.
local CARD_CORNER = {}

-- A rounded rectangle filling frame, built from flat strips that never overlap (so a see-through
-- colour stays even), with a 1 px outline that follows the corners. Returns the fill strips and
-- the outline strips.
local function AddRoundedRect(frame, corner)
    local rows = #corner
    local fills, edges = {}, {}
    local function Strip(list, layer, a, ax, ay, b, bx, by, width, height)
        local strip = frame:CreateTexture(nil, layer)
        strip:SetPoint(a, ax, ay)
        if b then strip:SetPoint(b, bx, by) end
        if width then strip:SetWidth(width) end
        if height then strip:SetHeight(height) end
        list[#list + 1] = strip
    end
    -- Fill: the full-width middle, then one row per corner step at the top and bottom.
    Strip(fills, "BACKGROUND", "TOPLEFT", 0, -rows, "BOTTOMRIGHT", 0, rows)
    for k, cut in ipairs(corner) do
        Strip(fills, "BACKGROUND", "TOPLEFT", cut, -(k - 1), "TOPRIGHT", -cut, -(k - 1), nil, 1)
        Strip(fills, "BACKGROUND", "BOTTOMLEFT", cut, k - 1, "BOTTOMRIGHT", -cut, k - 1, nil, 1)
    end
    -- Outline: the four straight sides, then the steps round each corner.
    local cut = corner[1] or 0
    Strip(edges, "BORDER", "TOPLEFT", cut, 0, "TOPRIGHT", -cut, 0, nil, 1)
    Strip(edges, "BORDER", "BOTTOMLEFT", cut, 0, "BOTTOMRIGHT", -cut, 0, nil, 1)
    Strip(edges, "BORDER", "TOPLEFT", 0, -rows, "BOTTOMLEFT", 0, rows, 1)
    Strip(edges, "BORDER", "TOPRIGHT", 0, -rows, "BOTTOMRIGHT", 0, rows, 1)
    for k = 2, rows do
        local x, width = corner[k], math.max(1, corner[k - 1] - corner[k])
        local y = k - 1
        Strip(edges, "BORDER", "TOPLEFT", x, -y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "TOPRIGHT", -x, -y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "BOTTOMLEFT", x, y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "BOTTOMRIGHT", -x, y, nil, nil, nil, width, 1)
    end
    -- The last step down to the straight sides.
    if rows > 0 and corner[rows] > 1 then
        local x, width, y = 1, corner[rows] - 1, rows - 1
        Strip(edges, "BORDER", "TOPLEFT", x, -y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "TOPRIGHT", -x, -y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "BOTTOMLEFT", x, y, nil, nil, nil, width, 1)
        Strip(edges, "BORDER", "BOTTOMRIGHT", -x, y, nil, nil, nil, width, 1)
    end
    return fills, edges
end

-- Favourite looks: starred on their card, and shown small in a Favorites row above the cards,
-- where clicking one chooses it. db.glowFavorites: look key -> the order it was starred in (a
-- number, the newest highest; true from the first version counts as the oldest).
local FAVORITE_SIZE = 16          -- px, the star on a card
local FAVORITE_SMALL_SIZE = 13    -- px, the star on a favourite in the row
local FAVORITE_COLOR = { 1, 0.82, 0 } -- the UI's gold
local FAVORITE_SCALE = 0.5        -- a favourite's preview, as a share of a card's
local FAVORITE_TOP = 6            -- px above a favourite's preview, room for its star (no name: the preview says it)
local FAVORITE_PREVIEW_SCALE = 0.6 -- the preview inside a favourite, as a share of a card's
local FAVORITE_GAP = 6            -- px between favourites
local FAVORITE_MARGIN = 4         -- px (before scaling) between a favourite's glow and its edge
local FAVORITE_MIN_WIDTH = 60     -- px at the least
local FAVORITE_LABEL = 18         -- px for the row's "Favorites" label line
local FAVORITES_LINE_GAP = 16     -- px above and below the light line between the row and the cards (equal)
local FAVORITES_LINE_ALPHA = 0.15 -- the line's whiteness

local function FavoriteOrder(key)
    local favorites = ns.db and ns.db.glowFavorites
    local value = type(favorites) == "table" and favorites[key]
    if value == true then return 0 end
    return type(value) == "number" and value or nil
end

local function IsFavorite(key)
    return FavoriteOrder(key) ~= nil
end

-- Stars or unstars a look; returns whether it is now a favourite.
local function ToggleFavorite(key)
    local db = ns.db
    if type(db.glowFavorites) ~= "table" then db.glowFavorites = {} end
    if IsFavorite(key) then
        db.glowFavorites[key] = nil
        return false
    end
    local newest = 0
    for other in pairs(db.glowFavorites) do newest = math.max(newest, FavoriteOrder(other) or 0) end
    db.glowFavorites[key] = newest + 1
    return true
end

-- A favourite star button on parent, size px: gold while the look is a favourite, pressed in like
-- the group glow switches while not; greyed and unclickable while the Glow box is. onClick runs
-- after it toggles, with whether it's now a favourite. Returns the button and its painter.
local function AddFavoriteStar(parent, size, key, onClick)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size, size)
    button:SetMotionScriptsWhileDisabled(true)
    local star = Star(button, size, 0, 0)
    local function Paint()
        local usable = GlowEnabled()
        local hovered = usable and button:IsMouseOver()
        button:SetEnabled(usable)
        if IsFavorite(key) then
            local shade = usable and (hovered and 1.15 or 1) or 0.5
            star:SetVertexColor(math.min(1, FAVORITE_COLOR[1] * shade),
                math.min(1, FAVORITE_COLOR[2] * shade), math.min(1, FAVORITE_COLOR[3] * shade))
            return
        end
        local base = usable and STAR_OFF or STAR_DISABLED
        local lift = hovered and STAR_OFF_HOVER or 0
        local bottom, top = base.bottom + lift, base.top + lift
        if not pcall(star.SetGradient, star, "VERTICAL",
                CreateColor(bottom, bottom, bottom, 1), CreateColor(top, top, top, 1)) then
            local middle = (bottom + top) / 2
            star:SetVertexColor(middle, middle, middle)
        end
    end
    button:SetScript("OnEnter", Paint)
    button:SetScript("OnLeave", Paint)
    button:SetScript("OnClick", function()
        local on = ToggleFavorite(key)
        onClick(on)
    end)
    return button, Paint
end

-- Brings frame fully into the scrolling area's view, if it isn't already (after the page has
-- been laid out: a frame later).
local SCROLL_MARGIN = 8
local function ScrollIntoView(frame)
    C_Timer.After(0, function()
        if not frame:IsVisible() or not scroll then return end
        local top, bottom = frame:GetTop(), frame:GetBottom()
        local viewTop, viewBottom = scroll:GetTop(), scroll:GetBottom()
        if not (top and bottom and viewTop and viewBottom) then return end
        local offset = tonumber(scroll:GetVerticalScroll()) or 0
        if top > viewTop then
            ScrollTo(offset - (top - viewTop) - SCROLL_MARGIN)
        elseif bottom < viewBottom then
            -- Below: scroll down until its bottom shows, but never past its top.
            local down = math.min(viewBottom - bottom + SCROLL_MARGIN, viewTop - SCROLL_MARGIN - top)
            ScrollTo(offset + down)
        end
    end)
end

-- The cards' order: alphabetical by name while SORT_GLOWS_BY_NAME is on (the user's choice,
-- 2026-12-18); false puts them back in ns.SPARKLE_STYLES' order (Card.lua).
local SORT_GLOWS_BY_NAME = true
local function PickerStyles()
    local styles = {}
    for _, style in ipairs(ns.SPARKLE_STYLES) do styles[#styles + 1] = style end
    if SORT_GLOWS_BY_NAME then
        table.sort(styles, function(a, b) return a.label:lower() < b.label:lower() end)
    end
    return styles
end

local function AddStylePicker()
    local db = ns.db
    local plateWidth, plateHeight = 150, 28 -- the sample's size, until it has been drawn
    -- Space under the description to match the other boxes, where the checkbox art leaves about
    -- 5 px empty above each box: 3 px plus the usual 2 px gap between rows.
    AddRow(3)

    -- Favorites: the starred looks, small, in the order they were starred, under a "Favorites"
    -- label, with a light line under them before the cards. Clicking one chooses it; its star
    -- unstars it. The whole row (label and line too) is hidden while nothing is starred.
    local favoritesRow = AddRow(10)
    local favoritesLabel = Text(favoritesRow, "GameFontNormal") -- gold, like a section title
    favoritesLabel:SetPoint("TOPLEFT", 0, -1)
    favoritesLabel:SetText("Favorites")
    local SetFavoritesLabelEnabled = Greyable(favoritesLabel)
    local divider = favoritesRow:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, FAVORITES_LINE_ALPHA)
    divider:SetHeight(1)
    local chips = {}
    for _, style in ipairs(ns.SPARKLE_STYLES) do
        local chip = CreateFrame("Frame", nil, favoritesRow)
        chip.styleKey = style.key
        chip:Hide()
        -- A glow turned up past its default Intensity is cut off at the box's edge.
        chip:SetClipsChildren(true)
        local fills, edges = AddRoundedRect(chip, CARD_CORNER)
        -- The preview, a card's at FAVORITE_SCALE: plate and glow shrink together.
        local stage = CreateFrame("Frame", nil, chip)
        stage:SetScale(FAVORITE_SCALE)
        stage:SetPoint("BOTTOM", chip, "BOTTOM", 0, 0)
        chip.stage = stage
        local sample = ns.NewPreviewPlate(stage)
        local sparkle = ns.NewSparkle(stage, style.key)
        sparkle:SetFrameLevel(chip:GetFrameLevel() + 10)

        local function Paint()
            local chosen = db.sparkleStyle == style.key
            local live = GlowEnabled()
            local hovered = live and chip:IsMouseOver()
            local alpha = chosen and 0.08 or (hovered and 0.06 or 0.03)
            for _, fill in ipairs(fills) do fill:SetColorTexture(1, 1, 1, alpha) end
            for _, edge in ipairs(edges) do
                if live then
                    edge:SetColorTexture(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.8)
                else
                    edge:SetColorTexture(0.5, 0.5, 0.5, 0.8)
                end
                edge:SetShown(chosen and PageEnabled())
            end
        end
        chip:EnableMouse(true)
        chip:SetScript("OnEnter", Paint)
        chip:SetScript("OnLeave", Paint)
        chip:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and GlowEnabled() and db.sparkleStyle ~= style.key then
                db.sparkleStyle = style.key
                ns.MarkPlates() -- glows on plates change at once
                ns.Refresh()
                RefreshPage()
            end
        end)
        local star, PaintStar = AddFavoriteStar(chip, FAVORITE_SMALL_SIZE, style.key, function()
            RefreshPage()
        end)
        star:SetPoint("TOPRIGHT", chip, "TOPRIGHT", -3, -3)
        star:SetFrameLevel(sparkle:GetFrameLevel() + 5)
        star:HookScript("OnEnter", Paint)
        star:HookScript("OnLeave", Paint)
        chips[#chips + 1] = chip
        refreshers[#refreshers + 1] = function()
            if not IsFavorite(style.key) then
                sparkle:Hide()
                return
            end
            Paint()
            PaintStar()
            local colors, grey = PreviewColors()
            local ok, region, bar = pcall(sample.Refresh, sample, grey)
            if ok and region then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(ok and region and true or false)
            sparkle.alphaScale = (PageEnabled() and not grey) and 1 or (PageEnabled() and 0.6 or 0.35)
        end
    end
    refreshers[#refreshers + 1] = function() SetFavoritesLabelEnabled(GlowEnabled()) end
    favoritesRow.OnWidth = function(width)
        local starred = {}
        for _, chip in ipairs(chips) do
            if IsFavorite(chip.styleKey) then starred[#starred + 1] = chip else chip:Hide() end
        end
        favoritesRow:SetShown(#starred > 0)
        if #starred == 0 then return end
        table.sort(starred, function(a, b) return FavoriteOrder(a.styleKey) < FavoriteOrder(b.styleKey) end)
        -- All one size: as big as the furthest-reaching starred glow needs (not the furthest of
        -- every look, as the cards are, so they stay small), in a grid as wide as fits.
        local reach = 0
        for _, chip in ipairs(starred) do reach = math.max(reach, ns.SparkleReach(chip.styleKey, true)) end
        -- The height as before (the furthest glow's reach at FAVORITE_SCALE); the preview drawn
        -- at FAVORITE_PREVIEW_SCALE, centred, with the same space at its sides as above and
        -- below it, so the favourite is no wider than its content needs. (A far-reaching glow may
        -- run a little past the edges.)
        local stageHeight = plateHeight + reach + FAVORITE_MARGIN
        local chipHeight = stageHeight * FAVORITE_SCALE + FAVORITE_TOP
        local previewScale = FAVORITE_PREVIEW_SCALE
        local space = math.max(0, (chipHeight - FAVORITE_TOP - plateHeight * previewScale) / 2)
        local chipWidth = math.max(FAVORITE_MIN_WIDTH, plateWidth * previewScale + 2 * space)
        local stageWidth = chipWidth / previewScale
        local perLine = math.max(1, math.floor((width + FAVORITE_GAP) / (chipWidth + FAVORITE_GAP)))
        for i, chip in ipairs(starred) do
            local column, line = (i - 1) % perLine, math.floor((i - 1) / perLine)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", favoritesRow, "TOPLEFT", column * (chipWidth + FAVORITE_GAP),
                -(FAVORITE_LABEL + line * (chipHeight + FAVORITE_GAP)))
            chip:SetSize(chipWidth, chipHeight)
            chip.stage:SetScale(previewScale)
            chip.stage:SetSize(stageWidth, (chipHeight - FAVORITE_TOP) / previewScale)
            chip:Show()
        end
        local lines = math.ceil(#starred / perLine)
        local bottom = FAVORITE_LABEL + lines * chipHeight + (lines - 1) * FAVORITE_GAP + FAVORITES_LINE_GAP
        divider:ClearAllPoints()
        divider:SetPoint("TOPLEFT", favoritesRow, "TOPLEFT", 0, -bottom)
        divider:SetPoint("TOPRIGHT", favoritesRow, "TOPRIGHT", 0, -bottom)
        -- The gap the page puts between rows (GAP) is part of the space below the line, so the
        -- two spaces come out equal.
        favoritesRow:SetHeight(bottom + 1 + FAVORITES_LINE_GAP - GAP)
    end

    local row = AddRow(select(2, PreviewCardSize(plateWidth, plateHeight)) + CARD_SLIDERS_HEIGHT
        + CARD_EDGE_PAD)
    local cards = {}
    for _, style in ipairs(PickerStyles()) do
        local card = CreateFrame("Frame", nil, row)
        -- One size whatever the Intensity: a glow turned up past its default is cut off at the
        -- card's edge (the user's choice, rather than re-fitting the cards).
        card:SetClipsChildren(true)
        -- Its background, with square corners, and a 1 px border round it, shown on the chosen look.
        local fills, edges = AddRoundedRect(card, CARD_CORNER)
        for _, edge in ipairs(edges) do
            edge:SetColorTexture(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.8)
        end

        -- The sample plate, in the middle of the card's top part (its sliders below).
        -- The look's name, top left.
        local title = Text(card, "GameFontHighlight") -- white
        local titleFont, titleSize, titleFlags = title:GetFont()
        if titleFont and titleSize then title:SetFont(titleFont, titleSize + 1, titleFlags) end
        title:SetPoint("TOPLEFT", CARD_INSET, -6 - CARD_EDGE_PAD)
        title:SetPoint("RIGHT", card, "RIGHT", -CARD_INSET - FAVORITE_SIZE - 4, 0) -- clear of the star
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        title:SetText(style.label)
        local SetTitleEnabled = Greyable(title)
        local stage = CreateFrame("Frame", nil, card)
        stage:SetPoint("TOPLEFT", 0, -CARD_EDGE_PAD)
        stage:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, CARD_SLIDERS_HEIGHT)
        local sample = ns.NewPreviewPlate(stage)
        card.FitSliders = AddCardSliders(card, style.key)
        local sparkle = ns.NewSparkle(card, style.key)
        sparkle:SetFrameLevel(card:GetFrameLevel() + 10) -- over the sample plate (Flames draw on top)

        local function Paint()
            local chosen = db.sparkleStyle == style.key
            local live = GlowEnabled()
            local hovered = live and card:IsMouseOver()
            local alpha = chosen and 0.08 or (hovered and 0.06 or 0.03)
            for _, fill in ipairs(fills) do fill:SetColorTexture(1, 1, 1, alpha) end
            -- The chosen look's border: blue, or grey while the box is greyed out (NOH on).
            for _, edge in ipairs(edges) do
                if live then
                    edge:SetColorTexture(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.8)
                else
                    edge:SetColorTexture(0.5, 0.5, 0.5, 0.8)
                end
                edge:SetShown(chosen and PageEnabled())
            end
        end
        card:EnableMouse(true)
        card:SetScript("OnEnter", Paint)
        card:SetScript("OnLeave", Paint)
        card:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and GlowEnabled() and db.sparkleStyle ~= style.key then
                db.sparkleStyle = style.key
                ns.MarkPlates() -- glows on plates change at once
                ns.Refresh()
                RefreshPage()
            end
        end)
        -- The favourite star, top right. Starring one shows it in the Favorites row above, and
        -- scrolls that into view; unstarring just takes it out.
        local favorite, PaintFavorite = AddFavoriteStar(card, FAVORITE_SIZE, style.key, function(on)
            RefreshPage()
            if on then ScrollIntoView(favoritesRow) end
        end)
        favorite:SetPoint("TOPRIGHT", card, "TOPRIGHT", -CARD_INSET + 4, -4 - CARD_EDGE_PAD)
        favorite:SetFrameLevel(sparkle:GetFrameLevel() + 5)
        favorite:HookScript("OnEnter", Paint)
        favorite:HookScript("OnLeave", Paint)
        card.styleKey = style.key

        cards[#cards + 1] = card
        refreshers[#refreshers + 1] = function()
            Paint()
            PaintFavorite()
            SetTitleEnabled(GlowEnabled())
            local colors, grey = PreviewColors()
            -- Guarded: a failure here would stop the rest of the page laying itself out.
            local ok, region, bar, width, height = pcall(sample.Refresh, sample, grey)
            if ok and width and height and width > 0 and height > 0 then plateWidth, plateHeight = width, height end
            if ok and region then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(ok and region and true or false)
            -- Times the Intensity slider's.
            sparkle.alphaScale = (PageEnabled() and not grey) and 1 or (PageEnabled() and 0.6 or 0.35)
        end
    end
    -- As many cards to a line as fit without a glow running past its card's sides; the rest wrap
    -- onto more lines.
    row.OnWidth = function(width)
        local fullWidth, cardHeight = PreviewCardSize(plateWidth, plateHeight)
        cardHeight = cardHeight + CARD_SLIDERS_HEIGHT + CARD_EDGE_PAD
        local minWidth = fullWidth * PREVIEW_NARROWEST
        local columns = math.floor((width + PREVIEW_GAP) / (minWidth + PREVIEW_GAP))
        columns = math.max(1, math.min(#cards, columns))
        local lines = math.ceil(#cards / columns)
        columns = math.ceil(#cards / lines) -- evened out: 2 and 2 rather than 3 and 1
        local cardWidth = (width - PREVIEW_GAP * (columns - 1)) / columns
        -- Always in the looks' usual order (favourites show in their own row above).
        for i, card in ipairs(cards) do
            local column, line = (i - 1) % columns, math.floor((i - 1) / columns)
            card:ClearAllPoints()
            card:SetPoint("TOPLEFT", row, "TOPLEFT", column * (cardWidth + PREVIEW_GAP),
                -line * (cardHeight + PREVIEW_GAP))
            card:SetSize(cardWidth, cardHeight)
            card.FitSliders(cardWidth)
        end
        row:SetHeight(lines * cardHeight + (lines - 1) * PREVIEW_GAP)
    end
end

---------------------------------------------------------------------------
-- Testers box (tester and dev builds only; see Channel.lua)
---------------------------------------------------------------------------

local TESTER_BUTTON_HEIGHT = BUTTON_HEIGHT
local TESTER_BUTTON_GAP = 8

-- A tester build's number (yyyymmddHHMM, UTC) as a date and time.
local function BuildDate(build)
    local s = tostring(build or "")
    if #s ~= 12 then return s end
    return ("%s-%s-%s %s:%s UTC"):format(s:sub(1, 4), s:sub(5, 6), s:sub(7, 8), s:sub(9, 10), s:sub(11, 12))
end

local function TesterStatus()
    if ns.CHANNEL == "dev" then
        return "Build: v" .. ns.VERSION .. ", dev (straight from the source folder)"
    end
    return "Build: v" .. ns.VERSION .. ", tester build from " .. BuildDate(ns.BUILD)
        .. "\nTo update, run the newest tester kit you were sent, then type /reload."
end

-- What each button does, and the tooltip that says so. devOnly: only in dev builds (the source
-- folder). Testers get Report a Problem alone: the others give results they couldn't easily send.
-- The commands still work for everyone, and the report includes a plate recording or probe
-- results when there are any, so a tester can be asked to run one and then send a report.
local TESTER_ACTIONS = {
    { label = "Report a Problem", tooltip = "Opens a window with your version, game client, settings and "
        .. "NOH's last errors (and any recording you just made), all selected. Press Ctrl+C and paste it "
        .. "into your message about the problem.",
      run = function()
          -- No email address, the user's choice: testers know who gave them their kit.
          local instructions = "1. Press Ctrl+C (Cmd+C on a Mac) to copy the report below. It's already selected.\n"
              .. "2. Write an email saying what went wrong and, if you can, the steps that make it happen.\n"
              .. "3. Paste the report under your description and send it to the person who gave you your tester kit."
          ns.ShowCopyWindow("NOH Problem Report", ns.ReportText(), {
              tooltip = "Forget NOH's recent errors, plate recording and probe results, so your next "
                  .. "report starts fresh. Your settings stay as they are.",
              run = function()
                  ns.db.testerErrors = {}
                  ns.db.plateDump, ns.db.probeResult = nil, nil
              end,
          }, instructions)
      end },
    { label = "Probe", tooltip = "Runs /noh probe: counts the nameplates around you for a few seconds "
        .. "(out of combat only), then opens its results.",
      run = function() SlashCmdList.NAMEPLATEONHOVER("probe -r") end, devOnly = true },
    { label = "Record Plate", tooltip = "Runs /noh dumpplate: records your target's game nameplate (or "
        .. "any on screen). Report a Problem includes it until your next login.",
      run = function() SlashCmdList.NAMEPLATEONHOVER("dumpplate") end, devOnly = true },
    { label = "Debug", tooltip = "Runs /noh debug: prints to chat what NOH sees right now. To catch a hover, "
        .. "type /noh debug with the mouse over a unit instead.",
      run = function() SlashCmdList.NAMEPLATEONHOVER("debug") end, devOnly = true },
    { label = "Reload", tooltip = "Reloads the game's interface, the same as typing /reload.",
      run = function() ReloadUI() end },
}

local function AddTestersBox()
    StartBox()
    local always = function() return true end
    AddHeader("Testers", "Only tester builds have this box. Thank you for trying NOH early.", always)

    -- Which build this is, and how to update it.
    local statusRow = AddRow(40)
    local status = Text(statusRow, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
    status:SetPoint("TOPLEFT")
    statusRow.OnWidth = function(width)
        status:SetWidth(width)
        status:SetText(TesterStatus())
        statusRow:SetHeight(status:GetStringHeight() + 8)
    end

    -- The buttons, in a line that wraps when the box is narrow.
    local buttonRow = AddRow(TESTER_BUTTON_HEIGHT)
    local buttons = {}
    for _, action in ipairs(TESTER_ACTIONS) do
        -- Dev-only buttons are left out of tester builds (see TESTER_ACTIONS).
        if not action.devOnly or ns.CHANNEL == "dev" then
            local button = RedButton(buttonRow)
            button:SetText(action.label)
            button:SetSize(button:GetFontString():GetStringWidth() + 24, TESTER_BUTTON_HEIGHT)
            button:SetScript("OnClick", function()
                HideTooltip()
                action.run()
            end)
            button:SetScript("OnEnter", function(self) ShowTooltip(self, action.label, action.tooltip) end)
            button:SetScript("OnLeave", HideTooltip)
            buttons[#buttons + 1] = button
        end
    end
    buttonRow.OnWidth = function(width)
        local x, y = 0, 0
        for _, button in ipairs(buttons) do
            local w = button:GetWidth()
            if x > 0 and x + w > width then
                x, y = 0, y + TESTER_BUTTON_HEIGHT + TESTER_BUTTON_GAP
            end
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", buttonRow, "TOPLEFT", x, -y)
            x = x + w + TESTER_BUTTON_GAP
        end
        buttonRow:SetHeight(y + TESTER_BUTTON_HEIGHT + 6)
    end

    -- Features not ready for everyone (ns.EXPERIMENTS, Core.lua).
    local experimentsHeader = AddRow(22)
    local experimentsTitle = Text(experimentsHeader, "GameFontNormal")
    experimentsTitle:SetPoint("BOTTOMLEFT", 0, 4)
    experimentsTitle:SetText("Experimental Features")
    if #ns.EXPERIMENTS == 0 then
        local noneRow = AddRow(16)
        local none = Text(noneRow, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
        none:SetPoint("TOPLEFT")
        none:SetText("None right now. New ones show up here after an update.")
        noneRow.OnWidth = function(width)
            none:SetWidth(width)
            noneRow:SetHeight(none:GetStringHeight() + 4)
        end
    else
        for _, info in ipairs(ns.EXPERIMENTS) do
            AddCheckbox(info.label, nil,
                function() return ns.db.experiments[info.key] == true end,
                function(on) ns.db.experiments[info.key] = on or nil end,
                nil, info.tooltip)
        end
    end
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

function ns.CreateOptions()
    local db = ns.db

    panel = CreateFrame("Frame")
    panel.OnCommit = function() end
    panel.OnDefault = function() end
    panel.OnRefresh = function() RefreshPage() end

    -- The top stays put (the On checkbox with the title, the description and the modifier
    -- keys); the boxes under it scroll, above the version at the bottom.
    -- The page itself, so it can move between the Options window and the pop-out window.
    page = CreateFrame("Frame", nil, panel)
    page:SetAllPoints()
    fixed = CreateFrame("Frame", nil, page)
    fixed:SetPoint("TOPLEFT", 4, -8)
    fixed:SetPoint("TOPRIGHT", -30, -8)
    fixed:SetHeight(100)

    scroll = CreateFrame("ScrollFrame", nil, page, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", fixed, "BOTTOMLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -30, 24)
    -- The scroll bar is left exactly as the template makes it: changing the scroll frame once
    -- lost the boxes. (It was made invisible and unclickable while the page fit without
    -- scrolling; the Glow box made it taller.)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH + 24, 400)
    scroll:SetScrollChild(content)
    CreateScrollBar()
    -- A thin line along the top and bottom edges of the scrolling area, each shown while the
    -- content runs past that edge; just outside the edge (the content is cut off there, so none
    -- of it can show beyond the line), as wide as the boxes.
    local rules = CreateFrame("Frame", nil, page)
    rules:SetAllPoints(scroll)
    rules:SetFrameLevel(scroll:GetFrameLevel() + 10)
    scrollRules = {}
    for _, edge in ipairs({ "TOP", "BOTTOM" }) do
        local rule = rules:CreateTexture(nil, "OVERLAY")
        rule:SetColorTexture(0.22, 0.22, 0.24, 1) -- solid, a little lighter than the dark page
        rule:SetHeight(1)
        if edge == "TOP" then
            rule:SetPoint("BOTTOMLEFT", scroll, "TOPLEFT", PAGE_LEFT, 0)
        else
            rule:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", PAGE_LEFT, 0)
        end
        rule:SetWidth(WIDTH + BOX_PAD * 2)
        rule:Hide()
        scrollRules[edge:lower()] = rule
    end
    -- A soft shadow under the top line, over the content: rows a pixel high, fading as they go
    -- down and tapering in from both ends, so it is darkest under the middle of the line.
    local shadow = CreateFrame("Frame", nil, rules)
    shadow:SetAllPoints()
    shadow:Hide()
    local top = scrollRules.top
    for k = 0, SHADOW_ROWS - 1 do
        local alpha = SHADOW_ALPHA * (1 - k / SHADOW_ROWS) ^ 1.5
        local fade = SHADOW_TAPER + k * SHADOW_TAPER_STEP -- px over which each end fades in
        local left = shadow:CreateTexture(nil, "ARTWORK")
        left:SetTexture("Interface\\Buttons\\WHITE8X8")
        left:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, alpha))
        left:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -k)
        left:SetSize(fade, 1)
        local right = shadow:CreateTexture(nil, "ARTWORK")
        right:SetTexture("Interface\\Buttons\\WHITE8X8")
        right:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, alpha), CreateColor(0, 0, 0, 0))
        right:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT", 0, -k)
        right:SetSize(fade, 1)
        local middle = shadow:CreateTexture(nil, "ARTWORK")
        middle:SetColorTexture(0, 0, 0, alpha)
        middle:SetPoint("TOPLEFT", left, "TOPRIGHT")
        middle:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    end
    scrollRules.shadow = shadow
    scroll:HookScript("OnVerticalScroll", UpdateScrollRules)
    scroll:HookScript("OnScrollRangeChanged", UpdateScrollRules)

    -- The on/off switch is a checkbox with the title as its label, so it can't be missed:
    -- clicking either toggles it. It depends on nothing else: no other add-on, no game setting.
    local on = InlineToggle(fixed, "Nameplates on Hover (NOH)",
        function() return db.enabled end,
        function(enabled) ns.SetEnabled(enabled) end,
        false, "GameFontHighlightHuge")
    on:SetPoint("TOPLEFT", PAGE_LEFT, -8)
    local title = on.text
    -- 2 points smaller than the game's "huge" font.
    local fontFile, fontSize, fontFlags = title:GetFont()
    if fontFile and fontSize then title:SetFont(fontFile, fontSize - 2, fontFlags) end
    -- A bigger checkbox than usual, to the left of the title, with the bottom of the box drawn
    -- in it level with the title's baseline. The art leaves empty space under the box, so the
    -- checkbox reaches below the title; ON_DROP is how far, judged in game (17 was about 8 px
    -- too low; 1 was about 16 px too high).
    local ON_SIZE = 36
    local ON_DROP = 9
    local ON_GAP = 6 -- between the checkbox and the title
    -- Hidden for now: the title, description and modifier row then sit flush with the boxes,
    -- and the title no longer toggles anything. /noh on and /noh off still work.
    local SHOW_ON = false
    local indent = SHOW_ON and ON_SIZE + ON_GAP or 0
    title:ClearAllPoints()
    title:SetPoint("TOPLEFT", on, "TOPLEFT", indent, 0)
    on.box:SetSize(ON_SIZE, ON_SIZE)
    on.box:ClearAllPoints()
    on.box:SetPoint("BOTTOMLEFT", title, "BOTTOMLEFT", -(ON_SIZE + ON_GAP), -ON_DROP)
    if not SHOW_ON then
        on.box:Hide()
        on:EnableMouse(false)
    end
    -- The toggle is as tall as the title; the checkbox hangs out of it and is clickable itself.
    on:SetSize(indent + title:GetStringWidth(), title:GetStringHeight())

    -- Bottom left, in line with the title.
    local version = page:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", 16, 8)
    version:SetText("v" .. ns.VERSION)

    -- The description, 2 points smaller than the game's normal font. While ForeverUI shows its
    -- tooltips at the cursor (Core.lua then hides them for units in the world), it goes on to say
    -- so, in the tooltips' blue.
    local DESCRIPTION = "Hover over a unit to reveal its nameplate at your cursor (ForeverUI compatible)."
    local LOCKED_NOTE = "Settings can't be changed in combat. They'll be back as soon as it ends."
    local FOREVERUI_NOTE = "ForeverUI is currently set to show tooltips at the cursor, so its "
        .. "tooltips for units in the world are hidden while NOH is on."
    local description = Text(fixed, "GameFontHighlight", 0.8, 0.8, 0.8)
    local descFile, descSize, descFlags = description:GetFont()
    if descFile and descSize then
        description:SetFont(descFile, descSize - 2, descFlags)
        description:SetSpacing((descSize - 2) * (LINE_HEIGHT - 1))
    end
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8) -- in line with the title text
    description:SetText(DESCRIPTION)
    refreshers[#refreshers + 1] = function()
        description:SetText(Locked() and ("|cffff2020" .. LOCKED_NOTE .. "|r") or ns.ForeverUITooltipAtCursor()
            and (DESCRIPTION .. " " .. BLUE_CODE .. FOREVERUI_NOTE .. "|r") or DESCRIPTION)
    end
    header = { description = description, on = on, indent = indent, conflict = AddConflictNotice() }

    -- Top right: Pop Out moves the settings into their own window (and closes Options); in that
    -- window it reads Dock and moves them back. RefreshPage places it and sets its text.
    local popButton = RedButton(fixed)
    popButton:SetSize(POP_BUTTON_WIDTH, BUTTON_HEIGHT)
    popButton:SetText("Pop Out")
    popButton:SetScript("OnClick", function()
        HideTooltip()
        ns.SetPopout(not db.popout)
    end)
    -- What popping out is for: a window you can move and resize, to keep beside the game.
    popButton:SetScript("OnEnter", function(self)
        if db.popout then
            ShowTooltip(self, "Dock", "Put the settings back on their page in the Options window.")
        else
            ShowTooltip(self, "Pop Out", "Open the settings in a window of their own. You can "
                .. "move and resize it, so it's easier to see how changes impact what you see.")
        end
    end)
    popButton:SetScript("OnLeave", HideTooltip)
    header.popButton = popButton

    -- The modifier keys, laid out like a box but without its background and border, in the
    -- part that stays put, in line with the title text.
    StartBox(true, fixed)
    currentBox.padX = indent
    local modifierRow, keysWidth = AddModifierToggles()

    -- Shows or hides the minimap button, on the same line as the keys, its right edge in line
    -- with the boxes' contents. It stays clickable while NOH is off: the minimap button is one
    -- way to turn NOH back on. In a window too narrow for both, it drops under the keys.
    local minimapToggle = InlineToggle(modifierRow, "Minimap Button",
        function() return not db.minimap.hide end,
        function(on)
            db.minimap.hide = not on
            ns.RefreshMinimapButton()
        end, false, "GameFontNormal") -- gold, like "Require:"
    modifierRow.OnWidth = function(width)
        minimapToggle:ClearAllPoints()
        if width - BOX_PAD >= keysWidth + 24 + minimapToggle:GetWidth() then
            minimapToggle:SetPoint("RIGHT", modifierRow, "TOPRIGHT", -BOX_PAD, -14)
            modifierRow:SetHeight(28)
        else
            minimapToggle:SetPoint("LEFT", modifierRow, "TOPLEFT", 0, -42)
            modifierRow:SetHeight(56)
        end
    end

    -- Unit types first, in two columns: friendly and neutral on the left, enemies on the right.
    StartBox()
    AddHeader("Reveal For", "Nameplates of the checked units stay hidden until you hover over or select the unit.")
    local TypeColumn = AddColumns()
    for _, info in ipairs(ns.CATEGORIES) do
        TypeColumn(info.key:find("^enemy") and 2 or 1)
        AddCombatToggle(AddCheckbox(info.label, nil,
            function() return db.categories[info.key] end,
            function(on) ns.SetType(info.key, on) end), info)
    end
    TypeColumn(nil)

    -- "Group Focus" (left) and "Ignored" (right), each in its own box.
    -- These add to the unit types above: a ticked group shows even if its type is unticked.
    StartBox()
    AddHeader("Group Focus", "Members of selected groups get a nameplate on hover, whatever their unit type.")
    for _, info in ipairs(ns.RELATIONSHIPS) do
        local row = AddCheckbox(info.label, nil,
            function() return db.relationships[info.key] end,
            function(on) ns.SetGroup(info.key, on) end,
            nil, info.tooltip)
        if info.sparkle then AddSparkleToggle(row, info) end
    end
    -- Set apart from the groups themselves. Greyed out while no group is ticked.
    AddRow(6)
    AddConflictWarning(AddCheckbox("Always On and Hide Others", nil,
        function() return db.alwaysOn end,
        ns.SetAlwaysOn,
        nil, "Don't want to hover to see your groups? Enable this to always show their nameplates and hide "
            .. "those of other friendly players.",
        ns.AnyGroupTicked))

    StartPartnerBox()
    AddHeader("Ignored", "If NOH is distracting or doesn't work well in these places, set it to ignore them.")
    AddCheckbox("Raids", nil,
        function() return db.disableInRaid end,
        function(on) db.disableInRaid = on end)
    AddCheckbox("Dungeons", nil,
        function() return db.disableInDungeon end,
        function(on) db.disableInDungeon = on end)
    AddCheckbox("Cities", nil,
        function() return db.disableInCity end,
        function(on) db.disableInCity = on end)

    -- The look of the group sparkles: how fast they go round, and which style.
    StartBox()
    local glowHeader = AddHeader("Group Focus Glow", "Selected groups can also be highlighted with a glow. Each animation "
        .. "blends the groups' colors in its own way.",
        GlowEnabled)
    -- The sparkle icon (the Groups rows' star cluster) in gold before the title, grey while the
    -- box is greyed out. The star art has empty space round each star, so the icon and title
    -- sit GLOW_ICON_SHIFT px further left, to put the big star's visible edge in line with the
    -- description (the user's request; a guess, not measured). A copy of each star added on top
    -- (GLOW_ICON_BOOST) makes the gold brighter than a tint alone can.
    local GLOW_ICON_SHIFT = 3
    local GLOW_ICON_BOOST = 0.45
    local glowIcon = CreateFrame("Frame", nil, glowHeader)
    glowIcon:SetSize(24, 22)
    glowHeader.text:ClearAllPoints()
    glowHeader.text:SetPoint("BOTTOMLEFT", 24 + 6 - GLOW_ICON_SHIFT, 4)
    glowIcon:SetPoint("RIGHT", glowHeader.text, "LEFT", -6, 1)
    local glowStars, glowShine = {}, {}
    for _, s in ipairs(STARS) do
        glowStars[#glowStars + 1] = Star(glowIcon, s[1], s[2], s[3])
        local shine = Star(glowIcon, s[1], s[2], s[3], "OVERLAY")
        shine:SetBlendMode("ADD")
        shine:SetVertexColor(1, 0.82, 0, GLOW_ICON_BOOST)
        glowShine[#glowShine + 1] = shine
    end
    refreshers[#refreshers + 1] = function()
        local gold = GlowEnabled()
        for _, star in ipairs(glowStars) do
            if gold then star:SetVertexColor(1, 0.82, 0) else star:SetVertexColor(0.5, 0.5, 0.5) end
        end
        for _, shine in ipairs(glowShine) do shine:SetShown(gold) end
    end
    AddStylePicker()

    -- Tester and dev builds only: build status, diagnostics, a problem report and
    -- experimental features.
    if ns.IsTesterBuild() then AddTestersBox() end

    -- Styled on first open, when the Options window (and its category list) exists.
    page:SetScript("OnShow", function()
        for _, box in ipairs(boxes) do
            if not box.plain then StyleBox(box.frame) end
        end
        RefreshPage()
    end)
    -- Re-fit when the Options window (or the pop-out) changes size.
    scroll:SetScript("OnSizeChanged", function() RefreshPage() end)
    -- ForeverUI's tooltip setting can change while this page is open (its own window sits
    -- beside the Options window), so check it a few times a second while the page shows, and
    -- add or remove the note when it changes. OnUpdate only runs while the page is visible.
    local tooltipAtCursor, sinceCheck = nil, 0
    -- Closing the Options window (or moving to another page) takes NOH's tooltip with it: it's
    -- parented to UIParent, so it would otherwise stay on screen.
    page:SetScript("OnHide", HideTooltip)
    local fuiPlatesOn = nil
    local conflicts = nil
    page:SetScript("OnUpdate", function(_, elapsed)
        sinceCheck = sinceCheck + elapsed
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        local now = ns.ForeverUITooltipAtCursor()
        -- ForeverUI's nameplates switched on or off: the previews change look.
        local fuiPlates = ns.ForeverUIPlatesOn()
        -- The game's nameplate settings changed: the Groups warning.
        local conflictsNow = table.concat(ns.Conflicts(), ",") .. #ns.Conflicts(true)
        if now ~= tooltipAtCursor or fuiPlates ~= fuiPlatesOn or conflictsNow ~= conflicts then
            tooltipAtCursor, fuiPlatesOn, conflicts = now, fuiPlates, conflictsNow
            RefreshPage()
        end
    end)


    -- While the settings are popped out, the Options page keeps only the title and description,
    -- with a button under them that opens the window (and closes Options).
    docked = CreateFrame("Frame", nil, panel)
    docked:SetAllPoints()
    docked:Hide()
    local dockedTitle = docked:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    dockedTitle:SetPoint("TOPLEFT", PAGE_LEFT + 4, -16)
    if fontFile and fontSize then dockedTitle:SetFont(fontFile, fontSize - 2, fontFlags) end
    dockedTitle:SetText("Nameplates on Hover (NOH)")
    local dockedDescription = Text(docked, "GameFontHighlight", 0.8, 0.8, 0.8)
    dockedDescription:SetPoint("TOPLEFT", dockedTitle, "BOTTOMLEFT", 0, -8)
    dockedDescription:SetWidth(WIDTH)
    if descFile and descSize then dockedDescription:SetFont(descFile, descSize - 2, descFlags) end
    dockedDescription:SetText(DESCRIPTION)
    -- Why the page is nearly empty, and how to bring the settings back here.
    local dockedNote = Text(docked, "GameFontHighlight", 0.8, 0.8, 0.8)
    dockedNote:SetPoint("TOPLEFT", dockedDescription, "BOTTOMLEFT", 0, -14)
    dockedNote:SetWidth(WIDTH)
    dockedNote:SetJustifyH("LEFT")
    dockedNote:SetText("The settings are in their own window right now. You can move and resize it, "
        .. "so it's easier to see how changes impact what you see. To bring the settings back to "
        .. "this page, open the window and click Dock at its top right.")
    local openWindow = RedButton(docked)
    openWindow:SetSize(100, BUTTON_HEIGHT)
    openWindow:SetPoint("TOPLEFT", dockedNote, "BOTTOMLEFT", 0, -10)
    openWindow:SetText("Open")
    openWindow:SetScript("OnClick", function() ns.ShowWindow() end)

    -- In combat the settings are locked: the window closes (and stays closed until it's opened again),
    -- everything on the page is greyed out under a frame that takes the clicks, and Open is disabled.
    local DOCKED_NOTE = dockedNote:GetText()
    local cover = CreateFrame("Frame", nil, page)
    cover:SetAllPoints()
    cover:SetFrameLevel(page:GetFrameLevel() + 500)
    cover:EnableMouse(true)
    cover:Hide()
    local function Lock(locked)
        ns.inCombat = locked
        if locked then
            HideTooltip()
            if window then window:Hide() end
        end
        cover:SetShown(locked)
        popButton:SetEnabled(not locked)
        openWindow:SetEnabled(not locked)
        dockedNote:SetText(locked and ("|cffff2020" .. LOCKED_NOTE .. "|r") or DOCKED_NOTE)
        RefreshPage()
    end
    local combat = CreateFrame("Frame")
    combat:RegisterEvent("PLAYER_REGEN_DISABLED")
    combat:RegisterEvent("PLAYER_REGEN_ENABLED")
    combat:SetScript("OnEvent", function(_, event) Lock(event == "PLAYER_REGEN_DISABLED") end)
    if InCombatLockdown() then Lock(true) end -- reloaded in combat
    refreshers[#refreshers + 1] = function() minimapToggle.box:SetEnabled(not Locked()) end

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nameplates on Hover")
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
    -- Popped out last time: the page starts in its window (hidden until opened).
    if db.popout then ns.SetPopout(true, true) end
end

---------------------------------------------------------------------------
-- Minimap button
---------------------------------------------------------------------------

-- A standard round minimap button: left-click opens the settings, right-click turns NOH on or
-- off, and dragging moves it round the map's edge. It is a child of the Minimap, so add-ons
-- that gather minimap buttons (ForeverUI's button bar) pick it up; while one holds it, NOH
-- leaves its position alone. /noh minimap shows or hides it.
local MINIMAP_LABEL_SIZE = 8 -- "NOH" has to fit the 20 px disc
local minimapButton

-- Opening the Options window this way also brings up the game Menu, which is left behind when
-- Options closes. So when NOH opened Options, and the Menu wasn't already open before, NOH
-- closes the Menu after Options closes. Opening Options any other way is left alone.
local openedByNOH, menuWasOpen, hookedSettings

local function OpenSettings()
    if not ns.settingsCategory then return end
    -- Popped out: /noh and the minimap button open or close the settings window instead.
    if ns.db.popout then
        if window and window:IsShown() then
            window:Hide()
        elseif Locked() then
            print("|cff66ccffNameplates on Hover:|r settings can't be changed in combat. Open them again when it ends.")
        else
            ns.ShowWindow(true)
        end
        return
    end
    -- Clicked again while NOH's own opening of Options still shows NOH's page: close it, which
    -- closes the Menu too (below).
    local shown = rawget(_G, "SettingsPanel")
    if openedByNOH and shown and shown:IsShown() and panel and panel:IsVisible() then
        if not pcall(HideUIPanel, shown) then shown:Hide() end
        return
    end
    local gameMenu = rawget(_G, "GameMenuFrame")
    -- Options already opened by the player: the Menu behind it is theirs too, so it's left alone.
    local theirs = shown and shown:IsShown() and not openedByNOH
    menuWasOpen = theirs or (gameMenu and gameMenu:IsShown()) or false
    Settings.OpenToCategory(ns.settingsCategory:GetID())
    local settingsPanel = rawget(_G, "SettingsPanel")
    if not settingsPanel then return end
    if not hookedSettings then
        hookedSettings = true
        settingsPanel:HookScript("OnHide", function()
            if not openedByNOH then return end
            openedByNOH = false
            -- A frame later, in case the Menu is shown again only after Options has gone.
            C_Timer.After(0, function()
                local menu = rawget(_G, "GameMenuFrame")
                if not menuWasOpen and menu and menu:IsShown() and not InCombatLockdown() then
                    HideUIPanel(menu)
                end
            end)
        end)
    end
    openedByNOH = settingsPanel:IsShown()
end

---------------------------------------------------------------------------
-- The pop-out window
---------------------------------------------------------------------------

-- The settings in their own window: moved by its top strip, resized from its bottom right
-- corner, closed with its X or Escape. Where it sits and its size are saved (db.window).
local WINDOW_TITLE_HEIGHT = 24
local WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT = 420, 360
-- The widest it gets: where the page stops growing (POPOUT_WIDTH, plus its margins, the scroll bar
-- and the window's edges), so widening it further would only add empty space.
local WINDOW_MAX_WIDTH = POPOUT_WIDTH + PAGE_LEFT + BOX_PAD * 2 + 4 + 30 + 8
local WINDOW_MAX_HEIGHT = 2000
local WINDOW_DEFAULT_WIDTH, WINDOW_DEFAULT_HEIGHT = 660, 640
-- The resize grip in the bottom right corner: dots GRIP_DOT_SIZE px square, GRIP_DOT_STEP px apart,
-- the nearest GRIP_INSET px in from the window's right and bottom edges.
local GRIP_INSET = 9
local GRIP_DOT_SIZE, GRIP_DOT_STEP = 2, 4
local GRIP_HIT_SIZE, GRIP_HIT_INSET = 20, 4 -- the clickable square and how far in it sits
local GRIP_COLOUR = { 0.55, 0.55, 0.55, 0.8 }
local GRIP_COLOUR_LIT = { 0.95, 0.95, 0.95, 1 }

-- Where the Options window's background sits inside its border, in case it can't be measured.
local OPTIONS_BG_INSETS = { 2, -21, -2, 2 } -- left, top, right, bottom
local OPTIONS_FILL = { 0.07, 0.07, 0.08 } -- solid dark under the copied background
local OPTIONS_FILL_INSET = 4 -- how far the fill stays in from the art's sides and bottom
local OPTIONS_ART_SHIFT = 6 -- px the art starts further in on the left, to stay behind the border

-- The game's Options window look on frame: its background texture and its border (a nine-slice
-- layout), copied from SettingsPanel so they match whatever this client draws. False if they
-- can't be read, and then nothing is added.
local function StyleLikeOptions(frame)
    local settingsPanel = rawget(_G, "SettingsPanel")
    local bg = settingsPanel and rawget(settingsPanel, "Bg")
    if not bg or not bg.GetObjectType then return false end
    -- The background may be a texture or a frame holding one.
    local source = bg
    if bg:GetObjectType() ~= "Texture" then
        source = nil
        local regions = { pcall(bg.GetRegions, bg) }
        for i = 2, #regions do
            local region = regions[i]
            if region.GetObjectType and region:GetObjectType() == "Texture" then source = region break end
        end
        if not source then return false end
    end

    local texture = frame:CreateTexture(nil, "BACKGROUND", nil, -7)
    local atlas = source:GetAtlas()
    if atlas then
        texture:SetAtlas(atlas, false)
    else
        local file = source:GetTexture()
        if not file then return false end
        local horiz, vert = source:GetHorizTile(), source:GetVertTile()
        texture:SetTexture(file, horiz and "REPEAT" or nil, vert and "REPEAT" or nil)
        texture:SetHorizTile(horiz)
        texture:SetVertTile(vert)
        texture:SetTexCoord(source:GetTexCoord())
    end
    texture:SetVertexColor(source:GetVertexColor())
    texture:SetAlpha(source:GetAlpha())
    -- The same insets as there, measured if the Options window has been laid out.
    local insets = OPTIONS_BG_INSETS
    local ok, l, t, r, b = pcall(function()
        return source:GetLeft() - settingsPanel:GetLeft(), source:GetTop() - settingsPanel:GetTop(),
            source:GetRight() - settingsPanel:GetRight(), source:GetBottom() - settingsPanel:GetBottom()
    end)
    if ok and l and math.abs(l) < 40 and math.abs(t) < 60 and math.abs(r) < 40 and math.abs(b) < 40 then
        insets = { l, t, r, b }
    end
    -- Never past the fallback insets towards the outside: where the measured art reached the
    -- window's edge, its dark shadow-like rim showed as a line outside the left border.
    insets = { math.max(insets[1], OPTIONS_BG_INSETS[1]), insets[2],
        math.min(insets[3], OPTIONS_BG_INSETS[3]), math.max(insets[4], OPTIONS_BG_INSETS[4]) }
    -- The art's left edge sat past the border's visible left edge, so a strip of it (dark at the
    -- top, fading down with the art's own shading) showed as a line outside the window. Start it
    -- OPTIONS_ART_SHIFT px further in on the left, behind the border.
    insets[1] = insets[1] + OPTIONS_ART_SHIFT
    texture:SetPoint("TOPLEFT", frame, "TOPLEFT", insets[1], insets[2])
    texture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", insets[3], insets[4])
    -- A solid fill under it: the copied art has see-through parts (a stepped patch at the bottom
    -- left, where the Options window has other things over it), which showed the world through.
    local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    fill:SetColorTexture(OPTIONS_FILL[1], OPTIONS_FILL[2], OPTIONS_FILL[3], 1)
    -- Pulled in from the sides and bottom, so it stays under the border: at the art's own edges
    -- it showed as a dark line outside the window's left edge.
    fill:SetPoint("TOPLEFT", texture, "TOPLEFT", OPTIONS_FILL_INSET, 0)
    fill:SetPoint("BOTTOMRIGHT", texture, "BOTTOMRIGHT", -OPTIONS_FILL_INSET, OPTIONS_FILL_INSET)

    local nine = rawget(settingsPanel, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local border = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        border:SetAllPoints()
        border:SetFrameLevel(frame:GetFrameLevel())
        if not pcall(NineSliceUtil.ApplyLayoutByName, border, layoutType) then border:Hide() end
        frame.nohBorder = border
    end
    frame.nohArt, frame.nohFill, frame.nohInsets = texture, fill, insets
    return true
end

-- Temporary (/noh edge): each call hides the next layer of the pop-out's look (art, fill, border,
-- the page), then shows them all again. Says which is hidden and the art's insets.
local edgeStep = 0
function ns.CycleWindowLayers()
    if not window or not window:IsShown() then return "open the pop-out window first." end
    local layers = {
        { "the background art", window.nohArt },
        { "the dark fill", window.nohFill },
        { "the border", window.nohBorder },
        { "the settings page", page },
    }
    edgeStep = edgeStep % (#layers + 1) + 1
    for i, layer in ipairs(layers) do
        if layer[2] then layer[2]:SetShown(i ~= edgeStep) end
    end
    local insets = window.nohInsets
    local where = insets and (" (art insets %.1f, %.1f, %.1f, %.1f)"):format(insets[1], insets[2], insets[3], insets[4]) or ""
    local layer = layers[edgeStep]
    if not layer then return "everything shown again" .. where .. "." end
    if not layer[2] then return layer[1] .. " doesn't exist here; /noh edge again for the next." end
    return "hiding " .. layer[1] .. where .. ". /noh edge again for the next."
end

local function SaveWindow()
    local point, _, relativePoint, x, y = window:GetPoint(1)
    ns.db.window = { point = point, relativePoint = relativePoint, x = x, y = y,
        width = window:GetWidth(), height = window:GetHeight() }
end

-- Escape closes the window while it has focus: from when it opens or is clicked until something
-- else is clicked. The game has no such focus for windows, so clicks are watched
-- (GLOBAL_MOUSE_DOWN). Clicking the game's Menu button takes the focus away first, so the Menu
-- leaves the window open.
-- Out of combat the window takes the Escape key itself, so only it closes. In combat add-ons can't
-- choose which keys to pass on. So while it has focus it's also in the game's list of windows Escape
-- closes: if the key reaches the game after all, it closes the window rather than opening the Menu.
local SetWindowFocus
do
    local focused, passesKeys = false, false
    local watcher = CreateFrame("Frame")

    local function Apply()
        local inCombat = watcher.inCombat or InCombatLockdown()
        if not inCombat then
            passesKeys = pcall(window.SetPropagateKeyboardInput, window, true)
        end
        -- Never listens unless every other key is sure to reach the game.
        local listens = focused and passesKeys and not inCombat
        window:EnableKeyboard(listens)
        local name, listed = window:GetName(), nil
        for i, entry in ipairs(UISpecialFrames) do
            if entry == name then listed = i end
        end
        local wanted = focused
        if wanted and not listed then
            table.insert(UISpecialFrames, name)
        elseif listed and not wanted then
            table.remove(UISpecialFrames, listed)
        end
    end

    function SetWindowFocus(on)
        focused = on
        Apply()
    end

    local function ClickedInWindow()
        local frames = GetMouseFoci and GetMouseFoci() or { GetMouseFocus and GetMouseFocus() or nil }
        local frame = frames[1]
        while frame do
            if frame == window then return true end
            local ok, parent = pcall(frame.GetParent, frame)
            frame = ok and parent or nil
        end
        return false
    end

    watcher:RegisterEvent("GLOBAL_MOUSE_DOWN")
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            watcher.inCombat = true -- sent just before the game locks things
        elseif event == "PLAYER_REGEN_ENABLED" then
            watcher.inCombat = false
        end
        if not window then return end
        if event ~= "GLOBAL_MOUSE_DOWN" then
            Apply()
        elseif window:IsShown() then
            SetWindowFocus(ClickedInWindow())
        end
    end)

    function ns.WindowKeyDown(_, key)
        if key ~= "ESCAPE" or InCombatLockdown() then return end
        window:SetPropagateKeyboardInput(false) -- this press goes no further
        window:Hide()
        -- Back to passing keys on, and no longer listening.
        C_Timer.After(0, function() SetWindowFocus(window:IsShown()) end)
    end
end

local WatchMenu
local function CreateWindow()
    window = CreateFrame("Frame", "NameplatesOnHoverSettingsWindow", UIParent)
    WatchMenu()
    window:SetFrameStrata("DIALOG")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetResizable(true)
    if window.SetResizeBounds then
        window:SetResizeBounds(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT, WINDOW_MAX_WIDTH, WINDOW_MAX_HEIGHT)
    elseif window.SetMinResize then
        window:SetMinResize(WINDOW_MIN_WIDTH, WINDOW_MIN_HEIGHT)
        if window.SetMaxResize then window:SetMaxResize(WINDOW_MAX_WIDTH, WINDOW_MAX_HEIGHT) end
    end
    local saved = ns.db.window
    if type(saved) == "table" and saved.point then
        window:SetPoint(saved.point, UIParent, saved.relativePoint or saved.point, saved.x or 0, saved.y or 0)
        window:SetSize(math.min(WINDOW_MAX_WIDTH, math.max(WINDOW_MIN_WIDTH, saved.width or WINDOW_DEFAULT_WIDTH)),
            math.max(WINDOW_MIN_HEIGHT, saved.height or WINDOW_DEFAULT_HEIGHT))
    else
        window:SetPoint("CENTER")
        window:SetSize(WINDOW_DEFAULT_WIDTH, WINDOW_DEFAULT_HEIGHT)
    end
    -- The Options window's background and border; the tooltip's if those can't be read.
    local styledOk, styled = pcall(StyleLikeOptions, window)
    styled = styledOk and styled
    if not styled then StyleTooltip(window) end
    window:EnableMouse(true) -- clicks don't fall through to the world
    window:Hide()
    window:EnableKeyboard(false) -- until it has focus (SetWindowFocus)
    window:SetScript("OnKeyDown", ns.WindowKeyDown)

    -- The title, centred in the title bar like the game's own windows; on a frame of its own above
    -- the border, so the border's title bar art can't cover it.
    local titleFrame = CreateFrame("Frame", nil, window)
    titleFrame:SetAllPoints()
    titleFrame:SetFrameLevel(window:GetFrameLevel() + 5)
    local title = titleFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", window, "TOP", 0, styled and -5 or -9)
    title:SetText("NOH Settings")

    -- The top strip moves it.
    local strip = CreateFrame("Frame", nil, window)
    strip:SetPoint("TOPLEFT", 4, -4)
    strip:SetPoint("TOPRIGHT", -28, -4)
    strip:SetHeight(WINDOW_TITLE_HEIGHT)
    strip:EnableMouse(true)
    strip:RegisterForDrag("LeftButton")
    strip:SetScript("OnDragStart", function() window:StartMoving() end)
    strip:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        SaveWindow()
    end)

    -- In the Options look, the close button sits where the game's windows put theirs.
    local placed, close = false, nil
    if styled then placed, close = pcall(CreateFrame, "Button", nil, window, "UIPanelCloseButtonDefaultAnchors") end
    if not placed or not close then
        close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
    end
    close:SetScript("OnClick", function() window:Hide() end)

    -- The bottom right corner resizes it: six dots in a triangle (3, 2, 1), flat grey, brighter
    -- while hovered or dragged. The dots sit GRIP_INSET px in from the corner, clear of the
    -- border's inner shadow; the clickable area is bigger than the dots and reaches nearer the
    -- corner, so it stays easy to grab.
    local grip = CreateFrame("Button", nil, window)
    grip:SetSize(GRIP_HIT_SIZE, GRIP_HIT_SIZE)
    grip:SetPoint("BOTTOMRIGHT", -GRIP_HIT_INSET, GRIP_HIT_INSET)
    grip:SetFrameLevel(window:GetFrameLevel() + 20)
    local dots = {}
    local fromEdge = GRIP_INSET - GRIP_HIT_INSET
    for across = 0, 2 do
        for up = 0, 2 - across do
            local dot = grip:CreateTexture(nil, "OVERLAY")
            dot:SetSize(GRIP_DOT_SIZE, GRIP_DOT_SIZE)
            dot:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT",
                -(fromEdge + across * GRIP_DOT_STEP), fromEdge + up * GRIP_DOT_STEP)
            dots[#dots + 1] = dot
        end
    end
    local hovered, sizing = false, false
    local function ColourDots()
        local colour = (hovered or sizing) and GRIP_COLOUR_LIT or GRIP_COLOUR
        for _, dot in ipairs(dots) do dot:SetColorTexture(colour[1], colour[2], colour[3], colour[4]) end
    end
    ColourDots()
    grip:SetScript("OnEnter", function() hovered = true ColourDots() end)
    grip:SetScript("OnLeave", function() hovered = false ColourDots() end)
    grip:SetScript("OnMouseDown", function()
        sizing = true
        ColourDots()
        window:StartSizing("BOTTOMRIGHT")
    end)
    grip:SetScript("OnMouseUp", function()
        sizing = false
        ColourDots()
        window:StopMovingOrSizing()
        SaveWindow()
    end)
end

-- Closes the game's Options window, if it's open.
local function CloseOptions()
    local settingsPanel = rawget(_G, "SettingsPanel")
    if settingsPanel and settingsPanel:IsShown() then
        if not pcall(HideUIPanel, settingsPanel) then settingsPanel:Hide() end
    end
end

-- When the game's Menu is dismissed (or Options, opened from it), the pop-out window comes to the front
-- and gets the focus back, so the next Escape closes it (the user's request). Looked at every frame
-- while the window is open: hooking the Menu's OnHide didn't work in game.
function WatchMenu()
    local function MenuUp()
        for _, name in ipairs({ "GameMenuFrame", "SettingsPanel" }) do
            local frame = rawget(_G, name)
            if frame and frame:IsVisible() then return true end
        end
        return false
    end
    local watcher = CreateFrame("Frame", nil, window)
    local wasUp = false
    watcher:SetScript("OnShow", function() wasUp = MenuUp() end)
    watcher:SetScript("OnUpdate", function()
        local up = MenuUp()
        if up == wasUp then return end
        wasUp = up
        if not up then window:Raise() end
        SetWindowFocus(not up)
    end)
end

-- keepOptions: leave the Options window open if it is (the minimap button and /noh); the Pop Out
-- and Open buttons, on NOH's Options page, close it.
function ns.ShowWindow(keepOptions)
    if not window then CreateWindow() end
    if not keepOptions then CloseOptions() end
    window:Show()
    window:Raise()
    SetWindowFocus(true)
    RefreshPage()
end

-- on: moves the page into the pop-out window and opens it (unless quiet, as on load); off: moves
-- it back into the Options window and opens that on NOH's page.
function ns.SetPopout(on, quiet)
    if not page then return end
    ns.db.popout = on and true or false
    HideTooltip()
    if on then
        if not window then CreateWindow() end
        page:SetParent(window)
        page:ClearAllPoints()
        page:SetPoint("TOPLEFT", window, "TOPLEFT", 4, -WINDOW_TITLE_HEIGHT)
        page:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -4, 4)
        docked:Show()
        if not quiet then ns.ShowWindow() end
    else
        if window then window:Hide() end
        page:SetParent(panel)
        page:ClearAllPoints()
        page:SetAllPoints(panel)
        docked:Hide()
        if not quiet then OpenSettings() end
    end
    page:Show()
    RefreshPage()
end

local function HeldByAnotherAddOn()
    return rawget(minimapButton, "fuiInBar") and true or false
end

-- Round the edge of the map at the saved angle; on a square map, out to the square's edge.
local function PlaceMinimapButton()
    if HeldByAnotherAddOn() then return end
    local angle = math.rad(ns.db.minimap.angle or 225)
    local x, y = math.cos(angle), math.sin(angle)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        local stretch = 1 / math.max(math.abs(x), math.abs(y))
        x, y = x * stretch, y * stretch
    end
    local radius = Minimap:GetWidth() / 2 + 5
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

-- Shown unless hidden with /noh minimap; "NOH" in gold while on, grey while off.
function ns.RefreshMinimapButton()
    if not minimapButton then return end
    minimapButton:SetShown(not ns.db.minimap.hide)
    if ns.db.enabled then
        minimapButton.label:SetTextColor(1, 0.82, 0)
    else
        minimapButton.label:SetTextColor(0.5, 0.5, 0.5)
    end
end

-- The warning icon on the minimap button, shown as long as the settings page's is (ns.Conflicts).
-- Called on Core.lua's glow timer, so it comes and goes with the game's settings.
function ns.RefreshMinimapWarning()
    if not minimapButton then return end
    local conflict = #ns.Conflicts() > 0
    if conflict == minimapButton.warning:IsShown() then return end
    minimapButton.warning:SetShown(conflict)
    if GameTooltip:IsOwned(minimapButton) then minimapButton:GetScript("OnEnter")(minimapButton) end
end

function ns.CreateMinimapButton()
    if minimapButton or not Minimap then return end
    local button = CreateFrame("Button", "NameplatesOnHoverMinimapButton", Minimap)
    minimapButton = button
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    -- The usual minimap button art, with "NOH" in gold for its icon: a dark disc, the letters,
    -- and the gold ring over them. On ForeverUI's square bar the disc becomes the square.
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("TOPLEFT", 7, -5)
    local label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    local fontFile = label:GetFont()
    if fontFile then label:SetFont(fontFile, MINIMAP_LABEL_SIZE, "OUTLINE") end
    label:SetPoint("CENTER", background, "CENTER", 0, 0)
    label:SetText("NOH")
    button.label = label
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetSize(53, 53)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetPoint("TOPLEFT")
    -- A frame of its own, over the ring: ForeverUI's bar hides or restyles a button's own textures.
    local warning = CreateFrame("Frame", nil, button)
    warning:SetSize(14, 14)
    warning:SetPoint("CENTER", background, "TOPRIGHT", -1, -1)
    warning:SetFrameLevel(button:GetFrameLevel() + 5)
    warning:EnableMouse(false)
    local warningArt = warning:CreateTexture(nil, "OVERLAY")
    warningArt:SetAllPoints()
    warningArt:SetTexture(WARNING_TEXTURE) -- as on the settings page
    warning:Hide()
    button.warning = warning

    button:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            NameplatesOnHover_Toggle()
        else
            OpenSettings()
        end
    end)

    -- Dragging: follow the cursor's direction from the map's centre.
    button:SetScript("OnDragStart", function(self)
        if HeldByAnotherAddOn() then return end
        GameTooltip:Hide()
        self:SetScript("OnUpdate", function()
            local mapX, mapY = Minimap:GetCenter()
            local scale = Minimap:GetEffectiveScale()
            local cursorX, cursorY = GetCursorPosition()
            ns.db.minimap.angle = math.deg(math.atan2(cursorY / scale - mapY, cursorX / scale - mapX))
            PlaceMinimapButton()
        end)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)

    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Nameplates on Hover")
        GameTooltip:AddLine(ns.db.enabled and "|cff66ff66On|r" or "|cffff6666Off|r")
        local conflicts = ns.Conflicts()
        if #conflicts > 0 then
            GameTooltip:AddLine("Group Focus can't work. Turned off in the game's options: "
                .. table.concat(conflicts, ", ") .. ". Open settings and click Fix Now.", 1, 0.125, 0.125, true)
        end
        GameTooltip:AddLine("Left-click: open or close settings", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: turn on or off", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Drag: move round the map", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceMinimapButton()
    ns.RefreshMinimapButton()
    ns.RefreshMinimapWarning()
end

-- /noh results: the last /noh probe's full results in a window, without a /reload. The text can
-- be copied (it opens with everything selected, so Ctrl+C is enough) but not changed. Esc or the X
-- closes it.
local RESULTS_WIDTH, RESULTS_HEIGHT, RESULTS_PAD = 480, 280, 10
local resultsWindow

-- The window is shared: it shows any read-only, copyable text with a title (the Testers box's
-- Report a Problem uses it too). clear: optional { tooltip = "...", run = function } for a Clear
-- button; run throws away what the text came from, then the text area is emptied.
-- instructions: optional text shown under the title, above the copyable text (the window grows
-- to fit it).
local INSTRUCTIONS_GAP = 8
local function ShowCopyWindow(titleText, text, clear, instructions)
    if not resultsWindow then
        local window = CreateFrame("Frame", "NameplatesOnHoverResults", UIParent)
        window:SetSize(RESULTS_WIDTH, RESULTS_HEIGHT)
        window:SetPoint("CENTER")
        -- Above the pop-out window (DIALOG) and the Options window, so it never ends up behind them
        -- (the user's request, 2026-12-18). NOH's tooltips (TOOLTIP) still show above it.
        window:SetFrameStrata("FULLSCREEN_DIALOG")
        window:SetToplevel(true)
        window:SetMovable(true)
        window:EnableMouse(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", window.StopMovingOrSizing)
        window:SetClampedToScreen(true)
        StyleTooltip(window)
        tinsert(UISpecialFrames, "NameplatesOnHoverResults") -- Esc closes it

        local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", RESULTS_PAD, -RESULTS_PAD)
        window.title = title
        -- In the blue of the tooltips' body text and the page's notes (the user's request).
        local help = Text(window, "GameFontHighlightSmall", BLUE[1], BLUE[2], BLUE[3])
        help:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -INSTRUCTIONS_GAP)
        help:SetWidth(RESULTS_WIDTH - 2 * RESULTS_PAD)
        window.help = help
        local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)
        -- Clear at the bottom right, with the text area ending above it. (A plain Close button there
        -- was added and removed on 2026-12-18: the X is enough. It had only been missed because the
        -- window sat behind the pop-out. Clear was briefly "Clear and Close".)
        local clearButton = RedButton(window)
        clearButton:SetText("Clear")
        clearButton:SetSize(clearButton:GetFontString():GetStringWidth() + 24, BUTTON_HEIGHT)
        clearButton:SetPoint("BOTTOMRIGHT", -RESULTS_PAD, RESULTS_PAD)
        -- Empties the text area too, so it's plain that everything is gone (the user's request).
        clearButton:SetScript("OnClick", function()
            HideTooltip()
            if window.clear then window.clear.run() end
            window.text = ""
            window.box:SetText("")
        end)
        clearButton:SetScript("OnEnter", function(self)
            if window.clear then ShowTooltip(self, "Clear", window.clear.tooltip) end
        end)
        clearButton:SetScript("OnLeave", HideTooltip)
        window:HookScript("OnHide", HideTooltip)
        window.clearButton = clearButton

        local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("BOTTOMRIGHT", -(RESULTS_PAD + 22), RESULTS_PAD + BUTTON_HEIGHT + 8)
        window.scroll = scroll -- its top is set on each show, under the instructions if any
        -- A black background behind the report text (the user's request), a little bigger than the
        -- text area, on its own layer between the window's border and the text.
        local textBackground = CreateFrame("Frame", nil, window)
        textBackground:SetPoint("TOPLEFT", scroll, "TOPLEFT", -4, 4)
        textBackground:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 4, -4)
        textBackground:SetFrameLevel(window:GetFrameLevel() + 2)
        local black = textBackground:CreateTexture(nil, "BACKGROUND")
        black:SetAllPoints()
        black:SetColorTexture(0, 0, 0, 1)
        scroll:SetFrameLevel(window:GetFrameLevel() + 3)
        local box = CreateFrame("EditBox", nil, scroll)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(GameFontHighlightSmall)
        local _, size = box:GetFont()
        box:SetSpacing((size or 10) * (LINE_HEIGHT - 1))
        box:SetWidth(RESULTS_WIDTH - 2 * RESULTS_PAD - 22)
        box:SetScript("OnEscapePressed", function() window:Hide() end)
        -- Read only: typing puts the results straight back.
        box:SetScript("OnTextChanged", function(self, userInput)
            if userInput then self:SetText(window.text or "") end
        end)
        scroll:SetScrollChild(box)
        window.box = box
        resultsWindow = window
    end
    resultsWindow.title:SetText(titleText)
    local help, scroll = resultsWindow.help, resultsWindow.scroll
    help:SetText(instructions or "")
    help:SetShown(instructions ~= nil)
    local helpHeight = instructions and (help:GetStringHeight() + INSTRUCTIONS_GAP) or 0
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", RESULTS_PAD, -(RESULTS_PAD + 22 + helpHeight))
    scroll:SetPoint("BOTTOMRIGHT", -(RESULTS_PAD + 22), RESULTS_PAD + BUTTON_HEIGHT + 8)
    resultsWindow:SetHeight(RESULTS_HEIGHT + helpHeight)
    resultsWindow.clear = clear
    resultsWindow.clearButton:SetShown(clear ~= nil)
    resultsWindow.text = text
    resultsWindow.box:SetText(resultsWindow.text)
    resultsWindow.box:SetCursorPosition(0)
    resultsWindow:Show()
    -- Selected from the start, ready for Ctrl+C. A frame later, so the chat box closing after a
    -- slash command doesn't take the focus back.
    C_Timer.After(0, function()
        if not resultsWindow:IsShown() then return end
        resultsWindow.box:SetFocus()
        resultsWindow.box:HighlightText()
    end)
end
ns.ShowCopyWindow = ShowCopyWindow

local NO_PROBE_RESULTS = "No probe results yet. Run /noh probe first."
local function ShowResults()
    local lines = ns.db and ns.db.probeResult
    ShowCopyWindow("NOH Probe Results", type(lines) == "table" and table.concat(lines, "\n") or NO_PROBE_RESULTS, {
        tooltip = "Forget these probe results.",
        run = function()
            ns.db.probeResult = nil
        end,
    })
end
ns.ShowResults = ShowResults -- /noh probe -r opens it when the probe finishes

SLASH_NAMEPLATEONHOVER1 = "/noh"
SLASH_NAMEPLATEONHOVER2 = "/nameplateonhover"
SlashCmdList.NAMEPLATEONHOVER = function(msg)
    local options
    msg, options = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    msg, options = msg or "", options or ""
    if msg == "debug" then
        ns.Debug()
    elseif msg == "reset" then
        if Locked() then
            print("|cff66ccffNameplates on Hover:|r settings can't be changed in combat. Try again when it ends.")
            return
        end
        -- Back to the defaults a first-time user gets: the saved settings are dropped, and the
        -- reload writes nothing back, so the next load starts fresh. That erases the recorded
        -- plate and probe results too. The one thing kept is a probe's unfinished restore (it
        -- can't put the game's settings back in combat), so the next load still does it.
        ns.RestoreProbeSettings()
        ns.RestoreOldSettings()
        ns.ForgetTurnedOn()
        -- Game settings NOH couldn't put back yet (in combat) are kept, so the next load does it.
        local probeRestore = ns.db and ns.db.probeRestore
        local trackerRestore = ns.db and ns.db.trackerRestore
        NameplatesOnHoverDB = (probeRestore or trackerRestore)
            and { probeRestore = probeRestore, trackerRestore = trackerRestore } or nil
        ReloadUI()
    elseif msg == "dumpplate" then
        -- Say so if it fails, rather than failing silently.
        local ok, err = pcall(ns.DumpPlate)
        if not ok then
            ns.KeepError("dumpplate failed: " .. tostring(err)) -- for Report a Problem
            print("|cff66ccffNameplates on Hover:|r |cffff6666dumpplate failed:|r " .. tostring(err))
        end
    elseif msg == "results" then
        ShowResults()
    elseif msg == "probe" then
        local showResults = options == "-r" -- open the results window when it finishes
        local ok, err = pcall(ns.Probe, showResults)
        if not ok then
            ns.KeepError("probe failed: " .. tostring(err)) -- for Report a Problem
            -- The error goes to disk after /reload, so it can be read without copying it out of chat.
            if ns.db then ns.db.probeResult = { date("%Y-%m-%d %H:%M:%S"), "probe failed: " .. tostring(err) } end
            print("|cff66ccffNameplates on Hover:|r |cffff6666probe failed.|r /noh results shows the error;"
                .. " /reload writes it to disk.")
            if showResults then ShowResults() end
        end
    elseif msg == "glow" then
        -- /noh glow 8: up to 8 (5 without a number) random friendly players with a plate on screen sparkle in the settings page
        -- preview's colours, to try the look out. /noh glow again turns it off.
        local number = tonumber(options:match("^%d+$"))
        if options ~= "" and not number then
            print("|cff66ccffNameplates on Hover:|r use a whole number, such as /noh glow 5.")
            return
        end
        local on, count, wanted = ns.ToggleTestSparkle(number)
        if on then
            print("|cff66ccffNameplates on Hover:|r "
                .. (not ns.db.enabled and "test glow on, but NOH is off, so nothing glows until /noh on."
                    or not ns.PreviewSparkleColors() and "test glow on, but no group's glow is on in /noh."
                    or count == 0 and "test glow on, but no friendly player's nameplate is on screen yet."
                    or ("test glow on for %d of the %d friendly players asked for."):format(count, wanted))
                .. " /noh glow again turns it off.")
        else
            print("|cff66ccffNameplates on Hover:|r test sparkles off.")
        end
    elseif msg == "edge" then
        -- Temporary: hides one layer of the pop-out's look at a time, to find what draws the dark
        -- line outside its left edge.
        print("|cff66ccffNameplates on Hover:|r " .. ns.CycleWindowLayers())
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        ns.RefreshMinimapButton()
        RefreshPage() -- the Minimap Button checkbox, if the page is open
        print("|cff66ccffNameplates on Hover:|r minimap button "
            .. (ns.db.minimap.hide and "hidden. /noh minimap brings it back." or "shown."))
    elseif msg == "toggle" or msg == "on" or msg == "off" then
        if msg == "toggle" then
            NameplatesOnHover_Toggle()
        else
            ns.SetEnabled(msg == "on")
            print("|cff66ccffNameplates on Hover:|r " .. (msg == "on" and "|cff66ff66on|r" or "|cffff6666off|r"))
        end
    else
        OpenSettings()
    end
end
