-- RaidAssignments - DKPManager.lua
-- DKP Manager: the small home window (Pug Tools "Open DKP" or /ras dkp). Raid award,
-- boss kill award, decay, and the Options / Per-boss popups. Everything per player lives
-- in the roster window (DKPWindow.lua).

local ADDON, RA = ...
local DKP = RA.DKP
local UI = DKP.UI

local W = {}   -- widgets of the manager
local O = {}   -- widgets of the options window
local B = {}   -- widgets of the per-boss window
local D = {}   -- widgets of the decay window

local function Db() return DKP.Db() end

-- Manager ---------------------------------------------------------------------------------------------

local function LastBossLine()
    local log = Db().log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.kind == "boss" and not e.undone then
            local n = 0
            for _, x in ipairs(log) do if x.group == e.group and not x.undone then n = n + 1 end end
            return ("Last: %s +%d to %d players (%s, %s)"):format(e.reason or "boss kill", e.g or 0, n, date("%H:%M", e.t), e.by or "?")
        end
    end
    return "No boss award yet."
end

local function RefreshManager()
    if not W.frame or not W.frame:IsShown() then return end
    local db = Db()
    local ok, why = DKP.CanWrite()
    local sent, received = 0, 0
    if DKP.SyncStats then sent, received = DKP.SyncStats() end
    W.status:SetText(("Mode: %s\n%s  |  sync: %d sent, %d received"):format(DKP.ModeText(),
        ok and (UI.GREEN .. "you can change DKP|r") or (UI.RED .. why .. "|r"), sent, received))
    W.percents:SetText(("Raid + standby. Offline %d%%  |  Other zone %d%%  |  Standby %d%%"):format(
        tonumber(db.offlinePct) or 0, tonumber(db.zonePct) or 0, tonumber(db.standbyPct) or 0))
    W.bossCB:SetChecked(db.bossAwards.enabled)
    if not W.bossEB:HasFocus() then W.bossEB:SetText(tostring(db.bossAwards.default or 0)) end
    W.lastBoss:SetText(LastBossLine())
end

function DKP.ShowWindow()
    if not W.frame then
        local f = UI.Window("RaidAssignmentsDKPManager", 400, 360, "dkpManager", "DKP Manager")
        W.frame = f
        W.status = UI.Text(f, "GameFontDisableSmall", "", 16, -40, 368)

        local roster = UI.Button(f, "Roster", 80, function() DKP.ShowRoster("roster") end)
        roster:SetPoint("TOPLEFT", 16, -72)
        local log = UI.Button(f, "Log", 60, function() DKP.ShowRoster("log") end)
        log:SetPoint("LEFT", roster, "RIGHT", 4, 0)
        local bids = UI.Button(f, "Bidding", 70, function() DKP.ShowRoster("bid") end)
        bids:SetPoint("LEFT", log, "RIGHT", 4, 0)
        local options = UI.Button(f, "Options", 70, function() DKP.ShowOptions() end)
        options:SetPoint("LEFT", bids, "RIGHT", 4, 0)

        UI.Text(f, "GameFontNormal", "Raid award", 16, -108)
        W.amount = UI.Edit(f, 56, true, 6)
        W.amount:SetPoint("TOPLEFT", 22, -126)
        W.reason = UI.Edit(f, 190, false, 80)
        W.reason:SetPoint("LEFT", W.amount, "RIGHT", 10, 0)
        local award = UI.Button(f, "Award", 70, function()
            local n = tonumber(W.amount:GetText())
            if not n or n <= 0 then RA.Notice("DKP: enter a positive amount first.") return end
            local r = RA.Trim(W.reason:GetText() or "")
            DKP.RaidAward(n, r ~= "" and r or nil)
        end)
        award:SetPoint("LEFT", W.reason, "RIGHT", 6, 0)
        W.percents = UI.Text(f, "GameFontDisableSmall", "", 16, -152, 368)

        UI.Text(f, "GameFontNormal", "Boss kill award", 16, -184)
        W.bossCB = UI.Check(f, "Award on boss kill", function(on)
            Db().bossAwards.enabled = on
            RefreshManager()
        end)
        W.bossCB:SetPoint("TOPLEFT", 12, -200)
        W.bossEB = UI.Edit(f, 50, true, 5)
        W.bossEB:SetPoint("LEFT", W.bossCB, "RIGHT", 140, 0)
        W.bossEB:SetScript("OnEditFocusLost", function(self)
            Db().bossAwards.default = tonumber(self:GetText()) or 0
            RefreshManager()
        end)
        local perBoss = UI.Button(f, "Per-boss...", 90, function() DKP.ShowBossWindow() end)
        perBoss:SetPoint("LEFT", W.bossEB, "RIGHT", 10, 0)
        W.lastBoss = UI.Text(f, "GameFontDisableSmall", "", 16, -230, 368)

        local decay = UI.Button(f, "Decay...", 80, function() DKP.ShowDecayWindow() end)
        decay:SetPoint("TOPLEFT", 16, -262)
        local post = UI.Button(f, "Post top 15", 90, function() DKP.Post(15) end)
        post:SetPoint("LEFT", decay, "RIGHT", 4, 0)
        local refresh = UI.Button(f, "Refresh notes", 100, function()
            DKP.RequestRoster(true)
            RefreshManager()
        end)
        refresh:SetPoint("LEFT", post, "RIGHT", 4, 0)

        UI.Text(f, "GameFontDisableSmall", "Everything per player (charge, award, history, bidding) is in the Roster window.", 16, -300, 368)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", function() DKP.RequestRoster(); RefreshManager() end)
    end
    RA.ApplySolidBlackWindow(W.frame, "FULLSCREEN_DIALOG")
    W.frame:Show()
    RefreshManager()
