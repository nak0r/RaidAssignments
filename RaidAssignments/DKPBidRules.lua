-- RaidAssignments - DKPBidRules.lua
-- Keyword bidding (the "rules" bid mode, like QDKP's bid manager). The leader writes
-- rules; raiders bid by saying a rule's keyword in raid chat or by whisper.
--
-- Rule lines (one per line, # starts a comment):
--   keywords | value=<formula> | dkp=<formula> | min=<formula> | max=<formula> | eligible=<formula>
--   keywords: comma separated, case does not matter; $n stands for a number ("$n, bid $n").
--             The keyword /roll makes a plain /roll count as a bid.
--   value     what bids are ranked by (default $n, or 0 without $n). Highest value wins.
--   dkp       what the winner pays (default: the value). 0 = free.
--   min/max   limits for the value of this keyword. eligible: must be true to bid.
-- Formula variables:
--   $n  the number said         $net $total $spent  the bidder's DKP (alts use the main's)
--   $roll  the bidder's /roll (1-100) in this bid     $minbid $maxbid  the bid limits
--   $higherbid1 $higherbid2  the best / second best value of the other bids (nil if none)
--   $mintowin  (dkp only) the second best value + the step, at most the winner's value
--   $bids  number of bids
--   Operators + - * / % ^ ( ), comparisons < > <= >= == ~=, and / or / not,
--   functions min max floor ceil abs round. "($higherbid1 or $minbid)+5" works.
-- A bid that needs $roll before the player has rolled waits for their /roll (or the
-- addon rolls for them with autoRoll). Ties on the top value roll off among the tied.
-- Steps: Start -> (timer) Last call -> Set winner (countdown) -> [tie roll] -> Charge.

local ADDON, RA = ...
local DKP = RA.DKP

DKP.RulesRefresh = function() end -- replaced by DKPBidRulesUI.lua

local R -- the running or last keyword bid

DKP.RULE_PRESETS = {
    { key = "plain", label = "Plain bids", text = table.concat({
        "# Highest bid wins and pays its bid.",
        "$n, bid $n, need $n | value=$n",
        "all, max, all in | value=$net",
        "min, minimum | value=$minbid",
    }, "\n") },
    { key = "second", label = "Second price", text = table.concat({
        "# Highest bid wins but pays the second best bid + the step.",
        "$n, bid $n, need $n | value=$n | dkp=$mintowin",
        "all, max, all in | value=$net | dkp=$mintowin",
    }, "\n") },
    { key = "karma", label = "Ni Karma", text = table.concat({
        "# Roll plus net DKP; the winner pays half their net.",
        "karma, bonus | value=$roll+$net | dkp=$net/2 | eligible=$net>=50",
        "need, no bonus | value=$roll | dkp=5",
        "offspec | value=$roll-101 | dkp=0",
    }, "\n") },
    { key = "needgreed", label = "Need / greed", text = table.concat({
        "# Free rolls: need beats greed, the higher roll wins.",
        "need | value=$roll+100 | dkp=0",
        "greed | value=$roll | dkp=0",
    }, "\n") },
}

local function Cfg()
    local b = DKP.BidCfg()
    if b.rules == nil then b.rules = DKP.RULE_PRESETS[1].text end
    if b.maxBid == nil then b.maxBid = 0 end
    if b.allowMultiple == nil then b.allowMultiple = true end
    if b.allowLesser == nil then b.allowLesser = false end
    if b.autoRoll == nil then b.autoRoll = false end
    if b.fromWhisper == nil then b.fromWhisper = true end
    if b.fromRaid == nil then b.fromRaid = true end
    if b.ackBids == nil then b.ackBids = false end
    if b.countdown == nil then b.countdown = 3 end
    if b.mintowinStep == nil then b.mintowinStep = 1 end
    if b.mode == nil then b.mode = "offer" end
    return b
end
DKP.RulesCfg = Cfg

local function Round(v) return math.floor(v + 0.5) end

-- Formulas ------------------------------------------------------------------------------------------

local VARS = { n = true, net = true, total = true, spent = true, roll = true, minbid = true, maxbid = true,
    higherbid1 = true, higherbid2 = true, mintowin = true, bids = true }
local MAY_BE_NIL = { higherbid1 = true, higherbid2 = true }
local WORDS = { ["and"] = true, ["or"] = true, ["not"] = true, ["nil"] = true, ["true"] = true, ["false"] = true,
    min = true, max = true, floor = true, ceil = true, abs = true, round = true }
local ENV = { min = math.min, max = math.max, floor = math.floor, ceil = math.ceil, abs = math.abs,
    round = function(x) return math.floor(x + 0.5) end }

local compiled = {}

-- fn, err, uses. Only numbers, $variables, operators and the functions above get through,
-- so a formula cannot reach anything else.
local function Compile(expr)
    expr = RA.Trim(tostring(expr or ""))
    local c = compiled[expr]
    if c then return c.fn, c.err, c.uses end
    local function Fail(err) compiled[expr] = { err = err }; return nil, err end
    if expr == "" then return Fail("empty formula") end
    if not expr:match("^[%w%s%.%+%-%*/%%%^%(%)<>=~%$_,]*$") then
        return Fail("only numbers, $variables, + - * / % ^ ( ) , < > = ~ and the words and/or/not/min/max/floor/ceil/abs/round are allowed")
    end
    local uses = {}
    for v in expr:gmatch("%$([%a_][%w_]*)") do
        v = v:lower()
        if not VARS[v] then return Fail("unknown variable $" .. v) end
        uses[v] = true
    end
    local bare = expr:gsub("%$[%a_][%w_]*", " 0 ")
    for word in bare:gmatch("%f[%w_]([%a_][%w_]*)") do
        if not WORDS[word] then return Fail("unknown word '" .. word .. "'") end
    end
    if bare:find("%.%.") then return Fail("'..' is not allowed") end
    local code = "return " .. expr:gsub("%$([%a_][%w_]*)", function(v) return "V." .. v:lower() end)
    local fn, err = loadstring(code, "=bid formula")
    if not fn then return Fail("syntax error: " .. tostring(err):gsub("^.-:%d+: ", "")) end
    compiled[expr] = { fn = fn, uses = uses }
    return fn, nil, uses
end
DKP.RulesCompile = Compile

-- value (number or boolean) or nil, error, missingVariable.
local function Eval(expr, vars)
    local fn, err, uses = Compile(expr)
    if not fn then return nil, err end
    for v in pairs(uses) do
        if vars[v] == nil and not MAY_BE_NIL[v] then return nil, "needs $" .. v, v end
    end
    ENV.V = vars
    setfenv(fn, ENV)
    local ok, res = pcall(fn)
    ENV.V = nil
    if not ok then return nil, "formula error: " .. tostring(res):gsub("^.-:%d+: ", "") end
    if type(res) == "boolean" then return res end
    res = tonumber(res)
    if not res or res ~= res or res == math.huge or res == -math.huge then return nil, "the formula did not give a number" end
    return res
end
DKP.RulesEval = Eval

-- Rules ------------------------------------------------------------------------------------------------

local FIELDS = { value = true, dkp = true, min = true, max = true, eligible = true }

-- rules, errors (list of strings).
local function ParseRules(text)
    local rules, errors = {}, {}
    local ln = 0
    for line in (tostring(text or "") .. "\n"):gmatch("([^\n]*)\n") do
        ln = ln + 1
        line = RA.Trim(line)
        if line ~= "" and not line:match("^#") then
            local parts = {}
            for p in (line .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = RA.Trim(p) end
            local rule = { line = ln, source = line, keywords = {}, patterns = {} }
            for kw in (parts[1] .. ","):gmatch("([^,]*),") do
                kw = RA.Trim(kw):lower():gsub("%s+", " ")
                if kw ~= "" then
                    rule.keywords[#rule.keywords + 1] = kw
                    if kw == "/roll" then
                        rule.onRoll = true
                    else
                        local pat = kw:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
                        local hits
                        pat, hits = pat:gsub("%%%$n", "(%%d+)")
                        if hits > 1 then errors[#errors + 1] = ("line %d: '%s' has more than one $n"):format(ln, kw) end
                        if hits > 0 then rule.hasN = true end
                        rule.patterns[#rule.patterns + 1] = "^" .. pat .. "$"
                    end
                end
            end
            if #rule.keywords == 0 then
                errors[#errors + 1] = ("line %d: no keywords before the first |"):format(ln)
            else
                for i = 2, #parts do
                    local k, v = parts[i]:match("^(%a+)%s*=%s*(.+)$")
                    k = k and k:lower()
                    if not k or not FIELDS[k] then
                        errors[#errors + 1] = ("line %d: '%s' should be value=, dkp=, min=, max= or eligible="):format(ln, parts[i])
                    else
                        local _, err = Compile(v)
                        if err then errors[#errors + 1] = ("line %d, %s: %s"):format(ln, k, err) end
                        rule[k] = v
                    end
                end
                rule.value = rule.value or (rule.hasN and "$n" or "0")
                rule.dkp = rule.dkp or rule.value
                if rule.dkp:find("%$mintowin") == nil and rule.value:lower():find("%$mintowin") then
                    errors[#errors + 1] = ("line %d: $mintowin only works in dkp="):format(ln)
                end
                rules[#rules + 1] = rule
            end
        end
    end
    if #rules == 0 and #errors == 0 then errors[1] = "there are no rules" end
    return rules, errors
end
DKP.ParseBidRules = ParseRules

local function Normalize(msg)
    local s = RA.Trim(tostring(msg or ""):lower()):gsub("%s+", " ")
    s = s:gsub("^!+", "")
    return s
end

-- rule, n for a chat message, or nil.
local function Match(rules, msg)
    local s = Normalize(msg)
    for _, rule in ipairs(rules) do
        for _, pat in ipairs(rule.patterns) do
            local cap = s:match(pat)
            if cap then return rule, rule.hasN and tonumber(cap) or nil end
        end
    end
end

-- "<amount> / all / min" for the start announcement.
local function KeywordSummary(rules)
    local parts = {}
    for _, rule in ipairs(rules) do
        local kw = rule.keywords[1]
        if kw then parts[#parts + 1] = kw:gsub("%$n", "<amount>") end
        if rule.onRoll and kw ~= "/roll" then parts[#parts + 1] = "/roll" end
    end
    return table.concat(parts, " / ")
end
DKP.RulesKeywordSummary = KeywordSummary

-- State and helpers --------------------------------------------------------------------------------------------

local function Say(text)
    if RaidAssignmentsDB.testMode or not RA.InRaid() then RA.Notice("(bid) " .. text) return end
    SendChatMessage("[RaidAssignments] " .. text, "RAID")
end

local function Whisper(name, text)
    if RaidAssignmentsDB.testMode then return end
    SendChatMessage(text, "WHISPER", nil, name)
end

local function Feed(cls, text)
    if not R then return end
    table.insert(R.feed, { cls = cls, text = text })
    while #R.feed > 14 do table.remove(R.feed, 1) end
end

local function Refresh() DKP.RulesRefresh() end
local function Strip(n) return RA.StripRealm(n or "") end

local function InRaidSet()
    local set = {}
    for _, m in ipairs(RA.GetRoster()) do set[m.name] = true end
    return set
end

local function Active() return R ~= nil and R.phase ~= "done" end
function DKP.RulesActive() return Active() end
function DKP.RulesState() return R end

local function Fmt(v)
    if v == nil then return "-" end
    if type(v) == "number" and v ~= math.floor(v) then return ("%.1f"):format(v) end
    return tostring(v)
end
DKP.RulesFmt = Fmt

-- Best and second best value among the bids, skipping one main.
local function TopValues(skipMain)
    local a, b
    for main, bid in pairs(R and R.bids or {}) do
        if main ~= skipMain then
            if not a or bid.value > a then a, b = bid.value, a
            elseif not b or bid.value > b then b = bid.value end
        end
    end
    return a, b
end

local function CountBids()
    local n = 0
    for _ in pairs(R and R.bids or {}) do n = n + 1 end
    return n
end

local function VarsFor(name, main, n, roll)
    local cfg = Cfg()
    local r = DKP.Get(name)
    local h1, h2 = TopValues(main)
    return {
        n = n, net = r and r.net, total = r and r.total, spent = r and r.spent, roll = roll,
        minbid = cfg.minBid or 0, maxbid = (tonumber(cfg.maxBid) or 0) > 0 and cfg.maxBid or 999999,
        higherbid1 = h1, higherbid2 = h2, bids = CountBids(),
    }, r
end

-- Bids -------------------------------------------------------------------------------------------------------

local Accept

local function Reject(name, msg, text)
    Feed("bad", ("%s: %s -> %s"):format(name, msg, text))
    Whisper(name, "Bid not counted: " .. text)
    Refresh()
end

local function NeedRoll(name, main, rule, n, msg)
    local cfg = Cfg()
    if cfg.autoRoll then
        local roll = math.random(1, 100)
        R.rolls[main] = { name = name, roll = roll, auto = true }
        Feed("sys", ("%s: auto roll %d"):format(name, roll))
        Whisper(name, ("Your bid needs a roll, so one was made for you: %d."):format(roll))
        return Accept(name, main, rule, n, msg, roll)
    end
    R.pending[main] = { name = name, rule = rule, n = n, msg = msg }
    Feed("sys", ("%s: %s -> waiting for /roll"):format(name, msg))
    Whisper(name, "Your bid needs a roll: type /roll now and it will count.")
    Refresh()
end

Accept = function(name, main, rule, n, msg, roll)
    local cfg = Cfg()
    local vars, r = VarsFor(name, main, n, roll)
    if not r then return Reject(name, msg, "no DKP data found for you") end

    if rule.eligible then
        local ok, err, missing = Eval(rule.eligible, vars)
        if ok == nil then
            if missing == "roll" then return NeedRoll(name, main, rule, n, msg) end
            return Reject(name, msg, "eligibility check failed (" .. tostring(err) .. ")")
        end
        if not ok or ok == 0 then return Reject(name, msg, "you are not eligible for '" .. rule.keywords[1] .. "' (" .. rule.eligible .. ")") end
    end

    local value, err, missing = Eval(rule.value, vars)
    if value == nil then
        if missing == "roll" then return NeedRoll(name, main, rule, n, msg) end
        return Reject(name, msg, "value: " .. tostring(err))
    end
    if type(value) == "boolean" then value = value and 1 or 0 end
    value = Round(value)

    if rule.hasN and n then
        if n < (cfg.minBid or 0) then return Reject(name, msg, ("the minimum bid is %d DKP"):format(cfg.minBid)) end
        if (tonumber(cfg.maxBid) or 0) > 0 and n > cfg.maxBid then return Reject(name, msg, ("the maximum bid is %d DKP"):format(cfg.maxBid)) end
    end
    if rule.min then
        local m, merr = Eval(rule.min, vars)
        if type(m) == "number" and value < m then return Reject(name, msg, ("this bid has to be at least %s"):format(Fmt(m))) end
        if m == nil then return Reject(name, msg, "min: " .. tostring(merr)) end
    end
    if rule.max then
        local m, merr = Eval(rule.max, vars)
        if type(m) == "number" and value > m then return Reject(name, msg, ("this bid can be at most %s"):format(Fmt(m))) end
        if m == nil then return Reject(name, msg, "max: " .. tostring(merr)) end
    end

    vars.mintowin = value -- the most $mintowin can be
    local price, perr, pmissing = Eval(rule.dkp, vars)
    if price == nil then
        if pmissing == "roll" then return NeedRoll(name, main, rule, n, msg) end
        return Reject(name, msg, "price: " .. tostring(perr))
    end
    if type(price) == "boolean" then price = price and 1 or 0 end
    price = math.max(0, Round(price))
    if price > r.net and not cfg.allowOver then
        return Reject(name, msg, ("you have %d DKP, this bid could cost %d"):format(Round(r.net), price))
    end

    local old = R.bids[main]
    if old and not cfg.allowMultiple then return Reject(name, msg, "only one bid per player") end
    if old and not cfg.allowLesser and value < old.value then
        return Reject(name, msg, ("you cannot lower your bid (now %s)"):format(Fmt(old.value)))
    end

    R.bids[main] = { name = name, main = main, msg = msg, rule = rule, n = n, roll = roll, value = value, price = price,
        at = GetTime() }
    R.pending[main] = nil
    Feed("ok", ("%s: %s -> value %s, pays up to %d"):format(name, msg, Fmt(value), price))
    if cfg.ackBids then Whisper(name, ("Bid counted: %s (value %s)."):format(msg, Fmt(value))) end
    Refresh()
end

local function Accepting()
    return R and (R.phase == "bidding" or R.phase == "countdown" or (R.phase == "lastcall" and not R.closed))
end

local function OnChat(msg, sender, whisper)
    if not Active() or not R.rules then return end
    local cfg = Cfg()
    if whisper and not cfg.fromWhisper then return end
    if not whisper and not cfg.fromRaid then return end
    sender = Strip(sender)
    if sender == "" or not InRaidSet()[sender] then return end
    local rule, n = Match(R.rules, msg)
    if not rule then return end
    if not Accepting() then
        if whisper or R.phase == "tie" then Whisper(sender, "Bidding on " .. R.item .. " is closed.") end
        return
    end
    local main = DKP.MainOf(sender)
    local rolled = R.rolls[main]
    Accept(sender, main, rule, n, Normalize(msg), rolled and rolled.roll or nil)
end

-- Rolls ----------------------------------------------------------------------------------------------------------

local ROLL_PATTERN
do
    local pat = RANDOM_ROLL_RESULT or "%s rolls %d (%d-%d)"
    pat = pat:gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1")
    pat = pat:gsub("%%s", "(.+)")
    pat = pat:gsub("%%d", "(%%d+)")
    ROLL_PATTERN = "^" .. pat .. "$"
end

local function RollRule()
    for _, rule in ipairs(R.rules or {}) do if rule.onRoll then return rule end end
end

local function OnSystem(msg)
    if not Active() then return end
    local who, roll, lo, hi = tostring(msg or ""):match(ROLL_PATTERN)
    roll, lo, hi = tonumber(roll), tonumber(lo), tonumber(hi)
    if not who or not roll or lo ~= 1 or hi ~= 100 then return end
    who = Strip(who)
    if not InRaidSet()[who] then return end
    local main = DKP.MainOf(who)
    if R.phase == "tie" then
        if R.tieClosed then return end
        if not R.restrict[main] then Feed("bad", ("%s rolls %d -> ignored (not in the tie)"):format(who, roll)) Refresh() return end
        if R.tieRolls[main] then Feed("bad", ("%s rolls %d -> ignored (already rolled)"):format(who, roll)) Refresh() return end
        R.tieRolls[main] = { name = who, roll = roll }
        Feed("ok", ("%s rolls %d (tie)"):format(who, roll))
        Refresh()
        return
    end
    if not Accepting() then return end
    if R.rolls[main] then Feed("bad", ("%s rolls %d -> ignored, the first roll counts (%d)"):format(who, roll, R.rolls[main].roll)) Refresh() return end
    R.rolls[main] = { name = who, roll = roll }
    Feed("sys", ("%s rolls %d"):format(who, roll))
    local p = R.pending[main]
    if p then
        Accept(p.name, main, p.rule, p.n, p.msg, roll)
        return
    end
    local rr = RollRule()
    if rr and (not R.bids[main] or Cfg().allowMultiple) then
        Accept(who, main, rr, nil, "/roll", roll)
        return
    end
    Refresh()
end

-- Leader actions ----------------------------------------------------------------------------------------------------

local function CanLead()
    if RA.IsReadOnlyMode() then RA.Notice("DKP: only the raid leader or an assistant can run a bid.") return false end
    return true
end

function DKP.RulesStart(item, seconds)
    if not CanLead() then return false end
    if DKP.BidActive and DKP.BidActive() then RA.Notice("DKP: a roll offer bid is running; finish or cancel it first.") return false end
    local cfg = Cfg()
    item = RA.Trim(item or "")
    if item == "" then RA.Notice("DKP: put an item link in the box first (shift-click an item).") return false end
    item = item:match("(|c%x+|Hitem:.-|h.-|h|r)") or item
    local rules, errors = ParseRules(cfg.rules)
    if #errors > 0 then
        RA.Notice("DKP: the bid rules have errors (Edit rules... shows them): " .. errors[1])
        return false
    end
    seconds = math.max(5, math.min(300, tonumber(seconds) or cfg.seconds))
    cfg.seconds = seconds
    R = { item = item, phase = "bidding", endsAt = GetTime() + seconds, bids = {}, rolls = {}, pending = {}, feed = {},
        rules = rules }
    local anyN = false
    for _, rule in ipairs(rules) do if rule.hasN then anyN = true end end
    Say(("Bidding open for %s - %ds. Say: %s%s."):format(item, seconds, KeywordSummary(rules),
        anyN and (" (minimum %d)"):format(cfg.minBid or 0) or ""))
    Feed("sys", "Bidding started: " .. item)
    Refresh()
    return true
end

-- Bids sorted best first.
local function Ranking()
    local list = {}
    for _, bid in pairs(R and R.bids or {}) do list[#list + 1] = bid end
    table.sort(list, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.at < b.at
    end)
    return list
end
DKP.RulesRanking = Ranking

function DKP.RulesLastCall()
    if not Active() or not CanLead() then return end
    if R.phase == "tie" then RA.Notice("DKP: a tie roll is running.") return end
    local cfg = Cfg()
    R.phase, R.closed = "lastcall", false
    R.endsAt = GetTime() + cfg.outbidSeconds
    local top = Ranking()[1]
    if top then
        Say(("Last call for %s: top is %s (%s, value %s). %ds."):format(R.item, top.name, top.msg, Fmt(top.value), cfg.outbidSeconds))
    else
        Say(("Last call for %s: no bids yet. %ds."):format(R.item, cfg.outbidSeconds))
    end
    Feed("sys", "Leader: last call")
    Refresh()
end

local function StartTie(tied, value)
    local cfg = Cfg()
    R.phase, R.restrict, R.tieRolls, R.tieClosed = "tie", {}, {}, false
    local names = {}
    for _, bid in ipairs(tied) do R.restrict[bid.main] = true; names[#names + 1] = bid.name end
    table.sort(names)
    R.endsAt = GetTime() + cfg.rollSeconds
    Say(("Tie at %s for %s between %s: /roll now (%ds)."):format(Fmt(value), R.item, table.concat(names, ", "), cfg.rollSeconds))
    Feed("sys", "Tie: " .. table.concat(names, ", "))
    Refresh()
end

local function Finish(bid)
    local cfg = Cfg()
    local vars = VarsFor(bid.name, bid.main, bid.n, bid.roll)
    local second = TopValues(bid.main)
    local step = tonumber(cfg.mintowinStep) or 1
    local mtw = second and (second + step) or (cfg.minBid or 0)
    vars.mintowin = math.max(0, math.min(mtw, bid.value))
    local price, err = Eval(bid.rule.dkp, vars)
    if type(price) == "boolean" then price = price and 1 or 0 end
    if price == nil then
        RA.Notice("DKP: the price formula failed (" .. tostring(err) .. "), using the price shown at bid time.")
        price = bid.price
    end
    price = math.max(0, Round(price))
    R.winner, R.winnerMain, R.price, R.winRoll, R.winValue = bid.name, bid.main, price, bid.roll, bid.value
    R.phase = "done"
    Say(("%s: %s wins (%s) for %d DKP."):format(R.item, bid.name, bid.msg, price))
    Feed("sys", ("Winner: %s for %d"):format(bid.name, price))
    Refresh()
end

-- Picks the winner now: top value, or the best tie roll during a tie.
local function Decide()
    if R.phase == "tie" then
        local best, tied = -1, {}
        for main, t in pairs(R.tieRolls) do
            if t.roll > best then best, tied = t.roll, { main }
            elseif t.roll == best then tied[#tied + 1] = main end
        end
        if best < 0 then RA.Notice("DKP: nobody in the tie has rolled yet.") return end
        if #tied > 1 then
            local again = {}
            for _, main in ipairs(tied) do again[#again + 1] = R.bids[main] end
            StartTie(again, R.bids[tied[1]].value)
            return
        end
        Finish(R.bids[tied[1]])
        return
    end
    local list = Ranking()
    if #list == 0 then RA.Notice("DKP: there are no bids.") R.phase = "lastcall" R.closed = true Refresh() return end
    local tied = { list[1] }
    for i = 2, #list do if list[i].value == list[1].value then tied[#tied + 1] = list[i] end end
    if #tied > 1 then StartTie(tied, list[1].value) return end
    Finish(list[1])
end

function DKP.RulesSetWinner()
    if not Active() or not CanLead() then return end
    if R.phase == "countdown" then return end
    if R.phase ~= "tie" and next(R.bids) == nil then RA.Notice("DKP: there are no bids.") return end
    local count = tonumber(Cfg().countdown) or 0
    if R.phase ~= "tie" and count > 0 then
        R.phase, R.count, R.nextTick = "countdown", count, GetTime()
        Feed("sys", "Leader: countdown")
        Refresh()
        return
    end
    Decide()
end

function DKP.RulesCharge()
    if not R or not R.winner or R.charged then RA.Notice("DKP: no winner to charge.") return end
    if R.price <= 0 then
        R.charged = true
        RA.Notice(("DKP: %s won %s for free (0 DKP), nothing to charge."):format(R.winner, R.item))
    elseif DKP.Charge(R.winner, R.price, R.item, "bid", R.winRoll) then
        R.charged = true
    end
    Refresh()
end

function DKP.RulesCancel()
    if not Active() then return end
    Say("Bidding for " .. R.item .. " cancelled.")
    R.phase, R.cancelled = "done", true
    Feed("sys", "Cancelled")
    Refresh()
end

-- What a message would do with the saved rules, using your own DKP (and roll 50 if needed).
function DKP.RulesTry(msg, name)
    local rules, errors = ParseRules(Cfg().rules)
    if #errors > 0 then return "Fix the errors first." end
    local rule, n = Match(rules, msg)
    if not rule then return ("No keyword matches '%s'."):format(Normalize(msg)) end
    name = name or Strip(UnitName("player"))
    local vars, r = VarsFor(name, DKP.MainOf(name), n, 50)
    if not r then return ("Matches line %d, but you have no DKP data to test with."):format(rule.line) end
    local parts = { ("line %d"):format(rule.line) }
    if rule.eligible then
        local e, err = Eval(rule.eligible, vars)
        parts[#parts + 1] = "eligible: " .. (e == nil and err or ((e and e ~= 0) and "yes" or "no"))
    end
    local v, err = Eval(rule.value, vars)
    parts[#parts + 1] = "value: " .. (v == nil and err or Fmt(v))
    vars.mintowin = type(v) == "number" and v or 0
    local p, perr = Eval(rule.dkp, vars)
    parts[#parts + 1] = "pays: " .. (p == nil and perr or Fmt(p)) .. (rule.dkp:find("mintowin") and " (at most)" or "")
    local usesRoll = (rule.value .. rule.dkp .. (rule.eligible or "")):find("%$roll")
    return table.concat(parts, ", ") .. (usesRoll and " (with roll 50)" or "")
end

-- Rows for the panel: every raid member with what they said.
function DKP.RulesRows()
    local rows = {}
    if not R then return rows end
    for _, m in ipairs(RA.GetRoster()) do
        local main = DKP.MainOf(m.name)
        local bid = R.bids[main]
        if bid and bid.name ~= m.name then bid = nil end
        local r = DKP.Get(m.name)
        local rolled = R.rolls[main]
        local tie = R.tieRolls and R.tieRolls[main]
        rows[#rows + 1] = { name = m.name, class = m.class, net = r and r.net, said = bid and bid.msg,
            value = bid and bid.value, price = bid and bid.price,
            roll = (tie and tie.roll) or (rolled and rolled.name == m.name and rolled.roll) or nil,
            pending = R.pending[main] ~= nil and R.pending[main].name == m.name,
            inTie = R.phase == "tie" and R.restrict and R.restrict[main] and bid ~= nil }
    end
    table.sort(rows, function(a, b)
        if (a.inTie or false) ~= (b.inTie or false) then return a.inTie or false end
        if (a.value ~= nil) ~= (b.value ~= nil) then return a.value ~= nil end
        if a.value ~= b.value then return (a.value or 0) > (b.value or 0) end
        if a.pending ~= b.pending then return a.pending end
        return a.name < b.name
    end)
    return rows
end

-- Events and timers ------------------------------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_RAID")
events:RegisterEvent("CHAT_MSG_RAID_LEADER")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("CHAT_MSG_SYSTEM")
events:SetScript("OnEvent", function(self, event, msg, sender)
    local ok, err
    if event == "CHAT_MSG_SYSTEM" then ok, err = pcall(OnSystem, msg)
    else ok, err = pcall(OnChat, msg, sender, event == "CHAT_MSG_WHISPER") end
    if not ok then RA.Log("ERROR", "dkp rules %s failed: %s", tostring(event), tostring(err)) end
end)
events:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + elapsed
    if self.t < 0.25 then return end
    self.t = 0
    if not Active() then return end
    local ok, err = pcall(function()
        local now = GetTime()
        if R.phase == "countdown" then
            if now >= R.nextTick then
                if R.count > 0 then
                    Say(tostring(R.count))
                    R.count = R.count - 1
                    R.nextTick = now + 1.5
                else
                    Decide()
                end
            end
            return
        end
        if not R.endsAt then return end
        local left = R.endsAt - now
        if left <= 0 then
            if R.phase == "bidding" then
                DKP.RulesLastCall()
                return
            elseif R.phase == "lastcall" and not R.closed then
                R.closed = true
                Feed("sys", "Bidding closed.")
            elseif R.phase == "tie" and not R.tieClosed then
                R.tieClosed = true
                Feed("sys", "Tie roll window closed.")
            end
        elseif R.phase == "bidding" and left <= 10 and not R.warned then
            R.warned = true
            Say("10 seconds left to bid on " .. R.item .. ".")
        end
        Refresh()
    end)
    if not ok then RA.Log("ERROR", "dkp rules timer failed: %s", tostring(err)) end
end)
