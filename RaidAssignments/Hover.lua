-- RaidAssignments - Hover.lua
-- Shared drawing for the logo buttons (on-screen widget and minimap button):
-- logo colour and hover effect. Both are set in the Widget window and stored
-- in RaidAssignmentsDB.widget:
--   logoSet                which artwork: "default" (crown, img\default;
--                          no dark/light variant) or "guild" (SoulShatter
--                          logo, img\guild, in the button's dark/light style).
--                          Guild is only offered when every guild file is
--                          present (UI.GuildFilesAvailable); otherwise the
--                          effective set falls back to "default".
--   logoMode / logoColor   lettering + ring: "default" (original image),
--                          "class" (player's class colour) or "custom"
--   glowMode / color       hover colour, same three modes ("default" is the
--                          selected logo set's accent: crown frost blue or
--                          guild SoulShatter red)
--   borderMode / borderColor window border colour for every addon window:
--                          "logo" (selected logo colour), "class" or "custom"
--   hover                  the hover effect:
--   "glow"     soft halo behind the logo, in the chosen colour
--   "brighten" dark logo: lifts the black towards the colour (additive)
--              light logo: tints the white towards the colour (multiply)
--   "grow"     logo grows 10% with a weaker halo
--   "none"     no effect

local ADDON, RA = ...
local UI = RA.UI

local IMG = "Interface\\AddOns\\" .. ADDON .. "\\img\\"
UI.IMG_PATH = IMG
local GUILD_IMG = IMG .. "guild\\"
local DEFAULT_IMG = IMG .. "default\\"
UI.GUILD_IMG_PATH = GUILD_IMG
UI.DEFAULT_IMG_PATH = DEFAULT_IMG
local FADE_TIME = 0.15
local DEFAULT_COLOR = { r = 1, g = 0.1, b = 0.1 } -- guild logo's SoulShatter red

UI.HOVER_EFFECTS = { "glow", "brighten", "grow", "none" }
UI.HOVER_LABELS = { glow = "Glow", brighten = "Brighten", grow = "Grow + glow", none = "None" }
UI.HOVER_DEFAULT_COLOR = DEFAULT_COLOR
-- Red of the logo's lettering (the ring is a little brighter).
local LOGO_RED = { r = 239 / 255, g = 17 / 255, b = 24 / 255 }
UI.LOGO_DEFAULT_COLOR = LOGO_RED
-- Frost blue of the default crown's ring (RGB 70, 182, 240; sampled from the
-- art by img\default\build_default_crown.py).
local CROWN_BLUE = { r = 70 / 255, g = 182 / 255, b = 240 / 255 }
UI.CROWN_DEFAULT_COLOR = CROWN_BLUE
UI.COLOR_MODES = { default = true, class = true, custom = true }
UI.LOGO_SETS = { default = true, guild = true }
UI.LOGO_SET_LABELS = { default = "Default", guild = "Guild" }

local function ValidColor(c) return type(c) == "table" and tonumber(c.r) and tonumber(c.g) and tonumber(c.b) end

function UI.HoverSettings()
    RaidAssignmentsDB = RaidAssignmentsDB or {}
    if type(RaidAssignmentsDB.widget) ~= "table" then RaidAssignmentsDB.widget = {} end
    local s = RaidAssignmentsDB.widget
    if not UI.HOVER_LABELS[s.hover or ""] then s.hover = "glow" end
    -- Glow colour: s.glowMode + the custom colour in s.color.
    if not ValidColor(s.color) then
        s.color = { r = DEFAULT_COLOR.r, g = DEFAULT_COLOR.g, b = DEFAULT_COLOR.b }
    end
    if not UI.COLOR_MODES[s.glowMode or ""] then
        -- Builds before glowMode only had a custom colour: keep a colour the
        -- player already picked.
        local c = s.color
        local isDefault = math.abs(c.r - DEFAULT_COLOR.r) < 0.01 and math.abs(c.g - DEFAULT_COLOR.g) < 0.01 and math.abs(c.b - DEFAULT_COLOR.b) < 0.01
        s.glowMode = isDefault and "default" or "custom"
    end
    -- Logo colour (lettering + ring): s.logoMode + the custom colour in s.logoColor.
    if not ValidColor(s.logoColor) then
        s.logoColor = { r = LOGO_RED.r, g = LOGO_RED.g, b = LOGO_RED.b }
    end
    if not UI.COLOR_MODES[s.logoMode or ""] then s.logoMode = "default" end
    -- Window border colour: s.borderMode ("logo"/"class"/"custom") + s.borderColor custom.
    if s.borderMode ~= "class" and s.borderMode ~= "custom" then s.borderMode = "logo" end
    if not ValidColor(s.borderColor) then s.borderColor = { r = 0.65, g = 0.55, b = 0.32 } end
    -- Which artwork to draw. Builds with no saved choice (including existing
    -- users upgrading) get the new default crown logo.
    if not UI.LOGO_SETS[s.logoSet or ""] then s.logoSet = "default" end
    return s
end

-- Guild artwork availability -----------------------------------------------
-- The client only sees files that existed at startup, and sandboxed Lua
-- cannot list directories, so availability is probed by pointing a
-- throwaway texture at each guild file: on the 3.3.5 client a missing
-- file makes SetTexture report failure and GetTexture return nil (both
-- must look successful for the file to count as present). The result is
-- cached for the session; restoring the files needs a /reload.
local GUILD_FILES = {
    "HoverGlow.tga", "HoverDisk.tga",
    "MinimapIcon-dark.tga", "MinimapIcon-light.tga",
    "Logo-dark-base.tga", "Logo-dark-text.tga", "Logo-dark-ring.tga",
    "Logo-light-base.tga", "Logo-light-text.tga", "Logo-light-ring.tga",
    "Anim-Streak-color.tga", "Anim-Streak-white.tga", "Anim-Streak-light.tga",
    "Anim-Neon-color.tga", "Anim-Neon-white.tga", "Anim-Neon-light.tga",
    "Anim-Embers-color.tga", "Anim-Embers-white.tga", "Anim-Embers-light.tga",
}

local guildFilesChecked, guildFilesAvailable
local textureProbe

local function TextureFileExists(path)
    textureProbe = textureProbe or UIParent:CreateTexture()
    textureProbe:Hide()
    local ok = textureProbe:SetTexture(path)
    local exists = (ok ~= false) and (textureProbe:GetTexture() ~= nil)
    textureProbe:SetTexture(nil)
    return exists
end

-- True only if every file the guild logo set uses is present.
function UI.GuildFilesAvailable()
    if guildFilesChecked then return guildFilesAvailable end
    guildFilesChecked = true
    guildFilesAvailable = true
    for _, name in ipairs(GUILD_FILES) do
        if not TextureFileExists(GUILD_IMG .. name) then
            guildFilesAvailable = false
            break
        end
    end
    if not guildFilesAvailable and RA.Log then
        RA.Log("WARN", "guild logo files not found in img\\guild; the guild logo option is disabled until they are restored and the UI is reloaded (/reload).")
    end
    return guildFilesAvailable
end

-- The selected logo set: "default" (crown) or "guild" (SoulShatter). The
-- widget test may override it through UI.testOverride.logoSet. A saved
-- "guild" choice falls back to "default" while the guild files are missing
-- (the saved choice itself is kept, so restoring the files re-enables it).
function UI.LogoSet()
    local o = UI.testOverride
    local set
    if o and o.logoSet and UI.LOGO_SETS[o.logoSet] then
        set = o.logoSet
    else
        set = UI.HoverSettings().logoSet
    end
    if set == "guild" and not UI.GuildFilesAvailable() then return "default" end
    return set
end

-- Folder holding the selected set's artwork (hover textures included; the
-- two sets' copies are identical, but each set keeps its own).
local function ArtPath()
    return (UI.LogoSet() == "guild") and GUILD_IMG or DEFAULT_IMG
end

local buttons = {} -- every logo button UI.AttachHover has been called on

-- Picks the logo set (Widget window radios, /ras widget|minimap commands).
function UI.SetLogoSet(set)
    if not UI.LOGO_SETS[set or ""] then return false end
    if set == "guild" and not UI.GuildFilesAvailable() then
        if RA.Notice then
            RA.Notice("guild logo files were not found, so the guild logo is unavailable; using the default logo.")
        end
        if UI.RefreshWidgetSettings then UI.RefreshWidgetSettings() end
        return false
    end
    UI.HoverSettings().logoSet = set
    UI.RefreshHover(true) -- redraws every logo button, previews briefly
    if UI.RefreshWidgetSettings then UI.RefreshWidgetSettings() end
    -- Play the picked set's animation on the widget (only it has notify
    -- layers attached): the crown takeover for "default", a random one of
    -- the three for "guild", on each pick. PlayNotify skips hidden buttons;
    -- the widget test plays its own animations, so it is skipped here.
    if UI.PlayRandomNotify and not UI.widgetTestActive then
        for _, b in ipairs(buttons) do
            if b.notify then UI.PlayRandomNotify(b) end
        end
    end
    return true
