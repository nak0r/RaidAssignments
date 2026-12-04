-- RaidAssignments - Sync.lua
-- Peer detection & assignment syncing (WoW 3.3.5a prefix max length = 16 chars).

local ADDON, RA = ...
local Sync = RA.Sync
local Peers = RA.Peers

Sync.PREFIX = "RA"
Sync.DEBOUNCE = 0.35

Peers.users = {} -- [playerName] = { version = "...", class = "PALADIN", seenAt = GetTime(), updatedAt = "YYYY-MM-DD HH:MM:SS" }

local syncSeq = 0
local pendingSyncFrame = CreateFrame("Frame")
pendingSyncFrame:Hide()
local syncTimer = 0
local stagedSyncs = {}

function Peers.DetectPlayerClassInGroup(cleanName)
    if not cleanName or cleanName == "" then return nil end
    local me = RA.StripRealm(UnitName("player"))
    if cleanName == me then
        return select(2, UnitClass("player"))
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name and RA.StripRealm(name) == cleanName and class then
                return class
            end
        end
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) and RA.StripRealm(UnitName(unit)) == cleanName then
                return select(2, UnitClass(unit))
            end
        end
    end
    return nil
end

function Sync.GetAddonMessageChannel()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return nil end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        return "RAID"
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return nil
end

function Peers.BroadcastPing(kind)
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    local ver = tostring(GetAddOnMetadata(ADDON, "Version") or "0.0.0")
    local _, playerClass = UnitClass("player")
    pcall(SendAddonMessage, Sync.PREFIX, (kind or "HELLO") .. "\t" .. ver .. "\t" .. tostring(playerClass or ""), ch)
end

function Peers.Record(sender, ver, classToken)
    local clean = RA.StripRealm(sender)
    local me = RA.StripRealm(UnitName("player"))
    if not clean or clean == "" or clean == me then return end
    local prev = Peers.users[clean]
    local isNew = (prev == nil)
    local resolvedVer = (ver and ver ~= "" and ver ~= "?") and ver or (prev and prev.version) or "?"
    local resolvedClass = (classToken and classToken ~= "") and classToken
        or Peers.DetectPlayerClassInGroup(clean)
        or (prev and prev.class)
        or nil
    Peers.users[clean] = {
        version = resolvedVer,
        class = resolvedClass,
        seenAt = GetTime(),
        updatedAt = date("%Y-%m-%d %H:%M:%S"),
    }
    if isNew then
        RA.Log("INFO", "detected RaidAssignments peer: %s (v%s)", clean, tostring(resolvedVer))
    end
    if RA.UI.RefreshPeersWindow then RA.UI.RefreshPeersWindow() end
end

function Peers.PruneByCurrentGroup(skipWindowRefresh)
    local inGroup = {}
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name then
                local clean = RA.StripRealm(name)
                inGroup[clean] = true
                if Peers.users[clean] and class and not Peers.users[clean].class then
                    Peers.users[clean].class = class
                end
            end
        end
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) then
                local clean = RA.StripRealm(UnitName(unit))
                inGroup[clean] = true
                if Peers.users[clean] and not Peers.users[clean].class then
                    Peers.users[clean].class = select(2, UnitClass(unit))
                end
            end
        end
    end
    for name in pairs(Peers.users) do
        if not inGroup[name] then
            Peers.users[name] = nil
        end
    end
    if not skipWindowRefresh and RA.UI.RefreshPeersWindow then
        RA.UI.RefreshPeersWindow()
    end
end

function Peers.CountGroupUsers()
    if not Sync.GetAddonMessageChannel() then
        return 0, false
    end
    local remoteCount = 0
    for _ in pairs(Peers.users) do
        remoteCount = remoteCount + 1
    end
    local totalInGroup = remoteCount + (UnitName("player") and 1 or 0)
    return totalInGroup, true
end

local function SenderCanPushSync(sender)
    local clean = RA.StripRealm(sender)
    if not clean or clean == "" then return false end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, rank = GetRaidRosterInfo(i)
            if name and RA.StripRealm(name) == clean then
                return (rank or 0) >= 1
            end
        end
        return false
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) and RA.StripRealm(UnitName(unit)) == clean then
                return true
            end
        end
    end
    return false
end

