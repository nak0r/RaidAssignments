-- RaidAssignments - DKPExport.lua
-- Export window: standings (raid / guild / everyone) or the log (as filtered in the Log
-- tab), as plain text, CSV or an HTML table. The text lands in a box to copy (Ctrl+C).
-- Opened from the DKP Manager ("Export...") or the Log tab ("Export"); /ras dkp export.

local ADDON, RA = ...
local DKP = RA.DKP

local E = { what = "standings", scope = "raid", format = "text" }

-- Set by DKPWindow.lua: the log rows as currently filtered in the Log tab.
DKP.ExportLogRows = DKP.ExportLogRows or function() return {} end

local function Db() return DKP.Db() end
local function Round(v) return math.floor((tonumber(v) or 0) + 0.5) end

-- Item links and colours ---------------------------------------------------------------------------

local function HtmlEscape(s)
    return (tostring(s or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

-- Text with WoW escapes turned into plain text, or into HTML (item links to Wowhead).
local function CleanText(s, html)
    s = tostring(s or "")
    local out, pos = {}, 1
    while true do
        local a, b, color, id, name = s:find("|c(%x%x%x%x%x%x%x%x)|Hitem:(%d+)[^|]*|h%[(.-)%]|h|r", pos)
        if not a then break end
        local before = s:sub(pos, a - 1)
        out[#out + 1] = html and HtmlEscape(before) or before
        if html then
            out[#out + 1] = ('<a href="https://www.wowhead.com/wotlk/item=%s" style="color:#%s">[%s]</a>'):format(
                id, color:sub(3), HtmlEscape(name))
        else
            out[#out + 1] = "[" .. name .. "]"
        end
        pos = b + 1
    end
    local tail = s:sub(pos)
    out[#out + 1] = html and HtmlEscape(tail) or tail
    local text = table.concat(out)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    return text
end

local function ClassHex(token)
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if not c then return nil end
    return ("%02x%02x%02x"):format(math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255))
end

-- Data ------------------------------------------------------------------------------------------------

local function ClassName(token)
    return token and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token) or ""
end

-- { columns, rows } where a row is { cells..., class = token } and numeric columns are marked.
local function StandingsData(scope)
    local names = {}
    if scope == "raid" then
        for _, m in ipairs(RA.GetRoster()) do names[m.name] = m.class or true end
        for name in pairs(Db().standby or {}) do if not names[name] then names[name] = true end end
    elseif scope == "guild" then
        for _, name in ipairs(DKP.GuildMains()) do names[name] = true end
    else
        for name in pairs(DKP.AllPlayers()) do names[name] = true end
    end
    local rows = {}
    for name, class in pairs(names) do
        local r = DKP.Get(name)
        local gi = DKP.GuildInfo(DKP.MainOf(name)) or DKP.GuildInfo(name)
        local ext = Db().externals[name]
        local token = (type(class) == "string" and class) or (gi and gi.class) or (ext and ext.class)
        rows[#rows + 1] = {
            name .. ((r and r.main) and (" (" .. r.main .. ")") or ""),
            ClassName(token),
            gi and gi.rankName or (ext and "external") or "",
            r and Round(r.net) or "", r and Round(r.total) or "", r and Round(r.spent) or "",
            class = token, net = r and r.net or -math.huge, sortName = name,
        }
    end
    table.sort(rows, function(a, b)
        if a.net ~= b.net then return a.net > b.net end
        return a.sortName < b.sortName
    end)
    return { "Name", "Class", "Rank", "Net", "Total", "Spent" }, rows, { [4] = true, [5] = true, [6] = true }
end

local function LogData()
    local rows = {}
    for _, r in ipairs(DKP.ExportLogRows() or {}) do
        local delta = (r.sumG or 0) - (r.sumS or 0)
        if (r.n or 1) > 1 and r.kind ~= "decay" then delta = (r.perG or 0) - (r.perS or 0) end
        rows[#rows + 1] = { date("%Y-%m-%d %H:%M", r.t), r.name or "", r.kind or "", delta, r.reason or "",
            r.by or "", r.roll or "", undone = r.undone }
    end
    return { "Time", "Player", "Type", "DKP", "Reason", "By", "Roll" }, rows, { [4] = true, [7] = true }
end

-- Formats -------------------------------------------------------------------------------------------------

local function AsText(cols, rows, numeric)
    local width = {}
    local cells = {}
    for k, c in ipairs(cols) do width[k] = #c end
    for i, row in ipairs(rows) do
        cells[i] = {}
        for k = 1, #cols do
            local v = CleanText(row[k]) .. ((k == 5 and row.undone) and " (undone)" or "") -- log rows only
            cells[i][k] = v
            if #v > width[k] then width[k] = math.min(#v, 60) end
        end
    end
    local function Line(vals)
        local parts = {}
        for k, v in ipairs(vals) do
            v = v:sub(1, width[k])
            local pad = (" "):rep(width[k] - #v)
            parts[k] = numeric[k] and (pad .. v) or (v .. pad)
        end
        return (table.concat(parts, "  "):gsub("%s+$", ""))
    end
    local lines = { Line(cols) }
    local rule = {}
    for k = 1, #cols do rule[k] = ("-"):rep(width[k]) end
    lines[#lines + 1] = table.concat(rule, "  ")
    for _, c in ipairs(cells) do lines[#lines + 1] = Line(c) end
    return table.concat(lines, "\n")
end

local function CsvCell(v)
    v = CleanText(v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end

local function AsCsv(cols, rows, withStatus)
    local head = {}
    for k, c in ipairs(cols) do head[k] = CsvCell(c) end
    if withStatus then head[#head + 1] = "Status" end
    local lines = { table.concat(head, ",") }
    for _, row in ipairs(rows) do
        local out = {}
        for k = 1, #cols do out[k] = CsvCell(row[k]) end
        if withStatus then out[#out + 1] = row.undone and "undone" or "" end
        lines[#lines + 1] = table.concat(out, ",")
    end
    return table.concat(lines, "\n")
end

local function AsHtml(cols, rows, numeric, title)
    local out = {
        "<table style=\"border-collapse:collapse;font-family:Verdana,sans-serif;font-size:12px;background:#111;color:#ddd\">",
        "<caption style=\"text-align:left;font-weight:bold;padding:4px\">" .. HtmlEscape(title) .. "</caption>",
        "<tr>",
    }
    for _, c in ipairs(cols) do
        out[#out + 1] = "<th style=\"text-align:left;padding:3px 8px;border-bottom:1px solid #555;color:#ffd100\">" .. HtmlEscape(c) .. "</th>"
    end
    out[#out + 1] = "</tr>"
    for _, row in ipairs(rows) do
        out[#out + 1] = row.undone and "<tr style=\"color:#777;text-decoration:line-through\">" or "<tr>"
        for k = 1, #cols do
            local cell = CleanText(row[k], true)
            local style = "padding:2px 8px" .. (numeric[k] and ";text-align:right" or "")
            local hex = (k == 1) and ClassHex(row.class)
            if hex and not row.undone then style = style .. ";color:#" .. hex end
            out[#out + 1] = ("<td style=\"%s\">%s</td>"):format(style, cell)
        end
        out[#out + 1] = "</tr>"
    end
    out[#out + 1] = "</table>"
    return table.concat(out, "\n")
end

local SCOPE_LABELS = { raid = "raid + standby", guild = "guild", all = "everyone" }

local function Build()
    local cols, rows, numeric
    local title
    if E.what == "log" then
        cols, rows, numeric = LogData()
        title = ("DKP log - %s"):format(date("%Y-%m-%d %H:%M"))
    else
        cols, rows, numeric = StandingsData(E.scope)
        title = ("DKP standings (%s) - %s"):format(SCOPE_LABELS[E.scope] or E.scope, date("%Y-%m-%d %H:%M"))
    end
    if E.format == "csv" then return AsCsv(cols, rows, E.what == "log"), #rows end
    if E.format == "html" then return AsHtml(cols, rows, numeric, title), #rows end
    return title .. "\n\n" .. AsText(cols, rows, numeric), #rows
end
DKP.ExportText = function(what, scope, format)
    E.what, E.scope, E.format = what or E.what, scope or E.scope, format or E.format
    return Build()
end

-- Window -------------------------------------------------------------------------------------------------

local function Refresh()
    if not E.frame or not E.frame:IsShown() then return end
    local UI = DKP.UI
    local function Mark(btn, on) btn:SetText((on and UI.GOLD or "") .. btn.label .. (on and "|r" or "")) end
    for key, b in pairs(E.whatButtons) do Mark(b, E.what == key) end
    for key, b in pairs(E.scopeButtons) do
        Mark(b, E.scope == key)
        if E.what == "log" then b:Disable() else b:Enable() end
    end
    for key, b in pairs(E.formatButtons) do Mark(b, E.format == key) end
    local text, n = Build()
    E.box:SetText(text)
    E.count:SetText(("%d rows%s"):format(n, E.what == "log" and " (as filtered in the Log tab)" or ""))
    E.box:HighlightText()
    E.box:SetFocus()
end

function DKP.ShowExport(what)
    local UI = DKP.UI
    if what then E.what = what end
    if not E.frame then
        local f = UI.Window("RaidAssignmentsDKPExport", 640, 440, "dkpExport", "DKP Export (Ctrl+C to copy)")
        E.frame = f
        local function Row(y, label, items, key, store)
            UI.Text(f, "GameFontNormal", label, 16, y - 4)
            local x = 80
            for _, it in ipairs(items) do
                local b = UI.Button(f, it[2], it[3], function() E[key] = it[1]; Refresh() end)
                b.label = it[2]
                b:SetPoint("TOPLEFT", x, y)
                store[it[1]] = b
                x = x + it[3] + 3
            end
        end
        E.whatButtons, E.scopeButtons, E.formatButtons = {}, {}, {}
        Row(-40, "Export", { { "standings", "Standings", 90 }, { "log", "Log", 60 } }, "what", E.whatButtons)
        Row(-64, "Who", { { "raid", "Raid + standby", 110 }, { "guild", "Guild", 64 }, { "all", "Everyone", 80 } }, "scope", E.scopeButtons)
        Row(-88, "Format", { { "text", "Text", 60 }, { "csv", "CSV", 60 }, { "html", "HTML", 60 } }, "format", E.formatButtons)
        E.count = UI.Text(f, "GameFontDisableSmall", "", 300, -92, 320, "RIGHT")

        local pane = UI.Pane(f)
        pane:SetPoint("TOPLEFT", 14, -116)
        pane:SetPoint("BOTTOMRIGHT", -14, 50)
        local sf = CreateFrame("ScrollFrame", UI.Name("ExportScroll"), pane, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 6, -6)
        sf:SetPoint("BOTTOMRIGHT", -28, 6)
        E.box = CreateFrame("EditBox", nil, sf)
        E.box:SetMultiLine(true)
        E.box:SetMaxLetters(0)
        E.box:SetAutoFocus(false)
        E.box:SetFontObject(ChatFontNormal)
        E.box:SetWidth(580)
        E.box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        sf:SetScrollChild(E.box)
        UI.Text(f, "GameFontDisableSmall", "Text and CSV turn item links into [Item]. HTML links items to Wowhead and colours names by class.",
            16, -400, 500)
        local close = UI.Button(f, "Close", 80, function() f:Hide() end)
        close:SetPoint("BOTTOMRIGHT", -16, 16)
        f:SetScript("OnShow", Refresh)
    end
    RA.ApplySolidBlackWindow(E.frame, "FULLSCREEN_DIALOG")
    E.frame:Show()
    Refresh()
end
