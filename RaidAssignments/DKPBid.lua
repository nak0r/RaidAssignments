-- RaidAssignments - DKPBid.lua
-- DKP bidding with roll offers. The raid leader or an assistant runs it step by step
-- (the Bidding tab of the roster window, or /ras dkp bid ...):
--   1. Start bid        raiders answer in raid chat or by whisper
--   2. Call outbids     "last chance", the timer restarts whenever something changes
--   3. Call rolls       only when a roll offer is standing
--   4. Set winner       then charge the winner
-- What raiders can say (case does not matter, a leading ! and the word bid are optional):
--   50  /  bid 50  /  bid all    a plain bid
--   25 roll  /  roll 25          a ROLL OFFER: "I pay 25, let a roll decide"
--   roll                         joins the standing roll offer at its price
-- Rules:
--   * A bid must be at least the minimum and at most the bidder's net DKP; alts bid with
--     their main's DKP; a player's latest message replaces their earlier one.
--   * A plain bid above a standing roll offer cancels the roll (that bidder does not
--     want to roll). A higher roll offer replaces the standing one; people who joined the
--     old one have to join again. A bid equal to the top bid does not count.
--   * Once rolls are called, every raid member whose net DKP covers the price may /roll,
--     with or without having said "roll" in chat. Only genuine 1-100 rolls count, the
--     first roll of a player counts. The highest roll wins and pays the roll price;
--     equal top rolls roll again among themselves.
--   * Without a roll offer the highest plain bid wins and pays it.

local ADDON, RA = ...
local DKP = RA.DKP

DKP.BidRefresh = function() end -- replaced by DKPWindow.lua

local bid -- the running or last bid, nil before the first one

local function Cfg()
    local db = DKP.Db()
    db.bid = db.bid or {}
    local b = db.bid
    if b.seconds == nil then b.seconds = 30 end
    if b.outbidSeconds == nil then b.outbidSeconds = 10 end
    if b.rollSeconds == nil then b.rollSeconds = 15 end
    if b.minBid == nil then b.minBid = 1 end
    return b
end
DKP.BidCfg = Cfg

local function Say(text)
    if RaidAssignmentsDB.testMode or not RA.InRaid() then RA.Notice("(bid) " .. text) return end
    SendChatMessage("[RaidAssignments] " .. text, "RAID")
end

local function Whisper(name, text)
    if RaidAssignmentsDB.testMode then return end
    SendChatMessage(text, "WHISPER", nil, name)
end

local function Feed(cls, text)
    if not bid then return end
    table.insert(bid.feed, { cls = cls, text = text })
    while #bid.feed > 14 do table.remove(bid.feed, 1) end
end

local function Refresh() DKP.BidRefresh() end

local function Strip(n) return RA.StripRealm(n or "") end

local function InRaidSet()
    local set = {}
    for _, m in ipairs(RA.GetRoster()) do set[m.name] = true end
    return set
end

local function NetOf(name)
    local r = DKP.Get(name)
    return r and r.net or nil
end

-- State access ----------------------------------------------------------------------------------

function DKP.BidState() return bid end

local function Top()
    local best
    for _, b in pairs(bid and bid.bids or {}) do
        if not best or b.amount > best.amount or (b.amount == best.amount and b.at < best.at) then best = b end
    end
    return best
end

function DKP.BidTop() return Top() end

local function Active() return bid ~= nil and bid.phase ~= "done" end

function DKP.BidActive() return Active() end

-- Parsing ------------------------------------------------------------------------------------------

-- Returns { amount = n | "all", roll = bool } or { bare = true } for a lone "roll", or nil.
local function Parse(msg)
    local s = tostring(msg or ""):lower()
    s = (s:gsub("^%s+", ""):gsub("%s+$", ""))
    s = (s:gsub("^!+", ""))
    s = (s:gsub("^bid%s+", ""))
    if s == "roll" then return { bare = true } end
    local a = s:match("^(%d+)%s+roll$") or s:match("^roll%s+(%d+)$")
    if a then return { amount = tonumber(a), roll = true } end
    if s == "all roll" or s == "roll all" then return { amount = "all", roll = true } end
    if s == "all" then return { amount = "all" } end
    a = s:match("^(%d+)$")
    if a then return { amount = tonumber(a) } end
    return nil
end
DKP.BidParse = Parse

