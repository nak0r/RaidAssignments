-- RaidAssignments - DKP.lua
-- DKP system core. Meant to replace QDKP v2 while staying compatible with it.
--
-- Data (own mode)
--   * Guild members: DKP lives in the guild note, in QDKP's own format
--     ("Net:120 Tot:300 Hrs:12"), so QDKP users and this addon read the same
--     numbers. Writing needs the guild right to edit that note (officers).
--     The officer note is used by default (/ras dkp notes officer|public).
--   * Alts: an alt's note holds just its main's name (QDKP's convention).
--     An alt's DKP are the main's DKP.
--   * Externals: players outside the guild, kept in RaidAssignmentsDB.dkp.externals
--     and shared between officers by DKPSync.lua.
--   * Standby: players outside the raid who still receive raid awards.
--   * Log: every change is logged with who/what/why and can be undone.
-- QDKP mode: when QDKP_V2 is loaded (and source is auto or qdkp) its API is used
--   for reading and writing, so the two never fight over the notes.
--
-- Settings: RaidAssignmentsDB.dkp (defaults in Core.lua).
-- Commands: DKP.Command at the bottom (/ras dkp ...).

local ADDON, RA = ...
local DKP = {}
RA.DKP = DKP

-- Replaced by DKPWindow.lua / DKPSync.lua.
DKP.RefreshWindow = function() end
DKP.OnLogAdded = function(entry) end
DKP.OnExternalChanged = function(name) end

local ROSTER_REFRESH_SECONDS = 30
local MAX_LOG = 500
local NOTE_MAX = 31

local function Db()
    local db = RaidAssignmentsDB and RaidAssignmentsDB.dkp
    if db then
        db.externals = db.externals or {}
        db.log = db.log or {}
        db.standby = db.standby or {}
    end
    return db
end
DKP.Db = Db

local function Num(v) return tonumber(v) or 0 end
local function Round(v) return math.floor(v + 0.5) end
local function Me() return RA.StripRealm(UnitName("player") or "") end
local function Cap(s) s = tostring(s or ""); return s:sub(1, 1):upper() .. s:sub(2):lower() end

-- Guild roster / notes ------------------------------------------------------------------

local guild = {}        -- [name] = { pub, off, rank (index, 0 = GM), online, class }
local alts = {}         -- [alt] = main, from the notes
local guildReady = false
local rosterAt = -1000

-- The main's name from an alt's note: the first word, as QDKP reads it ("Mainname healer"
-- works too). Callers still check that the word is a guild member; a word with digits or
-- punctuation ("Net:120") is never a name.
local function ParseAltNote(text)
    local word = text and text:match("^%s*(%S+)")
    if not word or word:find("[%d%p]") then return nil end
    return Cap(word)
end

-- Class token (WARRIOR...) from the localized class name the guild roster returns.
local function ClassToken(localized)
    if not localized then return nil end
    for _, tbl in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
        for token, name in pairs(tbl) do
            if name == localized then return token end
        end
    end
    return nil
end

local function ReadGuild()
    if not IsInGuild() then guild, alts, guildReady = {}, {}, false return end
    local map = {}
    for i = 1, (GetNumGuildMembers(true) or 0) do
        local name, rankName, rankIndex, _, class, _, pub, off, online = GetGuildRosterInfo(i)
        if name then
            map[RA.StripRealm(name)] = { pub = pub or "", off = off or "", rank = rankIndex, rankName = rankName,
                online = online and true or false, class = class, token = ClassToken(class) }
        end
    end
    guild, guildReady = map, true
    alts = {}
    local db = Db()
    for name, g in pairs(guild) do
        local text = (db and db.noteType == "public") and g.pub or g.off
        local main = ParseAltNote(text)
        if main and main ~= name and guild[main] then alts[name] = main end
    end
end

function DKP.RequestRoster(force)
    if not IsInGuild() then return end
    if not force and GetTime() - rosterAt < ROSTER_REFRESH_SECONDS then return end
    rosterAt = GetTime()
    if SetGuildRosterShowOffline then SetGuildRosterShowOffline(true) end -- note writes need every member listed
    GuildRoster()
end

function DKP.IsInGuild(name) return name ~= nil and guild[name] ~= nil end
function DKP.GuildRank(name) return guild[name] and guild[name].rank end
function DKP.GuildReady() return guildReady end

-- Guild member data: { rankName, class (token), online } or nil.
function DKP.GuildInfo(name)
    local g = guild[name]
    if not g then return nil end
    return { rankName = g.rankName, class = g.token, online = g.online }
end

-- Guild members that are not alts (alts show under their main).
function DKP.GuildMains()
    local list = {}
    for name in pairs(guild) do if not alts[name] then list[#list + 1] = name end end
    return list
end

-- Alts of a main, sorted.
function DKP.AltsOf(main)
    local list = {}
    for alt, m in pairs(alts) do if m == main then list[#list + 1] = alt end end
    table.sort(list)
    return list
end

local function NoteText(g, db)
    local own = (db and db.noteType == "public") and g.pub or g.off
    local other = (db and db.noteType == "public") and g.off or g.pub
    return own, other
end

-- Note format --------------------------------------------------------------------------------

local function NoteNumber(text, keys)
    for _, key in ipairs(keys) do
        local v = tonumber(text:match("%f[%a]" .. key .. "%s*[:=]%s*(%-?[%d%.]+)"))
        if v then return v end
    end
    return nil
end

-- net, total, spent from one note, or nil when it holds no DKP. Same
-- gap filling as QDKP's own parser.
local function ParseNote(text)
    if not text or text == "" then return nil end
    local net = NoteNumber(text, { "Net", "DKP", "N" })
    local total = NoteNumber(text, { "Total", "Tot", "T", "G" })
    local spent = NoteNumber(text, { "Spent", "Spt", "S" })
    if not (net or total or spent) then return nil end
    if not total and not spent then total = net end
    if not net and not spent then net = total end
    if not net and not total then total = spent end
    net = net or ((total or 0) - (spent or 0))
    spent = spent or ((total or 0) - net)
    total = total or (net + spent)
    return net, total, spent
end
DKP.ParseNote = ParseNote

-- An hours value another tool (QDKP) keeps in the note, passed through untouched when we rewrite it.
local function KeptHours(text)
    if not text then return nil end
    for _, key in ipairs({ "Hours", "Hrs", "H" }) do
        local v = text:match("%f[%a]" .. key .. "%s*[:=]%s*(%d[%d%.]*)")
        if v then return v end
    end
    return nil
end

-- "Net:120 Tot:300", shortened to fit the 31 character note limit.
local function MakeNote(net, total, keptHours)
    net, total = Round(net), Round(total)
    local text = ("Net:%d Tot:%d"):format(net, total)
    if keptHours then text = text .. " Hrs:" .. keptHours end
    if #text > NOTE_MAX then
        text = ("N:%d T:%d"):format(net, total)
        if keptHours then text = text .. " H:" .. keptHours end
    end
    if #text > NOTE_MAX then text = ("N:%d T:%d"):format(net, total) end
    return text:sub(1, NOTE_MAX)
end

-- QDKP --------------------------------------------------------------------------------------

function DKP.QDKPLoaded()
    return type(QDKP2_GetNet) == "function" and type(QDKP2_IsInGuild) == "function" and type(QDKP2note) == "table"
end

-- "qdkp" when QDKP does the work, "own" when this addon does.
function DKP.Mode()
    local db = Db()
    local want = db and db.source or "auto"
    if want == "own" then return "own" end
    if DKP.QDKPLoaded() then return "qdkp" end
    return "own"
end

local function FromQDKP(name)
    local okIn, inGuild = pcall(QDKP2_IsInGuild, name)
    if not okIn or not inGuild then return nil end
    local ok, net, total, spent = pcall(function()
        return QDKP2_GetNet(name), QDKP2_GetTotal(name), QDKP2_GetSpent(name)
    end)
    if not ok then return nil end
    local main
    if type(QDKP2_GetMain) == "function" then
        local okM, m = pcall(QDKP2_GetMain, name)
        if okM and m and m ~= name then main = m end
    end
    return { net = Num(net), total = Num(total), spent = Num(spent), source = "qdkp", main = main }
end

-- QDKP helpers. QDKP's functions return nothing, so success is checked by comparing net
-- DKP before and after. QDKP changes its own copy first and writes the notes only on an
-- upload, which it does by itself for some operations (its QDKP2_SENDTRIG_* options).

local function QDKPNet(name)
    local ok, v = pcall(QDKP2_GetNet, name)
    return ok and Num(v) or 0
end

local function QDKPMain(name)
    if type(QDKP2_GetMain) == "function" then
        local ok, m = pcall(QDKP2_GetMain, name)
        if ok and m then return m end
    end
    return name
end

-- Sum of the net DKP behind a list of names, each main counted once.
local function QDKPNetSum(names)
    local sum, seen = 0, {}
    for _, n in ipairs(names) do
        local main = QDKPMain(n)
        if not seen[main] then seen[main] = true; sum = sum + QDKPNet(main) end
    end
    return sum
end

local function QDKPUpload(alreadyDone)
    if alreadyDone or type(QDKP2_UploadAll) ~= "function" then return end
    local ok, err = pcall(QDKP2_UploadAll)
    if not ok then RA.Notice("DKP: QDKP could not upload to the guild notes: " .. tostring(err)) end
end

local function QDKPSessionOpen()
    return type(QDKP2_IsManagingSession) == "function" and QDKP2_IsManagingSession() and true or false
end

-- Raid awards and zerosums need a running QDKP session while in a raid.
local function QDKPCanRaidAward()
    if type(QDKP2_ManagementMode) == "function" and not QDKP2_ManagementMode() then
        return false, "QDKP only gives raid awards and zerosums during a QDKP session while in a raid. Start a session in QDKP first"
    end
    return true
end

-- The players QDKP counts as the raid (its raid list includes its standby).
local function QDKPRaidNames()
    local list = {}
    if type(QDKP2raid) == "table" then
        for _, n in ipairs(QDKP2raid) do list[#list + 1] = n end
    end
    if #list == 0 then
        for i = 1, (GetNumRaidMembers() or 0) do
            local n = GetRaidRosterInfo(i)
            if n then list[#list + 1] = RA.StripRealm(n) end
        end
    end
    return list
end

-- Reading ---------------------------------------------------------------------------------------

local function MainOf(name) return alts[name] or name end
function DKP.MainOf(name) return MainOf(name) end

local function FromOwn(name)
    local main = MainOf(name)
    local g = guild[main]
    local db = Db()
    if g then
        local own, other = NoteText(g, db)
        local net, total, spent = ParseNote(own)
        if not net then net, total, spent = ParseNote(other) end
        if not net then return nil end
        return { net = net, total = total, spent = spent, source = "notes",
            main = (main ~= name) and main or nil }
    end
    local e = db and db.externals[name]
    if e then
        return { net = Num(e.total) - Num(e.spent), total = Num(e.total), spent = Num(e.spent),
            source = "external" }
    end
    return nil
end

-- Standing of a player: { net, total, spent, source, main } or nil if unknown.
function DKP.Get(name)
    if not name then return nil end
    name = RA.StripRealm(name)
    if DKP.Mode() == "qdkp" then
        local r = FromQDKP(name)
        if r then return r end
    end
    return FromOwn(name)
end

-- Who changes one player's DKP: "qdkp" when QDKP knows the player, "own" otherwise.
-- With QDKP loaded, only this addon's own externals are handled here; a guild member
-- QDKP does not list (it hides some ranks and low levels) is refused instead of having
-- the note written behind QDKP's back. Returns route or nil, reason.
local function Route(name)
    if DKP.Mode() ~= "qdkp" then return "own" end
    if FromQDKP(name) then return "qdkp" end
    local db = Db()
    if db and db.externals[name] and not guild[MainOf(name)] then return "own" end
    return nil, name .. " is not in QDKP's roster (QDKP may hide their rank or level), so RaidAssignments will not write their note behind QDKP's back"
end

local SOURCE_LABELS = { qdkp = "QDKP", notes = "guild notes", external = "external" }
DKP.SOURCE_LABELS = SOURCE_LABELS

function DKP.ModeText()
    local db = Db()
    if DKP.Mode() == "qdkp" then
        return "QDKP (RaidAssignments defers to it; standby, alts and sessions come from QDKP"
            .. (QDKPSessionOpen() and ", session running)" or ", no session running - raid awards need one)")
    end
    local t = "own (" .. ((db and db.noteType == "public") and "public" or "officer") .. " notes)"
    if not guildReady then t = t .. " - guild roster not read yet" end
    return t
end

-- " (123 DKP)" for the Loot Tracker's winner lines, "" when nothing is known.
function DKP.WinnerSuffix(name)
    local db = Db()
    if not db or not db.enabled or not db.showInLoot then return "" end
    local r = DKP.Get(name)
    if not r then return "" end
    return " |cff999999(" .. Round(r.net) .. " DKP)|r"
end

-- Permissions -------------------------------------------------------------------------------------

-- Can this client change DKP right now? Returns ok, reason.
function DKP.CanWrite(name)
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return false, "not available in test mode" end
    if DKP.Mode() == "qdkp" then
        if type(QDKP2_OfficerMode) == "function" and not QDKP2_OfficerMode() then
            return false, "QDKP says you are not an officer"
        end
        return true
    end
    if name and not guild[MainOf(name)] and not (Db().externals[name]) then
        return false, name .. " is neither in the guild nor an external"
    end
    if name and not guild[MainOf(name)] then return true end -- externals need no guild right
    local db = Db()
    local can = (db.noteType == "public") and CanEditPublicNote and CanEditPublicNote() or (CanEditOfficerNote and CanEditOfficerNote())
    if not can then return false, "you cannot edit the guild " .. ((db.noteType == "public") and "public" or "officer") .. " notes" end
    return true
end

-- Log ----------------------------------------------------------------------------------------------

local function NewId() return ("%x%04x"):format(time(), math.random(0, 65535)) end

-- kind: charge, award, raid, zerosum, decay, adjust, restore (a backup restore), bid, roll (a sale decided by bidding / by a roll)
local function AddLog(kind, name, gain, spend, reason, group, roll)
    local db = Db()
    local e = { id = NewId(), t = time(), by = Me(), name = name, g = gain, s = spend, kind = kind,
        reason = reason and tostring(reason):sub(1, 80) or nil, group = group, roll = roll }
    table.insert(db.log, e)
    while #db.log > MAX_LOG do table.remove(db.log, 1) end
    DKP.OnLogAdded(e)
    return e
end

-- Writing (own mode) --------------------------------------------------------------------------------

-- Adds gain to total and spend to spent for a player; alts go to their main.
-- Returns ok, newNet.
local function Apply(name, gain, spend)
    local db = Db()
    local main = MainOf(name)
    local g = guild[main]
    if g then
        local ok, why = DKP.CanWrite(main)
        if not ok then return false, why end
        local own, other = NoteText(g, db)
        local net, total, spent = ParseNote(own)
        local source = own
        if not net then net, total, spent = ParseNote(other); source = other end
        if not net then net, total, spent, source = 0, 0, 0, nil end
        total = total + gain
        spent = spent + spend
        local text = MakeNote(total - spent, total, KeptHours(source))
        local idx
        for i = 1, (GetNumGuildMembers(true) or 0) do
            if GetGuildRosterInfo(i) == main then idx = i break end
        end
        if not idx then return false, "guild roster not loaded, try again in a moment" end
        if db.noteType == "public" then GuildRosterSetPublicNote(idx, text) else GuildRosterSetOfficerNote(idx, text) end
        if db.noteType == "public" then g.pub = text else g.off = text end
        return true, total - spent
    end
    local e = db.externals[main]
    if not e then return false, main .. " is not in the guild and not an external" end
    e.total = Num(e.total) + gain
    e.spent = Num(e.spent) + spend
    e.ver = Num(e.ver) + 1
    DKP.OnExternalChanged(main)
    return true, e.total - e.spent
end

local function Announce(text)
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return end
    local db = Db()
    if db and db.announce and RA.InRaid() then SendChatMessage("[RaidAssignments] " .. text, "RAID") end
end
DKP.Announce = Announce

-- One change with its log entry. Used by every operation below.
local function Change(kind, name, gain, spend, reason, group, roll)
    local ok, res = Apply(name, gain, spend)
    if not ok then return false, res end
    AddLog(kind, MainOf(name), gain, spend, reason, group, roll)
    return true, res
end

-- Operations ------------------------------------------------------------------------------------------

local function Check(name, amount)
    amount = Round(Num(amount))
    if not name or name == "" or amount <= 0 then
        RA.Notice("DKP: needs a player and a positive amount.")
        return nil
    end
    return amount
end

local function Writable(name)
    local ok, why = DKP.CanWrite(name)
    if not ok then RA.Notice("DKP: " .. why .. ".") return false end
    return true
end

-- Charges `amount` DKP to a player for `reason` (usually an item link).
function DKP.Charge(name, amount, reason, kind, roll)
    name = RA.StripRealm(name or "")
    amount = Check(name, amount)
    if not amount or not Writable(name) then return false end
    local route, whyNot = Route(name)
    if not route then RA.Notice("DKP: " .. whyNot .. ".") return false end
    if route == "qdkp" then
        local before = QDKPNet(name)
        local ok, err = pcall(QDKP2_PayLoot, name, amount, reason or "RaidAssignments")
        if not ok then RA.Notice("DKP: QDKP refused the charge: " .. tostring(err)) return false end
        if QDKPNet(name) == before then
            RA.Notice("DKP: QDKP did not apply the charge (see QDKP's messages, e.g. its minimum net DKP limit).")
            return false
        end
        QDKPUpload(QDKP2_SENDTRIG_CHARGE)
    else
        local ok, why = Change(kind or "charge", name, 0, amount, reason, nil, roll)
        if not ok then RA.Notice("DKP: " .. tostring(why)) return false end
    end
    RA.Notice(("DKP: charged %s %d DKP%s."):format(name, amount, reason and (" for " .. reason) or ""))
    DKP.RefreshWindow()
    return true
end

-- Gives `amount` DKP to one player.
function DKP.Award(name, amount, reason)
    name = RA.StripRealm(name or "")
    amount = Check(name, amount)
    if not amount or not Writable(name) then return false end
    local route, whyNot = Route(name)
    if not route then RA.Notice("DKP: " .. whyNot .. ".") return false end
    if route == "qdkp" then
        if type(QDKP2_PlayerGains) ~= "function" then RA.Notice("DKP: this QDKP has no QDKP2_PlayerGains.") return false end
        local before = QDKPNet(name)
        local ok, err = pcall(QDKP2_PlayerGains, name, amount, reason or "RaidAssignments")
        if not ok then RA.Notice("DKP: QDKP refused the award: " .. tostring(err)) return false end
        if QDKPNet(name) == before then
            RA.Notice("DKP: QDKP did not apply the award (see QDKP's messages, e.g. its maximum net DKP limit).")
            return false
        end
        QDKPUpload(QDKP2_SENDTRIG_MODIFY) -- QDKP leaves single awards unsent by default
    else
        local ok, why = Change("award", name, amount, 0, reason)
        if not ok then RA.Notice("DKP: " .. tostring(why)) return false end
    end
    RA.Notice(("DKP: awarded %s %d DKP%s."):format(name, amount, reason and (" for " .. reason) or ""))
    DKP.RefreshWindow()
    return true
end

-- Members who get a raid award: { { name } }. Alts of one player count once; standby
-- members are included, offline raid members are not.
local function Recipients()
    local db = Db()
    local list, seen = {}, {}
    local function Add(name)
        local main = MainOf(name)
        if seen[main] then return end
        if not (guild[main] or db.externals[main]) and DKP.Mode() ~= "qdkp" then return end
        seen[main] = true
        list[#list + 1] = { name = name }
    end
    for i = 1, (GetNumRaidMembers() or 0) do
        local n, _, _, _, _, _, _, online = GetRaidRosterInfo(i)
        if n and online then Add(RA.StripRealm(n)) end
    end
    for name in pairs(db.standby) do Add(name) end
    return list
end

-- Gives `amount` DKP to everyone eligible. group ties the entries together.
function DKP.RaidAward(amount, reason)
    amount = Round(Num(amount))
    if amount <= 0 then RA.Notice("DKP: raid award needs a positive amount.") return false end
    if not Writable() then return false end
    if DKP.Mode() == "qdkp" and type(QDKP2_RaidAward) == "function" then
        local can, whyNot = QDKPCanRaidAward()
        if not can then RA.Notice("DKP: " .. whyNot .. ".") return false end
        local names = QDKPRaidNames()
        local before = QDKPNetSum(names)
        local ok, err = pcall(QDKP2_RaidAward, amount, reason or "RaidAssignments")
        if not ok then RA.Notice("DKP: QDKP refused the raid award: " .. tostring(err)) return false end
        if QDKPNetSum(names) == before then
            RA.Notice("DKP: QDKP did not give the raid award to anyone (see QDKP's messages).")
            return false
        end
        QDKPUpload(QDKP2_SENDTRIG_RAIDAWARD)
        RA.Notice(("DKP: QDKP awarded %d DKP to the raid%s."):format(amount, reason and (", " .. reason) or ""))
        Announce(("%d DKP awarded to the raid%s."):format(amount, reason and (": " .. reason) or ""))
        DKP.RefreshWindow()
        return true
    end
    local group = "raid|" .. NewId()
    local n, failed = 0, 0
    for _, r in ipairs(Recipients()) do
        local ok = Change("raid", r.name, amount, 0, reason, group)
        if ok then n = n + 1 else failed = failed + 1 end
    end
    RA.Notice(("DKP: awarded %d DKP to %d players%s%s."):format(amount, n, failed > 0 and (" (" .. failed .. " failed)") or "",
        reason and (", " .. reason) or ""))
    if n > 0 then Announce(("%d DKP awarded to %d players%s."):format(amount, n, reason and (": " .. reason) or "")) end
    DKP.RefreshWindow()
    return n > 0
end

-- The giver pays `amount`, which is shared by everyone eligible in the raid.
function DKP.Zerosum(giver, amount, reason)
    giver = RA.StripRealm(giver or "")
    amount = Check(giver, amount)
    if not amount or not Writable() then return false end
    if DKP.Mode() == "qdkp" and type(QDKP2_RaidAward) == "function" then
        local can, whyNot = QDKPCanRaidAward()
        if not can then RA.Notice("DKP: " .. whyNot .. ".") return false end
        if not FromQDKP(giver) then RA.Notice("DKP: " .. giver .. " is not in QDKP's roster.") return false end
        if type(QDKP2log) == "table" and type(QDKP2_OngoingSession) == "function" then
            local sess = QDKP2log[QDKP2_OngoingSession()]
            if type(sess) == "table" and not sess[giver] then
                RA.Notice("DKP: " .. giver .. " is not part of the running QDKP session, so QDKP will not take a zerosum from them.")
                return false
            end
        end
        local before = QDKPNet(giver)
        local ok, err = pcall(QDKP2_RaidAward, amount, reason, giver)
        if not ok then RA.Notice("DKP: QDKP refused the zerosum: " .. tostring(err)) return false end
        if QDKPNet(giver) == before then
            RA.Notice("DKP: QDKP did not apply the zerosum (see QDKP's messages).")
            return false
        end
        QDKPUpload(QDKP2_SENDTRIG_ZS)
        RA.Notice(("DKP: QDKP charged %s %d DKP and shared it with the raid."):format(giver, amount))
        Announce(("%s paid %d DKP%s, shared among the raid."):format(giver, amount, reason and (" for " .. reason) or ""))
        DKP.RefreshWindow()
        return true
    end
    local group = "zs|" .. NewId()
    local giverMain = MainOf(giver)
    local others = {}
    for _, r in ipairs(Recipients()) do
        if MainOf(r.name) ~= giverMain then others[#others + 1] = r end
    end
    if #others == 0 then RA.Notice("DKP: nobody to share with.") return false end
    local ok, why = Change("zerosum", giver, 0, amount, reason, group)
    if not ok then RA.Notice("DKP: " .. tostring(why)) return false end
    local share = math.floor(amount / #others)
    if share > 0 then
        for _, r in ipairs(others) do Change("zerosum", r.name, share, 0, reason, group) end
    end
    RA.Notice(("DKP: %s pays %d, %d players get %d each."):format(giver, amount, #others, share))
    Announce(("%s paid %d DKP%s, shared %d each among %d players."):format(giver, amount,
        reason and (" for " .. reason) or "", share, #others))
    DKP.RefreshWindow()
    return true
end

-- Takes perc% of every positive net: scope "raid" or "guild".
function DKP.Decay(scope, perc)
    perc = tonumber(tostring(perc or ""):gsub("%%", ""), 10)
    if not perc or perc <= 0 or perc > 100 then RA.Notice("DKP: decay needs a percentage from 1 to 100.") return false end
    if not Writable() then return false end
    if DKP.Mode() == "qdkp" and type(QDKP2_Decay) == "function" then
        local names
        if scope == "guild" then
            if QDKPSessionOpen() then
                RA.Notice("DKP: QDKP refuses a guild decay while a QDKP session is running. Close the session first.")
                return false
            end
            names = type(QDKP2name) == "table" and QDKP2name or {}
        else
            names = QDKPRaidNames()
            if #names == 0 then RA.Notice("DKP: QDKP has nobody in the raid to decay.") return false end
        end
        if scope == "guild" and DKP.AutoBackup then DKP.AutoBackup("before guild decay") end
        local before = QDKPNetSum(names)
        local ok, err = pcall(QDKP2_Decay, scope, perc)
        if not ok then RA.Notice("DKP: QDKP refused the decay: " .. tostring(err)) return false end
        if QDKPNetSum(names) == before then
            RA.Notice("DKP: QDKP's decay changed nothing (nobody with positive net DKP?).")
            return false
        end
        QDKPUpload(false) -- QDKP never sends a decay by itself
        RA.Notice(("DKP: QDKP applied a %d%% %s decay and sent it to the guild notes."):format(perc, scope))
        Announce(("%d%% DKP decay applied (%s)."):format(perc, scope))
        DKP.RefreshWindow()
        return true
    end
    local names, seen = {}, {}
    if scope == "guild" then
        for name in pairs(guild) do if not alts[name] then names[#names + 1] = name end end
    else
        for _, r in ipairs(Recipients()) do names[#names + 1] = r.name end
    end
    if scope == "guild" and DKP.AutoBackup then DKP.AutoBackup("before guild decay") end
    local group, n = "decay|" .. NewId(), 0
    for _, name in ipairs(names) do
        local main = MainOf(name)
        if not seen[main] then
            seen[main] = true
            local r = FromOwn(main)
            if r and r.net > 0 then
                local change = Round(r.net * perc / 100)
                if change > 0 and Change("decay", main, 0, change, ("%s decay %d%%"):format(scope, perc), group) then n = n + 1 end
            end
        end
    end
    RA.Notice(("DKP: %d%% decay applied to %d players."):format(perc, n))
    Announce(("%d%% DKP decay applied to %d players."):format(perc, n))
    DKP.RefreshWindow()
    return n > 0
end

-- Undo of a logged change (own mode). Marks the entry and writes the reverse.
function DKP.Undo(id)
    for _, e in ipairs(Db().log) do
        if e.id == id then
            if e.undone then RA.Notice("DKP: that entry is already undone.") return false end
            if not Writable(e.name) then return false end
            local ok, why = Apply(e.name, -e.g, -e.s, 0)
            if not ok then RA.Notice("DKP: " .. tostring(why)) return false end
            e.undone = true
            DKP.OnLogAdded(e)
            RA.Notice(("DKP: undone: %s %s."):format(e.name, DKP.DescribeEntry(e, true)))
            DKP.RefreshWindow()
            return true
        end
    end
    RA.Notice("DKP: log entry not found.")
    return false
end

-- Undoes every entry of a group (a raid award, decay or zerosum) that is not undone yet.
function DKP.UndoGroup(group)
    if not group then RA.Notice("DKP: that entry has no group.") return false end
    local ids = {}
    for _, e in ipairs(Db().log) do
        if e.group == group and not e.undone then ids[#ids + 1] = e.id end
    end
    if #ids == 0 then RA.Notice("DKP: nothing left to undo in that group.") return false end
    local n = 0
    for _, id in ipairs(ids) do if DKP.Undo(id) then n = n + 1 end end
    RA.Notice(("DKP: undone %d of %d entries."):format(n, #ids))
    return n > 0
end

-- Sets a player's total / spent directly (logged as "adjust").
function DKP.SetValues(name, total, spent)
    name = RA.StripRealm(name or "")
    if not Writable(name) then return false end
    if DKP.Mode() == "qdkp" then RA.Notice("DKP: edit values in QDKP while it is loaded.") return false end
    local r = FromOwn(name)
    if not r then r = { total = 0, spent = 0 } end
    total, spent = Round(Num(total)), Round(Num(spent))
    local dg, ds = total - r.total, spent - r.spent
    if dg == 0 and ds == 0 then return true end
    local ok, why = Apply(name, dg, ds)
    if not ok then RA.Notice("DKP: " .. tostring(why)) return false end
    AddLog("adjust", MainOf(name), dg, ds, "manual edit")
    RA.Notice(("DKP: %s set to total %d, spent %d."):format(name, total, spent))
    DKP.RefreshWindow()
    return true
end

-- Adds gain to total and spend to spent (either may be negative) through whoever owns the
-- player's DKP: QDKP or this addon (logged as `kind`). Quiet: returns ok, reason and lets
-- the caller report. With noUpload, QDKP changes wait for DKP.QDKPUpload() (batches).
function DKP.Adjust(name, gain, spend, kind, reason, group, noUpload)
    name = RA.StripRealm(name or "")
    gain, spend = Round(Num(gain)), Round(Num(spend))
    if gain == 0 and spend == 0 then return true end
    local ok, why = DKP.CanWrite(name)
    if not ok then return false, why end
    local route, whyNot = Route(name)
    if not route then return false, whyNot end
    if route == "qdkp" then
        if type(QDKP2_AddTotals) ~= "function" then return false, "this QDKP has no QDKP2_AddTotals" end
        local okC, err = pcall(QDKP2_AddTotals, name, gain ~= 0 and gain or nil, spend ~= 0 and spend or nil, nil,
            reason, true, nil, nil, true)
        if not okC then return false, tostring(err) end
        if not noUpload then QDKPUpload(false) end
        return true
    end
    return Change(kind or "adjust", name, gain, spend, reason, group)
end

-- Sends QDKP's pending changes to the guild notes (after batched DKP.Adjust calls).
function DKP.QDKPUpload()
    if DKP.Mode() == "qdkp" then QDKPUpload(false) end
end

-- Every player with DKP the current source knows: { name = true }. Guild mains (from the
-- guild roster), this addon's externals and, with QDKP, QDKP's own externals.
function DKP.AllPlayers()
    local set = {}
    for _, name in ipairs(DKP.GuildMains()) do set[name] = true end
    local db = Db()
    for name in pairs(db and db.externals or {}) do set[name] = true end
    if DKP.Mode() == "qdkp" and type(QDKP2name) == "table" then
        for _, name in ipairs(QDKP2name) do
            if QDKPMain(name) == name then set[name] = true end
        end
    end
    return set
end

DKP.NewId = NewId

function DKP.DescribeEntry(e, short)
    local parts = {}
    if e.g and e.g ~= 0 then parts[#parts + 1] = ("%+d"):format(e.g) end
    if e.s and e.s ~= 0 then parts[#parts + 1] = ("-%d spent"):format(e.s) end
    local text = table.concat(parts, ", ")
    if e.reason and not short then text = text .. " (" .. e.reason .. ")" end
    return text
end

-- Alts, externals, standby -----------------------------------------------------------------------------

function DKP.MakeAlt(alt, main)
    alt, main = Cap(RA.StripRealm(alt or "")), Cap(RA.StripRealm(main or ""))
    if DKP.Mode() == "qdkp" then RA.Notice("DKP: manage alts in QDKP while it is loaded.") return false end
    if not Writable(main) then return false end
    if not guild[alt] or not guild[main] or alt == main then RA.Notice("DKP: both must be different guild members.") return false end
    if alts[main] then RA.Notice("DKP: " .. main .. " is itself an alt.") return false end
    local idx
    for i = 1, (GetNumGuildMembers(true) or 0) do if GetGuildRosterInfo(i) == alt then idx = i break end end
    if not idx then RA.Notice("DKP: guild roster not loaded, try again.") return false end
    if Db().noteType == "public" then GuildRosterSetPublicNote(idx, main) else GuildRosterSetOfficerNote(idx, main) end
    alts[alt] = main
    RA.Notice(("DKP: %s is now an alt of %s."):format(alt, main))
    DKP.RefreshWindow()
    return true
end

function DKP.ClearAlt(alt)
    alt = Cap(RA.StripRealm(alt or ""))
    if not alts[alt] then RA.Notice("DKP: " .. alt .. " is not an alt.") return false end
    if not Writable(alt) then return false end
    local idx
    for i = 1, (GetNumGuildMembers(true) or 0) do if GetGuildRosterInfo(i) == alt then idx = i break end end
    if not idx then return false end
    local text = MakeNote(0, 0)
    if Db().noteType == "public" then GuildRosterSetPublicNote(idx, text) else GuildRosterSetOfficerNote(idx, text) end
    alts[alt] = nil
    RA.Notice(("DKP: %s is no longer an alt (starts at 0 DKP)."):format(alt))
    DKP.RefreshWindow()
    return true
end

function DKP.AddExternal(name, class)
    name = Cap(RA.StripRealm(name or ""))
    local db = Db()
    if #name < 2 or #name > 12 or name:find("[%c%d%p%s]") then RA.Notice("DKP: invalid external name.") return false end
    if guild[name] then RA.Notice("DKP: " .. name .. " is in the guild already.") return false end
    if db.externals[name] then RA.Notice("DKP: " .. name .. " is an external already.") return false end
    db.externals[name] = { total = 0, spent = 0, class = class, ver = 1 }
    DKP.OnExternalChanged(name)
    RA.Notice("DKP: added external " .. name .. ".")
    DKP.RefreshWindow()
    return true
end

function DKP.RemoveExternal(name)
    name = Cap(RA.StripRealm(name or ""))
    local db = Db()
    if not db.externals[name] then RA.Notice("DKP: " .. name .. " is not an external.") return false end
    db.externals[name] = nil
    db.standby[name] = nil
    RA.Notice("DKP: removed external " .. name .. " (locally).")
    DKP.RefreshWindow()
    return true
end

function DKP.SetStandby(name, on)
    name = Cap(RA.StripRealm(name or ""))
    local db = Db()
    if on and not (guild[MainOf(name)] or db.externals[name] or DKP.Mode() == "qdkp") then
        RA.Notice("DKP: " .. name .. " is neither in the guild nor an external (add as external first).")
        return false
    end
    db.standby[name] = on and true or nil
    RA.Notice("DKP: " .. name .. (on and " is on standby." or " is no longer on standby."))
    if DKP.Mode() == "qdkp" then
        RA.Notice("DKP: note - while QDKP is loaded, raid awards use QDKP's own standby list, not this one.")
    end
    DKP.RefreshWindow()
    return true
end

function DKP.ClearStandby()
    Db().standby = {}
    RA.Notice("DKP: standby list cleared.")
    DKP.RefreshWindow()
end

-- Standings -------------------------------------------------------------------------------------------

-- The raid plus standby, richest first. Members with no data are last (net = nil).
function DKP.Standings()
    local list, seen = {}, {}
    local function Add(name, class, standby)
        if seen[name] then return end
        seen[name] = true
        local r = DKP.Get(name)
        list[#list + 1] = { name = name, class = class, net = r and r.net, total = r and r.total, spent = r and r.spent,
            source = r and r.source, main = r and r.main, standby = standby }
    end
    for _, member in ipairs(RA.GetRoster()) do Add(member.name, member.class, false) end
    for name in pairs(Db().standby) do
        local g = guild[name]
        Add(name, g and g.token, true)
    end
    table.sort(list, function(a, b)
        if (a.net ~= nil) ~= (b.net ~= nil) then return a.net ~= nil end
        if a.net ~= b.net then return (a.net or 0) > (b.net or 0) end
        return a.name < b.name
    end)
    return list
end

-- Posts the standings to raid chat (leader / assistants only).
function DKP.Post(limit)
    if not RA.InRaid() then RA.Notice("DKP: not in a raid.") return end
    if RA.IsReadOnlyMode() then RA.ReadOnlyNotice("only raid leader or assistant can post DKP.") return end
    local parts = {}
    for _, e in ipairs(DKP.Standings()) do
        if e.net ~= nil then parts[#parts + 1] = e.name .. " " .. Round(e.net) end
        if limit and #parts >= limit then break end
    end
    if #parts == 0 then RA.Notice("DKP: nobody in the raid has DKP data.") return end
    SendChatMessage("[RaidAssignments] DKP standings:", "RAID")
    for i = 1, #parts, 5 do
        SendChatMessage(table.concat(parts, ", ", i, math.min(i + 4, #parts)), "RAID")
    end
end

-- Chat query: "!dkp" answers with the sender's own DKP ---------------------------------------------------------

local lastWhisper = {}
local function OnChatQuery(msg, sender)
    local db = Db()
    if not db or not db.enabled or not db.answerQueries then return end
    if not msg or msg:lower():match("^%s*!dkp%s*$") == nil then return end
    sender = RA.StripRealm(sender or "")
    if sender == "" or sender == Me() then return end
    if GetTime() - (lastWhisper[sender] or -100) < 10 then return end
    if not RA.PlayerIsRaidLeader() then return end -- one answerer, so nobody is flooded
    lastWhisper[sender] = GetTime()
    local r = DKP.Get(sender)
    local text = r and ("Your DKP: %d net (%d earned, %d spent)."):format(Round(r.net), Round(r.total), Round(r.spent))
        or "No DKP data found for you."
    SendChatMessage(text, "WHISPER", nil, sender)
end

-- Events ----------------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHAT_MSG_RAID")
events:RegisterEvent("CHAT_MSG_RAID_LEADER")
events:SetScript("OnEvent", function(self, event, ...)
    local ok, err = pcall(function(...)
        if event == "GUILD_ROSTER_UPDATE" then
            ReadGuild()
            DKP.RefreshWindow()
        elseif event == "PLAYER_ENTERING_WORLD" then
            DKP.RequestRoster()
        else
            OnChatQuery(...)
        end
    end, ...)
    if not ok then RA.Log("ERROR", "dkp %s failed: %s", tostring(event), tostring(err)) end
end)
-- Commands ----------------------------------------------------------------------------------------------------------
-- /ras dkp                           open the DKP Manager (Roster / Log / Bidding are tabs of the roster window)
-- /ras dkp roster | log              open the roster window on that tab
-- /ras dkp <player>                  print one player's DKP
-- /ras dkp post [N]                  post the top N (default 15) to raid chat
-- /ras dkp charge|award <player> <n> [reason]
-- /ras dkp raid <n> [reason]         award everyone eligible (raid + standby)
-- /ras dkp zerosum <player> <n> [reason]
-- /ras dkp decay raid|guild <pct> [confirm]
-- /ras dkp undo [id]                 undo the last (or the given) change
-- /ras dkp alt <alt> <main> | unalt <alt>
-- /ras dkp ext add|remove <name>
-- /ras dkp standby add|remove <name> | standby clear
-- /ras dkp bid [item link] [seconds] | bid outbid | bid rolls | bid winner | bid cancel | bid min|seconds   (DKPBid.lua)
-- /ras dkp bid mode offer|rules | bid rules                                                     (DKPBidRules.lua)
-- /ras dkp export [standings|log]    the export window (DKPExport.lua)
-- /ras dkp backup [label] | backups | restore <n>                                             (DKPBackup.lua)
-- /ras dkp notes officer|public | source auto|qdkp|own
-- /ras dkp on|off | loot on|off | query on|off | whisper on|off | announce on|off | sync on|off | status

local function PrintStanding(name)
    local r = DKP.Get(name)
    if not r then RA.Notice("DKP: no data for " .. name .. ".") return end
    RA.Notice(("DKP: %s - %d net (%d earned, %d spent)%s [%s]"):format(name, Round(r.net), Round(r.total), Round(r.spent),
        r.main and (", alt of " .. r.main) or "", SOURCE_LABELS[r.source] or r.source))
end

local function OnOff(db, key, rest, label)
    if rest ~= "on" and rest ~= "off" then RA.Notice("DKP: /ras dkp " .. label .. " on|off") return end
    db[key] = (rest == "on")
    RA.Notice("DKP " .. label .. " " .. (db[key] and "ON." or "OFF."))
    DKP.RefreshWindow()
end

function DKP.Command(arg)
    arg = RA.Trim(arg or "")
    local db = Db()
    if not db then return end
    if arg == "" then if DKP.ShowWindow then DKP.ShowWindow() end return end
    local cmd, rest = arg:match("^(%S+)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "on" or cmd == "off" then
        db.enabled = (cmd == "on")
        RA.Notice("DKP module " .. (db.enabled and "ON." or "OFF."))
        DKP.RefreshWindow()
    elseif cmd == "loot" then OnOff(db, "showInLoot", rest, "in Loot Tracker lines")
    elseif cmd == "query" then OnOff(db, "answerQueries", rest, "!dkp answers (raid leader only)")
    elseif cmd == "announce" then OnOff(db, "announce", rest, "raid chat announcements")
    elseif cmd == "sync" then OnOff(db, "sync", rest, "officer sync")
    elseif cmd == "source" then
        if rest == "auto" or rest == "qdkp" or rest == "own" then
            db.source = rest
            RA.Notice("DKP source: " .. rest .. " (now using " .. DKP.Mode() .. ").")
            DKP.RefreshWindow()
        else
            RA.Notice("DKP: /ras dkp source auto|qdkp|own (now: " .. tostring(db.source) .. ").")
        end
    elseif cmd == "notes" then
        if rest == "officer" or rest == "public" then
            db.noteType = rest
            ReadGuild()
            RA.Notice("DKP: using the guild " .. rest .. " notes.")
            DKP.RefreshWindow()
        else
            RA.Notice("DKP: /ras dkp notes officer|public (now: " .. tostring(db.noteType) .. ").")
        end
    elseif cmd == "status" then
        RA.Notice(("DKP: module %s, %s."):format(
            db.enabled and "ON" or "OFF", DKP.ModeText()))
        local ok, why = DKP.CanWrite()
        RA.Notice(("DKP: you %s change DKP%s. Loot lines %s, !dkp %s, whisper queries %s, announce %s, sync %s."):format(
            ok and "can" or "cannot", ok and "" or (" (" .. why .. ")"), db.showInLoot and "ON" or "OFF", db.answerQueries and "ON" or "OFF",
            db.whisperQueries and "ON" or "OFF", db.announce and "ON" or "OFF", db.sync ~= false and "ON" or "OFF"))
    elseif cmd == "post" then DKP.Post(tonumber(rest) or 15)
    elseif cmd == "charge" or cmd == "award" or cmd == "zerosum" then
        local name, amount, reason = rest:match("^(%S+)%s+(%d+)%s*(.-)$")
        if not name then RA.Notice("DKP: /ras dkp " .. cmd .. " <player> <amount> [reason]") return end
        reason = reason ~= "" and reason or nil
        if cmd == "charge" then DKP.Charge(name, amount, reason)
        elseif cmd == "award" then DKP.Award(name, amount, reason)
        else DKP.Zerosum(name, amount, reason) end
    elseif cmd == "raid" then
        local amount, reason = rest:match("^(%d+)%s*(.-)$")
        if not amount then RA.Notice("DKP: /ras dkp raid <amount> [reason]") return end
        DKP.RaidAward(amount, reason ~= "" and reason or nil)
    elseif cmd == "decay" then
        local scope, pct, confirm = rest:match("^(%a+)%s+(%d+)%%?%s*(%a*)$")
        if scope ~= "raid" and scope ~= "guild" then RA.Notice("DKP: /ras dkp decay raid|guild <pct> [confirm]") return end
        if scope == "guild" and confirm ~= "confirm" then
            RA.Notice("DKP: guild decay changes every guild note. Repeat with 'confirm' at the end: /ras dkp decay guild " .. pct .. " confirm")
            return
        end
        DKP.Decay(scope, pct)
    elseif cmd == "undo" then
        local id = rest ~= "" and rest or nil
        if not id then
            for i = #db.log, 1, -1 do
                if not db.log[i].undone and db.log[i].by == Me() then id = db.log[i].id break end
            end
        end
        if id then DKP.Undo(id) else RA.Notice("DKP: nothing to undo.") end
    elseif cmd == "alt" then
        local alt, main = rest:match("^(%S+)%s+(%S+)$")
        if not alt then RA.Notice("DKP: /ras dkp alt <alt> <main>") return end
        DKP.MakeAlt(alt, main)
    elseif cmd == "unalt" then DKP.ClearAlt(rest)
    elseif cmd == "ext" then
        local sub, name = rest:match("^(%a+)%s+(%S+)$")
        if sub == "add" then DKP.AddExternal(name) elseif sub == "remove" then DKP.RemoveExternal(name)
        else RA.Notice("DKP: /ras dkp ext add|remove <name>") end
    elseif cmd == "standby" then
        local sub, name = rest:match("^(%a+)%s*(%S*)$")
        if sub == "clear" then DKP.ClearStandby()
        elseif (sub == "add" or sub == "remove") and name ~= "" then DKP.SetStandby(name, sub == "add")
        else RA.Notice("DKP: /ras dkp standby add|remove <name>  or  standby clear") end
    elseif cmd == "whisper" then OnOff(db, "whisperQueries", rest, "whisper queries (?dkp, ?log)")
    elseif cmd == "export" then
        if DKP.ShowExport then DKP.ShowExport(rest == "log" and "log" or "standings") end
    elseif cmd == "backup" or cmd == "backups" or cmd == "restore" then
        if DKP.BackupCommand then DKP.BackupCommand(cmd, rest) end
    elseif cmd == "roster" or cmd == "log" then
        if DKP.ShowRoster then DKP.ShowRoster(cmd == "log" and "log" or "roster") end
    elseif cmd == "bid" or cmd == "bids" then
        if DKP.BidCommand then DKP.BidCommand(rest) else RA.Notice("DKP: bidding did not load.") end
    else
        PrintStanding(RA.StripRealm(arg))
    end
end
