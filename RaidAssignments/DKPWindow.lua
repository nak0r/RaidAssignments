-- RaidAssignments - DKPWindow.lua
-- The DKP roster window with three tabs:
--   Roster   players with their DKP (raid / guild / externals / standby), and for the
--            selected player: charge, award, zerosum, standby, change data, recent log
--   Log      every DKP change, grouped, with undo and export
--   Bidding  see DKPBidUI.lua
-- Opened from the DKP Manager or with /ras dkp roster | log | bid.

local ADDON, RA = ...
local DKP = RA.DKP
local UI = DKP.UI

local W = {}          -- widgets
local C = {}          -- Change data popup
local X = {}          -- Export popup
local S = {           -- view state
    tab = "roster", filter = "raid", hideOffline = false, search = "",
    sortKey = "name", sortDesc = false, selected = nil,
    logScope = "everything", logBy = "all", logSearch = "", selectedLog = nil,
    expanded = {},    -- [main] = true: its alts are shown in the guild list (collapsed by default)
}

local function Db() return DKP.Db() end
local Round = UI.Round

-- Roster tab data ---------------------------------------------------------------------------------------

local function MakeRow(name, class, extra)
    local r = DKP.Get(name)
    local gi = DKP.GuildInfo(DKP.MainOf(name)) or DKP.GuildInfo(name)
    local ext = Db().externals[name]
    local row = {
        name = name, class = class or (gi and gi.class) or (ext and ext.class),
        rank = gi and gi.rankName or (ext and "external") or "",
        rankIndex = DKP.GuildRank(DKP.MainOf(name)) or DKP.GuildRank(name), -- 0 = guild master
        net = r and r.net, total = r and r.total, spent = r and r.spent,
        main = r and r.main, online = gi and gi.online, standby = Db().standby[name] and true or false,
    }
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end

local function Matches(row)
    if S.search ~= "" and not row.name:lower():find(S.search:lower(), 1, true) then return false end
    if S.hideOffline and row.online == false then return false end
    return true
end

local function Compare(a, b)
    local k = S.sortKey
    if k == "rank" then k = "rankIndex" end -- guild order, not alphabetical; non-members last
    local av, bv = a[k], b[k]
    if k == "name" or k == "class" then
        av, bv = (av or ""):lower(), (bv or ""):lower()
    end
    if av == nil and bv == nil then return a.name < b.name end
    if av == nil then return false end
    if bv == nil then return true end
    if av == bv then return a.name < b.name end
    if S.sortDesc then return av > bv end
    return av < bv
end

