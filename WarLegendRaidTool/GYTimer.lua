-- WarLegend RaidTool - Graveyard timer
-- Battleground spirit healer wave timer (display only): the game gives the time left before the next
-- resurrection wave while you are dead; the bar keeps counting the waves after you are back. Without dying: the
-- first wave is counted from the start of the match, and a wave is seen when several allies come back to life at
-- the same moment (the ideas of Capping 12.1.34, its 31.5 s wave not measured on Forever: the gap between two waves
-- seen is kept and shown in the tab). It never releases, accepts or clicks anything for you. Cost: nothing outside a battleground (the bar
-- is created when you first enter one, its one-tenth-of-a-second update runs only while it is shown).
local W = WLRT
W.AddFR({
    ["Graveyard timer"] = "Chrono cimetière",
    ["Show the graveyard timer in battlegrounds"] = "Afficher le chrono de cimetière en champ de bataille",
    ["Lock the bar"] = "Verrouiller la barre",
    ["Unlocked: drag the bar to move it."] = "Déverrouillée : fais glisser la barre pour la déplacer.",
    ["Test (fake waves)"] = "Test (fausses vagues)",
    ["Reset position"] = "Réinitialiser la position",
    ["Waiting for a wave"] = "En attente d'une vague",
    ["Measured between two waves: %.1f s"] = "Mesuré entre deux vagues : %.1f s",
    ["GY rez"] = "Rez cimetière",
    ["Spirit healer waves come about every 31.5 seconds. The bar starts with the match (when you were there before the gates opened), then follows the waves it sees: several allies back to life together, or your own death."] =
        "Les vagues du guérisseur d'âmes arrivent environ toutes les 31,5 secondes. La barre démarre avec le match (si tu étais là avant l'ouverture des portes), puis suit les vagues qu'elle voit : plusieurs alliés qui reviennent à la vie ensemble, ou ta propre mort.",
    ["The separate GYTimer addon is loaded: disable it, this module replaces it."] =
        "L'addon GYTimer séparé est chargé : désactive-le, ce module le remplace.",
})
local L = W.L
local db
local WAVE, SOON, STEP = 31.5, 5, 0.2 -- 5 redraws a second (10 the whole battleground before)
local FIRST_WAVE = 1.5 -- the first wave comes this long after the start of the match, then one every WAVE
local TOGETHER = 1.5 -- allies back to life within this time of each other: a wave, not a single resurrection
local frame, bar, text, timeText
-- Same look as the Capping bars (LibCandyBar with Capping's defaults)
local CAP_TEXTURE = "Interface\\RaidFrame\\Raid-Bar-Hp-Fill"
local CAP_ICON = "Interface\\Icons\\Spell_Holy_Resurrection"
local CAP_W, CAP_H, CAP_FONT_SIZE = 200, 20, 10
local nextWave -- GetTime() of the next wave, nil until synced with the spirit healer
local testMode, acc = false, 0
local testRun = 0
local realWave -- the real next wave, kept during the test
local healerEv
local standalone = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("GYTimer")

W.OnReady(function()
    db = W.DB("gyTimer", { enabled = true, locked = false })
    if type(db.point) ~= "table" then db.point = { "TOP", "TOP", 0, -120 } end
end)

local function InBattleground()
    local _, kind = IsInInstance()
    return kind == "pvp"
end

-- the time to the next wave as the bar counts it now (the waves gone by are skipped), nil while not synced
local function Left(now)
    if not nextWave then return nil end
    while nextWave <= now do nextWave = nextWave + WAVE end
    return nextWave - now
end

-- The game counts in whole seconds: half a second is added, and the bar is only moved for more than a second of
-- difference (it jumped at each read)
local function SyncFromSpiritHealer()
    if testMode or W.Safe(UnitIsDeadOrGhost("player")) ~= true or not GetAreaSpiritHealerTime then return end
    local left = W.Safe(GetAreaSpiritHealerTime())
    if type(left) ~= "number" or left <= 0 then return end
    local now = GetTime()
    local mine = Left(now)
    if not mine or math.abs(left + 0.5 - mine) > 1 then nextWave = now + left + 0.5 end
end

-- A wave seen at a known moment (allies back to life together, my own resurrection): the next one is a wave later.
-- The gap between two of them, divided by the number of waves gone by, is the wave measured in this game.
local lastSeen, lastSeenAt = nil, 0
local function WaveSeen(at)
    local now = GetTime()
    if now - lastSeenAt < 5 then return end -- the same wave, seen again
    lastSeenAt = now
    if lastSeen then
        local gap = at - lastSeen
        local waves = math.floor(gap / WAVE + 0.5)
        -- kept only close to a wave (two chance resurrections are not a measure)
        if waves >= 1 and waves <= 4 and math.abs(gap / waves - WAVE) <= 2 and db then db.measured = math.floor(gap / waves * 10 + 0.5) / 10 end
    end
    lastSeen = at
    nextWave = at + WAVE
end

-- Allies back to life: each raid unit's dead state is kept by GUID (a secret GUID or state: that unit is skipped);
-- need of them alive again within TOGETHER seconds is a wave (2, or 4 in a battleground of more than 15: a single
-- resurrection by a player and a late update are not). Own frames with 4 units each, on only in a battleground.
local dead, firstBack, backCount, need = {}, 0, 0, 2
local function UnitChanged(_, _, unit)
    local isDead = W.Safe(UnitIsDeadOrGhost(unit))
    -- the usual case first: a living unit while nobody is known dead costs one call
    if isDead == nil or (not isDead and next(dead) == nil) or W.IsOff("GYTimer") then return end
    local guid = W.Safe(UnitGUID(unit))
    if not guid then return end
    if isDead then dead[guid] = true; return end
    if not dead[guid] then return end
    dead[guid] = nil
    local now = GetTime()
    if firstBack > 0 and now - firstBack <= TOGETHER then
        backCount = backCount + 1
        if backCount >= need then WaveSeen(firstBack); firstBack, backCount = 0, 0 end
    else
        firstBack, backCount = now, 1
    end
end
local unitFrames, unitsOn = {}, false
local function WatchUnits(on)
    if on then -- read at every call: one battleground left for another of another size
        local _, _, _, _, maxPlayers = GetInstanceInfo()
        maxPlayers = W.Safe(maxPlayers)
        need = type(maxPlayers) == "number" and maxPlayers > 15 and 4 or 2
    end
    if on == unitsOn then return end
    unitsOn = on
    wipe(dead)
    firstBack, backCount = 0, 0
    if not on then
        for _, f in ipairs(unitFrames) do f:UnregisterAllEvents() end
        return
    end
    for i = 1, 10 do
        local f = unitFrames[i]
        if not f then
            f = CreateFrame("Frame")
            f:SetScript("OnEvent", W.Timed("GYTimer units", UnitChanged))
            unitFrames[i] = f
        end
        local n = (i - 1) * 4
        f:RegisterUnitEvent("UNIT_HEALTH", "raid" .. (n + 1), "raid" .. (n + 2), "raid" .. (n + 3), "raid" .. (n + 4))
    end
end

local function Update()
    if not testMode then SyncFromSpiritHealer() end
    local left = Left(GetTime()) -- the waves go on after you are back alive
    if not left then
        bar:SetValue(0)
        text:SetText(L("Waiting for a wave"))
        timeText:SetText("")
        return
    end
    bar:SetValue(left)
    if left <= SOON then bar:SetStatusBarColor(1, 0, 0) else bar:SetStatusBarColor(1, 1, 0) end
    text:SetText(L("GY rez"))
    if left < 10 then timeText:SetFormattedText("%.1f", left) else timeText:SetFormattedText("%d", left) end
end

local function Place()
    local p = db.point
    frame:ClearAllPoints()
    frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])
