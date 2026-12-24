-- RaidAssignments - DKPUI.lua
-- Small widget helpers shared by the DKP windows (DKPManager.lua, DKPWindow.lua, DKPBidUI.lua).

local ADDON, RA = ...
local DKP = RA.DKP
local UI = {}
DKP.UI = UI

local uid = 0
local function Name(prefix)
    uid = uid + 1
    return "RaidAssignmentsDKP" .. prefix .. uid
end
UI.Name = Name

UI.GOLD = "|cffffd100"
UI.GREEN = "|cff44ff44"
UI.RED = "|cffff5555"
UI.GREY = "|cff888888"
UI.BLUE = "|cff66ccff"

function UI.Round(v) return math.floor(v + 0.5) end

-- A label. point defaults to TOPLEFT of its parent.
function UI.Text(parent, font, text, x, y, width, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", x or 0, y or 0)
    if width then fs:SetWidth(width) end
    fs:SetJustifyH(justify or "LEFT")
    if text then fs:SetText(text) end
    return fs
end

-- Edit boxes that take an item link when it is shift-clicked while they have focus.
local linkBoxes = {}
local hooked = false
local function HookLinks()
    if hooked then return end
    hooked = true
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        if not link then return end
        for _, eb in ipairs(linkBoxes) do
            if eb:IsVisible() and eb:HasFocus() then eb:Insert(link) return end
        end
    end)
end

function UI.Edit(parent, width, numeric, maxLetters, acceptsLinks)
    local eb = CreateFrame("EditBox", Name("Edit"), parent, "InputBoxTemplate")
    eb:SetWidth(width)
    eb:SetHeight(20)
    eb:SetAutoFocus(false)
    if numeric then eb:SetNumeric(true) end
    eb:SetMaxLetters(maxLetters or 60)
    eb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    if acceptsLinks then
        HookLinks()
        linkBoxes[#linkBoxes + 1] = eb
    end
    return eb
end

function UI.Check(parent, label, onClick)
    local cb = CreateFrame("CheckButton", Name("Check"), parent, "UICheckButtonTemplate")
    cb:SetWidth(24)
    cb:SetHeight(24)
    _G[cb:GetName() .. "Text"]:SetText(label)
    cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
    return cb
end

function UI.Button(parent, text, width, onClick)
    return RA.MakeButton(parent, text, width, 22, onClick)
end

function UI.Backdrop(f)
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0, 0, 0, 0.6)
    f:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
end

function UI.Pane(parent)
    local p = CreateFrame("Frame", nil, parent)
    UI.Backdrop(p)
    return p
end

-- A standard movable window. posKey saves its position.
function UI.Window(globalName, width, height, posKey, title)
    local f = CreateFrame("Frame", globalName, UIParent)
    f:SetWidth(width)
    f:SetHeight(height)
    f:SetPoint("CENTER", 20, 0)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        RA.SaveWindowPos(self, posKey)
    end)
    f:Hide()
    RA.RestoreWindowPos(f, posKey)
    RA.ApplySolidBlackWindow(f, "FULLSCREEN_DIALOG")
    f:HookScript("OnShow", function(self) RA.ApplySolidBlackWindow(self, "FULLSCREEN_DIALOG") end)
    f.heading = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    f.heading:SetPoint("TOPLEFT", 16, -14)
    f.heading:SetText(title)
    CreateFrame("Button", nil, f, "UIPanelCloseButton"):SetPoint("TOPRIGHT", -2, -2)
    return f
end

-- Scroll area inside a pane. Returns the scroll frame and its child (width = contentWidth).
function UI.Scroll(pane, contentWidth)
    local sf = CreateFrame("ScrollFrame", Name("Scroll"), pane, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 4, -4)
    sf:SetPoint("BOTTOMRIGHT", -26, 4)
    local child = CreateFrame("Frame", nil, sf)
    child:SetWidth(contentWidth)
    child:SetHeight(1)
    sf:SetScrollChild(child)
    return sf, child
end

