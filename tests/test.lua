local out = {}
local fails = 0
local SECRET = setmetatable({}, { __index = function() error("secret index") end })
local NAMES = { [15366]="Songflower Serenade",[22888]="Rallying Cry of the Dragonslayer",[527]="Dispel Magic",[988]="Dispel Magic",[370]="Purge",[133]="Fireball" }

local function World(build, classic, savedDB)
    local w = { now = 100, shots = 0, timers = {}, auras = {}, chat = {}, enemy = true, player = true, visible = true, mode = "ok" }
    local env = setmetatable({}, { __index = _G })
    env._G = env
    env.WorldBuffShotDB = savedDB
    env.GetBuildInfo = function() return "", "", "", build end
    env.GetTime = function() return w.now end
    env.UIParent = {}
    env.STANDARD_TEXT_FONT, env.UNKNOWN = "f", "Unknown"
    env.SlashCmdList = {}
    env.RAID_CLASS_COLORS = { MAGE = { colorStr = "ff00ffff" } }
    env.COMBATLOG_OBJECT_REACTION_HOSTILE, env.COMBATLOG_OBJECT_TYPE_PLAYER = 64, 1024
    env.bit = bit
    env.wipe = function(t) for k in pairs(t) do t[k] = nil end end
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) w.chat[#w.chat+1] = m end }
    env.Screenshot = function() w.shots = w.shots + 1 end
    env.C_Timer = { After = function(d, f) w.timers[#w.timers+1] = { w.now + d, f } end }
    env.issecretvalue = function(v) return v == SECRET end
    env.UnitName = function() if w.hideName then return SECRET, SECRET end return "Bob", "Smith" end
    env.UnitClass = function() return "Mage", "MAGE" end
    env.GetGuildInfo = function() return "Guild", "Officer" end
    env.UnitGUID = function(u) if u=="player" then return "Player-me" elseif u=="pet" then return "Pet-1" elseif u=="pettarget" then return w.petT elseif u=="party1" then return "Player-ally" elseif u=="target" or u=="nameplate1" then if w.hideName then return SECRET end return "Player-1" end end
    env.UnitIsDeadOrGhost = function() return w.dead or false end
    env.GetNumGroupMembers = function() return 1 end
    env.IsInRaid = function() return false end
    env.GetPlayerInfoByGUID = function() return "Mage","MAGE","Orc","Orc",2,"Zed","Moon" end
    env.UnitExists = function() return true end
    env.UnitIsPlayer = function() return w.player end
    env.UnitCanAttack = function() return w.enemy end
    env.UnitIsVisible = function() return w.visible end
    local function name(id) return NAMES[id] or ("Spell" .. id) end
    if classic then
        env.GetSpellInfo = function(id) return name(id), nil, 1 end
        env.CombatLogGetCurrentEventInfo = function() return unpack(w.cl, 1, 13) end
    else
        env.C_Spell = { GetSpellInfo = function(id) return { name = name(id), iconID = 1 } end }
    end
    env.C_UnitAuras = { GetAuraDataByIndex = function(_, i)
        if w.mode == "throw" then error("secret") end
        local a = w.auras[i]
        if a and w.mode == "secret" then return { auraInstanceID = SECRET, spellId = SECRET, name = SECRET } end
        return a and { auraInstanceID = a[1], spellId = a[2], name = name(a[2]) }
    end }
    w.said, w.blocks = {}, false
    env.IsInGuild = function() return true end
    env.InCombatLockdown = function() return w.combat or false end
    env.C_ChatInfo = { InChatMessagingLockdown = function() return w.locked or false end,
        SendChatMessage = function(m, c)
            assert(c == "GUILD")
            if w.blocks then w.fire("ADDON_ACTION_BLOCKED", "WorldBuffShot", "SendChatMessage") else w.said[#w.said+1] = m end
        end }
    w.named, w.tip = {}, {}
    env.GameTooltip = { SetOwner = function() w.tip = {} end, SetText = function() end, Show = function() end, Hide = function() end,
        AddLine = function(_, t) table.insert(w.tip, t) end, AddDoubleLine = function(_, a, b) table.insert(w.tip, a .. "=" .. b) end }
    env.CreateFrame = function(_, frameName)
        local f = { ev = {}, s = {}, attr = {} }
        if frameName then w.named[frameName] = f end
        for _, m in ipairs({ "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "SetClampedToScreen", "SetMovable", "EnableMouse", "RegisterForDrag", "StopMovingOrSizing", "ClearAllPoints" }) do f[m] = function() end end
        f.StartMoving = function() f.moving = true end
        f.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 12, -34 end
        f.SetShown = function(_, v) f.shown = v and true or false end
        local function guard() assert(not w.combat, "protected call in combat") end
        f.RegisterForClicks = function() end
        f.SetText = function(_, t) f.label = t end
        f.CreateTexture = function() return { SetSize = function() end, SetPoint = function() end, SetColorTexture = function() end } end
        f.SetAttribute = function(_, k, v) guard(); f.attr[k] = v; w.button = f end
        f.guard = guard
        f.SetScript = function(_, k, fn) f.s[k] = fn end
        f.RegisterEvent = function(_, e) f.ev[e] = true end
        f.RegisterUnitEvent = f.RegisterEvent
        f.UnregisterEvent = function(_, e) f.ev[e] = nil end
        f.Show = function() f.shown = true end
        f.Hide = function() f.shown = false end
        f.IsShown = function() return f.shown end
        f.SetSize, f.SetFrameStrata = function() end, function() end
        f.SetPoint = function(_, ...) f.point = { ... } end
        w.frames = w.frames or {}
        local isBanner = #w.frames == 0
        f.CreateFontString = function()
            local s = { SetFont = function() end, SetPoint = function() end, SetJustifyH = function() end }
            s.SetText = function(_, t) s.value = t; if isBanner then w.text = t end end
            return s
        end
        table.insert(w.frames, f)
        return f
    end
    local ns = {}
    for _, file in ipairs({ "Spells.lua", "Stats.lua", "WorldBuffShot.lua" }) do
        local chunk = assert(loadfile(ADDON_DIR .. file))
        setfenv(chunk, env)
        chunk("WorldBuffShot", ns)
    end
    w.env = env
    function w.fire(e, ...)
        local f = w.frames[3]
        if f.ev[e] then f.s.OnEvent(f, e, ...) end
    end
    function w.run(t)
        local stop = w.now + t
        while w.now < stop do
            w.now = w.now + 0.05
            local due = {}
            for i = #w.timers, 1, -1 do if w.timers[i][1] <= w.now then table.insert(due, 1, table.remove(w.timers, i)) end end
            for _, d in ipairs(due) do d[2]() end
            for i = 1, 2 do if w.frames[i].shown then w.frames[i].s.OnUpdate(w.frames[i]) end end
        end
    end
    w.fire("ADDON_LOADED", "WorldBuffShot")
    w.fire("PLAYER_LOGIN")
    function w.target(a) w.auras = a; w.fire("PLAYER_TARGET_CHANGED") end
    function w.aura(a, info) w.auras = a; w.fire("UNIT_AURA", "target", info) end
    function w.cast(id) w.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "c", id) end
    function w.slash(m) env.SlashCmdList.WORLDBUFFSHOT(m) end
    return w
end

local function T(label, build, classic, fn, shots, text)
    local w
    local ok, err = pcall(function() w = World(build, classic); fn(w); w.run(3) end)
    local good = ok and w.shots == shots and (not text or (w.text or ""):find(text, 1, true))
    if not good then fails = fails + 1 end
    out[#out+1] = (good and "ok   " or "FAIL ") .. label .. (good and "" or ("  err=" .. tostring(err) .. " shots=" .. tostring(w and w.shots) .. " text=" .. tostring(w and w.text)))
end
local F, E = 16001, 11509
local SF, RC, FB = { 1, 15366 }, { 2, 22888 }, { 3, 133 }

local function eq0(n) assert(n == 0) end
local ME, V = "Player-me", "Player-1"
local function die(w) w.dead = true; w.auras = {} end
T("kill with buffs", F, false, function(w) w.target{SF,RC}; die(w); w.fire("PARTY_KILL", ME, V) end, 1, "killed\nlost\n|T1:22|t Rallying")
T("kill: label", F, false, function(w) w.target{SF}; die(w); w.fire("PARTY_KILL", ME, V) end, 1, "<Guild> |cff00ffffBob Smith|r (Officer)")
T("kill: aura loss first, 1 shot", F, false, function(w) w.target{SF}; w.aura{}; die(w); w.fire("PARTY_KILL", ME, V) end, 1, "killed\nlost")
T("kill: aura loss 0.2s before, 1 shot", F, false, function(w) w.target{SF}; w.aura{}; w.run(0.2); die(w); w.fire("PARTY_KILL", ME, V) end, 1, "Songflower")
T("kill: auras hidden in combat", F, false, function(w) w.target{SF}; w.mode="throw"; w.aura({}, SECRET); die(w); w.fire("PARTY_KILL", ME, V) end, 1, "Songflower")
T("kill: never readable", F, false, function(w) w.mode="throw"; w.target{SF}; die(w); w.fire("PARTY_KILL", ME, V) end, 0)
T("kill: no buffs", F, false, function(w) w.target{FB}; die(w); w.fire("PARTY_KILL", ME, V) end, 0)
T("kill: kills off", F, false, function(w) w.slash("kills off"); w.target{SF}; die(w); w.fire("PARTY_KILL", ME, V) end, 0)
T("kill: never seen", F, false, function(w) w.slash("guild"); w.fire("PARTY_KILL", ME, "Player-9"); w.run(2); eq0(#w.said) end, 0)
T("kill: seen on nameplate", F, false, function(w) w.auras={SF}; w.fire("NAME_PLATE_UNIT_ADDED","nameplate1"); w.fire("PARTY_KILL", ME, V) end, 1, "Songflower")
T("kill: NPC", F, false, function(w) w.fire("PARTY_KILL", ME, "Creature-9") end, 0)
T("kill: by pet", F, false, function(w) w.target{SF}; w.fire("PARTY_KILL", "Pet-1", V) end, 1)
T("kill: pet, no kill event", F, false, function(w) w.target{SF}; w.petT=V; w.fire("UNIT_TARGET","pet"); die(w); w.petT=nil; w.fire("UNIT_TARGET","pet"); w.fire("UNIT_DIED", V) end, 1, "Songflower")
T("kill: pet on it, stranger's blow", F, false, function(w) w.petT=V; w.fire("UNIT_TARGET","pet"); w.fire("UNIT_DIED", V); w.fire("PARTY_KILL","Player-ally",V) end, 0)
T("kill: ally, group off", F, false, function(w) w.target{SF}; die(w); w.fire("PARTY_KILL","Player-ally",V) end, 0)
T("kill: ally, group on", F, false, function(w) w.slash("group"); w.target{SF}; die(w); w.fire("PARTY_KILL","Player-ally",V) end, 1)
T("kill: duplicate event", F, false, function(w) w.target{SF}; die(w); w.fire("PARTY_KILL",ME,V); w.run(1); w.fire("PARTY_KILL",ME,V) end, 1)
T("kill: two at once, only the buffed one shows", F, false, function(w) w.target{SF}; die(w); w.fire("PARTY_KILL",ME,V); w.fire("PARTY_KILL",ME,"Player-9"); w.run(1); assert(not w.text:find("Zed")) end, 1, "Bob Smith")
T("BG hidden: target died", F, false, function(w) w.hideName=true; w.target{SF}; die(w); w.fire("PARTY_KILL",SECRET,SECRET); w.run(4); w.fire("PARTY_KILL",SECRET,SECRET) end, 1, "died")
T("BG hidden: target alive", F, false, function(w) w.hideName=true; w.target{SF}; w.fire("PARTY_KILL",SECRET,SECRET) end, 0)
T("BG hidden: corpse targeted", F, false, function(w) w.hideName=true; w.dead=true; w.target{}; w.fire("PARTY_KILL",SECRET,SECRET) end, 0)
T("UNIT_DIED secret", F, false, function(w) w.fire("UNIT_DIED", SECRET) end, 0)
T("addon off", F, false, function(w) w.slash("off"); w.fire("PARTY_KILL",ME,V) end, 0)
local KILLV = function(w) die(w); w.fire("PARTY_KILL", ME, V) end
T("living target losing a buff does nothing", F, false, function(w) w.target{SF,RC}; w.aura{RC}; w.run(2); assert(#w.chat == 0) end, 0)
T("dispel cast does nothing", F, false, function(w) w.target{SF}; w.cast(527); w.aura{}; w.run(2) end, 0)
T("buff gone long before the kill is not counted", F, false, function(w) w.target{SF,RC}; w.aura{RC}; w.run(5); KILLV(w); w.run(1); assert(not w.text:find("Songflower")); assert(w.text:find("Rallying")) end, 1)
T("hidden auras, readable removal ids, then kill", F, false, function(w) w.target{SF}; w.mode="throw"; w.aura({}, {removedAuraInstanceIDs={1}}); KILLV(w) end, 1, "Songflower")
T("removed commands show the help", F, false, function(w) w.slash("dispel"); w.slash("loss"); assert(#w.chat > 10) end, 0)
T("loss: died to someone else", F, false, function(w) w.target{SF}; w.aura{}; die(w) end, 0)
T("loss: toggle off", F, false, function(w) w.slash("loss"); w.target{SF}; w.aura{} end, 0)
T("loss: refreshed", F, false, function(w) w.target{SF}; w.aura{{9,15366}} end, 0)
T("loss: retarget is a new baseline", F, false, function(w) w.target{SF}; w.target{}; w.aura{} end, 0)
T("loss: out of range", F, false, function(w) w.target{SF}; w.visible=false; w.aura({}, {removedAuraInstanceIDs={1}}) end, 0)
T("loss: friendly", F, false, function(w) w.enemy=false; w.target{SF}; w.aura{} end, 0)
T("loss: hidden, secret ids", F, false, function(w) w.target{SF}; w.mode="secret"; w.aura({FB}, {removedAuraInstanceIDs=SECRET}) end, 0)
T("remove", F, false, function(w) w.slash("remove 15366"); w.target{SF}; KILLV(w) end, 0)
T("add", F, false, function(w) w.slash("add 133"); w.target{FB}; KILLV(w) end, 1, "Fireball")
T("commands", F, false, function(w) w.slash("test"); w.slash("list"); w.slash("status"); w.slash(""); assert(#w.chat > 8) end, 1, "killed")
local function era(w, sub, src, dst, flags, id) w.cl = { 0, sub, false, src, "x", 0, 0, dst, "y", flags or 1088, 0, id, NAMES[id] }; w.fire("COMBAT_LOG_EVENT_UNFILTERED") end
T("era kill with buffs", E, true, function(w) w.fire("PLAYER_TARGET_CHANGED"); era(w,"SPELL_AURA_REMOVED",V,V,nil,15366); era(w,"PARTY_KILL",ME,V); era(w,"UNIT_DIED","",V) end, 1, "Bob-Smith|r (Officer)\nkilled\nlost")
T("era kill untargeted", E, true, function(w) era(w,"SPELL_AURA_REMOVED","Player-9","Player-9",nil,15366); era(w,"PARTY_KILL",ME,"Player-9") end, 1, "Songflower")
T("era kill no buffs", E, true, function(w) era(w,"PARTY_KILL",ME,V) end, 0)
T("era kill by stranger", E, true, function(w) era(w,"PARTY_KILL","Player-x",V) end, 0)
T("era loss alive", E, true, function(w) w.fire("PLAYER_TARGET_CHANGED"); era(w,"SPELL_AURA_REMOVED",ME,V,nil,15366) end, 0)
T("era loss non-target / friendly / other buff", E, true, function(w) era(w,"SPELL_AURA_REMOVED",ME,"Player-9",nil,15366); era(w,"SPELL_AURA_REMOVED",ME,V,1040,15366); era(w,"SPELL_AURA_REMOVED",ME,V,nil,133) end, 0)
T("era commands", E, true, function(w) w.slash("status"); w.slash("list"); w.slash("test") end, 1)
local function kill(w) w.dead = false; w.target{SF}; die(w); w.fire("PARTY_KILL", ME, V); w.run(1) end
local LINE = "[World Buff Shot] <Guild> Bob Smith (Officer) killed, lost: Songflower Serenade"
local function eq(a, b) assert(a == b, tostring(a) .. " ~= " .. tostring(b)) end
T("guild: off by default", F, false, function(w) kill(w); eq(#w.said, 0) end, 1)
T("guild: automatic", F, false, function(w) w.slash("guild"); kill(w); eq(#w.said, 1); eq(w.said[1], LINE); assert(not w.button) end, 1)
T("guild: blocked, button", F, false, function(w)
    w.slash("guild"); w.blocks = true; kill(w)
    eq(#w.said, 0); assert(w.button.shown); eq(w.button.attr.macrotext1, "/g " .. LINE); eq(w.button.label, "Tell guild")
    w.button.s.PostClick(); assert(not w.button.shown)
    w.run(5); kill(w); assert(w.button.shown)  -- remembered: no new automatic try
end, 2)
T("guild: button waits for end of combat", F, false, function(w)
    w.slash("guild"); w.blocks = true; w.combat = true; kill(w); assert(not w.button)
    w.combat = false; w.fire("PLAYER_REGEN_ENABLED"); assert(w.button.shown)
    w.fire("PLAYER_REGEN_DISABLED"); assert(not w.button.shown); w.combat = true; w.run(3)
    w.combat = false; w.fire("PLAYER_REGEN_ENABLED"); assert(w.button.shown)
end, 1)
T("guild: message expires", F, false, function(w) w.slash("guild"); w.blocks = true; kill(w); w.run(310); assert(not w.button.shown) end, 1)
T("guild: chat lockdown delays", F, false, function(w) w.slash("guild"); w.locked = true; kill(w); eq(#w.said, 0); w.locked = false; w.run(2); eq(#w.said, 1) end, 1)
T("guild: toggling retries automatic", F, false, function(w) w.slash("guild"); w.blocks = true; kill(w); w.slash("guild"); assert(not w.button.shown); w.slash("guild"); w.blocks = false; w.run(5); kill(w); eq(#w.said, 1) end, 2)
T("guild: other addon blocked", F, false, function(w) w.slash("guild"); kill(w); w.fire("ADDON_ACTION_BLOCKED", "Other", "x"); assert(not w.button) end, 1)
T("guild: long accented text is cut cleanly", F, false, function(w)
    w.slash("guild"); w.env.GetGuildInfo = function() return ("\195\169"):rep(200), "R;\n|x" end; kill(w)
    assert(#w.said[1] <= 240 and #w.said[1] >= 238); assert(not w.said[1]:find("\195$")); assert(not w.said[1]:find("[;\n|]"))
end, 1)
T("guild: group wording", F, false, function(w) w.slash("guild"); w.slash("group"); w.target{SF}; die(w); w.fire("PARTY_KILL","Player-ally",V); w.run(1); assert(w.said[1]:find("killed by the group", 1, true)) end, 1)
T("guild: test is not announced", F, false, function(w) w.slash("guild"); w.slash("test"); w.run(1); eq(#w.said, 0) end, 1)
T("guild: era", E, true, function(w) w.slash("guild"); era(w,"SPELL_AURA_REMOVED","Player-9","Player-9",nil,15366); era(w,"PARTY_KILL",ME,"Player-9"); w.run(1); eq(#w.said, 1) end, 1)
T("discord: no marker by default", F, false, function(w) w.slash("test"); assert(not w.frames[2].shown) end, 1)
T("discord: marker during the shot", F, false, function(w)
    local seen; w.env.Screenshot = function() seen = w.frames[2].shown; w.shots = w.shots + 1 end
    w.slash("discord"); w.slash("test"); w.run(1); assert(seen); w.run(1); assert(not w.frames[2].shown)
end, 1)
-- "current/lifetime" of rows: kills, buffed kills, buffs removed, BG deaths
local function stats(w)
    local t = {}
    for _, r in ipairs(w.named.WorldBuffShotStats.rows) do t[#t+1] = r.current.value .. "/" .. r.lifetime.value end
    return table.concat(t, " ")
end
T("stats: shown at zero", F, false, function(w) assert(w.named.WorldBuffShotStats.shown); eq(stats(w), "0/0 0/0 0/0") end, 0)
T("stats: kill with two buffs", F, false, function(w) w.target{SF,RC}; die(w); w.fire("PARTY_KILL",ME,V); w.run(1); eq(stats(w), "1/1 2/2 0/0") end, 1)
T("stats: kill without buffs, twice the event", F, false, function(w) w.target{FB}; die(w); w.fire("PARTY_KILL",ME,V); w.fire("PARTY_KILL",ME,V); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 0)
T("stats: counted with kills off", F, false, function(w) w.slash("kills off"); kill(w); eq(stats(w), "1/1 1/1 0/0") end, 0)
T("stats: loss turned kill is a kill only", F, false, function(w) w.target{SF}; w.aura{}; die(w); w.fire("PARTY_KILL",ME,V); w.run(2); eq(stats(w), "1/1 1/1 0/0") end, 1)
T("stats: group kill not mine", F, false, function(w) w.slash("group"); w.target{SF}; die(w); w.fire("PARTY_KILL","Player-ally",V); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 1)
T("stats: BG death apart", F, false, function(w) w.hideName=true; w.target{SF}; die(w); w.fire("PARTY_KILL",SECRET,SECRET); w.run(1); eq(stats(w), "0/0 0/0 1/1") end, 1)
T("stats: test message not counted", F, false, function(w) w.slash("test"); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 1)
T("stats: reset keeps lifetime", F, false, function(w)
    kill(w); w.slash("reset"); eq(stats(w), "0/1 0/1 0/0")
    w.run(5); kill(w); eq(stats(w), "1/2 1/2 0/0")
    w.named.WorldBuffShotStats.reset.s.OnClick(); eq(stats(w), "0/2 0/2 0/0")
    w.slash("reset oops"); eq(stats(w), "0/2 0/2 0/0")
    w.slash("reset lifetime"); eq(stats(w), "0/0 0/0 0/0")
end, 2)
T("stats: tooltip", F, false, function(w) w.target{SF,RC}; die(w); w.fire("PARTY_KILL",ME,V); w.run(5); kill(w); w.slash("reset"); local f = w.named.WorldBuffShotStats; f.s.OnEnter(f); eq(w.tip[1], "Songflower Serenade=0 / 2"); eq(w.tip[2], "Rallying Cry of the Dragonslayer=0 / 1") end, 2)
T("stats: hide, count hidden, show", F, false, function(w)
    local f = w.named.WorldBuffShotStats
    f.close.s.OnClick(); assert(not f.shown); kill(w); w.slash("stats"); assert(f.shown); eq(stats(w), "1/1 1/1 0/0"); w.slash("stats"); assert(not f.shown)
end, 1)
T("stats: lock", F, false, function(w) local f = w.named.WorldBuffShotStats; w.slash("lock"); f.s.OnDragStart(f); assert(not f.moving); w.slash("lock"); f.s.OnDragStart(f); assert(f.moving) end, 0)
T("stats: saved between sessions, settings without stats", F, false, function(w)
    local old = { enabled = true, kills = "all", group = false, loss = true, dispel = false, guild = false, guildClick = false, discord = true, extra = {}, removed = {} }
    local a = World(F, false, old); kill(a); eq(stats(a), "1/1 1/1 0/0")
    local f = a.named.WorldBuffShotStats; f.s.OnDragStop(f); a.slash("lock")
    local b = World(F, false, old); eq(stats(b), "1/1 1/1 0/0"); eq(b.named.WorldBuffShotStats.point[4], 12); b.slash("stats")
    local c = World(F, false, old); assert(not c.named.WorldBuffShotStats); kill(c); c.slash("stats"); eq(stats(c), "2/2 2/2 0/0")
    c.slash("stats center"); eq(c.named.WorldBuffShotStats.point[1], "RIGHT")
end, 0)
T("stats: era", E, true, function(w) era(w,"SPELL_AURA_REMOVED",V,V,nil,15366); era(w,"PARTY_KILL",ME,V); w.run(1); eq(stats(w), "1/1 1/1 0/0") end, 1)
T("no wb: BG death ignored", F, false, function(w) w.hideName=true; w.target{FB}; die(w); w.fire("PARTY_KILL",SECRET,SECRET); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 0)
T("no wb: group kill and pet kill ignored", F, false, function(w) w.slash("group"); w.target{FB}; die(w); w.fire("PARTY_KILL","Player-ally",V); w.run(5); w.fire("PARTY_KILL","Pet-1",V); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 0)
T("no wb: buffs seen earlier, gone at last look", F, false, function(w) w.target{SF}; w.run(60); w.target{FB}; w.mode="throw"; die(w); w.fire("PARTY_KILL",ME,V); w.run(1); eq(stats(w), "0/0 0/0 0/0") end, 0)
T("no wb: second kill after losing buffs", F, false, function(w) kill(w); w.run(20); w.dead=false; w.target{}; die(w); w.fire("PARTY_KILL",ME,V); w.run(1); eq(stats(w), "1/1 1/1 0/0") end, 1)
T("settings of test builds are migrated", F, false, function(w) for from, to in pairs({ all="on", buffed="on", off="off" }) do local sv = { kills = from }; World(F, false, sv); eq(sv.kills, to) end end, 0)
out[#out+1] = #out .. " tests, " .. fails .. " failure(s)"
return table.concat(out, "\n")
