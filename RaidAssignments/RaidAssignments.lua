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
frame:SetWidth(660)
frame:SetHeight(464)
frame:SetPoint("CENTER")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    RA.SaveWindowPos(self, "main")
end)
frame:Hide()

-- The main window's border matches the selected logo colour (resolved in
-- the widget's style). Hover.lua loads after this file, so the colour is
-- only available from ADDON_LOADED on; until then the border is the usual
-- gold and the first re-apply (ADDON_LOADED / opening) recolours it. It
-- uses FULLSCREEN_DIALOG like every other addon window so the windows
-- stack cleanly over each other (see ApplySolidBlackWindow).
local function ApplyMainBorder()
    local r, g, b
    if UI.SelectedLogoColor then
        local widgetDB = RaidAssignmentsDB and RaidAssignmentsDB.widget
        r, g, b = UI.SelectedLogoColor(widgetDB and widgetDB.style)
    end
    RA.ApplySolidBlackWindow(frame, "FULLSCREEN_DIALOG", r, g, b)
end
UI.ApplyMainWindowBorder = ApplyMainBorder

ApplyMainBorder()
frame:HookScript("OnShow", function(self) ApplyMainBorder() end)

local addonVersion = GetAddOnMetadata(ADDON, "Version")
local baseTitleText = "RaidAssignments" .. (addonVersion and (" v" .. addonVersion) or "")

local titleBar = CreateFrame("Frame", nil, frame)
titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -12)
titleBar:SetHeight(20)
titleBar:SetWidth(340)

local titlePrefix = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
titlePrefix:SetPoint("LEFT", titleBar, "LEFT", 0, 0)
titlePrefix:SetText(baseTitleText .. " ")

-- Raid size + difficulty (e.g. [25H]) sits between the version and the mode tag.
local diffText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
diffText:SetPoint("LEFT", titlePrefix, "RIGHT", 0, 0)
diffText:SetText("")

-- difficulty index -> label, size, difficulty name
local DIFFICULTIES = {
    [1] = { "10N", 10, "Normal" }, [2] = { "25N", 25, "Normal" },
    [3] = { "10H", 10, "Heroic" }, [4] = { "25H", 25, "Heroic" },
}

-- Size/difficulty of the raid: the instance's own setting while inside a raid
-- instance, otherwise the group's raid difficulty setting. Returns the short
-- label (e.g. "25H"), the size and the difficulty name; nil outside a raid.
-- Old raids that are not 10/25 players (20, 40) report just their size.
local function GetRaidSizeDifficulty()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return "25H", 25, "Heroic" end -- test data
    if (GetNumRaidMembers() or 0) <= 0 then return nil end
    local diff
    local inInstance, instanceType = IsInInstance()
    if inInstance and instanceType == "raid" then
        local _, _, d, _, maxPlayers, playerDifficulty, isDynamic = GetInstanceInfo()
        if maxPlayers and maxPlayers > 0 and maxPlayers ~= 10 and maxPlayers ~= 25 then
            return tostring(maxPlayers), maxPlayers, nil
        end
        diff = d
        -- ICC and RS use dynamic difficulty: the heroic toggle inside the instance
        -- is reported in playerDifficulty (1 = heroic) while difficultyIndex keeps
        -- the base 10/25 Normal value. Same check as the minimap difficulty flag.
        if isDynamic and playerDifficulty == 1 and diff and diff <= 2 then
            diff = diff + 2
        end
    end
    if not diff and GetRaidDifficulty then diff = GetRaidDifficulty() end
    local info = DIFFICULTIES[diff]
    if not info then return nil end
    return info[1], info[2], info[3]
end

-- Hover area over the size/difficulty tag: shows who leads the raid and the loot setup.
local diffHitbox = CreateFrame("Frame", nil, titleBar)
diffHitbox:SetPoint("LEFT", diffText, "LEFT", 0, 0)
diffHitbox:SetHeight(20)
diffHitbox:SetWidth(1)
diffHitbox:EnableMouse(true)
diffHitbox:Hide()

