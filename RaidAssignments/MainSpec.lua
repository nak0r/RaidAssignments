-- RaidAssignments - MainSpec.lua
-- Main Spec (MS) change recorder: listens to /raid for "MS <spec>" (plus
-- configurable/editable spec candidates), shows detections live, closes after
-- the countdown, and lets the raid leader/assist edit and finalize them with
-- "Accept Changes".

local ADDON, RA = ...
local MS = RA.MS
local Sync = RA.Sync

local MS_MIN_SECONDS, MS_MAX_SECONDS = 10, 600
local MS_REQUEST_TEXT = "Post MS Changes in raid chat now! Use format: ms <spec>"
local MS_CLOSED_TEXT = "MS changes are closed."
local MS_MAX_SPEC_LETTERS = 40
-- Finalize countdown: seconds after the list is ACCEPTED during which the raid
-- leader and assistants may still edit it; afterwards only the raid leader.
-- Configured on the Pug Tools tab (msFinalizeSeconds). The value in force for
-- the current list (msWindow) is fixed when it is accepted and synced to peers.
local MS_FINALIZE_MIN, MS_FINALIZE_MAX, MS_FINALIZE_DEFAULT = 30, 600, 180

function MS.ClampFinalizeSeconds(n)
    n = math.floor((tonumber(n) or MS_FINALIZE_DEFAULT) + 0.5)
    return math.max(MS_FINALIZE_MIN, math.min(MS_FINALIZE_MAX, n))
end

-- Configured length (used the next time the list is accepted).
function MS.GetFinalizeSeconds()
    return MS.ClampFinalizeSeconds(RaidAssignmentsDB and RaidAssignmentsDB.msFinalizeSeconds)
end

-- Length in force for the current list.
local function MSEditWindow()
    local w = RaidAssignmentsDB and tonumber(RaidAssignmentsDB.msWindow)
    if w and w > 0 then return w end
    return MS.GetFinalizeSeconds()
end
MS.GetEditWindow = MSEditWindow

local DEFAULT_SPEC_CANDIDATES = {
    -- Death Knight
    { spec = "Blood DPS",   aliases = { "blood dps" }, class = "DEATHKNIGHT" },
    { spec = "Blood Tank",  aliases = { "bdk", "tank", "blood tank", "blood" }, class = "DEATHKNIGHT" },
    { spec = "Frost",       aliases = { "fdk", "frost", "frost dps" }, class = "DEATHKNIGHT" },
    { spec = "Frost Tank",  aliases = { "frost tank" }, class = "DEATHKNIGHT" },
    { spec = "Unholy",      aliases = { "unholy dps", "unholy", "udk", "uh dk" }, class = "DEATHKNIGHT" },

    -- Druid
    { spec = "Balance",     aliases = { "balance", "boomkin", "boomy", "moonkin", "boomie" }, class = "DRUID" },
    { spec = "Feral DPS",   aliases = { "feral", "feral dps", "feral cat", "cat", "kitty" }, class = "DRUID" },
    { spec = "Feral Tank",  aliases = { "tank", "feral tank", "bear", "feral bear" }, class = "DRUID" },
    { spec = "Restoration", aliases = { "restoration", "resto", "resto druid", "tree" }, class = "DRUID" },

    -- Mage
    { spec = "Arcane",      aliases = { "arcane", "arc", "arcane mage" }, class = "MAGE" },
    { spec = "Fire",        aliases = { "fire", "fire mage", "ffb", "frostfire" }, class = "MAGE" },

    -- Paladin
    { spec = "Arp Ret",     aliases = { "arp", "arp ret", "frostbrood", "aldriana" }, class = "PALADIN" },
    { spec = "Holy",        aliases = { "holy", "hpal", "holy pally", "holy paladin" }, class = "PALADIN" },
    { spec = "Protection",  aliases = { "tank", "protection", "prot", "prot pally", "prot paladin", "paladin tank" }, class = "PALADIN" },
    { spec = "Retribution", aliases = { "retribution", "ret", "ret pally", "ret paladin", "retri" }, class = "PALADIN" },

    -- Priest
    { spec = "Discipline",  aliases = { "discipline", "disc", "disc priest", "disco" }, class = "PRIEST" },
    { spec = "Holy",        aliases = { "holy", "hpriest", "holy priest" }, class = "PRIEST" },
    { spec = "Shadow",      aliases = { "shadow", "spriest", "sp", "shadow priest" }, class = "PRIEST" },

    -- Rogue
    { spec = "Assassination", aliases = { "assassination", "mut", "mutilate", "assa" }, class = "ROGUE" },
    { spec = "Combat",        aliases = { "combat", "combat rogue" }, class = "ROGUE" },

    -- Shaman
    { spec = "Elemental",   aliases = { "elemental", "ele", "ele sham", "ele shaman" }, class = "SHAMAN" },
    { spec = "Enhancement", aliases = { "enhancement", "enh", "enhance", "enh sham", "enh shaman" }, class = "SHAMAN" },
    { spec = "Restoration", aliases = { "restoration", "resto", "resto sham", "resto shaman" }, class = "SHAMAN" },
    { spec = "Spellhance",  aliases = { "spellhance" }, class = "SHAMAN" },

    -- Warlock
    { spec = "Affliction",  aliases = { "affliction", "affli", "aff", "lock aff" }, class = "WARLOCK" },
    { spec = "Demonology",  aliases = { "demonology", "demo", "demo lock" }, class = "WARLOCK" },

    -- Warrior
    { spec = "Arms",        aliases = { "arms", "arms war", "arms warrior" }, class = "WARRIOR" },
    { spec = "Fury",        aliases = { "fury", "fury war", "fury warrior" }, class = "WARRIOR" },
    { spec = "Protection",  aliases = { "tank", "protection", "prot", "prot war", "prot warrior", "warr tank" }, class = "WARRIOR" },
}
local CLASS_LABELS = {
    DEATHKNIGHT = "Death Knight",
    DRUID       = "Druid",
    HUNTER      = "Hunter",
    MAGE        = "Mage",
    PALADIN     = "Paladin",
    PRIEST      = "Priest",
    ROGUE       = "Rogue",
    SHAMAN      = "Shaman",
    WARLOCK     = "Warlock",
    WARRIOR     = "Warrior",
}

local function MSSortCandidatesByClass(list)
    if type(list) ~= "table" then return list end
    table.sort(list, function(a, b)
        local ca = type(a) == "table" and tostring(a.class or ""):upper() or ""
        local cb = type(b) == "table" and tostring(b.class or ""):upper() or ""
        local la = ca ~= "" and (CLASS_LABELS[ca] or ca) or "zzz_any"
        local lb = cb ~= "" and (CLASS_LABELS[cb] or cb) or "zzz_any"
        if la ~= lb then
            return la < lb
        end
        local sa = type(a) == "table" and tostring(a.spec or ""):lower() or tostring(a or ""):lower()
        local sb = type(b) == "table" and tostring(b.spec or ""):lower() or tostring(b or ""):lower()
        return sa < sb
    end)
    return list
end

local function MSCloneCandidates(src)
    local out = {}
    for _, item in ipairs(src or {}) do
        if type(item) == "string" then
            local s = RA.Trim(item)
            if s ~= "" then
                table.insert(out, { spec = s, aliases = { s:lower() }, class = nil })
            end
        elseif type(item) == "table" then
            local spec = RA.Trim(tostring(item.spec or (item.aliases and item.aliases[1]) or ""))
            if spec ~= "" then
                local aliases = {}
                local seen = {}
                local function addAlias(a)
                    if type(a) ~= "string" then return end
                    local clean = RA.Trim(a):lower()
                    if clean ~= "" and not seen[clean] then
                        seen[clean] = true
                        table.insert(aliases, clean)
                    end
                end
                addAlias(spec)
                if type(item.aliases) == "table" then
                    for _, a in ipairs(item.aliases) do addAlias(a) end
                end
                local cls = item.class and item.class ~= "" and item.class:upper() or nil
                table.insert(out, { spec = spec, aliases = aliases, class = cls })
            end
        end
    end
    return MSSortCandidatesByClass(out)
end

-- Returns the active editable candidate list, backed by SavedVariables when available.
-- The list is sorted once per table (first access, or after it was replaced);
-- code that edits it re-sorts explicitly. Reads never sort, so matching every
-- raid chat line stays a plain lookup.
local candidatesSortedFor = nil

-- One-time updates to a saved candidate list, so players who already have a
-- list get alias changes made to the defaults without clicking Reset Defaults.
-- Each step only touches the spec it names (matched by class + spec label);
-- a spec the player deleted is not brought back, and their own aliases stay.
-- Bump MS_CANDIDATES_VERSION and add a step when the defaults change again.
local MS_CANDIDATES_VERSION = 2
local MS_CANDIDATE_UPDATES = {
    [2] = {
        { class = "DEATHKNIGHT", spec = "Blood Tank",    add = { "bdk", "tank" } },
        { class = "DEATHKNIGHT", spec = "Frost",         add = { "fdk" } },
        { class = "DRUID",       spec = "Feral Tank",    add = { "tank" } },
        { class = "PALADIN",     spec = "Arp Ret",       add = { "arp" } },
        { class = "PALADIN",     spec = "Protection",    add = { "tank" } },
        { class = "PALADIN",     spec = "Retribution",   add = { "retri" } },
        { class = "PRIEST",      spec = "Discipline",    add = { "disco" } },
        { class = "ROGUE",       spec = "Assassination", remove = { "sin" } },
        { class = "WARRIOR",     spec = "Protection",    add = { "tank" } },
    },
}