end

-- Options ---------------------------------------------------------------------------------------------------

local function PctBox(parent, label, x, y, key)
    UI.Text(parent, "GameFontHighlight", label, x, y)
    local eb = UI.Edit(parent, 40, true, 3)
    eb:SetPoint("TOPLEFT", x + 130, y + 5)
    eb:SetScript("OnEditFocusLost", function(self)
        local n = math.max(0, math.min(100, tonumber(self:GetText()) or 0))
        Db()[key] = n
        self:SetText(tostring(n))
    end)
    return eb
end

local function NumBox(parent, label, x, y, key, lo, hi)
    UI.Text(parent, "GameFontHighlight", label, x, y)
    local eb = UI.Edit(parent, 40, true, 3)
    eb:SetPoint("TOPLEFT", x + 130, y + 5)
    eb:SetScript("OnEditFocusLost", function(self)
        local n = math.max(lo, math.min(hi, tonumber(self:GetText()) or lo))
        Db().bid[key] = n
        self:SetText(tostring(n))
    end)
    return eb
end

local function RefreshOptions()
    if not O.frame or not O.frame:IsShown() then return end
    local db = Db()
    db.bid = db.bid or {}
    O.source:SetText("Source: " .. tostring(db.source))
    O.notes:SetText("Notes: " .. tostring(db.noteType))
    O.mode:SetText("Price: " .. tostring(db.bid.mode or "highest"))
    for key, eb in pairs(O.pct) do if not eb:HasFocus() then eb:SetText(tostring(db[key] or 0)) end end
    for key, eb in pairs(O.num) do if not eb:HasFocus() then eb:SetText(tostring(db.bid[key] or 0)) end end
    O.announce:SetChecked(db.announce)
    O.sync:SetChecked(db.sync ~= false)
    O.loot:SetChecked(db.showInLoot)
    O.query:SetChecked(db.answerQueries)
    O.auto:SetChecked(db.bid.autoCharge)
end