-- Roll offers ------------------------------------------------------------------------------------------

-- A bid changed the standing roll offer: back to the outbid call when it was already running.
local function Restart(text)
    local cfg = Cfg()
    if bid.phase == "outbid" or bid.phase == "rolls" then
        bid.phase = "outbid"
        bid.rolls, bid.restrict, bid.rollsClosed, bid.outbidClosed = {}, nil, false, false
        bid.endsAt = GetTime() + cfg.outbidSeconds
        Say(text .. (" Outbid? %ds."):format(cfg.outbidSeconds))
    end
end

local function CancelRoll(by, amount)
    bid.offer = nil
    for _, b in pairs(bid.bids) do b.roll = false end
    bid.cancelText = ("%s outbid the roll with %d. Everyone is a plain bidder again."):format(by, amount)
    Feed("sys", ("Roll cancelled: %s bid %d."):format(by, amount))
    Restart(("Roll cancelled, %s bid %d on %s."):format(by, amount, bid.item))
end

local function JoinRoll(name, main)
    local old = bid.bids[main]
    bid.bids[main] = { name = name, amount = bid.offer.amount, roll = true, at = old and old.at or GetTime() }
end

local function OnBid(msg, sender, whisper)
    if not Active() then return end
    local p = Parse(msg)
    if not p then return end
    sender = Strip(sender)
    if sender == "" or not InRaidSet()[sender] then return end
    local cfg = Cfg()
    local main = DKP.MainOf(sender)
    local net = NetOf(sender)
    local function Bad(text, whisperText)
        Feed("bad", sender .. ": " .. msg .. " -> " .. text)
        Whisper(sender, whisperText or text)
        Refresh()
    end
    if not net then Bad("no DKP data", "No DKP data found for you, your bid was not counted.") return end

    if p.bare then
        if not bid.offer then Bad("no roll offer", "No roll offer is running.") return end
        if bid.phase == "rolls" then return end -- rolls are open to everyone: just /roll
        if net < bid.offer.amount then
            Bad("net too low", ("You have %d DKP, the roll is for %d."):format(math.floor(net), bid.offer.amount))
            return
        end
        JoinRoll(sender, main)
        Feed("ok", ("%s: roll -> joins the roll at %d"):format(sender, bid.offer.amount))
        Refresh()
        return
    end

    local amount = (p.amount == "all") and math.floor(net) or p.amount
    if amount < cfg.minBid then Bad("below minimum", ("Minimum bid is %d DKP."):format(cfg.minBid)) return end
    if amount > net and not cfg.allowOver then
        Bad(("net %d, rejected"):format(math.floor(net)),
            ("You have %d DKP, your bid of %d was not counted."):format(math.floor(net), amount))
        return
    end
    local top = Top()
    local topAmount = top and top.amount or 0
    local topMain = top and DKP.MainOf(top.name)
    local offer = bid.offer

    if p.roll then
        if offer and amount == offer.amount then
            if bid.phase == "rolls" then return end
            JoinRoll(sender, main)
            Feed("ok", ("%s: %s -> joins the roll at %d"):format(sender, msg, amount))
        elseif amount > topAmount then
            for _, b in pairs(bid.bids) do b.roll = false end
            bid.bids[main] = { name = sender, amount = amount, roll = true, at = GetTime() }
            bid.offer = { amount = amount, by = sender }
            bid.cancelText = nil
            Feed("ok", ("%s: %s -> ROLL OFFER %d"):format(sender, msg, amount))
            Restart(("%d roll on %s (%s)."):format(amount, bid.item, sender))
        else
            Bad(("below the top bid %d"):format(topAmount), ("A roll offer has to beat the top bid (%d)."):format(topAmount))
            return
        end
        Refresh()
        return
    end

    -- plain bid
    if top and amount == topAmount and topMain ~= main then
        if offer then
            Bad("equal to the roll offer", ("%d roll is on: say roll to join it, or bid higher."):format(offer.amount))
        else
            Bad("equal to the top bid", "That equals the top bid, bid higher.")
        end
        return
    end
    local ownOffer = offer and DKP.MainOf(offer.by) == main
    bid.bids[main] = { name = sender, amount = amount, roll = false, at = GetTime() }
    Feed("ok", ("%s: %s -> %d"):format(sender, msg, amount))
    if offer and (amount > offer.amount or (ownOffer and amount ~= offer.amount)) then
        CancelRoll(sender, amount)
    end
    Refresh()
