-- RaidAssignments - DKPManager.lua
-- DKP Manager: the small home window (Pug Tools "Open DKP" or /ras dkp). Raid award,
-- decay, and the Options popup. Everything per player lives
-- in the roster window (DKPWindow.lua).

local ADDON, RA = ...
local DKP = RA.DKP
local UI = DKP.UI

local W = {}   -- widgets of the manager
local O = {}   -- widgets of the options window
local D = {}   -- widgets of the decay window

local function Db() return DKP.Db() end

-- Manager ---------------------------------------------------------------------------------------------

local function RefreshManager()
    if not W.frame or not W.frame:IsShown() then return end
    local db = Db()
    local ok, why = DKP.CanWrite()
    local sent, received = 0, 0
    if DKP.SyncStats then sent, received = DKP.SyncStats() end
    W.status:SetText(("Mode: %s\n%s  |  sync: %d sent, %d received"):format(DKP.ModeText(),
        ok and (UI.GREEN .. "you can change DKP|r") or (UI.RED .. why .. "|r"), sent, received))
end

function DKP.ShowWindow()
    if not W.frame then
        local f = UI.Window("RaidAssignmentsDKPManager", 400, 306, "dkpManager", "DKP Manager")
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
        UI.Text(f, "GameFontDisableSmall", "Goes to everyone online in the raid, plus standby.", 16, -152, 368)

        local decay = UI.Button(f, "Decay...", 80, function() DKP.ShowDecayWindow() end)
        decay:SetPoint("TOPLEFT", 16, -184)
        local post = UI.Button(f, "Post top 15", 90, function() DKP.Post(15) end)
        post:SetPoint("LEFT", decay, "RIGHT", 4, 0)
        local refresh = UI.Button(f, "Refresh notes", 100, function()
            DKP.RequestRoster(true)
            RefreshManager()
        end)
        refresh:SetPoint("LEFT", post, "RIGHT", 4, 0)
        local export = UI.Button(f, "Export...", 80, function() DKP.ShowExport("standings") end)
        export:SetPoint("TOPLEFT", 16, -212)
        local backups = UI.Button(f, "Snapshots...", 100, function() DKP.ShowBackups() end)
        backups:SetPoint("LEFT", export, "RIGHT", 4, 0)

        UI.Text(f, "GameFontDisableSmall", "Everything per player (charge, award, history, bidding) is in the Roster window.", 16, -246, 368)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", function() DKP.RequestRoster(); RefreshManager() end)
    end
    RA.ApplySolidBlackWindow(W.frame, "FULLSCREEN_DIALOG")
    W.frame:Show()
    RefreshManager()
end

-- Options ---------------------------------------------------------------------------------------------------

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
    DKP.BidCfg() -- fills in any bidding setting that was never saved
    O.source:SetText("Source: " .. tostring(db.source))
    O.notes:SetText("Notes: " .. tostring(db.noteType))
    for key, eb in pairs(O.num) do if not eb:HasFocus() then eb:SetText(tostring(db.bid[key] or 0)) end end
    O.announce:SetChecked(db.announce)
    O.sync:SetChecked(db.sync ~= false)
    O.loot:SetChecked(db.showInLoot)
    O.query:SetChecked(db.answerQueries)
    O.whisper:SetChecked(db.whisperQueries)
    O.others:SetChecked(db.queryOthers ~= false)
    O.qlog:SetChecked(db.queryLog ~= false)
    O.hide:SetChecked(db.hideQueries ~= false)
end

function DKP.ShowOptions()
    if not O.frame then
        local f = UI.Window("RaidAssignmentsDKPOptions", 420, 406, "dkpOptions", "DKP Options")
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

        UI.Text(f, "GameFontNormal", "Bidding", 16, -100)
        O.num = {
            seconds = NumBox(f, "Bidding seconds", 16, -120, "seconds", 5, 300),
            outbidSeconds = NumBox(f, "Outbid seconds", 16, -144, "outbidSeconds", 3, 120),
            rollSeconds = NumBox(f, "Roll seconds", 16, -168, "rollSeconds", 5, 120),
            minBid = NumBox(f, "Minimum bid", 16, -192, "minBid", 1, 9999),
        }

        O.announce = UI.Check(f, "Announce awards in raid chat", function(on) Db().announce = on end)
        O.announce:SetPoint("TOPLEFT", 12, -224)
        O.sync = UI.Check(f, "Share log / externals with officers", function(on) Db().sync = on end)
        O.sync:SetPoint("TOPLEFT", 212, -224)
        O.loot = UI.Check(f, "Show DKP in the Loot Tracker", function(on) Db().showInLoot = on end)
        O.loot:SetPoint("TOPLEFT", 12, -248)
        O.query = UI.Check(f, "Leader answers !dkp", function(on) Db().answerQueries = on end)
        O.query:SetPoint("TOPLEFT", 212, -248)

        UI.Text(f, "GameFontNormal", "Whisper queries", 16, -280)
        O.whisper = UI.Check(f, "Answer ?dkp / !dkp / ?log whispers", function(on) Db().whisperQueries = on end)
        O.whisper:SetPoint("TOPLEFT", 12, -296)
        O.others = UI.Check(f, "Allow ?dkp <name>", function(on) Db().queryOthers = on end)
        O.others:SetPoint("TOPLEFT", 252, -296)
        O.qlog = UI.Check(f, "Allow ?log", function(on) Db().queryLog = on end)
        O.qlog:SetPoint("TOPLEFT", 12, -320)
        O.hide = UI.Check(f, "Hide query whispers", function(on) Db().hideQueries = on end)
        O.hide:SetPoint("TOPLEFT", 252, -320)
        UI.Text(f, "GameFontDisableSmall", "With QDKP loaded and its own whisper answers on, the ? forms are left to QDKP.", 16, -348, 388)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", RefreshOptions)
    end
    RA.ApplySolidBlackWindow(O.frame, "FULLSCREEN_DIALOG")
    O.frame:Show()
    RefreshOptions()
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