end

function UI.PlayerClassColor()
    local _, class = UnitClass("player")
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- While the widget's Test runs, UI.testOverride = { logo = {r,g,b},
-- glow = {r,g,b}, hover = "glow" } replaces the saved choices (nothing is
-- saved). Any field left nil falls back to the saved setting.
UI.testOverride = nil

function UI.GlowColor()
    local o = UI.testOverride
    if o and o.glow then return o.glow[1], o.glow[2], o.glow[3] end
    local s = UI.HoverSettings()
    if s.glowMode == "class" then return UI.PlayerClassColor() end
    if s.glowMode == "custom" then return s.color.r, s.color.g, s.color.b end
    -- "default" glow is the selected logo set's own accent colour: the
    -- crown's frost blue, or SoulShatter red for the guild logo.
    if UI.LogoSet() == "guild" then
        return DEFAULT_COLOR.r, DEFAULT_COLOR.g, DEFAULT_COLOR.b
    end
    return CROWN_BLUE.r, CROWN_BLUE.g, CROWN_BLUE.b
end

-- Colour for the logo's lettering and ring, or nil for "default" (the
-- original logo image is used unchanged). On the guild light logo, pale
-- colours (Priest white, light yellows) are darkened so they stay readable
-- on white. The default crown has no light variant, so its style is ignored.
function UI.LogoColor(style)
    local s = UI.HoverSettings()
    local o = UI.testOverride
    local r, g, b
    if o and o.logo then
        r, g, b = o.logo[1], o.logo[2], o.logo[3]
    elseif s.logoMode == "class" then
        r, g, b = UI.PlayerClassColor()
    elseif s.logoMode == "custom" then
        r, g, b = s.logoColor.r, s.logoColor.g, s.logoColor.b
    else
        return nil
    end
    if style == "light" and UI.LogoSet() == "guild" then
        local lum = 0.299 * r + 0.587 * g + 0.114 * b
        if lum > 0.6 then
            local k = 0.6 / lum
            r, g, b = r * k, g * k, b * k
        end
    end
    return r, g, b
