----------------------------------------------------------------------
-- MetaAchievementLookup  –  Main.lua
-- /mal lookup <id>   — query the current reverse-index
-- /mal gendata       — refresh and export the reverse-index
----------------------------------------------------------------------

local ADDON_NAME = "MetaAchievementLookup"
local PREFIX = "|cff00ccff[MAL]|r "

-- Criteria type constant: "Complete Achievement" (Blizzard: CRITERIA_TYPE_ACHIEVEMENT = 8)
local CRITERIA_TYPE_ACHIEVEMENT = 8

-- Chunk size for the generator scan (achievements per frame)
local SCAN_CHUNK = 25
local scanRunning = false
local RefreshLookupUI

-- Convenience print
local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

----------------------------------------------------------------------
-- A) Chain-aware meta lookup (handles progressive achievement chains)
----------------------------------------------------------------------

-- Collect meta IDs for a single achievement from the data table.
local function CollectMetas(data, achID, seen, result)
    local metas = data[achID]
    if not metas then return end
    for _, metaID in ipairs(metas) do
        if not seen[metaID] then
            seen[metaID] = true
            result[#result + 1] = metaID
        end
    end
end

-- Walk the progressive chain (Normal <-> Heroic <-> Mythic) in both
-- directions and collect all meta-achievement IDs that reference any
-- link in the chain.
local function GetMetasForChain(achID)
    local data = MetaAchievementLookup_Data
    if not data then return {} end

    local seen   = {}
    local result = {}

    -- Walk backwards through predecessors (including achID itself)
    local visited = {}
    local current = achID
    while current and current > 0 and not visited[current] do
        visited[current] = true
        CollectMetas(data, current, seen, result)
        local prev = GetPreviousAchievement(current)
        if not prev or prev == current then break end
        current = prev
    end

    -- Walk forwards through successors
    visited = {}
    current = achID
    while current and current > 0 and not visited[current] do
        visited[current] = true
        local nxt = GetNextAchievement(current)
        if not nxt or nxt == current then break end
        CollectMetas(data, nxt, seen, result)
        current = nxt
    end

    return result
end

----------------------------------------------------------------------
-- B) Runtime lookup  (/mal lookup <id>)
----------------------------------------------------------------------

