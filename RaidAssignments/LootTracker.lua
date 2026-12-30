-- RaidAssignments - LootTracker.lua
-- Loot Tracker: records the loot that drops from boss kills in raid instances
-- (WotLK 3.3.5) and who received each item. Boss kills come from the boss
-- detection in LootChanger.lua, which runs for the tracker even when the Loot
-- Changer itself is off. A drop is seen three ways:
--   * the loot window opened on a boss corpse, or on a chest right after a kill
--   * group loot roll frames (START_LOOT_ROLL), so members who never open the corpse see them
--   * CHAT_MSG_LOOT lines saying who received an item
-- Every source only raises the recorded count of an item for a kill (it never
-- adds on top), so one drop seen in two places is still one drop.
-- Data lives in RaidAssignmentsDB.lootTracker. Other addon users in the raid
-- exchange records so everyone ends up with the same history (see the Sync
-- section; it never creates duplicates). Test mode records nothing.
-- The window (Pug Tools button or /ras loot) has a History dropdown of the last 10
-- raids, a timestamped list of that raid's kills, and the loot of the chosen kill.

local ADDON, RA = ...
local Tracker = {}
RA.LootTracker = Tracker

local RECENT_KILL_SECONDS = 1200 -- drops are attributed to a kill this long after it
local NEW_ITEM_SECONDS = 300     -- a chat line or chest roll can only add a new item this soon after it
local MAX_DROPS = 800            -- oldest records are removed beyond this


-- Chat text of a loot line, from the client's own global strings (any locale).
local SELF_PREFIX = (LOOT_ITEM_SELF or "You receive loot: %s."):match("^(.-)%%s") or "You receive loot: "
local OTHER_MIDDLE = (LOOT_ITEM or "%s receives loot: %s."):match("^%%s(.-)%%s") or " receives loot: "
local function Escape(s) return (s:gsub("%p", "%%%0")) end
-- Roll results ("Bob won: [item]") also say who got an item, in case no "receives loot" line follows.
local WON_SELF = (LOOT_ROLL_YOU_WON or "You won: %s"):match("^(.-)%%s") or "You won: "
local PASSED_PREFIX = (LOOT_ROLL_ALL_PASSED or "Everyone passed on: %s"):match("^(.-)%%s") or "Everyone passed on: "
local WON_OTHER = (LOOT_ROLL_WON or "%s won: %s"):match("^%%s(.-)%%s") or " won: "

-- Never tracked: Emblems of Heroism, Valor, Conquest, Triumph and Frost.
local EMBLEMS = { [40752] = true, [40753] = true, [45624] = true, [47241] = true, [49426] = true }

local scanTip
local function ScanTip()
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "RaidAssignmentsLootTrackerScanTip", UIParent, "GameTooltipTemplate")
    end
    return scanTip
end

-- Item link for an id; asks the server about items this client has never seen
-- (the link is available a moment later).
local function ResolveLink(id)
    local _, link = GetItemInfo(id)
    if not link then
        local tip = ScanTip()
        tip:SetOwner(UIParent, "ANCHOR_NONE")
        tip:SetHyperlink("item:" .. id)
    end
    return link
end

-- True for "Binds when equipped" items (read from the item tooltip).
local function IsBoE(link)
    if not ITEM_BIND_ON_EQUIP or not link then return false end
    ScanTip()
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    scanTip:SetHyperlink(link)
    for i = 2, scanTip:NumLines() do
        local fs = _G["RaidAssignmentsLootTrackerScanTipTextLeft" .. i]
        if fs and fs:GetText() == ITEM_BIND_ON_EQUIP then return true end
    end
    return false
end

local RECIPE_CLASS, GEM_CLASS
if GetAuctionItemClasses then
    RECIPE_CLASS, GEM_CLASS = select(9, GetAuctionItemClasses())
end

local function IsGemOrRecipe(link)
    local itemType = link and select(6, GetItemInfo(link))
    return itemType ~= nil and (itemType == (GEM_CLASS or "Gem") or itemType == (RECIPE_CLASS or "Recipe"))
end

-- Emblems are skipped everywhere; BoE items, gems and recipes are skipped unless
-- they came from a boss corpse (they are what trash drops).
local function Ignored(id, link, fromBoss)
    if EMBLEMS[id] then return true end
    return (not fromBoss) and (IsBoE(link) or IsGemOrRecipe(link))
end

local lastKill = nil  -- the most recent boss kill (see OnBossKill)
local killCount = 0
local RefreshWindow   -- defined with the window below

local function Db()
    local db = RaidAssignmentsDB and RaidAssignmentsDB.lootTracker
    if db then db.drops = db.drops or {} end
    return db
end

local function Enabled()
    local db = Db()
    if not db or not db.enabled then return false end
    if RaidAssignmentsDB.testMode then return false end
    return RA.InRaid() and true or false
end

-- Boss detection is needed while the tracker is on in any raid instance.
function Tracker.Wants()
    if not Enabled() then return false end
    local _, instanceType = IsInInstance()
    return instanceType == "raid"
end

-- Kill / record identity, shared with the sync code further down ----------------

-- Two sightings of one boss this close together are the same kill. Clients see a death
-- within a couple of seconds of each other (kill times are sent as ages, so clocks do not
-- matter), while the same boss can really be killed again a few minutes later.
local KILL_MATCH_SECONDS = 30
local ShareRecord              -- queues a record for sharing with the raid (set in the Sync section)

-- Multi-boss encounters list their bosses in whatever order this client saw them die.
local function NormBoss(boss)
    local parts = {}
    for part in tostring(boss):gmatch("[^+]+") do
        part = part:match("^%s*(.-)%s*$")
        if part ~= "" then parts[#parts + 1] = part end
    end
    table.sort(parts)
    return table.concat(parts, "+")
end

local function KillTime(rec) return rec.killAt or rec.time end

-- If this kill is already recorded (here, or received from another player), its
-- timestamp is reused, so every record of one kill carries the same killAt.
local function CanonKillAt(boss, instance, at)
    local db = Db()
    local nb
    for i = #db.drops, 1, -1 do
        local rec = db.drops[i]
        if rec.killAt and rec.instance == instance and math.abs(rec.killAt - at) <= KILL_MATCH_SECONDS then
            nb = nb or NormBoss(boss)
            if NormBoss(rec.boss) == nb then return rec.killAt end
        end
    end
    return at
end

-- The record of one item for one kill (killAt already canonical), or nil.
local function FindKillRecord(boss, instance, killAt, itemId)
    local db = Db()
    for i = #db.drops, 1, -1 do
        local rec = db.drops[i]
        if rec.killAt == killAt and rec.itemId == itemId and rec.instance == instance
            and NormBoss(rec.boss) == NormBoss(boss) then
            return rec
        end
    end
    return nil
end

local function InsertRecord(rec)
    local db = Db()
    table.insert(db.drops, rec)
    while #db.drops > MAX_DROPS do table.remove(db.drops, 1) end
end

-- Total received per player: { Bob = 2, Carl = 1 }.
local function WinnerTotals(rec)
    local totals = {}
    for _, w in ipairs(rec.winners) do totals[w.name] = (totals[w.name] or 0) + w.qty end
    return totals
end

-- Class token (WARRIOR...) of a raid member, nil if unknown.
local function ClassOf(name)
    if not name then return nil end
    if name == RA.StripRealm(UnitName("player")) then return (select(2, UnitClass("player"))) end
    for i = 1, (GetNumRaidMembers() or 0) do
        local n, _, _, _, _, fileName = GetRaidRosterInfo(i)
        if n and RA.StripRealm(n) == name then return fileName end
    end
    return nil
end

local function ColorName(name, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5),
        math.floor(c.b * 255 + 0.5), name)