end

-- The selected logo colour as a concrete RGB triple, for matching window
-- borders: the custom/class colour (UI.LogoColor in the given style), or
-- the logo set's own colour in default mode (SoulShatter red for guild,
-- frost blue for the crown).
function UI.SelectedLogoColor(style)
    local r, g, b = UI.LogoColor(style)
    if not r then
        local c = (UI.LogoSet() == "guild") and UI.LOGO_DEFAULT_COLOR or UI.CROWN_DEFAULT_COLOR
        r, g, b = c.r, c.g, c.b
    end
    return r, g, b
end

-- Draws a logo into two textures: icon (the whole logo, or its background
-- when recoloured) and text (the lettering + ring, tinted). The default
-- crown is a single image on a guild-style black disc with a ring: untinted
-- it is used as-is, and recoloured by tinting its white version in the icon
-- itself (the black disc stays black under the vertex tint, crown + ring
-- take the colour; no separate lettering layer, and no dark/light variants).
function UI.ApplyLogoTo(icon, text, style)
    style = (style == "light") and "light" or "dark"
    local r, g, b = UI.LogoColor(style)
    icon:Show() -- a crown takeover animation hides the icon; this restores it
    if UI.LogoSet() == "guild" then
        if not r then
            icon:SetTexture(GUILD_IMG .. "MinimapIcon-" .. style)
            icon:SetVertexColor(1, 1, 1)
            text:Hide()
        else
            icon:SetTexture(GUILD_IMG .. "Logo-" .. style .. "-base")
            icon:SetVertexColor(1, 1, 1)
            text:SetTexture(GUILD_IMG .. "Logo-" .. style .. "-text")
            text:SetVertexColor(r, g, b)
            text:Show()
        end
    else
        text:Hide()
        if not r then
            icon:SetTexture(DEFAULT_IMG .. "MinimapIcon-crown")
            icon:SetVertexColor(1, 1, 1)
        else
            icon:SetTexture(DEFAULT_IMG .. "Logo-crown-white")
            icon:SetVertexColor(r, g, b)
        end
    end
