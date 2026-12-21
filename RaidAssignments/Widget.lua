-- RaidAssignments - Widget.lua
-- Free-floating SoulShatter logo on screen, plus its settings window
-- (Options > Widget, or /ras widget).
--   Left-click: assignments popup in a raid/test mode (any rank);
--     outside a raid, the main window (same as /ras)
--   Middle-click: main window
--   Right-click: Widget settings
--   Drag: move it (unless locked)

local ADDON, RA = ...
local UI = RA.UI

local BASE_SIZE = 48
local SCALE_MIN, SCALE_MAX, SCALE_STEP = 0.5, 2.0, 0.05

local widget, settingsFrame
local popupFrame, popupScroll, popupChild, popupSub
local popupRows = {}
local popupDirty = false
local popupPlaced = false -- popup has a remembered absolute position (restored, dragged or frozen)
local popupTab = "ASSIGNMENTS" -- footer tab: "ASSIGNMENTS" (yours) or "RAID"
local popupAssignBtn, popupRaidBtn
local popupPostBtn, popupPugBtn, popupMSBtn, popupFlaskBtn -- button row under the tabs
local popupPostBtns = {} -- key -> pooled "Post ..." button shown on the Post tab
local AnchorPopup -- forward declaration: popup section is below ApplyScale
local popupAnchor -- frame the popup pops out of on first placement (widget or minimap button)

-- Intro animation: played once, the first time the widget actually appears
-- on screen in this session (see ApplyVisibility). It is not attempted until
-- the world has been entered (PLAYER_ENTERING_WORLD): starting it at
-- PLAYER_LOGIN plays it behind the reload loading screen, where the frozen
-- frame clock skips straight past it before the player can see it.
local introPlayed = false
local enteredWorld = false

local function Settings()
    RaidAssignmentsDB = RaidAssignmentsDB or {}
    if type(RaidAssignmentsDB.widget) ~= "table" then RaidAssignmentsDB.widget = {} end
    local s = RaidAssignmentsDB.widget
    if s.show == nil then s.show = true end
    if s.style ~= "light" then s.style = "dark" end
    if s.logoSet ~= "guild" then s.logoSet = "default" end
    s.scale = tonumber(s.scale) or 1
    if s.scale < SCALE_MIN then s.scale = SCALE_MIN elseif s.scale > SCALE_MAX then s.scale = SCALE_MAX end
    return s
end

local function Tip(owner, title, text)
    RA.ShowAddonTooltip(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
    GameTooltip:Show()
    RA.ApplySolidTooltipStyle(GameTooltip)
end

-- Widget ------------------------------------------------------------------

local function ApplyStyle()
    if UI.RefreshHover then UI.RefreshHover() end -- redraws the logo too
end

-- SetPoint offsets are in the frame's own scale, so a new scale would move
-- the widget. Keep its centre on the same spot on screen instead.
local function ApplyScale(newScale)
    if not widget then return end
    local oldScale = widget:GetScale()
    local cx, cy = widget:GetCenter()
    widget:SetScale(newScale)
    if cx and cy then
        widget:ClearAllPoints()
        widget:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * oldScale / newScale, cy * oldScale / newScale)
        RA.SaveWindowPos(widget, "widget")
        if AnchorPopup and popupFrame and popupFrame:IsShown() then AnchorPopup() end
    end
end

-- Shown when enabled, unless "Only show in raids" is on and the player is
-- not in a raid group (test mode does not count), or "Hide in combat" is on
-- and the player is in combat.
-- The widget is not a secure frame, so it can be hidden in combat.
local function ApplyVisibility()
    if not widget then return end
    local s = Settings()
    local inCombat = InCombatLockdown() or UnitAffectingCombat("player")
    local hide
    if UI.widgetTestActive then
        hide = false -- Test shows it regardless
    else
        hide = (not s.show)
            or (s.raidOnly and not RA.InRaid())
            or (s.hideInCombat and inCombat)
    end
    if hide then
        widget:Hide()
        if popupFrame then popupFrame:Hide() end -- the popup pops out of the widget
    else
        widget:Show()
    end
    -- First appearance this session: play the selected logo set's animation
    -- (the default crown's only one, or a random guild one), once the world
    -- has been entered so the loading screen cannot swallow it. Attempted on
    -- every visibility apply while shown until it actually starts
    -- (PlayRandomNotify says whether it did; it declines while the frame is
    -- not shown), so appearing later (raid join, enabling) still counts.
    -- The showcase test plays animations itself, so it does not consume it.
    if not hide and enteredWorld and not introPlayed and not UI.widgetTestActive then
        if UI.PlayRandomNotify and UI.PlayRandomNotify(widget) then
            introPlayed = true
        end
    end
end

-- /ras widget on|off (also used by the Enable checkbox).
function UI.SetWidgetEnabled(on)
    Settings().show = on and true or false
    ApplyVisibility()
    if UI.RefreshWidgetSettings then UI.RefreshWidgetSettings() end
end

-- Assignments popup -------------------------------------------------------
-- Left-clicking the widget (in a raid or test mode, any rank) pops this
-- small tabbed window out of the widget: Assignments shows only your own
-- assignments (your blessings and your current-raid assignments), Raid
-- shows leader/assistants/loot mode and rules on top and the current
-- raid's assignments below (only when a raid instance is detected). Under
-- the tabs a button row (leader / assistant): Post opens a Post tab with one
-- button per configured assignment (the tooltip previews the chat lines),
-- Pug Tools opens the main window on its Pug Tools tab, MS Changes opens
-- the main spec list (everyone), Only Flasks runs /of (only when the
-- OnlyFlasks addon is loaded). The first
-- placement pops out of the widget; after that the window remembers its
-- last location (drag it by the title strip to move it; /ras resetpos
-- clears the saved spot) and its chosen tab. Middle-click opens the
-- full main window; right-click opens Widget settings.
local POPUP_WIDTH = 272 -- fixed window width
local POPUP_WIDTH_NARROW = POPUP_WIDTH
local POPUP_TEXT_W = 278
local POPUP_MAX_CONTENT = 253 -- window is 353 px tall (was 530): a third shorter
local POPUP_LABEL = "|cffb8b0a0"
local POPUP_GREY = "|cff888888"
local POPUP_METHOD_NAMES = {
    group = "Group Loot", master = "Master Looter", freeforall = "Free for All",
    roundrobin = "Round Robin", needbeforegreed = "Need Before Greed",
}

-- The popup replaces the main window on left-click in a raid (any rank)
-- or in test mode (mock roster); outside a raid the main window opens.
local function PopupApplies()
    return RA.InRaid() or RaidAssignmentsDB.testMode
end

-- Pops the window out of the widget's screen side: to the widget's right
-- on the left half of the screen, to its left on the right half, extending
-- downwards from the top half and upwards from the bottom half. Only used
-- until the popup has a remembered position (see FreezePopupPosition).
AnchorPopup = function()
    local anchor = popupAnchor or widget
    if popupPlaced or not popupFrame or not anchor then return end
    if not anchor:GetCenter() then return end
    -- First placement: the popup's close button (top-right corner) sits under
    -- the logo's centre, so the logo hides it. Offsets scale with the logo's
    -- on-screen size. Once dragged, the saved spot is used instead.
    local scale = popupFrame:GetEffectiveScale()
    local aw = anchor:GetWidth() * anchor:GetEffectiveScale() / ((scale and scale > 0) and scale or 1)
    popupFrame:ClearAllPoints()
    popupFrame:SetPoint("TOPRIGHT", anchor, "CENTER", aw * 0.21, aw * 0.21)
end

-- Converts the widget-relative anchor into an absolute UIParent position
-- and saves it ("widgetPopup"), so the popup reopens where it last was
-- instead of popping out of wherever the widget is now.
local function FreezePopupPosition()
    if not popupFrame then return end
    local left, bottom = popupFrame:GetLeft(), popupFrame:GetBottom()
    local width, height = popupFrame:GetWidth(), popupFrame:GetHeight()
    if not left or not bottom or not width or not height then return end
    popupFrame:ClearAllPoints()
    popupFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, bottom + height)
    popupPlaced = true
    RA.SaveWindowPos(popupFrame, "widgetPopup")
