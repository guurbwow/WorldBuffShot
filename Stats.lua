local _, ns = ...

-- Counters and their window. "Current" runs until the player resets it (it survives
-- logging out); "Lifetime" keeps counting. Both are shared by all characters.
local Stats = {}
ns.Stats = Stats

-- Only victims with world buffs count.
local ROWS = {
    { key = "buffedKills", label = "Kills with world buffs" },
    { key = "buffsRemoved", label = "World buffs removed" },
    { key = "buffedBGDeaths", label = "BG target deaths" },
}
local WIDTH, ROW_HEIGHT, TOP = 270, 16, 44

local saved     -- db.stats
local window

local function NewCounters()
    return { buffs = {} }
end

local function Refresh()
    if not window then return end
    for _, row in ipairs(window.rows) do
        row.current:SetText(saved.current[row.key] or 0)
        row.lifetime:SetText(saved.lifetime[row.key] or 0)
    end
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("World buffs removed by your kills")
    local names = {}
    for name in pairs(saved.lifetime.buffs) do names[#names + 1] = name end
    table.sort(names, function(a, b)
        local countA, countB = saved.lifetime.buffs[a], saved.lifetime.buffs[b]
        if countA ~= countB then return countA > countB end
        return a < b
    end)
    if #names == 0 then GameTooltip:AddLine("None yet", 0.7, 0.7, 0.7) end
    for _, name in ipairs(names) do
        GameTooltip:AddDoubleLine(name,
            ("%d / %d"):format(saved.current.buffs[name] or 0, saved.lifetime.buffs[name]), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:AddLine(saved.locked and "Locked: /wbs lock to move it" or "Drag to move", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function ColumnText(parent, right, y, font)
    local text = parent:CreateFontString(nil, "OVERLAY", font)
    text:SetPoint("TOPRIGHT", right, y)
    text:SetJustifyH("RIGHT")
    return text
end

local function CreateWindow()
    local frame = CreateFrame("Frame", "WorldBuffShotStats", UIParent, "BackdropTemplate")
    frame:SetSize(WIDTH, TOP + #ROWS * ROW_HEIGHT + 34)
    frame:SetFrameStrata("MEDIUM")
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(0, 0, 0, 0.75)
    frame:SetBackdropBorderColor(0.6, 0.6, 0.6)

    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        if not saved.locked then self:StartMoving() end
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relative, x, y = self:GetPoint()
        saved.position = { point, relative, x, y }
    end)
    frame:SetScript("OnEnter", ShowTooltip)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("World Buff Shot")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() Stats.SetShown(false) end)

    ColumnText(frame, -72, -28, "GameFontNormalSmall"):SetText("Current")
    ColumnText(frame, -12, -28, "GameFontNormalSmall"):SetText("Lifetime")
    frame.rows = {}
    for i, info in ipairs(ROWS) do
        local y = -TOP - (i - 1) * ROW_HEIGHT
        local label = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("TOPLEFT", 10, y)
        label:SetText(info.label)
        frame.rows[i] = {
            key = info.key,
            current = ColumnText(frame, -72, y, "GameFontHighlightSmall"),
            lifetime = ColumnText(frame, -12, y, "GameFontHighlightSmall"),
        }
    end

    local reset = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    reset:SetSize(100, 20)
    reset:SetPoint("BOTTOMLEFT", 8, 8)
    reset:SetText("Reset current")
    reset:SetScript("OnClick", function() Stats.Reset() end)
    frame.reset, frame.close = reset, close
    return frame
end

local function Place()
    window:ClearAllPoints()
    local position = saved.position
    if position then
        window:SetPoint(position[1], UIParent, position[2], position[3], position[4])
    else
        window:SetPoint("RIGHT", UIParent, "RIGHT", -60, 0)
    end
end

function Stats.Init(db)
    db.stats = db.stats or { shown = true, locked = false }
    saved = db.stats
    saved.current = saved.current or NewCounters()
    saved.lifetime = saved.lifetime or NewCounters()
    Stats.SetShown(saved.shown)
end

function Stats.SetShown(shown)
    saved.shown = shown
    if shown and not window then
        window = CreateWindow()
        Place()
    end
    if window then window:SetShown(shown) end
    Refresh()
end

function Stats.Toggle()
    Stats.SetShown(not saved.shown)
    return saved.shown
end

function Stats.ToggleLock()
    saved.locked = not saved.locked
    return saved.locked
end

function Stats.ResetPosition()
    saved.position = nil
    Stats.SetShown(true)
    Place()
end

-- Resets the current counters, or everything when lifetime is true.
function Stats.Reset(lifetime)
    saved.current = NewCounters()
    if lifetime then saved.lifetime = NewCounters() end
    Refresh()
end

local function Add(key, amount)
    for _, counters in ipairs({ saved.current, saved.lifetime }) do
        counters[key] = (counters[key] or 0) + amount
    end
end

-- buffs: [buff name] = buff
function Stats.AddKill(buffs)
    local count = 0
    for name in pairs(buffs) do
        count = count + 1
        for _, counters in ipairs({ saved.current, saved.lifetime }) do
            counters.buffs[name] = (counters.buffs[name] or 0) + 1
        end
    end
    Add("buffedKills", 1)
    Add("buffsRemoved", count)
    Refresh()
end

-- Battlegrounds hide the killer: counted apart from kills.
function Stats.AddBGDeath()
    Add("buffedBGDeaths", 1)
    Refresh()
end