function DKP.ShowOptions()
    if not O.frame then
        local f = UI.Window("RaidAssignmentsDKPOptions", 420, 430, "dkpOptions", "DKP Options")
        O.frame = f
        local db = Db()

        O.source = UI.Button(f, "", 150, function()
            local order = { auto = "qdkp", qdkp = "own", own = "auto" }
            db.source = order[db.source] or "auto"
            RefreshOptions()
            DKP.RefreshWindow()
        end)
        O.source:SetPoint("TOPLEFT", 16, -44)
        O.notes = UI.Button(f, "", 150, function()
            Db().noteType = (Db().noteType == "public") and "officer" or "public"
            DKP.Command("notes " .. Db().noteType)
            RefreshOptions()
        end)
        O.notes:SetPoint("LEFT", O.source, "RIGHT", 6, 0)
        UI.Text(f, "GameFontDisableSmall", "Source auto = QDKP when it is loaded, otherwise this addon. Notes = which guild note holds the DKP.", 16, -70, 388)

        UI.Text(f, "GameFontNormal", "Raid award shares", 16, -100)
        O.pct = {
            offlinePct = PctBox(f, "Offline %", 16, -120, "offlinePct"),
            zonePct = PctBox(f, "Other zone %", 16, -144, "zonePct"),
            standbyPct = PctBox(f, "Standby %", 16, -168, "standbyPct"),
        }

        UI.Text(f, "GameFontNormal", "Bidding", 16, -202)
        db.bid = db.bid or {}
        O.num = {
            seconds = NumBox(f, "Bidding seconds", 16, -222, "seconds", 5, 300),
            outbidSeconds = NumBox(f, "Outbid seconds", 16, -246, "outbidSeconds", 3, 120),
            rollSeconds = NumBox(f, "Roll seconds", 16, -270, "rollSeconds", 5, 120),
            minBid = NumBox(f, "Minimum bid", 16, -294, "minBid", 1, 9999),
        }
        O.mode = UI.Button(f, "", 140, function()
            Db().bid.mode = (Db().bid.mode == "second") and "highest" or "second"
            RefreshOptions()
        end)
        O.mode:SetPoint("TOPLEFT", 220, -222)
        O.auto = UI.Check(f, "Charge the winner automatically", function(on) Db().bid.autoCharge = on end)
        O.auto:SetPoint("TOPLEFT", 214, -244)
        UI.Text(f, "GameFontDisableSmall", "Price: highest = winner pays the bid, second = one more than the second bid. Roll offers always pay the roll price.", 220, -272, 190)

        O.announce = UI.Check(f, "Announce awards in raid chat", function(on) Db().announce = on end)
        O.announce:SetPoint("TOPLEFT", 12, -326)
        O.sync = UI.Check(f, "Share log / externals with officers", function(on) Db().sync = on end)
        O.sync:SetPoint("TOPLEFT", 212, -326)
        O.loot = UI.Check(f, "Show DKP in the Loot Tracker", function(on) Db().showInLoot = on end)
        O.loot:SetPoint("TOPLEFT", 12, -350)
        O.query = UI.Check(f, "Leader answers !dkp", function(on) Db().answerQueries = on end)
        O.query:SetPoint("TOPLEFT", 212, -350)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", RefreshOptions)
    end
    RA.ApplySolidBlackWindow(O.frame, "FULLSCREEN_DIALOG")
    O.frame:Show()
    RefreshOptions()
end

-- Per-boss amounts ----------------------------------------------------------------------------------------------

