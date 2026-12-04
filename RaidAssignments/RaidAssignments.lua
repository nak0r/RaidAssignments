-- RaidAssignments - RaidAssignments.lua
-- Main window frame, tabs, assignment row builders, Pug Tools panel,
-- slash commands, and event wiring.

local ADDON, RA = ...
local UI = RA.UI
local MS = RA.MS
local Sync = RA.Sync
local Peers = RA.Peers

UI.currentTab = "ICC"
local tabs = {}
local rows = {}
local reportKeys = {}

local frame = CreateFrame("Frame", "RaidAssignmentsFrame", UIParent)
UI.frame = frame
frame:SetWidth(690)
frame:SetHeight(520)
frame:SetPoint("CENTER")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
frame:Hide()

RA.ApplySolidBlackWindow(frame, "DIALOG")
frame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "DIALOG") end)

local addonVersion = GetAddOnMetadata(ADDON, "Version")
local baseTitleText = "RaidAssignments" .. (addonVersion and (" v" .. addonVersion) or "")

local titleBar = CreateFrame("Frame", nil, frame)
titleBar:SetPoint("TOP", 0, -14)
titleBar:SetHeight(22)
titleBar:SetWidth(340)

local titlePrefix = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
titlePrefix:SetPoint("LEFT", titleBar, "LEFT", 0, 0)
titlePrefix:SetText(baseTitleText .. " ")

local modeHitbox = CreateFrame("Frame", nil, titleBar)
modeHitbox:SetPoint("LEFT", titlePrefix, "RIGHT", 0, 0)
modeHitbox:SetHeight(22)
modeHitbox:SetWidth(140)
modeHitbox:EnableMouse(true)

local modeText = modeHitbox:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
modeText:SetPoint("LEFT", modeHitbox, "LEFT", 0, 0)

local function GetCurrentModeDetails()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return "TEST MODE",
            " |cffffcc00[TEST MODE]|r",
            "Test mode is enabled in Options (or via /ras test). A 25-player mock roster is loaded and announcements print to your local chat frame only."
    elseif GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        if RA.PlayerCanAnnounceInRaid() then
            return "LEADER/ASSIST",
                " |cff33ff99[LEADER/ASSIST]|r",
                "Reason: Raid leader/assist"
        else
            return "READ-ONLY",
                " |cffff5555[READ-ONLY]|r",
                "Reason: NOT Raid leader/assist"
        end
    else
        return "SOLO",
            " |cffaaaaaa[SOLO]|r",
            "Reason: Solo/Party"
    end
end

