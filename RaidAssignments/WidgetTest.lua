-- RaidAssignments - WidgetTest.lua
-- "Test" button in the Widget window: a showcase played on the widget.
--   1. the logo in every class colour
--   2. each hover effect, held, in a random class colour
--   3. the selected logo set's animations, in the player's own colours
--      (the guild band animations, or the default crown takeover)
-- Colours and the hover effect are overridden through UI.testOverride, so
-- nothing is saved; everything returns to normal when it ends. The widget
-- is shown for the test even if it is disabled or outside a raid. Clicking
-- Test again (Stop) or entering combat ends it early.

local ADDON, RA = ...
local UI = RA.UI

local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_STEP = 0.6   -- seconds per class colour
local EFFECT_HOLD = 1.8  -- seconds each hover effect is held (plus its fade)
local EFFECT_STEP = 2.3
local ANIM_GAP = 0.5     -- pause after each text animation

local runner = CreateFrame("Frame")
local steps, stepIndex, stepEnds
local caption

local function ClassColor(token)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c then return { c.r, c.g, c.b } end
    return { 1, 1, 1 }
end

local function ClassName(token)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token
end

local function Caption(text, color)
    local w = UI.GetWidget()
    if not caption then
        caption = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        caption:SetPoint("TOP", w, "BOTTOM", 0, -6)
        caption:SetShadowOffset(1, -1)
    end
    caption:SetText(text or "")
    if color then caption:SetTextColor(color[1], color[2], color[3]) else caption:SetTextColor(1, 1, 1) end
    caption:Show()
end

-- Redraw only the widget's logo (the minimap button keeps its look).
local function RedrawWidget()
    local w = UI.GetWidget()
    UI.ApplyLogoTo(w.icon, w.logoText, w.hoverStyle())
end

local function SetButtonText(running)
    if UI.widgetTestButton then UI.widgetTestButton:SetText(running and "Stop" or "Test") end
end

local function Finish()
    runner:SetScript("OnUpdate", nil)
    steps = nil
    UI.testOverride = nil
    UI.widgetTestActive = nil
    local w = UI.GetWidget()
    w.hoverPreviewUntil = nil
    if caption then caption:Hide() end
    SetButtonText(false)
    if UI.RefreshHover then UI.RefreshHover() end -- restores logo + effect on all buttons
    UI.ApplyWidgetVisibility()                     -- back to the saved visibility rules
end

local function Build()
    local list = {}
    -- 1. Class colours on the logo.
    for _, token in ipairs(CLASSES) do
        local col = ClassColor(token)
        table.insert(list, { CLASS_STEP, function()
            UI.testOverride = { logo = col, hover = "none" }
            RedrawWidget()
            Caption("Class colour: " .. ClassName(token), col)
        end })
    end
    -- 2. Hover effects, each in a random class colour.
    for _, effect in ipairs({ "glow", "brighten", "grow" }) do
        table.insert(list, { EFFECT_STEP, function()
            local token = CLASSES[math.random(#CLASSES)]
            local col = ClassColor(token)
            UI.testOverride = { logo = col, glow = col, hover = effect }
            RedrawWidget()
            UI.PreviewHoverOn(UI.GetWidget(), EFFECT_HOLD)
            Caption(UI.HOVER_LABELS[effect] .. " - " .. ClassName(token), col)
        end })
    end
    -- 3. Animations of the selected logo set, in the player's own colours.
    for i, st in ipairs(UI.NotifyStyles()) do
        table.insert(list, { st.frames / 10 + 0.35 + ANIM_GAP, function()
            UI.testOverride = { hover = "none" }
            RedrawWidget()
            UI.PlayNotify(UI.GetWidget(), i)
            Caption("Animation: " .. st.label)
        end })
    end
    return list
end

runner:SetScript("OnEvent", function()
    if steps then Finish() end -- entering combat ends the test
end)
runner:RegisterEvent("PLAYER_REGEN_DISABLED")

local function OnUpdate()
    if not steps then return end
    if GetTime() < stepEnds then return end
    stepIndex = stepIndex + 1
    local step = steps[stepIndex]
    if not step then Finish() return end
    stepEnds = GetTime() + step[1]
    step[2]()
end

function UI.ToggleWidgetTest()
    if steps then Finish() return end
    if InCombatLockdown() or UnitAffectingCombat("player") then
        RA.Notice("the widget test can't run in combat.")
        return
    end
    UI.widgetTestActive = true
    UI.ApplyWidgetVisibility() -- show it even if it is disabled / outside a raid
    steps = Build()
    stepIndex = 0
    stepEnds = 0
    SetButtonText(true)
    runner:SetScript("OnUpdate", OnUpdate)
end
