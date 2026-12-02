-- RaidAssignments - World of Warcraft 3.3.5a (Interface 30300)
-- Standalone raid assignment manager for ICC (including Lich King) / Ruby Sanctum.

local ADDON = "RaidAssignments"
RaidAssignmentsDB = RaidAssignmentsDB or {}

local defaults = {
    assignments = {},
    rosterTanks = {
        mt = nil,
        ma = nil,
        third = nil,
    },
    activeTab = "ICC",
    testMode = false,
    lootRules = "",
    channel = "RAID",   -- "RAID" (/raid) or "RW" (/rw raid warning)
    debug = false,
    debugEcho = false,  -- also echo every debug line to the chat frame
    debugLog = {},
}

local function CopyDefaults(src, dst)
    if type(dst) ~= "table" then dst = {} end
    for k, v in pairs(src) do
        if type(v) == "table" then
            dst[k] = CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

local function Trim(s)
    return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function StripRealm(name)
    if not name or name == "" then return nil end
    return name:match("^[^-]+") or name
end

local function PlayerName(name)
    if not name or name == "" then return "" end
    return name
end

-- Debug logging: lines are kept in RaidAssignmentsDB.debugLog (ring buffer,
-- saved between sessions) while Debug is ON. Errors are always recorded.
local MAX_LOG_LINES = 300
local logHook -- set by the log window so it can refresh live
local function Log(level, fmt, ...)
    local db = RaidAssignmentsDB
    if not db then return end
    if not db.debug and level ~= "ERROR" then return end
    local args = {}
    for i = 1, select("#", ...) do args[i] = tostring((select(i, ...))) end
    local ok, msg = pcall(string.format, fmt, unpack(args))
    if not ok then msg = tostring(fmt) end
    local line = date("%H:%M:%S") .. " [" .. level .. "] " .. msg
    db.debugLog = db.debugLog or {}
    table.insert(db.debugLog, line)
    while #db.debugLog > MAX_LOG_LINES do table.remove(db.debugLog, 1) end
    if level == "ERROR" or (db.debug and db.debugEcho) then
        DEFAULT_CHAT_FRAME:AddMessage("|cff888888RA debug:|r " .. line)
    end
    if logHook then logHook() end
end

local MOCK_ROSTER = {
    {name="Aegwynn", class="PALADIN"}, {name="Boulderfist", class="WARRIOR"},
    {name="Cinder", class="MAGE"}, {name="Duskfall", class="PRIEST"},
    {name="Emberlyn", class="DRUID"}, {name="Frostbyte", class="DEATHKNIGHT"},
    {name="Glimmer", class="PALADIN"}, {name="Hawkeye", class="HUNTER"},
    {name="Ironhide", class="WARRIOR"}, {name="Juniper", class="SHAMAN"},
    {name="Kestrel", class="ROGUE"}, {name="Lumina", class="PRIEST"},
    {name="Moonwhisper", class="DRUID"}, {name="Nightfall", class="WARLOCK"},
    {name="Oakenshield", class="WARRIOR"}, {name="Pyrestorm", class="MAGE"},
    {name="Quickstep", class="ROGUE"}, {name="Rime", class="DEATHKNIGHT"},
    {name="Starcaller", class="SHAMAN"}, {name="Thorn", class="HUNTER"},
    {name="Uther", class="PALADIN"}, {name="Valoria", class="PALADIN"},
    {name="Windrunner", class="HUNTER"}, {name="Xandria", class="PRIEST"},
    {name="Ysera", class="DRUID"},
}

local TANK_CLASSES = { WARRIOR = true, PALADIN = true, DEATHKNIGHT = true, DRUID = true }
local DISPEL_CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = true }
local HEALER_CLASSES = { PRIEST = true, PALADIN = true, DRUID = true, SHAMAN = true }
local MAX_HEALERS = 6
local RAGING_SPIRITS_CLASSES = { ROGUE = true, HUNTER = true }

local function SortRosterByClassThenName(roster)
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

local function GetRoster()
    local roster = {}
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        for i, member in ipairs(MOCK_ROSTER) do
            roster[i] = { name = member.name, class = member.class }
        end
        return SortRosterByClassThenName(roster)
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name then
                name = StripRealm(name)
                table.insert(roster, { name = name, class = class })
            end
        end
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        table.insert(roster, { name = StripRealm(UnitName("player")), class = select(2, UnitClass("player")) })
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) then
                table.insert(roster, { name = StripRealm(UnitName(unit)), class = select(2, UnitClass(unit)) })
            end
        end
    elseif UnitName("player") then
        table.insert(roster, { name = StripRealm(UnitName("player")), class = select(2, UnitClass("player")) })
    end
    return SortRosterByClassThenName(roster)
end

local function FilterRosterByClasses(roster, allowedClasses)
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

local function DetectRoleTank(roleName, roster)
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
                local clean = StripRealm(name)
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

