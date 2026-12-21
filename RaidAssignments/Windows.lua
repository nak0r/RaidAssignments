-- RaidAssignments - Windows.lua
-- Secondary popup windows: Options, Addon Peers, and Debug Log viewer.

local ADDON, RA = ...
local UI = RA.UI
local Peers = RA.Peers

-- Options window (houses Test mode, Debug, Log, and Peers buttons)
local optionsFrame
local testButton
local debugButton
local ppAutoButton

-- Test mode can only be switched while not in a raid.
local function InRaid()
    return (GetNumRaidMembers() or 0) > 0
end

function UI.UpdateTestButton()
    if not testButton then return end
    if RaidAssignmentsDB.testMode then
        testButton:SetText("Test mode: ON")
    else
        testButton:SetText("Test mode: OFF")
    end
    if InRaid() then testButton:Disable() else testButton:Enable() end
end

-- Used when joining a raid with test mode on: switch it off automatically.
function UI.ForceTestModeOff()
    if not RaidAssignmentsDB.testMode then return end
    RaidAssignmentsDB.testMode = false
    if RA.MS.ResetSession then RA.MS.ResetSession(false) end
    UI.UpdateTestButton()
    if UI.UpdateTitleIndicator then UI.UpdateTitleIndicator() end
    if UI.BuildRows then UI.BuildRows() end
    RA.Log("INFO", "test mode switched OFF automatically (joined a raid)")
    RA.Notice("Test mode was switched off because you joined a raid.")
end

function UI.ToggleTestMode()
    if InRaid() then
        RA.Notice("Test mode can only be turned on or off while not in a raid.")
        return
    end
    RaidAssignmentsDB.testMode = not RaidAssignmentsDB.testMode
    -- Mock detections must not leak between test and live mode.
    if RA.MS.ResetSession then RA.MS.ResetSession(false) end
    if RaidAssignmentsDB.testMode then RA.SeedTestData() end
    UI.UpdateTestButton()
    if UI.UpdateTitleIndicator then UI.UpdateTitleIndicator() end
    if UI.BuildRows then UI.BuildRows() end
    RA.Log("INFO", "test mode %s", RaidAssignmentsDB.testMode and "ON" or "OFF")
    if RaidAssignmentsDB.testMode then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00RaidAssignments: Test mode enabled. Mock roster loaded; announcements print to local chat only.|r")
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00RaidAssignments: Test mode disabled. Live group roster and chat announcements restored.|r")
    end
end

function UI.UpdateDebugButton()
    if not debugButton then return end
    debugButton:SetText(RaidAssignmentsDB.debug and "Debug: ON" or "Debug: OFF")
end

function UI.SetDebug(on)
    if not on then RA.Log("INFO", "debug logging disabled") end
    RaidAssignmentsDB.debug = on and true or false
    if on then RA.Log("INFO", "debug logging enabled") end
    UI.UpdateDebugButton()
    RA.Notice("Debug logging " .. (on and "ON" or "OFF") .. ". Use /ras log or Options -> Log to view it.")
end

function UI.UpdatePPAutoButton()
    if not ppAutoButton then return end
    ppAutoButton:SetText(RaidAssignmentsDB.pallyPowerAutoSync and "PP Auto-Sync: ON" or "PP Auto-Sync: OFF")
end

function UI.TogglePPAutoSync()
    RaidAssignmentsDB.pallyPowerAutoSync = not RaidAssignmentsDB.pallyPowerAutoSync
    UI.UpdatePPAutoButton()
    local on = RaidAssignmentsDB.pallyPowerAutoSync
    RA.Log("INFO", "PallyPower auto-sync %s", on and "ON" or "OFF")
    RA.Notice("PallyPower auto-sync " .. (on and "ON (updates PallyPower when Paladin Buffs change)." or "OFF."))
    if on and RA.PP and RA.PP.OnBuffChanged then
        RA.PP.OnBuffChanged()
    end
end

