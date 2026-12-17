--[[  ]]local ADDON_NAME, ns = ...

-- A hand-built settings page (a "canvas" in the game's Settings panel), so the on/off switch
-- can sit on its own at the top with its state spelled out.

local WIDTH = 560          -- widest the boxes' contents get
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
local fixed            -- the top of the page, which doesn't scroll
local header           -- the title, description and version at the top of the page
local boxes = {}       -- each box: a frame plus its rows, top to bottom
local refreshers = {}

-- Names shown in the game's Key Bindings screen (Bindings.xml).
BINDING_HEADER_NAMEPLATEONHOVER = "Nameplate on Hover"
BINDING_NAME_NAMEPLATEONHOVER_TOGGLE = "Turn on / off"

local function RefreshPage()
    if not panel or not panel:IsVisible() then return end
    for _, refresh in ipairs(refreshers) do
        refresh()
    end
    -- Fit the page to the space it has: as wide as WIDTH allows, and narrow enough that the
    -- two-column parts drop to one column instead of being squeezed.
    local available = scroll:GetWidth()
    if not available or available <= 0 then available = PAGE_LEFT + WIDTH + BOX_PAD * 2 + 4 end
    local width = math.max(MIN_WIDTH, math.min(WIDTH, available - PAGE_LEFT - 4 - BOX_PAD * 2))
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
    header.description:SetWidth(boxWidth - header.indent - 8)
    header.note:SetWidth(boxWidth - header.indent - 8)
    local yFixed = -(8 + header.on:GetHeight() + 8 + header.description:GetStringHeight() + 4)
    if header.note:IsShown() then yFixed = yFixed - 4 - header.note:GetStringHeight() end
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
            local height
            if box.partner and twoColumns then
                -- Side by side, both as tall as the taller.
                local half = (boxWidth - BOX_GAP) / 2
                height = math.max(PlaceBox(box, PAGE_LEFT, y, half),
                    PlaceBox(box.partner, PAGE_LEFT + half + BOX_GAP, y, half))
                box.frame:SetHeight(height)
                box.partner.frame:SetHeight(height)
            elseif box.partner then
                -- One under the other.
                y = y - PlaceBox(box, PAGE_LEFT, y, boxWidth) - BOX_GAP
                height = PlaceBox(box.partner, PAGE_LEFT, y, boxWidth)
            else
                height = PlaceBox(box, PAGE_LEFT, y, boxWidth)
            end
            y = y - height - BOX_GAP
            if inFixed then yFixed = y else yScroll = y end
        end
    end
    fixed:SetHeight(-yFixed - BOX_GAP + 4)
    content:SetSize(PAGE_LEFT + boxWidth + 4, -yScroll + 4)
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
    return row
end

-- A dropdown at the right end of a row, level with its first line: the game's standard one, or
-- a button that steps through the choices if this client lacks it. choices: { value, label }.
-- available: optional function; while it returns false the dropdown is greyed out. title and
-- tooltip: optional, shown on hovering it, as for the row's checkbox.
local DROPDOWN_WIDTH = 118 -- fits "All Always On" beside "Raid Subgroup" in half a box

local function AddRowDropdown(row, choices, get, set, available, title, tooltip)
    local section = currentBox.frame
    local function Choose(value)
        set(value)
        ns.Refresh()
        RefreshPage()
    end
    local ok, dropdown = pcall(CreateFrame, "DropdownButton", nil, row, "WowStyle1DropdownTemplate")
    if ok and dropdown and dropdown.SetupMenu then
        dropdown:SetWidth(DROPDOWN_WIDTH)
        dropdown:SetupMenu(function(_, root)
            for _, choice in ipairs(choices) do
                root:CreateRadio(choice.label, function() return get() == choice.value end,
                    function() Choose(choice.value) end)
            end
        end)
    else
        dropdown = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        dropdown:SetSize(DROPDOWN_WIDTH, 22)
        dropdown:SetScript("OnClick", function()
            local following = choices[1].value
            for i, choice in ipairs(choices) do
                if choice.value == get() then following = choices[i % #choices + 1].value end
            end
            Choose(following)
        end)
    end
    dropdown:SetPoint("RIGHT", row, "TOPRIGHT", 0, -14)
    if tooltip then
        dropdown:SetMotionScriptsWhileDisabled(true)
        dropdown:HookScript("OnEnter", function() ShowTooltip(row, section, title, tooltip) end)
        dropdown:HookScript("OnLeave", HideTooltip)
    end
    refreshers[#refreshers + 1] = function()
        dropdown:SetEnabled(PageEnabled() and (not available or available()))
        if dropdown.GenerateMenu then
            dropdown:GenerateMenu() -- shows the current choice
        else
            for _, choice in ipairs(choices) do
                if choice.value == get() then dropdown:SetText(choice.label) end
            end
        end
    end
    return dropdown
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
    if description then
        local noteRow = AddRow(14)
        local note = Text(noteRow, "GameFontHighlightSmall", 0.7, 0.7, 0.7)
        note:SetPoint("TOPLEFT", 0, 0)
        note:SetText(description)
        noteRow.OnWidth = function(width)
            note:SetWidth(width)
            noteRow:SetHeight(note:GetStringHeight() + 8) -- 8 px of space below it
        end
        local SetNoteEnabled = Greyable(note)
        refreshers[#refreshers + 1] = function() SetNoteEnabled(PageEnabled()) end
    end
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
    fixed = CreateFrame("Frame", nil, panel)
    fixed:SetPoint("TOPLEFT", 4, -8)
    fixed:SetPoint("TOPRIGHT", -30, -8)
    fixed:SetHeight(100)

    scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", fixed, "BOTTOMLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -30, 24)
    -- The page fits without scrolling, so the scroll bar is made invisible and unclickable. It
    -- isn't hidden or removed: the scroll frame is otherwise left exactly as the template makes
    -- it, because changing it lost the boxes. The mouse wheel still scrolls if a small window
    -- ever cuts them off.
    local scrollBar = rawget(scroll, "ScrollBar")
    if scrollBar then
        scrollBar:SetAlpha(0)
        scrollBar:EnableMouse(false)
        for _, child in ipairs({ scrollBar:GetChildren() }) do
            child:EnableMouse(false)
        end
    end
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH + 24, 400)
    scroll:SetScrollChild(content)

    -- The on/off switch is a checkbox with the title as its label, so it can't be missed:
    -- clicking either toggles it. It depends on nothing else: no other add-on, no game setting.
    local on = InlineToggle(fixed, "Nameplate on Hover (NOH)",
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
    local version = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetPoint("BOTTOMLEFT", 16, 8)
    version:SetText("v" .. ns.VERSION)

    local description = Text(fixed, "GameFontHighlight", 0.8, 0.8, 0.8)
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8) -- in line with the title text
    description:SetText("Hover over a unit to reveal its nameplate right next to your cursor "
        .. "(ForeverUI compatible).")

    -- ForeverUI's tooltips at the cursor: Core.lua hides them for units in the world, so say so,
    -- smaller and in the tooltips' blue, under the description.
    local note = Text(fixed, "GameFontHighlightSmall", BLUE[1], BLUE[2], BLUE[3])
    note:SetPoint("TOPLEFT", description, "BOTTOMLEFT", 0, -4)
    note:SetText("ForeverUI is currently set to show tooltips at the cursor, so its tooltips for "
        .. "units in the world are hidden while NOH is on.")
    refreshers[#refreshers + 1] = function() note:SetShown(ns.ForeverUITooltipAtCursor()) end
    header = { description = description, note = note, on = on, indent = indent }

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

    -- "Always Revealed" (left) and "Always Ignored" (right), each in its own box.
    -- These add to the unit types above: a ticked group shows even if its type is unticked.
    StartBox()
    AddHeader("Always Revealed", "Individual members of selected groups always get a nameplate on hover.")
    -- Each group has a choice of how far its nameplates go, in a dropdown on its row.
    local REVEAL_MODES = {
        { value = "unit", label = "Target Hover" },
        { value = "group", label = "Group Hover" },
        { value = "always", label = "All Always On" },
    }
    local function Choice(name, text)
        return NORMAL_FONT_COLOR_CODE .. name .. "|r" .. BLUE_CODE .. " " .. text .. "|r"
    end
    local revealHelp = Choice("Target Hover:", "just the member you hover.") .. "\n"
        .. Choice("Group Hover:", "hovering a member shows every nearby member's nameplate.") .. "\n"
        .. Choice("All Always On:", "nearby members always have their nameplates.") .. "\n\n"
        .. "The last two switch Always Show Nameplates on while someone in the group is online, outside "
        .. "dungeons and raids, and show other units' names in place of their nameplates."
    for _, info in ipairs(ns.RELATIONSHIPS) do
        -- A group that another one already covers (Raid Subgroup, inside Group) is greyed out
        -- while that one is ticked.
        local available = info.coveredBy
            and function() return not db.relationships[info.coveredBy] end
        local row = AddCheckbox(info.label, nil,
            function() return db.relationships[info.key] end,
            function(on) db.relationships[info.key] = on end,
            nil, info.tooltip, available)
        AddRowDropdown(row, REVEAL_MODES,
            function() return db.revealModes[info.key] end,
            function(mode) db.revealModes[info.key] = mode end,
            function() return db.relationships[info.key] and (not available or available()) end,
            info.label, revealHelp)
    end

    StartPartnerBox()
    AddHeader("Always Ignored", "Units in selected places never show nameplates on hover.")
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

    -- Styled on first open, when the Options window (and its category list) exists.
    panel:SetScript("OnShow", function()
        for _, box in ipairs(boxes) do
            if not box.plain then StyleBox(box.frame) end
        end
        RefreshPage()
    end)
    -- Re-fit when the Options window changes size.
    scroll:SetScript("OnSizeChanged", function() RefreshPage() end)
    -- ForeverUI's tooltip setting can change while this page is open (its own window sits
    -- beside the Options window), so check it a few times a second while the page shows, and
    -- add or remove the note when it changes. OnUpdate only runs while the page is visible.
    local tooltipAtCursor, sinceCheck = nil, 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        sinceCheck = sinceCheck + elapsed
        if sinceCheck < 0.25 then return end
        sinceCheck = 0
        local now = ns.ForeverUITooltipAtCursor()
        if now ~= tooltipAtCursor then
            tooltipAtCursor = now
            RefreshPage()
        end
    end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nameplate on Hover")
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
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
    local button = CreateFrame("Button", "NameplateOnHoverMinimapButton", Minimap)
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
            NameplateOnHover_Toggle()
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
        GameTooltip:AddLine("Nameplate on Hover")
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
        local window = CreateFrame("Frame", "NameplateOnHoverResults", UIParent)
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
        tinsert(UISpecialFrames, "NameplateOnHoverResults") -- Esc closes it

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
        NameplateOnHoverDB = (probeRestore or trackerRestore)
            and { probeRestore = probeRestore, trackerRestore = trackerRestore } or nil
        ReloadUI()
    elseif msg == "dumpplate" then
        -- Say so if it fails, rather than failing silently.
        local ok, err = pcall(ns.DumpPlate)
        if not ok then
            print("|cff66ccffNameplate on Hover:|r |cffff6666dumpplate failed:|r " .. tostring(err))
        end
    elseif msg == "results" then
        ShowResults()
    elseif msg == "probe" then
        local showResults = options == "-r" -- open the results window when it finishes
        local ok, err = pcall(ns.Probe, showResults)
        if not ok then
            -- The error goes to disk after /reload, so it can be read without copying it out of chat.
            if ns.db then ns.db.probeResult = { date("%Y-%m-%d %H:%M:%S"), "probe failed: " .. tostring(err) } end
            print("|cff66ccffNameplate on Hover:|r |cffff6666probe failed.|r /noh results shows the error;"
                .. " /reload writes it to disk.")
            if showResults then ShowResults() end
        end
    elseif msg == "minimap" then
        ns.db.minimap.hide = not ns.db.minimap.hide
        ns.RefreshMinimapButton()
        RefreshPage() -- the Minimap Button checkbox, if the page is open
        print("|cff66ccffNameplate on Hover:|r minimap button "
            .. (ns.db.minimap.hide and "hidden. /noh minimap brings it back." or "shown."))
    elseif msg == "toggle" or msg == "on" or msg == "off" then
        if msg == "toggle" then
            NameplateOnHover_Toggle()
        else
            ns.SetEnabled(msg == "on")
            print("|cff66ccffNameplate on Hover:|r " .. (msg == "on" and "|cff66ff66on|r" or "|cffff6666off|r"))
        end
    else
        OpenSettings()
    end
end
