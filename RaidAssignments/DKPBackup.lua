-- RaidAssignments - DKPBackup.lua
-- DKP snapshots (QDKP's backup / restore, with history).
--   * A snapshot holds total and spent of every player the current DKP source knows
--     (guild mains, this addon's externals and, with QDKP loaded, QDKP's externals).
--   * Up to db.backupMax (5) are kept in RaidAssignmentsDB.dkp.backups; the oldest goes first.
--   * One is taken automatically before a guild decay and before a restore.
--   * Restoring writes the difference to each player as a logged "restore" change (one
--     group, so "Undo whole group" in the Log reverts it). With QDKP loaded the changes go
--     through QDKP and are sent to the guild notes once at the end.
-- Commands: /ras dkp backup [label] | backups | restore <n> (n = 1 newest).

local ADDON, RA = ...
local DKP = RA.DKP

local function Db() return DKP.Db() end

local function List()
    local db = Db()
    db.backups = db.backups or {}
    return db.backups
end
DKP.BackupList = List

local function Me() return RA.StripRealm(UnitName("player") or "") end

-- Takes a snapshot. Returns it, or nil, reason.
function DKP.Backup(label, quiet)
    local db = Db()
    if not db then return nil, "no settings" end
    if IsInGuild() and not DKP.GuildReady() and DKP.Mode() ~= "qdkp" then
        return nil, "the guild roster has not been read yet"
    end
    local data, count = {}, 0
    for name in pairs(DKP.AllPlayers()) do
        local r = DKP.Get(name)
        if r then
            data[name] = { t = math.floor(r.total + 0.5), s = math.floor(r.spent + 0.5) }
            count = count + 1
        end
    end
    if count == 0 then return nil, "nobody has DKP data to back up" end
    local snap = { id = DKP.NewId(), t = time(), by = Me(), label = label and tostring(label):sub(1, 60) or "manual",
        source = DKP.Mode(), count = count, data = data }
    local list = List()
    list[#list + 1] = snap
    local max = math.max(1, tonumber(db.backupMax) or 5)
    while #list > max do table.remove(list, 1) end
    if not quiet then RA.Notice(("DKP: snapshot taken (%d players, %s)."):format(count, snap.label)) end
    if DKP.RefreshBackups then DKP.RefreshBackups() end
    return snap
end

-- Called before risky operations; never blocks them.
function DKP.AutoBackup(label)
    local snap, why = DKP.Backup(label, true)
    if snap then RA.Notice(("DKP: automatic snapshot taken %s (%d players)."):format(label, snap.count))
    else RA.Notice("DKP: automatic snapshot skipped: " .. tostring(why) .. ".") end
end

-- Index 1 = newest.
function DKP.GetBackup(index)
    local list = List()
    return list[#list + 1 - (tonumber(index) or 0)]
end

-- What a restore would change: { { name, dg, ds } }, missing (names no longer known).
function DKP.BackupDiff(snap)
    local changes, missing = {}, {}
    for name, v in pairs(snap.data or {}) do
        local r = DKP.Get(name)
        if not r then
            missing[#missing + 1] = name
        else
            local dg = v.t - math.floor(r.total + 0.5)
            local ds = v.s - math.floor(r.spent + 0.5)
            if dg ~= 0 or ds ~= 0 then changes[#changes + 1] = { name = name, dg = dg, ds = ds } end
        end
    end
    table.sort(changes, function(a, b) return a.name < b.name end)
    table.sort(missing)
    return changes, missing
end

function DKP.Restore(snap)
    if not snap then RA.Notice("DKP: no such snapshot.") return false end
    local ok, why = DKP.CanWrite()
    if not ok then RA.Notice("DKP: " .. why .. ".") return false end
    if snap.source ~= DKP.Mode() then
        RA.Notice(("DKP: note - this snapshot was taken with source %s, now %s."):format(tostring(snap.source), DKP.Mode()))
    end
    local changes, missing = DKP.BackupDiff(snap)
    if #changes == 0 then RA.Notice("DKP: nothing to restore, everyone already matches the snapshot.") return true end
    DKP.AutoBackup("before restore")
    local group = "restore|" .. DKP.NewId()
    local reason = ("restore %s"):format(date("%d %b %H:%M", snap.t))
    local done, failed = 0, {}
    for _, c in ipairs(changes) do
        local okA, err = DKP.Adjust(c.name, c.dg, c.ds, "restore", reason, group, true)
        if okA then done = done + 1 else failed[#failed + 1] = c.name .. " (" .. tostring(err) .. ")" end
    end
    DKP.QDKPUpload()
    RA.Notice(("DKP: restored %d of %d players from the snapshot of %s."):format(done, #changes, date("%d %b %H:%M", snap.t)))
    if #failed > 0 then RA.Notice("DKP: not restored: " .. table.concat(failed, ", ", 1, math.min(#failed, 8)) .. (#failed > 8 and ", ..." or "")) end
    if #missing > 0 then RA.Notice(("DKP: %d players in the snapshot are no longer known (left the guild / removed): skipped."):format(#missing)) end
    DKP.RefreshWindow()
    return done > 0
end

function DKP.DeleteBackup(index)
    local list = List()
    local pos = #list + 1 - (tonumber(index) or 0)
    if not list[pos] then RA.Notice("DKP: no such snapshot.") return false end
    table.remove(list, pos)
    RA.Notice("DKP: snapshot deleted.")
    if DKP.RefreshBackups then DKP.RefreshBackups() end
    return true
end

-- Window -----------------------------------------------------------------------------------------------

local B = {}

StaticPopupDialogs["RAIDASSIGNMENTS_DKP_RESTORE"] = {
    text = "Restore DKP from the snapshot of %s?\n%s\nA snapshot of the current values is taken first, and the log can undo the restore.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data) DKP.Restore(data) end,
    OnShow = function(self) self:SetFrameStrata("FULLSCREEN_DIALOG"); self:SetFrameLevel(200) end,
    OnHide = function(self) self:SetFrameStrata("DIALOG") end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

local function Refresh()
    if not B.frame or not B.frame:IsShown() then return end
    local UI = DKP.UI
    local list = List()
    local rows = {}
    for i = #list, 1, -1 do rows[#rows + 1] = { index = #list + 1 - i, snap = list[i] } end
    B.list.Set(rows, function(r)
        local s = r.snap
        return { tostring(r.index), date("%d %b %Y %H:%M", s.t), s.label or "", tostring(s.count or 0), s.by or "",
            (s.source == "qdkp") and "QDKP" or "own" }, B.selected == s.id
    end)
    local sel
    for _, r in ipairs(rows) do if r.snap.id == B.selected then sel = r.snap end end
    if sel then
        local changes, missing = DKP.BackupDiff(sel)
        B.info:SetText(("Restoring would change %d players%s."):format(#changes,
            #missing > 0 and (", " .. #missing .. " are no longer known") or ""))
    else
        B.info:SetText(UI.GREY .. "Select a snapshot.|r")
    end
end
DKP.RefreshBackups = Refresh

local function Selected()
    for i, s in ipairs(List()) do if s.id == B.selected then return s, #List() + 1 - i end end
end

function DKP.ShowBackups()
    local UI = DKP.UI
    if not B.frame then
        local f = UI.Window("RaidAssignmentsDKPBackups", 520, 330, "dkpBackups", "DKP Snapshots")
        B.frame = f
        UI.Text(f, "GameFontDisableSmall", ("Up to %d snapshots are kept. One is taken automatically before a guild decay and before a restore."):format(
            tonumber(Db().backupMax) or 5), 16, -40, 488)
        UI.Headers(f, 20, -62, {
            { width = 24, text = "#" }, { width = 120, text = "Taken" }, { width = 150, text = "Label" },
            { width = 60, text = "Players" }, { width = 80, text = "By" }, { width = 44, text = "Source" },
        })
        local pane = UI.Pane(f)
        pane:SetPoint("TOPLEFT", 16, -80)
        pane:SetWidth(488)
        pane:SetHeight(150)
        local _, child = UI.Scroll(pane, 460)
        B.list = UI.List(child, { { 24 }, { 120 }, { 150 }, { 60 }, { 80 }, { 44 } },
            function(r) B.selected = r.snap.id; Refresh() end)
        B.info = UI.Text(f, "GameFontHighlightSmall", "", 16, -238, 488)

        UI.Text(f, "GameFontHighlight", "Label", 16, -264)
        B.label = UI.Edit(f, 150, false, 60)
        B.label:SetPoint("TOPLEFT", 60, -259)
        local take = UI.Button(f, "Take snapshot", 110, function()
            local l = RA.Trim(B.label:GetText() or "")
            DKP.Backup(l ~= "" and l or nil)
            B.label:SetText("")
        end)
        take:SetPoint("LEFT", B.label, "RIGHT", 6, 0)
        local restore = UI.Button(f, "Restore...", 90, function()
            local s = Selected()
            if not s then RA.Notice("DKP: select a snapshot first.") return end
            local changes = DKP.BackupDiff(s)
            StaticPopup_Show("RAIDASSIGNMENTS_DKP_RESTORE", date("%d %b %H:%M", s.t),
                ("%d players will change."):format(#changes), s)
        end)
        restore:SetPoint("TOPLEFT", 16, -290)
        local del = UI.Button(f, "Delete", 70, function()
            local s, index = Selected()
            if s then DKP.DeleteBackup(index); B.selected = nil end
        end)
        del:SetPoint("LEFT", restore, "RIGHT", 4, 0)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", Refresh)
    end
    RA.ApplySolidBlackWindow(B.frame, "FULLSCREEN_DIALOG")
    B.frame:Show()
    Refresh()
end

-- /ras dkp backup [label] | backups | restore <n>
function DKP.BackupCommand(cmd, rest)
    if cmd == "backup" then
        DKP.Backup(rest ~= "" and rest or nil)
    elseif cmd == "backups" then
        DKP.ShowBackups()
    elseif cmd == "restore" then
        local n = tonumber(rest)
        local s = n and DKP.GetBackup(n)
        if not s then RA.Notice("DKP: /ras dkp restore <n>  (1 = newest snapshot; /ras dkp backups lists them)") return end
        local changes = DKP.BackupDiff(s)
        StaticPopup_Show("RAIDASSIGNMENTS_DKP_RESTORE", date("%d %b %H:%M", s.t), ("%d players will change."):format(#changes), s)
    end
end
