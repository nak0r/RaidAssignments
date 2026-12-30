-- RaidAssignments - LootChanger.lua
-- Pug Tools "Loot Changer": switches the raid to Master Looter (preconfigured
-- character) a few seconds after boss combat starts, back to Group Loot a few
-- seconds after boss combat ends, can set the loot threshold for each mode, and
-- can auto loot boss loot for the master looter. Only the raid leader can change
-- the loot method (WoW rule). Boss fights are detected through the boss1-boss4
-- unit tokens with a fallback scan for active worldboss units when boss1-boss4
-- are not populated by the encounter/server.
-- Settings live in RaidAssignmentsDB.lootChanger and are NOT synced.

local ADDON, RA = ...
local Loot = {}
RA.Loot = Loot

Loot.onStatus = nil -- set by the UI: called when the loot method may have changed
-- Hooks used by LootTracker.lua (it needs the same boss detection, even when the
-- Loot Changer itself is off):
Loot.onBossKill = nil    -- called with the boss names when a fight ends in a kill
Loot.onLootOpened = nil  -- called before auto loot looks at an opened loot window
Loot.TrackerWants = nil  -- returns true while boss detection is needed for the tracker

-- Raids the optional instance filter can pick (English client names).
Loot.INSTANCES = {
    icc = "Icecrown Citadel", rs = "The Ruby Sanctum", uld = "Ulduar", naxx = "Naxxramas",
}
local RECENT_BOSS_SECONDS = 1200 -- auto loot stays armed this long after a boss fight
local GROUP_HOLD_MAX_SECONDS = 180 -- stop waiting for a dead master looter after this long
local OLD_GROUP_DELAY, NEW_GROUP_DELAY = 10, 25

-- Encounters won without a boss dying (the loot is in a chest), and how each is
-- recognised, the same way DBM does it: a victory yell or a spell cast.
local GUNSHIP, VALITHRIA = "Icecrown Gunship Battle", "Valithria Dreamwalker"
local VICTORY_YELLS = {
    ["Don't say I didn't warn ya, scoundrels! Onward, brothers and sisters!"] = GUNSHIP, -- Alliance
    ["The Alliance falter. Onward to the Lich King!"] = GUNSHIP,                          -- Horde
}
local VICTORY_SPELLS = { [71189] = VALITHRIA } -- Dreamwalker's Rage, cast once she is fully healed
local WON_QUIET_SECONDS = 60 -- her or the ships still being there must not start a new fight

local timers = {}          -- [tag] = { at = GetTime() + delay, fn = function }
local state = {
    inCombat = false,
    boss = false,          -- a boss encounter is active
    alive = {},            -- [guid] = name of tracked bosses still alive
    fought = {},           -- [name] = true for every boss seen in this fight
    allowed = false,       -- this fight is in an instance the Loot Changer may act in
    waitEnd = false,       -- we left combat; waiting for the whole raid to leave it
}
local bossNames = {}       -- names of bosses seen this raid (used to spot boss corpses)
local lastBossTime = 0     -- last time a boss fight started or ended (for auto loot)
local scanAcc, endAcc = 0, 0
local autoLootUntil = 0    -- accept BoP confirmations until this time
local quietUntil = 0       -- no boss scan right after an encounter was won by yell or spell
local events = CreateFrame("Frame") -- event handler; its OnUpdate only runs while there is work

-- Items blacklisted by default (can be removed in the Pug Tools tab): id, name, quality.
local DEFAULT_BLACKLIST = {
    { 50274, "Shadowfrost Shard", 1 },
    { 45038, "Fragment of Val'anyr", 4 },
    { 50226, "Festergut's Acidic Blood", 1 },
    { 50231, "Rotface's Acidic Blood", 1 },
}

