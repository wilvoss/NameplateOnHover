--[[  ]]local ADDON_NAME, ns = ...

-- A hand-built settings page (a "canvas" in the game's Settings panel), so the on/off switch
-- can sit on its own at the top with its state spelled out.

local WIDTH = 560          -- widest the boxes' contents get
local MIN_WIDTH = 260      -- narrowest
local TWO_COLUMNS_MIN = 480 -- below this, columns stack into one
local GAP = 6
local BOX_PAD = 12
local BOX_GAP = 14
local COLUMN_GAP = 20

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
    if not available or available <= 0 then available = WIDTH + BOX_PAD * 2 + 8 end
    local width = math.max(MIN_WIDTH, math.min(WIDTH, available - 8 - BOX_PAD * 2))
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
                    second.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(firstHeight + GAP * 3))
                    first.frame:SetWidth(rowWidth)
                    second.frame:SetWidth(rowWidth)
                    row:SetHeight(firstHeight + GAP * 3 + secondHeight)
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
    header.description:SetWidth(boxWidth - 8)
    header.version:ClearAllPoints()
    header.version:SetPoint("TOPRIGHT", fixed, "TOPLEFT", boxWidth, -12)
    local yFixed = -(8 + header.title:GetStringHeight() + 8 + header.description:GetStringHeight() + 4)
    local yScroll = -4
    for _, box in ipairs(boxes) do
        local inFixed = box.container == fixed
        local y = inFixed and yFixed or yScroll
        box.frame:ClearAllPoints()
        box.frame:SetPoint("TOPLEFT", box.container, "TOPLEFT", 4, y)
        box.frame:SetWidth(boxWidth)
        local height = Stack(box.rows, box.frame, BOX_PAD, -BOX_PAD, width) + BOX_PAD * 2
        box.frame:SetHeight(height)
        y = y - height - BOX_GAP
        if inFixed then yFixed = y else yScroll = y end
    end
    fixed:SetHeight(-yFixed - BOX_GAP + 4)
    content:SetSize(boxWidth + 8, -yScroll + 4)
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
    -- The opaque background, under whatever border is copied on top.
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetAllPoints()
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

