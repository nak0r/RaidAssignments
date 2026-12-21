-- RaidAssignments - Notify.lua
-- Notification animations for the logo widget, played from flipbook atlases
-- in img\guild\ and img\default\ (made from the guild's animated GIFs and
-- the default crown GIF). The widget plays one the first time it appears
-- after a login/reload and whenever a logo set is picked (UI.PlayRandomNotify:
-- the default set's only animation, or a random one of the guild set's
-- three); middle-clicking the widget instead cycles through them one after
-- another for testing. Which set plays follows the logo set chosen in the
-- Widget window (UI.LogoSet).
--
-- Guild set: each style has three 512x512 atlases of 128x64 frames
-- (4 columns x 8 rows) covering the middle half of the logo (the lettering
-- band):
--   Anim-<Style>-color  glow, white with alpha; tinted, ADD on the dark logo
--   Anim-<Style>-white  white-hot core, untinted, ADD (dark logo only)
--   Anim-<Style>-light  sharper glow for the light logo, tinted, BLEND
-- The tint is the logo colour (Class/Custom) or the style's own colour.
-- "Neon" is a write-on: the lettering is hidden while it plays (only the
-- ring stays) and the animation writes it back in.
--
-- Default set: one full-frame takeover, a 512x1024 atlas of 32 square
-- 128x128 frames (same 4x8 grid), each frame already on the static logo's
-- black disc with its ring. The animation (resampled from the 20 FPS
-- crown-eyes GIF) holds the full image, fades everything except the two
-- eyes to black, glows the eyes, then fades them out, ending on a black
-- disc. The static crown is hidden while it plays and restored underneath
-- at the fade-out (so the logo crossfades back in over the black disc);
-- in the Class/Custom colour modes the white atlas is tinted instead of
-- the frost-blue original.

local ADDON, RA = ...
local UI = RA.UI

local GUILD_IMG = UI.GUILD_IMG_PATH
local DEFAULT_IMG = UI.DEFAULT_IMG_PATH
local FPS = 10
local COLS, ROWS = 4, 8
local FADE_OUT = 0.35

UI.NOTIFY_STYLES_GUILD = {
    { key = "Streak", label = "Streak",        frames = 19, tint = { 1, 0.2, 0.15 } },
    { key = "Neon",   label = "Neon write-on", frames = 30, tint = { 0.94, 0.07, 0.09 }, writeOn = true },
    { key = "Embers", label = "Ember ignite",  frames = 25, tint = { 1, 0.45, 0.1 } },
}

-- Default crown: a single full-frame takeover (32 frames at 7.8049 FPS =
-- 4.1 s, resampled from the GIF's 82 steps at 20 FPS; see
-- img\default\build_default_crown.py). Styles may carry their own fps;
-- guild styles use the default FPS above.
UI.NOTIFY_STYLES_DEFAULT = {
    { key = "Crown", label = "Crown takeover", frames = 32, fps = 7.8049, crown = true },
}

-- The animation styles for the currently selected logo set.
function UI.NotifyStyles()
    if UI.LogoSet() == "guild" then return UI.NOTIFY_STYLES_GUILD end
    return UI.NOTIFY_STYLES_DEFAULT
end

local function SetFrame(n, k)
    local col, row = k % COLS, math.floor(k / COLS)
    local l, r = col / COLS, (col + 1) / COLS
    local t, b = row / ROWS, (row + 1) / ROWS
    n.color:SetTexCoord(l, r, t, b)
    n.white:SetTexCoord(l, r, t, b)
end

-- Keeps the animation on the logo, following grow/press size: the guild
-- band covers the logo's middle half, the crown takeover is full-frame.
local function Layout(b)
    local n = b.notify
    local st = n.playing
    local w = b.icon:GetWidth()
    local h = (st and st.crown) and w or w / 2
    for _, tex in ipairs({ n.color, n.white }) do
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", b.icon, "CENTER")
        tex:SetWidth(w)
        tex:SetHeight(h)
    end
end

local function Stop(b)
    local n = b.notify
    n.anim:SetScript("OnUpdate", nil)
    n.playing = nil
    n.color:Hide()
    n.white:Hide()
    n.ring:Hide()
    UI.ApplyLogoTo(b.icon, b.logoText, b.hoverStyle()) -- puts the lettering back
end

local function OnUpdate(anim, elapsed)
    local b = anim:GetParent()
    local n = b.notify
    local st = n.playing
    if not st then anim:SetScript("OnUpdate", nil) return end
    -- Clamp long gaps (the first tick after a loading screen, or alt-tabbing
    -- away mid-animation) so they slow the animation briefly instead of
    -- skipping straight past the end of it.
    n.t = n.t + math.min(elapsed, 0.25)
    Layout(b)
    local fps = st.fps or FPS
    local k = math.floor(n.t * fps)
    if k < st.frames then
        SetFrame(n, k)
        n.color:SetAlpha(1)
        n.white:SetAlpha(1)
        return
    end
    -- Hold the last frame and fade it out. A write-on hands over to the
    -- real lettering at the start of the fade; a crown takeover brings the
    -- static crown back underneath the fading last frame (a black disc,
    -- so the logo crossfades back in).
    if not n.fading then
        n.fading = true
        SetFrame(n, st.frames - 1)
        if st.writeOn then n.ring:Hide() end
        if st.writeOn or st.crown then
            UI.ApplyLogoTo(b.icon, b.logoText, b.hoverStyle())
        end
    end
    local f = 1 - (n.t - st.frames / fps) / FADE_OUT
    if f <= 0 then
        Stop(b)
    else
        n.color:SetAlpha(f)
        n.white:SetAlpha(f)
    end