local function DoLookup(input)
    local idStr = strtrim(input or "")
    local childID = tonumber(idStr)
    if not childID or childID <= 0 or childID >= math.huge or childID % 1 ~= 0 then
        Print("Usage: /mal lookup <achievementID>")
        return
    end

    -- Validate the child achievement exists
    local _, childName = GetAchievementInfo(childID)
    if not childName then
        Print(format("Achievement %d does not exist or is not available.", childID))
        return
    end
    Print(format("Meta-achievements containing |cffffff00[%d] %s|r:", childID, childName))

    local metas = GetMetasForChain(childID)
    if #metas == 0 then
        Print("  (none found in the current database)")
        return
    end

    -- Build sortable list with names
    local list = {}
    for _, metaID in ipairs(metas) do
        local _, metaName = GetAchievementInfo(metaID)
        list[#list + 1] = { id = metaID, name = metaName or "(unknown)" }
    end
    table.sort(list, function(a, b) return a.id < b.id end)

    for _, entry in ipairs(list) do
        Print(format("  %d — %s", entry.id, entry.name))
    end
    Print(format("Total: %d meta-achievement(s).", #list))
end

----------------------------------------------------------------------
-- C) Dev generator  (/mal gendata — chunked scan via C_Timer)
----------------------------------------------------------------------

local FinishGenData  -- forward declaration

local function CollectAllAchievementIDs()
    local ids, seen = {}, {}
    local function Add(id)
        if type(id) == "number" and id > 0 and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local function AddCategories(categories)
        for _, catID in ipairs(categories or {}) do
            local count = GetCategoryNumAchievements(catID, true) or 0
            for index = 1, count do
                Add(GetAchievementInfo(catID, index))
            end
        end
    end
    AddCategories(GetCategoryList())
    AddCategories(GetGuildCategoryList())
    -- Keep hidden/legacy achievements from the shipped index in the scan.
    for childID, parents in pairs(MetaAchievementLookup_Data or {}) do
        Add(childID)
        for _, parentID in ipairs(parents) do Add(parentID) end
    end
    -- Category enumeration only exposes one tier of a progressive chain.
    local cursor = 1
    while cursor <= #ids do
        Add(GetPreviousAchievement(ids[cursor]))
        Add(GetNextAchievement(ids[cursor]))
        cursor = cursor + 1
    end
    table.sort(ids)
    return ids
end

local function DoGenData(quiet)
    if scanRunning then
        if not quiet then Print("An achievement scan is already running.") end
        return
    end
    local allIDs = CollectAllAchievementIDs()
    local total = #allIDs
    if total == 0 then
        if not quiet then Print("No achievements found. Try again once logged in.") end
        return
    end
    scanRunning = true
    if not quiet then Print(format("Scanning %d achievements...", total)) end
    local reverseMap, scannedParents = {}, {}
    local knownParents = {}
    for _, parents in pairs(MetaAchievementLookup_Data or {}) do
        for _, parentID in ipairs(parents) do knownParents[parentID] = true end
    end
    local cursor, metaCount = 1, 0
    local ticker
    ticker = C_Timer.NewTicker(0.02, function()
        -- Achievement data is not needed during combat; resume afterwards.
        if InCombatLockdown() then return end
        local batchEnd = math.min(cursor + SCAN_CHUNK - 1, total)
        for i = cursor, batchEnd do
            local achID = allIDs[i]
            local _, name = GetAchievementInfo(achID)
            if name then
                local numCriteria = GetAchievementNumCriteria(achID)
                -- A known meta returning no criteria can mean data is not ready.
                -- Keep its fallback rather than erase it during login.
                local children = {}
                local complete = numCriteria ~= nil and (numCriteria > 0 or not knownParents[achID])
                for ci = 1, numCriteria or 0 do
                    local ok, description, criteriaType, _, _, _, _, _, assetID =
                        pcall(GetAchievementCriteriaInfo, achID, ci)
                    if not ok or description == nil then
                        complete = false
                    elseif criteriaType == CRITERIA_TYPE_ACHIEVEMENT and type(assetID) == "number" and assetID > 0 then
                        children[assetID] = true
                    end
                end
                if complete then
                    scannedParents[achID] = true
                    local isMeta = false
                    for childID in pairs(children) do
                        reverseMap[childID] = reverseMap[childID] or {}
                        table.insert(reverseMap[childID], achID)
                        isMeta = true
                    end
                    if isMeta then metaCount = metaCount + 1 end
                end
            end
        end
        cursor = batchEnd + 1
        if cursor > total then
            ticker:Cancel()
            scanRunning = false
            if not next(scannedParents) then
                Print("Achievement data is unavailable; keeping the existing database. Try /mal gendata later.")
                return
            end
            -- Retain fallback entries only for unavailable achievements. A successful
            -- scan replaces that parent's old criteria, including removed links.
            for childID, parents in pairs(MetaAchievementLookup_Data or {}) do
                for _, parentID in ipairs(parents) do
                    if not scannedParents[parentID] then
                        reverseMap[childID] = reverseMap[childID] or {}
                        table.insert(reverseMap[childID], parentID)
                    end
                end
            end
            FinishGenData(reverseMap, metaCount, total, quiet)
        end
    end)
end

----------------------------------------------------------------------
-- Output window (scrollable EditBox + Select All / Close buttons)
----------------------------------------------------------------------

local outputFrame

local function CreateOutputFrame()
    if outputFrame then return outputFrame end

    local f = CreateFrame("Frame", "MAL_OutputFrame", UIParent, "BackdropTemplate")
    f:SetSize(700, 500)
    f:SetPoint("CENTER")
    f:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 8, right = 8, top = 8, bottom = 8 },
    })
    f:SetBackdropColor(0, 0, 0, 0.9)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetFrameStrata("DIALOG")
    tinsert(UISpecialFrames, "MAL_OutputFrame")

    -- Title
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetText("MetaAchievementLookup — Generated Data")

    -- Scroll frame
    local sf = CreateFrame("ScrollFrame", "MAL_ScrollFrame", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 16, -40)
    sf:SetPoint("BOTTOMRIGHT", -36, 50)

    -- EditBox inside scroll frame
    local eb = CreateFrame("EditBox", "MAL_EditBox", sf)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(GameFontHighlightSmall)
    eb:SetWidth(sf:GetWidth() or 640)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    sf:SetScrollChild(eb)

    -- "Select All" button (user then Ctrl+C)
    local selBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    selBtn:SetSize(120, 26)
    selBtn:SetPoint("BOTTOMLEFT", 16, 14)
    selBtn:SetText("Select All")
    selBtn:SetScript("OnClick", function()
        eb:SetFocus()
        eb:HighlightText()
    end)

    -- Close button
    local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    closeBtn:SetSize(80, 26)
    closeBtn:SetPoint("BOTTOMRIGHT", -16, 14)
    closeBtn:SetText("Close")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    f.editBox = eb
    outputFrame = f
    return f
