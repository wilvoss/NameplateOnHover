local ADDON_NAME, ns = ...

local function OnSettingChanged()
    ns.ApplyCVars()
    ns.Update()
end

local function AddCheckbox(category, variable, key, tbl, label, tooltip, default)
    local setting = Settings.RegisterAddOnSetting(category, variable, key, tbl, Settings.VarType.Boolean, label, default)
    Settings.CreateCheckbox(category, setting, tooltip)
    Settings.SetOnValueChangedCallback(variable, OnSettingChanged)
    return setting
end

function ns.CreateOptions()
    local db = ns.db
    local category, layout = Settings.RegisterVerticalLayoutCategory("Nameplate on Hover")

    AddCheckbox(category, "NOH_enabled", "enabled", db, "Enable",
        "Turn hover-only nameplates on or off for all unit types.", ns.DEFAULTS.enabled)
    AddCheckbox(category, "NOH_showTarget", "showTarget", db, "Always show current target",
        "Keep your target's nameplate visible even when you are not hovering over it.", ns.DEFAULTS.showTarget)
    local modifierSetting = Settings.RegisterAddOnSetting(category, "NOH_modifier", "modifier", db,
        Settings.VarType.String, "Required modifier key", ns.DEFAULTS.modifier)
    local function GetModifierOptions()
        local container = Settings.CreateControlTextContainer()
        for _, info in ipairs(ns.MODIFIERS) do
            container:Add(info.key, info.label)
        end
        return container:GetData()
    end
    Settings.CreateDropdown(category, modifierSetting, GetModifierOptions,
        "Only reveal a nameplate on hover while this key is held. Choose None to reveal on hover alone.")
    Settings.SetOnValueChangedCallback("NOH_modifier", OnSettingChanged)

    AddCheckbox(category, "NOH_manageCVars", "manageCVars", db, "Turn on Blizzard nameplates as needed",
        "Hover-only plates can only appear if Blizzard nameplates are enabled for that unit type. "
            .. "When checked, the addon turns the matching nameplate settings on (out of combat).", ns.DEFAULTS.manageCVars)

    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Show nameplates only on hover for:"))
    for _, info in ipairs(ns.CATEGORIES) do
        AddCheckbox(category, "NOH_cat_" .. info.key, info.key, db.categories, info.label,
            "When checked, " .. info.label .. " nameplates stay hidden until you mouse over the unit. "
                .. "When unchecked, they behave normally.",
            ns.DEFAULTS.categories[info.key])
    end

    Settings.RegisterAddOnCategory(category)
    ns.settingsCategory = category
end

SLASH_NAMEPLATEONHOVER1 = "/noh"
SLASH_NAMEPLATEONHOVER2 = "/nameplateonhover"
SlashCmdList.NAMEPLATEONHOVER = function()
    if ns.settingsCategory then
        Settings.OpenToCategory(ns.settingsCategory:GetID())
    end
end