local function ClassColor(class)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function MakeButton(parent, text, width, height, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetText(text)
    b:SetWidth(width)
    b:SetHeight(height or 22)
    b:SetScript("OnClick", onClick)
    return b
end

local function MakeLabel(parent, text, x, y, size)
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
local function NameDropdownWidth()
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

local dropdownCounter = 0
local function MakeDropdown(parent, width, onChanged)
    width = NameDropdownWidth()
    -- UIDropDownMenuTemplate in WoW 3.3.5a derives child-region names from
    -- frame:GetName(), so dropdown frames must have unique global names.
    dropdownCounter = dropdownCounter + 1
    local dd = CreateFrame("Frame", "RaidAssignmentsDropdown" .. dropdownCounter, parent, "UIDropDownMenuTemplate")
    UIDropDownMenu_SetWidth(dd, width)
    UIDropDownMenu_SetText(dd, "— unassigned —")
    dd.value = nil
    dd.Refresh = function(self, selected, roster, includeNone)
        UIDropDownMenu_Initialize(self, function(frame, level)
            if includeNone then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "— unassigned —"
                info.value = nil
                info.func = function()
                    self.value = nil
                    UIDropDownMenu_SetText(self, "— unassigned —")
                    if onChanged then onChanged(nil) end
                end
                UIDropDownMenu_AddButton(info, level)
            end
            for _, member in ipairs(roster) do
                local info = UIDropDownMenu_CreateInfo()
                local r, g, b = ClassColor(member.class)
                local colorCode = string.format("%02x%02x%02x",
                    math.floor((r or 1) * 255 + 0.5),
                    math.floor((g or 1) * 255 + 0.5),
                    math.floor((b or 1) * 255 + 0.5))
                info.text = "|cff" .. colorCode .. (member.name or "Unknown") .. "|r"
                info.value = member.name
                info.func = function()
                    self.value = member.name
                    UIDropDownMenu_SetText(self, member.name)
                    if onChanged then onChanged(member.name) end
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        self.value = selected
        UIDropDownMenu_SetText(self, selected or "— unassigned —")
    end
    return dd
end

local definitions = {
    -- Dynamic entries: slot count = number of raiders of `class` in the roster,
    -- limited by `cap` (nil = uncapped). Slot 1 keeps the legacy saved key.
    { tab="GEN", title="General raid assignments", base="innervate", label="Innervate", dynamic=true, class="DRUID", cap=nil, target=true, classes={ DRUID = true } },
    { tab="GEN", title="General raid assignments", base="aura", label="Aura Mastery", dynamic=true, class="PALADIN", cap=4, classes={ PALADIN = true } },
    { tab="GEN", title="General raid assignments", base="dsac", label="Divine Sacrifice", dynamic=true, class="PALADIN", cap=3, classes={ PALADIN = true } },

    {
        tab="ICC",
        title="Lich King - Raging Spirits",
        key="rs_odd",
        label="Raging Spirits (1,3)",
        multi=true,
        slots={ "raider1", "raider2" },
        classes=RAGING_SPIRITS_CLASSES,
    },
    {
        tab="ICC",
        title="Lich King - Raging Spirits",
        key="rs_even",
        label="Raging Spirits (2,4)",
        multi=true,
        slots={ "raider3", "raider4" },
        classes=RAGING_SPIRITS_CLASSES,
    },
    { tab="ICC", title="Lich King - Transition phase", base="hymn", label="Hymn of Hope", dynamic=true, class="PRIEST", cap=3, classes={ PRIEST = true } },
    { tab="ICC", title="Lich King - Valkyrs", base="holywrath", label="Holy Wrath", dynamic=true, class="PALADIN", cap=4, classes={ PALADIN = true } },
    { tab="ICC", title="Lich King - End of transition", base="salvation", label="Hand of Salvation", dynamic=true, class="PALADIN", cap=5, target=true, classes={ PALADIN = true } },

    { tab="RS", title="Dispellers", key="rs_outdisp1", label="Outside Dispel Main", classes=DISPEL_CLASSES },
    { tab="RS", title="Dispellers", key="rs_outdisp2", label="Outside Dispel Backup", classes=DISPEL_CLASSES },
    { tab="RS", title="Dispellers", key="rs_indisp1", label="1st Dispel/Hand of Freedom", classes=DISPEL_CLASSES },
    { tab="RS", title="Dispellers", key="rs_indisp2", label="2nd Dispel/Hand of Freedom", classes=DISPEL_CLASSES },
    { tab="RS", title="Paladin Buffs", key="rs_jol", label="Inside Judgement of Light", classes={ PALADIN = true } },
}

local function CountClasses(roster)
    local counts = {}
    for _, member in ipairs(roster) do
        if member.class then counts[member.class] = (counts[member.class] or 0) + 1 end
    end
    return counts
end

-- Expand dynamic entries into concrete slot definitions for the given roster.
-- all=true expands every possible slot (used by "Clear this tab").
local function ExpandDefinitions(roster, all)
    local counts = CountClasses(roster or {})
    local out = {}
    for _, def in ipairs(definitions) do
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

local frame = CreateFrame("Frame", "RaidAssignmentsFrame", UIParent)
frame:SetWidth(690)
frame:SetHeight(520)
frame:SetPoint("CENTER")
frame:SetFrameStrata("DIALOG")
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
frame:Hide()

local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints()
bg:SetTexture(0, 0, 0, 0.88)
-- WoW 3.3.5a does not provide DialogBorderTemplate.
-- Use plain textures so this frame has no dependency on that template.
local borderTop = frame:CreateTexture(nil, "BORDER")
borderTop:SetPoint("TOPLEFT", 2, -2)
borderTop:SetPoint("TOPRIGHT", -2, -2)
borderTop:SetHeight(2)
borderTop:SetTexture(0.65, 0.55, 0.32, 1)

local borderBottom = frame:CreateTexture(nil, "BORDER")
borderBottom:SetPoint("BOTTOMLEFT", 2, 2)
borderBottom:SetPoint("BOTTOMRIGHT", -2, 2)
borderBottom:SetHeight(2)
borderBottom:SetTexture(0.65, 0.55, 0.32, 1)

local borderLeft = frame:CreateTexture(nil, "BORDER")
borderLeft:SetPoint("TOPLEFT", 2, -2)
borderLeft:SetPoint("BOTTOMLEFT", 2, 2)
borderLeft:SetWidth(2)
borderLeft:SetTexture(0.65, 0.55, 0.32, 1)

local borderRight = frame:CreateTexture(nil, "BORDER")
borderRight:SetPoint("TOPRIGHT", -2, -2)
borderRight:SetPoint("BOTTOMRIGHT", -2, 2)
borderRight:SetWidth(2)
borderRight:SetTexture(0.65, 0.55, 0.32, 1)

local title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
title:SetPoint("TOP", 0, -16)
local addonVersion = GetAddOnMetadata(ADDON, "Version")
title:SetText("RaidAssignments" .. (addonVersion and (" v" .. addonVersion) or ""))

-- "Made for" footer, centered under the bottom button row
local footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
footer:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6)
footer:SetText("Made for <SoulShatter> on Warmane: Icecrown.")

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local rosterText = MakeLabel(frame, "Roster: loading...", 18, -42)
local refresh = MakeButton(frame, "Refresh roster", 105, 22, function() end)
refresh:SetPoint("TOPRIGHT", -18, -37)
-- Test and Debug buttons live in the bottom row (anchored after the Log button).
local testButton = MakeButton(frame, "Test mode: OFF", 105, 26, function() end)
local debugButton = MakeButton(frame, "Debug: OFF", 85, 26, function() end)

local tabs = {}
local currentTab = "ICC"
local rows = {}
local scrollChild
local pugPanel

-- Test mode uses its own assignment/tank tables so fake names never mix with
-- (or overwrite) the real saved assignments.
local function GetAssignmentStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testAssignments = RaidAssignmentsDB.testAssignments or {}
        return RaidAssignmentsDB.testAssignments
    end
    RaidAssignmentsDB.assignments = RaidAssignmentsDB.assignments or {}
    return RaidAssignmentsDB.assignments
end

local function GetTankStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testRosterTanks = RaidAssignmentsDB.testRosterTanks or {}
        return RaidAssignmentsDB.testRosterTanks
    end
    RaidAssignmentsDB.rosterTanks = RaidAssignmentsDB.rosterTanks or {}
    return RaidAssignmentsDB.rosterTanks
end

local function ResetTankStore()
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testRosterTanks = {}
    else
        RaidAssignmentsDB.rosterTanks = {}
    end
end

-- Fill the test-mode tables with fake picks for every field that can be
-- filled from the mock roster (all dynamic slots, targets, tanks).
local function SeedTestData()
    local roster = {}
    for i, m in ipairs(MOCK_ROSTER) do roster[i] = { name = m.name, class = m.class } end
    SortRosterByClassThenName(roster)

    local store = {}
    local cursors = {}
    local targetCursor = 0
    local function NextTarget(assignee)
        for _ = 1, #roster do
            targetCursor = targetCursor % #roster + 1
            if roster[targetCursor].name ~= assignee then
                return roster[targetCursor].name
            end
        end
    end

    for _, def in ipairs(ExpandDefinitions(roster)) do
        local eligible = FilterRosterByClasses(roster, def.classes)
        if #eligible > 0 and not def.empty then
            local cur = cursors[def.classes] or 0
            if def.multi then
                local entry = {}
                for _, slotKey in ipairs(def.slots or { "raider1", "raider2" }) do
                    cur = cur % #eligible + 1
                    entry[slotKey] = eligible[cur].name
                end
                store[def.key] = entry
            else
                cur = cur % #eligible + 1
                local entry = { player = eligible[cur].name }
                if def.target then entry.target = NextTarget(entry.player) end
                store[def.key] = entry
            end
            cursors[def.classes] = cur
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
    Log("INFO", "seeded test data: %d assignment entries, tanks and healers", n)
end

local function GetData(key)
    local store = GetAssignmentStore()
    store[key] = store[key] or {}
    return store[key]
end

local function GetRosterTanks(roster)
    local rt = GetTankStore()
    -- Older versions stored a class name here; it is now a player name.
    if rt.third == "Warrior" or rt.third == "Paladin" or rt.third == "Death Knight" or rt.third == "Druid" then
        rt.third = nil
    end
    local mt = rt.mt or DetectRoleTank("MAINTANK", roster)
    local ma = rt.ma or DetectRoleTank("MAINASSIST", roster)
    return mt, ma, rt.third
end

local currentRosterSet = {}
local function InRoster(name)
    return name and name ~= "" and currentRosterSet[name] == true
end

local function FormatMultiAssignment(def)
    local data = GetData(def.key)
    local slots = def.slots or { "raider1", "raider2" }
    local names = {}
    for _, slotKey in ipairs(slots) do
        local name = data[slotKey]
        if InRoster(name) then
            table.insert(names, name)
        end
    end
    if #names == 0 then return nil end
    return def.label .. ": " .. table.concat(names, ", ")
end

local function FormatAssignment(def)
    if def.multi then
        return FormatMultiAssignment(def)
    end
    local data = GetData(def.key)
    local assignee = data.player
    if not InRoster(assignee) then return nil end
    local text = def.label .. ": " .. assignee
    if def.target and InRoster(data.target) then
        text = text .. " -> " .. data.target
    end
    return text
end

local function MakeAnnouncement()
    -- Build one chat line per assigned item so the report matches the
    -- structured multi-line layout (one chat message per line in WotLK).
    local messages = {}

    if currentTab == "ROSTER" then
        local roster = GetRoster()
        local mt, ma, third = GetRosterTanks(roster)
        if mt and mt ~= "" then table.insert(messages, "Main Tank: " .. mt) end
        if ma and ma ~= "" then table.insert(messages, "Main Assist: " .. ma) end
        if third and third ~= "" then table.insert(messages, "Third Tank: " .. third) end
        if #messages > 0 then
            table.insert(messages, 1, "[RaidAssignments]")
        end
        return messages
    end

    if currentTab == "RS" then
        local mt, ma, third = GetRosterTanks(GetRoster())
        if mt and mt ~= "" then table.insert(messages, "Outside Main Tank: " .. mt) end
        if ma and ma ~= "" then table.insert(messages, "Outside Adds Tank: " .. ma) end
        if third and third ~= "" then table.insert(messages, "Inside Tank: " .. third) end
    elseif currentTab == "ICC" then
        local mt, ma = GetRosterTanks(GetRoster())
        if mt and mt ~= "" then table.insert(messages, "Main Tank: " .. mt) end
        if ma and ma ~= "" then table.insert(messages, "Main Assist: " .. ma) end
    end

    local announceRoster = GetRoster()
    currentRosterSet = {}
    for _, member in ipairs(announceRoster) do currentRosterSet[member.name] = true end

    for _, def in ipairs(ExpandDefinitions(announceRoster)) do
        if def.tab == currentTab and not def.empty then
            local line = FormatAssignment(def)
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

-- UnitIsRaidLeader/UnitIsRaidOfficer do not exist in 3.3.5a; read our own
-- rank from the raid roster instead (2 = leader, 1 = assistant).
local function PlayerCanAnnounceInRaid()
    local me = UnitName("player")
    for i = 1, GetNumRaidMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and StripRealm(name) == me then
            return (rank or 0) >= 1
        end
    end
    return false
end

local function Notice(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RaidAssignments:|r " .. text)
end

-- Spam protection: after a send, the send buttons are disabled for a short
-- cooldown (shared, so alternating buttons cannot bypass it).
local SEND_COOLDOWN = 5          -- seconds
local LINE_WARNING_THRESHOLD = 10
local cooldownEndsAt = 0
local cooldownButtons = {}
local cooldownFrame = CreateFrame("Frame")
cooldownFrame:Hide()

local function SendCooldownRemaining()
    local r = cooldownEndsAt - GetTime()
    return (r > 0) and r or 0
end

local function RegisterCooldownButton(button, label)
    table.insert(cooldownButtons, { button = button, label = label })
end

cooldownFrame:SetScript("OnUpdate", function(self)
    local r = SendCooldownRemaining()
    if r > 0 then
        local text = "Wait " .. math.ceil(r) .. "s"
        for _, e in ipairs(cooldownButtons) do
            e.button:SetText(text)
            e.button:Disable()
        end
    else
        for _, e in ipairs(cooldownButtons) do
            e.button:SetText(e.label)
            e.button:Enable()
        end
        self:Hide()
    end
end)

local function StartSendCooldown()
    cooldownEndsAt = GetTime() + SEND_COOLDOWN
    cooldownFrame:Show()
    cooldownFrame:GetScript("OnUpdate")(cooldownFrame)
    Log("DEBUG", "send cooldown started (%ds)", SEND_COOLDOWN)
end

local function CooldownBlocked()
    local r = SendCooldownRemaining()
    if r > 0 then
        Notice(string.format("Please wait %d more second(s) before sending again.", math.ceil(r)))
        Log("DEBUG", "send blocked by cooldown (%.1fs left)", r)
        return true
    end
    return false
end

-- Work out where a report may be sent. In a raid, only the leader or an
-- assistant may post (to /raid or /rw depending on the saved option);
-- otherwise returns nil and the reason so the caller can print locally.
local function ResolveChannel()
    if GetNumRaidMembers() > 0 then
        if PlayerCanAnnounceInRaid() then
            if RaidAssignmentsDB.channel == "RW" then
                return "RAID_WARNING"
            end
            return "RAID"
        end
        return nil, "You are not raid leader or assistant"
    elseif GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return nil, "You are not in a group"
end

-- Test mode and "cannot post" both end up in the local chat frame.
local function Deliver(messages)
    if RaidAssignmentsDB.testMode then
        for _, message in ipairs(messages) do
            DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00[Test]|r " .. message)
        end
        Log("INFO", "test mode: printed %d line(s) locally", #messages)
        return
    end

    local channel, why = ResolveChannel()
    if not channel then
        Notice(why .. ", so the report is shown in your local chat only.")
        for _, message in ipairs(messages) do
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99[Local]|r " .. message)
        end
        Log("WARN", "not sent to group (%s); printed %d line(s) locally", why, #messages)
        return
    end

    Log("INFO", "sending %d line(s) to %s", #messages, channel)
    for i, message in ipairs(messages) do
        local ok, err = pcall(SendChatMessage, message, channel)
        if ok then
            Log("DEBUG", "sent [%s] %s", channel, message)
        else
            Log("ERROR", "SendChatMessage failed on line %d (%s): %s", i, channel, tostring(err))
            Notice("Failed to send line " .. i .. ": " .. tostring(err))
            break
        end
    end
end

local function SendAnnouncements()
    if currentTab == "PUG" then
        Notice("Use the Post Loot Rules button on the Pug Tools tab.")
        return
    end
    if CooldownBlocked() then return end

    local messages = MakeAnnouncement()
    Log("INFO", "announce requested on tab %s: %d line(s)", currentTab, #messages)
    if #messages == 0 then
        Notice("Nothing has been assigned on this tab, so there is nothing to announce.")
        return
    end
    StartSendCooldown()
    Deliver(messages)
end

local function PostLootRules()
    if CooldownBlocked() then return end
    local text = Trim(RaidAssignmentsDB.lootRules or "")
    if text == "" then
        Notice("Enter some loot rules first.")
        return
    end
    -- A pipe starts an escape code in chat and makes SendChatMessage fail.
    text = (text:gsub("|", "/"))
    Log("INFO", "post loot rules (%d chars)", #text)
    StartSendCooldown()
    Deliver({ "Loot Rules: " .. text })
end

local function BuildRosterTab(roster, y)
    local rt = GetTankStore()
    local mtValue, maValue, thirdValue = GetRosterTanks(roster)
    local tankRoster = FilterRosterByClasses(roster, TANK_CLASSES)

    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Raid Tanks")
    table.insert(rows, section)
    y = y - 22

    local hint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", 14, y)
    hint:SetWidth(560)
    hint:SetJustifyH("LEFT")
    hint:SetText("Ruby Sanctum: Main Tank = outside tank, Main Assist = outside adds tank, Third Tank = inside tank.")
    table.insert(rows, hint)
    y = y - 22

    local tankRows = {
        { label = "Main Tank (/mt)",   selected = mtValue,    onChanged = function(value) rt.mt = value; Log("DEBUG", "roster tank mt = %s", value) end },
        { label = "Main Assist (/ma)", selected = maValue,    onChanged = function(value) rt.ma = value; Log("DEBUG", "roster tank ma = %s", value) end },
        { label = "Third Tank",        selected = thirdValue, onChanged = function(value) rt.third = value; Log("DEBUG", "roster tank third = %s", value) end },
    }

    for _, item in ipairs(tankRows) do
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(26)

        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 4, 0)
        label:SetWidth(130)
        label:SetJustifyH("LEFT")
        label:SetText(item.label)

        local dd = MakeDropdown(rowFrame, 155, item.onChanged)
        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
        dd:Refresh(item.selected, tankRoster, true)

        table.insert(rows, rowFrame)
        y = y - 27
    end

    -- Healer selection (up to 6). Not used for anything yet.
    y = y - 8
    local healerSection = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    healerSection:SetPoint("TOPLEFT", 12, y)
    healerSection:SetText("Healers")
    table.insert(rows, healerSection)
    y = y - 22

    local healerHint = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    healerHint:SetPoint("TOPLEFT", 14, y)
    healerHint:SetWidth(560)
    healerHint:SetJustifyH("LEFT")
    healerHint:SetText("Select up to 6 healers (Priest, Paladin, Druid, Shaman). Not used for anything yet.")
    table.insert(rows, healerHint)
    y = y - 22

    local healerRoster = FilterRosterByClasses(roster, HEALER_CLASSES)
    for i = 1, MAX_HEALERS do
        local key = "heal" .. i
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(26)

        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 4, 0)
        label:SetWidth(130)
        label:SetJustifyH("LEFT")
        label:SetText("Healer " .. i)

        local dd = MakeDropdown(rowFrame, 155, function(value) rt[key] = value; Log("DEBUG", "roster %s = %s", key, value) end)
        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
        dd:Refresh(rt[key], healerRoster, true)

        table.insert(rows, rowFrame)
        y = y - 27
    end

    return y
end

local function BuildTankSummary(y, lines)
    -- Read-only view of the tanks chosen on the Roster tab (used by Ruby Sanctum).
    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Tanks (set on Roster tab)")
    table.insert(rows, section)
    y = y - 22
    for _, item in ipairs(lines) do
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(18)
        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 4, 0)
        label:SetWidth(195)
        label:SetJustifyH("LEFT")
        label:SetText(item[1])
        local value = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        value:SetPoint("LEFT", label, "RIGHT", 6, 0)
        value:SetText(item[2] and item[2] ~= "" and item[2] or "|cff888888— not set —|r")
        table.insert(rows, rowFrame)
        y = y - 19
    end
    return y - 4
end

local function BuildRows()
    for _, row in ipairs(rows) do
        row:Hide()
        -- A nil parent is invalid for FontStrings/Textures in 3.3.5a.
        -- Reparent to UIParent so old controls can be discarded safely.
        row:SetParent(UIParent)
    end
    rows = {}
    local roster = GetRoster()
    Log("DEBUG", "BuildRows tab=%s roster=%d test=%s", currentTab, #roster, RaidAssignmentsDB.testMode and "on" or "off")
    rosterText:SetText((RaidAssignmentsDB.testMode and "|cffffcc00TEST ROSTER: |r" or "Roster: ") .. #roster .. " players")
    local y = -4
    if pugPanel then pugPanel:Hide() end

    if currentTab == "PUG" then
        if pugPanel then
            pugPanel.edit:SetText(RaidAssignmentsDB.lootRules or "")
            pugPanel.edit:SetCursorPosition(0)
            pugPanel:Show()
        end
        scrollChild:SetHeight(180)
        return
    end

    if currentTab == "ROSTER" then
        y = BuildRosterTab(roster, y)
        scrollChild:SetHeight(math.max(1, -y + 10))
        return
    end

    if currentTab == "RS" then
        local mt, ma, third = GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Outside Main Tank", mt },
            { "Outside Adds Tank", ma },
            { "Inside Tank", third },
        })
    elseif currentTab == "ICC" then
        local mt, ma = GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Main Tank", mt },
            { "Main Assist", ma },
        })
    end

    local lastTitle = nil
    local expanded = ExpandDefinitions(roster)
    local groupHasRows, groupNoted = {}, {}
    for _, def in ipairs(expanded) do
        if def.tab == currentTab and not def.empty then groupHasRows[def.title] = true end
    end
    for _, def in ipairs(expanded) do
        if def.tab == currentTab then
            if def.title ~= lastTitle then
                if lastTitle then y = y - 6 end
                local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                section:SetPoint("TOPLEFT", 12, y)
                section:SetText(def.title)
                table.insert(rows, section)
                y = y - 22
                lastTitle = def.title
            end
            if def.empty then
                -- No raiders of the needed class: keep the heading, add a note.
                if not groupHasRows[def.title] and not groupNoted[def.title] then
                    groupNoted[def.title] = true
                    local note = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
                    note:SetPoint("TOPLEFT", 14, y)
                    note:SetText("No eligible raiders in the raid.")
                    table.insert(rows, note)
                    y = y - 18
                end
            else
            local rowFrame = CreateFrame("Frame", nil, scrollChild)
            rowFrame:SetPoint("TOPLEFT", 8, y)
            rowFrame:SetWidth(620)
            rowFrame:SetHeight(26)
            local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            label:SetPoint("LEFT", 4, 0)
            label:SetWidth(195)
            label:SetJustifyH("LEFT")
            label:SetText(def.label)
            local data = GetData(def.key)
            local eligibleRoster = FilterRosterByClasses(roster, def.classes)

            if def.multi then
                local slots = def.slots or { "raider1", "raider2" }
                local prevDD = nil
                for idx, slotKey in ipairs(slots) do
                    local dd = MakeDropdown(rowFrame, 118, function(value)
                        data[slotKey] = value; Log("DEBUG", "%s.%s = %s", def.key, slotKey, value)
                    end)
                    if idx == 1 then
                        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
                    else
                        dd:SetPoint("LEFT", prevDD, "RIGHT", -14, 0)
                    end
                    dd:Refresh(data[slotKey], eligibleRoster, true)
                    prevDD = dd
                end
            else
                local playerDD = MakeDropdown(rowFrame, 125, function(value)
                    data.player = value; Log("DEBUG", "%s.player = %s", def.key, value)
                end)
                playerDD:SetPoint("LEFT", label, "RIGHT", -4, -2)
                playerDD:Refresh(data.player, eligibleRoster, true)
                if def.target then
                    local targetLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    targetLabel:SetPoint("LEFT", playerDD, "RIGHT", -4, 2)
                    targetLabel:SetText("Target")
                    local eligibleTargets = FilterRosterByClasses(roster, def.targetClasses)
                    local targetDD = MakeDropdown(rowFrame, 125, function(value)
                        data.target = value; Log("DEBUG", "%s.target = %s", def.key, value)
                    end)
                    targetDD:SetPoint("LEFT", targetLabel, "RIGHT", -10, -2)
                    targetDD:Refresh(data.target, eligibleTargets, true)
                    rowFrame.targetDD = targetDD
                end
            end

            table.insert(rows, rowFrame)
            y = y - 25
            end
        end
    end
    scrollChild:SetHeight(math.max(1, -y + 10))
end

local function SetTab(tab)
    currentTab = tab
    RaidAssignmentsDB.activeTab = tab
    Log("DEBUG", "switched to tab %s", tab)
    for name, button in pairs(tabs) do
        if name == tab then
            button:LockHighlight()
        else
            button:UnlockHighlight()
        end
    end
    BuildRows()
end

local tabNames = { "ROSTER", "GEN", "ICC", "RS", "PUG" }
local tabLabels = { ROSTER = "Roster", GEN = "General", ICC = "ICC", RS = "RS", PUG = "Pug Tools" }
for i, name in ipairs(tabNames) do
    -- CharacterFrameTabButtonTemplate in WoW 3.3.5a expects a globally
    -- named button; its OnShow handler derives the tabName from GetName().
    local b = CreateFrame("Button", "RaidAssignmentsTab" .. name, frame, "CharacterFrameTabButtonTemplate")
    b:SetID(i)
    b:SetText(tabLabels[name] or name)
    b:SetHeight(24)
    if i == 1 then
        b:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -64)
    else
        -- Chain to the previous tab; -16 overlaps the template's transparent
        -- edge padding so the tabs sit flush against each other.
        b:SetPoint("LEFT", tabs[tabNames[i-1]], "RIGHT", -16, 0)
    end
    b:SetScript("OnClick", function() SetTab(name) end)
    tabs[name] = b
end

local scroll = CreateFrame("ScrollFrame", "RaidAssignmentsScrollFrame", frame, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -96)
scroll:SetPoint("BOTTOMRIGHT", -34, 52)
scrollChild = CreateFrame("Frame", nil, scroll)
scrollChild:SetWidth(620)
scrollChild:SetHeight(1)
scroll:SetScrollChild(scrollChild)

-- Pug Tools panel: created once and shown only on the PUG tab.
pugPanel = CreateFrame("Frame", nil, scrollChild)
pugPanel:SetPoint("TOPLEFT", 0, 0)
pugPanel:SetWidth(620)
pugPanel:SetHeight(180)
pugPanel:Hide()

local lootHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
lootHeading:SetPoint("TOPLEFT", 12, -4)
lootHeading:SetText("Loot")

local lootLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
lootLabel:SetPoint("TOPLEFT", 14, -30)
lootLabel:SetText("Edit Loot Rules:")

local lootEdit = CreateFrame("EditBox", "RaidAssignmentsLootRulesEdit", pugPanel, "InputBoxTemplate")
lootEdit:SetPoint("TOPLEFT", 20, -50)
lootEdit:SetWidth(400)
lootEdit:SetHeight(22)
lootEdit:SetAutoFocus(false)
lootEdit:SetMaxLetters(240)
lootEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
lootEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
lootEdit:SetScript("OnTextChanged", function(self, userInput)
    if userInput then RaidAssignmentsDB.lootRules = self:GetText() end
end)
pugPanel.edit = lootEdit

local lootPost = MakeButton(pugPanel, "Post Loot Rules", 130, 24, function()
    RaidAssignmentsDB.lootRules = lootEdit:GetText()
    PostLootRules()
end)
lootPost:SetPoint("LEFT", lootEdit, "RIGHT", 10, 0)
RegisterCooldownButton(lootPost, "Post Loot Rules")

local toolsHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
toolsHeading:SetPoint("TOPLEFT", 12, -96)
toolsHeading:SetText("Other tools")

local mainSpec = MakeButton(pugPanel, "Main Spec Changes", 150, 24, function() end)
mainSpec:SetPoint("TOPLEFT", 16, -122)
mainSpec:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Main Spec Changes", 1, 1, 1)
    GameTooltip:AddLine("This is a mock button and is still being developed.", nil, nil, nil, true)
    GameTooltip:Show()
end)
mainSpec:SetScript("OnLeave", function() GameTooltip:Hide() end)

