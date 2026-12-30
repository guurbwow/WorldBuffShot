local ADDON, ns = ...

local BANNER_TIME = 6       -- seconds the message stays on screen
local SHOT_DELAY = 0.4      -- lets the message render before the screenshot
local KILL_WAIT = 0.3       -- lets the buff removals caused by the death come in
local PET_KILL_WAIT = 0.5   -- waits for a kill event before crediting our pet
local DEATH_WINDOW = 2      -- buffs lost this recently count as lost to the kill
local PET_WINDOW = 4        -- seconds since our pet last attacked the victim
local MEMORY_TIME = 600     -- seconds the buffs seen on an enemy are trusted
local MEMORY_LIMIT = 300    -- enemies remembered at most
local MARKER_TIME = 1.5     -- seconds the Discord marker stays on screen
local GUILD_EXPIRY = 300    -- seconds a guild message waits for a click or the end of combat
local GUILD_LIMIT = 5       -- guild messages waiting at most
local FALLBACK_ICON = 136243

-- Forever (1.60, interface 16xxx) closes the combat log to addons.
local build = select(4, GetBuildInfo())
local isForever = build >= 16000 and build < 20000
local useCombatLog = not isForever and CombatLogGetCurrentEventInfo ~= nil

local db
local tracked = {}          -- [id] and [name] = { name, icon }

-- What we know about an enemy player:
--   label     name, guild and rank, ready to display
--   buffs     [auraInstanceID] = tracked buff currently seen on them
--   lost      [buff name] = { buff, at }, as a death removes the buffs before the kill event
--   seen, killedAt   GetTime() stamps
local enemies = {}          -- [GUID] = record
local enemyCount = 0
local targetRecord          -- record of the current target, if it is an enemy player
local targetWasAlive = false
local targetSerial = 0      -- changes with every target change
local petTarget, lastPetTarget, petTargetLeftAt
local partyKills = {}       -- [victim GUID] = GetTime() a kill event named them

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100World Buff Shot|r: " .. msg)
end