local function MSUpgradeCandidates(db)
    local list = db.msSpecCandidates
    local from = tonumber(db.msSpecCandidatesVersion) or 1
    if from >= MS_CANDIDATES_VERSION then return end
    for v = from + 1, MS_CANDIDATES_VERSION do
        for _, step in ipairs(MS_CANDIDATE_UPDATES[v] or {}) do
            for _, entry in ipairs(list) do
                if type(entry) == "table"
                    and tostring(entry.class or ""):upper() == step.class
                    and RA.Trim(tostring(entry.spec or "")):lower() == step.spec:lower() then
                    if type(entry.aliases) ~= "table" then entry.aliases = {} end
                    local changed = {}
                    for _, a in ipairs(step.remove or {}) do
                        for i = #entry.aliases, 1, -1 do
                            if entry.aliases[i] == a then
                                table.remove(entry.aliases, i)
                                changed[#changed + 1] = "-" .. a
                            end
                        end
                    end
                    for _, a in ipairs(step.add or {}) do
                        local has = false
                        for _, cur in ipairs(entry.aliases) do
                            if cur == a then has = true break end
                        end
                        if not has then
                            table.insert(entry.aliases, a)
                            changed[#changed + 1] = "+" .. a
                        end
                    end
                    if #changed > 0 and RA.Log then
                        RA.Log("INFO", "MS spec list v%d: %s %s %s", v, step.class, step.spec, table.concat(changed, " "))
                    end
                end
            end
        end
    end
    db.msSpecCandidatesVersion = MS_CANDIDATES_VERSION
end

local function MSEnsureCandidates()
    local list
    if RaidAssignmentsDB then
        if type(RaidAssignmentsDB.msSpecCandidates) ~= "table" then
            RaidAssignmentsDB.msSpecCandidates = MSCloneCandidates(DEFAULT_SPEC_CANDIDATES)
            RaidAssignmentsDB.msSpecCandidatesVersion = MS_CANDIDATES_VERSION
        elseif (tonumber(RaidAssignmentsDB.msSpecCandidatesVersion) or 1) < MS_CANDIDATES_VERSION then
            MSUpgradeCandidates(RaidAssignmentsDB)
        end
        list = RaidAssignmentsDB.msSpecCandidates
    else
        list = DEFAULT_SPEC_CANDIDATES
    end
    if candidatesSortedFor ~= list then
        MSSortCandidatesByClass(list)
        candidatesSortedFor = list
    end
    return list
end

function MS.SetSpecCandidates(candidates)
    if type(candidates) ~= "table" then return end
    local cloned = MSCloneCandidates(candidates)
    if RaidAssignmentsDB then
        RaidAssignmentsDB.msSpecCandidates = cloned
    else
        DEFAULT_SPEC_CANDIDATES = cloned
    end
    if MS.RefreshCandidateEditor then MS.RefreshCandidateEditor() end
end

function MS.AddSpecCandidate(candidate)
    if not candidate then return end
    local list = MSEnsureCandidates()
    local cloned = MSCloneCandidates({ candidate })
    for _, item in ipairs(cloned) do
        table.insert(list, item)
    end
    MSSortCandidatesByClass(list)
    if MS.RefreshCandidateEditor then MS.RefreshCandidateEditor() end
end

function MS.GetSpecCandidates()
    return MSEnsureCandidates()
end

function MS.ResetSpecCandidates()
    local fresh = MSCloneCandidates(DEFAULT_SPEC_CANDIDATES)
    if RaidAssignmentsDB then
        RaidAssignmentsDB.msSpecCandidates = fresh
        RaidAssignmentsDB.msSpecCandidatesVersion = MS_CANDIDATES_VERSION
    else
        DEFAULT_SPEC_CANDIDATES = fresh
    end
    if MS.RefreshCandidateEditor then MS.RefreshCandidateEditor() end
end

local state = {
    active = false,    -- listening for chat
    closed = false,    -- timer finished; entries can be edited
    startedAt = 0,
    endsAt = 0,
    duration = 0,
    entries = {},      -- [name] = detected / edited spec text
    order = {},        -- names in order of first detection
    sources = {},      -- [name] = "chat" (plain word) | "ms" (ms <spec>) | "manual" (leader edit/add); missing = carried over
    accepted = false,  -- current entries have been accepted
    sim = nil,         -- test-mode simulated chat
    testFinal = nil,   -- accepted snapshot while in test mode (never saved)
    remoteUntil = nil, -- another user's request is running until this GetTime()
    remoteBy = nil,
    leaderKnown = nil, -- last seen "am I raid leader" (nil = not in a raid)
    wasLeader = false, -- was raid leader at some point in this raid
    demotedAt = nil,   -- GetTime() when leadership was lost
    awaitUntil = nil,  -- waiting for the old leader's MS list until this GetTime()
    changedThisRun = false, -- entries differ from how they were when the timer started
    runBaseline = nil,      -- { [name] = spec } when the current request started
    invalidatedEpoch = nil, -- final.epoch when an edit last cancelled an accepted list
    prevClosed = false,     -- state.closed before the current request started
    prevClosedAt = nil,     -- msClosedAt before the current request started
    remoteStarted = nil,    -- GetTime() a peer's request was first seen
    remoteDuration = nil,
    remotePrevSet = false,  -- remotePrevClosedAt holds a value to restore
    remotePrevClosedAt = nil,
    remoteEnded = false,    -- end-of-request notice still to be shown
}

-- Seconds left on another user's (synced) request timer; 0 when none runs.
local function MSRemoteLeft()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return 0 end
    if not state.remoteUntil then return 0 end
    return math.max(0, state.remoteUntil - GetTime())
end

local function MSClampSeconds(n)
    n = tonumber(n) or 60
    n = math.floor(n + 0.5)
    if n < MS_MIN_SECONDS then n = MS_MIN_SECONDS end
    if n > MS_MAX_SECONDS then n = MS_MAX_SECONDS end
    return n
end

-- The accepted ("finalized") snapshot that Announce assignments reports.
local function MSFinalStore()
    if RaidAssignmentsDB.testMode then
        state.testFinal = state.testFinal or { accepted = false, list = {}, epoch = 0, updatedBy = "" }
        return state.testFinal
    end
    RaidAssignmentsDB.msFinal = RaidAssignmentsDB.msFinal or { accepted = false, list = {}, epoch = 0, updatedBy = "" }
    return RaidAssignmentsDB.msFinal
end

-- Finalize state (saved, so it survives a reload):
--   msClosedAt  time() the finalize countdown started = when the list was
--               accepted. nil while the list is not accepted (an edit that
--               needs Accept Changes again stops the countdown).
--   msFinalized sticky: set once the countdown ran out with the list accepted
--               (or Finalize List was used). Cleared only by a new request, a
--               clear, or joining/leaving a group, so a raid leader's edit of a
--               finalized list never unlocks it for assistants again.
--   msEditedBy  raid leader who edited the list after it was finalized.
local function MSListAccepted()
    return (MSFinalStore().accepted or state.accepted) and true or false
end

-- The countdown ran out (or Finalize List was used). Latches msFinalized.
local function MSFinalized()
    if RaidAssignmentsDB.testMode or GetNumRaidMembers() == 0 then return false end
    if state.active or MSRemoteLeft() > 0 then return false end
    if RaidAssignmentsDB.msFinalized then return true end
    local at = RaidAssignmentsDB.msClosedAt
    if at ~= nil and MSListAccepted() and (time() - at) >= MSEditWindow() then
        RaidAssignmentsDB.msFinalized = true
        return true
    end
    return false
end

-- Seconds until the list is finalized, or nil (not counting down).
local function MSFinalizeLeft()
    if RaidAssignmentsDB.msFinalized then return nil end
    local at = RaidAssignmentsDB.msClosedAt
    if not at or at == 0 then return nil end
    local left = at + MSEditWindow() - time()
    if left > 0 then return left end
    return nil
end

-- Start the finalize countdown (the list was just accepted).
local function MSStartFinalizeClock()
    if RaidAssignmentsDB.msFinalized then return end
    RaidAssignmentsDB.msWindow = MS.GetFinalizeSeconds()
    RaidAssignmentsDB.msClosedAt = time()
end

-- Forget every finalize detail (new request, clear, group change).
local function MSResetFinalize()
    RaidAssignmentsDB.msClosedAt = nil
    RaidAssignmentsDB.msFinalized = nil
    RaidAssignmentsDB.msEditedBy = nil
    RaidAssignmentsDB.msWindow = nil
end

local function MSFinalizeSnapshot()
    local db = RaidAssignmentsDB
    return { at = db.msClosedAt, fin = db.msFinalized, by = db.msEditedBy, win = db.msWindow }
end

local function MSRestoreFinalize(snap)
    local db = RaidAssignmentsDB
    snap = snap or {}
    db.msClosedAt, db.msFinalized, db.msEditedBy, db.msWindow = snap.at, snap.fin, snap.by, snap.win
end

-- Applies the finalize fields of a synced payload: closedAgo, win, and from
-- current clients finalized (true/false) and editedBy. Older clients do not
-- send finalized (nil): then the flag and editor are left alone.
local function MSApplyFinalizeFields(payload)
    local db = RaidAssignmentsDB
    if tonumber(payload.win) and tonumber(payload.win) > 0 then db.msWindow = tonumber(payload.win) end
    if payload.finalized ~= nil then
        db.msFinalized = payload.finalized and true or nil
        db.msEditedBy = (payload.editedBy and payload.editedBy ~= "") and payload.editedBy or nil
    end
    if payload.closedAgo then
        db.msClosedAt = time() - math.max(0, payload.closedAgo)
    elseif not db.msFinalized then
        db.msClosedAt = nil -- sender's list is not accepted: no countdown
    end
end

-- Live list: whoever edits the list broadcasts it (debounced) so every addon
-- user in the group sees the same entries as they are detected / edited.
local livePending, liveTimer = false, 0
local liveFrame = CreateFrame("Frame")
liveFrame:Hide()
liveFrame:SetScript("OnUpdate", function(self, elapsed)
    liveTimer = liveTimer - elapsed
    if liveTimer > 0 then return end
    self:Hide()
    livePending = false
    if RaidAssignmentsDB.testMode or RA.IsReadOnlyMode() then return end
    if not (state.active or state.closed or #state.order > 0) then return end
    if Sync and Sync.PushLive then Sync.PushLive(RA.MS.ExportLive()) end
end)

local function MSScheduleLive()
    if RaidAssignmentsDB.testMode then return end
    liveTimer = 0.6
    livePending = true
    liveFrame:Show()
end

-- The entries in the shape that gets accepted: { [name] = spec }, blank rows left out.
local function MSEntryMap()
    local map = {}
    for _, who in ipairs(state.order) do
        local spec = RA.Trim(state.entries[who] or "")
        if spec ~= "" then map[who] = spec end
    end
    return map
end

local function MSAcceptedMap()
    local map = {}
    for _, item in ipairs(MSFinalStore().list or {}) do
        if type(item) == "table" and item.name then map[item.name] = item.spec end
    end
    return map
end

local function MSMapsEqual(a, b)
    for k, v in pairs(a) do
        if b[k] ~= v then return false end
    end
    for k in pairs(b) do
        if a[k] == nil then return false end
    end
    return true
end

-- Called after every change to the entries. A change normally means the accepted
-- snapshot no longer matches, but an edit that puts the list back exactly as it
-- was (change a spec and change it back, add then remove a row) is no change.
local function MSInvalidate(why)
    MSScheduleLive()
    MSFinalized() -- latch a countdown that has just run out before un-accepting
    local current = MSEntryMap()
    local final = MSFinalStore()

    -- "Changed this run" is judged against the list as it was when the timer started.
    if state.active then
        state.changedThisRun = not (state.runBaseline and MSMapsEqual(current, state.runBaseline))
    end

    if state.accepted or final.accepted then
        state.accepted = false
        final.accepted = false
        state.invalidatedEpoch = tonumber(final.epoch) or 0
        -- Not accepted any more: the finalize countdown stops until the next accept.
        if not RaidAssignmentsDB.msFinalized and RaidAssignmentsDB.msClosedAt then
            RaidAssignmentsDB.msClosedAt = nil
            RA.Log("INFO", "MS finalize countdown stopped (list edited)")
        end
        RA.Log("INFO", "MS entries changed (%s); Accept Changes required again", tostring(why))
    end

    -- Back to exactly the accepted list: it is accepted again. Only valid while no
    -- newer accept, clear or sync has happened since (the epoch would have moved).
    if not state.accepted and state.invalidatedEpoch ~= nil
        and state.invalidatedEpoch == (tonumber(final.epoch) or 0)
        and MSMapsEqual(current, MSAcceptedMap()) then
        state.accepted = true
        final.accepted = true
        state.invalidatedEpoch = nil
        if state.closed and not state.active then MSStartFinalizeClock() end
        RA.Log("INFO", "MS entries back to the accepted list (%s); no re-accept needed", tostring(why))
    end
end

-- Words people put between "MS" and the actual spec ("ms is now frost").
local MS_FILLER = {
    is = true, to = true, now = true, changed = true, change = true,
    switching = true, switch = true, going = true, go = true, play = true,
    playing = true, swap = true, swapping = true, spec = true, as = true,
}

local function MSCleanMessage(msg)
    if type(msg) ~= "string" then return "" end
    -- Drop item links / color codes; any leftover pipe would break chat later.
    msg = msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|", "/")
    return RA.Trim(msg)
end

local function MSStripFiller(text)
    local out = RA.Trim(text or "")
    local changed = true
    while changed do
        changed = false
        local stripped = out:gsub("^[%s:%-=>,%.]+", "")
        if stripped ~= out then out = stripped changed = true end
        local word, remain = out:match("^(%a+)%s+(.*)$")
        if word and MS_FILLER[word:lower()] then out = remain changed = true end
    end
    return RA.Trim(out:gsub("[%s%.,!]+$", ""))
end

local function MSNormalizePhrase(s)
    if type(s) ~= "string" then return "" end
    s = s:lower():gsub("[^%a%d]+", " ")
    return RA.Trim(s)
end

-- Checks if normalized phrase `needle` appears as a whole word/phrase inside
-- normalized message `haystack`. Returns matched length (longer matches win).
local function MSContainsPhrase(haystack, needle)
    if haystack == "" or needle == "" then return nil end
    if haystack == needle then return #needle end
    local paddedHay = " " .. haystack .. " "
    local paddedNeedle = " " .. needle .. " "
    if paddedHay:find(paddedNeedle, 1, true) then
        return #needle
    end
    return nil
end

local function MSClassMap()
    local map = {}
    for _, member in ipairs(RA.GetRoster()) do map[member.name] = member.class end
    return map
end

-- Matches a cleaned message against MS.GetSpecCandidates() (optionally scoped
-- to the sender's class). Prefers exact/longest candidate matches to avoid
-- partial collisions (e.g., "frost" vs "frost tank" or "resto shaman").
local function MSMatchCandidate(cleanMsg, senderClass, exactOnly)
    local normMsg = MSNormalizePhrase(cleanMsg)
    if normMsg == "" then return nil end

    local bestSpec = nil
    local bestScore = -1
    local upperClass = senderClass and senderClass:upper() or nil
    local candidates = MS.GetSpecCandidates()

    local function consider(specLabel, phrase, candidateClass)
        local normPhrase = MSNormalizePhrase(phrase)
        local matchLen
        if exactOnly then
            -- Plain-word fallback: the whole message must be the spec/alias.
            if normPhrase == "" or normMsg ~= normPhrase then return end
            matchLen = #normPhrase
        else
            matchLen = MSContainsPhrase(normMsg, normPhrase)
        end
        if not matchLen then return end

        local classMatch = false
        if candidateClass and candidateClass ~= "" then
            if upperClass and candidateClass:upper() == upperClass then
                classMatch = true
            else
                return
            end
        end

        local exactBonus = (normMsg == normPhrase) and 1000 or 0
        local classBonus = classMatch and 250 or 0
        local score = exactBonus + classBonus + matchLen

        if score > bestScore then
            bestScore = score
            bestSpec = specLabel
        end
    end

    for _, entry in ipairs(candidates or {}) do
        if type(entry) == "string" then
            consider(entry, entry, nil)
        elseif type(entry) == "table" then
            local specLabel = entry.spec or (entry.aliases and entry.aliases[1])
            if specLabel and specLabel ~= "" then
                consider(specLabel, specLabel, entry.class)
                if type(entry.aliases) == "table" then
                    for _, alias in ipairs(entry.aliases) do
                        if type(alias) == "string" and alias ~= "" then
                            consider(specLabel, alias, entry.class)
                        end
                    end
                end
            end
        end
    end

    return bestSpec
end

-- Returns spec, kind. kind = "ms" for "MS <spec>" messages (may overwrite an
-- entry), or "chat" for a plain word/phrase that exactly equals a configured
-- spec/alias (may only create an entry or refresh one that came from chat).
local function MSParse(msg, senderClass)
    local clean = MSCleanMessage(msg)
    if clean == "" then return nil end

    local low = " " .. clean:lower() .. " "
    local s = low:find("[^%a%d]ms[^%a%d]")
    if s then
        local rest = MSStripFiller(clean:sub(s + 2))
        if rest ~= "" then
            local matched = MSMatchCandidate(rest, senderClass)
            local finalSpec = matched or rest
            if #finalSpec > MS_MAX_SPEC_LETTERS then finalSpec = finalSpec:sub(1, MS_MAX_SPEC_LETTERS) end
            return finalSpec, "ms", matched ~= nil
        end
    end

    -- Fallback: raider posted just a spec word/phrase without "MS <spec>"
    local candidateSpec = MSMatchCandidate(clean, senderClass, true)
    if candidateSpec then
        if #candidateSpec > MS_MAX_SPEC_LETTERS then candidateSpec = candidateSpec:sub(1, MS_MAX_SPEC_LETTERS) end
        return candidateSpec, "chat", true
    end

    return nil
end

local ui = {
    frame = nil,
    timerText = nil,
    statusText = nil,
    acceptButton = nil,
    cancelButton = nil,
    editListButton = nil,
    scroll = nil,
    scrollChild = nil,
    emptyText = nil,
    manualAddDropdown = nil,
    rows = {},
    lastTimerSecond = nil,
    editorFrame = nil,
    editorScroll = nil,
    editorChild = nil,
    editorRows = {},
    newSpecBox = nil,
    newAliasesBox = nil,
    newClassDropdown = nil,
    selectedNewClass = "",
}

-- Direct Spec Candidate List Editor ----------------------------------------
local CLASS_OPTIONS = {
    { text = "Any Class",    value = "" },
    { text = "Death Knight", value = "DEATHKNIGHT" },
    { text = "Druid",        value = "DRUID" },
    { text = "Hunter",       value = "HUNTER" },
    { text = "Mage",         value = "MAGE" },
    { text = "Paladin",      value = "PALADIN" },
    { text = "Priest",       value = "PRIEST" },
    { text = "Rogue",        value = "ROGUE" },
    { text = "Shaman",       value = "SHAMAN" },
    { text = "Warlock",      value = "WARLOCK" },
    { text = "Warrior",      value = "WARRIOR" },
}

local function MSColoredClassLabel(cls)
    if not cls or cls == "" then
        return "|cffccccccAny Class|r"
    end
    local upper = cls:upper()
    local label = CLASS_LABELS[upper] or cls
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[upper]
    if c then
        return string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5), label)
    end
    return label
end

local function MSParseAliasesCSV(raw)
    local out = {}
    local seen = {}
    for token in tostring(raw or ""):gmatch("[^,]+") do
        local clean = RA.Trim(token):lower()
        if clean ~= "" and not seen[clean] then
            seen[clean] = true
            table.insert(out, clean)
        end
    end
    return out
end

local function MSGetEditorRow(i)
    local row = ui.editorRows[i]
    if row then return row end

    row = CreateFrame("Frame", nil, ui.editorChild)
    row:SetWidth(408)
    row:SetHeight(24)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)

    row.classTag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.classTag:SetPoint("LEFT", 2, 0)
    row.classTag:SetWidth(94)
    row.classTag:SetJustifyH("LEFT")

    row.specBox = CreateFrame("EditBox", "RaidAssignmentsSpecCandBox" .. i, row, "InputBoxTemplate")
    row.specBox:SetPoint("LEFT", row.classTag, "RIGHT", 8, 0)
    row.specBox:SetWidth(96)
    row.specBox:SetHeight(18)
    row.specBox:SetAutoFocus(false)
    row.specBox:SetMaxLetters(MS_MAX_SPEC_LETTERS)

    row.aliasBox = CreateFrame("EditBox", "RaidAssignmentsSpecAliasBox" .. i, row, "InputBoxTemplate")
    row.aliasBox:SetPoint("LEFT", row.specBox, "RIGHT", 6, 0)
    row.aliasBox:SetWidth(178)
    row.aliasBox:SetHeight(18)
    row.aliasBox:SetAutoFocus(false)
    row.aliasBox:SetMaxLetters(160)

    -- Rows are bound to the candidate table itself (row.cand), never to a list
    -- position, so edits and deletes always hit the item that is on screen.
    local function findCandidate(list, item)
        for idx, v in ipairs(list) do
            if v == item then return idx end
        end
        return nil
    end

    row.delBtn = RA.MakeButton(row, "X", 20, 18, function()
        local list = MSEnsureCandidates()
        local idx = row.cand and findCandidate(list, row.cand)
        if idx then
            table.remove(list, idx)
            RA.Log("INFO", "removed MS spec candidate %s", tostring(row.cand.spec))
            MS.RefreshCandidateEditor()
        end
    end)
    row.delBtn:SetPoint("LEFT", row.aliasBox, "RIGHT", 6, 0)

    local function commitRow(self)
        self:ClearFocus()
        local list = MSEnsureCandidates()
        local item = row.cand
        local idx = item and findCandidate(list, item)
        if not idx then return end

        local newSpec = RA.Trim(row.specBox:GetText() or "")
        local aliases = MSParseAliasesCSV(row.aliasBox:GetText() or "")
        if newSpec == "" and #aliases > 0 then
            newSpec = aliases[1]
        end
        if newSpec == "" then
            table.remove(list, idx)
            MS.RefreshCandidateEditor()
            return
        end
        item.spec = newSpec
        if #aliases == 0 then
            aliases = { newSpec:lower() }
        end
        item.aliases = aliases
        -- No re-sort here: rows must not jump while you tab between boxes.
        -- The list is sorted when the editor closes.
        MS.RefreshCandidateEditor()
    end

    row.specBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); MS.RefreshCandidateEditor() end)
    row.specBox:SetScript("OnEnterPressed", commitRow)
    row.specBox:SetScript("OnEditFocusLost", commitRow)

    row.aliasBox:SetScript("OnEscapePressed", function(self) self:ClearFocus(); MS.RefreshCandidateEditor() end)
    row.aliasBox:SetScript("OnEnterPressed", commitRow)
    row.aliasBox:SetScript("OnEditFocusLost", commitRow)

    ui.editorRows[i] = row
    return row
