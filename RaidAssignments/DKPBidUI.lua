-- RaidAssignments - DKPBidUI.lua
-- The Bidding tab of the roster window: item, the four steps (bidding, outbid call,
-- roll call, winner), the roll offer banner, the bidders / rollers list, the leader's
-- buttons, the result and what the addon read from chat. Logic is in DKPBid.lua.

local ADDON, RA = ...
local DKP = RA.DKP
local UI = DKP.UI

local P = {}
local STEP_NAMES = { "1  Bidding", "2  Outbid call", "3  Roll call", "4  Winner" }
local PHASE_INDEX = { bidding = 1, outbid = 2, rolls = 3, done = 4 }
local FEED_COLORS = { ok = "|cff99ff99", bad = "|cffff8888", sys = "|cffffff00" }

local function SetBorder(pane, r, g, b)
    pane:SetBackdropBorderColor(r, g, b, 1)
end

local function NameText(row)
    return RA.ColoredNameText(row.name, row.class)
end

local function RankText(name)
    local gi = DKP.GuildInfo(DKP.MainOf(name)) or DKP.GuildInfo(name)
    return gi and gi.rankName or ""
end

local function Refresh()
    if not P.panel or not P.panel:IsVisible() then return end
    local bid = DKP.BidState()
    local active = DKP.BidActive()
    local offer = bid and bid.offer
    local phase = bid and bid.phase
    local idx = phase and PHASE_INDEX[phase] or 0

    -- steps
    for i = 1, 4 do
        local pane, fs = P.steps[i], P.stepText[i]
        local label = STEP_NAMES[i]
        local r, g, b, color = 0.35, 0.35, 0.35, UI.GREY
        if bid then
            if i < idx then r, g, b, color = 0.2, 0.55, 0.2, UI.GREEN end
            if i == idx then
                if phase == "done" and bid.winner then r, g, b, color = 0.2, 0.55, 0.2, UI.GREEN
                else r, g, b, color = 0.8, 0.65, 0, "|cffffffff" end
            end
            if i == 3 and idx == 4 and not offer and next(bid.rolls) == nil then
                r, g, b, color = 0.35, 0.35, 0.35, UI.GREY
                label = "3  Roll call (skipped)"
            end
            if i == idx and bid.endsAt and phase ~= "done" then
                local closed = (phase == "outbid" and bid.outbidClosed) or (phase == "rolls" and bid.rollsClosed)
                label = label .. (closed and " (closed)" or ("  " .. UI.TimeLeft(bid.endsAt)))
            end
        end
        SetBorder(pane, r, g, b)
        fs:SetText(color .. label .. "|r")
    end

    -- banner
    local banner
    if not bid then
        banner = UI.GREY .. "No bid running. Shift-click an item into the box and press Start bid.|r"
    elseif phase == "done" and bid.cancelled then
        banner = UI.GREY .. "Bidding cancelled.|r"
    elseif phase == "done" and bid.winner then
        banner = UI.GREEN .. ("Winner: %s pays %d DKP%s|r"):format(bid.winner, bid.price, bid.winRoll and (" (roll " .. bid.winRoll .. ")") or "")
    elseif phase == "rolls" and offer then
        banner = UI.GOLD .. ("ROLLING FOR %d DKP|r  anyone in the raid with %d+ net may /roll, no chat confirmation needed. First roll counts."):format(offer.amount, offer.amount)
    elseif offer then
        banner = UI.GOLD .. ("ROLL OFFER: %d DKP|r by %s. A higher bid cancels the roll."):format(offer.amount, offer.by)
    elseif bid.cancelText then
        banner = UI.RED .. "ROLL CANCELLED|r  " .. bid.cancelText
    else
        banner = UI.GREY .. "No roll offer. Say '<amount> roll' to offer one.|r"
    end
    P.banner:SetText(banner)

    -- list
    local rolling = bid and offer and (phase == "rolls" or phase == "done")
    local heads = rolling and { "Name", "Rank", "Class", "Net", "Eligible", "In chat", "Roll" }
        or { "Name", "Rank", "Class", "Net", "Bid", "Type", "" }
    for k, h in ipairs(P.headers) do h.fs:SetText(heads[k]) end
    local rows = DKP.BidRows()
    P.list.Set(rows, function(r)
        local texts = { NameText(r), UI.GREY .. RankText(r.name) .. "|r", UI.GREY .. UI.ClassName(r.class) .. "|r",
            r.net and tostring(UI.Round(r.net)) or UI.GREY .. "-|r" }
        if rolling then
            texts[5] = r.eligible and (UI.GREEN .. "yes|r") or (UI.RED .. "no|r")
            texts[6] = r.saidRoll and (UI.BLUE .. "said roll|r") or UI.GREY .. "-|r"
            if r.roll then texts[7] = UI.GREEN .. r.roll .. "|r"
            elseif r.eligible then texts[7] = UI.GOLD .. "waiting|r"
            else texts[7] = UI.RED .. (r.net and ("net " .. UI.Round(r.net)) or "no data") .. "|r" end
        else
            texts[5] = r.amount and (UI.GOLD .. r.amount .. "|r") or ""
            local kindColor = (r.kind == "roll offer" or r.kind == "in roll") and UI.BLUE or UI.GREY
            texts[6] = r.kind ~= "" and (kindColor .. r.kind .. "|r") or ""
        end
        return texts, bid and bid.winner == r.name
    end)

    -- summary + main action
    local summary, actionText, actionFn, enabled = "", "Start bid", function() end, false
    if not bid then
        summary = ""
    elseif phase == "done" then
        if bid.winner then
            summary = UI.GREEN .. ("%s pays %d DKP%s|r"):format(bid.winner, bid.price, bid.charged and " (charged)" or "")
            actionText, actionFn, enabled = bid.charged and "Charged" or ("Charge %s %d"):format(bid.winner, bid.price), DKP.BidCharge, not bid.charged
        else
            summary = UI.GREY .. "No winner.|r"
        end
    elseif phase == "rolls" and offer then
        local best, bestName = -1, nil
        for _, r in pairs(bid.rolls) do if r.roll > best then best, bestName = r.roll, r.name end end
        if bestName then
            summary = UI.GREEN .. ("Leading: %s with %d|r"):format(bestName, best)
            actionText, actionFn, enabled = "Set winner: " .. bestName, DKP.BidSetWinner, true
        else
            summary = UI.GOLD .. "Waiting for rolls...|r"
            actionText = "Set winner"
        end
    elseif offer then
        summary = UI.GOLD .. ("Top: %s %d (roll offer)|r"):format(offer.by, offer.amount)
        actionText, actionFn, enabled = "Call rolls >", DKP.BidCallRolls, true
    else
        local top = DKP.BidTop()
        if top then
            summary = UI.GOLD .. ("Top: %s %d (plain bid)|r"):format(top.name, top.amount)
            actionText, actionFn, enabled = "Set winner: " .. top.name, DKP.BidSetWinner, true
        else
            summary = UI.GREY .. "No bids yet.|r"
            actionText = "Set winner"
        end
    end
    P.summary:SetText(summary)
    P.action:SetText(actionText)
    P.action:SetScript("OnClick", actionFn)
    if enabled then P.action:Enable() else P.action:Disable() end

    -- leader buttons
    local function Set(btn, on) if on then btn:Enable() else btn:Disable() end end
    Set(P.start, not active)
    Set(P.outbid, active)
    Set(P.rolls, active and offer ~= nil)
    Set(P.reroll, active and offer ~= nil)
    Set(P.winner, active and ((offer and next(bid.rolls) ~= nil) or (not offer and DKP.BidTop() ~= nil)))
    Set(P.cancel, active)
    Set(P.charge, bid ~= nil and bid.winner ~= nil and not bid.charged)

    -- result
    if bid and bid.winner then
        local r = DKP.Get(bid.winner)
        local after = r and (" |cff888888(net after: " .. UI.Round(r.net - (bid.charged and 0 or bid.price)) .. ")|r") or ""
        P.result:SetText(("Winner: %s\nPrice: %s%d DKP|r %s%s"):format(bid.winner, UI.GOLD, bid.price,
            offer and "(roll price)" or "(their bid)", after))
    else
        P.result:SetText(UI.GREY .. "No winner yet.|r")
    end

    -- chat read
    local lines = {}
    if bid then
        for _, f in ipairs(bid.feed) do lines[#lines + 1] = (FEED_COLORS[f.cls] or "") .. f.text .. "|r" end
    end
    P.feed:SetText(#lines > 0 and table.concat(lines, "\n") or UI.GREY .. "Nothing read yet.|r")
end

function DKP.BuildBidPanel(parent)
    local panel = CreateFrame("Frame", nil, parent)
    panel:SetAllPoints(parent)
    P.panel = panel

    UI.Text(panel, "GameFontNormal", "Item", 0, -8)
    P.item = UI.Edit(panel, 330, false, 200, true)
    P.item:SetPoint("TOPLEFT", 40, -3)
    P.cancel = UI.Button(panel, "Cancel", 70, function() DKP.BidCancel() end)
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

    P.headers = UI.Headers(panel, 4, -106, {
        { width = 128, text = "Name" }, { width = 62, text = "Rank" }, { width = 76, text = "Class" },
        { width = 54, text = "Net", justify = "LEFT" }, { width = 62, text = "Bid" }, { width = 70, text = "Type" }, { width = 70, text = "" },
    })
    local pane = UI.Pane(panel)
    pane:SetPoint("TOPLEFT", 0, -124)
    pane:SetWidth(524)
    pane:SetHeight(236)
    local _, child = UI.Scroll(pane, 500)
    P.list = UI.List(child, {
        { 128, "GameFontNormalSmall" }, { 62 }, { 76 }, { 54 }, { 62 }, { 70 }, { 70 },
    })

    P.summary = UI.Text(panel, "GameFontHighlight", "", 0, -370, 330)
    P.action = UI.Button(panel, "Set winner", 190, function() end)
    P.action:SetPoint("TOPLEFT", 334, -365)

    -- right column
    local x = 540
    UI.Text(panel, "GameFontNormal", "Leader actions", x, -8)
    P.start = UI.Button(panel, "Start bid", 124, function()
        DKP.BidStart(P.item:GetText(), nil)
    end)
    P.start:SetPoint("TOPLEFT", x, -26)
    P.outbid = UI.Button(panel, "Call outbids", 124, function() DKP.BidCallOutbids() end)
    P.outbid:SetPoint("LEFT", P.start, "RIGHT", 4, 0)
    P.rolls = UI.Button(panel, "Call rolls", 124, function() DKP.BidCallRolls() end)
    P.rolls:SetPoint("TOPLEFT", x, -52)
    P.winner = UI.Button(panel, "Set winner", 124, function() DKP.BidSetWinner() end)
    P.winner:SetPoint("LEFT", P.rolls, "RIGHT", 4, 0)
    P.reroll = UI.Button(panel, "Re-roll all", 124, function() DKP.BidReroll() end)
    P.reroll:SetPoint("TOPLEFT", x, -78)
    UI.Text(panel, "GameFontDisableSmall", "Each step posts one short line in raid chat.", x, -104, 252)

    UI.Text(panel, "GameFontNormal", "Result", x, -126)
    local resultPane = UI.Pane(panel)
    resultPane:SetPoint("TOPLEFT", x, -144)
    resultPane:SetWidth(252)
    resultPane:SetHeight(48)
    P.result = UI.Text(resultPane, "GameFontHighlightSmall", "", 8, -6, 236)
    P.charge = UI.Button(panel, "Charge winner", 124, function() DKP.BidCharge() end)
    P.charge:SetPoint("TOPLEFT", x, -196)

    UI.Text(panel, "GameFontNormal", "Chat read", x, -228)
    local feedPane = UI.Pane(panel)
    feedPane:SetPoint("TOPLEFT", x, -246)
    feedPane:SetWidth(252)
    feedPane:SetHeight(116)
    P.feed = UI.Text(feedPane, "GameFontHighlightSmall", "", 6, -6, 240)
    P.feed:SetJustifyV("TOP")

    UI.Text(panel, "GameFontDisableSmall",
        "Raiders say: 50  |  bid all  |  25 roll  |  roll 25  |  roll (joins the roll offer). A bid above a roll offer cancels the roll.",
        x, -368, 252)

    panel:SetScript("OnShow", Refresh)

    -- keyword rules mode (DKPBidRulesUI.lua) shares the tab; the button above the tab switches
    local rules = DKP.BuildRulesPanel and DKP.BuildRulesPanel(parent)
    local modeBtn = UI.Button(parent, "", 190, function()
        if DKP.BidActive() or (DKP.RulesActive and DKP.RulesActive()) then RA.Notice("DKP: finish the running bid first.") return end
        local cfg = DKP.BidCfg()
        cfg.mode = (cfg.mode == "rules") and "offer" or "rules"
        DKP.BidRefresh()
    end)
    modeBtn:SetPoint("BOTTOMRIGHT", parent, "TOPRIGHT", 0, 8)
    DKP.BidRefresh = function()
        local isRules = rules and DKP.BidCfg().mode == "rules"
        modeBtn:SetText("Mode: " .. (isRules and (UI.GOLD .. "keyword rules|r") or (UI.GOLD .. "roll offer|r")))
        if isRules then
            panel:Hide()
            rules:Show()
            DKP.RulesRefresh()
        else
            if rules then rules:Hide() end
            panel:Show()
            Refresh()
        end
    end
    if rules then rules:Hide() end
    return panel
end
