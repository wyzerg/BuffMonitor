-- BuffMonitor: Monitor specific buffs and display countdown on screen

local BM_Debug = false
local BM_MonitoredBuffs = {} -- { [spellId] = true }
local BM_ActiveBuffs = {}    -- { [spellId] = { name, expirationTime, duration, frame } }
local BM_UpdateInterval = 0.1
local BM_Timer = 0

-- Forward declarations
local ToggleConfigPanel
local ApplyScale

-- Display settings
local BM_ShowText = true   -- Whether to show text below progress bar
local BM_Scale = 1.0       -- Scale ratio (0.5 - 2.0)

-- Default configuration
local BM_Defaults = {
    debug = false,
    buffs = {},  -- Saved buff ID list
    fontSize = 24,
    fontColor = { r = 1, g = 1, b = 0 }, -- Yellow
    position = { point = "CENTER", x = 0, y = 150 },
    showText = true,  -- Whether to show text below progress bar
    scale = 1.0       -- Scale ratio
}

-- Main frame
local BM_Frame = CreateFrame("Frame", "BuffMonitorFrame", UIParent)
BM_Frame:SetSize(400, 200)
BM_Frame:SetPoint("CENTER", 0, 150)

-- Container frame for multiple buff displays
local BM_Container = CreateFrame("Frame", "BuffMonitorContainer", UIParent)
BM_Container:SetSize(300, 200)
BM_Container:SetPoint("CENTER", 0, 150)

-- Drag anchor frame (shown when unlocked)
local BM_Anchor = CreateFrame("Frame", "BuffMonitorAnchor", UIParent, "BackdropTemplate")
BM_Anchor:SetSize(200, 40)
BM_Anchor:SetPoint("CENTER", BM_Container, "CENTER", 0, 0)
BM_Anchor:SetBackdrop({
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true, tileSize = 16, edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 }
})
BM_Anchor:SetBackdropColor(0, 0.5, 0, 0.8)
BM_Anchor:SetBackdropBorderColor(0, 1, 0, 1)
BM_Anchor:EnableMouse(true)
BM_Anchor:SetMovable(true)
BM_Anchor:RegisterForDrag("LeftButton")
BM_Anchor:SetClampedToScreen(true)
BM_Anchor:Hide()

-- Anchor text
BM_Anchor.text = BM_Anchor:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
BM_Anchor.text:SetPoint("CENTER", 0, 0)
BM_Anchor.text:SetText("BuffMonitor\n拖拽移动")
BM_Anchor.text:SetTextColor(1, 1, 1, 1)

-- Drag scripts
BM_Anchor:SetScript("OnDragStart", function(self)
    self:StartMoving()
end)

BM_Anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    -- Save position
    local point, _, relativePoint, x, y = self:GetPoint()
    if BuffMonitorDB then
        BuffMonitorDB.position = {
            point = point,
            relativePoint = relativePoint,
            x = x,
            y = y
        }
    end
    -- Sync container position
    BM_Container:ClearAllPoints()
    BM_Container:SetPoint(point, UIParent, relativePoint, x, y)
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 位置已保存")
end)

-- Unlock/Lock functions
local function UnlockFrame()
    BM_Anchor:ClearAllPoints()
    local pos = BuffMonitorDB and BuffMonitorDB.position
    if pos and pos.point then
        BM_Anchor:SetPoint(pos.point, UIParent, pos.relativePoint or pos.point, pos.x or 0, pos.y or 0)
    else
        BM_Anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
    end
    BM_Anchor:Show()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已解锁 - 拖拽绿色框移动位置，完成后输入 /bm lock")
end

local function LockFrame()
    BM_Anchor:Hide()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已锁定")
end

-- Load saved position
local function LoadPosition()
    local pos = BuffMonitorDB and BuffMonitorDB.position
    if pos and pos.point then
        BM_Container:ClearAllPoints()
        BM_Container:SetPoint(pos.point, UIParent, pos.relativePoint or pos.point, pos.x or 0, pos.y or 0)
    end
end

-- Progress bar configuration
local BM_BarWidth = 250
local BM_BarHeight = 20
local BM_ShowBar = true

-- Apply scale
ApplyScale = function(scale)
    BM_Scale = scale
    if BuffMonitorDB then
        BuffMonitorDB.scale = scale
    end
    BM_Container:SetScale(scale)
    BM_Anchor:SetScale(scale)
end

-- Update text visibility (forward declare UpdateFramePositions)
local UpdateFramePositions

local function UpdateTextVisibility()
    for spellId, data in pairs(BM_ActiveBuffs) do
        if data.frame and data.frame.text then
            if BM_ShowText then
                data.frame.text:Show()
            else
                data.frame.text:Hide()
            end
        end
    end
    -- Rearrange positions
    if UpdateFramePositions then
        UpdateFramePositions()
    end
end