local function RefreshBoss()
    if not B.frame or not B.frame:IsShown() then return end
    local cfg = Db().bossAwards
    local names = {}
    for name in pairs(cfg.bosses) do names[#names + 1] = name end
    table.sort(names)
    local lines = { ("Default (all other bosses): %d DKP"):format(tonumber(cfg.default) or 0) }
    for _, name in ipairs(names) do lines[#lines + 1] = ("%s: %d DKP"):format(name, tonumber(cfg.bosses[name]) or 0) end
    B.list:SetText(table.concat(lines, "\n"))
end

function DKP.ShowBossWindow()
    if not B.frame then
        local f = UI.Window("RaidAssignmentsDKPBoss", 360, 330, "dkpBoss", "Boss award amounts")
        B.frame = f
        UI.Text(f, "GameFontDisableSmall", "Names are the boss names as the game reports them (Lady Deathwhisper, Professor Putricide...).", 16, -42, 330)
        UI.Text(f, "GameFontHighlight", "Boss", 16, -76)
        B.name = UI.Edit(f, 150, false, 40)
        B.name:SetPoint("TOPLEFT", 56, -71)
        UI.Text(f, "GameFontHighlight", "DKP", 222, -76)
        B.amount = UI.Edit(f, 44, true, 5)
        B.amount:SetPoint("TOPLEFT", 254, -71)
        local set = UI.Button(f, "Set", 60, function()
            local name, n = RA.Trim(B.name:GetText() or ""), tonumber(B.amount:GetText())
            if name == "" or not n then RA.Notice("DKP: enter a boss name and an amount.") return end
            Db().bossAwards.bosses[name] = n
            RefreshBoss()
        end)
        set:SetPoint("TOPLEFT", 16, -102)
        local remove = UI.Button(f, "Remove", 70, function()
            Db().bossAwards.bosses[RA.Trim(B.name:GetText() or "")] = nil
            RefreshBoss()
        end)
        remove:SetPoint("LEFT", set, "RIGHT", 4, 0)
        local pane = UI.Pane(f)
        pane:SetPoint("TOPLEFT", 14, -136)
        pane:SetPoint("BOTTOMRIGHT", -14, 50)
        B.list = UI.Text(pane, "GameFontHighlightSmall", "", 8, -8, 310)
        B.list:SetJustifyV("TOP")
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", RefreshBoss)
    end
    RA.ApplySolidBlackWindow(B.frame, "FULLSCREEN_DIALOG")
    B.frame:Show()
    RefreshBoss()
end

-- Decay -----------------------------------------------------------------------------------------------------------

StaticPopupDialogs["RAIDASSIGNMENTS_DKP_GUILD_DECAY"] = {
    text = "Apply %s%% decay to every guild member? This rewrites the guild notes (the log can undo it).",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data) DKP.Decay("guild", data) end,
    OnShow = function(self)
        self:SetFrameStrata("FULLSCREEN_DIALOG")
        self:SetFrameLevel(200)
    end,
    OnHide = function(self) self:SetFrameStrata("DIALOG") end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

function DKP.ShowDecayWindow()
    if not D.frame then
        local f = UI.Window("RaidAssignmentsDKPDecay", 340, 190, "dkpDecay", "DKP Decay")
        D.frame = f
        UI.Text(f, "GameFontDisableSmall", "Takes a percentage of every positive net DKP (added to Spent).", 16, -42, 308)
        UI.Text(f, "GameFontHighlight", "Percent", 16, -70)
        D.pct = UI.Edit(f, 44, true, 3)
        D.pct:SetPoint("TOPLEFT", 76, -65)
        D.pct:SetText("10")
        local function Pct()
            local n = tonumber(D.pct:GetText())
            if not n or n < 1 or n > 100 then RA.Notice("DKP: percentage from 1 to 100.") return nil end
            return n
        end
        local raid = UI.Button(f, "Decay raid", 100, function()
            local n = Pct()
            if n then DKP.Decay("raid", n) end
        end)
        raid:SetPoint("TOPLEFT", 16, -100)
        local guild = UI.Button(f, "Decay guild...", 110, function()
            local n = Pct()
            if n then StaticPopup_Show("RAIDASSIGNMENTS_DKP_GUILD_DECAY", tostring(n), nil, n) end
        end)
        guild:SetPoint("LEFT", raid, "RIGHT", 6, 0)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
    end
    RA.ApplySolidBlackWindow(D.frame, "FULLSCREEN_DIALOG")
    D.frame:Show()
end

-- Refresh hook used by DKP.lua (the roster window chains its own refresh in DKPWindow.lua).
DKP.RefreshManager = RefreshManager
DKP.RefreshOptions = RefreshOptions
