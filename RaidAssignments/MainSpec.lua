-- RaidAssignments - MainSpec.lua
-- Main Spec (MS) change recorder: listens to /raid for "MS <spec>", shows
-- detections live, closes after the countdown, and lets the raid leader/assist
-- edit and finalize them with "Accept Changes".

local ADDON, RA = ...
local MS = RA.MS
local Sync = RA.Sync

local MS_MIN_SECONDS, MS_MAX_SECONDS = 10, 600
local MS_REQUEST_TEXT = "Post MS Changes in raid chat now!"
local MS_CLOSED_TEXT = "MS changes are closed."
local MS_MAX_SPEC_LETTERS = 40

local state = {
    active = false,    -- listening for chat
    closed = false,    -- timer finished; entries can be edited
    startedAt = 0,
    endsAt = 0,
    duration = 0,
    entries = {},      -- [name] = detected / edited spec text
    order = {},        -- names in order of first detection
    accepted = false,  -- current entries have been accepted
    sim = nil,         -- test-mode simulated chat
    testFinal = nil,   -- accepted snapshot while in test mode (never saved)
}

local function MSClampSeconds(n)
    n = tonumber(n) or 60
    n = math.floor(n + 0.5)
    if n < MS_MIN_SECONDS then n = MS_MIN_SECONDS end
    if n > MS_MAX_SECONDS then n = MS_MAX_SECONDS end
    return n
end

-- The accepted ("finalized") snapshot that Announce assignments reports.
local function MSFinalStore()
    if RaidAssignmentsDB.testMode then
        state.testFinal = state.testFinal or { accepted = false, list = {}, epoch = 0, updatedBy = "" }
        return state.testFinal
    end
    RaidAssignmentsDB.msFinal = RaidAssignmentsDB.msFinal or { accepted = false, list = {}, epoch = 0, updatedBy = "" }
    return RaidAssignmentsDB.msFinal
end

-- Any change to the entries means the accepted snapshot no longer matches.
local function MSInvalidate(why)
    if state.accepted or MSFinalStore().accepted then
        state.accepted = false
        MSFinalStore().accepted = false
        RA.Log("INFO", "MS entries changed (%s); Accept Changes required again", tostring(why))
    end
end

-- Words people put between "MS" and the actual spec ("ms is now frost").
local MS_FILLER = { is = true, to = true, now = true, changed = true, change = true, switching = true, switch = true }

-- Returns the spec text that follows a standalone "MS" (any case), or nil.
local function MSParse(msg)
    if type(msg) ~= "string" then return nil end
    -- Drop item links / color codes; any leftover pipe would break chat later.
    msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|", "/")
    local low = " " .. msg:lower() .. " "
    local s = low:find("[^%a%d]ms[^%a%d]")
    if not s then return nil end
    -- "ms" sits at msg[s .. s+1] (low is msg shifted by one leading space).
    local rest = RA.Trim(msg:sub(s + 2))
    local changed = true
    while changed do
        changed = false
        local stripped = rest:gsub("^[%s:%-=>,%.]+", "")
        if stripped ~= rest then rest = stripped changed = true end
        local word, remain = rest:match("^(%a+)%s+(.*)$")
        if word and MS_FILLER[word:lower()] then rest = remain changed = true end
    end
    rest = RA.Trim(rest:gsub("[%s%.,!]+$", ""))
    if rest == "" then return nil end
    if #rest > MS_MAX_SPEC_LETTERS then rest = rest:sub(1, MS_MAX_SPEC_LETTERS) end
    return rest
end

local ui = {
    frame = nil,
    timerText = nil,
    statusText = nil,
    acceptButton = nil,
    cancelButton = nil,
    scroll = nil,
    scrollChild = nil,
    emptyText = nil,
    manualAddDropdown = nil,
    rows = {},
    lastTimerSecond = nil,
}

local function MSClassMap()
    local map = {}
    for _, member in ipairs(RA.GetRoster()) do map[member.name] = member.class end
    return map
end

local function MSEditable()
    return state.closed and not RA.IsReadOnlyMode()
end

