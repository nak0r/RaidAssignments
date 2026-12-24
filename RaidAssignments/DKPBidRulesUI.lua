-- RaidAssignments - DKPBidRulesUI.lua
-- The Bidding tab in keyword rules mode (the same tab as the roll offer mode; the mode
-- button above it switches) and the "Bid rules" editor window. Logic is in DKPBidRules.lua.

local ADDON, RA = ...
local DKP = RA.DKP
local UI = DKP.UI

local P = {}   -- panel widgets
local Ed = {}  -- editor widgets
local STEP_NAMES = { "1  Bidding", "2  Last call", "3  Tie roll", "4  Winner" }
local PHASE_INDEX = { bidding = 1, countdown = 2, lastcall = 2, tie = 3, done = 4 }
local FEED_COLORS = { ok = "|cff99ff99", bad = "|cffff8888", sys = "|cffffff00" }
local Fmt = function(v) return DKP.RulesFmt(v) end

local function RankText(name)
    local gi = DKP.GuildInfo(DKP.MainOf(name)) or DKP.GuildInfo(name)
    return gi and gi.rankName or ""
end

local function Refresh()
    if not P.panel or not P.panel:IsVisible() then return end
    local R = DKP.RulesState()
    local active = DKP.RulesActive()
    local phase = R and R.phase
    local idx = phase and PHASE_INDEX[phase] or 0

    for i = 1, 4 do
        local pane, fs = P.steps[i], P.stepText[i]
        local label = STEP_NAMES[i]
        local r, g, b, color = 0.35, 0.35, 0.35, UI.GREY
        if R then
            if i < idx then r, g, b, color = 0.2, 0.55, 0.2, UI.GREEN end
            if i == idx then
                if phase == "done" and R.winner then r, g, b, color = 0.2, 0.55, 0.2, UI.GREEN
                else r, g, b, color = 0.8, 0.65, 0, "|cffffffff" end
            end
            if i == 3 and idx == 4 and not R.restrict then
                r, g, b, color = 0.35, 0.35, 0.35, UI.GREY
                label = "3  Tie roll (none)"
            end
            if i == idx and phase == "countdown" then
                label = label .. "  " .. tostring((R.count or 0) + 1)
            elseif i == idx and R.endsAt and phase ~= "done" then
                local closed = (phase == "lastcall" and R.closed) or (phase == "tie" and R.tieClosed)
                label = label .. (closed and " (closed)" or ("  " .. UI.TimeLeft(R.endsAt)))
            end
        end
        pane:SetBackdropBorderColor(r, g, b, 1)
        fs:SetText(color .. label .. "|r")
    end

    local rules, errors = DKP.ParseBidRules(DKP.RulesCfg().rules)
    local banner
    if #errors > 0 then
        banner = UI.RED .. "The rules have errors: " .. errors[1] .. "|r  (Edit rules...)"
    elseif not R then
        banner = UI.GREY .. "Raiders say: |r" .. DKP.RulesKeywordSummary(rules) .. UI.GREY .. ". Shift-click an item into the box and press Start bid.|r"
    elseif phase == "done" and R.cancelled then
        banner = UI.GREY .. "Bidding cancelled.|r"
    elseif phase == "done" and R.winner then
        banner = UI.GREEN .. ("Winner: %s pays %d DKP (value %s)|r"):format(R.winner, R.price, Fmt(R.winValue))
    elseif phase == "tie" then
        banner = UI.GOLD .. "TIE ROLL|r  only the tied players' first /roll counts. Set winner when they have rolled."
    else
        banner = UI.GOLD .. "Keywords: |r" .. DKP.RulesKeywordSummary(R.rules) .. UI.GREY .. "  (highest value wins)|r"
    end
    P.banner:SetText(banner)

    local rows = DKP.RulesRows()
    P.list.Set(rows, function(r)
        local roll = r.roll and tostring(r.roll) or (r.pending and (UI.GOLD .. "waiting|r") or "")
        return { RA.ColoredNameText(r.name, r.class), UI.GREY .. RankText(r.name) .. "|r", UI.GREY .. UI.ClassName(r.class) .. "|r",
            r.net and tostring(UI.Round(r.net)) or UI.GREY .. "-|r",
            r.said and (UI.BLUE .. r.said .. "|r") or "", r.value and (UI.GOLD .. Fmt(r.value) .. "|r") or "",
            r.price and tostring(r.price) or "", (r.inTie and UI.GOLD or "") .. roll .. (r.inTie and "|r" or "") },
            R and R.winner == r.name
    end)

    local summary, actionText, actionFn, enabled = "", "Set winner", function() end, false
    if R and phase == "done" then
        if R.winner then
            summary = UI.GREEN .. ("%s pays %d DKP%s|r"):format(R.winner, R.price, R.charged and " (charged)" or "")
            actionText, actionFn, enabled = R.charged and "Charged" or ("Charge %s %d"):format(R.winner, R.price), DKP.RulesCharge, not R.charged
        else
            summary = UI.GREY .. "No winner.|r"
        end
    elseif R and phase == "tie" then
        summary = UI.GOLD .. "Tie: waiting for rolls...|r"
        actionText, actionFn, enabled = "Set winner (tie)", DKP.RulesSetWinner, true
    elseif R and phase == "countdown" then
        summary = UI.GOLD .. "Counting down...|r"
    elseif R then
        local top = DKP.RulesRanking()[1]
        if top then
            summary = UI.GOLD .. ("Top: %s (%s, value %s)|r"):format(top.name, top.msg, Fmt(top.value))
            actionText, actionFn, enabled = "Set winner: " .. top.name, DKP.RulesSetWinner, true
        else
            summary = UI.GREY .. "No bids yet.|r"
        end
    end
    P.summary:SetText(summary)
    P.action:SetText(actionText)
    P.action:SetScript("OnClick", actionFn)
    if enabled then P.action:Enable() else P.action:Disable() end

    local function Set(btn, on) if on then btn:Enable() else btn:Disable() end end
    Set(P.start, not active and #errors == 0)
    Set(P.lastcall, active and (phase == "bidding" or phase == "lastcall"))
    Set(P.winner, active and phase ~= "countdown")
    Set(P.cancel, active)
    Set(P.charge, R ~= nil and R.winner ~= nil and not R.charged)

    if R and R.winner then
        local r = DKP.Get(R.winner)
        local after = r and (" |cff888888(net after: " .. UI.Round(r.net - (R.charged and 0 or R.price)) .. ")|r") or ""
        P.result:SetText(("Winner: %s\nPrice: %s%d DKP|r%s"):format(R.winner, UI.GOLD, R.price, after))
    else
        P.result:SetText(UI.GREY .. "No winner yet.|r")
    end

    local lines = {}
    for _, f in ipairs(R and R.feed or {}) do lines[#lines + 1] = (FEED_COLORS[f.cls] or "") .. f.text .. "|r" end
    P.feed:SetText(#lines > 0 and table.concat(lines, "\n") or UI.GREY .. "Nothing read yet.|r")
end

function DKP.BuildRulesPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints(parent)
    P.panel = panel

    UI.Text(panel, "GameFontNormal", "Item", 0, -8)
    P.item = UI.Edit(panel, 330, false, 200, true)
    P.item:SetPoint("TOPLEFT", 40, -3)
    P.cancel = UI.Button(panel, "Cancel", 70, function() DKP.RulesCancel() end)
    P.cancel:SetPoint("LEFT", P.item, "RIGHT", 8, 0)

    P.steps, P.stepText = {}, {}
    for i = 1, 4 do
        local pane = UI.Pane(panel)
        pane:SetWidth(128)
        pane:SetHeight(24)
        pane:SetPoint("TOPLEFT", (i - 1) * 132, -32)
        local fs = pane:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER")
        P.steps[i], P.stepText[i] = pane, fs
    end

    local bannerPane = UI.Pane(panel)
    bannerPane:SetWidth(524)
    bannerPane:SetHeight(38)
    bannerPane:SetPoint("TOPLEFT", 0, -62)
    P.banner = UI.Text(bannerPane, "GameFontHighlightSmall", "", 8, -6, 508)
    P.banner:SetJustifyV("TOP")

    UI.Headers(panel, 4, -106, {
        { width = 112, text = "Name" }, { width = 58, text = "Rank" }, { width = 66, text = "Class" }, { width = 44, text = "Net" },
        { width = 100, text = "Said" }, { width = 50, text = "Value" }, { width = 46, text = "Pays" }, { width = 44, text = "Roll" },
    })
    local pane = UI.Pane(panel)
    pane:SetPoint("TOPLEFT", 0, -124)
    pane:SetWidth(524)
    pane:SetHeight(236)
    local _, child = UI.Scroll(pane, 500)
    P.list = UI.List(child, {
        { 112, "GameFontNormalSmall" }, { 58 }, { 66 }, { 44 }, { 100 }, { 50 }, { 46 }, { 44 },
    })

    P.summary = UI.Text(panel, "GameFontHighlight", "", 0, -370, 330)
    P.action = UI.Button(panel, "Set winner", 190, function() end)
    P.action:SetPoint("TOPLEFT", 334, -365)

    local x = 540
    UI.Text(panel, "GameFontNormal", "Leader actions", x, -8)
    P.start = UI.Button(panel, "Start bid", 124, function() DKP.RulesStart(P.item:GetText(), nil) end)
    P.start:SetPoint("TOPLEFT", x, -26)
    P.lastcall = UI.Button(panel, "Last call", 124, function() DKP.RulesLastCall() end)
    P.lastcall:SetPoint("LEFT", P.start, "RIGHT", 4, 0)
    P.winner = UI.Button(panel, "Set winner", 124, function() DKP.RulesSetWinner() end)
    P.winner:SetPoint("TOPLEFT", x, -52)
    local edit = UI.Button(panel, "Edit rules...", 124, function() DKP.ShowRulesEditor() end)
    edit:SetPoint("LEFT", P.winner, "RIGHT", 4, 0)
    UI.Text(panel, "GameFontDisableSmall", "Set winner counts down first (Edit rules: countdown). Ties roll off among the tied.", x, -80, 252)

    UI.Text(panel, "GameFontNormal", "Result", x, -126)
    local resultPane = UI.Pane(panel)
    resultPane:SetPoint("TOPLEFT", x, -144)
    resultPane:SetWidth(252)
    resultPane:SetHeight(48)
    P.result = UI.Text(resultPane, "GameFontHighlightSmall", "", 8, -6, 236)
    P.charge = UI.Button(panel, "Charge winner", 124, function() DKP.RulesCharge() end)
    P.charge:SetPoint("TOPLEFT", x, -196)

    UI.Text(panel, "GameFontNormal", "Chat read", x, -228)
    local feedPane = UI.Pane(panel)
    feedPane:SetPoint("TOPLEFT", x, -246)
    feedPane:SetWidth(252)
    feedPane:SetHeight(116)
    P.feed = UI.Text(feedPane, "GameFontHighlightSmall", "", 6, -6, 240)
    P.feed:SetJustifyV("TOP")

    UI.Text(panel, "GameFontDisableSmall", "Value = what bids are ranked by. Pays = the most this bid can cost (second price rules may charge less).",
        x, -368, 252)

    panel:SetScript("OnShow", Refresh)
    DKP.RulesRefresh = Refresh
    return panel
end

-- Rules editor --------------------------------------------------------------------------------------------------

local function CheckRules()
    if not Ed.frame then return end
    local text = Ed.box:GetText() or ""
    local rules, errors = DKP.ParseBidRules(text)
    if #errors > 0 then
        Ed.check:SetText(UI.RED .. table.concat(errors, "\n", 1, math.min(#errors, 3)) .. (#errors > 3 and "\n..." or "") .. "|r")
    else
        Ed.check:SetText(UI.GREEN .. ("OK: %d rules. Raiders say: %s"):format(#rules, DKP.RulesKeywordSummary(rules)) .. "|r")
    end
end

local NUMS = {
    { "minBid", "Minimum bid", 0, 99999 }, { "maxBid", "Maximum bid (0 = none)", 0, 999999 },
    { "mintowinStep", "Min-to-win step", 0, 9999 }, { "seconds", "Bidding seconds", 5, 300 },
    { "outbidSeconds", "Last call seconds", 3, 120 }, { "rollSeconds", "Tie roll seconds", 5, 120 },
    { "countdown", "Countdown (0 = off)", 0, 10 },
}
local CHECKS = {
    { "fromRaid", "Bids in raid chat" }, { "fromWhisper", "Bids by whisper" },
    { "allowMultiple", "Players may change their bid" }, { "allowLesser", "...and lower it" },
    { "allowOver", "Bids may cost more than net" }, { "autoRoll", "Roll for players who need a roll" },
    { "ackBids", "Confirm counted bids by whisper" },
}

local function RefreshEditor()
    if not Ed.frame or not Ed.frame:IsShown() then return end
    local cfg = DKP.RulesCfg()
    for key, eb in pairs(Ed.nums) do if not eb:HasFocus() then eb:SetText(tostring(cfg[key] or 0)) end end
    for key, cb in pairs(Ed.checks) do cb:SetChecked(cfg[key] and true or false) end
    CheckRules()
end

function DKP.ShowRulesEditor()
    if not Ed.frame then
        local f = UI.Window("RaidAssignmentsDKPRules", 720, 520, "dkpRules", "Bid rules (keyword mode)")
        Ed.frame = f
        UI.Text(f, "GameFontDisableSmall", "One rule per line:  keywords | value=... | dkp=... | min=... | max=... | eligible=...   (# = comment)",
            16, -40, 690)

        local pane = UI.Pane(f)
        pane:SetPoint("TOPLEFT", 14, -58)
        pane:SetWidth(440)
        pane:SetHeight(190)
        local sf = CreateFrame("ScrollFrame", UI.Name("RulesScroll"), pane, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -28, 6)
        Ed.box = CreateFrame("EditBox", nil, sf)
        Ed.box:SetMultiLine(true)
        Ed.box:SetMaxLetters(4000)
        Ed.box:SetAutoFocus(false)
        Ed.box:SetFontObject(ChatFontNormal)
        Ed.box:SetWidth(400)
        Ed.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        Ed.box:SetScript("OnTextChanged", function(self)
            if self:HasFocus() then DKP.RulesCfg().rules = self:GetText() or "" end -- typed by the user
            CheckRules()
            DKP.RulesRefresh()
        end)
        sf:SetScrollChild(Ed.box)
        pane:EnableMouse(true)
        pane:SetScript("OnMouseDown", function() Ed.box:SetFocus() end)

        UI.Text(f, "GameFontNormal", "Presets", 16, -258)
        local x = 76
        for _, p in ipairs(DKP.RULE_PRESETS) do
            local w = math.max(70, #p.label * 7 + 16)
            local b = UI.Button(f, p.label, w, function()
                DKP.RulesCfg().rules = p.text
                Ed.box:SetText(p.text)
                CheckRules()
                DKP.RulesRefresh()
            end)
            b:SetPoint("TOPLEFT", x, -253)
            x = x + w + 3
        end

        Ed.check = UI.Text(f, "GameFontHighlightSmall", "", 16, -284, 440)
        Ed.check:SetJustifyV("TOP")

        UI.Text(f, "GameFontNormal", "Try", 16, -336)
        Ed.try = UI.Edit(f, 200, false, 60)
        Ed.try:SetPoint("TOPLEFT", 50, -331)
        Ed.tryOut = UI.Text(f, "GameFontHighlightSmall", "", 16, -358, 440)
        local tryBtn = UI.Button(f, "Test as me", 90, function()
            Ed.tryOut:SetText(DKP.RulesTry(Ed.try:GetText() or ""))
        end)
        tryBtn:SetPoint("LEFT", Ed.try, "RIGHT", 6, 0)
        Ed.try:SetScript("OnEnterPressed", function(self)
            self:ClearFocus()
            Ed.tryOut:SetText(DKP.RulesTry(self:GetText() or ""))
        end)

        UI.Text(f, "GameFontDisableSmall", table.concat({
            "Variables: $n (the number said), $net $total $spent (bidder's DKP), $roll (their /roll),",
            "$minbid $maxbid, $higherbid1 $higherbid2 (best other bids), $mintowin (dkp only: second best + step), $bids.",
            "Operators + - * / % ^ ( ) < > <= >= == ~= and or not; functions min max floor ceil abs round.",
            "Keyword $n = any number (\"bid $n\"). Keyword /roll = a plain /roll is a bid. Highest value wins; ties roll off.",
        }, "\n"), 16, -404, 690)

        -- options column
        local ox = 470
        UI.Text(f, "GameFontNormal", "Options", ox, -58)
        Ed.nums = {}
        for i, n in ipairs(NUMS) do
            local y = -78 - (i - 1) * 24
            UI.Text(f, "GameFontHighlightSmall", n[2], ox, y - 4, 150)
            local eb = UI.Edit(f, 50, true, 6)
            eb:SetPoint("TOPLEFT", ox + 160, y)
            local key, lo, hi = n[1], n[3], n[4]
            eb:SetScript("OnEditFocusLost", function(self)
                local v = math.max(lo, math.min(hi, tonumber(self:GetText()) or lo))
                DKP.RulesCfg()[key] = v
                self:SetText(tostring(v))
                DKP.RulesRefresh()
            end)
            Ed.nums[key] = eb
        end
        Ed.checks = {}
        for i, c in ipairs(CHECKS) do
            local key = c[1]
            local cb = UI.Check(f, c[2], function(on) DKP.RulesCfg()[key] = on end)
            cb:SetPoint("TOPLEFT", ox - 4, -250 - (i - 1) * 20)
            Ed.checks[key] = cb
        end

        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", function()
            Ed.box:SetText(DKP.RulesCfg().rules or "")
            RefreshEditor()
        end)
    end
    RA.ApplySolidBlackWindow(Ed.frame, "FULLSCREEN_DIALOG")
    Ed.frame:Show()
    Ed.box:SetText(DKP.RulesCfg().rules or "")
    RefreshEditor()
end
