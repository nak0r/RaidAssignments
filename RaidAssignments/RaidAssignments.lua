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

local function Notice(text)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99RaidAssignments:|r " .. text)
end

-- Helper to apply a solid opaque black background + gold border to any frame
-- so ElvUI skinning or backdrop transparency never makes windows see-through.
local function ApplySolidBlackWindow(targetFrame, strata)
    if strata then
        targetFrame:SetFrameStrata(strata)
    end
    targetFrame:SetBackdrop(nil)

    if not targetFrame._solidBg then
        local bg = targetFrame:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(targetFrame)
        targetFrame._solidBg = bg

        local borderColor = { 0.65, 0.55, 0.32, 1 }

        local bTop = targetFrame:CreateTexture(nil, "BORDER")
        bTop:SetPoint("TOPLEFT", 2, -2)
        bTop:SetPoint("TOPRIGHT", -2, -2)
        bTop:SetHeight(2)
        bTop:SetTexture(unpack(borderColor))

        local bBottom = targetFrame:CreateTexture(nil, "BORDER")
        bBottom:SetPoint("BOTTOMLEFT", 2, 2)
        bBottom:SetPoint("BOTTOMRIGHT", -2, 2)
        bBottom:SetHeight(2)
        bBottom:SetTexture(unpack(borderColor))

        local bLeft = targetFrame:CreateTexture(nil, "BORDER")
        bLeft:SetPoint("TOPLEFT", 2, -2)
        bLeft:SetPoint("BOTTOMLEFT", 2, 2)
        bLeft:SetWidth(2)
        bLeft:SetTexture(unpack(borderColor))

        local bRight = targetFrame:CreateTexture(nil, "BORDER")
        bRight:SetPoint("TOPRIGHT", -2, -2)
        bRight:SetPoint("BOTTOMRIGHT", -2, 2)
        bRight:SetWidth(2)
        bRight:SetTexture(unpack(borderColor))
    end

    targetFrame._solidBg:SetDrawLayer("BACKGROUND")
    targetFrame._solidBg:SetAllPoints(targetFrame)
    targetFrame._solidBg:SetTexture(0, 0, 0, 1)
    targetFrame._solidBg:SetVertexColor(0, 0, 0, 1)
    targetFrame._solidBg:Show()
end

-- Apply a solid opaque black background + gold border to GameTooltip when
-- owned or shown by this addon, and hide addon tooltip textures on other
-- tooltips without mutating GameTooltip's shared backdrop.
local addonTooltipActive = false

local DEFAULT_TOOLTIP_BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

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

local function RestoreNonAddonTooltipBackdrop(tt)
    tt = tt or GameTooltip
    if not tt or type(tt.GetBackdrop) ~= "function" or type(tt.SetBackdrop) ~= "function" then
        return
    end
    local current = tt:GetBackdrop()
    if current then
        tt:SetBackdrop(current)
    else
        tt:SetBackdrop(DEFAULT_TOOLTIP_BACKDROP)
    end
end

local function ApplySolidTooltipStyle(tt)
    tt = tt or GameTooltip
    if not tt then return end
    if not addonTooltipActive then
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
        RestoreNonAddonTooltipBackdrop(self)
    end
end)

GameTooltip:HookScript("OnShow", function(self)
    if addonTooltipActive then
        ApplySolidTooltipStyle(self)
    else
        HideAddonTooltipStyle(self)
        RestoreNonAddonTooltipBackdrop(self)
    end
end)

GameTooltip:HookScript("OnHide", function(self)
    local wasAddonTooltip = addonTooltipActive
    addonTooltipActive = false
    HideAddonTooltipStyle(self)
    if wasAddonTooltip then
        RestoreNonAddonTooltipBackdrop(self)
    end
end)

local function BeginAddonTooltip(owner, anchor)
    addonTooltipActive = true
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
    ApplySolidTooltipStyle(GameTooltip)
end

-- Sets up the tooltip (owner + style) but does NOT show it: showing an empty
-- tooltip makes the client hide it again, which broke the button tooltips.
-- Callers add their lines and then call GameTooltip:Show() themselves.
local function ShowAddonTooltip(owner, anchor)
    BeginAddonTooltip(owner, anchor)
end

-- UnitIsRaidLeader/UnitIsRaidOfficer do not exist in 3.3.5a; read our own
-- rank from the raid roster instead (2 = leader, 1 = assistant).
local function PlayerCanAnnounceInRaid()
    local me = StripRealm(UnitName("player"))
    for i = 1, GetNumRaidMembers() do
        local name, rank = GetRaidRosterInfo(i)
        if name and StripRealm(name) == me then
            return (rank or 0) >= 1
        end
    end
    return false
end

-- Read-only mode: in a raid, only raid leader (rank 2) or assistant (rank 1)
-- can change values or send reports to the raid.
local function IsReadOnlyMode()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return false
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        return not PlayerCanAnnounceInRaid()
    end
    return false
end

-- Peer detection & assignment syncing (WoW 3.3.5a prefix max length = 16 chars)
local ADDON_PREFIX = "RA"
local peerUsers = {} -- [playerName] = { version = "...", class = "PALADIN", seenAt = GetTime(), updatedAt = "YYYY-MM-DD HH:MM:SS" }
local SYNC_DEBOUNCE = 0.35
local syncSeq = 0
local pendingSyncFrame = CreateFrame("Frame")
pendingSyncFrame:Hide()
local syncTimer = 0
local stagedSyncs = {}
local RefreshPeersWindow -- forward declaration

local function DetectPlayerClassInGroup(cleanName)
    if not cleanName or cleanName == "" then return nil end
    local me = StripRealm(UnitName("player"))
    if cleanName == me then
        return select(2, UnitClass("player"))
    end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name and StripRealm(name) == cleanName and class then
                return class
            end
        end
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) and StripRealm(UnitName(unit)) == cleanName then
                return select(2, UnitClass(unit))
            end
        end
    end
    return nil
end

local function GetAddonMessageChannel()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then return nil end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        return "RAID"
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        return "PARTY"
    end
    return nil
end

local function BroadcastPeerPing(kind)
    local ch = GetAddonMessageChannel()
    if not ch then return end
    local ver = tostring(GetAddOnMetadata(ADDON, "Version") or "0.0.0")
    local _, playerClass = UnitClass("player")
    pcall(SendAddonMessage, ADDON_PREFIX, (kind or "HELLO") .. "\t" .. ver .. "\t" .. tostring(playerClass or ""), ch)
end

local function RecordPeer(sender, ver, classToken)
    local clean = StripRealm(sender)
    local me = StripRealm(UnitName("player"))
    if not clean or clean == "" or clean == me then return end
    local prev = peerUsers[clean]
    local isNew = (prev == nil)
    local resolvedVer = (ver and ver ~= "" and ver ~= "?") and ver or (prev and prev.version) or "?"
    local resolvedClass = (classToken and classToken ~= "") and classToken
        or DetectPlayerClassInGroup(clean)
        or (prev and prev.class)
        or nil
    peerUsers[clean] = {
        version = resolvedVer,
        class = resolvedClass,
        seenAt = GetTime(),
        updatedAt = date("%Y-%m-%d %H:%M:%S"),
    }
    if isNew then
        Log("INFO", "detected RaidAssignments peer: %s (v%s)", clean, tostring(resolvedVer))
    end
    if RefreshPeersWindow then RefreshPeersWindow() end
end

local function PrunePeersByCurrentGroup(skipWindowRefresh)
    local inGroup = {}
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, _, _, _, _, class = GetRaidRosterInfo(i)
            if name then
                local clean = StripRealm(name)
                inGroup[clean] = true
                if peerUsers[clean] and class and not peerUsers[clean].class then
                    peerUsers[clean].class = class
                end
            end
        end
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) then
                local clean = StripRealm(UnitName(unit))
                inGroup[clean] = true
                if peerUsers[clean] and not peerUsers[clean].class then
                    peerUsers[clean].class = select(2, UnitClass(unit))
                end
            end
        end
    end
    for name in pairs(peerUsers) do
        if not inGroup[name] then
            peerUsers[name] = nil
        end
    end
    if not skipWindowRefresh and RefreshPeersWindow then
        RefreshPeersWindow()
    end
end

local function SenderCanPushSync(sender)
    local clean = StripRealm(sender)
    if not clean or clean == "" then return false end
    if GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        for i = 1, GetNumRaidMembers() do
            local name, rank = GetRaidRosterInfo(i)
            if name and StripRealm(name) == clean then
                return (rank or 0) >= 1
            end
        end
        return false
    elseif GetNumPartyMembers() and GetNumPartyMembers() > 0 then
        for i = 1, GetNumPartyMembers() do
            local unit = "party" .. i
            if UnitExists(unit) and StripRealm(UnitName(unit)) == clean then
                return true
            end
        end
    end
    return false
end

local function SendSyncLines(lines)
    local ch = GetAddonMessageChannel()
    if not ch then return end
    for _, line in ipairs(lines) do
        if #line <= 250 then
            pcall(SendAddonMessage, ADDON_PREFIX, line, ch)
        end
    end
end

