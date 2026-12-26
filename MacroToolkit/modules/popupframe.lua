--- @class MacroToolkit
local MT = MacroToolkit
local mtpf
local L = MT.L
local GetFlyoutInfo, GetFlyoutSlotInfo = GetFlyoutInfo, GetFlyoutSlotInfo
local string, tinsert, format = string, tinsert, format
local CreateFrame, PlaySound, PanelTemplates_GetSelectedTab = CreateFrame, PlaySound, PanelTemplates_GetSelectedTab
local EditMacro, CreateMacro, GetMacroInfo = EditMacro, CreateMacro, GetMacroInfo
local GetNumSpellTabs = GetNumSpellTabs or C_SpellBook.GetNumSpellBookSkillLines
local function GetSpellTabInfo(index)
    if _G.GetSpellTabInfo then
        return _G.GetSpellTabInfo(index)
    else
        local info = C_SpellBook.GetSpellBookSkillLineInfo(index)
        if not info then return nil end
        return info.name, info.iconID, info.itemIndexOffset, info.numSpellBookItems, info.isGuild, info.specID or 0
    end
end
local GetSpellBookItemInfo = GetSpellBookItemInfo or C_SpellBook.GetSpellBookItemType
-- C_SpellBook.GetSpellBookItemType returns Enum.SpellBookItemType values, the old global returned strings
local FUTURE_SPELL, FLYOUT = "FUTURESPELL", "FLYOUT"
if not _G.GetSpellBookItemInfo then FUTURE_SPELL, FLYOUT = Enum.SpellBookItemType.FutureSpell, Enum.SpellBookItemType.Flyout end
local GetSpellBookItemTexture = GetSpellBookItemTexture or C_SpellBook.GetSpellBookItemTexture
local GetSpellTexture = GetSpellTexture or C_Spell.GetSpellTexture
local NumyFunctionProfiler = _G.NumyFunctionProfiler

MT.MACRO_ICON_FILENAMES = {}

-- An icon selector section; IndexOf finds the macro's own icon when the popup opens without going through the scan,
-- and the search scan reads textures and kind directly rather than call GetIconInfo for every icon
local function iconSection(textures, kind)
	return {
		count = #textures,
		textures = textures,
		kind = kind,
		GetIconInfo = function(id) return id, kind, textures[id] end,
		IndexOf = function(fileID, upperName)
			for i = 1, #textures do
				local texture = textures[i]
				if texture == fileID or (type(texture) == "string" and string.upper(texture) == upperName) then return i end
			end
		end,
	}
end

--- Builds the popup's icon section: every macro icon. Each icon's name is lower-cased on the way, so the first search
--- doesn't have to. The icon search's warm-up runs it a little per frame (pause yields once its share of the frame is
--- used); the popup runs it at once if the warm-up didn't get to it.
--- @param pause fun(force: boolean?)?
function MT:BuildIconSection(pause)
	if MT.iconsection then return end
	MT:RefreshPlayerSpellIconInfo()
	local textures = {}
	local iconSelector = LibStub("LibAdvancedIconSelector-MTK")
	for index, info in ipairs(MT.MACRO_ICON_FILENAMES) do
		local texture = tonumber(info) or info
		textures[index] = texture
		iconSelector:GetLowerTextureName(texture)
		if pause and index % 256 == 0 then pause() end
	end
	MT.iconsection = iconSection(textures, "Icon")
end