local announce = MakeButton(frame, "Announce assignments", 150, 26, SendAnnouncements)
announce:SetPoint("BOTTOMLEFT", 18, 18)
RegisterCooldownButton(announce, "Announce assignments")
announce:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Announce assignments", 1, 1, 1)
    if currentTab == "PUG" then
        GameTooltip:AddLine("Not used on this tab. Use Post Loot Rules instead.", nil, nil, nil, true)
    else
        local preview = MakeAnnouncement()
        local count = #preview
        GameTooltip:AddLine("Posts this tab's assignments to chat (" .. count .. " line" .. (count == 1 and "" or "s") .. ").", nil, nil, nil, true)
        if count > 0 then
            -- Preview exactly what will be sent, one chat line per tooltip line.
            local PREVIEW_MAX = 15
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Preview:", 1, 0.82, 0)
            for i = 1, math.min(count, PREVIEW_MAX) do
                -- Double any pipes so the tooltip doesn't read them as escape codes.
                GameTooltip:AddLine((preview[i]:gsub("|", "||")), 0.9, 0.9, 0.9, true)
            end
            if count > PREVIEW_MAX then
                GameTooltip:AddLine("... and " .. (count - PREVIEW_MAX) .. " more", 0.6, 0.6, 0.6)
            end
        else
            GameTooltip:AddLine("Nothing is assigned on this tab yet.", 0.7, 0.7, 0.7, true)
        end
        if count > LINE_WARNING_THRESHOLD then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("WARNING: this will send " .. count .. " lines to chat (more than " .. LINE_WARNING_THRESHOLD .. "). Sending many lines at once can trigger chat spam protection or get you silenced.", 1, 0.2, 0.2, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Buttons that send to chat have a " .. SEND_COOLDOWN .. " second cooldown.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end)