local function Cfg()
    local c = RaidAssignmentsDB and RaidAssignmentsDB.lootChanger
    if c and not c.blacklistSeeded then
        -- Added once only, so an item the user removes does not come back.
        c.autoLootBlacklist = c.autoLootBlacklist or {}
        for _, d in ipairs(DEFAULT_BLACKLIST) do
            if c.autoLootBlacklist[d[1]] == nil then
                c.autoLootBlacklist[d[1]] = { name = d[2], quality = d[3] }
            end
        end
        c.blacklistSeeded = true
    end
    if c and not c.groupDelayUpdated then
        -- Once only: a saved delay still at the old default (10) moves to the new
        -- default, so the raid leader has time to run back and loot after a wipe
        -- on a kill. A delay the user picked themselves is kept.
        if tonumber(c.groupDelay) == OLD_GROUP_DELAY then
            c.groupDelay = NEW_GROUP_DELAY
            RA.Log("INFO", "loot changer: swap-to-group delay raised from %d to %d sec. (new default)", OLD_GROUP_DELAY, NEW_GROUP_DELAY)
        end
        c.groupDelayUpdated = true
    end
    return c
end

local function Schedule(tag, delay, fn)
    timers[tag] = { at = GetTime() + math.max(0, delay or 0), fn = fn }
    events:Show()
end

local function Cancel(tag) timers[tag] = nil end

-- Who may edit ANY Loot Changer setting (swaps, thresholds, auto loot, filters,
-- blacklist): the raid leader only (rank 2), or anyone in test mode. Assistants
-- and regular members see the controls locked. Settings stay local to this
-- computer and are never sent over addon messages.
function Loot.CanEdit()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return true end
    return RA.InRaid() and RA.PlayerIsRaidLeader() and true or false
end

-- Who may edit the AUTO LOOT settings (checkbox, quality filter, blacklist):
-- the raid leader, or whoever is the current master looter (they are the one
-- whose client auto loots). Everything else in the Loot Changer stays leader-only.
function Loot.CanEditAutoLoot()
    if Loot.CanEdit() then return true end
    if not RA.InRaid() then return false end
    local method, ml = Loot.GetMethod()
    return method == "master" and ml ~= nil and ml == RA.StripRealm(UnitName("player"))
end

-- Swaps are only carried out by the real raid leader, never in test mode.
local function CanChangeMethod()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return false end
    return RA.InRaid() and RA.PlayerIsRaidLeader() and true or false
end

-- In a raid instance, and (when the raid filter has boxes ticked) in one of the picked raids.
local function InAllowedInstance()
    local inInstance, instanceType = IsInInstance()
    if not (inInstance and instanceType == "raid") then return false end
    local c = Cfg()
    local f = c and c.instances
    if not f or not (f.icc or f.rs or f.uld or f.naxx) then return true end
    local name = GetInstanceInfo()
    for key, instanceName in pairs(Loot.INSTANCES) do
        if f[key] and name == instanceName then return true end
    end
    return false
end

local function InRaidByName(name)
    for i = 1, (GetNumRaidMembers() or 0) do
        local n = GetRaidRosterInfo(i)
        if n and RA.StripRealm(n) == name then return true end
    end
    return false
end

-- Current loot method and, for master loot, the master looter's name.
function Loot.GetMethod()
    local method, partyIdx, raidIdx = GetLootMethod()
    local ml
    if method == "master" then
        if raidIdx and raidIdx > 0 then
            ml = UnitName("raid" .. raidIdx)
        elseif partyIdx == 0 then
            ml = UnitName("player")
        end
    end
    return method, ml and RA.StripRealm(ml) or nil
end

local METHOD_NAMES = {
    group = "Group Loot", master = "Master Looter", freeforall = "Free for All",
    roundrobin = "Round Robin", needbeforegreed = "Need Before Greed",
}

function Loot.StatusText()
    if not RA.InRaid() then return "Current loot method: not in a raid" end
    local method, ml = Loot.GetMethod()
    local text = METHOD_NAMES[method or ""] or tostring(method or "unknown")
    if ml then text = text .. " (" .. ml .. ")" end
    return "Current loot method: " .. text
end

