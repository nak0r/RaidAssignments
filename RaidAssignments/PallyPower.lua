-- RaidAssignments - PallyPower.lua
-- Bridges Paladin Buff and Aura assignments in RaidAssignments into PallyPower v3.2.20
-- (WotLK 3.3.5a) or the PallyPower-Improved fork (v3.2.21+), so raid leaders and
-- assistants can push assignments to paladins running PallyPower.

local ADDON, RA = ...
local PP = {}
RA.PP = PP

-- Maps RaidAssignments Paladin Buff keys to PallyPower.Spells indices:
-- 1 = Blessing of Wisdom
-- 2 = Blessing of Might
-- 3 = Blessing of Kings
-- 4 = Blessing of Sanctuary
local BUFF_KEY_TO_PP_ID = {
    pug_buff_wisdom    = 1,
    pug_buff_might     = 2,
    pug_buff_kings     = 3,
    pug_buff_sanctuary = 4,
}

local PALADIN_BUFF_KEYS = {
    "pug_buff_kings",
    "pug_buff_might",
    "pug_buff_wisdom",
    "pug_buff_sanctuary",
}

-- Maps PallyPower.ClassID indices (1..11, including PET=11)
local PP_MAX_CLASSES = PALLYPOWER_MAXCLASSES or 11

local DEFAULT_CLASS_BY_ID = {
    [1]  = "WARRIOR",
    [2]  = "ROGUE",
    [3]  = "PRIEST",
    [4]  = "DRUID",
    [5]  = "PALADIN",
    [6]  = "HUNTER",
    [7]  = "MAGE",
    [8]  = "WARLOCK",
    [9]  = "SHAMAN",
    [10] = "DEATHKNIGHT",
    [11] = "PET",
}

-- Allowed class slots when pushing Blessing of Might (2); all others remain 0 (unassigned)
local MIGHT_ALLOWED_CLASSES = {
    DRUID       = true,
    DEATHKNIGHT = true,
    PALADIN     = true,
    WARRIOR     = true,
    ROGUE       = true,
    HUNTER      = true,
    SHAMAN      = true,
    PET         = true,
}

-- Allowed class slots when pushing Blessing of Wisdom (1); all others remain 0 (unassigned)
local WISDOM_ALLOWED_CLASSES = {
    DRUID   = true,
    PRIEST  = true,
    MAGE    = true,
    WARLOCK = true,
    PALADIN = true,
    HUNTER  = true,
    SHAMAN  = true,
    PET     = true,
}

-- Common WotLK 3.3.5a PallyPower aura IDs (matching PallyPower.Auras in PallyPowerValues.lua)
local AURA_NAME_TO_PP_ID = {
    DEVOTION      = 1,
    RETRIBUTION   = 2,
    CONCENTRATION = 3,
    SHADOW        = 4,
    FROST         = 5,
    FIRE          = 6,
    CRUSADER      = 7,
}

-- PallyPower-Improved (v3.2.21+) keeps one assignment section per expansion,
-- e.g. PallyPower_Assignments["Wrath"][paladin][class], and only reads the
-- section of its active flavor (PallyPower.flavor). v3.2.20 uses the flat
-- PallyPower_Assignments[paladin][class]. Returns the table to write into.
local function PPTable(root)
    local flavor = type(PallyPower) == "table" and PallyPower.flavor
    if flavor and type(root[flavor]) ~= "table" then
        root[flavor] = {}
    end
    if flavor then return root[flavor] end
    return root
end

-- The blessing and aura numbers above are the Wrath ones. In the fork's
-- Vanilla/TBC modes the numbering differs (e.g. 4 = Salvation), so pushing
-- would assign the wrong blessings.
local function FlavorMismatch()
    local flavor = type(PallyPower) == "table" and PallyPower.flavor
    return flavor and flavor ~= "Wrath"
end

function PP.IsAvailable()
    return type(PallyPower) == "table" or type(PallyPower_Assignments) == "table"
end

-- Whether PallyPower is on this computer: "loaded", "disabled" (installed but
-- turned off in the AddOns list), "notloaded" (installed and enabled but not
-- running, e.g. needs a reload) or "missing" (not installed).
function PP.InstallState()
    if PP.IsAvailable() then return "loaded" end
    if IsAddOnLoaded and IsAddOnLoaded("PallyPower") then return "loaded" end
    if not GetAddOnInfo then return "missing" end
    local ok, name, _, _, enabled, _, reason = pcall(GetAddOnInfo, "PallyPower")
    if not ok or not name or reason == "MISSING" then return "missing" end
    if not enabled or reason == "DISABLED" then return "disabled" end
    return "notloaded"
