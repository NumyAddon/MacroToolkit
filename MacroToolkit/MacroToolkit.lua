--- @class MacroToolkit
local MT = MacroToolkit
local MTF
local L, _G = MT.L, _G
local LSM = MT.LS("LibSharedMedia-3.0")
local format, string, table, date, ipairs, pairs, select, tostring, strsplit, tonumber = format, string, table, date, ipairs, pairs, select, tostring, strsplit, tonumber
local max, mod, strlenutf8, floor, print, assert, loadstring, type, tinsert = max, mod, strlenutf8, floor, print, assert, loadstring, type, tinsert
local GetNumMacros, GetMacroInfo, EditMacro, DeleteMacro, CreateMacro, GetMacroBody, PickupMacro = GetNumMacros, GetMacroInfo, EditMacro, DeleteMacro, CreateMacro, GetMacroBody, PickupMacro
local IsPassiveSpell, GetItemSpell, IsModifiedClick, GetSpellBookItemName, GetBindingKey = IsPassiveSpell, GetItemSpell, IsModifiedClick, GetSpellBookItemName, GetBindingKey
local GetItemInfo = (GetItemInfo or C_Item.GetItemInfo)
local UnitName, SetBinding, SecureCmdOptionParse, GetContainerItemInfo, PickupContainerItem = UnitName, SetBinding, SecureCmdOptionParse, GetContainerItemInfo, PickupContainerItem
local BreakUpLargeNumbers, DeleteCursorItem, GetContainerNumSlots, UnitAura, GetNumGroupMembers = BreakUpLargeNumbers, DeleteCursorItem, GetContainerNumSlots, UnitAura, GetNumGroupMembers
local UseContainerItem, SetCVar, SetRaidTarget, PlaySound, HideUIPanel = UseContainerItem, SetCVar, SetRaidTarget, PlaySound, HideUIPanel
local PanelTemplates_GetSelectedTab, StaticPopup_Show, SpellBook_GetSpellBookSlot = PanelTemplates_GetSelectedTab, StaticPopup_Show, SpellBook_GetSpellBookSlot
local CreateFrame, GetBindingText, InCombatLockdown, CursorHasMacro, GetCursorInfo, ClearCursor = CreateFrame, GetBindingText, InCombatLockdown, CursorHasMacro, GetCursorInfo, ClearCursor
local MAX_ACCOUNT_MACROS = MAX_ACCOUNT_MACROS or Constants.MacroConsts.MAX_ACCOUNT_MACROS
local MAX_CHARACTER_MACROS = MAX_CHARACTER_MACROS or Constants.MacroConsts.MAX_CHARACTER_MACROS

local ChatEdit_InsertLink = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
local SendChatMessage = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage

local NUM_MACROS_PER_ROW = 6
-- what a macro slot holds, and what a secure button's macrotext runs
local MAX_MACRO_CHARACTERS = 255
--- @type table<number, string|false> extra macro texts to give to their buttons once combat ends, false for a macro that is gone
local pendingExtraMacroText = {}

MT.Spells = {}
MT.defaults = {
    profile = {
        override = false,
        stringcolour = "ffffffff", emotecolour = "ffeedd82", scriptcolour = "ff696969",
        commandcolour = "ff00bfff", spellcolour = "ff9932cc", targetcolour = "ffffd700",
        conditioncolour = "ff8b5a2b", defaultcolour = "ffffffff", errorcolour = "ffff0000",
        itemcolour = "fff08080", mtcolour = "ffcd2ea9", seqcolour ="ff006600", comcolour="ff00aa00",
        usecolours = true, unknown = false, replacemt = true, doublewide = false,
        viscondtions = true, visoptionsbutton = true, viscustom = true, hidepopup = false,
        visaddscript = true, visaddslot = true, viscrest = false,
        visbackup = true, visclear = true, visshare = true, useiconlib = true,
        viserrors = true, vismacrobox = true,
        visshorten = true, visbind = true, visdrake = false,
        --escape = true,
        confirmdelete = true,
        x = (UIParent:GetWidth() - 638) / 2,
        y = (UIParent:GetHeight() - 424) / 2,
        height = 424, largepopup = false,
        fonts = {edfont = "Friz Quadrata TT", edsize = 10, errfont = "Friz Quadrata TT", errsize = 10,
            mfont = "Friz Quadrata TT", mifont = "Friz Quadrata TT", misize = 10},
    },
    global = {custom = {}, extra = {}, allcharmacros = true},
    char = {wodupgrade = false, macros = {}},
}

local function showtoolkit()
    local ignore = MTF:IsShown()
    if MT.MTSF then ignore = ignore or MT.MTSF:IsShown() end
    if MT.MTBF then ignore = ignore or MT.MTBF:IsShown() end
    if not ignore then MTF:Show() end
end