function MT:CreateMTPopup()
	mtpf = CreateFrame("Frame", "MacroToolkitPopup", MacroToolkitFrame, "BackdropTemplate")
	mtpf:SetMovable(true)
	mtpf:EnableMouse(true)
	if MT.db.profile.scale then mtpf:SetScale(MT.db.profile.scale) end
	mtpf:SetSize(297, 411)
	mtpf:SetPoint("TOPLEFT", MacroToolkitFrame, "TOPRIGHT", 0, 0)
	mtpf:Hide()

	local mtpftl = mtpf:CreateTexture("BACKGROUND")
	mtpftl:SetTexture("Interface\\MacroFrame\\MacroPopup-TopLeft")
	mtpftl:SetSize(256, 368)
	mtpftl:SetPoint("TOPLEFT")

	local mtpftr = mtpf:CreateTexture("BACKGROUND")
	mtpftr:SetTexture("Interface\\MacroFrame\\MacroPopup-TopRight")
	mtpftr:SetSize(64, 368)
	mtpftr:SetPoint("TOPLEFT", 256, 0)

	local mtpfbl = mtpf:CreateTexture("BACKGROUND")
	mtpfbl:SetTexture("Interface\\MacroFrame\\MacroPopup-BotLeft")
	mtpfbl:SetSize(256, 64)
	mtpfbl:SetPoint("TOPLEFT", 0, -368)

	local mtpfbr = mtpf:CreateTexture("BACKGROUND")
	mtpfbr:SetTexture("Interface\\MacroFrame\\MacroPopup-BotRight")
	mtpfbr:SetSize(64, 64)
	mtpfbr:SetPoint("TOPLEFT", 256, -368)

	local mtpfml = mtpf:CreateTexture("BACKGROUND")
	mtpfml:SetTexture("Interface\\MacroFrame\\MacroPopup-TopLeft")
	mtpfml:SetTexCoord(0, 1, 0.3, 1)
	mtpfml:SetSize(405, 207)
	mtpfml:SetPoint("TOPLEFT", mtpftl, "BOTTOMLEFT")
	mtpfml:Hide()

	local mtpfmr = mtpf:CreateTexture("BACKGROUND")
	mtpfmr:SetTexture("Interface\\MacroFrame\\MacroPopup-TopRight")
	mtpfmr:SetTexCoord(0, 1, 0.3, 1)
	mtpfmr:SetSize(64, 207)
	mtpfmr:SetPoint("TOPLEFT", mtpftr, "BOTTOMLEFT")
	mtpfmr:Hide()

	local mtpftitle = mtpf:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
	mtpftitle:SetText(_G.MACRO_POPUP_TEXT)
	mtpftitle:SetPoint("TOPLEFT", 24, -21)

	local mtpfcicon = mtpf:CreateFontString(nil, "BACKGROUND", "GameFontHighlightSmall")
	mtpfcicon:SetText(_G.MACRO_POPUP_CHOOSE_ICON)
	mtpfcicon:SetPoint("TOPLEFT", 24, -69)

	local mtpfedit = CreateFrame("EditBox", "MacroToolkitPopupEdit", mtpf, "BackdropTemplate")
	mtpfedit:SetMaxLetters(16)
	mtpfedit:SetSize(182, 20)
	mtpfedit:SetPoint("TOPLEFT", 29, -35)
	mtpfedit:SetFontObject("ChatFontNormal")

	local mtpfeditl = mtpfedit:CreateTexture("MacroToolkitFramePopupL", "BACKGROUND")
	mtpfeditl:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-FilterBorder")
	mtpfeditl:SetSize(12, 29)
	mtpfeditl:SetPoint("TOPLEFT", -11, 0)
	mtpfeditl:SetTexCoord(0, 0.09375, 0, 1)

	local mtpfeditm = mtpfedit:CreateTexture("MacroToolkitFramePopupM", "BACKGROUND")
	mtpfeditm:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-FilterBorder")
	mtpfeditm:SetSize(175, 29)
	mtpfeditm:SetPoint("LEFT", mtpfeditl, "RIGHT")
	mtpfeditm:SetTexCoord(0.09375, 0.90625, 0, 1)

	local mtpfeditr = mtpfedit:CreateTexture("MacroToolkitFramePopupR", "BACKGROUND")
	mtpfeditr:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-FilterBorder")
	mtpfeditr:SetSize(12, 29)
	mtpfeditr:SetPoint("LEFT", mtpfeditm, "RIGHT")
	mtpfeditr:SetTexCoord(0.90625, 1, 0, 1)

	mtpfedit:SetScript("OnTextChanged",
		function(this)
			local text = string.gsub(this:GetText(), "\"", "")
			MT:PopupOkayUpdate()
			MacroToolkitSelMacroName:SetText(text)
		end)

	mtpfedit:SetScript("OnEscapePressed", function() MT:CancelEdit() end)
	mtpfedit:SetScript("OnEnterPressed", function() if MacroToolkitPopupOk:IsEnabled() then MT:PopupOkayButtonOnClick() end end)

	-- normally done by the icon search's warm-up after the MacroToolkit frame was first shown
	MT:FinishIconSearchWarmUp()
	MT:BuildIconSection()
	local aisoptions = {
		contentInsets = {0, 0, 0, 0},
		sectionOrder = {"DynamicIcon", "SearchResults", "Icons"},
		sections = {
			SearchResults = MT:GetIconSearchResultsSection(),
			Icons = MT.iconsection,
		},
	}
	local aisframe = MT.AIS:CreateIconSelectorFrame("MacroToolkitPopupIcons", mtpf, aisoptions)
	aisframe:SetSize(296, 276)
	aisframe:SetPoint("TOPLEFT", 0, -85)
	aisframe.scrollFrame.ScrollBar:ClearAllPoints()
	aisframe.scrollFrame.ScrollBar:SetPoint("TOPLEFT", aisframe.scrollFrame, "TOPRIGHT", -10, -36)
	aisframe.scrollFrame.ScrollBar:SetPoint("BOTTOMLEFT", aisframe.scrollFrame, "BOTTOMRIGHT", -10, 36)
	aisframe:SetScript("OnSelectedIconChanged", function(this) MT:SelectTexture(this:GetSelectedIcon()) end)
	MT:AttachIconSearch(aisframe)

	local searchLabel = mtpf:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	searchLabel:SetText(format("%s:", _G.SEARCH))
	searchLabel:SetHeight(22)
	searchLabel:SetPoint("TOPLEFT", aisframe, "BOTTOMLEFT", 20, 15)

	local searchBox = CreateFrame("EditBox", "MacroToolkitSearchBox", mtpf, "BackdropTemplate,InputBoxTemplate")
	searchBox:SetAutoFocus(false)
	searchBox:SetSize(150, 22)
	searchBox:SetPoint("LEFT", searchLabel, "RIGHT", 10, 0)
	searchBox:SetScript("OnTextChanged", function(this, userInput) if userInput then aisframe:SetSearchParameter(this:GetText()) end end)
	searchBox:SetScript("OnEnter", function(this)
		GameTooltip:SetOwner(this, "ANCHOR_TOPRIGHT")
		GameTooltip:AddLine(_G.SEARCH, 1, 1, 1)
		GameTooltip:AddLine(L["Icon, spell, item or mount name, or a spell, item or icon ID."], nil, nil, nil, true)
		GameTooltip:Show()
	end)
	searchBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
	--[[
	local mtpfscroll = CreateFrame("ScrollFrame", "MacroToolkitPopupScroll", mtpf, "FauxScrollFrameTemplate")
	mtpfscroll:SetSize(296, 276)
	mtpfscroll:SetPoint("TOPRIGHT", -39, -98)
	mtpfscroll:SetScript("OnVerticalScroll", function(this, offset) FauxScrollFrame_OnVerticalScroll(this, offset, _G.MACRO_ICON_ROW_HEIGHT, function() MT:PopupUpdate(this) end) end)

	local sb = MacroToolkitPopupScrollScrollBar
	sb:ClearAllPoints()
	sb:SetPoint("TOPLEFT", mtpfscroll, "TOPRIGHT", 6, -22)
	sb:SetPoint("BOTTOMLEFT", mtpfscroll, "BOTTOMRIGHT", 6, 22)

	MacroToolkitPopupScrollScrollBarScrollUpButton:ClearAllPoints()
	MacroToolkitPopupScrollScrollBarScrollUpButton:SetPoint("BOTTOM", sb, "TOP", 0, 5)
	MacroToolkitPopupScrollScrollBarScrollDownButton:ClearAllPoints()
	MacroToolkitPopupScrollScrollBarScrollDownButton:SetPoint("TOP", sb, "BOTTOM", 0, -5)

	local sbt = mtpfscroll:CreateTexture("MacroToolkitFramePopupSBT", "BACKGROUND")
	sbt:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-ScrollBar")
	sbt:SetSize(30, 140)
	sbt:SetPoint("TOPLEFT", mtpfscroll, "TOPRIGHT", -3, 2)
	sbt:SetTexCoord(0, 0.46875, 0.0234375, 0.9609375)

	local sbb = mtpfscroll:CreateTexture("MacroToolkitFramePopupSBB", "BACKGROUND")
	sbb:SetTexture("Interface\\ClassTrainerFrame\\UI-ClassTrainer-ScrollBar")
	sbb:SetSize(30, 140)
	sbb:SetPoint("BOTTOMLEFT", mtpfscroll, "BOTTOMRIGHT", -3, -2)
	sbb:SetTexCoord(0.53125, 1, 0.03125, 1)

	for mpb = 1, 30 do
		local b = CreateFrame("CheckButton", "MacroToolkitPopupButton" .. mpb, mtpf, "MacroPopupButtonTemplate")
		if mpb == 1 then b:SetPoint("TOPLEFT", 24, -105)
		elseif mpb == 6 or mpb == 11 or mpb == 16 or mpb == 21 or mpb == 26 then b:SetPoint("TOPLEFT", _G["MacroToolkitPopupButton" .. (mpb - 5)], "BOTTOMLEFT", 0, -8)
		else b:SetPoint("LEFT", _G["MacroToolkitPopupButton" .. (mpb - 1)], "RIGHT", 10, 0) end
		b:SetID(mpb)
		b:SetScript("OnClick", function(this) MT:PopupButtonOnClick(this) end)
	end
]]--
	local mtpfcancel = CreateFrame("Button", "MacroToolkitPopupCancel", mtpf, "BackdropTemplate,UIPanelButtonTemplate")
	mtpfcancel:SetText(_G.CANCEL)
	mtpfcancel:SetSize(78, 22)
	mtpfcancel:SetPoint("BOTTOMRIGHT", -11, 13)
	mtpfcancel:SetScript("OnClick",
		function()
			MT:CancelEdit()
			--PlaySound("gsTitleOptionOK")
			PlaySound(798)
		end)

	local mtpfok = CreateFrame("Button", "MacroToolkitPopupOk", mtpf, "BackdropTemplate,UIPanelButtonTemplate")
	mtpfok:SetText(_G.OKAY)
	mtpfok:SetSize(78, 22)
	mtpfok:SetPoint("RIGHT", mtpfcancel, "LEFT", -2, 0)
	mtpfok:SetScript("OnClick", function() MT:PopupOkayButtonOnClick() end)

	mtpf:SetScript("OnShow",
		function(this)
			mtpfedit:SetFocus()
			--PlaySound("igCharacterInfoOpen")
			PlaySound(839)
			--MT:RefreshPlayerSpellIconInfo()
			--MT:PopupUpdate(mtpf)
			--MT:PopupOkayUpdate()
			if this.mode == "new" then
				MacroToolkitText:Hide()
				MacroToolkitFauxText:Hide()
				MT:SelectTexture(1)
				mtpfedit:SetText("")
			elseif this.mode == "edit" then
				if PanelTemplates_GetSelectedTab(MacroToolkitFrame) == 3 then
					local extraMacroInfo = MT.db.global.extra[tostring(MacroToolkitFrame.selectedMacro)]
					mtpfedit:SetText(extraMacroInfo.name)
					aisframe:SetSelectionByName(extraMacroInfo.texture)
					-- OK keeps the macro's own icon until another one is picked, even before the scan finds it
					this.selectedTexture = extraMacroInfo.texture
				else
					local name = GetMacroInfo(MacroToolkitFrame.selectedMacro)
					local icon = MT:GetPickedMacroIcon(MacroToolkitFrame.selectedMacro)
					mtpfedit:SetText(name)
					aisframe:SetSelectionByName(icon)
					this.selectedTexture = icon
				end
			end
			MacroToolkitEdit:Disable()
			MacroToolkitDelete:Disable()
			MacroToolkitNew:Disable()
			MacroToolkitFrameTab1:Disable()
			MacroToolkitFrameTab2:Disable()
			MacroToolkitShorten:Disable()
			MacroToolkitExtend:Disable()
			MacroToolkitBackup:Disable()
			MacroToolkitRestore:Disable()
			MacroToolkitClear:Disable()
			MacroToolkitShare:Disable()
			MacroToolkitBind:Disable()
			MacroToolkitFlyout:Disable()
			MacroToolkitCustom:Disable()
			MacroToolkitConditions:Disable()
		end)

	mtpf:SetScript("OnHide",
		function(this)
			if this.mode == "new" then
				MacroToolkitText:Show()
				MacroToolkitFauxText:Show()
				MacroToolkitText:SetFocus()
			end
			MacroToolkitEdit:Enable()
			MacroToolkitDelete:Enable()
			MacroToolkitShorten:Enable()
			MacroToolkitExtend:Enable()
			MacroToolkitBackup:Enable()
			MacroToolkitRestore:Enable()
			MacroToolkitClear:Enable()
			MacroToolkitShare:Enable()
			MacroToolkitBind:Enable()
			MacroToolkitConditions:Enable()
			if #MT.db.global.custom > 0 then MacroToolkitFlyout:Enable() end
			MacroToolkitCustom:Enable()
			--PlaySound("igCharacterInfoClose")
			PlaySound(840)
			this.selectedIcon, this.selectedTexture = nil, nil
			-- start the next open with the full list; the search is stopped so the cleared text doesn't run one now
			searchBox:SetText("")
			aisframe:SetSearchParameter("")
			aisframe.search:Stop()
			MT:ResetIconSearch()
			local numMacros
			local numAccountMacros, numCharacterMacros = GetNumMacros()
			numMacros = (MacroToolkitFrame.macroBase == 0) and numAccountMacros or numCharacterMacros
			if PanelTemplates_GetSelectedTab(MacroToolkitFrame) == 3 then numMacros = MT:CountExtra() end
			if numMacros < MacroToolkitFrame.macroMax then MacroToolkitNew:Enable() end
			PanelTemplates_UpdateTabs(MacroToolkitFrame)
		end)

	local mtpfgl = CreateFrame("Button", "MacroToolkitPopupGoLarge", mtpf, "BackdropTemplate,UIPanelButtonTemplate")

	MT.golarge =
		function()
			mtpf:SetSize(446, 617)
			mtpftl:SetSize(405, 368)
			mtpftr:SetPoint("TOPLEFT", 405, 0)
			mtpfbl:SetSize(405, 64)
			mtpfbl:SetPoint("TOPLEFT", 0, -574)
			mtpfbr:SetPoint("TOPLEFT", 405, -574)
			mtpfml:Show()
			mtpfmr:Show()
			aisframe:SetSize(445, 482)
			aisframe:SetPoint("TOPLEFT", 5, -85)
			mtpfcancel:SetSize(105, 22)
			mtpfok:SetSize(125, 22)
			mtpfgl:SetText(L["Go Small"])
			MT.db.profile.largepopup = true
		end

	MT.gosmall =
		function()
			mtpf:SetSize(297, 411)
			mtpftl:SetSize(256, 368)
			mtpftr:SetPoint("TOPLEFT", 256, 0)
			mtpfbl:SetSize(256, 64)
			mtpfbl:SetPoint("TOPLEFT", 0, -368)
			mtpfbr:SetPoint("TOPLEFT", 256, -368)
			mtpfml:Hide()
			mtpfmr:Hide()
			aisframe:SetSize(296, 276)
			aisframe:SetPoint("TOPLEFT", 0, -85)
			mtpfcancel:SetSize(78, 22)
			mtpfok:SetSize(78, 22)
			mtpfgl:SetText(L["Go Large"])
			MT.db.profile.largepopup = false
		end

	mtpfgl:SetSize(78, 22)
	mtpfgl:SetPoint("TOPRIGHT", -13, -62)
	mtpfgl:SetScript("OnClick",
		function()
			if MT.db.profile.largepopup then
				MT.gosmall()
			else
				MT.golarge()
			end
		end)
	if MT.db.profile.largepopup then MT.golarge() else MT.gosmall() end
	if NumyFunctionProfiler then
		for _, script in ipairs({"OnShow", "OnHide"}) do
			mtpf:SetScript(script, NumyFunctionProfiler:Wrap("MacroToolkit", "IconPopup", script, mtpf:GetScript(script)))
		end
	end

	return mtpf