end

-- Plays style i (index into UI.NotifyStyles()) once on a logo button.
-- Returns true if the animation started, nil if it was declined (no such
-- style, or the button is not shown right now).
function UI.PlayNotify(b, i)
    local n = b.notify
    local st = UI.NotifyStyles()[i]
    if not n or not st or not b:IsVisible() then return end
    if n.playing then Stop(b) end
    n.playing = st -- set before Layout(), which sizes by style

    local logo = (b.hoverStyle() == "light") and "light" or "dark"

    if st.crown then
        -- Full-frame takeover: hide the static crown while it plays (the
        -- fade hands back to it in OnUpdate). Untinted plays the original
        -- frost-blue atlas; Class/Custom (or a test override) tints the
        -- white one. The saved dark/light style does not apply.
        local r, g, bl = UI.LogoColor(logo)
        b.icon:Hide()
        b.logoText:Hide()
        n.ring:Hide()
        n.white:Hide()
        if r then
            n.color:SetTexture(DEFAULT_IMG .. "Anim-Crown-full-white")
            n.color:SetVertexColor(r, g, bl)
        else
            n.color:SetTexture(DEFAULT_IMG .. "Anim-Crown-full")
            n.color:SetVertexColor(1, 1, 1)
        end
        n.color:SetBlendMode("BLEND")
        n.color:Show()
    else
        local r, g, bl = UI.LogoColor(logo)
        if not r then r, g, bl = st.tint[1], st.tint[2], st.tint[3] end

        if logo == "dark" then
            n.color:SetTexture(GUILD_IMG .. "Anim-" .. st.key .. "-color")
            n.color:SetBlendMode("ADD")
            n.white:SetTexture(GUILD_IMG .. "Anim-" .. st.key .. "-white")
            n.white:SetBlendMode("ADD")
            n.white:Show()
        else
            -- Adding light to white shows nothing, so the light logo paints
            -- a sharper version over the face instead.
            n.color:SetTexture(GUILD_IMG .. "Anim-" .. st.key .. "-light")
            n.color:SetBlendMode("BLEND")
            n.white:Hide()
        end
        n.color:SetVertexColor(r, g, bl)
        n.color:Show()

        if st.writeOn then
            -- Hide the lettering (keep the ring); the animation writes it in.
            b.icon:SetTexture(GUILD_IMG .. "Logo-" .. logo .. "-base")
            b.icon:SetVertexColor(1, 1, 1)
            b.logoText:Hide()
            local lr, lg, lb = UI.LogoColor(logo)
            if not lr then
                local d = UI.LOGO_DEFAULT_COLOR
                lr, lg, lb = d.r, d.g, d.b
            end
            n.ring:SetTexture(GUILD_IMG .. "Logo-" .. logo .. "-ring")
            n.ring:SetVertexColor(lr, lg, lb)
            n.ring:Show()
        end
    end

    n.t = 0
    n.fading = nil
    Layout(b)
    SetFrame(n, 0)
    n.anim:SetScript("OnUpdate", OnUpdate)
    return true
end

-- Plays a random animation of the selected logo set on a logo button: the
-- default set has only the crown takeover, so that always plays; the guild
-- set picks one of its three animations at random on each call. Returns
-- whatever UI.PlayNotify returns (true if the animation started).
function UI.PlayRandomNotify(b)
    local styles = UI.NotifyStyles()
    if not b or not b.notify or #styles == 0 then return end
    return UI.PlayNotify(b, math.random(#styles))
end

-- Adds the animation layers to a logo button. Call after UI.AttachHover.
function UI.AttachNotify(b)
    local n = {}
    n.ring = b:CreateTexture(nil, "ARTWORK")
    n.ring:SetAllPoints(b.icon)
    n.ring:Hide()
    n.color = b:CreateTexture(nil, "OVERLAY")
    n.color:Hide()
    n.white = b:CreateTexture(nil, "OVERLAY")
    n.white:Hide()
    n.anim = CreateFrame("Frame", nil, b)
    b.notify = n
    b:HookScript("OnHide", function(self)
        if self.notify.playing then Stop(self) end
    end)
end

-- Test: each call plays the next style of the selected logo set.
local testIndex = 0
function UI.TestNotify(b)
    local styles = UI.NotifyStyles()
    testIndex = testIndex % #styles + 1
    local st = styles[testIndex]
    UI.PlayNotify(b, testIndex)
    RA.Notice(string.format("test animation %d/%d: %s (middle-click for the next one).", testIndex, #styles, st.label))
end