-- Create single buff display frame
local function CreateBuffFrame(spellId)
    local frame = CreateFrame("Frame", "BuffMonitorBuff"..spellId, BM_Container, "BackdropTemplate")
    frame:SetSize(BM_BarWidth + 10, BM_BarHeight + 30)

    -- Progress bar background
    frame.barBg = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    frame.barBg:SetSize(BM_BarWidth + 4, BM_BarHeight + 4)
    frame.barBg:SetPoint("TOP", frame, "TOP", 0, 0)
    frame.barBg:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 }
    })
    frame.barBg:SetBackdropColor(0, 0, 0, 0.7)
    frame.barBg:SetBackdropBorderColor(0.3, 0.3, 0.3, 1)

    -- Progress bar
    frame.bar = CreateFrame("StatusBar", nil, frame.barBg)
    frame.bar:SetSize(BM_BarWidth, BM_BarHeight)
    frame.bar:SetPoint("CENTER", frame.barBg, "CENTER", 0, 0)
    frame.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    frame.bar:SetStatusBarColor(0.2, 0.8, 0.2, 1) -- Green
    frame.bar:SetMinMaxValues(0, 1)
    frame.bar:SetValue(1)

    -- Spark/highlight effect on progress bar
    frame.bar.spark = frame.bar:CreateTexture(nil, "OVERLAY")
    frame.bar.spark:SetTexture("Interface\\CastingBar\\UI-CastingBar-Spark")
    frame.bar.spark:SetSize(20, BM_BarHeight + 10)
    frame.bar.spark:SetBlendMode("ADD")
    frame.bar.spark:SetPoint("CENTER", frame.bar, "RIGHT", 0, 0)

    -- Text inside progress bar (buff name, left aligned)
    frame.barText = frame.bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.barText:SetPoint("LEFT", frame.bar, "LEFT", 5, 0)
    frame.barText:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    frame.barText:SetTextColor(1, 1, 1, 1)

    -- Time inside progress bar (right aligned)
    frame.barTime = frame.bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.barTime:SetPoint("RIGHT", frame.bar, "RIGHT", -5, 0)
    frame.barTime:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
    frame.barTime:SetTextColor(1, 1, 1, 1)

    -- Large text display (below progress bar)
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.text:SetPoint("TOP", frame.barBg, "BOTTOM", 0, -2)
    frame.text:SetFont(STANDARD_TEXT_FONT, 18, "OUTLINE")
    frame.text:SetTextColor(1, 1, 0, 1)

    -- Show/hide text based on settings
    if not BM_ShowText then
        frame.text:Hide()
    end

    frame:Hide()
    return frame
end

-- Update all buff frame positions
UpdateFramePositions = function()
    -- Determine spacing based on whether text is shown
    local spacing = BM_ShowText and 55 or 28

    -- Collect all active buffs and sort by spellId
    local sortedBuffs = {}
    for spellId, data in pairs(BM_ActiveBuffs) do
        if data.frame then
            table.insert(sortedBuffs, { id = spellId, data = data })
        end
    end
    table.sort(sortedBuffs, function(a, b) return a.id < b.id end)

    -- Set positions in sorted order
    for index, buff in ipairs(sortedBuffs) do
        buff.data.frame:ClearAllPoints()
        buff.data.frame:SetPoint("TOP", BM_Container, "TOP", 0, -(index - 1) * spacing)
    end
end

-- Format time display
local function FormatTime(seconds)
    if seconds <= 0 then
        return "0.0"
    elseif seconds < 60 then
        return string.format("%.1f", seconds)
    elseif seconds < 3600 then
        local mins = math.floor(seconds / 60)
        local secs = seconds % 60
        return string.format("%d:%02d", mins, secs)
    else
        local hours = math.floor(seconds / 3600)
        local mins = math.floor((seconds % 3600) / 60)
        return string.format("%d:%02d:%02d", hours, mins, seconds % 60)
    end
end