local function NotifyStatus()
    if not Loot.onStatus then return end
    if RA.InCombat() then
        -- Only refreshes panel text and locks: once, after combat.
        RA.RunAfterCombat("lootstatus", function() Loot.onStatus() end, 30)
        return
    end
    Loot.onStatus()
end

-- Re-apply a configured loot threshold a second after a swap (2 = Uncommon ... 4 = Epic).
local function ApplyThreshold(tag, value)
    if not value or value < 2 or not CanChangeMethod() then return end
    Schedule(tag, 1, function()
        if CanChangeMethod() and GetLootThreshold() ~= value then
            local ok, err = pcall(SetLootThreshold, value)
            if ok then
                RA.Log("INFO", "loot changer: loot threshold %d", value)
            else
                RA.Log("ERROR", "loot changer: SetLootThreshold failed: %s", tostring(err))
            end
            NotifyStatus()
        end
    end)
end

function Loot.SwapToMaster(reason)
    local c = Cfg()
    if not c or not c.masterEnabled or not CanChangeMethod() then return end
    local name = c.masterLooter
    local fallbackWhy -- set when the raid leader (you) takes the role by default
    if not name or name == "" then
        fallbackWhy = "no master looter selected"
    elseif not InRaidByName(name) then
        fallbackWhy = name .. " is not in the raid"
    end
    if fallbackWhy then name = RA.StripRealm(UnitName("player")) end
    local usedFallback = fallbackWhy ~= nil
    local method, ml = Loot.GetMethod()
    if method == "master" and ml == name then
        ApplyThreshold("mthresh", c.masterThreshold)
        return
    end
    local ok, err = pcall(SetLootMethod, "master", name)
    if ok then
        RA.Log("INFO", "loot changer: master looter %s (%s%s)", name, tostring(reason), usedFallback and ", raid leader fallback" or "")
        RA.Notice("Loot changed to Master Looter: " .. name .. " (" .. tostring(reason) .. (usedFallback and (", " .. fallbackWhy .. ", raid leader used") or "") .. ").")
        ApplyThreshold("mthresh", c.masterThreshold)
    else
        RA.Log("ERROR", "loot changer: SetLootMethod(master) failed: %s", tostring(err))
    end
    NotifyStatus()
end

function Loot.SwapToGroup(reason)
    local c = Cfg()
    if not c or not c.groupEnabled or not CanChangeMethod() then return end
    local method = Loot.GetMethod()
    if method == "group" then
        ApplyThreshold("gthresh", c.groupThreshold)
        return
    end
    local ok, err = pcall(SetLootMethod, "group")
    if ok then
        RA.Log("INFO", "loot changer: group loot (%s)", tostring(reason))
        RA.Notice("Loot changed to Group Loot (" .. tostring(reason) .. ").")
        ApplyThreshold("gthresh", c.groupThreshold)
    else
        RA.Log("ERROR", "loot changer: SetLootMethod(group) failed: %s", tostring(err))
    end
    NotifyStatus()
end

-- Boss detection (boss1-boss4 + worldboss target fallback) -----------------

-- Boss detection only runs during combat when something uses it: this client
-- is the raid leader with a loot swap turned on, or auto loot is turned on
-- (whoever ends up master looter needs to know a boss was fought). Otherwise
-- the Loot Changer does no work at all in combat.
local function NeedsDetection()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return false end
    if not RA.InRaid() then return false end
    if Loot.TrackerWants and Loot.TrackerWants() then return true end
    local c = Cfg()
    if not c then return false end
    if c.autoLoot then return true end
    return (c.masterEnabled or c.groupEnabled) and CanChangeMethod() or false
end

local function TrackBossUnit(unit)
    if not UnitExists(unit) or UnitIsDead(unit) then return false end
    local guid, name = UnitGUID(unit), UnitName(unit)
    if guid and not state.alive[guid] then
        state.alive[guid] = name or "?"
        if name then
            bossNames[name] = true
            state.fought[name] = true
        end
        return true
    end
    return false
end