end

local function KillIsRecent(kill)
    return kill ~= nil and (GetTime() - kill.at) <= RECENT_KILL_SECONDS
end

-- Called by LootChanger when a boss fight ends in a kill.
-- kill = { id, boss, instance, at, records = { [itemId] = record }, rolls = { [itemId] = n }, seenRoll = { [rollID] = true } }
function Tracker.OnBossKill(names)
    if not Enabled() then return end
    killCount = killCount + 1
    local boss = (names and #names > 0) and table.concat(names, " + ") or "Unknown boss"
    local instance = GetInstanceInfo() or "Unknown instance"
    lastKill = { id = killCount, boss = boss, instance = instance, at = GetTime(), killAt = time(),
        records = {}, rolls = {}, seenRoll = {} }
    RA.Log("INFO", "loot tracker: kill %s (%s)", boss, instance)
    RefreshWindow()
end

-- Creates or updates the record of an item from a kill. The count only grows.
local function Note(kill, itemId, link, count)
    local db = Db()
    if not db or not kill or count < 1 then return nil end
    local rec = kill.records[itemId]
    if not rec then
        -- Another player may have shared this kill already: join their record, never duplicate it.
        kill.killAt = CanonKillAt(kill.boss, kill.instance, kill.killAt)
        rec = FindKillRecord(kill.boss, kill.instance, kill.killAt, itemId)
        if not rec then
            rec = { time = time(), killAt = kill.killAt, instance = kill.instance, boss = kill.boss, itemId = itemId,
                link = link, count = 0, winners = {} }
            InsertRecord(rec)
        end
        kill.records[itemId] = rec
    end
    if link and not rec.link then rec.link = link end
    if count > rec.count then
        rec.count = count
        ShareRecord(rec)
    end
    RefreshWindow()
    return rec
end

-- The kill a loot source belongs to, or nil. A boss corpse counts, and so does
-- an object (chest) when no unit is targeted or under the mouse; trash corpses do not.
local function HasBoss(boss, name)
    for part in tostring(boss):gmatch("[^+]+") do
        if part:match("^%s*(.-)%s*$") == name then return true end
    end
    return false
end

local function NewKill(boss, instance, age, killAt)
    killCount = killCount + 1
    return { id = killCount, boss = boss, instance = instance, at = GetTime() - age, killAt = killAt,
        records = {}, rolls = {}, seenRoll = {} }
end

-- Name of the dead raid boss being looted, nil for anything else.
local function BossCorpseName()
    for _, unit in ipairs({ "target", "mouseover" }) do
        if UnitExists(unit) and UnitIsDead(unit) and UnitClassification(unit) == "worldboss" then
            return UnitName(unit)
        end
    end
    return nil
end

-- The kill of the boss whose corpse is being looted. The fight does not always end as
-- a detected kill, and the loot must not land on the boss killed before it.
local corpseKill
local function CorpseKill(name)
    if KillIsRecent(lastKill) and HasBoss(lastKill.boss, name) then return lastKill end
    local instance = GetInstanceInfo() or "Unknown instance"
    if KillIsRecent(corpseKill) and corpseKill.boss == name and corpseKill.instance == instance then
        return corpseKill
    end
    -- An earlier boss looted late: go back to its recorded kill.
    local db = Db()
    for i = #db.drops, 1, -1 do
        local rec = db.drops[i]
        local age = time() - KillTime(rec)
        if rec.instance == instance and age <= RECENT_KILL_SECONDS and HasBoss(rec.boss, name) then
            corpseKill = NewKill(rec.boss, instance, age, KillTime(rec))
            return corpseKill
        end
    end
    lastKill = NewKill(name, instance, 0, time())
    RA.Log("INFO", "loot tracker: kill %s (%s) taken from its corpse, the fight was not detected as a kill", name, instance)
    return lastKill
end

local function DeadCreature(unit)
    return UnitExists(unit) and UnitIsDead(unit) and not UnitIsPlayer(unit)
end

local function SourceKill()
    local name = BossCorpseName()
    if name then return CorpseKill(name), true end
    if not KillIsRecent(lastKill) then return nil end
    if RA.Loot.IsBossCorpse() then return lastKill, true end
    -- No corpse involved: a chest.
    if not DeadCreature("target") and not DeadCreature("mouseover") then return lastKill, false end
    return nil
end

-- LOOT_OPENED, before auto loot runs: every item still in the window is a drop.
function Tracker.OnLootOpened()
    if not Enabled() then return end
    local kill, fromBoss = SourceKill()
    if not kill then return end
    local counts, links = {}, {}
    for slot = 1, GetNumLootItems() or 0 do
        local link = GetLootSlotLink(slot) -- nil for coins
        local id = link and tonumber(link:match("item:(%d+)"))
        if id and not Ignored(id, link, fromBoss) then
            local quantity = select(3, GetLootSlotInfo(slot)) or 1
            counts[id] = (counts[id] or 0) + quantity
            links[id] = links[id] or link
        end
    end
    for id, n in pairs(counts) do Note(kill, id, links[id], n) end
end

-- START_LOOT_ROLL: a group loot item is up for rolls. Each roll is counted once.
function Tracker.OnStartRoll(rollID)
    if not Enabled() then return end
    local kill, fromBoss = SourceKill()
    if not kill or not rollID or kill.seenRoll[rollID] then return end
    kill.seenRoll[rollID] = true
    local link = GetLootRollItemLink(rollID)
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id or Ignored(id, link, fromBoss) then return end
    -- Long after the kill, a roll without a boss corpse is most likely trash.
    if not fromBoss and GetTime() - kill.at > NEW_ITEM_SECONDS and not kill.records[id]
        and not FindKillRecord(kill.boss, kill.instance, CanonKillAt(kill.boss, kill.instance, kill.killAt), id) then
        return
    end
    kill.rolls[id] = (kill.rolls[id] or 0) + 1
    Note(kill, id, link, kill.rolls[id])
end

-- The recorded drop of an item that is still waiting for recipients, searched
-- newest first, so an award still lands after the next boss has been pulled.
local function FindRecord(itemId)
    local db = Db()
    local first
    for i = #db.drops, 1, -1 do
        local rec = db.drops[i]
        -- No early exit: records received from other players are not in time order.
        if rec.itemId == itemId and time() - rec.time <= RECENT_KILL_SECONDS then
            first = first or rec
            local given = 0
            for _, w in ipairs(rec.winners) do given = given + w.qty end
            if given < rec.count then return rec end
        end
    end
    return first
end

-- One win can be reported by two chat lines ("X won: [item]" from the roll and
-- "X receives loot: [item]" when it is handed over), in either order. The second
-- line of such a pair is recognised here and not counted again. Two copies won by
-- one player are two pairs, so both are counted.
local seenLines = {} -- [kind .. name .. itemId] = { GetTime() of each unmatched line }
local PAIR_SECONDS = 20
local function Settle(kind, name, itemId)
    local other = (kind == "won") and "recv" or "won"
    local now = GetTime()
    local list = seenLines[other .. name .. itemId]
    while list and list[1] and now - list[1] > PAIR_SECONDS do table.remove(list, 1) end
    if list and list[1] then
        table.remove(list, 1)
        return true -- completes a pair that was already counted
    end
    local key = kind .. name .. itemId
    seenLines[key] = seenLines[key] or {}
    table.insert(seenLines[key], now)
    return false
end

-- Adds a recipient to the item's record.
local function Award(itemId, link, qty, receiver, kind)
    if Settle(kind, receiver, itemId) then return end
    -- A chat line cannot say where an item came from (trash, another boss), so it only
    -- names the recipient of a drop seen on a corpse, chest or roll frame.
    local rec = FindRecord(itemId)
    if not rec and lastKill and GetTime() - lastKill.at <= NEW_ITEM_SECONDS then
        -- This client never saw the loot window (another player is the master looter and
        -- nobody shared it). An epic handed out right after a boss kill is taken as a
        -- boss drop; BoE items, gems and recipes stay out.
        local quality = select(3, GetItemInfo(itemId))
        if quality and quality >= 4 and not Ignored(itemId, link, false) then
            rec = Note(lastKill, itemId, link, qty)
            if rec then
                RA.Log("INFO", "loot tracker: %s filed under %s from the loot line (loot window not seen)", rec.link or tostring(itemId), rec.boss)
            end
        end
    end
    if not rec then return end
    local given = qty
    for _, w in ipairs(rec.winners) do given = given + w.qty end
    rec.winners[#rec.winners + 1] = { name = receiver, qty = qty, class = ClassOf(receiver) }
    if given > rec.count then rec.count = given end
    ShareRecord(rec)
    RA.Log("INFO", "loot tracker: %s received %s x%d (%s)", receiver, rec.link or tostring(itemId), qty, rec.boss)
    RefreshWindow()
end

-- CHAT_MSG_LOOT: "<name> receives loot: [item]" or "You receive loot: [item]",
-- with an optional "x<n>" after the link. Only counts within a recent kill.
local lastNoKillLog = -100
function Tracker.OnLootChat(msg)
    if not Enabled() then return end
    msg = tostring(msg or "")
    -- Without a boss kill seen by this client, a line can still complete a drop that is
    -- already recorded (e.g. received from another player); Award decides.
    if not KillIsRecent(lastKill) and GetTime() - lastNoKillLog > 30 and msg:find("|Hitem:", 1, true) then
        lastNoKillLog = GetTime()
        RA.Log("INFO", "loot tracker: no boss kill seen by this client in the last %d min, loot line only used for known drops: %s",
            RECENT_KILL_SECONDS / 60, msg)
    end
    if msg:sub(1, #PASSED_PREFIX) == PASSED_PREFIX then
        -- "Everyone passed on: [item]": nobody got it.
        local link = msg:match("(|c%x+|Hitem:.-|h|r)")
        local id = link and tonumber(link:match("item:(%d+)"))
        local rec = id and FindRecord(id)
        if rec and #rec.winners == 0 then
            rec.passed = true
            ShareRecord(rec)
            RA.Log("INFO", "loot tracker: everyone passed on %s (%s)", rec.link or tostring(id), rec.boss)
            RefreshWindow()
        end
        return
    end
    local receiver, rest, kind
    if msg:sub(1, #SELF_PREFIX) == SELF_PREFIX then
        receiver = RA.StripRealm(UnitName("player"))
        rest, kind = msg:sub(#SELF_PREFIX + 1), "recv"
    elseif msg:sub(1, #WON_SELF) == WON_SELF then
        receiver = RA.StripRealm(UnitName("player"))
        rest, kind = msg:sub(#WON_SELF + 1), "won"
    else
        local name, tail = msg:match("^(.-)" .. Escape(OTHER_MIDDLE) .. "(.+)$")
        kind = "recv"
        if not name then
            name, tail = msg:match("^(.-)" .. Escape(WON_OTHER) .. "(.+)$")
            kind = "won"
        end
        if not name then return end
        receiver, rest = RA.StripRealm(name), tail
    end
    local link = rest:match("(|c%x+|Hitem:.-|h|r)")
    local id = link and tonumber(link:match("item:(%d+)"))
    if not id then return end
    local qty = tonumber(rest:match("|rx(%d+)")) or 1
    Award(id, link, qty, receiver, kind)
end

local events = CreateFrame("Frame")
events:RegisterEvent("START_LOOT_ROLL")
events:RegisterEvent("CHAT_MSG_LOOT")
events:SetScript("OnEvent", function(self, event, ...)
    local ok, err
    if event == "START_LOOT_ROLL" then
        ok, err = pcall(Tracker.OnStartRoll, (...))
    elseif event == "CHAT_MSG_LOOT" then
        ok, err = pcall(Tracker.OnLootChat, (...))
    end
    if ok == false then RA.Log("ERROR", "loot tracker %s failed: %s", tostring(event), tostring(err)) end
end)

-- Hooks into LootChanger.lua.
RA.Loot.onBossKill = Tracker.OnBossKill
RA.Loot.onLootOpened = Tracker.OnLootOpened
RA.Loot.TrackerWants = Tracker.Wants

-- Sync with other addon users --------------------------------------------------
--
-- Every addon user in the raid records the same drops from the same chat lines,
-- so what is exchanged is never "new rows" but the state of rows that already
-- exist. Nothing here can create a duplicate:
--   * A kill is identified by boss + instance + time. Kill times are sent as an
--     age ("N seconds ago"), so differing computer clocks do not matter, and kills
--     within KILL_MATCH_SECONDS of each other are the same kill.
--   * A record is one item of one kill; its count is the number of copies that
--     dropped. Merging takes the larger count, and for every player the larger
--     number of copies they received (a player who got two copies keeps two, a
--     win seen by two players is still one win). Merging never lowers anything,
--     so receiving the same message twice, or in a different order, changes nothing.
--   * A client only sends a record when it knows something the last message about
--     that record did not contain, and waits a random moment first; if somebody
--     else's message covers it in the meantime, it stays quiet.
--   * A joining or reloading client sends a digest of what it holds; others answer
--     only if their digest differs.
-- Records you cleared are not taken back from other players. Sync is skipped in
-- test mode and while Track drops is off.
--
-- Messages (addon prefix RALT, RAID channel, tab separated):
--   R killAge dropAge itemId count passed winners boss instance   one record
--   Q window count digest                                         "who has more than this?"

local SYNC_PREFIX = "RALT"
local REQUEST_WINDOW = 6 * 3600   -- history asked for after joining / zoning in
local SEND_INTERVAL = 0.3         -- one message per tick, about 3 a second
local MAX_COUNT = 40              -- sanity limit for copies of one item in a kill
local MAX_AGE = 7 * 86400

local pending = {}                -- [record] = GetTime() when it may be sent
local outQueue = {}               -- queries, sent first
local queryAt = nil               -- when to ask the raid for what we missed
local heardQuery = {}             -- [digest] = GetTime() somebody asked with that digest
local answered = {}               -- [digest] = GetTime() we answered a query with that digest
local rate = {}                   -- [sender] = { start, count }
local relink = {}                 -- records waiting for their item name from the server
local relinkAt, relinkTries = nil, 0

local syncFrame = CreateFrame("Frame")
syncFrame:Hide()

-- Sharing with other addon users: on unless switched off (db.share == false).
local function ShareOn()
    local db = Db()
    return db ~= nil and db.share ~= false
end

local function CanSend()
    return ShareOn() and Enabled() and (GetNumRaidMembers() or 0) > 0
end

local function SenderInRaid(name)
    for i = 1, (GetNumRaidMembers() or 0) do
        local n = GetRaidRosterInfo(i)
        if n and RA.StripRealm(n) == name then return true end
    end
    return false
end

-- Tombstones: kills the user cleared must not come back from other players.
local function IsCleared(boss, instance, killAt)
    local db = Db()
    if db.clearedBefore and killAt <= db.clearedBefore then return true end
    for _, t in ipairs(db.cleared or {}) do
        if t.instance == instance and math.abs(t.killAt - killAt) <= KILL_MATCH_SECONDS
            and NormBoss(t.boss) == NormBoss(boss) then
            return true
        end
    end
    return false
end

local function AddTombstone(boss, instance, killAt)
    local db = Db()
    db.cleared = db.cleared or {}
    table.insert(db.cleared, { boss = boss, instance = instance, killAt = killAt })
    while #db.cleared > 100 do table.remove(db.cleared, 1) end
end

-- Digest of the records of the last `window` seconds, equal on two clients when
-- they hold the same drops, counts and recipients.
local function Digest(window)
    local n, h = 0, 0
    local cutoff = time() - window
    for _, rec in ipairs(Db().drops) do
        if KillTime(rec) >= cutoff then
            local won = 0
            for _, w in ipairs(rec.winners) do won = won + w.qty end
            n = n + 1
            h = (h + rec.itemId * 7 + rec.count * 31 + won * 131 + ((won == 0 and rec.passed) and 17 or 0)) % 1000003
        end
    end
    return n, h
end

local function CleanText(s)
    s = tostring(s or ""):gsub("%c", " ")
    return s:sub(1, 60)
end

local function BuildLine(rec)
    local now = time()
    local names = {}
    local totals = WinnerTotals(rec)
    local classes = {}
    for _, w in ipairs(rec.winners) do classes[w.name] = classes[w.name] or w.class or ClassOf(w.name) end
    for name in pairs(totals) do names[#names + 1] = name end
    table.sort(names)
    local head = table.concat({
        "R", math.max(0, now - KillTime(rec)), math.max(0, now - rec.time), rec.itemId, rec.count,
        (#names == 0 and rec.passed) and "1" or "0",
    }, "\t")
    local tail = "\t" .. CleanText(rec.boss) .. "\t" .. CleanText(rec.instance)
    local winners = ""
    for _, name in ipairs(names) do
        local part = name .. ":" .. totals[name] .. (classes[name] and (":" .. classes[name]) or "")
        if #head + #winners + #part + #tail + 2 > 250 then break end
        winners = winners .. (winners == "" and "" or ",") .. part
    end
    return head .. "\t" .. winners .. tail
end

local stats = { sent = 0, received = 0, peers = {} } -- for /ras loot status

local function Transmit(line)
    stats.sent = stats.sent + 1
    RA.Log("INFO", "loot tracker sync: sent %s", (line:gsub("\t", " | ")))
    pcall(SendAddonMessage, SYNC_PREFIX, line, "RAID")
end

-- Queue a record for sending after a short random delay. Asking again while it
-- waits just moves the time, so a burst of changes is sent once.
ShareRecord = function(rec)
    if not CanSend() then return end
    pending[rec] = GetTime() + 3 + math.random() * 5
    syncFrame:Show()
end

local function QueueAllRecent(window, minDelay)
    local cutoff = time() - window
    for _, rec in ipairs(Db().drops) do
        if KillTime(rec) >= cutoff then
            local at = GetTime() + minDelay + math.random() * 3
            if not pending[rec] or pending[rec] > at then pending[rec] = at end
        end
    end
    syncFrame:Show()
end

local function SendQuery()
    if not CanSend() then return end
    local n, h = Digest(REQUEST_WINDOW)
    -- Somebody who holds exactly what we hold has asked already; their answer is ours too.
    if heardQuery[h] and GetTime() - heardQuery[h] < 20 then return end
    heardQuery[h] = GetTime()
    table.insert(outQueue, "Q\t" .. REQUEST_WINDOW .. "\t" .. n .. "\t" .. h)
    syncFrame:Show()
end

-- Ask the raid for what happened while we were away (login, reload, loading
-- screen, joining the raid).
local function ScheduleQuery()
    if not CanSend() then return end
    queryAt = GetTime() + 6 + math.random() * 4
    syncFrame:Show()
end

local function ParseWinners(text)
    local out, classes, n = {}, {}, 0
    for name, qty, class in tostring(text or ""):gmatch("([^:,]+):(%d+):?(%u*)") do
        qty = tonumber(qty)
        if qty and qty >= 1 and qty <= MAX_COUNT and n < 40 then
            out[name] = (out[name] or 0) + qty
            if class ~= "" then classes[name] = class end
            n = n + 1
        end
    end
    return out, classes
end

-- Merge one received record into the local data. Returns true if we hold
-- something the received record did not contain.
function Tracker.MergeRemote(f)
    local db = Db()
    local killAge, dropAge = tonumber(f[2]), tonumber(f[3])
    local itemId, count = tonumber(f[4]), tonumber(f[5])
    local passed = (f[6] == "1")
    local boss, instance = CleanText(f[8]), CleanText(f[9])
    if not (killAge and dropAge and itemId and count) then return false end
    if killAge < 0 or killAge > MAX_AGE or dropAge < 0 or dropAge > MAX_AGE then return false end
    if itemId < 1 or itemId > 1000000 or itemId ~= math.floor(itemId) then return false end
    if count < 1 or count > MAX_COUNT or count ~= math.floor(count) then return false end
    if boss == "" or instance == "" or EMBLEMS[itemId] then return false end
    local winners, winnerClasses = ParseWinners(f[7])

    local now = time()
    local killAt = CanonKillAt(boss, instance, now - killAge)
    if IsCleared(boss, instance, killAt) then
        RA.Log("INFO", "loot tracker sync: ignored %s (%s), you cleared that kill (/ras loot sync brings it back)", boss, instance)
        return false
    end

    local rec = FindKillRecord(boss, instance, killAt, itemId)
    if not rec then
        rec = { time = now - dropAge, killAt = killAt, instance = instance, boss = boss, itemId = itemId,
            count = 0, winners = {} }
        InsertRecord(rec)
    end
    -- The current kill keeps awarding into the same record.
    if lastKill and lastKill.instance == instance and lastKill.killAt
        and math.abs(lastKill.killAt - killAt) <= KILL_MATCH_SECONDS and NormBoss(lastKill.boss) == NormBoss(boss) then
        lastKill.killAt = killAt
        lastKill.records[itemId] = lastKill.records[itemId] or rec
    elseif killAge <= RECENT_KILL_SECONDS and (not lastKill or (lastKill.killAt or 0) < killAt) then
        -- A kill this client never detected itself (missed pull, dead, out of range): adopt it,
        -- so its loot windows and chat lines are attributed to it from now on.
        killCount = killCount + 1
        lastKill = { id = killCount, boss = boss, instance = instance, at = GetTime() - killAge, killAt = killAt,
            records = { [itemId] = rec }, rolls = {}, seenRoll = {} }
        RA.Log("INFO", "loot tracker: adopted kill %s (%s) from another player", boss, instance)
    end

    if count > rec.count then rec.count = count end
    local mine = WinnerTotals(rec)
    local given = 0
    for name, qty in pairs(winners) do
        if qty > (mine[name] or 0) then
            rec.winners[#rec.winners + 1] = { name = name, qty = qty - (mine[name] or 0),
                class = ClassOf(name) or winnerClasses[name] }
        end
    end
    for _, w in ipairs(rec.winners) do
        if not w.class then w.class = ClassOf(w.name) or winnerClasses[w.name] end
    end
    mine = WinnerTotals(rec)
    for _, qty in pairs(mine) do given = given + qty end
    if given > rec.count then rec.count = given end
    if passed and given == 0 then rec.passed = true end
    if not rec.link then
        rec.link = select(2, GetItemInfo(itemId))
        if not rec.link then
            ResolveLink(itemId)
            relink[#relink + 1] = rec
            relinkAt, relinkTries = GetTime() + 2, 0
            syncFrame:Show()
        end
    end

    -- Do we know more than the sender said?
    local extra = rec.count > count
    if (rec.passed and given == 0) and not passed then extra = true end
    for name, qty in pairs(mine) do
        if qty > (winners[name] or 0) then extra = true end
    end
    for _, w in ipairs(rec.winners) do
        if w.class and not winnerClasses[w.name] then extra = true end -- we know a class the sender did not say
    end
    return extra, rec
end

function Tracker.OnSyncMessage(message, sender)
    sender = RA.StripRealm(sender or "")
    if sender == "" or sender == RA.StripRealm(UnitName("player")) then return end
    if not Enabled() or not ShareOn() then
        RA.Log("INFO", "loot tracker sync: message from %s ignored (tracking or sharing is off)", sender)
        return
    end
    if not SenderInRaid(sender) then
        RA.Log("INFO", "loot tracker sync: message from %s ignored (not in this raid)", sender)
        return
    end
    stats.received = stats.received + 1
    stats.peers[sender] = GetTime()
    RA.Log("INFO", "loot tracker sync: received from %s: %s", sender, (tostring(message):gsub("\t", " | ")))

    -- At most 100 messages per sender and 10 seconds.
    local r = rate[sender]
    if not r or GetTime() - r.start > 10 then r = { start = GetTime(), count = 0 }; rate[sender] = r end
    r.count = r.count + 1
    if r.count > 100 then return end

    local f = {}
    for field in (tostring(message) .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = field end

    if f[1] == "R" then
        local extra, rec = Tracker.MergeRemote(f)
        if rec then
            if extra then
                ShareRecord(rec)      -- we hold more: tell the others, after a random wait
            else
                pending[rec] = nil    -- covered by what we just heard: stay quiet
            end
            RefreshWindow()
        end
    elseif f[1] == "Q" then
        local window = math.min(tonumber(f[2]) or REQUEST_WINDOW, REQUEST_WINDOW)
        local theirs = tonumber(f[4])
        if not theirs then return end
        heardQuery[theirs] = GetTime()
        local _, h = Digest(window)
        if h ~= theirs and not (answered[theirs] and GetTime() - answered[theirs] < 20) then
            answered[theirs] = GetTime()
            QueueAllRecent(window, 1)
        end
    end
end

syncFrame:SetScript("OnEvent", function(self, event, ...)
    local ok, err = pcall(function(...)
        if event == "CHAT_MSG_ADDON" then
            local prefix, message, channel, sender = ...
            if prefix == SYNC_PREFIX and channel == "RAID" then Tracker.OnSyncMessage(message, sender) end
        elseif event == "PLAYER_ENTERING_WORLD" then
            ScheduleQuery()
        elseif event == "RAID_ROSTER_UPDATE" then
            local inRaid = (GetNumRaidMembers() or 0) > 0
            if inRaid and not self.wasInRaid then ScheduleQuery() end
            self.wasInRaid = inRaid
            if not inRaid then pending, outQueue, queryAt = {}, {}, nil end
        end
    end, ...)
    if not ok then RA.Log("ERROR", "loot tracker sync %s failed: %s", tostring(event), tostring(err)) end
end)
syncFrame:RegisterEvent("CHAT_MSG_ADDON")
syncFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
syncFrame:RegisterEvent("RAID_ROSTER_UPDATE")

local sinceTick = 0
function Tracker.SyncTick()
    local now = GetTime()
    if not CanSend() then
        pending, outQueue, queryAt = {}, {}, nil
    elseif not RA.InCombat() then
        if queryAt and now >= queryAt then
            queryAt = nil
            SendQuery()
        end
        if outQueue[1] then
            Transmit(table.remove(outQueue, 1))
        else
            local best, bestAt
            for rec, at in pairs(pending) do
                if at <= now and (not bestAt or at < bestAt) then best, bestAt = rec, at end
            end
            if best then
                pending[best] = nil
                Transmit(BuildLine(best))
            end
        end
    end
    -- Item names asked from the server arrive a moment later.
    if relinkAt and now >= relinkAt then
        local waiting = {}
        for _, rec in ipairs(relink) do
            rec.link = rec.link or select(2, GetItemInfo(rec.itemId))
            if not rec.link then waiting[#waiting + 1] = rec end
        end
        relink, relinkTries = waiting, relinkTries + 1
        relinkAt = (#waiting > 0 and relinkTries < 5) and (now + 2) or nil
        if #waiting == 0 then relink = {} end
        RefreshWindow()
    end
    if not next(pending) and not outQueue[1] and not queryAt and not relinkAt then syncFrame:Hide() end
end

syncFrame:SetScript("OnUpdate", function(self, elapsed)
    sinceTick = sinceTick + elapsed
    if sinceTick < SEND_INTERVAL then return end
    sinceTick = 0
    local ok, err = pcall(Tracker.SyncTick)
    if not ok then RA.Log("ERROR", "loot tracker sync tick failed: %s", tostring(err)) end
end)

-- /ras loot status : why is (or isn't) the tracker working here?
function Tracker.PrintStatus()
    local db = Db()
    local drops = db and #db.drops or 0
    local peers, n = {}, 0
    for name, at in pairs(stats.peers) do
        n = n + 1
        peers[#peers + 1] = name .. " (" .. math.floor(GetTime() - at) .. "s ago)"
    end
    local kill = lastKill and (lastKill.boss .. ", " .. math.floor(GetTime() - lastKill.at) .. "s ago") or "none"
    RA.Notice(("Loot Tracker status: tracking %s, sharing %s, in raid %s, test mode %s."):format(
        (db and db.enabled) and "ON" or "OFF", ShareOn() and "ON" or "OFF",
        (GetNumRaidMembers() or 0) > 0 and "yes" or "no", (RaidAssignmentsDB and RaidAssignmentsDB.testMode) and "ON" or "off"))
    RA.Notice(("last boss kill seen: %s. records: %d. sync messages sent %d, received %d."):format(
        kill, drops, stats.sent, stats.received))
    RA.Notice("heard from: " .. (n > 0 and table.concat(peers, ", ") or "nobody yet (they need this build with Share on)"))
    local blocked = db and ((db.cleared and #db.cleared or 0) + (db.clearedBefore and 1 or 0)) or 0
    if blocked > 0 then
        RA.Notice("kills you cleared are not taken back from other players. Use /ras loot sync to restore them.")
    end
end

-- /ras loot sync : ask the raid for missing drops now.
function Tracker.RequestSync()
    if not CanSend() then
        RA.Notice("Loot Tracker sync needs a raid group, Track drops on and Share with raid on.")
        return
    end
    -- An explicit request also restores kills that were cleared here.
    local db = Db()
    db.cleared, db.clearedBefore = {}, nil
    heardQuery = {}
    queryAt = GetTime()
    syncFrame:Show()
    RA.Notice("Loot Tracker: asked the raid for missing drops (cleared kills are restored too).")
end

-- History ---------------------------------------------------------------------

local RAID_GAP_SECONDS = 6 * 3600 -- kills in one instance this close together are one raid
local MAX_RAIDS = 10              -- raids offered in the history dropdown
local ROW_H = 34

local function KillKey(kill) return kill.boss .. "|" .. kill.at end

-- The recorded drops grouped by kill, newest first: { boss, instance, at, drops = {} }.
-- Records saved before kills were timestamped are grouped by boss and instance.
local function BuildKills()
    local db = Db()
    local kills, byKey, legacy = {}, {}, {}
    for _, rec in ipairs(db and db.drops or {}) do
        local kill
        if rec.killAt then
            local key = rec.boss .. "|" .. rec.instance .. "|" .. rec.killAt
            kill = byKey[key]
            if not kill then
                kill = { boss = rec.boss, instance = rec.instance, at = rec.killAt, drops = {} }
                byKey[key] = kill
                kills[#kills + 1] = kill
            end
        else
            local key = rec.boss .. "|" .. rec.instance
            kill = legacy[key]
            if not kill or rec.time - kill.at > RECENT_KILL_SECONDS then
                kill = { boss = rec.boss, instance = rec.instance, at = rec.time, drops = {} }
                legacy[key] = kill
                kills[#kills + 1] = kill
            end
        end
        kill.drops[#kill.drops + 1] = rec
    end
    table.sort(kills, function(a, b) return a.at > b.at end)
    return kills
end

-- The last MAX_RAIDS raids, newest first: { instance, newest, oldest, kills = {} }.
local function BuildRaids()
    local raids = {}
    for _, kill in ipairs(BuildKills()) do
        local raid = raids[#raids]
        if raid and raid.instance == kill.instance and raid.oldest - kill.at <= RAID_GAP_SECONDS then
            raid.kills[#raid.kills + 1] = kill
            raid.oldest = kill.at
        else
            if #raids >= MAX_RAIDS then break end
            raids[#raids + 1] = { instance = kill.instance, newest = kill.at, oldest = kill.at, kills = { kill } }
        end
    end
    return raids
end

local function RaidLabel(raid)
    local n = #raid.kills
    return date("%a %d %b", raid.newest) .. " - " .. raid.instance .. " (" .. n .. (n == 1 and " kill)" or " kills)")
end

-- Removes the records of the given kills (entries of BuildKills).
local function RemoveKills(kills)
    local db = Db()
    local gone = {}
    for _, kill in ipairs(kills) do
        for _, rec in ipairs(kill.drops) do gone[rec] = true end
    end
    local kept = {}
    for _, rec in ipairs(db.drops) do
        if not gone[rec] then kept[#kept + 1] = rec end
    end
    db.drops = kept
    for _, kill in ipairs(kills) do
        AddTombstone(kill.boss, kill.instance, kill.at) -- other players must not send it back
        -- New awards must not go into records that were removed.
        if lastKill and lastKill.killAt == kill.at and lastKill.boss == kill.boss then lastKill.records = {} end
    end
    pending = {}
end

local selectedRaidAt, selectedKillKey, selectedKill, selectedRaid

-- Clears the loot records of the selected kill.
function Tracker.ClearSelected()
    if not Db() or not selectedKill then return end
    RemoveKills({ selectedKill })
    selectedKillKey = nil
    RefreshWindow()
end

-- Clears every kill of one raid. The raid is named by its instance and first
-- kill, which stay the same if another kill arrives while the popup is open.
function Tracker.ClearRaid(instance, oldest)
    if not Db() then return end
    for _, raid in ipairs(BuildRaids()) do
        if raid.instance == instance and raid.oldest == oldest then
            RemoveKills(raid.kills)
            selectedRaidAt, selectedKillKey = nil, nil
            RefreshWindow()
            return
        end
    end
end

-- Window --------------------------------------------------------------------

local frame, historyDD, enabledCB, shareCB, listBox, statusFS, titleFS, subFS, killChild
local rows = {}

local function DropLine(rec, showBoss, showTime)
    local who = {}
    for _, w in ipairs(rec.winners) do
        who[#who + 1] = ColorName(w.name, w.class or ClassOf(w.name)) .. (w.qty > 1 and (" x" .. w.qty) or "")
            .. (RA.DKP and RA.DKP.WinnerSuffix(w.name) or "")
    end
    local recipients = #who > 0 and table.concat(who, ", ")
        or (rec.passed and "|cffff3333everyone passed|r" or "|cff888888not awarded yet|r")
    local text = ""
    if showTime then text = "[" .. date("%d %b, %H:%M", rec.time) .. "] " end
    if showBoss then text = text .. "|cffffd100" .. rec.boss .. "|r - " end
    return text .. (rec.link or ResolveLink(rec.itemId) or ("item " .. rec.itemId)) .. " x" .. rec.count .. ": " .. recipients
end

local function GetRow(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, killChild)
    row:SetWidth(176)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetTexture(1, 0.82, 0, 0.25)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 6, -4)
    row.name:SetPoint("RIGHT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.time = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.time:SetPoint("TOPLEFT", 6, -19)
    row:SetScript("OnClick", function(self)
        selectedKillKey = self.key
        RefreshWindow()
    end)
    rows[i] = row
    return row
end

RefreshWindow = function()
    if not frame or not frame:IsShown() then return end
    local db = Db()
    if not db then return end
    local raids = BuildRaids()
    local raid
    for _, r in ipairs(raids) do
        if r.newest == selectedRaidAt then raid = r end
    end
    raid = raid or raids[1]
    selectedRaid = raid
    selectedRaidAt = raid and raid.newest
    UIDropDownMenu_SetText(historyDD, raid and RaidLabel(raid) or "No raids recorded")
    enabledCB:SetChecked(db.enabled)
    shareCB:SetChecked(db.share ~= false)

    local kills = raid and raid.kills or {}
    local sel
    for _, k in ipairs(kills) do
        if KillKey(k) == selectedKillKey then sel = k end
    end
    sel = sel or kills[1]
    selectedKill = sel
    selectedKillKey = sel and KillKey(sel)

    for i, k in ipairs(kills) do
        local row = GetRow(i)
        row.key = KillKey(k)
        row.name:SetText(k.boss)
        row.time:SetText(date("%d %b, %H:%M", k.at))
        if k == sel then row.sel:Show() else row.sel:Hide() end
        row:Show()
    end
    for i = #kills + 1, #rows do rows[i]:Hide() end
    killChild:SetHeight(math.max(1, #kills * ROW_H))

    if sel then
        titleFS:SetText(sel.boss)
        subFS:SetText(sel.instance .. " - " .. date("%a %d %b %Y, %H:%M", sel.at))
        local lines = {}
        for _, rec in ipairs(sel.drops) do lines[#lines + 1] = DropLine(rec, false, false) end
        listBox:SetText(table.concat(lines, "\n"))
        listBox:SetHeight(math.max(100, #lines * 14 + 20))
        statusFS:SetText("")
    else
        titleFS:SetText("")
        subFS:SetText("")
        listBox:SetText("")
        statusFS:SetText(db.enabled and "No drops recorded yet." or "Tracking is off. Tick Track drops to record new drops.")
    end
end

StaticPopupDialogs["RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR"] = {
    text = "Clear the loot records of the selected kill? This cannot be undone.",
    button1 = YES,
    button2 = NO,
    OnAccept = function() Tracker.ClearSelected() end,
    -- The tracker window sits on the FULLSCREEN_DIALOG strata, above normal popups.
    OnShow = function(self)
        self:SetFrameStrata("FULLSCREEN_DIALOG")
        self:SetFrameLevel(((frame and frame:GetFrameLevel()) or 0) + 50)
    end,
    OnHide = function(self) self:SetFrameStrata("DIALOG") end,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

StaticPopupDialogs["RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR_RAID"] = {
    text = "Clear the loot records of EVERY kill in this raid?\n\n%s\n\nThis cannot be undone.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, raid) Tracker.ClearRaid(raid.instance, raid.oldest) end,
    OnShow = StaticPopupDialogs["RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR"].OnShow,
    OnHide = StaticPopupDialogs["RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR"].OnHide,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
}

local function MakePane(parent)
    local pane = CreateFrame("Frame", nil, parent)
    pane:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    pane:SetBackdropColor(0, 0, 0, 0.6)
    pane:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
    return pane
end

function Tracker.ShowWindow()
    if not frame then
        frame = CreateFrame("Frame", "RaidAssignmentsLootTrackerFrame", UIParent)
        frame:SetWidth(640)
        frame:SetHeight(500)
        frame:SetPoint("CENTER", 40, -20)
        frame:EnableMouse(true)
        frame:SetMovable(true)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        frame:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            RA.SaveWindowPos(self, "lootTracker")
        end)
        frame:Hide()
        RA.RestoreWindowPos(frame, "lootTracker")
        RA.ApplySolidBlackWindow(frame, "FULLSCREEN_DIALOG")
        frame:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("Loot Tracker")
        local closeX = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        local histLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        histLabel:SetPoint("TOPLEFT", 16, -46)
        histLabel:SetText("History:")

        historyDD = CreateFrame("Frame", "RaidAssignmentsLootTrackerHistoryDD", frame, "UIDropDownMenuTemplate")
        historyDD:SetPoint("TOPLEFT", 62, -40)
        UIDropDownMenu_SetWidth(historyDD, 300)
        UIDropDownMenu_Initialize(historyDD, function(self, level)
            for _, raid in ipairs(BuildRaids()) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = RaidLabel(raid)
                info.value = raid.newest
                info.checked = (selectedRaidAt == raid.newest)
                info.func = function()
                    selectedRaidAt = raid.newest
                    selectedKillKey = nil
                    CloseDropDownMenus()
                    RefreshWindow()
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)

        enabledCB = CreateFrame("CheckButton", "RaidAssignmentsLootTrackerEnabledCB", frame, "UICheckButtonTemplate")
        enabledCB:SetPoint("TOPRIGHT", -120, -42)
        _G[enabledCB:GetName() .. "Text"]:SetText("Track drops")
        enabledCB:SetScript("OnClick", function(self)
            local db = Db()
            if db then db.enabled = self:GetChecked() and true or false end
            RefreshWindow()
        end)

        -- Left: kills of the chosen raid, with timestamps.
        local leftPane = MakePane(frame)
        leftPane:SetPoint("TOPLEFT", 14, -78)
        leftPane:SetPoint("BOTTOMLEFT", 14, 52)
        leftPane:SetWidth(214)
        local ksf = CreateFrame("ScrollFrame", "RaidAssignmentsLootTrackerKillScroll", leftPane, "UIPanelScrollFrameTemplate")
        ksf:SetPoint("TOPLEFT", 6, -6)
        ksf:SetPoint("BOTTOMRIGHT", -28, 6)
        killChild = CreateFrame("Frame", nil, ksf)
        killChild:SetWidth(176)
        killChild:SetHeight(1)
        ksf:SetScrollChild(killChild)

        -- Right: the loot of the chosen kill.
        local rightPane = MakePane(frame)
        rightPane:SetPoint("TOPLEFT", leftPane, "TOPRIGHT", 6, 0)
        rightPane:SetPoint("BOTTOMRIGHT", -14, 52)
        titleFS = rightPane:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        titleFS:SetPoint("TOPLEFT", 10, -10)
        subFS = rightPane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        subFS:SetPoint("TOPLEFT", 10, -32)
        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsLootTrackerScroll", rightPane, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 8, -50)
        sf:SetPoint("BOTTOMRIGHT", -28, 8)
        listBox = CreateFrame("EditBox", nil, sf)
        listBox:SetMultiLine(true)
        listBox:SetAutoFocus(false)
        listBox:SetFontObject(ChatFontNormal)
        listBox:SetWidth(340)
        listBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sf:SetScrollChild(listBox)
        statusFS = rightPane:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        statusFS:SetPoint("TOPLEFT", 10, -10)

        local clearBtn = RA.MakeButton(frame, "Clear selected", 110, 24, function()
            if selectedKill then StaticPopup_Show("RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR") end
        end)
        clearBtn:SetPoint("BOTTOMLEFT", 16, 14)

        local clearRaidBtn = RA.MakeButton(frame, "Clear raid", 90, 24, function()
            if selectedRaid then
                StaticPopup_Show("RAIDASSIGNMENTS_LOOT_TRACKER_CLEAR_RAID", RaidLabel(selectedRaid), nil, selectedRaid)
            end
        end)
        clearRaidBtn:SetPoint("LEFT", clearBtn, "RIGHT", 8, 0)

        shareCB = CreateFrame("CheckButton", "RaidAssignmentsLootTrackerShareCB", frame, "UICheckButtonTemplate")
        shareCB:SetPoint("LEFT", clearRaidBtn, "RIGHT", 16, 0)
        _G[shareCB:GetName() .. "Text"]:SetText("Share with raid")
        shareCB:SetScript("OnClick", function(self)
            local db = Db()
            if db then
                db.share = self:GetChecked() and true or false
                if db.share then Tracker.RequestSync() end
            end
            RefreshWindow()
        end)
        local closeBtn = RA.MakeButton(frame, "Close", 80, 24, function() frame:Hide() end)
        closeBtn:SetPoint("BOTTOMRIGHT", -16, 14)
    end
    RA.ApplySolidBlackWindow(frame, "FULLSCREEN_DIALOG")
    if not frame:IsShown() then
        -- Opens on the most recent raid and its latest kill.
        selectedRaidAt, selectedKillKey = nil, nil
    end
    frame:Show()
    RefreshWindow()
end

-- /ras loot : open the window.  /ras loot N : print the last N drops (default 15, max 50).
-- /ras loot on | off | clear : tracking switch, or clear every record.
function Tracker.Command(arg)
    arg = RA.Trim(arg or "")
    if arg == "" then
        Tracker.ShowWindow()
        return
    end
    local db = Db()
    if not db then return end
    if arg == "sync" then
        Tracker.RequestSync()
        return
    elseif arg == "status" then
        Tracker.PrintStatus()
        return
    elseif arg == "share on" or arg == "share off" then
        db.share = (arg == "share on")
        RA.Notice("Loot Tracker sharing " .. (db.share and "ON." or "OFF."))
        if db.share then Tracker.RequestSync() end
        RefreshWindow()
        return
    elseif arg == "on" or arg == "off" then
        db.enabled = (arg == "on")
        RA.Notice("Loot Tracker " .. (db.enabled and "ON." or "OFF."))
        RefreshWindow()
        return
    elseif arg == "clear" then
        db.drops = {}
        db.clearedBefore = time() -- kills up to now are not taken back from other players
        pending = {}
        RA.Notice("Loot Tracker records cleared.")
        RefreshWindow()
        return
    end
    local n = math.max(1, math.min(tonumber(arg) or 15, 50))
    RA.Notice("Loot Tracker: " .. #db.drops .. " drop(s) recorded" .. (db.enabled and "" or " (tracker is OFF)") .. ".")
    local shown = 0
    for i = #db.drops, 1, -1 do
        if shown >= n then break end
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RA loot:|r " .. DropLine(db.drops[i], true, true))
        shown = shown + 1
    end
    if shown == 0 then RA.Notice("no drops recorded yet.") end
end