announce:SetScript("OnLeave", function() GameTooltip:Hide() end)
local clear = MakeButton(frame, "Clear this tab", 100, 26, function()
    Log("INFO", "clear tab %s", currentTab)
    if currentTab == "PUG" then
        RaidAssignmentsDB.lootRules = ""
        BuildRows()
        return
    end
    if currentTab == "ROSTER" then
        ResetTankStore()
        BuildRows()
        return
    end
    for _, def in ipairs(ExpandDefinitions(GetRoster(), true)) do
        if def.tab == currentTab then
            if def.multi then
                GetAssignmentStore()[def.key] = {}
            else
                GetAssignmentStore()[def.key] = {}
            end
        end
    end
    BuildRows()
end)
clear:SetPoint("LEFT", announce, "RIGHT", 8, 0)
clear:SetScript("OnEnter", function(self)
    if currentTab ~= "ROSTER" then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Clear this tab", 1, 1, 1)
    GameTooltip:AddLine("Clears manually selected tanks and healers. Tanks assigned in the raid with /mt (Main Tank) and /ma (Main Assist) will not be reset and will be picked up again automatically.", nil, nil, nil, true)
    GameTooltip:Show()
end)
clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

local channelButton = MakeButton(frame, "Send to: /raid", 120, 26, function() end)
channelButton:SetPoint("LEFT", clear, "RIGHT", 8, 0)
local function UpdateChannelButton()
    channelButton:SetText(RaidAssignmentsDB.channel == "RW" and "Send to: /rw" or "Send to: /raid")