end

--- note: I'm honestly not sure what this function is for
function MT:RefreshPlayerSpellIconInfo()
	-- We need to avoid adding duplicate spellIDs from the spellbook tabs for your other specs.
	local activeIcons = {}
	local spellBank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or "player";

	for i = 1, GetNumSpellTabs() do
		local _, _, offset, numSpells, _ = GetSpellTabInfo(i)
		offset = (offset or 0) + 1
		local tabEnd = offset + (numSpells or 0)
		for j = offset, tabEnd - 1 do
			--to get spell info by slot, you have to pass in a pet argument
			local spellType, ID = GetSpellBookItemInfo(j, spellBank);
			if (spellType ~= FUTURE_SPELL) then
				local fileID = GetSpellBookItemTexture(j, spellBank)
				if (fileID) then
					activeIcons[fileID] = true
				end
			end
			if (spellType == FLYOUT) then
				local _, _, numSlots, isKnown = GetFlyoutInfo(ID)
				if (isKnown and numSlots > 0) then
					for k = 1, numSlots do
						local spellID, _, isKnown = GetFlyoutSlotInfo(ID, k)
						if (isKnown) then
							local fileID = GetSpellTexture(spellID)
							if (fileID) then
								activeIcons[fileID] = true
							end
						end
					end
				end
			end
		end
	end

	-- filled locally and set at the end, so a restore while the warm-up is paused here can't add to a half-built list
	local icons = {}
	for fileDataID in pairs(activeIcons) do
		icons[#icons + 1] = fileDataID
	end

	GetLooseMacroIcons(icons)
	GetLooseMacroItemIcons(icons)
	-- the game's macro and item icons, cached with the icon search's data
	for _, icon in ipairs(MT:GetBaseMacroIcons()) do
		icons[#icons + 1] = icon
	end
	MT.MACRO_ICON_FILENAMES = icons
end

function MT:GetSpellorMacroIconInfo(index)
	if not index or not tonumber(index) then return end
	--MT:RefreshPlayerSpellIconInfo()
	--return MT.MACRO_ICON_FILENAMES[index]
	local id, kind, texture = MacroToolkitPopupIcons:GetIconInfo(tonumber(index))
	return texture
end

local function getFilenameFromPath(path)
	local s, e = string.find(string.lower(path), "interface\\icons\\(.-)")
	return string.sub(path, e + 1)
end

function MT:GetBlizzSpellorMacroIconInfo(index)
	if not index then return end
	local info = MT.MACRO_ICON_FILENAMES[index]
	local infonum = tonumber(info)
	if infonum ~= nil then
		return infonum
	else
		return info
	end
end

function MT:PopupOkayUpdate()
	local text = MacroToolkitPopupEdit:GetText()
	text = string.gsub(text, "\"", "")
	if string.len(text) > 0 and mtpf.selectedIcon then MacroToolkitPopupOk:Enable()
	else MacroToolkitPopupOk:Disable() end
	if mtpf.mode == "edit" and string.len(text) > 0 then MacroToolkitPopupOk:Enable() end
end

function MT:SelectTexture(selectedIcon)
	mtpf.selectedIcon = selectedIcon
	mtpf.selectedIconTexture = nil
	-- kept apart from the index: search results move, so the index may point at another icon by the time OK is clicked
	mtpf.selectedTexture = MT:GetSpellorMacroIconInfo(selectedIcon)
	local texture = mtpf.selectedTexture or selectedIcon or "INV_Misc_QuestionMark"
	if type(texture) == "number" then
		MacroToolkitSelMacroButton.Icon:SetTexture(texture)
	else
		MacroToolkitSelMacroButton.Icon:SetTexture(format("INTERFACE\\ICONS\\%s", texture))
	end
	MT:PopupOkayUpdate()
	local mode = mtpf.mode
	mtpf.mode = nil
	mtpf.mode = mode
end

function MT:CancelEdit()
	mtpf:Hide()
	MT:MacroFrameUpdate()
	mtpf.selectedIcon = nil
end

function MT:PopupUpdate(this)
	this = this or mtpf
	local numMacroIcons = #MT.MACRO_ICON_FILENAMES
	local macroPopupIcon, macroPopupButton
	local macroPopupOffset = FauxScrollFrame_GetOffset(MacroToolkitPopupScroll)
	local index

	if this.mode == "new" then MacroToolkitPopupEdit:SetText("")
	elseif this.mode == "edit" then
		local name, _, body = GetMacroInfo(MacroToolkitFrame.selectedMacro)
		MacroToolkitPopupEdit:SetText(name)
	end

	local texture
	for i = 1, 30 do
		macroPopupIcon = _G[format("MacroToolkitPopupButton%dIcon", i)]
		macroPopupButton = _G[format("MacroToolkitPopupButton%d", i)]
		index = (macroPopupOffset * _G.NUM_ICONS_PER_ROW) + i
		texture = MT:GetSpellorMacroIconInfo(index)
		if index <= numMacroIcons and texture then
			if type(texture) == "number" then
				macroPopupIcon:SetTexture(texture)
			else
				macroPopupIcon:SetTexture(format("INTERFACE\\ICONS\\%s", texture))
			end
			macroPopupButton:Show()
		else
			macroPopupIcon:SetTexture("")
			macroPopupButton:Hide()
		end
		if mtpf.selectedIcon and index == mtpf.selectedIcon then macroPopupButton:SetChecked(1)
		elseif mtpf.selectedIconTexture == texture then macroPopupButton:SetChecked(1)
		else macroPopupButton:SetChecked(nil) end
	end
	FauxScrollFrame_Update(MacroToolkitPopupScroll, ceil(numMacroIcons / _G.NUM_ICONS_PER_ROW) , 5, _G.MACRO_ICON_ROW_HEIGHT )
end


function MT:PopupButtonOnClick(this) MT:SelectTexture(this:GetID() + (FauxScrollFrame_GetOffset(MacroToolkitPopupScroll) * _G.NUM_ICONS_PER_ROW)) end

function MT:PopupOkayButtonOnClick()
	if InCombatLockdown() then
		MT:CombatMessage()
		MacroToolkitPopup:Hide()
	else
		local index = 1
		local iconTexture = MacroToolkitPopup.selectedTexture
		local text = MacroToolkitPopupEdit:GetText()
		text = string.gsub(text, "\"", "")
		if MacroToolkitPopup.mode == "new" then
			if PanelTemplates_GetSelectedTab(MacroToolkitFrame) > 2 then
				index = MT:GetNextIndex()
				MT.db.global.extra[tostring(index)] = {name = text, texture = iconTexture, body = ""}
				MT:CreateSecureActionButton(index)
			else
				index = CreateMacro(text, iconTexture, nil, (MacroToolkitFrame.macroBase > 0))
				MacroToolkitText.extended = nil
			end
		elseif MacroToolkitPopup.mode == "edit" then
			if PanelTemplates_GetSelectedTab(MacroToolkitFrame) == 3 then
				index = MacroToolkitFrame.selectedMacro
				local extraMacro = MT.db.global.extra[tostring(index)]
				extraMacro.name = text or extraMacro.name
				extraMacro.texture = iconTexture or extraMacro.texture
			else index = EditMacro(MacroToolkitFrame.selectedMacro, text, iconTexture) end
		end
		MacroToolkitPopup:Hide()
		MacroToolkitFrame.selectedMacro = tonumber(index)
		MT:MacroFrameUpdate()
		--PlaySound("gsTitleOptionOK")
		PlaySound(798)
	end
end

-- BuildIconSection and RefreshPlayerSpellIconInfo aren't wrapped: in the warm-up they yield, which would time whole frames
if NumyFunctionProfiler then
	for _, name in ipairs({"CreateMTPopup", "SelectTexture", "PopupOkayButtonOnClick"}) do
		NumyFunctionProfiler:WrapInPlace("MacroToolkit", "MT", MT, name)
	end
end