function MT:eventHandler(this, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if arg1 == "MacroToolkit" then
            _G.SLASH_MACROTOOLKIT_CMD1 = format("%smac", MT.slash)
            _G.SLASH_MACROTOOLKIT_CMD2 = format("%smtoolkit", MT.slash)
            _G.SLASH_MACROTOOLKIT_CMD3 = format("%smacrotoolkit", MT.slash)
            SlashCmdList["MACROTOOLKIT_CMD"] = showtoolkit
            for i, s in ipairs(MT.scripts) do
                _G[format("SLASH_MACROTOOLKIT_%s%d", string.upper(s[2]), 1)] = format("%s%s", MT.slash, s[2])
                SlashCmdList[format("MACROTOOLKIT_%s", string.upper(s[2]))] = function(input) MT:DoMTMacroCommand(s[2], input) end
            end
            MT.db = MT.LS("AceDB-3.0"):New("MacroToolkitDB", MT.defaults, "profile")
            if not C_AddOns.IsAddOnLoaded("Blizzard_MacroUI") then C_AddOns.LoadAddOn("Blizzard_MacroUI") end
            if not MT.db.global.custom then MT.db.global.custom = {} end
            if not MT.db.global.extra then MT.db.global.extra = {} end
            for _, c in ipairs(MT.db.global.custom) do
                _G[format("SLASH_MACROTOOLKIT_CUSTOM_%s%d", string.upper(c.n), 1)] = format("%s%s", MT.slash, c.n)
                SlashCmdList[format("MACROTOOLKIT_CUSTOM_%s", string.upper(c.n))] = function(input) MT:DoCustomCommand(c.s, input) end
            end
        elseif arg1 == "Blizzard_MacroUI" then
            hooksecurefunc('ShowMacroFrame', function()
                if not MT.db.profile.override then return; end
                HideUIPanel(MacroFrame);
                MTF:Show();
            end);
            if MT.db.profile.override then
                MT.origMTText = MT.origMTText or MacroFrameText
                MacroFrameText = MacroToolkitText or MacroFrameText
            end
            local mtbutton = CreateFrame("Button", "MacroToolkitOpen", MacroFrame, "UIPanelButtonTemplate")
            mtbutton:SetText(L["Toolkit"])
            mtbutton:SetSize(94, 22)
            mtbutton:SetPoint("LEFT", MacroDeleteButton, "RIGHT")
            mtbutton:SetScript("OnClick",
                function()
                    HideUIPanel(MacroFrame)
                    MTF:Show()
                end)
        --- breaks on wrath classic
        --- @TODO: found out if we care
        --elseif arg1 == "Blizzard_TradeSkillUI" then
        --	--override code to handle tradeskill links
        --	local function btsui_onclick()
        --		local activeEditBox =  ChatEdit_GetActiveWindow()
        --		local activeMacroFrameText
        --		if MacroFrameText and MacroFrameText:IsShown() and MacroFrameText:HasFocus() then
        --			activeMacroFrameText = MacroFrameText
        --		elseif MacroToolkitText:IsShown() and MacroToolkitText:HasFocus() then
        --			activeMacroFrameText = MacroToolkitText
        --		end
        --		if activeMacroFrameText then
        --			--local link = GetTradeSkillListLink()
        --			local link = C_TradeSkillUI.GetTradeSkillListLink()
        --			local text = format("%s%s", activeMacroFrameText:GetText(), link)
        --			if 255 >= strlenutf8(text) then activeMacroFrameText:Insert(link) end
        --		elseif activeEditBox then
        --			--local link = GetTradeSkillListLink()
        --			-- ticket 134 - fix by picro
        --			local link = C_TradeSkillUI.GetTradeSkillListLink()
        --			if not ChatEdit_InsertLink(link) then assert(activeEditBox:GetName(), "Failed to add tradeskill link") end
        --		--else ToggleDropDownMenu(1, nil, TradeSkillLinkDropDown, "TradeSkillLinkFrame", 25, 25) end
        --		else ToggleDropDownMenu(1, nil, TradeSkillFrame.LinkToDropDown, TradeSkillFrame.LinkToButton, 25, 25) end
        --		--PlaySound("igMainMenuOptionCheckBoxOn")
        --		PlaySound(856)
        --	end
        --	--TradeSkillLinkButton:SetScript("OnClick", btsui_onclick)
        --	TradeSkillFrame.LinkToButton:SetScript("OnClick", btsui_onclick)
        end
    elseif event == "PLAYER_LOGIN" then
        MT:CreateOptions()
        MTF = MT:CreateMTFrame()
        MT:SetMacros(true)
        MT.db.char.classFile = select(2, UnitClass('player'))
        MT:MoveExtraBackups()
        MT:ConvertExtendedMacros()
        if MT.db.global.allcharmacros then
            local numMacros = select(2, GetNumMacros())
            MT.db.char.macros = {}
            for m = MAX_ACCOUNT_MACROS + 1, MAX_ACCOUNT_MACROS + numMacros do
                local name, _, body = GetMacroInfo(m)
                local texture = MT:GetPickedMacroIcon(m)
                MT.db.char.macros[m] = {name = name, icon = string.gsub(string.upper(texture), "INTERFACE\\ICONS\\", ""), body = body}
            end
        end
        for index, extra in pairs(MT.db.global.extra) do
            -- from when an extra macro could be 1024 characters; a secure button no longer runs that much
            local body = extra.body or ""
            extra.body = MT:TruncateMacroBody(body)
            if extra.body ~= body then
                DEFAULT_CHAT_FRAME:AddMessage(format("|cff99cce6Macro Toolkit:|r %s", format(L["%s was longer than %d characters and has been cut off"], extra.name, MAX_MACRO_CHARACTERS)))
            end
            MT:SetExtraMacroText(index, extra.body)
        end
        if not MT.db.profile.usecolours then MacroToolkitFauxScrollFrame:Hide() end
        if not MT.db.profile.viserrors then
            MacroToolkitErrorBg:Hide()
            MacroToolkitErrorScrollFrame:Hide()
        end
        MTF:Hide()
        if C_AddOns.IsAddOnLoaded("ElvUI") then MT:ApplyElvSkin() end
        MT.AC = MT.LS("AceComm-3.0")
        MT.AC:RegisterComm("MacroToolkit", function(...) MT:ReceiveMacro(...) end)
        -- the icon search's data, MacroToolkitIcons included, loads once the frame is first shown, see iconsearch.lua
        MT:SetUpIconSearchWarmUp()
    elseif event == "PLAYER_REGEN_ENABLED" then
        MT.frame:UnregisterEvent(event)
        MT:ConvertExtendedMacros()
        for index, body in pairs(pendingExtraMacroText) do MT:SetExtraMacroText(index, body or nil) end
        wipe(pendingExtraMacroText)
    end
end

--- Cuts a macro body down to what a macro slot holds. The cut is at the last line break that fits, where there is one:
--- half a line could be another command.
function MT:TruncateMacroBody(body)
    if strlenutf8(body) <= MAX_MACRO_CHARACTERS then return body end
    local characters, bytes = 0, 0
    for character in string.gmatch(body, "[^\128-\191][\128-\191]*") do
        if characters == MAX_MACRO_CHARACTERS then break end
        characters = characters + 1
        bytes = bytes + string.len(character)
    end
    local cut = string.sub(body, 1, bytes)
    if string.sub(body, bytes + 1, bytes + 1) == "\n" then return cut end
    local wholeLines = string.match(cut, "^(.*)\n")
    return (wholeLines and wholeLines ~= "") and wholeLines or cut
end

--- Extended macros are dead. This "unextends" remaining macros
function MT:ConvertExtendedMacros()
    local accountTexts, characterTexts = MT.db.global.extended, MT.db.char.extended
    if not (accountTexts or characterTexts) then return end
    if InCombatLockdown() then
        MT.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    -- without any macro the macros may not have loaded yet: keep the stored texts for the next login
    local numAccountMacros, numCharacterMacros = GetNumMacros()
    if numAccountMacros + numCharacterMacros == 0 then return end
    for slot = 1, MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS do
        local name, _, body = GetMacroInfo(slot)
        if body then
            local index = tonumber(string.match(body, "MTSBP?(%d+)") or string.match(body, "MacroToolkitSecureButton(%d+)"))
            -- a higher number is an extra macro's button, which the user's own macro clicks
            if index and index <= MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS then
                local key = tostring(index)
                local stored = (accountTexts and accountTexts[key]) or (characterTexts and characterTexts[key])
                if stored and stored.body then
                    local newBody = MT:TruncateMacroBody(stored.body)
                    EditMacro(slot, nil, nil, newBody)
                    if newBody ~= stored.body then
                        DEFAULT_CHAT_FRAME:AddMessage(format("|cff99cce6Macro Toolkit:|r %s", format(L["%s was longer than %d characters and has been cut off"], name, MAX_MACRO_CHARACTERS)))
                    end
                end
            end
        end
    end
    MT.db.global.extended = nil
    MT.db.char.extended = nil
end

--- Gives an extra macro's text to its secure button. The button is named after the macro's index, MTSB1001 and up,
--- because key bindings and /click lines refer to it by that name. It is made when its macro first needs one, and
--- stays for the next macro that gets the same index. In combat the text is set once combat ends.
--- @param index number|string
--- @param body string? nil when the macro is gone
function MT:SetExtraMacroText(index, body)
    index = tonumber(index)
    if InCombatLockdown() then
        pendingExtraMacroText[index] = body or false
        MT.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    local name = format("MTSB%d", index)
    local button = _G[name]
    if not button then
        if not body then return end
        button = CreateFrame("Button", name, nil, "SecureActionButtonTemplate, SecureHandlerBaseTemplate")
        button:SetID(index)
        button:SetAttribute("type", "macro")
        button:RegisterForClicks("AnyDown")
        -- as of 10.0.2 this makes the button act on key down, whatever the ActionButtonUseKeyDown CVar says
        button:SetAttribute("pressAndHoldAction", "1")
    end
    button:SetAttribute("macrotext", body or "")
end

--- @return string index the lowest index no extra macro uses, as the key into db.global.extra
function MT:GetNextExtraIndex()
    for index = 1001, 1000 + MT.MAX_EXTRA_MACROS do
        if not MT.db.global.extra[tostring(index)] then return tostring(index) end
    end
    return tostring(1000 + MT.MAX_EXTRA_MACROS)
end

--- @param tab number 1 for the account's macros, 2 for the character's, 3 for the extra macros
--- @return table backups that tab's backups, oldest first
function MT:GetBackupList(tab)
    local db = (tab == 2) and MT.db.char or MT.db.global
    local key = (tab == 3) and "ebackups" or "backups"
    if not db[key] then db[key] = {} end
    return db[key]
end

--- Backups of the extra macros used to be saved among the account's backups, where the extra tab never listed them.
function MT:MoveExtraBackups()
    local backups = MT.db.global.backups
    if not backups then return end
    for i = #backups, 1, -1 do
        local first = backups[i].m and backups[i].m[1]
        if first and first.index > 1000 then
            table.insert(MT:GetBackupList(3), 1, table.remove(backups, i))
        end
    end
end

function MT:GetBackups()
    local blist = {}
    for _, d in ipairs(MT:GetBackupList(PanelTemplates_GetSelectedTab(MTF))) do blist[d.d] = d.d end
    return blist
end

function MT:ClearAllMacros()
    local tab = PanelTemplates_GetSelectedTab(MTF)
    local mstart = (tab == 1) and 1 or (MAX_ACCOUNT_MACROS + 1)
    local mend = (tab == 1) and MAX_ACCOUNT_MACROS or (MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS)
    if tab < 3 then
        for m = mend, mstart, -1 do
            DeleteMacro(m)
            MT:MacroFrameUpdate()
        end
    else
        for index in pairs(MT.db.global.extra) do MT:SetExtraMacroText(index) end
        MT.db.global.extra = {}
        MT:MacroFrameUpdate()
    end
    MT:HideDetails()
    MacroToolkitText:SetText("")
    MacroToolkitFauxText:SetText("")
    MTF.selectedMacro = nil
    MacroToolkitSelMacroName:SetText("")
end

function MT:HexToRGB(hex)
    local ahex, rhex, ghex, bhex = string.sub(hex, 1, 2), string.sub(hex, 3, 4), string.sub(hex, 5, 6), string.sub(hex, 7, 8)
    return tonumber(rhex, 16) / 255, tonumber(ghex, 16) / 255, tonumber(bhex, 16) / 255, tonumber(ahex, 16) / 255
end

function MT:RGBToHex(r, g, b, a)
    r = r <= 1 and r >= 0 and r or 0
    g = g <= 1 and g >= 0 and g or 0
    b = b <= 1 and b >= 0 and b or 0
    a = a <= 1 and a >= 0 and a or 0
    return string.format("%.2x%.2x%.2x%.2x", a*255, r*255, g*255, b*255)
end

function MT:DoCustomCommand(luatext, input)
    local a1, a2, a3, a4 = strsplit(" ", input)
    if not a1 then a1, a2, a3, a4 = strsplit(",", input) end
    local script = string.format("local arg1, arg2, arg3, arg4 = \"%s\", \"%s\", \"%s\", \"%s\"\n%s", a1 or "", a2 or "", a3 or "", a4 or "", luatext)
    assert(loadstring(script))()
end

function MT:DoMTMacroCommand(command, parameters)
    if command == "mtce" then UIErrorsFrame:Clear()
    elseif command == "mteo" then UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
    elseif command == "mtex" then UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
    elseif command == "mtrp" then SummonRandomCritter()
    elseif command == "mtso" then SetCVar("Sound_EnableSFX", 1)
    elseif command == "mtsx" then SetCVar("Sound_EnableSFX", 0)
    elseif command == "mtrt" then
        local t, m = strsplit(" ", parameters)
        SetRaidTarget(t, m)
    elseif command == "mtfm" then
        if parameters then
            -- ticket 132 solution provided by Merlin_vr1
            if SecureCmdOptionParse(parameters) then C_MountJournal.SummonByID(0) end
        else C_MountJournal.Summon(0) end
    elseif command == "mtev" then VehicleExit()
    elseif command == "mtmc" then
        SetMapToCurrentZone()
        local x, y = GetPlayerMapPosition("player")
        print(format("%.1f %.1f", x*100, y*100))
    elseif command == "mttc" then ShowCloak(not ShowingCloak())
    elseif command == "mtth" then ShowHelm(not ShowingHelm())
    elseif command == "mtep" then for seat = 1,2 do if CanEjectPassengerFromSeat(seat) then EjectPassengerFromSeat(seat) end end
    elseif command == "mtsg" then
        local GetContainerItemInfo, GetItemInfo, UseContainerItem, cash = GetContainerItemInfo, GetItemInfo, UseContainerItem, 0
        for bag = 0, 4 do
            for slot = 1, GetContainerNumSlots(bag) do
                local _, qty, _, _, _, _, itemlink = GetContainerItemInfo(bag, slot)
                if string.find(itemlink or "", "9d9d9d") then
                    local vendorprice = select(11, GetItemInfo(itemlink)) * qty
                    cash = cash + vendorprice
                    UseContainerItem(bag, slot)
                end
            end
        end
        local gold = floor(cash / (_G.COPPER_PER_SILVER * _G.SILVER_PER_GOLD))
        local goldDisplay = BreakUpLargeNumbers(gold)
        local silver = floor((cash - (gold * _G.COPPER_PER_SILVER * _G.SILVER_PER_GOLD)) / _G.COPPER_PER_SILVER)
        local copper = mod(cash, _G.COPPER_PER_SILVER)
        local goldtexture = "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12|t"
        local silvertexture = "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12|t"
        local coppertexture = "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12|t"
        print(format("%s: %s%s%s%s%s%s", L["Sell grey items"], gold, goldtexture, silver, silvertexture, copper, coppertexture))
    elseif command == "mtdg" then
        local GetContainerItemInfo, GetItemInfo, PickupContainerItem, DeleteCursorItem = GetContainerItemInfo, GetItemInfo, PickupContainerItem, DeleteCursorItem
        for bag = 0, 4 do
            for slot = 1, GetContainerNumSlots(bag) do
                local itemlink = select(7, GetContainerItemInfo(bag, slot))
                if string.find(itemlink or "", "9d9d9d") then
                    PickupContainerItem(bag, slot)
                    DeleteCursorItem()
                end
            end
        end
    elseif command == "mtnb" then
        local UnitAura, UnitName = UnitAura, UnitName
        local msg = format("%s: ", L["No food buff"])
        local ppl = _G.NONE
        for member = 1, GetNumGroupMembers() do
            for buff = 1, 41 do
                local aura = UnitAura(format("raid%d", member), buff)
                if aura == L["Well Fed"] or aura == L["Food"] then break
                elseif buff == 41 and aura ~= L["Well Fed"] then ppl = format("%s%s ", ppl, UnitName(format("raid%d", member))) end
            end
        end
        SendChatMessage(format("%s%s", msg, ppl), MT.channel or "raid")
    elseif command == "mtnf" then
        local UnitAura, UnitName = UnitAura, UnitName
        local msg = format("%s: ", L["No flask"])
        local ppl = _G.NONE
        for member = 1, GetNumGroupMembers() do
            for buff = 1, 41 do
                local aura = UnitAura(format("raid%d", member), buff)
                if aura then
                    if string.find(aura, L["Flask"])or string.find(aura, L["Distilled"])then break end
                elseif buff == 41 then ppl = format("%s%s ", ppl, UnitName(format("raid%d", member))) end
            end
        end
        SendChatMessage(format("%s%s", msg, ppl), "raid")
    elseif command == "mtp" then
        parameters = string.lower(parameters)
        local conditions, msg, chan, target, ctarget, execute
        local cs, ce = string.find(parameters, "%[.+%]%s+")
        if cs then
            conditions = string.sub(parameters, cs, ce)
            execute, ctarget = SecureCmdOptionParse(format("%s%s %s", MT.slash, MT.target, conditions))
            if not execute then return end
            msg = string.sub(parameters, ce + 1)
        else msg = parameters end
        chan = string.match(msg, "raid ") or string.match(msg, "chat ") or string.match(msg, "guild ") or string.match(msg, "party ")
        if chan then
            cs, ce = string.find(msg, chan)
            msg = string.sub(msg, ce + 1)
        else chan = "chat " end
        local t = string.match(msg, "%%(.)")
        if t == "t" then target = UnitName("target")
        elseif t == "f" then target = UnitName("focus")
        elseif t == "c" then
            if ctarget then target = UnitName(ctarget)
            else return end
        end
        if t then
            if not target then return
            else msg = string.gsub(msg, format("%%%%%s", t), target) end
        end
        chan = string.sub(chan, 1, string.len(chan) - 1)
        if chan == "chat" then DEFAULT_CHAT_FRAME:AddMessage(format("|cff99cce6%s|r", msg))
        else SendChatMessage(msg, chan) end
    end
end

function MT:FindScript(scriptname) for _, s in ipairs(MT.scripts) do if s[1] == scriptname then return s end end end

function MT:ShowShortened(chars)
    if not MT.db.profile.hidepopup then -- ticket 147
        StaticPopupDialogs["MACROTOOLKIT_SHORTENED"] = {
            text = string.format((chars == 1) and L["Macro shortened by %d character"] or L["Macro shortened by %d characters"], chars),
            button1 = _G.OKAY, timeout = 0, exclusive = 1, whileDead = 1, hideOnEscape = 1}
        StaticPopup_Show("MACROTOOLKIT_SHORTENED")
    else --PlaySound("igCharacterInfoOpen") end
        PlaySound(839) end
end

function MT:SetMacros(account, extra, copy)
    MTF.macroBase = account and 0 or MAX_ACCOUNT_MACROS
    MTF.macroMax = account and MAX_ACCOUNT_MACROS or MAX_CHARACTER_MACROS
    if extra then
        if MT:CountExtra() > 0 then
            MTF.selectedMacro = 1001
        else
            MTF.selectedMacro = nil
        end
        MTF.macroBase = 1000
        MTF.macroMax = MT.MAX_EXTRA_MACROS
    elseif copy then
        MTF.selectedMacro = 1
        MTF.macroBase = 1
    else
        local numAccountMacros, numCharacterMacros = GetNumMacros()
        if (account and numAccountMacros or numCharacterMacros) > 0 then MTF.selectedMacro = MTF.macroBase + 1
        else MTF.selectedMacro = nil end
    end
end

function MT:FormatMacro(macrotext)
    if macrotext == "" then return "", "" end
    local lines = {strsplit("\n", macrotext)}
    local mout, eout = "", ""
    if macrotext:len() > MAX_MACRO_CHARACTERS then
        eout = L["Extended macros are no longer supported in this version of WoW. Please shorten your macro."] .. "\n"
    end
    for n, l in ipairs(lines) do
        if l == "" then mout = format("%s\n", mout)
        else
            local f, err = MT:ParseMacro(l)
            if not f then break end
            mout = format("%s%s\n", mout, f)
            for _, e in ipairs(err) do eout = format("%s%s\n", eout, e) end
        end
    end
    mout = string.sub(mout, 1, strlenutf8(mout) - 1)
    return mout, eout
end

function MT:UpdateCharLimit()
    if not MTF.selectedMacro then return end
    local dct = MacroToolkitText:GetText()
    local chars = strlenutf8(dct)
    if chars > MAX_MACRO_CHARACTERS then
        dct = string.sub(dct, 1, MAX_MACRO_CHARACTERS)
        MacroToolkitText:SetText(dct)
        chars = strlenutf8(dct)
    end
    MacroToolkitLimit:SetFormattedText("|cffffffff" .. L["%d of %d characters used"], chars, MAX_MACRO_CHARACTERS)
end

function MT:UpdateErrors(errortext)
    MacroToolkitErrors:SetText(errortext)
    local icon, tt = MacroToolkitErrorIcon, GameTooltip
    if errortext ~= "" then
        icon:Show()
        icon:SetScript("OnEnter",
            function()
                tt:SetOwner(icon, "ANCHOR_LEFT")
                tt:ClearLines()
                tt:AddLine(_G.ERRORS)
                local lines = {strsplit("\n", errortext)}
                for _, l in ipairs(lines) do tt:AddLine(format("|cffffffff%s", l)) end
                tt:Show()
            end)
    else icon:Hide() end
end

function MT:CountExtra()
    local count = 0
    for i, e in pairs(MT.db.global.extra) do count = count + 1 end
    return count
end

function MT:SelOnClick(this)
    if InCombatLockdown() then return end
    this:SetChecked(false)
    PickupMacro(MTF.selectedMacro)
end

function MT:MacroFrameUpdate()
    local numMacros
    local numAccountMacros, numCharacterMacros = GetNumMacros()
    local macroButtonName, macroButton, macroIcon, macroName, macroUnbound
    local name, texture, body
    local tab = PanelTemplates_GetSelectedTab(MTF)
    local exmacros = {}

    numMacros = (MTF.macroBase == 0) and numAccountMacros or numCharacterMacros
    if MT.MTCF then if MT.MTCF:IsShown() then tab = 4 end end
    local maxMacroButtons = max(MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS, MT.MAX_EXTRA_MACROS)
    if tab == 3 then
        numMacros = MT:CountExtra()
        for i, exm in pairs(MT.db.global.extra) do table.insert(exmacros, {name = exm.name, texture = exm.texture, body = exm.body, index = i}) end
        table.sort(exmacros, function(a, b) return (a.name or "") < (b.name or "") end)
    elseif tab == 2 then
        if numMacros == MAX_CHARACTER_MACROS then MacroToolkitCopyButton:Disable()
        else MacroToolkitCopyButton:Enable() end
    elseif tab == 4 then
        maxMacroButtons = MAX_CHARACTER_MACROS
        numMacros = 0
        if MT.charcopy then
            if MacroToolkitDB.char[MT.charcopy].extended then
                for i, exm in pairs(MacroToolkitDB.char[MT.charcopy].extended) do
                    if tonumber(i) > MAX_ACCOUNT_MACROS then
                        local mname = (exm.name == "") and "xxx" or exm.name
                        local micon = (exm.icon == "") and "INV_MISC_QUESTIONMARK" or exm.icon
                        table.insert(exmacros, {name = mname, texture = micon, body = exm.body})
                        numMacros = numMacros + 1
                    end
                end
            end
            if MT.db.global.allcharmacros then
                if MacroToolkitDB.char[MT.charcopy].macros then
                    for _, m in pairs(MacroToolkitDB.char[MT.charcopy].macros) do
                        table.insert(exmacros, {name = m.name, texture = m.icon, body = m.body})
                        numMacros = numMacros + 1
                    end
                end
            end
            table.sort(exmacros, function(a, b) return a.name < b.name end)
        end
    end
    --local fsize = select(2, MacroToolkitButton1Name:GetFont())
    local font = LSM:Fetch(LSM.MediaType.FONT, MT.db.profile.fonts.mifont)
    local k1, k2
    local bname = (tab == 4) and "MacroToolkitCButton" or "MacroToolkitButton"

    for i = 1, maxMacroButtons do
        macroButtonName = format("%s%d", bname, i)
        macroButton = _G[macroButtonName]
        macroIcon = macroButton.Icon --_G[format("%sIcon", macroButtonName)]
        macroName = _G[format("%sName", macroButtonName)]
        macroUnbound = _G[format("%sUnbound", macroButtonName)]
        macroName:SetFont(font, MT.db.profile.fonts.misize, "")
        --macroButton:SetChecked(false)
        if i <= MTF.macroMax then
            if i <= numMacros then
                macroUnbound:Hide()
                if tab == 3 then
                    local em = exmacros[i]
                    if em then
                        if em.texture then	-- ticket 76
                            texture = tonumber(em.texture) or format("Interface\\Icons\\%s", em.texture)
                            name, body = em.name, em.body
                            local commandName = format("CLICK MTSB%d:LeftButton", em.index)
                            k1, k2 = GetBindingKey(commandName)
                            if not (k1 or k2) then macroUnbound:Show() end
                            macroButton.extra = tonumber(em.index)
                        end
                    end
                elseif tab == 4 then
                    local em = exmacros[i]
                    texture = tonumber(em.texture) or format("Interface\\Icons\\%s", em.texture)
                    name, body = em.name, em.body
                else name, texture, body = GetMacroInfo(MTF.macroBase + i) end
                macroIcon:SetTexture(texture)
                macroName:SetText(name)
                macroButton:Enable()
                -- Highlight Selected Macro
                local pos
                if MTF.selectedMacro then pos = ((tab == 3) and MTF.extrapos or (MTF.selectedMacro - MTF.macroBase)) end
                if tab == 4 then pos = MT.MTCF.selectedMacro end
                if MTF.selectedMacro and i == pos then
                    macroButton:OnClick()
                    if tab < 4 then MacroToolkitSelMacroName:SetText(name)
                    else MacroToolkitCSelMacroName:SetText(name) end
                    if tab == 3 then
                        MacroToolkitSelMacroButton:SetScript("OnClick", function(this) this:SetChecked(false) end)
                        if not (k1 or k2) then MacroToolkitLimit:SetText(_G.NOT_BOUND)
                        else
                            if k1 then MacroToolkitLimit:SetText(GetBindingText(k1, "KEY_"))
                            elseif k2 then MacroToolkitLimit:SetText(GetBindingText(k2, "KEY_")) end
                        end
                    else
                        MacroToolkitSelMacroButton:SetScript("OnClick", function(this) MT:SelOnClick(this) end)
                    end
                    body = body or ""
                    local m, e = MT:FormatMacro(body)
                    if tab < 4 then
                        MacroToolkitText:SetText(body)
                        MacroToolkitFauxText:SetText(m)
                        MT:UpdateErrors(e)
                        MacroToolkitSelMacroButton:SetID(i)
                        MacroToolkitSelMacroButton.Icon:SetTexture(texture)
                        if MT.MTPF then
                            local picked = texture
                            if tab < 3 then picked = MT:GetPickedMacroIcon(MTF.macroBase + i) end
                            if type(picked) == "number" then
                                MT.MTPF.selectedIconTexture = picked
                            else
                                if picked then
                                    MT.MTPF.selectedIconTexture = string.gsub(string.upper(picked), "INTERFACE\\ICONS\\", "")
                                else
                                    MT.MTPF.selectedIconTexture = nil
                                end
                            end
                        end
                    else
                        MacroToolkitCText:SetText(body)
                        MacroToolkitCFauxText:SetText(m)
                        MacroToolkitCSelMacroButton:SetID(i)
                        MacroToolkitCSelMacroButton.Icon:SetTexture(texture)
                    end
                else macroButton:SetChecked(false) end
            else
                macroButton:SetChecked(false)
                if tab == 3 then macroButton.extra = 1000 + i end
                macroIcon:SetTexture("")
                macroName:SetText("")
                macroUnbound:Hide()
            end
            macroButton:Show()
        else macroButton:Hide() end
    end

    -- Macro Details
    if MTF.selectedMacro ~= nil then
        MT:ShowDetails()
        MacroToolkitDelete:Enable()
        MacroToolkitShorten:Enable()
        MacroToolkitBackup:Enable()
        MacroToolkitShare:Enable()
        MacroToolkitBind:Enable()
        MacroToolkitConditions:Enable()
    else
        MT:HideDetails()
        MacroToolkitDelete:Disable()
        MacroToolkitShorten:Disable()
        MacroToolkitBackup:Disable()
        MacroToolkitShare:Disable()
        MacroToolkitBind:Disable()
        MacroToolkitConditions:Disable()
    end

    --Update New Button
    if numMacros < MTF.macroMax then MacroToolkitNew:Enable()
    else MacroToolkitNew:Disable() end

    -- Disable Buttons
    if MT.MTPF then
        if MT.MTPF:IsShown() then
            MacroToolkitEdit:Disable()
            MacroToolkitDelete:Disable()
            MacroToolkitShorten:Disable()
            MacroToolkitBackup:Disable()
            MacroToolkitClear:Disable()
            MacroToolkitShare:Disable()
            MacroToolkitBind:Disable()
            MacroToolkitConditions:Disable()
        else
            MacroToolkitEdit:Enable()
            MacroToolkitDelete:Enable()
            MacroToolkitShorten:Enable()
            MacroToolkitBackup:Enable()
            MacroToolkitClear:Enable()
            MacroToolkitShare:Enable()
            MacroToolkitBind:Enable()
            MacroToolkitConditions:Enable()
        end
    end

    if not MTF.selectedMacro then
        MacroToolkitDelete:Disable()
        MacroToolkitShorten:Disable()
        MacroToolkitShare:Disable()
        MacroToolkitBind:Disable()
    end

    if numMacros > 0 then MacroToolkitClear:Enable()
    else MacroToolkitClear:Disable() end
end

function MT:ContainerOnLoad(container)
    Mixin(container, SelectorMixin)
    container.buttons = {}
    function container:EnumerateButtons()
        return pairs(self.buttons)
    end
    container:SetSelectedIndex(1)
    container.initialized = true

    local maxMacroButtons = (container:GetName() == "MacroToolkitCButtonContainer") and MAX_CHARACTER_MACROS or max(MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS, MT.MAX_EXTRA_MACROS)
    local bname = (container:GetName() == "MacroToolkitCButtonContainer") and "MacroToolkitCButton" or "MacroToolkitButton"
    local OnDragStart = function(button) if not InCombatLockdown() then PickupMacro(MTF.macroBase + button:GetID()) end end
    local OnClick = function(button, btn) self:MacroButtonOnClick(button, btn) end
    for i = 1, maxMacroButtons do
        local button = CreateFrame("CheckButton", format("%s%d", bname, i), container, "MacroToolkitButtonTemplate")
        container.buttons[button] = true
        container:RunSetup(button, i)
        button:HookScript("OnClick", OnClick)
        button:SetScript("OnDragStart", OnDragStart)
        button:SetID(i)
    end
    self:RepositionContainerButtons(container)
end

function MT:RepositionContainerButtons(container)
    local maxMacroButtons = (container:GetName() == "MacroToolkitCButtonContainer") and MAX_CHARACTER_MACROS or max(MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS, MT.MAX_EXTRA_MACROS)
    local bname = (container:GetName() == "MacroToolkitCButtonContainer") and "MacroToolkitCButton" or "MacroToolkitButton"
    local buttonWidth = 49
    local oldButtonsPerRow = container.buttonsPerRow
    local buttonsPerRow = math.max(6, math.floor((container:GetWidth() + 5) / buttonWidth))
    if buttonsPerRow == oldButtonsPerRow then return end
    container.buttonsPerRow = buttonsPerRow
    for i = 1, maxMacroButtons do
        local button = _G[format("%s%d", bname, i)]
        button:ClearAllPoints()
        if i == 1 then
            button:SetPoint("TOPLEFT", container, "TOPLEFT", 6, -6)
        elseif mod(i, buttonsPerRow) == 1 then
            button:SetPoint("TOP", _G[format("%s%d", bname, i - buttonsPerRow)], "BOTTOM", 0, -10)
        else
            button:SetPoint("LEFT", _G[format("%s%d", bname, i - 1)], "RIGHT", 13, 0)
        end
    end
end

function MT:MacroButtonOnClick(this, button)
    MT:SaveMacro()
    local tab = PanelTemplates_GetSelectedTab(MTF)
    MTF.selectedMacro = (tab == 3) and this.extra or (MTF.macroBase + this:GetID())
    if MT.MTCF then
        if MT.MTCF:IsShown() then
            tab = 4
            if _G[format("%sName", this:GetName())]:GetText() then
                MT.MTCF.selectedMacro = this:GetID()
                MacroToolkitCopy:Enable()
            end
        end
    end
    local name
    if tab == 3 then
        MTF.extra = this.extra
        MTF.extrapos = this:GetID()
        if MT.db.global.extra[tostring(this.extra)] then name = MT.db.global.extra[tostring(this.extra)].name end
    elseif tab == 4 then name = _G[format("%sName", this:GetName())]:GetText()
    else name = GetMacroInfo(MTF.selectedMacro) end
    if not name then
        if CursorHasMacro() and tab < 3 then
            local maxm = (tab == 1) and MAX_ACCOUNT_MACROS or MAX_CHARACTER_MACROS
            local mcount = select(tab, GetNumMacros())
            if maxm == mcount then
                StaticPopupDialogs.MACROTOOLKIT_ALERT.text = L["You have no more room for macros!"]
                StaticPopupDialogs.MACROTOOLKIT_ALERT.showAlert = 1
                StaticPopup_Show("MACROTOOLKIT_ALERT")
                MTF.selectedMacro = nil
                MT:HideDetails()
                MT:MacroFrameUpdate()
                return
            end
            local _, mid = GetCursorInfo()
            local name, _, body = GetMacroInfo(mid)
            local texture = MT:GetPickedMacroIcon(mid)
            texture = string.gsub(string.upper(texture), "INTERFACE\\ICONS\\", "")
            CreateMacro(name, texture, body, tab == 2)
            MT:MacroFrameUpdate()
            DeleteMacro(mid)
            ClearCursor()
        else
            MTF.selectedMacro = nil
            MT:HideDetails()
            MT:MacroFrameUpdate()
        end
    end
    MT:MacroFrameUpdate()
    if MT.MTPF then MT.MTPF:Hide() end
    MacroToolkitText:ClearFocus()
end

function MT:HideDetails()
    MacroToolkitEdit:Hide()
    MacroToolkitLimit:Hide()
    MacroToolkitText:Hide()
    MacroToolkitFauxText:Hide()
    MacroToolkitSelMacroName:Hide()
    MacroToolkitSelBg:Hide()
    MacroToolkitSelMacroButton:Hide()
end

function MT:ShowDetails()
    MacroToolkitEdit:Show()
    MacroToolkitLimit:Show()
    MacroToolkitEnterText:Show()
    MacroToolkitText:Show()
    MacroToolkitFauxText:Show()
    MacroToolkitSelMacroName:Show()
    MacroToolkitSelBg:Show()
    MacroToolkitSelMacroButton:Show()
    MacroToolkitShorten:Enable()
end

function MT:SaveMacro()
    if InCombatLockdown() then
        MT:CombatMessage()
        return
    end
    if MTF.textChanged and MTF.selectedMacro then
        if MTF.selectedMacro > 1000 then
            --if not MTF.extra then return end
            if not MT.db.global.extra then MT.db.global.extra = {} end
            if not MT.db.global.extra[tostring(MTF.selectedMacro)] then MT.db.global.extra[tostring(MTF.selectedMacro)] = {} end
            MT.db.global.extra[tostring(MTF.selectedMacro)].body = MacroToolkitText:GetText()
            MT:SetExtraMacroText(MTF.selectedMacro, MacroToolkitText:GetText())
        else EditMacro(MTF.selectedMacro, nil, nil, MacroToolkitText:GetText()) end
        MTF.textChanged = nil
    end
end
-- the icon popup's New and Change buttons call it right before opening the popup
local NumyFunctionProfiler = _G.NumyFunctionProfiler
if NumyFunctionProfiler then NumyFunctionProfiler:WrapInPlace("MacroToolkit", "MT", MT, "SaveMacro") end

function MT:GetBackupName()
    local tab = PanelTemplates_GetSelectedTab(MTF)
    local mtype = _G[format("MacroToolkitFrameTab%d", tab)]:GetText()
    StaticPopupDialogs.MACROTOOLKIT_BACKUPNAME.text = format("|cffeedd82%s|r\n\n%s", mtype, L["Enter a name for this backup"])
    StaticPopup_Show("MACROTOOLKIT_BACKUPNAME")
end

--- @param dialog StaticPopupTemplate
function MT:SetBackupName(dialog)
    local editBox = dialog.GetEditBox and dialog:GetEditBox() or dialog.editBox;
    local name = editBox:GetText() or ""
    dialog:Hide()
    MT:BackupMacros(name)
end

function MT:BackupMacros(backupname)
    local macros = {n=backupname, d=date(L["datetime format"]), m={}}
    local tab = PanelTemplates_GetSelectedTab(MTF)
    if tab == 3 then
        for index, em in pairs(MT.db.global.extra) do
            table.insert(macros.m, {index = tonumber(index), icon = em.texture, body = em.body, name = em.name})
        end
        table.sort(macros.m, function(a, b) return a.index < b.index end)
    else
        local start = (tab == 1) and 1 or (MAX_ACCOUNT_MACROS + 1)
        local finish = (tab == 1) and MAX_ACCOUNT_MACROS or (MAX_ACCOUNT_MACROS + MAX_CHARACTER_MACROS)
        for m = start, finish do
            local name, _, body = GetMacroInfo(m)
            if name then
                local texture = MT:GetPickedMacroIcon(m)
                if type(texture) ~= "number" then texture = string.gsub(string.upper(texture), "INTERFACE\\ICONS\\", "") end
                table.insert(macros.m, {index = m, icon = texture, body = body, name = name})
            end
        end
    end
    table.insert(MT:GetBackupList(tab), macros)
    MT:SetLastBackupDate()
    MT:GetLastBackupDate()
end

function MT:SetLastBackupDate()
    local tab = PanelTemplates_GetSelectedTab(MTF)
    local var = (tab == 1) and "global" or "char"
    local backup = (tab == 3) and MT:GetBackupList(3) or MT.db[var]
    backup.lastbackup = date(L["datetime format"])
end

function MT:IsSecureAction(action)
    if string.find(action, "TARGET") or string.find(action, "ACTIONBUTTON") then return true end
    local secureactions = {"TURNLEFT", "TURNRIGHT", "STRAFERIGHT", "STRAFELEFT", "MOVEBACKWARD", "ATTACKTARGET", "MOVEFORWARD", "SITORSTAND", "PITCHUP", "PITCHDOWN", "TOGGLEAUTORUN", "TOGGLERUN"}
    for _, a in ipairs(secureactions) do
        if action == a then return true end
    end
end

--*****************************
--code to handle clicking links
--*****************************
local function MTChatEdit_InsertLink(linktext)
    if MacroToolkitText and MacroToolkitText:IsVisible() then
        local item
        if string.find(linktext, "item:", 1, true) then item = GetItemInfo(linktext)
        else linktext = select(3, string.find(linktext, "h%[(.*)%]|h")) end
        if not linktext then return end
        local cursorPosition = MacroToolkitText:GetCursorPosition()
        if cursorPosition == 0 or string.sub(MacroToolkitText:GetText(), cursorPosition, cursorPosition) == "\n" then
            if item then
                if GetItemSpell(linktext) then MacroToolkitText:Insert(format("%s %s\n", _G.SLASH_USE1, item))
                else MacroToolkitText:Insert(format("%s %s\n", _G.SLASH_EQUIP1, item)) end
            else MacroToolkitText:Insert(format("%s %s\n", _G.SLASH_CAST1, linktext)) end
        else MacroToolkitText:Insert(item or linktext) end
        MacroToolkitText:GetScript("OnTextChanged")(MacroToolkitText)
        MTF.textChanged = 1
        cccount = 1
        return true
    end
    return false
end

local function MTSpellButton_OnModifiedClick(this, button)
    if IsModifiedClick("CHATLINK") then
        if MTF:IsShown() then
            local slot = SpellBook_GetSpellBookSlot(this)
            if slot > _G.MAX_SPELLS then return end
            local spellName, subSpellName = GetSpellBookItemName(slot, SpellBookFrame.bookType)
            if spellName and not IsPassiveSpell(slot, SpellBookFrame.bookType) then
                if subSpellName and (string.len(subSpellName) > 0) then ChatEdit_InsertLink(format("%s(%s)", spellName, subSpellName))
                else ChatEdit_InsertLink(spellName) end
            end
            return
        end
    end
end

function MT:CombatMessage()
    StaticPopupDialogs.MACROTOOLKIT_ALERT.text = _G.ERR_NOT_IN_COMBAT
    StaticPopup_Show("MACROTOOLKIT_ALERT")
end

-- no longer required
--hooksecurefunc("SpellButton_OnModifiedClick", MTSpellButton_OnModifiedClick)
--hooksecurefunc("ChatEdit_InsertLink", MTChatEdit_InsertLink)
