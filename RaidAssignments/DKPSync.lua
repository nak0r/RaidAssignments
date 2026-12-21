-- RaidAssignments - DKPSync.lua
-- Shares the DKP log and the externals between addon users in the raid.
-- Guild members' DKP live in the guild notes, so every client already sees the
-- amounts; what is shared is the history (who got or paid what, and undos) and the
-- externals' amounts. Only guild officers send; receivers check the sender's guild
-- rank (db.syncMaxRank, 0 = guild master) and drop everything else.
--   * A log entry has a unique id, so receiving it twice changes nothing; an
--     entry is never applied to anyone's DKP here, it is only recorded. "Undone"
--     only ever turns on.
--   * An external carries a version number; the higher version wins.
--   * A joining client sends a digest of what it holds; others answer only if
--     theirs differs. Senders wait a random moment and stay quiet when somebody
--     else already covered the same thing.
-- Messages (addon prefix RADKP, RAID channel, tab separated):
--   L id age by name gain spend kind undone group reason     one log entry
--   E name total spent hours class ver                      one external
--   Q count digest                                          "who has more than this?"

local ADDON, RA = ...
local DKP = RA.DKP

local PREFIX = "RADKP"
local WINDOW = 6 * 3600
local SEND_INTERVAL = 0.3
local KINDS = { charge = true, award = true, raid = true, boss = true, zerosum = true, decay = true, adjust = true, bid = true, roll = true }

local pendingLog, pendingExt = {}, {}  -- [entry id] / [external name] = GetTime() when it may be sent
local outQueue = {}
local queryAt
local heard, answered, rate = {}, {}, {}
local stats = { sent = 0, received = 0 }

local frame = CreateFrame("Frame")
frame:Hide()

local function Db() return DKP.Db() end

local function Me() return RA.StripRealm(UnitName("player") or "") end

local function CanSend()
    local db = Db()
    if not db or not db.enabled or db.sync == false then return false end
    if RaidAssignmentsDB.testMode or (GetNumRaidMembers() or 0) == 0 then return false end
    if DKP.Mode() == "qdkp" then return false end -- QDKP keeps its own log
    local ok = DKP.CanWrite()
    return ok and true or false
end

local function Clean(s, n) return (tostring(s or ""):gsub("[%c\t]", " "):sub(1, n or 60)) end

local function InRaid(name)
    for i = 1, (GetNumRaidMembers() or 0) do
        local n = GetRaidRosterInfo(i)
        if n and RA.StripRealm(n) == name then return true end
    end
    return false
end

local function Find(id)
    for _, e in ipairs(Db().log) do if e.id == id then return e end end
end

local function Digest()
    local n, h = 0, 0
    local cutoff = time() - WINDOW
    for _, e in ipairs(Db().log) do
        if e.t >= cutoff then
            n = n + 1
            h = (h + (tonumber(e.id:sub(-4), 16) or 0) + (e.undone and 131 or 0)) % 1000003
        end
    end
    for _, x in pairs(Db().externals) do h = (h + (x.ver or 0) * 17) % 1000003 end
    return n, h
end

local function LogLine(e)
    return table.concat({ "L", e.id, math.max(0, time() - e.t), Clean(e.by, 20), Clean(e.name, 20), e.g or 0, e.s or 0,
        e.kind or "adjust", e.undone and "1" or "0", Clean(e.group, 40), Clean(e.reason, 60), e.roll or "" }, "\t")
end

local function ExtLine(name, x)
    return table.concat({ "E", name, x.total or 0, x.spent or 0, x.hours or 0, Clean(x.class, 12), x.ver or 1 }, "\t")
end

local function Transmit(line)
    stats.sent = stats.sent + 1
    RA.Log("INFO", "dkp sync: sent %s", (line:gsub("\t", " | ")))
    pcall(SendAddonMessage, PREFIX, line, "RAID")
end

function DKP.OnLogAdded(e)
    if not CanSend() then return end
    pendingLog[e.id] = GetTime() + 2 + math.random() * 4
    frame:Show()
end

function DKP.OnExternalChanged(name)
    if not CanSend() then return end
    pendingExt[name] = GetTime() + 2 + math.random() * 4
    frame:Show()
end

local function QueueAll(minDelay)
    local cutoff = time() - WINDOW
    for _, e in ipairs(Db().log) do
        if e.t >= cutoff then pendingLog[e.id] = GetTime() + minDelay + math.random() * 3 end
    end
    for name in pairs(Db().externals) do pendingExt[name] = GetTime() + minDelay + math.random() * 3 end
    frame:Show()
end

local function ScheduleQuery()
    if (GetNumRaidMembers() or 0) == 0 or not Db() or not Db().enabled or Db().sync == false then return end
    queryAt = GetTime() + 6 + math.random() * 4
    frame:Show()
end

local function SenderAllowed(sender)
    local rank = DKP.GuildRank(sender)
    return rank ~= nil and rank <= (tonumber(Db().syncMaxRank) or 2)
end