end

-- Tooltip warning for the current install state, or nil when it is loaded.
function PP.InstallWarning()
    local st = PP.InstallState()
    if st == "missing" then
        return "PallyPower is not installed. Install PallyPower (3.2.20 or PallyPower-Improved for 3.3.5a) to sync Paladin buffs."
    elseif st == "disabled" then
        return "PallyPower is installed but disabled. Enable it in the AddOns list at character select."
    elseif st == "notloaded" then
        return "PallyPower is installed but not loaded. Type /reload."
    end
    return nil
end

function PP.CanPush()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return false, "PallyPower sync is disabled in Test Mode."
    end
    if not RA.InRaid() then
        return false, "You must be in a raid to configure PallyPower."
    end
    if not RA.PlayerCanAnnounceInRaid() then
        return false, "Only the raid leader or an assistant can push PallyPower assignments."
    end
    if InCombatLockdown and InCombatLockdown() then
        return false, "Cannot update PallyPower assignments while in combat."
    end
    if not PP.IsAvailable() then
        return false, PP.InstallWarning() or "PallyPower is not loaded."
    end
    if FlavorMismatch() then
        return false, "PallyPower is set to " .. tostring(PallyPower.flavor) .. " (X-Flavor). Set it to Wrath to sync Paladin buffs."
    end
    return true
end

local function ResolveBlessingID(buffKey)
    return BUFF_KEY_TO_PP_ID[buffKey]
end

local function ResolveClassToken(classIdx)
    if type(PallyPower) == "table" and type(PallyPower.ClassID) == "table" then
        local v = PallyPower.ClassID[classIdx]
        if type(v) == "string" then
            return v
        end
    end
    return DEFAULT_CLASS_BY_ID[classIdx]
end

local function ResolveAuraID(atype)
    if type(atype) ~= "string" or atype == "" then return nil end
    local upper = atype:upper()
    for key, id in pairs(AURA_NAME_TO_PP_ID) do
        if upper:find(key, 1, true) then
            return id
        end
    end
    return nil
end

local function GetRaidPaladins(roster)
    local paladins = {}
    for _, member in ipairs(roster or {}) do
        if member.class == "PALADIN" and member.name and member.name ~= "" then
            paladins[member.name] = true
        end
    end
    return paladins
end

-- Returns a lookup table of paladins assigned to other Paladin Buff keys.
function PP.GetAssignedPaladinsExcept(excludeKey)
    local taken = {}
    for _, buffKey in ipairs(PALADIN_BUFF_KEYS) do
        if buffKey ~= excludeKey then
            local name = RA.GetData(buffKey).player
            if name and name ~= "" then
                taken[name] = buffKey
            end
        end
    end
    return taken
end

-- Resolves the effective PallyPower blessing ID for a given buff and class slot.
-- Disallowed classes for Might or Wisdom remain 0 (unassigned) rather than falling back.
function PP.ResolveBlessingForClass(blessingId, classIdx)
    if not blessingId or blessingId == 0 then
        return 0
    end
    local classToken = ResolveClassToken(classIdx)
    if blessingId == 2 then
        if classToken and MIGHT_ALLOWED_CLASSES[classToken] then
            return 2
        end
        return 0
    end
    if blessingId == 1 then
        if classToken and WISDOM_ALLOWED_CLASSES[classToken] then
            return 1
        end
        return 0
    end
    return blessingId
end

