--- @class MacroToolkit
local MT = MacroToolkit
local L = MT.L
local format, string, ipairs, pairs, pcall, tonumber, wipe, tinsert = format, string, ipairs, pairs, pcall, tonumber, wipe, tinsert
local floor, type = math.floor, type

local RESULTS_SECTION = "SearchResults"
local RESULT_KIND = "SearchResult"
local MAX_RESULTS = 120
local MAX_ID = 2147483647
local MAX_TOOLTIP_USES = 5
local WARM_UP_MS_PER_FRAME = 3
-- bump when the cached uses change shape, or the sources change without a new addon version
local CACHE_VERSION = 3
-- generic icons that unused and internal spells and items fall back to; listing them for every ID would be noise.
-- 136243 is also Trade_Engineering, so engineering spells and items found by ID don't list it either.
local PLACEHOLDER_ICONS = {[134400] = true, [136243] = true}
local ICON_DATA_ADDON = "MacroToolkitIcons"

local GetSpellTexture = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
local GetSpellName = C_Spell and C_Spell.GetSpellName or function(spellID) return (GetSpellInfo(spellID)) end
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemNameByID = C_Item and C_Item.GetItemNameByID or function() end
local GetContainerNumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetContainerItemID = C_Container and C_Container.GetContainerItemID or GetContainerItemID
local GetNumSpecializationsForClassID = C_SpecializationInfo and C_SpecializationInfo.GetNumSpecializationsForClassID or GetNumSpecializationsForClassID
local GetAllClassIDs = C_SpecializationInfo and C_SpecializationInfo.GetAllClassIDs or function()
    local classIDs = {}
    for classID = 1, GetNumClasses() do
        if GetClassInfo(classID) then
            table.insert(classIDs, classID);
        end
    end

    return classIDs;
end

-- FunctionProfiler (a dev tool) times the functions passed through profiled() when it is loaded
local NumyFunctionProfiler = _G.NumyFunctionProfiler
--- @generic T: function
--- @param name string
--- @param func T
--- @return T
local function profiled(name, func)
    if not NumyFunctionProfiler then return func end
    local wrapped = NumyFunctionProfiler:Wrap("MacroToolkit", "IconSearch", name, func)
    -- a call inside the warm-up coroutine can span frames, so only main-thread calls are timed
    return function(...)
        if coroutine.running() then return func(...) end
        return wrapped(...)
    end
end

-- data/iconSearch.lua (generated from DB2 tables) only matches retail
local searchData = WOW_PROJECT_ID == WOW_PROJECT_MAINLINE and MT.IconSearchData or nil
--- @type table<number, true>
local toyItems = {}
for _, itemID in ipairs(searchData and searchData.toys or {}) do toyItems[itemID] = true end

--- @class MT_IconUse
--- @field kind "spell"|"item"|"toy"|"mount"
--- @field id number spellID, itemID, or the mount's spellID
--- @field name string?
--- @field lowerName string? # name in lower case, for the name index; cached so a restore doesn't lower every name

--- @type table<number, MT_IconUse[]> # [fileID] = what uses that icon, as far as the index and searches have seen
local usesByIcon = {}
local seenUses = {}
--- @type { use: MT_IconUse, icon: number }[] # every use in the order it was found, so name results keep that order
local useOrder = {}
--- @type { lowerName: string, icon: number }[]? # complete once nameIndexReady
local nameIndex
local nameIndexReady
local iconSet
local results = {}
--- @type table<number, true> # the icons in results
local resultSet = {}
local cachedText
-- set when the popup closes, and when the index is built before it opens, so the next open adds new spells and items
local refreshPending
--- @type { use: MT_IconUse, icon: number }[]? # your own uses in the order found, while the own warm-up gathers them
local ownOrder

-- Two warm-ups run in a coroutine, a few ms per frame, once the MacroToolkit frame is first shown (or the popup opens):
-- first the uses shared across characters (or the cached copy), then your own uses and the name index.
--- @type thread? # the running warm-up
local warmUp
local warmUpTicker
local sliceStart
local sharedDone
-- set when the MacroToolkit frame is first shown, or the popup opens
local ownWanted

-- Every item name in the client's language, from MacroToolkitIcons (data/itemNames_<locale>.lua), already in the shape
-- searches use, so the own warm-up only decodes arrays and lower-cases the texts. Searches run a plain string.find over
-- each chunk's names in one text, much quicker than a loop over the names.
-- A name of one item has the value itemID * ITEM_ICON_FACTOR + icon, a name of several {itemID, icon, itemID, icon, ...}.
local ITEM_ICON_FACTOR = 2 ^ 24