local function PushFullSync()
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or IsReadOnlyMode() then return end
    local ch = GetAddonMessageChannel()
    if not ch then return end

    syncSeq = syncSeq + 1
    local seq = tostring(syncSeq)
    local store = RaidAssignmentsDB.assignments or {}
    local rt = RaidAssignmentsDB.rosterTanks or {}

    SendSyncLines({ "SYNC_BEGIN\t" .. seq })

    local batch = {}
    local function FlushBatch()
        if #batch > 0 then
            SendSyncLines(batch)
            batch = {}
        end
    end

    for key, val in pairs(store) do
        if type(val) == "table" then
            local line
            if val.hymn ~= nil or val.mtt ~= nil then
                line = table.concat({
                    "C", seq, tostring(key),
                    tostring(val.hymn or "-"),
                    tostring(val.mtt or "-"),
                }, "\t")
            elseif val.raider1 or val.raider2 or val.raider3 or val.raider4 then
                line = table.concat({
                    "M", seq, tostring(key),
                    tostring(val.raider1 or "-"),
                    tostring(val.raider2 or "-"),
                    tostring(val.raider3 or "-"),
                    tostring(val.raider4 or "-"),
                }, "\t")
            else
                line = table.concat({
                    "A", seq, tostring(key),
                    tostring(val.player or "-"),
                    tostring(val.target or "-"),
                }, "\t")
            end
            table.insert(batch, line)
            if #batch >= 6 then FlushBatch() end
        end
    end
    FlushBatch()

    SendSyncLines({
        table.concat({
            "T", seq,
            tostring(rt.mt or "-"),
            tostring(rt.ma or "-"),
            tostring(rt.third or "-"),
            tostring(rt.heal1 or "-"),
            tostring(rt.heal2 or "-"),
            tostring(rt.heal3 or "-"),
            tostring(rt.heal4 or "-"),
            tostring(rt.heal5 or "-"),
            tostring(rt.heal6 or "-"),
        }, "\t"),
        "SYNC_END\t" .. seq,
    })
    Log("DEBUG", "pushed full sync seq=%s to %s", seq, ch)
end

pendingSyncFrame:SetScript("OnUpdate", function(self, elapsed)
    syncTimer = syncTimer - elapsed
    if syncTimer <= 0 then
        self:Hide()
        PushFullSync()
    end
end)

local function ScheduleSyncPush()
    if not RaidAssignmentsDB or RaidAssignmentsDB.testMode or IsReadOnlyMode() then return end
    if not GetAddonMessageChannel() then return end
    syncTimer = SYNC_DEBOUNCE
    pendingSyncFrame:Show()
end

local MOCK_ROSTER = {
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

local TANK_CLASSES = { WARRIOR = true, PALADIN = true, DEATHKNIGHT = true, DRUID = true }
local DISPEL_CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true, MAGE = true }
local MANA_COMBO_CLASSES = { PRIEST = true, SHAMAN = true }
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

-- Class-colored name text for the box shown on a dropdown (not the menu list).
local function ColoredNameText(name, class)
    if not name then return "— unassigned —" end
    if not class then
        for _, member in ipairs(GetRoster()) do
            if member.name == name then class = member.class break end
        end
    end
    if not class or not (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]) then return name end
    local r, g, b = ClassColor(class)
    return string.format("|cff%02x%02x%02x%s|r",
        math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5), name)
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
    dd.Refresh = function(self, selected, roster, includeNone, readOnly)
        UIDropDownMenu_Initialize(self, function(frame, level)
            if readOnly then return end
            if includeNone then
                local info = UIDropDownMenu_CreateInfo()
                info.text = "— unassigned —"
                info.value = nil
                info.func = function()
                    if IsReadOnlyMode() then
                        Notice("Read-only mode: only raid leader or assistant can change assignments.")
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
                local r, g, b = ClassColor(member.class)
                local colorCode = string.format("%02x%02x%02x",
                    math.floor((r or 1) * 255 + 0.5),
                    math.floor((g or 1) * 255 + 0.5),
                    math.floor((b or 1) * 255 + 0.5))
                info.text = "|cff" .. colorCode .. (member.name or "Unknown") .. "|r"
                info.value = member.name
                info.func = function()
                    if IsReadOnlyMode() then
                        Notice("Read-only mode: only raid leader or assistant can change assignments.")
                        return
                    end
                    self.value = member.name
                    UIDropDownMenu_SetText(self, ColoredNameText(member.name, member.class))
                    if onChanged then onChanged(member.name) end
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end)
        self.value = selected
        local selectedClass
        for _, member in ipairs(roster or {}) do
            if member.name == selected then selectedClass = member.class break end
        end
        UIDropDownMenu_SetText(self, ColoredNameText(selected, selectedClass))
        if readOnly then
            UIDropDownMenu_DisableDropDown(self)
        else
            UIDropDownMenu_EnableDropDown(self)
        end
    end
    return dd
end