end

local function Create()
    if frame then return end
    frame = CreateFrame("Frame", "WLRTGYTimerFrame", UIParent)
    frame:SetSize(CAP_W, CAP_H)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:Hide()
    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetSize(CAP_H, CAP_H)
    icon:SetPoint("LEFT")
    icon:SetTexture(CAP_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    bar = CreateFrame("StatusBar", nil, frame)
    bar:SetPoint("TOPLEFT", icon, "TOPRIGHT")
    bar:SetPoint("BOTTOMRIGHT")
    bar:SetStatusBarTexture(CAP_TEXTURE)
    bar:SetMinMaxValues(0, WAVE)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(CAP_TEXTURE)
    bg:SetVertexColor(0, 0, 0, 0.75)
    timeText = bar:CreateFontString(nil, "OVERLAY")
    timeText:SetFont(W.FONT, CAP_FONT_SIZE, "")
    timeText:SetShadowOffset(1, -1)
    timeText:SetTextColor(1, 1, 1)
    timeText:SetPoint("RIGHT", -2, 0)
    timeText:SetJustifyH("RIGHT")
    text = bar:CreateFontString(nil, "OVERLAY")
    text:SetFont(W.FONT, CAP_FONT_SIZE, "")
    text:SetShadowOffset(1, -1)
    text:SetTextColor(1, 1, 1)
    text:SetPoint("LEFT", 2, 0)
    text:SetPoint("RIGHT", timeText, "LEFT", -2, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    frame:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        db.point = { point, rel, x, y }
    end)
    frame:SetScript("OnUpdate", function(_, e)
        acc = acc + e
        if acc < STEP then return end
        acc = 0
        Update()
    end)
    Place()
end

local function Refresh()
    if standalone or not db then return end
    local show = db.enabled and (testMode or InBattleground())
    W.Activate(healerEv, show and true or false)
    WatchUnits(show and not testMode and InBattleground() and true or false)
    if show then
        Create()
        frame:Show()
        Update()
    elseif frame then
        frame:Hide()
    end
end

healerEv = W.On("AREA_SPIRIT_HEALER_IN_RANGE", SyncFromSpiritHealer, nil, true)
-- The start of the match (Forever tells its state): the gates open at "engaged" (3), the first wave FIRST_WAVE later.
-- Only when the match was seen before its start: a game joined in progress says "engaged" at once.
local function MatchState()
    local state = C_PvP and C_PvP.GetActiveMatchState and W.Safe(C_PvP.GetActiveMatchState())
    return type(state) == "number" and state or nil
end
local beforeStart = false
W.On("PVP_MATCH_STATE_CHANGED", function()
    if not InBattleground() then return end
    local state = MatchState()
    if not state then return end
    if state < 3 then beforeStart = true; return end
    if state == 3 and beforeStart and not nextWave then nextWave = GetTime() + WAVE + FIRST_WAVE end
    beforeStart = false
end)
-- My own resurrection by the spirit healer is a wave; walking back to the corpse is not: taken only within 2 s of the
-- wave the bar expects
W.On("PLAYER_UNGHOST", function()
    if testMode or not InBattleground() or not nextWave then return end
    local now = GetTime()
    local left = Left(now)
    if left < 2 or WAVE - left < 2 then WaveSeen(now) end
end)
W.On("PLAYER_ENTERING_WORLD", function()
    nextWave, realWave, lastSeen, lastSeenAt = nil, nil, nil, 0
    local state = InBattleground() and MatchState()
    beforeStart = type(state) == "number" and state < 3
    Refresh()
end)
W.On("ZONE_CHANGED_NEW_AREA", Refresh)

W.OnModuleSwitch("GYTimer", function(on) if on then Refresh() else WatchUnits(false) end end)

W.slash.gy = function()
    if standalone then W.Print(L("The separate GYTimer addon is loaded: disable it, this module replaces it.")); return end
    testMode = not testMode
    if testMode then realWave, nextWave = nextWave, GetTime() + WAVE else nextWave = realWave end
    Refresh()
    -- the test stops by itself after two fake waves (a newer test keeps its own stop)
    testRun = testRun + 1
    local run = testRun
    if testMode then
        W.After(2 * WAVE + 1, function()
            if testMode and run == testRun then testMode = false; nextWave = realWave; Refresh() end
        end)
    end
end
W.RegisterTest("Graveyard timer", function() return db and db.enabled and not standalone end,
    function() if not testMode then W.slash.gy() end end,
    function()
        if not testMode then return end
        testMode, nextWave, testRun = false, realWave, testRun + 1
        Refresh()
    end)

W.RegisterModule("GYTimer", "Graveyard timer", function(p)
    W.Title(p, L("Graveyard timer"))
    if standalone then
        W.Label(p, L("The separate GYTimer addon is loaded: disable it, this module replaces it."), "GameFontHighlight")
            :SetPoint("TOPLEFT", 16, -44)
    end
    W.Check(p, L("Show the graveyard timer in battlegrounds"), function() return db.enabled end,
        function(v) db.enabled = v; Refresh() end):SetPoint("TOPLEFT", 12, -70)
    W.Check(p, L("Lock the bar"), function() return db.locked end, function(v) db.locked = v end,
        { L("Unlocked: drag the bar to move it.") })
        :SetPoint("TOPLEFT", 12, -96)
    W.Button(p, L("Test (fake waves)"), 170, 22, function() W.slash.gy() end):SetPoint("TOPLEFT", 16, -130)
    W.Button(p, L("Reset position"), 162, 22, function()
        db.point = { "TOP", "TOP", 0, -120 }
        if frame then Place() end
    end):SetPoint("TOPLEFT", 196, -130)
    local info = W.Label(p, L("Spirit healer waves come about every 31.5 seconds. The bar starts with the match (when you were there before the gates opened), then follows the waves it sees: several allies back to life together, or your own death."),
        "GameFontHighlightSmall")
    info:SetPoint("TOPLEFT", 16, -170)
    info:SetWidth(700)
    info:SetJustifyH("LEFT")
    info:SetTextColor(0.7, 0.7, 0.7)
    p.measured = W.Label(p, "", "GameFontHighlightSmall")
    p.measured:SetPoint("TOPLEFT", 16, -210)
end, function(p)
    p.measured:SetText(type(db.measured) == "number" and string.format(L("Measured between two waves: %.1f s"), db.measured) or "")
end)