local function IsActiveWorldBoss(unit)
    return UnitExists(unit)
        and not UnitIsDead(unit)
        and UnitClassification(unit) == "worldboss"
        and UnitAffectingCombat(unit)
end

local function ScanForBosses()
    if GetTime() < quietUntil then return false end
    -- Outside the Loot Changer's instance filter we still scan when the Loot Tracker
    -- wants kills; OnBossEngaged then keeps the loot swaps off (state.allowed).
    if not InAllowedInstance() and not (Loot.TrackerWants and Loot.TrackerWants()) then return false end
    local found = false
    for i = 1, 4 do
        -- No attackable check: some boss units are friendly (e.g. Valithria Dreamwalker).
        if TrackBossUnit("boss" .. i) then
            found = true
        end
    end
    -- Fallback for encounters/servers that do not populate boss1-boss4 unit tokens.
    if IsActiveWorldBoss("target") and TrackBossUnit("target") then
        found = true
    end
    if IsActiveWorldBoss("targettarget") and TrackBossUnit("targettarget") then
        found = true
    end
    if IsActiveWorldBoss("focus") and TrackBossUnit("focus") then
        found = true
    end
    if IsActiveWorldBoss("mouseover") and TrackBossUnit("mouseover") then
        found = true
    end
    for i = 1, (GetNumRaidMembers() or 0) do
        local raidTarget = "raid" .. i .. "target"
        if IsActiveWorldBoss(raidTarget) and TrackBossUnit(raidTarget) then
            found = true
        end
    end
    return found
end

local function AnyoneInCombat()
    for i = 1, (GetNumRaidMembers() or 0) do
        if UnitAffectingCombat("raid" .. i) then return true end
    end
    return false
end

local function OnBossEngaged()
    state.boss = true
    state.waitEnd = false
    state.allowed = InAllowedInstance()
    lastBossTime = GetTime()
    Cancel("group") -- a new pull cancels a pending swap back to group loot
    events:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    local c = Cfg()
    RA.Log("INFO", "loot changer: boss combat started%s", state.allowed and "" or " (outside the Loot Changer raid filter)")
    if state.allowed and c and c.masterEnabled and CanChangeMethod() then
        Schedule("master", c.masterDelay or 0, function() Loot.SwapToMaster("boss combat started") end)
    end
end

-- Name of the current master looter if they are dead (or a ghost), else nil.
-- Only the master looter matters: they loot the boss and hand out the items,
-- so a dead raid leader who isn't the master looter doesn't hold the swap (a
-- raid leader who is the master looter is covered here). Not on Master Loot,
-- or the master looter offline / not in the raid: nothing to wait for.
local function DeadLooter()
    local _, ml = Loot.GetMethod()
    if not ml then return nil end
    for i = 1, (GetNumRaidMembers() or 0) do
        local n, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
        if n and RA.StripRealm(n) == ml then
            if online and UnitIsDeadOrGhost("raid" .. i) then return ml end
            return nil
        end
    end
    return nil
end

-- Runs when the swap-to-group delay is up. While the master looter is dead it
-- checks again every second; once they are alive again the full
-- delay starts over, so there is time to loot the corpse after running back.
-- Gives up waiting after GROUP_HOLD_MAX_SECONDS. A new pull cancels it ("group").
local function GroupSwapStep(heldSince)
    local c = Cfg()
    if not c then return end
    local delay = c.groupDelay or 0
    local who = DeadLooter()
    if who then
        if not heldSince then
            heldSince = GetTime()
            RA.Log("INFO", "loot changer: group loot swap waiting, master looter %s is dead", who)
            RA.Notice("Group Loot swap is waiting: master looter " .. who .. " is dead. Swapping " .. delay .. " sec. after they are alive again.")
        end
        if GetTime() - heldSince >= GROUP_HOLD_MAX_SECONDS then
            RA.Log("INFO", "loot changer: stopped waiting for master looter %s after %d sec.", who, GROUP_HOLD_MAX_SECONDS)
            Loot.SwapToGroup("boss combat ended, stopped waiting after " .. math.floor(GROUP_HOLD_MAX_SECONDS / 60) .. " min.")
            return
        end
        Schedule("group", 1, function() GroupSwapStep(heldSince) end)
    elseif heldSince then
        RA.Log("INFO", "loot changer: master looter alive again, group loot in %d sec.", delay)
        Schedule("group", delay, function() GroupSwapStep(nil) end)
    else
        Loot.SwapToGroup("boss combat ended")
    end