end

-- Draw the effect at strength t (0 = off, 1 = fully hovered).
local function Render(b, t)
    local s = UI.HoverSettings()
    local effect = (UI.testOverride and UI.testOverride.hover) or s.hover
    local cr, cg, cb = UI.GlowColor()
    local light = b.hoverStyle() == "light"

    -- Glow (glow, grow)
    local glowAlpha = (effect == "glow" and 1) or (effect == "grow" and 0.7) or 0
    if glowAlpha > 0 and t > 0 then
        b.hoverGlow:SetVertexColor(cr, cg, cb)
        b.hoverGlow:SetAlpha(glowAlpha * t)
        b.hoverGlow:Show()
    else
        b.hoverGlow:Hide()
    end

    -- Grow (and a slight press-in while the mouse button is held)
    local size = b.hoverBase * ((effect == "grow") and (1 + 0.1 * t) or 1)
    if b.hoverPressed then size = size * 0.94 end
    b.icon:SetWidth(size)
    b.icon:SetHeight(size)
    b.hoverGlow:SetWidth(size * 1.5)
    b.hoverGlow:SetHeight(size * 1.5)

    -- Brighten / tint
    if effect == "brighten" and t > 0 then
        if light then
            -- MOD multiplies; fade by moving the colour from white towards a
            -- 45% tint, so the white face takes on the chosen colour.
            local k = 0.45 * t
            b.hoverTint:SetBlendMode("MOD")
            b.hoverTint:SetVertexColor(1 - k * (1 - cr), 1 - k * (1 - cg), 1 - k * (1 - cb))
            b.hoverTint:SetAlpha(1)
        else
            -- ADD lifts the near-black face towards the colour.
            b.hoverTint:SetBlendMode("ADD")
            b.hoverTint:SetVertexColor(cr, cg, cb)
            b.hoverTint:SetAlpha(0.35 * t)
        end
        b.hoverTint:Show()
    else
        b.hoverTint:Hide()
    end
end

-- The fade runs on a child frame so it never replaces the button's own
-- OnUpdate (the minimap button uses one while dragging).
local function OnUpdate(anim, elapsed)
    local b = anim:GetParent()
    local previewing = b.hoverPreviewUntil and GetTime() < b.hoverPreviewUntil
    if b.hoverPreviewUntil and not previewing then b.hoverPreviewUntil = nil end
    local target = (b.hoverOn or previewing) and 1 or 0
    local step = elapsed / FADE_TIME
    if b.hoverT < target then
        b.hoverT = math.min(target, b.hoverT + step)
    elseif b.hoverT > target then
        b.hoverT = math.max(target, b.hoverT - step)
    end
    Render(b, b.hoverT)
    if b.hoverT == target and not previewing then
        anim:SetScript("OnUpdate", nil)
    end