-- Scan player buffs
local function ScanBuffs()
    local foundBuffs = {}

    for i = 1, 40 do
        local name, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = UnitBuff("player", i)

        if not name then break end

        -- Debug mode: output all buffs
        if BM_Debug then
            local remaining = expirationTime and (expirationTime - GetTime()) or 0
            local idText = spellId and tostring(spellId) or "|cffff0000nil|r"
            local isMonitored = (spellId and BM_MonitoredBuffs[spellId]) and "|cff00ff00[监控中]|r" or ""
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "|cff00ff00[BM Debug]|r %s ID: |cffff8800%s|r | %s | %.1f秒 / %.1f秒",
                isMonitored, idText, name, remaining, duration or 0
            ))
        end

        -- Check if this is a monitored buff (by ID)
        if spellId and spellId > 0 and BM_MonitoredBuffs[spellId] then
            foundBuffs[spellId] = {
                name = name,
                icon = icon,
                duration = duration,
                expirationTime = expirationTime,
                count = count
            }
        end
    end

    -- Update active buff display
    -- Remove disappeared buffs
    for spellId, data in pairs(BM_ActiveBuffs) do
        if not foundBuffs[spellId] then
            if data.frame then
                data.frame:Hide()
            end
            BM_ActiveBuffs[spellId] = nil
        end
    end

    -- Add/update existing buffs
    for spellId, buffData in pairs(foundBuffs) do
        if not BM_ActiveBuffs[spellId] then
            -- New buff, create frame
            BM_ActiveBuffs[spellId] = {
                name = buffData.name,
                expirationTime = buffData.expirationTime,
                duration = buffData.duration,
                frame = CreateBuffFrame(spellId)
            }
            BM_ActiveBuffs[spellId].frame:Show()
        else
            -- Update existing buff (may have been refreshed)
            BM_ActiveBuffs[spellId].expirationTime = buffData.expirationTime
            BM_ActiveBuffs[spellId].duration = buffData.duration
        end
    end

    UpdateFramePositions()
end

-- Get color based on percentage (green->yellow->red gradient)
local function GetBarColor(percent)
    if percent > 0.5 then
        -- Green to yellow (50%-100%)
        local factor = (percent - 0.5) * 2
        return 1 - factor, 0.8, 0.2 * (1 - factor)
    else
        -- Yellow to red (0%-50%)
        local factor = percent * 2
        return 1, 0.8 * factor, 0
    end
end

-- Update countdown display
local function UpdateCountdowns()
    local currentTime = GetTime()

    for spellId, data in pairs(BM_ActiveBuffs) do
        if data.frame and data.expirationTime and data.duration and data.duration > 0 then
            local remaining = data.expirationTime - currentTime
            local percent = remaining / data.duration

            if remaining > 0 then
                local timeText = FormatTime(remaining)

                -- Update progress bar
                if percent > 1 then percent = 1 end
                data.frame.bar:SetValue(percent)

                -- Update spark position
                local sparkPos = percent * BM_BarWidth
                data.frame.bar.spark:SetPoint("CENTER", data.frame.bar, "LEFT", sparkPos, 0)

                -- Change progress bar color based on percentage
                local r, g, b = GetBarColor(percent)
                data.frame.bar:SetStatusBarColor(r, g, b, 1)

                -- Update text inside progress bar
                data.frame.barText:SetText(data.name)
                data.frame.barTime:SetText(timeText)

                -- Update large text
                data.frame.text:SetText(string.format("%s: %s", data.name, timeText))

                -- Large text color
                if remaining <= 3 then
                    data.frame.text:SetTextColor(1, 0, 0, 1)
                elseif remaining <= 10 then
                    data.frame.text:SetTextColor(1, 0.5, 0, 1)
                else
                    data.frame.text:SetTextColor(1, 1, 0, 1)
                end
            else
                data.frame.bar:SetValue(0)
                data.frame.bar:SetStatusBarColor(0.3, 0.3, 0.3, 1)
                data.frame.barText:SetText(data.name)
                data.frame.barTime:SetText("0.0")
                data.frame.text:SetText(data.name .. ": 已过期")
                data.frame.text:SetTextColor(0.5, 0.5, 0.5, 1)
            end
        elseif data.frame then
            -- Infinite duration buff (permanent)
            data.frame.bar:SetValue(1)
            data.frame.bar:SetStatusBarColor(0.2, 0.6, 1, 1) -- Blue
            data.frame.barText:SetText(data.name)
            data.frame.barTime:SetText("∞")
            data.frame.text:SetText(data.name .. ": 永久")
            data.frame.text:SetTextColor(0.2, 0.6, 1, 1)
        end
    end
end

-- Add buff ID to monitor
local function AddMonitoredBuff(spellId)
    if spellId and spellId > 0 then
        BM_MonitoredBuffs[spellId] = true
        if BuffMonitorDB then
            BuffMonitorDB.buffs[spellId] = true
        end
        -- Try to get spell name for better feedback
        local spellName = GetSpellInfo(spellId)
        if spellName then
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已添加监控: |cffffd700" .. spellName .. "|r (ID: " .. spellId .. ")")
        else
            DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已添加监控 Buff ID: " .. spellId .. " |cffff8800(未知法术名称，但不影响监控)|r")
        end
        ScanBuffs()
        return true
    end
    return false
end

-- Remove monitored buff ID
local function RemoveMonitoredBuff(spellId)
    if spellId and BM_MonitoredBuffs[spellId] then
        BM_MonitoredBuffs[spellId] = nil
        if BuffMonitorDB then
            BuffMonitorDB.buffs[spellId] = nil
        end
        -- Remove display
        if BM_ActiveBuffs[spellId] then
            if BM_ActiveBuffs[spellId].frame then
                BM_ActiveBuffs[spellId].frame:Hide()
            end
            BM_ActiveBuffs[spellId] = nil
        end
        UpdateFramePositions()
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已移除监控 Buff ID: " .. spellId)
        return true
    end
    return false
