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
local stagedSyncs = {}

-- Sync revision state. In memory only and reset whenever this player joins or
-- leaves a group (Sync.ResetSession), so a stale number from an old session can
-- never outrank the current group's data.
--   rev       0 = "nothing vouched for yet in this group session"
--   revAuthor who made that revision (tie-break when two edits share a number)
Sync.rev = 0
Sync.revAuthor = ""
local editPending = false   -- local edit made but not pushed yet
local editTimer = nil       -- debounce before pushing a local edit
local maxPeerRev = 0        -- highest revision announced by peers (HELLO/ACK) this session
local respTimer = nil       -- delay before answering a HELLO / REQ_SYNC
local resyncFails = {}      -- [sender] = consecutive unusable syncs
local resyncGaveUpAt = {}   -- [sender] = GetTime() when we stopped asking
local RESYNC_MAX_TRIES = 3
local RESYNC_RETRY_AFTER = 60 -- seconds before asking a sender again after giving up
local lastResyncAt = 0
local SYNC_WATCHDOG = 15    -- seconds a sync may take from BEGIN to END
local stagedLive = {} -- [sender] = in-flight live MS list
local stagedEdits = {} -- [sender] = in-flight "leader edited the finalized list" report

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
    end
    return nil
end

function Sync.GetAddonMessageChannel()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return nil end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        return "RAID"
    end
    return nil
end

-- target set: whisper the ping to that player only (used for ACK, so a HELLO
-- gets one small answer per peer instead of every peer broadcasting to the raid).
function Peers.BroadcastPing(kind, target)
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    local ver = tostring(GetAddOnMetadata(ADDON, "Version") or "0.0.0")
    local _, playerClass = UnitClass("player")
    local line = (kind or "HELLO") .. "\t" .. ver .. "\t" .. tostring(playerClass or "") .. "\t" .. tostring(Sync.rev or 0)
    if target and target ~= "" then
        Sync.Send(line, "WHISPER", target)
    else
        Sync.Send(line, ch)
    end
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

-- Mode a group member is in (same names as the title-bar indicator): raid
-- leader, raid assistant, read-only raid member, or not in a raid.
function Peers.GetGroupMode(cleanName)
    if not cleanName or cleanName == "" then return nil end
    local me = RA.StripRealm(UnitName("player"))
    if (GetNumRaidMembers() or 0) > 0 then
        if cleanName == me then
            return RA.ModeFromRank(RA.PlayerRank())
        end
        for i = 1, GetNumRaidMembers() do
            local name, rank = GetRaidRosterInfo(i)
            if name and RA.StripRealm(name) == cleanName then
                return RA.ModeFromRank(rank or 0)
            end
        end
        return nil
    end
    return "NO RAID"
end

Peers.MODE_TAGS = {
    ["LEADER"] = "|cff33ff99[LEADER]|r",
    ["ASSIST"] = "|cff66ccff[ASSIST]|r",
    ["READ-ONLY"] = "|cffff5555[READ-ONLY]|r",
    ["NO RAID"] = "|cffaaaaaa[NO RAID]|r",
}

function Peers.CountGroupUsers()
    if not Sync.GetAddonMessageChannel() then
        return 0, false
    end
    local remoteCount = 0
    for _ in pairs(Peers.users) do
        remoteCount = remoteCount + 1
    end
    -- Other players only: the header shows 0 when nobody else has the addon
    -- (you still appear in the tooltip).
    return remoteCount, true
end

local function SenderIsRaidLeader(sender)
    local clean = RA.StripRealm(sender)
    if not clean or clean == "" then return false end
    for i = 1, (GetNumRaidMembers() or 0) do
        local name, rank = GetRaidRosterInfo(i)
        if name and RA.StripRealm(name) == clean then
            return (rank or 0) >= 2
        end
    end
    return false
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
    end
    return false
end

-- Outgoing lines are paced (a few per tick) so a big full sync cannot flood the
-- server's addon-message throttle and silently lose the lines at the end.
local SEND_PER_TICK, SEND_INTERVAL = 2, 0.1   -- about 20 lines a second
local sendQueue, sendQueueHead, sendQueueTail = {}, 1, 0
-- MS list traffic (live list, accepted list, request/cancel/finalize/edit
-- notes) has its own queue that is NOT held in combat, so MS changes reach the
-- other addon users during a fight. It shares the same pacing budget and goes
-- first; everything else waits for combat to end as before.
local msQueue, msQueueHead, msQueueTail = {}, 1, 0
local sendFrame = CreateFrame("Frame")
sendFrame:Hide()
local sendTimer = 0
local heldLines = {} -- lines queued during combat (no duplicates while held)

-- MS_* (accepted list, request, cancel, finalize, want), ML_* (live list) and
-- MSE_* (edit notes) lines.
function Sync.IsMSLine(line)
    if type(line) ~= "string" then return false end
    return line:find("^MS_") ~= nil or line:find("^ML_") ~= nil or line:find("^MSE_") ~= nil
end

-- A whisper can sit in the queue (e.g. through a fight); by the time it goes out
-- the target may have logged off or left. Whispering them then prints "No player
-- named ... is currently playing", so such lines are dropped.
local function WhisperTargetOnline(target)
    local clean = RA.StripRealm(target)
    for i = 1, (GetNumRaidMembers() or 0) do
        local name, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
        if name and RA.StripRealm(name) == clean then return online and true or false end
    end
    return false
