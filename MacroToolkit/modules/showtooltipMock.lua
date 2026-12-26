--- @class MacroToolkit
local MT = MacroToolkit
local MAX_ACCOUNT_MACROS = MAX_ACCOUNT_MACROS or Constants.MacroConsts.MAX_ACCOUNT_MACROS
local MAX_CHARACTER_MACROS = MAX_CHARACTER_MACROS or Constants.MacroConsts.MAX_CHARACTER_MACROS

-- copied the update timing concept from SecureStateDriverManager
local UPDATE_THROTTLE = 0.2;
local timer = 0;

local TAB_CHAR = 2;
local TAB_ACCOUNT = 1;

-- Events that trigger early rescans (only registered while at least one extended macro exists)
local RESCAN_EVENTS = {
    "MODIFIER_STATE_CHANGED",
    "ACTIONBAR_PAGE_CHANGED",
    "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_SHAPESHIFT_FORM",
    "UPDATE_STEALTH",
    "PLAYER_TARGET_CHANGED",
    "PLAYER_FOCUS_CHANGED",
    "PLAYER_REGEN_DISABLED",
    "PLAYER_REGEN_ENABLED",
    "GROUP_ROSTER_UPDATE",
}
-- Deliberately ignoring mouseover and others' target changes because they change so much

local frame
local active = false
local OnUpdate

local function setActive(enabled)
    if enabled == active then return end
    active = enabled
    if enabled then
        for _, event in ipairs(RESCAN_EVENTS) do
            frame:RegisterEvent(event)
        end
        if frame.RegisterUnitEvent then
            frame:RegisterUnitEvent("UNIT_PET", "player")
        else
            frame:RegisterEvent("UNIT_PET")
        end
        frame:SetScript("OnUpdate", OnUpdate)
        frame:Show()
        timer = 0
    else
        for _, event in ipairs(RESCAN_EVENTS) do
            frame:UnregisterEvent(event)
        end
        frame:UnregisterEvent("UNIT_PET")
        frame:SetScript("OnUpdate", nil)
        frame:Hide()
    end
end

MT.extendedMacroCache = MT.extendedMacroCache or {}
local function buildCache()
    local cache = MT.extendedMacroCache
    wipe(cache)
    for slot = 1, MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS do
        local body = select(3, GetMacroInfo(slot))
        if body then
            local toolkitIndex = string.match(body, "MTSBP?(%d+)")
            if toolkitIndex then
                cache[slot] = toolkitIndex
            end
        end
    end
    local hasExtended = next(cache) ~= nil
    if frame then
        setActive(hasExtended)
    end
    if hasExtended then
        timer = 0
    end
end
hooksecurefunc('CreateMacro', buildCache)
hooksecurefunc('EditMacro', buildCache)
hooksecurefunc('DeleteMacro', buildCache)

local slashCastCommands
local function getSlashCastCommands()
    if not slashCastCommands then
        slashCastCommands = {}
        for _, prefix in ipairs({"SLASH_CAST", "SLASH_USE"}) do
            local i = 1
            local slashCommand = _G[prefix .. i]
            while slashCommand do
                slashCastCommands[#slashCastCommands + 1] = slashCommand .. " "
                i = i + 1
                slashCommand = _G[prefix .. i]
            end
        end
    end
    return slashCastCommands
end

local function startsWithSlashCastCommand(body)
    if not body or body == "" then return false end
    for _, cmd in ipairs(getSlashCastCommands()) do
        if string.sub(body, 1, #cmd) == cmd then
            return true
        end
    end
    return false
end

local function handleBody(body, slot)
    if not string.find(body, "^#showtooltip%s?\n") then return end

    local secondLine = string.match(body, "^#showtooltip%s?\n([^\n]*)")
    if not startsWithSlashCastCommand(secondLine) then return end

    local success, errorOrSpell, target = pcall(SecureCmdOptionParse, secondLine)
    if not success or not errorOrSpell then return end

    local firstLine = string.match(errorOrSpell, "^(.-)\n") or errorOrSpell
    local trimmed = string.match(firstLine, "^%s*(.-)%s*$")
    if trimmed == "" or not C_Spell.GetSpellName(trimmed) then return end

    SetMacroSpell(slot, trimmed, target)
end

OnUpdate = function(self, elapsed)
    timer = timer - elapsed;
    if ( timer <= 0 ) then
        timer = UPDATE_THROTTLE;

        local cache = MT.extendedMacroCache
        for slot, toolkitIndex in pairs(cache) do
            local tab = slot > MAX_ACCOUNT_MACROS and TAB_CHAR or TAB_ACCOUNT
            local body = MT:GetExtendedBody(toolkitIndex, tab)
            if body then
                handleBody(body, slot)
            end
        end
    end
end

local function OnEvent(self, event)
    if event == "PLAYER_ENTERING_WORLD" then
        buildCache()
    end
    timer = 0;
end

frame = CreateFrame("Frame");
frame:Hide();
frame:SetScript("OnEvent", OnEvent);
frame:RegisterEvent("PLAYER_ENTERING_WORLD");