end
local function SetChannel(value)
    RaidAssignmentsDB.channel = (value == "RW") and "RW" or "RAID"
    UpdateChannelButton()
    Log("INFO", "announce channel set to %s", RaidAssignmentsDB.channel)
end
channelButton:SetScript("OnClick", function()
    SetChannel(RaidAssignmentsDB.channel == "RW" and "RAID" or "RW")
end)
channelButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Announcement channel", 1, 1, 1)
    GameTooltip:AddLine("Click to switch between /raid and /rw (raid warning). Posting to the raid requires raid leader or assistant; otherwise the report is printed to your local chat only. Parties always use /party.", nil, nil, nil, true)
    GameTooltip:Show()
end)
channelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

local ShowLogWindow -- defined below
local logButton = MakeButton(frame, "Log", 45, 26, function() ShowLogWindow() end)
logButton:SetPoint("BOTTOMRIGHT", -18, 18)
debugButton:SetPoint("RIGHT", logButton, "LEFT", -6, 0)
testButton:SetPoint("RIGHT", debugButton, "LEFT", -6, 0)

refresh:SetScript("OnClick", function() BuildRows() end)
local function UpdateTestButton()
    if RaidAssignmentsDB.testMode then
        testButton:SetText("Test mode: ON")
    else
        testButton:SetText("Test mode: OFF")
    end