local function MSFormatTime(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function MSGetRow(i)
    local row = ui.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, ui.scrollChild)
    row:SetWidth(300)
    row:SetHeight(26)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(118)
    row.name:SetJustifyH("LEFT")
    -- InputBoxTemplate derives child names from the frame name: must be unique.
    row.edit = CreateFrame("EditBox", "RaidAssignmentsMSEdit" .. i, row, "InputBoxTemplate")
    row.edit:SetPoint("LEFT", 130, 0)
    row.edit:SetWidth(128)
    row.edit:SetHeight(20)
    row.edit:SetAutoFocus(false)
    row.edit:SetMaxLetters(MS_MAX_SPEC_LETTERS)
    row.clear = RA.MakeButton(row, "X", 24, 20, function()
        local who = row.player
        if not who or not MSEditable() then return end
        state.entries[who] = nil
        for idx, n in ipairs(state.order) do
            if n == who then table.remove(state.order, idx) break end
        end
        MSInvalidate("cleared " .. who)
        if row.edit:HasFocus() then row.edit:ClearFocus() end
        MS.Refresh()
    end)
    row.clear:SetPoint("LEFT", row.edit, "RIGHT", 6, 0)
    row.clear:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Clear this MS change", 1, 1, 1)
        GameTooltip:AddLine("Removes this raider's entry. Requires Accept Changes again.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    row.clear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEditFocusGained", function(self)
        if not MSEditable() then self:ClearFocus() end
    end)
    row.edit:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        local who = row.player
        if not who then return end
        if not MSEditable() then
            self:SetText(state.entries[who] or "")
            return
        end
        state.entries[who] = self:GetText()
        MSInvalidate("edited " .. who)
        MS.Refresh()
    end)
    ui.rows[i] = row
    return row
end

