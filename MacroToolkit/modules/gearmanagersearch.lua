--- Searchable icon picker for the Equipment Manager's create / edit set popup.
--- Opens a search window beside Blizzard's GearManagerPopupFrame; picking an icon there
--- selects it in Blizzard's popup, whose Okay button then saves the set as usual.
local _G = _G
--- @class MacroToolkit
local MT = MacroToolkit
local L = MT.L
local CreateFrame = CreateFrame

local win, toggleButton

local function getPopup()
    return _G.GearManagerPopupFrame
end

local function isWanted()
    return not MT.db.profile.gearsearchhidden
end

local function updateToggle()
    if toggleButton then
        toggleButton:SetText(isWanted() and L["Hide Search"] or L["Search Icons"])
    end
end

local function toFileID(texture)
    if type(texture) == "number" then return texture end
    if type(texture) ~= "string" then return nil end
    local n = tonumber(texture)
    if n then return n end
    local path = texture:find("[\\/]") and texture or ("Interface\\Icons\\" .. texture)
    return (GetFileIDFromPath and GetFileIDFromPath(path)) or path
end

--- Puts the chosen icon into Blizzard's popup so its Okay button saves it.
local function applyIcon(popup, texture)
    texture = toFileID(texture)
    if not texture then return end
    local selectedButton = popup.BorderBox and popup.BorderBox.SelectedIconArea
        and popup.BorderBox.SelectedIconArea.SelectedIconButton
    if not (selectedButton and selectedButton.SetIconTexture) then return end

    -- Also select it in Blizzard's own grid when that grid contains it.
    if popup.GetIndexOfIcon and popup.IconSelector and popup.IconSelector.SetSelectedIndex then
        local ok, index = pcall(popup.GetIndexOfIcon, popup, texture)
        if ok and index then
            popup.IconSelector:SetSelectedIndex(index)
            if popup.IconSelector.ScrollToSelectedIndex then
                popup.IconSelector:ScrollToSelectedIndex()
            end
        end
    end
    selectedButton:SetIconTexture(texture)
    if popup.SetSelectedIconText then popup:SetSelectedIconText() end
end

local setSearchShown

local function createWindow(popup)
    -- A plain frame rather than the library's icon selector window, which calls the removed SetMinResize.
    win = CreateFrame("Frame", "MacroToolkitGearIconSearch", popup, "BackdropTemplate")
    win:SetSize(340, 420)
    win:SetPoint("TOPLEFT", popup, "TOPRIGHT", 4, 0)
    win:SetFrameStrata("DIALOG")
    win:SetToplevel(true)
    win:EnableMouse(true)
    win:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = false, edgeSize = 32,
        insets = { left = 11, right = 11, top = 11, bottom = 10 },
    })

    local title = win:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOP", 0, -16)
    title:SetText(L["Search Icons"])

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    close:SetScript("OnClick", function() setSearchShown(false) end)

    local icons = MT.AIS:CreateIconSelectorFrame("MacroToolkitGearIconSearchIcons", win, {})
    icons:SetPoint("TOPLEFT", 18, -36)
    icons:SetPoint("BOTTOMRIGHT", -40, 46)
    icons:SetScript("OnSelectedIconChanged", function(frame)
        local index = frame:GetSelectedIcon()
        if not index then return end
        local _, _, texture = frame:GetIconInfo(index)
        applyIcon(popup, texture)
    end)

    local label = win:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("BOTTOMLEFT", 20, 20)
    label:SetText(format("%s:", _G.SEARCH))

    local searchBox = CreateFrame("EditBox", "MacroToolkitGearIconSearchBox", win, "InputBoxTemplate")
    searchBox:SetAutoFocus(false)
    searchBox:SetHeight(22)
    searchBox:SetPoint("LEFT", label, "RIGHT", 10, 0)
    searchBox:SetPoint("RIGHT", win, "RIGHT", -22, 0)
    searchBox:SetScript("OnTextChanged", function(editBox, userInput)
        if userInput then icons:SetSearchParameter(editBox:GetText()) end
    end)
    searchBox:SetScript("OnEscapePressed", function(editBox) editBox:ClearFocus() end)
    searchBox:SetScript("OnEnterPressed", function(editBox) editBox:ClearFocus() end)
    win.searchBox = searchBox
end

setSearchShown = function(show)
    MT.db.profile.gearsearchhidden = not show
    local popup = getPopup()
    if show and popup and popup:IsShown() then
        if not win then createWindow(popup) end
        win:Show()
        win.searchBox:SetFocus()
    elseif win then
        win:Hide()
    end
    updateToggle()
end

local function createToggle(popup)
    local borderBox = popup.BorderBox
    local okay = (borderBox and borderBox.OkayButton) or popup.OkayButton
    -- Parent to the same frame as Okay so the popup's border art doesn't draw over it.
    local parent = (okay and okay:GetParent()) or borderBox or popup
    toggleButton = CreateFrame("Button", "MacroToolkitGearIconSearchToggle", parent, "UIPanelButtonTemplate")
    toggleButton:SetSize(100, 22)
    if okay then
        toggleButton:SetPoint("RIGHT", okay, "LEFT", -6, 0)
        toggleButton:SetFrameStrata(okay:GetFrameStrata())
        toggleButton:SetFrameLevel(okay:GetFrameLevel() + 1)
    else
        toggleButton:SetPoint("BOTTOMLEFT", popup, "BOTTOMLEFT", 12, 12)
        toggleButton:SetFrameLevel(parent:GetFrameLevel() + 10)
    end
    toggleButton:SetScript("OnClick", function() setSearchShown(not isWanted()) end)
    updateToggle()
end

function MT:InitGearManagerIconSearch()
    local popup = getPopup()
    if not popup or not MT.AIS or popup.MacroToolkitHooked then return end
    popup.MacroToolkitHooked = true
    createToggle(popup)
    popup:HookScript("OnShow", function() setSearchShown(isWanted()) end)
    popup:HookScript("OnHide", function() if win then win:Hide() end end)
end
