local ADDON_NAME = ...

local CONFIG = {
    BUFF_NAME = "Hearty Well Fed",
    THRESHOLD_SECONDS = 15 * 60,
    ICON_SIZE_IN_COMBAT = 64,
    ICON_SIZE_OUT_OF_COMBAT = 96,
    TOP_OFFSET = -24,
    CHECK_INTERVAL_SECONDS = 5,
    PULSE_MIN_ALPHA = 0.45,
    PULSE_DURATION_SECONDS = 0.8,
    MESSAGE_TEXT = "eat some food to refresh your buff",
}

local DEFAULT_THRESHOLD_MINUTES = math.floor(CONFIG.THRESHOLD_SECONDS / 60)
local MIN_THRESHOLD_MINUTES = 1
local MAX_THRESHOLD_MINUTES = 120

local DEFAULT_POSITION = {
    point = "TOP",
    relativePoint = "TOP",
    x = 0,
    y = CONFIG.TOP_OFFSET,
}

local isMoveMode = false
local optionsCategory
local optionsSlider
local optionsValueText
local updateWarningState

local warningFrame = CreateFrame("Frame", ADDON_NAME .. "WarningFrame", UIParent)
warningFrame:SetClampedToScreen(true)
warningFrame:SetMovable(true)
warningFrame:EnableMouse(true)
warningFrame:RegisterForDrag("LeftButton")
warningFrame:Hide()

local function setDefaultPosition()
    FoodWarningDB.position = {
        point = DEFAULT_POSITION.point,
        relativePoint = DEFAULT_POSITION.relativePoint,
        x = DEFAULT_POSITION.x,
        y = DEFAULT_POSITION.y,
    }
end

local function ensureDatabase()
    FoodWarningDB = FoodWarningDB or {}

    if type(FoodWarningDB.position) ~= "table" then
        setDefaultPosition()
    end

    if type(FoodWarningDB.thresholdMinutes) ~= "number" then
        FoodWarningDB.thresholdMinutes = DEFAULT_THRESHOLD_MINUTES
    end
end

local function getThresholdMinutes()
    if not FoodWarningDB or type(FoodWarningDB.thresholdMinutes) ~= "number" then
        return DEFAULT_THRESHOLD_MINUTES
    end

    return FoodWarningDB.thresholdMinutes
end

local function getThresholdSeconds()
    return getThresholdMinutes() * 60
end

local function refreshOptionsValueText()
    if optionsValueText then
        optionsValueText:SetText(string.format("Warn when less than %d minutes remain.", getThresholdMinutes()))
    end
end

local function refreshOptionsSlider()
    if optionsSlider then
        optionsSlider:SetValue(getThresholdMinutes())
    end

    refreshOptionsValueText()
end

local function setThresholdMinutes(minutes)
    ensureDatabase()

    local safeMinutes = math.floor(tonumber(minutes) or DEFAULT_THRESHOLD_MINUTES)
    safeMinutes = math.max(MIN_THRESHOLD_MINUTES, math.min(MAX_THRESHOLD_MINUTES, safeMinutes))

    FoodWarningDB.thresholdMinutes = safeMinutes
    refreshOptionsSlider()
    updateWarningState()
end

local function applySavedPosition()
    local position = FoodWarningDB and FoodWarningDB.position or DEFAULT_POSITION

    warningFrame:ClearAllPoints()
    warningFrame:SetPoint(position.point or DEFAULT_POSITION.point, UIParent, position.relativePoint or DEFAULT_POSITION.relativePoint, position.x or DEFAULT_POSITION.x, position.y or DEFAULT_POSITION.y)
end

local function saveCurrentPosition()
    local point, _, relativePoint, xOffset, yOffset = warningFrame:GetPoint(1)
    FoodWarningDB.position = {
        point = point,
        relativePoint = relativePoint,
        x = xOffset,
        y = yOffset,
    }
end

local function getCurrentIconSize()
    if InCombatLockdown() then
        return CONFIG.ICON_SIZE_IN_COMBAT
    end

    return CONFIG.ICON_SIZE_OUT_OF_COMBAT
end

local function updateFrameSize()
    local size = getCurrentIconSize()
    warningFrame:SetSize(size, size)