-- A pooled list of rows. cols = { { width, font, justify }, ... }. onClick(data) when a row is clicked.
-- list.Set(items, render) where render(item) returns a table of column texts and whether
-- the row is selected, and optionally a text color prefix is part of the texts.
-- A third return value adds a tree gutter before the first column: "open" or "closed"
-- shows a -/+ button that calls onToggle(data), false only indents, nil means no gutter.
local ROW_H = 19
local TOGGLE_W = 16
function UI.List(child, cols, onClick, onToggle)
    local L = { rows = {} }
    local width = 0
    for _, c in ipairs(cols) do width = width + c[1] end
    local function Row(i)
        local row = L.rows[i]
        if row then return row end
        row = CreateFrame("Button", nil, child)
        row:SetWidth(width + 8)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.sel = row:CreateTexture(nil, "BACKGROUND")
        row.sel:SetAllPoints()
        row.sel:SetTexture(1, 0.82, 0, 0.25)
        row.c = {}
        local x = 4
        for k, c in ipairs(cols) do
            local fs = row:CreateFontString(nil, "OVERLAY", c[2] or "GameFontHighlightSmall")
            fs:SetPoint("LEFT", x, 0)
            fs:SetWidth(c[1] - 4)
            fs:SetHeight(ROW_H) -- one line per cell: long text is truncated instead of wrapping into the next row
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            fs:SetJustifyH(c[3] or "LEFT")
            row.c[k] = fs
            x = x + c[1]
        end
        row:SetScript("OnClick", function(self) if onClick then onClick(self.item) end end)
        if onToggle then
            row.toggle = CreateFrame("Button", nil, row)
            row.toggle:SetWidth(14)
            row.toggle:SetHeight(14)
            row.toggle:SetPoint("LEFT", 3, 0)
            row.toggle:SetScript("OnClick", function() onToggle(row.item) end)
        end
        L.rows[i] = row
        return row
    end
    function L.Set(items, render)
        for i, item in ipairs(items) do
            local row = Row(i)
            row.item = item
            local texts, selected, tree = render(item)
            for k = 1, #cols do row.c[k]:SetText(texts[k] or "") end
            if row.toggle then
                local gutter = tree ~= nil and TOGGLE_W or 0
                row.c[1]:SetPoint("LEFT", 4 + gutter, 0)
                row.c[1]:SetWidth(cols[1][1] - 4 - gutter)
                if tree == "open" or tree == "closed" then
                    local tex = "Interface\\Buttons\\UI-" .. (tree == "open" and "Minus" or "Plus") .. "Button-"
                    row.toggle:SetNormalTexture(tex .. "Up")
                    row.toggle:SetPushedTexture(tex .. "Down")
                    row.toggle:Show()
                else
                    row.toggle:Hide()
                end
            end
            if selected then row.sel:Show() else row.sel:Hide() end
            row:Show()
        end
        for i = #items + 1, #L.rows do L.rows[i]:Hide() end
        child:SetHeight(math.max(1, #items * ROW_H))
    end
    return L
end

-- Column header strip (plain labels; sortable ones get a click handler).
function UI.Headers(parent, x, y, cols, onSort)
    local out = {}
    local cx = x
    for k, c in ipairs(cols) do
        local b = CreateFrame("Button", nil, parent)
        b:SetPoint("TOPLEFT", cx, y)
        b:SetWidth(c.width)
        b:SetHeight(16)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetAllPoints()
        fs:SetJustifyH(c.justify or "LEFT")
        fs:SetText(c.text)
        b.fs = fs
        b.key = c.key
        if c.key and onSort then b:SetScript("OnClick", function(self) onSort(self.key) end) end
        out[k] = b
        cx = cx + c.width
    end
    return out
end

function UI.ClassName(token)
    if not token then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token
end

function UI.TimeLeft(endsAt)
    local left = math.max(0, math.ceil(endsAt - GetTime()))
    return ("%d:%02d"):format(math.floor(left / 60), left % 60)
end
