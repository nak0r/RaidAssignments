-- RaidAssignments - MinimapButton.lua
-- SoulShatter logo button on the minimap edge.
-- Same clicks as the on-screen widget:
--   Left-click: assignments popup in a raid / test mode; main window otherwise
--   Middle-click: open/close the main window (same as /ras)
--   Right-click: Widget settings
--   Drag: move it around the minimap (position is saved)
-- /ras minimap            show/hide the button
-- /ras minimap dark|light pick the guild logo style (the default crown logo
--                         has no dark/light variant)
-- /ras minimap default|guild pick the logo set (shared with the widget)

local ADDON, RA = ...
local UI = RA.UI

local SIZE = 36

local button

local function Settings()
    RaidAssignmentsDB = RaidAssignmentsDB or {}
    if type(RaidAssignmentsDB.minimap) ~= "table" then RaidAssignmentsDB.minimap = {} end
    local s = RaidAssignmentsDB.minimap
    if type(s.angle) ~= "number" then s.angle = 220 end
    if s.style ~= "light" then s.style = "dark" end
    return s
end

-- Places the button on the minimap edge at the saved angle. Works with the
-- default round minimap and with square minimap addons (GetMinimapShape).
local function UpdatePosition()
    if not button then return end
    local angle = math.rad(Settings().angle)
    local x, y = math.cos(angle), math.sin(angle)
    local radius = (Minimap:GetWidth() / 2) + 6
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    if shape == "SQUARE" then
        -- Push the point out to the square's edge.
        local m = math.max(math.abs(x), math.abs(y))
        x, y = x / m, y / m
        radius = radius - 4
    end
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", x * radius, y * radius)
end

local function UpdateIcon()
    if UI.RefreshHover then UI.RefreshHover() end -- redraws the logo too
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    Settings().angle = math.deg(math.atan2(cy - my, cx - mx)) % 360
    UpdatePosition()
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("RaidAssignments", 1, 0.82, 0)
    GameTooltip:AddLine("Made for <SoulShatter>", 0.9, 0.1, 0.1)
    GameTooltip:AddLine(" ")
    local popup = UI.WidgetPopupApplies and UI.WidgetPopupApplies()
    GameTooltip:AddDoubleLine("Left-click", popup and "Assignments popup" or "Open / close", 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine("Right-click", "Widget settings", 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine("Middle-click", "Open / close", 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:AddDoubleLine("Drag", "Move button", 1, 1, 1, 0.8, 0.8, 0.8)
    GameTooltip:Show()
end

local function Create()
    if button then return end
    button = CreateFrame("Button", "RaidAssignmentsMinimapButton", Minimap)
    button:SetWidth(SIZE)
    button:SetHeight(SIZE)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
    button:RegisterForDrag("LeftButton")

    -- The logo has its own red ring, so no tracking border is drawn.
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    button.icon = icon

    button:SetScript("OnClick", function(self, mouse)
        GameTooltip:Hide()
        if mouse == "MiddleButton" then
            if UI.HideWidgetPopup then UI.HideWidgetPopup() end
            if UI.ToggleMainWindow then UI.ToggleMainWindow() end
        elseif mouse == "RightButton" then
            if UI.ShowWidgetWindow then UI.ShowWidgetWindow()
            elseif UI.ShowOptionsWindow then UI.ShowOptionsWindow() end
        elseif UI.WidgetPopupApplies and UI.WidgetPopupApplies() and UI.ToggleWidgetPopup then
            UI.ToggleWidgetPopup(self) -- assignments popup in a raid/test mode
        else
            if UI.HideWidgetPopup then UI.HideWidgetPopup() end
            if UI.ToggleMainWindow then UI.ToggleMainWindow() end
        end
    end)
    button:SetScript("OnDragStart", function(self)
        GameTooltip:Hide()
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- Same hover/press effect and colour as the widget. Must come after the
    -- SetScript calls above, which would otherwise replace its hooks.
    UI.AttachHover(button, SIZE, function() return Settings().style end)

    UpdateIcon()
    UpdatePosition()
    if Settings().hide then button:Hide() else button:Show() end
end

-- Shows or hides the minimap button (Widget window checkbox).
function UI.SetMinimapShown(on)
    Create()
    Settings().hide = not on
    if on then button:Show() else button:Hide() end
    if UI.RefreshWidgetSettings then UI.RefreshWidgetSettings() end
end

function UI.IsMinimapShown()
    return not Settings().hide
end

-- /ras minimap [dark|light|default|guild]
function UI.MinimapCommand(arg)
    Create()
    local s = Settings()
    if arg == "default" or arg == "guild" then
        -- SetLogoSet rejects "guild" (with its own notice) when the guild
        -- logo files are not present.
        if UI.SetLogoSet and UI.SetLogoSet(arg) then
            s.hide = false
            button:Show()
            RA.Notice("minimap button uses the " .. arg .. " logo (same choice as the widget).")
        end
        return
    end
    if arg == "dark" or arg == "light" then
        s.style = arg
        s.hide = false
        UpdateIcon()
        button:Show()
        if UI.LogoSet and UI.LogoSet() == "default" then
            RA.Notice("minimap button style saved as " .. arg .. " for the guild logo; the default crown logo is showing.")
        else
            RA.Notice("minimap button uses the " .. arg .. " logo.")
        end
        if UI.RefreshWidgetSettings then UI.RefreshWidgetSettings() end
        return
    end
    UI.SetMinimapShown(s.hide) -- toggle
    RA.Notice("minimap button " .. (s.hide and "hidden (/ras minimap to show it again)." or "shown."))
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    Create()
end)