-- Collects primary blessing assignment per paladin AND tracks raid paladins + optional auras.
function PP.CollectPaladinBuffs()
    local roster = RA.GetRoster()
    RA.RefreshRosterSet(roster)

    local byPaladin = {}
    local seenPaladins = {}
    local raidPaladins = GetRaidPaladins(roster)

    for _, def in ipairs(RA.definitions or {}) do
        local ppBlessingId = def.key and ResolveBlessingID(def.key)
        if ppBlessingId then
            local paladinName = RA.GetData(def.key).player
            if paladinName and paladinName ~= "" and RA.InRoster(paladinName) and not seenPaladins[paladinName] then
                seenPaladins[paladinName] = true
                byPaladin[paladinName] = ppBlessingId
            end
        end
    end

    local aurasByPaladin = {}
    local expandedDefs = (type(RA.ExpandDefinitions) == "function") and RA.ExpandDefinitions(roster) or (RA.definitions or {})
    for _, def in ipairs(expandedDefs) do
        if not def.empty and def.key and def.key ~= "" and (def.atype or def.key:match("^aura")) then
            local d = RA.GetData(def.key)
            if d and d.player and d.player ~= "" and RA.InRoster(d.player) and d.atype and d.atype ~= "" then
                local auraId = ResolveAuraID(d.atype)
                if auraId then
                    aurasByPaladin[d.player] = auraId
                end
            end
        end
    end

    return byPaladin, raidPaladins, aurasByPaladin
end

function PP.CountKeys(tbl)
    local n = 0
    if type(tbl) == "table" then
        for _ in pairs(tbl) do n = n + 1 end
    end
    return n
end