-- plain: same spacing as a box, but no background or border.
-- container: where the box goes, the scrolling area unless given (the fixed top).
local function StartBox(plain, container)
    container = container or content
    local frame = CreateFrame("Frame", nil, container)
    frame:SetWidth(WIDTH + BOX_PAD * 2)
    currentBox = { frame = frame, rows = {}, plain = plain, container = container }
    boxes[#boxes + 1] = currentBox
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

local function Text(parent, font, r, g, b)
    local fs = parent:CreateFontString(nil, "ARTWORK", font)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetWordWrap(true)
    if r then fs:SetTextColor(r, g, b) end
    return fs
end

---------------------------------------------------------------------------
-- Controls
---------------------------------------------------------------------------

-- A checkbox with its label, and an optional line of smaller text under it.
local function AddCheckbox(label, note, get, set, font, tooltip)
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

    refreshers[#refreshers + 1] = function()
        box:SetChecked(get())
        ShowNote()
    end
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
    -- either lights the box, and the optional tooltip shows just above for both.
    local function Enter()
        box:LockHighlight()
        if tooltip then
            GameTooltip:SetOwner(row, "ANCHOR_NONE")
            GameTooltip:ClearAllPoints()
            -- Its left edge in line with the label's first letter.
            GameTooltip:SetPoint("BOTTOMLEFT", row, "TOPLEFT", text:GetLeft() - row:GetLeft(), 2)
            GameTooltip:SetText(tooltip, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end
    end
    -- Moving between the label and the checkbox stays inside the toggle: no flicker.
    local function Leave()
        if row:IsMouseOver(0, 0, 0, -emptyRight) then return end
        box:UnlockHighlight()
        if tooltip then GameTooltip:Hide() end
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

local function AddHeader(label)
    local row = AddRow(30)
    local text = Text(row, "GameFontNormal")
    text:SetPoint("BOTTOMLEFT", 0, 4)
    text:SetText(label)
    return row
end

-- A small checkbox and label that sit in a line with others; clicking either toggles it.
-- radio: a round button (one of a set) instead of a checkbox.
local function InlineToggle(parent, label, get, set, radio)
    local toggle = CreateFrame("Frame", nil, parent)
    local box = CreateFrame("CheckButton", nil, toggle,
        radio and "UIRadioButtonTemplate" or "UICheckButtonTemplate")
    local size = radio and 16 or 26
    box:SetSize(size, size)
    box:SetPoint("LEFT", radio and 5 or 0, 0)
    if box.Text then box.Text:SetText("") end
    if box.text then box.text:SetText("") end
    local text = Text(toggle, "GameFontHighlight")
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
    return toggle
end

-- "Require these modifier keys:" followed by Shift, Control and Alt on one line. All ticked
-- keys must be held together.
local function AddModifierToggles()
    local db = ns.db
    local row = AddRow(28)
    local text = Text(row, "GameFontHighlight")
    text:SetPoint("LEFT", 4, 0)
    text:SetWordWrap(false)
    text:SetText("Require these modifier keys:")

    -- The keys follow the label on the same line.
    local previous = text
    for _, info in ipairs(ns.MODIFIERS) do
        local toggle = InlineToggle(row, info.label,
            function() return db.modifiers[info.key] end,
            function(on) db.modifiers[info.key] = on end)
        toggle:SetPoint("LEFT", previous, "RIGHT", previous == text and 12 or 18, 0)
        previous = toggle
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

    -- The top stays put (title, description, On and the modifier keys); the boxes under it
    -- scroll.
    fixed = CreateFrame("Frame", nil, panel)
    fixed:SetPoint("TOPLEFT", 4, -8)
    fixed:SetPoint("TOPRIGHT", -30, -8)
    fixed:SetHeight(100)

    scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", fixed, "BOTTOMLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH + 24, 400)
    scroll:SetScrollChild(content)

    local title = fixed:CreateFontString(nil, "ARTWORK", "GameFontHighlightHuge")
    title:SetPoint("TOPLEFT", 12, -8)
    title:SetText("Nameplate on Hover (NOH)")
    -- 2 points smaller than the game's "huge" font.
    local fontFile, fontSize, fontFlags = title:GetFont()
    if fontFile and fontSize then title:SetFont(fontFile, fontSize - 2, fontFlags) end

    local version = fixed:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    version:SetText("v" .. ns.VERSION)

    local description = Text(fixed, "GameFontHighlight", 0.8, 0.8, 0.8)
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    description:SetSpacing(2)
    description:SetText("Hover over a unit to reveal its nameplate right next to your cursor "
        .. "(ForeverUI compatible).")
    header = { title = title, description = description, version = version }

    -- First group: the switches that govern everything else, laid out like a box but without
    -- its background and border, in the part that stays put.
    StartBox(true, fixed)

    -- The on/off switch. It depends on nothing else: no other add-on, no game setting.
    AddCheckbox("On", nil,
        function() return db.enabled end,
        function(on) ns.SetEnabled(on) end,
        "GameFontNormalLarge")

    AddModifierToggles()

    -- "Always show for" (left) and "Always ignore in" (right) share a box, side by side.
    StartBox()
    local Column = AddColumns()

    Column(2)
    AddHeader("Always Ignore In")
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

    -- These add to the unit types below: a ticked group shows even if its type is unticked.
    Column(1)
    AddHeader("Always Reveal For")
    for _, info in ipairs(ns.RELATIONSHIPS) do
        AddCheckbox(info.label, nil,
            function() return db.relationships[info.key] end,
            function(on) db.relationships[info.key] = on end,
            nil, info.tooltip)
    end
    Column(nil)

    -- Which section wins when both apply (a ticked person, hovered in a ticked place), centred
    -- under the two columns.
    local priority = AddRow(28)
    local priorityGroup = CreateFrame("Frame", nil, priority)
    priorityGroup:SetPoint("CENTER")
    local priorityLabel = Text(priorityGroup, "GameFontNormal")
    priorityLabel:SetPoint("LEFT", 0, 0)
    priorityLabel:SetWordWrap(false)
    priorityLabel:SetText("When both apply:")
    local placesWin = InlineToggle(priorityGroup, "Places win",
        function() return not db.peopleWin end,
        function() db.peopleWin = false end, true)
    placesWin:SetPoint("LEFT", priorityLabel, "RIGHT", 10, 0)
    local peopleWin = InlineToggle(priorityGroup, "People win",
        function() return db.peopleWin end,
        function() db.peopleWin = true end, true)
    peopleWin:SetPoint("LEFT", placesWin, "RIGHT", 14, 0)
    priority.OnWidth = function()
        priorityGroup:SetSize(priorityLabel:GetStringWidth() + 10 + placesWin:GetWidth() + 14
            + peopleWin:GetWidth(), 28)
    end

    -- Only matters when both sections have something ticked; greyed out otherwise.
    local function AnyTicked(tbl, keys)
        for _, key in ipairs(keys) do
            if tbl[key] then return true end
        end
        return false
    end
    local personKeys = {}
    for _, info in ipairs(ns.RELATIONSHIPS) do personKeys[#personKeys + 1] = info.key end
    refreshers[#refreshers + 1] = function()
        local both = AnyTicked(db.relationships, personKeys)
            and AnyTicked(db, { "disableInRaid", "disableInDungeon", "disableInTown", "disableInCombat" })
        if both then
            priorityLabel:SetTextColor(0, 0x77 / 255, 1) -- #0077FF
        else
            priorityLabel:SetTextColor(0.5, 0.5, 0.5)
        end
        placesWin.SetToggleEnabled(both)
        peopleWin.SetToggleEnabled(both)
    end

    -- Unit types in two columns: friendly and neutral on the left, enemies on the right.
    StartBox()
    AddHeader("Show the Nameplate on Hover For")
    local TypeColumn = AddColumns()
    for _, info in ipairs(ns.CATEGORIES) do
        TypeColumn(info.key:find("^enemy") and 2 or 1)
        AddCheckbox(info.label, nil,
            function() return db.categories[info.key] end,
            function(on) db.categories[info.key] = on end)
    end
    TypeColumn(nil)

    -- Styled on first open, when the Options window (and its category list) exists.
    panel:SetScript("OnShow", function()
        for _, box in ipairs(boxes) do
            if not box.plain then StyleBox(box.frame) end
        end
        RefreshPage()
    end)
    -- Re-fit when the Options window changes size.
    scroll:SetScript("OnSizeChanged", function() RefreshPage() end)

    local category = Settings.RegisterCanvasLayoutCategory(panel, "Nameplate on Hover")
    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

SLASH_NAMEPLATEONHOVER1 = "/noh"
SLASH_NAMEPLATEONHOVER2 = "/nameplateonhover"
SlashCmdList.NAMEPLATEONHOVER = function(msg)
    msg = msg and msg:lower():match("^%s*(%S*)") or ""
    if msg == "debug" then
        ns.Debug()
    elseif msg == "dumpplate" then
        -- Say so if it fails, rather than failing silently.
        local ok, err = pcall(ns.DumpPlate)
        if not ok then
            print("|cff66ccffNameplate on Hover:|r |cffff6666dumpplate failed:|r " .. tostring(err))
        end
    elseif msg == "toggle" or msg == "on" or msg == "off" then
        if msg == "toggle" then
            NameplateOnHover_Toggle()
        else
            ns.SetEnabled(msg == "on")
            print("|cff66ccffNameplate on Hover:|r " .. (msg == "on" and "|cff66ff66on|r" or "|cffff6666off|r"))
        end
    elseif ns.settingsCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    end
end