end

local function ShowOutputWindow(text)
    local f = CreateOutputFrame()
    f.editBox:SetText(text)
    f.editBox:SetCursorPosition(0)
    f:Show()
end

----------------------------------------------------------------------
-- Finish generation — format output and save to SavedVariables
----------------------------------------------------------------------

FinishGenData = function(reverseMap, metaCount, totalScanned, quiet)
    -- Count children
    local childCount = 0
    for _ in pairs(reverseMap) do childCount = childCount + 1 end

    MetaAchievementLookup_Data = reverseMap
    MetaAchievementLookup_GenDB = reverseMap
    if RefreshLookupUI then RefreshLookupUI() end
    if quiet then return end

    Print(format("Scan complete.  %d achievements scanned.", totalScanned))
    Print(format("  %d meta-achievements found, mapping %d child achievements.", metaCount, childCount))

    -- Build the full Lua snippet
    local lines = {}
    lines[#lines + 1] = "-- Generated by /mal gendata"
    lines[#lines + 1] = "-- Paste this into Data.lua, replacing the existing table.\n"
    lines[#lines + 1] = "MetaAchievementLookup_Data = {"

    -- Sort child IDs for deterministic output
    local sortedChildren = {}
    for childID in pairs(reverseMap) do
        sortedChildren[#sortedChildren + 1] = childID
    end
    table.sort(sortedChildren)

    for _, childID in ipairs(sortedChildren) do
        local metas = reverseMap[childID]
        table.sort(metas)
        local metaStrs = {}
        for _, m in ipairs(metas) do
            metaStrs[#metaStrs + 1] = tostring(m)
        end
        lines[#lines + 1] = format("  [%d] = { %s },", childID, table.concat(metaStrs, ", "))
    end

    lines[#lines + 1] = "}"

    local snippet = table.concat(lines, "\n")
    ShowOutputWindow(snippet)

    Print("Data also saved to SavedVariables (MetaAchievementLookup_GenDB).")
    Print("Use Select All + Ctrl-C in the window, or copy from"
        .. " WTF/<account>/SavedVariables/" .. ADDON_NAME .. ".lua after logout.")
end

----------------------------------------------------------------------
-- Slash command router
----------------------------------------------------------------------

SLASH_MAL1 = "/mal"
SlashCmdList["MAL"] = function(msg)
    local cmd, rest = strsplit(" ", strtrim(msg), 2)
    cmd = strlower(cmd or "")

    if cmd == "lookup" then
        DoLookup(rest)
    elseif cmd == "gendata" then
        DoGenData()
    else
        Print("Commands:")
        Print("  /mal lookup <achievementID>  — show meta-achievements containing this child")
        Print("  /mal gendata                 — refresh & export reverse-index data")
    end
end

Print("Loaded. Type /mal for help.")

----------------------------------------------------------------------
-- D) Achievement UI: addon-owned cards, without rebuilding Blizzard's list.
----------------------------------------------------------------------

local MINI_ACH_HEIGHT = 60
local PADDING = 4
local metaRowPool = {}
local metaContainer
local metaPanel
local metaScroll
local metaTooltip
local activeAchID
local panelContentHeight = 0
local requiredButtons = setmetatable({}, { __mode = "k" })

local function LayoutMetaPanel()
    if not metaPanel then return end
    local width = 420
    local height = math.min(panelContentHeight + 92, 420)
    metaPanel:ClearAllPoints()
    metaPanel:SetPoint("TOPRIGHT", AchievementFrame, "BOTTOMRIGHT", 0, -8)
    local scale = AchievementFrame:GetEffectiveScale() / metaPanel:GetEffectiveScale()
    local below = (AchievementFrame:GetBottom() or 0) * scale - 16
    if below >= 156 then height = math.min(height, below) end
    metaPanel:SetWidth(width)
    metaPanel:SetHeight(height)
    metaContainer:SetWidth(width - 44)
end

local function CreateMetaContainer()
    if metaContainer then return metaContainer end

    local panel = CreateFrame("Frame", "MAL_MetaPanel", AchievementFrame, "BackdropTemplate")
    panel:SetSize(420, 240)
    panel:SetClampedToScreen(true)
    panel:SetFrameStrata("DIALOG")
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
        insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    panel:SetBackdropColor(0.035, 0.035, 0.045, 0.98)
    panel:SetBackdropBorderColor(0.42, 0.36, 0.24, 1)
    panel:EnableMouse(true)
    panel:Hide()
    tinsert(UISpecialFrames, "MAL_MetaPanel")
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    local logo = panel:CreateTexture(nil, "ARTWORK")
    logo:SetSize(28, 28)
    logo:SetPoint("TOPLEFT", 12, -10)
    logo:SetTexture("Interface\\AddOns\\MetaAchievementLookup\\media\\logo64x64.tga")
    title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
    title:SetPoint("RIGHT", panel, "RIGHT", -34, 0)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetText("Meta Achievement Lookup")
    title:SetTextColor(1, 0.82, 0.35)
    local subtitle = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subtitle:SetPoint("TOPLEFT", 14, -44)
    subtitle:SetPoint("RIGHT", panel, "RIGHT", -14, 0)
    subtitle:SetJustifyH("LEFT")
    subtitle:SetWordWrap(false)
    subtitle:SetTextColor(0.75, 0.73, 0.68)
    panel.subtitle = subtitle
    local rule = panel:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", 12, -64)
    rule:SetPoint("TOPRIGHT", -12, -64)
    rule:SetHeight(1)
    rule:SetColorTexture(0.6, 0.46, 0.22, 0.45)
    local footer = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    footer:SetPoint("BOTTOM", 0, 9)
    footer:SetTextColor(0.6, 0.58, 0.53)
    panel.footer = footer
    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() panel:Hide() end)
    panel:SetScript("OnHide", function()
        activeAchID = nil
        if metaTooltip then metaTooltip:Hide() end
    end)
    metaScroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    metaScroll:SetPoint("TOPLEFT", 10, -70)
    metaScroll:SetPoint("BOTTOMRIGHT", -34, 26)
    local c = CreateFrame("Frame", nil, metaScroll)
    c:SetWidth(376)
    metaScroll:SetScrollChild(c)
    metaPanel = panel
    metaContainer = c
    local elapsedSinceLayout = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        elapsedSinceLayout = elapsedSinceLayout + elapsed
        if elapsedSinceLayout >= 0.2 then
            elapsedSinceLayout = 0
            LayoutMetaPanel()
        end
    end)
    metaTooltip = CreateFrame("GameTooltip", "MAL_MetaTooltip", UIParent, "GameTooltipTemplate")
    return c
end

local function GetMiniAchRow(index)
    if metaRowPool[index] then return metaRowPool[index] end

    local c = CreateMetaContainer()
    local row = CreateFrame("Button", nil, c, "BackdropTemplate")
    row:SetHeight(MINI_ACH_HEIGHT)
    row:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 8,
        insets = { left = 4, right = 4, top = 4, bottom = 4 },
    })

    row:SetBackdropBorderColor(0.22, 0.20, 0.16, 0.8)

    local iconFrame = CreateFrame("Frame", nil, row)
    iconFrame:SetSize(36, 36)
    iconFrame:SetPoint("LEFT", 8, 0)
    row.iconFrame = iconFrame

    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    row.icon = icon

    local iconBorder = iconFrame:CreateTexture(nil, "OVERLAY")
    iconBorder:SetPoint("TOPLEFT", icon, "TOPLEFT", -3, 3)
    iconBorder:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 3, -3)
    iconBorder:SetTexture("Interface\\AchievementFrame\\UI-Achievement-IconFrame")
    iconBorder:SetTexCoord(0, 0.5625, 0, 0.5625)
    row.iconBorder = iconBorder

    local check = iconFrame:CreateTexture(nil, "OVERLAY", nil, 2)
    check:SetSize(18, 18)
    check:SetPoint("BOTTOMLEFT", icon, "BOTTOMLEFT", -4, -4)
    check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    check:Hide()
    row.check = check

    local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetJustifyH("LEFT")
    name:SetPoint("TOPLEFT", iconFrame, "TOPRIGHT", 8, -2)
    name:SetPoint("RIGHT", row, "RIGHT", -60, 0)
    name:SetWordWrap(false)
    row.name = name

    local desc = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetJustifyH("LEFT")
    desc:SetJustifyV("TOP")
    desc:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
    desc:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    desc:SetWordWrap(true)
    desc:SetMaxLines(2)
    desc:SetTextColor(0.6, 0.6, 0.6)
    row.desc = desc

    local points = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    points:SetPoint("TOPRIGHT", row, "TOPRIGHT", -10, -6)
    row.points = points

    row:SetHighlightTexture("Interface\\AchievementFrame\\UI-Achievement-Alert-Glow", "ADD")
    row:GetHighlightTexture():SetAlpha(0.15)

    row:SetScript("OnClick", function(self)
        local id = self.achievementID
        if id then
            local openAchievement = ShowAchievementFrameForAchievement or OpenAchievementFrameToAchievement
            if openAchievement then
                openAchievement(id)
            else
                Print("Achievement navigation is unavailable in this client.")
            end
        end
    end)
    row:SetScript("OnEnter", function(self)
        if self.achievementID then
            local link = GetAchievementLink(self.achievementID)
            if link then
                metaTooltip:SetOwner(self, "ANCHOR_RIGHT")
                metaTooltip:SetHyperlink(link)
                metaTooltip:Show()
            end
        end
    end)
    row:SetScript("OnLeave", function() metaTooltip:Hide() end)

    metaRowPool[index] = row
    return row
end

local function PopulateContainer(list)
    for i = 1, #list do
        local row = GetMiniAchRow(i)
        local entry = list[i]
        row.achievementID = entry.id
        row.icon:SetTexture(entry.icon)
        row.name:SetText(entry.name)
        row.desc:SetText(entry.description)
        row.points:SetText(entry.pts > 0 and (entry.pts .. " pts") or "")

        if entry.completed then
            row.icon:SetDesaturated(false)
            row.check:Show()
            row.name:SetTextColor(0.72, 0.90, 0.65)
            row:SetBackdropColor(0.07, 0.10, 0.07, 0.95)
            row.points:SetTextColor(1, 0.82, 0)
        else
            row.icon:SetDesaturated(true)
            row.check:Hide()
            row.name:SetTextColor(1, 0.82, 0.35)
            row:SetBackdropColor(0.075, 0.07, 0.06, 0.95)
            row.points:SetTextColor(0.55, 0.78, 0.95)
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", metaContainer, "TOPLEFT", 4, -(PADDING + (i - 1) * (MINI_ACH_HEIGHT + PADDING)))
        row:SetPoint("TOPRIGHT", metaContainer, "TOPRIGHT", -4, -(PADDING + (i - 1) * (MINI_ACH_HEIGHT + PADDING)))
        row:Show()
    end
    for i = #list + 1, #metaRowPool do
        metaRowPool[i]:Hide()
    end
end

local function ShowMetaRows(achID)
    local metas = GetMetasForChain(achID)
    if #metas == 0 then return end

    local list = {}
    for _, metaID in ipairs(metas) do
        local _, metaName, metaPoints, metaCompleted, _, _, _, metaDesc, _, metaIcon = GetAchievementInfo(metaID)
        list[#list + 1] = {
            id          = metaID,
            name        = metaName or ("Achievement #" .. metaID),
            description = metaDesc or "",
            completed   = metaCompleted,
            icon        = metaIcon or 136243,
            pts         = metaPoints or 0,
        }
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    CreateMetaContainer()
    local cachedContainerH = PADDING + #list * (MINI_ACH_HEIGHT + PADDING)

    PopulateContainer(list)

    metaContainer:SetHeight(cachedContainerH)
    panelContentHeight = cachedContainerH + 8
    local _, childName = GetAchievementInfo(achID)
    metaPanel.subtitle:SetText("Required for · " .. (childName or ("Achievement #" .. achID)))
    metaPanel.footer:SetText(format("%d meta-achievement%s · Click to open", #list, #list == 1 and "" or "s"))
    LayoutMetaPanel()
    metaScroll:SetVerticalScroll(0)
    activeAchID = achID
    metaPanel:Show()
end

RefreshLookupUI = function()
    for button, btn in pairs(requiredButtons) do
        btn:SetShown(not button.collapsed and #GetMetasForChain(button.id) > 0)
    end
    if metaPanel and metaPanel:IsShown() and activeAchID then
        if #GetMetasForChain(activeAchID) > 0 then
            ShowMetaRows(activeAchID)
        else
            metaPanel:Hide()
        end
    end
end

local uiHooked = false
local function HookAchievementUI()
    if uiHooked or not AchievementTemplateMixin then return end
    uiHooked = true

    hooksecurefunc(AchievementTemplateMixin, "Init", function(button)
        local achID = button.id
        local btn = requiredButtons[button]
        if not btn then
            btn = CreateFrame("Button", nil, button, "UIPanelButtonTemplate")
            btn:SetSize(80, 18)
            btn:SetText("Required for")
            btn:GetFontString():SetFont(btn:GetFontString():GetFont(), 10)
            btn:SetScript("OnClick", function(self)
                local id = self:GetParent().id
                if metaPanel and metaPanel:IsShown() and activeAchID == id then
                    metaPanel:Hide()
                else
                    ShowMetaRows(id)
                end
            end)
            requiredButtons[button] = btn
        end
        btn:ClearAllPoints()
        btn:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 56, 5)
        btn:SetFrameLevel(button:GetFrameLevel() + 5)
        btn:SetShown(not button.collapsed and #GetMetasForChain(achID) > 0)
        if metaPanel and activeAchID and not button.collapsed and activeAchID ~= achID then
            metaPanel:Hide()
        end
    end)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, addon)
    if event == "PLAYER_LOGIN" then
        DoGenData(true)
        self:UnregisterEvent("PLAYER_LOGIN")
    elseif addon == "Blizzard_AchievementUI" then
        HookAchievementUI()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)
HookAchievementUI()