-- PallyPower messages are queued and sent a few at a time. PallyPower sends
-- each message straight away, and a push used to send 11 per paladin at once;
-- in a full raid the server dropped some, so paladins (and the raid leader's
-- PallyPower, which takes each paladin's own SELF report as the truth) kept
-- the old blessing.
local PP_SEND_PER_TICK, PP_SEND_INTERVAL = 2, 0.1
local ppQueue, ppQueueHead = {}, 1
local ppSendFrame = CreateFrame("Frame")
ppSendFrame:Hide()
local ppSendTimer = 0
ppSendFrame:SetScript("OnUpdate", function(self, elapsed)
    ppSendTimer = ppSendTimer - elapsed
    if ppSendTimer > 0 then return end
    ppSendTimer = PP_SEND_INTERVAL
    for _ = 1, PP_SEND_PER_TICK do
        local msg = ppQueue[ppQueueHead]
        if not msg then break end
        ppQueue[ppQueueHead] = nil
        ppQueueHead = ppQueueHead + 1
        if type(PallyPower) == "table" and type(PallyPower.SendMessage) == "function" then
            pcall(PallyPower.SendMessage, PallyPower, msg)
        end
    end
    if not ppQueue[ppQueueHead] then
        ppQueue, ppQueueHead = {}, 1
        self:Hide()
    end
end)

local function QueuePPMessage(msg)
    ppQueue[#ppQueue + 1] = msg
    ppSendFrame:Show()
end

-- One MASSIGN sets every class slot of a paladin; an ASSIGN follows only for
-- the classes that differ (e.g. Might is not given to priests, mages and
-- warlocks). That is 1 to 4 messages per paladin instead of 11.
local function BroadcastPaladinSlots(paladinName, pTable)
    local base = (pTable and pTable[1]) or 0
    if pTable then
        -- Use the value most class slots share as the MASSIGN value.
        local counts, best = {}, 0
        for classIdx = 1, PP_MAX_CLASSES do
            local v = pTable[classIdx] or 0
            counts[v] = (counts[v] or 0) + 1
            if counts[v] > best then best, base = counts[v], v end
        end
    end
    local sent = 1
    QueuePPMessage(string.format("MASSIGN %s %d", paladinName, base))
    for classIdx = 1, PP_MAX_CLASSES do
        local v = (pTable and pTable[classIdx]) or 0
        if v ~= base then
            QueuePPMessage(string.format("ASSIGN %s %d %d", paladinName, classIdx, v))
            sent = sent + 1
        end
    end
    return sent
end

-- Writes a paladin's blessing across PallyPower class slots [1..11]. Classes
-- that cannot use Might/Wisdom are left at 0 (unassigned) rather than falling
-- back to another blessing; all other slots are cleared to 0 first.
local function WritePaladinSlots(paladinName, primaryBlessingId, broadcast)
    if type(PallyPower_Assignments) ~= "table" then
        PallyPower_Assignments = {}
    end

    local assignments = PPTable(PallyPower_Assignments)
    assignments[paladinName] = assignments[paladinName] or {}
    local pTable = assignments[paladinName]

    for classIdx = 1, PP_MAX_CLASSES do
        pTable[classIdx] = 0
    end

    local written = 0
    if primaryBlessingId and primaryBlessingId > 0 then
        for classIdx = 1, PP_MAX_CLASSES do
            local bId = PP.ResolveBlessingForClass(primaryBlessingId, classIdx)
            pTable[classIdx] = bId
            if bId and bId > 0 then
                written = written + 1
            end
        end
    end

    local messages = 0
    if broadcast then
        messages = BroadcastPaladinSlots(paladinName, pTable)
    end
    return written, messages
end

local function RefreshPallyPowerUI()
    if type(PallyPower) == "table" then
        if type(PallyPower.UpdateLayout) == "function" then
            pcall(PallyPower.UpdateLayout, PallyPower)
        end
        if type(PallyPower.ButtonsUpdate) == "function" then
            pcall(PallyPower.ButtonsUpdate, PallyPower)
        end
    end
    if type(PallyPowerConfigGrid_Update) == "function" then
        pcall(PallyPowerConfigGrid_Update)
    end
end

-- Push cooldown: each push writes PallyPower's assignments and broadcasts one
-- message per Paladin/class slot to the raid, so pushes are spaced out. A manual
-- push on cooldown is refused with a notice; an automatic one (PP Auto-Sync) is
-- deferred and runs once, with the latest assignments, when the cooldown ends.
local PUSH_COOLDOWN = 10
local lastPushAt = 0
local pendingAutoPush = false

function PP.GetPushCooldownRemaining()
    if lastPushAt <= 0 then return 0 end
    local left = PUSH_COOLDOWN - (GetTime() - lastPushAt)
    return left > 0 and left or 0
end

local pushTimer = CreateFrame("Frame")
pushTimer:Hide()
pushTimer:SetScript("OnUpdate", function(self)
    if PP.GetPushCooldownRemaining() > 0 then return end
    self:Hide()
    if pendingAutoPush then
        pendingAutoPush = false
        PP.ApplyToPallyPower(true)
    end
end)

-- silent = true suppresses chat notices when triggered automatically
function PP.ApplyToPallyPower(silent)
    if silent and RA.InCombat() then
        -- Automatic push during combat: do it once combat ends instead of skipping it.
        RA.RunAfterCombat("pallypower", function() PP.ApplyToPallyPower(true) end, 50)
        RA.Log("INFO", "PallyPower auto-sync held until combat ends")
        return false
    end
    local ok, reason = PP.CanPush()
    if not ok then
        if not silent then
            RA.Notice(reason)
        end
        RA.Log("WARN", "PallyPower push skipped: %s", tostring(reason))
        return false
    end

    local left = PP.GetPushCooldownRemaining()
    if left > 0 then
        if silent then
            pendingAutoPush = true
            pushTimer:Show()
            RA.Log("INFO", "PallyPower auto-sync deferred %.1fs (push cooldown)", left)
        else
            RA.Notice(string.format("PallyPower sync is on cooldown (%ds remaining).", math.ceil(left)))
        end
        return false
    end
    lastPushAt = GetTime()
    pendingAutoPush = false

    if type(PallyPower_Assignments) ~= "table" then
        PallyPower_Assignments = {}
    end

    local assigned, raidPaladins, aurasByPaladin = PP.CollectPaladinBuffs()
    local paladinCount = PP.CountKeys(assigned)
    local slotCount, msgCount = 0, 0

    -- Clear slots for raid paladins with no active RaidAssignments buff
    for paladinName in pairs(raidPaladins) do
        if not assigned[paladinName] then
            local _, m = WritePaladinSlots(paladinName, nil, true)
            msgCount = msgCount + m
        end
    end

    -- Apply active assignments
    for paladinName, blessingId in pairs(assigned) do
        local w, m = WritePaladinSlots(paladinName, blessingId, true)
        slotCount, msgCount = slotCount + w, msgCount + m
    end

    -- Push Aura Mastery aura selection to the assigned character in PallyPower
    if next(aurasByPaladin) ~= nil then
        if type(PallyPower_AuraAssignments) ~= "table" then
            PallyPower_AuraAssignments = {}
        end
        local auraAssignments = PPTable(PallyPower_AuraAssignments)
        for paladinName, auraId in pairs(aurasByPaladin) do
            auraAssignments[paladinName] = auraId
            QueuePPMessage(string.format("AASSIGN %s %d", paladinName, auraId))
            msgCount = msgCount + 1
        end
    end

    RefreshPallyPowerUI()

    RA.Log("INFO", "PallyPower: synced %d paladin(s) (%d class slot(s), %d message(s) queued)", paladinCount, slotCount, msgCount)
    if not silent then
        RA.Notice(string.format("PallyPower updated (%d paladin buff assignment(s) synced).", paladinCount))
    end
    return true
end

-- Returns a sorted list of raiders ({ name = ..., class = ... }) in the current
-- roster who do not have PallyPower detected.
function PP.GetRaidersWithoutPallyPower()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return {}
    end

    local roster = RA.GetRoster()
    local detected = {}

    -- 1. PallyPower v3.2.20 global AllPallys table (populated on ScanSpells / SELF messages)
    if type(AllPallys) == "table" then
        for name in pairs(AllPallys) do
            if type(name) == "string" and name ~= "" then
                detected[RA.StripRealm(name)] = true
            end
        end
    end

    -- 2. PallyPower v3.2.20 global SyncList array (populated via SyncAdd on ScanSpells / SELF)
    if type(SyncList) == "table" then
        for _, name in ipairs(SyncList) do
            if type(name) == "string" and name ~= "" then
                detected[RA.StripRealm(name)] = true
            end
        end
    end

    -- 3. Optional future/alternate PallyPower.roster if present
    if type(PallyPower) == "table" and type(PallyPower.roster) == "table" then
        for name in pairs(PallyPower.roster) do
            if type(name) == "string" and name ~= "" then
                detected[RA.StripRealm(name)] = true
            end
        end
    end

    -- 4. Local player if PallyPower is loaded
    if PP.IsAvailable() and UnitName then
        local me = UnitName("player")
        if me and me ~= "" then
            detected[RA.StripRealm(me)] = true
        end
    end

    local missing = {}
    for _, member in ipairs(roster or {}) do
        if member.class == "PALADIN" and member.name and member.name ~= "" and not detected[member.name] then
            table.insert(missing, { name = member.name, class = member.class })
        end
    end

    table.sort(missing, function(a, b) return a.name < b.name end)
    return missing
end


local REFRESH_COOLDOWN = 20
local lastRefreshAt = 0

function PP.GetRefreshCooldownRemaining()
    if lastRefreshAt <= 0 then return 0 end
    local left = REFRESH_COOLDOWN - (GetTime() - lastRefreshAt)
    return left > 0 and left or 0
end

-- Seconds since the last successful refresh request, or nil if none yet.
function PP.GetLastRefreshAge()
    if lastRefreshAt <= 0 then return nil end
    return GetTime() - lastRefreshAt
end

function PP.RequestRefresh(silent)
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        if not silent then
            RA.Notice("PallyPower refresh is disabled in Test Mode.")
        end
        return false
    end
    if not PP.IsAvailable() then
        if not silent then
            RA.Notice(PP.InstallWarning() or "PallyPower is not loaded.")
        end
        return false
    end
    if not RA.InRaid() then
        if not silent then
            RA.Notice("You must be in a raid to refresh PallyPower sync.")
        end
        return false
    end

    local left = PP.GetRefreshCooldownRemaining()
    if left > 0 then
        if not silent then
            RA.Notice(string.format("PallyPower refresh is on cooldown (%ds remaining).", math.ceil(left)))
        end
        return false
    end

    lastRefreshAt = GetTime()

    if type(PallyPower) == "table" and type(PallyPower.SendMessage) == "function" then
        if type(PallyPower.SendSelf) == "function" then
            pcall(PallyPower.SendSelf, PallyPower)
        end
        pcall(PallyPower.SendMessage, PallyPower, "REQ")
        if type(PallyPower.UpdateLayout) == "function" then
            pcall(PallyPower.UpdateLayout, PallyPower)
        end
        if type(PallyPowerConfigGrid_Update) == "function" then
            pcall(PallyPowerConfigGrid_Update)
        end
    end

    RA.Log("INFO", "PallyPower: requested roster/sync refresh (REQ)")
    if not silent then
        RA.Notice("Requested PallyPower roster refresh from the raid.")
    end
    return true
end

function PP.OnBuffChanged()
    if RaidAssignmentsDB and RaidAssignmentsDB.pallyPowerAutoSync then
        PP.ApplyToPallyPower(true)
    end
end