end

-- Rolls ----------------------------------------------------------------------------------------------------

local ROLL_PATTERN
do
    local pat = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    pat = pat:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1")
    pat = pat:gsub("%%s", "(.+)")
    pat = pat:gsub("%%d", "(%%d+)")
    ROLL_PATTERN = "^" .. pat .. "$"
end

local function OnSystem(msg)
    if not bid or bid.phase ~= "rolls" or bid.rollsClosed then return end
    local who, roll, lo, hi = tostring(msg or ""):match(ROLL_PATTERN)
    roll, lo, hi = tonumber(roll), tonumber(lo), tonumber(hi)
    if not who or not roll or lo ~= 1 or hi ~= 100 then return end
    who = Strip(who)
    local function Bad(text) Feed("bad", ("%s rolls %d -> %s"):format(who, roll, text)); Refresh() end
    if not InRaidSet()[who] then return end
    local main = DKP.MainOf(who)
    if bid.restrict and not bid.restrict[main] then Bad("ignored (not in the re-roll)") return end
    if bid.rolls[main] then Bad("ignored (already rolled)") return end
    local net = NetOf(who)
    if not net then Bad("rejected (no DKP data)") return end
    if net < bid.offer.amount then Bad(("rejected (net %d < %d)"):format(math.floor(net), bid.offer.amount)) return end
    bid.rolls[main] = { name = who, roll = roll }
    Feed("ok", ("%s rolls %d%s"):format(who, roll, bid.bids[main] and bid.bids[main].roll and "" or " (did not confirm in chat)"))
    Refresh()
end

-- Leader actions ---------------------------------------------------------------------------------------------------

local function CanLead()
    if RA.IsReadOnlyMode() then RA.Notice("DKP: only the raid leader or an assistant can run a bid.") return false end
    return true
end

function DKP.BidStart(item, seconds)
    if not CanLead() then return false end
    if DKP.RulesActive and DKP.RulesActive() then RA.Notice("DKP: a keyword bid is running; finish or cancel it first.") return false end
    local cfg = Cfg()
    item = RA.Trim(item or "")
    if item == "" then RA.Notice("DKP: put an item link in the box first (shift-click an item).") return false end
    item = item:match("(|c%x+|Hitem:.-|h.-|h|r)") or item
    seconds = math.max(5, math.min(300, tonumber(seconds) or cfg.seconds))
    cfg.seconds = seconds
    bid = { item = item, phase = "bidding", endsAt = GetTime() + seconds, bids = {}, rolls = {}, feed = {} }
    Say(("Bidding open for %s - %ds. Say <amount>, <amount> roll (a roll offer) or bid all. Minimum %d."):format(
        item, seconds, cfg.minBid))
    Feed("sys", "Bidding started: " .. item)
    Refresh()
    return true
end

function DKP.BidCallOutbids()
    if not Active() or not CanLead() then return end
    local cfg = Cfg()
    bid.phase = "outbid"
    bid.outbidClosed, bid.rollsClosed = false, false
    bid.endsAt = GetTime() + cfg.outbidSeconds
    local top = Top()
    if bid.offer then
        Say(("%d roll on %s (%s). Outbid to cancel the roll - %ds."):format(bid.offer.amount, bid.item, bid.offer.by, cfg.outbidSeconds))
    elseif top then
        Say(("Top bid on %s: %s with %d. Outbid? %ds."):format(bid.item, top.name, top.amount, cfg.outbidSeconds))
    else
        Say(("No bids on %s yet. %ds."):format(bid.item, cfg.outbidSeconds))
    end
    Feed("sys", "Leader: outbids?")
    Refresh()
end

function DKP.BidCallRolls()
    if not Active() or not CanLead() then return end
    if not bid.offer then RA.Notice("DKP: there is no roll offer to roll for.") return end
    local cfg = Cfg()
    bid.phase = "rolls"
    bid.rolls, bid.restrict, bid.rollsClosed = {}, nil, false
    bid.endsAt = GetTime() + cfg.rollSeconds
    Say(("Roll now for %s at %d DKP (/roll). Anyone with %d+ DKP may roll - %ds."):format(
        bid.item, bid.offer.amount, bid.offer.amount, cfg.rollSeconds))
    Feed("sys", "Leader: rolls!")
    Refresh()