modeHitbox:SetScript("OnEnter", function(self)
    local modeName, _, reason = GetCurrentModeDetails()
    RA.BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Current Mode: " .. modeName, 1, 1, 1)
    GameTooltip:AddLine(reason, 1, 0.82, 0, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Available Modes:", 1, 1, 1)
    GameTooltip:AddLine("|cffaaaaaa[SOLO]|r - Not in a raid (solo or in a 5-man party); full editing. Party announcements go to /party, otherwise local chat.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cff33ff99[LEADER/ASSIST]|r - Raid leader or assistant; full editing, live sync, and /raid or /rw announcements.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffff5555[READ-ONLY]|r - Regular raid member; view-only with automatic sync from leaders/assistants.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffffcc00[TEST MODE]|r - Simulated 25-player roster with local-only chat output.", 0.85, 0.85, 0.85, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
modeHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

function UI.UpdateTitleIndicator()
    local _, coloredTag = GetCurrentModeDetails()
    titlePrefix:SetText(baseTitleText)
    modeText:SetText(coloredTag)

    local prefixW = titlePrefix:GetStringWidth() or 160
    local modeW = modeText:GetStringWidth() or 110
    modeHitbox:SetWidth(math.max(20, modeW + 4))
    titleBar:SetWidth(prefixW + modeW + 4)
end

-- "Made for" footer, centered under the bottom button row
do
    local footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footer:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6)
    footer:SetText("Made for <SoulShatter> on Warmane: Icecrown.")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
end

local rosterText = RA.MakeLabel(frame, "Roster: loading...", 18, -42)
local peersHitbox = CreateFrame("Frame", nil, frame)
peersHitbox:SetPoint("LEFT", rosterText, "RIGHT", 14, 0)
peersHitbox:SetHeight(18)
peersHitbox:SetWidth(150)
peersHitbox:EnableMouse(true)

local peersText = peersHitbox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
peersText:SetPoint("LEFT", peersHitbox, "LEFT", 0, 0)
peersText:SetText("")

peersHitbox:SetScript("OnEnter", function(self)
    if not Sync.GetAddonMessageChannel() then return end
    Peers.PruneByCurrentGroup(true)
    RA.BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("RaidAssignments Peers", 1, 1, 1)

    local me = RA.StripRealm(UnitName("player"))
    local myVer = tostring(GetAddOnMetadata(ADDON, "Version") or "?")
    local _, myClass = UnitClass("player")
    if me and me ~= "" then
        local r, g, b = RA.ClassColor(myClass)
        GameTooltip:AddDoubleLine(me .. " (you)", "v" .. myVer, r, g, b, 0.85, 0.85, 0.85)
    end

    local others = {}
    for name, info in pairs(Peers.users) do
        table.insert(others, {
            name = name,
            version = tostring(info.version or "?"),
            class = info.class or Peers.DetectPlayerClassInGroup(name),
        })
    end
    table.sort(others, function(a, b) return a.name < b.name end)

    if #others == 0 then
        GameTooltip:AddLine("No other group members detected yet.", 0.75, 0.75, 0.75, true)
    else
        for _, p in ipairs(others) do
            local r, g, b = RA.ClassColor(p.class)
            GameTooltip:AddDoubleLine(p.name, "v" .. p.version, r, g, b, 1, 0.82, 0)
        end
    end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
peersHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

function UI.UpdateHeaderStatus()
    local total, inGroup = Peers.CountGroupUsers()
    if inGroup then
        if total > 1 then
            peersText:SetText("|cff33ff99Addon peers in group: " .. total .. "|r")
        else
            peersText:SetText("Addon peers in group: " .. total)
        end
        peersHitbox:SetWidth(math.max(40, (peersText:GetStringWidth() or 120) + 6))
        peersHitbox:Show()
    else
        peersText:SetText("")
        peersHitbox:SetWidth(1)
        peersHitbox:Hide()
    end
end

local refresh = RA.MakeButton(frame, "Refresh roster", 105, 22, function()
    Peers.BroadcastPing("HELLO")
    if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
        Sync.SchedulePush()
    end
    UI.BuildRows()
end)
refresh:SetPoint("TOPRIGHT", -18, -37)

-- Scroll area & "Select all" checkbox
local scrollChild
local selectAllCheck, selectAllLabel

do
    local scroll = CreateFrame("ScrollFrame", "RaidAssignmentsScrollFrame", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, -96)
    scroll:SetPoint("BOTTOMRIGHT", -34, 52)
    scrollChild = CreateFrame("Frame", nil, scroll)
    scrollChild:SetWidth(620)
    scrollChild:SetHeight(1)
    scroll:SetScrollChild(scrollChild)

    selectAllCheck = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
    selectAllCheck:SetWidth(22)
    selectAllCheck:SetHeight(22)
    selectAllCheck:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 8, -3)
    selectAllLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    selectAllLabel:SetPoint("LEFT", selectAllCheck, "RIGHT", 4, 0)
    selectAllLabel:SetText("Select all")
    selectAllCheck:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        for _, k in ipairs(reportKeys) do RA.SetReported(k, on) end
        RA.Log("DEBUG", "report select all (%s) = %s", tostring(UI.currentTab), on and "on" or "off")
        UI.BuildRows()
    end)
    selectAllCheck:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Select all", 1, 1, 1)
        GameTooltip:AddLine("Include or exclude every option on this tab when announcing.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    selectAllCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    selectAllCheck:Hide()
    selectAllLabel:Hide()
end

local function RefreshSelectAll()
    if not selectAllCheck then return end
    local all = #reportKeys > 0
    for _, k in ipairs(reportKeys) do
        if not RA.IsReported(k) then all = false break end
    end
    selectAllCheck:SetChecked(all)
end

-- Checkbox deciding whether one option is included in reports.
local function MakeReportCheck(parent, key, readOnly, size)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetWidth(size or 22)
    cb:SetHeight(size or 22)
    cb:SetChecked(RA.IsReported(key))
    cb:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        RA.SetReported(key, on)
        RA.Log("DEBUG", "report %s = %s", key, on and "on" or "off")
        RefreshSelectAll()
    end)
    cb:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Include in report", 1, 1, 1)
        GameTooltip:AddLine("Checked options are posted by Announce assignments.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if readOnly then cb:Disable() end
    return cb
end

-- Pug Tools panel: created once and shown only on the PUG tab.
local pugPanel
do
    pugPanel = CreateFrame("Frame", nil, scrollChild)
    UI.pugPanel = pugPanel
    pugPanel:SetPoint("TOPLEFT", 0, -28)
    pugPanel:SetWidth(620)
    pugPanel:SetHeight(440)
    pugPanel.reportChecks = {}
    pugPanel:Hide()

    local lootHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    lootHeading:SetPoint("TOPLEFT", 12, -4)
    lootHeading:SetText("Loot")

    local lootLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lootLabel:SetPoint("TOPLEFT", 36, -62)
    lootLabel:SetText("Edit Loot Rules:")
    do
        local cb = MakeReportCheck(pugPanel, "pug_loot", false, 22)
        cb:SetPoint("TOPLEFT", 10, -58)
        table.insert(pugPanel.reportChecks, { key = "pug_loot", cb = cb })
    end

    local lootEdit = CreateFrame("EditBox", "RaidAssignmentsLootRulesEdit", pugPanel, "InputBoxTemplate")
    lootEdit:SetPoint("TOPLEFT", 20, -82)
    lootEdit:SetWidth(400)
    lootEdit:SetHeight(22)
    lootEdit:SetAutoFocus(false)
    lootEdit:SetMaxLetters(240)
    lootEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    lootEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    lootEdit:SetScript("OnEditFocusGained", function(self)
        if RA.IsReadOnlyMode() then self:ClearFocus() end
    end)
    lootEdit:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            if RA.IsReadOnlyMode() then
                self:SetText(RaidAssignmentsDB.lootRules or "")
                return
            end
            RaidAssignmentsDB.lootRules = self:GetText()
        end
    end)
    pugPanel.edit = lootEdit

    local lootPost = RA.MakeButton(pugPanel, "Post Loot Rules", 130, 24, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can post loot rules.")
            return
        end
        RaidAssignmentsDB.lootRules = lootEdit:GetText()
        RA.PostLootRules()
    end)
    lootPost:SetPoint("TOPLEFT", 16, -28)
    pugPanel.postButton = lootPost
    RA.RegisterCooldownButton(lootPost, "Post Loot Rules")

    local buffHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    buffHeading:SetPoint("TOPLEFT", 12, -120)
    buffHeading:SetText("Paladin Buffs")

    pugPanel.buffDropdowns = {}
    local buffY = -178
    for _, def in ipairs(RA.definitions) do
        if def.tab == "PUG" then
            local label = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("TOPLEFT", 36, buffY - 4)
            label:SetWidth(140)
            label:SetJustifyH("LEFT")
            label:SetText(def.label)
            local key = def.key
            local dd = RA.MakeDropdown(pugPanel, 155, function(value)
                RA.GetData(key).player = value
                RA.Log("DEBUG", "pug buff %s = %s", key, tostring(value))
                Sync.SchedulePush()
            end)
            dd:SetPoint("TOPLEFT", 176, buffY + 2)
            local cb = MakeReportCheck(pugPanel, key, false, 22)
            cb:SetPoint("TOPLEFT", 10, buffY)
            table.insert(pugPanel.reportChecks, { key = key, cb = cb })
            table.insert(pugPanel.buffDropdowns, { key = key, dd = dd })
            buffY = buffY - 27
        end
    end

    local buffPost = RA.MakeButton(pugPanel, "Post Buff Assignments", 160, 24, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can post buff assignments.")
            return
        end
        RA.PostBuffAssignments()
    end)
    buffPost:SetPoint("TOPLEFT", 16, -144)
    pugPanel.buffPostButton = buffPost
    RA.RegisterCooldownButton(buffPost, "Post Buff Assignments")

    local toolsHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    toolsHeading:SetPoint("TOPLEFT", 12, buffY - 12)
    toolsHeading:SetText("Other tools")

    local msY = buffY - 38
    do
        local cb = MakeReportCheck(pugPanel, "pug_ms", false, 22)
        cb:SetPoint("TOPLEFT", 10, msY + 1)
        table.insert(pugPanel.reportChecks, { key = "pug_ms", cb = cb })
    end

    local msRequest = RA.MakeButton(pugPanel, "Request MS Changes", 160, 24, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can request MS changes.")
            return
        end
        MS.StartRequest()
    end)
    msRequest:SetPoint("TOPLEFT", 36, msY)
    pugPanel.msButton = msRequest
    RA.RegisterCooldownButton(msRequest, "Request MS Changes")
    msRequest:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Request MS Changes", 1, 1, 1)
        GameTooltip:AddLine("Announces \"Post MS Changes in raid chat now!\", then listens to /raid for the timer length. Anyone typing \"MS\" followed by their new main spec is recorded live in the MS window.", nil, nil, nil, true)
        GameTooltip:AddLine("When the timer ends, \"MS changes are closed.\" is announced and the entries become editable until you click Accept Changes.", nil, nil, nil, true)
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msRequest:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local msTimerLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    msTimerLabel:SetPoint("TOPLEFT", 214, msY - 5)
    msTimerLabel:SetText("Timer (sec):")

    local msDuration = CreateFrame("EditBox", "RaidAssignmentsMSDurationEdit", pugPanel, "InputBoxTemplate")
    msDuration:SetPoint("TOPLEFT", 296, msY - 1)
    msDuration:SetWidth(40)
    msDuration:SetHeight(22)
    msDuration:SetAutoFocus(false)
    msDuration:SetNumeric(true)
    msDuration:SetMaxLetters(3)
    msDuration:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    msDuration:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    msDuration:SetScript("OnEditFocusGained", function(self)
        if RA.IsReadOnlyMode() then self:ClearFocus() end
    end)
    msDuration:SetScript("OnEditFocusLost", function(self)
        local n = tonumber(self:GetText()) or RaidAssignmentsDB.msDuration or 60
        n = math.max(10, math.min(600, math.floor(n)))
        RaidAssignmentsDB.msDuration = n
        self:SetText(tostring(n))
    end)
    msDuration:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("MS listening time", 1, 1, 1)
        GameTooltip:AddLine("Seconds to listen for MS changes (10 - 600).", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msDuration:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pugPanel.msDuration = msDuration

    local msCancel = RA.MakeButton(pugPanel, "Cancel Timer", 110, 24, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can cancel MS requests.")
            return
        end
        MS.CancelRequest()
    end)
    msCancel:SetPoint("LEFT", msDuration, "RIGHT", 12, 0)
    pugPanel.msCancelButton = msCancel
    msCancel:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Cancel Timer", 1, 1, 1)
        GameTooltip:AddLine("Stops the active MS listening countdown without posting a closing message.", nil, nil, nil, true)
        if not (MS.IsActive and MS.IsActive()) then
            GameTooltip:AddLine("Only available while a countdown is active.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msCancel:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local msPost = RA.MakeButton(pugPanel, "Post MS Changes", 160, 24, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can post MS changes.")
            return
        end
        RA.PostMSChanges()
    end)
    msPost:SetPoint("TOPLEFT", 36, msY - 30)
    pugPanel.msPostButton = msPost
    RA.RegisterCooldownButton(msPost, "Post MS Changes")
    msPost:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Post MS Changes", 1, 1, 1)
        GameTooltip:AddLine("Posts accepted main spec changes to chat.", nil, nil, nil, true)
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msPost:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local msOpen = RA.MakeButton(pugPanel, "Open MS Window", 160, 24, function() MS.OpenWindow() end)
    msOpen:SetPoint("TOPLEFT", 36, msY - 60)
    pugPanel.msOpenButton = msOpen

    local msStatus = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    msStatus:SetPoint("LEFT", msOpen, "RIGHT", 10, 0)
    pugPanel.msStatus = msStatus

    pugPanel.msUpdate = function()
        MS.UpdateStatusLabel(pugPanel.msStatus)
        if pugPanel.msCancelButton then
            if not RA.IsReadOnlyMode() and MS.IsActive and MS.IsActive() then
                pugPanel.msCancelButton:Enable()
            else
                pugPanel.msCancelButton:Disable()
            end
        end
    end
end

local function BuildRosterTab(roster, y)
    local readOnly = RA.IsReadOnlyMode()
    local rt = RA.GetTankStore()
    local mtValue, maValue, thirdValue = RA.GetRosterTanks(roster)
    local tankRoster = RA.FilterRosterByClasses(roster, RA.TANK_CLASSES)

    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Raid Tanks")
    table.insert(rows, section)
    y = y - 22

    local tankRows = {
        { label = "Main Tank (/mt)",   note = "RS: Outside Main Tank, ICC: Main Tank", selected = mtValue,    onChanged = function(value) rt.mt = value; RA.Log("DEBUG", "roster tank mt = %s", value); Sync.SchedulePush() end },
        { label = "Main Assist (/ma)", note = "RS: Outside Adds Tank, ICC: Off Tank", selected = maValue,    onChanged = function(value) rt.ma = value; RA.Log("DEBUG", "roster tank ma = %s", value); Sync.SchedulePush() end },
        { label = "Third Tank",        note = "RS: Inside Main Tank", selected = thirdValue, onChanged = function(value) rt.third = value; RA.Log("DEBUG", "roster tank third = %s", value); Sync.SchedulePush() end },
    }

    for _, item in ipairs(tankRows) do
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(26)

        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 4, 0)
        label:SetWidth(130)
        label:SetJustifyH("LEFT")
        label:SetText(item.label)

        local dd = RA.MakeDropdown(rowFrame, 155, item.onChanged)
        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
        dd:Refresh(item.selected, tankRoster, true, readOnly)

        if item.note then
            local note = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            note:SetPoint("LEFT", dd, "RIGHT", -8, 2)
            note:SetText(item.note)
        end

        table.insert(rows, rowFrame)
        y = y - 27
    end

    -- Healer selection (up to 6). Not used for anything yet.
    y = y - 8
    local healerSection = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    healerSection:SetPoint("TOPLEFT", 12, y)
    healerSection:SetText("Healers")
    table.insert(rows, healerSection)
    y = y - 22

    local healerHint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    healerHint:SetPoint("TOPLEFT", 14, y)
    healerHint:SetWidth(560)
    healerHint:SetJustifyH("LEFT")
    healerHint:SetText("Select up to 6 healers (Priest, Paladin, Druid, Shaman). Not used for anything yet.")
    table.insert(rows, healerHint)
    y = y - 22

    local healerRoster = RA.FilterRosterByClasses(roster, RA.HEALER_CLASSES)
    for i = 1, RA.MAX_HEALERS do
        local key = "heal" .. i
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(26)

        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 4, 0)
        label:SetWidth(130)
        label:SetJustifyH("LEFT")
        label:SetText("Healer " .. i)

        local dd = RA.MakeDropdown(rowFrame, 155, function(value) rt[key] = value; RA.Log("DEBUG", "roster %s = %s", key, value); Sync.SchedulePush() end)
        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
        dd:Refresh(rt[key], healerRoster, true, readOnly)

        table.insert(rows, rowFrame)
        y = y - 27
    end

    return y