function UI.ShowOptionsWindow()
    if not optionsFrame then
        optionsFrame = CreateFrame("Frame", "RaidAssignmentsOptionsFrame", UIParent)
        optionsFrame:SetWidth(240) -- narrowed to fit the heading; re-fitted below
        optionsFrame:SetHeight(264)
        optionsFrame:SetPoint("CENTER", 0, 20)
        optionsFrame:EnableMouse(true)
        optionsFrame:SetMovable(true)
        optionsFrame:RegisterForDrag("LeftButton")
        optionsFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        optionsFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "options")
        end)
        optionsFrame:Hide()
        RA.RestoreWindowPos(optionsFrame, "options")

        RA.ApplySolidBlackWindow(optionsFrame, "FULLSCREEN_DIALOG")
        optionsFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = optionsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments Options")
        -- Just wide enough for the heading plus the corner X, and for the buttons.
        optionsFrame:SetWidth(math.max(180, (heading:GetStringWidth() or 190) + 16 + 36))

        local closeX = CreateFrame("Button", nil, optionsFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        testButton = RA.MakeButton(optionsFrame, "Test mode: OFF", 140, 22, UI.ToggleTestMode)
        testButton:SetPoint("TOP", optionsFrame, "TOP", 0, -44)
        testButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Test mode", 1, 1, 1)
            GameTooltip:AddLine("Loads a 25-player mock roster and prints announcements to local chat only.", nil, nil, nil, true)
            GameTooltip:AddLine("Can only be turned on or off while not in a raid.", 1, 0.82, 0, true)
            if InRaid() then
                GameTooltip:AddLine("Unavailable: you are in a raid.", 1, 0.35, 0.35, true)
            end
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        testButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        debugButton = RA.MakeButton(optionsFrame, "Debug: OFF", 140, 22, function() UI.SetDebug(not RaidAssignmentsDB.debug) end)
        debugButton:SetPoint("TOPLEFT", testButton, "BOTTOMLEFT", 0, -4)
        debugButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Debug logging", 1, 1, 1)
            GameTooltip:AddLine("Records what the addon does (tab changes, selections, announcements, syncs, send failures) in a log you can open with the Log button. Errors are always recorded.", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        debugButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local logButton = RA.MakeButton(optionsFrame, "Log", 140, 22, function() UI.ShowLogWindow() end)
        logButton:SetPoint("TOPLEFT", debugButton, "BOTTOMLEFT", 0, -4)
        logButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Debug Log", 1, 1, 1)
            GameTooltip:AddLine("Open the scrollable, copyable debug log viewer.", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        logButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local peersOptButton = RA.MakeButton(optionsFrame, "Peers", 140, 22, function() UI.ShowPeersWindow() end)
        peersOptButton:SetPoint("TOPLEFT", logButton, "BOTTOMLEFT", 0, -4)
        peersOptButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Addon Peers", 1, 1, 1)
            GameTooltip:AddLine("View other players in your raid using RaidAssignments and their addon version.", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        peersOptButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        ppAutoButton = RA.MakeButton(optionsFrame, "PP Auto-Sync: OFF", 140, 22, UI.TogglePPAutoSync)
        local specTestButton = RA.MakeButton(optionsFrame, "Spec Tester", 140, 22, function()
            if RA.MS and RA.MS.ToggleSpecTester then RA.MS.ToggleSpecTester() end
        end)
        specTestButton:SetPoint("TOPLEFT", peersOptButton, "BOTTOMLEFT", 0, -4)
        specTestButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Spec Match Tester", 1, 1, 1)
            GameTooltip:AddLine("Type a chat message and see whether it matches a spec on your spec candidate list. Nothing is recorded or sent.", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        specTestButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        ppAutoButton:SetPoint("TOPLEFT", specTestButton, "BOTTOMLEFT", 0, -4)
        ppAutoButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("PallyPower Auto-Sync", 1, 1, 1)
            GameTooltip:AddLine("Automatically pushes Paladin Buff assignments to PallyPower whenever a blessing dropdown changes or syncs.", nil, nil, nil, true)
            local warn = RA.PP and RA.PP.InstallWarning and RA.PP.InstallWarning()
            if warn then GameTooltip:AddLine(warn, 1, 0.35, 0.35, true) end
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        ppAutoButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local widgetButton = RA.MakeButton(optionsFrame, "Widget", 140, 22, function()
            if UI.ShowWidgetWindow then UI.ShowWidgetWindow() end
        end)
        widgetButton:SetPoint("TOPLEFT", ppAutoButton, "BOTTOMLEFT", 0, -4)
        widgetButton:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Widget", 1, 1, 1)
            GameTooltip:AddLine("Settings for the on-screen logo that opens RaidAssignments: show/hide, default crown or guild SoulShatter logo, dark or light style, scale and lock.", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        widgetButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local closeOpt = RA.MakeButton(optionsFrame, "Close", 140, 22, function() optionsFrame:Hide() end)
        closeOpt:SetPoint("TOPLEFT", widgetButton, "BOTTOMLEFT", 0, -4)
    end
    UI.UpdateTestButton()
    UI.UpdateDebugButton()
    UI.UpdatePPAutoButton()
    if optionsFrame:IsShown() then
        optionsFrame:Hide()
    else
        RA.ApplySolidBlackWindow(optionsFrame, "FULLSCREEN_DIALOG")
        optionsFrame:Show()
    end
end

-- Addon Peers window (shows class-colored peer name and version; Ping Peers has cooldown)
local PING_COOLDOWN = 5
local pingCooldownEndsAt = 0
local pingButtonRef
local pingCooldownFrame = CreateFrame("Frame")
pingCooldownFrame:Hide()

local function PingCooldownRemaining()
    local r = pingCooldownEndsAt - GetTime()
    return (r > 0) and r or 0
end

local function UpdatePingButtonState()
    if not pingButtonRef then return end
    local r = PingCooldownRemaining()
    if r > 0 then
        pingButtonRef:SetText("Wait " .. math.ceil(r) .. "s")
        pingButtonRef:Disable()
    else
        pingButtonRef:SetText("Ping Peers")
        pingButtonRef:Enable()
    end
end

pingCooldownFrame:SetScript("OnUpdate", function(self)
    if PingCooldownRemaining() > 0 then
        UpdatePingButtonState()
    else
        UpdatePingButtonState()
        self:Hide()
    end
end)

local function TriggerPeerPing(quietIfCooling)
    local r = PingCooldownRemaining()
    if r > 0 then
        if not quietIfCooling then
            RA.Notice(string.format("Ping Peers cooldown: please wait %d more second(s).", math.ceil(r)))
        end
        UpdatePingButtonState()
        return false
    end
    pingCooldownEndsAt = GetTime() + PING_COOLDOWN
    UpdatePingButtonState()
    pingCooldownFrame:Show()
    Peers.BroadcastPing("HELLO")
    return true
end

local peersFrame
local peerRowWidgets = {}

function UI.RefreshPeersWindow()
    if not peersFrame or not peersFrame:IsShown() then return end
    Peers.PruneByCurrentGroup(true)

    for _, w in ipairs(peerRowWidgets) do
        w:Hide()
        w:SetParent(UIParent)
    end
    peerRowWidgets = {}

    local list = {}
    for name, info in pairs(Peers.users) do
        table.insert(list, {
            name = name,
            version = info.version or "?",
            class = info.class or Peers.DetectPlayerClassInGroup(name),
        })
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    local parent = peersFrame.scrollChild
    local y = -4
    if #list == 0 then
        local empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        empty:SetPoint("TOPLEFT", 8, y)
        empty:SetText("No other RaidAssignments users detected in your current group.")
        table.insert(peerRowWidgets, empty)
        parent:SetHeight(40)
        return
    end

    for _, p in ipairs(list) do
        local row = CreateFrame("Frame", nil, parent)
        row:SetPoint("TOPLEFT", 4, y)
        row:SetWidth(340)
        row:SetHeight(20)

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        nameFS:SetPoint("LEFT", 4, 0)
        nameFS:SetWidth(160)
        nameFS:SetJustifyH("LEFT")
        local r, g, b = RA.ClassColor(p.class)
        nameFS:SetTextColor(r, g, b)
        nameFS:SetText(p.name)

        local verFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        verFS:SetPoint("LEFT", nameFS, "RIGHT", 12, 0)
        verFS:SetWidth(120)
        verFS:SetJustifyH("LEFT")
        verFS:SetText("v" .. tostring(p.version))

        table.insert(peerRowWidgets, row)
        y = y - 22
    end
    parent:SetHeight(math.max(1, -y + 8))
end

function UI.ShowPeersWindow()
    if not peersFrame then
        peersFrame = CreateFrame("Frame", "RaidAssignmentsPeersFrame", UIParent)
        peersFrame:SetWidth(380)
        peersFrame:SetHeight(320)
        peersFrame:SetPoint("CENTER", 20, -10)
        peersFrame:EnableMouse(true)
        peersFrame:SetMovable(true)
        peersFrame:RegisterForDrag("LeftButton")
        peersFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        peersFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "peers")
        end)
        peersFrame:Hide()
        RA.RestoreWindowPos(peersFrame, "peers")

        RA.ApplySolidBlackWindow(peersFrame, "FULLSCREEN_DIALOG")
        peersFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments Peers")

        local closeX = CreateFrame("Button", nil, peersFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        local colPlayer = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        colPlayer:SetPoint("TOPLEFT", 22, -42)
        colPlayer:SetWidth(160)
        colPlayer:SetJustifyH("LEFT")
        colPlayer:SetText("Player")

        local colVer = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        colVer:SetPoint("LEFT", colPlayer, "RIGHT", 12, 0)
        colVer:SetWidth(120)
        colVer:SetJustifyH("LEFT")
        colVer:SetText("Version")

        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsPeersScrollFrame", peersFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -60)
        sf:SetPoint("BOTTOMRIGHT", -34, 48)
        local sc = CreateFrame("Frame", nil, sf)
        sc:SetWidth(320)
        sc:SetHeight(1)
        sf:SetScrollChild(sc)
        peersFrame.scrollChild = sc

        local pingBtn = RA.MakeButton(peersFrame, "Ping Peers", 95, 24, function()
            TriggerPeerPing(false)
            UI.RefreshPeersWindow()
        end)
        pingBtn:SetPoint("BOTTOMLEFT", 16, 14)
        pingBtn:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_TOP")
            GameTooltip:SetText("Ping Peers", 1, 1, 1)
            GameTooltip:AddLine("Query raid members for RaidAssignments (" .. PING_COOLDOWN .. "s cooldown).", nil, nil, nil, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
        end)
        pingBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pingButtonRef = pingBtn

        local closePeers = RA.MakeButton(peersFrame, "Close", 80, 24, function() peersFrame:Hide() end)
        closePeers:SetPoint("BOTTOMRIGHT", -16, 14)
    end
    RA.ApplySolidBlackWindow(peersFrame, "FULLSCREEN_DIALOG")
    peersFrame:Show()
    TriggerPeerPing(true)
    UpdatePingButtonState()
    UI.RefreshPeersWindow()
end

-- Scrollable, selectable log viewer.
local logFrame

function UI.RefreshLogWindow()
    if not logFrame then return end
    local lines = RA.GetDebugLog()   -- newest first
    local text = (#lines > 0) and table.concat(lines, "\n") or "(log is empty - turn Debug ON and use the addon)"
    logFrame.edit:SetText(text)
    logFrame.edit:SetHeight(math.max(250, (#lines + 1) * 14 + 20))
    logFrame.pendingScroll = true
end

function UI.ShowLogWindow()
    if not logFrame then
        logFrame = CreateFrame("Frame", "RaidAssignmentsLogFrame", UIParent)
        logFrame:SetWidth(580)
        logFrame:SetHeight(380)
        logFrame:SetPoint("CENTER", 40, -20)
        logFrame:EnableMouse(true)
        logFrame:SetMovable(true)
        logFrame:RegisterForDrag("LeftButton")
        logFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        logFrame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "log")
        end)
        logFrame:Hide()
        RA.RestoreWindowPos(logFrame, "log")

        RA.ApplySolidBlackWindow(logFrame, "FULLSCREEN_DIALOG")
        logFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = logFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments debug log")
        local closeX = CreateFrame("Button", nil, logFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)
        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsLogScrollFrame", logFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -44)
        sf:SetPoint("BOTTOMRIGHT", -34, 48)
        local edit = CreateFrame("EditBox", nil, sf)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(520)
        edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sf:SetScrollChild(edit)
        logFrame.edit = edit
        logFrame.scroll = sf
        local clearLog = RA.MakeButton(logFrame, "Clear log", 90, 24, function()
            RaidAssignmentsDB.debugLog = {}
            UI.RefreshLogWindow()
        end)
        clearLog:SetPoint("BOTTOMLEFT", 16, 14)
        local closeLog = RA.MakeButton(logFrame, "Close", 80, 24, function() logFrame:Hide() end)
        closeLog:SetPoint("BOTTOMRIGHT", -16, 14)
        local hint = logFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("LEFT", clearLog, "RIGHT", 12, 0)
        hint:SetText("Click in the text and press Ctrl+A / Ctrl+C to copy.")
        -- The newest line is at the top: scroll back up after a refresh.
        logFrame.dirtyWait = 0
        logFrame:SetScript("OnUpdate", function(self, elapsed)
            -- New lines mark the window dirty; it redraws at most 4 times a second.
            if self.dirty then
                self.dirtyWait = self.dirtyWait - elapsed
                if self.dirtyWait <= 0 then
                    self.dirty, self.dirtyWait = false, 0.25
                    UI.RefreshLogWindow()
                end
            end
            if self.pendingScroll then
                self.pendingScroll = false
                self.scroll:SetVerticalScroll(0)
            end
        end)
        RA.logHook = function()
            if logFrame:IsShown() then logFrame.dirty = true end
        end
    end
    RA.ApplySolidBlackWindow(logFrame, "FULLSCREEN_DIALOG")
    UI.RefreshLogWindow()
    logFrame:Show()
end