function MS.Refresh()
    if not ui.frame then return end
    local editable = MSEditable()
    local classes = MSClassMap()

    -- Timer + status text
    if state.active then
        ui.timerText:SetText("Time left: |cffffd100" .. MSFormatTime(state.endsAt - GetTime()) .. "|r")
        ui.statusText:SetText("|cffaaaaaaListening for \"MS <spec>\" in raid chat...|r")
    elseif state.closed then
        ui.timerText:SetText("|cffff5555MS changes are closed|r")
        if RA.IsReadOnlyMode() then
            ui.statusText:SetText("|cffaaaaaaRead-only: only the raid leader/assistant can edit.|r")
        elseif state.accepted then
            ui.statusText:SetText("|cff33ff33Accepted.|r Included in Announce assignments (Pug Tools).")
        else
            ui.statusText:SetText("|cffffa500Edit entries if needed, then click Accept Changes.|r")
        end
    else
        ui.timerText:SetText("No request running")
        ui.statusText:SetText("|cffaaaaaaUse Request MS Changes on the Pug Tools tab.|r")
    end

    -- Rows (one per detected raider, in order of detection)
    for i, who in ipairs(state.order) do
        local row = MSGetRow(i)
        row.player = who
        row.name:SetText(RA.ColoredNameText(who, classes[who]))
        if not row.edit:HasFocus() then
            row.edit:SetText(state.entries[who] or "")
            row.edit:SetCursorPosition(0)
        end
        row.edit:EnableMouse(editable)
        if editable then row.clear:Enable() else row.clear:Disable() end
        if not editable then row.edit:ClearFocus() end
        row.edit:SetTextColor(editable and 1 or 0.8, editable and 1 or 0.8, editable and 1 or 0.8)
        row:Show()
    end
    for i = #state.order + 1, #ui.rows do
        ui.rows[i].player = nil
        ui.rows[i]:Hide()
    end
    ui.scrollChild:SetHeight(math.max(1, #state.order * 26))
    if #state.order == 0 then
        ui.emptyText:SetText(state.active and "Nothing detected yet." or (state.closed and "No changes were detected." or ""))
        ui.emptyText:Show()
    else
        ui.emptyText:Hide()
    end

    -- Accept button: only after the timer ends, only for leader/assist, and
    -- only while the current entries are not already accepted.
    if editable and not state.accepted then
        ui.acceptButton:Enable()
    else
        ui.acceptButton:Disable()
    end
    ui.acceptButton:SetText(state.accepted and "Accepted" or "Accept Changes")

    if ui.cancelButton then
        if state.active and not RA.IsReadOnlyMode() then
            ui.cancelButton:Enable()
        else
            ui.cancelButton:Disable()
        end
    end

    if ui.manualAddDropdown and ui.manualAddDropdown.Refresh then
        ui.manualAddDropdown:Refresh(nil, RA.GetRoster(), true, not editable)
    end
end

local function MSAccept()
    if not MSEditable() then return end
    local list = {}
    for _, who in ipairs(state.order) do
        local spec = RA.Trim(state.entries[who] or "")
        if spec ~= "" then table.insert(list, { name = who, spec = spec }) end
    end
    local final = MSFinalStore()
    final.list = list
    final.accepted = true
    final.epoch = (tonumber(final.epoch) or 0) + 1
    final.updatedBy = RA.StripRealm(UnitName("player")) or ""
    state.accepted = true
    RA.Log("INFO", "MS changes accepted (%d entries, epoch=%d)", #list, final.epoch)
    RA.Notice("MS changes accepted (" .. #list .. " entr" .. (#list == 1 and "y" or "ies") .. "). Use Announce assignments on the Pug Tools tab to report them.")
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    if Sync and Sync.SchedulePush then Sync.SchedulePush() end
end

local function MSBuildWindow()
    if ui.frame then return end
    local msFrame = CreateFrame("Frame", "RaidAssignmentsMSFrame", UIParent)
    msFrame:SetWidth(340)
    msFrame:SetHeight(472)
    if RA.UI.frame then
        msFrame:SetPoint("TOPLEFT", RA.UI.frame, "TOPRIGHT", 6, 0)
    else
        msFrame:SetPoint("CENTER")
    end
    msFrame:EnableMouse(true)
    msFrame:SetMovable(true)
    msFrame:RegisterForDrag("LeftButton")
    msFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    msFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    msFrame:Hide()
    RA.ApplySolidBlackWindow(msFrame, "FULLSCREEN_DIALOG")
    msFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

    local heading = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    heading:SetPoint("TOPLEFT", 16, -14)
    heading:SetText("Main Spec Changes")

    local closeX = CreateFrame("Button", nil, msFrame, "UIPanelCloseButton")
    closeX:SetPoint("TOPRIGHT", -2, -2)

    ui.timerText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ui.timerText:SetPoint("TOPLEFT", 16, -44)

    ui.statusText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.statusText:SetPoint("TOPLEFT", 16, -68)
    ui.statusText:SetWidth(308)
    ui.statusText:SetJustifyH("LEFT")

    local hName = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hName:SetPoint("TOPLEFT", 20, -96)
    hName:SetText("Raider")
    local hSpec = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hSpec:SetPoint("TOPLEFT", 150, -96)
    hSpec:SetText("Main Spec Change")

    ui.scroll = CreateFrame("ScrollFrame", "RaidAssignmentsMSScrollFrame", msFrame, "UIPanelScrollFrameTemplate")
    ui.scroll:SetPoint("TOPLEFT", 14, -114)
    ui.scroll:SetPoint("BOTTOMRIGHT", -34, 88)
    ui.scrollChild = CreateFrame("Frame", nil, ui.scroll)
    ui.scrollChild:SetWidth(300)
    ui.scrollChild:SetHeight(1)
    ui.scroll:SetScrollChild(ui.scrollChild)

    ui.emptyText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    ui.emptyText:SetPoint("TOP", ui.scroll, "TOP", 0, -20)

    local addLabel = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    addLabel:SetPoint("BOTTOMLEFT", 20, 56)
    addLabel:SetText("Add Raider:")

    local addDD = RA.MakeDropdown(msFrame, 135, function(value)
        if not value or value == "" then return end
        if not MSEditable() then
            RA.Notice("Main spec changes can only be added after the countdown ends (and not in read-only mode).")
            if ui.manualAddDropdown and ui.manualAddDropdown.Refresh then
                ui.manualAddDropdown:Refresh(nil, RA.GetRoster(), true, not MSEditable())
            end
            return
        end
        if not state.entries[value] then
            table.insert(state.order, value)
            state.entries[value] = ""
            MSInvalidate("manually added " .. value)
            RA.Log("INFO", "MS manually added raider: %s", value)
        else
            RA.Notice(value .. " is already in the Main Spec Changes list.")
        end
        MS.Refresh()
        if ui.manualAddDropdown then
            ui.manualAddDropdown.value = nil
            UIDropDownMenu_SetText(ui.manualAddDropdown, "— unassigned —")
        end
    end)
    addDD:SetPoint("LEFT", addLabel, "RIGHT", -6, -2)
    addDD:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Add Raider to MS Changes", 1, 1, 1)
        GameTooltip:AddLine("Select a raid roster member (colored by class) to manually add them to the list, then enter their new spec.", nil, nil, nil, true)
        if not state.closed then
            GameTooltip:AddLine("Available once the countdown has ended.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    addDD:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ui.manualAddDropdown = addDD

    ui.acceptButton = RA.MakeButton(msFrame, "Accept Changes", 124, 26, MSAccept)
    ui.acceptButton:SetPoint("BOTTOMLEFT", 16, 16)
    ui.acceptButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Accept Changes", 1, 1, 1)
        GameTooltip:AddLine("Finalizes the main spec changes so Announce assignments (Pug Tools) or Post MS Changes can report them. Editing any entry afterwards requires clicking this again.", nil, nil, nil, true)
        if not state.closed then
            GameTooltip:AddLine("Available once the countdown has ended.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.acceptButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    ui.cancelButton = RA.MakeButton(msFrame, "Cancel Timer", 92, 26, function()
        MS.CancelRequest()
    end)
    ui.cancelButton:SetPoint("LEFT", ui.acceptButton, "RIGHT", 6, 0)
    ui.cancelButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Cancel Timer", 1, 1, 1)
        GameTooltip:AddLine("Stops the active MS listening countdown without posting a closing message.", nil, nil, nil, true)
        if not state.active then
            GameTooltip:AddLine("Only available while a countdown is active.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.cancelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local closeButton = RA.MakeButton(msFrame, "Close", 80, 26, function() msFrame:Hide() end)
    closeButton:SetPoint("BOTTOMRIGHT", -16, 16)

    ui.frame = msFrame
end

function MS.OpenWindow()
    MSBuildWindow()
    ui.frame:Show()
    MS.Refresh()
end

-- Chat intake -----------------------------------------------------------
local function MSRecord(sender, spec)
    if not state.entries[sender] then
        table.insert(state.order, sender)
    end
    -- A new or different spec edits the existing list and needs re-accepting.
    if state.entries[sender] ~= spec then MSInvalidate("detected " .. sender) end
    state.entries[sender] = spec
    RA.Log("DEBUG", "MS detected: %s -> %s", sender, spec)
    MS.Refresh()
end

function MS.HandleChat(msg, sender)
    if not state.active or not msg or not sender then return end
    local clean = RA.StripRealm(sender)
    if not clean then return end
    -- Never treat our own request/closing announcements as a player's MS.
    local trimmed = RA.Trim(msg):lower()
    if trimmed == MS_REQUEST_TEXT:lower() or trimmed == MS_CLOSED_TEXT:lower() then return end
    local spec = MSParse(msg)
    if spec then MSRecord(clean, spec) end
end

-- Timer -------------------------------------------------------------------
local MS_SIM = {
    { 0.10, "Frostbyte", "MS Frost" },
    { 0.20, "Aegwynn",   "ms: Holy" },
    { 0.30, "Duskfall",  "Ms - Shadow" },
    { 0.40, "Juniper",   "my ms is now Resto" },
    { 0.50, "Kestrel",   "chatting, no change here" },
    { 0.60, "Aegwynn",   "MS Ret" },
    { 0.70, "Thorn",     "ms marksmanship" },
    { 0.80, "Cinder",    "MS arcane" },
}

local msTimerFrame = CreateFrame("Frame")
msTimerFrame:Hide()

local function MSClose()
    state.active = false
    state.closed = true
    state.sim = nil
    msTimerFrame:Hide()
    RA.Log("INFO", "MS window closed with %d detected entries", #state.order)
    -- Closing message is automatic: it skips the button cooldown but still
    -- counts toward the burst limit.
    if not RA.IsReadOnlyMode() then
        RA.RecordSendTimestamp()
        RA.Deliver({ MS_CLOSED_TEXT })
    end
    RA.Notice("MS changes are closed. Review the entries and click Accept Changes.")
    MS.OpenWindow()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

msTimerFrame:SetScript("OnUpdate", function(self)
    local now = GetTime()
    if state.sim then
        local elapsed = now - state.startedAt
        for _, item in ipairs(state.sim) do
            if not item.done and elapsed >= item.at then
                item.done = true
                MS.HandleChat(item.msg, item.who)
            end
        end
    end
    if now >= state.endsAt then
        MSClose()
        return
    end
    local sec = math.ceil(state.endsAt - now)
    if sec ~= ui.lastTimerSecond then
        ui.lastTimerSecond = sec
        if ui.frame and ui.frame:IsShown() then
            ui.timerText:SetText("Time left: |cffffd100" .. MSFormatTime(state.endsAt - now) .. "|r")
        end
        local pugPanel = RA.UI.pugPanel
        if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    end
end)

function MS.StartRequest()
    if RA.IsReadOnlyMode() then
        RA.Notice("Read-only mode: only raid leader or assistant can request MS changes.")
        return
    end
    if state.active then
        RA.Notice("An MS change request is already running.")
        MS.OpenWindow()
        return
    end
    if RA.CooldownBlocked() then return end

    local pugPanel = RA.UI.pugPanel
    local box = pugPanel and pugPanel.msDuration
    local seconds = MSClampSeconds(box and box:GetText() or RaidAssignmentsDB.msDuration)
    RaidAssignmentsDB.msDuration = seconds
    if box then box:SetText(tostring(seconds)) end

    -- New request: previous detections are kept; new messages only add to or
    -- edit them. After a reload the session is empty, so rebuild it from the
    -- last accepted snapshot.
    local final = MSFinalStore()
    if #state.order == 0 and final.list and #final.list > 0 then
        state.entries, state.order = {}, {}
        for _, item in ipairs(final.list) do
            table.insert(state.order, item.name)
            state.entries[item.name] = item.spec
        end
        state.accepted = final.accepted and true or false
    end
    state.closed = false
    state.active = true
    state.duration = seconds
    state.startedAt = GetTime()
    state.endsAt = state.startedAt + seconds
    ui.lastTimerSecond = nil
    state.sim = nil
    if RaidAssignmentsDB.testMode then
        state.sim = {}
        for _, s in ipairs(MS_SIM) do
            table.insert(state.sim, { at = s[1] * seconds, who = s[2], msg = s[3] })
        end
    end
    RA.Log("INFO", "MS request started (%ds)", seconds)
    RA.StartSendCooldown()
    RA.Deliver({ MS_REQUEST_TEXT })
    msTimerFrame:Show()
    MS.OpenWindow()
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

-- Full reset of the MS session (stops a running countdown without announcing).
-- wipeSaved also drops the saved accepted list; used when joining/leaving a
-- group. Without it only the session and test data go (test mode toggle).
function MS.ResetSession(wipeSaved)
    state.active, state.closed, state.sim = false, false, nil
    state.entries, state.order, state.accepted = {}, {}, false
    state.testFinal = nil
    msTimerFrame:Hide()
    if wipeSaved then
        RaidAssignmentsDB.msFinal = { accepted = false, list = {}, epoch = 0, updatedBy = "" }
    end
    RA.Log("INFO", "MS session reset (wipeSaved=%s)", tostring(wipeSaved and true or false))
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

-- Lines for Announce assignments (Pug Tools). Only accepted data is reported.
function MS.GetReportLines()
    local lines = {}
    local final = MSFinalStore()
    if not final.accepted then return lines end
    local parts = {}
    for _, item in ipairs(final.list or {}) do
        if RA.InRoster(item.name) then
            table.insert(parts, item.name .. ": " .. (item.spec:gsub("|", "/")))
        end
    end
    local prefix = "Main Spec Changes: "
    local cur = prefix
    local first = true
    for _, part in ipairs(parts) do
        local piece = first and part or (" / " .. part)
        if #cur + #piece > 240 and not first then
            table.insert(lines, cur)
            cur = "MS Changes (cont.): " .. part
        else
            cur = cur .. piece
        end
        first = false
    end
    if not first then table.insert(lines, cur) end
    return lines
end

-- Manual clear (Clear this tab / Clear all tabs): wipes the accepted list and
-- the detections. A running countdown keeps running.
function MS.Clear()
    local final = MSFinalStore()
    final.list, final.accepted = {}, false
    final.epoch = (tonumber(final.epoch) or 0) + 1
    final.updatedBy = RA.StripRealm(UnitName("player")) or ""
    state.entries, state.order, state.accepted = {}, {}, false
    if not state.active then state.closed = false end
    RA.Log("INFO", "MS changes cleared manually (epoch=%d)", final.epoch)
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    if Sync and Sync.SchedulePush then Sync.SchedulePush() end
end

function MS.IsActive()
    return state.active and true or false
end

function MS.CancelRequest()
    if RA.IsReadOnlyMode() then
        RA.Notice("Read-only mode: only raid leader or assistant can cancel MS requests.")
        return
    end
    if not state.active then
        RA.Notice("No active MS countdown to cancel.")
        return
    end
    state.active = false
    state.closed = false
    state.sim = nil
    ui.lastTimerSecond = nil
    msTimerFrame:Hide()
    RA.Log("INFO", "MS countdown cancelled")
    RA.Notice("MS change countdown cancelled.")
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

function MS.UpdateStatusLabel(st)
    if not st then return end
    if state.active then
        st:SetText("|cffffd100Listening: " .. MSFormatTime(state.endsAt - GetTime()) .. "|r")
    elseif state.closed then
        st:SetText(state.accepted and "|cff33ff33Closed - accepted|r" or "|cffffa500Closed - needs Accept|r")
    else
        st:SetText("")
    end
end

-- Export only the finalized/accepted MS snapshot for addon sync.
function MS.ExportAcceptedSync()
    local final = MSFinalStore()
    local items = {}
    if final.accepted and type(final.list) == "table" then
        for _, entry in ipairs(final.list) do
            if type(entry) == "table" and entry.name and entry.name ~= "" then
                local cleanSpec = RA.Trim(tostring(entry.spec or "")):gsub("|", "/")
                if cleanSpec ~= "" then
                    table.insert(items, entry.name .. "\031" .. cleanSpec)
                end
            end
        end
    end
    return {
        accepted = final.accepted and true or false,
        epoch = tonumber(final.epoch) or 0,
        updatedBy = tostring(final.updatedBy or ""),
        items = items,
    }
end

-- Apply an accepted MS snapshot received from a raid leader or assistant.
function MS.ApplyAcceptedSync(payload, sender)
    if type(payload) ~= "table" then return false end
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return false end

    local final = MSFinalStore()
    local incomingEpoch = tonumber(payload.epoch) or 0
    local currentEpoch = tonumber(final.epoch) or 0
    local cleanSender = RA.StripRealm(sender) or tostring(payload.updatedBy or "")

    if incomingEpoch < currentEpoch then
        return false
    elseif incomingEpoch == currentEpoch then
        if final.accepted == (payload.accepted and true or false) then
            local prevBy = tostring(final.updatedBy or "")
            if cleanSender <= prevBy then
                return false
            end
        end
    end

    local newList = {}
    local newEntries = {}
    local newOrder = {}
    local isAccepted = payload.accepted and true or false

    if isAccepted and type(payload.items) == "table" then
        for _, packed in ipairs(payload.items) do
            local name, spec = tostring(packed):match("^([^\031]+)\031(.*)$")
            name = RA.StripRealm(RA.Trim(name or ""))
            spec = RA.Trim(spec or ""):gsub("|", "/")
            if name and name ~= "" and spec ~= "" and not newEntries[name] then
                table.insert(newList, { name = name, spec = spec })
                table.insert(newOrder, name)
                newEntries[name] = spec
            end
        end
    end

    final.list = newList
    final.accepted = isAccepted
    final.epoch = incomingEpoch
    final.updatedBy = cleanSender

    if not state.active then
        state.entries = newEntries
        state.order = newOrder
        state.accepted = isAccepted
        if isAccepted then
            state.closed = true
        end
    end

    RA.Log("INFO", "applied synced accepted MS changes from %s (epoch=%d, accepted=%s, count=%d)",
        cleanSender ~= "" and cleanSender or "?", incomingEpoch, tostring(isAccepted), #newList)

    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    return true
end