end

function MS.RefreshCandidateEditor()
    if MS.RefreshSpecTester then MS.RefreshSpecTester() end
    if not ui.editorFrame or not ui.editorFrame:IsShown() then return end
    local list = MSEnsureCandidates()
    for i, item in ipairs(list) do
        local row = MSGetEditorRow(i)
        row.cand = item
        if not row.specBox:HasFocus() then
            row.specBox:SetText(item.spec or "")
            row.specBox:SetCursorPosition(0)
        end
        if not row.aliasBox:HasFocus() then
            row.aliasBox:SetText(table.concat(item.aliases or {}, ", "))
            row.aliasBox:SetCursorPosition(0)
        end
        row.classTag:SetText(MSColoredClassLabel(item.class))
        row:Show()
    end
    for i = #list + 1, #ui.editorRows do
        ui.editorRows[i].cand = nil
        ui.editorRows[i]:Hide()
    end
    ui.editorChild:SetHeight(math.max(1, #list * 24))
end

local function MSBuildCandidateEditor()
    if ui.editorFrame then return end
    local f = CreateFrame("Frame", "RaidAssignmentsMSCandidateEditor", UIParent)
    f:SetWidth(500)
    f:SetHeight(416)
    if ui.frame then
        f:SetPoint("TOPLEFT", ui.frame, "TOPRIGHT", 6, 0)
    else
        f:SetPoint("CENTER")
    end
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:Hide()
    RA.ApplySolidBlackWindow(f, "FULLSCREEN_DIALOG")
    f:HookScript("OnShow", function(self)
        self:SetFrameStrata("FULLSCREEN_DIALOG")
        self:SetToplevel(true)
        RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG")
    end)

    -- Closing the editor is the one place edits get sorted into class order.
    f:HookScript("OnHide", function()
        MSSortCandidatesByClass(MSEnsureCandidates())
    end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Editable Spec Candidates")

    local closeX = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeX:SetPoint("TOPRIGHT", -2, -2)

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 14, -30)
    hint:SetWidth(432)
    hint:SetJustifyH("LEFT")
    hint:SetText("|cffaaaaaaEdit specs or comma-separated phrases (e.g. \"frost tank, blood dk, uh\").|r")

    local hClass = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hClass:SetPoint("TOPLEFT", 16, -62)
    hClass:SetText("Class")

    local hSpec = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hSpec:SetPoint("TOPLEFT", 138, -62)
    hSpec:SetText("Display Spec")

    local hAlias = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hAlias:SetPoint("TOPLEFT", 242, -62)
    hAlias:SetJustifyH("LEFT")
    hAlias:SetText("Matched Words / Phrases")

    ui.editorScroll = CreateFrame("ScrollFrame", "RaidAssignmentsMSCandidateScroll", f, "UIPanelScrollFrameTemplate")
    ui.editorScroll:SetPoint("TOPLEFT", 12, -78)
    ui.editorScroll:SetPoint("BOTTOMRIGHT", -32, 76)

    ui.editorChild = CreateFrame("Frame", nil, ui.editorScroll)
    ui.editorChild:SetWidth(440)
    ui.editorChild:SetHeight(1)
    ui.editorScroll:SetScrollChild(ui.editorChild)

    -- Add new spec candidate row
    local classDD = CreateFrame("Frame", "RaidAssignmentsMSNewClassDD", f, "UIDropDownMenuTemplate")
    classDD:SetPoint("BOTTOMLEFT", -6, 37)
    UIDropDownMenu_SetWidth(classDD, 102)
    if RaidAssignmentsMSNewClassDDText then
        RaidAssignmentsMSNewClassDDText:SetWidth(92)
    end
    UIDropDownMenu_SetText(classDD, "|cffccccccClass|r")
    UIDropDownMenu_Initialize(classDD, function(self, level)
        for _, opt in ipairs(CLASS_OPTIONS) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = (opt.value == "") and "|cffccccccClass|r" or MSColoredClassLabel(opt.value)
            info.value = opt.value
            info.checked = ((ui.selectedNewClass or "") == opt.value)
            info.func = function(btn)
                ui.selectedNewClass = btn.value or ""
                local label = (ui.selectedNewClass == "") and "|cffccccccClass|r" or MSColoredClassLabel(ui.selectedNewClass)
                UIDropDownMenu_SetText(classDD, label)
                if RaidAssignmentsMSNewClassDDText then
                    RaidAssignmentsMSNewClassDDText:SetWidth(92)
                end
                CloseDropDownMenus()
            end
            UIDropDownMenu_AddButton(info, level)
        end
    end)
    ui.newClassDropdown = classDD

    local addSpecBox = CreateFrame("EditBox", "RaidAssignmentsMSNewSpecBox", f, "InputBoxTemplate")
    addSpecBox:SetPoint("BOTTOMLEFT", 138, 47)
    addSpecBox:SetWidth(98)
    addSpecBox:SetHeight(18)
    addSpecBox:SetAutoFocus(false)
    addSpecBox:SetMaxLetters(MS_MAX_SPEC_LETTERS)
    ui.newSpecBox = addSpecBox

    local addAliasBox = CreateFrame("EditBox", "RaidAssignmentsMSNewAliasBox", f, "InputBoxTemplate")
    addAliasBox:SetPoint("BOTTOMLEFT", 242, 47)
    addAliasBox:SetWidth(188)
    addAliasBox:SetHeight(18)
    addAliasBox:SetAutoFocus(false)
    addAliasBox:SetMaxLetters(160)
    ui.newAliasesBox = addAliasBox

    local function addNewCandidate()
        local rawSpec = RA.Trim(ui.newSpecBox:GetText() or "")
        local rawAliases = RA.Trim(ui.newAliasesBox:GetText() or "")
        if rawSpec == "" or rawAliases == "" then
            RA.Notice("Enter both a Display Spec and Matched Words / Phrases to add.")
            return
        end
        local aliases = MSParseAliasesCSV(rawAliases)
        if #aliases == 0 then
            RA.Notice("Enter both a Display Spec and Matched Words / Phrases to add.")
            return
        end
        local cls = (ui.selectedNewClass and ui.selectedNewClass ~= "") and ui.selectedNewClass or nil
        MS.AddSpecCandidate({ spec = rawSpec, aliases = aliases, class = cls })
        ui.newSpecBox:SetText("")
        ui.newAliasesBox:SetText("")
        ui.newSpecBox:ClearFocus()
        ui.newAliasesBox:ClearFocus()
        RA.Notice("Added spec candidate: " .. rawSpec)
    end

    addSpecBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    addSpecBox:SetScript("OnEnterPressed", addNewCandidate)
    addAliasBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    addAliasBox:SetScript("OnEnterPressed", addNewCandidate)

    local addBtn = RA.MakeButton(f, "Add Spec", 78, 22, addNewCandidate)
    addBtn:SetPoint("BOTTOMLEFT", 14, 14)

    local resetBtn = RA.MakeButton(f, "Reset Defaults", 98, 22, function()
        MS.ResetSpecCandidates()
        RA.Notice("Reset MS spec candidates to defaults.")
    end)
    resetBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)

    local doneBtn = RA.MakeButton(f, "Done", 68, 22, function()
        f:Hide()
    end)
    doneBtn:SetPoint("BOTTOMRIGHT", -14, 14)

    ui.editorFrame = f
end

-- Spec Match Tester (Options > Spec Tester, everyone) --------------------
-- Runs a typed message through the same matching as raid chat, for a chosen
-- sender class, against this computer's spec candidate list. Only its own
-- input box is checked; nothing is recorded, posted or synced.

-- Result of matching `text` from a sender of `class`: matched, spec.
-- spec is the display spec when matched, or the text an "ms <text>" message
-- would be kept as when no candidate matched (nil when nothing is recorded).
function MS.TestMatch(text, class)
    local spec, _, matched = MSParse(text or "", class)
    return matched and true or false, spec
end

local tester = {}

local function MSTesterUpdate()
    if not tester.frame then return end
    local text = tester.input:GetText() or ""
    if RA.Trim(text) == "" then
        tester.result:SetText("|cffaaaaaaType a chat message to test it.|r")
        tester.detail:SetText("")
        return
    end
    local matched, spec = MS.TestMatch(text, tester.class)
    if matched then
        tester.result:SetText("|cff33ff33Matched:|r " .. tostring(spec):gsub("|", "||"))
        tester.detail:SetText("")
    else
        tester.result:SetText("|cffff5555Not matched|r")
        if spec then
            tester.detail:SetText("|cffaaaaaaWould be kept as typed: \"" .. tostring(spec):gsub("|", "||") .. "\"|r")
        else
            tester.detail:SetText("|cffaaaaaaNot recorded as a main spec change.|r")
        end
    end
end

local function MSTesterSetClass(cls)
    tester.class = cls
    local label = MSColoredClassLabel(cls)
    UIDropDownMenu_SetText(tester.classDD, label)
    MSTesterUpdate()
end

local function MSBuildTester()
    if tester.frame then return end
    local f = CreateFrame("Frame", "RaidAssignmentsSpecTesterFrame", UIParent)
    f:SetWidth(300)
    f:SetHeight(216)
    f:SetPoint("CENTER", 0, 60)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        RA.SaveWindowPos(self, "spectester")
    end)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetToplevel(true)
    f:Hide()
    RA.RestoreWindowPos(f, "spectester")
    RA.ApplySolidBlackWindow(f, "FULLSCREEN_DIALOG")
    f:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Spec Match Tester")
    local closeX = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeX:SetPoint("TOPRIGHT", -2, -2)

    local classLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    classLabel:SetPoint("TOPLEFT", 14, -38)
    classLabel:SetText("Sender's class")

    local dd = CreateFrame("Frame", "RaidAssignmentsSpecTesterClassDD", f, "UIDropDownMenuTemplate")
    dd:SetPoint("TOPLEFT", -4, -58)
    UIDropDownMenu_SetWidth(dd, 110)
    UIDropDownMenu_Initialize(dd, function(self, level)
        for _, opt in ipairs(CLASS_OPTIONS) do
            if opt.value ~= "" then
                local info = UIDropDownMenu_CreateInfo()
                info.text = MSColoredClassLabel(opt.value)
                info.value = opt.value
                info.checked = (tester.class == opt.value)
                info.func = function(btn)
                    MSTesterSetClass(btn.value)
                    CloseDropDownMenus()
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end
    end)
    tester.classDD = dd

    local msgLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    msgLabel:SetPoint("TOPLEFT", 14, -94)
    msgLabel:SetText("Chat message")

    local input = CreateFrame("EditBox", "RaidAssignmentsSpecTesterInput", f, "InputBoxTemplate")
    input:SetPoint("TOPLEFT", 20, -108)
    input:SetWidth(262)
    input:SetHeight(22)
    input:SetAutoFocus(false)
    input:SetMaxLetters(255)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    input:SetScript("OnTextChanged", function() MSTesterUpdate() end)
    tester.input = input

    local result = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    result:SetPoint("TOPLEFT", 14, -140)
    result:SetWidth(272)
    result:SetJustifyH("LEFT")
    tester.result = result

    local detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOPLEFT", result, "BOTTOMLEFT", 0, -3)
    detail:SetWidth(272)
    detail:SetJustifyH("LEFT")
    tester.detail = detail

    -- Opens the spec candidate list; edits there update the result here.
    local listBtn = RA.MakeButton(f, "Spec List", 90, 22, function() MS.ToggleCandidateEditor() end)
    listBtn:SetPoint("BOTTOMLEFT", 14, 12)
    listBtn:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Edit Spec Candidates", 1, 1, 1)
        GameTooltip:AddLine("Opens the spec candidate list this tester matches against. Changes apply here right away.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    listBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local closeBtn = RA.MakeButton(f, "Close", 70, 22, function() f:Hide() end)
    closeBtn:SetPoint("BOTTOMRIGHT", -14, 12)

    tester.frame = f
    local _, myClass = UnitClass("player")
    MSTesterSetClass(myClass or "WARRIOR")
end

function MS.ToggleSpecTester()
    MSBuildTester()
    if tester.frame:IsShown() then
        tester.frame:Hide()
    else
        tester.frame:Show()
        MSTesterUpdate()
        tester.input:SetFocus()
    end
end

-- Keep an open tester in step with spec list edits.
local function MSTesterRefresh()
    if tester.frame and tester.frame:IsShown() then MSTesterUpdate() end
end
MS.RefreshSpecTester = MSTesterRefresh

function MS.ToggleCandidateEditor()
    MSBuildCandidateEditor()
    if ui.editorFrame:IsShown() then
        ui.editorFrame:Hide()
    else
        ui.editorFrame:Show()
        MS.RefreshCandidateEditor()
    end
end

-- Roster members that are not already in the MS change list.
local function MSAddCandidates()
    local out = {}
    for _, member in ipairs(RA.GetRoster()) do
        if state.entries[member.name] == nil then
            table.insert(out, member)
        end
    end
    return out
end

-- Once the list is finalized, only the raid leader (LEADER mode) may change
-- it; assistants (ASSIST mode) can edit until then but are shut out afterwards.
local function MSLocked()
    if RaidAssignmentsDB.testMode then return false end
    if GetNumRaidMembers() == 0 then return false end
    if RA.PlayerIsRaidLeader() then return false end
    return MSFinalized()
end

function MS.IsEditLocked() return MSLocked() end
function MS.IsFinalized() return MSFinalized() end

local function MSFormatTime(seconds)
    seconds = math.max(0, math.ceil(seconds))
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- "MS List Finalized" plus who edited it afterwards, if anyone did.
local function MSFinalizedLabel()
    local by = RaidAssignmentsDB.msEditedBy
    if by and by ~= "" then return "MS List Finalized (edited by " .. by .. ")" end
    return "MS List Finalized"
end
MS.FinalizedLabel = MSFinalizedLabel

-- Entries can be edited / added while the timer runs and after it ends (leader
-- and assistants), but not while another user's request is running.
local function MSEditable()
    return (state.active or state.closed) and not RA.IsReadOnlyMode() and not MSLocked()
        and MSRemoteLeft() <= 0
end

-- Finalize countdown hint for the status line (raid only): the time left once
-- the list is accepted, or that the countdown waits for Accept Changes.
local function MSFinalizeSuffix()
    if RaidAssignmentsDB.testMode or GetNumRaidMembers() == 0 then return "" end
    local left = MSFinalizeLeft()
    if left then return " Finalized in " .. MSFormatTime(left) .. "." end
    if not MSListAccepted() then
        return " Finalized " .. MSFormatTime(MS.GetFinalizeSeconds()) .. " after it is accepted."
    end
    return ""
end

local function MSGetRow(i)
    local row = ui.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, ui.scrollChild)
    row:SetWidth(300)
    row:SetHeight(26)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(118)
    row.name:SetJustifyH("LEFT")
    -- InputBoxTemplate derives child names from the frame name: must be unique.
    row.edit = CreateFrame("EditBox", "RaidAssignmentsMSEdit" .. i, row, "InputBoxTemplate")
    row.edit:SetPoint("LEFT", 130, 0)
    row.edit:SetWidth(128)
    row.edit:SetHeight(20)
    row.edit:SetAutoFocus(false)
    row.edit:SetMaxLetters(MS_MAX_SPEC_LETTERS)
    row.clear = RA.MakeButton(row, "X", 24, 20, function()
        local who = row.player
        if not who or not MSEditable() then return end
        state.entries[who] = nil
        state.sources[who] = nil
        for idx, n in ipairs(state.order) do
            if n == who then table.remove(state.order, idx) break end
        end
        MSInvalidate("cleared " .. who)
        if row.edit:HasFocus() then row.edit:ClearFocus() end
        MS.Refresh()
    end)
    row.clear:SetPoint("LEFT", row.edit, "RIGHT", 6, 0)
    row.clear:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Clear this MS change", 1, 1, 1)
        GameTooltip:AddLine("Removes this raider's entry. Requires Accept Changes again.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    row.clear:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.edit:SetScript("OnEditFocusGained", function(self)
        if not MSEditable() then self:ClearFocus() end
    end)
    row.edit:SetScript("OnTextChanged", function(self, userInput)
        if not userInput then return end
        local who = row.player
        if not who then return end
        if not MSEditable() then
            self:SetText(state.entries[who] or "")
            return
        end
        state.entries[who] = self:GetText()
        state.sources[who] = "manual"
        MSInvalidate("edited " .. who)
        MS.Refresh()
    end)
    ui.rows[i] = row
    return row