local function SendSyncLines(lines)
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    for _, line in ipairs(lines) do
        if #line <= 250 then
            pcall(SendAddonMessage, Sync.PREFIX, line, ch)
        end
    end
end

local function EscapeSyncField(s)
    s = tostring(s or "")
    s = s:gsub("[\r\n\t\031]", " ")
    return s
end

function Sync.PushFull()
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end

    syncSeq = syncSeq + 1
    local seq = tostring(syncSeq)
    local store = RaidAssignmentsDB.assignments or {}
    local rt = RaidAssignmentsDB.rosterTanks or {}

    SendSyncLines({ "SYNC_BEGIN\t" .. seq })

    local batch = {}
    local function FlushBatch()
        if #batch > 0 then
            SendSyncLines(batch)
            batch = {}
        end
    end

    for key, val in pairs(store) do
        if type(val) == "table" then
            local line
            if val.hymn ~= nil or val.mtt ~= nil then
                line = table.concat({
                    "C", seq, tostring(key),
                    tostring(val.hymn or "-"),
                    tostring(val.mtt or "-"),
                }, "\t")
            elseif val.raider1 or val.raider2 or val.raider3 or val.raider4 then
                line = table.concat({
                    "M", seq, tostring(key),
                    tostring(val.raider1 or "-"),
                    tostring(val.raider2 or "-"),
                    tostring(val.raider3 or "-"),
                    tostring(val.raider4 or "-"),
                }, "\t")
            else
                line = table.concat({
                    "A", seq, tostring(key),
                    tostring(val.player or "-"),
                    tostring(val.target or "-"),
                }, "\t")
            end
            table.insert(batch, line)
            if #batch >= 6 then FlushBatch() end
        end
    end
    FlushBatch()

    SendSyncLines({
        table.concat({
            "T", seq,
            tostring(rt.mt or "-"),
            tostring(rt.ma or "-"),
            tostring(rt.third or "-"),
            tostring(rt.heal1 or "-"),
            tostring(rt.heal2 or "-"),
            tostring(rt.heal3 or "-"),
            tostring(rt.heal4 or "-"),
            tostring(rt.heal5 or "-"),
            tostring(rt.heal6 or "-"),
        }, "\t"),
        "SYNC_END\t" .. seq,
    })

    -- Sync only finalized/accepted MS changes between leader and assistants.
    if RA.MS and RA.MS.ExportAcceptedSync then
        local msPayload = RA.MS.ExportAcceptedSync()
        local msLines = {
            table.concat({
                "MS_BEGIN",
                seq,
                tostring(msPayload.epoch or 0),
                msPayload.accepted and "1" or "0",
                EscapeSyncField(msPayload.updatedBy or ""),
            }, "\t"),
        }
        if msPayload.accepted and type(msPayload.items) == "table" then
            for _, packed in ipairs(msPayload.items) do
                local name, spec = tostring(packed):match("^([^\031]+)\031(.*)$")
                if name and name ~= "" then
                    table.insert(msLines, table.concat({
                        "MS_ITEM",
                        seq,
                        EscapeSyncField(name),
                        EscapeSyncField(spec or ""),
                    }, "\t"))
                end
            end
        end
        table.insert(msLines, "MS_END\t" .. seq)
        SendSyncLines(msLines)
    end

    RA.Log("DEBUG", "pushed full sync seq=%s to %s", seq, ch)
end

pendingSyncFrame:SetScript("OnUpdate", function(self, elapsed)
    syncTimer = syncTimer - elapsed
    if syncTimer <= 0 then
        self:Hide()
        Sync.PushFull()
    end
end)

function Sync.SchedulePush()
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    if not Sync.GetAddonMessageChannel() then return end
    syncTimer = Sync.DEBOUNCE
    pendingSyncFrame:Show()
end

local function DecodeVal(v)
    if not v or v == "-" or v == "" then return nil end
    return v
end

