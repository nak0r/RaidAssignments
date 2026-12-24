-- RaidAssignments - Core.lua
-- SavedVariables defaults, helpers, window/tooltip styling, roster/class utilities,
-- assignment definitions, announcement formatting, and spam/cooldown protection.

local ADDON, RA = ...
RA.ADDON = ADDON
RA.UI = RA.UI or {}
RA.MS = RA.MS or {}
RA.Sync = RA.Sync or {}
RA.Peers = RA.Peers or {}

RaidAssignmentsDB = RaidAssignmentsDB or {}

RA.defaults = {
    assignments = {},
    rosterTanks = {
        mt = nil,
        ma = nil,
        third = nil,
    },
    activeTab = "ICC",
    testMode = false,
    lootRules = "",
    msDuration = 60,    -- seconds to listen for MS changes
    msFinalizeSeconds = 180, -- MS list is finalized this long after it is accepted
    lootChanger = {     -- Pug Tools > Loot Changer (local settings, not synced)
        masterEnabled = false, -- swap to Master Looter after boss combat starts
        masterLooter = "",     -- preconfigured master looter (character name)
        masterDelay = 3,       -- seconds after boss combat starts
        groupEnabled = false,  -- swap back to Group Loot after boss combat ends
        groupDelay = 25,       -- seconds after boss combat ends (waits while the master looter is dead)
        groupDelayUpdated = false, -- one-time update: a saved groupDelay of 10 (the old default) was raised to 25
        masterThreshold = 0,   -- loot threshold after swapping to master (0 = don't change, 2 Uncommon, 3 Rare, 4 Epic)
        groupThreshold = 0,    -- loot threshold after swapping to group (0 = don't change)
        autoLoot = false,      -- master looter auto loots boss loot
        autoLootQuality = { q0 = true, q1 = true, q2 = true, q3 = true, q4 = true }, -- Poor..Epic; false = leave in window
        autoLootBlacklist = {}, -- [itemID] = { name =, quality = }: never auto loot these (seeded once, see blacklistSeeded)
        blacklistSeeded = false, -- default blacklist items were added (so removing them sticks)
        instances = { icc = false, rs = false, uld = false, naxx = false }, -- none ticked = any raid
    },
    lootTracker = {     -- Loot Tracker (local, not synced): drops from boss kills
        enabled = true,
        drops = {},     -- newest last; see LootTracker.lua
    },
    dkp = {             -- DKP system (replaces QDKP, compatible with it); see DKP.lua
        enabled = true,
        source = "auto",       -- auto (QDKP if loaded, else own) | qdkp | own
        noteType = "officer",  -- guild note that holds the DKP: officer | public
        showInLoot = true,     -- show a winner's DKP in the Loot Tracker
        answerQueries = false, -- raid leader whispers DKP to anyone who says !dkp in raid chat
        announce = true,       -- announce awards / zerosum / decay in raid chat
        sync = true,           -- share the log and externals with other officers in the raid
        syncMaxRank = 2,       -- guild rank index (0 = guild master) allowed to send DKP data
        externals = {},        -- [name] = { total, spent, class, ver }
        standby = {},          -- [name] = true
        log = {},              -- { id, t, by, name, g, s, kind, reason, group, undone }
        whisperQueries = false, -- answer ?dkp / !dkp / ?log whispers (DKPQuery.lua)
        queryOthers = true,    -- ...including ?dkp <name> for another player
        queryLog = true,       -- ...and ?log [name] (last entries of the log)
        hideQueries = true,    -- hide the query whispers and the answers from your chat
        backups = {},          -- DKP snapshots, newest last (DKPBackup.lua)
        backupMax = 5,
        -- bid: mode "offer" = roll offer bidding (DKPBid.lua), "rules" = keyword / formula rules (DKPBidRules.lua)
        bid = { seconds = 30, outbidSeconds = 10, rollSeconds = 15, minBid = 1, allowOver = false, mode = "offer",
            maxBid = 0, allowMultiple = true, allowLesser = false, autoRoll = false, fromWhisper = true, fromRaid = true,
            ackBids = false, countdown = 3, mintowinStep = 1 },
    },
    msFinal = { accepted = false, list = {} },
    channel = "RAID",   -- "RAID" (/raid) or "RW" (/rw raid warning)
    debug = true,
    debugForcedOn = false, -- one-time update: Debug is switched ON once after upgrading (v0.9.17-synctest), so tester logs are complete
    debugLogClearedV0917 = false, -- one-time update: the debug log is cleared once on upgrading to v0.9.17-synctest
    debugEcho = false,  -- also echo every debug line to the chat frame
    debugLog = {},
    windowPos = {},
    wasInGroup = false, -- in a group when last logged out (tells a relog from a new group)     -- saved window positions: [key] = { point, relPoint, x, y }
    widget = { show = true, style = "dark", scale = 1, locked = false, raidOnly = true, hideInCombat = false, hover = "glow", color = { r = 1, g = 0.1, b = 0.1 }, logoSet = "default", logoMode = "default", logoColor = { r = 0.937, g = 0.067, b = 0.094 }, borderMode = "logo", borderColor = { r = 0.65, g = 0.55, b = 0.32 } }, -- on-screen logo (Widget.lua); logoSet "default" (crown) or "guild" (SoulShatter); borderMode "logo"/"class"/"custom" + borderColor = window border colour; position in windowPos.widget
    minimap = { angle = 220, hide = false, style = "dark" }, -- minimap button (MinimapButton.lua)
    pallyPowerAutoSync = false, -- automatically push Paladin Buffs to PallyPower on change
}

function RA.CopyDefaults(src, dst)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = RA.CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

-- Window position persistence ------------------------------------------
-- Positions are stored relative to UIParent. Call SaveWindowPos from a
-- frame's OnDragStop and RestoreWindowPos once the frame exists (and, for
-- frames created at file load, again after ADDON_LOADED).
function RA.SaveWindowPos(f, key)
    if not f or not key or not RaidAssignmentsDB then return end
    local point, _, relPoint, x, y = f:GetPoint(1)
    if not point then return end
    if type(RaidAssignmentsDB.windowPos) ~= "table" then
        RaidAssignmentsDB.windowPos = {}
    end
    RaidAssignmentsDB.windowPos[key] = {
        point = point,
        relPoint = relPoint or point,
        x = x or 0,
        y = y or 0,
    }
end

function RA.RestoreWindowPos(f, key)
    local all = RaidAssignmentsDB and RaidAssignmentsDB.windowPos
    local pos = type(all) == "table" and all[key] or nil
    if not f or type(pos) ~= "table" or type(pos.point) ~= "string"
        or not tonumber(pos.x) or not tonumber(pos.y) then
        return false
    end
    local relPoint = type(pos.relPoint) == "string" and pos.relPoint or pos.point
    f:ClearAllPoints()
    f:SetPoint(pos.point, UIParent, relPoint, tonumber(pos.x), tonumber(pos.y))
    -- Keep a restored window reachable if the screen size changed.
    f:SetClampedToScreen(true)
    return true
end

function RA.Trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

function RA.StripRealm(name)
    if not name or name == "" then return nil end
    return name:match("^[^-]+") or name
end

function RA.PlayerName(name)
    if not name or name == "" then return "" end
    return name
end

-- Debug logging: lines are kept in RaidAssignmentsDB.debugLog (ring buffer,
-- saved between sessions) while Debug is ON. Errors are always recorded.
RA.MAX_LOG_LINES = 2000
RA.logHook = nil -- set by the log window so it can refresh live

-- The debug log, newest line first. Logs saved by v0.9.14 and earlier were
-- oldest first; they are flipped once.
function RA.GetDebugLog()
    local db = RaidAssignmentsDB
    db.debugLog = db.debugLog or {}
    if not db.debugLogNewestFirst then
        local log, n = db.debugLog, #db.debugLog
        for i = 1, math.floor(n / 2) do log[i], log[n + 1 - i] = log[n + 1 - i], log[i] end
        db.debugLogNewestFirst = true
    end
    return db.debugLog
end

-- Make room for one more line. DEBUG lines go first (oldest first), so WARN,
-- NOTE, ERROR and INFO lines survive a long night; if the log holds nothing
-- but important lines, the oldest line goes.
local function EvictOne(log)
    for i = #log, 1, -1 do
        if log[i]:find(" [DEBUG] ", 9, true) then
            table.remove(log, i)
            return
        end
    end
    table.remove(log)
end

-- Split a stored line into its first time, its body (" [LEVEL] message", no
-- count) and its repeat count. Works on lines from earlier sessions too.
local function SplitLogLine(line)
    local idx = line:find(" [", 9, true)
    if not idx then return nil end
    local first, body = line:sub(1, 8), line:sub(idx)
    local base, n = body:match("^(.-) %(x(%d+)%)$")
    if base then return first, base, tonumber(n) end
    return first, body, 1
end

function RA.Log(level, fmt, ...)
    local db = RaidAssignmentsDB
    if not db then return end
    -- WARN (rejected/incomplete syncs, failed sends) and NOTE (state-changing
    -- events such as an applied sync) are always kept in the ring buffer, even
    -- with debug off, so a bug report's /ras log shows what happened to the data.
    if not db.debug and level ~= "ERROR" and level ~= "WARN" and level ~= "NOTE" then return end
    local args = {}
    for i = 1, select("#", ...) do args[i] = tostring((select(i, ...))) end
    local ok, msg = pcall(string.format, fmt, unpack(args))
    if not ok then
        -- Keep the arguments: a bad format string must not hide what happened.
        msg = tostring(fmt) .. " | " .. table.concat(args, ", ")
    end
    local stamp = date("%H:%M:%S")
    local body = " [" .. level .. "] " .. msg
    local line = stamp .. body
    local log = RA.GetDebugLog()
    -- The day changed since the last line: say so (lines only carry a time).
    local today = date("%Y-%m-%d")
    if db.logLastDate ~= today then
        db.logLastDate = today
        table.insert(log, 1, stamp .. " [NOTE] date: " .. today)
    end
    -- Newest line first. The same message again right away (e.g. one event
    -- redrawing the window several times) updates the newest line with a
    -- count and the first-last time instead of adding a new one. It compares
    -- with the stored top line, so it also works right after a /reload.
    local first, topBody, n
    if log[1] then first, topBody, n = SplitLogLine(log[1]) end
    if first and topBody == body then
        n = n + 1
        line = first .. (stamp ~= first and ("-" .. stamp) or "") .. body .. " (x" .. n .. ")"
        log[1] = line
    else
        table.insert(log, 1, line)
    end
    while #log > RA.MAX_LOG_LINES do EvictOne(log) end
    if level == "ERROR" or (db.debug and db.debugEcho) then
        DEFAULT_CHAT_FRAME:AddMessage("|cff888888RA debug:|r " .. line)
    end
    if RA.logHook then RA.logHook() end
end

function RA.Notice(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RaidAssignments:|r " .. text)
end

-- Helper to apply a solid opaque black background + gold border to any frame
-- so ElvUI skinning or backdrop transparency never makes windows see-through.
local function LockTextureSolid(tex, r, g, b, a, layer)
    if not tex or tex._raLocked then return end
    tex._raLocked = true
    tex._raApplying = false
    tex._raColor = { r, g, b, a }
    tex:SetDrawLayer(layer or "BACKGROUND")
    tex:SetTexture(r, g, b, a)
    tex:SetVertexColor(r, g, b, a)
    tex:Show()

    hooksecurefunc(tex, "Hide", function(self)
        if self._raLocked and not self._raApplying then
            self._raApplying = true
            self:Show()
            self._raApplying = false
        end
    end)

    hooksecurefunc(tex, "SetAlpha", function(self, alpha)
        local targetAlpha = (self._raColor and self._raColor[4]) or 1
        if self._raLocked and not self._raApplying and alpha ~= targetAlpha then
            self._raApplying = true
            self:SetAlpha(targetAlpha)
            self._raApplying = false
        end
    end)

    hooksecurefunc(tex, "SetVertexColor", function(self, cr, cg, cb, ca)
        if self._raLocked and not self._raApplying and self._raColor then
            local tr, tg, tb, ta = unpack(self._raColor)
            if cr ~= tr or cg ~= tg or cb ~= tb or (ca and ca ~= ta) then
                self._raApplying = true
                self:SetVertexColor(tr, tg, tb, ta)
                self._raApplying = false
            end
        end
    end)
end

function RA.ProtectFromElvUISkin(targetFrame)
    if not targetFrame or targetFrame._raSkinProtected then return end
    targetFrame._raSkinProtected = true
    targetFrame.SetTemplate = function() end
    targetFrame.StripTextures = function() end
    targetFrame.CreateBackdrop = function() end
    targetFrame.SetBackdrop = function() end
end

-- Every window styled through here gets a border in the configured window
-- border colour (BorderColor below, resolved at call time so load order
-- does not matter; gold until Hover.lua has loaded). A window may still pass
-- its own colour (br, bg, bb); either way the locked border textures are
-- recoloured to match on creation and on every later call. Styled windows
-- are registered so RefreshAllWindowBorders can recolour them all at once
-- when the logo colour changes.
local borderWindows = {} -- [frame] = strata last applied

-- Window border colour setting (Widget settings): "logo" (default) follows
-- the selected logo colour, "class" uses the player's class colour and
-- "custom" the picked borderColor. Falls back to the logo colour, then gold.
local function BorderColor()
    local s = RaidAssignmentsDB and RaidAssignmentsDB.widget
    local mode = s and s.borderMode
    if mode == "class" and RA.UI and RA.UI.PlayerClassColor then
        return RA.UI.PlayerClassColor()
    elseif mode == "custom" and s and type(s.borderColor) == "table" then
        local r, g, b = tonumber(s.borderColor.r), tonumber(s.borderColor.g), tonumber(s.borderColor.b)
        if r and g and b then return r, g, b end
    end
    if RA.UI and RA.UI.SelectedLogoColor then
        local r, g, b = RA.UI.SelectedLogoColor(s and s.style)
        if r then return r, g, b end
    end
    return 0.65, 0.55, 0.32
end

function RA.ApplySolidBlackWindow(targetFrame, strata, br, bgc, bb)
    RA.ProtectFromElvUISkin(targetFrame)
    if strata then
        targetFrame:SetFrameStrata(strata)
    end
    borderWindows[targetFrame] = strata
    -- Clean stacking: addon windows share the FULLSCREEN_DIALOG strata
    -- (callers pass it) and raise on show/click, so the newest or clicked
    -- window opens over the others instead of staying behind an earlier
    -- one. TOOLTIP windows (the read-only popup, under the widget) are
    -- excluded: the widget itself is TOOLTIP/toplevel and stays on top of
    -- every FULLSCREEN_DIALOG window by strata alone.
    if strata ~= "TOOLTIP" then
        targetFrame:SetToplevel(true)
        if not targetFrame._raStackHooked then
            targetFrame._raStackHooked = true
            targetFrame:HookScript("OnShow", function(self) self:Raise() end)
            targetFrame:HookScript("OnMouseDown", function(self) self:Raise() end)
        end
    end
    local r, g, b = tonumber(br), tonumber(bgc), tonumber(bb)
    if not (r and g and b) then r, g, b = BorderColor() end
    local borderColor = { r, g, b, 1 }

    if not targetFrame._solidBg then
        local bg = targetFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(targetFrame)
        targetFrame._solidBg = bg
        LockTextureSolid(bg, 0, 0, 0, 1, "BACKGROUND")

        local bTop = targetFrame:CreateTexture(nil, "BORDER")
        bTop:SetPoint("TOPLEFT", 2, -2)
        bTop:SetPoint("TOPRIGHT", -2, -2)
        bTop:SetHeight(2)
        bTop:SetTexture(unpack(borderColor))
        LockTextureSolid(bTop, borderColor[1], borderColor[2], borderColor[3], borderColor[4], "BORDER")

        local bBottom = targetFrame:CreateTexture(nil, "BORDER")
        bBottom:SetPoint("BOTTOMLEFT", 2, 2)
        bBottom:SetPoint("BOTTOMRIGHT", -2, 2)
        bBottom:SetHeight(2)
        bBottom:SetTexture(unpack(borderColor))
        LockTextureSolid(bBottom, borderColor[1], borderColor[2], borderColor[3], borderColor[4], "BORDER")

        local bLeft = targetFrame:CreateTexture(nil, "BORDER")
        bLeft:SetPoint("TOPLEFT", 2, -2)
        bLeft:SetPoint("BOTTOMLEFT", 2, 2)
        bLeft:SetWidth(2)
        bLeft:SetTexture(unpack(borderColor))
        LockTextureSolid(bLeft, borderColor[1], borderColor[2], borderColor[3], borderColor[4], "BORDER")

        local bRight = targetFrame:CreateTexture(nil, "BORDER")
        bRight:SetPoint("TOPRIGHT", -2, -2)
        bRight:SetPoint("BOTTOMRIGHT", -2, 2)
        bRight:SetWidth(2)
        bRight:SetTexture(unpack(borderColor))
        LockTextureSolid(bRight, borderColor[1], borderColor[2], borderColor[3], borderColor[4], "BORDER")

        targetFrame._solidBorders = { bTop, bBottom, bLeft, bRight }
    else
        for _, tex in ipairs(targetFrame._solidBorders or {}) do
            tex._raColor = { borderColor[1], borderColor[2], borderColor[3], 1 }
            tex:SetTexture(unpack(borderColor))
            tex:SetVertexColor(borderColor[1], borderColor[2], borderColor[3], 1)
            tex:Show()
        end
    end

    targetFrame._solidBg:SetAllPoints(targetFrame)
    targetFrame._solidBg:Show()
end

-- Recolours every styled window's border to the currently selected logo
-- colour (called from UI.RefreshHover when the logo settings change).
function RA.RefreshAllWindowBorders()
    local frames = {}
    for frame, strata in pairs(borderWindows) do
        frames[#frames + 1] = { frame = frame, strata = strata }
    end
    for _, entry in ipairs(frames) do
        RA.ApplySolidBlackWindow(entry.frame, entry.strata)
    end
end

-- Apply a solid opaque black background + gold border to GameTooltip only
-- while owned by this addon; hide addon textures otherwise without touching
-- non-addon tooltip backdrops.
local addonTooltipActive = false

local function HideAddonTooltipStyle(tt)
    tt = tt or GameTooltip
    if not tt then return end
    if tt._raSolidBg then
        tt._raSolidBg:Hide()
    end
    if tt._raBorders then
        for _, tex in ipairs(tt._raBorders) do
            tex:Hide()
        end
    end
end

function RA.ApplySolidTooltipStyle(tt)
    tt = tt or GameTooltip
    if not tt or not addonTooltipActive then
        HideAddonTooltipStyle(tt)
        return
    end

    if not tt._raSolidBg then
        local bg = tt:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(tt)
        tt._raSolidBg = bg

        local r, g, b, a = 0.65, 0.55, 0.32, 1
        local bTop = tt:CreateTexture(nil, "BORDER")
        bTop:SetPoint("TOPLEFT", tt, "TOPLEFT", 1, -1)
        bTop:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -1, -1)
        bTop:SetHeight(2)
        bTop:SetTexture(r, g, b, a)

        local bBottom = tt:CreateTexture(nil, "BORDER")
        bBottom:SetPoint("BOTTOMLEFT", tt, "BOTTOMLEFT", 1, 1)
        bBottom:SetPoint("BOTTOMRIGHT", tt, "BOTTOMRIGHT", -1, 1)
        bBottom:SetHeight(2)
        bBottom:SetTexture(r, g, b, a)

        local bLeft = tt:CreateTexture(nil, "BORDER")
        bLeft:SetPoint("TOPLEFT", tt, "TOPLEFT", 1, -1)
        bLeft:SetPoint("BOTTOMLEFT", tt, "BOTTOMLEFT", 1, 1)
        bLeft:SetWidth(2)
        bLeft:SetTexture(r, g, b, a)

        local bRight = tt:CreateTexture(nil, "BORDER")
        bRight:SetPoint("TOPRIGHT", tt, "TOPRIGHT", -1, -1)
        bRight:SetPoint("BOTTOMRIGHT", tt, "BOTTOMRIGHT", -1, 1)
        bRight:SetWidth(2)
        bRight:SetTexture(r, g, b, a)

        tt._raBorders = { bTop, bBottom, bLeft, bRight }
    end

    tt._raSolidBg:SetDrawLayer("BACKGROUND")
    tt._raSolidBg:SetAllPoints(tt)
    tt._raSolidBg:SetTexture(0, 0, 0, 1)
    tt._raSolidBg:SetVertexColor(0, 0, 0, 1)
    tt._raSolidBg:Show()

    if tt._raBorders then
        for _, tex in ipairs(tt._raBorders) do
            tex:SetDrawLayer("BORDER")
            tex:Show()
        end
    end
end

hooksecurefunc(GameTooltip, "SetOwner", function(self)
    if not addonTooltipActive then
        HideAddonTooltipStyle(self)
    end
end)

GameTooltip:HookScript("OnShow", function(self)
    if addonTooltipActive then
        RA.ApplySolidTooltipStyle(self)
    else
        HideAddonTooltipStyle(self)
    end
end)

GameTooltip:HookScript("OnHide", function(self)
    addonTooltipActive = false
    HideAddonTooltipStyle(self)
end)

function RA.BeginAddonTooltip(owner, anchor)
    addonTooltipActive = true
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
    RA.ApplySolidTooltipStyle(GameTooltip)
end

-- Sets up the tooltip (owner + style) but does NOT show it: showing an empty
-- tooltip makes the client hide it again, which broke the button tooltips.
-- Callers add their lines and then call GameTooltip:Show() themselves.
function RA.ShowAddonTooltip(owner, anchor)
    RA.BeginAddonTooltip(owner, anchor)
end

-- UnitIsRaidLeader/UnitIsRaidOfficer do not exist in 3.3.5a; read our own
-- rank from the raid roster instead (2 = leader, 1 = assistant).
function RA.PlayerCanAnnounceInRaid()
    local me = RA.StripRealm(UnitName("player"))
    for i = 1, GetNumRaidMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and RA.StripRealm(name) == me then
            return (rank or 0) >= 1
        end
    end
    return false
end

-- Our own raid rank: 2 = leader, 1 = assistant, 0 = member, nil = not in a raid.
function RA.PlayerRank()
    local me = RA.StripRealm(UnitName("player"))
    for i = 1, GetNumRaidMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and RA.StripRealm(name) == me then
            return rank or 0
        end
    end
    return nil
end

-- True only for the raid leader (rank 2); assistants are rank 1.
function RA.PlayerIsRaidLeader()
    return (RA.PlayerRank() or 0) >= 2
end

-- True only for a raid assistant (rank 1); the leader (rank 2) is not an assistant.
function RA.PlayerIsRaidAssist()
    return RA.PlayerRank() == 1
end

-- Mode of a raid rank, using the same keys as the title-bar indicator:
-- "LEADER" (2), "ASSIST" (1), "READ-ONLY" (0), "NO RAID" (nil).
function RA.ModeFromRank(rank)
    if rank == nil then return "NO RAID" end
    if rank >= 2 then return "LEADER" end
    if rank >= 1 then return "ASSIST" end
    return "READ-ONLY"
end

-- Our own mode: "TEST MODE", "LEADER", "ASSIST", "READ-ONLY" or "NO RAID".
function RA.GetModeKey()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return "TEST MODE" end
    if not RA.InRaid() then return "NO RAID" end
    return RA.ModeFromRank(RA.PlayerRank())
end

-- RaidAssignments only works in raid groups (or in test mode). Outside a raid
-- (solo or in a party) it is inactive: every control is disabled.
function RA.InRaid()
    return (GetNumRaidMembers() or 0) > 0
end

function RA.IsActive()
    return ((RaidAssignmentsDB and RaidAssignmentsDB.testMode) or RA.InRaid()) and true or false
end

-- Read-only mode: in a raid, only raid leader (rank 2) or assistant (rank 1)
-- can change values or send reports to the raid. Outside a raid (and outside
-- test mode) everything is disabled, which is treated the same way.
function RA.IsReadOnlyMode()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return false
    end
    if RA.InRaid() then
        return not RA.PlayerCanAnnounceInRaid()
    end
    return true
end

-- Wording for "you can't do that": read-only raid member vs. not in a raid.
function RA.ReadOnlyNotice(what)
    if RA.IsActive() then
        RA.Notice("Read-only mode: " .. what)
    else
        RA.Notice("RaidAssignments only works in raid groups: join a raid to use it.")
    end
end

function RA.DisabledReason()
    if RA.IsActive() then return "Disabled in read-only mode." end
    return "Join a raid to use RaidAssignments."
end

RA.MOCK_ROSTER = {
    -- Ideal raid comp (25): 2 DK, 4 Paladin, 3 Priest, 2 Shaman, 4 Druid,
    -- 2 Rogue, 2 Hunter, 3 Warrior, 3 Mage.
    {name="Frostbyte", class="DEATHKNIGHT"}, {name="Rime", class="DEATHKNIGHT"},
    {name="Aegwynn", class="PALADIN"}, {name="Glimmer", class="PALADIN"},
    {name="Uther", class="PALADIN"}, {name="Valoria", class="PALADIN"},
    {name="Duskfall", class="PRIEST"}, {name="Lumina", class="PRIEST"},
    {name="Xandria", class="PRIEST"},
    {name="Juniper", class="SHAMAN"}, {name="Starcaller", class="SHAMAN"},
    {name="Emberlyn", class="DRUID"}, {name="Moonwhisper", class="DRUID"},
    {name="Thistle", class="DRUID"}, {name="Ysera", class="DRUID"},
    {name="Kestrel", class="ROGUE"}, {name="Quickstep", class="ROGUE"},
    {name="Hawkeye", class="HUNTER"}, {name="Thorn", class="HUNTER"},
    {name="Boulderfist", class="WARRIOR"}, {name="Ironhide", class="WARRIOR"},
    {name="Oakenshield", class="WARRIOR"},
    {name="Arcanis", class="MAGE"}, {name="Cinder", class="MAGE"},
    {name="Pyrestorm", class="MAGE"},
}

RA.TANK_CLASSES = { WARRIOR = true, PALADIN = true, DEATHKNIGHT = true, DRUID = true }
RA.DISPEL_CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = true }
RA.MANA_COMBO_CLASSES = { PRIEST = true, SHAMAN = true }
RA.MANA_USER_CLASSES = { PALADIN = true, DRUID = true, SHAMAN = true, PRIEST = true, WARLOCK = true, MAGE = true, HUNTER = true }  -- Innervate targets
RA.HEALER_CLASSES = { PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true }
RA.MAX_HEALERS = 6
RA.RAGING_SPIRITS_CLASSES = { ROGUE = true, HUNTER = true }
RA.DIVINE_INTERVENTION_TARGETS = { ROGUE = true, DRUID = true }  -- Rogue / feral cat

function RA.SortRosterByClassThenName(roster)
    table.sort(roster, function(a, b)
        local ca = a.class or ""
        local cb = b.class or ""
        if ca ~= cb then
            return ca < cb
        end
        return (a.name or "") < (b.name or "")
    end)
    return roster
end

function RA.GetRoster()
    local roster = {}
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        for i, member in ipairs(RA.MOCK_ROSTER) do
            roster[i] = { name = member.name, class = member.class }
        end
        return RA.SortRosterByClassThenName(roster)
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name then
                name = RA.StripRealm(name)
                table.insert(roster, { name = name, class = class })
            end
        end
    elseif UnitName("player") then
        table.insert(roster, { name = RA.StripRealm(UnitName("player")), class = select(2, UnitClass("player")) })
    end
    return RA.SortRosterByClassThenName(roster)
end

function RA.FilterRosterByClasses(roster, allowedClasses)
    if not allowedClasses then
        return roster
    end
    local filtered = {}
    for _, member in ipairs(roster) do
        if member.class and allowedClasses[member.class] then
            table.insert(filtered, member)
        end
    end
    return filtered
end

function RA.DetectRoleTank(roleName, roster)
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        if roleName == "MAINTANK" then
            return "Boulderfist"
        elseif roleName == "MAINASSIST" then
            return "Frostbyte"
        end
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, _, _, _, _, role = GetRaidRosterInfo(i)
            if name and role == roleName then
                local clean = RA.StripRealm(name)
                for _, member in ipairs(roster) do
                    if member.name == clean then
                        return clean
                    end
                end
                return clean
            end
        end
    end
    return nil
end

function RA.ClassColor(class)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

function RA.MakeButton(parent, text, width, height, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetText(text)
    b:SetWidth(width)
    b:SetHeight(height or 22)
    b:SetScript("OnClick", onClick)
    return b
end

function RA.MakeLabel(parent, text, x, y, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetText(text)
    if size then fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE") end
    return fs
end

-- WotLK character names are at most 12 letters. Measure the widest plausible
-- name (twelve capital W's) in the dropdown font so no name is ever cut off.
local ddWidthCache
local ddMeasure
function RA.NameDropdownWidth()
    if not ddWidthCache then
        ddMeasure = ddMeasure or UIParent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ddMeasure:Hide()
        local w = 0
        for _, sample in ipairs({ "WWWWWWWWWWWW", "— unassigned —" }) do
            ddMeasure:SetText(sample)
            w = math.max(w, ddMeasure:GetStringWidth() or 0)
        end
        ddWidthCache = math.min(135, math.max(115, math.ceil(w) + 12))
    end
    return ddWidthCache
end

-- Class-colored name text for the box shown on a dropdown (not the menu list).
function RA.ColoredNameText(name, class)
    if not name then return "— unassigned —" end
    if not class then
        for _, member in ipairs(RA.GetRoster()) do
            if member.name == name then class = member.class break end
        end
    end
    if not class or not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]) then return name end
    local r, g, b = RA.ClassColor(class)
    return string.format("|cff%02x%02x%02x%s|r",
        math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
end

local dropdownCounter = 0

-- Re-initializing a dropdown while its menu is open closes the menu, so a
-- periodic refresh (MS window timer, roster updates) made menus vanish before
-- a pick. Refreshes for an open dropdown are held and applied when it closes.
local pendingDropdownRefresh = {} -- [dropdown] = { args... }

local function DropdownMenuIsOpen(dd)
    if not (DropDownList1 and DropDownList1:IsShown()) then return false end
    local open = UIDROPDOWNMENU_OPEN_MENU
    return open == dd or (type(open) == "string" and open == dd:GetName())
end

if DropDownList1 then
    DropDownList1:HookScript("OnHide", function()
        for dd, args in pairs(pendingDropdownRefresh) do
            pendingDropdownRefresh[dd] = nil
            dd:Refresh(unpack(args, 1, 4))
        end
    end)
end

function RA.MakeDropdown(parent, width, onChanged)
    width = RA.NameDropdownWidth()
    -- UIDropDownMenuTemplate in WoW 3.3.5a derives child-region names from
    -- frame:GetName(), so dropdown frames must have unique global names.
    dropdownCounter = dropdownCounter + 1
    local dd = CreateFrame("Frame", "RaidAssignmentsDropdown" .. dropdownCounter, parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(dd, width)
    UIDropDownMenu_SetText(dd, "— unassigned —")
    dd.value = nil
    dd.Refresh = function(self, selected, roster, includeNone, readOnly)
        if DropdownMenuIsOpen(self) then
            pendingDropdownRefresh[self] = { selected, roster, includeNone, readOnly }
            return
        end
        pendingDropdownRefresh[self] = nil
        UIDropDownMenu_Initialize(self, function(frame, level)
            if readOnly then return end
            if includeNone then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "— unassigned —"
                info.value = nil
                info.func = function()
                    if RA.IsReadOnlyMode() then
                        RA.ReadOnlyNotice("only raid leader or assistant can change assignments.")
                        return
                    end
                    self.value = nil
                    UIDropDownMenu_SetText(self, "— unassigned —")
                    if onChanged then onChanged(nil) end
                end
                UIDropDownMenu_AddButton(info, level)
            end
            for _, member in ipairs(roster) do
                local info = UIDropDownMenu_CreateInfo()
                local r, g, b = RA.ClassColor(member.class)
                local colorCode = string.format("%02x%02x%02x",
                    math.floor((r or 1) * 255 + 0.5),
                    math.floor((g or 1) * 255 + 0.5),
                    math.floor((b or 1) * 255 + 0.5))
                info.text = "|cff" .. colorCode .. (member.name or "Unknown") .. "|r"
                info.value = member.name
                info.func = function()
                    if RA.IsReadOnlyMode() then
                        RA.ReadOnlyNotice("only raid leader or assistant can change assignments.")
                        return
                    end
                    self.value = member.name
                    UIDropDownMenu_SetText(self, RA.ColoredNameText(member.name, member.class))
                    if onChanged then onChanged(member.name) end
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        local selectedClass, listed
        for _, member in ipairs(roster or {}) do
            if member.name == selected then selectedClass, listed = member.class, true break end
        end
        -- A saved pick naming someone who is not in the group (or any pick while
        -- not in a group) is kept in the data but shown as unassigned; it returns
        -- if that player is in the group again. Choice lists without classes
        -- (e.g. Aura types) are not player picks and are always shown.
        if selected then
            if listed then
                if selectedClass and not RA.HasGroup() then selected = nil end
            else
                local inGroup = false
                if RA.HasGroup() then
                    for _, member in ipairs(RA.GetRoster()) do
                        if member.name == selected then inGroup = true break end
                    end
                end
                if not inGroup then selected = nil end
            end
        end
        self.value = selected
        UIDropDownMenu_SetText(self, RA.ColoredNameText(selected, selectedClass))
        if readOnly then
            UIDropDownMenu_DisableDropDown(self)
        else
            UIDropDownMenu_EnableDropDown(self)
        end
    end
    return dd
end

-- Shared width of the "Target" / "Aura" labels so those dropdowns line up.
RA.TARGET_LABEL_WIDTH = 40

-- Aura Mastery types (which resistance aura the Paladin runs with it).
RA.AURA_TYPES = { "Shadow", "Fire", "Frost" }

-- Dropdown entries for the aura type (no class, so they are not colored).
function RA.AuraTypeChoices()
    local out = {}
    for _, name in ipairs(RA.AURA_TYPES) do table.insert(out, { name = name }) end
    return out
end

function RA.IsAuraType(value)
    for _, name in ipairs(RA.AURA_TYPES) do
        if name == value then return true end
    end
    return false
end

-- Report groups: each one can be posted on its own with a button on the tab.
--   encounter = ICC encounter (header with Post button + "Select encounter" under it)
--   section   = RS section (header with Post button + "Select section" under it)
--   reportName= text of the "[RaidAssignments] ..." line (default: label)
--   spell     = one spell on the General tab (button on its first row)
--   parent    = also included when the parent group is posted
--   header    = send a "[RaidAssignments] <label>" line before the lines
--   tanks     = also includes the tank lines (true = ICC, "RS" = Ruby Sanctum)
RA.GROUPS = {
    icc_tanks     = { tab="ICC", label="ICC Tanks", postText="Post Tanks", header=true, tanks=true },
    ldw           = { tab="ICC", label="Lady Deathwhisper", postText="Post Lady Deathwhisper", header=true, encounter=true },
    vd            = { tab="ICC", label="Valithria Dreamwalker", postText="Post Valithria", header=true, encounter=true },
    lk            = { tab="ICC", label="Lich King", postText="Post Lich King", header=true, encounter=true },
    rs_tanks      = { tab="RS", label="RS Tanks", postText="Post Tanks", header=true, tanks="RS" },
    rs_disp       = { tab="RS", label="Dispellers", postText="Post Dispellers", header=true, section=true, reportName="RS: Dispellers" },
    rs_pal        = { tab="RS", label="Paladin Buffs", postText="Post Paladin Buffs", header=true, section=true, reportName="RS: Paladin Buffs" },
    rs_mana       = { tab="RS", label="Mana Combos", postText="Post Mana Combos", header=true, section=true, reportName="RS: Mana Combos" },
    gen_all       = { tab="GEN", label="General Assignments", postText="Post General Assignments", header=true },
    gen_innervate = { tab="GEN", label="Innervate", postText="Post Innervate", spell=true, parent="gen_all" },
    gen_focus     = { tab="GEN", label="Focus Magic", postText="Post Focus Magic", spell=true, parent="gen_all" },
    gen_aura      = { tab="GEN", label="Aura Mastery", postText="Post Aura Mastery", spell=true, parent="gen_all" },
    gen_dsac      = { tab="GEN", label="Divine Sacrifice", postText="Post Div. Sacrifice", spell=true, parent="gen_all" },
}

RA.definitions = {
    -- Paladin Buffs (General tab, shown first). Keys keep the old "pug_buff_"
    -- prefix so saved assignments survive the move.
    { tab="GEN", title="Paladin Buffs", key="pug_buff_kings", label="Blessing of Kings", classes={ PALADIN = true } },
    { tab="GEN", title="Paladin Buffs", key="pug_buff_might", label="Blessing of Might", classes={ PALADIN = true } },
    { tab="GEN", title="Paladin Buffs", key="pug_buff_wisdom", label="Blessing of Wisdom", classes={ PALADIN = true } },
    { tab="GEN", title="Paladin Buffs", key="pug_buff_sanctuary", label="Blessing of Sanctuary", classes={ PALADIN = true } },

    -- Dynamic entries: slot count = number of raiders of `class` in the roster,
    -- limited by `cap` (nil = uncapped). Slot 1 keeps the legacy saved key.
    { tab="GEN", group="gen_innervate", title="General raid assignments", base="innervate", label="Innervate", dynamic=true, class="DRUID", cap=nil, target=true, targetClasses=RA.MANA_USER_CLASSES, classes={ DRUID = true } },
    { tab="GEN", group="gen_focus", title="General raid assignments", base="focusmagic", label="Focus Magic", dynamic=true, class="MAGE", cap=nil, target=true, classes={ MAGE = true } },
    { tab="GEN", group="gen_aura", title="General raid assignments", base="aura", label="Aura Mastery", dynamic=true, class="PALADIN", cap=4, atype=true, classes={ PALADIN = true } },
    { tab="GEN", group="gen_dsac", title="General raid assignments", base="dsac", label="Divine Sacrifice", dynamic=true, class="PALADIN", cap=3, classes={ PALADIN = true } },

    -- Lady Deathwhisper. Divine Intervention targets are limited by class only
    -- (the roster has no spec info), so "Rogue / feral cat" lists every Rogue
    -- and Druid. Tricks of the Trade targets come from the full roster.
    { tab="ICC", group="ldw", title="Lady Deathwhisper", base="divint", label="Divine Intervention", dynamic=true, class="PALADIN", cap=4, target=true, targetClasses=RA.DIVINE_INTERVENTION_TARGETS, classes={ PALADIN = true } },
    { tab="ICC", group="ldw", title="Lady Deathwhisper", base="tricks", label="Tricks of the Trade at Start", dynamic=true, class="ROGUE", cap=nil, target=true, classes={ ROGUE = true } },

    -- Valithria Dreamwalker
    { tab="ICC", group="vd", title="Valithria Dreamwalker", base="focusmagic_vd", label="Focus Magic", dynamic=true, class="MAGE", cap=nil, target=true, targetClasses=RA.HEALER_CLASSES, classes={ MAGE = true } },

    {
        tab="ICC", group="lk",
        title="Lich King - Raging Spirits",
        key="rs_odd",
        label="Raging Spirits (1,3)",
        multi=true,
        slots={ "raider1", "raider2" },
        classes=RA.RAGING_SPIRITS_CLASSES,
    },
    {
        tab="ICC", group="lk",
        title="Lich King - Raging Spirits",
        key="rs_even",
        label="Raging Spirits (2,4)",
        multi=true,
        slots={ "raider3", "raider4" },
        classes=RA.RAGING_SPIRITS_CLASSES,
    },
    { tab="ICC", group="lk", title="Lich King - Transition Phase 1", key="hymn_p1", label="Hymn of Hope", reportLabel="Hymn of Hope Phase 1", classes={ PRIEST = true } },
    { tab="ICC", group="lk", title="Lich King - Valkyr Stuns", base="holywrath", label="Holy Wrath", dynamic=true, class="PALADIN", cap=4, classes={ PALADIN = true } },
    { tab="ICC", group="lk", title="Lich King - Transition Phase 2", key="hymn_p2", label="Hymn of Hope", reportLabel="Hymn of Hope Phase 2", classes={ PRIEST = true } },
    { tab="ICC", group="lk", title="Lich King - End of transition", base="salvation", label="Hand of Salvation", dynamic=true, class="PALADIN", cap=5, target=true, classes={ PALADIN = true } },

    { tab="RS", group="rs_disp", title="Dispellers", key="rs_outdisp1", label="Outside Dispel Main", classes=RA.DISPEL_CLASSES },
    { tab="RS", group="rs_disp", title="Dispellers", key="rs_outdisp2", label="Outside Dispel Backup", classes=RA.DISPEL_CLASSES },
    { tab="RS", group="rs_disp", title="Dispellers", key="rs_indisp1", label="1st Dispel / Hand of Freedom", classes={ PALADIN = true } },
    { tab="RS", group="rs_disp", title="Dispellers", key="rs_indisp2", label="2nd Dispel / Hand of Freedom", classes={ PALADIN = true } },
    { tab="RS", group="rs_pal", title="Paladin Buffs", key="rs_jol", label="Inside Judgement of Light", classes={ PALADIN = true } },
    { tab="RS", group="rs_mana", title="Mana Combos", key="rs_mana_inside", label="Inside Mana Combo", combo=true, classes=RA.MANA_COMBO_CLASSES },
    { tab="RS", group="rs_mana", title="Mana Combos", key="rs_mana_outside", label="Outside Mana Combo", combo=true, classes=RA.MANA_COMBO_CLASSES },
}

-- Raid instance the player is in right now: "ICC", "RS" or nil (anywhere else,
-- and always nil in test mode so every tab stays usable there).
RA.INSTANCE_NAMES = { ["Icecrown Citadel"] = "ICC", ["The Ruby Sanctum"] = "RS" }
RA.INSTANCE_FULLNAMES = { ICC = "Icecrown Citadel", RS = "The Ruby Sanctum" }
function RA.CurrentRaidInstance()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return nil end
    local inInstance, instanceType = IsInInstance()
    if not (inInstance and instanceType == "raid") then return nil end
    local name = GetInstanceInfo()
    return RA.INSTANCE_NAMES[name]
end

-- Name of the current raid leader (realm stripped), or nil outside a raid.
function RA.RaidLeaderName()
    for i = 1, (GetNumRaidMembers() or 0) do
        local name, rank = GetRaidRosterInfo(i)
        if name and (rank or 0) >= 2 then return RA.StripRealm(name) end
    end
    return nil
end

-- Instance the raid LEADER is in, as announced by the leader's own client
-- (Sync "INST" message). { from = leaderName, inst = "ICC" | "RS" | nil }.
-- Cleared when the group changes (Sync.ResetSession).
RA.leaderInstance = nil

-- Instance that decides which tabs are locked. The leader's own detection
-- decides for everybody: the leader uses the local instance, everyone else
-- uses what the leader announced. Until the leader has announced anything
-- (e.g. the leader runs an older version) the local detection is the fallback.
-- Always nil in test mode.
function RA.LockedInstance()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return nil end
    if (GetNumRaidMembers() or 0) <= 0 or RA.PlayerIsRaidLeader() then
        return RA.CurrentRaidInstance()
    end
    local li = RA.leaderInstance
    if li and li.from and li.from == RA.RaidLeaderName() then
        return li.inst
    end
    return RA.CurrentRaidInstance()
end

-- True when a tab does not belong to the raid the raid leader is inside:
-- ICC tab while the leader is in Ruby Sanctum, RS tab while in Icecrown Citadel.
function RA.TabDisabledByInstance(tab)
    local inst = RA.LockedInstance()
    return inst ~= nil and (tab == "ICC" or tab == "RS") and tab ~= inst
end

-- True when every field an assignment needs is filled in: a target for
-- assignments that need one, an aura type for Aura Mastery. Such assignments
-- are neither reported nor shown unless both the player and these fields are set.
function RA.AssignmentComplete(def, data)
    if not data or not RA.InRoster(data.player) then return false end
    if def.target and not RA.InRoster(data.target) then return false end
    if def.atype and not RA.IsAuraType(data.atype) then return false end
    return true
end

function RA.CountClasses(roster)
    local counts = {}
    for _, member in ipairs(roster) do
        if member.class then counts[member.class] = (counts[member.class] or 0) + 1 end
    end
    return counts
end

-- Expand dynamic entries into concrete slot definitions for the given roster.
-- all=true expands every possible slot (used by "Clear this tab").
function RA.ExpandDefinitions(roster, all)
    local counts = RA.CountClasses(roster or {})
    local out = {}
    for _, def in ipairs(RA.definitions) do
        if def.dynamic then
            local n = counts[def.class] or 0
            if def.cap and n > def.cap then n = def.cap end
            if all then n = def.cap or 25 end
            if n == 0 then
                -- Keep a placeholder so the group heading can still be shown.
                local empty = {}
                for k, v in pairs(def) do empty[k] = v end
                empty.dynamic = nil
                empty.empty = true
                table.insert(out, empty)
            end
            for i = 1, n do
                local slot = {}
                for k, v in pairs(def) do slot[k] = v end
                slot.dynamic = nil
                if def.base == "innervate" and i == 1 then
                    slot.key = "innervate"
                else
                    slot.key = def.base .. i
                end
                slot.label = (n > 1) and (def.label .. " " .. i) or def.label
                table.insert(out, slot)
            end
        else
            table.insert(out, def)
        end
    end
    return out
end

-- Test mode uses its own assignment/tank tables so fake names never mix with
-- (or overwrite) the real saved assignments.
function RA.GetAssignmentStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testAssignments = RaidAssignmentsDB.testAssignments or {}
        return RaidAssignmentsDB.testAssignments
    end
    RaidAssignmentsDB.assignments = RaidAssignmentsDB.assignments or {}
    return RaidAssignmentsDB.assignments
end

-- Report selection: options are reported by default; unchecked ones are
-- stored in RaidAssignmentsDB.reportOff[key] = true.
function RA.IsReported(key)
    local off = RaidAssignmentsDB and RaidAssignmentsDB.reportOff
    return not (off and off[key])
end

function RA.SetReported(key, on)
    RaidAssignmentsDB.reportOff = RaidAssignmentsDB.reportOff or {}
    RaidAssignmentsDB.reportOff[key] = (not on) or nil
end

function RA.GetTankStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testRosterTanks = RaidAssignmentsDB.testRosterTanks or {}
        return RaidAssignmentsDB.testRosterTanks
    end
    RaidAssignmentsDB.rosterTanks = RaidAssignmentsDB.rosterTanks or {}
    return RaidAssignmentsDB.rosterTanks
end

function RA.ResetTankStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testRosterTanks = {}
    else
        RaidAssignmentsDB.rosterTanks = {}
    end
end

-- Fill the test-mode tables with fake picks for every field that can be
-- filled from the mock roster (all dynamic slots, targets, tanks).
function RA.SeedTestData()
    local roster = {}
    for i, m in ipairs(RA.MOCK_ROSTER) do roster[i] = { name = m.name, class = m.class } end
    RA.SortRosterByClassThenName(roster)

    local store = {}
    local targetCursor = 0
    local function NextTarget(assignee, targetClasses)
        local pool = RA.FilterRosterByClasses(roster, targetClasses)
        for _ = 1, #pool do
            targetCursor = targetCursor % #pool + 1
            if pool[targetCursor].name ~= assignee then
                return pool[targetCursor].name
            end
        end
    end

    -- Each player is used at most once per spell: used[group][name] = true.
    -- If a spell has more instances than eligible players, the extra
    -- instances are left unassigned.
    local auraCursor = 0
    local used = {}
    local function Pick(group, eligible)
        used[group] = used[group] or {}
        for _, m in ipairs(eligible) do
            if not used[group][m.name] then
                used[group][m.name] = true
                return m.name
            end
        end
    end

    for _, def in ipairs(RA.ExpandDefinitions(roster)) do
        local eligible = RA.FilterRosterByClasses(roster, def.classes)
        if #eligible > 0 and not def.empty then
            if def.combo then
                local priests = RA.FilterRosterByClasses(roster, { PRIEST = true })
                local shamans = RA.FilterRosterByClasses(roster, { SHAMAN = true })
                local entry = {}
                if #priests > 0 then entry.hymn = Pick("hymn_rs", priests) end
                if #shamans > 0 then entry.mtt = Pick("mtt", shamans) end
                if entry.hymn or entry.mtt then store[def.key] = entry end
            elseif def.multi then
                local entry = {}
                for _, slotKey in ipairs(def.slots or { "raider1", "raider2" }) do
                    entry[slotKey] = Pick("ragingspirits", eligible)
                end
                store[def.key] = entry
            else
                local group = def.base
                    or (def.key:match("^hymn_") and "hymn")
                    or (def.key:match("^rs_outdisp") and "rs_outdisp")
                    or (def.key:match("^rs_indisp") and "rs_indisp")
                    or (def.key:match("^pug_buff_") and "pug_buffs")
                    or def.key
                local name = Pick(group, eligible)
                if name then
                    local entry = { player = name }
                    if def.target then entry.target = NextTarget(name, def.targetClasses) end
                    if def.atype then
                        auraCursor = auraCursor % #RA.AURA_TYPES + 1
                        entry.atype = RA.AURA_TYPES[auraCursor]
                    end
                    store[def.key] = entry
                end
            end
        end
    end
    RaidAssignmentsDB.testAssignments = store
    RaidAssignmentsDB.testRosterTanks = {
        mt = "Boulderfist", ma = "Frostbyte", third = "Oakenshield",
        heal1 = "Duskfall", heal2 = "Lumina", heal3 = "Aegwynn",
        heal4 = "Emberlyn", heal5 = "Juniper", heal6 = "Starcaller",
    }
    local n = 0
    for _ in pairs(store) do n = n + 1 end
    RA.Log("INFO", "seeded test data: %d assignment entries, tanks and healers", n)
end

function RA.GetData(key)
    local store = RA.GetAssignmentStore()
    store[key] = store[key] or {}
    return store[key]
end

function RA.GetRosterTanks(roster)
    local rt = RA.GetTankStore()
    -- Older versions stored a class name here; it is now a player name.
    if rt.third == "Warrior" or rt.third == "Paladin" or rt.third == "Death Knight" or rt.third == "Druid" then
        rt.third = nil
    end
    -- A saved pick naming someone who is not in the group is kept in the data
    -- (it returns if that player rejoins) but is not shown or reported; an
    -- absent manual pick also no longer blocks /mt and /ma detection.
    local present = {}
    if RA.HasGroup() then
        for _, member in ipairs(roster or {}) do present[member.name] = true end
    end
    local function shown(name)
        if name and name ~= "" and present[name] then return name end
        return nil
    end
    local mt = shown(rt.mt) or RA.DetectRoleTank("MAINTANK", roster)
    local ma = shown(rt.ma) or RA.DetectRoleTank("MAINASSIST", roster)
    return mt, ma, shown(rt.third)
end

-- Drop saved picks (assignments, manual tanks/healers) that name players who
-- are not in the current group, e.g. left over from a previous group. Returns
-- the number of removed picks, or nil if the roster is not fully known yet
-- (the caller should retry). Test mode uses its own tables and is skipped.
function RA.PruneStaleNames()
    if RaidAssignmentsDB.testMode then return 0 end
    local expected = GetNumRaidMembers() or 0
    if expected == 0 then
        -- Never prune when not in a raid (or the raid is not known yet right
        -- after login): the "roster" would be just this player and every saved
        -- pick would be deleted.
        return 0
    end
    local roster = RA.GetRoster()
    if #roster < expected then return nil end
    local set = {}
    for _, member in ipairs(roster) do set[member.name] = true end

    local removed = 0
    local function PruneTable(t)
        for field, v in pairs(t) do
            if type(v) == "string" and field ~= "atype" and not set[v] then
                t[field] = nil
                removed = removed + 1
            end
        end
    end
    local store = RaidAssignmentsDB.assignments
    if type(store) == "table" then
        for key, val in pairs(store) do
            if type(val) == "table" then
                PruneTable(val)
                if next(val) == nil then store[key] = nil end
            end
        end
    end
    if type(RaidAssignmentsDB.rosterTanks) == "table" then
        PruneTable(RaidAssignmentsDB.rosterTanks)
    end
    if removed > 0 then
        RA.Log("INFO", "removed %d saved pick(s) naming players who are not in the current group", removed)
    end
    return removed
end

RA.currentRosterSet = {}
-- True when assignments are meaningful: in a raid, or in test mode. Outside a
-- raid nothing is shown or reported as assigned, because a player is always in
-- their own one-person roster and would otherwise look "present".
function RA.HasGroup()
    return RA.IsActive()
end

-- Rebuild the set of names that count as "in the group" for announcements.
function RA.RefreshRosterSet(roster)
    RA.currentRosterSet = {}
    if not RA.HasGroup() then return end
    for _, member in ipairs(roster or RA.GetRoster()) do
        RA.currentRosterSet[member.name] = true
    end
end

function RA.InRoster(name)
    return name and name ~= "" and RA.currentRosterSet[name] == true
end

function RA.FormatMultiAssignment(def)
    local data = RA.GetData(def.key)
    local slots = def.slots or { "raider1", "raider2" }
    local names = {}
    for _, slotKey in ipairs(slots) do
        local name = data[slotKey]
        if RA.InRoster(name) then
            table.insert(names, name)
        end
    end
    if #names == 0 then return nil end
    return def.label .. ": " .. table.concat(names, ", ")
end

function RA.FormatComboAssignment(def)
    local data = RA.GetData(def.key)
    local hymn = data.hymn
    local mtt = data.mtt
    local hasHymn = RA.InRoster(hymn)
    local hasMtt = RA.InRoster(mtt)
    if not hasHymn and not hasMtt then return nil end
    local parts = {}
    if hasHymn then table.insert(parts, "Hymn of Hope: " .. hymn) end
    if hasMtt then table.insert(parts, "Mana Tide: " .. mtt) end
    return def.label .. ": " .. table.concat(parts, " / ")
end

function RA.FormatAssignment(def)
    if def.combo then
        return RA.FormatComboAssignment(def)
    end
    if def.multi then
        return RA.FormatMultiAssignment(def)
    end
    local data = RA.GetData(def.key)
    local assignee = data.player
    -- Needs a target / type: not reported until both fields are populated.
    if not RA.AssignmentComplete(def, data) then return nil end
    local text = (def.reportLabel or def.label) .. ": " .. assignee
    if def.target then
        text = text .. " -> " .. data.target
    end
    if def.atype then
        text = text .. " (" .. data.atype .. ")"
    end
    return text
end

function RA.MakeAnnouncement()
    -- Build one chat line per assigned item so the report matches the
    -- structured multi-line layout (one chat message per line in WotLK).
    local messages = {}
    local currentTab = RA.UI.currentTab

    -- Saved picks are kept after a player leaves, so only report players who are
    -- in the group right now (tank lines included).
    local announceRoster = RA.GetRoster()
    RA.RefreshRosterSet(announceRoster)
    local function InGroup(name) return RA.InRoster(name) and name or nil end

    if currentTab == "ROSTER" then
        local mt, ma, third = RA.GetRosterTanks(announceRoster)
        mt, ma, third = InGroup(mt), InGroup(ma), InGroup(third)
        if mt and mt ~= "" then table.insert(messages, "Main Tank: " .. mt) end
        if ma and ma ~= "" then table.insert(messages, "Main Assist: " .. ma) end
        if third and third ~= "" then table.insert(messages, "Third Tank: " .. third) end
        if #messages > 0 then
            table.insert(messages, 1, "[RaidAssignments]")
        end
        return messages
    end

    if currentTab == "RS" then
        local mt, ma, third = RA.GetRosterTanks(announceRoster)
        mt, ma, third = InGroup(mt), InGroup(ma), InGroup(third)
        if mt and mt ~= "" and RA.IsReported("tank:RS:mt") then table.insert(messages, "Outside Main Tank: " .. mt) end
        if ma and ma ~= "" and RA.IsReported("tank:RS:ma") then table.insert(messages, "Outside Adds Tank: " .. ma) end
        if third and third ~= "" and RA.IsReported("tank:RS:third") then table.insert(messages, "Inside Tank: " .. third) end
    elseif currentTab == "ICC" then
        local mt, ma = RA.GetRosterTanks(announceRoster)
        mt, ma = InGroup(mt), InGroup(ma)
        if mt and mt ~= "" and RA.IsReported("tank:ICC:mt") then table.insert(messages, "Main Tank: " .. mt) end
        if ma and ma ~= "" and RA.IsReported("tank:ICC:ma") then table.insert(messages, "Main Assist: " .. ma) end
    end

    local pugPanel = RA.UI.pugPanel
    if currentTab == "PUG" and RA.IsReported("pug_loot") then
        -- Read the box itself so the report always matches what is typed.
        local boxText = pugPanel and pugPanel.edit and pugPanel.edit:GetText()
        local loot = RA.Trim(boxText or RaidAssignmentsDB.lootRules or "")
        if loot ~= "" then
            -- A pipe starts an escape code in chat and makes SendChatMessage fail.
            table.insert(messages, "Loot Rules: " .. (loot:gsub("|", "/")))
        end
    end

    if currentTab == "PUG" and RA.IsReported("pug_ms") and RA.MS.GetReportLines then
        for _, line in ipairs(RA.MS.GetReportLines()) do
            table.insert(messages, line)
        end
    end

    for _, def in ipairs(RA.ExpandDefinitions(announceRoster)) do
        if def.tab == currentTab and not def.empty and RA.IsReported(def.key) then
            local line = RA.FormatAssignment(def)
            if line then
                table.insert(messages, line)
            end
        end
    end

    if #messages > 0 then
        table.insert(messages, 1, "[RaidAssignments]")
    end
    return messages
end

-- True when `def` belongs to the report group (directly or via its parent).
local function DefInGroup(def, groupKey)
    if not def.group then return false end
    if def.group == groupKey then return true end
    local g = RA.GROUPS[def.group]
    return g and g.parent == groupKey or false
end

-- Lines for one report group (an ICC encounter, a General spell, ...). Only
-- options whose "include in report" box is checked are used, like the tab report.
function RA.MakeGroupAnnouncement(groupKey)
    local g = RA.GROUPS[groupKey]
    local messages = {}
    if not g then return messages end

    local announceRoster = RA.GetRoster()
    RA.RefreshRosterSet(announceRoster)

    if g.tanks == "RS" then
        local mt, ma, third = RA.GetRosterTanks(announceRoster)
        if RA.InRoster(mt) and RA.IsReported("tank:RS:mt") then table.insert(messages, "Outside Main Tank: " .. mt) end
        if RA.InRoster(ma) and RA.IsReported("tank:RS:ma") then table.insert(messages, "Outside Adds Tank: " .. ma) end
        if RA.InRoster(third) and RA.IsReported("tank:RS:third") then table.insert(messages, "Inside Tank: " .. third) end
    elseif g.tanks then
        local mt, ma = RA.GetRosterTanks(announceRoster)
        if RA.InRoster(mt) and RA.IsReported("tank:ICC:mt") then table.insert(messages, "Main Tank: " .. mt) end
        if RA.InRoster(ma) and RA.IsReported("tank:ICC:ma") then table.insert(messages, "Main Assist: " .. ma) end
    end

    for _, def in ipairs(RA.ExpandDefinitions(announceRoster)) do
        if DefInGroup(def, groupKey) and not def.empty and RA.IsReported(def.key) then
            local line = RA.FormatAssignment(def)
            if line then table.insert(messages, line) end
        end
    end

    if #messages > 0 and g.header then
        table.insert(messages, 1, "[RaidAssignments] " .. (g.reportName or g.label))
    end
    return messages
end

-- Why the bottom "Announce assignments" button is unavailable on a tab (nil = available).
function RA.AnnounceBlockedReason(tab)
    if tab == "ROSTER" then return "Not available on the Roster tab." end
    if tab == "ICC" then return "Not used on the ICC tab. Use the Post button next to each encounter instead." end
    return nil
end

-- Spam protection: 1-second shared cooldown between sends.
RA.SEND_COOLDOWN = 1          -- seconds
RA.LINE_WARNING_THRESHOLD = 10
RA.RAID_WARNING_HEADER = "[Check Raid Assignments In Chat]"

local cooldownEndsAt = 0
local cooldownButtons = {}
local cooldownFrame = CreateFrame("Frame")
cooldownFrame:Hide()

function RA.SendCooldownRemaining()
    local r = cooldownEndsAt - GetTime()
    return (r > 0) and r or 0
end

function RA.RegisterCooldownButton(button, label)
    table.insert(cooldownButtons, { button = button, label = label })
end

cooldownFrame:SetScript("OnUpdate", function(self)
    local r = RA.SendCooldownRemaining()
    if r > 0 then
        local text = "Wait " .. math.ceil(r) .. "s"
        for _, e in ipairs(cooldownButtons) do
            e.button:SetText(text)
            e.button:Disable()
        end
    else
        for _, e in ipairs(cooldownButtons) do
            e.button:SetText(e.button.raLabel or e.label)
            if RA.IsReadOnlyMode() or (e.button == RA.UI.announceButton and RA.AnnounceBlockedReason(RA.UI.currentTab)) then
                e.button:Disable()
            else
                e.button:Enable()
            end
        end
        self:Hide()
    end
end)

function RA.StartSendCooldown()
    cooldownEndsAt = GetTime() + RA.SEND_COOLDOWN
    cooldownFrame:Show()
    cooldownFrame:GetScript("OnUpdate")(cooldownFrame)
    RA.Log("DEBUG", "send cooldown started (%ds)", RA.SEND_COOLDOWN)
end

function RA.CooldownBlocked()
    local r = RA.SendCooldownRemaining()
    if r > 0 then
        RA.Notice(string.format("Please wait %d more second(s) before sending again.", math.ceil(r)))
        RA.Log("DEBUG", "send blocked by cooldown (%.1fs left)", r)
        return true
    end
    return false
end

-- Work out where a report may be sent. Only raids are supported: the leader or an
-- assistant may post (to /raid or /rw depending on the saved option);
-- otherwise returns nil and the reason so the caller can print locally.
function RA.ResolveChannel()
    if GetNumRaidMembers() > 0 then
        if RA.PlayerCanAnnounceInRaid() then
            if RaidAssignmentsDB.channel == "RW" then
                return "RAID_WARNING"
            end
            return "RAID"
        end
        return nil, "You are not raid leader or assistant (read-only mode)"
    end
    return nil, "You are not in a raid group"
end

-- Test mode and "cannot post" both end up in the local chat frame.
function RA.Deliver(messages)
    if RaidAssignmentsDB.testMode then
        for _, message in ipairs(messages) do
            DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00[Test]|r " .. message)
        end
        RA.Log("INFO", "test mode: printed %d line(s) locally", #messages)
        return
    end

    local channel, why = RA.ResolveChannel()
    if not channel then
        RA.Notice(why .. ", so the report is shown in your local chat only.")
        for _, message in ipairs(messages) do
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99[Local]|r " .. message)
        end
        RA.Log("WARN", "not sent to group (%s); printed %d line(s) locally", why, #messages)
        return
    end

    RA.Log("INFO", "sending %d line(s) to %s", #messages, channel)
    for i, message in ipairs(messages) do
        -- In /raid mode the "[RaidAssignments]" header still goes out as a raid
        -- warning; the rest of the report goes to normal raid chat.
        local lineChannel = channel
        if channel == "RAID" and message == "[RaidAssignments]" then
            lineChannel = "RAID_WARNING"
            message = RA.RAID_WARNING_HEADER
        end
        local ok, err = pcall(SendChatMessage, message, lineChannel)
        if ok then
            RA.Log("DEBUG", "sent [%s] %s", lineChannel, message)
        else
            RA.Log("ERROR", "SendChatMessage failed on line %d (%s): %s", i, lineChannel, tostring(err))
            RA.Notice("Failed to send line " .. i .. ": " .. tostring(err))
            break
        end
    end
end

function RA.SendAnnouncements()
    local blocked = RA.AnnounceBlockedReason(RA.UI.currentTab)
    if blocked then
        RA.Notice("Announce assignments: " .. blocked)
        return
    end
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can send reports to the raid.")
        return
    end
    if RA.CooldownBlocked() then return end

    local messages = RA.MakeAnnouncement()
    RA.Log("INFO", "announce requested on tab %s: %d line(s)", tostring(RA.UI.currentTab), #messages)
    if #messages == 0 then
        RA.Notice("Nothing is assigned and selected on this tab, so there is nothing to announce.")
        return
    end
    RA.StartSendCooldown()
    RA.Deliver(messages)
end

function RA.PostLootRules()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can post loot rules to the raid.")
        return
    end
    if RA.CooldownBlocked() then return end
    local text = RA.Trim(RaidAssignmentsDB.lootRules or "")
    if text == "" then
        RA.Notice("Enter some loot rules first.")
        return
    end
    -- A pipe starts an escape code in chat and makes SendChatMessage fail.
    text = (text:gsub("|", "/"))
    RA.Log("INFO", "post loot rules (%d chars)", #text)
    RA.StartSendCooldown()
    RA.Deliver({ "Loot Rules: " .. text })
end

-- The exact line Post Buff Assignments would send (also used for the button
-- preview). Returns the list of lines and the number of assigned buffs.
function RA.MakeBuffPostLines()
    local roster = RA.GetRoster()
    RA.RefreshRosterSet(roster)
    local parts = {}
    for _, def in ipairs(RA.definitions) do
        if def.key and def.key:match("^pug_buff_") then
            local name = RA.GetData(def.key).player
            if RA.InRoster(name) then
                table.insert(parts, (def.label:gsub("^Blessing of ", "")) .. ": " .. name)
            end
        end
    end
    if #parts == 0 then return {}, 0 end
    return { "Paladin Buffs: " .. table.concat(parts, " / ") }, #parts
end

function RA.PostBuffAssignments()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can post buff assignments to the raid.")
        return
    end
    if RA.CooldownBlocked() then return end
    local lines, assigned = RA.MakeBuffPostLines()
    if #lines == 0 then
        RA.Notice("Assign some Paladin buffs first.")
        return
    end
    RA.Log("INFO", "post paladin buffs (%d assigned)", assigned)
    RA.StartSendCooldown()
    RA.Deliver(lines)
end

function RA.PostGroup(groupKey)
    local g = RA.GROUPS[groupKey]
    if not g then return end
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can post assignments to the raid.")
        return
    end
    if RA.CooldownBlocked() then return end
    local lines = RA.MakeGroupAnnouncement(groupKey)
    if #lines == 0 then
        RA.Notice("Nothing is assigned and selected for " .. g.label .. ", so there is nothing to post.")
        return
    end
    RA.Log("INFO", "post group %s (%d line(s))", groupKey, #lines)
    RA.StartSendCooldown()
    RA.Deliver(lines)
end

-- The exact lines Post MS Changes would send (used for the button preview).
function RA.MakeMSPostLines()
    local roster = RA.GetRoster()
    RA.RefreshRosterSet(roster)
    return (RA.MS.GetReportLines and RA.MS.GetReportLines()) or {}
end

function RA.PostMSChanges()
    if RA.IsReadOnlyMode() then
        RA.ReadOnlyNotice("only raid leader or assistant can post MS changes to the raid.")
        return
    end
    if RA.CooldownBlocked() then return end

    local lines = RA.MakeMSPostLines()
    if #lines == 0 then
        RA.Notice("No accepted MS changes in the current roster to post.")
        return
    end

    RA.Log("INFO", "post MS changes (%d line(s))", #lines)
    RA.StartSendCooldown()
    RA.Deliver(lines)
end

-- Combat gate ---------------------------------------------------------------
-- Nothing that can wait runs during combat: addon messages (in and out), group
-- refreshes and PallyPower pushes are held and handled after combat instead.
-- RA.RunAfterCombat(key, fn, order) queues fn once per key (a later call with
-- the same key replaces the earlier one) and runs the queue in `order` (lower
-- first) a short moment after combat ends, so a quick re-pull keeps waiting.

local AFTER_COMBAT_DELAY = 2 -- seconds out of combat before held work runs
local afterCombat = {}       -- [key] = { fn = function, order = number }
local afterCombatFrame = CreateFrame("Frame")
afterCombatFrame:Hide()
local afterCombatWait = 0

function RA.InCombat()
    return (InCombatLockdown and InCombatLockdown()) and true or false
end

function RA.RunAfterCombat(key, fn, order)
    afterCombat[key] = { fn = fn, order = order or 50 }
    if not RA.InCombat() and not afterCombatFrame:IsShown() then
        -- Already out of combat (e.g. queued right at combat end): run soon.
        afterCombatWait = AFTER_COMBAT_DELAY
        afterCombatFrame:Show()
    end
end

local function FlushAfterCombat()
    local list = {}
    for key, item in pairs(afterCombat) do
        list[#list + 1] = { key = key, fn = item.fn, order = item.order }
        afterCombat[key] = nil
    end
    table.sort(list, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.key < b.key
    end)
    if #list > 0 then RA.Log("DEBUG", "combat ended: running %d held task(s)", #list) end
    for _, item in ipairs(list) do
        local ok, err = pcall(item.fn)
        if not ok then RA.Log("ERROR", "after-combat task %s failed: %s", tostring(item.key), tostring(err)) end
    end
end

afterCombatFrame:SetScript("OnUpdate", function(self, elapsed)
    if RA.InCombat() then self:Hide(); return end
    afterCombatWait = afterCombatWait - elapsed
    if afterCombatWait > 0 then return end
    self:Hide()
    FlushAfterCombat()
end)
afterCombatFrame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_DISABLED" then
        self:Hide() -- back in combat: keep holding
    elseif next(afterCombat) then
        afterCombatWait = AFTER_COMBAT_DELAY
        self:Show()
    end
end)
afterCombatFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
afterCombatFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