end

function MS.Refresh()
    if not ui.frame then return end
    local editable = MSEditable()
    local classes = MSClassMap()

    -- Timer + status text
    local remoteLeft = MSRemoteLeft()
    if state.active then
        ui.timerText:SetText("Time left: |cffffd100" .. MSFormatTime(state.endsAt - GetTime()) .. "|r")
        if editable then
            ui.statusText:SetText("|cffaaaaaaListening for \"MS <spec>\" or known specs in raid chat. You can also add raiders manually below.|r")
        else
            ui.statusText:SetText("|cffaaaaaaListening for \"MS <spec>\" or known specs in raid chat...|r")
        end
    elseif remoteLeft > 0 then
        -- Another addon user's request: the timer is synchronized from them.
        ui.timerText:SetText("Time left: |cffffd100" .. MSFormatTime(remoteLeft) .. "|r")
        ui.statusText:SetText("|cffaaaaaa" .. tostring(state.remoteBy or "Another user") .. " is collecting MS changes. Post \"ms <spec>\" or your spec in raid chat before the timer ends.|r")
    elseif (state.closed or #state.order > 0) and MSFinalized() then
        -- Finalization window is over: same message for leader, assistants and
        -- read-only peers. Only the raid leader can still edit.
        local by = RaidAssignmentsDB.msEditedBy
        local edited = by and by ~= ""
        ui.timerText:SetText("|cff33ff33MS List Finalized" .. (edited and " (edited)" or "") .. ".|r")
        local extra = ""
        if edited then extra = "\n|cffaaaaaaEdited by " .. by .. " after it was finalized.|r" end
        if editable and not state.accepted then extra = extra .. "\n|cffffa500Click Accept Changes to apply your edits.|r" end
        ui.statusText:SetText("|cffffd100Only the Raid Leader can edit the list.|r" .. extra)
    elseif state.closed then
        if RA.IsReadOnlyMode() then
            ui.timerText:SetText("|cffff5555MS changes are closed|r")
            ui.statusText:SetText("|cffaaaaaaRead-only: only the raid leader/assistant can edit.|r|cffffd100" .. MSFinalizeSuffix() .. "|r")
        elseif state.accepted then
            ui.timerText:SetText("|cffff5555MS changes are closed|r")
            ui.statusText:SetText("|cff33ff33Accepted.|r Included in Announce assignments (Pug Tools).|cffffd100" .. MSFinalizeSuffix() .. "|r")
        else
            ui.timerText:SetText("|cffff5555MS changes are closed|r")
            ui.statusText:SetText("|cffffa500Edit entries if needed, then click Accept Changes.|r|cffffd100" .. MSFinalizeSuffix() .. "|r")
        end
    else
        ui.timerText:SetText("No request running")
        ui.statusText:SetText("|cffaaaaaaUse Request MS Changes on the Pug Tools tab.|r")
    end

    -- Rows (one per detected raider, in order of detection)
    for i, who in ipairs(state.order) do
        local row = MSGetRow(i)
        row.player = who
        row.name:SetText(RA.ColoredNameText(who, classes[who]))
        if not row.edit:HasFocus() then
            row.edit:SetText(state.entries[who] or "")
            row.edit:SetCursorPosition(0)
        end
        row.edit:EnableMouse(editable)
        if editable then row.clear:Enable() else row.clear:Disable() end
        if not editable then row.edit:ClearFocus() end
        row.edit:SetTextColor(editable and 1 or 0.8, editable and 1 or 0.8, editable and 1 or 0.8)
        row:Show()
    end
    for i = #state.order + 1, #ui.rows do
        ui.rows[i].player = nil
        ui.rows[i]:Hide()
    end
    ui.scrollChild:SetHeight(math.max(1, #state.order * 26))
    if #state.order == 0 then
        ui.emptyText:SetText((state.active or remoteLeft > 0) and "Nothing detected yet." or (state.closed and "No changes were detected." or ""))
        ui.emptyText:Show()
    else
        ui.emptyText:Hide()
    end

    -- Accept button: for leader/assist, only while the current entries are not
    -- already accepted. While the timer is still running it is available once something was
    -- recorded; clicking it then asks to cancel the timer early.
    if editable and not state.accepted and (state.closed or (state.active and state.changedThisRun and #state.order > 0)) then
        ui.acceptButton:Enable()
    else
        ui.acceptButton:Disable()
    end
    ui.acceptButton:SetText(state.accepted and "Accepted" or "Accept Changes")

    if ui.finalizeButton then
        local inRaid = not RaidAssignmentsDB.testMode and GetNumRaidMembers() > 0
        if editable and state.closed and inRaid and not MSFinalized() then
            ui.finalizeButton:Enable()
        else
            ui.finalizeButton:Disable()
        end
    end

    if ui.cancelButton then
        if state.active and not RA.IsReadOnlyMode() then
            ui.cancelButton:Enable()
        else
            ui.cancelButton:Disable()
        end
    end

    if ui.manualAddDropdown and ui.manualAddDropdown.Refresh then
        ui.manualAddDropdown:Refresh(nil, MSAddCandidates(), true, not editable)
    end
end

-- Readable differences between two accepted lists ({ {name=, spec=}, ... }).
local function MSDiffLines(old, new)
    local oldMap, newMap, lines = {}, {}, {}
    for _, e in ipairs(old or {}) do oldMap[e.name] = e.spec end
    for _, e in ipairs(new or {}) do newMap[e.name] = e.spec end
    for _, e in ipairs(new or {}) do
        local o = oldMap[e.name]
        if o == nil then
            table.insert(lines, "Added: " .. e.name .. " - " .. e.spec)
        elseif o ~= e.spec then
            table.insert(lines, "Changed: " .. e.name .. " - " .. o .. " -> " .. e.spec)
        end
    end
    for _, e in ipairs(old or {}) do
        if newMap[e.name] == nil then
            table.insert(lines, "Removed: " .. e.name .. " (was " .. e.spec .. ")")
        end
    end
    return lines
end

local MS_EDIT_REPORT_MAX = 10

-- silent = true skips the "will be finalized" notice (used by Finalize List).
-- skipPush = true leaves the push to the caller (Finalize List pushes once, after
-- it has set the finalize clock, so peers never get a stale one first).
local function MSAcceptNow(silent, skipPush)
    if not MSEditable() or not state.closed then return end
    local list = {}
    for _, who in ipairs(state.order) do
        local spec = RA.Trim(state.entries[who] or "")
        if spec ~= "" then table.insert(list, { name = who, spec = spec }) end
    end
    local final = MSFinalStore()
    local oldList = final.list
    local wasFinal = MSFinalized()
    -- Raid leader re-accepting an already finalized list: tell everyone what changed.
    local editedAfterFinal = (not silent) and wasFinal and RA.PlayerIsRaidLeader()
    local me = RA.StripRealm(UnitName("player")) or ""
    local diff = editedAfterFinal and MSDiffLines(oldList, list) or {}
    final.list = list
    final.accepted = true
    final.epoch = (tonumber(final.epoch) or 0) + 1
    final.updatedBy = me
    state.accepted = true
    state.invalidatedEpoch = nil
    -- The finalize countdown starts now (a finalized list stays finalized).
    if not wasFinal then MSStartFinalizeClock() end
    if #diff > 0 then RaidAssignmentsDB.msEditedBy = me end
    MSScheduleLive()
    RA.Log("INFO", "MS changes accepted (%d entries, epoch=%d)", #list, final.epoch)
    RA.Notice("MS changes accepted (" .. #list .. " entr" .. (#list == 1 and "y" or "ies") .. "). Use Announce assignments on the Pug Tools tab to report them.")
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    -- Push the accepted list to the group right away (dedicated, small message
    -- block that receivers apply even if their epoch counter is ahead).
    if not skipPush and Sync and Sync.PushMS then Sync.PushMS(true) end
    -- Edits to a finalized list: report them in local chat and send them to peers.
    if #diff > 0 then
        local shown = {}
        for i = 1, math.min(#diff, MS_EDIT_REPORT_MAX) do shown[i] = diff[i] end
        if #diff > MS_EDIT_REPORT_MAX then
            table.insert(shown, string.format("...and %d more change(s)", #diff - MS_EDIT_REPORT_MAX))
        end
        -- Reported in your own chat window only (peers get them over addon sync).
        for _, line in ipairs(MS.EditChatLines(me, shown)) do RA.Notice(line) end
        if Sync and Sync.BroadcastMSEdit then Sync.BroadcastMSEdit(shown) end
        RA.Log("INFO", "leader edited finalized MS list (%d changes)", #diff)
    end
    -- Only now (after acceptance) tell the user about the finalize countdown.
    if not silent and not RaidAssignmentsDB.testMode and GetNumRaidMembers() > 0 then
        local left = MSFinalizeLeft()
        if left then
            RA.Notice(string.format("The MS change list will be finalized in %d seconds. After finalization, only the raid leader can edit the list.", math.ceil(left)))
        end
    end
end

-- Local chat lines for an edit of the finalized list:
-- "Finalized MS List edited by Name: Added: A - Frost; Changed: B - Holy -> Ret"
-- split at about 240 characters.
function MS.EditChatLines(editor, changes)
    local lines, cur = {}, "Finalized MS List edited by " .. tostring(editor or "?") .. ": "
    local first = true
    for _, c in ipairs(changes or {}) do
        local piece = (first and "" or "; ") .. tostring(c):gsub("|", "/")
        if #cur + #piece > 240 and not first then
            lines[#lines + 1] = cur
            cur = "Finalized MS List edits (cont.): " .. tostring(c):gsub("|", "/")
        else
            cur = cur .. piece
        end
        first = false
    end
    lines[#lines + 1] = cur
    return lines
end

StaticPopupDialogs["RAIDASSIGNMENTS_MS_ACCEPT_EARLY"] = {
    text = "The MS timer is still running.\n\nCancel the timer early and accept the changes recorded so far?",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        MS.CancelRequest()
        MSAcceptNow()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Accept Changes: while the timer is still running, ask whether to cancel it
-- early first; otherwise accept right away.
local function MSAccept()
    if state.active then
        if RA.IsReadOnlyMode() or not MSEditable() then return end
        StaticPopup_Show("RAIDASSIGNMENTS_MS_ACCEPT_EARLY")
        return
    end
    MSAcceptNow()
end

-- Finalize right away instead of waiting out the countdown: accepts the
-- current entries, then marks the list finalized for everyone (the push
-- carries the finalized flag).
local function MSFinalizeNow()
    if not MSEditable() or not state.closed then return end
    if RaidAssignmentsDB.testMode or GetNumRaidMembers() == 0 then
        RA.Notice("Finalizing is only used in a raid.")
        return
    end
    if MSFinalized() then return end
    MSAcceptNow(true, true) -- must run before the finalize clock is set (assistants lock out after it); the push below carries the finalize clock
    if not state.accepted then return end
    RaidAssignmentsDB.msClosedAt = time() - MSEditWindow() - 1
    RaidAssignmentsDB.msFinalized = true
    RA.Log("INFO", "MS list finalized manually")
    if Sync and Sync.PushMS then Sync.PushMS(true) end
    if not RaidAssignmentsDB.testMode then
        RA.Notice("You finalized the MS change list.")
        if Sync and Sync.BroadcastMSFinalized then Sync.BroadcastMSFinalized() end
    end
    MSScheduleLive()
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

local function MSBuildWindow()
    if ui.frame then return end
    local msFrame = CreateFrame("Frame", "RaidAssignmentsMSFrame", UIParent)
    msFrame:SetWidth(340)
    msFrame:SetHeight(518)
    if RA.UI.frame then
        msFrame:SetPoint("TOPLEFT", RA.UI.frame, "TOPRIGHT", 6, 0)
    else
        msFrame:SetPoint("CENTER")
    end
    -- Until the player drags it, this window follows the main window; once
    -- moved, its own position is saved and used instead.
    RA.RestoreWindowPos(msFrame, "ms")
    msFrame:EnableMouse(true)
    msFrame:SetMovable(true)
    msFrame:RegisterForDrag("LeftButton")
    msFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    msFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        RA.SaveWindowPos(self, "ms")
    end)
    msFrame:Hide()
    RA.ApplySolidBlackWindow(msFrame, "FULLSCREEN_DIALOG")
    msFrame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

    local heading = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    heading:SetPoint("TOPLEFT", 16, -14)
    heading:SetText("Main Spec Changes")

    local closeX = CreateFrame("Button", nil, msFrame, "UIPanelCloseButton")
    closeX:SetPoint("TOPRIGHT", -2, -2)

    ui.timerText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    ui.timerText:SetPoint("TOPLEFT", 16, -44)

    ui.statusText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.statusText:SetPoint("TOPLEFT", 16, -68)
    ui.statusText:SetWidth(308)
    ui.statusText:SetJustifyH("LEFT")

    local hName = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hName:SetPoint("TOPLEFT", 20, -112)
    hName:SetText("Raider")
    local hSpec = msFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hSpec:SetPoint("TOPLEFT", 150, -112)
    hSpec:SetText("Main Spec Change")

    ui.scroll = CreateFrame("ScrollFrame", "RaidAssignmentsMSScrollFrame", msFrame, "UIPanelScrollFrameTemplate")
    ui.scroll:SetPoint("TOPLEFT", 14, -130)
    ui.scroll:SetPoint("BOTTOMRIGHT", -34, 118)
    ui.scrollChild = CreateFrame("Frame", nil, ui.scroll)
    ui.scrollChild:SetWidth(300)
    ui.scrollChild:SetHeight(1)
    ui.scroll:SetScrollChild(ui.scrollChild)

    ui.emptyText = msFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    ui.emptyText:SetPoint("TOP", ui.scroll, "TOP", 0, -20)

    local addLabel = msFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    addLabel:SetPoint("BOTTOMLEFT", 20, 86)
    addLabel:SetText("Add Raider:")

    local addDD = RA.MakeDropdown(msFrame, 108, function(value)
        if not value or value == "" then return end
        if not MSEditable() then
            RA.Notice("Main spec changes can only be added while a request is running or after it ends (and not in read-only mode).")
            if ui.manualAddDropdown and ui.manualAddDropdown.Refresh then
                ui.manualAddDropdown:Refresh(nil, MSAddCandidates(), true, not MSEditable())
            end
            return
        end
        if not state.entries[value] then
            table.insert(state.order, value)
            state.entries[value] = ""
            state.sources[value] = "manual"
            MSInvalidate("manually added " .. value)
            RA.Log("INFO", "MS manually added raider: %s", value)
        else
            RA.Notice(value .. " is already in the Main Spec Changes list.")
        end
        MS.Refresh()
        if ui.manualAddDropdown then
            ui.manualAddDropdown.value = nil
            UIDropDownMenu_SetText(ui.manualAddDropdown, "— unassigned —")
        end
    end)
    addDD:SetPoint("LEFT", addLabel, "RIGHT", -6, -2)
    addDD:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Add Raider to MS Changes", 1, 1, 1)
        GameTooltip:AddLine("Select a raid roster member (colored by class) to manually add them to the list, then enter their new spec. Works while the countdown is running too.", nil, nil, nil, true)
        if MSRemoteLeft() > 0 then
            GameTooltip:AddLine("Another user's request is running.", 1, 0.35, 0.35, true)
        elseif not (state.active or state.closed) then
            GameTooltip:AddLine("Available once an MS request has been started.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        elseif MSLocked() then
            GameTooltip:AddLine("The edit window has ended: only the raid leader can edit.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    addDD:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ui.manualAddDropdown = addDD

    ui.editListButton = RA.MakeButton(msFrame, "Spec List", 72, 22, MS.ToggleCandidateEditor)
    ui.editListButton:SetPoint("BOTTOMRIGHT", -16, 82)
    ui.editListButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Edit Spec Candidates", 1, 1, 1)
        GameTooltip:AddLine("Add, edit, or remove spec names and phrases/aliases matched when raiders post without \"MS <spec>\". Saved automatically.", nil, nil, nil, true)
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.editListButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    ui.acceptButton = RA.MakeButton(msFrame, "Accept Changes", 124, 26, MSAccept)
    ui.acceptButton:SetPoint("BOTTOMLEFT", 16, 16)
    ui.acceptButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Accept Changes", 1, 1, 1)
        GameTooltip:AddLine("Finalizes the main spec changes so Announce assignments (Pug Tools) or Post MS Changes can report them. Editing any entry afterwards requires clicking this again.", nil, nil, nil, true)
        if state.active and not RA.IsReadOnlyMode() then
            GameTooltip:AddLine("The timer is still running: you will be asked whether to cancel it early.", 1, 0.82, 0, true)
            if not (state.changedThisRun and #state.order > 0) then
                GameTooltip:AddLine("Available once at least one change has been recorded.", 1, 0.35, 0.35, true)
            end
        elseif not state.closed then
            GameTooltip:AddLine("Available once the countdown has ended (or was cancelled with recorded changes).", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        elseif MSLocked() then
            GameTooltip:AddLine("The edit window has ended: only the raid leader can edit.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.acceptButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    ui.finalizeButton = RA.MakeButton(msFrame, "Finalize List", 124, 26, MSFinalizeNow)
    ui.finalizeButton:SetPoint("BOTTOMLEFT", 16, 48)
    ui.finalizeButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Finalize List", 1, 1, 1)
        GameTooltip:AddLine("Finalizes the list right now instead of waiting for the finalize countdown (" .. MSEditWindow() .. " seconds after Accept Changes). Pending changes are accepted first. Afterwards only the Raid Leader can edit the list.", nil, nil, nil, true)
        GameTooltip:AddLine("Raid leader and assistants only.", 1, 0.82, 0, true)
        if RaidAssignmentsDB.testMode or GetNumRaidMembers() == 0 then
            GameTooltip:AddLine("Only used in a raid.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        elseif MSFinalized() then
            GameTooltip:AddLine("The list is already finalized.", 1, 0.35, 0.35, true)
        elseif MSRemoteLeft() > 0 or state.active then
            GameTooltip:AddLine("Available once the countdown has ended (or was cancelled).", 1, 0.35, 0.35, true)
        elseif not state.closed then
            GameTooltip:AddLine("Nothing to finalize yet.", 1, 0.35, 0.35, true)
        elseif MSLocked() then
            GameTooltip:AddLine("The edit window has ended: only the raid leader can edit.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.finalizeButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    ui.cancelButton = RA.MakeButton(msFrame, "Cancel Timer", 92, 26, function()
        MS.CancelRequest()
    end)
    ui.cancelButton:SetPoint("LEFT", ui.acceptButton, "RIGHT", 6, 0)
    ui.cancelButton:SetScript("OnEnter", function(self)
        RA.ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Cancel Timer", 1, 1, 1)
        GameTooltip:AddLine("Stops the active MS listening countdown without posting a closing message. Changes recorded so far are kept and can be accepted.", nil, nil, nil, true)
        if not state.active then
            GameTooltip:AddLine("Only available while a countdown is active.", 1, 0.35, 0.35, true)
        elseif RA.IsReadOnlyMode() then
            GameTooltip:AddLine(RA.DisabledReason(), 1, 0.35, 0.35, true)
        elseif MSLocked() then
            GameTooltip:AddLine("The edit window has ended: only the raid leader can edit.", 1, 0.35, 0.35, true)
        end
        GameTooltip:Show()
        RA.ApplySolidTooltipStyle(GameTooltip)
    end)
    ui.cancelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local closeButton = RA.MakeButton(msFrame, "Close", 80, 26, function() msFrame:Hide() end)
    closeButton:SetPoint("BOTTOMRIGHT", -16, 16)

    ui.frame = msFrame
end

function MS.OpenWindow()
    MSBuildWindow()
    ui.frame:Show()
    MS.Refresh()
end

-- Chat intake -----------------------------------------------------------
local function MSRecord(sender, spec, kind)
    kind = kind or "ms"
    local existing = state.entries[sender]
    -- A plain word may fill an empty row or refresh an entry it created itself,
    -- but never replaces a manual edit, an "ms <spec>" entry or a carried-over one.
    if kind == "chat" and existing ~= nil and existing ~= "" and state.sources[sender] ~= "chat" then
        RA.Log("DEBUG", "MS plain-word match for %s ignored (keeping %s, source=%s)",
            sender, tostring(existing), tostring(state.sources[sender] or "carried over"))
        return
    end
    if existing == nil then
        table.insert(state.order, sender)
    end
    state.entries[sender] = spec
    state.sources[sender] = kind
    -- A new or different spec edits the existing list and needs re-accepting.
    -- (After storing it: the invalidate check compares the list as it now is.)
    if existing ~= spec then MSInvalidate("detected " .. sender) end
    RA.Log("DEBUG", "MS detected (%s): %s -> %s", kind, sender, spec)
    MS.Refresh()
end

function MS.HandleChat(msg, sender)
    if not state.active or not msg or not sender then return end
    local clean = RA.StripRealm(sender)
    if not clean then return end
    -- Never treat our own request/closing announcements as a player's MS.
    local trimmed = RA.Trim(msg):lower()
    if trimmed == MS_REQUEST_TEXT:lower() or trimmed == MS_CLOSED_TEXT:lower() then return end
    local senderClass = MSClassMap()[clean]
    local spec, kind = MSParse(msg, senderClass)
    if spec then MSRecord(clean, spec, kind) end
end

-- Timer -------------------------------------------------------------------
local MS_SIM = {
    { 0.10, "Frostbyte", "MS Frost" },
    { 0.20, "Aegwynn",   "ms: Holy" },
    { 0.30, "Duskfall",  "Ms - Shadow" },
    { 0.40, "Juniper",   "my ms is now Resto" },
    { 0.50, "Kestrel",   "chatting, no change here" },
    { 0.60, "Aegwynn",   "MS Ret" },
    { 0.70, "Thorn",     "ms marksmanship" },
    { 0.80, "Cinder",    "MS arcane" },
    { 0.85, "Vesper",    "ret" },
    { 0.90, "Bramble",   "resto shaman" },
}

local msTimerFrame = CreateFrame("Frame")
msTimerFrame:Hide()

local function MSClose()
    state.active = false
    state.closed = true
    state.changedThisRun = false
    MSScheduleLive()
    state.sim = nil
    msTimerFrame:Hide()
    -- The finalize countdown only runs for an accepted list. Nothing new came
    -- in (the carried-over list is still accepted): it starts right away.
    RaidAssignmentsDB.msClosedAt = nil
    if state.accepted then MSStartFinalizeClock() end
    RA.Log("INFO", "MS window closed with %d detected entries", #state.order)
    -- Closing message is automatic: it skips the button cooldown.
    if not RA.IsReadOnlyMode() then
        RA.Deliver({ MS_CLOSED_TEXT })
    end
    if state.accepted then
        RA.Notice("MS changes are closed. No changes since the last accept.")
    else
        RA.Notice("MS changes are closed. Review the entries and click Accept Changes. The list is finalized " .. MS.GetFinalizeSeconds() .. " seconds after it is accepted.")
    end
    MS.OpenWindow()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

msTimerFrame:SetScript("OnUpdate", function(self)
    local now = GetTime()
    if state.sim then
        local elapsed = now - state.startedAt
        for _, item in ipairs(state.sim) do
            if not item.done and elapsed >= item.at then
                item.done = true
                MS.HandleChat(item.msg, item.who)
            end
        end
    end
    if now >= state.endsAt then
        MSClose()
        return
    end
    local sec = math.ceil(state.endsAt - now)
    if sec ~= ui.lastTimerSecond then
        ui.lastTimerSecond = sec
        if ui.frame and ui.frame:IsShown() then
            ui.timerText:SetText("Time left: |cffffd100" .. MSFormatTime(state.endsAt - now) .. "|r")
        end
        local pugPanel = RA.UI.pugPanel
        if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    end
end)

function MS.StartRequest()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can request MS changes.")
        return
    end
    if state.active then
        RA.Notice("An MS change request is already running.")
        MS.OpenWindow()
        return
    end
    -- No countdown unless there is a raid to ask (test mode simulates one).
    if not RA.IsActive() then
        RA.Notice("You must be in a raid to request MS changes.")
        return
    end
    if MSLocked() then
        RA.Notice("The MS edit window has ended: only the raid leader can start a new MS change request now.")
        return
    end
    local lockLeft, lockBy = MS.RemoteLockRemaining()
    if lockLeft > 0 then
        RA.Notice(string.format("%s already started an MS change request. Wait %ds before starting another.", lockBy or "Another user", math.ceil(lockLeft)))
        return
    end
    if RA.CooldownBlocked() then return end

    local pugPanel = RA.UI.pugPanel
    local box = pugPanel and pugPanel.msDuration
    local seconds = MSClampSeconds(box and box:GetText() or RaidAssignmentsDB.msDuration)
    RaidAssignmentsDB.msDuration = seconds
    if box then box:SetText(tostring(seconds)) end

    -- New request: previous detections are kept; new messages only add to or
    -- edit them. After a reload the session is empty, so rebuild it from the
    -- last accepted snapshot.
    local final = MSFinalStore()
    if #state.order == 0 and final.list and #final.list > 0 then
        state.entries, state.order = {}, {}
        for _, item in ipairs(final.list) do
            table.insert(state.order, item.name)
            state.entries[item.name] = item.spec
        end
        state.accepted = final.accepted and true or false
    end
    state.prevClosed = state.closed
    state.prevClosedAt = MSFinalizeSnapshot() -- restored if cancelled with nothing new
    state.changedThisRun = false
    state.runBaseline = MSEntryMap()
    -- Entries carried over from before this request count as reviewed: only an
    -- explicit "ms <spec>" or a manual edit may change them.
    state.sources = {}
    state.closed = false
    state.active = true
    MSResetFinalize() -- a new request opens a fresh edit window
    state.duration = seconds
    state.startedAt = GetTime()
    state.endsAt = state.startedAt + seconds
    ui.lastTimerSecond = nil
    state.sim = nil
    if RaidAssignmentsDB.testMode then
        state.sim = {}
        for _, s in ipairs(MS_SIM) do
            table.insert(state.sim, { at = s[1] * seconds, who = s[2], msg = s[3] })
        end
    end
    RA.Log("INFO", "MS request started (%ds)", seconds)
    RA.StartSendCooldown()
    RA.Deliver({ MS_REQUEST_TEXT })
    if not RaidAssignmentsDB.testMode and Sync.BroadcastMSRequest then Sync.BroadcastMSRequest(seconds) end
    msTimerFrame:Show()
    MSScheduleLive()
    MS.OpenWindow()
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

-- Full reset of the MS session (stops a running countdown without announcing).
-- wipeSaved also drops the saved accepted list; used when joining/leaving a
-- group. Without it only the session and test data go (test mode toggle).
function MS.ResetSession(wipeSaved)
    state.active, state.closed, state.sim = false, false, nil
    state.entries, state.order, state.accepted = {}, {}, false
    state.sources = {}
    state.testFinal = nil
    msTimerFrame:Hide()
    state.remoteUntil, state.remoteBy = nil, nil
    state.remoteStarted, state.remoteDuration, state.remoteEnded = nil, nil, false
    state.remotePrevSet, state.remotePrevClosedAt = false, nil
    state.changedThisRun, state.prevClosed, state.prevClosedAt = false, false, nil
    state.runBaseline, state.invalidatedEpoch = nil, nil
    state.awaitUntil = nil
    if wipeSaved then
        RaidAssignmentsDB.msFinal = { accepted = false, list = {}, epoch = 0, updatedBy = "" }
        MSResetFinalize()
    end
    RA.Log("INFO", "MS session reset (wipeSaved=%s)", tostring(wipeSaved and true or false))
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

-- Lines for Announce assignments (Pug Tools). Only accepted data is reported.
function MS.GetReportLines()
    local lines = {}
    local final = MSFinalStore()
    if not final.accepted then return lines end
    local parts = {}
    for _, item in ipairs(final.list or {}) do
        if RA.InRoster(item.name) then
            table.insert(parts, item.name .. ": " .. (item.spec:gsub("|", "/")))
        end
    end
    local prefix = "Main Spec Changes: "
    local cur = prefix
    local first = true
    for _, part in ipairs(parts) do
        local piece = first and part or (" / " .. part)
        if #cur + #piece > 240 and not first then
            table.insert(lines, cur)
            cur = "MS Changes (cont.): " .. part
        else
            cur = cur .. piece
        end
        first = false
    end
    if not first then table.insert(lines, cur) end
    return lines
end

-- Accepted (finalized) main spec changes for the read-only info screen:
-- { { name = ..., spec = ... }, ... }, only players still in the raid.
function MS.GetFinalList()
    local out = {}
    local final = MSFinalStore()
    if not final.accepted then return out end
    for _, item in ipairs(final.list or {}) do
        if RA.InRoster(item.name) then
            out[#out + 1] = { name = item.name, spec = (item.spec or ""):gsub("|", "/") }
        end
    end
    return out
end

-- Manual clear (Clear this tab / Clear all tabs): wipes the accepted list and
-- the detections. A running countdown keeps running.
function MS.Clear()
    if MSFinalized() then
        RA.Notice("The MS change list is finalized, so the MS changes were not cleared.")
        return
    end
    if MSLocked() then
        RA.Notice("The MS edit window has ended: only the raid leader can clear MS changes now.")
        return
    end
    local final = MSFinalStore()
    final.list, final.accepted = {}, false
    state.invalidatedEpoch = nil
    final.epoch = (tonumber(final.epoch) or 0) + 1
    final.updatedBy = RA.StripRealm(UnitName("player")) or ""
    state.entries, state.order, state.accepted = {}, {}, false
    state.sources = {}
    if not state.active then state.closed = false end
    MSResetFinalize()
    RA.Log("INFO", "MS changes cleared manually (epoch=%d)", final.epoch)
    MSScheduleLive()
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    if Sync and Sync.PushMS then Sync.PushMS(true) end
end

function MS.IsActive()
    return state.active and true or false
end

function MS.CancelRequest()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can cancel MS requests.")
        return
    end
    if not state.active then
        RA.Notice("No active MS countdown to cancel.")
        return
    end
    -- Changes recorded while the timer ran are kept: the list closes as if the
    -- timer had ended (without the chat announcement) so it can be accepted.
    local kept = state.changedThisRun and #state.order > 0
    state.active = false
    state.sim = nil
    state.changedThisRun = false
    ui.lastTimerSecond = nil
    msTimerFrame:Hide()
    if kept then
        -- The recorded changes need Accept Changes; the finalize countdown starts then.
        state.closed = true
        RaidAssignmentsDB.msClosedAt = nil
        if state.accepted then MSStartFinalizeClock() end
    else
        -- Nothing new: go back to how things were before the request.
        state.closed = state.prevClosed and true or false
        MSRestoreFinalize(state.prevClosedAt)
    end
    if not RaidAssignmentsDB.testMode and Sync.BroadcastMSCancel then Sync.BroadcastMSCancel(kept and true or false) end
    MSScheduleLive()
    RA.Log("INFO", "MS countdown cancelled (kept changes=%s, entries=%d)", tostring(kept and true or false), #state.order)
    if kept then
        RA.Notice(string.format("MS change countdown cancelled. %d entr%s recorded: review them and click Accept Changes.", #state.order, #state.order == 1 and "y" or "ies"))
        MS.OpenWindow()
    else
        RA.Notice("MS change countdown cancelled.")
    end
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

function MS.UpdateStatusLabel(st)
    if not st then return end
    if state.active then
        st:SetText("|cffffd100Listening: " .. MSFormatTime(state.endsAt - GetTime()) .. "|r")
    elseif MSRemoteLeft() > 0 then
        st:SetText("|cffffd100Listening: " .. MSFormatTime(MSRemoteLeft()) .. "|r")
    elseif state.closed and MSFinalized() then
        local by = RaidAssignmentsDB.msEditedBy
        st:SetText("|cff33ff33Finalized" .. ((by and by ~= "") and " (edited)" or "") .. "|r")
    elseif state.closed then
        local left = MSFinalizeLeft()
        if state.accepted and left then
            st:SetText("|cff33ff33Accepted|r - finalized in " .. MSFormatTime(left))
        else
            st:SetText(state.accepted and "|cff33ff33Closed - accepted|r" or "|cffffa500Closed - needs Accept|r")
        end
    else
        st:SetText("")
    end
end

-- Live (in-progress) list for the other addon users: every entry, including
-- ones without a spec yet, plus the phase of the session.
function MS.ExportLive()
    local items = {}
    for _, who in ipairs(state.order) do
        table.insert(items, who .. "\031" .. (tostring(state.entries[who] or ""):gsub("|", "/")))
    end
    -- closedAgo = seconds since the finalize countdown started (nil = not counting).
    local closedAgo
    local at = RaidAssignmentsDB.msClosedAt
    if state.closed and not state.active and at and at <= time() then
        closedAgo = math.max(0, time() - at)
    end
    return {
        phase = state.active and "A" or (state.closed and "C" or "N"),
        accepted = state.accepted and true or false,
        closedAgo = closedAgo,
        finalized = MSFinalized() and true or false, -- sticky: stays true while the leader edits
        win = MSEditWindow(),
        editedBy = RaidAssignmentsDB.msEditedBy,
        items = items,
    }
end

-- The sender of a synced list has closed its request: their timer is over
-- here too (their live/accepted push can arrive a moment before our own copy
-- of the timer runs out).
local function MSEndRemoteFrom(sender)
    if state.remoteUntil and state.remoteBy == RA.StripRealm(sender or "") then
        state.remoteUntil = GetTime()
    end
end

function MS.SchedulePushLive() MSScheduleLive() end

-- Apply a live list received from the editing leader/assistant. Never touches
-- the saved accepted list and never re-broadcasts.
function MS.ApplyLive(payload, sender)
    if type(payload) ~= "table" or RaidAssignmentsDB.testMode then return false end
    if state.active then return false end -- we are running our own timer
    local entries, order = {}, {}
    for _, packed in ipairs(payload.items or {}) do
        local name, spec = tostring(packed):match("^([^\031]+)\031(.*)$")
        name = RA.StripRealm(RA.Trim(name or ""))
        spec = RA.Trim(spec or ""):gsub("|", "/")
        if name and name ~= "" and entries[name] == nil then
            table.insert(order, name)
            entries[name] = spec
        end
    end
    state.entries, state.order = entries, order
    state.sources = {}
    state.accepted = payload.accepted and true or false
    state.closed = (payload.phase == "C")
    if state.closed then MSEndRemoteFrom(sender) end
    if state.closed and MSRemoteLeft() <= 0 then
        MSApplyFinalizeFields(payload)
    end
    RA.Log("DEBUG", "applied live MS list from %s (phase=%s, entries=%d)", tostring(sender), tostring(payload.phase), #order)
    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    return true
end

-- Export only the finalized/accepted MS snapshot for addon sync.
function MS.ExportAcceptedSync()
    local final = MSFinalStore()
    local items = {}
    if final.accepted and type(final.list) == "table" then
        for _, entry in ipairs(final.list) do
            if type(entry) == "table" and entry.name and entry.name ~= "" then
                local cleanSpec = RA.Trim(tostring(entry.spec or "")):gsub("|", "/")
                if cleanSpec ~= "" then
                    table.insert(items, entry.name .. "\031" .. cleanSpec)
                end
            end
        end
    end
    -- Seconds since the finalize countdown started (the accept), so receivers
    -- finalize on the same clock. nil while the list is not accepted.
    local closedAgo
    local at = RaidAssignmentsDB.msClosedAt
    if at and at <= time() then closedAgo = math.max(0, time() - at) end
    return {
        accepted = final.accepted and true or false,
        epoch = tonumber(final.epoch) or 0,
        updatedBy = tostring(final.updatedBy or ""),
        items = items,
        closedAgo = closedAgo,
        finalized = MSFinalized() and true or false, -- sticky: stays true while the leader edits
        win = MSEditWindow(),
        editedBy = RaidAssignmentsDB.msEditedBy,
    }
end

-- Apply an accepted MS snapshot received from a raid leader or assistant.
function MS.ApplyAcceptedSync(payload, sender)
    if type(payload) ~= "table" then return false end
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return false end

    local final = MSFinalStore()
    local incomingEpoch = tonumber(payload.epoch) or 0
    local currentEpoch = tonumber(final.epoch) or 0
    local cleanSender = RA.StripRealm(sender) or tostring(payload.updatedBy or "")

    -- A finalized list can only be replaced by the raid leader: ignore a
    -- snapshot sent by an assistant (e.g. an older client that does not lock).
    if MSFinalized() then
        for i = 1, (GetNumRaidMembers() or 0) do
            local name, rank = GetRaidRosterInfo(i)
            if name and RA.StripRealm(name) == cleanSender then
                if rank == 1 then
                    RA.Log("DEBUG", "ignored MS snapshot from assistant %s: list is finalized", cleanSender)
                    return false
                end
                break
            end
        end
    end

    -- A forced payload comes from an explicit Accept/Clear click by a leader or
    -- assistant, so it always wins; otherwise the epoch counter decides.
    if not payload.force then
        if incomingEpoch < currentEpoch then
            return false
        elseif incomingEpoch == currentEpoch then
            if final.accepted == (payload.accepted and true or false) then
                local prevBy = tostring(final.updatedBy or "")
                if cleanSender <= prevBy then
                    return false
                end
            end
        end
    end

    local newList = {}
    local newEntries = {}
    local newOrder = {}
    local isAccepted = payload.accepted and true or false

    if isAccepted and type(payload.items) == "table" then
        for _, packed in ipairs(payload.items) do
            local name, spec = tostring(packed):match("^([^\031]+)\031(.*)$")
            name = RA.StripRealm(RA.Trim(name or ""))
            spec = RA.Trim(spec or ""):gsub("|", "/")
            if name and name ~= "" and spec ~= "" and not newEntries[name] then
                table.insert(newList, { name = name, spec = spec })
                table.insert(newOrder, name)
                newEntries[name] = spec
            end
        end
    end

    final.list = newList
    final.accepted = isAccepted
    final.epoch = math.max(incomingEpoch, currentEpoch)
    final.updatedBy = cleanSender

    if not state.active then
        state.entries = newEntries
        state.order = newOrder
        state.sources = {}
        state.accepted = isAccepted
        if isAccepted then
            state.closed = true
            MSEndRemoteFrom(sender)
        end
    end
    -- Finalize clock: receivers never ran it themselves, so they take the
    -- sender's (seconds since the accept, window length, finalized flag).
    if not state.active and MSRemoteLeft() <= 0 then
        if payload.finalized == nil and isAccepted and not payload.closedAgo then
            -- Older client without timing: treat as finalized, as before.
            if RaidAssignmentsDB.msClosedAt == nil then RaidAssignmentsDB.msClosedAt = 0 end
        else
            MSApplyFinalizeFields(payload)
        end
    end

    RA.Log("INFO", "applied synced accepted MS changes from %s (epoch=%d, accepted=%s, count=%d)",
        cleanSender ~= "" and cleanSender or "?", incomingEpoch, tostring(isAccepted), #newList)

    MS.Refresh()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
    if RA.UI.RefreshInfoView then RA.UI.RefreshInfoView() end
    if isAccepted and MS.AwaitingList() then
        state.awaitUntil = nil
        RA.Notice(string.format("Received the current MS changes list (%d entr%s) from %s.", #newList, #newList == 1 and "y" or "ies", cleanSender ~= "" and cleanSender or "the group"))
    end
    return true
end

-- Another addon user started a request: block starting a competing one until
-- their timer would have ended (or they cancel).
function MS.RemoteLockRemaining()
    local left = MSRemoteLeft()
    if left <= 0 then return 0, nil end
    return left, state.remoteBy
end

-- Seconds left on the running request timer (own or a peer's synced one).
function MS.GetRemaining()
    if state.active then return math.max(0, state.endsAt - GetTime()) end
    return MSRemoteLeft()
end

local function MSUpdatePugPanel()
    local pugPanel = RA.UI.pugPanel
    if pugPanel and pugPanel.msUpdate then pugPanel.msUpdate() end
end

function MS.NoteRemoteRequest(sender, seconds)
    if RaidAssignmentsDB.testMode then return end
    seconds = math.max(1, math.min(MS_MAX_SECONDS, math.floor((tonumber(seconds) or 60) + 0.5)))
    local resync = state.remoteBy == sender and MSRemoteLeft() > 0
    if not resync then
        -- First sight of this request: remember how to undo the finalize clock
        -- if it gets cancelled without changes.
        state.remotePrevSet = true
        state.remotePrevClosedAt = MSFinalizeSnapshot()
        state.remoteStarted = GetTime()
        state.remoteDuration = seconds
        -- A new request opens a fresh list: the finalize countdown starts again
        -- once the sender accepts it.
        MSResetFinalize()
    end
    state.remoteBy = sender
    state.remoteUntil = GetTime() + seconds
    state.remoteEnded = true
    if resync then
        RA.Log("DEBUG", "MS timer from %s re-synced (%ds left)", tostring(sender), seconds)
    else
        RA.Log("INFO", "MS request started by %s (%ds); local requests blocked", tostring(sender), seconds)
        if RA.IsReadOnlyMode() then
            RA.Notice(tostring(sender) .. " is collecting MS changes (" .. MSFormatTime(seconds) .. "). Post \"ms <spec>\" in raid chat to change your main spec.")
        else
            RA.Notice(tostring(sender) .. " started an MS change request (" .. MSFormatTime(seconds) .. "). You can't start one until it ends.")
        end
    end
    MS.Refresh()
    MSUpdatePugPanel()
end

-- Read-only members only get one notice once the list is accepted and
-- finalized (from the once-a-second check below), not this one.
function MS.NoteRemoteFinalized(sender)
    if RA.IsReadOnlyMode() then return end
    RA.Notice(string.format("%s finalized the MS change list.", tostring(sender or "A raid leader/assistant")))
end

-- The raid leader edited and re-accepted the finalized list. Everyone gets
-- the change lines in their own chat window; read-only raiders also get
-- the short "MS List Finalized (edited by ...)." notice after them.
function MS.NoteRemoteEdit(sender, lines)
    if type(lines) ~= "table" or #lines == 0 then return end
    local by = RA.StripRealm(sender or "") or ""
    if by ~= "" then RaidAssignmentsDB.msEditedBy = by end
    -- Everyone gets the change line(s); read-only raiders also get the short
    -- finalized notice after it.
    for _, line in ipairs(MS.EditChatLines(by ~= "" and by or "the raid leader", lines)) do RA.Notice(line) end
    if RA.IsReadOnlyMode() then RA.Notice(MSFinalizedLabel() .. ".") end
    MS.Refresh()
    MSUpdatePugPanel()
    if RA.UI.RefreshInfoView then RA.UI.RefreshInfoView() end
end

function MS.NoteRemoteCancel(sender, kept)
    if state.remoteBy == sender then
        state.remoteUntil, state.remoteBy = nil, nil
        state.remoteEnded = false
        if state.remotePrevSet then
            if kept then
                -- Their recorded changes still need Accept Changes; the accepted
                -- list they push then carries the finalize clock.
                RaidAssignmentsDB.msClosedAt = nil
            else
                MSRestoreFinalize(state.remotePrevClosedAt)
            end
            state.remotePrevSet, state.remotePrevClosedAt = false, nil
        end
        RA.Log("INFO", "MS request by %s cancelled (kept changes=%s); local requests allowed again", tostring(sender), tostring(kept and true or false))
        MS.Refresh()
        MSUpdatePugPanel()
    end
end

-- Once a second: release the remote-request lock when it expires, keep the
-- finalize countdown on screen and announce the finalize moment.
local lockFrame = CreateFrame("Frame")
-- Paused during combat (no per-frame work at all); it catches up once combat
-- ends. A countdown warning that falls inside a fight is skipped.
lockFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
lockFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
lockFrame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" then self:Hide() else self:Show() end
end)
local lockAccum, wasFinal = 0, nil
local warned, warnedFor = {}, nil
lockFrame:SetScript("OnUpdate", function(self, elapsed)
    lockAccum = lockAccum + elapsed
    if lockAccum < 1 then return end
    lockAccum = 0
    if state.remoteUntil then
        if MSRemoteLeft() <= 0 then
            -- The synced timer ran out. The finalize clock starts when the
            -- sender accepts the list (it arrives with their accepted push).
            local by = state.remoteBy
            state.remoteUntil, state.remoteBy = nil, nil
            state.remotePrevSet, state.remotePrevClosedAt = false, nil
            if state.remoteEnded then
                state.remoteEnded = false
                RA.Notice(string.format("%s's MS change request ended.", tostring(by or "The")))
            end
        end
        MSUpdatePugPanel()
        if ui.frame and ui.frame:IsShown() then MS.Refresh() end
    elseif state.closed and MSFinalizeLeft() then
        -- Finalize countdown in the MS window and the Pug Tools status line.
        if ui.frame and ui.frame:IsShown() then MS.Refresh() end
        MSUpdatePugPanel()
    end
    -- Other clients may not have seen the promotion yet: ask once more.
    if state.awaitUntil and not state.awaitRetried and MS.AwaitingList() and state.awaitUntil - GetTime() < 24 then
        state.awaitRetried = true
        if Sync and Sync.BroadcastMSWant then Sync.BroadcastMSWant() end
    end
    -- Local countdown warnings for the raid leader and assistants (read-only
    -- members only hear about it once it is finalized). Only warnings shorter
    -- than the countdown itself are shown.
    local fl = MSFinalizeLeft()
    if fl and state.accepted and not RaidAssignmentsDB.testMode and GetNumRaidMembers() > 0 and not state.active
        and not RA.IsReadOnlyMode() then
        local at = RaidAssignmentsDB.msClosedAt
        if warnedFor ~= at then warnedFor, warned = at, {} end
        for _, t in ipairs({ 120, 60 }) do
            if t < MSEditWindow() and fl <= t and fl > t - 5 and not warned[t] then
                warned[t] = true
                RA.Notice(string.format("MS change list will be finalized in %d seconds. After that only the Raid Leader can edit the list.", t))
            end
        end
    end
    local finalized = MSFinalized()
    if wasFinal == nil then
        wasFinal = finalized -- first tick after login: no notice for old state
    elseif finalized ~= wasFinal then
        wasFinal = finalized
        if finalized and (state.closed or #state.order > 0) then
            if not RA.IsReadOnlyMode() then
                RA.Notice(MSFinalizedLabel() .. ". Only the Raid Leader can edit the list.")
            elseif MSListAccepted() then
                RA.Notice("The MS change list has been accepted and finalized" ..
                    ((RaidAssignmentsDB.msEditedBy and RaidAssignmentsDB.msEditedBy ~= "") and (" (edited by " .. RaidAssignmentsDB.msEditedBy .. ")") or "") ..
                    ". Open it with /ras.")
            end
        end
        if RA.UI.RefreshInfoView then RA.UI.RefreshInfoView() end
        MS.Refresh()
        MSUpdatePugPanel()
    end
end)

-- Leadership handover ------------------------------------------------------
-- Called on every roster update with true/false (raid leader or not) or nil
-- when not in a raid. Becoming leader (from not-leader) asks the group for the
-- current accepted MS list; the previous leader / assistants whisper it back.
function MS.NoteLeaderState(isLeader)
    if RaidAssignmentsDB.testMode then return end
    local prev = state.leaderKnown
    state.leaderKnown = isLeader
    if isLeader == nil then
        state.wasLeader, state.demotedAt, state.awaitUntil = false, nil, nil
        return
    end
    if isLeader then
        state.wasLeader, state.demotedAt = true, nil
        if prev == false then MS.RequestListFromGroup() end
    elseif prev == true then
        state.demotedAt = GetTime()
    end
end

function MS.RequestListFromGroup()
    state.awaitUntil = GetTime() + 30
    state.awaitRetried = false
    RA.Log("INFO", "promoted to raid leader; requesting current MS list from the group")
    if Sync and Sync.BroadcastMSWant then Sync.BroadcastMSWant() end
end

function MS.AwaitingList()
    return state.awaitUntil ~= nil and GetTime() < state.awaitUntil
end

-- Who answers a leader's request: current leader/assistants, and the previous
-- leader for ten minutes after losing leadership (they may now be a plain
-- member). Only an accepted list is ever shared.
function MS.CanProvideList()
    if RaidAssignmentsDB.testMode or GetNumRaidMembers() == 0 then return false end
    if not MSFinalStore().accepted then return false end
    if RA.PlayerCanAnnounceInRaid() then return true end
    return state.wasLeader and state.demotedAt ~= nil and (GetTime() - state.demotedAt) < 600
end

-- Request button is blocked by another user's running request or by the
-- leader-only rule after the list is finalized.
function MS.RequestBlocked()
    return MS.RemoteLockRemaining() > 0 or MSLocked()
end