end

local function BuildTankSummary(y, lines)
    -- Read-only view of the tanks chosen on the Roster tab (used by Ruby Sanctum).
    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Tanks (set on Roster tab)")
    table.insert(rows, section)
    y = y - 22
    local classByName = {}
    for _, member in ipairs(RA.GetRoster()) do classByName[member.name] = member.class end
    for _, item in ipairs(lines) do
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(18)
        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 26, 0)
        label:SetWidth(175)
        label:SetJustifyH("LEFT")
        label:SetText(item[1])
        if item[3] then
            local cb = MakeReportCheck(rowFrame, item[3], RA.IsReadOnlyMode(), 20)
            cb:SetPoint("LEFT", 2, 0)
            table.insert(reportKeys, item[3])
        end
        local value = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        value:SetPoint("LEFT", label, "RIGHT", 6, 0)
        if item[2] and item[2] ~= "" then
            local r, g, b = RA.ClassColor(classByName[item[2]])
            value:SetText(item[2])
            value:SetTextColor(r, g, b)
        else
            value:SetText("|cff888888— not set —|r")
        end
        table.insert(rows, rowFrame)
        y = y - 19
    end
    return y - 4
end

local UpdateControlPermissions -- forward declaration

function UI.BuildRows()
    for _, row in ipairs(rows) do
        row:Hide()
        -- A nil parent is invalid for FontStrings/Textures in 3.3.5a.
        -- Reparent to UIParent so old controls can be discarded safely.
        row:SetParent(UIParent)
    end
    rows = {}
    local readOnly = RA.IsReadOnlyMode()
    local roster = RA.GetRoster()
    local currentTab = UI.currentTab
    RA.Log("DEBUG", "BuildRows tab=%s roster=%d test=%s readonly=%s", currentTab, #roster, RaidAssignmentsDB.testMode and "on" or "off", readOnly and "on" or "off")
    rosterText:SetText((RaidAssignmentsDB.testMode and "|cffffcc00TEST ROSTER: |r" or "Roster: ") .. #roster .. " players")
    UI.UpdateTitleIndicator()
    UI.UpdateHeaderStatus()
    if UpdateControlPermissions then UpdateControlPermissions() end

    reportKeys = {}
    local showSelect = (currentTab ~= "ROSTER")
    if selectAllCheck then
        if showSelect then
            selectAllCheck:Show()
            selectAllLabel:Show()
            if readOnly then selectAllCheck:Disable() else selectAllCheck:Enable() end
        else
            selectAllCheck:Hide()
            selectAllLabel:Hide()
        end
    end
    local y = showSelect and -30 or -4
    if pugPanel then pugPanel:Hide() end

    if currentTab == "PUG" then
        if pugPanel then
            pugPanel.edit:SetText(RaidAssignmentsDB.lootRules or "")
            pugPanel.edit:SetCursorPosition(0)
            for _, rc in ipairs(pugPanel.reportChecks) do
                rc.cb:SetChecked(RA.IsReported(rc.key))
                if readOnly then rc.cb:Disable() else rc.cb:Enable() end
                table.insert(reportKeys, rc.key)
            end
            RefreshSelectAll()
            local paladins = RA.FilterRosterByClasses(roster, { PALADIN = true })
            for _, bd in ipairs(pugPanel.buffDropdowns) do
                bd.dd:Refresh(RA.GetData(bd.key).player, paladins, true, readOnly)
            end
            pugPanel.msDuration:SetText(tostring(RaidAssignmentsDB.msDuration or 60))
            if pugPanel.msUpdate then pugPanel.msUpdate() end
            if readOnly then
                pugPanel.edit:ClearFocus()
                pugPanel.edit:EnableMouse(false)
                pugPanel.msDuration:ClearFocus()
                pugPanel.msDuration:EnableMouse(false)
                pugPanel.postButton:Disable()
                pugPanel.buffPostButton:Disable()
                pugPanel.msButton:Disable()
                if pugPanel.msPostButton then pugPanel.msPostButton:Disable() end
                if pugPanel.msCancelButton then pugPanel.msCancelButton:Disable() end
            else
                pugPanel.edit:EnableMouse(true)
                pugPanel.msDuration:EnableMouse(true)
                if RA.SendCooldownRemaining() <= 0 then
                    pugPanel.postButton:Enable()
                    pugPanel.buffPostButton:Enable()
                    pugPanel.msButton:Enable()
                    if pugPanel.msPostButton then pugPanel.msPostButton:Enable() end
                end
                if pugPanel.msCancelButton then
                    if MS.IsActive and MS.IsActive() then
                        pugPanel.msCancelButton:Enable()
                    else
                        pugPanel.msCancelButton:Disable()
                    end
                end
            end
            pugPanel:Show()
        end
        scrollChild:SetHeight(500)
        return
    end

    if currentTab == "ROSTER" then
        y = BuildRosterTab(roster, y)
        scrollChild:SetHeight(math.max(1, -y + 10))
        return
    end

    if currentTab == "RS" then
        local mt, ma, third = RA.GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Outside Main Tank", mt, "tank:RS:mt" },
            { "Outside Adds Tank", ma, "tank:RS:ma" },
            { "Inside Main Tank", third, "tank:RS:third" },
        })
    elseif currentTab == "ICC" then
        local mt, ma = RA.GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Main Tank", mt, "tank:ICC:mt" },
            { "Off Tank", ma, "tank:ICC:ma" },
        })
    end

    local lastTitle = nil
    local anyVisible = false
    local comboHeaderDone = {}
    local expanded = RA.ExpandDefinitions(roster)
    for _, def in ipairs(expanded) do
        if def.tab == currentTab then
            -- Only show options that someone in the group can actually provide.
            local eligibleRoster, hymnRoster, mttRoster
            local visible = false
            if not def.empty then
                if def.combo then
                    hymnRoster = RA.FilterRosterByClasses(roster, { PRIEST = true })
                    mttRoster = RA.FilterRosterByClasses(roster, { SHAMAN = true })
                    visible = (#hymnRoster > 0) or (#mttRoster > 0)
                else
                    eligibleRoster = RA.FilterRosterByClasses(roster, def.classes)
                    visible = #eligibleRoster > 0
                end
            end
            if visible then
                anyVisible = true
                table.insert(reportKeys, def.key)
                if def.title ~= lastTitle then
                    if lastTitle then y = y - 6 end
                    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                    section:SetPoint("TOPLEFT", 12, y)
                    section:SetText(def.title)
                    table.insert(rows, section)
                    y = y - 22
                    lastTitle = def.title
                end
                local needHeader = def.combo and not comboHeaderDone[def.title]
                if needHeader then
                    comboHeaderDone[def.title] = true
                    y = y - 12 -- room for the column labels above the first row
                end
                local rowFrame = CreateFrame("Frame", nil, scrollChild)
                rowFrame:SetPoint("TOPLEFT", 8, y)
                rowFrame:SetWidth(620)
                rowFrame:SetHeight(26)
                local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                label:SetPoint("LEFT", 26, 0)
                label:SetWidth(175)
                label:SetJustifyH("LEFT")
                label:SetText(def.label)
                local reportCB = MakeReportCheck(rowFrame, def.key, readOnly, 22)
                reportCB:SetPoint("LEFT", 0, 0)
                local data = RA.GetData(def.key)

                if def.combo then
                    local columns = {}
                    if #hymnRoster > 0 then
                        table.insert(columns, { title = "Hymn of Hope", field = "hymn", roster = hymnRoster })
                    end
                    if #mttRoster > 0 then
                        table.insert(columns, { title = "Mana Tide", field = "mtt", roster = mttRoster })
                    end
                    local prevDD = nil
                    for _, col in ipairs(columns) do
                        local field = col.field
                        local dd = RA.MakeDropdown(rowFrame, 118, function(value)
                            data[field] = value
                            RA.Log("DEBUG", "%s.%s = %s", def.key, field, value)
                            Sync.SchedulePush()
                        end)
                        if prevDD then
                            dd:SetPoint("LEFT", prevDD, "RIGHT", -14, 0)
                        else
                            dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
                        end
                        dd:Refresh(data[field], col.roster, true, readOnly)
                        if needHeader then
                            -- One label per column, shown once above the first row.
                            local colLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                            colLabel:SetPoint("BOTTOMLEFT", dd, "TOPLEFT", 20, -2)
                            colLabel:SetText(col.title)
                        end
                        prevDD = dd
                    end
                elseif def.multi then
                    local slots = def.slots or { "raider1", "raider2" }
                    local prevDD = nil
                    for idx, slotKey in ipairs(slots) do
                        local dd = RA.MakeDropdown(rowFrame, 118, function(value)
                            data[slotKey] = value
                            RA.Log("DEBUG", "%s.%s = %s", def.key, slotKey, value)
                            Sync.SchedulePush()
                        end)
                        if idx == 1 then
                            dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
                        else
                            dd:SetPoint("LEFT", prevDD, "RIGHT", -14, 0)
                        end
                        dd:Refresh(data[slotKey], eligibleRoster, true, readOnly)
                        prevDD = dd
                    end
                else
                    local playerDD = RA.MakeDropdown(rowFrame, 125, function(value)
                        data.player = value
                        RA.Log("DEBUG", "%s.player = %s", def.key, value)
                        Sync.SchedulePush()
                    end)
                    playerDD:SetPoint("LEFT", label, "RIGHT", -4, -2)
                    playerDD:Refresh(data.player, eligibleRoster, true, readOnly)
                    if def.target then
                        local targetLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        targetLabel:SetPoint("LEFT", playerDD, "RIGHT", -4, 2)
                        targetLabel:SetText("Target")
                        local eligibleTargets = RA.FilterRosterByClasses(roster, def.targetClasses)
                        local targetDD = RA.MakeDropdown(rowFrame, 125, function(value)
                            data.target = value
                            RA.Log("DEBUG", "%s.target = %s", def.key, value)
                            Sync.SchedulePush()
                        end)
                        targetDD:SetPoint("LEFT", targetLabel, "RIGHT", -10, -2)
                        targetDD:Refresh(data.target, eligibleTargets, true, readOnly)
                        rowFrame.targetDD = targetDD
                    end
                end

                table.insert(rows, rowFrame)
                y = y - 25
            end
        end
    end
    if not anyVisible then
        local note = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        note:SetPoint("TOPLEFT", 14, y)
        note:SetText("No eligible raiders in the raid for this tab.")
        table.insert(rows, note)
        y = y - 18
    end
    RefreshSelectAll()
    scrollChild:SetHeight(math.max(1, -y + 10))
end

local tabLabels = { ROSTER = "Roster", GEN = "General", ICC = "ICC", RS = "RS", PUG = "Pug Tools" }

local function SetTab(tab)
    UI.currentTab = tab
    RaidAssignmentsDB.activeTab = tab
    RA.Log("DEBUG", "switched to tab %s", tab)
    for name, button in pairs(tabs) do
        if name == tab then
            button:LockHighlight()
        else
            button:UnlockHighlight()
        end
    end
    UI.BuildRows()
end

do
    local tabNames = { "ROSTER", "GEN", "ICC", "RS", "PUG" }
    for i, name in ipairs(tabNames) do
        -- CharacterFrameTabButtonTemplate in WoW 3.3.5a expects a globally
        -- named button; its OnShow handler derives the tabName from GetName().
        local b = CreateFrame("Button", "RaidAssignmentsTab" .. name, frame, "CharacterFrameTabButtonTemplate")
        b:SetID(i)
        b:SetText(tabLabels[name] or name)
        b:SetHeight(24)
        if i == 1 then
            b:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -64)
        else
            -- Chain to the previous tab; -16 overlaps the template's transparent
            -- edge padding so the tabs sit flush against each other.
            b:SetPoint("LEFT", tabs[tabNames[i-1]], "RIGHT", -16, 0)
        end
        b:SetScript("OnClick", function() SetTab(name) end)
        tabs[name] = b
    end