end

-- Equal top rolls roll again, only among themselves.
function DKP.BidReroll(only)
    if not bid or not bid.offer or not CanLead() then return end
    local cfg = Cfg()
    bid.phase = "rolls"
    bid.rolls, bid.rollsClosed = {}, false
    bid.restrict = only
    bid.endsAt = GetTime() + cfg.rollSeconds
    local names = {}
    for main in pairs(only or {}) do names[#names + 1] = main end
    table.sort(names)
    Say(("Roll again for %s%s - %ds."):format(bid.item, #names > 0 and (": " .. table.concat(names, ", ")) or "", cfg.rollSeconds))
    Feed("sys", "Roll again" .. (#names > 0 and (": " .. table.concat(names, ", ")) or ""))
    Refresh()
end

-- Highest roll (or highest plain bid) wins.
function DKP.BidSetWinner()
    if not Active() or not CanLead() then return end
    local cfg = Cfg()
    local winner, price, roll
    if bid.offer then
        local best, tied = -1, {}
        for main, r in pairs(bid.rolls) do
            if r.roll > best then best, tied = r.roll, { [main] = true }
            elseif r.roll == best then tied[main] = true end
        end
        if best < 0 then RA.Notice("DKP: nobody has rolled yet.") return end
        local count = 0
        for _ in pairs(tied) do count = count + 1 end
        if count > 1 then
            Say(("Tie at %d for %s."):format(best, bid.item))
            DKP.BidReroll(tied)
            return
        end
        for main in pairs(tied) do winner = bid.rolls[main].name end
        price, roll = bid.offer.amount, best
    else
        local top = Top()
        if not top then RA.Notice("DKP: there are no bids.") return end
        winner, price = top.name, top.amount
    end
    bid.winner, bid.price, bid.winRoll = winner, price, roll
    bid.phase = "done"
    Say(("%s: %s wins for %d DKP%s."):format(bid.item, winner, price, roll and (" (roll " .. roll .. ")") or ""))
    Feed("sys", ("Winner: %s for %d"):format(winner, price))
    Refresh()
end

function DKP.BidCharge()
    if not bid or not bid.winner or bid.charged then RA.Notice("DKP: no winner to charge.") return end
    if DKP.Charge(bid.winner, bid.price, bid.item, bid.offer and "roll" or "bid", bid.winRoll) then bid.charged = true end
    Refresh()
end

function DKP.BidCancel()
    if not Active() then return end
    Say("Bidding for " .. bid.item .. " cancelled.")
    bid.phase, bid.cancelled = "done", true
    Feed("sys", "Cancelled")
    Refresh()
end

-- Rows for the Bidding tab ---------------------------------------------------------------------------------------------

-- { name, class, net, amount, kind ("roll offer"|"in roll"|"plain"|""), saidRoll, roll, eligible } for every raid member.
function DKP.BidRows()
    local rows = {}
    if not bid then return rows end
    local price = bid.offer and bid.offer.amount
    for _, m in ipairs(RA.GetRoster()) do
        local main = DKP.MainOf(m.name)
        local b = bid.bids[main]
        if b and b.name ~= m.name then b = nil end
        local net = NetOf(m.name)
        local r = bid.rolls[main]
        local kind = ""
        if b then
            kind = b.roll and ((bid.offer and bid.offer.by == m.name) and "roll offer" or "in roll") or "plain"
        end
        rows[#rows + 1] = { name = m.name, class = m.class, net = net, amount = b and b.amount, kind = kind,
            saidRoll = b and b.roll or false, roll = r and r.roll,
            eligible = (net ~= nil and price ~= nil and net >= price) or false }
    end
    if bid.phase == "rolls" or (bid.phase == "done" and bid.offer) then
        table.sort(rows, function(a, c)
            if (a.roll ~= nil) ~= (c.roll ~= nil) then return a.roll ~= nil end
            if a.roll ~= c.roll then return (a.roll or 0) > (c.roll or 0) end
            if a.eligible ~= c.eligible then return a.eligible end
            return a.name < c.name
        end)
    else
        table.sort(rows, function(a, c)
            if (a.amount ~= nil) ~= (c.amount ~= nil) then return a.amount ~= nil end
            if a.amount ~= c.amount then return (a.amount or 0) > (c.amount or 0) end
            return a.name < c.name
        end)
    end
    return rows
end

-- Events and timers -----------------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_RAID")
events:RegisterEvent("CHAT_MSG_RAID_LEADER")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:SetScript("OnEvent", function(self, event, msg, sender)
    local ok, err
    if event == "CHAT_MSG_SYSTEM" then
        ok, err = pcall(OnSystem, msg)
    else
        ok, err = pcall(OnBid, msg, sender, event == "CHAT_MSG_WHISPER")
    end
    if not ok then RA.Log("ERROR", "dkp bid %s failed: %s", tostring(event), tostring(err)) end
end)
events:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + elapsed
    if self.t < 0.25 then return end
    self.t = 0
    if not Active() or not bid.endsAt then return end
    local ok, err = pcall(function()
        local left = bid.endsAt - GetTime()
        if left <= 0 then
            if bid.phase == "bidding" then
                DKP.BidCallOutbids() -- the timer ends the bidding: ask for outbids
                return
            elseif bid.phase == "outbid" and not bid.outbidClosed then
                bid.outbidClosed = true
                Feed("sys", "Outbid window closed.")
            elseif bid.phase == "rolls" and not bid.rollsClosed then
                bid.rollsClosed = true
                Feed("sys", "Roll window closed.")
            end
        elseif bid.phase == "bidding" and left <= 10 and not bid.warned then
            bid.warned = true
            Say("10 seconds left to bid on " .. bid.item .. ".")
        end
        Refresh()
    end)
    if not ok then RA.Log("ERROR", "dkp bid timer failed: %s", tostring(err)) end
end)

-- /ras dkp bid [item link] [seconds] | outbid | rolls | winner | reroll | charge | cancel
--              | min <n> | seconds <n> | mode offer|rules | rules (edit the keyword rules)
-- In rules mode: bid [item] [seconds] | lastcall (or outbid) | winner | charge | cancel.
function DKP.BidCommand(rest)
    rest = RA.Trim(rest or "")
    local cfg = Cfg()
    if rest == "" then if DKP.ShowRoster then DKP.ShowRoster("bid") end return end
    local mode = rest:match("^mode%s+(%a+)$")
    if mode then
        if mode ~= "offer" and mode ~= "rules" then RA.Notice("DKP: /ras dkp bid mode offer|rules") return end
        if DKP.BidActive() or (DKP.RulesActive and DKP.RulesActive()) then RA.Notice("DKP: finish the running bid first.") return end
        cfg.mode = mode
        RA.Notice("DKP bidding mode: " .. (mode == "rules" and "keyword rules" or "roll offer") .. ".")
        Refresh()
        return
    end
    if rest == "rules" then if DKP.ShowRulesEditor then DKP.ShowRulesEditor() end return end
    if cfg.mode == "rules" and DKP.RulesStart then
        if rest == "lastcall" or rest == "outbid" then DKP.RulesLastCall() return end
        if rest == "winner" then DKP.RulesSetWinner() return end
        if rest == "charge" then DKP.RulesCharge() return end
        if rest == "cancel" then DKP.RulesCancel() return end
        if rest == "rolls" or rest == "reroll" then RA.Notice("DKP: rolls are part of the keyword rules (ties roll off by themselves).") return end
    end
    if rest == "outbid" then DKP.BidCallOutbids() return end
    if rest == "rolls" then DKP.BidCallRolls() return end
    if rest == "winner" then DKP.BidSetWinner() return end
    if rest == "reroll" then DKP.BidReroll() return end
    if rest == "charge" then DKP.BidCharge() return end
    if rest == "cancel" then DKP.BidCancel() return end
    local min = rest:match("^min%s+(%d+)$")
    if min then cfg.minBid = tonumber(min); RA.Notice("DKP minimum bid: " .. min) return end
    local secs = rest:match("^seconds%s+(%d+)$")
    if secs then cfg.seconds = tonumber(secs); RA.Notice("DKP bidding time: " .. secs .. "s") return end
    local item = rest:match("(|c%x+|Hitem:.-|h.-|h|r)")
    local seconds = item and tonumber(rest:match("(%d+)%s*$")) or nil
    if cfg.mode == "rules" and DKP.RulesStart then DKP.RulesStart(item or rest, seconds) return end
    DKP.BidStart(item or rest, seconds)
end