function Sync.HandleAddonMessage(prefix, message, channel, sender)
    if prefix ~= Sync.PREFIX or not message then return end
    local cleanSender = RA.StripRealm(sender)
    local me = RA.StripRealm(UnitName("player"))
    if not cleanSender or cleanSender == me then return end

    local parts = {}
    for field in (message .. "\t"):gmatch("([^\t]*)\t") do
        table.insert(parts, field)
    end
    local op = parts[1]

    if op == "HELLO" or op == "ACK" then
        Peers.Record(cleanSender, parts[2], parts[3])
        if RA.UI.UpdateHeaderStatus then RA.UI.UpdateHeaderStatus() end
        if op == "HELLO" then
            Peers.BroadcastPing("ACK")
            if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
                Sync.SchedulePush()
            end
        end
        return
    end

    if op == "REQ_SYNC" then
        Peers.Record(cleanSender, "?", nil)
        if RA.UI.UpdateHeaderStatus then RA.UI.UpdateHeaderStatus() end
        if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
            Sync.SchedulePush()
        end
        return
    end

    -- State-mutating sync packets are only accepted from raid leader/assistant
    -- (or party members in a 5-man group).
    if not SenderCanPushSync(cleanSender) then
        RA.Log("DEBUG", "ignored sync packet (%s) from non-privileged sender %s", tostring(op), cleanSender)
        return
    end

    if op == "SYNC_BEGIN" then
        local seq = parts[2] or "0"
        stagedSyncs[cleanSender] = {
            seq = seq,
            assignments = {},
            tanks = {},
            ms = stagedSyncs[cleanSender] and stagedSyncs[cleanSender].ms or nil,
        }
    elseif op == "A" then
        local seq, key, p, t = parts[2], parts[3], parts[4], parts[5]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                player = DecodeVal(p),
                target = DecodeVal(t),
            }
        end
    elseif op == "C" then
        local seq, key = parts[2], parts[3]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                hymn = DecodeVal(parts[4]),
                mtt = DecodeVal(parts[5]),
            }
        end
    elseif op == "M" then
        local seq, key = parts[2], parts[3]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                raider1 = DecodeVal(parts[4]),
                raider2 = DecodeVal(parts[5]),
                raider3 = DecodeVal(parts[6]),
                raider4 = DecodeVal(parts[7]),
            }
        end
    elseif op == "T" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq then
            st.tanks = {
                mt = DecodeVal(parts[3]),
                ma = DecodeVal(parts[4]),
                third = DecodeVal(parts[5]),
                heal1 = DecodeVal(parts[6]),
                heal2 = DecodeVal(parts[7]),
                heal3 = DecodeVal(parts[8]),
                heal4 = DecodeVal(parts[9]),
                heal5 = DecodeVal(parts[10]),
                heal6 = DecodeVal(parts[11]),
            }
        end
    elseif op == "SYNC_END" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq then
            Peers.Record(cleanSender, nil, nil)
            if RA.UI.UpdateHeaderStatus then RA.UI.UpdateHeaderStatus() end
            RaidAssignmentsDB.assignments = st.assignments
            RaidAssignmentsDB.rosterTanks = st.tanks
            st.seq = nil
            RA.Log("INFO", "applied synced assignments from %s (seq=%s)", cleanSender, tostring(seq))
            if RA.UI.frame and RA.UI.frame:IsShown() and not RaidAssignmentsDB.testMode and RA.UI.BuildRows then
                RA.UI.BuildRows()
            end
        end
    elseif op == "MS_BEGIN" then
        local seq = parts[2] or "0"
        local st = stagedSyncs[cleanSender] or {}
        st.ms = {
            seq = seq,
            epoch = tonumber(parts[3]) or 0,
            accepted = (parts[4] == "1"),
            updatedBy = DecodeVal(parts[5]) or cleanSender,
            items = {},
        }
        stagedSyncs[cleanSender] = st
    elseif op == "MS_ITEM" then
        local seq, name, spec = parts[2], parts[3], parts[4]
        local st = stagedSyncs[cleanSender]
        if st and st.ms and st.ms.seq == seq and name and name ~= "" then
            table.insert(st.ms.items, name .. "\031" .. tostring(spec or ""))
        end
    elseif op == "MS_END" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        if st and st.ms and st.ms.seq == seq then
            local msPayload = st.ms
            st.ms = nil
            if not st.seq then
                stagedSyncs[cleanSender] = nil
            end
            Peers.Record(cleanSender, nil, nil)
            if RA.UI.UpdateHeaderStatus then RA.UI.UpdateHeaderStatus() end
            if RA.MS and RA.MS.ApplyAcceptedSync then
                RA.MS.ApplyAcceptedSync(msPayload, cleanSender)
            end
        end
    end
end