end

-- List all monitored buffs
local function ListMonitoredBuffs()
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 当前监控的 Buff ID:")
    local count = 0
    for spellId, _ in pairs(BM_MonitoredBuffs) do
        count = count + 1
        DEFAULT_CHAT_FRAME:AddMessage("  - " .. spellId)
    end
    if count == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("  (无)")
    end
end

-- Event handling
BM_Frame:SetScript("OnEvent", function(self, event, ...)
    if event == "VARIABLES_LOADED" or event == "ADDON_LOADED" then
        local addonName = ...
        if event == "ADDON_LOADED" and addonName ~= "BuffMonitor" then return end

        -- Load saved configuration
        if not BuffMonitorDB then
            BuffMonitorDB = {
                debug = false,
                buffs = {},
                fontSize = 24,
                position = { point = "CENTER", x = 0, y = 150 },
                showText = true,
                scale = 1.0
            }
        end

        -- Compatibility with old version config
        if BuffMonitorDB.showText == nil then BuffMonitorDB.showText = true end
        if BuffMonitorDB.scale == nil then BuffMonitorDB.scale = 1.0 end

        BM_Debug = BuffMonitorDB.debug or false
        BM_ShowText = BuffMonitorDB.showText
        BM_Scale = BuffMonitorDB.scale or 1.0

        -- Apply scale
        ApplyScale(BM_Scale)

        -- Restore monitored buff list
        for spellId, _ in pairs(BuffMonitorDB.buffs or {}) do
            BM_MonitoredBuffs[spellId] = true
        end

        -- Register slash commands
        SLASH_BUFFMONITOR1 = "/bm"
        SLASH_BUFFMONITOR2 = "/buffmonitor"
        SlashCmdList["BUFFMONITOR"] = function(msg)
            msg = msg or ""
            local cmd, arg = strsplit(" ", msg, 2)
            cmd = strlower(cmd or "")

            if cmd == "" or cmd == "config" or cmd == "options" or cmd == "ui" then
                -- Open config panel
                ToggleConfigPanel()
            elseif cmd == "help" then
                DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 命令帮助:")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm - 打开配置面板")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm debug - 开启/关闭调试模式(显示所有buff ID)")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm scan - 立即扫描并输出所有buff")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm add <ID> - 添加要监控的 Buff ID")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm remove <ID> - 移除监控的 Buff ID")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm list - 列出所有监控的 Buff ID")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm clear - 清除所有监控的 Buff")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm unlock - 解锁框架，可拖拽移动")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm lock - 锁定框架位置")
                DEFAULT_CHAT_FRAME:AddMessage("  /bm test - 测试显示效果")
            elseif cmd == "debug" then
                BM_Debug = not BM_Debug
                BuffMonitorDB.debug = BM_Debug
                if BM_Debug then
                    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 调试模式: |cff00ff00开启|r - UNIT_AURA触发时将输出所有buff")
                else
                    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 调试模式: |cffff0000关闭|r")
                end
            elseif cmd == "scan" then
                local oldDebug = BM_Debug
                BM_Debug = true
                DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 扫描当前所有 Buff:")
                ScanBuffs()
                BM_Debug = oldDebug
            elseif cmd == "add" then
                local spellId = tonumber(arg)
                if spellId then
                    AddMonitoredBuff(spellId)
                else
                    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[BuffMonitor]|r 请输入有效的 Buff ID，例如: /bm add 12345")
                end
            elseif cmd == "remove" or cmd == "del" then
                local spellId = tonumber(arg)
                if spellId then
                    if not RemoveMonitoredBuff(spellId) then
                        DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[BuffMonitor]|r 该 Buff ID 不在监控列表中")
                    end
                else
                    DEFAULT_CHAT_FRAME:AddMessage("|cffff0000[BuffMonitor]|r 请输入有效的 Buff ID，例如: /bm remove 12345")
                end
            elseif cmd == "list" then
                ListMonitoredBuffs()
            elseif cmd == "clear" then
                for spellId, data in pairs(BM_ActiveBuffs) do
                    if data.frame then
                        data.frame:Hide()
                    end
                end
                BM_ActiveBuffs = {}
                BM_MonitoredBuffs = {}
                BuffMonitorDB.buffs = {}
                DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已清除所有监控的 Buff")
            elseif cmd == "unlock" then
                UnlockFrame()
            elseif cmd == "lock" then
                LockFrame()
            elseif cmd == "test" then
                -- Test display (simulate 5 second countdown)
                DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 测试显示5秒...")
                local testFrame = CreateBuffFrame(99999)
                testFrame:SetPoint("TOP", BM_Container, "TOP", 0, 0)
                testFrame:Show()

                local testDuration = 5
                local testStart = GetTime()
                local testTicker

                testFrame.barText:SetText("测试Buff")

                local function UpdateTest()
                    local elapsed = GetTime() - testStart
                    local remaining = testDuration - elapsed
                    local percent = remaining / testDuration

                    if remaining > 0 then
                        testFrame.bar:SetValue(percent)
                        local r, g, b = GetBarColor(percent)
                        testFrame.bar:SetStatusBarColor(r, g, b, 1)
                        testFrame.barTime:SetText(string.format("%.1f", remaining))
                        testFrame.text:SetText(string.format("测试Buff: %.1f", remaining))

                        local sparkPos = percent * BM_BarWidth
                        testFrame.bar.spark:SetPoint("CENTER", testFrame.bar, "LEFT", sparkPos, 0)
                    else
                        testFrame:Hide()
                        if testTicker then testTicker:Cancel() end
                    end
                end

                testTicker = C_Timer.NewTicker(0.05, UpdateTest, 100)
            end
        end

        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r |cffffd700v1.0|r by |cffff69b4王狗子|r")
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 监控指定Buff，屏幕显示进度条+倒计时提醒")
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 输入 |cffffd700/bm|r 打开配置面板")
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 意见建议请联系: |cff00ffff哈霍兰-王狗子|r / |cff00ffff哈霍兰-王思聪|r")

        -- Load saved position
        LoadPosition()

        -- Initial scan
        ScanBuffs()

    elseif event == "UNIT_AURA" then
        local unit = ...
        if unit == "player" then
            ScanBuffs()
        end
    end