local function MergeLog(f)
    local id, age = f[2], tonumber(f[3])
    local gain, spend = tonumber(f[6]), tonumber(f[7])
    local kind = f[8]
    if not id or not id:match("^%x+$") or #id > 16 or not age or not gain or not spend then return end
    if age < 0 or age > 7 * 86400 or math.abs(gain) > 1000000 or math.abs(spend) > 1000000 or not KINDS[kind] then return end
    local name = Clean(f[5], 20)
    if name == "" then return end
    local e = Find(id)
    local undone = (f[9] == "1")
    if e then
        if undone and not e.undone then e.undone = true return true end
        return false
    end
    e = { id = id, t = time() - age, by = Clean(f[4], 20), name = name, g = gain, s = spend, kind = kind,
        undone = undone or nil, group = f[10] ~= "" and Clean(f[10], 40) or nil, reason = f[11] ~= "" and Clean(f[11], 60) or nil,
        roll = tonumber(f[12]) }
    local log = Db().log
    local pos = #log + 1
    while pos > 1 and log[pos - 1].t > e.t do pos = pos - 1 end
    table.insert(log, pos, e)
    while #log > 500 do table.remove(log, 1) end
    return true
end

local function MergeExternal(f)
    local name = Clean(f[2], 12)
    local total, spent, hours, ver = tonumber(f[3]), tonumber(f[4]), tonumber(f[5]), tonumber(f[7])
    if name == "" or name:find("[%d%p%s]") or not (total and spent and hours and ver) then return end
    if math.abs(total) > 1e8 or math.abs(spent) > 1e8 or ver < 1 then return end
    if DKP.IsInGuild(name) then return end
    local mine = Db().externals[name]
    if mine and (mine.ver or 0) >= ver then return false end
    Db().externals[name] = { total = total, spent = spent, hours = hours, class = f[6] ~= "" and f[6] or nil, ver = ver }
    return true
end

local function OnMessage(message, sender)
    sender = RA.StripRealm(sender or "")
    local db = Db()
    if sender == "" or sender == Me() or not db or not db.enabled or db.sync == false then return end
    if not InRaid(sender) then return end
    stats.received = stats.received + 1
    local r = rate[sender]
    if not r or GetTime() - r.start > 10 then r = { start = GetTime(), count = 0 }; rate[sender] = r end
    r.count = r.count + 1
    if r.count > 150 then return end
    local f = {}
    for field in (tostring(message) .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end
    RA.Log("INFO", "dkp sync: received from %s: %s", sender, (tostring(message):gsub("\t", " | ")))
    if f[1] == "L" or f[1] == "E" then
        if not SenderAllowed(sender) then
            RA.Log("INFO", "dkp sync: %s ignored (guild rank not allowed to share DKP)", sender)
            return
        end
        local changed
        if f[1] == "L" then changed = MergeLog(f) else changed = MergeExternal(f) end
        if f[1] == "L" and f[2] then pendingLog[f[2]] = nil end -- covered by what we just heard
        if f[1] == "E" and f[2] then pendingExt[Clean(f[2], 12)] = nil end
        if changed then DKP.RefreshWindow() end
    elseif f[1] == "Q" then
        local theirs = tonumber(f[3])
        if not theirs then return end
        heard[theirs] = GetTime()
        local _, h = Digest()
        if CanSend() and h ~= theirs and not (answered[theirs] and GetTime() - answered[theirs] < 20) then
            answered[theirs] = GetTime()
            QueueAll(1)
        end
    end
end

local function Tick()
    local now = GetTime()
    if not CanSend() then pendingLog, pendingExt = {}, {} end -- only officers send entries; anyone may ask
    if queryAt and now >= queryAt then
        queryAt = nil
        local n, h = Digest()
        if not (heard[h] and now - heard[h] < 20) then
            heard[h] = now
            outQueue[#outQueue + 1] = "Q\t" .. n .. "\t" .. h
        end
    end
    if outQueue[1] then
        Transmit(table.remove(outQueue, 1))
    elseif CanSend() and not RA.InCombat() then
        local bestId, bestAt, kind
        for id, at in pairs(pendingLog) do
            if at <= now and (not bestAt or at < bestAt) then bestId, bestAt, kind = id, at, "L" end
        end
        for name, at in pairs(pendingExt) do
            if at <= now and (not bestAt or at < bestAt) then bestId, bestAt, kind = name, at, "E" end
        end
        if kind == "L" then
            pendingLog[bestId] = nil
            local e = Find(bestId)
            if e then Transmit(LogLine(e)) end
        elseif kind == "E" then
            pendingExt[bestId] = nil
            local x = Db().externals[bestId]
            if x then Transmit(ExtLine(bestId, x)) end
        end
    end
    if not next(pendingLog) and not next(pendingExt) and not outQueue[1] and not queryAt then frame:Hide() end
end

local since = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    since = since + elapsed
    if since < SEND_INTERVAL then return end
    since = 0
    local ok, err = pcall(Tick)
    if not ok then RA.Log("ERROR", "dkp sync tick failed: %s", tostring(err)) end
end)

frame:SetScript("OnEvent", function(self, event, ...)
    local ok, err = pcall(function(...)
        if event == "CHAT_MSG_ADDON" then
            local prefix, message, channel, sender = ...
            if prefix == PREFIX and channel == "RAID" then OnMessage(message, sender) end
        elseif event == "PLAYER_ENTERING_WORLD" then
            ScheduleQuery()
        elseif event == "RAID_ROSTER_UPDATE" then
            local inRaid = (GetNumRaidMembers() or 0) > 0
            if inRaid and not self.wasInRaid then ScheduleQuery() end
            self.wasInRaid = inRaid
        end
    end, ...)
    if not ok then RA.Log("ERROR", "dkp sync %s failed: %s", tostring(event), tostring(err)) end
end)
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("RAID_ROSTER_UPDATE")

function DKP.RequestSync()
    heard = {}
    queryAt = GetTime()
    frame:Show()
    RA.Notice("DKP: asked the raid for missing log entries and externals.")
end

function DKP.SyncStats() return stats.sent, stats.received end