end

-- The popup's border takes the selected logo colour (UI.SelectedLogoColor
-- in the widget's style; the inline fallback mirrors it).
local function PopupBorderColor()
    if UI.SelectedLogoColor then return UI.SelectedLogoColor(Settings().style) end
    local r, g, b
    if UI.LogoColor then r, g, b = UI.LogoColor(Settings().style) end
    if not r then
        local c = (UI.LogoSet and UI.LogoSet() == "guild") and UI.LOGO_DEFAULT_COLOR or UI.CROWN_DEFAULT_COLOR
        if c then r, g, b = c.r, c.g, c.b end
    end
    return r, g, b
end

local function ApplyPopupBorder()
    if not popupFrame then return end
    local r, g, b = PopupBorderColor()
    RA.ApplySolidBlackWindow(popupFrame, "TOOLTIP", r, g, b)
end

function UI.RefreshPopupBorder() ApplyPopupBorder() end

local function PopupText(text, y, font, indent)
    local fs = popupChild:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", 14 + (indent or 0), y)
    fs:SetWidth(math.max(120, popupChild:GetWidth() - 24 - (indent or 0))) -- follows the window width
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    popupRows[#popupRows + 1] = fs
    return fs:GetStringHeight() or 14
end

-- A line with a source and a target ("Label: Source -> Target") always
-- splits: the label goes on its own line and the rest is indented under it.
-- So does any other line that is too wide for the window (e.g. "(Shadow)"
-- wrapping to the left edge). Returns the total height used.
local popupMeasure
local function PopupWrapText(text, y)
    local label = text:match("^(.-:|r )")
    if not label then return PopupText(text, y) end
    if not text:find(" -> ", 1, true) then
        popupMeasure = popupMeasure or popupChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        popupMeasure:SetText(text)
        if popupMeasure:GetStringWidth() <= math.max(120, popupChild:GetWidth() - 24) then
            return PopupText(text, y)
        end
    end
    local h1 = PopupText((label:gsub("%s+$", "")), y)
    local h2 = PopupText(text:sub(#label + 1), y - h1, nil, 24) -- indented a bit more under the label
    return h1 + h2
end

local function PopupHeading(text, y)
    local h = PopupText("|cffffd100" .. text .. "|r", y, "GameFontNormal")
    return y - h - 7
end

-- One configured assignment as colored text, or nil when it is not
-- complete (same rule as the read-only info screen).
local function PopupAssignmentText(def, nm)
    local data = RA.GetData(def.key)
    local label = POPUP_LABEL .. (def.reportLabel or def.label) .. ":|r "
    if def.combo then
        local parts = {}
        if RA.InRoster(data.hymn) then parts[#parts + 1] = POPUP_LABEL .. "Hymn of Hope:|r " .. nm(data.hymn) end
        if RA.InRoster(data.mtt) then parts[#parts + 1] = POPUP_LABEL .. "Mana Tide:|r " .. nm(data.mtt) end
        if #parts == 0 then return nil end
        return POPUP_LABEL .. (def.reportLabel or def.label) .. ":|r\n        "
            .. table.concat(parts, "\n        ")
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

-- Same, but only when the assignment is held by `me` (the Assignments
-- tab). For combo/multi entries only my own part is shown.
local function PopupMyAssignmentText(def, me, nm)
    local data = RA.GetData(def.key)
    local label = POPUP_LABEL .. (def.reportLabel or def.label) .. ":|r "
    if def.combo then
        local parts = {}
        if data.hymn == me then parts[#parts + 1] = POPUP_LABEL .. "Hymn of Hope:|r " .. nm(me) end
        if data.mtt == me then parts[#parts + 1] = POPUP_LABEL .. "Mana Tide:|r " .. nm(me) end
        if #parts == 0 then return nil end
        return POPUP_LABEL .. (def.reportLabel or def.label) .. ":|r\n        "
            .. table.concat(parts, "\n        ")
    elseif def.multi then
        for _, slotKey in ipairs(def.slots or { "raider1", "raider2" }) do
            if data[slotKey] == me then return label .. nm(me) end
        end
        return nil
    end
    if data.player ~= me then return nil end
    return PopupAssignmentText(def, nm) -- nil when a target / type is missing
end

-- Test-mode preview: pretend to be the first mock paladin holding a
-- blessing, so the Assignments tab shows a populated "yours" list.
local function PopupTestPlayer(roster)
    for _, member in ipairs(roster) do
        if member.class == "PALADIN" then
            for _, def in ipairs(RA.definitions) do
                if def.tab == "GEN" and def.title == "Paladin Buffs" and not def.dynamic
                    and RA.GetData(def.key).player == member.name then
                    return member.name
                end
            end
        end
    end
    return roster[1] and roster[1].name
end

local POPUP_POST_ORDER = {
    "buffs", "gen_innervate", "gen_focus", "gen_aura", "gen_dsac", "gen_all",
    "icc_tanks", "ldw", "vd", "lk", "rs_tanks", "rs_disp", "rs_pal", "rs_mana",
}
local POPUP_POST_TEXT = { icc_tanks = "Post ICC Tanks", rs_tanks = "Post RS Tanks", buffs = "Post Buff Assignments" }
local POPUP_PREVIEW_MAX = 12

-- Only Flasks is shown when the OnlyFlasks addon is loaded.
local function OnlyFlasksLoaded()
    return IsAddOnLoaded and IsAddOnLoaded("OnlyFlasks") and true or false
end

-- Its slash handler (/of), looked up so the command runs directly.
local function FindOnlyFlasksHandler()
    if not SlashCmdList then return nil end
    for name, handler in pairs(SlashCmdList) do
        for i = 1, 9 do
            local slash = _G["SLASH_" .. name .. i]
            if not slash then break end
            if strlower(slash) == "/of" then return handler end
        end
    end
    return nil
end

local function PopupPostText(key)
    if POPUP_POST_TEXT[key] then return POPUP_POST_TEXT[key] end
    local g = RA.GROUPS[key]
    return g and g.postText or key
end

-- Lines the Post button would send (empty when nothing is assigned and selected).
local function PopupPostLines(key)
    local ok, lines
    if key == "buffs" then
        ok, lines = pcall(RA.MakeBuffPostLines)
    else
        ok, lines = pcall(RA.MakeGroupAnnouncement, key)
    end
    if ok and type(lines) == "table" then return lines end
    if not ok then RA.Log("ERROR", "popup post preview failed (%s): %s", tostring(key), tostring(lines)) end
    return {}
end

-- The popup sits in the TOOLTIP strata at a high frame level, so its
-- tooltips are raised above it (otherwise they draw behind the window).
local function RaisePopupTooltip()
    if not popupFrame then return end
    GameTooltip:SetFrameStrata("TOOLTIP")
    GameTooltip:SetFrameLevel((popupFrame:GetFrameLevel() or 95) + 60)
end

local function AddSimpleTip(button, title, text)
    button:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
        RaisePopupTooltip()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function GetPopupPostButton(key)
    local text = PopupPostText(key)
    local b = popupPostBtns[key]
    if not b then
        b = RA.MakeButton(popupChild, text, 200, 22, nil) -- fixed width, wide enough for "Post Buff Assignments" on one line
        b.raLabel = text
        RA.RegisterCooldownButton(b, text)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(self, mouse)
            if mouse == "RightButton" then
                -- Right-click: open this assignment's configuration tab in the main window.
                local tab = (key == "buffs") and "GEN" or (RA.GROUPS[key] and RA.GROUPS[key].tab)
                -- Scroll to the section's title on that tab (see UI.scrollTargets).
                local scrollKey = (key == "buffs" and "Paladin Buffs") or (key == "gen_all" and "General raid assignments") or key
                if tab and UI.OpenMainTab then
                    UI.OpenMainTab(tab, scrollKey) -- the popup stays open
                end
                return
            end
            if RA.IsReadOnlyMode() then
                RA.ReadOnlyNotice("only raid leader or assistant can post assignments.")
                return
            end
            if key == "buffs" then RA.PostBuffAssignments() else RA.PostGroup(key) end
        end)
        b:SetScript("OnEnter", function(self)
            RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(text, 1, 1, 1)
            local lines = PopupPostLines(key)
            local count = #lines
            if count > 0 then
                GameTooltip:AddLine("Posts " .. count .. " line" .. (count == 1 and "" or "s") .. " to chat:", nil, nil, nil, true)
                local info = ChatTypeInfo and ChatTypeInfo["RAID"]
                local cr, cg, cb = 1, 0.5, 0
                if info then cr, cg, cb = info.r, info.g, info.b end
                for i = 1, math.min(count, POPUP_PREVIEW_MAX) do
                    GameTooltip:AddLine((lines[i]:gsub("|", "||")), cr, cg, cb, true)
                end
                if count > POPUP_PREVIEW_MAX then
                    GameTooltip:AddLine("... and " .. (count - POPUP_PREVIEW_MAX) .. " more", 0.6, 0.6, 0.6)
                end
            else
                GameTooltip:AddLine("Nothing is assigned and selected here.", 0.7, 0.7, 0.7, true)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Right-click: open its tab in the main window.", 0.7, 0.7, 0.7, true)
            GameTooltip:AddLine(RA.SEND_COOLDOWN .. (RA.SEND_COOLDOWN == 1 and " second" or " seconds") .. " cooldown.", 0.7, 0.7, 0.7, true)
            GameTooltip:Show()
            RA.ApplySolidTooltipStyle(GameTooltip)
            RaisePopupTooltip()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        popupPostBtns[key] = b
    end
    return b
end

-- Lays the button row out under the tabs. Post, Pug Tools and Only Flasks
-- are for the raid leader / assistants (and test mode). Hidden buttons give
-- their room to the rest. Post sits on the tab row instead.
-- Top row: Assignments and Raid, then Post on the right. Second row: MS
-- Changes and Pug Tools, then OF (only when the OnlyFlasks addon is loaded)
-- to their right. Post, Pug Tools and OF are for the raid leader / assistants.
local function LayoutPopupButtons()
    if not popupFrame or not popupMSBtn then return end
    local leader = not RA.IsReadOnlyMode()
    local flaskShown = leader and OnlyFlasksLoaded()
    local W = POPUP_WIDTH_NARROW -- same width with or without OF; it fits beside Pug Tools
    popupFrame:SetWidth(W)
    popupChild:SetWidth(W - 38)
    popupPostBtn:ClearAllPoints()
    popupPostBtn:SetWidth(50) -- sized to its label
    popupPostBtn:SetPoint("TOPLEFT", popupFrame, "TOPLEFT", 164, -32)
    if leader then popupPostBtn:Show() else popupPostBtn:Hide() end
    popupMSBtn:ClearAllPoints()
    popupMSBtn:SetWidth(96)
    popupMSBtn:SetPoint("TOPLEFT", popupFrame, "TOPLEFT", 12, -58)
    popupMSBtn:Show()
    popupPugBtn:ClearAllPoints()
    popupPugBtn:SetWidth(74)
    popupPugBtn:SetPoint("TOPLEFT", popupFrame, "TOPLEFT", 112, -58)
    if leader then popupPugBtn:Show() else popupPugBtn:Hide() end
    popupFlaskBtn:ClearAllPoints()
    popupFlaskBtn:SetPoint("TOPLEFT", popupFrame, "TOPLEFT", 190, -58)
    if flaskShown then popupFlaskBtn:Show() else popupFlaskBtn:Hide() end
end

local function RebuildPopup()
    if not popupFrame or not popupFrame:IsShown() then return end
    if not PopupApplies() then popupFrame:Hide() return end
    popupDirty = false
    if popupTab == "POST" and RA.IsReadOnlyMode() then popupTab = "ASSIGNMENTS" end -- Post is leader / assistant only
    LayoutPopupButtons()
    if popupSub then
        if RaidAssignmentsDB.testMode then
            popupSub:SetText(POPUP_LABEL .. "[TEST PREVIEW]|r")
            popupSub:Show()
        else
            popupSub:SetText("")
            popupSub:Hide()
        end
    end
    if popupAssignBtn and popupRaidBtn then
        if popupTab == "RAID" then
            popupAssignBtn:UnlockHighlight()
            popupRaidBtn:LockHighlight()
        elseif popupTab == "POST" then
            popupAssignBtn:UnlockHighlight()
            popupRaidBtn:UnlockHighlight()
        else
            popupAssignBtn:LockHighlight()
            popupRaidBtn:UnlockHighlight()
        end
    end
    if popupPostBtn then
        if popupTab == "POST" then popupPostBtn:LockHighlight() else popupPostBtn:UnlockHighlight() end
    end
    local scroll = popupScroll:GetVerticalScroll() or 0

    for _, row in ipairs(popupRows) do
        row:Hide()
        row:SetParent(UIParent) -- a nil parent is invalid for FontStrings in 3.3.5a
    end
    popupRows = {}

    local roster = RA.GetRoster()
    RA.RefreshRosterSet(roster)
    local classByName = {}
    for _, member in ipairs(roster) do classByName[member.name] = member.class end
    local function nm(name) return RA.ColoredNameText(name, classByName[name]) end
    local me = RA.StripRealm(UnitName("player"))
    if RaidAssignmentsDB.testMode then me = PopupTestPlayer(roster) or me end

    local y = -6

    -- Grouped assignment blocks shared by both tabs: { title, lines } in
    -- first-use order. The active tab builds only its own blocks, so the
    -- window height below fits that tab's content with no dead space.
    local blocks, byTitle = {}, {}
    local function AddLine(title, line, highlight)
        if not line then return end
        local block = byTitle[title]
        if not block then
            block = { title = title, lines = {} }
            byTitle[title] = block
            blocks[#blocks + 1] = block
        end
        if highlight then block.highlight = true end
        block.lines[#block.lines + 1] = line
    end
    local function RenderBlocks(y)
        local anyLine = false
        for _, block in ipairs(blocks) do
            local titleColor = block.highlight and "|cffffd100" or POPUP_LABEL -- encounter names in gold
            y = y - PopupText(titleColor .. block.title .. "|r", y, "GameFontHighlightSmall") - 3
            for _, line in ipairs(block.lines) do
                anyLine = true
                y = y - PopupWrapText(line, y) - 2
            end
            y = y - 4
        end
        return y, anyLine
    end

    -- Tanks + current-raid assignments (the detected raid is the raid
    -- leader's instance, as on the info screen). mineOnly keeps just the
    -- lines held by `me` for the Assignments tab.
    local inst = RA.LockedInstance()
    if not inst and RaidAssignmentsDB.testMode then inst = "ICC" end -- test preview pretends ICC is detected
    local function BuildInstBlocks(mineOnly)
        if not inst then return end
        local mt, ma, third = RA.GetRosterTanks(roster)
        local function TankLine(label, name)
            -- Tanks are a raid role, not an assignment: Raid tab only.
            if RA.InRoster(name) and not mineOnly then
                AddLine("Tanks", "    " .. POPUP_LABEL .. label .. ":|r " .. nm(name))
            end
        end
        if inst == "ICC" then
            TankLine("Main Tank", mt)
            TankLine("Off Tank", ma)
        else
            TankLine("Outside Main Tank", mt)
            TankLine("Outside Adds Tank", ma)
            TankLine("Inside Main Tank", third)
        end
        for _, def in ipairs(RA.ExpandDefinitions(roster)) do
            if def.tab == inst and not def.empty then
                local line
                if mineOnly then
                    line = PopupMyAssignmentText(def, me, nm)
                else
                    line = PopupAssignmentText(def, nm)
                end
                local g = RA.GROUPS[def.group]
                if line then AddLine(def.title, "    " .. line, g and g.encounter) end
            end
        end
    end

    -- General raid assignments (Innervate, Focus Magic, Aura Mastery,
    -- Divine Sacrifice) apply in any raid, detected or not.
    local function BuildGenBlocks(mineOnly)
        for _, def in ipairs(RA.ExpandDefinitions(roster)) do
            if def.tab == "GEN" and def.title ~= "Paladin Buffs" and not def.empty then
                local line
                if mineOnly then
                    line = PopupMyAssignmentText(def, me, nm)
                else
                    line = PopupAssignmentText(def, nm)
                end
                if line then AddLine(def.title, "    " .. line) end
            end
        end
    end
    local function ClearBlocks()
        for k in pairs(byTitle) do byTitle[k] = nil end
        for i = #blocks, 1, -1 do blocks[i] = nil end
    end

    for _, pb in pairs(popupPostBtns) do pb:Hide() end
    if popupTab == "POST" then
        -- Post tab: only buttons, one per configured assignment; the
        -- tooltip shows the chat lines it would send.
        local shown = 0
        for _, key in ipairs(POPUP_POST_ORDER) do
            if #PopupPostLines(key) > 0 then
                local b = GetPopupPostButton(key)
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", popupChild, "TOPLEFT", 4, y)
                b:Show()
                if RA.SendCooldownRemaining() > 0 then b:Disable() else b:Enable() end
                y = y - 26
                shown = shown + 1
            end
        end
        if shown == 0 then
            y = y - PopupText(POPUP_GREY .. "Nothing is configured to post yet.|r", y) - 2
        end
    end

    if popupTab == "ASSIGNMENTS" then
        -- Assignments tab: only your own assignments (blessings you give
        -- plus your current-raid lines).
        y = PopupHeading("Your assignments", y)
        for _, def in ipairs(RA.definitions) do
            if def.tab == "GEN" and def.title == "Paladin Buffs" and not def.dynamic then
                local player = RA.GetData(def.key).player
                if player == me and RA.InRoster(player) then
                    AddLine("Paladin Buffs", "    " .. POPUP_LABEL .. def.label .. ":|r " .. nm(me))
                end
            end
        end
        BuildGenBlocks(true)
        BuildInstBlocks(true)
        local anyLine
        y, anyLine = RenderBlocks(y)
        if not anyLine then
            y = y - PopupText(POPUP_GREY .. "You have no assignments in this raid.|r", y) - 2
        end
        y = y - 6
    end

    if popupTab == "RAID" then
    -- Raid tab, top: leader, assistants, loot mode and rules.
    local leader, assists = nil, {}
    for i = 1, (GetNumRaidMembers() or 0) do
        local name, rank, _, _, _, fileName = GetRaidRosterInfo(i)
        if name then
            local colored = RA.ColoredNameText(RA.StripRealm(name), fileName)
            if rank == 2 then leader = colored elseif rank == 1 then assists[#assists + 1] = colored end
        end
    end
    if RaidAssignmentsDB.testMode then
        -- Preview populates leader/assistants from the seeded mock tanks/healers.
        local mt, ma = RA.GetRosterTanks(roster)
        if mt and RA.InRoster(mt) then leader = nm(mt) end
        assists = {}
        local tankStore = RA.GetTankStore()
        for _, name in ipairs({ ma, tankStore.heal1, tankStore.heal2 }) do
            if name and RA.InRoster(name) then assists[#assists + 1] = nm(name) end
        end
    end
    local method, masterLooter = RA.Loot.GetMethod()
    local lootText = POPUP_METHOD_NAMES[method or ""] or tostring(method or "unknown")
    if method == "master" and masterLooter then lootText = lootText .. " (" .. nm(masterLooter) .. ")" end

    y = y - PopupText(POPUP_LABEL .. "Leader:|r " .. (leader or "unknown"), y) - 2
    if #assists > 0 then -- no Assistants row when the raid has no assistants
        local shown = {}
        for i = 1, math.min(#assists, 4) do shown[i] = assists[i] end
        local assistText = table.concat(shown, ", ")
        if #assists > 4 then assistText = assistText .. " +" .. (#assists - 4) .. " more" end
        y = y - PopupWrapText(POPUP_LABEL .. "Assistants:|r " .. assistText, y) - 2
    end
    y = y - PopupText(POPUP_LABEL .. "Loot mode:|r " .. lootText, y) - 2
    local rules = RaidAssignmentsDB.lootRules
    if (not rules or rules == "") and RaidAssignmentsDB.testMode then rules = "MS > gear" end
    local rulesText = (rules and rules ~= "") and (rules:gsub("|", "||")) or (POPUP_GREY .. "none|r")
    y = y - PopupWrapText(POPUP_LABEL .. "Loot rules:|r " .. rulesText, y) - 2
    y = y - 8

    -- Raid tab, middle: general assignments (any raid).
    BuildGenBlocks(false)
    if #blocks > 0 then
        y = PopupHeading("General assignments", y)
        y = RenderBlocks(y)
        y = y - 6
    end
    ClearBlocks()

    -- Raid tab, below: the current raid's assignments (detected raids only).
    if inst then
        y = PopupHeading("Raid assignments — " .. inst, y)
        BuildInstBlocks(false)
        local anyLine
        y, anyLine = RenderBlocks(y)
        if not anyLine then
            y = y - PopupText(POPUP_GREY .. "No assignments configured yet.|r", y) - 2
        end
        y = y - 6
    end
    end -- RAID tab

    -- Size to the content (scrolling past the cap), then pop out of the
    -- widget (first placement) or stay at the remembered position.
    local contentH = math.max(1, -y + 8)
    popupChild:SetHeight(contentH)
    local maxContentH = math.min(POPUP_MAX_CONTENT, math.max(120, (UIParent:GetHeight() or 600) - 140))
    local visibleH = maxContentH -- fixed size on every tab; longer content scrolls
    popupFrame:SetHeight(visibleH + 100) -- heading + tab row + button row, bottom margin
    popupScroll:SetVerticalScroll(math.min(scroll, math.max(0, contentH - visibleH)))
    ApplyPopupBorder()
    AnchorPopup()
end

local function SelectPopupTab(tab)
    popupTab = (tab == "RAID" and "RAID") or (tab == "POST" and "POST") or "ASSIGNMENTS"
    Settings().popupTab = popupTab
    if popupScroll then popupScroll:SetVerticalScroll(0) end
    if popupFrame and popupFrame:IsShown() then RebuildPopup() end
end

local function CreatePopup()
    if popupFrame then return end
    local f = CreateFrame("Frame", "RaidAssignmentsWidgetPopup", UIParent)
    popupFrame = f
    f:SetWidth(POPUP_WIDTH)
    f:SetHeight(300)
    f:SetFrameStrata("TOOLTIP") -- same strata as the widget, one level below it
    f:SetFrameLevel(95)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton") -- drag by the title strip; the spot is remembered
    popupPlaced = RA.RestoreWindowPos(f, "widgetPopup") and true or false
    popupTab = (Settings().popupTab == "RAID") and "RAID" or "ASSIGNMENTS"
    f:Hide()
    ApplyPopupBorder()
    f:HookScript("OnShow", function(self) ApplyPopupBorder() end)
    tinsert(UISpecialFrames, "RaidAssignmentsWidgetPopup") -- Escape closes it

    local heading = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    heading:SetPoint("TOPLEFT", 14, -10)
    heading:SetText("RaidAssignments")
    local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    popupSub = sub
    sub:SetPoint("LEFT", heading, "RIGHT", 8, -1)
    sub:SetText("")
    local closeX = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeX:SetPoint("TOPRIGHT", -2, -2)

    popupScroll = CreateFrame("ScrollFrame", "RaidAssignmentsWidgetPopupScroll", f, "UIPanelScrollFrameTemplate")
    popupScroll:SetPoint("TOPLEFT", 10, -88) -- below the tab row and button row
    popupScroll:SetPoint("BOTTOMRIGHT", -28, 12) -- scrollbar gutter
    popupChild = CreateFrame("Frame", nil, popupScroll)
    popupChild:SetWidth(POPUP_WIDTH - 38)
    popupChild:SetHeight(1)
    popupScroll:SetScrollChild(popupChild)

    -- Top button row, directly under the RaidAssignments heading.
    popupAssignBtn = RA.MakeButton(f, "Assignments", 88, 22, function() SelectPopupTab("ASSIGNMENTS") end)
    popupAssignBtn:SetPoint("TOPLEFT", 12, -32)
    popupRaidBtn = RA.MakeButton(f, "Raid", 56, 22, function() SelectPopupTab("RAID") end)
    popupRaidBtn:SetPoint("TOPLEFT", 104, -32)

    -- Button row under the tabs (positions set by LayoutPopupButtons).
    popupPostBtn = RA.MakeButton(f, "Post", 50, 22, function() SelectPopupTab("POST") end)
    AddSimpleTip(popupPostBtn, "Post assignments", "Opens a tab with a button for each configured assignment. Hover a button to preview what it posts to chat.")

    popupPostBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 164, -32) -- tab row, right of Raid

    popupPugBtn = RA.MakeButton(f, "Pug Tools", 70, 22, function()
        f:Hide() -- behind the popup (TOOLTIP strata) the main window would be covered
        if UI.OpenMainTab then UI.OpenMainTab("PUG") end
    end)
    AddSimpleTip(popupPugBtn, "Pug Tools", "Open the main window on the Pug Tools tab.")

    popupMSBtn = RA.MakeButton(f, "MS Changes", 96, 22, function()
        f:Hide() -- behind the popup (TOOLTIP strata) the MS window would be covered
        if RA.MS and RA.MS.OpenWindow then RA.MS.OpenWindow() end
    end)
    AddSimpleTip(popupMSBtn, "Main spec changes", "Open the current main spec change list.")

    popupFlaskBtn = RA.MakeButton(f, "OF", 30, 22, function()
        f:Hide()
        local handler = FindOnlyFlasksHandler()
        if handler then
            handler("")
        elseif DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox then
            local eb = DEFAULT_CHAT_FRAME.editBox -- fall back to typing /of into chat
            eb:SetText("/of")
            ChatEdit_SendText(eb, 0)
        end
    end)
    AddSimpleTip(popupFlaskBtn, "Only Flasks", "Open Only Flasks (/of).")
    popupFlaskBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 218, -32) -- tab row, right of Post
    LayoutPopupButtons()

    f:SetScript("OnDragStart", function(self)
        if not popupPlaced then FreezePopupPosition() end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        popupPlaced = true
        RA.SaveWindowPos(self, "widgetPopup")
    end)
    f:SetScript("OnHide", function()
        if not popupPlaced then FreezePopupPosition() end
    end)
    f:SetScript("OnShow", function() popupDirty = true end)
    f:SetScript("OnUpdate", function() if popupDirty then RebuildPopup() end end)
end

local function TogglePopup(anchor)
    if anchor then popupAnchor = anchor end
    CreatePopup()
    if popupFrame:IsShown() then
        popupFrame:Hide()
    elseif PopupApplies() then
        popupFrame:Show()
        RebuildPopup()
    end
end

-- anchor: the frame to pop out of the first time (before a position is
-- remembered); the minimap button passes itself, nil keeps the last one.
function UI.ToggleWidgetPopup(anchor) TogglePopup(anchor) end
function UI.WidgetPopupApplies() return PopupApplies() end
function UI.HideWidgetPopup()
    if popupFrame and popupFrame:IsShown() then popupFrame:Hide() end
end

-- Keeps an open popup current (synced assignments, roster and loot-mode
-- changes); closes it outside a raid when test mode is off.
function UI.RefreshWidgetPopup()
    if not popupFrame or not popupFrame:IsShown() then return end
    if not PopupApplies() then
        popupFrame:Hide()
    else
        popupDirty = true
    end
end

local function CreateWidget()
    if widget then return end
    local s = Settings()
    widget = CreateFrame("Button", "RaidAssignmentsWidget", UIParent)
    widget:SetWidth(BASE_SIZE)
    widget:SetHeight(BASE_SIZE)
    -- Always on top: TOOLTIP is the highest strata (above windows, the world
    -- map and dialogs), and a high level keeps it over other TOOLTIP frames.
    widget:SetFrameStrata("TOOLTIP")
    widget:SetFrameLevel(100)
    widget:SetToplevel(true)
    widget:SetClampedToScreen(true)
    widget:SetMovable(true)
    widget:EnableMouse(true)
    widget:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    widget:RegisterForDrag("LeftButton")
    widget:SetScale(s.scale)
    widget:SetPoint("CENTER", UIParent, "CENTER", 0, 0) -- first start: middle of the screen
    RA.RestoreWindowPos(widget, "widget")

    local icon = widget:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    widget.icon = icon

    widget:SetScript("OnClick", function(self, mouse)
        GameTooltip:Hide()
        if mouse == "MiddleButton" then
            if popupFrame and popupFrame:IsShown() then popupFrame:Hide() end
            if UI.ToggleMainWindow then UI.ToggleMainWindow() end
        elseif mouse == "RightButton" then
            UI.ShowWidgetWindow()
        elseif PopupApplies() then
            TogglePopup(self) -- assignments popup in a raid/test mode (any rank); main window otherwise
        elseif UI.ToggleMainWindow then
            if popupFrame and popupFrame:IsShown() then popupFrame:Hide() end
            UI.ToggleMainWindow()
        end
    end)
    widget:SetScript("OnDragStart", function(self)
        if Settings().locked then return end
        GameTooltip:Hide()
        self:StartMoving()
    end)
    widget:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        RA.SaveWindowPos(self, "widget")
        if popupFrame and popupFrame:IsShown() then AnchorPopup() end
    end)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("RaidAssignments", 1, 0.82, 0)
        GameTooltip:AddLine("Made for <SoulShatter>", 0.9, 0.1, 0.1)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Left-click", PopupApplies() and "Assignments popup" or "Open / close", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Right-click", "Widget settings", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Middle-click", "Open / close", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:AddDoubleLine("Drag", Settings().locked and "Locked" or "Move", 1, 1, 1, 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Hover/press effect. Must come after the SetScript calls above: it hooks
    -- OnEnter/OnLeave/OnMouseDown/OnMouseUp, and a later SetScript would
    -- replace the hooks.
    UI.AttachHover(widget, BASE_SIZE, function() return Settings().style end)
    UI.AttachNotify(widget)

    ApplyStyle()
    ApplyVisibility()
end

-- For WidgetTest.lua. Defined here, after CreateWidget: a local function
-- only exists below its definition.
function UI.ApplyWidgetVisibility() ApplyVisibility() end
function UI.GetWidget() CreateWidget() return widget end

-- Settings window -----------------------------------------------------------

local showCheck, lockCheck, raidCheck, combatCheck, minimapCheck, styleButtons, scaleSlider, hoverRadios, logoSetRadios, styleLabel
local colorRows = {} -- ["logo"|"glow"] = { radios = {mode = radio}, swatch, label, title }

-- Which saved fields each colour row edits.
local COLOR_KEYS = {
    logo = { mode = "logoMode", custom = "logoColor", default = function() return UI.LOGO_DEFAULT_COLOR end },
    glow = { mode = "glowMode", custom = "color", default = function() return UI.HOVER_DEFAULT_COLOR end },
    border = { mode = "borderMode", custom = "borderColor", default = function() return { r = 0.65, g = 0.55, b = 0.32 } end,
        modes = { { "logo", "Logo", 22 }, { "class", "Class", 98 }, { "custom", "Custom", 170 } } },
}

local function RefreshSettings()
    if not settingsFrame then return end
    local s = Settings()
    showCheck:SetChecked(s.show)
    lockCheck:SetChecked(s.locked)
    raidCheck:SetChecked(s.raidOnly)
    combatCheck:SetChecked(s.hideInCombat)
    minimapCheck:SetChecked(UI.IsMinimapShown and UI.IsMinimapShown())
    local logoSet = UI.LogoSet()
    local guildUnavailable = not UI.GuildFilesAvailable()
    for set, r in pairs(logoSetRadios) do
        r:SetChecked(logoSet == set)
        r:SetAlpha((set == "guild" and guildUnavailable) and 0.4 or 1)
    end
    -- The crown has no dark/light variant: grey the Style row out (the saved
    -- pick is kept for when the guild logo is selected again).
    local styleOff = (logoSet == "default")
    if styleLabel then styleLabel:SetAlpha(styleOff and 0.4 or 1) end
    for style, b in pairs(styleButtons) do
        b.check:SetChecked(s.style == style)
        b.border:SetVertexColor(s.style == style and 1 or 0.4, s.style == style and 0.82 or 0.4, s.style == style and 0 or 0.4)
        UI.ApplyLogoTo(b.icon, b.text, style) -- previews follow the logo colour
        local a = styleOff and 0.35 or 1
        b:SetAlpha(a)
        b.check:SetAlpha(a)
        if b.label then b.label:SetAlpha(a) end
    end
    scaleSlider:SetValue(s.scale)
    local h = UI.HoverSettings()
    for effect, r in pairs(hoverRadios) do r:SetChecked(h.hover == effect) end
    for key, row in pairs(colorRows) do
        local k = COLOR_KEYS[key]
        local mode = h[k.mode]
        for m, r in pairs(row.radios) do r:SetChecked(mode == m) end
        local c = h[k.custom]
        row.swatch.color:SetTexture(c.r, c.g, c.b)
        -- The glow colour does nothing when the hover effect is None.
        local off = (key == "glow" and h.hover == "none")
        local a = off and 0.4 or 1
        row.title:SetAlpha(a)
        row.swatch:SetAlpha(a)
        for _, r in pairs(row.radios) do r:SetAlpha(a) end
    end
end

local function SetHover(effect)
    UI.HoverSettings().hover = effect
    RefreshSettings()
    UI.RefreshHover(true)
end

local function RefreshBordersNow()
    if RA.RefreshAllWindowBorders then RA.RefreshAllWindowBorders() end
end

local function SetColorMode(key, mode)
    UI.HoverSettings()[COLOR_KEYS[key].mode] = mode
    RefreshSettings()
    UI.RefreshHover(key == "glow")
    RefreshBordersNow() -- borders follow the logo colour immediately, like the logo itself
end

local function SetCustomColor(key, r, g, b)
    local h = UI.HoverSettings()
    local k = COLOR_KEYS[key]
    local c = h[k.custom]
    c.r, c.g, c.b = r, g, b
    h[k.mode] = "custom"
    RefreshSettings()
    UI.RefreshHover(key == "glow")
    RefreshBordersNow()
end

-- The picker's func does not fire continuously while dragging in 3.3.5a,
-- so a hooked OnUpdate applies the dragged colour (and its border/logo
-- refresh) live. Installed once; pickerKey tracks the row being picked.
local pickerKey = nil
local pickerHooked = false

-- Opens Blizzard's colour picker for one colour row. Picking a colour
-- switches that row to Custom; Cancel restores the colour and mode it had.
local function OpenColorPicker(key)
    local h = UI.HoverSettings()
    local k = COLOR_KEYS[key]
    local c = h[k.custom]
    local old = { r = c.r, g = c.g, b = c.b, mode = h[k.mode] }
    ColorPickerFrame:Hide()
    ColorPickerFrame.hasOpacity = false
    ColorPickerFrame.opacityFunc = nil
    ColorPickerFrame.previousValues = old
    ColorPickerFrame.func = function() SetCustomColor(key, ColorPickerFrame:GetColorRGB()) end
    ColorPickerFrame.cancelFunc = function()
        SetCustomColor(key, old.r, old.g, old.b)
        SetColorMode(key, old.mode)
    end
    if not pickerHooked then
        pickerHooked = true
        ColorPickerFrame:HookScript("OnUpdate", function(self)
            if not pickerKey then return end
            local r, g, b = self:GetColorRGB()
            local cur = UI.HoverSettings()[COLOR_KEYS[pickerKey].custom]
            if math.abs((cur.r or 0) - r) > 0.001 or math.abs((cur.g or 0) - g) > 0.001
                or math.abs((cur.b or 0) - b) > 0.001 then
                SetCustomColor(pickerKey, r, g, b)
            end
        end)
        ColorPickerFrame:HookScript("OnHide", function() pickerKey = nil end)
    end
    pickerKey = key
    ColorPickerFrame:SetColorRGB(c.r, c.g, c.b)
    ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG")
    ColorPickerFrame:SetFrameLevel(settingsFrame:GetFrameLevel() + 20)
    ShowUIPanel(ColorPickerFrame)
end

local function MakeRadio(parent, label, x, y, onClick, tipTitle, tipText)
    local r = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
    r:SetPoint("TOPLEFT", x, y)
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", r, "RIGHT", 3, 1)
    fs:SetText(label)
    r:SetHitRectInsets(0, -(fs:GetStringWidth() + 6), 0, 0) -- label is clickable too
    r:SetScript("OnClick", onClick)
    if tipTitle then
        r:SetScript("OnEnter", function(self) Tip(self, tipTitle, tipText) end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return r
end

-- "Title" label, then mode radios (Default / Class / Custom, or the row's
-- own modes from COLOR_KEYS) and a colour swatch.
local function MakeColorRow(parent, key, title, y, tips)
    local row = { radios = {} }
    local t = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", 18, y)
    t:SetText(title)
    row.title = t
    local modes = COLOR_KEYS[key].modes or { { "default", "Default", 22 }, { "class", "Class", 98 }, { "custom", "Custom", 170 } }
    for _, m in ipairs(modes) do
        local mode, label, x = m[1], m[2], m[3]
        row.radios[mode] = MakeRadio(parent, label, x, y - 20, function() SetColorMode(key, mode) end, label, tips[mode])
    end
    local sw = CreateFrame("Button", nil, parent)
    sw:SetWidth(18)
    sw:SetHeight(18)
    sw:SetPoint("TOPLEFT", 240, y - 19)
    local border = sw:CreateTexture(nil, "BACKGROUND")
    border:SetTexture(0.8, 0.8, 0.8, 1)
    border:SetAllPoints()
    local fill = sw:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", 2, -2)
    fill:SetPoint("BOTTOMRIGHT", -2, 2)
    sw.color = fill
    sw:SetScript("OnClick", function() OpenColorPicker(key) end)
    sw:SetScript("OnEnter", function(self) Tip(self, title, "Click to pick a custom colour.") end)
    sw:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.swatch = sw
    colorRows[key] = row
end

function UI.RefreshWidgetSettings() RefreshSettings() end

local function SetStyle(style)
    Settings().style = style
    ApplyStyle()
    RefreshSettings()
end

local function SetLogoSet(set)
    if UI.SetLogoSet then UI.SetLogoSet(set) end -- redraws logos + refreshes this window
end

local function MakeCheck(parent, label, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetWidth(24)
    cb:SetHeight(24)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 2, 1)
    fs:SetText(label)
    cb.label = fs
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

-- A clickable logo preview with a radio-style check under it.
local function MakeStyleButton(parent, style, label)
    local b = CreateFrame("Button", nil, parent)
    b:SetWidth(56)
    b:SetHeight(56)
    local border = b:CreateTexture(nil, "BACKGROUND")
    border:SetTexture("Interface\\Buttons\\WHITE8X8")
    border:SetPoint("TOPLEFT", -2, 2)
    border:SetPoint("BOTTOMRIGHT", 2, -2)
    b.border = border
    local bg = b:CreateTexture(nil, "BORDER")
    bg:SetTexture(0.12, 0.12, 0.12, 1)
    bg:SetAllPoints()
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", 4, -4)
    icon:SetPoint("BOTTOMRIGHT", -4, 4)
    b.icon = icon
    local text = b:CreateTexture(nil, "OVERLAY")
    text:SetAllPoints(icon)
    b.text = text
    UI.ApplyLogoTo(icon, text, style)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetTexture(1, 1, 1, 0.12)
    hl:SetAllPoints()
    b:SetScript("OnClick", function() SetStyle(style) end)

    local check = CreateFrame("CheckButton", nil, parent, "UIRadioButtonTemplate")
    check:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -6)
    check:SetScript("OnClick", function() SetStyle(style) end)
    local fs = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", check, "RIGHT", 3, 1)
    fs:SetText(label)
    b.check = check
    b.label = fs
    return b
end

function UI.ShowWidgetWindow()
    CreateWidget()
    if not settingsFrame then
        local f = CreateFrame("Frame", "RaidAssignmentsWidgetFrame", UIParent)
        settingsFrame = f
        f:SetWidth(270)
        f:SetHeight(434)
        f:SetPoint("CENTER", 0, 20)
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", function(self) self:StartMoving() end)
        f:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "widgetSettings")
        end)
        f:Hide()
        RA.RestoreWindowPos(f, "widgetSettings")
        RA.ApplySolidBlackWindow(f, "FULLSCREEN_DIALOG")
        f:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)
        tinsert(UISpecialFrames, "RaidAssignmentsWidgetFrame") -- Escape closes it

        local heading = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("Widget")
        local closeX = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        -- Tabs: Widget (toggles, scale, logo set, style) and Colours (the
        -- colour rows and hover effect). The window resizes per tab; the
        -- chosen tab is remembered in the widget settings.
        local tab1 = CreateFrame("Frame", nil, f)
        tab1:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        tab1:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        tab1:EnableMouse(false)
        local tab2 = CreateFrame("Frame", nil, f)
        tab2:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
        tab2:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
        tab2:EnableMouse(false)

        local tabButtons = {}
        local function SelectSettingsTab(tab)
            tab = (tab == "COLOURS") and "COLOURS" or "WIDGET"
            Settings().settingsTab = tab
            if tab == "COLOURS" then
                tab1:Hide()
                tab2:Show()
                f:SetHeight(334)
            else
                tab2:Hide()
                tab1:Show()
                f:SetHeight(434)
            end
            for key, b in pairs(tabButtons) do
                if key == tab then b:LockHighlight() else b:UnlockHighlight() end
            end
        end
        tabButtons.WIDGET = RA.MakeButton(f, "Widget", 76, 22, function() SelectSettingsTab("WIDGET") end)
        tabButtons.WIDGET:SetPoint("TOPLEFT", 16, -40)
        tabButtons.COLOURS = RA.MakeButton(f, "Colours", 76, 22, function() SelectSettingsTab("COLOURS") end)
        tabButtons.COLOURS:SetPoint("TOPLEFT", 96, -40)

        showCheck = MakeCheck(tab1, "Enable widget", function(on) UI.SetWidgetEnabled(on) end)
        showCheck:SetPoint("TOPLEFT", 16, -70)
        showCheck:SetScript("OnEnter", function(self) Tip(self, "Enable widget", "Shows the SoulShatter logo on screen. Left-click it for the assignments popup in a raid (main window outside one), middle-click for the main window. Off hides it completely (/ras widget on|off also works).") end)
        showCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

        lockCheck = MakeCheck(tab1, "Lock position", function(on) Settings().locked = on end)
        lockCheck:SetPoint("TOPLEFT", showCheck, "BOTTOMLEFT", 0, 0)
        lockCheck:SetScript("OnEnter", function(self) Tip(self, "Lock position", "Stops the widget from being dragged by accident.") end)
        lockCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

        raidCheck = MakeCheck(tab1, "Only show in raids", function(on)
            Settings().raidOnly = on
            ApplyVisibility()
        end)
        raidCheck:SetPoint("TOPLEFT", lockCheck, "BOTTOMLEFT", 0, 0)
        raidCheck:SetScript("OnEnter", function(self) Tip(self, "Only show in raids", "Shows the widget only while you are in a raid group. Untick to show it everywhere.") end)
        raidCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

        combatCheck = MakeCheck(tab1, "Hide in combat", function(on)
            Settings().hideInCombat = on
            ApplyVisibility()
        end)
        combatCheck:SetPoint("TOPLEFT", raidCheck, "BOTTOMLEFT", 0, 0)
        combatCheck:SetScript("OnEnter", function(self) Tip(self, "Hide in combat", "Hides the widget as soon as you enter combat and brings it back when combat ends.") end)
        combatCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

        minimapCheck = MakeCheck(tab1, "Show minimap button", function(on)
            if UI.SetMinimapShown then UI.SetMinimapShown(on) end
        end)
        minimapCheck:SetPoint("TOPLEFT", combatCheck, "BOTTOMLEFT", 0, 0)
        minimapCheck:SetScript("OnEnter", function(self) Tip(self, "Show minimap button", "The SoulShatter logo button on the edge of the minimap. Works on its own, whether the widget is on or off (/ras minimap also toggles it).") end)
        minimapCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local logoSetLabel = tab1:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        logoSetLabel:SetPoint("TOPLEFT", 18, -246)
        logoSetLabel:SetText("Logo")

        logoSetRadios = {
            default = MakeRadio(tab1, "Default", 64, -244, function() SetLogoSet("default") end,
                "Default", "The crown logo. Its one animation (the crown takeover) plays when the widget first appears and when this logo is picked; the Test button below replays it. It has no dark/light variant, so Style below does not apply to it. Used by the widget and the minimap button."),
            guild = MakeRadio(tab1, "Guild", 150, -244, function() SetLogoSet("guild") end,
                "Guild", "The SoulShatter logo in the dark or light style below. A random one of its three animations (Streak, Neon write-on, Ember ignite) plays when the widget first appears and each time this logo is picked; the Test button below showcases them. Used by the widget and the minimap button."),
        }
        -- The Guild tooltip explains itself when the files are missing.
        logoSetRadios.guild:SetScript("OnEnter", function(self)
            if not UI.GuildFilesAvailable() then
                Tip(self, "Guild", "Disabled: the guild logo files were not found in img\\guild. Restore them and /reload to re-enable this option.")
            else
                Tip(self, "Guild", "The SoulShatter logo in the dark or light style below. A random one of its three animations (Streak, Neon write-on, Ember ignite) plays when the widget first appears and each time this logo is picked; the Test button below showcases them. Used by the widget and the minimap button.")
            end
        end)

        styleLabel = tab1:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        styleLabel:SetPoint("TOPLEFT", 18, -276)
        styleLabel:SetText("Style")

        styleButtons = {
            dark = MakeStyleButton(tab1, "dark", "Dark"),
            light = MakeStyleButton(tab1, "light", "Light"),
        }
        styleButtons.dark:SetPoint("TOPLEFT", 67, -296)
        styleButtons.light:SetPoint("TOPLEFT", 147, -296)

        MakeColorRow(tab2, "logo", "Logo colour", -72, {
            default = "The logo's own colour (frost blue on the crown, red lettering on the guild logo).",
            class = "Your character's class colour. On the guild light logo, pale class colours (Priest, Rogue) are darkened so the lettering stays readable.",
            custom = "The colour from the swatch on the right. Click the swatch to pick one.",
        })

        MakeColorRow(tab2, "glow", "Glow colour", -116, {
            default = "The logo set's own accent colour: frost blue on the default crown, SoulShatter red on the guild logo.",
            class = "Your character's class colour.",
            custom = "The colour from the swatch on the right. Click the swatch to pick one.",
        })

        MakeColorRow(tab2, "border", "Window border colour", -160, {
            logo = "The selected logo colour (the same colour the logo lettering/ring uses above).",
            class = "Your character's class colour.",
            custom = "The colour from the swatch on the right. Click the swatch to pick one.",
        })

        local scaleLabel = tab1:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        scaleLabel:SetPoint("TOPLEFT", 18, -214)
        scaleLabel:SetText("Scale")

        scaleSlider = CreateFrame("Slider", "RaidAssignmentsWidgetScaleSlider", tab1, "OptionsSliderTemplate")
        scaleSlider:SetWidth(180)
        scaleSlider:SetPoint("TOPLEFT", 70, -212)
        scaleSlider:SetMinMaxValues(SCALE_MIN, SCALE_MAX)
        scaleSlider:SetValueStep(SCALE_STEP)
        _G[scaleSlider:GetName() .. "Low"]:SetText(math.floor(SCALE_MIN * 100) .. "%")
        _G[scaleSlider:GetName() .. "High"]:SetText(math.floor(SCALE_MAX * 100) .. "%")
        local valueText = _G[scaleSlider:GetName() .. "Text"] -- template puts the % above the thumb
        scaleSlider:SetScript("OnValueChanged", function(self, value)
            value = math.floor(value / SCALE_STEP + 0.5) * SCALE_STEP
            valueText:SetText(string.format("%d%%", value * 100 + 0.5))
            if math.abs(value - Settings().scale) > 0.001 then
                Settings().scale = value
                ApplyScale(value)
            end
        end)

        local hoverLabel = tab2:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        hoverLabel:SetPoint("TOPLEFT", 18, -212)
        hoverLabel:SetText("Hover effect")

        local hoverTips = {
            glow = "A soft halo behind the logo, in the glow colour.",
            brighten = "Lifts the logo face towards the glow colour (on the guild light logo, tints the white face instead).",
            grow = "The logo grows 10% with a softer halo in the glow colour.",
            none = "No hover effect. The tooltip still shows.",
        }
        hoverRadios = {}
        for i, effect in ipairs(UI.HOVER_EFFECTS) do
            local r = CreateFrame("CheckButton", nil, tab2, "UIRadioButtonTemplate")
            local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
            r:SetPoint("TOPLEFT", 22 + col * 104, -234 - row * 24)
            local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            fs:SetPoint("LEFT", r, "RIGHT", 3, 1)
            fs:SetText(UI.HOVER_LABELS[effect])
            r:SetHitRectInsets(0, -(fs:GetStringWidth() + 6), 0, 0) -- label is clickable too
            r:SetScript("OnClick", function() SetHover(effect) end)
            r:SetScript("OnEnter", function(self) Tip(self, UI.HOVER_LABELS[effect], hoverTips[effect]) end)
            r:SetScript("OnLeave", function() GameTooltip:Hide() end)
            hoverRadios[effect] = r
        end

        local resetButton = RA.MakeButton(f, "Reset", 76, 24, function()
            local s = Settings()
            s.scale = 1
            s.locked = false
            s.show = true
            widget:SetScale(1)
            widget:ClearAllPoints()
            widget:SetPoint("CENTER", UIParent, "CENTER", 0, 0) -- first start: middle of the screen
            RA.SaveWindowPos(widget, "widget")
            ApplyVisibility()
            RefreshSettings()
        end)
        resetButton:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -44, 14)
        resetButton:SetScript("OnEnter", function(self) Tip(self, "Reset", "Shows the widget, unlocks it, sets the scale to 100% and moves it back to just below the centre of the screen. Keeps the style.") end)
        resetButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local testButton = RA.MakeButton(f, "Test", 76, 24, function() UI.ToggleWidgetTest() end)
        testButton:SetPoint("BOTTOM", f, "BOTTOM", 0, 14)
        testButton:SetScript("OnEnter", function(self) Tip(self, "Test", "Plays a showcase on the widget: the logo in every class colour, each hover effect in a random class colour, then the selected logo set's animations in your own colours. Nothing is saved; click again (Stop) to end it early.") end)
        testButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
        UI.widgetTestButton = testButton

        local closeButton = RA.MakeButton(f, "Close", 76, 24, function() f:Hide() end)
        closeButton:SetPoint("BOTTOMLEFT", f, "BOTTOM", 44, 14)

        SelectSettingsTab(Settings().settingsTab)
    end
    RefreshSettings()
    if settingsFrame:IsShown() then
        settingsFrame:Hide()
    else
        settingsFrame:Show()
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_REGEN_DISABLED") -- entering combat
loader:RegisterEvent("PLAYER_REGEN_ENABLED")  -- leaving combat
loader:RegisterEvent("RAID_ROSTER_UPDATE")    -- joining / leaving a raid
loader:RegisterEvent("PARTY_LOOT_METHOD_CHANGED") -- loot mode shown in the popup
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        CreateWidget()
    elseif event == "PLAYER_REGEN_DISABLED" then
        -- REGEN_DISABLED fires just before combat lockdown starts, so hide
        -- directly instead of asking InCombatLockdown().
        if widget and Settings().hideInCombat then widget:Hide() end
    else
        -- Set before ApplyVisibility (and even if the widget does not exist
        -- yet, depending on login event order) so the intro animation is
        -- only attempted once the loading screen has lifted. See the
        -- introPlayed note at the top of the file.
        if event == "PLAYER_ENTERING_WORLD" then enteredWorld = true end
        ApplyVisibility()
        if UI.RefreshWidgetPopup then UI.RefreshWidgetPopup() end
    end
end)