end
local function ToggleTestMode()
    RaidAssignmentsDB.testMode = not RaidAssignmentsDB.testMode
    if RaidAssignmentsDB.testMode then SeedTestData() end
    UpdateTestButton()
    BuildRows()
    Log("INFO", "test mode %s", RaidAssignmentsDB.testMode and "ON" or "OFF")
    if RaidAssignmentsDB.testMode then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00RaidAssignments: Test mode enabled. Mock roster loaded; announcements print to local chat only.|r")
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00RaidAssignments: Test mode disabled. Live group roster and chat announcements restored.|r")
    end
end
testButton:SetScript("OnClick", ToggleTestMode)

local function UpdateDebugButton()
    debugButton:SetText(RaidAssignmentsDB.debug and "Debug: ON" or "Debug: OFF")
end
local function SetDebug(on)
    if not on then Log("INFO", "debug logging disabled") end
    RaidAssignmentsDB.debug = on and true or false
    if on then Log("INFO", "debug logging enabled") end
    UpdateDebugButton()
    Notice("Debug logging " .. (on and "ON" or "OFF") .. ". Use /ras log or the Log button to view it.")
end
debugButton:SetScript("OnClick", function() SetDebug(not RaidAssignmentsDB.debug) end)
debugButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Debug logging", 1, 1, 1)
    GameTooltip:AddLine("Records what the addon does (tab changes, selections, announcements, send failures) in a log you can open with the Log button. Errors are always recorded.", nil, nil, nil, true)
    GameTooltip:Show()