end

updateFrameSize()

local background = warningFrame:CreateTexture(nil, "BACKGROUND")
background:SetAllPoints()
background:SetColorTexture(0, 0, 0, 0.35)

local iconTexture = warningFrame:CreateTexture(nil, "ARTWORK")
iconTexture:SetAllPoints()
iconTexture:SetTexture(134400)

local timeText = warningFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
timeText:SetPoint("TOP", warningFrame, "BOTTOM", 0, -8)
timeText:SetJustifyH("CENTER")
timeText:SetTextColor(1, 0.82, 0, 1)

local messageText = warningFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
messageText:SetPoint("TOP", timeText, "BOTTOM", 0, -4)
messageText:SetWidth(220)
messageText:SetJustifyH("CENTER")
messageText:SetJustifyV("MIDDLE")
messageText:SetTextColor(1, 1, 1, 1)
messageText:SetText(CONFIG.MESSAGE_TEXT)

warningFrame:SetScript("OnDragStart", function(self)
    self:StartMoving()
end)

warningFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    saveCurrentPosition()
end)

local pulse = warningFrame:CreateAnimationGroup()
local pulseAlpha = pulse:CreateAnimation("Alpha")
pulseAlpha:SetOrder(1)
pulseAlpha:SetFromAlpha(1)
pulseAlpha:SetToAlpha(CONFIG.PULSE_MIN_ALPHA)
pulseAlpha:SetDuration(CONFIG.PULSE_DURATION_SECONDS)
pulseAlpha:SetSmoothing("IN_OUT")

local pulseAlphaBack = pulse:CreateAnimation("Alpha")
pulseAlphaBack:SetOrder(2)
pulseAlphaBack:SetFromAlpha(CONFIG.PULSE_MIN_ALPHA)
pulseAlphaBack:SetToAlpha(1)
pulseAlphaBack:SetDuration(CONFIG.PULSE_DURATION_SECONDS)
pulseAlphaBack:SetSmoothing("IN_OUT")

pulse:SetLooping("REPEAT")

local function getTrackedBuff()
    local name, icon, _, _, duration, expirationTime = AuraUtil.FindAuraByName(CONFIG.BUFF_NAME, "player", "HELPFUL")
    if not name then
        return nil
    end

    if not duration or duration <= 0 or not expirationTime or expirationTime <= 0 then
        return {
            name = name,
            icon = icon,
            duration = duration,
            expirationTime = expirationTime,
            remaining = nil,
        }
    end

    local remaining = expirationTime - GetTime()
    if remaining < 0 then
        remaining = 0
    end

    return {
        name = name,
        icon = icon,
        duration = duration,
        expirationTime = expirationTime,
        remaining = remaining,
    }
end

local function formatRemainingTime(remainingSeconds)
    local totalSeconds = math.max(0, math.floor(remainingSeconds or 0))
    local minutes = math.floor(totalSeconds / 60)
    local seconds = totalSeconds % 60

    return string.format("%02d:%02d left", minutes, seconds)
end

local function showWarning(icon, remaining)
    updateFrameSize()
    iconTexture:SetTexture(icon or 134400)
    timeText:SetText(formatRemainingTime(remaining))
    messageText:SetText(CONFIG.MESSAGE_TEXT)
    if not warningFrame:IsShown() then
        warningFrame:Show()
    end
    if not pulse:IsPlaying() then
        pulse:Play()
    end
end

local function hideWarning()
    if isMoveMode then
        updateFrameSize()
        iconTexture:SetTexture(134400)
        timeText:SetText("Drag to move")
        messageText:SetText("Use /foodwarning move to close")
        if pulse:IsPlaying() then
            pulse:Stop()
            warningFrame:SetAlpha(1)
        end
        if not warningFrame:IsShown() then
            warningFrame:Show()
        end
        return
    end

    if pulse:IsPlaying() then
        pulse:Stop()
        warningFrame:SetAlpha(1)
    end
    timeText:SetText("")
    if warningFrame:IsShown() then
        warningFrame:Hide()
    end
end

