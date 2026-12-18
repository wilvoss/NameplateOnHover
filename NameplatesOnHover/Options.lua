--[[  ]]local ADDON_NAME, ns = ...

-- A hand-built settings page (a "canvas" in the game's Settings panel), so the on/off switch
-- can sit on its own at the top with its state spelled out.

local WIDTH = 560          -- widest the boxes' contents get in the Options window
local POPOUT_WIDTH = 1200  -- and in the pop-out window, which they fill as it is resized
local MIN_WIDTH = 260      -- narrowest
local TWO_COLUMNS_MIN = 480 -- below this, columns stack into one
-- Spacing is kept tight so the whole page fits the Options window without scrolling.
local GAP = 2               -- between rows
local BOX_PAD = 12
local PLAIN_PAD = 4         -- above and below the rows of a box with no border
local BOX_GAP = 10
local BOX_BG_INSET = 3      -- the box background stops this far inside the border's outer edge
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
local SHADOW_ROWS = 6         -- px, the shadow under the top line
local SHADOW_ALPHA = 0.45     -- its darkness right under the line
local SHADOW_TAPER = 24       -- px over which its ends fade in, at the top
local SHADOW_TAPER_STEP = 10  -- and that much more on each row down, so it narrows

-- Shows the top line while there's more above to scroll back to, and the bottom one while there's
-- more below.
local function UpdateScrollRules()
    if not scrollRules then return end
    local offset = tonumber(scroll:GetVerticalScroll()) or 0
    local range = tonumber(scroll:GetVerticalScrollRange()) or 0
    scrollRules.top:SetShown(offset > 0.5)
    scrollRules.shadow:SetShown(offset > 0.5)
    scrollRules.bottom:SetShown(range - offset > 0.5)
end

-- Names shown in the game's Key Bindings screen (Bindings.xml).
BINDING_HEADER_NAMEPLATEONHOVER = "Nameplates on Hover (NOH)"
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
    local yScroll = -4
    -- Places a box at the given spot and width; returns its height.
    local function PlaceBox(box, x, y, frameWidth)
        box.frame:ClearAllPoints()
        box.frame:SetPoint("TOPLEFT", box.container, "TOPLEFT", x, y)
        box.frame:SetWidth(frameWidth)
        local padY = box.plain and PLAIN_PAD or BOX_PAD
        local padX = box.padX or (box.plain and 0 or BOX_PAD)
        local height = Stack(box.rows, box.frame, padX, -padY, frameWidth - padX * 2)
            + padY * 2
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
    content:SetSize(PAGE_LEFT + boxWidth + 4, -yScroll + 4)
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

-- Everything under the description is greyed out and unclickable while the add-on is off.
local function PageEnabled()
    return ns.db.enabled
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
-- stays put to the left of the section its control belongs to, with its top level with the
-- control's top. Every tooltip has the same width.
local BODY_FONT = "GameTooltipText" -- the body text's font object
local BODY_GAP = 4                  -- between the title and the body (the game's 2, plus 2)
local TOOLTIP_PAD = 10              -- inside the border, as in the game's tooltip
local TOOLTIP_GAP = 4               -- between the tooltip and the section
local BLUE = { 0, 0x77 / 255, 1 }   -- #0077FF
local BLUE_CODE = "|cff0077ff"
local MODIFIER_TITLE = "Modifier Keys"
local MODIFIER_HELP = "Hold the selected keys to see nameplates on hover. With none selected, "
    .. "hovering is enough."
local ownTooltip
local standardWidth

-- The width the game's own tooltip gives the Modifier Keys text, plus 4 px, then 20% wider.
-- Measured once, with a hidden game tooltip.
local function StandardWidth()
    if standardWidth then return standardWidth end
    local measure = CreateFrame("GameTooltip", nil, UIParent, "GameTooltipTemplate")
    measure:SetOwner(UIParent, "ANCHOR_NONE")
    measure:SetText(MODIFIER_TITLE)
    measure:AddLine(MODIFIER_HELP, 1, 1, 1, true)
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

local function ShowTooltip(owner, section, title, text)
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
        local _, size = body:GetFont()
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
    -- How far the control's top is below the section's, in the tooltip's own scale.
    local drop = (owner:GetTop() - section:GetTop()) * owner:GetEffectiveScale()
        / ownTooltip:GetEffectiveScale()
    ownTooltip:SetPoint("TOPRIGHT", section, "TOPLEFT", -TOOLTIP_GAP, drop)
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

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

-- A checkbox with its label, and an optional line of smaller text under it.
-- available: optional function; while it returns false the checkbox is greyed out and
-- unclickable, but still shows its own tick.
local function AddCheckbox(label, note, get, set, font, tooltip, available)
    local row = AddRow(28)
    local section = currentBox.frame -- its tooltip shows to the left of this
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
        text:SetWidth(width - 32)
        small:SetWidth(width - 40)
        ShowNote()
        emptyRight = math.max(0, width - 30 - text:GetStringWidth())
        row:SetHitRectInsets(0, emptyRight, 0, 0)
    end

    -- The checkbox and its label act as one toggle: clicking the label clicks the box, hovering
    -- either lights the box, and the optional tooltip shows for both.
    local function Enter()
        if box:IsEnabled() then box:LockHighlight() end
        if tooltip then ShowTooltip(row, section, label, tooltip) end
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

local function AddHeader(label, description)
    local row = AddRow(24)
    local text = Text(row, "GameFontNormal")
    -- 1 point bigger than the game's normal font.
    local fontFile, fontSize, fontFlags = text:GetFont()
    if fontFile and fontSize then text:SetFont(fontFile, fontSize + 1, fontFlags) end
    text:SetPoint("BOTTOMLEFT", 0, 4)
    text:SetText(label)
    local SetTextEnabled = Greyable(text)
    refreshers[#refreshers + 1] = function() SetTextEnabled(PageEnabled()) end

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
            SetNoteEnabled(PageEnabled())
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

-- "Modifier Keys:" (gold, like a section title) followed by Shift, Ctl and Alt on one
-- line. All ticked keys must be held together. Returns the row and how wide the keys are.
local function AddModifierToggles()
    local db = ns.db
    local row = AddRow(28)
    local section = currentBox.frame -- its tooltip shows to the left of this
    local text = Text(row, "GameFontNormal")
    text:SetPoint("LEFT", row, "TOPLEFT", 0, -14) -- centred in the first line, if the row grows
    text:SetWordWrap(false)
    text:SetText("Modifier Keys:")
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

    -- Explains the keys. Shows on hovering any part of the control (the label, any key or the
    -- space between), even while it's greyed out. The hover area sits under the keys, so they
    -- still take their own clicks.
    local group = CreateFrame("Frame", nil, row)
    group:SetFrameLevel(row:GetFrameLevel())
    group:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
    group:SetPoint("BOTTOMRIGHT", previous, "BOTTOMRIGHT", 0, -1) -- the keys are 2 px shorter
    local function ShowHelp()
        ShowTooltip(group, section, MODIFIER_TITLE, MODIFIER_HELP)
    end
    local function HideHelp()
        if group:IsMouseOver() then return end
        HideTooltip()
    end
    group:EnableMouse(true)
    group:SetScript("OnEnter", ShowHelp)
    group:SetScript("OnLeave", HideHelp)
    for _, toggle in ipairs(toggles) do
        toggle.box:SetMotionScriptsWhileDisabled(true)
        for _, part in ipairs({ toggle, toggle.box }) do
            part:HookScript("OnEnter", ShowHelp)
            part:HookScript("OnLeave", HideHelp)
        end
    end

    refreshers[#refreshers + 1] = function()
        SetTextEnabled(PageEnabled())
        for _, toggle in ipairs(toggles) do toggle.SetToggleEnabled(PageEnabled()) end
    end
    return row, keysWidth
end

-- A group's sparkle switch: a little cluster of stars (like the sparkles emoji, which the game's
-- fonts can't draw) at the far right of the group's row, shown while the group is ticked. In the
-- group's sparkle colour while on. While off they look pressed into the page: very dark, shading
-- lighter towards the bottom of each star (lit from below, inside the star only), so they can't be
-- mistaken for a pale colour like the party blue.
-- While on, the group's checkbox glows in that colour too.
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
-- The checkbox's glow while on: light round the outside of the box only, never inside it. Strips
-- along each side fade from BOX_GLOW_ALPHA at the box's edge to nothing BOX_GLOW_RADIUS px out, and
-- a quarter of a soft round glow fills each corner. The checkbox art has empty space round the box
-- it draws; BOX_ART_INSET is how far in from the art's edge the drawn box starts.
local BOX_GLOW_RADIUS = 5
local BOX_GLOW_ALPHA = 0.8
local BOX_ART_INSET = 5
local GLOW_TEXTURE = "Interface\\GLUES\\Models\\UI_Draenei\\GenericGlow64"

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

-- The glow round the checkbox's box, in color: hidden textures, shown while the sparkle is on.
local function BoxGlow(box, color)
    local normal = box:GetNormalTexture() or box
    local r, g, b, a = color[1], color[2], color[3], BOX_GLOW_ALPHA
    local lit, dark = CreateColor(r, g, b, a), CreateColor(r, g, b, 0)

    -- The drawn box: what the glow goes round.
    local inner = box:CreateTexture(nil, "BACKGROUND")
    inner:SetPoint("TOPLEFT", normal, "TOPLEFT", BOX_ART_INSET, -BOX_ART_INSET)
    inner:SetPoint("BOTTOMRIGHT", normal, "BOTTOMRIGHT", -BOX_ART_INSET, BOX_ART_INSET)
    inner:SetColorTexture(0, 0, 0, 0)

    local glow = {}
    local function Piece()
        local texture = box:CreateTexture(nil, "BACKGROUND")
        texture:SetBlendMode("ADD") -- brightens what it covers, so it reads as light
        texture:Hide()
        glow[#glow + 1] = texture
        return texture
    end

    -- The sides. For VERTICAL the first colour is the bottom; for HORIZONTAL, the left.
    local sides = {
        { "BOTTOMLEFT", "TOPLEFT", "BOTTOMRIGHT", "TOPRIGHT", "VERTICAL", lit, dark },      -- top
        { "TOPLEFT", "BOTTOMLEFT", "TOPRIGHT", "BOTTOMRIGHT", "VERTICAL", dark, lit },      -- bottom
        { "TOPRIGHT", "TOPLEFT", "BOTTOMRIGHT", "BOTTOMLEFT", "HORIZONTAL", dark, lit },    -- left
        { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "HORIZONTAL", lit, dark },    -- right
    }
    for _, side in ipairs(sides) do
        local strip = Piece()
        strip:SetColorTexture(1, 1, 1, 1)
        strip:SetPoint(side[1], inner, side[2])
        strip:SetPoint(side[3], inner, side[4])
        if side[5] == "VERTICAL" then strip:SetHeight(BOX_GLOW_RADIUS) else strip:SetWidth(BOX_GLOW_RADIUS) end
        if not pcall(strip.SetGradient, strip, side[5], side[6], side[7]) then
            strip:SetColorTexture(r, g, b, a / 3) -- no gradients on this client: a flat, fainter band
        end
    end

    -- The corners: the quarter of the round glow whose bright point touches the box's corner.
    local corners = {
        { "BOTTOMRIGHT", "TOPLEFT", 0, 0.5, 0, 0.5 },
        { "BOTTOMLEFT", "TOPRIGHT", 0.5, 1, 0, 0.5 },
        { "TOPRIGHT", "BOTTOMLEFT", 0, 0.5, 0.5, 1 },
        { "TOPLEFT", "BOTTOMRIGHT", 0.5, 1, 0.5, 1 },
    }
    for _, corner in ipairs(corners) do
        local piece = Piece()
        piece:SetTexture(GLOW_TEXTURE)
        piece:SetTexCoord(corner[3], corner[4], corner[5], corner[6])
        piece:SetSize(BOX_GLOW_RADIUS, BOX_GLOW_RADIUS)
        piece:SetPoint(corner[1], inner, corner[2])
        piece:SetVertexColor(r, g, b, a)
    end
    return glow
end

local function AddSparkleToggle(row, info)
    local db = ns.db
    local section = currentBox.frame
    local button = CreateFrame("Button", nil, row)
    button:SetSize(24, 22)
    button:SetPoint("RIGHT", row, "TOPRIGHT", -2, -13) -- level with the checkbox
    button:SetMotionScriptsWhileDisabled(true)
    local stars = {}
    for _, s in ipairs(STARS) do stars[#stars + 1] = Star(button, s[1], s[2], s[3]) end
    local glow = BoxGlow(row.box, info.sparkle)

    local function Paint()
        local ticked = db.relationships[info.key] and true or false
        local on = ticked and db.sparkles[info.key] and PageEnabled()
        button:SetShown(ticked)
        local hovered = button:IsEnabled() and button:IsMouseOver()
        if on then
            local bright = hovered and 1.15 or 1
            local r, g, b = info.sparkle[1] * bright, info.sparkle[2] * bright, info.sparkle[3] * bright
            for _, star in ipairs(stars) do
                star:SetVertexColor(math.min(1, r), math.min(1, g), math.min(1, b))
            end
        else
            local shade = PageEnabled() and STAR_OFF or STAR_DISABLED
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
        for _, copy in ipairs(glow) do copy:SetShown(on) end
    end
    button:SetScript("OnClick", function()
        ns.SetSparkle(info.key, not db.sparkles[info.key])
        ns.Refresh()
        RefreshPage()
    end)
    button:SetScript("OnEnter", function(self)
        Paint()
        ShowTooltip(self, section, info.sparkleTitle, info.sparkleTooltip)
    end)
    button:SetScript("OnLeave", function()
        Paint()
        HideTooltip()
    end)
    refreshers[#refreshers + 1] = function()
        button:SetEnabled(PageEnabled())
        Paint()
    end
    Paint()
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
local CARD_SLIDERS_HEIGHT = CARD_SLIDER_PAD * 2 + CARD_SLIDER_ROW * #GLOW_SLIDERS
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
            end
        end)
        refreshers[#refreshers + 1] = function()
            local enabled = PageEnabled()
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

-- The colours the previews sparkle in, or nil for none (see ns.PreviewSparkleColors in Core.lua):
-- with no group ticked with its sparkle on, the previews show no sparkle.
local function PreviewColors() return ns.PreviewSparkleColors() end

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
    for _, style in ipairs(ns.SPARKLE_STYLES) do reach = math.max(reach, ns.SparkleReach(style.key)) end
    local edge = 2 * (reach + PREVIEW_MARGIN)
    return plateWidth + edge, plateHeight + edge / 2
end
local CHOSEN_BORDER = BLUE -- the tooltips' body text blue (was the game's gold)

local function AddStylePicker()
    local db = ns.db
    local plateWidth, plateHeight = 150, 28 -- the sample's size, until it has been drawn
    -- Space under the description to match the other boxes, where the checkbox art leaves about
    -- 5 px empty above each box (BOX_ART_INSET): 3 px plus the usual 2 px gap between rows.
    AddRow(3)
    local row = AddRow(select(2, PreviewCardSize(plateWidth, plateHeight)) + CARD_SLIDERS_HEIGHT)
    local cards = {}
    for _, style in ipairs(ns.SPARKLE_STYLES) do
        local card = CreateFrame("Frame", nil, row)
        local bg = card:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        -- A 1 px border, shown on the chosen look.
        local edges = {}
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
                { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
            local edge = card:CreateTexture(nil, "BORDER")
            edge:SetPoint(side[1])
            edge:SetPoint(side[2])
            if side[1]:sub(1, 3) == side[2]:sub(1, 3) then edge:SetHeight(1) else edge:SetWidth(1) end
            edge:SetColorTexture(CHOSEN_BORDER[1], CHOSEN_BORDER[2], CHOSEN_BORDER[3], 0.8)
            edges[#edges + 1] = edge
        end

        -- The sample plate, in the middle of the card's top part (its sliders below).
        -- The look's name, top left.
        local title = Text(card, "GameFontHighlight") -- white
        local titleFont, titleSize, titleFlags = title:GetFont()
        if titleFont and titleSize then title:SetFont(titleFont, titleSize + 1, titleFlags) end
        title:SetPoint("TOPLEFT", CARD_INSET, -6)
        title:SetPoint("RIGHT", card, "RIGHT", -CARD_INSET, 0)
        title:SetJustifyH("LEFT")
        title:SetWordWrap(false)
        title:SetText(style.label)
        local SetTitleEnabled = Greyable(title)
        local stage = CreateFrame("Frame", nil, card)
        stage:SetPoint("TOPLEFT")
        stage:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", 0, CARD_SLIDERS_HEIGHT)
        local sample = ns.NewPreviewPlate(stage)
        card.FitSliders = AddCardSliders(card, style.key)
        local sparkle = ns.NewSparkle(card, style.key)
        sparkle:SetFrameLevel(card:GetFrameLevel() + 10) -- over the sample plate (Flames draw on top)

        local function Paint()
            local chosen = db.sparkleStyle == style.key
            local hovered = PageEnabled() and card:IsMouseOver()
            bg:SetColorTexture(1, 1, 1, chosen and 0.08 or (hovered and 0.06 or 0.03))
            for _, edge in ipairs(edges) do edge:SetShown(chosen and PageEnabled()) end
        end
        card:EnableMouse(true)
        card:SetScript("OnEnter", Paint)
        card:SetScript("OnLeave", Paint)
        card:SetScript("OnMouseUp", function(_, button)
            if button == "LeftButton" and PageEnabled() and db.sparkleStyle ~= style.key then
                db.sparkleStyle = style.key
                ns.Refresh()
                RefreshPage()
            end
        end)
        cards[#cards + 1] = card
        refreshers[#refreshers + 1] = function()
            Paint()
            SetTitleEnabled(PageEnabled())
            -- Guarded: a failure here would stop the rest of the page laying itself out.
            local ok, region, bar, width, height = pcall(sample.Refresh, sample)
            if ok and width and height and width > 0 and height > 0 then plateWidth, plateHeight = width, height end
            local colors = ok and region and PreviewColors()
            if colors then sparkle:Cover(region, colors, nil, bar) end
            sparkle:SetShown(colors and true or false)
            sparkle.alphaScale = PageEnabled() and 1 or 0.35 -- times the Intensity slider's
        end
    end
    -- As many cards to a line as fit without a glow running past its card's sides; the rest wrap
    -- onto more lines.
    row.OnWidth = function(width)
        local fullWidth, cardHeight = PreviewCardSize(plateWidth, plateHeight)
        cardHeight = cardHeight + CARD_SLIDERS_HEIGHT
        local minWidth = fullWidth * PREVIEW_NARROWEST
        local columns = math.floor((width + PREVIEW_GAP) / (minWidth + PREVIEW_GAP))
        columns = math.max(1, math.min(#cards, columns))
        local lines = math.ceil(#cards / columns)
        columns = math.ceil(#cards / lines) -- evened out: 2 and 2 rather than 3 and 1
        local cardWidth = (width - PREVIEW_GAP * (columns - 1)) / columns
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
    local DESCRIPTION = "Hover over a unit to reveal its nameplate right next to your cursor "
        .. "(ForeverUI compatible)."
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
        description:SetText(ns.ForeverUITooltipAtCursor()
            and (DESCRIPTION .. " " .. BLUE_CODE .. FOREVERUI_NOTE .. "|r") or DESCRIPTION)
    end
    header = { description = description, on = on, indent = indent }

    -- Top right: Pop Out moves the settings into their own window (and closes Options); in that
    -- window it reads Dock and moves them back. RefreshPage places it and sets its text.
    local popButton = CreateFrame("Button", nil, fixed, "UIPanelButtonTemplate")
    popButton:SetSize(90, 22)
    popButton:SetText("Pop Out")
    popButton:SetScript("OnClick", function() ns.SetPopout(not db.popout) end)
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
        end, false, "GameFontNormal") -- gold, like "Modifier Keys:"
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
    AddHeader("Reveal For", "Select which units get a nameplate on hover.")
    local TypeColumn = AddColumns()
    for _, info in ipairs(ns.CATEGORIES) do
        TypeColumn(info.key:find("^enemy") and 2 or 1)
        AddCheckbox(info.label, nil,
            function() return db.categories[info.key] end,
            function(on) db.categories[info.key] = on end)
    end
    TypeColumn(nil)

    -- "Groups" (left) and "Ignored" (right), each in its own box.
    -- These add to the unit types above: a ticked group shows even if its type is unticked.
    StartBox()
    local revealHeader = AddHeader("Groups", function()
        -- With Always Show on, in the ForeverUI note's blue (but grey with the rest of the page).
        if db.revealAlways then
            local text = "Nearby members of the selected group will be displayed all of the time."
            return PageEnabled() and (BLUE_CODE .. text .. "|r") or text
        end
        return "Nearby members of the selected group will all reveal their nameplate when hovering "
            .. "over one member."
    end)
    -- "Always Show", at the right end of the title row: one choice for every group. Off,
    -- hovering a member shows every nearby member's nameplate; on, nearby members always have
    -- theirs.
    local alwaysShow = InlineToggle(revealHeader, "Always Show",
        function() return db.revealAlways end,
        function(on) db.revealAlways = on end)
    alwaysShow:SetPoint("RIGHT", revealHeader, "BOTTOMRIGHT", 0, 10) -- level with the title
    -- Greyed out while no group is ticked.
    refreshers[#refreshers + 1] = function()
        local anyTicked = false
        for _, info in ipairs(ns.RELATIONSHIPS) do
            if db.relationships[info.key] then anyTicked = true end
        end
        alwaysShow.SetToggleEnabled(PageEnabled() and anyTicked)
    end
    for _, info in ipairs(ns.RELATIONSHIPS) do
        -- Group and Raid Subgroup: ticking either unticks the other, and its label is struck
        -- through while the other is ticked.
        local partner
        for _, other in ipairs(ns.RELATIONSHIPS) do
            if other.coveredBy == info.key then partner = other.key end
        end
        partner = info.coveredBy or partner
        local row = AddCheckbox(info.label, nil,
            function() return db.relationships[info.key] end,
            function(on)
                db.relationships[info.key] = on
                if on and partner then db.relationships[partner] = false end
            end,
            nil, info.tooltip)
        if info.sparkle then AddSparkleToggle(row, info) end
        if partner then
            local strike = row:CreateTexture(nil, "OVERLAY")
            strike:SetHeight(1)
            strike:SetPoint("LEFT", row.text, "LEFT", -1, 0)
            refreshers[#refreshers + 1] = function()
                local struck = db.relationships[partner] and true or false
                strike:SetShown(struck)
                if struck then
                    strike:SetWidth(math.min(row.text:GetStringWidth(), row.text:GetWidth()) + 2)
                    strike:SetColorTexture(row.text:GetTextColor())
                end
            end
        end
    end

    StartPartnerBox()
    AddHeader("Ignored", "Units in selected places never show nameplates on hover.")
    AddCheckbox("Raids", nil,
        function() return db.disableInRaid end,
        function(on) db.disableInRaid = on end)
    AddCheckbox("Dungeons", nil,
        function() return db.disableInDungeon end,
        function(on) db.disableInDungeon = on end)
    AddCheckbox("Towns", nil,
        function() return db.disableInTown end,
        function(on) db.disableInTown = on end)
    AddCheckbox("Combat", nil,
        function() return db.disableInCombat end,
        function(on) db.disableInCombat = on end)

    -- Which box wins when both apply (a ticked person, hovered in a ticked place): just under
    -- the two boxes, outside any border, indented in line with their contents.
    StartBox(true)
    currentBox.padX = BOX_PAD
    currentBox.tuck = BOX_GAP - 4 -- 4 px below the boxes instead of the usual gap
    local priority = AddRow(28)
    local section = currentBox.frame -- its tooltip shows to the left of this
    local priorityGroup = CreateFrame("Frame", nil, priority)
    priorityGroup:SetPoint("LEFT")
    local priorityLabel = Text(priorityGroup, "GameFontNormal")
    priorityLabel:SetPoint("LEFT", 0, 0)
    priorityLabel:SetWordWrap(false)
    priorityLabel:SetText("Override Behavior:")
    local peopleWin = InlineToggle(priorityGroup, "People Win",
        function() return db.peopleWin end,
        function() db.peopleWin = true end, true)
    peopleWin:SetPoint("LEFT", priorityLabel, "RIGHT", 10, 0)
    local placesWin = InlineToggle(priorityGroup, "Places Win",
        function() return not db.peopleWin end,
        function() db.peopleWin = false end, true)
    placesWin:SetPoint("LEFT", peopleWin, "RIGHT", 14, 0)
    -- Explains the choice. Shows on hovering any part of it (the label, either button or the
    -- space between), even while it's greyed out.
    -- The option names are in the game's gold, and what follows each is blue.
    -- Both colours are set outright: |r alone left the rest of the line gold.
    local function Option(name, text)
        return NORMAL_FONT_COLOR_CODE .. name .. "|r" .. BLUE_CODE .. " " .. text .. "|r"
    end
    local function ShowPriorityHelp()
        ShowTooltip(priorityGroup, section, "Override Behavior",
            "Sometimes a ticked person is in a ticked place, like a guild member "
            .. "in a dungeon. Choose which one decides.\n\n"
            .. Option("People Win:", "they still get the plate.") .. "\n"
            .. Option("Places Win:", "they get no plate there."))
    end
    -- Moving between the parts stays inside the feature: no flicker.
    local function HidePriorityHelp()
        if priorityGroup:IsMouseOver() then return end
        HideTooltip()
    end
    priorityGroup:EnableMouse(true)
    priorityGroup:SetScript("OnEnter", ShowPriorityHelp)
    priorityGroup:SetScript("OnLeave", HidePriorityHelp)
    for _, toggle in ipairs({ peopleWin, placesWin }) do
        toggle.box:SetMotionScriptsWhileDisabled(true) -- hover still counts while greyed out
        for _, part in ipairs({ toggle, toggle.box }) do
            part:HookScript("OnEnter", ShowPriorityHelp)
            part:HookScript("OnLeave", HidePriorityHelp)
        end
    end
    priority.OnWidth = function()
        priorityGroup:SetSize(priorityLabel:GetStringWidth() + 10 + peopleWin:GetWidth() + 14
            + placesWin:GetWidth(), 28)
    end

    -- Only matters when both sections have something ticked (and the add-on is on); greyed out
    -- otherwise.
    local function AnyTicked(tbl, keys)
        for _, key in ipairs(keys) do
            if tbl[key] then return true end
        end
        return false
    end
    local personKeys = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do personKeys[#personKeys + 1] = info.key end
    refreshers[#refreshers + 1] = function()
        local both = PageEnabled() and AnyTicked(db.relationships, personKeys)
            and AnyTicked(db, { "disableInRaid", "disableInDungeon", "disableInTown", "disableInCombat" })
        if both then
            priorityLabel:SetTextColor(NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b)
        else
            priorityLabel:SetTextColor(0.5, 0.5, 0.5)
        end
        placesWin.SetToggleEnabled(both)
        peopleWin.SetToggleEnabled(both)
    end

    -- The look of the group sparkles: how fast they go round, and which style.
    StartBox()
    local glowHeader = AddHeader("Glow", "How the sparkles appear on group member's nameplate.")
    -- The sparkle icon (the Groups rows' star cluster) in gold before the title, grey with the
    -- rest of the page while NOH is off.
    local glowIcon = CreateFrame("Frame", nil, glowHeader)
    glowIcon:SetSize(24, 22)
    glowHeader.text:ClearAllPoints()
    glowHeader.text:SetPoint("BOTTOMLEFT", 24 + 6, 4)
    glowIcon:SetPoint("RIGHT", glowHeader.text, "LEFT", -6, 1)
    local glowStars = {}
    for _, s in ipairs(STARS) do glowStars[#glowStars + 1] = Star(glowIcon, s[1], s[2], s[3]) end
    refreshers[#refreshers + 1] = function()
        local gold = PageEnabled()
        for _, star in ipairs(glowStars) do
            if gold then star:SetVertexColor(1, 0.82, 0) else star:SetVertexColor(0.5, 0.5, 0.5) end
        end
    end
    AddStylePicker()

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
    page:SetScript("OnUpdate", function(_, elapsed)
        sinceCheck = sinceCheck + elapsed
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        local now = ns.ForeverUITooltipAtCursor()
        if now ~= tooltipAtCursor then
            tooltipAtCursor = now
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
    local openWindow = CreateFrame("Button", nil, docked, "UIPanelButtonTemplate")
    openWindow:SetSize(180, 24)
    openWindow:SetPoint("TOPLEFT", dockedDescription, "BOTTOMLEFT", 0, -14)
    openWindow:SetText("Open Settings Popout Window")
    openWindow:SetScript("OnClick", function() ns.ShowWindow() end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nameplates on Hover (NOH)")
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
        if window and window:IsShown() then window:Hide() else ns.ShowWindow() end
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
    menuWasOpen = gameMenu and gameMenu:IsShown() or false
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

-- Where the Options window's background sits inside its border, in case it can't be measured.
local OPTIONS_BG_INSETS = { 2, -21, -2, 2 } -- left, top, right, bottom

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

    local texture = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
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
    texture:SetPoint("TOPLEFT", frame, "TOPLEFT", insets[1], insets[2])
    texture:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", insets[3], insets[4])

    local nine = rawget(settingsPanel, "NineSlice")
    local layoutType = nine and rawget(nine, "layoutType")
    if layoutType and NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
        local border = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
        border:SetAllPoints()
        border:SetFrameLevel(frame:GetFrameLevel())
        if not pcall(NineSliceUtil.ApplyLayoutByName, border, layoutType) then border:Hide() end
    end
    return true
end

local function SaveWindow()
    local point, _, relativePoint, x, y = window:GetPoint(1)
    ns.db.window = { point = point, relativePoint = relativePoint, x = x, y = y,
        width = window:GetWidth(), height = window:GetHeight() }
end

local function CreateWindow()
    window = CreateFrame("Frame", "NameplatesOnHoverSettingsWindow", UIParent)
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
    -- Escape closes it, like the game's own windows.
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, window:GetName()) end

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

    -- The bottom right corner resizes it.
    local grip = CreateFrame("Button", nil, window)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetFrameLevel(window:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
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

function ns.ShowWindow()
    if not window then CreateWindow() end
    CloseOptions()
    window:Show()
    window:Raise()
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
        GameTooltip:AddLine("Nameplates on Hover (NOH)")
        GameTooltip:AddLine(ns.db.enabled and "|cff66ff66On|r" or "|cffff6666Off|r")
        GameTooltip:AddLine("Left-click: open or close settings", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click: turn on or off", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Drag: move round the map", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    PlaceMinimapButton()
    ns.RefreshMinimapButton()
end

-- /noh results: the last /noh probe's full results in a window, without a /reload. The text can
-- be copied (it opens with everything selected, so Ctrl+C is enough) but not changed. Esc or the X
-- closes it.
local RESULTS_WIDTH, RESULTS_HEIGHT, RESULTS_PAD = 480, 280, 10
local resultsWindow

local function ShowResults()
    if not resultsWindow then
        local window = CreateFrame("Frame", "NameplatesOnHoverResults", UIParent)
        window:SetSize(RESULTS_WIDTH, RESULTS_HEIGHT)
        window:SetPoint("CENTER")
        window:SetFrameStrata("DIALOG")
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
        title:SetText("NOH Probe Results")
        local close = CreateFrame("Button", nil, window, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)

        local scroll = CreateFrame("ScrollFrame", nil, window, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", RESULTS_PAD, -(RESULTS_PAD + 22))
        scroll:SetPoint("BOTTOMRIGHT", -(RESULTS_PAD + 22), RESULTS_PAD)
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
    local lines = ns.db and ns.db.probeResult
    resultsWindow.text = type(lines) == "table" and table.concat(lines, "\n")
        or "No probe results yet. Run /noh probe first."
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
        -- Back to the defaults a first-time user gets: the saved settings are dropped, and the
        -- reload writes nothing back, so the next load starts fresh. That erases the recorded
        -- plate and probe results too. The one thing kept is a probe's unfinished restore (it
        -- can't put the game's settings back in combat), so the next load still does it.
        ns.RestoreProbeSettings()
        ns.RestoreTrackerSettings()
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
            print("|cff66ccffNameplates on Hover:|r |cffff6666dumpplate failed:|r " .. tostring(err))
        end
    elseif msg == "results" then
        ShowResults()
    elseif msg == "probe" then
        local showResults = options == "-r" -- open the results window when it finishes
        local ok, err = pcall(ns.Probe, showResults)
        if not ok then
            -- The error goes to disk after /reload, so it can be read without copying it out of chat.
            if ns.db then ns.db.probeResult = { date("%Y-%m-%d %H:%M:%S"), "probe failed: " .. tostring(err) } end
            print("|cff66ccffNameplates on Hover:|r |cffff6666probe failed.|r /noh results shows the error;"
                .. " /reload writes it to disk.")
            if showResults then ShowResults() end
        end
    elseif msg == "glow" then
        -- Every plate on screen sparkles as your target would, in the settings page preview's
        -- colours, to try the look out. /noh glow again turns it off.
        if ns.ToggleTestSparkle() then
            print("|cff66ccffNameplates on Hover:|r every plate sparkles as your target would. "
                .. "/noh glow again turns it off.")
        else
            print("|cff66ccffNameplates on Hover:|r test sparkles off.")
        end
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