end

local function Start(b) b.hoverAnim:SetScript("OnUpdate", OnUpdate) end

-- Adds the hover effect to a logo button. b.icon must be the logo texture;
-- it is re-anchored to the centre so it can grow. styleGetter returns
-- "dark" or "light" for this button. Call this AFTER the button's own
-- SetScript calls: it hooks OnEnter/OnLeave/OnMouseDown/OnMouseUp/
-- OnDragStart/OnHide, and a later SetScript on those would drop the hook.
function UI.AttachHover(b, baseSize, styleGetter)
    b.hoverBase = baseSize
    b.hoverStyle = styleGetter
    b.hoverT = 0
    b.hoverAnim = CreateFrame("Frame", nil, b)
    b.icon:ClearAllPoints()
    b.icon:SetPoint("CENTER")
    b.icon:SetDrawLayer("BORDER")

    -- Recolourable lettering + ring, drawn over the logo background.
    local text = b:CreateTexture(nil, "ARTWORK")
    text:SetAllPoints(b.icon)
    text:Hide()
    b.logoText = text

    local glow = b:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(ArtPath() .. "HoverGlow")
    glow:SetBlendMode("BLEND")
    glow:SetPoint("CENTER", b.icon, "CENTER")
    glow:Hide()
    b.hoverGlow = glow

    local tint = b:CreateTexture(nil, "OVERLAY")
    tint:SetTexture(ArtPath() .. "HoverDisk")
    tint:SetAllPoints(b.icon)
    tint:Hide()
    b.hoverTint = tint

    b:HookScript("OnEnter", function(self) self.hoverOn = true; Start(self) end)
    b:HookScript("OnLeave", function(self) self.hoverOn = false; self.hoverPressed = false; Start(self) end)
    b:HookScript("OnMouseDown", function(self) self.hoverPressed = true; Render(self, self.hoverT) end)
    b:HookScript("OnMouseUp", function(self) self.hoverPressed = false; Render(self, self.hoverT) end)
    b:HookScript("OnDragStart", function(self) self.hoverPressed = false; Render(self, self.hoverT) end)
    b:HookScript("OnHide", function(self)
        self.hoverOn = false
        self.hoverPressed = false
        self.hoverPreviewUntil = nil
        self.hoverT = 0
        self.hoverAnim:SetScript("OnUpdate", nil)
        Render(self, 0)
    end)

    table.insert(buttons, b)
    UI.ApplyLogoTo(b.icon, b.logoText, styleGetter())
    Render(b, 0)
end

-- Shows the hover effect on one button for `seconds` without hovering.
function UI.PreviewHoverOn(b, seconds)
    if not b.hoverAnim then return end
    b.hoverPreviewUntil = GetTime() + seconds
    Start(b)
end

-- Redraw every logo button (after a settings change). With preview, show
-- the effect for a moment so the change can be seen without hovering.
function UI.RefreshHover(preview)
    for _, b in ipairs(buttons) do
        local path = ArtPath()
        b.hoverGlow:SetTexture(path .. "HoverGlow")
        b.hoverTint:SetTexture(path .. "HoverDisk")
        UI.ApplyLogoTo(b.icon, b.logoText, b.hoverStyle())
        if preview and b:IsVisible() then
            b.hoverPreviewUntil = GetTime() + 1.2
            Start(b)
        else
            Render(b, b.hoverT)
        end
    end
    -- Every window's border follows the selected logo colour.
    if RA.RefreshAllWindowBorders then RA.RefreshAllWindowBorders() end
end