--- @class MT_ItemNameData
--- @field names number
--- @field items number
--- @field namesPerChunk number
--- @field linkNameFactor number # a link is itemID * linkNameFactor + the name's index over all chunks, from 1
--- @field texts string[] # [chunk] = its names, each after a line break, and one after the last (string.lower stops at a NUL)
--- @field chunks (string|false)[] # [chunk] = CBOR [values, starts]; false once decoded
--- @field links (string|false)[] # [link chunk] = CBOR [icons, starts, links]; false once decoded

--- @type MT_ItemNameData?
local nameData
--- @type string[] # [chunk] = its names in lower case, each after a line break
local nameTexts = {}
--- @type (number|number[])[][] # [chunk][i] = the items with the name
local nameValues = {}
--- @type number[][] # [chunk][i] = where the name starts in the chunk's text
local nameStarts = {}
-- [link chunk] = sorted icons; where each icon's links start in the links; the links, newest item first
local linkIcons, linkStarts, linkItems = {}, {}, {}
local nameDataReady

-- uses found once the index exists (new spells and items, ID searches, late item names) go straight into it
local function indexUse(use, icon)
    if nameIndex and use.lowerName then tinsert(nameIndex, {lowerName = use.lowerName, icon = icon}) end
end

--- @param lowerName string? # when the cache has it
local function addUse(icon, kind, id, name, lowerName)
    if not icon or not id then return end
    local key = format("%s:%s:%s", kind, id, icon)
    local use = seenUses[key]
    if use then
        if name and not use.name then
            use.name, use.lowerName = name, string.lower(name)
            indexUse(use, icon)
        end
    else
        use = {kind = kind, id = id, name = name, lowerName = lowerName or name and string.lower(name)}
        seenUses[key] = use
        usesByIcon[icon] = usesByIcon[icon] or {}
        tinsert(usesByIcon[icon], use)
        tinsert(useOrder, {use = use, icon = icon})
        indexUse(use, icon)
    end
    -- not item names that load meanwhile, those can be anyone's
    if ownOrder and coroutine.running() == warmUp then tinsert(ownOrder, {use = use, icon = icon}) end
end