local definitions = {
    -- Dynamic entries: slot count = number of raiders of `class` in the roster,
    -- limited by `cap` (nil = uncapped). Slot 1 keeps the legacy saved key.
    { tab="GEN", title="General raid assignments", base="innervate", label="Innervate", dynamic=true, class="DRUID", cap=nil, target=true, classes={ DRUID = true } },
    { tab="GEN", title="General raid assignments", base="focusmagic", label="Focus Magic", dynamic=true, class="MAGE", cap=nil, target=true, classes={ MAGE = true } },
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
    { tab="ICC", title="Lich King - Transition Phase 1", key="hymn_p1", label="Hymn of Hope", classes={ PRIEST = true } },
    { tab="ICC", title="Lich King - Valkyr Stuns", base="holywrath", label="Holy Wrath", dynamic=true, class="PALADIN", cap=4, classes={ PALADIN = true } },
    { tab="ICC", title="Lich King - Transition Phase 2", key="hymn_p2", label="Hymn of Hope", classes={ PRIEST = true } },
    { tab="ICC", title="Lich King - End of transition", base="salvation", label="Hand of Salvation", dynamic=true, class="PALADIN", cap=5, target=true, classes={ PALADIN = true } },

    { tab="RS", title="Dispellers", key="rs_outdisp1", label="Outside Dispel Main", classes=DISPEL_CLASSES },
    { tab="RS", title="Dispellers", key="rs_outdisp2", label="Outside Dispel Backup", classes=DISPEL_CLASSES },
    { tab="RS", title="Dispellers", key="rs_indisp1", label="1st Dispel/Hand of Freedom", classes={ PALADIN = true } },
    { tab="RS", title="Dispellers", key="rs_indisp2", label="2nd Dispel/Hand of Freedom", classes={ PALADIN = true } },
    { tab="RS", title="Paladin Buffs", key="rs_jol", label="Inside Judgement of Light", classes={ PALADIN = true } },
    { tab="RS", title="Mana Combos", key="rs_mana_inside", label="Inside Mana Combo", combo=true, classes=MANA_COMBO_CLASSES },
    { tab="RS", title="Mana Combos", key="rs_mana_outside", label="Outside Mana Combo", combo=true, classes=MANA_COMBO_CLASSES },

    -- Pug Tools: Paladin Buffs (the panel is built by hand; these entries only
    -- provide saved keys, sync, test data and clearing).
    { tab="PUG", title="Paladin Buffs", key="pug_buff_kings", label="Blessing of Kings", classes={ PALADIN = true } },
    { tab="PUG", title="Paladin Buffs", key="pug_buff_might", label="Blessing of Might", classes={ PALADIN = true } },
    { tab="PUG", title="Paladin Buffs", key="pug_buff_wisdom", label="Blessing of Wisdom", classes={ PALADIN = true } },
    { tab="PUG", title="Paladin Buffs", key="pug_buff_sanctuary", label="Blessing of Sanctuary", classes={ PALADIN = true } },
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
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
frame:Hide()

ApplySolidBlackWindow(frame, "DIALOG")
frame:HookScript("OnShow", function(self) ApplySolidBlackWindow(self, "DIALOG") end)

local addonVersion = GetAddOnMetadata(ADDON, "Version")
local baseTitleText = "RaidAssignments" .. (addonVersion and (" v" .. addonVersion) or "")

local titleBar = CreateFrame("Frame", nil, frame)
titleBar:SetPoint("TOP", 0, -14)
titleBar:SetHeight(22)
titleBar:SetWidth(340)

local titlePrefix = titleBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
titlePrefix:SetPoint("LEFT", titleBar, "LEFT", 0, 0)
titlePrefix:SetText(baseTitleText .. " ")

local modeHitbox = CreateFrame("Frame", nil, titleBar)
modeHitbox:SetPoint("LEFT", titlePrefix, "RIGHT", 0, 0)
modeHitbox:SetHeight(22)
modeHitbox:SetWidth(140)
modeHitbox:EnableMouse(true)

local modeText = modeHitbox:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
modeText:SetPoint("LEFT", modeHitbox, "LEFT", 0, 0)

local function GetCurrentModeDetails()
    if RaidAssignmentsDB and RaidAssignmentsDB.testMode then
        return "TEST MODE",
            " |cffffcc00[TEST MODE]|r",
            "Test mode is enabled in Options (or via /ras test). A 25-player mock roster is loaded and announcements print to your local chat frame only."
    elseif GetNumRaidMembers() and GetNumRaidMembers() > 0 then
        if PlayerCanAnnounceInRaid() then
            return "LEADER/ASSIST",
                " |cff33ff99[LEADER/ASSIST]|r",
                "Reason: Raid leader/assist"
        else
            return "READ-ONLY",
                " |cffff5555[READ-ONLY]|r",
                "Reason: NOT Raid leader/assist"
        end
    else
        return "SOLO",
            " |cffaaaaaa[SOLO]|r",
            "Reason: Solo/Party"
    end
end

modeHitbox:SetScript("OnEnter", function(self)
    local modeName, _, reason = GetCurrentModeDetails()
    BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Current Mode: " .. modeName, 1, 1, 1)
    GameTooltip:AddLine(reason, 1, 0.82, 0, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Available Modes:", 1, 1, 1)
    GameTooltip:AddLine("|cffaaaaaa[SOLO]|r - Not in a raid (solo or in a 5-man party); full editing. Party announcements go to /party, otherwise local chat.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cff33ff99[LEADER/ASSIST]|r - Raid leader or assistant; full editing, live sync, and /raid or /rw announcements.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffff5555[READ-ONLY]|r - Regular raid member; view-only with automatic sync from leaders/assistants.", 0.85, 0.85, 0.85, true)
    GameTooltip:AddLine("|cffffcc00[TEST MODE]|r - Simulated 25-player roster with local-only chat output.", 0.85, 0.85, 0.85, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
modeHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function UpdateTitleIndicator()
    local _, coloredTag = GetCurrentModeDetails()
    titlePrefix:SetText(baseTitleText)
    modeText:SetText(coloredTag)

    local prefixW = titlePrefix:GetStringWidth() or 160
    local modeW = modeText:GetStringWidth() or 110
    modeHitbox:SetWidth(math.max(20, modeW + 4))
    titleBar:SetWidth(prefixW + modeW + 4)
end

-- "Made for" footer, centered under the bottom button row
local footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
footer:SetPoint("BOTTOM", frame, "BOTTOM", 0, 6)
footer:SetText("Made for <SoulShatter> on Warmane: Icecrown.")

local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local rosterText = MakeLabel(frame, "Roster: loading...", 18, -42)
local peersHitbox = CreateFrame("Frame", nil, frame)
peersHitbox:SetPoint("LEFT", rosterText, "RIGHT", 14, 0)
peersHitbox:SetHeight(18)
peersHitbox:SetWidth(150)
peersHitbox:EnableMouse(true)

local peersText = peersHitbox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
peersText:SetPoint("LEFT", peersHitbox, "LEFT", 0, 0)
peersText:SetText("")

peersHitbox:SetScript("OnEnter", function(self)
    if not GetAddonMessageChannel() then return end
    PrunePeersByCurrentGroup(true)
    BeginAddonTooltip(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("RaidAssignments Peers", 1, 1, 1)

    local me = StripRealm(UnitName("player"))
    local myVer = tostring(GetAddOnMetadata(ADDON, "Version") or "?")
    local _, myClass = UnitClass("player")
    if me and me ~= "" then
        local r, g, b = ClassColor(myClass)
        GameTooltip:AddDoubleLine(me .. " (you)", "v" .. myVer, r, g, b, 0.85, 0.85, 0.85)
    end

    local others = {}
    for name, info in pairs(peerUsers) do
        table.insert(others, {
            name = name,
            version = tostring(info.version or "?"),
            class = info.class or DetectPlayerClassInGroup(name),
        })
    end
    table.sort(others, function(a, b) return a.name < b.name end)

    if #others == 0 then
        GameTooltip:AddLine("No other group members detected yet.", 0.75, 0.75, 0.75, true)
    else
        for _, p in ipairs(others) do
            local r, g, b = ClassColor(p.class)
            GameTooltip:AddDoubleLine(p.name, "v" .. p.version, r, g, b, 1, 0.82, 0)
        end
    end
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
peersHitbox:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function CountGroupAddonUsers()
    if not GetAddonMessageChannel() then
        return 0, false
    end
    local remoteCount = 0
    for _ in pairs(peerUsers) do
        remoteCount = remoteCount + 1
    end
    local totalInGroup = remoteCount + (UnitName("player") and 1 or 0)
    return totalInGroup, true
end

local function UpdateHeaderStatus()
    local total, inGroup = CountGroupAddonUsers()
    if inGroup then
        if total > 1 then
            peersText:SetText("|cff33ff99Addon peers in group: " .. total .. "|r")
        else
            peersText:SetText("Addon peers in group: " .. total)
        end
        peersHitbox:SetWidth(math.max(40, (peersText:GetStringWidth() or 120) + 6))
        peersHitbox:Show()
    else
        peersText:SetText("")
        peersHitbox:SetWidth(1)
        peersHitbox:Hide()
    end
end

local refresh = MakeButton(frame, "Refresh roster", 105, 22, function() end)
refresh:SetPoint("TOPRIGHT", -18, -37)

-- Options button sits in the bottom-right row; Peers, Test mode, Debug, and Log live inside Options.
local optionsButton = MakeButton(frame, "Options", 80, 26, function() end)
local testButton
local debugButton

local tabs = {}
local currentTab = "ICC"
local rows = {}
local scrollChild
local pugPanel
local selectAllCheck, selectAllLabel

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

-- Report selection: options are reported by default; unchecked ones are
-- stored in RaidAssignmentsDB.reportOff[key] = true.
local function IsReported(key)
    local off = RaidAssignmentsDB and RaidAssignmentsDB.reportOff
    return not (off and off[key])
end

local function SetReported(key, on)
    RaidAssignmentsDB.reportOff = RaidAssignmentsDB.reportOff or {}
    RaidAssignmentsDB.reportOff[key] = (not on) or nil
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
    local targetCursor = 0
    local function NextTarget(assignee)
        for _ = 1, #roster do
            targetCursor = targetCursor % #roster + 1
            if roster[targetCursor].name ~= assignee then
                return roster[targetCursor].name
            end
        end
    end

    -- Each player is used at most once per spell: used[group][name] = true.
    -- If a spell has more instances than eligible players, the extra
    -- instances are left unassigned.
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

    for _, def in ipairs(ExpandDefinitions(roster)) do
        local eligible = FilterRosterByClasses(roster, def.classes)
        if #eligible > 0 and not def.empty then
            if def.combo then
                local priests = FilterRosterByClasses(roster, { PRIEST = true })
                local shamans = FilterRosterByClasses(roster, { SHAMAN = true })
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
                    if def.target then entry.target = NextTarget(name) end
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


local function FormatComboAssignment(def)
    local data = GetData(def.key)
    local hymn = data.hymn
    local mtt = data.mtt
    local hasHymn = InRoster(hymn)
    local hasMtt = InRoster(mtt)
    if not hasHymn and not hasMtt then return nil end
    local parts = {}
    if hasHymn then table.insert(parts, "Hymn of Hope: " .. hymn) end
    if hasMtt then table.insert(parts, "Mana Tide Totem: " .. mtt) end
    return def.label .. ": " .. table.concat(parts, " / ")
end

local function FormatAssignment(def)
    if def.combo then
        return FormatComboAssignment(def)
    end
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
        if mt and mt ~= "" and IsReported("tank:RS:mt") then table.insert(messages, "Outside Main Tank: " .. mt) end
        if ma and ma ~= "" and IsReported("tank:RS:ma") then table.insert(messages, "Outside Adds Tank: " .. ma) end
        if third and third ~= "" and IsReported("tank:RS:third") then table.insert(messages, "Inside Tank: " .. third) end
    elseif currentTab == "ICC" then
        local mt, ma = GetRosterTanks(GetRoster())
        if mt and mt ~= "" and IsReported("tank:ICC:mt") then table.insert(messages, "Main Tank: " .. mt) end
        if ma and ma ~= "" and IsReported("tank:ICC:ma") then table.insert(messages, "Main Assist: " .. ma) end
    end

    if currentTab == "PUG" and IsReported("pug_loot") then
        -- Read the box itself so the report always matches what is typed.
        local boxText = pugPanel and pugPanel.edit and pugPanel.edit:GetText()
        local loot = Trim(boxText or RaidAssignmentsDB.lootRules or "")
        if loot ~= "" then
            -- A pipe starts an escape code in chat and makes SendChatMessage fail.
            table.insert(messages, "Loot Rules: " .. (loot:gsub("|", "/")))
        end
    end

    local announceRoster = GetRoster()
    currentRosterSet = {}
    for _, member in ipairs(announceRoster) do currentRosterSet[member.name] = true end

    for _, def in ipairs(ExpandDefinitions(announceRoster)) do
        if def.tab == currentTab and not def.empty and IsReported(def.key) then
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

-- Spam protection (part 1 + part 2):
-- Part 1: 5-second shared cooldown between sends.
-- Part 2: Sliding burst rate cap (max 4 sends per 30 seconds).
local SEND_COOLDOWN = 5          -- seconds
local LINE_WARNING_THRESHOLD = 10
local MAX_SENDS_PER_WINDOW = 4
local SEND_WINDOW_SECONDS = 30
local recentSendTimes = {}
local cooldownEndsAt = 0
local cooldownButtons = {}
local announce_ref -- set once the Announce button exists
local cooldownFrame = CreateFrame("Frame")
cooldownFrame:Hide()

local function PruneSendWindow(now)
    local kept = {}
    for _, t in ipairs(recentSendTimes) do
        if (now - t) < SEND_WINDOW_SECONDS then
            table.insert(kept, t)
        end
    end
    recentSendTimes = kept
end

local function BurstSpamBlocked()
    local now = GetTime()
    PruneSendWindow(now)
    if #recentSendTimes >= MAX_SENDS_PER_WINDOW then
        local waitLeft = math.max(1, math.ceil(SEND_WINDOW_SECONDS - (now - recentSendTimes[1])))
        Notice(string.format("Burst spam protection: max %d sends per %ds. Please wait %ds.", MAX_SENDS_PER_WINDOW, SEND_WINDOW_SECONDS, waitLeft))
        Log("DEBUG", "send blocked by burst rate limit (%ds left)", waitLeft)
        return true
    end
    return false
end

local function RecordSendTimestamp()
    local now = GetTime()
    PruneSendWindow(now)
    table.insert(recentSendTimes, now)
end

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
            if IsReadOnlyMode() or (e.button == announce_ref and currentTab == "ROSTER") then
                e.button:Disable()
            else
                e.button:Enable()
            end
        end
        self:Hide()
    end
end)

local function StartSendCooldown()
    cooldownEndsAt = GetTime() + SEND_COOLDOWN
    RecordSendTimestamp()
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
    if BurstSpamBlocked() then
        return true
    end
    return false
end

-- Text sent as the raid warning in place of the "[RaidAssignments]" header
-- when reporting to /raid.
local RAID_WARNING_HEADER = "[Check Raid Assignments In Chat]"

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
        return nil, "You are not raid leader or assistant (read-only mode)"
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
        -- In /raid mode the "[RaidAssignments]" header still goes out as a raid
        -- warning; the rest of the report goes to normal raid chat.
        local lineChannel = channel
        if channel == "RAID" and message == "[RaidAssignments]" then
            lineChannel = "RAID_WARNING"
            message = RAID_WARNING_HEADER
        end
        local ok, err = pcall(SendChatMessage, message, lineChannel)
        if ok then
            Log("DEBUG", "sent [%s] %s", lineChannel, message)
        else
            Log("ERROR", "SendChatMessage failed on line %d (%s): %s", i, lineChannel, tostring(err))
            Notice("Failed to send line " .. i .. ": " .. tostring(err))
            break
        end
    end
end

local function SendAnnouncements()
    if currentTab == "ROSTER" then
        Notice("Announce assignments is not available on the Roster tab.")
        return
    end
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can send reports to the raid.")
        return
    end
    if CooldownBlocked() then return end

    local messages = MakeAnnouncement()
    Log("INFO", "announce requested on tab %s: %d line(s)", currentTab, #messages)
    if #messages == 0 then
        Notice("Nothing is assigned and selected on this tab, so there is nothing to announce.")
        return
    end
    StartSendCooldown()
    Deliver(messages)
end

local function PostLootRules()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can post loot rules to the raid.")
        return
    end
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

local function PostBuffAssignments()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can post buff assignments to the raid.")
        return
    end
    if CooldownBlocked() then return end
    local roster = GetRoster()
    currentRosterSet = {}
    for _, member in ipairs(roster) do currentRosterSet[member.name] = true end
    local parts = {}
    for _, def in ipairs(definitions) do
        if def.tab == "PUG" then
            local name = GetData(def.key).player
            if InRoster(name) then
                table.insert(parts, (def.label:gsub("^Blessing of ", "")) .. ": " .. name)
            end
        end
    end
    if #parts == 0 then
        Notice("Assign some Paladin buffs first.")
        return
    end
    Log("INFO", "post paladin buffs (%d assigned)", #parts)
    StartSendCooldown()
    Deliver({ "Paladin Buffs: " .. table.concat(parts, " / ") })
end

local function BuildRosterTab(roster, y)
    local readOnly = IsReadOnlyMode()
    local rt = GetTankStore()
    local mtValue, maValue, thirdValue = GetRosterTanks(roster)
    local tankRoster = FilterRosterByClasses(roster, TANK_CLASSES)

    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Raid Tanks")
    table.insert(rows, section)
    y = y - 22

    local tankRows = {
        { label = "Main Tank (/mt)",   note = "RS: Outside Main Tank, ICC: Main Tank", selected = mtValue,    onChanged = function(value) rt.mt = value; Log("DEBUG", "roster tank mt = %s", value); ScheduleSyncPush() end },
        { label = "Main Assist (/ma)", note = "RS: Outside Adds Tank, ICC: Off Tank", selected = maValue,    onChanged = function(value) rt.ma = value; Log("DEBUG", "roster tank ma = %s", value); ScheduleSyncPush() end },
        { label = "Third Tank",        note = "RS: Inside Main Tank", selected = thirdValue, onChanged = function(value) rt.third = value; Log("DEBUG", "roster tank third = %s", value); ScheduleSyncPush() end },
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
        dd:Refresh(item.selected, tankRoster, true, readOnly)

        if item.note then
            local note = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            note:SetPoint("LEFT", dd, "RIGHT", -8, 2)
            note:SetText(item.note)
        end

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

        local dd = MakeDropdown(rowFrame, 155, function(value) rt[key] = value; Log("DEBUG", "roster %s = %s", key, value); ScheduleSyncPush() end)
        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
        dd:Refresh(rt[key], healerRoster, true, readOnly)

        table.insert(rows, rowFrame)
        y = y - 27
    end

    return y
end

-- Keys of every option currently shown on the active tab (filled by
-- BuildRows); the "Select all" checkbox works on these.
local reportKeys = {}

local function RefreshSelectAll()
    if not selectAllCheck then return end
    local all = #reportKeys > 0
    for _, k in ipairs(reportKeys) do
        if not IsReported(k) then all = false break end
    end
    selectAllCheck:SetChecked(all)
end

-- Checkbox deciding whether one option is included in reports.
local function MakeReportCheck(parent, key, readOnly, size)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetWidth(size or 22)
    cb:SetHeight(size or 22)
    cb:SetChecked(IsReported(key))
    cb:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        SetReported(key, on)
        Log("DEBUG", "report %s = %s", key, on and "on" or "off")
        RefreshSelectAll()
    end)
    cb:SetScript("OnEnter", function(self)
        ShowAddonTooltip(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Include in report", 1, 1, 1)
        GameTooltip:AddLine("Checked options are posted by Announce assignments.", nil, nil, nil, true)
        GameTooltip:Show()
        ApplySolidTooltipStyle(GameTooltip)
    end)
    cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if readOnly then cb:Disable() end
    return cb
end

local function BuildTankSummary(y, lines)
    -- Read-only view of the tanks chosen on the Roster tab (used by Ruby Sanctum).
    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    section:SetPoint("TOPLEFT", 12, y)
    section:SetText("Tanks (set on Roster tab)")
    table.insert(rows, section)
    y = y - 22
    local classByName = {}
    for _, member in ipairs(GetRoster()) do classByName[member.name] = member.class end
    for _, item in ipairs(lines) do
        local rowFrame = CreateFrame("Frame", nil, scrollChild)
        rowFrame:SetPoint("TOPLEFT", 8, y)
        rowFrame:SetWidth(620)
        rowFrame:SetHeight(18)
        local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("LEFT", 26, 0)
        label:SetWidth(175)
        label:SetJustifyH("LEFT")
        label:SetText(item[1])
        if item[3] then
            local cb = MakeReportCheck(rowFrame, item[3], IsReadOnlyMode(), 20)
            cb:SetPoint("LEFT", 2, 0)
            table.insert(reportKeys, item[3])
        end
        local value = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        value:SetPoint("LEFT", label, "RIGHT", 6, 0)
        if item[2] and item[2] ~= "" then
            local r, g, b = ClassColor(classByName[item[2]])
            value:SetText(item[2])
            value:SetTextColor(r, g, b)
        else
            value:SetText("|cff888888— not set —|r")
        end
        table.insert(rows, rowFrame)
        y = y - 19
    end
    return y - 4
end

local UpdateControlPermissions -- forward declaration

local function BuildRows()
    for _, row in ipairs(rows) do
        row:Hide()
        -- A nil parent is invalid for FontStrings/Textures in 3.3.5a.
        -- Reparent to UIParent so old controls can be discarded safely.
        row:SetParent(UIParent)
    end
    rows = {}
    local readOnly = IsReadOnlyMode()
    local roster = GetRoster()
    Log("DEBUG", "BuildRows tab=%s roster=%d test=%s readonly=%s", currentTab, #roster, RaidAssignmentsDB.testMode and "on" or "off", readOnly and "on" or "off")
    rosterText:SetText((RaidAssignmentsDB.testMode and "|cffffcc00TEST ROSTER: |r" or "Roster: ") .. #roster .. " players")
    UpdateTitleIndicator()
    UpdateHeaderStatus()
    if UpdateControlPermissions then UpdateControlPermissions() end

    reportKeys = {}
    local showSelect = (currentTab ~= "ROSTER")
    if selectAllCheck then
        if showSelect then
            selectAllCheck:Show()
            selectAllLabel:Show()
            if readOnly then selectAllCheck:Disable() else selectAllCheck:Enable() end
        else
            selectAllCheck:Hide()
            selectAllLabel:Hide()
        end
    end
    local y = showSelect and -30 or -4
    if pugPanel then pugPanel:Hide() end

    if currentTab == "PUG" then
        if pugPanel then
            pugPanel.edit:SetText(RaidAssignmentsDB.lootRules or "")
            pugPanel.edit:SetCursorPosition(0)
            for _, rc in ipairs(pugPanel.reportChecks) do
                rc.cb:SetChecked(IsReported(rc.key))
                if readOnly then rc.cb:Disable() else rc.cb:Enable() end
                table.insert(reportKeys, rc.key)
            end
            RefreshSelectAll()
            local paladins = FilterRosterByClasses(roster, { PALADIN = true })
            for _, bd in ipairs(pugPanel.buffDropdowns) do
                bd.dd:Refresh(GetData(bd.key).player, paladins, true, readOnly)
            end
            if readOnly then
                pugPanel.edit:ClearFocus()
                pugPanel.edit:EnableMouse(false)
                pugPanel.postButton:Disable()
                pugPanel.buffPostButton:Disable()
            else
                pugPanel.edit:EnableMouse(true)
                if SendCooldownRemaining() <= 0 then
                    pugPanel.postButton:Enable()
                    pugPanel.buffPostButton:Enable()
                end
            end
            pugPanel:Show()
        end
        scrollChild:SetHeight(400)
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
            { "Outside Main Tank", mt, "tank:RS:mt" },
            { "Outside Adds Tank", ma, "tank:RS:ma" },
            { "Inside Main Tank", third, "tank:RS:third" },
        })
    elseif currentTab == "ICC" then
        local mt, ma = GetRosterTanks(roster)
        y = BuildTankSummary(y, {
            { "Main Tank", mt, "tank:ICC:mt" },
            { "Off Tank", ma, "tank:ICC:ma" },
        })
    end

    local lastTitle = nil
    local anyVisible = false
    local comboHeaderDone = {}
    local expanded = ExpandDefinitions(roster)
    for _, def in ipairs(expanded) do
        if def.tab == currentTab then
            -- Only show options that someone in the group can actually provide.
            local eligibleRoster, hymnRoster, mttRoster
            local visible = false
            if not def.empty then
                if def.combo then
                    hymnRoster = FilterRosterByClasses(roster, { PRIEST = true })
                    mttRoster = FilterRosterByClasses(roster, { SHAMAN = true })
                    visible = (#hymnRoster > 0) or (#mttRoster > 0)
                else
                    eligibleRoster = FilterRosterByClasses(roster, def.classes)
                    visible = #eligibleRoster > 0
                end
            end
            if visible then
                anyVisible = true
                table.insert(reportKeys, def.key)
                if def.title ~= lastTitle then
                    if lastTitle then y = y - 6 end
                    local section = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                    section:SetPoint("TOPLEFT", 12, y)
                    section:SetText(def.title)
                    table.insert(rows, section)
                    y = y - 22
                    lastTitle = def.title
                end
                local needHeader = def.combo and not comboHeaderDone[def.title]
                if needHeader then
                    comboHeaderDone[def.title] = true
                    y = y - 12 -- room for the column labels above the first row
                end
                local rowFrame = CreateFrame("Frame", nil, scrollChild)
                rowFrame:SetPoint("TOPLEFT", 8, y)
                rowFrame:SetWidth(620)
                rowFrame:SetHeight(26)
                local label = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
                label:SetPoint("LEFT", 26, 0)
                label:SetWidth(175)
                label:SetJustifyH("LEFT")
                label:SetText(def.label)
                local reportCB = MakeReportCheck(rowFrame, def.key, readOnly, 22)
                reportCB:SetPoint("LEFT", 0, 0)
                local data = GetData(def.key)

            if def.combo then
                local columns = {}
                if #hymnRoster > 0 then
                    table.insert(columns, { title = "Hymn of Hope", field = "hymn", roster = hymnRoster })
                end
                if #mttRoster > 0 then
                    table.insert(columns, { title = "Mana Tide", field = "mtt", roster = mttRoster })
                end
                local prevDD = nil
                for _, col in ipairs(columns) do
                    local field = col.field
                    local dd = MakeDropdown(rowFrame, 118, function(value)
                        data[field] = value
                        Log("DEBUG", "%s.%s = %s", def.key, field, value)
                        ScheduleSyncPush()
                    end)
                    if prevDD then
                        dd:SetPoint("LEFT", prevDD, "RIGHT", -14, 0)
                    else
                        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
                    end
                    dd:Refresh(data[field], col.roster, true, readOnly)
                    if needHeader then
                        -- One label per column, shown once above the first row.
                        local colLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        colLabel:SetPoint("BOTTOMLEFT", dd, "TOPLEFT", 20, -2)
                        colLabel:SetText(col.title)
                    end
                    prevDD = dd
                end
            elseif def.multi then
                local slots = def.slots or { "raider1", "raider2" }
                local prevDD = nil
                for idx, slotKey in ipairs(slots) do
                    local dd = MakeDropdown(rowFrame, 118, function(value)
                        data[slotKey] = value
                        Log("DEBUG", "%s.%s = %s", def.key, slotKey, value)
                        ScheduleSyncPush()
                    end)
                    if idx == 1 then
                        dd:SetPoint("LEFT", label, "RIGHT", -4, -2)
                    else
                        dd:SetPoint("LEFT", prevDD, "RIGHT", -14, 0)
                    end
                    dd:Refresh(data[slotKey], eligibleRoster, true, readOnly)
                    prevDD = dd
                end
            else
                local playerDD = MakeDropdown(rowFrame, 125, function(value)
                    data.player = value
                    Log("DEBUG", "%s.player = %s", def.key, value)
                    ScheduleSyncPush()
                end)
                playerDD:SetPoint("LEFT", label, "RIGHT", -4, -2)
                playerDD:Refresh(data.player, eligibleRoster, true, readOnly)
                if def.target then
                    local targetLabel = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    targetLabel:SetPoint("LEFT", playerDD, "RIGHT", -4, 2)
                    targetLabel:SetText("Target")
                    local eligibleTargets = FilterRosterByClasses(roster, def.targetClasses)
                    local targetDD = MakeDropdown(rowFrame, 125, function(value)
                        data.target = value
                        Log("DEBUG", "%s.target = %s", def.key, value)
                        ScheduleSyncPush()
                    end)
                    targetDD:SetPoint("LEFT", targetLabel, "RIGHT", -10, -2)
                    targetDD:Refresh(data.target, eligibleTargets, true, readOnly)
                    rowFrame.targetDD = targetDD
                end
            end

            table.insert(rows, rowFrame)
            y = y - 25
            end
        end
    end
    if not anyVisible then
        local note = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        note:SetPoint("TOPLEFT", 14, y)
        note:SetText("No eligible raiders in the raid for this tab.")
        table.insert(rows, note)
        y = y - 18
    end
    RefreshSelectAll()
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

-- "Select all" for the report checkboxes of the active tab.
selectAllCheck = CreateFrame("CheckButton", nil, scrollChild, "UICheckButtonTemplate")
selectAllCheck:SetWidth(22)
selectAllCheck:SetHeight(22)
selectAllCheck:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 8, -3)
selectAllLabel = scrollChild:CreateFontString(nil, "OVERLAY", "GameFontNormal")
selectAllLabel:SetPoint("LEFT", selectAllCheck, "RIGHT", 4, 0)
selectAllLabel:SetText("Select all")
selectAllCheck:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    for _, k in ipairs(reportKeys) do SetReported(k, on) end
    Log("DEBUG", "report select all (%s) = %s", tostring(currentTab), on and "on" or "off")
    BuildRows()
end)
selectAllCheck:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Select all", 1, 1, 1)
    GameTooltip:AddLine("Include or exclude every option on this tab when announcing.", nil, nil, nil, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
selectAllCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
selectAllCheck:Hide()
selectAllLabel:Hide()

-- Pug Tools panel: created once and shown only on the PUG tab.
pugPanel = CreateFrame("Frame", nil, scrollChild)
pugPanel:SetPoint("TOPLEFT", 0, -28)
pugPanel:SetWidth(620)
pugPanel:SetHeight(370)
pugPanel.reportChecks = {}
pugPanel:Hide()

local lootHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
lootHeading:SetPoint("TOPLEFT", 12, -4)
lootHeading:SetText("Loot")

local lootLabel = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
lootLabel:SetPoint("TOPLEFT", 36, -62)
lootLabel:SetText("Edit Loot Rules:")
do
    local cb = MakeReportCheck(pugPanel, "pug_loot", false, 22)
    cb:SetPoint("TOPLEFT", 10, -58)
    table.insert(pugPanel.reportChecks, { key = "pug_loot", cb = cb })
end

local lootEdit = CreateFrame("EditBox", "RaidAssignmentsLootRulesEdit", pugPanel, "InputBoxTemplate")
lootEdit:SetPoint("TOPLEFT", 20, -82)
lootEdit:SetWidth(400)
lootEdit:SetHeight(22)
lootEdit:SetAutoFocus(false)
lootEdit:SetMaxLetters(240)
lootEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
lootEdit:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
lootEdit:SetScript("OnEditFocusGained", function(self)
    if IsReadOnlyMode() then self:ClearFocus() end
end)
lootEdit:SetScript("OnTextChanged", function(self, userInput)
    if userInput then
        if IsReadOnlyMode() then
            self:SetText(RaidAssignmentsDB.lootRules or "")
            return
        end
        RaidAssignmentsDB.lootRules = self:GetText()
    end
end)
pugPanel.edit = lootEdit

local lootPost = MakeButton(pugPanel, "Post Loot Rules", 130, 24, function()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can post loot rules.")
        return
    end
    RaidAssignmentsDB.lootRules = lootEdit:GetText()
    PostLootRules()
end)
lootPost:SetPoint("TOPLEFT", 16, -28)
pugPanel.postButton = lootPost
RegisterCooldownButton(lootPost, "Post Loot Rules")

local buffHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
buffHeading:SetPoint("TOPLEFT", 12, -120)
buffHeading:SetText("Paladin Buffs")

pugPanel.buffDropdowns = {}
local buffY = -178
for _, def in ipairs(definitions) do
    if def.tab == "PUG" then
        local label = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        label:SetPoint("TOPLEFT", 36, buffY - 4)
        label:SetWidth(140)
        label:SetJustifyH("LEFT")
        label:SetText(def.label)
        local key = def.key
        local dd = MakeDropdown(pugPanel, 155, function(value)
            GetData(key).player = value
            Log("DEBUG", "pug buff %s = %s", key, tostring(value))
            ScheduleSyncPush()
        end)
        dd:SetPoint("TOPLEFT", 176, buffY + 2)
        local cb = MakeReportCheck(pugPanel, key, false, 22)
        cb:SetPoint("TOPLEFT", 10, buffY)
        table.insert(pugPanel.reportChecks, { key = key, cb = cb })
        table.insert(pugPanel.buffDropdowns, { key = key, dd = dd })
        buffY = buffY - 27
    end
end

local buffPost = MakeButton(pugPanel, "Post Buff Assignments", 160, 24, function()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can post buff assignments.")
        return
    end
    PostBuffAssignments()
end)
buffPost:SetPoint("TOPLEFT", 16, -144)
pugPanel.buffPostButton = buffPost
RegisterCooldownButton(buffPost, "Post Buff Assignments")

local toolsHeading = pugPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
toolsHeading:SetPoint("TOPLEFT", 12, buffY - 12)
toolsHeading:SetText("Other tools")

local mainSpec = MakeButton(pugPanel, "Main Spec Changes", 150, 24, function() end)
mainSpec:SetPoint("TOPLEFT", 16, buffY - 38)
mainSpec:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Main Spec Changes", 1, 1, 1)
    GameTooltip:AddLine("This is a mock button and is still being developed.", nil, nil, nil, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
mainSpec:SetScript("OnLeave", function() GameTooltip:Hide() end)

local announce = MakeButton(frame, "Announce assignments", 150, 26, SendAnnouncements)
announce_ref = announce
announce:SetPoint("BOTTOMLEFT", 18, 18)
RegisterCooldownButton(announce, "Announce assignments")
announce:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_TOP")
    GameTooltip:SetText("Announce assignments", 1, 1, 1)
    if currentTab == "ROSTER" then
        GameTooltip:AddLine("Not available on the Roster tab.", 1, 0.35, 0.35, true)
    elseif IsReadOnlyMode() then
        GameTooltip:AddLine("Disabled in read-only mode. Only the raid leader or an assistant can edit or announce assignments in a raid.", 1, 0.35, 0.35, true)
    else
        local okPreview, preview = pcall(MakeAnnouncement)
        if not okPreview then
            Log("ERROR", "announce tooltip preview failed: %s", tostring(preview))
            preview = {}
        end
        -- Match what will really be sent: in /raid mode the header goes out as
        -- a raid warning with different text.
        if not RaidAssignmentsDB.testMode and preview[1] == "[RaidAssignments]" and ResolveChannel() == "RAID" then
            preview[1] = RAID_WARNING_HEADER
        end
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
            GameTooltip:AddLine("Nothing is assigned and selected on this tab.", 0.7, 0.7, 0.7, true)
        end
        if count > LINE_WARNING_THRESHOLD then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("WARNING: this will send " .. count .. " lines to chat (more than " .. LINE_WARNING_THRESHOLD .. "). Sending many lines at once can trigger chat spam protection or get you silenced.", 1, 0.2, 0.2, true)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Buttons that send to chat have a " .. SEND_COOLDOWN .. " second cooldown (max " .. MAX_SENDS_PER_WINDOW .. " sends per " .. SEND_WINDOW_SECONDS .. "s).", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
announce:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function ClearCurrentTab()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
        return
    end
    Log("INFO", "clear tab %s", currentTab)
    if currentTab == "PUG" then
        RaidAssignmentsDB.lootRules = ""
    elseif currentTab == "ROSTER" then
        ResetTankStore()
        ScheduleSyncPush()
        BuildRows()
        return
    end
    for _, def in ipairs(ExpandDefinitions(GetRoster(), true)) do
        if def.tab == currentTab then
            GetAssignmentStore()[def.key] = {}
        end
    end
    ScheduleSyncPush()
    BuildRows()
end

StaticPopupDialogs["RAIDASSIGNMENTS_CLEAR_TAB"] = {
    text = "Clear all assignments on the |cffffd100%s|r tab?\n\nThis cannot be undone.",
    button1 = "Clear tab",
    button2 = CANCEL,
    OnAccept = function() ClearCurrentTab() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local clear = MakeButton(frame, "Clear this tab", 100, 26, function()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
        return
    end
    StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_TAB", tabLabels[currentTab] or tostring(currentTab))
end)
clear:SetPoint("LEFT", announce, "RIGHT", 8, 0)
clear:SetScript("OnEnter", function(self)
    if IsReadOnlyMode() then
        ShowAddonTooltip(self, "ANCHOR_TOP")
        GameTooltip:SetText("Clear this tab", 1, 1, 1)
        GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
        GameTooltip:Show()
        ApplySolidTooltipStyle(GameTooltip)
        return
    end
    ShowAddonTooltip(self, "ANCHOR_TOP")
    GameTooltip:SetText("Clear this tab", 1, 1, 1)
    GameTooltip:AddLine("Tanks assigned automatically with /mt and /ma.", nil, nil, nil, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
clear:SetScript("OnLeave", function() GameTooltip:Hide() end)

local function ClearAllTabs()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
        return
    end
    Log("INFO", "clear all tabs")
    if RaidAssignmentsDB.testMode then
        RaidAssignmentsDB.testAssignments = {}
    else
        RaidAssignmentsDB.assignments = {}
    end
    ResetTankStore()
    RaidAssignmentsDB.lootRules = ""
    ScheduleSyncPush()
    BuildRows()
    Notice("All tabs cleared.")
end

StaticPopupDialogs["RAIDASSIGNMENTS_CLEAR_ALL"] = {
    text = "|cffff2020WARNING:|r This will clear ALL assignments on ALL tabs (Roster, General, ICC, RS, Pug Tools) including the loot rules and paladin buffs.\n\nThis cannot be undone. Are you sure?",
    button1 = "Clear everything",
    button2 = CANCEL,
    OnAccept = function() ClearAllTabs() end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local clearAll = MakeButton(frame, "Clear all tabs", 100, 26, function()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can clear assignments in a raid.")
        return
    end
    StaticPopup_Show("RAIDASSIGNMENTS_CLEAR_ALL")
end)
clearAll:SetPoint("LEFT", clear, "RIGHT", 8, 0)
clearAll:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_TOP")
    GameTooltip:SetText("Clear all tabs", 1, 1, 1)
    if IsReadOnlyMode() then
        GameTooltip:AddLine("Disabled in read-only mode.", 1, 0.35, 0.35, true)
    else
        GameTooltip:AddLine("Tanks assigned automatically with /mt and /ma.", nil, nil, nil, true)
    end
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
clearAll:SetScript("OnLeave", function() GameTooltip:Hide() end)

local channelButton = MakeButton(frame, "Send to: /raid", 120, 26, function() end)
channelButton:SetPoint("LEFT", announce, "RIGHT", 8, 0)
clear:ClearAllPoints()
clear:SetPoint("LEFT", channelButton, "RIGHT", 8, 0)
local function UpdateChannelButton()
    channelButton:SetText(RaidAssignmentsDB.channel == "RW" and "Send to: /rw" or "Send to: /raid")
end
local function SetChannel(value)
    RaidAssignmentsDB.channel = (value == "RW") and "RW" or "RAID"
    UpdateChannelButton()
    Log("INFO", "announce channel set to %s", RaidAssignmentsDB.channel)
end
channelButton:SetScript("OnClick", function()
    if IsReadOnlyMode() then
        Notice("Read-only mode: only raid leader or assistant can change announcement settings in a raid.")
        return
    end
    SetChannel(RaidAssignmentsDB.channel == "RW" and "RAID" or "RW")
end)
channelButton:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_TOP")
    GameTooltip:SetText("Announcement channel", 1, 1, 1)
    GameTooltip:AddLine("Click to switch between /raid and /rw (raid warning). Posting to the raid requires raid leader or assistant; otherwise the addon operates in read-only mode. Parties always use /party.", nil, nil, nil, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
channelButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

UpdateControlPermissions = function()
    local readOnly = IsReadOnlyMode()
    local rosterTab = (currentTab == "ROSTER")
    if rosterTab then announce:Disable() end
    if readOnly then
        announce:Disable()
        clear:Disable()
        clearAll:Disable()
        channelButton:Disable()
        if pugPanel and pugPanel.postButton then pugPanel.postButton:Disable() end
        if pugPanel and pugPanel.buffPostButton then pugPanel.buffPostButton:Disable() end
    else
        if SendCooldownRemaining() <= 0 then
            if not rosterTab then announce:Enable() end
            if pugPanel and pugPanel.postButton then pugPanel.postButton:Enable() end
            if pugPanel and pugPanel.buffPostButton then pugPanel.buffPostButton:Enable() end
        end
        clear:Enable()
        clearAll:Enable()
        channelButton:Enable()
    end
end

local ShowLogWindow -- defined below
local ShowOptionsWindow -- defined below
local ShowPeersWindow -- defined below

optionsButton:SetPoint("BOTTOMRIGHT", -18, 18)

optionsButton:SetScript("OnClick", function() ShowOptionsWindow() end)
optionsButton:SetScript("OnEnter", function(self)
    ShowAddonTooltip(self, "ANCHOR_TOP")
    GameTooltip:SetText("Options", 1, 1, 1)
    GameTooltip:AddLine("Open addon options (Addon Peers, Test mode, Debug logging, and Debug Log).", nil, nil, nil, true)
    GameTooltip:Show()
    ApplySolidTooltipStyle(GameTooltip)
end)
optionsButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

refresh:SetScript("OnClick", function()
    BroadcastPeerPing("HELLO")
    if not IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
        ScheduleSyncPush()
    end
    BuildRows()
end)

local function UpdateTestButton()
    if not testButton then return end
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
    UpdateTitleIndicator()
    BuildRows()
    Log("INFO", "test mode %s", RaidAssignmentsDB.testMode and "ON" or "OFF")
    if RaidAssignmentsDB.testMode then
        DEFAULT_CHAT_FRAME:AddMessage("|cffffcc00RaidAssignments: Test mode enabled. Mock roster loaded; announcements print to local chat only.|r")
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00RaidAssignments: Test mode disabled. Live group roster and chat announcements restored.|r")
    end
end

local function UpdateDebugButton()
    if not debugButton then return end
    debugButton:SetText(RaidAssignmentsDB.debug and "Debug: ON" or "Debug: OFF")
end
local function SetDebug(on)
    if not on then Log("INFO", "debug logging disabled") end
    RaidAssignmentsDB.debug = on and true or false
    if on then Log("INFO", "debug logging enabled") end
    UpdateDebugButton()
    Notice("Debug logging " .. (on and "ON" or "OFF") .. ". Use /ras log or Options -> Log to view it.")
end

-- Options window (houses Test mode, Debug, and Log buttons)
local optionsFrame
function ShowOptionsWindow()
    if not optionsFrame then
        optionsFrame = CreateFrame("Frame", "RaidAssignmentsOptionsFrame", UIParent)
        optionsFrame:SetWidth(240) -- narrowed to fit the heading; re-fitted below
        optionsFrame:SetHeight(246)
        optionsFrame:SetPoint("CENTER", 0, 20)
        optionsFrame:EnableMouse(true)
        optionsFrame:SetMovable(true)
        optionsFrame:RegisterForDrag("LeftButton")
        optionsFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        optionsFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        optionsFrame:Hide()

        ApplySolidBlackWindow(optionsFrame, "FULLSCREEN_DIALOG")
        optionsFrame:HookScript("OnShow", function(self) ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = optionsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments Options")
        -- Just wide enough for the heading plus the corner X, and for the buttons.
        optionsFrame:SetWidth(math.max(180, (heading:GetStringWidth() or 190) + 16 + 36))

        local closeX = CreateFrame("Button", nil, optionsFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        testButton = MakeButton(optionsFrame, "Test mode: OFF", 140, 26, ToggleTestMode)
        testButton:SetPoint("TOP", optionsFrame, "TOP", 0, -50)
        testButton:SetScript("OnEnter", function(self)
            ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Test mode", 1, 1, 1)
            GameTooltip:AddLine("Loads a 25-player mock roster and prints announcements to local chat only.", nil, nil, nil, true)
            GameTooltip:Show()
            ApplySolidTooltipStyle(GameTooltip)
        end)
        testButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        debugButton = MakeButton(optionsFrame, "Debug: OFF", 140, 26, function() SetDebug(not RaidAssignmentsDB.debug) end)
        debugButton:SetPoint("TOPLEFT", testButton, "BOTTOMLEFT", 0, -12)
        debugButton:SetScript("OnEnter", function(self)
            ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Debug logging", 1, 1, 1)
            GameTooltip:AddLine("Records what the addon does (tab changes, selections, announcements, syncs, send failures) in a log you can open with the Log button. Errors are always recorded.", nil, nil, nil, true)
            GameTooltip:Show()
            ApplySolidTooltipStyle(GameTooltip)
        end)
        debugButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local logButton = MakeButton(optionsFrame, "Log", 140, 26, function() ShowLogWindow() end)
        logButton:SetPoint("TOPLEFT", debugButton, "BOTTOMLEFT", 0, -12)
        logButton:SetScript("OnEnter", function(self)
            ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Debug Log", 1, 1, 1)
            GameTooltip:AddLine("Open the scrollable, copyable debug log viewer.", nil, nil, nil, true)
            GameTooltip:Show()
            ApplySolidTooltipStyle(GameTooltip)
        end)
        logButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local peersOptButton = MakeButton(optionsFrame, "Peers", 140, 26, function() ShowPeersWindow() end)
        peersOptButton:SetPoint("TOPLEFT", logButton, "BOTTOMLEFT", 0, -12)
        peersOptButton:SetScript("OnEnter", function(self)
            ShowAddonTooltip(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Addon Peers", 1, 1, 1)
            GameTooltip:AddLine("View other players in your party or raid using RaidAssignments and their addon version.", nil, nil, nil, true)
            GameTooltip:Show()
            ApplySolidTooltipStyle(GameTooltip)
        end)
        peersOptButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

        local closeOpt = MakeButton(optionsFrame, "Close", 140, 26, function() optionsFrame:Hide() end)
        closeOpt:SetPoint("TOPLEFT", peersOptButton, "BOTTOMLEFT", 0, -12)
    end
    UpdateTestButton()
    UpdateDebugButton()
    if optionsFrame:IsShown() then
        optionsFrame:Hide()
    else
        ApplySolidBlackWindow(optionsFrame, "FULLSCREEN_DIALOG")
        optionsFrame:Show()
    end
end

-- Addon Peers window (shows class-colored peer name and version; Ping Peers has cooldown)
local PING_COOLDOWN = 5
local pingCooldownEndsAt = 0
local pingButtonRef
local pingCooldownFrame = CreateFrame("Frame")
pingCooldownFrame:Hide()

local function PingCooldownRemaining()
    local r = pingCooldownEndsAt - GetTime()
    return (r > 0) and r or 0
end

local function UpdatePingButtonState()
    if not pingButtonRef then return end
    local r = PingCooldownRemaining()
    if r > 0 then
        pingButtonRef:SetText("Wait " .. math.ceil(r) .. "s")
        pingButtonRef:Disable()
    else
        pingButtonRef:SetText("Ping Peers")
        pingButtonRef:Enable()
    end
end

pingCooldownFrame:SetScript("OnUpdate", function(self)
    if PingCooldownRemaining() > 0 then
        UpdatePingButtonState()
    else
        UpdatePingButtonState()
        self:Hide()
    end
end)

local function TriggerPeerPing(quietIfCooling)
    local r = PingCooldownRemaining()
    if r > 0 then
        if not quietIfCooling then
            Notice(string.format("Ping Peers cooldown: please wait %d more second(s).", math.ceil(r)))
        end
        UpdatePingButtonState()
        return false
    end
    pingCooldownEndsAt = GetTime() + PING_COOLDOWN
    UpdatePingButtonState()
    pingCooldownFrame:Show()
    BroadcastPeerPing("HELLO")
    return true
end

local peersFrame
local peerRowWidgets = {}

RefreshPeersWindow = function()
    if not peersFrame or not peersFrame:IsShown() then return end
    PrunePeersByCurrentGroup(true)

    for _, w in ipairs(peerRowWidgets) do
        w:Hide()
        w:SetParent(UIParent)
    end
    peerRowWidgets = {}

    local list = {}
    for name, info in pairs(peerUsers) do
        table.insert(list, {
            name = name,
            version = info.version or "?",
            class = info.class or DetectPlayerClassInGroup(name),
        })
    end
    table.sort(list, function(a, b) return a.name < b.name end)

    local parent = peersFrame.scrollChild
    local y = -4
    if #list == 0 then
        local empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
        empty:SetPoint("TOPLEFT", 8, y)
        empty:SetText("No other RaidAssignments users detected in your current group.")
        table.insert(peerRowWidgets, empty)
        parent:SetHeight(40)
        return
    end

    for _, p in ipairs(list) do
        local row = CreateFrame("Frame", nil, parent)
        row:SetPoint("TOPLEFT", 4, y)
        row:SetWidth(340)
        row:SetHeight(20)

        local nameFS = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        nameFS:SetPoint("LEFT", 4, 0)
        nameFS:SetWidth(160)
        nameFS:SetJustifyH("LEFT")
        local r, g, b = ClassColor(p.class)
        nameFS:SetTextColor(r, g, b)
        nameFS:SetText(p.name)

        local verFS = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        verFS:SetPoint("LEFT", nameFS, "RIGHT", 12, 0)
        verFS:SetWidth(120)
        verFS:SetJustifyH("LEFT")
        verFS:SetText("v" .. tostring(p.version))

        table.insert(peerRowWidgets, row)
        y = y - 22
    end
    parent:SetHeight(math.max(1, -y + 8))
end

function ShowPeersWindow()
    if not peersFrame then
        peersFrame = CreateFrame("Frame", "RaidAssignmentsPeersFrame", UIParent)
        peersFrame:SetWidth(380)
        peersFrame:SetHeight(320)
        peersFrame:SetPoint("CENTER", 20, -10)
        peersFrame:EnableMouse(true)
        peersFrame:SetMovable(true)
        peersFrame:RegisterForDrag("LeftButton")
        peersFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        peersFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        peersFrame:Hide()

        ApplySolidBlackWindow(peersFrame, "FULLSCREEN_DIALOG")
        peersFrame:HookScript("OnShow", function(self) ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

        local heading = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
        heading:SetPoint("TOPLEFT", 16, -14)
        heading:SetText("RaidAssignments Peers")

        local closeX = CreateFrame("Button", nil, peersFrame, "UIPanelCloseButton")
        closeX:SetPoint("TOPRIGHT", -2, -2)

        local colPlayer = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        colPlayer:SetPoint("TOPLEFT", 22, -42)
        colPlayer:SetWidth(160)
        colPlayer:SetJustifyH("LEFT")
        colPlayer:SetText("Player")

        local colVer = peersFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        colVer:SetPoint("LEFT", colPlayer, "RIGHT", 12, 0)
        colVer:SetWidth(120)
        colVer:SetJustifyH("LEFT")
        colVer:SetText("Version")

        local sf = CreateFrame("ScrollFrame", "RaidAssignmentsPeersScrollFrame", peersFrame, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 14, -60)
        sf:SetPoint("BOTTOMRIGHT", -34, 48)
        local sc = CreateFrame("Frame", nil, sf)
        sc:SetWidth(320)
        sc:SetHeight(1)
        sf:SetScrollChild(sc)
        peersFrame.scrollChild = sc

        local pingBtn = MakeButton(peersFrame, "Ping Peers", 95, 24, function()
            TriggerPeerPing(false)
            RefreshPeersWindow()
        end)
        pingBtn:SetPoint("BOTTOMLEFT", 16, 14)
        pingBtn:SetScript("OnEnter", function(self)
            ShowAddonTooltip(self, "ANCHOR_TOP")
            GameTooltip:SetText("Ping Peers", 1, 1, 1)
            GameTooltip:AddLine("Query party/raid members for RaidAssignments (" .. PING_COOLDOWN .. "s cooldown).", nil, nil, nil, true)
            GameTooltip:Show()
            ApplySolidTooltipStyle(GameTooltip)
        end)
        pingBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        pingButtonRef = pingBtn

        local closePeers = MakeButton(peersFrame, "Close", 80, 24, function() peersFrame:Hide() end)
        closePeers:SetPoint("BOTTOMRIGHT", -16, 14)
    end
    ApplySolidBlackWindow(peersFrame, "FULLSCREEN_DIALOG")
    peersFrame:Show()
    TriggerPeerPing(true)
    UpdatePingButtonState()
    RefreshPeersWindow()
end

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
        logFrame:EnableMouse(true)
        logFrame:SetMovable(true)
        logFrame:RegisterForDrag("LeftButton")
        logFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
        logFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        logFrame:Hide()

        ApplySolidBlackWindow(logFrame, "FULLSCREEN_DIALOG")
        logFrame:HookScript("OnShow", function(self) ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)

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
    ApplySolidBlackWindow(logFrame, "FULLSCREEN_DIALOG")
    RefreshLogWindow()
    logFrame:Show()
end

local function Toggle()
    if frame:IsShown() then
        frame:Hide()
    else
        ApplySolidBlackWindow(frame, "DIALOG")
        BroadcastPeerPing("HELLO")
        if IsReadOnlyMode() and GetAddonMessageChannel() then
            pcall(SendAddonMessage, ADDON_PREFIX, "REQ_SYNC", GetAddonMessageChannel())
        end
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
    elseif cmd == "options" then
        ShowOptionsWindow()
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
        if IsReadOnlyMode() then
            Notice("Read-only mode: only raid leader or assistant can change channel settings in a raid.")
            return
        end
        if arg == "raid" then
            SetChannel("RAID")
        elseif arg == "rw" then
            SetChannel("RW")
        end
        Notice("Announcements go to " .. (RaidAssignmentsDB.channel == "RW" and "/rw (raid warning)" or "/raid") .. " (raid leader/assistant only; otherwise read-only).")
    elseif cmd == "peers" then
        if arg == "list" then
            PrunePeersByCurrentGroup(true)
            local list = {}
            for name, info in pairs(peerUsers) do
                table.insert(list, name .. " (v" .. tostring(info.version) .. ")")
            end
            table.sort(list)
            if #list > 0 then
                Notice("Detected peers (" .. #list .. "): " .. table.concat(list, ", "))
            else
                Notice("No other RaidAssignments users detected in your current group.")
            end
        else
            ShowPeersWindow()
        end
    elseif cmd == "sync" then
        if IsReadOnlyMode() then
            local ch = GetAddonMessageChannel()
            if ch then
                pcall(SendAddonMessage, ADDON_PREFIX, "REQ_SYNC", ch)
                Notice("Requested assignment sync from raid leader/assistants.")
            else
                Notice("You are not in a group.")
            end
        else
            ScheduleSyncPush()
            Notice("Pushing assignments to raid peers...")
        end
    elseif cmd == "help" then
        Notice("/ras - open window; /ras options; /ras peers [list]; /ras test; /ras sync; /ras debug [on|off|echo]; /ras log [clear]; /ras channel [raid|rw]")
    else
        Toggle()
        Notice(frame:IsShown() and "window opened." or "window closed.")
    end
end

local function DecodeVal(v)
    if not v or v == "-" or v == "" then return nil end
    return v
end

local function HandleAddonMessage(prefix, message, channel, sender)
    if prefix ~= ADDON_PREFIX or not message then return end
    local cleanSender = StripRealm(sender)
    local me = StripRealm(UnitName("player"))
    if not cleanSender or cleanSender == me then return end

    local parts = {}
    for field in (message .. "\t"):gmatch("([^\t]*)\t") do
        table.insert(parts, field)
    end
    local op = parts[1]

    if op == "HELLO" or op == "ACK" then
        RecordPeer(cleanSender, parts[2], parts[3])
        UpdateHeaderStatus()
        if op == "HELLO" then
            BroadcastPeerPing("ACK")
            if not IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
                ScheduleSyncPush()
            end
        end
        return
    end

    if op == "REQ_SYNC" then
        RecordPeer(cleanSender, "?", nil)
        UpdateHeaderStatus()
        if not IsReadOnlyMode() and not RaidAssignmentsDB.testMode then
            ScheduleSyncPush()
        end
        return
    end

    -- State-mutating sync packets are only accepted from raid leader/assistant
    -- (or party members in a 5-man group).
    if not SenderCanPushSync(cleanSender) then
        Log("DEBUG", "ignored sync packet (%s) from non-privileged sender %s", tostring(op), cleanSender)
        return
    end

    if op == "SYNC_BEGIN" then
        local seq = parts[2] or "0"
        stagedSyncs[cleanSender] = {
            seq = seq,
            assignments = {},
            tanks = {},
        }
    elseif op == "A" then
        local seq, key, p, t = parts[2], parts[3], parts[4], parts[5]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                player = DecodeVal(p),
                target = DecodeVal(t),
            }
        end
    elseif op == "C" then
        local seq, key = parts[2], parts[3]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                hymn = DecodeVal(parts[4]),
                mtt = DecodeVal(parts[5]),
            }
        end
    elseif op == "M" then
        local seq, key = parts[2], parts[3]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq and key and key ~= "" then
            st.assignments[key] = {
                raider1 = DecodeVal(parts[4]),
                raider2 = DecodeVal(parts[5]),
                raider3 = DecodeVal(parts[6]),
                raider4 = DecodeVal(parts[7]),
            }
        end
    elseif op == "T" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq then
            st.tanks = {
                mt = DecodeVal(parts[3]),
                ma = DecodeVal(parts[4]),
                third = DecodeVal(parts[5]),
                heal1 = DecodeVal(parts[6]),
                heal2 = DecodeVal(parts[7]),
                heal3 = DecodeVal(parts[8]),
                heal4 = DecodeVal(parts[9]),
                heal5 = DecodeVal(parts[10]),
                heal6 = DecodeVal(parts[11]),
            }
        end
    elseif op == "SYNC_END" then
        local seq = parts[2]
        local st = stagedSyncs[cleanSender]
        if st and st.seq == seq then
            RecordPeer(cleanSender, nil, nil)
            UpdateHeaderStatus()
            RaidAssignmentsDB.assignments = st.assignments
            RaidAssignmentsDB.rosterTanks = st.tanks
            stagedSyncs[cleanSender] = nil
            Log("INFO", "applied synced assignments from %s (seq=%s)", cleanSender, tostring(seq))
            if frame:IsShown() and not RaidAssignmentsDB.testMode then
                BuildRows()
            end
        end
    end
end

local rosterSettleFrame = CreateFrame("Frame")
rosterSettleFrame:Hide()
local rosterSettleDelay = 0

local function SyncGroupStateNow(announceJoin)
    local size = (GetNumRaidMembers() > 0) and GetNumRaidMembers() or GetNumPartyMembers()
    PrunePeersByCurrentGroup(true)
    if announceJoin and size > 0 then
        BroadcastPeerPing("HELLO")
        if IsReadOnlyMode() and GetAddonMessageChannel() then
            pcall(SendAddonMessage, ADDON_PREFIX, "REQ_SYNC", GetAddonMessageChannel())
        end
    end
    UpdateTitleIndicator()
    UpdateHeaderStatus()
    if frame:IsShown() then
        ApplySolidBlackWindow(frame, "DIALOG")
        BuildRows()
    end
    if RefreshPeersWindow then RefreshPeersWindow() end
end

rosterSettleFrame:SetScript("OnUpdate", function(self, elapsed)
    rosterSettleDelay = rosterSettleDelay - elapsed
    if rosterSettleDelay <= 0 then
        self:Hide()
        SyncGroupStateNow(false)
    end
end)

local lastGroupSize
local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("RAID_ROSTER_UPDATE")
events:RegisterEvent("PARTY_MEMBERS_CHANGED")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        RaidAssignmentsDB = CopyDefaults(defaults, RaidAssignmentsDB)
        currentTab = RaidAssignmentsDB.activeTab or "ICC"
        if currentTab == "LK" then currentTab = "ICC" end
        -- Test mode never persists: always start a session with it off and
        -- drop any leftover fake data.
        RaidAssignmentsDB.testMode = false
        RaidAssignmentsDB.testAssignments = nil
        RaidAssignmentsDB.testRosterTanks = nil
        if RaidAssignmentsDB.channel ~= "RW" then RaidAssignmentsDB.channel = "RAID" end
        ApplySolidBlackWindow(frame, "DIALOG")
        UpdateTestButton()
        UpdateDebugButton()
        UpdateChannelButton()
        UpdateTitleIndicator()
        UpdateHeaderStatus()
        Log("INFO", "loaded v%s, channel=%s", tostring(GetAddOnMetadata(ADDON, "Version")), RaidAssignmentsDB.channel)
    elseif event == "CHAT_MSG_ADDON" then
        HandleAddonMessage(arg1, arg2, arg3, arg4)
    else
        local size = (GetNumRaidMembers() > 0) and GetNumRaidMembers() or GetNumPartyMembers()
        local joinedOrChanged = (size ~= lastGroupSize)
        if joinedOrChanged then
            lastGroupSize = size
            Log("DEBUG", "group changed (%s): size=%d", event, size)
        end
        SyncGroupStateNow(joinedOrChanged and size > 0)
        rosterSettleDelay = 0.25
        rosterSettleFrame:Show()
    end
end)