end)
debugButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- Scrollable, selectable log viewer.
local logFrame
local function RefreshLogWindow()
    if not logFrame then return end
    local lines = RaidAssignmentsDB.debugLog or {}
    local text = (#lines > 0) and table.concat(lines, "\n") or "(log is empty - turn Debug ON and use the addon)"
    logFrame.edit:SetText(text)
    logFrame.edit:SetHeight(math.max(250, (#lines + 1) * 14 + 20))
    logFrame.pendingScroll = true
end
function ShowLogWindow()
    if not logFrame then
        logFrame = CreateFrame("Frame", "RaidAssignmentsLogFrame", UIParent)
        logFrame:SetWidth(580)
        logFrame:SetHeight(380)
        logFrame:SetPoint("CENTER", 40, -20)
        logFrame:SetFrameStrata("FULLSCREEN_DIALOG")
        logFrame:SetBackdrop({
            bgFile = "Interface/Tooltips/UI-Tooltip-Background",
            edgeFile = "Interface/Tooltips/UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        logFrame:SetBackdropColor(0, 0, 0, 0.95)
        logFrame:EnableMouse(true)
        logFrame:SetMovable(true)
        logFrame:RegisterForDrag("LeftButton")
        logFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        logFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        local heading = logFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments debug log")
        local closeX = CreateFrame("Button", nil, logFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)
        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsLogScrollFrame", logFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -44)
        sf:SetPoint("BOTTOMRIGHT", -34, 48)
        local edit = CreateFrame("EditBox", nil, sf)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(520)
        edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sf:SetScrollChild(edit)
        logFrame.edit = edit
        logFrame.scroll = sf
        local clearLog = MakeButton(logFrame, "Clear log", 90, 24, function()
            RaidAssignmentsDB.debugLog = {}
            RefreshLogWindow()
        end)
        clearLog:SetPoint("BOTTOMLEFT", 16, 14)
        local closeLog = MakeButton(logFrame, "Close", 80, 24, function() logFrame:Hide() end)
        closeLog:SetPoint("BOTTOMRIGHT", -16, 14)
        local hint = logFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hint:SetPoint("LEFT", clearLog, "RIGHT", 12, 0)
        hint:SetText("Click in the text and press Ctrl+A / Ctrl+C to copy.")
        -- Scroll to the newest line once the scroll range has updated.
        logFrame:SetScript("OnUpdate", function(self)
            if self.pendingScroll then
                self.pendingScroll = false
                self.scroll:SetVerticalScroll(self.scroll:GetVerticalScrollRange())
            end
        end)
        logHook = function()
            if logFrame:IsShown() then RefreshLogWindow() end
        end
    end
    RefreshLogWindow()
    logFrame:Show()
end

local function Toggle()
    if frame:IsShown() then frame:Hide() else
        BuildRows()
        frame:Show()
    end
end
 
-- SavedVariables are normally initialized by ADDON_LOADED; this fallback
-- also protects early slash-command use on clients with unusual load order.
RaidAssignmentsDB = CopyDefaults(defaults, RaidAssignmentsDB)
currentTab = RaidAssignmentsDB.activeTab or currentTab
if currentTab == "LK" then currentTab = "ICC" end

-- Use the long, addon-specific command as the primary entry point. /ras is
-- retained as a convenience alias, but may be claimed by another addon.
SLASH_RAIDASSIGNMENTS1 = "/raidassignments"
SLASH_RAIDASSIGNMENTS2 = "/raidassign"
SLASH_RAIDASSIGNMENTS3 = "/ras"
SlashCmdList["RAIDASSIGNMENTS"] = function(msg)
    if not RaidAssignmentsDB then
        RaidAssignmentsDB = CopyDefaults(defaults, {})
    end
    msg = string.lower(Trim(msg))
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    if cmd == "test" then
        ToggleTestMode()
    elseif cmd == "debug" then
        if arg == "echo" then
            RaidAssignmentsDB.debugEcho = not RaidAssignmentsDB.debugEcho
            Notice("Debug echo to chat " .. (RaidAssignmentsDB.debugEcho and "ON." or "OFF."))
        elseif arg == "on" then
            SetDebug(true)
        elseif arg == "off" then
            SetDebug(false)
        else
            SetDebug(not RaidAssignmentsDB.debug)
        end
    elseif cmd == "log" then
        if arg == "clear" then
            RaidAssignmentsDB.debugLog = {}
            RefreshLogWindow()
            Notice("Debug log cleared.")
        else
            ShowLogWindow()
        end
    elseif cmd == "channel" then
        if arg == "raid" then
            SetChannel("RAID")
        elseif arg == "rw" then
            SetChannel("RW")
        end
        Notice("Announcements go to " .. (RaidAssignmentsDB.channel == "RW" and "/rw (raid warning)" or "/raid") .. " (raid leader/assistant only; otherwise local chat).")
    elseif cmd == "help" then
        Notice("/ras - open window; /ras test; /ras debug [on|off|echo]; /ras log [clear]; /ras channel [raid|rw]")
    else
        Toggle()
        Notice(frame:IsShown() and "window opened." or "window closed.")
    end
end

local lastGroupSize
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:SetScript("OnEvent", function(self, event, addon)
    if event == "ADDON_LOADED" and addon == ADDON then
        RaidAssignmentsDB = CopyDefaults(defaults, RaidAssignmentsDB)
        currentTab = RaidAssignmentsDB.activeTab or "ICC"
        if currentTab == "LK" then currentTab = "ICC" end
        -- Test mode never persists: always start a session with it off and
        -- drop any leftover fake data.
        RaidAssignmentsDB.testMode = false
        RaidAssignmentsDB.testAssignments = nil
        RaidAssignmentsDB.testRosterTanks = nil
        if RaidAssignmentsDB.channel ~= "RW" then RaidAssignmentsDB.channel = "RAID" end
        UpdateTestButton()
        UpdateDebugButton()
        UpdateChannelButton()
        Log("INFO", "loaded v%s, channel=%s", tostring(GetAddOnMetadata(ADDON, "Version")), RaidAssignmentsDB.channel)
    else
        local size = (GetNumRaidMembers() > 0) and GetNumRaidMembers() or GetNumPartyMembers()
        if size ~= lastGroupSize then
            lastGroupSize = size
            Log("DEBUG", "group changed (%s): size=%d", event, size)
        end
        if frame:IsShown() then BuildRows() end
    end
end)