-- Returns nil when the client keeps the value secret.
local function Readable(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function Query(fn, ...)
    if not fn then return nil end
    local ok, value = pcall(fn, ...)
    if ok then return Readable(value) end
end

local function Within(stamp, seconds)
    return stamp ~= nil and GetTime() - stamp <= seconds
end

local function SpellInfo(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(id)
        if info then return info.name, info.iconID end
    elseif GetSpellInfo then
        local name, _, icon = GetSpellInfo(id)
        return name, icon
    end
end

local function BuildLists()
    wipe(tracked)
    local function add(id)
        if db.removed[id] then return end
        local name, icon = SpellInfo(id)
        if name then
            local buff = { name = name, icon = icon or FALLBACK_ICON }
            tracked[id] = buff
            tracked[name] = buff
        end
    end
    for _, id in ipairs(ns.DEFAULT_BUFFS) do add(id) end
    for id in pairs(db.extra) do add(id) end
end

-- Banner and screenshot ----------------------------------------------------------

local banner = CreateFrame("Frame", nil, UIParent)
banner:SetSize(800, 160)
banner:SetPoint("CENTER", 0, 180)
banner:SetFrameStrata("HIGH")
banner:Hide()
banner.text = banner:CreateFontString(nil, "OVERLAY")
banner.text:SetFont(STANDARD_TEXT_FONT, 22, "OUTLINE")
banner.text:SetPoint("CENTER")

local hideAt = 0
local shotPending = false
local bannerText = ""
banner:SetScript("OnUpdate", function(self)
    if GetTime() >= hideAt then self:Hide() end
end)

-- Color strip in the top left corner. The Discord uploader only sends screenshots
-- that carry it, so manual screenshots stay private. Keep in sync with DiscordUpload.ps1.
local MARKER_COLORS = { { 1, 0, 1 }, { 0, 1, 0 }, { 0, 0, 1 }, { 1, 1, 0 }, { 0, 1, 1 }, { 1, 0, 0 } }
local marker = CreateFrame("Frame", nil, UIParent)
marker:SetSize(#MARKER_COLORS * 10, 10)
marker:SetPoint("TOPLEFT")
marker:SetFrameStrata("TOOLTIP")
marker:Hide()
for i, color in ipairs(MARKER_COLORS) do
    local square = marker:CreateTexture(nil, "OVERLAY")
    square:SetSize(10, 10)
    square:SetPoint("TOPLEFT", (i - 1) * 10, 0)
    square:SetColorTexture(color[1], color[2], color[3], 1)
end
local markerHideAt = 0
marker:SetScript("OnUpdate", function(self)
    if GetTime() >= markerHideAt then self:Hide() end
end)

local function ShowAndShoot(text)
    -- Events close together share one screenshot.
    bannerText = shotPending and (bannerText .. "\n\n" .. text) or text
    banner.text:SetText(bannerText)
    hideAt = GetTime() + BANNER_TIME
    banner:Show()
    if db.discord then
        markerHideAt = GetTime() + MARKER_TIME
        marker:Show()
    end
    if shotPending then return end
    shotPending = true
    C_Timer.After(SHOT_DELAY, function()
        shotPending = false
        Screenshot()
    end)
end

-- buffs: [buff name] = buff
local function BuffLines(buffs)
    local lines = {}
    for name, buff in pairs(buffs) do
        lines[#lines + 1] = ("|T%s:22|t %s"):format(buff.icon, name)
    end
    table.sort(lines)
    return table.concat(lines, "\n")
end

-- Guild chat -------------------------------------------------------------------------

-- Forever may refuse guild messages sent by addon code. When that happens the message
-- goes to a secure button instead: the player's click sends it.
local guildQueue = {}       -- { text, at }
local guildTicking = false
local lastGuildSend         -- the last automatic send, in case the client blocks it
local guildButton
local ProcessGuildQueue

local function PlainText(text)
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    -- Nothing here may break out of the "/g" macro line.
    text = text:gsub("|", ""):gsub(";", ","):gsub("%c", " ")
    if #text > 240 then
        -- Cut before a multi-byte character rather than inside it.
        local last = 240
        while last > 0 and (text:byte(last + 1) or 0) >= 128 and text:byte(last + 1) < 192 do
            last = last - 1
        end
        text = text:sub(1, last)
    end
    return text
end

local function ChatLocked()
    if not (C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) then return false end
    return Query(C_ChatInfo.InChatMessagingLockdown) ~= false
end

local function CreateGuildButton()
    local button = CreateFrame("Button", "WorldBuffShotGuildButton", UIParent,
        "SecureActionButtonTemplate, UIPanelButtonTemplate")
    button:SetSize(170, 26)
    button:SetPoint("TOP", 0, -120)
    button:RegisterForClicks("AnyUp")
    button:SetAttribute("useOnKeyDown", false)
    button:SetAttribute("type1", "macro")  -- left click sends, right click discards
    button:SetScript("PostClick", function()
        table.remove(guildQueue, 1)
        ProcessGuildQueue()
    end)
    button:SetScript("OnEnter", function(self)
        local item = guildQueue[1]
        if not item then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(item.text, 1, 1, 1, 1, true)
        GameTooltip:AddLine("Left click: send to guild. Right click: discard.")
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    return button
end

local function UpdateGuildButton()
    if InCombatLockdown() then return end
    local item = db.guildClick and guildQueue[1]
    if not item or ChatLocked() then
        if guildButton then guildButton:Hide() end
        return
    end
    guildButton = guildButton or CreateGuildButton()
    guildButton:SetAttribute("macrotext1", "/g " .. item.text)
    guildButton:SetText(#guildQueue > 1 and ("Tell guild (%d)"):format(#guildQueue) or "Tell guild")
    guildButton:Show()
end

function ProcessGuildQueue()
    while guildQueue[1] and not Within(guildQueue[1].at, GUILD_EXPIRY) do
        table.remove(guildQueue, 1)
    end
    -- One message per pass, so that a refusal is known before the next one.
    if not db.guildClick and guildQueue[1] and not ChatLocked() then
        lastGuildSend = table.remove(guildQueue, 1)
        lastGuildSend.sentAt = GetTime()
        pcall(C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage, lastGuildSend.text, "GUILD")
    end
    UpdateGuildButton()
    if guildQueue[1] and not guildTicking then
        guildTicking = true
        C_Timer.After(1, function()
            guildTicking = false
            ProcessGuildQueue()
        end)
    end
end

local function TellGuild(text)
    if not db.guild or Query(IsInGuild) == false then return end
    if #guildQueue >= GUILD_LIMIT then table.remove(guildQueue, 1) end
    guildQueue[#guildQueue + 1] = { text = PlainText("[World Buff Shot] " .. text), at = GetTime() }
    ProcessGuildQueue()
end

local function OnActionBlocked(addon)
    if addon ~= ADDON or not lastGuildSend or not Within(lastGuildSend.sentAt, 2) then return end
    table.insert(guildQueue, 1, lastGuildSend)
    lastGuildSend = nil
    if not db.guildClick then
        db.guildClick = true
        Print("the game blocks automatic guild messages: click the \"Tell guild\" button instead")
    end
    ProcessGuildQueue()
end

-- Comma-separated buff names, for chat.
local function BuffNames(buffs)
    local names = {}
    for name in pairs(buffs) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ", ")
end

-- Enemy records --------------------------------------------------------------------

local function ColoredName(name, second, class)
    if second and second ~= "" then
        -- A surname on Forever, a realm elsewhere.
        name = name .. (isForever and " " or "-") .. second
    end
    local color = class and RAID_CLASS_COLORS[class]
    return color and ("|c" .. color.colorStr .. name .. "|r") or name
end

local function UnitLabel(unit)
    local ok, name, second = pcall(UnitName, unit)
    local okClass, _, class = pcall(UnitClass, unit)
    local label = ColoredName(ok and Readable(name) or UNKNOWN or "?",
        ok and Readable(second), okClass and Readable(class))

    local okGuild, guild, rank = pcall(GetGuildInfo, unit)
    guild = okGuild and Readable(guild)
    rank = okGuild and Readable(rank)
    if guild then
        label = "<" .. guild .. "> " .. label
        if rank then label = label .. " (" .. rank .. ")" end
    end
    return label
end

local function GUIDLabel(guid)
    local ok, _, class, _, _, _, name, second = pcall(GetPlayerInfoByGUID, guid)
    name = ok and Readable(name)
    if not name or name == "" then return UNKNOWN or "?" end
    return ColoredName(name, Readable(second), Readable(class))
end

local function NewRecord()
    return { buffs = {}, lost = {}, seen = GetTime() }
end

local function RecordByGUID(guid)
    local record = enemies[guid]
    if not record then
        if enemyCount >= MEMORY_LIMIT then
            enemies, enemyCount = {}, 0
        end
        record = NewRecord()
        enemies[guid] = record
        enemyCount = enemyCount + 1
    end
    return record
end

local function IsPlayerGUID(guid)
    return type(guid) == "string" and guid:find("^Player%-") ~= nil
end

local function IsEnemyPlayer(unit)
    return Query(UnitIsPlayer, unit) == true
        and Query(UnitCanAttack, "player", unit) == true
end

-- Returns the tracked buffs found, and true only if every buff could be read.
local function ReadBuffs(unit)
    local found = {}
    if Query(UnitIsVisible, unit) ~= true then return found, false end
    for i = 1, 255 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
        if not ok or (issecretvalue and issecretvalue(aura)) then return found, false end
        if not aura then return found, true end
        local iid = Readable(aura.auraInstanceID)
        local id, name = Readable(aura.spellId), Readable(aura.name)
        if not iid or not (id or name) then return found, false end
        local buff = (id and tracked[id]) or (name and tracked[name])
        if buff then found[iid] = buff end
    end
    return found, false
end

-- Kills ------------------------------------------------------------------------------

-- Buffs the victim still had, or lost as they died.
local function BuffsAtDeath(record)
    local buffs, any = {}, false
    if Within(record.seen, MEMORY_TIME) then
        for _, buff in pairs(record.buffs) do
            buffs[buff.name], any = buff, true
        end
    end
    for name, loss in pairs(record.lost) do
        if Within(loss.at, DEATH_WINDOW) then buffs[name], any = loss.buff, true end
    end
    return buffs, any
end

-- Without a known world buff on the victim nothing happens: no stats, no screenshot.
-- verb: "killed" for our own kills, which are the only ones counted as such.
local function OnKill(record, verb)
    if Within(record.killedAt, 3) then return end
    record.killedAt = GetTime()
    C_Timer.After(KILL_WAIT, function()
        local buffs, any = BuffsAtDeath(record)
        record.buffs, record.lost = {}, {}
        if not any then return end
        if verb == "killed" then
            ns.Stats.AddKill(buffs)
        elseif verb == "died" then
            ns.Stats.AddBGDeath()
        end
        if db.kills == "off" then return end
        ShowAndShoot(record.label .. "\n" .. verb .. "\nlost\n" .. BuffLines(buffs))
        TellGuild(record.label .. " " .. verb .. ", lost: " .. BuffNames(buffs))
    end)
end

local function KillByGUID(guid, verb)
    local record = RecordByGUID(guid)
    record.label = record.label or GUIDLabel(guid)
    OnKill(record, verb or "killed")
end

local function IsMine(guid)
    return guid == Query(UnitGUID, "player") or guid == Query(UnitGUID, "pet")
end

local function IsGroup(guid)
    local count = GetNumGroupMembers()
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, count do
        if guid == Query(UnitGUID, prefix .. i) or guid == Query(UnitGUID, prefix .. "pet" .. i) then
            return true
        end
    end
    return false
end

-- Battlegrounds hide who killed whom. If our target died right then, say so
-- without claiming the killing blow.
local function OnHiddenKill()
    local record, serial = targetRecord, targetSerial
    if not record or not targetWasAlive then return end
    C_Timer.After(KILL_WAIT, function()
        if serial == targetSerial and targetWasAlive and db.enabled
            and Query(UnitIsDeadOrGhost, "target") == true then
            targetWasAlive = false
            OnKill(record, "died")
        end
    end)
end

local function OnPartyKill(attacker, victim)
    attacker, victim = Readable(attacker), Readable(victim)
    if not attacker or not victim then
        OnHiddenKill()
        return
    end
    if not IsPlayerGUID(victim) then return end
    partyKills[victim] = GetTime()
    if IsMine(attacker) then
        KillByGUID(victim)
    elseif db.group and IsGroup(attacker) then
        KillByGUID(victim, "killed by the group")
    end
end

local function NotePetTarget()
    local guid = Query(UnitGUID, "pettarget")
    if guid ~= petTarget then
        lastPetTarget, petTargetLeftAt = petTarget, GetTime()
        petTarget = guid
    end
end

-- The game may send no kill event for a pet's killing blow: if our pet was on the
-- victim and nobody else is named, the kill is ours.
local function OnUnitDied(guid)
    guid = Readable(guid)
    if not IsPlayerGUID(guid) then return end
    local byPet = guid == petTarget or (guid == lastPetTarget and Within(petTargetLeftAt, PET_WINDOW))
    if not byPet then return end
    C_Timer.After(PET_KILL_WAIT, function()
        if db.enabled and not Within(partyKills[guid], 3) then KillByGUID(guid) end
    end)
end

-- Watching enemies ----------------------------------------------------------------------

-- Updates what we know about a unit. baseline: first look, nothing can be "lost" yet.
local function Scan(unit, baseline, info)
    if not IsEnemyPlayer(unit) or Query(UnitIsDeadOrGhost, unit) == true then return end
    local guid = Query(UnitGUID, unit)
    local record
    if guid then
        record = RecordByGUID(guid)
    elseif unit == "target" then
        record = targetRecord or NewRecord()
    else
        return
    end
    -- The target token alone handles the target, so that no loss is missed.
    if unit ~= "target" and record == targetRecord then return end
    record.label = UnitLabel(unit)
    if useCombatLog then return record end

    local found, full = ReadBuffs(unit)
    local present, lost = {}, {}
    for _, buff in pairs(found) do present[buff.name] = true end
    if full then
        for _, buff in pairs(record.buffs) do
            -- A refreshed buff gets a new instance but is not lost.
            if not present[buff.name] then lost[buff.name] = buff end
        end
        record.buffs = found
    else
        pcall(function()
            local removed = info and Readable(info) and Readable(info.removedAuraInstanceIDs)
            if not removed or Query(UnitIsVisible, unit) ~= true then return end
            for _, iid in ipairs(removed) do
                iid = Readable(iid)
                local buff = iid and record.buffs[iid]
                if buff then
                    record.buffs[iid] = nil
                    if not present[buff.name] then lost[buff.name] = buff end
                end
            end
        end)
        for iid, buff in pairs(found) do record.buffs[iid] = buff end
    end
    if full or next(found) then record.seen = GetTime() end

    if not baseline then
        for name, buff in pairs(lost) do
            record.lost[name] = { buff = buff, at = GetTime() }
        end
    end
    return record
end

local function OnTargetChanged()
    targetSerial = targetSerial + 1
    targetRecord = nil
    targetRecord = Scan("target", true)
    targetWasAlive = targetRecord ~= nil
end

-- Combat log (Classic Era, Anniversary) -------------------------------------------------

local function OnCombatLog()
    local _, sub, _, source, _, _, _, dest, _, destFlags, _, spellID, spellName = CombatLogGetCurrentEventInfo()
    if sub == "PARTY_KILL" then
        OnPartyKill(source, dest)
    elseif sub == "UNIT_DIED" then
        OnUnitDied(dest)
    elseif sub == "SPELL_AURA_REMOVED" then
        local buff = tracked[spellID] or tracked[spellName]
        if not buff
            or bit.band(destFlags, COMBATLOG_OBJECT_REACTION_HOSTILE) == 0
            or bit.band(destFlags, COMBATLOG_OBJECT_TYPE_PLAYER) == 0 then return end
        local record = RecordByGUID(dest)
        record.label = record.label or GUIDLabel(dest)
        record.lost[buff.name] = { buff = buff, at = GetTime() }
    end
end

-- Slash commands ---------------------------------------------------------------------------

local function OnOff(value)
    return value and "on" or "off"
end

local function Status()
    Print(db.enabled and "enabled" or "disabled")
    Print(("kills: %s, group kills: %s"):format(db.kills, OnOff(db.group)))
    Print(("guild chat: %s, Discord marker: %s"):format(
        db.guild and (db.guildClick and "on (button)" or "on (automatic)") or "off", OnOff(db.discord)))
    if useCombatLog then return end
    if not Query(UnitExists, "target") then
        Print("target a player to check whether their buffs are readable")
        return
    end
    local found, full = ReadBuffs("target")
    local names = {}
    for _, buff in pairs(found) do names[#names + 1] = buff.name end
    Print("target buffs: " .. (full and "readable" or "hidden or out of range"))
    Print("world buffs seen: " .. (#names > 0 and table.concat(names, ", ") or "none"))
end

local function List()
    local seen, names = {}, {}
    for _, buff in pairs(tracked) do
        if not seen[buff.name] then
            seen[buff.name] = true
            names[#names + 1] = buff.name
        end
    end
    table.sort(names)
    Print(#names .. " tracked buffs: " .. table.concat(names, ", "))
end

local function EditBuff(cmd, id)
    local name = SpellInfo(id)
    if not name then
        Print("unknown spell: " .. id)
        return
    end
    if cmd == "add" then
        db.extra[id], db.removed[id] = true, nil
    else
        db.extra[id] = nil
        db.removed[id] = true
        -- Also drop variants sharing the name, or the name would still match.
        for _, other in ipairs(ns.DEFAULT_BUFFS) do
            if SpellInfo(other) == name then db.removed[other] = true end
        end
        for other in pairs(db.extra) do
            if SpellInfo(other) == name then db.extra[other] = nil end
        end
    end
    BuildLists()
    enemies, enemyCount = {}, 0
    OnTargetChanged()
    Print((cmd == "add" and "added: " or "removed: ") .. name)
end

local HELP = {
    "/wbs test - show a sample message and take a screenshot",
    "/wbs status - settings, and whether your target's buffs are readable",
    "/wbs kills on | off - screenshots of kills (stats keep counting)",
    "/wbs group - toggle kills by group members",
    "/wbs stats - show or hide the stats window; /wbs lock - lock or unlock it",
    "/wbs stats center - bring the window back to its default place",
    "/wbs reset - reset the current stats; /wbs reset lifetime - reset all stats for good",
    "/wbs guild - toggle announcing kills in guild chat",
    "/wbs discord - toggle marking screenshots for the Discord uploader",
    "/wbs list, add <spell ID>, remove <spell ID> - tracked buffs",
    "/wbs on | off - enable or disable the addon",
}

local TOGGLES = {
    group = "group kills",
    guild = "guild chat",
    discord = "Discord marker",
}

SLASH_WORLDBUFFSHOT1 = "/wbs"
SlashCmdList.WORLDBUFFSHOT = function(msg)
    local cmd, arg = msg:lower():match("^%s*(%S*)%s*(%S*)")
    local id = tonumber(arg)
    if cmd == "on" or cmd == "off" then
        db.enabled = cmd == "on"
        enemies, enemyCount = {}, 0
        OnTargetChanged()
        Print(db.enabled and "enabled" or "disabled")
    elseif cmd == "test" then
        local buff = tracked[22888] or select(2, next(tracked))
            or { name = "Test", icon = FALLBACK_ICON }
        local unit = Query(UnitExists, "target") and "target" or "player"
        ShowAndShoot(UnitLabel(unit) .. "\nkilled\nlost\n" .. BuffLines({ [buff.name] = buff }))
    elseif cmd == "kills" and (arg == "on" or arg == "off") then
        db.kills = arg
        Print("kills: " .. arg)
    elseif cmd == "stats" and arg == "" then
        Print("stats window: " .. (ns.Stats.Toggle() and "shown" or "hidden, /wbs stats to show it"))
    elseif cmd == "stats" and arg == "center" then
        ns.Stats.ResetPosition()
    elseif cmd == "lock" then
        Print("stats window: " .. (ns.Stats.ToggleLock() and "locked" or "unlocked"))
    elseif cmd == "reset" and (arg == "" or arg == "lifetime") then
        ns.Stats.Reset(arg == "lifetime")
        Print(arg == "lifetime" and "all stats reset" or "current stats reset")
    elseif TOGGLES[cmd] then
        db[cmd] = not db[cmd]
        if cmd == "guild" then
            -- Start afresh: try automatic messages again.
            db.guildClick = false
            guildQueue, lastGuildSend = {}, nil
            ProcessGuildQueue()
        end
        Print(TOGGLES[cmd] .. ": " .. OnOff(db[cmd]))
    elseif (cmd == "add" or cmd == "remove") and id then
        EditBuff(cmd, id)
    elseif cmd == "list" then
        List()
    elseif cmd == "status" then
        Status()
    else
        for _, line in ipairs(HELP) do Print(line) end
    end
end

-- Events -------------------------------------------------------------------------------------

local DEFAULTS = {
    enabled = true, kills = "on", group = false,
    guild = false, guildClick = false, discord = false,
}

local frame = CreateFrame("Frame")
local handlers = {}

function handlers.PLAYER_LOGIN()
    BuildLists()
    ns.Stats.Init(db)
    frame:RegisterEvent("PLAYER_TARGET_CHANGED")
    frame:RegisterEvent("PLAYER_REGEN_DISABLED")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("ADDON_ACTION_BLOCKED")
    frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    frame:RegisterUnitEvent("UNIT_TARGET", "pet")
    if useCombatLog then
        frame:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")
        return
    end
    frame:RegisterEvent("PARTY_KILL")
    frame:RegisterEvent("UNIT_DIED")
    frame:RegisterEvent("UNIT_AURA")
    frame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
    frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
end

function handlers.SCREENSHOT_FAILED()
    Print("the screenshot failed")
end

handlers.COMBAT_LOG_EVENT_UNFILTERED = OnCombatLog
handlers.PLAYER_TARGET_CHANGED = OnTargetChanged
handlers.UNIT_TARGET = NotePetTarget
handlers.PARTY_KILL = OnPartyKill
handlers.UNIT_DIED = OnUnitDied
handlers.ADDON_ACTION_BLOCKED = OnActionBlocked
handlers.ADDON_ACTION_FORBIDDEN = OnActionBlocked

function handlers.UNIT_AURA(unit, info)
    unit = Readable(unit)
    if unit == "target" or (type(unit) == "string" and unit:find("^nameplate")) then
        Scan(unit, false, info)
    end
end

function handlers.NAME_PLATE_UNIT_ADDED(unit)
    Scan(unit, true)
end

function handlers.UPDATE_MOUSEOVER_UNIT()
    Scan("mouseover", true)
end

-- Fires just before the lockdown: last chance to hide the secure button.
function handlers.PLAYER_REGEN_DISABLED()
    if guildButton and not InCombatLockdown() then guildButton:Hide() end
end

function handlers.PLAYER_REGEN_ENABLED()
    Scan("target")
    ProcessGuildQueue()
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("SCREENSHOT_FAILED")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        WorldBuffShotDB = WorldBuffShotDB or {}
        db = WorldBuffShotDB
        for key, value in pairs(DEFAULTS) do
            if db[key] == nil then db[key] = value end
        end
        if db.kills ~= "off" then db.kills = "on" end  -- test builds had other values
        db.extra = db.extra or {}
        db.removed = db.removed or {}
    elseif event == "PLAYER_LOGIN" or db.enabled then
        handlers[event](...)
    end
end)