end

-- Bottom action bar & StaticPopups
local UpdateChannelButton
do
    local announce = RA.MakeButton(frame, "Announce assignments", 150, 26, RA.SendAnnouncements)
    UI.announceButton = announce
    announce:SetPoint("BOTTOMLEFT", 18, 18)
    RA.RegisterCooldownButton(announce, "Announce assignments")
    announce:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Announce assignments", 1, 1, 1)
        if UI.currentTab == "ROSTER" then
            GameTooltip:AddLine("Not available on the Roster tab.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode. Only the raid leader or an assistant can edit or announce assignments in a raid.", 1, 0.35, 0.35, true)
        else
            local okPreview, preview = pcall(RA.MakeAnnouncement)
            if not okPreview then
                RA.Log("ERROR", "announce tooltip preview failed: %s", tostring(preview))
                preview = {}
            end
            -- Match what will really be sent: in /raid mode the header goes out as
            -- a raid warning with different text.
            if not RaidAssignmentsDB.testMode and preview[1] == "[RaidAssignments]" and RA.ResolveChannel() == "RAID" then
                preview[1] = RA.RAID_WARNING_HEADER
            end
            local count = #preview
            GameTooltip:AddLine("Posts this tab's assignments to chat (" .. count .. " line" .. (count == 1 and "" or "s") .. ").", nil, nil, nil, true)
            if count > 0 then
                -- Preview exactly what will be sent, one chat line per tooltip line.
                local PREVIEW_MAX = 15
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Preview:", 1, 0.82, 0)
                for i = 1, math.min(count, PREVIEW_MAX) do
                    -- Double any pipes so the tooltip doesn't read them as escape codes.
                    GameTooltip:AddLine((preview[i]:gsub("|", "||")), 0.9, 0.9, 0.9, true)
                end
                if count > PREVIEW_MAX then
                    GameTooltip:AddLine("... and " .. (count - PREVIEW_MAX) .. " more", 0.6, 0.6, 0.6)
                end
            else
                GameTooltip:AddLine("Nothing is assigned and selected on this tab.", 0.7, 0.7, 0.7, true)
            end
            if count > RA.LINE_WARNING_THRESHOLD then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("WARNING: this will send " .. count .. " lines to chat (more than " .. RA.LINE_WARNING_THRESHOLD .. "). Sending many lines at once can trigger chat spam protection or get you silenced.", 1, 0.2, 0.2, true)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Buttons that send to chat have a " .. RA.SEND_COOLDOWN .. " second cooldown (max " .. RA.MAX_SENDS_PER_WINDOW .. " sends per " .. RA.SEND_WINDOW_SECONDS .. "s).", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    announce:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local function ClearCurrentTab()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
            return
        end
        local currentTab = UI.currentTab
        RA.Log("INFO", "clear tab %s", currentTab)
        if currentTab == "PUG" then
            RaidAssignmentsDB.lootRules = ""
            if MS.Clear then MS.Clear() end
        elseif currentTab == "ROSTER" then
            RA.ResetTankStore()
            Sync.SchedulePush()
            UI.BuildRows()
            return
        end
        for _, def in ipairs(RA.ExpandDefinitions(RA.GetRoster(), true)) do
            if def.tab == currentTab then
                RA.GetAssignmentStore()[def.key] = {}
            end
        end
        Sync.SchedulePush()
        UI.BuildRows()
    end

    StaticPopupDialogs["RAIDASSIGNMENTS_CLEAR_TAB"] = {
        text = "Clear all assignments on the |cffffd100%s|r tab?\n\nThis cannot be undone.",
        button1 = "Clear tab",
        button2 = CANCEL,
        OnAccept = function() ClearCurrentTab() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    local channelButton = RA.MakeButton(frame, "Send to: /raid", 120, 26, function() end)
    channelButton:SetPoint("LEFT", announce, "RIGHT", 8, 0)

    UpdateChannelButton = function()
        channelButton:SetText(RaidAssignmentsDB.channel == "RW" and "Send to: /rw" or "Send to: /raid")
    end

    local function SetChannel(value)
        RaidAssignmentsDB.channel = (value == "RW") and "RW" or "RAID"
        UpdateChannelButton()
        RA.Log("INFO", "announce channel set to %s", RaidAssignmentsDB.channel)
    end
    UI.SetChannel = SetChannel

    channelButton:SetScript("OnClick", function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can change announcement settings in a raid.")
            return
        end
        SetChannel(RaidAssignmentsDB.channel == "RW" and "RAID" or "RW")
    end)
    channelButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Announcement channel", 1, 1, 1)
        GameTooltip:AddLine("Click to switch between /raid and /rw (raid warning). Posting to the raid requires raid leader or assistant; otherwise the addon operates in read-only mode. Parties always use /party.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    channelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local clear = RA.MakeButton(frame, "Clear this tab", 100, 26, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
            return
        end
        StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_TAB", tabLabels[UI.currentTab] or tostring(UI.currentTab))
    end)
    clear:SetPoint("LEFT", channelButton, "RIGHT", 8, 0)
    clear:SetScript("OnEnter", function(self)
        if RA.IsReadOnlyMode() then
            RA.ShowAddonTooltip(self, "ANCHOR_TOP")
            GameTooltip:SetText("Clear this tab", 1, 1, 1)
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
            return
        end
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clear this tab", 1, 1, 1)
        GameTooltip:AddLine("Tanks assigned automatically with /mt and /ma.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local function ClearAllTabs()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
            return
        end
        RA.Log("INFO", "clear all tabs")
        if RaidAssignmentsDB.testMode then
            RaidAssignmentsDB.testAssignments = {}
        else
            RaidAssignmentsDB.assignments = {}
        end
        RA.ResetTankStore()
        RaidAssignmentsDB.lootRules = ""
        if MS.Clear then MS.Clear() end
        Sync.SchedulePush()
        UI.BuildRows()
        RA.Notice("All tabs cleared.")
    end

    StaticPopupDialogs["RAIDASSIGNMENTS_CLEAR_ALL"] = {
        text = "|cffff2020WARNING:|r This will clear ALL assignments on ALL tabs (Roster, General, ICC, RS, Pug Tools) including the loot rules and paladin buffs.\n\nThis cannot be undone. Are you sure?",
        button1 = "Clear everything",
        button2 = CANCEL,
        OnAccept = function() ClearAllTabs() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    local clearAll = RA.MakeButton(frame, "Clear all tabs", 100, 26, function()
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
            return
        end
        StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_ALL")
    end)
    clearAll:SetPoint("LEFT", clear, "RIGHT", 8, 0)
    clearAll:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clear all tabs", 1, 1, 1)
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        else
            GameTooltip:AddLine("Tanks assigned automatically with /mt and /ma.", nil, nil, nil, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    clearAll:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local optionsButton = RA.MakeButton(frame, "Options", 80, 26, function() UI.ShowOptionsWindow() end)
    optionsButton:SetPoint("BOTTOMRIGHT", -18, 18)
    optionsButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Options", 1, 1, 1)
        GameTooltip:AddLine("Open addon options (Addon Peers, Test mode, Debug logging, and Debug Log).", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    optionsButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    UpdateControlPermissions = function()
        local readOnly = RA.IsReadOnlyMode()
        local rosterTab = (UI.currentTab == "ROSTER")
        if rosterTab then announce:Disable() end
        if readOnly then
            announce:Disable()
            clear:Disable()
            clearAll:Disable()
            channelButton:Disable()
            if pugPanel and pugPanel.postButton then pugPanel.postButton:Disable() end
            if pugPanel and pugPanel.buffPostButton then pugPanel.buffPostButton:Disable() end
            if pugPanel and pugPanel.msButton then pugPanel.msButton:Disable() end
            if pugPanel and pugPanel.msPostButton then pugPanel.msPostButton:Disable() end
            if pugPanel and pugPanel.msCancelButton then pugPanel.msCancelButton:Disable() end
        else
            if RA.SendCooldownRemaining() <= 0 then
                if not rosterTab then announce:Enable() end
                if pugPanel and pugPanel.postButton then pugPanel.postButton:Enable() end
                if pugPanel and pugPanel.buffPostButton then pugPanel.buffPostButton:Enable() end
                if pugPanel and pugPanel.msButton then pugPanel.msButton:Enable() end
                if pugPanel and pugPanel.msPostButton then pugPanel.msPostButton:Enable() end
            end
            if pugPanel and pugPanel.msCancelButton then
                if MS.IsActive and MS.IsActive() then
                    pugPanel.msCancelButton:Enable()
                else
                    pugPanel.msCancelButton:Disable()
                end
            end
            clear:Enable()
            clearAll:Enable()
            channelButton:Enable()
        end
    end
end

local function Toggle()
    if frame:IsShown() then
        frame:Hide()
    else
        RA.ApplySolidBlackWindow(frame, "DIALOG")
        Peers.BroadcastPing("HELLO")
        if RA.IsReadOnlyMode() and Sync.GetAddonMessageChannel() then
            pcall(SendAddonMessage, Sync.PREFIX, "REQ_SYNC", Sync.GetAddonMessageChannel())
        end
        UI.BuildRows()
        frame:Show()
    end
end

-- SavedVariables are normally initialized by ADDON_LOADED; this fallback
-- also protects early slash-command use on clients with unusual load order.
RaidAssignmentsDB = RA.CopyDefaults(RA.defaults, RaidAssignmentsDB)
UI.currentTab = RaidAssignmentsDB.activeTab or UI.currentTab
if UI.currentTab == "LK" then UI.currentTab = "ICC" end

-- Use the long, addon-specific command as the primary entry point. /ras is
-- retained as a convenience alias, but may be claimed by another addon.
SLASH_RAIDASSIGNMENTS1 = "/raidassignments"
SLASH_RAIDASSIGNMENTS2 = "/raidassign"
SLASH_RAIDASSIGNMENTS3 = "/ras"
SlashCmdList["RAIDASSIGNMENTS"] = function(msg)
    if not RaidAssignmentsDB then
        RaidAssignmentsDB = RA.CopyDefaults(RA.defaults, {})
    end
    msg = string.lower(RA.Trim(msg))
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    if cmd == "test" then
        UI.ToggleTestMode()
    elseif cmd == "options" then
        UI.ShowOptionsWindow()
    elseif cmd == "debug" then
        if arg == "echo" then
            RaidAssignmentsDB.debugEcho = not RaidAssignmentsDB.debugEcho
            RA.Notice("Debug echo to chat " .. (RaidAssignmentsDB.debugEcho and "ON." or "OFF."))
        elseif arg == "on" then
            UI.SetDebug(true)
        elseif arg == "off" then
            UI.SetDebug(false)
        else
            UI.SetDebug(not RaidAssignmentsDB.debug)
        end
    elseif cmd == "log" then
        if arg == "clear" then
            RaidAssignmentsDB.debugLog = {}
            UI.RefreshLogWindow()
            RA.Notice("Debug log cleared.")
        else
            UI.ShowLogWindow()
        end
    elseif cmd == "channel" then
        if RA.IsReadOnlyMode() then
            RA.Notice("Read-only mode: only raid leader or assistant can change channel settings in a raid.")
            return
        end
        if arg == "raid" then
            UI.SetChannel("RAID")
        elseif arg == "rw" then
            UI.SetChannel("RW")
        end
        RA.Notice("Announcements go to " .. (RaidAssignmentsDB.channel == "RW" and "/rw (raid warning)" or "/raid") .. " (raid leader/assistant only; otherwise read-only).")
    elseif cmd == "ms" then
        MS.OpenWindow()
    elseif cmd == "peers" then
        if arg == "list" then
            Peers.PruneByCurrentGroup(true)
            local list = {}
            for name, info in pairs(Peers.users) do
                table.insert(list, name .. " (v" .. tostring(info.version) .. ")")
            end
            table.sort(list)
            if #list > 0 then
                RA.Notice("Detected peers (" .. #list .. "): " .. table.concat(list, ", "))
            else
                RA.Notice("No other RaidAssignments users detected in your current group.")
            end
        else
            UI.ShowPeersWindow()
        end
    elseif cmd == "sync" then
        if RA.IsReadOnlyMode() then
            local ch = Sync.GetAddonMessageChannel()
            if ch then
                pcall(SendAddonMessage, Sync.PREFIX, "REQ_SYNC", ch)
                RA.Notice("Requested assignment sync from raid leader/assistants.")
            else
                RA.Notice("You are not in a group.")
            end
        else
            Sync.SchedulePush()
            RA.Notice("Pushing assignments to raid peers...")
        end
    elseif cmd == "help" then
        RA.Notice("/ras - open window; /ras options; /ras peers [list]; /ras test; /ras sync; /ras ms; /ras debug [on|off|echo]; /ras log [clear]; /ras channel [raid|rw]")
    else
        Toggle()
        RA.Notice(frame:IsShown() and "window opened." or "window closed.")
    end
end

local rosterSettleFrame = CreateFrame("Frame")
rosterSettleFrame:Hide()
local rosterSettleDelay = 0

local function SyncGroupStateNow(announceJoin)
    local size = (GetNumRaidMembers() > 0) and GetNumRaidMembers() or GetNumPartyMembers()
    Peers.PruneByCurrentGroup(true)
    if announceJoin and size > 0 then
        Peers.BroadcastPing("HELLO")
        if RA.IsReadOnlyMode() and Sync.GetAddonMessageChannel() then
            pcall(SendAddonMessage, Sync.PREFIX, "REQ_SYNC", Sync.GetAddonMessageChannel())
        end
    end
    UI.UpdateTitleIndicator()
    UI.UpdateHeaderStatus()
    if MS.Refresh then MS.Refresh() end
    if frame:IsShown() then
        RA.ApplySolidBlackWindow(frame, "DIALOG")
        UI.BuildRows()
    end
    if UI.RefreshPeersWindow then UI.RefreshPeersWindow() end
end

rosterSettleFrame:SetScript("OnUpdate", function(self, elapsed)
    rosterSettleDelay = rosterSettleDelay - elapsed
    if rosterSettleDelay <= 0 then
        self:Hide()
        SyncGroupStateNow(false)
    end
end)

local lastGroupSize
local lastInGroup
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:RegisterEvent("PARTY_MEMBERS_CHANGED")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_RAID")
events:RegisterEvent("CHAT_MSG_RAID_LEADER")
events:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        RaidAssignmentsDB = RA.CopyDefaults(RA.defaults, RaidAssignmentsDB)
        UI.currentTab = RaidAssignmentsDB.activeTab or "ICC"
        if UI.currentTab == "LK" then UI.currentTab = "ICC" end
        -- Test mode never persists: always start a session with it off and
        -- drop any leftover fake data.
        RaidAssignmentsDB.testMode = false
        RaidAssignmentsDB.testAssignments = nil
        RaidAssignmentsDB.testRosterTanks = nil
        if RaidAssignmentsDB.channel ~= "RW" then RaidAssignmentsDB.channel = "RAID" end
        RA.ApplySolidBlackWindow(frame, "DIALOG")
        UI.UpdateTestButton()
        UI.UpdateDebugButton()
        if UpdateChannelButton then UpdateChannelButton() end
        UI.UpdateTitleIndicator()
        UI.UpdateHeaderStatus()
        RA.Log("INFO", "loaded v%s, channel=%s", tostring(GetAddOnMetadata(ADDON, "Version")), RaidAssignmentsDB.channel)
    elseif event == "CHAT_MSG_ADDON" then
        Sync.HandleAddonMessage(arg1, arg2, arg3, arg4)
    elseif event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER" then
        -- arg1 = message, arg2 = sender
        if not RaidAssignmentsDB.testMode then MS.HandleChat(arg1, arg2) end
    else
        local size = (GetNumRaidMembers() > 0) and GetNumRaidMembers() or GetNumPartyMembers()
        -- MS changes are dropped when this player joins or leaves a group.
        local inGroup = size > 0
        if lastInGroup ~= nil and inGroup ~= lastInGroup then
            MS.ResetSession(true)
        end
        lastInGroup = inGroup
        local joinedOrChanged = (size ~= lastGroupSize)
        if joinedOrChanged then
            lastGroupSize = size
            RA.Log("DEBUG", "group changed (%s): size=%d", event, size)
        end
        SyncGroupStateNow(joinedOrChanged and size > 0)
        rosterSettleDelay = 0.25
        rosterSettleFrame:Show()
    end
end)