-- lets the warm-up continue next frame once it has used its share of this one, or now when forced (before a call
-- that can't be split); a no-op outside the warm-up
local function pause(force)
    if not warmUp or coroutine.running() ~= warmUp then return end
    if not force and debugprofilestop() - sliceStart < WARM_UP_MS_PER_FRAME then return end
    coroutine.yield()
end

local function addItemUse(itemID)
    local ok, foundID, _, _, _, icon = pcall(GetItemInfoInstant, itemID)
    if not ok or not foundID or not icon then return end
    --- @cast foundID number
    local kind = toyItems[foundID] and "toy" or "item"
    local name = GetItemNameByID(foundID)
    addUse(icon, kind, foundID, name)
    if not name and Item and Item.CreateFromItemID then
        Item:CreateFromItemID(foundID):ContinueOnItemLoad(function()
            addUse(icon, kind, foundID, GetItemNameByID(foundID))
        end)
    end

    return icon
end

--- @param spellID number
--- @param icon (number|string)? # when the caller already knows it
local function addSpellUse(spellID, icon)
    icon = icon or GetSpellTexture(spellID)
    if icon then addUse(icon, "spell", spellID, GetSpellName(spellID)) end
end

local function addSpellbookUses()
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or "spell"
    local function addFlyout(flyoutID)
        local _, _, numSlots = GetFlyoutInfo(flyoutID)
        for slot = 1, numSlots or 0 do
            local spellID, _, isKnown = GetFlyoutSlotInfo(flyoutID, slot)
            if spellID and isKnown then addSpellUse(spellID) end
        end
    end

    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local lineInfo = C_SpellBook.GetSpellBookSkillLineInfo(line)
            for slot = lineInfo.itemIndexOffset + 1, lineInfo.itemIndexOffset + lineInfo.numSpellBookItems do
                local info = C_SpellBook.GetSpellBookItemInfo(slot, bank)
                if info and info.itemType == Enum.SpellBookItemType.Flyout then addFlyout(info.actionID)
                elseif info and info.spellID then addSpellUse(info.spellID, info.iconID) end
                pause()
            end
        end
    elseif GetNumSpellTabs then
        for tab = 1, GetNumSpellTabs() do
            local _, _, offset, numSlots = GetSpellTabInfo(tab)
            for slot = offset + 1, offset + numSlots do
                local itemType, actionID = GetSpellBookItemInfo(slot, bank)
                if itemType == "FLYOUT" then addFlyout(actionID)
                elseif actionID and itemType ~= "FUTURESPELL" then addSpellUse(actionID) end
                pause()
            end
        end
    end
end

local function addItemUses()
    for bag = 0, (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) do
        for slot = 1, GetContainerNumSlots(bag) or 0 do
            local itemID = GetContainerItemID(bag, slot)
            if itemID then addItemUse(itemID) end
            pause()
        end
    end
    for slot = 1, 19 do
        local itemID = GetInventoryItemID("player", slot)
        if itemID then addItemUse(itemID) end
        pause()
    end
end

-- Spells of your specs, learned or not (the spellbook only lists what you know)
local function addOwnSpecSpellUses()
    if not (GetNumSpecializations and GetSpecializationSpells) then return end
    for specIndex = 1, GetNumSpecializations() or 0 do
        local spells = {GetSpecializationSpells(specIndex)}
        -- spellID, level pairs
        for i = 1, #spells, 2 do addSpellUse(spells[i]) end
        pause()
    end
end

-- the talents come through a callback, so the warm-up pauses only after the whole tree
local function addOwnTalentUses()
    MT:ForEachTalentSpell(UnitClassBase("player"), addSpellUse)
    pause()
end

-- Talents of every class, hero talents included; LibTalentTree reads them from the client, so no data file is needed
local function addAllTalentUses()
    for _, classID in ipairs(GetAllClassIDs()) do
        MT:ForEachTalentSpell(classID, addSpellUse)
        pause()
    end
end

-- The key spells every spec shows on its choice screen
local function addSpecDisplaySpellUses()
    if not (C_SpecializationInfo and C_SpecializationInfo.GetSpellsDisplay) then return end
    for _, classID in ipairs(GetAllClassIDs()) do
        for specIndex = 1, GetNumSpecializationsForClassID(classID) or 0 do
            local specID = GetSpecializationInfoForClassID(classID, specIndex)
            for _, spellID in ipairs(specID and C_SpecializationInfo.GetSpellsDisplay(specID) or {}) do addSpellUse(spellID) end
            pause()
        end
    end
end

-- Class, pet, racial and guild perk spells and toys from data/iconSearch.lua
local function addDataUses()
    if not searchData then return end
    for _, spellID in ipairs(searchData.spells) do
        addSpellUse(spellID)
        pause()
    end
    for _, itemID in ipairs(searchData.toys) do
        addItemUse(itemID)
        pause()
    end
end

local function addMountUses()
    if not (C_MountJournal and C_MountJournal.GetMountIDs) then return end
    for _, mountID in ipairs(C_MountJournal.GetMountIDs()) do
        local name, spellID, icon = C_MountJournal.GetMountInfoByID(mountID)
        if name and icon then addUse(icon, "mount", spellID, name) end
        pause()
    end
end

local function addOwnUses()
    addSpellbookUses()
    addOwnTalentUses()
    addOwnSpecSpellUses()
    addItemUses()
end

-- what can change during a session: new spells, and items in the bags; your class's talents and spec spells can't
local function refreshOwnUses()
    addSpellbookUses()
    addItemUses()
end

-- The cache is a plain CBOR string, with its length to tell whether the saved variable kept every byte. It is
-- rebuilt when the game build, the locale (names are localised) or the addon version changes.
--- @type number? # how many uses at the start of useOrder came from the warm-up; only set when it built them, so saved
local builtUseCount

local function getCacheKey()
    local _, buildNr = GetBuildInfo()
    local version = C_AddOns.GetAddOnMetadata("MacroToolkit", "Version") or ""
    return format("%s:%s:%s:%d", buildNr, GetLocale(), version, CACHE_VERSION)
end

--- Adds the uses the last session cached. Returns false when there is no cache for this build, locale and version,
--- or it can't be read.
local function addCachedUses()
    local cache = MacroToolkitCacheDB
    if not (cache and cache.key == getCacheKey() and type(cache.uses) == "string") then return false end
    -- a damaged saved variable means a rebuild, not an error every login
    if #cache.uses ~= cache.size then return false end
    local ok, data = pcall(C_EncodingUtil.DeserializeCBOR, cache.uses)
    if not ok or type(data) ~= "table" then return false end

    for i, icon in ipairs(data.icons) do
        local kind, id, name = data.kinds[i], data.ids[i], data.names[i] or nil
        -- items whose names hadn't loaded yet ask for them again
        if name or kind == "spell" or kind == "mount" then
            addUse(icon, kind, id, name, data.lowerNames[i] or nil)
        else
            addItemUse(id)
        end
        pause()
    end
    return true
end

-- The game's macro and item icons (GetMacroIcons and GetMacroItemIcons): ~30k file IDs that only change with the
-- build. Each call takes tens of ms and can't be split, so the list is cached with the uses.
--- @type number[]?
local baseIcons
local builtBaseIcons

--- The game's macro icons, then its item icons; the loose ones in Interface\Icons aren't included. In the warm-up, the
--- slow calls each get a frame of their own.
--- @return number[]
function MT:GetBaseMacroIcons()
    if baseIcons then return baseIcons end
    pause(true)
    local cache = MacroToolkitCacheDB
    if cache and cache.key == getCacheKey() and type(cache.icons) == "string" and #cache.icons == cache.iconsSize then
        local ok, data = pcall(C_EncodingUtil.DeserializeCBOR, cache.icons)
        if ok and type(data) == "table" then
            baseIcons = data
            return data
        end
    end

    local icons = {}
    GetMacroIcons(icons)
    pause(true)
    GetMacroItemIcons(icons)
    baseIcons, builtBaseIcons = icons, true
    return icons
end

local function saveCache()
    if not (builtUseCount or builtBaseIcons) then return end
    local key = getCacheKey()
    local cache = MacroToolkitCacheDB
    if not (type(cache) == "table" and cache.key == key) then
        cache = {key = key}
        MacroToolkitCacheDB = cache
    end
    if builtUseCount then
        local icons, kinds, ids, names, lowerNames = {}, {}, {}, {}, {}
        for i = 1, builtUseCount do
            local entry = useOrder[i]
            local use = entry.use
            -- late item names are in by now
            icons[i], kinds[i], ids[i], names[i], lowerNames[i] = entry.icon, use.kind, use.id, use.name or false, use.lowerName or false
        end
        local cbor = C_EncodingUtil.SerializeCBOR({icons = icons, kinds = kinds, ids = ids, names = names, lowerNames = lowerNames})
        cache.uses, cache.size = cbor, #cbor
    end
    if builtBaseIcons then
        local cbor = C_EncodingUtil.SerializeCBOR(baseIcons)
        cache.icons, cache.iconsSize = cbor, #cbor
    end
end

-- Other classes' spells, toys and the mount journal (collected or not): the same for every character
local function warmUpShared()
    if not addCachedUses() then
        addAllTalentUses()
        addSpecDisplaySpellUses()
        addDataUses()
        addMountUses()
        builtUseCount = #useOrder
    end
end

-- The icon names (MacroToolkitIcons) are only needed by the icon popup, so they load in the warm-up that starts when
-- the MacroToolkit frame is first shown, rather than at login
local function loadIconData()
    if not MT.db.profile.useiconlib or C_AddOns.IsAddOnLoaded(ICON_DATA_ADDON) then return end
    local loaded, reason = C_AddOns.LoadAddOn(ICON_DATA_ADDON)
    -- disabled in the AddOns list, but the setting asks for it; without a character it's enabled for all of them,
    -- as AddOnUtil.LoadAddOn does, so LoadAddOn works right away
    if not loaded and reason == "DISABLED" then
        C_AddOns.EnableAddOn(ICON_DATA_ADDON)
        loaded = C_AddOns.LoadAddOn(ICON_DATA_ADDON)
    end
    MT.usingiconlib = loaded or nil
end

-- in the own warm-up, a few chunks a frame; or at once, when the icon data loads only once the popup opens
local function buildItemNames()
    local data = MT.ItemNameData
    if nameDataReady or not data then return end
    nameData = data
    -- after an error, carries on with the chunks that weren't done
    for c = 1, #data.chunks do
        local cbor = data.chunks[c]
        if cbor then
            data.chunks[c] = false
            local ok, decoded = pcall(C_EncodingUtil.DeserializeCBOR, cbor)
            pause()
            if ok and type(decoded) == "table" then
                -- string.lower only changes ASCII, so the positions stay the same; a chunk where it doesn't is left
                -- out of searches, as its positions would point at the wrong names
                local lower = string.lower(data.texts[c])
                if #lower == #data.texts[c] then nameTexts[c] = lower end
                nameValues[c], nameStarts[c] = decoded[1], decoded[2]
                pause()
            end
        end
    end
    for c = 1, #data.links do
        local cbor = data.links[c]
        if cbor then
            data.links[c] = false
            local ok, decoded = pcall(C_EncodingUtil.DeserializeCBOR, cbor)
            if ok and type(decoded) == "table" then
                linkIcons[c], linkStarts[c], linkItems[c] = decoded[1], decoded[2], decoded[3]
            end
            pause()
        end
    end
    MT.ItemNameData = nil
    nameDataReady = true
end

-- Your own spells and items first, then the shared uses, so short searches fill the results with what you have.
-- Kept for the session.
local function warmUpOwn()
    ownOrder = {}
    addOwnUses()
    local own = ownOrder
    ownOrder = nil

    -- item names that load while this runs go in through indexUse; some may then be listed twice, which is harmless
    nameIndex = {}
    local indexed = {}
    for _, entry in ipairs(own) do
        if not indexed[entry.use] then
            indexed[entry.use] = true
            indexUse(entry.use, entry.icon)
        end
        pause()
    end
    for _, entry in ipairs(useOrder) do
        if not indexed[entry.use] then indexUse(entry.use, entry.icon) end
        pause()
    end
    nameIndexReady = true
    -- spells and items can change before the popup opens
    refreshPending = true

    -- the rest of what the popup needs; LoadAddOn and the icon list calls can't be split, so each starts a frame
    pause(true)
    loadIconData()
    MT:BuildIconSection(pause)
    buildItemNames()
end

local function runWarmUp()
    if not sharedDone then
        warmUpShared()
        sharedDone = true
    end
    -- the MacroToolkit frame may have been shown while the shared warm-up ran
    if ownWanted and not nameIndexReady then warmUpOwn() end
end

local function stepWarmUp()
    sliceStart = debugprofilestop()
    local ok, err = coroutine.resume(warmUp)
    if ok and coroutine.status(warmUp) ~= "dead" then return end

    warmUp, ownOrder = nil, nil
    warmUpTicker:Cancel()
    if not ok then geterrorhandler()(err) end
end

local logoutFrame

-- the running warm-up picks up ownWanted once the shared part is done, so there is never more than one
local function startWarmUp()
    if warmUp then return end
    if not logoutFrame then
        logoutFrame = CreateFrame("Frame")
        logoutFrame:RegisterEvent("PLAYER_LOGOUT")
        logoutFrame:SetScript("OnEvent", saveCache)
    end
    warmUp = coroutine.create(runWarmUp)
    warmUpTicker = C_Timer.NewTicker(0, stepWarmUp)
end

--- Hooks the MacroToolkit frame so the icon search's uses and name index warm up once the frame is first shown,
--- rather than spending login CPU and memory when the macro UI is never opened.
function MT:StartIconSearchWarmUp()
    MacroToolkitFrame:HookScript("OnShow", function()
        if ownWanted then return end
        ownWanted = true
        startWarmUp()
    end)
end

-- the popup opened before the warm-ups finished
local function finishWarmUp()
    ownWanted = true
    startWarmUp()
    while warmUp do stepWarmUp() end
    -- after an error (already reported) the search works with what was found
    if not nameIndexReady then
        nameIndex = nameIndex or {}
        nameIndexReady = true
    end
end

--- Finishes the warm-up at once, for the icon popup when it's created before the warm-up got to everything.
function MT:FinishIconSearchWarmUp()
    finishWarmUp()
end

local function buildIconSet()
    iconSet = {}
    for _, texture in ipairs(MT.MACRO_ICON_FILENAMES) do
        local fileID = tonumber(texture)
        if fileID then iconSet[fileID] = true end
    end
end

local function addResult(icon, added)
    if not icon or added[icon] or #results >= MAX_RESULTS then return end
    added[icon] = true
    tinsert(results, icon)
end

-- a number is tried as a spell ID, an item ID and an icon file ID, and only exact hits are listed
local function findByNumber(number, added)
    local ok, icon, originalIcon = pcall(GetSpellTexture, number)
    if ok and icon and not PLACEHOLDER_ICONS[icon] then
        addSpellUse(number, icon)
        addResult(icon, added)
        if originalIcon and originalIcon ~= icon then
            addSpellUse(number, originalIcon)
            addResult(originalIcon, added)
        end
    end
    local itemIcon = addItemUse(number)
    if itemIcon and not PLACEHOLDER_ICONS[itemIcon] then addResult(itemIcon, added) end
    if not iconSet then buildIconSet() end
    if iconSet[number] or (MT.TextureNames and MT.TextureNames[number]) then addResult(number, added) end
end

-- the item names that start with the text, or else that contain it
local function findItemNames(text, added, prefix)
    local pattern = prefix and "\n" .. text or text
    for c = 1, nameData and #nameData.texts or 0 do
        local lower, starts, values, init = nameTexts[c], nameStarts[c], nameValues[c], 1
        while lower and #results < MAX_RESULTS do
            local hit = string.find(lower, pattern, init, true)
            if not hit then break end
            if prefix then hit = hit + 1 end
            -- the name the hit is in: the last that starts at or before it
            local low, high = 1, #starts
            while low < high do
                local mid = floor((low + high + 1) / 2)
                if starts[mid] <= hit then low = mid else high = mid - 1 end
            end
            local value = values[low]
            if type(value) == "number" then
                addResult(value % ITEM_ICON_FACTOR, added)
            else
                for i = 2, #value, 2 do addResult(value[i], added) end
            end
            -- on to the line break after the name
            init = (starts[low + 1] or #lower + 1) - 1
        end
        if #results >= MAX_RESULTS then return end
    end
end

local function findByName(text, added)
    -- names that start with the text come before names that only contain it; each time the name index (your own
    -- spells and items first) before the other item names
    for _, entry in ipairs(nameIndex) do
        if string.sub(entry.lowerName, 1, #text) == text then addResult(entry.icon, added) end
    end
    findItemNames(text, added, true)
    for _, entry in ipairs(nameIndex) do
        if #results >= MAX_RESULTS then return end
        if string.find(entry.lowerName, text, 2, true) then addResult(entry.icon, added) end
    end
    findItemNames(text, added, false)
    -- the name of an item outside the bags only resolves once the client has cached it
    local itemIcon = addItemUse(text)
    if itemIcon then addResult(itemIcon, added) end
end

--- Fills the results section for the search text. Returns true for a number search, which shows only the results,
--- and whether the results changed.
local function updateResults(searchText)
    local text = strtrim(searchText or ""):lower()
    if text == cachedText then return cachedText:find("^%d+$") ~= nil, false end

    cachedText = text
    wipe(results)
    wipe(resultSet)
    local added = resultSet
    local number = text:match("^%d+$") and tonumber(text)
    if number and number <= MAX_ID then
        findByNumber(number, added)
        return true, true
    elseif not number and #text >= 2 and not text:find("[=!;\"]") then
        findByName(text, added)
    end

    return number ~= nil, true
end

local labels = {spell = L["Spell"], item = L["Item"], toy = _G.TOY, mount = _G.MOUNT}

local function showIconTooltip(_, tooltip, texture)
    local fileID = tonumber(texture)
    local name = fileID and MT.TextureNames and MT.TextureNames[fileID] or (not fileID and texture) or _G.EMBLEM_SYMBOL
    tooltip:AddLine(name, 1, 1, 1)
    if fileID then tooltip:AddDoubleLine(L["File ID"], fileID, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 1, 1, 1) end
    local shown, more = 0, 0
    local listedItems = {}
    for _, use in ipairs(fileID and usesByIcon[fileID] or {}) do
        if use.kind == "item" or use.kind == "toy" then listedItems[use.id] = true end
        if shown < MAX_TOOLTIP_USES then
            shown = shown + 1
            local value = format("%s %s", use.name or "?", GRAY_FONT_COLOR:WrapTextInColorCode(format("(%d)", use.id)))
            tooltip:AddDoubleLine(labels[use.kind], value, NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 1, 1, 1)
        else
            more = more + 1
        end
    end
    -- then the other items with this icon, newest first, from the item names' links
    for c = 1, fileID and nameData and #nameData.links or 0 do
        local icons = linkIcons[c]
        if icons and fileID >= icons[1] and fileID <= icons[#icons] then
            local low, high = 1, #icons
            while low < high do
                local mid = floor((low + high) / 2)
                if icons[mid] < fileID then low = mid + 1 else high = mid end
            end
            if icons[low] == fileID then
                local links, factor, perChunk = linkItems[c], nameData.linkNameFactor, nameData.namesPerChunk
                for k = linkStarts[c][low], (linkStarts[c][low + 1] or #links + 1) - 1 do
                    local itemID, index = floor(links[k] / factor), links[k] % factor
                    if not listedItems[itemID] then
                        listedItems[itemID] = true
                        if shown < MAX_TOOLTIP_USES then
                            shown = shown + 1
                            local chunk, i = floor((index - 1) / perChunk) + 1, (index - 1) % perChunk + 1
                            local starts, text = nameStarts[chunk], nameData.texts[chunk]
                            local name = starts and string.sub(text, starts[i], (starts[i + 1] or #text + 1) - 2) or "?"
                            local value = format("%s %s", name, GRAY_FONT_COLOR:WrapTextInColorCode(format("(%d)", itemID)))
                            tooltip:AddDoubleLine(toyItems[itemID] and labels.toy or labels.item, value,
                                NORMAL_FONT_COLOR.r, NORMAL_FONT_COLOR.g, NORMAL_FONT_COLOR.b, 1, 1, 1)
                        else
                            more = more + 1
                        end
                    end
                end
            end
            break
        end
    end
    if more > 0 then
        tooltip:AddLine(format(L["+%d more"], more), GRAY_FONT_COLOR.r, GRAY_FONT_COLOR.g, GRAY_FONT_COLOR.b)
    end
end

--- Adds the spell/item/icon ID and name search, and the icon tooltip, to an icon selector frame.
--- The frame's sections must include the section returned by MT:GetIconSearchResultsSection().
function MT:AttachIconSearch(iconFrame)
    local search = iconFrame.search
    search:SetScript("BeforeSearchStarted", profiled("BeforeSearchStarted", function()
        -- on open (that restarts the search), so the tooltips name spells and items before any search
        if not nameIndexReady or refreshPending then
            -- before the first scan, which matches the search text against the icon names
            loadIconData()
            if nameIndexReady then refreshOwnUses() else finishWarmUp() end
            refreshPending = nil
        end
        -- the icon data loaded only now, after the warm-up (the setting was turned on)
        if not warmUp then buildItemNames() end
        local changed
        search.resultsOnly, changed = updateResults(search:GetSearchParameter())
        search.excludeTextures = resultSet
        if not changed then return end

        -- a selection among the old results would point at another icon now
        local first, last = search:GetSectionRange(RESULTS_SECTION)
        local selected = iconFrame:GetSelectedIcon()
        if selected and first and selected >= first and selected <= last then iconFrame.selectedID = nil end
    end))
    iconFrame:SetScript("OnIconTooltip", showIconTooltip)
end

function MT:GetIconSearchResultsSection()
    return {count = MAX_RESULTS, GetIconInfo = function(index) return index, RESULT_KIND, results[index] end}
end

--- Forgets the results; the next open adds new spells and items to the name index, which is kept for the session.
function MT:ResetIconSearch()
    iconSet, cachedText, refreshPending = nil, nil, true
    wipe(results)
    wipe(resultSet)
end

if NumyFunctionProfiler then
    addSpellbookUses = profiled("addSpellbookUses", addSpellbookUses)
    addOwnTalentUses = profiled("addOwnTalentUses", addOwnTalentUses)
    addOwnSpecSpellUses = profiled("addOwnSpecSpellUses", addOwnSpecSpellUses)
    addItemUses = profiled("addItemUses", addItemUses)
    addOwnUses = profiled("addOwnUses", addOwnUses)
    refreshOwnUses = profiled("refreshOwnUses", refreshOwnUses)
    saveCache = profiled("saveCache", saveCache)
    stepWarmUp = profiled("stepWarmUp", stepWarmUp)
    finishWarmUp = profiled("finishWarmUp", finishWarmUp)
    loadIconData = profiled("loadIconData", loadIconData)
    buildIconSet = profiled("buildIconSet", buildIconSet)
    findByNumber = profiled("findByNumber", findByNumber)
    buildItemNames = profiled("buildItemNames", buildItemNames)
    findItemNames = profiled("findItemNames", findItemNames)
    findByName = profiled("findByName", findByName)
    updateResults = profiled("updateResults", updateResults)
    showIconTooltip = profiled("showIconTooltip", showIconTooltip)
end
