-- WarLegend RaidTool - a battleground in the simulated client: node tools/smoke.js --bg (not shipped, fengari = Lua 5.3).
-- Alterac Valley, 40 against 40: a raid of 40 allies (the guild's and others), 40 enemies on the scoreboard and on
-- nameplates, the PvP addon loaded (its frames for both sides), a Skyborne character (its addon loaded too).
-- What it measures: the cost of each simulated frame (worst, average, percentiles: a frame of the game is one step
-- of 1/20 s here), at rest at the start, in a 40 vs 40 fight, dead, while the raid changes; which handler / OnUpdate
-- costs the most, the addon's own /wl perf (W.BusiestWork). It also checks the frames (one button per player, the
-- range and health refreshed in combat) and that nothing secure is changed in combat.
-- fengari ms only compare with each other here: they are not ms in game.
local M, opts = ...
local report = { sections = {}, checks = {}, title = "battleground: Alterac Valley, 40 against 40" }
M.report = report
local section
local function Phase(name) M.phase = name end
local function Section(title) section = { title = title, lines = {} }; report.sections[#report.sections + 1] = section; Phase(title) end
local function Line(fmt, ...) section.lines[#section.lines + 1] = string.format(fmt, ...) end
local function Check(name, ok, detail) report.checks[#report.checks + 1] = { name = name, ok = ok and true or false, detail = detail ~= nil and tostring(detail) or nil } end
local function Clock(fn) local t0 = os.clock(); fn(); return (os.clock() - t0) * 1000 end
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local seed = 7331
local function Rand() seed = (seed * 1103515245 + 12345) % 2147483648; return seed / 2147483648 end
local function Pick(n) return math.floor(Rand() * n) + 1 end

M.version = opts.version
M.player.race = opts.race
M.SetGuild(60)

Phase("login")
M.LoadAddOn("WarLegendRaidTool")
M.loggedIn = true
M.Fire("PLAYER_LOGIN")
M.Fire("PLAYER_ENTERING_WORLD", true, false)
M.Advance(1)
M.Fire("GUILD_ROSTER_UPDATE", false)
M.Fire("PLAYER_GUILD_UPDATE", "player")
M.Advance(35)
local W = WLRT
if not W then return report end
report.access = W.access
report.guild = #M.guild

-- /wl perf between two moments: the work done in between, busiest first
local function Work() local t = {}; for _, b in ipairs(W.BusiestWork(1000)) do t[b[1]] = { b[3], b[4] } end return t end
local function LineWork(before, n)
    local list = {}
    for _, b in ipairs(W.BusiestWork(1000)) do
        local o = before[b[1]] or { 0, 0 }
        if b[3] > o[1] then list[#list + 1] = { b[1], b[3] - o[1], b[4] - o[2] } end
    end
    table.sort(list, function(a, b) return a[3] > b[3] end)
    for i = 1, math.min(#list, n or 5) do Line("  /wl perf: %-48s %8.1f ms / %d", list[i][1], list[i][3], list[i][2]) end
    return list
end
-- every handler / OnUpdate of any frame (the libraries' too) between CostsStart and CostsLines
local function CostsStart() M.costs = {} end
local function CostsLines(n)
    local list = {}
    for k, ms in pairs(M.costs or {}) do list[#list + 1] = { k, ms } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    for i = 1, math.min(#list, n or 4) do Line("  handler:  %-48s %8.1f ms", list[i][1], list[i][2]) end
    M.costs = nil
    local byKey = {}
    for _, c in ipairs(list) do byKey[c[1]] = c[2] end
    return byKey
end
-- the cost of each frame between FramesStart and FramesLine: average, percentiles, worst, and the spikes (frames that
-- cost at least 3 times the median: work done by many frames / buttons in the same frame)
local function FramesStart() M.frameStats = { list = {} } end
local function FramesLine(label)
    local fs = M.frameStats
    M.frameStats = nil
    local l, total = {}, 0
    for i, ms in ipairs(fs.list) do l[i] = ms; total = total + ms end
    table.sort(l)
    local n = #l
    local function P(p) return n > 0 and l[math.max(1, math.ceil(n * p))] or 0 end
    local med, spikes = P(0.5), 0
    for _, ms in ipairs(l) do if ms >= 3 * med and ms > 0.05 then spikes = spikes + 1 end end
    local s = { n = n, avg = n > 0 and total / n or 0, med = med, p95 = P(0.95), p99 = P(0.99), max = fs.max or 0, spikes = spikes }
    Line("%s: %d frames, average %.3f ms, median %.3f, 95th %.3f, 99th %.3f, worst %.3f ms; %d spike(s) (>= 3x median)",
        label, n, s.avg, s.med, s.p95, s.p99, s.max, spikes)
    if fs.maxWhat then Line("  worst frame: %s", fs.maxWhat) end
    report.frames = report.frames or {}
    report.frames[#report.frames + 1] = { label = label, avg = s.avg, p99 = s.p99, max = s.max, spikes = spikes }
    return s
end
local function Blocked() return #M.blocked end
-- the key M.costs gives a frame's handler / OnUpdate ("EVENT File.lua:line" of its CreateFrame): found from the frame, so
-- it follows the code when lines move
local function CostKey(what, f) return f and (what .. " " .. tostring(f.__where or f:GetName() or "?")) or what .. " ?" end

---------------------------------------------------------------------------
-- the battleground: 40 allies (39 + me), 40 enemies, scoreboard
---------------------------------------------------------------------------
M.bgFaction = 1 -- Alliance (the player is Human)
local allies, enemies = { M.player }, {}
for i = 2, 40 do
    local g = M.guild[i]
    -- half of the raid from the guild (its names), half from other guilds
    allies[i] = { name = i <= 20 and g.name or ("Ally" .. i .. "-Forever"), class = CLASSES[(i % #CLASSES) + 1], hp = 4000, hpMax = 4000 }
end
for k = 1, 40 do
    enemies[k] = { name = "Enemy" .. k .. "-Forever", class = CLASSES[(k % #CLASSES) + 1], guid = string.format("Player-2-%08X", k),
        enemy = true, pvp = true, hp = 4000, hpMax = 4000, level = 60 }
end
local function Score(p, faction)
    return { name = p.name, faction = faction, classToken = p.class,
        className = p.class:sub(1, 1) .. p.class:sub(2):lower(), raceName = faction == 1 and "Human" or "Orc",
        guid = p.guid or "", killingBlows = 0, honorableKills = 0, deaths = 0, honorGained = 0,
        damageDone = p.damage or 0, healingDone = p.healing or 0, -- (p.damage / p.healing: set by a check)
        rating = 0, ratingChange = 0, prematchMMR = 0, mmrChange = 0, postmatchMMR = 0, talentSpec = "", honorLevel = 0,
        roleAssigned = p.roleFlag or 0, gender = 2, stats = {} }
end
local function BuildScores()
    M.scores = {}
    for i = 1, #M.group do M.scores[#M.scores + 1] = Score(M.group[i], 1) end
    for _, e in ipairs(enemies) do M.scores[#M.scores + 1] = Score(e, 0) end
end

local PvP
local function Buttons(side)
    local s = { total = 0, shown = 0, grey = 0 }
    local t = PvP and PvP[side]
    if not t then return s end
    for _, b in pairs(t.Players or {}) do
        s.total = s.total + 1
        if b:IsVisible() then s.shown = s.shown + 1 end
        if b:GetAlpha() < 1 then s.grey = s.grey + 1 end
    end
    return s
end
-- the test mode outside a battleground: my own button among the fake allies (it comes from the roster, which the PvP
-- addon does not read outside battlegrounds)
local function TestMode(when)
    if not (PvP and PvP.EnableTestMode) then return end
    PvP:EnableTestMode()
    M.Advance(1)
    local aTest = Buttons("Allies")
    local mine = PvP.UserButton and PvP.UserButton:IsVisible() and PvP.UserButton.PlayerDetails and PvP.UserButton.PlayerDetails.PlayerName
    Line("test mode %s: allies %d shown, my own button: %s", when, aTest.shown, tostring(mine))
    Check("test mode " .. when .. ": my own button is shown", mine == M.player.name, tostring(mine))
    PvP:DisableTestMode()
    M.Advance(1)
    Check("test mode " .. when .. ", off again: the frames are hidden", Buttons("Allies").shown == 0 and Buttons("Enemies").shown == 0, Buttons("Allies").shown)
end

-- the auras of the fight as a mage's frames read them (readable, the worst case: the game can keep them secret in a
-- battleground): 12 buffs and 2 curses on each ally, Arcane Intellect at the 5th place on every other one
C_Spell.GetSpellName = function(id) return "Spell " .. id end
C_Spell.GetSpellTexture = function(id) return 100000 + id end
M.auras = { helpful = 12, harmful = 2, buffAt = 5, buffName = "Spell 1459" }

-- the PvP addon is loaded when the queue pops (outside, out of combat), then the loading screen
Section("[1 enter] the queue pops, Alterac Valley: the raid of 40 forms in the battleground")
local b0 = Work()
local tLoad = Clock(function() if W.LoadPvP then W.LoadPvP() end end)
report.pvpLoaded = C_AddOns.IsAddOnLoaded("WarLegendRaidTool_PvP")
report.skyLoaded = C_AddOns.IsAddOnLoaded("WarLegendRaidTool_Skyborne")
Line("PvP addon loaded in %.0f ms (Skyborne addon loaded: %s)", tLoad, tostring(report.skyLoaded))
PvP = rawget(_G, "WarLegendPvP")
TestMode("before any battleground, solo")
M.instance, M.instanceName, M.instanceID, M.bgStart = "pvp", "Alterac Valley", 30, M.now
M.group = { M.player }
BuildScores()
M.Fire("PLAYER_ENTERING_WORLD", false, false)
M.Fire("ZONE_CHANGED_NEW_AREA")
M.Advance(1)
-- the others come in over 8 s, three roster events each (as the game sends them)
CostsStart()
FramesStart()
local tJoin = Clock(function()
    for i = 2, 40 do
        M.group[i] = allies[i]
        BuildScores()
        for _ = 1, 3 do M.Fire("GROUP_ROSTER_UPDATE") end
        M.Advance(0.2)
    end
    M.Advance(6)
end)
local fJoin = FramesLine("39 joins in 8 s, then 6 s")
Line("  %.0f ms in all", tJoin)
local cJoin = CostsLines(5)
LineWork(b0, 5)
report.raidLoaded = W.raidLoaded

local a1, e1 = Buttons("Allies"), Buttons("Enemies")
Line("PvP frames: allies %d buttons (%d shown), enemies %d buttons (%d shown)", a1.total, a1.shown, e1.total, e1.shown)
Check("PvP addon loaded and on in the battleground", PvP and PvP.enabled, PvP and tostring(PvP.enabled))
Check("one ally button per raid member (40)", a1.total == 40 and a1.shown == 40, a1.total .. " / " .. a1.shown)
Check("one enemy button per enemy on the scoreboard (40)", e1.total == 40 and e1.shown == 40, e1.total .. " / " .. e1.shown)
local _ = fJoin, cJoin

-- the role icon: tanks and healers only, read from the scoreboard (roleAssigned: 2 tank, 4 healer, 8 damage, 0 none) for
-- both sides and from the group role for the raid; a secret role shows nothing and raises no error
local function RoleIcon(side, name)
    local b = PvP[side].Players[name]
    local icon = b and b.Role and b.Role.Icon
    return (b and b.PlayerDetails and b.PlayerDetails.PlayerRole or "none") .. (icon and icon:IsVisible() and " icon" or "")
end
enemies[1].roleFlag, enemies[2].roleFlag, enemies[3].roleFlag, enemies[4].roleFlag = 4, 2, 8, M.Secret(4)
allies[2].role, allies[3].role, allies[3].roleFlag, allies[4].role = "HEALER", "NONE", 2, "NONE" -- (3: scoreboard only)
BuildScores()
M.Fire("UPDATE_BATTLEFIELD_SCORE")
M.Fire("GROUP_ROSTER_UPDATE")
M.Advance(2)
local roles = table.concat({ RoleIcon("Enemies", enemies[1].name), RoleIcon("Enemies", enemies[2].name),
    RoleIcon("Enemies", enemies[3].name), RoleIcon("Enemies", enemies[4].name), RoleIcon("Enemies", enemies[5].name),
    RoleIcon("Allies", allies[2].name), RoleIcon("Allies", allies[3].name), RoleIcon("Allies", allies[4].name) }, ", ")
Line("role icons: %s", roles)
Check("role icons: healer and tank from the scoreboard and the group, nothing for damage / none / secret",
    roles == "HEALER icon, TANK icon, DAMAGER, none, none, HEALER icon, TANK icon, DAMAGER", roles) -- (ally 4: no role any more, the one known before stays)
-- a later scoreboard without the role (filtered, secret): the known one stays
enemies[1].roleFlag = nil
BuildScores()
M.Fire("UPDATE_BATTLEFIELD_SCORE")
M.Advance(2)
Check("role icons: a role once known stays when the scoreboard gives none", RoleIcon("Enemies", enemies[1].name) == "HEALER icon",
    RoleIcon("Enemies", enemies[1].name))
-- the game gives no role (Forever): the talents of the allies that can heal or tank are inspected out of combat, the
-- main tree gives the role (by its name, else by its place); a shadow priest and a class without such a tree get none
do
    local picked, asked = {}, {}
    for i = 5, 40 do
        local c = allies[i].class
        if c == "PRIEST" and not picked.holy then picked.holy = i
        elseif c == "PRIEST" and not picked.shadow then picked.shadow = i
        elseif c == "WARRIOR" and not picked.prot then picked.prot = i
        elseif c == "MAGE" and not picked.mage then picked.mage = i
        elseif c == "SHAMAN" and not picked.silent then picked.silent = i end -- (never answers)
    end
    for i = 5, 40 do allies[i].role = "NONE" end -- as Forever answers in a battleground
    local talents = {}
    if picked.holy then talents[UnitGUID("raid" .. picked.holy)] = { spent = { 5, 31, 15 }, names = { "Discipline", "Holy", "Shadow" }, total = 51 } end
    if picked.shadow then talents[UnitGUID("raid" .. picked.shadow)] = { spent = { 5, 0, 46 }, names = { "Discipline", "Holy", "Shadow" }, total = 51 } end
    if picked.prot then talents[UnitGUID("raid" .. picked.prot)] = { spent = { 5, 5, 41 }, names = { "#1", "#2", "#3" }, total = 51 } end
    local kept = { CanInspect, NotifyInspect, W.InspectTalents, M.combat }
    local current
    CanInspect = function() return true end
    NotifyInspect = function(unit)
        local guid = UnitGUID(unit)
        asked[#asked + 1] = guid
        if picked.silent and guid == UnitGUID("raid" .. picked.silent) then return end
        C_Timer.After(0.1, function() current = guid; M.Fire("INSPECT_READY", guid) end)
    end
    W.InspectTalents = function() return talents[current] end
    M.combat = false
    M.Fire("PLAYER_ENTERING_WORLD") -- (the roles kept are dropped, the inspect walk starts again)
    M.Advance(1)
    BuildScores()
    M.Fire("UPDATE_BATTLEFIELD_SCORE")
    M.Advance(240)
    local function Of(i) return i and RoleIcon("Allies", allies[i].name) or "no such ally" end
    local got = table.concat({ Of(picked.holy), Of(picked.shadow), Of(picked.prot), Of(picked.mage) }, ", ")
    local mageAsked, silentAsked = false, 0
    for _, guid in ipairs(asked) do
        if picked.mage and guid == UnitGUID("raid" .. picked.mage) then mageAsked = true end
        if picked.silent and guid == UnitGUID("raid" .. picked.silent) then silentAsked = silentAsked + 1 end
    end
    Line("inspected roles: %s (%d requests, %d to the ally that never answers)", got, #asked, silentAsked)
    Check("role icons: healer / tank from the inspected talents when the game gives no role",
        got == "HEALER icon, none, TANK icon, none" and not mageAsked and #asked > 0, got .. " / " .. #asked)
    Check("role inspect: an ally that never answers is asked 3 times at most", silentAsked >= 1 and silentAsked <= 3, silentAsked)
    CanInspect, NotifyInspect, W.InspectTalents, M.combat = kept[1], kept[2], kept[3], kept[4]
end
-- no role on the scoreboard: a healer is read from its totals (a healing class, 10000 healing and 1.5 times the damage),
-- kept when the damage catches up; not a class that cannot heal, not secret totals
do
    local priest, shaman, mage, druid = enemies[13], enemies[14], enemies[15], enemies[17]
    priest.healing, priest.damage = 20000, 3000
    shaman.healing, shaman.damage = 20000, 20000
    mage.healing, mage.damage = 50000, 0
    druid.healing, druid.damage = M.Secret(50000), M.Secret(0)
    BuildScores()
    M.Fire("UPDATE_BATTLEFIELD_SCORE")
    M.Advance(2)
    local got = table.concat({ priest.class, RoleIcon("Enemies", priest.name), shaman.class, RoleIcon("Enemies", shaman.name),
        mage.class, RoleIcon("Enemies", mage.name), druid.class, RoleIcon("Enemies", druid.name) }, ", ")
    Line("roles from the scoreboard totals: %s", got)
    Check("role icons: an enemy healer read from the healing and damage of the scoreboard",
        got == "PRIEST, HEALER icon, SHAMAN, none, MAGE, none, DRUID, none", got)
    priest.damage = 90000
    BuildScores()
    M.Fire("UPDATE_BATTLEFIELD_SCORE")
    M.Advance(2)
    Check("role icons: a healer read from the totals stays one", RoleIcon("Enemies", priest.name) == "HEALER icon",
        RoleIcon("Enemies", priest.name))
    priest.healing, priest.damage, shaman.healing, shaman.damage, mage.healing, druid.healing, druid.damage = nil, nil, nil, nil, nil, nil, nil
end

---------------------------------------------------------------------------
-- the world of the fight: nameplates, targets, health / power / auras changing, the frames reading them
---------------------------------------------------------------------------
local plates, fighting, dead = {}, false, false
local rate = { health = 0, power = 0, aura = 0 }
local function Plate(i, k) plates[i] = k; M.units["nameplate" .. i] = enemies[k]; M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate" .. i) end
local function Unplate(i)
    if not plates[i] then return end
    M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate" .. i)
    M.units["nameplate" .. i] = nil
    plates[i] = nil
end
local step = 0
-- per frame of 1/20 s in a 40 vs 40 fight: about 280 UNIT_HEALTH, 160 UNIT_POWER_FREQUENT, 160 UNIT_AURA a second (raid and
-- nameplates), 20 UNIT_TARGET, 5 nameplates coming / going, a mouseover twice and a target change every 2 s
M.onStep = function()
    if not fighting then return end
    step = step + 1
    local n = #M.group
    for _ = 1, 8 do
        local i = Pick(n)
        local p = M.group[i]
        p.hp = math.max(1, math.min(p.hpMax or 4000, (p.hp or 4000) + math.floor((Rand() - 0.6) * 600)))
        M.Fire("UNIT_HEALTH", i == 1 and "player" or ("raid" .. i))
        M.Fire("UNIT_POWER_FREQUENT", "raid" .. Pick(n), "MANA")
        M.Fire("UNIT_AURA", "raid" .. Pick(n), { isFullUpdate = false })
    end
    rate.health, rate.power, rate.aura = rate.health + 8, rate.power + 8, rate.aura + 8
    for _ = 1, 6 do
        local i = Pick(20)
        local k = plates[i]
        if k then
            local e = enemies[k]
            e.hp = math.max(1, math.min(e.hpMax, e.hp + math.floor((Rand() - 0.6) * 600)))
            M.Fire("UNIT_HEALTH", "nameplate" .. i)
            rate.health = rate.health + 1
        end
    end
    M.Fire("UNIT_AURA", "nameplate" .. Pick(20), { isFullUpdate = false })
    -- an ally changes target
    local who = Pick(n)
    if who > 1 then
        M.units["raid" .. who .. "target"] = enemies[Pick(40)]
        M.Fire("UNIT_TARGET", "raid" .. who)
    end
    if step % 4 == 0 then
        local i = Pick(20)
        Unplate(i)
        Plate(i, Pick(40))
    end
    if step % 10 == 0 then M.units.mouseover = enemies[Pick(40)]; M.Fire("UPDATE_MOUSEOVER_UNIT") end
    if step % 40 == 0 then M.units.target = enemies[Pick(40)]; M.Fire("PLAYER_TARGET_CHANGED") end
end
local function EnterCombat() M.Fire("PLAYER_REGEN_DISABLED"); M.combat = true end
local function LeaveCombat() M.combat = false; M.Fire("PLAYER_REGEN_ENABLED") end

-- one measured phase: frames, handlers, /wl perf
local function Run(label, seconds, nHandlers)
    local w0 = Work()
    CostsStart()
    FramesStart()
    M.Advance(seconds)
    local s = FramesLine(label)
    local c = CostsLines(nHandlers or 6)
    LineWork(w0, 4)
    return s, c
end

---------------------------------------------------------------------------
-- [2] at rest: the start of the battleground (in the cave, gates closed), out of combat
---------------------------------------------------------------------------
Section("[2 rest] start of the battleground, out of combat, nobody on a nameplate (20 s)")
local idle = {}
for _, f in ipairs(M.frames) do
    if f.__scripts.OnUpdate and f:IsVisible() then
        local k = tostring(f.__where or f:GetName() or f.__type)
        idle[k] = (idle[k] or 0) + 1
    end
end
local idleList = {}
for k, n in pairs(idle) do idleList[#idleList + 1] = k .. (n > 1 and (" x" .. n) or "") end
table.sort(idleList)
Line("OnUpdate scripts running: %d kinds: %s", #idleList, table.concat(idleList, ", "))
local sRest = Run("out of combat, 20 s", 20)
report.rest = sRest

---------------------------------------------------------------------------
-- [3] a 40 vs 40 fight
---------------------------------------------------------------------------
Section("[3 fight] 40 vs 40 in combat: 20 enemies on nameplates, health / power / auras / targets changing (30 s)")
local blocked0 = Blocked()
for i = 1, 20 do Plate(i, i) end
M.units.target = enemies[1]
M.Fire("PLAYER_TARGET_CHANGED")
EnterCombat()
fighting = true
rate = { health = 0, power = 0, aura = 0 }
local wf = Work()
local sFight, cFight = Run("in combat, 30 s", 30, 8)
Line("  events: %d UNIT_HEALTH, %d UNIT_POWER_FREQUENT, %d UNIT_AURA in 30 s", rate.health, rate.power, rate.aura)
report.fight = sFight
local _ = wf, cFight
-- the frames still follow the fight: an enemy out of range gets grey, health shown on the button
local inRangeBefore = Buttons("Enemies").grey
Check("in combat: no secure frame changed", Blocked() == blocked0, Blocked() - blocked0)

---------------------------------------------------------------------------
-- [4] combat in and out, players coming and going on the scoreboard and in the raid
---------------------------------------------------------------------------
Section("[4 churn] combat in and out every 2 s, 5 allies leave and 5 others come, 5 enemies replaced (20 s)")
local w4 = Work()
CostsStart()
FramesStart()
for r = 1, 10 do
    if r % 2 == 1 then LeaveCombat() else EnterCombat() end
    if r == 3 then -- 5 allies leave (each one: 2 roster events)
        for _ = 1, 5 do table.remove(M.group); BuildScores(); M.Fire("GROUP_ROSTER_UPDATE"); M.Fire("GROUP_ROSTER_UPDATE") end
    elseif r == 5 then -- 5 others come
        for j = 1, 5 do
            M.group[#M.group + 1] = { name = "Late" .. j .. "-Forever", class = CLASSES[j], hp = 4000, hpMax = 4000 }
            BuildScores()
            for _ = 1, 3 do M.Fire("GROUP_ROSTER_UPDATE") end
        end
    elseif r == 7 then -- 5 enemies leave, 5 come
        for j = 1, 5 do enemies[j] = { name = "Fresh" .. j .. "-Forever", class = CLASSES[j], guid = string.format("Player-3-%08X", j),
            enemy = true, pvp = true, hp = 4000, hpMax = 4000, level = 60 } end
        BuildScores()
    end
    M.Advance(2)
end
LeaveCombat()
fighting = false
M.Advance(1.5)
FramesLine("combat in / out, raid and scoreboard changing, 20 s")
CostsLines(6)
LineWork(w4, 4)
local a4, e4 = Buttons("Allies"), Buttons("Enemies")
Line("PvP frames after: allies %d buttons (%d shown), enemies %d (%d shown)", a4.total, a4.shown, e4.total, e4.shown)
Check("in / out of combat: no secure frame changed in combat", Blocked() == blocked0, Blocked() - blocked0)
Check("after the churn: one ally button per raid member (40)", a4.shown == #M.group, a4.shown .. " / " .. #M.group)
Check("after the churn: one enemy button per enemy (40)", e4.shown == 40, e4.shown)
local _ = inRangeBefore

---------------------------------------------------------------------------
-- [5] dead, at the graveyard (the raid fights on)
---------------------------------------------------------------------------
Section("[5 dead] dead at the graveyard 10 s while the raid fights on")
EnterCombat()
fighting = true
M.Fire("PLAYER_DEAD")
Run("dead, the others in combat, 10 s", 10, 4)
M.Fire("PLAYER_ALIVE")
M.Fire("PLAYER_UNGHOST")
fighting = false
LeaveCombat()
M.Advance(2)

---------------------------------------------------------------------------
-- [6] the raid's roster events in the battleground: their cost
---------------------------------------------------------------------------
Section("[6 roster] roster events in the battleground, raid of 40 (window closed, out of combat)")
local function Flood(n, fn)
    CostsStart()
    local t = Clock(function() for i = 1, n do fn(i) end end)
    return t, CostsLines(0)
end
local tRoster, cRoster = Flood(200, function(i) M.Fire("GROUP_ROSTER_UPDATE"); if i % 3 == 0 then M.Advance(0.05) end end)
M.Advance(1)
Line("GROUP_ROSTER_UPDATE x200 (bursts of 3 a frame): %.0f ms, of which the PvP addon %.0f ms", tRoster, cRoster[CostKey("GROUP_ROSTER_UPDATE", PvP)] or 0)
local tScore = Flood(50, function() M.Fire("UPDATE_BATTLEFIELD_SCORE") end)
Line("UPDATE_BATTLEFIELD_SCORE x50 (80 on the scoreboard): %.0f ms (%.2f ms each)", tScore, tScore / 50)
local tHealth = Flood(2000, function(i) M.Fire("UNIT_HEALTH", "raid" .. ((i % 40) + 1)) end)
Line("UNIT_HEALTH x2000 (raid1..40): %.0f ms", tHealth)

-- what the frames' shortcuts must not change (audit of 29/10): a reason each, so a shortcut that goes wrong is seen here
local notSet = 0
for _, side in ipairs({ "Allies", "Enemies" }) do
    for _, b in pairs(PvP[side].Players) do
        if b.settingsGeneration ~= PvP[side].settingsGeneration then notSet = notSet + 1 end
    end
end
Check("every button has its settings (set up 4 a frame at the first scoreboard)", notSet == 0, notSet)

-- buttons the client has not placed yet: each one tried once, the others still get theirs, and the rounds end
local tried, kept = 0, {}
for _, b in pairs(PvP.Enemies.Players) do
    local apply = b.ApplyButtonSettings
    kept[b] = apply
    b.ApplyButtonSettings = function(...) tried = tried + 1; return apply(...) end
    b.GetRect = function() return nil end
end
PvP.Enemies:SortPlayers(true)
M.Advance(1)
local triedOnce = tried
M.Advance(1)
Check("buttons without a place yet: each one tried once, then it stops", triedOnce == 40 and tried == 40, triedOnce .. " then " .. tried)
for b, apply in pairs(kept) do b.ApplyButtonSettings, b.GetRect = apply, nil end
PvP.Enemies:SortPlayers(true)
M.Advance(1)
notSet = 0
for _, b in pairs(PvP.Enemies.Players) do
    if b.settingsGeneration ~= PvP.Enemies.settingsGeneration then notSet = notSet + 1 end
end
Check("placed again: every button has its settings", notSet == 0, notSet)

local rebuilt, afterRoster = 0, PvP.Allies.AfterPlayerSourceUpdate
PvP.Allies.AfterPlayerSourceUpdate = function(...) rebuilt = rebuilt + 1; return afterRoster(...) end
M.Advance(1)
rebuilt = 0
M.Fire("GROUP_ROSTER_UPDATE")
M.Advance(1)
Check("the same raid again: the roster read rebuilds nothing", rebuilt == 0, rebuilt)

local boards, seenBoard = 0, PvP.UPDATE_BATTLEFIELD_SCORE
PvP.UPDATE_BATTLEFIELD_SCORE = function(...) boards = boards + 1; return seenBoard(...) end
M.Advance(12) -- 3 unchanged boards
boards = 0
M.Advance(24)
Check("the same scoreboard: asked for every 6 s", boards >= 2 and boards <= 5, boards)

local boardsKept = M.scores
M.scores = {} -- no answer yet: the board is asked for every 2 s
M.Advance(12)
boards = 0
M.Advance(10)
Check("an empty scoreboard: still asked for every 2 s", boards >= 4, boards)
M.scores = boardsKept
M.Advance(3)

rebuilt = 0
local gone = table.remove(M.group)
BuildScores()
M.Fire("GROUP_ROSTER_UPDATE")
M.Advance(1)
Check("a raid member leaves: the side is rebuilt", rebuilt >= 1, rebuilt)
boards = 0
M.Advance(6)
Check("a raid member leaves: the scoreboard is asked for every 2 s again", boards >= 2, boards)
M.group[#M.group + 1] = gone
BuildScores()
M.Fire("GROUP_ROSTER_UPDATE")
M.Advance(1)
PvP.Allies.AfterPlayerSourceUpdate, PvP.UPDATE_BATTLEFIELD_SCORE = afterRoster, seenBoard
Check("the raid member is back: one button per member", Buttons("Allies").shown == #M.group, Buttons("Allies").shown)

local nameReads, readName = 0, PvP.GetReadableUnitName
PvP.GetReadableUnitName = function(...) nameReads = nameReads + 1; return readName(...) end
M.units.nameplate21 = { name = "Guard-Forever", class = "WARRIOR", npc = true, enemy = true, hp = 100, hpMax = 100, level = 60 }
M.Fire("NAME_PLATE_UNIT_ADDED", "nameplate21")
M.Fire("UNIT_HEALTH", "nameplate21")
M.Fire("NAME_PLATE_UNIT_REMOVED", "nameplate21")
M.units.nameplate21 = nil
PvP.GetReadableUnitName = readName
Check("an NPC on a plate: its name is not read, no button", nameReads == 0 and PvP.Enemies.NameplateButtons.nameplate21 == nil, nameReads)

-- a read fills one list for all the buttons: each button keeps its own copy of what it shows
local greyOn, plainOn, shared, listsSeen, even = 0, 0, false, {}, nil
for _, b in pairs(PvP.Allies.Players) do
    local kept = b.Dispel and b.Dispel.lastBuffs
    if kept and kept[1] then
        if kept[1].grey then greyOn = greyOn + 1 else plainOn = plainOn + 1 end
        if listsSeen[kept] then shared = true end
        listsSeen[kept] = true
    end
    if b.unitID == "raid6" then even = b end
end
Check("Dispel: my buff shown on some allies and missing on others, each with its own list", greyOn > 0 and plainOn > 0 and not shared,
    greyOn .. " missing, " .. plainOn .. " there, shared: " .. tostring(shared))
M.auraReads = 0
if even then even.Dispel:Update() end
Check("Dispel: the scan of the buffs stops at my buff (2 curses + the end of them, then 5 buffs)", M.auraReads == 8, M.auraReads)

-- W.UnitByName keeps what it found until the raid changes: a kept unit that changed hands is never returned
local kept3 = W.UnitFullName("raid3")
Check("W.UnitByName finds a raid member", W.UnitByName(kept3) == "raid3", W.UnitByName(kept3))
M.group[3], M.group[4] = M.group[4], M.group[3] -- 2 members swap places: the event is not here yet
Check("W.UnitByName: a kept unit that changed hands, before the event", W.UnitByName(kept3) == "raid4", W.UnitByName(kept3))
M.Fire("GROUP_ROSTER_UPDATE")
Check("W.UnitByName: after the event", W.UnitByName(kept3) == "raid4", W.UnitByName(kept3))
M.group[3], M.group[4] = M.group[4], M.group[3]
M.Fire("GROUP_ROSTER_UPDATE")
Check("W.UnitByName: a name not in the raid is no member", W.UnitByName("Nobody Here") == nil, W.UnitByName("Nobody Here"))
M.Advance(1)

---------------------------------------------------------------------------
-- [7] back in the open world, the raid of 40 still together, the PvP addon in memory
---------------------------------------------------------------------------
Section("[7 after] back in the open world, raid of 40, the PvP addon still loaded")
for i = 1, 20 do Unplate(i) end
M.units.target, M.units.mouseover = nil, nil
M.instance, M.instanceName, M.instanceID, M.scores = nil, nil, nil, nil
M.Fire("PLAYER_ENTERING_WORLD", false, false)
M.Fire("ZONE_CHANGED_NEW_AREA")
M.Advance(3)
local aOut = Buttons("Allies")
Line("PvP frames shown: allies %d", aOut.shown)
Check("PvP frames hidden outside the battleground", aOut.shown == 0, aOut.shown)
local tOut, cOut = Flood(200, function() M.Fire("GROUP_ROSTER_UPDATE") end)
Line("GROUP_ROSTER_UPDATE x200: %.0f ms, of which the PvP addon %.0f ms (%.2f ms per event)", tOut, cOut[CostKey("GROUP_ROSTER_UPDATE", PvP)] or 0,
    (cOut[CostKey("GROUP_ROSTER_UPDATE", PvP)] or 0) / 200)
report.rosterOut = (cOut[CostKey("GROUP_ROSTER_UPDATE", PvP)] or 0) / 200
TestMode("after a battleground, raid of 40")
-- audit 10/11 (M12): a button removed while the test mode runs never gets OnTestmodeDisabled. Taken again for a player
-- of the next battleground, its modules must not be in test mode any more (they showed nothing real until /reload)
local recycled, flagged = nil, {}
local TEST_FLAGS = { CrowdControl = "testmode", Dispel = "testmode", CombatIndicator = "testmodeEnabled" }
if PvP and PvP.EnableTestMode then
    PvP:EnableTestMode()
    M.Advance(2)
    for _, b in pairs(PvP.Allies.Players) do if b ~= PvP.UserButton then recycled = b; break end end
    if recycled then
        for mod, flag in pairs(TEST_FLAGS) do if recycled[mod] and recycled[mod][flag] then flagged[#flagged + 1] = mod end end
        PvP.Allies:RemovePlayer(recycled)
    end
    PvP:DisableTestMode()
    M.Advance(1)
end
-- the next battleground: entering it shows the raid again (the PvP addon scans the roster at the loading screen)
M.instance, M.instanceName, M.instanceID, M.bgStart = "pvp", "Alterac Valley", 30, M.now
BuildScores()
M.Fire("PLAYER_ENTERING_WORLD", false, false)
M.Advance(7)
local aBack, eBack = Buttons("Allies"), Buttons("Enemies")
Line("next battleground: allies %d shown, enemies %d shown", aBack.shown, eBack.shown)
Check("next battleground: the raid is shown again (no roster event needed)", aBack.shown == #M.group, aBack.shown .. " / " .. #M.group)
Check("next battleground: the enemies are shown again", eBack.shown == 40, eBack.shown)
do
    local still = {}
    for _, mod in ipairs(flagged) do if recycled[mod][TEST_FLAGS[mod]] then still[#still + 1] = mod end end
    table.sort(flagged); table.sort(still)
    Check("a button removed during the test mode, taken again in the next battleground: no module left in test mode",
        recycled ~= nil and #flagged > 0 and recycled:IsVisible() and #still == 0,
        recycled == nil and "no test button to remove: the check saw nothing"
        or string.format("in test mode when removed: %s; button used again: %s; still in test mode: %s",
            #flagged > 0 and table.concat(flagged, " ") or "none (the check saw nothing)", tostring(recycled:IsVisible()),
            #still > 0 and table.concat(still, " ") or "none"))
end
-- here every button of both sides was made at the same moment (the loading screen): the worst case for work done
-- every 0.2 s per button
Section("[7b next] a fight in the next battleground, the raid formed before it (every button made at the same moment), 15 s")
for i = 1, 20 do Plate(i, i) end
EnterCombat()
fighting = true
local sNext = Run("in combat, 15 s", 15, 6)
report.fightNext = sNext
fighting = false
LeaveCombat()
for i = 1, 20 do Unplate(i) end
M.Advance(2)
Check("fight in the next battleground: no secure frame changed in combat", Blocked() == blocked0, Blocked() - blocked0)

-- audit 10/11 (M9): the frames switched off during a fight are hidden when it ends. Disable() unregistered
-- PLAYER_REGEN_ENABLED with the other events, then queued the hiding that only this event runs: they stayed on screen
if PvP and PvP.CheckEnableState and PvP.db then
    EnterCombat()
    PvP.db.profile.ShowBGEInBattleground = false
    PvP:CheckEnableState()
    local inFight = Buttons("Allies").shown
    LeaveCombat()
    M.Advance(1)
    local after = Buttons("Allies").shown + Buttons("Enemies").shown
    Check("frames switched off in combat: still there during the fight, hidden when it ends", inFight > 0 and after == 0,
        string.format("allies shown in the fight: %d, buttons shown after it: %d", inFight, after))
    PvP.db.profile.ShowBGEInBattleground = true
    PvP:CheckEnableState()
    M.Advance(1)
end

-- audit 10/11 (M22): the premade is recorded once. A /reload or a reconnection on the score screen starts BGStats anew
-- with the winner already known (here: the zone left and entered again, which also forgets the game in progress)
do
    local stats = W.db.bgStats
    local min0, games0 = stats.minGuild, #stats.games
    stats.minGuild = 0
    M.bgWinner = 0
    M.Fire("UPDATE_BATTLEFIELD_SCORE")
    M.Advance(1)
    local once = #stats.games - games0
    M.instance = nil
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(1)
    M.instance = "pvp"
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(1)
    M.Fire("UPDATE_BATTLEFIELD_SCORE")
    M.Advance(1)
    local twice = #stats.games - games0
    M.bgWinner = nil
    stats.minGuild = min0
    Check("BGStats: the game is recorded once, also when the score screen is seen again after a /reload", once == 1 and twice == 1,
        string.format("recorded at the end: %d, after the score screen was entered again: %d", once, twice))
end

-- the battleground timers' queue bars (CapTimers.lua): the estimated wait, a wait past its estimate (a full bar
-- without a time, as Capping shows it), the pop (time left to enter), entering (no queue bar left)
Section("[7c queue] the queue of the next battleground seen by the battleground timers")
do
    local status, est, waited, port = "queued", 120000, 10000, 80
    local q2, q3 = "none", "none" -- two more queues, taken later
    local oldStatus, oldEst, oldWaited, oldPort = GetBattlefieldStatus, GetBattlefieldEstimatedWaitTime, GetBattlefieldTimeWaited, GetBattlefieldPortExpiration
    GetBattlefieldStatus = function(i)
        if i == 1 then return status, "Alterac Valley" elseif i == 2 then return q2, "Warsong Gulch" elseif i == 3 then return q3, "Arathi Basin" end
        return "none"
    end
    GetBattlefieldEstimatedWaitTime = function() return est end
    GetBattlefieldTimeWaited = function() return waited end
    GetBattlefieldPortExpiration = function() return port end
    local function Bars()
        local anchor, out, seen = rawget(_G, "WLRTCapTimersAnchor"), {}, {}
        if not anchor then return out end
        for _, f in ipairs({ anchor:GetChildren() }) do -- a bar re-parented to the anchor is listed once per SetParent
            if not seen[f] and f:IsShown() and f.text and f.time and f.bar then
                seen[f] = true
                local _, max = f.bar:GetMinMaxValues()
                out[#out + 1] = { label = f.text:GetText(), time = f.time:GetText() or "", max = max or 0 }
            end
        end
        return out
    end
    local function Describe(b)
        local t = {}
        for _, x in ipairs(b) do t[#t + 1] = string.format("%s max %.0f time '%s'", tostring(x.label), x.max, x.time) end
        return #b .. " bar(s): " .. table.concat(t, "; ")
    end
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    local b = Bars()
    Check("queue bar: the estimated wait left (110 s), one bar", #b == 1 and math.abs(b[1].max - 110) < 1, Describe(b))
    est, waited = 60000, 90000 -- longer in the queue than the estimate
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    b = Bars()
    Check("queue bar: past the estimate, one full bar without a time", #b == 1 and b[1].time == "" and b[1].max >= 3600, Describe(b))
    status = "confirm"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    b = Bars()
    Check("queue bar: the pop, one bar of the time left to enter (80 s)", #b == 1 and math.abs(b[1].max - 80) < 1, Describe(b))
    -- three queues: every queue is read at each status event, also one without its index (the third bar was missing)
    q2, q3 = "queued", "queued"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", nil)
    M.Advance(0.5)
    b = Bars()
    Check("queue bars: three queues, three bars after one status event without an index", #b == 3, Describe(b))
    q3 = "none"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    b = Bars()
    Check("queue bars: a queue left loses its bar, the other two stay", #b == 2, Describe(b))
    -- a queue whose estimate passes with no new status event keeps a full bar without a time (it used to go)
    status, est, waited = "queued", 30000, 10000
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(25)
    b = Bars()
    local av
    for _, x in ipairs(b) do if x.label == "Alterac Valley" then av = x end end
    Check("queue bars: a queue past its estimate with no event keeps a full bar without a time", #b == 2 and av and av.time == "", Describe(b))
    status = "confirm"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    status = "active"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.Advance(0.5)
    b = Bars()
    Check("queue bar: entering the battleground leaves no queue bar", #b == 0, Describe(b))
    GetBattlefieldStatus, GetBattlefieldEstimatedWaitTime, GetBattlefieldTimeWaited, GetBattlefieldPortExpiration = oldStatus, oldEst, oldWaited, oldPort
end

-- the battleground timers' capture bars (CapTimers.lua) from the map points, as Capping reads them: the map still
-- the one left behind at the loading screen, a base already contested when the player comes in (a full bar at the
-- first look), an assault, a capture; then the chat lines as the second source ("claims" is an assault, "under
-- attack ... will destroy it" too, "taken" / "destroyed" end the bar)
Section("[7e caps] the capture bars of the battleground timers (map points, then the battleground lines)")
do
    local AV = 1459
    local pois = {
        [1] = { name = "Iceblood Tower", textureIndex = 11 }, -- contested by the Horde before the player came in
        [2] = { name = "Stormpike Aid Station", textureIndex = 4 }, -- Alliance graveyard, quiet
        [3] = { name = "Snowfall Graveyard", textureIndex = 15 }, -- neutral
    }
    if not M.world then M.SetupWorld() end -- the maps the player can be on (as the open-world bench has them)
    local oldPoi, oldMap = rawget(_G, "C_AreaPoiInfo"), M.world.player.map
    C_AreaPoiInfo = {
        GetAreaPOIForMap = function(map) if map == AV or map == AV + 1 then return { 1, 2, 3 } end return {} end,
        GetAreaPOIInfo = function(map, id) if map == AV or map == AV + 1 then return pois[id] end return nil end,
    }
    local function Bars()
        local anchor, out, seen = rawget(_G, "WLRTCapTimersAnchor"), {}, {}
        if not anchor then return out end
        for _, f in ipairs({ anchor:GetChildren() }) do
            if not seen[f] and f:IsShown() and f.text and f.time and f.bar then
                seen[f] = true
                local _, max = f.bar:GetMinMaxValues()
                out[#out + 1] = { label = f.text:GetText(), max = max or 0, value = f.bar:GetValue() or 0, time = f.time:GetText() }
            end
        end
        table.sort(out, function(a, b) return tostring(a.label) < tostring(b.label) end)
        return out
    end
    local function Describe(b)
        local t = {}
        for _, x in ipairs(b) do t[#t + 1] = string.format("%s max %.0f %s", tostring(x.label), x.max, tostring(x.time)) end
        return #b .. " bar(s): " .. table.concat(t, "; ")
    end
    local function Has(b, label) for _, x in ipairs(b) do if x.label == label then return x end end end
    M.world.player.map = 1411 -- the loading screen: the game still gives the map left behind
    M.instance, M.instanceName, M.instanceID = "pvp", "Alterac Valley", 30
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    local b = Bars()
    Check("capture bars: nothing read from the map left behind", #b == 0, Describe(b))
    M.world.player.map = AV
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    local t = Has(b, "Iceblood Tower")
    Check("capture bars: the tower already contested gets a full bar (301 s) at the first look of the right map, its time marked as a maximum",
        #b == 1 and t and math.abs(t.max - 301) < 1 and tostring(t.time):sub(1, 1) == "<", Describe(b))
    pois[2].textureIndex = 13 -- the Horde assaults the Aid Station
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    local aid = Has(b, "Stormpike Aid Station")
    Check("capture bars: an assault seen on the map adds its bar, with a plain time",
        #b == 2 and aid and tostring(aid.time):sub(1, 1) ~= "<", Describe(b))
    pois[1].textureIndex = 10 -- the tower taken by the Horde
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: a base taken loses its bar", #b == 1 and not Has(b, "Iceblood Tower"), Describe(b))
    -- the lines as the second source (the map icon did not change)
    M.Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "Olym Xd claims the Snowfall graveyard!  If left unchallenged, the Alliance will control it!") -- the line as Forever sends it (15/11), the map point is "Snowfall Graveyard"
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: \"claims the Snowfall graveyard\" is an assault, a bar", #b == 2 and Has(b, "Snowfall Graveyard"), Describe(b))
    M.Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Snowfall Graveyard was taken by the Alliance!")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: \"was taken by\" ends it", #b == 1 and not Has(b, "Snowfall Graveyard"), Describe(b))
    M.Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Iceblood Tower is under attack!  If left unchecked, the Alliance will destroy it!")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: \"is under attack ... will destroy it\" is an assault, a bar", #b == 2 and Has(b, "Iceblood Tower"), Describe(b))
    M.Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "The Iceblood Tower was destroyed by the Alliance!")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: \"was destroyed by\" ends it", #b == 1 and not Has(b, "Iceblood Tower"), Describe(b))
    -- a line while the map just started the same bar: no second bar, the map's time kept
    pois[3].textureIndex = 3
    M.Fire("AREA_POIS_UPDATED")
    M.Fire("CHAT_MSG_BG_SYSTEM_ALLIANCE", "Olym Xd claims the Snowfall graveyard!  If left unchallenged, the Alliance will control it!")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: the line right after the map icon keeps one bar", #b == 2 and Has(b, "Snowfall Graveyard"), Describe(b))
    -- the map flips to a sub-map and back (same points): the bars keep their time
    M.Advance(30)
    M.world.player.map = AV + 1
    M.Fire("AREA_POIS_UPDATED")
    M.world.player.map = AV
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    local sf = Has(b, "Snowfall Graveyard")
    Check("capture bars: a map read as another map and back keeps the time left (about 269 s of 300)",
        #b == 2 and sf and sf.value < 275 and sf.value > 260, Describe(b) .. (sf and string.format(" value %.0f", sf.value) or ""))
    -- Alterac by the ID of the map point (an icon this table does not know), and an icon of another battleground
    -- (147: contested in the Darkspear Islands only) that starts nothing here
    local ids = { 1, 2, 3, 9002, 1370, 9001 }
    pois[9002] = { name = "Iceblood Graveyard", textureIndex = 99 } -- quiet
    pois[1370] = { name = "Frostwolf Graveyard", textureIndex = 99 } -- a listed ID at the first look of this base
    pois[1375] = { name = "Iceblood Graveyard", textureIndex = 99 } -- point 1375: assaulted by the Alliance
    pois[9001] = { name = "Somewhere", textureIndex = 147 }
    C_AreaPoiInfo.GetAreaPOIForMap = function(map) if map == AV or map == AV + 1 then return ids end return {} end
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: Alterac, a listed point ID at the first look of a base starts no bar; another battleground's icon neither",
        not Has(b, "Frostwolf Graveyard") and not Has(b, "Iceblood Graveyard") and not Has(b, "Somewhere"), Describe(b))
    ids[4] = 1375
    M.Fire("AREA_POIS_UPDATED")
    M.Advance(0.5)
    b = Bars()
    local ib = Has(b, "Iceblood Graveyard")
    Check("capture bars: Alterac, a base whose map point changes to a contested ID gets its bar (301 s, plain time)",
        ib and math.abs(ib.max - 301) < 1 and tostring(ib.time):sub(1, 1) ~= "<", Describe(b))
    M.instance = nil
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    b = Bars()
    Check("capture bars: leaving the battleground clears them", #b == 0, Describe(b))
    -- the Darkspear Islands (2997): its own contested icons, 60 s; the flag's respawn (23 s) when the score goes up by
    -- a flag's worth in one step, not for the bases' steps, one bar when the battleground line says it too
    local oldUI = rawget(_G, "C_UIWidgetManager")
    local score = { leftBarValue = 100, rightBarValue = 100, leftBarMax = 2000, rightBarMax = 2000 }
    local counters = { [1891] = { text = "0/3" }, [1892] = { text = "0/3" } }
    C_UIWidgetManager = {
        GetTopCenterWidgetSetID = function() return 1 end,
        GetAllWidgetsBySetID = function() return M.instanceID == 2997 and { { widgetID = 7467, orderIndex = 1 } } or {} end,
        GetDoubleStatusBarWidgetVisualizationInfo = function(id) return id == 7467 and score or nil end,
        GetIconAndTextWidgetVisualizationInfo = function(id) return counters[id] end,
    }
    pois[9001] = { name = "Shipwreck Cove", textureIndex = 147 }
    M.instance, M.instanceName, M.instanceID = "pvp", "Darkspear Islands", 2997
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    b = Bars()
    local cove = Has(b, "Shipwreck Cove")
    Check("capture bars: Darkspear Islands, Shipwreck Cove contested by its own icon (60 s)", cove and math.abs(cove.max - 60) < 1, Describe(b))
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 7467 })
    score.leftBarValue = 150 -- every base: 50 a step
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 7467 })
    M.Advance(0.5)
    b = Bars()
    Check("flag bar: a step of the bases is not a flag", not Has(b, "Flag respawns"), Describe(b))
    score.rightBarValue = 185 -- a flag brought back with two bases: 85
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 7467 })
    M.Fire("CHAT_MSG_BG_SYSTEM_HORDE", "Someone captured the flag!")
    M.Advance(0.5)
    b = Bars()
    local flag, flags = Has(b, "Flag respawns"), 0
    for _, x in ipairs(b) do if x.label == "Flag respawns" then flags = flags + 1 end end
    Check("flag bar: Darkspear, the score up by a flag's worth starts one 23 s bar", flag and flags == 1 and math.abs(flag.max - 23) < 1, Describe(b))
    -- Warsong: the flag counter going up by one, 11 s
    M.instance, M.instanceName, M.instanceID = "pvp", "Warsong Gulch", 489
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 1891 })
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 1892 })
    counters[1892].text = "1/3"
    M.Fire("UPDATE_UI_WIDGET", { widgetID = 1892 })
    M.Advance(0.5)
    b = Bars()
    flag = Has(b, "Flag respawns")
    Check("flag bar: Warsong, a flag counter going up starts an 11 s bar", flag and math.abs(flag.max - 11) < 1, Describe(b))
    M.instance = nil
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    M.instance, M.instanceID = "pvp", 30
    C_AreaPoiInfo, M.world.player.map, C_UIWidgetManager = oldPoi, oldMap, oldUI
end

-- BigWigs' "The Capping addon is missing!" warning: its option "Show zone messages" is off from the pop of a
-- battleground until 10 s after the arrival, then on again; a pop that goes away puts it back too
Section("[7g bigwigs] BigWigs' zone messages are off only around the entry into a battleground")
do
    local profile = { showZoneMessages = true }
    local oldLoader, oldStatus = rawget(_G, "BigWigsLoader"), GetBattlefieldStatus
    BigWigsLoader = { db = { profile = profile } }
    local status = "none"
    GetBattlefieldStatus = function(i) if i == 1 then return status, "Warsong Gulch" end return "none" end
    M.instance = nil
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(1)
    local world = profile.showZoneMessages
    status = "confirm"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    local popped = profile.showZoneMessages
    status = "none" -- the pop left to expire
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    local expired = profile.showZoneMessages
    status = "confirm"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    M.instance, M.instanceID = "pvp", 489
    status = "active"
    M.Fire("UPDATE_BATTLEFIELD_STATUS", 1)
    local entering = profile.showZoneMessages -- what BigWigs reads at its PLAYER_ENTERING_WORLD
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(5)
    local inside = profile.showZoneMessages
    M.Advance(8)
    local after = profile.showZoneMessages
    Line("zone messages: world %s, pop %s, pop gone %s, entering %s, 5 s inside %s, 13 s inside %s", tostring(world), tostring(popped),
        tostring(expired), tostring(entering), tostring(inside), tostring(after))
    Check("BigWigs' zone messages: on in the world, off at the pop, on again when the pop is gone",
        world == true and popped == false and expired == true)
    Check("BigWigs' zone messages: off while entering the battleground, on again 10 s after the arrival",
        entering == false and inside == false and after == true)
    profile.showZoneMessages = false -- the user's own choice in BigWigs: never switched on by us
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(12)
    Check("BigWigs' zone messages: left off when the user switched them off", profile.showZoneMessages == false)
    BigWigsLoader, GetBattlefieldStatus = oldLoader, oldStatus
    M.instance, M.instanceID = "pvp", 30
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
end

-- the graveyard timer without dying: allies back to life together are a wave (4 of them in a battleground of 40,
-- one alone is not), the next one 31.5 s later
Section("[7f graveyard] the graveyard timer follows the allies' resurrections")
do
    local oldDead = UnitIsDeadOrGhost
    local deadUnits = {}
    UnitIsDeadOrGhost = function(u) return deadUnits[u] or false end
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    M.Advance(0.5)
    local frame = rawget(_G, "WLRTGYTimerFrame")
    local function Left()
        if not (frame and frame:IsShown()) then return nil end
        for _, f in ipairs({ frame:GetChildren() }) do if f.GetValue then return f:GetValue() end end
    end
    for i = 5, 12 do deadUnits["raid" .. i] = true; M.Fire("UNIT_HEALTH", "raid" .. i) end
    for _, u in ipairs({ "raid5", "raid6", "raid7" }) do deadUnits[u] = nil; M.Fire("UNIT_HEALTH", u) end
    M.Advance(3)
    local alone = Left()
    for _, u in ipairs({ "raid8", "raid9", "raid10", "raid11" }) do deadUnits[u] = nil; M.Fire("UNIT_HEALTH", u) end
    M.Advance(1)
    local wave = Left()
    Line("graveyard bar: %s after three allies back, %s a second after four more", tostring(alone), tostring(wave))
    Check("graveyard timer: three allies back to life are not a wave in a battleground of 40, four together are (next wave in about 30.5 s)",
        frame and (alone == nil or alone == 0) and wave and wave > 29.5 and wave < 31.5, tostring(alone) .. " / " .. tostring(wave))
    UnitIsDeadOrGhost = oldDead
end

-- the battleground timers' appearance options (Capping's): size, pile direction, icon side, time text, fill; then
-- settings a profile could bring (wrong types, unknown names) fall back to the defaults without a Lua error
Section("[7d look] the appearance options of the battleground timers")
do
    local look = W.db.capTimers
    local KEYS = { "width", "height", "spacing", "growUp", "fill", "timeText", "iconRight", "font", "texture", "cHorde", "fontSize" }
    local saved = {}
    for _, k in ipairs(KEYS) do saved[k] = look[k] end
    local function Bars()
        local anchor, out, seen = rawget(_G, "WLRTCapTimersAnchor"), {}, {}
        if not anchor then return out end
        for _, f in ipairs({ anchor:GetChildren() }) do
            if not seen[f] and f:IsShown() and f.text and f.time and f.bar then
                seen[f] = true
                out[#out + 1] = f
            end
        end
        return out
    end
    local function Describe(bars)
        local t = {}
        for _, f in ipairs(bars) do
            local point, _, _, _, y = f:GetPoint(1)
            local ip = f.icon:GetPoint(1)
            t[#t + 1] = string.format("%s %dx%d %s y=%s icon %s time %s value %.1f", tostring(f.text:GetText()), f:GetWidth(), f:GetHeight(),
                tostring(point), tostring(y), tostring(ip), tostring(f.time:IsShown()), f.bar:GetValue() or -1)
        end
        return #bars .. " bar(s): " .. table.concat(t, "; ")
    end
    look.width, look.height, look.spacing, look.growUp, look.fill, look.timeText, look.iconRight = 300, 24, 4, true, true, false, true
    W.CapTimersRestyle()
    W.CapTimersTest()
    M.Advance(0.5)
    local bars = Bars()
    local sized, up, noTime, right, filling, n = true, true, true, true, true, 0
    for _, f in ipairs(bars) do
        n = n + 1
        if f:GetWidth() ~= 300 or f:GetHeight() ~= 24 then sized = false end
        local point, _, _, _, y = f:GetPoint(1)
        if point ~= "BOTTOM" or (y or 0) % 28 ~= 0 then up = false end
        if f.time:IsShown() then noTime = false end
        if f.icon:GetPoint(1) ~= "RIGHT" then right = false end
        local _, max = f.bar:GetMinMaxValues()
        if max and max >= 20 and (f.bar:GetValue() or 0) > 5 then filling = false end -- filling: near 0 after 0.5 s
    end
    Check("look: the bars take the width and height chosen", n >= 4 and sized, Describe(bars))
    Check("look: grow upwards piles the bars from the bottom, height plus spacing apart", n >= 4 and up, Describe(bars))
    Check("look: time text off, icon on the right", n >= 4 and noTime and right, Describe(bars))
    Check("look: bars fill up instead of draining", n >= 4 and filling, Describe(bars))
    W.StopTests(true)
    -- a profile from elsewhere: nothing readable in these, the defaults are used
    look.width, look.height, look.font, look.texture, look.cHorde, look.fontSize, look.growUp = "huge", 0, "nope", 42, "zz", -3, "yes"
    look.fill, look.timeText, look.iconRight, look.spacing = false, true, false, 0
    W.CapTimersRestyle()
    W.CapTimersTest()
    M.Advance(0.5)
    bars = Bars()
    local defaults, texture = true, true
    for _, f in ipairs(bars) do
        if f:GetWidth() ~= 200 or f:GetHeight() ~= 20 then defaults = false end
        local point = f:GetPoint(1)
        if point ~= "TOP" or not f.time:IsShown() then defaults = false end
        if f.bg:GetTexture() ~= "Interface\\RaidFrame\\Raid-Bar-Hp-Fill" then texture = false end
    end
    Check("look: settings of the wrong type or unknown names give the default look (200x20, top, time shown, Capping texture)",
        #bars >= 4 and defaults and texture, Describe(bars))
    W.StopTests(true)
    for _, k in ipairs(KEYS) do look[k] = saved[k] end
    W.CapTimersRestyle()
end

Section("[8] /wl perf over the whole run (W.BusiestWork, total ms / count)")
for _, b in ipairs(W.BusiestWork(10)) do Line("%-52s %8.1f ms / %d (max %.1f ms)", b[1], b[4], b[3], b[2]) end

Phase("logout")
M.onStep = nil
M.instance, M.scores = nil, nil
M.group = {}
M.Fire("GROUP_ROSTER_UPDATE")
M.Advance(2)
M.Fire("PLAYER_LOGOUT")
return report