function updateWarningState()
    local buff = getTrackedBuff()
    if not buff or not buff.remaining then
        hideWarning()
        return
    end

    if buff.remaining < getThresholdSeconds() then
        showWarning(buff.icon, buff.remaining)
    else
        hideWarning()
    end
end

local function createOptionsPanel()
    if optionsCategory then
        return
    end

    local panel = CreateFrame("Frame", ADDON_NAME .. "OptionsPanel", UIParent)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("FoodWarning")

    local description = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -12)
    description:SetWidth(420)
    description:SetJustifyH("LEFT")
    description:SetText("Choose how many minutes must remain on Hearty Well Fed before the warning icon appears.")

    local sliderLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    sliderLabel:SetPoint("TOPLEFT", description, "BOTTOMLEFT", 0, -24)
    sliderLabel:SetText("Warning threshold")

    local slider = CreateFrame("Slider", ADDON_NAME .. "ThresholdSlider", panel, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", sliderLabel, "BOTTOMLEFT", 4, -20)
    slider:SetMinMaxValues(MIN_THRESHOLD_MINUTES, MAX_THRESHOLD_MINUTES)
    slider:SetValueStep(1)
    slider:SetObeyStepOnDrag(true)
    slider:SetWidth(260)

    if slider.Low then
        slider.Low:SetText(tostring(MIN_THRESHOLD_MINUTES))
    end

    if slider.High then
        slider.High:SetText(tostring(MAX_THRESHOLD_MINUTES))
    end

    if slider.Text then
        slider.Text:SetText("Minutes")
    end

    local valueText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    valueText:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", -4, -12)
    valueText:SetWidth(320)
    valueText:SetJustifyH("LEFT")

    slider:SetScript("OnValueChanged", function(_, value)
        setThresholdMinutes(value)
    end)

    optionsSlider = slider
    optionsValueText = valueText
    refreshOptionsSlider()

    optionsCategory = Settings.RegisterCanvasLayoutCategory(panel, "FoodWarning")
    Settings.RegisterAddOnCategory(optionsCategory)
end

local ticker

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("UNIT_AURA")
eventFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_LOGOUT")

eventFrame:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_AURA" and unit ~= "player" then
        return
    end

    if event == "PLAYER_LOGIN" then
        ensureDatabase()
        applySavedPosition()
        createOptionsPanel()
        if not ticker then
            ticker = C_Timer.NewTicker(CONFIG.CHECK_INTERVAL_SECONDS, updateWarningState)
        end
    elseif event == "PLAYER_LOGOUT" then
        if ticker then
            ticker:Cancel()
            ticker = nil
        end
    end

    updateWarningState()
end)

SLASH_FOODWARNING1 = "/foodwarning"
SlashCmdList.FOODWARNING = function(message)
    local command = string.lower(string.match(message or "", "^%s*(.-)%s*$"))

    if command == "move" then
        isMoveMode = not isMoveMode
        updateWarningState()
        print(string.format("|cffff7f00FoodWarning:|r move mode %s.", isMoveMode and "enabled" or "disabled"))
        return
    end

    if command == "reset" then
        ensureDatabase()
        setDefaultPosition()
        applySavedPosition()
        updateWarningState()
        print("|cffff7f00FoodWarning:|r position reset.")
        return
    end

    local buff = getTrackedBuff()
    local thresholdText = SecondsToTime(getThresholdSeconds())

    if command == "options" then
        if optionsCategory and Settings and Settings.OpenToCategory and optionsCategory.GetID then
            Settings.OpenToCategory(optionsCategory:GetID())
        end
        return
    end

    if not buff then
        print(string.format("|cffff7f00FoodWarning:|r %s is not active.", CONFIG.BUFF_NAME))
        return
    end

    if not buff.remaining then
        print(string.format("|cffff7f00FoodWarning:|r %s is active, but remaining time is unavailable.", CONFIG.BUFF_NAME))
        return
    end

    local remainingText = SecondsToTime(math.floor(buff.remaining))
    local warningState = buff.remaining < getThresholdSeconds() and "ON" or "OFF"

    print(string.format(
        "|cffff7f00FoodWarning:|r %s remaining: %s (threshold: %s) warning: %s",
        CONFIG.BUFF_NAME,
        remainingText,
        thresholdText,
        warningState
    ))
end