diffHitbox:SetScript("OnEnter", function(self)
    local _, size, diffName = GetRaidSizeDifficulty()
    if not size then return end
    local testMode = RaidAssignmentsDB.testMode
    local leader, assists = nil, {}
    local method, masterLooter
    if testMode then
        -- Test data from the mock roster: first Paladin leads, a Priest and a Druid assist,
        -- the first Warrior is master looter.
        local function firstOf(class)
            for _, member in ipairs(RA.GetRoster()) do
                if member.class == class then return member end
            end
        end
        local l, a1, a2, ml = firstOf("PALADIN"), firstOf("PRIEST"), firstOf("DRUID"), firstOf("WARRIOR")
        if l then leader = RA.ColoredNameText(l.name, l.class) end
        if a1 then assists[#assists + 1] = RA.ColoredNameText(a1.name, a1.class) end
        if a2 then assists[#assists + 1] = RA.ColoredNameText(a2.name, a2.class) end
        method, masterLooter = "master", ml and ml.name or nil
    else
        for i = 1, (GetNumRaidMembers() or 0) do
            local name, rank, _, _, _, fileName = GetRaidRosterInfo(i)
            if name then
                local colored = RA.ColoredNameText(name, fileName)
                if rank == 2 then leader = colored elseif rank == 1 then assists[#assists + 1] = colored end
            end
        end
        method, masterLooter = RA.Loot.GetMethod()
    end
    local methodNames = {
        group = "Group Loot", master = "Master Looter", freeforall = "Free for All",
        roundrobin = "Round Robin", needbeforegreed = "Need Before Greed",
    }
    local lootLine = methodNames[method or ""] or tostring(method or "unknown")
    if method == "master" and masterLooter then
        local ml = masterLooter
        for _, member in ipairs(RA.GetRoster()) do
            if member.name == masterLooter then ml = RA.ColoredNameText(member.name, member.class) break end
        end
        lootLine = lootLine .. " (" .. ml .. ")"
    end

    RA.BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    -- First line: the raid instance the player is in (ICC / Ruby Sanctum), else "not detected".
    local instKey = RA.CurrentRaidInstance()
    GameTooltip:SetText("Instance: " .. (instKey and RA.INSTANCE_FULLNAMES[instKey] or "|cff888888not detected|r"), 1, 1, 1)
    GameTooltip:AddLine("Size: " .. size .. " man" .. (diffName and (" (" .. diffName .. ")") or ""), 1, 0.82, 0, true)
    if testMode then GameTooltip:AddLine("Test mode: example data, not a real raid", 1, 0.8, 0, true) end
    GameTooltip:AddLine("Raid Leader: " .. (leader or "unknown"), 1, 0.82, 0, true)
    -- Show at most 4 assistants, then "+N more".
    local MAX_ASSISTS = 4
    local assistLine = "none"
    if #assists > 0 then
        local shown = {}
        for i = 1, math.min(#assists, MAX_ASSISTS) do shown[i] = assists[i] end
        assistLine = table.concat(shown, ", ")
        if #assists > MAX_ASSISTS then
            assistLine = assistLine .. " +" .. (#assists - MAX_ASSISTS) .. " more"
        end
    end
    GameTooltip:AddLine("Raid Assist: " .. assistLine, 1, 0.82, 0, true)
    GameTooltip:AddLine("Loot Mode: " .. lootLine, 1, 0.82, 0, true)
    local rules = RA.Trim(RaidAssignmentsDB.lootRules or "")
    if rules == "" then
        rules = "|cff888888none|r"
    else
        rules = rules:gsub("[\r\n]+", " "):gsub("|", "||")
        if #rules > 150 then rules = rules:sub(1, 147) .. "..." end
    end
    GameTooltip:AddLine("Loot Rules: " .. rules, 1, 0.82, 0, true)
    GameTooltip:AddLine("|cff666666----------------|r") -- small delimiter before the auto swap section

    -- Auto swap status: the swaps only run for the raid leader, so everyone else sees DISABLED.
    local c = RaidAssignmentsDB.lootChanger or {}
    local function state(on)
        if not testMode and not RA.PlayerIsRaidLeader() then return "|cff888888DISABLED|r" end
        return on and "|cff33ff99ON|r" or "|cffff5555OFF|r"
    end
    GameTooltip:AddLine("Auto Master Loot: " .. state(c.masterEnabled), 1, 0.82, 0, true)
    GameTooltip:AddLine("Auto Group Loot: " .. state(c.groupEnabled), 1, 0.82, 0, true)
    -- Auto loot is this computer's own setting (it acts when you are the master
    -- looter), so it shows ON/OFF for everyone.
    GameTooltip:AddLine("Auto Loot Boss: " .. (c.autoLoot and "|cff33ff99ON|r" or "|cffff5555OFF|r"), 1, 0.82, 0, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
diffHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

local modeHitbox = CreateFrame("Frame", nil, titleBar)
modeHitbox:SetPoint("LEFT", diffText, "RIGHT", 0, 0)
modeHitbox:SetHeight(20)
modeHitbox:SetWidth(140)
modeHitbox:EnableMouse(true)

local modeText = modeHitbox:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
modeText:SetPoint("LEFT", modeHitbox, "LEFT", 0, 0)

local function GetCurrentModeDetails()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return "TEST MODE",
            " |cffffcc00[TEST MODE]|r",
            "Test mode is enabled in Options (or via /ras test). A 25-player mock roster is loaded and announcements print to your local chat frame only."
    elseif GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        local mode = RA.GetModeKey()
        if mode == "LEADER" then
            return "LEADER",
                " |cff33ff99[LEADER]|r",
                "Raid leader: full access. Edit and post assignments, loot rules and MS changes (also after the list is finalized), and change the loot method and thresholds (Loot Changer)."
        elseif mode == "ASSIST" then
            return "ASSIST",
                " |cff66ccff[ASSIST]|r",
                "Raid assistant: edit and post assignments and loot rules, and edit MS changes until the list is finalized. Cannot change the loot method/thresholds (Loot Changer is locked) or edit a finalized MS list."
        else
            return "READ-ONLY",
                " |cffff5555[READ-ONLY]|r",
                "Regular raid member: view-only. The info screen updates automatically from the leader and assistants."
        end
    else
        return "NO RAID",
            " |cffaaaaaa[NO RAID]|r",
            "Not in a raid. Join or convert to a raid to enable the addon, or turn on Test mode in Options."
    end
end

modeHitbox:SetScript("OnEnter", function(self)
    local modeName, _, reason = GetCurrentModeDetails()
    RA.BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Current Mode: " .. modeName, 1, 1, 1)
    GameTooltip:AddLine(reason, 1, 0.82, 0, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Available Modes:", 1, 1, 1)
    GameTooltip:AddLine("|cffaaaaaa[NO RAID]|r - Not in a raid; main window disabled. Test mode is available in Options.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cff33ff99[LEADER]|r - Raid leader: full access, incl. loot method/thresholds and finalized MS edits.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cff66ccff[ASSIST]|r - Raid assistant: edit/post assignments and loot rules, edit MS until finalized. No loot method/thresholds, no finalized MS edits.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffff5555[READ-ONLY]|r - Regular raid member; view-only with automatic sync from the leader and assistants.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffffcc00[TEST MODE]|r - Simulated 25-player roster with local-only chat output.", 0.85, 0.85, 0.85, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
modeHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Shown instead of a working window whenever the addon is inactive (not in a raid).
local inactiveBanner = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
inactiveBanner:SetPoint("CENTER", frame, "CENTER", 0, 0)
inactiveBanner:SetWidth(460)
inactiveBanner:SetJustifyH("CENTER")
inactiveBanner:SetText("|cffff9933Join a raid to use RaidAssignments. Enable Test Mode from Options to see the available assignments.|r")
inactiveBanner:Hide()

function UI.UpdateTitleIndicator()
    local _, coloredTag = GetCurrentModeDetails()
    if RA.IsActive() then inactiveBanner:Hide() else inactiveBanner:Show() end
    titlePrefix:SetText(baseTitleText)
    local diffLabel = GetRaidSizeDifficulty()
    local diffString = ""
    if diffLabel then
        -- Size stays gold; the difficulty letter is green for Normal, red for Heroic.
        local size, letter = diffLabel:match("^(%d+)([NH])$")
        if size then
            local color = (letter == "H") and "|cffff3333" or "|cff33ff33"
            -- Inside ICC / Ruby Sanctum the instance goes in front: [ICC25H], [RS10N].
            local inst = RA.CurrentRaidInstance() or ""
            diffString = " |cffffd100[" .. inst .. size .. "|r" .. color .. letter .. "|r|cffffd100]|r"
        else
            diffString = " |cffffd100[" .. diffLabel .. "]|r"
        end
    end
    diffText:SetText(diffString)
    if diffLabel then
        diffHitbox:SetWidth(math.max(20, (diffText:GetStringWidth() or 40)))
        diffHitbox:Show()
    else
        diffHitbox:SetWidth(1)
        diffHitbox:Hide()
    end
    modeText:SetText(coloredTag)

    local prefixW = titlePrefix:GetStringWidth() or 160
    local diffW = diffLabel and (diffText:GetStringWidth() or 40) or 0
    local modeW = modeText:GetStringWidth() or 110
    modeHitbox:SetWidth(math.max(20, modeW + 4))
    titleBar:SetWidth(prefixW + diffW + modeW + 4)
end

-- "Made for" footer, bottom right next to the button row
do
    local footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -14, 13)
    footer:SetWidth(160)
    footer:SetJustifyH("CENTER")
    footer:SetText("Made for <SoulShatter>\nWarmane: Icecrown")

    local footerHit = CreateFrame("Frame", nil, frame)
    footerHit:SetPoint("TOPLEFT", footer, "TOPLEFT", 0, 0)
    footerHit:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", 0, 0)
    footerHit:EnableMouse(true)
    footerHit:SetScript("OnEnter", function(self)
        RA.BeginAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Made for <SoulShatter> on Warmane: Icecrown.", 1, 1, 1)
        GameTooltip:AddLine("Quick thanks to Greg, Icecreamz, Swing, HolyP, Remp, Dirty, Gopher and Zan for working through bugs.", 1, 0.82, 0, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    footerHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
end

local rosterText = RA.MakeLabel(frame, "Roster: ...", 18, -12)
rosterText:ClearAllPoints()
-- Second header line: directly under the title, left aligned with it.
rosterText:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT", 0, -3)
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
        local _, myTag = GetCurrentModeDetails()
        GameTooltip:AddDoubleLine(me .. " (you)", "v" .. myVer .. (myTag or ""), r, g, b, 0.85, 0.85, 0.85)
    end

    local others = {}
    for name, info in pairs(Peers.users) do
        table.insert(others, {
            name = name,
            version = tostring(info.version or "?"),
            class = info.class or Peers.DetectPlayerClassInGroup(name),
            mode = Peers.GetGroupMode(name),
        })
    end
    table.sort(others, function(a, b) return a.name < b.name end)

    if #others == 0 then
        GameTooltip:AddLine("No other group members detected yet.", 0.75, 0.75, 0.75, true)
    else
        for _, p in ipairs(others) do
            local r, g, b = RA.ClassColor(p.class)
            local tag = p.mode and Peers.MODE_TAGS[p.mode] or ""
            GameTooltip:AddDoubleLine(p.name, "v" .. p.version .. (tag ~= "" and (" " .. tag) or ""), r, g, b, 1, 0.82, 0)
        end
    end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
peersHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

function UI.UpdateHeaderStatus()
    local total, inGroup = Peers.CountGroupUsers()
    if not RA.IsActive() then inGroup = false end
    if inGroup then
        if total > 0 then
            peersText:SetText("|cff33ff99Peers: " .. total .. "|r")
        else
            peersText:SetText("Peers: " .. total)
        end
        peersHitbox:SetWidth(math.max(40, (peersText:GetStringWidth() or 120) + 6))
        peersHitbox:Show()
    else
        peersText:SetText("")
        peersHitbox:SetWidth(1)
        peersHitbox:Hide()
    end
end

local refresh = RA.MakeButton(frame, "Refresh", 64, 20, function()
    -- HELLO carries our revision, so peers holding newer data answer; if we hold
    -- newer data ourselves, send it (without bumping the revision).
    Peers.BroadcastPing("HELLO")
    if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
        Sync.ScheduleResponse()
    end
    UI.BuildRows()
end)
refresh:SetPoint("TOPRIGHT", -40, -10)
refresh:SetScript("OnEnter", function(self)
    RA.ShowAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Refresh roster", 1, 1, 1)
    GameTooltip:AddLine("Asks peers with newer data to send it (and sends yours if it is newer).", nil, nil, nil, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
refresh:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Leader / assistant modes: Preview opens the summary read-only raid members see.
local previewButton = RA.MakeButton(frame, "Preview", 56, 20, function()
    if UI.TogglePreview then UI.TogglePreview() end
end)
previewButton:SetPoint("RIGHT", refresh, "LEFT", -4, 0)
UI.previewButton = previewButton
previewButton:SetScript("OnEnter", function(self)
    RA.ShowAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Preview", 1, 1, 1)
    GameTooltip:AddLine("Opens a small window with the raid summary exactly as read-only raid members see it.", nil, nil, nil, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
previewButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- "Clear all tabs" sits left of Preview; it asks for confirmation first.
local clearAll = RA.MakeButton(frame, "Clear all tabs", 92, 20, function()
    if UI.RequestClearAll then UI.RequestClearAll() end
end)
clearAll:SetPoint("RIGHT", previewButton, "LEFT", -4, 0)
UI.clearAllButton = clearAll
clearAll:SetScript("OnEnter", function(self)
    RA.ShowAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Clear all tabs", 1, 1, 1)
    if RA.IsReadOnlyMode() then
        GameTooltip:AddLine(RA.IsActive() and "Disabled in read-only mode. Only the raid leader or an assistant can clear assignments." or RA.DisabledReason(), 1, 0.35, 0.35, true)
    else
        GameTooltip:AddLine("Clears every tab, including loot rules and paladin buffs.", nil, nil, nil, true)
    end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
clearAll:SetScript("OnLeave", function() GameTooltip:Hide() end)

function UI.UpdateClearAllButton()
    if RA.IsReadOnlyMode() then clearAll:Disable() else clearAll:Enable() end
end

-- Scroll area & "Select all" checkbox
local scrollChild
local selectAllCheck, selectAllLabel

do
    local scroll = CreateFrame("ScrollFrame", "RaidAssignmentsScrollFrame", frame, "UIPanelScrollFrameTemplate")
    UI.scrollFrame = scroll
    scroll:SetPoint("TOPLEFT", 16, -80)
    scroll:SetPoint("BOTTOMRIGHT", -34, 42)
    scrollChild = CreateFrame("Frame", nil, scroll)
    scrollChild:SetWidth(610)
    scrollChild:SetHeight(1)
    scroll:SetScrollChild(scrollChild)

    selectAllCheck = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    selectAllCheck:SetWidth(22)
    selectAllCheck:SetHeight(22)
    selectAllCheck:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -96, -54)
    selectAllLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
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
        GameTooltip:AddLine("Include or exclude every option on this tab when posting or announcing.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    selectAllCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    selectAllCheck:Hide()
    selectAllLabel:Hide()
end

-- Per-section "select" checkboxes (ICC encounters) and the report keys they cover.
local groupChecks, groupKeys = {}, {}

local function RefreshGroupChecks()
    for _, gc in ipairs(groupChecks) do
        local keys = groupKeys[gc.group] or {}
        local all = #keys > 0
        for _, k in ipairs(keys) do
            if not RA.IsReported(k) then all = false break end
        end
        gc.cb:SetChecked(all)
    end
end

local function RefreshSelectAll()
    RefreshGroupChecks()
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

-- Section headings are centered on the scroll area.
local function MakeSectionLabel(parent, text, y, xOff)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOP", parent, "TOP", xOff or 0, y)
    fs:SetText(text)
    return fs
end

-- Left-aligned section heading (General, ICC and RS tabs): flush with the
-- row checkboxes. Controls (select box, Post button) are anchored after it.
local function MakeLeftSectionLabel(parent, text, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, y)
    fs:SetText(text)
    return fs
end

-- Color of the chat the report will be sent to (raid chat is orange). Falls
-- back to the raid chat orange when nothing would be sent (solo/test mode).
local function PreviewColor()
    local ch = RA.ResolveChannel()
    local key = (ch == "RAID_WARNING" and "RAID_WARNING") or (ch == "PARTY" and "PARTY") or "RAID"
    local info = ChatTypeInfo and ChatTypeInfo[key]
    if info then return info.r, info.g, info.b end
    return 1, 0.5, 0
end

-- Adds a "Preview:" block (one tooltip line per chat line) to GameTooltip.
local function AddPreviewLines(lines)
    local PREVIEW_MAX = 15
    local count = #lines
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Preview:", 1, 0.82, 0)
    local cr, cg, cb = PreviewColor()
    for i = 1, math.min(count, PREVIEW_MAX) do
        -- Double any pipes so the tooltip doesn't read them as escape codes.
        GameTooltip:AddLine((lines[i]:gsub("|", "||")), cr, cg, cb, true)
    end
    if count > PREVIEW_MAX then
        GameTooltip:AddLine("... and " .. (count - PREVIEW_MAX) .. " more", 0.6, 0.6, 0.6)
    end
end

-- "Post Buff Assignments" button shown under the Paladin Buffs section (General tab).
local buffPostButton = RA.MakeButton(scrollChild, "Post Buff Assignments", 160, 24, function()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can post buff assignments.")
        return
    end
    RA.PostBuffAssignments()
end)
buffPostButton:Hide()
UI.buffPostButton = buffPostButton
RA.RegisterCooldownButton(buffPostButton, "Post Buff Assignments")
buffPostButton:SetScript("OnEnter", function(self)
    RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Post Buff Assignments", 1, 1, 1)
    if RA.IsReadOnlyMode() then
        GameTooltip:AddLine(RA.IsActive() and "Disabled in read-only mode. Only the raid leader or an assistant can post assignments." or RA.DisabledReason(), 1, 0.35, 0.35, true)
    else
        local okLines, lines = pcall(RA.MakeBuffPostLines)
        if not okLines then
            RA.Log("ERROR", "buff post preview failed: %s", tostring(lines))
            lines = {}
        end
        local count = #lines
        if count > 0 then
            GameTooltip:AddLine("Posts " .. count .. " line" .. (count == 1 and "" or "s") .. " to chat.", nil, nil, nil, true)
            AddPreviewLines(lines)
        else
            GameTooltip:AddLine("No Paladin buffs are assigned yet.", 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(RA.SEND_COOLDOWN .. (RA.SEND_COOLDOWN == 1 and " second" or " seconds") .. " cooldown.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
buffPostButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Red "Not detected" label plus the class-colored names. Shared by the Sync and
-- Refresh tooltips so both warnings read the same.
local function AddPPNotDetectedLines(missing)
    local names = {}
    for _, m in ipairs(missing) do
        table.insert(names, RA.ColoredNameText(m.name, m.class))
    end
    GameTooltip:AddLine("Not detected (" .. #missing .. "):", 1, 0.35, 0.35, true)
    GameTooltip:AddLine(table.concat(names, ", "), 1, 0.82, 0, true)
end

local buffPallySyncButton = RA.MakeButton(scrollChild, "Sync to PallyPower", 145, 24, function()
    if RA.PP and RA.PP.ApplyToPallyPower then
        RA.PP.ApplyToPallyPower(false)
    end
end)
buffPallySyncButton:Hide()
UI.buffPallySyncButton = buffPallySyncButton
buffPallySyncButton:SetScript("OnEnter", function(self)
    RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Sync to PallyPower", 1, 1, 1)
    GameTooltip:AddLine("Pushes Paladin Buffs to PallyPower and broadcasts them to the raid.", nil, nil, nil, true)
    -- Missing/disabled PallyPower is shown first, whatever else blocks the push.
    local installWarning = RA.PP and RA.PP.InstallWarning and RA.PP.InstallWarning()
    if installWarning then
        GameTooltip:AddLine(installWarning, 1, 0.35, 0.35, true)
    end
    if RA.PP and RA.PP.CanPush then
        local ok, reason = RA.PP.CanPush()
        if not ok and reason ~= installWarning then
            GameTooltip:AddLine(reason, 1, 0.35, 0.35, true)
        end
    end
    if RA.PP and RA.PP.GetRaidersWithoutPallyPower then
        local missing = RA.PP.GetRaidersWithoutPallyPower()
        if #missing > 0 then
            GameTooltip:AddLine(" ")
            AddPPNotDetectedLines(missing)
        end
    end
    local left = RA.PP and RA.PP.GetPushCooldownRemaining and RA.PP.GetPushCooldownRemaining() or 0
    if left > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(string.format("Cooldown: %ds", math.ceil(left)), 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end)
local ShowPPSyncTooltip = buffPallySyncButton:GetScript("OnEnter")
buffPallySyncButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
-- Push cooldown: the button stays disabled until it ends, then the usual
-- permission checks re-enable it. While hovered, the tooltip countdown updates.
buffPallySyncButton:SetScript("OnUpdate", function(self, elapsed)
    local left = RA.PP and RA.PP.GetPushCooldownRemaining and RA.PP.GetPushCooldownRemaining() or 0
    if left > 0 then
        if self:IsEnabled() then self:Disable() end
        self.raCooling = true
    elseif self.raCooling then
        self.raCooling = nil
        if not RA.IsReadOnlyMode() and UI.currentTab == "GEN" and RA.SendCooldownRemaining() <= 0
            and RA.PP and RA.PP.CanPush and RA.PP.CanPush() then
            self:Enable()
        end
    end
    self.raTipElapsed = (self.raTipElapsed or 0) + elapsed
    if self.raTipElapsed >= 1 then
        self.raTipElapsed = 0
        if GameTooltip:IsShown() and GameTooltip:GetOwner() == self then
            ShowPPSyncTooltip(self)
        end
    end
end)

-- "Refresh" button: asks the raid's PallyPower users to report in again, then
-- the tooltip rechecks who was detected. It follows the Sync button's visibility.
local buffPPRefreshButton
local function ShowPPRefreshTooltip(self)
    RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Refresh PallyPower roster", 1, 1, 1)
    GameTooltip:AddLine("Asks the raid to report PallyPower, then rechecks.", nil, nil, nil, true)
    local PP = RA.PP
    local problem
    if not PP then
        problem = "PallyPower support is not available."
    elseif not PP.IsAvailable() then
        problem = PP.InstallWarning() or "PallyPower is not loaded."
    elseif RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        problem = "Disabled in Test Mode."
    elseif not RA.InRaid() then
        problem = "You must be in a raid."
    end
    if problem then
        GameTooltip:AddLine(problem, 1, 0.35, 0.35, true)
    else
        GameTooltip:AddLine(" ")
        local missing = PP.GetRaidersWithoutPallyPower()
        if #missing > 0 then
            AddPPNotDetectedLines(missing)
        else
            GameTooltip:AddLine("All raid Paladins detected.", 0.4, 1, 0.4, true)
        end
        local age = PP.GetLastRefreshAge()
        local left = PP.GetRefreshCooldownRemaining()
        if age or left > 0 then
            GameTooltip:AddLine(" ")
        end
        if age then
            GameTooltip:AddLine(string.format("Last refreshed %ds ago", math.floor(age)), 0.6, 0.6, 0.6)
        end
        if left > 0 then
            GameTooltip:AddLine(string.format("Cooldown: %ds", math.ceil(left)), 0.6, 0.6, 0.6)
        end
    end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end

buffPPRefreshButton = RA.MakeButton(scrollChild, "Refresh", 70, 24, function(self)
    if RA.PP and RA.PP.RequestRefresh then
        RA.PP.RequestRefresh(false)
    end
    if GameTooltip:IsShown() and GameTooltip:GetOwner() == self then
        ShowPPRefreshTooltip(self)
    end
end)
buffPPRefreshButton:Hide()
UI.buffPPRefreshButton = buffPPRefreshButton
buffPPRefreshButton:SetPoint("LEFT", buffPallySyncButton, "RIGHT", 6, 0)
buffPallySyncButton:HookScript("OnShow", function() buffPPRefreshButton:Show() end)
buffPallySyncButton:HookScript("OnHide", function() buffPPRefreshButton:Hide() end)
buffPPRefreshButton:SetScript("OnEnter", function(self)
    self.raTipElapsed = 0
    ShowPPRefreshTooltip(self)
end)
buffPPRefreshButton:SetScript("OnLeave", function(self)
    self.raTipElapsed = nil
    GameTooltip:Hide()
end)
-- While hovered, redraw the tooltip once a second so replies and the cooldown show up live.
buffPPRefreshButton:SetScript("OnUpdate", function(self, elapsed)
    if not self.raTipElapsed then return end
    self.raTipElapsed = self.raTipElapsed + elapsed
    if self.raTipElapsed >= 1 then
        self.raTipElapsed = 0
        if GameTooltip:IsShown() and GameTooltip:GetOwner() == self then
            ShowPPRefreshTooltip(self)
        end
    end
end)

-- Pool of "Post <group>" buttons. BuildRows reuses them instead of creating new
-- buttons on every rebuild (each one is registered for the send cooldown once).
local postPool, postUsed = {}, 0

local function ResetPostButtons()
    postUsed = 0
    for _, b in ipairs(postPool) do b:Hide() end
end

local function SetPostButtonEnabled(b)
    if RA.IsReadOnlyMode() or RA.SendCooldownRemaining() > 0 then b:Disable() else b:Enable() end
end

local function AcquirePostButton(text, width, onClick)
    postUsed = postUsed + 1
    local b = postPool[postUsed]
    if not b then
        b = RA.MakeButton(scrollChild, text, width, 22, nil)
        RA.RegisterCooldownButton(b, text)
        postPool[postUsed] = b
    end
    b.raLabel = text
    b:SetText(text)
    b:SetWidth(width)
    b:SetScript("OnClick", onClick)
    b:ClearAllPoints()
    b:Show()
    return b
end

-- "Post <group>" button for a report group; the tooltip previews the exact lines.
local function MakeGroupPostButton(groupKey, width)
    local g = RA.GROUPS[groupKey]
    local b = AcquirePostButton(g.postText, width, function()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can post assignments.")
            return
        end
        RA.PostGroup(groupKey)
    end)
    b:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(g.postText, 1, 1, 1)
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.IsActive() and "Disabled in read-only mode. Only the raid leader or an assistant can post assignments." or RA.DisabledReason(), 1, 0.35, 0.35, true)
        else
            local okLines, lines = pcall(RA.MakeGroupAnnouncement, groupKey)
            if not okLines then
                RA.Log("ERROR", "post preview failed (%s): %s", groupKey, tostring(lines))
                lines = {}
            end
            local count = #lines
            if count > 0 then
                GameTooltip:AddLine("Posts " .. count .. " line" .. (count == 1 and "" or "s") .. " to chat (checked options only).", nil, nil, nil, true)
                AddPreviewLines(lines)
            else
                GameTooltip:AddLine("Nothing is assigned and selected here.", 0.7, 0.7, 0.7, true)
            end
            if count > RA.LINE_WARNING_THRESHOLD then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("WARNING: this will send " .. count .. " lines to chat (more than " .. RA.LINE_WARNING_THRESHOLD .. ").", 1, 0.2, 0.2, true)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(RA.SEND_COOLDOWN .. (RA.SEND_COOLDOWN == 1 and " second" or " seconds") .. " cooldown.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    SetPostButtonEnabled(b)
    return b
end

-- Section/encounter heading helper: groups with a Post button and a select box.
local function IsHeadedGroup(grp)
    return grp and (grp.encounter or grp.section) and true or false
end

-- "Select All" checkbox right of the section label: checks or clears every
-- option of that group. Returns the checkbox and its text so the section's
-- Post button can be anchored after them.
-- Section controls sit on their own line directly under the heading, flush
-- left: [Select All checkbox] [Post button]. The Post button is a fixed
-- distance from the checkbox, so every Select All checkbox and every Post
-- button lines up vertically on the General, ICC and RS tabs.
local POST_GAP = 100      -- checkbox left edge -> Post button left edge
local CONTROLS_DROP = 24  -- extra vertical space taken by the controls line

local function MakeGroupSelect(groupKey, anchor, text, readOnly)
    local cb = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
    cb:SetWidth(22)
    cb:SetHeight(22)
    cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    local label = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    label:SetText(text)
    cb:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        for _, k in ipairs(groupKeys[groupKey] or {}) do RA.SetReported(k, on) end
        RA.Log("DEBUG", "report %s select = %s", groupKey, on and "on" or "off")
        UI.BuildRows()
    end)
    cb:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(text, 1, 1, 1)
        GameTooltip:AddLine("Include or exclude every option in this section when posting.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if readOnly then cb:Disable() end
    table.insert(rows, cb)
    table.insert(rows, label)
    table.insert(groupChecks, { group = groupKey, cb = cb })
    return cb, label
end

-- Pug Tools panel: created once and shown only on the PUG tab.
local pugPanel
do
    pugPanel = CreateFrame("Frame", nil, scrollChild)
    UI.pugPanel = pugPanel
    pugPanel:SetPoint("TOPLEFT", 0, -2)
    pugPanel:SetWidth(620)
    pugPanel:SetHeight(890)
    pugPanel.reportChecks = {}
    pugPanel:Hide()

    MakeSectionLabel(pugPanel, "Loot Rules", -4)

    local lootLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    lootLabel:SetPoint("TOPLEFT", 40, -56)
    lootLabel:SetText("Edit Loot Rules:")

    -- Include-in-report checkbox sits to the left of the text box.
    do
        local cb = MakeReportCheck(pugPanel, "pug_loot", false, 22)
        cb:SetPoint("TOPLEFT", 10, -72)
        table.insert(pugPanel.reportChecks, { key = "pug_loot", cb = cb })
    end

    local lootEdit = CreateFrame("EditBox", "RaidAssignmentsLootRulesEdit", pugPanel, "InputBoxTemplate")
    lootEdit:SetPoint("TOPLEFT", 44, -74)
    lootEdit:SetWidth(400)
    lootEdit:SetHeight(22)
    lootEdit:SetAutoFocus(false)
    lootEdit:SetMaxLetters(240)
    pugPanel.edit = lootEdit

    -- The text in the box is a draft until Accept is clicked; only the accepted
    -- text (RaidAssignmentsDB.lootRules) is synced to the group.
    local lootAccept
    local function UpdateLootAccept()
        if not lootAccept then return end
        local dirty = (lootEdit:GetText() or "") ~= (RaidAssignmentsDB.lootRules or "")
        if dirty and not RA.IsReadOnlyMode() then lootAccept:Show() else lootAccept:Hide() end
    end
    pugPanel.updateLootAccept = UpdateLootAccept
    pugPanel.acceptLoot = function()
        if RA.IsReadOnlyMode() then return end
        local text = lootEdit:GetText() or ""
        if text == (RaidAssignmentsDB.lootRules or "") then return end
        RaidAssignmentsDB.lootRules = text
        RA.Log("INFO", "loot rules accepted (%d chars)", #text)
        Sync.SchedulePush()
        UpdateLootAccept()
    end

    -- Escape cancels the draft (back to the last accepted text). Enter, or
    -- simply leaving the box (clicking elsewhere, switching tabs, closing the
    -- window), accepts it, so typed rules are never silently thrown away.
    lootEdit:SetScript("OnEscapePressed", function(self)
        self:SetText(RaidAssignmentsDB.lootRules or "")
        self:ClearFocus()
    end)
    lootEdit:SetScript("OnEnterPressed", function(self)
        pugPanel.acceptLoot()
        self:ClearFocus()
    end)
    lootEdit:SetScript("OnEditFocusLost", function()
        pugPanel.acceptLoot()
    end)
    lootEdit:SetScript("OnEditFocusGained", function(self)
        if RA.IsReadOnlyMode() then self:ClearFocus() end
    end)
    lootEdit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and RA.IsReadOnlyMode() then
            self:SetText(RaidAssignmentsDB.lootRules or "")
        end
        UpdateLootAccept()
    end)

    lootAccept = RA.MakeButton(pugPanel, "Accept", 70, 20, function() pugPanel.acceptLoot() end)
    lootAccept:SetPoint("TOPLEFT", lootEdit, "BOTTOMLEFT", -6, -2)
    lootAccept:Hide()
    lootAccept:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Accept Loot Rules", 1, 1, 1)
        GameTooltip:AddLine("Confirms the text in the box and syncs it to the group. Until then the change is only a draft on your screen.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    lootAccept:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local lootPost = RA.MakeButton(pugPanel, "Post Loot Rules", 130, 24, function()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can post loot rules.")
            return
        end
        pugPanel.acceptLoot() -- posting uses (and syncs) the text in the box
        RA.PostLootRules()
    end)
    lootPost:SetPoint("TOPLEFT", 40, -28)
    pugPanel.postButton = lootPost
    RA.RegisterCooldownButton(lootPost, "Post Loot Rules")

    MakeSectionLabel(pugPanel, "Main Spec Changes", -120)

    local msY = -146
    do
        local cb = MakeReportCheck(pugPanel, "pug_ms", false, 22)
        cb:SetPoint("TOPLEFT", 10, msY + 1)
        table.insert(pugPanel.reportChecks, { key = "pug_ms", cb = cb })
    end

    local msRequest = RA.MakeButton(pugPanel, "Request MS Changes", 160, 24, function()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can request MS changes.")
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
        GameTooltip:AddLine("Announces \"Post MS Changes in raid chat now! Use format: ms <spec>\", then listens to /raid for the timer length.", nil, nil, nil, true)
        GameTooltip:AddLine("When the timer ends, \"MS changes are closed.\" is announced and the entries become editable until you click Accept Changes.", nil, nil, nil, true)
        GameTooltip:AddLine("The list is finalized " .. (MS.GetFinalizeSeconds and MS.GetFinalizeSeconds() or 180) .. " seconds after the changes are accepted (set next to Post MS Changes). After that only the Raid Leader can change it.", nil, nil, nil, true)
        local lockLeft, lockBy = MS.RemoteLockRemaining()
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        elseif MS.IsEditLocked() then
            GameTooltip:AddLine("The edit window has ended: only the raid leader can start a new request.", 1, 0.35, 0.35, true)
        elseif lockLeft > 0 then
            GameTooltip:AddLine((lockBy or "Another user") .. " started a request. Available again in " .. math.ceil(lockLeft) .. "s.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msRequest:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local msTimerLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    msTimerLabel:SetPoint("TOPLEFT", 214, msY - 5)
    msTimerLabel:SetText("Timer (sec):")

    local msDuration = CreateFrame("EditBox", "RaidAssignmentsMSDurationEdit", pugPanel, "InputBoxTemplate")
    msDuration:SetPoint("TOPLEFT", 322, msY - 1)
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
            RA.ReadOnlyNotice("only raid leader or assistant can cancel MS requests.")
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
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msCancel:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local msPost = RA.MakeButton(pugPanel, "Post MS Changes", 160, 24, function()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can post MS changes.")
            return
        end
        RA.PostMSChanges()
    end)
    msPost:SetPoint("TOPLEFT", 36, msY - 28)
    pugPanel.msPostButton = msPost
    RA.RegisterCooldownButton(msPost, "Post MS Changes")
    msPost:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Post MS Changes", 1, 1, 1)
        local okPreview, lines = pcall(RA.MakeMSPostLines)
        if not okPreview then
            RA.Log("ERROR", "MS post tooltip preview failed: %s", tostring(lines))
            lines = {}
        end
        local count = #lines
        GameTooltip:AddLine("Posts accepted main spec changes to chat (" .. count .. " line" .. (count == 1 and "" or "s") .. ").", nil, nil, nil, true)
        if count > 0 then
            AddPreviewLines(lines)
        else
            GameTooltip:AddLine("No accepted MS changes in the current roster to post. Click Accept Changes in the MS window first.", 0.7, 0.7, 0.7, true)
        end
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msPost:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Finalize countdown length: how long after Accept Changes the leader and
    -- assistants can still edit the list before it is locked to the leader.
    local msFinalLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    msFinalLabel:SetPoint("TOPLEFT", 214, msY - 33)
    msFinalLabel:SetText("Finalize (sec):")

    local msFinalize = CreateFrame("EditBox", "RaidAssignmentsMSFinalizeEdit", pugPanel, "InputBoxTemplate")
    msFinalize:SetPoint("TOPLEFT", 322, msY - 29)
    msFinalize:SetWidth(40)
    msFinalize:SetHeight(22)
    msFinalize:SetAutoFocus(false)
    msFinalize:SetNumeric(true)
    msFinalize:SetMaxLetters(3)
    msFinalize:SetScript("OnEscapePressed", function(self)
        self:SetText(tostring(MS.GetFinalizeSeconds()))
        self:ClearFocus()
    end)
    msFinalize:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    msFinalize:SetScript("OnEditFocusGained", function(self)
        if RA.IsReadOnlyMode() then self:ClearFocus() end
    end)
    msFinalize:SetScript("OnEditFocusLost", function(self)
        if RA.IsReadOnlyMode() then
            self:SetText(tostring(MS.GetFinalizeSeconds()))
            return
        end
        local n = MS.ClampFinalizeSeconds(tonumber(self:GetText()) or MS.GetFinalizeSeconds())
        if n ~= RaidAssignmentsDB.msFinalizeSeconds then
            RaidAssignmentsDB.msFinalizeSeconds = n
            RA.Log("INFO", "MS finalize countdown set to %ds", n)
        end
        self:SetText(tostring(n))
    end)
    msFinalize:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("MS finalize countdown", 1, 1, 1)
        GameTooltip:AddLine("Starts when the MS changes are accepted. Until it ends, the raid leader and assistants can edit the list; afterwards only the raid leader can.", nil, nil, nil, true)
        GameTooltip:AddLine("Editing the list stops the countdown; it starts again when the changes are accepted.", nil, nil, nil, true)
        GameTooltip:AddLine("30 - 600 seconds. A change applies the next time the list is accepted.", 0.7, 0.7, 0.7, true)
        if RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    msFinalize:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pugPanel.msFinalize = msFinalize

    local msFinalHint = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    msFinalHint:SetPoint("LEFT", msFinalize, "RIGHT", 10, 0)
    msFinalHint:SetWidth(232)
    msFinalHint:SetJustifyH("LEFT")
    msFinalHint:SetText("|cffffa500Only the Raid Leader can edit after the list is Finalized.|r")

    local msOpen = RA.MakeButton(pugPanel, "Open MS Window", 160, 24, function() MS.OpenWindow() end)
    msOpen:SetPoint("TOPLEFT", 36, msY - 56)
    pugPanel.msOpenButton = msOpen

    local msStatus = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    msStatus:SetPoint("LEFT", msOpen, "RIGHT", 10, 0)
    pugPanel.msStatus = msStatus

    pugPanel.msUpdate = function()
        MS.UpdateStatusLabel(pugPanel.msStatus)
        if pugPanel.msButton then
            if RA.IsReadOnlyMode() or MS.RequestBlocked() then
                pugPanel.msButton:Disable()
            elseif RA.SendCooldownRemaining() <= 0 then
                pugPanel.msButton:Enable()
            end
        end
        if pugPanel.msCancelButton then
            if not RA.IsReadOnlyMode() and MS.IsActive and MS.IsActive() then
                pugPanel.msCancelButton:Enable()
            else
                pugPanel.msCancelButton:Disable()
            end
        end
    end

    -- Loot Changer ------------------------------------------------------
    local LC = RA.Loot
    local function LCfg() return RaidAssignmentsDB.lootChanger end
    local lcY = -246
    MakeSectionLabel(pugPanel, "Loot Changer", lcY)

    local lcNote = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    lcNote:SetPoint("TOPLEFT", 10, lcY - 22)
    lcNote:SetWidth(590)
    lcNote:SetJustifyH("LEFT")
    lcNote:SetText("Only the raid leader can change these settings; the master looter can also change the auto loot options. Saved on this computer, not synced.")

    local function LCTooltip(widget, title, text)
        widget:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(title, 1, 1, 1)
            GameTooltip:AddLine(text, nil, nil, nil, true)
            if self.autoScope then
                if not LC.CanEditAutoLoot() then
                    GameTooltip:AddLine("Locked: only the raid leader or the master looter can change auto loot settings.", 1, 0.35, 0.35, true)
                end
            elseif not LC.CanEdit() then
                GameTooltip:AddLine("Locked: only the raid leader can change this.", 1, 0.35, 0.35, true)
            end
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    local lcChecks = {}
    -- scope: true = raid leader only; "auto" = raid leader or master looter (auto loot settings).
    local function CanEditScope(scope)
        if scope == "auto" then return LC.CanEditAutoLoot() end
        return LC.CanEdit()
    end
    local function MakeLCCheck(text, x, y, get, set, leaderOnly, tipTitle, tipText)
        local cb = CreateFrame("CheckButton", nil, pugPanel, "UICheckButtonTemplate")
        cb:SetWidth(24)
        cb:SetHeight(24)
        cb:SetPoint("TOPLEFT", x, y)
        cb.leaderOnly = leaderOnly
        cb.autoScope = (leaderOnly == "auto")
        local label = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        label:SetText(text)
        cb:SetScript("OnClick", function(self)
            if not CanEditScope(leaderOnly) then
                self:SetChecked(get() and true or false)
                return
            end
            set(self:GetChecked() and true or false)
        end)
        LCTooltip(cb, tipTitle, tipText)
        lcChecks[#lcChecks + 1] = { cb = cb, get = get, scope = leaderOnly }
        return cb
    end
    local function KeyCheck(text, x, y, key, leaderOnly, tipTitle, tipText)
        return MakeLCCheck(text, x, y,
            function() return LCfg()[key] end,
            function(v) LCfg()[key] = v; RA.Log("DEBUG", "loot changer %s = %s", key, tostring(v)) end,
            leaderOnly, tipTitle, tipText)
    end

    local function MakeLCNumber(globalName, x, y, key, min, max, default, tipTitle, tipText)
        local eb = CreateFrame("EditBox", globalName, pugPanel, "InputBoxTemplate")
        eb:SetPoint("TOPLEFT", x, y)
        eb:SetWidth(40)
        eb:SetHeight(22)
        eb:SetAutoFocus(false)
        eb:SetNumeric(true)
        eb:SetMaxLetters(3)
        eb.leaderOnly = true
        eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        eb:SetScript("OnEditFocusGained", function(self)
            if not LC.CanEdit() then self:ClearFocus() end
        end)
        eb:SetScript("OnEditFocusLost", function(self)
            if not LC.CanEdit() then
                self:SetText(tostring(LCfg()[key] or default))
                return
            end
            local n = tonumber(self:GetText()) or LCfg()[key] or default
            n = math.max(min, math.min(max, math.floor(n)))
            LCfg()[key] = n
            self:SetText(tostring(n))
        end)
        LCTooltip(eb, tipTitle, tipText)
        return eb
    end

    -- Threshold button: click to cycle Don't change > Uncommon > Rare > Epic.
    local THRESHOLD_VALUES = { 0, 2, 3, 4 }
    local THRESHOLD_NAMES = { [0] = "Don't change", [2] = "Uncommon", [3] = "Rare", [4] = "Epic" }
    local THRESHOLD_COLORS = { [0] = "|cffaaaaaa", [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee" }
    local function ThresholdText(v)
        v = THRESHOLD_NAMES[v or 0] and (v or 0) or 0
        return THRESHOLD_COLORS[v] .. THRESHOLD_NAMES[v] .. "|r"
    end
    local function MakeLCThreshold(x, y, key, tipTitle, tipText)
        local btn = RA.MakeButton(pugPanel, "", 110, 22, function(self)
            if not LC.CanEdit() then return end
            local cur = LCfg()[key] or 0
            local nextIdx = 1
            for i, v in ipairs(THRESHOLD_VALUES) do
                if v == cur then nextIdx = (i % #THRESHOLD_VALUES) + 1 end
            end
            LCfg()[key] = THRESHOLD_VALUES[nextIdx]
            self:SetText(ThresholdText(LCfg()[key]))
        end)
        btn:SetPoint("TOPLEFT", x, y)
        btn.leaderOnly = true
        btn.thresholdKey = key
        LCTooltip(btn, tipTitle, tipText)
        return btn
    end

    -- 1) Swap to Master Looter after boss combat starts
    local cbMaster = KeyCheck("Swap to Master Looter", 10, lcY - 54, "masterEnabled", true,
        "Swap to Master Looter",
        "After boss combat starts, the loot method is switched to Master Looter with the character chosen below. If the boss dies before the delay is over, it switches right away.")

    local mlLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mlLabel:SetPoint("TOPLEFT", 40, lcY - 84)
    mlLabel:SetText("Master looter:")

    local mlDropdown = RA.MakeDropdown(pugPanel, 150, function(name)
        if not LC.CanEdit() then return end
        LCfg().masterLooter = name or ""
        RA.Log("DEBUG", "loot changer master looter = %s", tostring(name))
    end)
    mlDropdown:SetPoint("TOPLEFT", 112, lcY - 76)
    pugPanel.lcDropdown = mlDropdown

    local startLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    startLabel:SetPoint("TOPLEFT", 40, lcY - 110)
    startLabel:SetText("Swap after")
    local startEdit = MakeLCNumber("RaidAssignmentsLootStartEdit", 108, lcY - 106, "masterDelay", 0, 120, 3,
        "Seconds after boss combat starts", "0 - 120 seconds.")
    local startLabel2 = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    startLabel2:SetPoint("LEFT", startEdit, "RIGHT", 8, 0)
    startLabel2:SetText("sec. after combat starts")

    local mThreshLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    mThreshLabel:SetPoint("TOPLEFT", 40, lcY - 136)
    mThreshLabel:SetText("Loot threshold:")
    local mThreshBtn = MakeLCThreshold(140, lcY - 132, "masterThreshold",
        "Master Looter loot threshold",
        "Click to cycle. The threshold is set one second after the swap to Master Looter. \"Don't change\" keeps the current threshold.")

    -- 2) Swap to Group Loot after boss combat ends
    local cbGroup = KeyCheck("Swap to Group Loot after combat", 310, lcY - 54, "groupEnabled", true,
        "Swap to Group Loot after combat",
        "After boss combat ends (boss killed, or the whole raid out of combat after a wipe), the loot method is switched back to Group Loot. Starting a new boss pull first cancels a pending swap.")

    local endLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    endLabel:SetPoint("TOPLEFT", 340, lcY - 84)
    endLabel:SetText("Swap after")
    local endEdit = MakeLCNumber("RaidAssignmentsLootEndEdit", 408, lcY - 80, "groupDelay", 0, 300, 25,
        "Seconds after boss combat ends", "0 - 300 seconds (default 25). Leave enough time to loot the boss as Master Looter. While the master looter is dead the swap waits, and the full delay starts again once they are alive (for a wipe right after a kill). It stops waiting after 3 minutes.")
    local endLabel2 = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    endLabel2:SetPoint("LEFT", endEdit, "RIGHT", 8, 0)
    endLabel2:SetText("sec. after combat ends")

    local gThreshLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    gThreshLabel:SetPoint("TOPLEFT", 340, lcY - 110)
    gThreshLabel:SetText("Loot threshold:")
    local gThreshBtn = MakeLCThreshold(440, lcY - 106, "groupThreshold",
        "Group Loot loot threshold",
        "Click to cycle. The threshold is set one second after the swap to Group Loot. \"Don't change\" keeps the current threshold.")

    -- 3) Auto loot boss items (personal setting of the master looter)
    local cbAuto = KeyCheck("Auto loot boss items", 10, lcY - 162, "autoLoot", "auto",
        "Auto loot boss items",
        "Automatically takes all the loot. Hold Shift while looting to temporarily disable auto loot.")

    -- Auto loot quality filter (personal setting): unticked qualities stay in the loot window
    local qualityLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    qualityLabel:SetPoint("TOPLEFT", 10, lcY - 192)
    qualityLabel:SetText("Auto loot these item qualities:")
    local function QualityCheck(text, x, q)
        return MakeLCCheck(text, x, lcY - 208,
            function() return LCfg().autoLootQuality["q" .. q] ~= false end,
            function(v) LCfg().autoLootQuality["q" .. q] = v; RA.Log("DEBUG", "loot changer auto loot quality %d = %s", q, tostring(v)) end,
            "auto", "Auto loot quality",
            "Untick a quality to leave those items in the loot window. Quest items are always taken (unless blacklisted), whatever is ticked here.")
    end
    QualityCheck("Poor", 10, 0)
    QualityCheck("Common", 80, 1)
    QualityCheck("Uncommon", 170, 2)
    QualityCheck("Rare", 280, 3)
    QualityCheck("Epic+", 350, 4)

    -- Optional raid filter
    local filterLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    filterLabel:SetPoint("TOPLEFT", 10, lcY - 240)
    filterLabel:SetText("Only in these raids (none ticked = any raid):")
    local function InstanceCheck(text, x, key)
        return MakeLCCheck(text, x, lcY - 256,
            function() return LCfg().instances[key] end,
            function(v) LCfg().instances[key] = v; RA.Log("DEBUG", "loot changer raid filter %s = %s", key, tostring(v)) end,
            true, "Raid filter",
            "Applies to the swaps and to auto loot. Leave every box unticked to use the Loot Changer in any raid. Matches the English raid names.")
    end
    InstanceCheck("Icecrown Citadel", 10, "icc")
    InstanceCheck("Ruby Sanctum", 150, "rs")
    InstanceCheck("Ulduar", 270, "uld")
    InstanceCheck("Naxxramas", 350, "naxx")

    local lcStatus = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lcStatus:SetPoint("TOPLEFT", 10, lcY - 286)
    lcStatus:SetText("")

    LC.onStatus = function()
        lcStatus:SetText(LC.StatusText())
        -- Roster/leader changes: re-lock or unlock every Loot Changer control.
        if pugPanel.lcUpdate then pugPanel.lcUpdate() end
        UI.RefreshInfoView()
    end

    -- Auto loot item blacklist: items listed here are never auto looted.
    local blLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    blLabel:SetPoint("TOPLEFT", 10, lcY - 312)
    blLabel:SetText("Never auto loot these items:")

    local blEdit = CreateFrame("EditBox", "RaidAssignmentsLootBlacklistEdit", pugPanel, "InputBoxTemplate")
    blEdit:SetPoint("TOPLEFT", 14, lcY - 328)
    blEdit:SetWidth(230)
    blEdit:SetHeight(22)
    blEdit:SetAutoFocus(false)
    blEdit:SetMaxLetters(200)
    blEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    blEdit.autoScope = true
    blEdit:SetScript("OnEditFocusGained", function(self)
        if not LC.CanEditAutoLoot() then self:ClearFocus() end
    end)
    LCTooltip(blEdit, "Auto loot blacklist", "Shift-click an item or type its item ID, then press Enter or Add.")

    local function AddBlacklistFromBox()
        if not LC.CanEditAutoLoot() then blEdit:ClearFocus() return end
        local ok, msg = LC.AddBlacklist(blEdit:GetText())
        if ok then
            blEdit:SetText("")
            blEdit:ClearFocus()
            if pugPanel.lcUpdate then pugPanel.lcUpdate() end
        else
            RA.Notice(msg)
        end
    end
    blEdit:SetScript("OnEnterPressed", AddBlacklistFromBox)
    local blAdd = RA.MakeButton(pugPanel, "Add", 50, 22, AddBlacklistFromBox)
    blAdd:SetPoint("LEFT", blEdit, "RIGHT", 8, 0)
    blAdd.autoScope = true
    LCTooltip(blAdd, "Add to blacklist", "This item will never be auto looted.")

    local blHint = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    blHint:SetPoint("LEFT", blAdd, "RIGHT", 8, 0)
    blHint:SetText("Shift-click an item here, or type its item ID")

    -- Shift-clicking an item while the box has focus pastes the link into it.
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if link and blEdit:HasFocus() then blEdit:Insert(link) end
    end)

    local BL_ROWS = 8
    local BL_Y = lcY - 358
    local blRows = {}
    for i = 1, BL_ROWS do
        local icon = pugPanel:CreateTexture(nil, "ARTWORK")
        icon:SetWidth(16)
        icon:SetHeight(16)
        icon:SetPoint("TOPLEFT", 14, BL_Y - (i - 1) * 20)
        local fs = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        local x = RA.MakeButton(pugPanel, "X", 20, 18, function(self)
            if self.itemId and LC.CanEditAutoLoot() then
                LC.RemoveBlacklist(self.itemId)
                if pugPanel.lcUpdate then pugPanel.lcUpdate() end
            end
        end)
        x:SetPoint("LEFT", icon, "RIGHT", 280, 0)
        x.autoScope = true
        LCTooltip(x, "Remove from blacklist", "This item will be auto looted again.")
        blRows[i] = { icon = icon, fs = fs, x = x }
    end
    local blMore = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")

    local function QualityColor(q)
        local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
        if not c then return "|cffffffff" end
        return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
    end

    -- Icons/qualities of items we have not seen yet arrive a moment later: refresh a few times.
    local blRefresh = CreateFrame("Frame")
    blRefresh:Hide()
    local UpdateBlacklistList

    UpdateBlacklistList = function()
        local list = LC.GetBlacklist()
        for i = 1, BL_ROWS do
            local entry, row = list[i], blRows[i]
            if entry then
                row.icon:SetTexture(entry.texture)
                row.icon:Show()
                row.fs:SetText(QualityColor(entry.quality) .. entry.name .. "|r |cff888888(" .. entry.id .. ")|r")
                row.fs:Show()
                row.x.itemId = entry.id
                row.x:Show()
            else
                row.icon:Hide()
                row.fs:Hide()
                row.x:Hide()
            end
        end
        blMore:ClearAllPoints()
        if #list == 0 then
            -- Empty message goes in the first row, right under the input box.
            blMore:SetPoint("TOPLEFT", 14, BL_Y)
            blMore:SetText("No items blacklisted.")
        elseif #list > BL_ROWS then
            blMore:SetPoint("TOPLEFT", 14, BL_Y - BL_ROWS * 20)
            blMore:SetText("+" .. (#list - BL_ROWS) .. " more not shown. Remove an item to see the rest.")
        else
            blMore:SetText("")
        end
        if LC.blacklistPending and not blRefresh:IsShown() then
            blRefresh.t, blRefresh.tries = 0, 0
            blRefresh:Show()
        end
    end

    blRefresh:SetScript("OnUpdate", function(self, elapsed)
        self.t = (self.t or 0) + elapsed
        if self.t >= 2 then
            self.t = 0
            self.tries = (self.tries or 0) + 1
            UpdateBlacklistList()
            if not LC.blacklistPending or self.tries >= 5 then self:Hide() end
        end
    end)

    -- Loot Tracker (its own window) ---------------------------------------
    local ltY = -800
    MakeSectionLabel(pugPanel, "Loot Tracker", ltY)
    local ltNote = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ltNote:SetPoint("TOPLEFT", 10, ltY - 22)
    ltNote:SetWidth(590)
    ltNote:SetJustifyH("LEFT")
    ltNote:SetText("Loot dropped by boss kills and who received it, per encounter. Recorded on this computer only, not synced.")
    local ltOpen = RA.MakeButton(pugPanel, "Open Loot Tracker", 160, 24, function() RA.LootTracker.ShowWindow() end)
    ltOpen:SetPoint("TOPLEFT", 36, ltY - 48)
    local dkpOpen = RA.MakeButton(pugPanel, "Open DKP", 110, 24, function()
        if RA.DKP then RA.DKP.ShowWindow() else RA.Notice("DKP module did not load (DKP.lua missing or failed - check BugSack).") end
    end)
    dkpOpen:SetPoint("LEFT", ltOpen, "RIGHT", 10, 0)

    pugPanel.lcUpdate = function()
        local c = LCfg()
        local canEdit = LC.CanEdit()
        for _, item in ipairs(lcChecks) do
            item.cb:SetChecked(item.get() and true or false)
            if CanEditScope(item.scope) then item.cb:Enable() else item.cb:Disable() end
        end
        for _, btn in ipairs({ mThreshBtn, gThreshBtn }) do
            btn:SetText(ThresholdText(c[btn.thresholdKey]))
            if canEdit then btn:Enable() else btn:Disable() end
        end
        mlDropdown:Refresh(c.masterLooter ~= "" and c.masterLooter or nil, RA.GetRoster(), true, not canEdit)
        for _, eb in ipairs({ startEdit, endEdit }) do
            local key = (eb == startEdit) and "masterDelay" or "groupDelay"
            if not eb:HasFocus() then eb:SetText(tostring(c[key] or 0)) end
            eb:EnableMouse(canEdit)
            if not canEdit then eb:ClearFocus() end
        end
        -- Blacklist input and X buttons follow the same lock.
        local canEditAuto = LC.CanEditAutoLoot()
        blEdit:EnableMouse(canEditAuto)
        if not canEditAuto then blEdit:ClearFocus() end
        if canEditAuto then blAdd:Enable() else blAdd:Disable() end
        UpdateBlacklistList()
        for _, row in ipairs(blRows) do
            if canEditAuto then row.x:Enable() else row.x:Disable() end
        end
        lcStatus:SetText(LC.StatusText())
    end
end

local function BuildRosterTab(roster, y)
    local readOnly = RA.IsReadOnlyMode()
    local rt = RA.GetTankStore()
    local mtValue, maValue, thirdValue = RA.GetRosterTanks(roster)
    local tankRoster = RA.FilterRosterByClasses(roster, RA.TANK_CLASSES)

    table.insert(rows, MakeSectionLabel(scrollChild, "Raid Tanks", y))
    y = y - 22

    -- A tank picked in one slot is removed from the other tank dropdowns.
    local tankDDs = {}
    local function RefreshTankDropdowns()
        local mt, ma, third = RA.GetRosterTanks(roster)
        local current = { mt, ma, third }
        for i, entry in ipairs(tankDDs) do
            local taken = {}
            for j, name in ipairs(current) do
                if j ~= i and name and name ~= "" then taken[name] = true end
            end
            local available = {}
            for _, member in ipairs(tankRoster) do
                if not taken[member.name] then table.insert(available, member) end
            end
            entry.dd:Refresh(current[i], available, true, readOnly)
        end
    end

    local function TankChanged(field)
        return function(value)
            rt[field] = value
            RA.Log("DEBUG", "roster tank %s = %s", field, tostring(value))
            Sync.SchedulePush()
            RefreshTankDropdowns()
        end
    end

    local tankRows = {
        { label = "Main Tank (/mt)",   note = "RS: Outside Main Tank, ICC: Main Tank", selected = mtValue,    onChanged = TankChanged("mt") },
        { label = "Main Assist (/ma)", note = "RS: Outside Adds Tank, ICC: Off Tank", selected = maValue,    onChanged = TankChanged("ma") },
        { label = "Third Tank",        note = "RS: Inside Main Tank", selected = thirdValue, onChanged = TankChanged("third") },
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
        table.insert(tankDDs, { dd = dd })

        if item.note then
            local note = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            note:SetPoint("LEFT", dd, "RIGHT", -8, 2)
            note:SetText(item.note)
        end

        table.insert(rows, rowFrame)
        y = y - 27
    end
    RefreshTankDropdowns()

    -- Healer selection (up to 6). Not used for anything yet.
    y = y - 8
    table.insert(rows, MakeSectionLabel(scrollChild, "Healers", y))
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

local function BuildTankSummary(y, lines, groupKey)
    -- Read-only view of the tanks chosen on the Roster tab (used by ICC and Ruby Sanctum).
    local tankHeading = MakeLeftSectionLabel(scrollChild, "Tanks (set on Roster tab)", y)
    table.insert(rows, tankHeading)
    if groupKey then
        local selectCB = MakeGroupSelect(groupKey, tankHeading, "Select All", RA.IsReadOnlyMode())
        MakeGroupPostButton(groupKey, 130):SetPoint("LEFT", selectCB, "LEFT", POST_GAP, 0)
        groupKeys[groupKey] = groupKeys[groupKey] or {}
        y = y - CONTROLS_DROP
    end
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
            if groupKey then table.insert(groupKeys[groupKey], item[3]) end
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

-- Outside a raid (and outside test mode) the window shows only the "Join a
-- raid" banner and the Options button: every other control is hidden.
-- In info mode (read-only raid members) the tabs, Clear/Announce buttons and
-- Select all are hidden too: the scroll area shows the read-only info screen.
function UI.SetControlsShown(active, infoMode)
    local function setShown(w, on)
        if not w then return end
        if on then w:Show() else w:Hide() end
    end
    local full = active and not infoMode
    setShown(UI.scrollFrame, active)
    for _, b in pairs(tabs) do setShown(b, full) end
    setShown(refresh, active)
    setShown(previewButton, full)
    setShown(clearAll, full)
    setShown(rosterText, active)
    for _, w in ipairs(UI.bottomControls or {}) do setShown(w, full) end
    -- Options stays visible outside a raid (Test mode, Debug, Log, Peers); it
    -- moves to the left end of the bottom row while the other buttons are hidden.
    local opt = UI.optionsButton
    if opt then
        opt:ClearAllPoints()
        if full and UI.clearButton then
            opt:SetPoint("LEFT", UI.clearButton, "RIGHT", 8, 0)
        else
            opt:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 12)
        end
        opt:Show()
    end
    if not full then
        selectAllCheck:Hide()
        selectAllLabel:Hide()
        if pugPanel then pugPanel:Hide() end
    end
    if not active then peersHitbox:Hide() end
end

-- Read-only info screen ---------------------------------------------------
-- Regular raid members (not leader/assistant) cannot edit anything, so instead
-- of the tabs they get a summary: raid info, loot mode and rules, accepted main
-- spec changes and the configured General / ICC / RS assignments. A "Your
-- Assignments" button swaps the summary for just the items assigned to the
-- player. Leaders and assistants get the same summary in a Preview window.
--
-- The view is built into an "info context" so the main window and the Preview
-- window can each have their own: { parent, rows, widgets, tab, inst, mode,
-- rebuild }.
local INFO_COL_X = { 14, 314 }
local INFO_COL_W = 290
local INFO_LABEL = "|cffb8b0a0"
local INFO_COMBO_INDENT = "        " -- indent of the Hymn / Mana Tide lines of a Mana Combo entry
local INFO_METHOD_NAMES = {
    group = "Group Loot", master = "Master Looter", freeforall = "Free for All",
    roundrobin = "Round Robin", needbeforegreed = "Need Before Greed",
}

local infoCtx -- context of the view being built right now

local function InfoText(text, x, y, width, font)
    local fs = infoCtx.parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", infoCtx.parent, "TOPLEFT", x, y)
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    table.insert(infoCtx.rows, fs)
    return fs, (fs:GetStringHeight() or 14)
end

-- Lays out blocks ({ title = "...", lines = { ... } }) in two columns, always
-- adding the next block to the shorter column. Returns the lowest y used.
local function InfoFlowBlocks(blocks, y)
    local colY = { y, y }
    for _, block in ipairs(blocks) do
        local c = (colY[1] >= colY[2]) and 1 or 2
        local cy = colY[c]
        if block.title then
            local _, hgt = InfoText(block.title, INFO_COL_X[c], cy, INFO_COL_W, "GameFontNormal")
            cy = cy - hgt - 3
        end
        for _, line in ipairs(block.lines) do
            local _, hgt = InfoText(line, INFO_COL_X[c], cy, INFO_COL_W)
            cy = cy - hgt - 2
        end
        colY[c] = cy - 6
    end
    return math.min(colY[1], colY[2])
end

-- Lays out blocks in a single column, in the given order. Returns the lowest y used.
local function InfoStackBlocks(blocks, y)
    for _, block in ipairs(blocks) do
        if block.title then
            local _, hgt = InfoText(block.title, INFO_COL_X[1], y, 590, "GameFontNormal")
            y = y - hgt - 3
        end
        for _, line in ipairs(block.lines) do
            local _, hgt = InfoText(line, INFO_COL_X[1], y, 590)
            y = y - hgt - 2
        end
        y = y - 6
    end
    return y
end

local function InfoHeading(text, y)
    local h = MakeLeftSectionLabel(infoCtx.parent, text, y)
    table.insert(infoCtx.rows, h)
    return y - 24
end

-- One configured assignment as colored text, or nil when it is not complete:
-- nobody assigned (or the assignee left the raid), or a target / aura type is
-- required and not both fields are populated.
local function InfoAssignmentText(def, nm)
    local data = RA.GetData(def.key)
    local label = INFO_LABEL .. (def.reportLabel or def.label) .. ":|r "
    if def.combo then
        -- Two lines: the combo name, then the indented Hymn / Mana Tide pair.
        local parts = {}
        if RA.InRoster(data.hymn) then parts[#parts + 1] = INFO_LABEL .. "Hymn of Hope:|r " .. nm(data.hymn) end
        if RA.InRoster(data.mtt) then parts[#parts + 1] = INFO_LABEL .. "Mana Tide:|r " .. nm(data.mtt) end
        if #parts == 0 then return nil end
        return INFO_LABEL .. (def.reportLabel or def.label) .. ":|r\n" .. INFO_COMBO_INDENT
            .. table.concat(parts, "\n" .. INFO_COMBO_INDENT)
    elseif def.multi then
        local names = {}
        for _, slotKey in ipairs(def.slots or { "raider1", "raider2" }) do
            if RA.InRoster(data[slotKey]) then names[#names + 1] = nm(data[slotKey]) end
        end
        if #names == 0 then return nil end
        return label .. table.concat(names, ", ")
    end
    if not RA.AssignmentComplete(def, data) then return nil end
    local text = label .. nm(data.player)
    if def.target then text = text .. " -> " .. nm(data.target) end
    if def.atype then text = text .. " (" .. data.atype .. ")" end
    return text
end

-- Same, but only when the assignment is held by `me` (the "Your Assignments"
-- view). For the combo and Raging Spirits entries only the player's own part
-- is shown.
local function InfoMyAssignmentText(def, me, nm)
    local data = RA.GetData(def.key)
    local label = INFO_LABEL .. (def.reportLabel or def.label) .. ":|r "
    if def.combo then
        local parts = {}
        if data.hymn == me then parts[#parts + 1] = INFO_LABEL .. "Hymn of Hope:|r " .. nm(me) end
        if data.mtt == me then parts[#parts + 1] = INFO_LABEL .. "Mana Tide:|r " .. nm(me) end
        if #parts == 0 then return nil end
        return INFO_LABEL .. (def.reportLabel or def.label) .. ":|r\n" .. INFO_COMBO_INDENT
            .. table.concat(parts, "\n" .. INFO_COMBO_INDENT)
    elseif def.multi then
        for _, slotKey in ipairs(def.slots or { "raider1", "raider2" }) do
            if data[slotKey] == me then return label .. nm(me) end
        end
        return nil
    end
    if data.player ~= me then return nil end
    return InfoAssignmentText(def, nm) -- nil when a target / type is missing
end

-- General / ICC / RS selector. The buttons are created once per context and
-- reused; the context's widgets are hidden before every rebuild.
local INFO_TABS = { { "GEN", "General" }, { "ICC", "ICC" }, { "RS", "RS" } }

local function HideInfoWidgets(ctx)
    for _, b in pairs(ctx.widgets) do
        if b.Hide then b:Hide() else for _, bb in pairs(b) do bb:Hide() end end
    end
end

-- Returns the tab shown on the info screen. It opens on "Your Assignments"
-- (General plus the current raid, only the player's own lines). Inside ICC /
-- Ruby Sanctum (the raid leader's instance) the other raid's button is disabled.
local function ResolveInfoTab(ctx)
    local inst = RA.LockedInstance()
    if inst ~= ctx.inst then
        ctx.inst = inst
        ctx.tab = nil -- entering or leaving a raid resets a manual choice
    end
    if ctx.tab and RA.TabDisabledByInstance(ctx.tab) then ctx.tab = nil end
    return ctx.tab or "MINE"
end

local function BuildInfoSelector(ctx, selected, y)
    -- "Your Assignments" is the first selector button, left of General.
    local x = INFO_COL_X[1]
    ctx.widgets.sel = ctx.widgets.sel or {}
    local buttons = { { "MINE", "Your Assignments", 130 }, { "GEN", "General", 72 }, { "ICC", "ICC", 72 }, { "RS", "RS", 72 } }
    for _, t in ipairs(buttons) do
        local key = t[1]
        local b = ctx.widgets.sel[key]
        if not b then
            b = RA.MakeButton(ctx.parent, t[2], t[3], 20, function()
                ctx.tab = key
                ctx.rebuild()
            end)
            if key == "MINE" then
                b:SetScript("OnEnter", function(self)
                    RA.ShowAddonTooltip(self, "ANCHOR_BOTTOM")
                    GameTooltip:SetText("Your Assignments", 1, 1, 1)
                    GameTooltip:AddLine("Shows only the General and current raid assignments you are assigned to.", nil, nil, nil, true)
                    GameTooltip:Show()
                    RA.ApplySolidTooltipStyle(GameTooltip)
                end)
                b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            end
            ctx.widgets.sel[key] = b
        end
        b:SetParent(ctx.parent)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", ctx.parent, "TOPLEFT", x, y)
        b:Show()
        if RA.TabDisabledByInstance(key) then b:Disable() else b:Enable() end
        if key == selected then b:LockHighlight() else b:UnlockHighlight() end
        x = x + t[3] + 4
    end
    local inst = RA.LockedInstance()
    local who = RA.PlayerIsRaidLeader() and "Detected: " or "Detected (raid leader): "
    -- Small font in the space right of the buttons (to the right edge of the
    -- second column). If it still wraps, the content below moves down so the
    -- second line never runs into the next heading.
    local noteX = x + 8
    local noteW = math.max(120, INFO_COL_X[2] + INFO_COL_W - noteX)
    local _, hgt = InfoText("|cff888888" .. who .. (inst and RA.INSTANCE_FULLNAMES[inst] or "not detected") .. "|r",
        noteX, y - 4, noteW, "GameFontHighlightSmall")
    return y - math.max(28, 4 + hgt + 10)
end

-- Encounter order for the ICC tab, stacked in one column: Tanks, Lady
-- Deathwhisper, Valithria Dreamwalker, then every Lich King assignment under
-- one "Lich King" heading with the phase as a sub-heading.
local function OrderICCBlocks(blocks)
    local ordered, lk = {}, nil
    for _, block in ipairs(blocks) do
        local phase = block.title and block.title:match("^Lich King %- (.+)$")
        if phase then
            if not lk then lk = { title = "Lich King", lines = {} } end
            lk.lines[#lk.lines + 1] = "  |cffb8b0a0" .. phase .. "|r"
            for _, line in ipairs(block.lines) do lk.lines[#lk.lines + 1] = "    " .. line end
        else
            ordered[#ordered + 1] = block
        end
    end
    local function rank(t)
        if t == "Tanks" then return 1 elseif t == "Lady Deathwhisper" then return 2 elseif t == "Valithria Dreamwalker" then return 3 end
        return 4
    end
    for i, block in ipairs(ordered) do block.idx = i end
    table.sort(ordered, function(a, b)
        local ra, rb = rank(a.title), rank(b.title)
        if ra ~= rb then return ra < rb end
        return a.idx < b.idx
    end)
    if lk then ordered[#ordered + 1] = lk end
    return ordered
end

-- Blocks of assignment lines for the tabs in tabSet ({ GEN = true, ... }), in
-- General, ICC, RS order. With `me` set, only items held by that player.
local function BuildAssignmentBlocks(roster, nm, tabSet, me)
    local out = {}
    local mt, ma, third = RA.GetRosterTanks(roster)
    local expanded = RA.ExpandDefinitions(roster)
    local function Tank(label, name)
        if RA.InRoster(name) and (not me or name == me) then return INFO_LABEL .. label .. ":|r " .. nm(name) end
    end
    for _, tab in ipairs({ "GEN", "ICC", "RS" }) do
        if tabSet[tab] then
            local blocks, byTitle = {}, {}
            local function AddLine(title, line)
                if not line then return end
                local block = byTitle[title]
                if not block then
                    block = { title = title, lines = {} }
                    byTitle[title] = block
                    blocks[#blocks + 1] = block
                end
                block.lines[#block.lines + 1] = line
            end
            if tab == "ICC" then
                AddLine("Tanks", Tank("Main Tank", mt))
                AddLine("Tanks", Tank("Off Tank", ma))
            elseif tab == "RS" then
                AddLine("RS Tanks", Tank("Outside Main Tank", mt))
                AddLine("RS Tanks", Tank("Outside Adds Tank", ma))
                AddLine("RS Tanks", Tank("Inside Main Tank", third))
            end
            for _, def in ipairs(expanded) do
                if def.tab == tab and not def.empty then
                    local title = def.title
                    if tab == "RS" then title = "RS " .. title end
                    if me then
                        AddLine(title, InfoMyAssignmentText(def, me, nm))
                    else
                        AddLine(title, InfoAssignmentText(def, nm))
                    end
                end
            end
            if tab == "ICC" then blocks = OrderICCBlocks(blocks) end
            for _, block in ipairs(blocks) do out[#out + 1] = block end
        end
    end
    return out
end

local function BuildInfoView(roster, ctx)
    infoCtx = ctx
    RA.RefreshRosterSet(roster)
    local classByName = {}
    for _, member in ipairs(roster) do classByName[member.name] = member.class end
    local function nm(name) return RA.ColoredNameText(name, classByName[name]) end

    local y = -4

    -- Raid info ---------------------------------------------------------
    y = InfoHeading("Raid info", y)
    local leader, assists = nil, {}
    for i = 1, (GetNumRaidMembers() or 0) do
        local name, rank, _, _, _, fileName = GetRaidRosterInfo(i)
        if name then
            local colored = RA.ColoredNameText(name, fileName)
            if rank == 2 then leader = colored elseif rank == 1 then assists[#assists + 1] = colored end
        end
    end
    local _, size, diffName = GetRaidSizeDifficulty()
    local instPrefix = RA.CurrentRaidInstance() or ""
    local raidText = size and (diffName and (instPrefix .. size .. " " .. diffName) or (size .. " players")) or "unknown"
    local assistText = "none"
    if #assists > 0 then
        local shown = {}
        for i = 1, math.min(#assists, 4) do shown[i] = assists[i] end
        assistText = table.concat(shown, ", ")
        if #assists > 4 then assistText = assistText .. " +" .. (#assists - 4) .. " more" end
    end
    local method, masterLooter = RA.Loot.GetMethod()
    local lootText = INFO_METHOD_NAMES[method or ""] or tostring(method or "unknown")
    if method == "master" and masterLooter then lootText = lootText .. " (" .. nm(masterLooter) .. ")" end

    local y1, y2 = y, y
    for _, line in ipairs({
        INFO_LABEL .. "Raid:|r " .. raidText,
        INFO_LABEL .. "Leader:|r " .. (leader or "unknown"),
        INFO_LABEL .. "Assistants:|r " .. assistText,
    }) do
        local _, hgt = InfoText(line, INFO_COL_X[1], y1, INFO_COL_W)
        y1 = y1 - hgt - 2
    end
    local _, hgt = InfoText(INFO_LABEL .. "Loot mode:|r " .. lootText, INFO_COL_X[2], y2, INFO_COL_W)
    y2 = y2 - hgt - 2
    y = math.min(y1, y2) - 2
    local rules = RaidAssignmentsDB.lootRules
    local _, rulesH = InfoText(INFO_LABEL .. "Loot rules:|r " .. ((rules and rules ~= "") and (rules:gsub("|", "||")) or "|cff888888none|r"), INFO_COL_X[1], y, 590)
    y = y - rulesH - 14

    -- Main spec changes (accepted list only) ----------------------------
    local msList = (RA.MS.GetFinalList and RA.MS.GetFinalList()) or {}
    if #msList > 0 then
        local msHead = "Main spec changes"
        if MS.IsFinalized and MS.IsFinalized() then
            local by = RaidAssignmentsDB.msEditedBy
            msHead = msHead .. " |cff33ff33(finalized" .. ((by and by ~= "") and (", edited by " .. by) or "") .. ")|r"
        end
        y = InfoHeading(msHead, y)
        local lines = {}
        for _, item in ipairs(msList) do lines[#lines + 1] = nm(item.name) .. ": " .. item.spec end
        local half = math.ceil(#lines / 2)
        local left, right = {}, {}
        for i, line in ipairs(lines) do
            if i <= half then left[#left + 1] = line else right[#right + 1] = line end
        end
        local blocks = { { lines = left } }
        if #right > 0 then blocks[2] = { lines = right } end
        y = InfoFlowBlocks(blocks, y) - 8
    end

    -- Configured assignments --------------------------------------------
    y = InfoHeading("Assignments", y)
    local selectedTab = ResolveInfoTab(ctx)
    y = BuildInfoSelector(ctx, selectedTab, y)
    local blocks
    if selectedTab == "MINE" then
        -- Only what this player holds: General plus the current raid (the raid
        -- leader's instance; both raids when none is detected).
        local inst = RA.LockedInstance()
        local tabSet = { GEN = true }
        if inst then tabSet[inst] = true else tabSet.ICC, tabSet.RS = true, true end
        blocks = BuildAssignmentBlocks(roster, nm, tabSet, RA.StripRealm(UnitName("player")))
        if #blocks == 0 then
            local _, h2 = InfoText("|cff888888You have no assignments in this raid.|r", INFO_COL_X[1], y, 590)
            y = y - h2 - 4
        else
            y = InfoStackBlocks(blocks, y)
        end
    else
        blocks = BuildAssignmentBlocks(roster, nm, { [selectedTab] = true }, nil)
        if #blocks == 0 then
            local _, h2 = InfoText("|cff888888No " .. (selectedTab == "GEN" and "general" or selectedTab) .. " assignments have been configured yet.|r", INFO_COL_X[1], y, 590)
            y = y - h2 - 4
        elseif selectedTab == "ICC" then
            y = InfoStackBlocks(blocks, y)
        else
            y = InfoFlowBlocks(blocks, y)
        end
    end
    ctx.parent:SetHeight(math.max(1, -y + 10))
end

-- Context of the main window's info screen (read-only members).
local mainInfoCtx = { parent = scrollChild, rows = rows, widgets = {} }
mainInfoCtx.rebuild = function() UI.BuildRows() end

-- Preview window (leader / assistants): the same summary read-only raid
-- members see, built into its own scroll frame.
local previewFrame
local previewCtx
local previewDirty = false

local function RebuildPreview()
    if not previewFrame or not previewFrame:IsShown() then return end
    if not RA.IsActive() or RA.IsReadOnlyMode() then
        previewFrame:Hide()
        return
    end
    previewDirty = false
    for _, row in ipairs(previewCtx.rows) do
        row:Hide()
        row:SetParent(UIParent)
    end
    previewCtx.rows = {}
    HideInfoWidgets(previewCtx)
    BuildInfoView(RA.GetRoster(), previewCtx)
end

-- Marks the preview out of date; it is rebuilt on the next frame.
function UI.RefreshPreview()
    if previewFrame and previewFrame:IsShown() then previewDirty = true end
end

function UI.TogglePreview()
    if not previewFrame then
        previewFrame = CreateFrame("Frame", "RaidAssignmentsPreviewFrame", UIParent)
        previewFrame:SetWidth(660)
        previewFrame:SetHeight(420)
        previewFrame:SetPoint("CENTER", 30, -30)
        -- Above every other addon window: highest strata, a high frame level
        -- set BEFORE the children are created (they stack on the parent's
        -- level), and raised to the front whenever it is shown or clicked.
        previewFrame:SetFrameStrata("FULLSCREEN_DIALOG")
        previewFrame:SetFrameLevel(100)
        previewFrame:SetToplevel(true)
        previewFrame:EnableMouse(true)
        previewFrame:SetMovable(true)
        previewFrame:RegisterForDrag("LeftButton")
        previewFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        previewFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "preview")
        end)
        previewFrame:Hide()
        RA.RestoreWindowPos(previewFrame, "preview")
        RA.ApplySolidBlackWindow(previewFrame, "FULLSCREEN_DIALOG")
        previewFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = previewFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("Raid summary preview")
        local sub = previewFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        sub:SetPoint("LEFT", heading, "RIGHT", 10, -1)
        sub:SetText("What read-only raid members see")
        local closeX = CreateFrame("Button", nil, previewFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsPreviewScrollFrame", previewFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 16, -42)
        sf:SetPoint("BOTTOMRIGHT", -34, 44)
        local sc = CreateFrame("Frame", nil, sf)
        sc:SetWidth(610)
        sc:SetHeight(1)
        sf:SetScrollChild(sc)

        local closeBtn = RA.MakeButton(previewFrame, "Close", 80, 24, function() previewFrame:Hide() end)
        closeBtn:SetPoint("BOTTOMRIGHT", -16, 12)

        previewCtx = { parent = sc, rows = {}, widgets = {} }
        previewCtx.rebuild = function() previewDirty = true; RebuildPreview() end
        previewFrame:SetScript("OnUpdate", function()
            if previewDirty then RebuildPreview() end
        end)
        previewFrame:SetScript("OnShow", function(self)
            RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG")
            self:Raise()
            previewDirty = true
        end)
        previewFrame:SetScript("OnMouseDown", function(self) self:Raise() end)
    end
    if previewFrame:IsShown() then
        previewFrame:Hide()
    else
        previewFrame:Show()
        RebuildPreview()
    end
end

-- Rebuilds the info screen when its data changes (loot method, synced main
-- spec list); does nothing for leaders/assistants.
function UI.RefreshInfoView()
    if RA.IsActive() and RA.IsReadOnlyMode() and UI.frame and UI.frame:IsShown() then
        UI.BuildRows()
    end
    UI.RefreshPreview()
end

function UI.BuildRows()
    for _, row in ipairs(rows) do
        row:Hide()
        -- A nil parent is invalid for FontStrings/Textures in 3.3.5a.
        -- Reparent to UIParent so old controls can be discarded safely.
        row:SetParent(UIParent)
    end
    rows = {}
    mainInfoCtx.rows = rows
    HideInfoWidgets(mainInfoCtx)
    local readOnly = RA.IsReadOnlyMode()
    local roster = RA.GetRoster()
    -- Inside ICC the RS tab is disabled and inside Ruby Sanctum the ICC tab is:
    -- move off a disabled tab onto the raid's own tab.
    if RA.TabDisabledByInstance(UI.currentTab) then
        UI.currentTab = RA.LockedInstance()
        RaidAssignmentsDB.activeTab = UI.currentTab
    end
    if UI.UpdateTabStates then UI.UpdateTabStates() end
    local currentTab = UI.currentTab
    RA.Log("DEBUG", "BuildRows tab=%s roster=%d test=%s readonly=%s", currentTab, #roster, RaidAssignmentsDB.testMode and "on" or "off", readOnly and "on" or "off")
    rosterText:SetText((RaidAssignmentsDB.testMode and "|cffffcc00TEST: |r" or "Roster: ") .. #roster)
    UI.UpdateTitleIndicator()
    UI.UpdateHeaderStatus()
    if UpdateControlPermissions then UpdateControlPermissions() end

    local active = RA.IsActive()
    UI.SetControlsShown(active, active and readOnly)
    if not active then
        scrollChild:SetHeight(1)
        return
    end
    if readOnly then
        -- The "Post ..." buttons are pooled (not part of `rows`), so hide them
        -- explicitly: otherwise they stay on top of the info screen after a
        -- demotion from assistant, or when joining a raid as a regular member.
        ResetPostButtons()
        buffPostButton:Hide()
        buffPallySyncButton:Hide()
        BuildInfoView(roster, mainInfoCtx)
        return
    end

    reportKeys = {}
    groupChecks, groupKeys = {}, {}
    ResetPostButtons()
    -- Every tab except Roster has the master "Select all" (ICC sections also have their own).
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
    local y = -4
    -- Hiding a frame drops EditBox focus, so the Pug panel is only hidden when
    -- another tab is shown; rebuilding the Pug tab must not interrupt typing.
    if pugPanel and currentTab ~= "PUG" then pugPanel:Hide() end
    buffPostButton:Hide()
    buffPallySyncButton:Hide()

    if currentTab == "PUG" then
        if pugPanel then
            if not pugPanel.edit:HasFocus() then
                pugPanel.edit:SetText(RaidAssignmentsDB.lootRules or "")
                pugPanel.edit:SetCursorPosition(0)
            end
            if pugPanel.updateLootAccept then pugPanel.updateLootAccept() end
            for _, rc in ipairs(pugPanel.reportChecks) do
                rc.cb:SetChecked(RA.IsReported(rc.key))
                if readOnly then rc.cb:Disable() else rc.cb:Enable() end
                table.insert(reportKeys, rc.key)
            end
            RefreshSelectAll()
            if not pugPanel.msDuration:HasFocus() then
                pugPanel.msDuration:SetText(tostring(RaidAssignmentsDB.msDuration or 60))
            end
            if not pugPanel.msFinalize:HasFocus() then
                pugPanel.msFinalize:SetText(tostring(MS.GetFinalizeSeconds()))
            end
            pugPanel.msFinalize:EnableMouse(not readOnly)
            if readOnly then pugPanel.msFinalize:ClearFocus() end
            if pugPanel.msUpdate then pugPanel.msUpdate() end
            if pugPanel.lcUpdate then pugPanel.lcUpdate() end
            if readOnly then
                pugPanel.edit:ClearFocus()
                pugPanel.edit:EnableMouse(false)
                pugPanel.msDuration:ClearFocus()
                pugPanel.msDuration:EnableMouse(false)
                pugPanel.postButton:Disable()
                pugPanel.msButton:Disable()
                if pugPanel.msPostButton then pugPanel.msPostButton:Disable() end
                if pugPanel.msCancelButton then pugPanel.msCancelButton:Disable() end
            else
                pugPanel.edit:EnableMouse(true)
                pugPanel.msDuration:EnableMouse(true)
                if RA.SendCooldownRemaining() <= 0 then
                    pugPanel.postButton:Enable()
                    if not MS.RequestBlocked() then pugPanel.msButton:Enable() end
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
        scrollChild:SetHeight(890)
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
        }, "rs_tanks")
    elseif currentTab == "ICC" then
        local mt, ma = RA.GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Main Tank", mt, "tank:ICC:mt" },
            { "Off Tank", ma, "tank:ICC:ma" },
        }, "icc_tanks")
    end

    buffPostButton:Hide()
    local lastTitle = nil
    local lastGroup = nil
    UI.scrollTargets = {} -- section title / group -> y offset, for the popup's right-click
    local spellButtonDone = {}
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
                local grp = def.group and RA.GROUPS[def.group]
                if grp then
                    groupKeys[def.group] = groupKeys[def.group] or {}
                    table.insert(groupKeys[def.group], def.key)
                end
                if def.title ~= lastTitle then
                    if lastTitle then y = y - 6 end
                    if IsHeadedGroup(grp) and def.group ~= lastGroup then
                        -- Encounter/section heading: label on top, "Select All" checkbox and
                        -- Post button on the line under it, flush left.
                        local heading = MakeLeftSectionLabel(scrollChild, grp.label, y)
                        UI.scrollTargets[def.group] = -y
                        table.insert(rows, heading)
                        local selectCB = MakeGroupSelect(def.group, heading, "Select All", readOnly)
                        MakeGroupPostButton(def.group, 170):SetPoint("LEFT", selectCB, "LEFT", POST_GAP, 0)
                        y = y - 22 - CONTROLS_DROP
                    end
                    lastGroup = def.group
                    -- An encounter whose only section has its own name needs no second heading.
                    if not (IsHeadedGroup(grp) and def.title == grp.label) then
                        local titleLabel = MakeLeftSectionLabel(scrollChild, def.title, y)
                        UI.scrollTargets[def.title] = -y
                        table.insert(rows, titleLabel)
                        if currentTab == "GEN" and def.title == "Paladin Buffs" then
                            buffPostButton:ClearAllPoints()
                            buffPostButton:SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 0, -2)
                            y = y - CONTROLS_DROP
                            buffPostButton:Show()
                            SetPostButtonEnabled(buffPostButton)

                            buffPallySyncButton:ClearAllPoints()
                            buffPallySyncButton:SetPoint("LEFT", buffPostButton, "RIGHT", 8, 0)
                            buffPallySyncButton:Show()
                            if RA.PP and RA.PP.CanPush and RA.PP.CanPush() then
                                buffPallySyncButton:Enable()
                            else
                                buffPallySyncButton:Disable()
                            end
                        end
                        if currentTab == "GEN" and def.title == "General raid assignments" then
                            MakeGroupPostButton("gen_all", 175):SetPoint("TOPLEFT", titleLabel, "BOTTOMLEFT", 0, -2)
                            y = y - CONTROLS_DROP
                        end
                        y = y - 22
                    end
                    lastTitle = def.title
                end
                local needHeader = def.combo and not comboHeaderDone[def.title]
                if needHeader then
                    comboHeaderDone[def.title] = true
                    y = y - 12 -- room for the column labels above the first row
                end
                -- General tab: one Post button per spell, on its own line above that
                -- spell's first row, flush left like the heading Post buttons.
                if grp and grp.spell and not spellButtonDone[def.group] then
                    spellButtonDone[def.group] = true
                    UI.scrollTargets[def.group] = -y
                    MakeGroupPostButton(def.group, 130):SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 8, y)
                    y = y - 24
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
                    local rowRoster = eligibleRoster
                    if def.key and def.key:match("^pug_buff_") and RA.PP and RA.PP.GetAssignedPaladinsExcept then
                        local takenByOtherBuff = RA.PP.GetAssignedPaladinsExcept(def.key)
                        rowRoster = {}
                        for _, member in ipairs(eligibleRoster) do
                            if not takenByOtherBuff[member.name] or member.name == data.player then
                                table.insert(rowRoster, member)
                            end
                        end
                    end
                    local playerDD = RA.MakeDropdown(rowFrame, 125, function(value)
                        data.player = value
                        RA.Log("DEBUG", "%s.player = %s", def.key, value)
                        Sync.SchedulePush()
                        if def.key and (def.key:match("^pug_buff_") or def.key:match("^aura%d")) then
                            if RA.PP and RA.PP.OnBuffChanged then
                                RA.PP.OnBuffChanged()
                            end
                        end
                        if def.key and def.key:match("^pug_buff_") then
                            UI.BuildRows()
                        end
                    end)
                    playerDD:SetPoint("LEFT", label, "RIGHT", -4, -2)
                    playerDD:Refresh(data.player, rowRoster, true, readOnly)
                    if def.target then
                        local targetLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        targetLabel:SetPoint("LEFT", playerDD, "RIGHT", -4, 2)
                        targetLabel:SetWidth(RA.TARGET_LABEL_WIDTH)
                        targetLabel:SetJustifyH("LEFT")
                        targetLabel:SetText("Target")
                        local eligibleTargets = RA.FilterRosterByClasses(roster, def.targetClasses)
                        local targetDD = RA.MakeDropdown(rowFrame, 125, function(value)
                            data.target = value
                            RA.Log("DEBUG", "%s.target = %s", def.key, value)
                            Sync.SchedulePush()
                        end)
                        targetDD:SetPoint("LEFT", targetLabel, "RIGHT", -14, -2)
                        targetDD:Refresh(data.target, eligibleTargets, true, readOnly)
                        rowFrame.targetDD = targetDD
                    end
                    if def.atype then
                        -- Aura Mastery: which resistance aura goes with it.
                        local typeLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        typeLabel:SetPoint("LEFT", playerDD, "RIGHT", -4, 2)
                        typeLabel:SetWidth(RA.TARGET_LABEL_WIDTH)
                        typeLabel:SetJustifyH("LEFT")
                        typeLabel:SetText("Aura")
                        local typeDD = RA.MakeDropdown(rowFrame, 125, function(value)
                            data.atype = value
                            RA.Log("DEBUG", "%s.atype = %s", def.key, tostring(value))
                            Sync.SchedulePush()
                            if RA.PP and RA.PP.OnBuffChanged then
                                RA.PP.OnBuffChanged()
                            end
                        end)
                        typeDD:SetPoint("LEFT", typeLabel, "RIGHT", -14, -2)
                        typeDD:Refresh(data.atype, RA.AuraTypeChoices(), true, readOnly)
                        rowFrame.typeDD = typeDD
                    end
                end

                table.insert(rows, rowFrame)
                y = y - 23
            end
        end
    end
    if currentTab ~= "GEN" then
        buffPallySyncButton:Hide()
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

-- Any rebuild of the main window also refreshes an open Preview window.
do
    local buildRowsImpl = UI.BuildRows
    function UI.BuildRows(...)
        buildRowsImpl(...)
        UI.RefreshPreview()
    end
end

local tabLabels = { ROSTER = "Roster", GEN = "General", ICC = "ICC", RS = "RS", PUG = "Pug Tools" }

local function SetTab(tab)
    if RA.TabDisabledByInstance(tab) then return end
    UI.currentTab = tab
    RaidAssignmentsDB.activeTab = tab
    RA.Log("DEBUG", "switched to tab %s", tab)
    UI.BuildRows()
end

-- Highlights the current tab and greys out the tab of the other raid while
-- inside ICC or Ruby Sanctum.
function UI.UpdateTabStates()
    for name, button in pairs(tabs) do
        if RA.TabDisabledByInstance(name) then
            button:Disable()
        else
            button:Enable()
        end
        if name == UI.currentTab then
            button:LockHighlight()
        else
            button:UnlockHighlight()
        end
    end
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
            b:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -52)
        else
            -- Chain to the previous tab; -16 overlaps the template's transparent
            -- edge padding so the tabs sit flush against each other.
            b:SetPoint("LEFT", tabs[tabNames[i-1]], "RIGHT", -16, 0)
        end
        b:SetScript("OnClick", function() SetTab(name) end)
        b:SetScript("OnEnter", function(self)
            if RA.TabDisabledByInstance(name) then
                RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
                GameTooltip:SetText(tabLabels[name] or name, 1, 1, 1)
                local lockInst = RA.LockedInstance()
                local whoIn = RA.PlayerIsRaidLeader() and "you are inside " or "the raid leader is inside "
                GameTooltip:AddLine("Disabled: " .. whoIn .. (lockInst == "ICC" and "Icecrown Citadel" or "the Ruby Sanctum") .. ".", 1, 0.35, 0.35, true)
                GameTooltip:Show()
                RA.ApplySolidTooltipStyle(GameTooltip)
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        tabs[name] = b
    end
end

-- Bottom action bar & StaticPopups
local UpdateChannelButton
do
    local announce = RA.MakeButton(frame, "Announce assignments", 165, 22, function()
        -- Announcing reports the text in the loot box, so accept (and sync) it first.
        if UI.currentTab == "PUG" and UI.pugPanel and UI.pugPanel.acceptLoot then UI.pugPanel.acceptLoot() end
        RA.SendAnnouncements()
    end)
    UI.announceButton = announce
    announce:SetPoint("BOTTOMLEFT", 18, 12)
    RA.RegisterCooldownButton(announce, "Announce assignments")
    announce:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Announce assignments", 1, 1, 1)
        if RA.AnnounceBlockedReason(UI.currentTab) then
            GameTooltip:AddLine(RA.AnnounceBlockedReason(UI.currentTab), 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.IsActive() and "Disabled in read-only mode. Only the raid leader or an assistant can edit or announce assignments in a raid." or RA.DisabledReason(), 1, 0.35, 0.35, true)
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
                local cr, cg, cb = PreviewColor()
                for i = 1, math.min(count, PREVIEW_MAX) do
                    -- Double any pipes so the tooltip doesn't read them as escape codes.
                    GameTooltip:AddLine((preview[i]:gsub("|", "||")), cr, cg, cb, true)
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
        GameTooltip:AddLine(RA.SEND_COOLDOWN .. (RA.SEND_COOLDOWN == 1 and " second" or " seconds") .. " cooldown.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    announce:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local function ClearCurrentTab()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can clear assignments in a raid.")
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
        if currentTab == "GEN" and RA.PP and RA.PP.OnBuffChanged then
            RA.PP.OnBuffChanged()
        end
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

    local channelButton = RA.MakeButton(frame, "Send to: /raid", 105, 22, function() end)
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
            RA.ReadOnlyNotice("only raid leader or assistant can change announcement settings in a raid.")
            return
        end
        SetChannel(RaidAssignmentsDB.channel == "RW" and "RAID" or "RW")
    end)
    channelButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Announcement channel", 1, 1, 1)
        GameTooltip:AddLine("Click to switch between /raid and /rw (raid warning). Posting to the raid requires raid leader or assistant; otherwise the addon operates in read-only mode.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    channelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local clear = RA.MakeButton(frame, "Clear this tab", 100, 22, function()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can clear assignments in a raid.")
            return
        end
        StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_TAB", tabLabels[UI.currentTab] or tostring(UI.currentTab))
    end)
    clear:SetPoint("LEFT", channelButton, "RIGHT", 8, 0)
    clear:SetScript("OnEnter", function(self)
        if RA.IsReadOnlyMode() then
            RA.ShowAddonTooltip(self, "ANCHOR_TOP")
            GameTooltip:SetText("Clear this tab", 1, 1, 1)
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
            return
        end
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clear this tab", 1, 1, 1)
        GameTooltip:AddLine("Tanks assigned automatically with", nil, nil, nil, false)
        GameTooltip:AddLine("/mt and /ma.", nil, nil, nil, false)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local function ClearAllTabs()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can clear assignments in a raid.")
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
        if RA.PP and RA.PP.OnBuffChanged then
            RA.PP.OnBuffChanged()
        end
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

    -- Called by the "Clear all tabs" button next to Refresh; asks for confirmation here.
    function UI.RequestClearAll()
        if RA.IsReadOnlyMode() then
            RA.ReadOnlyNotice("only raid leader or assistant can clear assignments in a raid.")
            return
        end
        StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_ALL")
    end

    local optionsButton = RA.MakeButton(frame, "Options", 65, 22, function() UI.ShowOptionsWindow() end)
    optionsButton:SetPoint("LEFT", clear, "RIGHT", 8, 0)
    UI.bottomControls = { announce, channelButton, clear }
    UI.clearButton = clear
    UI.optionsButton = optionsButton

    UpdateControlPermissions = function()
        local readOnly = RA.IsReadOnlyMode()
        local rosterTab = RA.AnnounceBlockedReason(UI.currentTab) ~= nil -- announce unavailable on this tab
        -- Refresh roster only makes sense in a raid (read-only members use it too).
        if RA.IsActive() then refresh:Enable() else refresh:Disable() end
        if UI.UpdateClearAllButton then UI.UpdateClearAllButton() end
        if rosterTab then announce:Disable() end
        if readOnly then
            announce:Disable()
            clear:Disable()
            channelButton:Disable()
            if pugPanel and pugPanel.postButton then pugPanel.postButton:Disable() end
            buffPostButton:Disable()
            buffPallySyncButton:Disable()
            if pugPanel and pugPanel.msButton then pugPanel.msButton:Disable() end
            if pugPanel and pugPanel.msPostButton then pugPanel.msPostButton:Disable() end
            if pugPanel and pugPanel.msCancelButton then pugPanel.msCancelButton:Disable() end
        else
            if RA.SendCooldownRemaining() <= 0 then
                if not rosterTab then announce:Enable() end
                if pugPanel and pugPanel.postButton then pugPanel.postButton:Enable() end
                buffPostButton:Enable()
                if UI.currentTab == "GEN" and RA.PP and RA.PP.CanPush and RA.PP.CanPush() then
                    buffPallySyncButton:Enable()
                else
                    buffPallySyncButton:Disable()
                end
                if pugPanel and pugPanel.msButton and not MS.RequestBlocked() then pugPanel.msButton:Enable() end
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
            channelButton:Enable()
        end
    end
end

local function Toggle()
    if frame:IsShown() then
        frame:Hide()
    else
        ApplyMainBorder()
        Peers.BroadcastPing("HELLO")
        if RA.IsReadOnlyMode() and Sync.GetAddonMessageChannel() then
            Sync.Send("REQ_SYNC")
        end
        UI.BuildRows()
        frame:Show()
    end
end
UI.ToggleMainWindow = Toggle -- used by the minimap button
-- Opens the main window (if closed) on the given tab; used by the widget popup.
function UI.OpenMainTab(tab, scrollKey)
    if not frame:IsShown() then Toggle() end
    SetTab(tab)
    -- Scroll to the section (or group) on that tab, when it is there.
    local target = scrollKey and UI.scrollTargets and UI.scrollTargets[scrollKey]
    if target and UI.currentTab == tab and UI.scrollFrame then
        UI.scrollFrame:SetVerticalScroll(math.max(0, target - 8))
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
    -- Only test, options, debug, log, peers, widget, minimap, resetpos and help work outside a raid.
    local needsRaid = (cmd == "channel" or cmd == "ms" or cmd == "sync" or cmd == "restore")
    if needsRaid and not RA.IsActive() then
        RA.Notice("RaidAssignments only works in raid groups: join a raid to use /ras " .. cmd .. ".")
        return
    end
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
            RA.ReadOnlyNotice("only raid leader or assistant can change channel settings in a raid.")
            return
        end
        if arg == "raid" then
            UI.SetChannel("RAID")
        elseif arg == "rw" then
            UI.SetChannel("RW")
        end
        RA.Notice("Announcements go to " .. (RaidAssignmentsDB.channel == "RW" and "/rw (raid warning)" or "/raid") .. " (raid leader/assistant only).")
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
                Sync.Send("REQ_SYNC", ch)
                RA.Notice("Requested assignment sync from raid leader/assistants.")
            else
                RA.Notice("You are not in a raid.")
            end
        else
            Sync.SchedulePush()
            RA.Notice("Pushing assignments to raid peers...")
        end
    elseif cmd == "restore" then
        local b = RaidAssignmentsDB.lastCleared
        if not RA.InRaid() then
            RA.Notice("/ras restore only works inside a raid.")
        elseif not b then
            RA.Notice("nothing to restore.")
        elseif RA.IsReadOnlyMode() then
            RA.Notice("read-only mode: only the raid leader or an assistant can restore.")
        else
            RaidAssignmentsDB.assignments = b.assignments or {}
            RaidAssignmentsDB.rosterTanks = b.rosterTanks or {}
            RaidAssignmentsDB.lootRules = b.lootRules or ""
            RaidAssignmentsDB.lastCleared = nil
            Sync.SchedulePush()
            UI.BuildRows()
            RA.Notice("restored the assignments cleared when you last joined a raid.")
        end
    elseif cmd == "widget" then
        if arg == "on" or arg == "off" then
            UI.SetWidgetEnabled(arg == "on")
            RA.Notice("widget " .. (arg == "on" and "enabled." or "disabled (/ras widget on to bring it back)."))
        elseif arg == "default" or arg == "guild" then
            -- SetLogoSet rejects "guild" (with its own notice) when the guild
            -- logo files are not present.
            if UI.SetLogoSet and UI.SetLogoSet(arg) then
                RA.Notice("widget uses the " .. arg .. " logo (same choice as the minimap button).")
            end
        else
            UI.ShowWidgetWindow()
        end
    elseif cmd == "minimap" then
        UI.MinimapCommand(arg)
    elseif cmd == "loot" then
        if RA.LootTracker and RA.LootTracker.Command then RA.LootTracker.Command(arg) else RA.Notice("Loot Tracker module did not load (LootTracker.lua missing from the addon folder that is running, or it failed to load - check BugSack).") end
    elseif cmd == "dkp" then
        if RA.DKP and RA.DKP.Command then RA.DKP.Command(arg) else RA.Notice("DKP module did not load (DKP.lua missing from the addon folder that is running, or it failed to load - check BugSack).") end
    elseif cmd == "resetpos" then
        RaidAssignmentsDB.windowPos = {}
        frame:ClearAllPoints()
        frame:SetPoint("CENTER")
        RA.Notice("saved window positions cleared (other windows reset after /reload).")
    elseif cmd == "help" then
        RA.Notice("/ras - open window; /ras options; /ras peers [list]; /ras test; /ras sync; /ras ms; /ras debug [on|off|echo]; /ras log [clear]; /ras channel [raid|rw]; /ras loot [N|on|off|clear]; /ras dkp [roster|log|player|charge|award|raid|zerosum|decay|undo|alt|ext|standby|bid|status]; /ras widget [on|off|default|guild]; /ras minimap [dark|light|default|guild]; /ras resetpos; /ras restore")
    else
        Toggle()
        RA.Notice(frame:IsShown() and "window opened." or "window closed.")
    end
end

local rosterSettleFrame = CreateFrame("Frame")
rosterSettleFrame:Hide()
local rosterSettleDelay = 0

local needJoinSync = false -- just joined a group: ask leaders/assistants for their settings

local function SyncGroupStateNow(announceJoin)
    local size = GetNumRaidMembers() or 0
    Peers.PruneByCurrentGroup(true)
    if announceJoin and size > 0 then
        Peers.BroadcastPing("HELLO")
        -- A client that just joined a raid asks the group for its current settings;
        -- read-only members always ask. Leaders/assistants holding data answer.
        if (needJoinSync or RA.IsReadOnlyMode()) and Sync.GetAddonMessageChannel() then
            Sync.Send("REQ_SYNC")
        end
        needJoinSync = false
    end
    -- The raid leader's instance decides the locked tabs for everybody.
    Sync.BroadcastInstance(announceJoin and size > 0)
    UI.UpdateTitleIndicator()
    UI.UpdateHeaderStatus()
    if UI.UpdateTestButton then UI.UpdateTestButton() end
    if MS.Refresh then MS.Refresh() end
    if UI.pugPanel and UI.pugPanel.lcUpdate then UI.pugPanel.lcUpdate() end
    if frame:IsShown() then
        ApplyMainBorder()
        UI.BuildRows()
    end
    if UI.RefreshPeersWindow then UI.RefreshPeersWindow() end
end

local instRequestPending = false -- zoned: ask the leader for its instance once settled

rosterSettleFrame:SetScript("OnUpdate", function(self, elapsed)
    rosterSettleDelay = rosterSettleDelay - elapsed
    if rosterSettleDelay <= 0 then
        self:Hide()
        if RA.InCombat() then
            -- Settle again once combat is over (same work, done once).
            RA.RunAfterCombat("settle", function()
                rosterSettleDelay = 0
                rosterSettleFrame:Show()
            end, 15)
            return
        end
        SyncGroupStateNow(false)
        if instRequestPending then
            instRequestPending = false
            if Sync.RequestInstance then Sync.RequestInstance() end
            -- Syncs sent while this client sat on the loading screen are lost;
            -- read-only members ask for the current assignments again.
            if Sync.RequestAfterLoading then Sync.RequestAfterLoading() end
        end
    end
end)

local lastGroupSize
local lastInGroup
local soloSince            -- when this player last became solo (GetTime)
local FRESH_AFTER_SOLO = 10 -- seconds solo before a join counts as a new group

-- A new group starts from a clean slate: same as "Clear all tabs" without the
-- confirmation (assignments, tanks, loot rules). Settings (channel, report
-- checkboxes, timer, window positions) are kept. The cleared data is kept for
-- one level of /ras restore. Test-mode data is separate and never touched.
local function StartFreshGroup()
    local db = RaidAssignmentsDB
    if not Sync.LocalIsEmpty() then
        db.lastCleared = {
            assignments = db.assignments,
            rosterTanks = db.rosterTanks,
            lootRules = db.lootRules,
        }
    end
    db.assignments = {}
    db.rosterTanks = {}
    db.lootRules = ""
    RA.Log("NOTE", "joined a raid: assignments, tanks and loot rules cleared (/ras restore undoes)")
end

-- Detects joining/leaving a group. Safe to call at any time (it only acts when
-- the state changed), and called before any incoming sync message is handled so
-- a join is always processed before data is exchanged. Joining (from solo) wipes
-- the data and asks the group for a copy; a group that was only being
-- re-detected (relog into the same raid, loading-screen blip) keeps everything.
local function UpdateGroupMembership()
    local inGroup = (GetNumRaidMembers() or 0) > 0 -- only raids count; a party is not a group here
    if lastInGroup == nil then
        -- First look after login/reload: this is the baseline. If we logged out
        -- grouped, a count of 0 may just be the roster not being loaded yet, so
        -- treat that as a blip rather than as being solo.
        lastInGroup = inGroup
        if inGroup then
            RaidAssignmentsDB.wasInGroup = true
        else
            soloSince = RaidAssignmentsDB.wasInGroup and GetTime() or -1000
        end
        return
    end
    if inGroup ~= lastInGroup then
        MS.ResetSession(true)
        Sync.ResetSession()
        if not inGroup then
            soloSince = GetTime()
        else
            needJoinSync = true
            if GetTime() - (soloSince or -1000) >= FRESH_AFTER_SOLO then
                StartFreshGroup()
            else
                RA.Log("NOTE", "group re-detected after a short gap; keeping saved assignments")
            end
        end
    end
    if inGroup then RaidAssignmentsDB.wasInGroup = true end
    lastInGroup = inGroup
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_LOGOUT")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:RegisterEvent("PARTY_MEMBERS_CHANGED")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("CHAT_MSG_RAID")
events:RegisterEvent("CHAT_MSG_RAID_LEADER")
events:RegisterEvent("PLAYER_DIFFICULTY_CHANGED")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
-- Addon messages are handled as they arrive, in combat too: parsing a line is
-- cheap, and handling them in arrival order means a sync is never split or
-- reordered by a fight. The expensive parts (applying a finished sync, UI
-- rebuilds) are held until after combat inside Sync. Other addons' traffic
-- (boss mods etc.) is ignored before any work is done.

local OnEvent
OnEvent = function(self, event, arg1, arg2, arg3, arg4)
    -- Every addon fires ADDON_LOADED; ignore all but this addon's own so other
    -- addons loading never triggers a group refresh / window rebuild.
    if event == "ADDON_LOADED" and arg1 ~= ADDON then return end
    if event == "ADDON_LOADED" then
        RaidAssignmentsDB = RA.CopyDefaults(RA.defaults, RaidAssignmentsDB)
        -- One-time: switch Debug on after upgrading, even if it was turned off.
        -- It can be switched off again afterwards and stays off.
        if not RaidAssignmentsDB.debugForcedOn then
            RaidAssignmentsDB.debug = true
            RaidAssignmentsDB.debugForcedOn = true
        end
        -- One-time: clear the debug log on upgrading, so tester logs start clean.
        if not RaidAssignmentsDB.debugLogClearedV0917 then
            RaidAssignmentsDB.debugLog = {}
            RaidAssignmentsDB.debugLogClearedV0917 = true
        end
        UI.currentTab = RaidAssignmentsDB.activeTab or "ICC"
        if UI.currentTab == "LK" then UI.currentTab = "ICC" end
        -- Test mode never persists: always start a session with it off and
        -- drop any leftover fake data.
        RaidAssignmentsDB.testMode = false
        RaidAssignmentsDB.testAssignments = nil
        RaidAssignmentsDB.testRosterTanks = nil
        if RaidAssignmentsDB.channel ~= "RW" then RaidAssignmentsDB.channel = "RAID" end
        ApplyMainBorder()
        RA.RestoreWindowPos(frame, "main")
        UI.UpdateTestButton()
        UI.UpdateDebugButton()
        if UpdateChannelButton then UpdateChannelButton() end
        UI.UpdateTitleIndicator()
        UI.UpdateHeaderStatus()
        -- Session header (NOTE, so it is kept even with Debug off): tells nights,
        -- reloads and tester builds apart in a saved log.
        RA.Log("NOTE", "=== session %s v%s char=%s channel=%s debug=%s ===", date("%Y-%m-%d %H:%M:%S"),
            tostring(GetAddOnMetadata(ADDON, "Version")), tostring(UnitName("player")), RaidAssignmentsDB.channel,
            RaidAssignmentsDB.debug and "on" or "off")
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Saved picks are never deleted here: announcements already skip
        -- players who are not in the group (RA.InRoster), so a login, reload
        -- or loading screen must not touch saved data. Just refresh once the
        -- roster has settled.
        UpdateGroupMembership() -- first PEW sets the baseline
        if not RA.sessionGroupLogged then
            RA.sessionGroupLogged = true
            RA.Log("NOTE", "session group: raid members=%d, leader=%s", GetNumRaidMembers() or 0,
                RA.PlayerIsRaidLeader and RA.PlayerIsRaidLeader() and "me" or "no")
        end
        instRequestPending = true -- the leader's INST may have been lost on the loading screen
        rosterSettleDelay = 2
        rosterSettleFrame:Show()
    elseif event == "PLAYER_DIFFICULTY_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" then
        if RA.InCombat() then
            RA.RunAfterCombat("zone", function() OnEvent(self, event) end, 12)
            return
        end
        UI.UpdateTitleIndicator() -- raid size/difficulty in the title bar
        -- Instance-aware tabs / info screen (its Raid line shows the difficulty):
        -- rebuild once the zone / difficulty has settled.
        rosterSettleDelay = 1
        rosterSettleFrame:Show()
    elseif event == "PLAYER_LOGOUT" then
        -- Remember whether we were grouped, so the next login can tell "back in
        -- my raid" (keep everything) from "joined a new group" (start fresh).
        if RaidAssignmentsDB then
            RaidAssignmentsDB.wasInGroup = (GetNumRaidMembers() or 0) > 0
        end
    elseif event == "CHAT_MSG_ADDON" then
        if arg1 ~= Sync.PREFIX then return end -- not ours: no work at all
        -- Group changes during combat are handled by the after-combat roster
        -- refresh; outside combat, process a join before exchanging any data.
        if not RA.InCombat() then UpdateGroupMembership() end
        Sync.HandleAddonMessage(arg1, arg2, arg3, arg4)
    elseif event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER" then
        -- arg1 = message, arg2 = sender
        if not RaidAssignmentsDB.testMode then MS.HandleChat(arg1, arg2) end
    else
        if RA.InCombat() then
            -- Roster changes during combat (joins, leaves, disconnects, rank or
            -- subgroup moves) are handled once, after combat.
            RA.RunAfterCombat("roster", function() OnEvent(self, "RAID_ROSTER_UPDATE") end, 10)
            return
        end
        local size = GetNumRaidMembers() or 0
        -- Test mode is solo-only: joining a raid switches it off.
        if RaidAssignmentsDB.testMode and GetNumRaidMembers() > 0 and UI.ForceTestModeOff then
            UI.ForceTestModeOff()
        end
        UpdateGroupMembership()
        -- Promotion to raid leader pulls the current MS list from the group.
        if GetNumRaidMembers() > 0 then
            MS.NoteLeaderState(RA.PlayerIsRaidLeader() and true or false)
        else
            MS.NoteLeaderState(nil)
        end
        -- Only a client that just joined (or reloaded into) the raid says HELLO;
        -- everyone else hears it and whispers an ACK back. Other members coming
        -- and going need no traffic from us.
        local justJoined = size > 0 and (lastGroupSize == nil or lastGroupSize == 0)
        if size ~= lastGroupSize then
            lastGroupSize = size
            RA.Log("DEBUG", "group changed (%s): size=%d", event, size)
        end
        SyncGroupStateNow(justJoined)
        rosterSettleDelay = 0.25
        rosterSettleFrame:Show()
    end
end
events:SetScript("OnEvent", OnEvent)