local function RosterRows()
    local rows = {}
    local db = Db()
    if S.filter == "raid" then
        for _, m in ipairs(RA.GetRoster()) do rows[#rows + 1] = MakeRow(m.name, m.class) end
    elseif S.filter == "guild" then
        for _, name in ipairs(DKP.GuildMains()) do rows[#rows + 1] = MakeRow(name) end
    elseif S.filter == "externals" then
        for name in pairs(db.externals) do rows[#rows + 1] = MakeRow(name) end
    else
        for name in pairs(db.standby) do rows[#rows + 1] = MakeRow(name) end
    end
    local kept = {}
    for _, r in ipairs(rows) do if Matches(r) then kept[#kept + 1] = r end end
    table.sort(kept, Compare)
    if S.filter == "guild" then -- alts follow their main
        local out = {}
        for _, r in ipairs(kept) do
            out[#out + 1] = r
            local altList = DKP.AltsOf(r.name)
            if #altList == 0 then r.tree = false
            else r.tree = S.expanded[r.name] and "open" or "closed" end
            if r.tree == "open" then
                for _, alt in ipairs(altList) do
                    out[#out + 1] = { name = alt, alt = true, class = (DKP.GuildInfo(alt) or {}).class,
                        rank = (DKP.GuildInfo(alt) or {}).rankName or "" }
                end
            end
        end
        kept = out
    end
    return kept
end

-- True when at least one main in the guild list is showing its alts.
local function AnyExpanded()
    for _, name in ipairs(DKP.GuildMains()) do
        if S.expanded[name] and #DKP.AltsOf(name) > 0 then return true end
    end
    return false
end

-- Collapses every main if any is open, otherwise opens them all.
local function ToggleAll()
    local open = not AnyExpanded()
    S.expanded = {}
    if open then
        for _, name in ipairs(DKP.GuildMains()) do S.expanded[name] = true end
    end
end

local function Num(v, dim)
    if v == nil then return UI.GREY .. "-|r" end
    return (dim and UI.GREY or "") .. Round(v) .. (dim and "|r" or "")
end

local function RefreshRoster()
    local rows = RosterRows()
    W.rosterList.Set(rows, function(r)
        if r.alt then
            return { UI.GREY .. "    " .. r.name .. "|r", UI.GREY .. (r.rank or "") .. "|r",
                UI.GREY .. UI.ClassName(r.class) .. "|r" }, r.name == S.selected, false
        end
        local name = RA.ColoredNameText(r.name, r.class)
        if r.main then name = name .. UI.GREY .. " (" .. r.main .. ")|r" end
        if r.standby then name = name .. UI.BLUE .. " [sb]|r" end
        return { name, UI.GREY .. (r.rank or "") .. "|r", UI.GREY .. UI.ClassName(r.class) .. "|r",
            Num(r.net), Num(r.total, true), Num(r.spent, true) }, r.name == S.selected, r.tree
    end)
    for key, btn in pairs(W.filterButtons) do
        btn:SetText((S.filter == key and UI.GOLD or "") .. btn.label .. (S.filter == key and "|r" or ""))
    end
    W.hideCB:SetChecked(S.hideOffline)
    -- the guild tree has a gutter: the expand/collapse all button sits there and "Name" moves right
    local tree = S.filter == "guild"
    W.nameHeader:SetPoint("TOPLEFT", tree and 24 or 4, -30)
    W.nameHeader:SetWidth(tree and 170 or 190)
    if tree then
        local tex = "Interface\\Buttons\\UI-" .. (AnyExpanded() and "Minus" or "Plus") .. "Button-"
        W.toggleAll:SetNormalTexture(tex .. "Up")
        W.toggleAll:SetPushedTexture(tex .. "Down")
        W.toggleAll:Show()
    else
        W.toggleAll:Hide()
    end
    W.status:SetText(DKP.Mode() == "qdkp" and "QDKP is loaded: DKP go through QDKP (standby and sessions are QDKP's)."
        or (not DKP.GuildReady() and "Guild roster not read yet (press Refresh in the manager)." or ""))

    -- side panel
    local sel = S.selected
    local r = sel and DKP.Get(sel)
    if not sel then
        W.selName:SetText("No player selected")
        W.selSub:SetText("Click a row.")
        W.selAlts:SetText("")
        for _, fs in ipairs(W.stat) do fs:SetText("-") end
        W.recent:SetText("")
    else
        local class
        for _, m in ipairs(RA.GetRoster()) do if m.name == sel then class = m.class end end
        local gi = DKP.GuildInfo(DKP.MainOf(sel)) or DKP.GuildInfo(sel)
        class = class or (gi and gi.class) or (Db().externals[sel] or {}).class
        W.selName:SetText(RA.ColoredNameText(sel, class) .. ((r and r.main) and (UI.GREY .. " (" .. r.main .. ")|r") or ""))
        local altList = DKP.AltsOf(DKP.MainOf(sel))
        W.selSub:SetText(("%s  %s"):format(UI.ClassName(class), gi and gi.rankName or (Db().externals[sel] and "external" or "")))
        local otherAlts = {}
        for _, a in ipairs(altList) do if a ~= sel then otherAlts[#otherAlts + 1] = a end end
        W.selAlts:SetText(#otherAlts > 0 and table.concat(otherAlts, ", ") or UI.GREY .. "None.|r")
        W.stat[1]:SetText(r and tostring(Round(r.net)) or "-")
        W.stat[2]:SetText(r and tostring(Round(r.total)) or "-")
        W.stat[3]:SetText(r and tostring(Round(r.spent)) or "-")
        local lines, main = {}, DKP.MainOf(sel)
        local log = Db().log
        for i = #log, 1, -1 do
            local e = log[i]
            if e.name == main then
                lines[#lines + 1] = ("%s%s|r %s %s"):format((e.g or 0) - (e.s or 0) >= 0 and UI.GREEN or UI.RED,
                    ((e.g or 0) - (e.s or 0) >= 0 and "+" or "") .. ((e.g or 0) - (e.s or 0)), e.reason or e.kind or "",
                    UI.GREY .. date("%H:%M", e.t) .. "|r")
                if #lines >= 4 then break end
            end
        end
        W.recent:SetText(#lines > 0 and table.concat(lines, "\n") or UI.GREY .. "Nothing logged.|r")
    end
end

-- Log tab data -----------------------------------------------------------------------------------------------------------

local KIND_LABELS = { bid = "bid sale", roll = "roll sale" }

local function LogRows()
    local rows, byKey = {}, {}
    local log = Db().log
    local raid = {}
    for _, m in ipairs(RA.GetRoster()) do raid[DKP.MainOf(m.name)] = true end
    local me = RA.StripRealm(UnitName("player") or "")
    local search = S.logSearch:lower()
    local playerMain = S.selected and DKP.MainOf(S.selected)
    for i = #log, 1, -1 do
        local e = log[i]
        local pass = true
        if S.logScope == "raid" and not raid[e.name] then pass = false end
        if S.logScope == "player" and e.name ~= playerMain then pass = false end
        if S.logBy == "me" and e.by ~= me then pass = false end
        if pass and search ~= "" then
            local hay = ((e.name or "") .. " " .. (e.reason or "") .. " " .. (e.kind or "")):lower()
            if not hay:find(search, 1, true) then pass = false end
        end
        if pass then
            local key
            if e.group then
                key = (e.kind == "decay") and e.group or (e.group .. "|" .. (e.g or 0) .. "|" .. (e.s or 0))
            end
            local row = key and byKey[key]
            if row then
                row.ids[#row.ids + 1] = e.id
                row.n = row.n + 1
                row.sumG = row.sumG + (e.g or 0)
                row.sumS = row.sumS + (e.s or 0)
                row.undone = row.undone and e.undone and true or false
            else
                row = { ids = { e.id }, n = 1, group = e.group, t = e.t, name = e.name, kind = e.kind, by = e.by,
                    reason = e.reason, roll = e.roll, sumG = e.g or 0, sumS = e.s or 0, perG = e.g or 0, perS = e.s or 0,
                    undone = e.undone and true or false }
                rows[#rows + 1] = row
                if key then byKey[key] = row end
            end
        end
        if #rows >= 300 then break end
    end
    for _, row in ipairs(rows) do
        if row.n > 1 then
            local label = (row.kind == "decay") and "DECAY" or ((row.kind == "zerosum") and "SHARED" or "RAID")
            row.name = ("%s (%d)"):format(label, row.n)
        end
    end
    return rows
end

local function DkpText(row)
    -- a grouped row shows what each player got; a decay shows the total taken
    local g, s = row.sumG, row.sumS
    if row.n > 1 and row.kind ~= "decay" then g, s = row.perG, row.perS end
    local delta = g - s
    if row.kind == "decay" or row.kind == "charge" or row.kind == "bid" or row.kind == "roll" or delta < 0 then
        return UI.RED .. "-" .. math.abs(delta) .. "|r"
    end
    return UI.GREEN .. "+" .. delta .. "|r"
end

local function RefreshLog()
    local rows = LogRows()
    W.logRows = rows
    W.logList.Set(rows, function(r)
        local grey = r.undone and UI.GREY or ""
        local tail = r.undone and "|r" or ""
        return { UI.GREY .. date("%d %b %H:%M", r.t) .. "|r", grey .. r.name .. tail, UI.GREY .. (KIND_LABELS[r.kind] or r.kind or "") .. "|r",
            r.undone and (UI.GREY .. (r.sumG - r.sumS) .. "|r") or DkpText(r), grey .. (r.reason or "") .. (r.undone and " (undone)" or "") .. tail,
            UI.GREY .. (r.by or "") .. "|r", r.roll and tostring(r.roll) or "" }, r.ids[1] == S.selectedLog
    end)
    W.logScopeButtons.raid:SetText((S.logScope == "raid" and UI.GOLD or "") .. "Raid" .. (S.logScope == "raid" and "|r" or ""))
    W.logScopeButtons.player:SetText((S.logScope == "player" and UI.GOLD or "") .. "Player: " .. (S.selected or "-") .. (S.logScope == "player" and "|r" or ""))
    W.logScopeButtons.everything:SetText((S.logScope == "everything" and UI.GOLD or "") .. "Everything" .. (S.logScope == "everything" and "|r" or ""))
    W.logBy:SetText(S.logBy == "me" and "By: me" or "By: all officers")
    local sel
    for _, r in ipairs(rows) do if r.ids[1] == S.selectedLog then sel = r end end
    W.logSel:SetText(sel and ("Selected: %s - %s %s"):format(sel.reason or sel.kind or "", sel.name, DkpText(sel)) or "Click an entry to select it.")
    local sent, received = 0, 0
    if DKP.SyncStats then sent, received = DKP.SyncStats() end
    W.logSync:SetText(("%d entries  |  sync %d sent / %d received"):format(#Db().log, sent, received))
end

-- Tabs ------------------------------------------------------------------------------------------------------------------------

local function RefreshAll()
    if not W.frame or not W.frame:IsShown() then return end
    if S.tab == "roster" then RefreshRoster()
    elseif S.tab == "log" then RefreshLog() end
    -- the Bidding tab refreshes itself (DKP.BidRefresh)
    for _, key in ipairs({ "roster", "log", "bid" }) do
        if S.tab == key then W.panels[key]:Show() else W.panels[key]:Hide() end
        local btn = W.tabButtons[key]
        btn:SetText((S.tab == key and UI.GOLD or "") .. btn.label .. (S.tab == key and "|r" or ""))
    end
    if S.tab == "bid" then DKP.BidRefresh() end
end

function DKP.RefreshWindow()
    RefreshAll()
    if DKP.RefreshManager then DKP.RefreshManager() end
    if DKP.RefreshOptions then DKP.RefreshOptions() end
    if C.frame and C.frame:IsShown() and C.refresh then C.refresh() end
end

local function SetTab(tab)
    S.tab = tab
    RefreshAll()
end

-- Actions on the selected player ---------------------------------------------------------------------------------------------

local function ResolveAmount()
    local pct = tonumber(W.pct:GetText())
    local n = tonumber(W.amount:GetText())
    if pct and pct > 0 then
        local r = S.selected and DKP.Get(S.selected)
        if not r then RA.Notice("DKP: no DKP data to take a percentage of.") return nil end
        n = Round(math.max(0, r.net) * pct / 100)
    end
    if not n or n <= 0 then RA.Notice("DKP: enter a positive amount first.") return nil end
    return n
end

local function WithSelected(fn)
    if not S.selected then RA.Notice("DKP: select a player first.") return end
    local n = ResolveAmount()
    if not n then return end
    local reason = RA.Trim(W.reason:GetText() or "")
    fn(S.selected, n, reason ~= "" and reason or nil)
end

-- Change data popup --------------------------------------------------------------------------------------------------------------

local function ShowChangeData()
    if not S.selected then RA.Notice("DKP: select a player first.") return end
    if not C.frame then
        local f = UI.Window("RaidAssignmentsDKPChange", 360, 300, "dkpChange", "Change data")
        C.frame = f
        C.title = UI.Text(f, "GameFontNormal", "", 16, -44, 320)
        UI.Text(f, "GameFontHighlight", "Alt of", 16, -76)
        C.main = UI.Edit(f, 110, false, 12)
        C.main:SetPoint("TOPLEFT", 70, -71)
        local make = UI.Button(f, "Make alt", 70, function()
            DKP.MakeAlt(S.selected, C.main:GetText())
        end)
        make:SetPoint("LEFT", C.main, "RIGHT", 6, 0)
        local clear = UI.Button(f, "Clear alt", 70, function() DKP.ClearAlt(S.selected) end)
        clear:SetPoint("LEFT", make, "RIGHT", 4, 0)
        UI.Text(f, "GameFontDisableSmall", "An alt shares its main's DKP. The alt's note then holds the main's name (QDKP's convention).", 16, -98, 328)

        UI.Text(f, "GameFontNormal", "Edit values (logged as adjust)", 16, -138)
        local function Field(label, y, numeric)
            UI.Text(f, "GameFontHighlight", label, 16, y)
            local eb = UI.Edit(f, 70, numeric, 8)
            eb:SetPoint("TOPLEFT", 76, y + 5)
            return eb
        end
        C.total = Field("Total", -160, true)
        C.spent = Field("Spent", -184, true)
        C.net = UI.Text(f, "GameFontHighlight", "", 170, -164)
        local function UpdateNet()
            C.net:SetText(("Net: %d"):format((tonumber(C.total:GetText()) or 0) - (tonumber(C.spent:GetText()) or 0)))
        end
        C.total:SetScript("OnTextChanged", UpdateNet)
        C.spent:SetScript("OnTextChanged", UpdateNet)
        local apply = UI.Button(f, "Apply", 80, function()
            DKP.SetValues(S.selected, C.total:GetText(), C.spent:GetText())
        end)
        apply:SetPoint("TOPLEFT", 16, -214)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        C.refresh = function()
            local r = S.selected and DKP.Get(S.selected)
            C.title:SetText(S.selected or "")
            if r and not C.total:HasFocus() then C.total:SetText(tostring(Round(r.total))) end
            if r and not C.spent:HasFocus() then C.spent:SetText(tostring(Round(r.spent))) end
            if r and r.main and not C.main:HasFocus() then C.main:SetText(r.main) end
        end
        f:SetScript("OnShow", function() C.refresh() end)
    end
    RA.ApplySolidBlackWindow(C.frame, "FULLSCREEN_DIALOG")
    C.frame:Show()
    C.main:SetText("")
    C.refresh()
end

-- Export popup -------------------------------------------------------------------------------------------------------------------

local function ShowExport()
    local rows = W.logRows or {}
    local lines = { "time\tplayer\ttype\tdkp\treason\tby\troll" }
    for _, r in ipairs(rows) do
        lines[#lines + 1] = table.concat({ date("%Y-%m-%d %H:%M", r.t), r.name, r.kind or "", r.sumG - r.sumS,
            r.reason or "", r.by or "", r.roll or "" }, "\t")
    end
    if not X.frame then
        local f = UI.Window("RaidAssignmentsDKPExport", 560, 380, "dkpExport", "Export log (Ctrl+C to copy)")
        X.frame = f
        local pane = UI.Pane(f)
        pane:SetPoint("TOPLEFT", 14, -44)
        pane:SetPoint("BOTTOMRIGHT", -14, 50)
        local sf = CreateFrame("ScrollFrame", UI.Name("ExportScroll"), pane, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -28, 6)
        X.box = CreateFrame("EditBox", nil, sf)
        X.box:SetMultiLine(true)
        X.box:SetAutoFocus(false)
        X.box:SetFontObject(ChatFontNormal)
        X.box:SetWidth(500)
        X.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sf:SetScrollChild(X.box)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
    end
    RA.ApplySolidBlackWindow(X.frame, "FULLSCREEN_DIALOG")
    X.frame:Show()
    X.box:SetText(table.concat(lines, "\n"))
    X.box:HighlightText()
    X.box:SetFocus()
end

-- Building the window --------------------------------------------------------------------------------------------------------------

local ROSTER_HEADERS = {
    { width = 190, text = "Name", key = "name" }, { width = 92, text = "Rank", key = "rank" },
    { width = 90, text = "Class", key = "class" }, { width = 52, text = "Net", key = "net", justify = "RIGHT" },
    { width = 52, text = "Total", key = "total", justify = "RIGHT" }, { width = 52, text = "Spent", key = "spent", justify = "RIGHT" },
}

local function BuildRosterPanel(panel)
    -- filters
    W.filterButtons = {}
    local x = 0
    for _, f in ipairs({ { "raid", "Raid", 62 }, { "guild", "Guild", 58 }, { "externals", "Externals", 76 }, { "standby", "Standby", 70 } }) do
        local b = UI.Button(panel, f[2], f[3], function() S.filter = f[1]; RefreshAll() end)
        b.label = f[2]
        b:SetPoint("TOPLEFT", x, 0)
        W.filterButtons[f[1]] = b
        x = x + f[3] + 3
    end
    W.hideCB = UI.Check(panel, "Hide offline", function(on) S.hideOffline = on; RefreshAll() end)
    W.hideCB:SetPoint("TOPLEFT", x + 4, 1)
    W.toggleAll = CreateFrame("Button", nil, panel)
    W.toggleAll:SetWidth(14)
    W.toggleAll:SetHeight(14)
    W.toggleAll:SetPoint("TOPLEFT", 7, -31) -- in line with the +/- buttons of the rows
    W.toggleAll:SetScript("OnClick", function() ToggleAll(); RefreshAll() end)
    local search = UI.Edit(panel, 90, false, 20)
    search:SetPoint("TOPRIGHT", panel, "TOPLEFT", 555, -1)
    search:SetScript("OnTextChanged", function(self) S.search = RA.Trim(self:GetText() or ""); RefreshAll() end)
    UI.Text(panel, "GameFontDisableSmall", "Search", 470, -6, 40, "RIGHT")

    local headers = UI.Headers(panel, 4, -30, ROSTER_HEADERS, function(key)
        if S.sortKey == key then S.sortDesc = not S.sortDesc else S.sortKey, S.sortDesc = key, (key ~= "name" and key ~= "rank" and key ~= "class") end
        RefreshAll()
    end)
    W.nameHeader = headers[1]
    local pane = UI.Pane(panel)
    pane:SetPoint("TOPLEFT", 0, -48)
    pane:SetWidth(562)
    pane:SetHeight(372)
    local _, child = UI.Scroll(pane, 540)
    W.rosterList = UI.List(child, {
        { 190, "GameFontNormalSmall" }, { 92 }, { 90 }, { 52, nil, "RIGHT" }, { 52, nil, "RIGHT" }, { 52, nil, "RIGHT" },
    }, function(row) S.selected = row.name; RefreshAll() end,
    function(row) S.expanded[row.name] = not S.expanded[row.name] or nil; RefreshAll() end)
    W.status = UI.Text(panel, "GameFontDisableSmall", "", 0, -426, 562)

    -- side panel
    local x0 = 576
    W.selName = UI.Text(panel, "GameFontNormalLarge", "", x0, -2, 250)
    W.selSub = UI.Text(panel, "GameFontDisableSmall", "", x0, -28, 250)
    W.selSub:SetHeight(14) -- single line; the alt list has its own section below
    if W.selSub.SetWordWrap then W.selSub:SetWordWrap(false) end
    local stats = UI.Pane(panel)
    stats:SetPoint("TOPLEFT", x0, -52)
    stats:SetWidth(250)
    stats:SetHeight(44)
    W.stat = {}
    for i, label in ipairs({ "Net", "Total", "Spent" }) do
        UI.Text(stats, "GameFontDisableSmall", label, 8 + (i - 1) * 80, -6, 76)
        W.stat[i] = UI.Text(stats, "GameFontHighlight", "-", 8 + (i - 1) * 80, -22, 76)
    end

    UI.Text(panel, "GameFontNormal", "Amount", x0, -108)
    W.amount = UI.Edit(panel, 52, true, 6)
    W.amount:SetPoint("TOPLEFT", x0 + 54, -103)
    UI.Text(panel, "GameFontNormal", "or %", x0 + 122, -108)
    W.pct = UI.Edit(panel, 40, true, 3)
    W.pct:SetPoint("TOPLEFT", x0 + 156, -103)
    UI.Text(panel, "GameFontNormal", "Reason", x0, -134)
    W.reason = UI.Edit(panel, 190, false, 100, true)
    W.reason:SetPoint("TOPLEFT", x0 + 54, -129)

    local award = UI.Button(panel, "Award +", 80, function() WithSelected(function(n, a, r) DKP.Award(n, a, r) end) end)
    award:SetPoint("TOPLEFT", x0, -158)
    local spend = UI.Button(panel, "Spend -", 80, function() WithSelected(function(n, a, r) DKP.Charge(n, a, r) end) end)
    spend:SetPoint("LEFT", award, "RIGHT", 4, 0)
    local zs = UI.Button(panel, "ZeroSum", 80, function() WithSelected(function(n, a, r) DKP.Zerosum(n, a, r) end) end)
    zs:SetPoint("LEFT", spend, "RIGHT", 4, 0)

    local sb = UI.Button(panel, "Standby +/-", 100, function()
        if not S.selected then RA.Notice("DKP: select a player first.") return end
        DKP.SetStandby(S.selected, not Db().standby[S.selected])
    end)
    sb:SetPoint("TOPLEFT", x0, -188)
    local change = UI.Button(panel, "Change data...", 110, ShowChangeData)
    change:SetPoint("LEFT", sb, "RIGHT", 4, 0)

    -- externals row: label + box + Add + Remove must fit in the 250px side panel
    UI.Text(panel, "GameFontNormal", "Externals", x0, -228)
    W.extName = UI.Edit(panel, 74, false, 12)
    W.extName:SetPoint("TOPLEFT", x0 + 66, -223)
    local add = UI.Button(panel, "Add", 44, function()
        DKP.AddExternal(W.extName:GetText())
        W.extName:SetText("")
    end)
    add:SetPoint("LEFT", W.extName, "RIGHT", 4, 0)
    local rem = UI.Button(panel, "Remove", 60, function()
        if S.selected then DKP.RemoveExternal(S.selected) end
    end)
    rem:SetPoint("LEFT", add, "RIGHT", 2, 0)

    UI.Text(panel, "GameFontNormal", "Alts", x0, -258)
    W.selAlts = UI.Text(panel, "GameFontHighlightSmall", "", x0, -274, 250)
    W.selAlts:SetHeight(36) -- up to three lines
    W.selAlts:SetJustifyV("TOP")

    UI.Text(panel, "GameFontNormal", "Recent", x0, -316)
    W.recent = UI.Text(panel, "GameFontHighlightSmall", "", x0, -334, 250)
    W.recent:SetJustifyV("TOP")
end

local LOG_HEADERS = {
    { width = 96, text = "Time" }, { width = 118, text = "Player" }, { width = 74, text = "Type" }, { width = 70, text = "DKP" },
    { width = 290, text = "Reason" }, { width = 90, text = "By" }, { width = 60, text = "Roll" },
}

local function BuildLogPanel(panel)
    W.logScopeButtons = {}
    local x = 0
    for _, f in ipairs({ { "raid", "Raid", 60 }, { "player", "Player", 150 }, { "everything", "Everything", 90 } }) do
        local b = UI.Button(panel, f[2], f[3], function() S.logScope = f[1]; RefreshAll() end)
        b:SetPoint("TOPLEFT", x, 0)
        W.logScopeButtons[f[1]] = b
        x = x + f[3] + 3
    end
    W.logBy = UI.Button(panel, "By: all officers", 120, function() S.logBy = (S.logBy == "all") and "me" or "all"; RefreshAll() end)
    W.logBy:SetPoint("TOPLEFT", x + 4, 0)
    local search = UI.Edit(panel, 130, false, 30)
    search:SetPoint("TOPRIGHT", panel, "TOPLEFT", 800, -1)
    search:SetScript("OnTextChanged", function(self) S.logSearch = RA.Trim(self:GetText() or ""); RefreshAll() end)
    UI.Text(panel, "GameFontDisableSmall", "Search", 620, -6, 40, "RIGHT")
    UI.Headers(panel, 4, -30, LOG_HEADERS)
    local pane = UI.Pane(panel)
    pane:SetPoint("TOPLEFT", 0, -48)
    pane:SetWidth(812)
    pane:SetHeight(318)
    local _, child = UI.Scroll(pane, 780)
    W.logList = UI.List(child, {
        { 96 }, { 118, "GameFontNormalSmall" }, { 74 }, { 70 }, { 290 }, { 90 }, { 60 },
    }, function(row) S.selectedLog = row.ids[1]; RefreshAll() end)
    W.logSel = UI.Text(panel, "GameFontNormal", "", 0, -374, 600)
    W.logSync = UI.Text(panel, "GameFontDisableSmall", "", 560, -378, 252, "RIGHT")
    local function SelectedRow()
        for _, r in ipairs(W.logRows or {}) do if r.ids[1] == S.selectedLog then return r end end
    end
    local undo = UI.Button(panel, "Undo entry", 100, function()
        local r = SelectedRow()
        if not r then RA.Notice("DKP: select a log entry first.") return end
        for _, id in ipairs(r.ids) do DKP.Undo(id) end
    end)
    undo:SetPoint("TOPLEFT", 0, -396)
    local undoGroup = UI.Button(panel, "Undo whole group", 130, function()
        local r = SelectedRow()
        if not r then RA.Notice("DKP: select a log entry first.") return end
        DKP.UndoGroup(r.group)
    end)
    undoGroup:SetPoint("LEFT", undo, "RIGHT", 4, 0)
    local export = UI.Button(panel, "Export", 80, ShowExport)
    export:SetPoint("LEFT", undoGroup, "RIGHT", 4, 0)
    UI.Text(panel, "GameFontDisableSmall",
        "A group is one raid award, decay or zerosum. Undone entries are greyed. Roll sales show the winning roll.", 0, -424, 812)
end

function DKP.ShowRoster(tab)
    if not W.frame then
        local f = UI.Window("RaidAssignmentsDKPFrame", 860, 520, "dkp", "DKP Roster")
        W.frame = f
        W.panels, W.tabButtons = {}, {}
        local x = 16
        for _, t in ipairs({ { "roster", "Roster", 70 }, { "log", "Log", 60 }, { "bid", "Bidding", 80 } }) do
            local b = UI.Button(f, t[2], t[3], function() SetTab(t[1]) end)
            b.label = t[2]
            b:SetPoint("TOPLEFT", x, -38)
            W.tabButtons[t[1]] = b
            x = x + t[3] + 3
            local panel = CreateFrame("Frame", nil, f)
            panel:SetPoint("TOPLEFT", 16, -68)
            panel:SetPoint("BOTTOMRIGHT", -16, 14)
            W.panels[t[1]] = panel
        end
        local refresh = UI.Button(f, "Refresh", 64, function() DKP.RequestRoster(true); RefreshAll() end)
        refresh:SetPoint("TOPRIGHT", -40, -12)
        BuildRosterPanel(W.panels.roster)
        BuildLogPanel(W.panels.log)
        DKP.BuildBidPanel(W.panels.bid)
        f:SetScript("OnShow", function() DKP.RequestRoster(); RefreshAll() end)
    end
    RA.ApplySolidBlackWindow(W.frame, "FULLSCREEN_DIALOG")
    S.tab = (tab == "log" or tab == "bid") and tab or "roster"
    W.frame:Show()
    RefreshAll()
end