end

-- Both queues keep sending in combat (~20 lines/s, cheap), so a sync that was
-- already on its way when a pull starts is not cut in half. New full pushes
-- are not built in combat (see Sync.PushFull).
local function StartSending()
    if msQueue[msQueueHead] or sendQueue[sendQueueHead] then
        sendFrame:Show()
    end
end

local function SendItem(item)
    if item.ch ~= "WHISPER" or WhisperTargetOnline(item.target) then
        pcall(SendAddonMessage, Sync.PREFIX, item.line, item.ch, item.target)
    end
end

sendFrame:SetScript("OnUpdate", function(self, elapsed)
    sendTimer = sendTimer - elapsed
    if sendTimer > 0 then return end
    sendTimer = SEND_INTERVAL
    local budget = SEND_PER_TICK
    while budget > 0 do
        local item = msQueue[msQueueHead]
        if not item then break end
        msQueue[msQueueHead] = nil
        msQueueHead = msQueueHead + 1
        SendItem(item)
        budget = budget - 1
    end
    if not msQueue[msQueueHead] then
        msQueue, msQueueHead, msQueueTail = {}, 1, 0
    end
    while budget > 0 do
        local item = sendQueue[sendQueueHead]
        if not item then break end
        sendQueue[sendQueueHead] = nil
        sendQueueHead = sendQueueHead + 1
        SendItem(item)
        budget = budget - 1
    end
    if not sendQueue[sendQueueHead] then
        sendQueue, sendQueueHead, sendQueueTail = {}, 1, 0
        heldLines = {}
    end
    if msQueue[msQueueHead] or sendQueue[sendQueueHead] then return end
    self:Hide()
end)

local function Enqueue(line, ch, target)
    if #line > 250 then return end
    if Sync.IsMSLine(line) then
        msQueueTail = msQueueTail + 1
        msQueue[msQueueTail] = { line = line, ch = ch, target = target }
        return
    end
    if RA.InCombat() then
        -- The same line queued twice during combat (HELLO, REQ_SYNC, INST...) is sent once.
        local key = ch .. "\001" .. tostring(target or "") .. "\001" .. line
        if heldLines[key] then return end
        heldLines[key] = true
    end
    sendQueueTail = sendQueueTail + 1
    sendQueue[sendQueueTail] = { line = line, ch = ch, target = target }
end

-- Every addon message goes through here: paced, and held during combat
-- (except MS list traffic, see msQueue).
function Sync.Send(line, ch, target)
    ch = ch or Sync.GetAddonMessageChannel()
    if not ch or not line then return end
    Enqueue(line, ch, target)
    StartSending()
end

local function SendSyncLines(lines, chOverride, target)
    local ch = chOverride or Sync.GetAddonMessageChannel()
    if not ch then return end
    for _, line in ipairs(lines) do
        Enqueue(line, ch, target)
    end
    StartSending()
end

local function EscapeSyncField(s)
    s = tostring(s or "")
    s = s:gsub("[\r\n\t\031]", " ")
    return s
end

-- Finalize fields shared by MS_BEGIN and ML_BEGIN (appended at the end, so
-- older clients ignore them): finalized flag, window length, edited-by name.
local function FinalizeFields(p)
    return (p.finalized and "1" or "0"), tostring(tonumber(p.win) or 0), EscapeSyncField(p.editedBy or "-")
end

local function ParseFinalizeFields(dst, fin, win, by)
    if fin == "1" then dst.finalized = true elseif fin == "0" then dst.finalized = false end -- nil: older client
    dst.win = tonumber(win)
    if by and by ~= "" and by ~= "-" then dst.editedBy = by end
end