end

local function OnBossEnded(killed)
    local names = {}
    for name in pairs(state.fought) do names[#names + 1] = name end
    table.sort(names)
    local allowed = state.allowed
    local alive = {}
    for _, name in pairs(state.alive) do alive[#alive + 1] = name end
    RA.Log("INFO", "loot changer: boss units tracked: %s; not seen dying: %s", table.concat(names, ", "),
        #alive > 0 and table.concat(alive, ", ") or "none")
    state.boss = false
    state.waitEnd = false
    state.alive = {}
    state.fought = {}
    state.allowed = false
    lastBossTime = GetTime()
    events:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
    RA.Log("INFO", "loot changer: boss combat ended (%s)", killed and "kill" or "left combat")
    if killed and timers.master then
        -- Boss died before the start delay passed: switch now so the loot is master loot.
        Cancel("master")
        Loot.SwapToMaster("boss killed")
    else
        Cancel("master")
    end
    local c = Cfg()
    if allowed and c and c.groupEnabled and CanChangeMethod() then
        Schedule("group", c.groupDelay or 0, function() GroupSwapStep(nil) end)
    end
    if killed and Loot.onBossKill then
        local ok, err = pcall(Loot.onBossKill, names)
        if not ok then RA.Log("ERROR", "loot tracker kill hook failed: %s", tostring(err)) end
    end
end

-- A yell or spell says the encounter is won, although no boss died. It may
-- arrive during the fight or just after this client saw everyone leave combat.
local function OnEncounterWon(name)
    if GetTime() < quietUntil or not NeedsDetection() then return end
    if not InAllowedInstance() and not (Loot.TrackerWants and Loot.TrackerWants()) then return end
    quietUntil = GetTime() + WON_QUIET_SECONDS
    bossNames[name] = true
    if state.boss then
        state.alive, state.fought = {}, { [name] = true }
        OnBossEnded(true)
        return
    end
    lastBossTime = GetTime()
    RA.Log("INFO", "loot changer: %s won", name)
    if Loot.onBossKill then
        local ok, err = pcall(Loot.onBossKill, { name })
        if not ok then RA.Log("ERROR", "loot tracker kill hook failed: %s", tostring(err)) end
    end
end

local function ResetAll()
    quietUntil = 0
    for k in pairs(timers) do timers[k] = nil end
    state.inCombat, state.boss, state.waitEnd = false, false, false
    state.alive = {}
    state.fought = {}
    state.allowed = false
    lastBossTime = 0
    events:UnregisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
end

-- Auto loot ---------------------------------------------------------------

local function IsBossCorpse()
    for _, unit in ipairs({ "target", "mouseover", "focus" }) do
        if UnitExists(unit) and UnitIsDead(unit) then
            local n = UnitName(unit)
            if (n and bossNames[n]) or UnitClassification(unit) == "worldboss" then return true end
        end
    end
    return false
end
Loot.IsBossCorpse = IsBossCorpse

local function MyCandidateIndex()
    local me = RA.StripRealm(UnitName("player"))
    for i = 1, 40 do
        local n = GetMasterLootCandidate(i)
        if n and RA.StripRealm(n) == me then return i end
    end
    return nil
end

local QUEST_CLASS = GetAuctionItemClasses and select(12, GetAuctionItemClasses()) or nil
local function IsQuestItemType(itemType)
    return itemType ~= nil and (itemType == "Quest" or itemType == QUEST_CLASS)
end

-- Blacklist helpers (used by the Pug Tools panel) --------------------------

-- Accepts a shift-clicked item link or a plain item ID. Returns ok, message.
function Loot.AddBlacklist(text)
    local c = Cfg()
    if not c then return false, "Settings are not loaded yet." end
    if not Loot.CanEditAutoLoot() then return false, "Only the raid leader or the master looter can change the auto loot blacklist." end
    text = tostring(text or "")
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^%s*(%d+)%s*$"))
    if not id then return false, "Shift-click an item link into the box or type an item ID." end
    local itemName, _, itemQuality = GetItemInfo(id)
    local name = text:match("%[(.-)%]") or itemName or ("Item " .. id)
    c.autoLootBlacklist = c.autoLootBlacklist or {}
    c.autoLootBlacklist[id] = { name = name, quality = itemQuality or 1 }
    RA.Log("DEBUG", "loot changer blacklist add %d (%s)", id, name)
    return true
end

function Loot.RemoveBlacklist(id)
    if not Loot.CanEditAutoLoot() then return end
    local c = Cfg()
    if c and c.autoLootBlacklist then c.autoLootBlacklist[id] = nil end
    RA.Log("DEBUG", "loot changer blacklist remove %s", tostring(id))
end

local scanTip
-- Ask the server for an item we have not seen yet so its icon/quality load shortly after.
local function RequestItemInfo(id)
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "RaidAssignmentsLootScanTip", UIParent, "GameTooltipTemplate")
    end
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:SetHyperlink("item:" .. id)
end

Loot.blacklistPending = false -- true while some listed item is not cached yet (icon missing)

-- Sorted list of { id =, name =, quality =, texture = } for display.
function Loot.GetBlacklist()
    local c = Cfg()
    local bl = (c and c.autoLootBlacklist) or {}
    local list, pending = {}, false
    for id, v in pairs(bl) do
        local entry = type(v) == "table" and v or { name = tostring(v), quality = 1 } -- older builds stored just a name
        local name, _, quality, _, _, _, _, _, _, texture = GetItemInfo(id)
        if name then
            entry.name, entry.quality = name, quality
            bl[id] = entry
        else
            RequestItemInfo(id)
            pending = true
        end
        list[#list + 1] = {
            id = id,
            name = entry.name or ("Item " .. id),
            quality = entry.quality or 1,
            texture = texture or "Interface\\Icons\\INV_Misc_QuestionMark",
        }
    end
    Loot.blacklistPending = pending
    table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
    return list
end

-- When a loot window opens and you are the master looter, take everything: items
-- are given to yourself, coins are looted. Runs in the allowed raids for
-- RECENT_BOSS_SECONDS seconds after a boss fight (so boss chests work too), or
-- on a boss corpse. Hold Shift while opening the loot to skip it.
local function AutoLootBoss()
    local c = Cfg()
    if not c or not c.autoLoot then return end
    if RaidAssignmentsDB.testMode or not RA.InRaid() then return end
    if IsShiftKeyDown() then return end
    local method, partyIdx, raidIdx = GetLootMethod()
    if method ~= "master" then return end
    local isMe = (raidIdx and raidIdx > 0 and UnitIsUnit("raid" .. raidIdx, "player")) or partyIdx == 0
    if not isMe then return end
    if not InAllowedInstance() then return end
    local recent = lastBossTime > 0 and (GetTime() - lastBossTime) <= RECENT_BOSS_SECONDS
    if not recent and not IsBossCorpse() then return end
    local idx = MyCandidateIndex()
    autoLootUntil = GetTime() + 3
    local taken, skipped, questItems = 0, 0, 0
    local qualities = c.autoLootQuality or {}
    local blacklist = c.autoLootBlacklist or {}
    for slot = (GetNumLootItems() or 0), 1, -1 do
        local link = GetLootSlotLink(slot)
        if link then
            local _, _, _, slotQuality, locked = GetLootSlotInfo(slot)
            if not locked then
                local id = tonumber(link:match("item:(%d+)"))
                local _, _, infoQuality, _, _, itemType = GetItemInfo(link)
                local quality = slotQuality or infoQuality or 1
                if id and blacklist[id] then
                    skipped = skipped + 1 -- blacklist wins over everything, quest items included
                elseif IsQuestItemType(itemType) then
                    -- Quest items are never handed out by the master looter: they appear only
                    -- for players on the quest and each loots their own. Taken normally and
                    -- not subject to the quality filter.
                    LootSlot(slot)
                    questItems = questItems + 1
                elseif qualities["q" .. math.min(math.max(quality, 0), 4)] == false then
                    skipped = skipped + 1
                else
                    if idx then GiveMasterLoot(slot, idx) else LootSlot(slot) end
                    taken = taken + 1
                end
            end
        else
            LootSlot(slot) -- coins
        end
    end
    RA.Log("INFO", "loot changer: auto looted boss loot (%d items, %d quest items, %d skipped by filters)", taken, questItems, skipped)
end

-- Events ------------------------------------------------------------------

events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:RegisterEvent("PARTY_LOOT_METHOD_CHANGED")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("LOOT_BIND_CONFIRM")
events:RegisterEvent("CHAT_MSG_MONSTER_YELL")
events:SetScript("OnEvent", function(self, event, ...)
    if event == "PLAYER_REGEN_DISABLED" then
        state.waitEnd = false
        if not NeedsDetection() then return end
        state.inCombat = true
        scanAcc = 0
        self:Show()
        if ScanForBosses() and not state.boss then OnBossEngaged() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        state.inCombat = false
        if state.boss then state.waitEnd = true; endAcc = 0; self:Show() end
    elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
        local _, subevent, _, _, _, destGUID, _, _, spellId = ...
        if subevent == "UNIT_DIED" and state.alive[destGUID] then
            state.alive[destGUID] = nil
            if not next(state.alive) then OnBossEnded(true) end
        elseif subevent == "SPELL_CAST_START" and VICTORY_SPELLS[spellId] then
            OnEncounterWon(VICTORY_SPELLS[spellId])
        end
    elseif event == "CHAT_MSG_MONSTER_YELL" then
        local name = VICTORY_YELLS[(...)]
        if name then OnEncounterWon(name) end
    elseif event == "RAID_ROSTER_UPDATE" then
        if not RA.InRaid() then
            ResetAll()
            for k in pairs(bossNames) do bossNames[k] = nil end
        end
        NotifyStatus()
    elseif event == "PARTY_LOOT_METHOD_CHANGED" then
        NotifyStatus()
    elseif event == "LOOT_OPENED" then
        -- Before auto loot empties the window, so the tracker sees every item.
        if Loot.onLootOpened then
            local ok, err = pcall(Loot.onLootOpened)
            if not ok then RA.Log("ERROR", "loot tracker window hook failed: %s", tostring(err)) end
        end
        AutoLootBoss()
    elseif event == "LOOT_BIND_CONFIRM" then
        if GetTime() <= autoLootUntil then ConfirmLootSlot((...)) end
    end
end)

events:SetScript("OnUpdate", function(self, elapsed)
    local now = GetTime()
    for tag, t in pairs(timers) do
        if now >= t.at then
            timers[tag] = nil
            local ok, err = pcall(t.fn)
            if not ok then RA.Log("ERROR", "loot changer timer %s failed: %s", tostring(tag), tostring(err)) end
        end
    end
    if state.inCombat then
        scanAcc = scanAcc + elapsed
        if scanAcc >= 0.5 then
            scanAcc = 0
            -- Keep scanning during the fight so multi-boss encounters are fully tracked.
            if ScanForBosses() and not state.boss then OnBossEngaged() end
        end
    end
    if state.waitEnd then
        endAcc = endAcc + elapsed
        if endAcc >= 1 then
            endAcc = 0
            -- We left combat; the encounter is over once nobody in the raid is fighting.
            if not AnyoneInCombat() then OnBossEnded(false) end
        end
    end
    if not next(timers) and not state.inCombat and not state.waitEnd then
        self:Hide() -- nothing to do: no per-frame work until the next fight or timer
    end
end)
