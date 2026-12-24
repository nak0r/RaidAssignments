-- RaidAssignments - DKPQuery.lua
-- Whisper queries (QDKP's "on-demand" whispers). Anyone may whisper the player running
-- this addon:
--   ?dkp  or  !dkp                 your own DKP
--   ?dkp <name>  or  !dkp <name>   another player's DKP (db.queryOthers)
--   ?log [name]  or  ?report [name]  the last few log entries (db.queryLog)
-- Answers go back by whisper, prefixed "[RA DKP]". Switched on with db.whisperQueries;
-- db.hideQueries keeps the questions and answers out of your chat.
-- When QDKP is loaded with its own on-demand whispers on, the "?" forms are left to QDKP
-- (it answers them itself) and only the "!" forms are answered here.
-- The raid chat "!dkp" (answered by the raid leader) stays in DKP.lua.

local ADDON, RA = ...
local DKP = RA.DKP

local PREFIX = "[RA DKP] "
local LOG_LINES = 5
local SENDER_COOLDOWN = 5

local lastAnswer = {}

local function Db() return DKP.Db() end
local function Round(v) return math.floor(v + 0.5) end
local function Cap(s) s = tostring(s or ""); return s:sub(1, 1):upper() .. s:sub(2):lower() end

local function Enabled()
    local db = Db()
    return db and db.enabled and db.whisperQueries and not (RaidAssignmentsDB and RaidAssignmentsDB.testMode)
end

local function QDKPAnswersQuestionMarks()
    return DKP.QDKPLoaded() and QDKP2_ODS_ENABLE ~= false
end

-- "dkp" | "log", target name or nil; nil when the message is not a query we answer.
local function Parse(msg)
    local s = RA.Trim(tostring(msg or "")):lower()
    local mark, word, rest = s:match("^([%?!])(%a+)%s*(%S*)%s*$")
    if not mark then return nil end
    local kind
    if word == "dkp" then kind = "dkp"
    elseif word == "log" or word == "report" then kind = "log"
    else return nil end
    if mark == "?" and QDKPAnswersQuestionMarks() then return nil end
    if mark == "!" and kind == "log" then return nil end -- QDKP's forms only: ?log / ?report
    return kind, rest ~= "" and Cap(RA.StripRealm(rest)) or nil
end

local function Whisper(to, text)
    SendChatMessage(PREFIX .. text, "WHISPER", nil, to)
end

local function DkpText(name, r)
    return ("%s: %d net (%d earned, %d spent)%s"):format(name, Round(r.net), Round(r.total), Round(r.spent),
        r.main and (", alt of " .. r.main) or "")
end

local function AnswerDkp(sender, target)
    local name = target or sender
    if target and target ~= sender and not Db().queryOthers then
        Whisper(sender, "Asking for another player's DKP is switched off.")
        return
    end
    local r = DKP.Get(name)
    if not r then Whisper(sender, "No DKP data found for " .. name .. ".") return end
    Whisper(sender, DkpText(name, r))
end

local function AnswerLog(sender, target)
    if not Db().queryLog then Whisper(sender, "Log queries are switched off.") return end
    local name = target or sender
    if target and target ~= sender and not Db().queryOthers then
        Whisper(sender, "Asking for another player's log is switched off.")
        return
    end
    local main = DKP.MainOf(name)
    local lines = {}
    local log = Db().log
    for i = #log, 1, -1 do
        local e = log[i]
        if e.name == main then
            local delta = (e.g or 0) - (e.s or 0)
            lines[#lines + 1] = ("%s %s%d %s%s"):format(date("%d %b %H:%M", e.t), delta >= 0 and "+" or "", delta,
                e.reason or e.kind or "", e.undone and " (undone)" or "")
            if #lines >= LOG_LINES then break end
        end
    end
    if #lines == 0 then
        Whisper(sender, "No log entries for " .. main .. " recorded here.")
        return
    end
    Whisper(sender, ("Last %d log entries for %s:"):format(#lines, main))
    for _, l in ipairs(lines) do Whisper(sender, l) end
end

local function OnWhisper(msg, sender)
    if not Enabled() then return end
    local kind, target = Parse(msg)
    if not kind then return end
    sender = RA.StripRealm(sender or "")
    if sender == "" then return end
    if GetTime() - (lastAnswer[sender] or -100) < SENDER_COOLDOWN then return end
    lastAnswer[sender] = GetTime()
    RA.Log("INFO", "dkp query from %s: %s", sender, tostring(msg))
    if kind == "dkp" then AnswerDkp(sender, target) else AnswerLog(sender, target) end
end

-- Chat filters: hide answered questions and our answers.
local function HideIncoming(self, event, msg, ...)
    local db = Db()
    if not (Enabled() and db.hideQueries) then return false end
    return Parse(msg) ~= nil
end

local function HideOutgoing(self, event, msg, ...)
    local db = Db()
    if not (db and db.hideQueries) then return false end
    return type(msg) == "string" and msg:sub(1, #PREFIX) == PREFIX
end

if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER", HideIncoming)
    ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", HideOutgoing)
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:SetScript("OnEvent", function(self, event, msg, sender)
    local ok, err = pcall(OnWhisper, msg, sender)
    if not ok then RA.Log("ERROR", "dkp query failed: %s", tostring(err)) end
end)

DKP.QueryParse = Parse