-- Builds the MS_BEGIN .. MS_END block. force=true tells receivers to apply it
-- regardless of their epoch counter (used for explicit Accept/Clear clicks).
function Sync.BuildMSLines(seq, force)
    local msPayload = (RA.MS and RA.MS.ExportAcceptedSync and RA.MS.ExportAcceptedSync())
        or { epoch = 0, accepted = false, updatedBy = "", items = {} }
    local msLines = {
        table.concat({
            "MS_BEGIN",
            seq,
            tostring(msPayload.epoch or 0),
            msPayload.accepted and "1" or "0",
            EscapeSyncField(msPayload.updatedBy or ""),
            force and "1" or "0",
            msPayload.closedAgo and tostring(msPayload.closedAgo) or "-",
            FinalizeFields(msPayload),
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
    return msLines
end

-- A newly promoted raid leader asks the group for the current MS list; the
-- answer is whispered back to them directly.
function Sync.BroadcastMSWant()
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    Sync.Send("MS_WANT", ch)
end

function Sync.WhisperMS(target)
    if not target or target == "" or not Sync.GetAddonMessageChannel() then return end
    syncSeq = syncSeq + 1
    SendSyncLines(Sync.BuildMSLines(tostring(syncSeq), false), "WHISPER", target)
    RA.Log("DEBUG", "whispered MS list to %s (seq=%d)", target, syncSeq)
end

-- Tell the other addon users an MS request started/was cancelled so they
-- cannot start a competing one.
function Sync.BroadcastMSRequest(seconds)
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    Sync.Send("MS_REQ\t" .. tostring(seconds or 60), ch)
end

-- The list was finalized with the Finalize List button.
function Sync.BroadcastMSFinalized()
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    Sync.Send("MS_FIN", ch)
end

-- The raid leader edited and re-accepted an already finalized list: send the
-- readable change lines so every peer can show them.
function Sync.BroadcastMSEdit(changeLines)
    if not Sync.GetAddonMessageChannel() or type(changeLines) ~= "table" or #changeLines == 0 then return end
    syncSeq = syncSeq + 1
    local seq = tostring(syncSeq)
    local out = { "MSE_B\t" .. seq }
    for _, text in ipairs(changeLines) do
        table.insert(out, table.concat({ "MSE_L", seq, EscapeSyncField(text):sub(1, 200) }, "\t"))
    end
    table.insert(out, "MSE_E\t" .. seq)
    SendSyncLines(out)
end

function Sync.BroadcastMSCancel(kept)
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    Sync.Send("MS_CANCEL\t" .. (kept and "1" or "0"), ch)
end

-- Push only the accepted MS list (small), used right after Accept Changes.
function Sync.PushMS(force)
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    syncSeq = syncSeq + 1
    SendSyncLines(Sync.BuildMSLines(tostring(syncSeq), force and true or false))
    RA.Log("DEBUG", "pushed MS sync seq=%d to %s (force=%s)", syncSeq, ch, tostring(force and true or false))
end

-- Live MS list (leader/assistant -> everyone). Several entries are packed into
-- one message to keep traffic low; the receiver stages them until ML_END.
function Sync.PushLive(snap)
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    if type(snap) ~= "table" then return end
    -- Sent in combat too (MS lines bypass the combat hold), so peers see MS
    -- changes during a fight.
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    syncSeq = syncSeq + 1
    local seq = tostring(syncSeq)
    local lines = {
        table.concat({
            "ML_BEGIN", seq, tostring(snap.phase or "N"),
            snap.accepted and "1" or "0",
            snap.closedAgo and tostring(snap.closedAgo) or "-",
            FinalizeFields(snap),
        }, "\t"),
    }
    local cur = "ML_ITEMS\t" .. seq
    local hasItems = false
    for _, packed in ipairs(snap.items or {}) do
        local name, spec = tostring(packed):match("^([^\031]+)\031(.*)$")
        if name then
            local piece = "\t" .. EscapeSyncField(name) .. "\031" .. EscapeSyncField(spec)
            if #cur + #piece > 230 and hasItems then
                table.insert(lines, cur)
                cur = "ML_ITEMS\t" .. seq
                hasItems = false
            end
            cur = cur .. piece
            hasItems = true
        end
    end
    if hasItems then table.insert(lines, cur) end
    table.insert(lines, "ML_END\t" .. seq)
    SendSyncLines(lines)
    RA.Log("DEBUG", "pushed live MS list seq=%d (%d entries, phase=%s)", syncSeq, #(snap.items or {}), tostring(snap.phase))
end

-- ---------------------------------------------------------------------------
-- Sync hardening helpers
--
-- Protocol (older clients ignore the extra fields and keep working):
--   SYNC_BEGIN <seq> <rev> <author>   ... A/C/M/T/LR lines ...   SYNC_END <seq> <lineCount>
--   HELLO/ACK  <version> <class> <rev>
-- A receiver only applies a sync that is complete (lineCount matches), newer
-- than what it has, and not about to be overwritten by an unsent local edit.
-- ---------------------------------------------------------------------------
local function HasAnyValue(t)
    if type(t) ~= "table" then return false end
    for _, v in pairs(t) do
        if type(v) == "table" then
            if HasAnyValue(v) then return true end
        elseif v ~= nil and v ~= false and v ~= "" then
            return true
        end
    end
    return false
end

local function StateIsEmpty(assignments, tanks, loot)
    return not HasAnyValue(assignments) and not HasAnyValue(tanks) and (loot == nil or loot == "")
end

function Sync.LocalIsEmpty()
    local db = RaidAssignmentsDB
    if not db then return true end
    return StateIsEmpty(db.assignments, db.rosterTanks, db.lootRules)
end

-- The group's natural authority: the raid leader.
function Sync.IsAuthority()
    if (GetNumRaidMembers() or 0) > 0 then
        return RA.PlayerIsRaidLeader() and true or false
    end
    return false
end

-- May this client push its state in answer to someone else's request?
-- Only if it has data it can vouch for: it edited or received something in this
-- group session (rev > 0), or it is the group's leader holding real data.
function Sync.CanRespond()
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return false end
    if not Sync.GetAddonMessageChannel() then return false end
    if Sync.rev > 0 then return true end
    return Sync.IsAuthority() and not Sync.LocalIsEmpty()
end

-- Should a HELLO from a peer announcing peerRev be answered with a push?
function Sync.ShouldAnswer(peerRev)
    if not Sync.CanRespond() then return false end
    if peerRev == nil then return true end        -- older client: cannot tell, answer as before
    if Sync.rev > 0 then return Sync.rev > peerRev end
    return peerRev == 0                           -- leader's first push of its saved data
end

-- Answer a HELLO / REQ_SYNC. The leader answers right away; everyone else waits
-- a random moment and stands down if somebody else's sync arrives first.
function Sync.ScheduleResponse()
    if editPending or respTimer then return end   -- a push is already on its way
    if not Sync.CanRespond() then return end
    respTimer = Sync.IsAuthority() and Sync.DEBOUNCE or (1 + math.random() * 1.5)
    pendingSyncFrame:Show()
end

-- Raid leader only: tell the raid which raid instance (ICC / RS / none) the
-- leader is in. Every other client locks its ICC / RS tab from this, so the
-- leader's location decides the locked tabs for the whole raid. Sent when the
-- value changes, or when force is set (join, HELLO, promotion).
local lastSentInst, lastSentLeader = nil, false
function Sync.BroadcastInstance(force)
    local ch = Sync.GetAddonMessageChannel()
    if not ch or not RA.PlayerIsRaidLeader() then
        lastSentInst, lastSentLeader = nil, false -- re-send once we lead again
        return
    end
    local inst = RA.CurrentRaidInstance() or "-"
    if not force and lastSentLeader and lastSentInst == inst then return end
    lastSentInst, lastSentLeader = inst, true
    Sync.Send("INST\t" .. inst, ch)
    RA.Log("DEBUG", "announced leader instance: %s", inst)
end

-- Ask the raid leader to announce its instance again. Addon messages sent while
-- this client sat on a loading screen are lost, so this runs after zoning.
local lastInstReqAt = -100
function Sync.RequestInstance()
    local ch = Sync.GetAddonMessageChannel()
    if not ch or RA.PlayerIsRaidLeader() then return end
    if GetTime() - lastInstReqAt < 5 then return end
    lastInstReqAt = GetTime()
    Sync.Send("INST_REQ", ch)
end

function Sync.ResetSession()
    RA.leaderInstance = nil
    lastSentInst, lastSentLeader = nil, false
    Sync.rev, Sync.revAuthor = 0, ""
    maxPeerRev = 0
    editPending, editTimer, respTimer = false, nil, nil
    resyncFails, resyncGaveUpAt = {}, {}
    -- Drop syncs that were half received from the old group, so the watchdog
    -- does not report them (or ask for a resync) after we left.
    for k in pairs(stagedSyncs) do stagedSyncs[k] = nil end
    for k in pairs(stagedLive) do stagedLive[k] = nil end
    for k in pairs(stagedEdits) do stagedEdits[k] = nil end
    if Sync.ClearPendingApplies then Sync.ClearPendingApplies() end
    RA.Log("NOTE", "sync session reset (joined/left a group)")
end

-- After a loading screen: a read-only member asks for the current state, since
-- any sync sent while it was loading never arrived. The answer is coalesced on
-- the sending side, so a raid zoning in together causes one push.
local lastLoadReqAt = -100
function Sync.RequestAfterLoading()
    local ch = Sync.GetAddonMessageChannel()
    if not ch or not RA.IsReadOnlyMode() then return end
    if GetTime() - lastLoadReqAt < 10 then return end
    lastLoadReqAt = GetTime()
    Sync.Send("REQ_SYNC", ch)
    RA.Log("DEBUG", "requested a fresh sync after a loading screen")
end

-- Ask the group to send the current state again (limited, so a broken link
-- cannot cause a request loop).
function Sync.RequestResync(sender)
    local now = GetTime()
    local fails = (resyncFails[sender] or 0) + 1
    if fails > RESYNC_MAX_TRIES then
        local gaveUpAt = resyncGaveUpAt[sender]
        if not gaveUpAt then
            resyncGaveUpAt[sender] = now
            resyncFails[sender] = fails
            RA.Log("WARN", "giving up on resync after %d unusable syncs from %s; asking again in %ds",
                RESYNC_MAX_TRIES, tostring(sender), RESYNC_RETRY_AFTER)
            return
        elseif now - gaveUpAt < RESYNC_RETRY_AFTER then
            return
        end
        -- The pause is over: start a fresh round of requests.
        fails, resyncGaveUpAt[sender] = 1, nil
    end
    resyncFails[sender] = fails
    if now - lastResyncAt < 3 then return end
    lastResyncAt = now
    local ch = Sync.GetAddonMessageChannel()
    if ch then
        Sync.Send("REQ_SYNC", ch)
        RA.Log("DEBUG", "requested a fresh sync (attempt %d)", fails)
    end
end

-- Put the staged loot-rule chunks back together; nil if none or any is missing.
local function AssembleLoot(st)
    if not st.loot then return nil end
    local n, text = 0, {}
    for i in pairs(st.loot) do if i > n then n = i end end
    if n == 0 then return nil end
    for i = 1, n do
        if st.loot[i] == nil then return nil end
        text[i] = st.loot[i]
    end
    return table.concat(text)
end

-- Decide whether a fully received sync may replace the local state.
-- Returns ok, reason, action  (action: "resync" | "heal" | "settled" | nil)
function Sync.EvaluateIncoming(sender, st, expected, lootText)
    if expected and expected ~= st.count then
        return false, string.format("incomplete: got %d of %d lines", st.count, expected), "resync"
    end
    if not st.gotTanks then
        return false, "incomplete: roster/tank line missing", "resync"
    end

    if st.rev then
        -- A local edit that has not been sent yet is newer than this snapshot.
        -- Keep it, and make sure the push that follows outranks the sender's.
        if editPending then
            if st.rev > Sync.rev then Sync.rev = st.rev end
            return false, "unsent local edit takes precedence"
        end
        if st.rev < Sync.rev then
            return false, string.format("older revision (%d < %d)", st.rev, Sync.rev), "heal"
        end
        if st.rev == Sync.rev then
            local author = st.author or sender
            if author == Sync.revAuthor then
                return false, "same revision already applied", "settled"
            end
            if not (author > Sync.revAuthor) then
                return false, "lost revision tie to " .. tostring(Sync.revAuthor), "settled"
            end
        end
        -- A newer revision may legitimately be empty (somebody pressed Clear).
    else
        -- Older client: no revision to compare, so be conservative.
        -- Once this client knows a revisioned state, a legacy sync can't be
        -- ordered against it and would overwrite newer data (old clients
        -- answer every roster change ~1 s after the real answer): ignore it.
        if Sync.rev > 0 then
            return false, "legacy sync without revision ignored (already at rev " .. tostring(Sync.rev) .. ")"
        end
        if editPending then
            return false, "unsent local edit takes precedence"
        end
        if StateIsEmpty(st.assignments, st.tanks, lootText) and not Sync.LocalIsEmpty() then
            return false, "empty state from an older client would replace existing data"
        end
    end
    return true
end

-- Discard a sync whose SYNC_END never arrived.
local watchFrame = CreateFrame("Frame")
watchFrame:Hide()
local watchAcc = 0
watchFrame:SetScript("OnUpdate", function(self, elapsed)
    watchAcc = watchAcc + elapsed
    if watchAcc < 1 then return end
    watchAcc = 0
    local now, busy = GetTime(), false
    for sender, st in pairs(stagedSyncs) do
        if st.seq then
            if st.deadline and now > st.deadline then
                st.seq = nil
                RA.Log("WARN", "sync from %s never finished; discarded", tostring(sender))
                Sync.RequestResync(sender)
            else
                busy = true
            end
        end
    end
    if not busy then self:Hide() end
end)

-- True when an assignment slot holds nothing worth sending.
local function EntryIsEmpty(val)
    for _, v in pairs(val) do
        if v ~= nil and v ~= "" and v ~= "-" then return false end
    end
    return true
end

-- isEdit = true: a local change (or an explicit /ras sync): gets a new, higher
-- revision so it wins. false: answering a request: sends the current revision.
local heldEdit = false -- a local edit is waiting for combat to end
local heldAnswerCovered = false -- since an answer was held, someone else's sync already reached the raid

function Sync.PushFull(isEdit)
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    local ch = Sync.GetAddonMessageChannel()
    if not ch then return end
    if RA.InCombat() then
        -- Build nothing during combat. After combat, an edit is pushed once
        -- (however many changes were made); an answer to a request goes back
        -- through ScheduleResponse so peers still stagger and stand down.
        heldEdit = heldEdit or (isEdit and true or false)
        -- The edit is still unsent: keep it protected from incoming syncs
        -- until the held push goes out (see EvaluateIncoming).
        if isEdit then editPending = true end
        if not isEdit then heldAnswerCovered = false end
        RA.RunAfterCombat("pushfull", function()
            local edit, covered = heldEdit, heldAnswerCovered
            heldEdit, heldAnswerCovered = false, false
            if edit then
                respTimer = nil -- the edit push also answers any pending request
                editPending = false -- PushFull sets it again if combat resumed
                Sync.PushFull(true)
            elseif covered then
                -- e.g. a peer on an older build answered during the fight: the
                -- asker already has this revision (or a newer one), so stand down.
                RA.Log("DEBUG", "held sync answer dropped: someone else already answered")
            else
                Sync.ScheduleResponse()
            end
        end, 60)
        RA.Log("DEBUG", "in combat: %s held until combat ends", isEdit and "edit push" or "sync answer")
        return
    end

    local me = RA.StripRealm(UnitName("player")) or "?"
    if isEdit then
        -- After a relog/reload this client restarts at rev 0 while peers still
        -- hold a higher revision; number the edit above anything they announced,
        -- or they would ignore it as older.
        if maxPeerRev > Sync.rev then
            RA.Log("NOTE", "edit numbered above peers' revision (local %d, peers %d)", Sync.rev, maxPeerRev)
        end
        Sync.rev = math.max(Sync.rev, maxPeerRev) + 1
        Sync.revAuthor = me
    elseif Sync.rev == 0 then
        -- First push of this group session: only the leader, with real data.
        if not (Sync.IsAuthority() and not Sync.LocalIsEmpty()) then return end
        Sync.rev, Sync.revAuthor = 1, me
    end

    syncSeq = syncSeq + 1
    local seq = tostring(syncSeq)
    local store = RaidAssignmentsDB.assignments or {}
    local rt = RaidAssignmentsDB.rosterTanks or {}

    -- Every A/C/M/T/LR line is counted so the receiver can tell if one was lost.
    local sentLines = 0
    local function SendCounted(lines)
        for _, line in ipairs(lines) do
            if #line <= 250 then sentLines = sentLines + 1 end
        end
        SendSyncLines(lines)
    end

    SendSyncLines({ table.concat({ "SYNC_BEGIN", seq, tostring(Sync.rev), me }, "\t") })

    local batch = {}
    local function FlushBatch()
        if #batch > 0 then
            SendCounted(batch)
            batch = {}
        end
    end

    for key, val in pairs(store) do
        -- Empty slots are not sent: the receiver replaces its whole table, so a
        -- slot that is left out arrives empty anyway. Most slots are empty, and
        -- every line sent is one more that can be lost on the way.
        if type(val) == "table" and not EntryIsEmpty(val) then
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
                    tostring(val.atype or "-"),
                }, "\t")
            end
            table.insert(batch, line)
            if #batch >= 6 then FlushBatch() end
        end
    end
    FlushBatch()

    SendCounted({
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
    })

    -- Loot rules, in chunks so every line stays under the message size limit.
    -- At least one (possibly empty) chunk is always sent so a cleared text syncs too.
    do
        local loot = EscapeSyncField(RaidAssignmentsDB.lootRules or "")
        local lootLines, idx, pos = {}, 0, 1
        repeat
            idx = idx + 1
            table.insert(lootLines, table.concat({ "LR", seq, tostring(idx), loot:sub(pos, pos + 179) }, "\t"))
            pos = pos + 180
        until pos > #loot
        SendCounted(lootLines)
    end

    SendSyncLines({ table.concat({ "SYNC_END", seq, tostring(sentLines) }, "\t") })

    -- Sync only finalized/accepted MS changes between leader and assistants.
    SendSyncLines(Sync.BuildMSLines(seq, false))

    RA.Log("DEBUG", "pushed full sync as %s seq=%s rev=%d lines=%d (%s) to %s t=%.2f",
        me, seq, Sync.rev, sentLines, isEdit and "edit" or "answer", ch, GetTime())
end

pendingSyncFrame:SetScript("OnUpdate", function(self, elapsed)
    if editTimer then
        editTimer = editTimer - elapsed
        if editTimer <= 0 then
            editTimer, respTimer = nil, nil   -- an edit push also covers any pending answer
            editPending = false
            Sync.PushFull(true)
        end
    end
    if respTimer then
        respTimer = respTimer - elapsed
        if respTimer <= 0 then
            respTimer = nil
            Sync.PushFull(false)
        end
    end
    if not editTimer and not respTimer then self:Hide() end
end)

-- A local change (dropdown, tank, loot rules, Clear, /ras sync): pushed after a
-- short debounce, with a new revision so it wins over older data.
function Sync.SchedulePush()
    if RA.UI.RefreshPreview then RA.UI.RefreshPreview() end -- keep an open Preview window current
    if RA.UI.RefreshWidgetPopup then RA.UI.RefreshWidgetPopup() end
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    if not Sync.GetAddonMessageChannel() then return end
    editPending = true
    editTimer = Sync.DEBOUNCE
    pendingSyncFrame:Show()
end

local function DecodeVal(v)
    if not v or v == "-" or v == "" then return nil end
    return v
end

-- UI refreshes caused by incoming messages wait until after combat.
local function RefreshHeader()
    if RA.InCombat() then
        RA.RunAfterCombat("header", function()
            if RA.UI.UpdateHeaderStatus then RA.UI.UpdateHeaderStatus() end
        end, 30)
    elseif RA.UI.UpdateHeaderStatus then
        RA.UI.UpdateHeaderStatus()
    end
end

local function RefreshAfterInstance()
    if RA.UI.BuildRows and RA.UI.frame and RA.UI.frame:IsShown() then
        RA.UI.BuildRows() -- also moves off a tab that just got locked
    else
        if RA.UI.UpdateTabStates then RA.UI.UpdateTabStates() end
        if RA.UI.RefreshPreview then RA.UI.RefreshPreview() end
        if RA.UI.RefreshWidgetPopup then RA.UI.RefreshWidgetPopup() end
    end
end

-- Evaluate a fully received sync and apply it if it wins. Runs at SYNC_END,
-- or after combat for syncs that finished during a fight (deferred = true).
local function FinishSync(cleanSender, st, seq, expected, deferred)
    local lootText = AssembleLoot(st)
    st.loot = nil
    local ok, why, action = Sync.EvaluateIncoming(cleanSender, st, expected, lootText)
    if not ok then
        RA.Log("WARN", "ignored sync from %s (seq=%s rev=%s): %s",
            cleanSender, tostring(seq), tostring(st.rev), why)
        if action == "resync" then
            Sync.RequestResync(cleanSender)
        elseif action == "heal" then
            Sync.ScheduleResponse()   -- the sender is behind: send our newer state
        elseif action == "settled" then
            respTimer = nil           -- someone already sent this revision
            if not deferred then heldAnswerCovered = true end
        end
        return
    end
    RaidAssignmentsDB.assignments = st.assignments
    RaidAssignmentsDB.rosterTanks = st.tanks
    if lootText then RaidAssignmentsDB.lootRules = lootText end
    if st.rev then
        Sync.rev = st.rev
        Sync.revAuthor = st.author or cleanSender
    end
    respTimer = nil               -- we are up to date; no need to answer anyone
    if not deferred then heldAnswerCovered = true end
    resyncFails[cleanSender] = nil
    resyncGaveUpAt[cleanSender] = nil
    RA.Log("NOTE", "applied synced assignments from %s (seq=%s rev=%s lines=%d%s)",
        cleanSender, tostring(seq), tostring(st.rev), st.count, deferred and ", after combat" or "")
    if RA.PP and RA.PP.OnBuffChanged then
        RA.PP.OnBuffChanged()
    end
    if RA.UI.frame and RA.UI.frame:IsShown() and not RaidAssignmentsDB.testMode and RA.UI.BuildRows then
        RA.UI.BuildRows()
    end
    if RA.UI.RefreshWidgetPopup then RA.UI.RefreshWidgetPopup() end
end

-- Syncs that arrived complete during combat, in arrival order.
local pendingApplies = {}

function Sync.ClearPendingApplies()
    for i = #pendingApplies, 1, -1 do pendingApplies[i] = nil end
end

local function ApplyPending()
    local list = pendingApplies
    pendingApplies = {}
    for _, p in ipairs(list) do
        local ok, err = pcall(FinishSync, p.sender, p.st, p.seq, p.expected, true)
        if not ok then RA.Log("ERROR", "held sync apply failed: %s", tostring(err)) end
    end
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
        local peerRev = tonumber(parts[4])
        if peerRev and peerRev > maxPeerRev then maxPeerRev = peerRev end
        RefreshHeader()
        if op == "HELLO" then
            Peers.BroadcastPing("ACK", sender) -- whispered to the HELLO sender only
            Sync.BroadcastInstance(true)
            if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
                -- Answer only if our data is newer than the asker's (parts[4] =
                -- their revision; absent for older clients).
                if Sync.ShouldAnswer(tonumber(parts[4])) then
                    Sync.ScheduleResponse()
                end
                -- Running MS timer: let the newcomer (or reloaded peer) catch up.
                if RA.MS and RA.MS.IsActive and RA.MS.IsActive() and RA.MS.GetRemaining then
                    Sync.BroadcastMSRequest(math.max(1, math.ceil(RA.MS.GetRemaining())))
                end
                if RA.MS and RA.MS.SchedulePushLive then RA.MS.SchedulePushLive() end
            end
        end
        return
    end

    if op == "REQ_SYNC" then
        Peers.Record(cleanSender, "?", nil)
        RefreshHeader()
        if not RA.IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
            Sync.ScheduleResponse()
        end
        return
    end

    if op == "INST_REQ" then
        -- One answer covers everybody who zoned in together.
        if RA.PlayerIsRaidLeader() and GetTime() - (Sync.lastInstAnswerAt or -100) >= 3 then
            Sync.lastInstAnswerAt = GetTime()
            Sync.BroadcastInstance(true)
        end
        return
    end

    if op == "MS_WANT" then
        if RA.MS and RA.MS.CanProvideList and RA.MS.CanProvideList() and SenderIsRaidLeader(cleanSender) then
            Sync.WhisperMS(cleanSender)
        end
        return
    end

    -- State-mutating sync packets are only accepted from raid leader/assistant
    -- (or party members in a 5-man group). The one exception: the MS list
    -- whispered to a just-promoted leader, which may come from the old leader
    -- (who may no longer be an assistant).
    local whisperedList = (channel == "WHISPER") and op and op:sub(1, 3) == "MS_"
        and RA.MS and RA.MS.AwaitingList and RA.MS.AwaitingList()
    if not whisperedList and not SenderCanPushSync(cleanSender) then
        RA.Log("DEBUG", "ignored sync packet (%s) from non-privileged sender %s", tostring(op), cleanSender)
        return
    end

    if op == "INST" then
        -- Only the raid leader's announcement counts.
        if SenderIsRaidLeader(cleanSender) then
            local inst = DecodeVal(parts[2])
            if inst ~= "ICC" and inst ~= "RS" then inst = nil end
            local prev = RA.leaderInstance
            RA.leaderInstance = { from = cleanSender, inst = inst }
            RA.Log("INFO", "raid leader %s is in: %s", cleanSender, inst and RA.INSTANCE_FULLNAMES[inst] or "no ICC/RS")
            local changed = not (prev and prev.from == cleanSender and prev.inst == inst)
            if changed then
                if RA.InCombat() then
                    RA.RunAfterCombat("instui", RefreshAfterInstance, 31)
                else
                    RefreshAfterInstance()
                end
            end
        end
        return
    end

    if op == "MS_REQ" then
        if RA.MS and RA.MS.NoteRemoteRequest then
            RA.MS.NoteRemoteRequest(cleanSender, tonumber(parts[2]))
        end
        return
    elseif op == "MS_CANCEL" then
        if RA.MS and RA.MS.NoteRemoteCancel then RA.MS.NoteRemoteCancel(cleanSender, parts[2] == "1") end
        return
    elseif op == "MS_FIN" then
        if RA.MS and RA.MS.NoteRemoteFinalized then RA.MS.NoteRemoteFinalized(cleanSender) end
        return
    elseif op == "MSE_B" then
        stagedEdits[cleanSender] = { seq = parts[2] or "0", lines = {} }
        return
    elseif op == "MSE_L" then
        local st = stagedEdits[cleanSender]
        if st and st.seq == parts[2] and parts[3] and parts[3] ~= "" and #st.lines < 30 then
            table.insert(st.lines, parts[3])
        end
        return
    elseif op == "MSE_E" then
        local st = stagedEdits[cleanSender]
        if st and st.seq == parts[2] then
            stagedEdits[cleanSender] = nil
            if RA.MS and RA.MS.NoteRemoteEdit then RA.MS.NoteRemoteEdit(cleanSender, st.lines) end
        end
        return
    end

    if op == "SYNC_BEGIN" then
        local seq = parts[2] or "0"
        do
            local old = stagedSyncs[cleanSender]
            RA.Log("DEBUG", "sync BEGIN from %s seq=%s rev=%s%s%s t=%.2f", cleanSender, seq, tostring(parts[3]),
                RA.InCombat() and " (in combat)" or "",
                (old and old.seq) and (" replaces unfinished seq=" .. tostring(old.seq)) or "", GetTime())
        end
        stagedSyncs[cleanSender] = {
            seq = seq,
            assignments = {},
            tanks = {},
            ms = stagedSyncs[cleanSender] and stagedSyncs[cleanSender].ms or nil,
            rev = tonumber(parts[3]),                       -- nil from older clients
            author = (parts[4] and parts[4] ~= "") and parts[4] or nil,
            count = 0,                                      -- A/C/M/T/LR lines received
            deadline = GetTime() + SYNC_WATCHDOG,
        }
        watchFrame:Show()
    elseif op == "A" then
        local seq, key, p, t = parts[2], parts[3], parts[4], parts[5]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                player = DecodeVal(p),
                target = DecodeVal(t),
                atype = DecodeVal(parts[6]),
            }
            st.count = st.count + 1
        end
    elseif op == "C" then
        local seq, key = parts[2], parts[3]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                hymn = DecodeVal(parts[4]),
                mtt = DecodeVal(parts[5]),
            }
            st.count = st.count + 1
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
            st.count = st.count + 1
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
            st.gotTanks = true
            st.count = st.count + 1
        end
    elseif op == "LR" then
        local seq, idx = parts[2], tonumber(parts[3])
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and idx then
            st.loot = st.loot or {}
            st.loot[idx] = parts[4] or ""
            st.count = st.count + 1
        end
    elseif op == "SYNC_END" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        RA.Log("DEBUG", "sync END from %s seq=%s lines=%s/%s%s t=%.2f", cleanSender, seq,
            (st and st.seq == seq) and tostring(st.count) or "?", tostring(parts[3]),
            RA.InCombat() and " (in combat)" or "", GetTime())
        if not (st and st.seq == seq) then
            RA.Log("WARN", "sync END from %s seq=%s has no matching BEGIN (lost or replaced); ignored", cleanSender, seq)
        end
        if st and st.seq == seq then
            st.seq = nil -- this payload is finished, whether or not it is applied
            Peers.Record(cleanSender, nil, nil)
            RefreshHeader()
            local expected = tonumber(parts[3])
            if RA.InCombat() then
                -- Received in full; applying (DB write, UI rebuild, PallyPower)
                -- waits until combat ends. A held answer of ours is covered by
                -- this sync in arrival order, as before.
                if (not expected or expected == st.count) and st.gotTanks and st.rev and st.rev >= Sync.rev then
                    heldAnswerCovered = true
                end
                pendingApplies[#pendingApplies + 1] = { sender = cleanSender, st = st, seq = seq, expected = expected }
                RA.RunAfterCombat("syncapply", ApplyPending, 15)
                RA.Log("DEBUG", "sync from %s (seq=%s rev=%s lines=%d) received in combat; applying after combat",
                    cleanSender, tostring(seq), tostring(st.rev), st.count)
            else
                FinishSync(cleanSender, st, seq, expected, false)
            end
        end
    elseif op == "ML_BEGIN" then
        stagedLive[cleanSender] = {
            seq = parts[2] or "0",
            phase = parts[3] or "N",
            accepted = (parts[4] == "1"),
            closedAgo = tonumber(parts[5]),
            items = {},
        }
        ParseFinalizeFields(stagedLive[cleanSender], parts[6], parts[7], parts[8])
    elseif op == "ML_ITEMS" then
        local st = stagedLive[cleanSender]
        if st and st.seq == parts[2] then
            for i = 3, #parts do
                if parts[i] ~= "" then table.insert(st.items, parts[i]) end
            end
        end
    elseif op == "ML_END" then
        local st = stagedLive[cleanSender]
        if st and st.seq == parts[2] then
            stagedLive[cleanSender] = nil
            Peers.Record(cleanSender, nil, nil)
            RefreshHeader()
            if RA.MS and RA.MS.ApplyLive then RA.MS.ApplyLive(st, cleanSender) end
        end
    elseif op == "MS_BEGIN" then
        local seq = parts[2] or "0"
        local st = stagedSyncs[cleanSender] or {}
        st.ms = {
            seq = seq,
            epoch = tonumber(parts[3]) or 0,
            accepted = (parts[4] == "1"),
            updatedBy = DecodeVal(parts[5]) or cleanSender,
            force = (parts[6] == "1"),
            closedAgo = tonumber(parts[7]),
            items = {},
        }
        ParseFinalizeFields(st.ms, parts[8], parts[9], parts[10])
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
            RefreshHeader()
            if RA.MS and RA.MS.ApplyAcceptedSync then
                RA.MS.ApplyAcceptedSync(msPayload, cleanSender)
            end
        end
    end
end