end)

-- OnUpdate for countdown updates
BM_Frame:SetScript("OnUpdate", function(self, elapsed)
    BM_Timer = BM_Timer + elapsed
    if BM_Timer >= BM_UpdateInterval then
        BM_Timer = 0
        UpdateCountdowns()
    end
end)

-- Register events
BM_Frame:RegisterEvent("ADDON_LOADED")
BM_Frame:RegisterEvent("UNIT_AURA")

--------------------------------------------------------------------------------
-- GUI Config Panel
--------------------------------------------------------------------------------

local BM_ConfigFrame = nil
local BM_CurrentBuffsList = {}  -- Cache of current player buffs

-- Create config panel
local function CreateConfigPanel()
    if BM_ConfigFrame then return BM_ConfigFrame end

    -- Main window
    local frame = CreateFrame("Frame", "BuffMonitorConfigFrame", UIParent, "BackdropTemplate")
    frame:SetSize(420, 580)
    frame:SetPoint("CENTER", 0, 0)
    frame:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 8, right = 8, top = 8, bottom = 8 }
    })
    frame:SetBackdropColor(0, 0, 0, 1)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:Hide()

    -- Title
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.title:SetPoint("TOP", 0, -15)
    frame.title:SetText("|cff00ff00BuffMonitor|r 配置面板")

    -- Close button
    frame.closeBtn = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    frame.closeBtn:SetPoint("TOPRIGHT", -5, -5)
    frame.closeBtn:SetScript("OnClick", function() frame:Hide() end)

    local yOffset = -45

    --------------------------------------------------------------------------------
    -- Section 1: Basic Settings
    --------------------------------------------------------------------------------
    local section1 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    section1:SetPoint("TOPLEFT", 20, yOffset)
    section1:SetText("|cffffd700[ 基本设置 ]|r")
    yOffset = yOffset - 25

    -- Show text checkbox
    frame.showTextCheck = CreateFrame("CheckButton", "BM_ShowTextCheckbox", frame, "UICheckButtonTemplate")
    frame.showTextCheck:SetPoint("TOPLEFT", 20, yOffset)
    frame.showTextCheck:SetSize(26, 26)
    frame.showTextCheck.text = frame.showTextCheck:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.showTextCheck.text:SetPoint("LEFT", frame.showTextCheck, "RIGHT", 5, 0)
    frame.showTextCheck.text:SetText("显示进度条下方的文字倒计时")
    frame.showTextCheck:SetScript("OnClick", function(self)
        BM_ShowText = self:GetChecked()
        if BuffMonitorDB then BuffMonitorDB.showText = BM_ShowText end
        UpdateTextVisibility()
    end)
    yOffset = yOffset - 28

    -- Debug mode checkbox
    frame.debugCheck = CreateFrame("CheckButton", "BM_DebugCheckbox", frame, "UICheckButtonTemplate")
    frame.debugCheck:SetPoint("TOPLEFT", 20, yOffset)
    frame.debugCheck:SetSize(26, 26)
    frame.debugCheck.text = frame.debugCheck:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.debugCheck.text:SetPoint("LEFT", frame.debugCheck, "RIGHT", 5, 0)
    frame.debugCheck.text:SetText("调试模式 (在聊天框输出所有Buff信息)")
    frame.debugCheck:SetScript("OnClick", function(self)
        BM_Debug = self:GetChecked()
        if BuffMonitorDB then BuffMonitorDB.debug = BM_Debug end
    end)
    yOffset = yOffset - 30

    -- Scale slider
    local scaleLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    scaleLabel:SetPoint("TOPLEFT", 20, yOffset)
    scaleLabel:SetText("缩放大小:")

    frame.scaleValue = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.scaleValue:SetPoint("LEFT", scaleLabel, "RIGHT", 5, 0)
    frame.scaleValue:SetText("100%")

    frame.scaleSlider = CreateFrame("Slider", "BM_ScaleSlider", frame, "OptionsSliderTemplate")
    frame.scaleSlider:SetPoint("TOPLEFT", 20, yOffset - 20)
    frame.scaleSlider:SetSize(280, 17)
    frame.scaleSlider:SetMinMaxValues(0.5, 2.0)
    frame.scaleSlider:SetValueStep(0.05)
    frame.scaleSlider:SetObeyStepOnDrag(true)
    frame.scaleSlider.Low:SetText("50%")
    frame.scaleSlider.High:SetText("200%")
    frame.scaleSlider.Text:SetText("")

    frame.scaleSlider:SetScript("OnValueChanged", function(self, value)
        value = math.floor(value * 20 + 0.5) / 20  -- Round to 0.05
        frame.scaleValue:SetText(string.format("%d%%", value * 100))
        ApplyScale(value)
    end)

    -- Reset scale button
    frame.resetScaleBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.resetScaleBtn:SetSize(80, 20)
    frame.resetScaleBtn:SetPoint("LEFT", frame.scaleSlider, "RIGHT", 10, 0)
    frame.resetScaleBtn:SetText("重置")
    frame.resetScaleBtn:SetScript("OnClick", function()
        frame.scaleSlider:SetValue(1.0)
    end)
    yOffset = yOffset - 50

    -- Unlock/Lock position buttons
    frame.unlockBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.unlockBtn:SetSize(120, 24)
    frame.unlockBtn:SetPoint("TOPLEFT", 20, yOffset)
    frame.unlockBtn:SetText("解锁位置")
    frame.unlockBtn:SetScript("OnClick", function()
        UnlockFrame()
    end)

    frame.lockBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.lockBtn:SetSize(120, 24)
    frame.lockBtn:SetPoint("LEFT", frame.unlockBtn, "RIGHT", 10, 0)
    frame.lockBtn:SetText("锁定位置")
    frame.lockBtn:SetScript("OnClick", function()
        LockFrame()
    end)

    frame.testBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.testBtn:SetSize(120, 24)
    frame.testBtn:SetPoint("LEFT", frame.lockBtn, "RIGHT", 10, 0)
    frame.testBtn:SetText("测试效果")
    frame.testBtn:SetScript("OnClick", function()
        -- Trigger test
        SlashCmdList["BUFFMONITOR"]("test")
    end)
    yOffset = yOffset - 40

    --------------------------------------------------------------------------------
    -- Section 2: Add Buff
    --------------------------------------------------------------------------------
    local section2 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    section2:SetPoint("TOPLEFT", 20, yOffset)
    section2:SetText("|cffffd700[ 添加监控 ]|r")
    yOffset = yOffset - 25

    -- Buff ID input box
    frame.inputLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.inputLabel:SetPoint("TOPLEFT", 20, yOffset)
    frame.inputLabel:SetText("Buff ID:")

    frame.inputBox = CreateFrame("EditBox", "BM_InputBox", frame, "InputBoxTemplate")
    frame.inputBox:SetSize(120, 20)
    frame.inputBox:SetPoint("LEFT", frame.inputLabel, "RIGHT", 10, 0)
    frame.inputBox:SetAutoFocus(false)
    frame.inputBox:SetNumeric(true)
    frame.inputBox:SetScript("OnEnterPressed", function(self)
        local id = tonumber(self:GetText())
        if id then
            AddMonitoredBuff(id)
            self:SetText("")
            frame:RefreshMonitorList()
        end
        self:ClearFocus()
    end)

    frame.addBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.addBtn:SetSize(80, 22)
    frame.addBtn:SetPoint("LEFT", frame.inputBox, "RIGHT", 10, 0)
    frame.addBtn:SetText("添加")
    frame.addBtn:SetScript("OnClick", function()
        local id = tonumber(frame.inputBox:GetText())
        if id then
            AddMonitoredBuff(id)
            frame.inputBox:SetText("")
            frame:RefreshMonitorList()
        end
    end)
    yOffset = yOffset - 35

    --------------------------------------------------------------------------------
    -- Section 3: Current Buffs List (click to add)
    --------------------------------------------------------------------------------
    local section3 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    section3:SetPoint("TOPLEFT", 20, yOffset)
    section3:SetText("|cffffd700[ 当前身上的 Buff ]|r (点击添加监控)")
    yOffset = yOffset - 5

    frame.scanBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.scanBtn:SetSize(80, 20)
    frame.scanBtn:SetPoint("LEFT", section3, "RIGHT", 10, 0)
    frame.scanBtn:SetText("刷新")
    frame.scanBtn:SetScript("OnClick", function()
        frame:RefreshCurrentBuffs()
    end)
    yOffset = yOffset - 20

    -- Current buffs scroll list
    frame.currentBuffsScroll = CreateFrame("ScrollFrame", "BM_CurrentBuffsScroll", frame, "UIPanelScrollFrameTemplate")
    frame.currentBuffsScroll:SetSize(370, 100)
    frame.currentBuffsScroll:SetPoint("TOPLEFT", 20, yOffset)

    frame.currentBuffsContent = CreateFrame("Frame", nil, frame.currentBuffsScroll)
    frame.currentBuffsContent:SetSize(350, 100)
    frame.currentBuffsScroll:SetScrollChild(frame.currentBuffsContent)
    frame.currentBuffsContent.buttons = {}
    yOffset = yOffset - 115

    --------------------------------------------------------------------------------
    -- Section 4: Monitored Buffs List
    --------------------------------------------------------------------------------
    local section4 = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    section4:SetPoint("TOPLEFT", 20, yOffset)
    section4:SetText("|cffffd700[ 已监控的 Buff ]|r (点击移除)")
    yOffset = yOffset - 5

    frame.clearAllBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    frame.clearAllBtn:SetSize(80, 20)
    frame.clearAllBtn:SetPoint("LEFT", section4, "RIGHT", 10, 0)
    frame.clearAllBtn:SetText("清空全部")
    frame.clearAllBtn:SetScript("OnClick", function()
        for spellId, data in pairs(BM_ActiveBuffs) do
            if data.frame then data.frame:Hide() end
        end
        BM_ActiveBuffs = {}
        BM_MonitoredBuffs = {}
        if BuffMonitorDB then BuffMonitorDB.buffs = {} end
        frame:RefreshMonitorList()
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ff00[BuffMonitor]|r 已清除所有监控")
    end)
    yOffset = yOffset - 20

    -- Monitored buffs scroll list
    frame.monitorScroll = CreateFrame("ScrollFrame", "BM_MonitorScroll", frame, "UIPanelScrollFrameTemplate")
    frame.monitorScroll:SetSize(370, 120)
    frame.monitorScroll:SetPoint("TOPLEFT", 20, yOffset)

    frame.monitorContent = CreateFrame("Frame", nil, frame.monitorScroll)
    frame.monitorContent:SetSize(350, 120)
    frame.monitorScroll:SetScrollChild(frame.monitorContent)
    frame.monitorContent.buttons = {}

    --------------------------------------------------------------------------------
    -- Refresh current buffs list
    --------------------------------------------------------------------------------
    function frame:RefreshCurrentBuffs()
        -- Clear old buttons
        for _, btn in ipairs(self.currentBuffsContent.buttons) do
            btn:Hide()
            btn:SetParent(nil)
        end
        self.currentBuffsContent.buttons = {}
        BM_CurrentBuffsList = {}

        -- Scan buffs
        for i = 1, 40 do
            local name, icon, count, debuffType, duration, expirationTime, source, isStealable, nameplateShowPersonal, spellId = UnitBuff("player", i)
            if not name then break end
            if spellId then
                table.insert(BM_CurrentBuffsList, {
                    id = spellId,
                    name = name,
                    icon = icon,
                    duration = duration or 0
                })
            end
        end

        -- Create buttons
        local contentHeight = #BM_CurrentBuffsList * 22
        self.currentBuffsContent:SetHeight(math.max(contentHeight, 100))

        for i, buffInfo in ipairs(BM_CurrentBuffsList) do
            local btn = CreateFrame("Button", nil, self.currentBuffsContent)
            btn:SetSize(340, 20)
            btn:SetPoint("TOPLEFT", 0, -(i-1) * 22)

            -- Background highlight
            btn.highlight = btn:CreateTexture(nil, "BACKGROUND")
            btn.highlight:SetAllPoints()
            btn.highlight:SetColorTexture(1, 1, 1, 0.1)
            btn.highlight:Hide()

            -- Already added marker
            if BM_MonitoredBuffs[buffInfo.id] then
                btn.highlight:SetColorTexture(0, 1, 0, 0.2)
                btn.highlight:Show()
            end

            btn:SetScript("OnEnter", function(self)
                if not BM_MonitoredBuffs[buffInfo.id] then
                    self.highlight:SetColorTexture(1, 1, 1, 0.1)
                    self.highlight:Show()
                end
            end)
            btn:SetScript("OnLeave", function(self)
                if not BM_MonitoredBuffs[buffInfo.id] then
                    self.highlight:Hide()
                end
            end)

            -- Icon
            btn.icon = btn:CreateTexture(nil, "ARTWORK")
            btn.icon:SetSize(18, 18)
            btn.icon:SetPoint("LEFT", 2, 0)
            btn.icon:SetTexture(buffInfo.icon)

            -- Text
            btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            btn.text:SetPoint("LEFT", btn.icon, "RIGHT", 5, 0)
            btn.text:SetPoint("RIGHT", -5, 0)
            btn.text:SetJustifyH("LEFT")

            local durationText = buffInfo.duration > 0 and string.format("%.0f秒", buffInfo.duration) or "永久"
            local statusText = BM_MonitoredBuffs[buffInfo.id] and "|cff00ff00[已添加]|r " or ""
            btn.text:SetText(string.format("%s|cffff8800%d|r - %s (%s)", statusText, buffInfo.id, buffInfo.name, durationText))

            btn:SetScript("OnClick", function()
                if not BM_MonitoredBuffs[buffInfo.id] then
                    AddMonitoredBuff(buffInfo.id)
                    frame:RefreshCurrentBuffs()
                    frame:RefreshMonitorList()
                end
            end)

            table.insert(self.currentBuffsContent.buttons, btn)
        end
    end

    --------------------------------------------------------------------------------
    -- Refresh monitored buffs list
    --------------------------------------------------------------------------------
    function frame:RefreshMonitorList()
        -- Clear old buttons
        for _, btn in ipairs(self.monitorContent.buttons) do
            btn:Hide()
            btn:SetParent(nil)
        end
        self.monitorContent.buttons = {}

        -- Collect monitored buffs
        local monitoredList = {}
        for spellId, _ in pairs(BM_MonitoredBuffs) do
            -- Get spell name via GetSpellInfo (works even if buff is not active)
            local buffName = GetSpellInfo(spellId)
            table.insert(monitoredList, {
                id = spellId,
                name = buffName or "(ID:" .. spellId .. ")"
            })
        end

        -- Sort by ID
        table.sort(monitoredList, function(a, b) return a.id < b.id end)

        local contentHeight = #monitoredList * 24
        self.monitorContent:SetHeight(math.max(contentHeight, 120))

        for i, info in ipairs(monitoredList) do
            local btn = CreateFrame("Button", nil, self.monitorContent)
            btn:SetSize(340, 22)
            btn:SetPoint("TOPLEFT", 0, -(i-1) * 24)

            -- Background
            btn.bg = btn:CreateTexture(nil, "BACKGROUND")
            btn.bg:SetAllPoints()
            btn.bg:SetColorTexture(0.2, 0.2, 0.2, 0.5)

            btn:SetScript("OnEnter", function(self)
                self.bg:SetColorTexture(0.5, 0.2, 0.2, 0.5)
            end)
            btn:SetScript("OnLeave", function(self)
                self.bg:SetColorTexture(0.2, 0.2, 0.2, 0.5)
            end)

            -- Text
            btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            btn.text:SetPoint("LEFT", 10, 0)
            btn.text:SetText(string.format("|cffff8800%d|r - %s", info.id, info.name))

            -- Delete marker
            btn.delText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            btn.delText:SetPoint("RIGHT", -10, 0)
            btn.delText:SetText("|cffff0000[X 移除]|r")

            btn:SetScript("OnClick", function()
                RemoveMonitoredBuff(info.id)
                frame:RefreshMonitorList()
                frame:RefreshCurrentBuffs()
            end)

            table.insert(self.monitorContent.buttons, btn)
        end

        -- If list is empty
        if #monitoredList == 0 then
            local emptyText = self.monitorContent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            emptyText:SetPoint("CENTER", 0, 0)
            emptyText:SetText("|cff888888(暂无监控的 Buff)|r")
            local emptyBtn = CreateFrame("Frame", nil, self.monitorContent)
            emptyBtn.text = emptyText
            table.insert(self.monitorContent.buttons, emptyBtn)
        end
    end

    --------------------------------------------------------------------------------
    -- Refresh on show
    --------------------------------------------------------------------------------
    frame:SetScript("OnShow", function(self)
        self.debugCheck:SetChecked(BM_Debug)
        self.showTextCheck:SetChecked(BM_ShowText)
        self.scaleSlider:SetValue(BM_Scale)
        self.scaleValue:SetText(string.format("%d%%", BM_Scale * 100))
        self:RefreshCurrentBuffs()
        self:RefreshMonitorList()
    end)

    BM_ConfigFrame = frame
    return frame
end

-- Show/hide config panel
ToggleConfigPanel = function()
    local panel = CreateConfigPanel()
    if panel:IsShown() then
        panel:Hide()
    else
        panel:Show()
    end
end

-- Expose to slash commands
_G.BuffMonitor_ToggleConfig = ToggleConfigPanel
