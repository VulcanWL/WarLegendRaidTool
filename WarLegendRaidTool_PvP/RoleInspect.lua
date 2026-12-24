-- WarLegend RaidTool - PvP role inspect
-- WoW Forever gives no role in a battleground (no spec on the scoreboard, group role "NONE"): the talents of the allies
-- whose class can heal or tank are inspected, one request at a time, out of combat and in inspect range, and the tree
-- with the most points gives the role. WarLegendPvP.RoleOfUnit (Main.lua) asks WarLegendPvP.InspectedRole when the
-- game names neither a tank nor a healer; Modules/Role.lua shows the icon. Enemies have no unit to inspect: untouched.
local WarLegendPvP = WarLegendPvP
local W = WLRT
local issecret = issecretvalue or function() return false end

local GAP, WAIT_FOR, RETRY, TICK = 2, 4, 10, 1 -- seconds: between two requests, for an answer, before asking a far ally again
local INSPECT_DISTANCE = 1
local MAX_TRIES = 3 -- answers without talents before giving up on a player

-- The role of the main tree, by its place (the vanilla order of the three trees, as Forever's trait groups list them:
-- a rogue reads Assassination / Combat / Subtlety). A feral druid is a cat or a bear: no role.
local TREE_ROLE = {
	PRIEST = { "HEALER", "HEALER" }, -- Discipline, Holy (Shadow: none)
	DRUID = { [3] = "HEALER" }, -- Restoration
	PALADIN = { "HEALER", "TANK" }, -- Holy, Protection
	SHAMAN = { [3] = "HEALER" }, -- Restoration
	WARRIOR = { [3] = "TANK" }, -- Protection
}
-- The name of the tree wins over its place when it is one of these (English and French clients): false = no role
local NAME_ROLE = {}
for name, role in pairs({
	["Discipline"] = "HEALER", ["Holy"] = "HEALER", ["Sacré"] = "HEALER", ["Restoration"] = "HEALER",
	["Restauration"] = "HEALER", ["Protection"] = "TANK",
	["Shadow"] = false, ["Ombre"] = false, ["Balance"] = false, ["Équilibre"] = false, ["Feral Combat"] = false,
	["Combat farouche"] = false, ["Retribution"] = false, ["Vindicte"] = false, ["Elemental"] = false,
	["Elemental Combat"] = false, ["Combat élémentaire"] = false, ["Enhancement"] = false, ["Amélioration"] = false,
	["Arms"] = false, ["Armes"] = false, ["Fury"] = false, ["Fureur"] = false,
}) do
	NAME_ROLE[name:lower()] = role
end

local roles = {} -- [guid] = "HEALER" / "TANK", false = read: neither, nil = not read yet
local tries, farAt = {}, {}
local pending, pendingUnit, pendingClass, pendingAt, lastAsked = nil, nil, nil, 0, 0
local refreshAsked = false
local myGUID

-- "HEALER" / "TANK", false when the talents say neither, nil when they could not be read (no data, no point spent)
local function RoleFromTalents(class, t)
	local byPlace = TREE_ROLE[class]
	if not (byPlace and type(t) == "table" and type(t.spent) == "table") then return nil end
	local best, most, tie = nil, 0, false
	for i = 1, #t.spent do
		local pts = t.spent[i]
		pts = (not issecret(pts) and tonumber(pts)) or 0
		if pts > most then
			best, most, tie = i, pts, false
		elseif pts == most and pts > 0 then
			tie = true
		end
	end
	if not best then return nil end
	if tie then return false end
	local name = t.names and t.names[best]
	if not issecret(name) and type(name) == "string" then
		local byName = NAME_ROLE[name:lower()]
		if byName ~= nil then return byName end
	end
	return byPlace[best] or false
end
WarLegendPvP.RoleFromTalents = RoleFromTalents -- (the bench reads it)

local function Active()
	if not (WarLegendPvP.enabled and WarLegendPvP.states.real.isInBattleground) then return false end
	if not WarLegendPvP.GetSideSetting then return true end
	-- the ally frames shown, with their role icon
	return WarLegendPvP:GetSideSetting("Allies", "Enabled") ~= false
		and WarLegendPvP:GetSideSetting("Allies", "Modules", "Role") ~= false
end

-- The role read from the talents of a group unit, nil when unknown. My own talents are read without a request.
function WarLegendPvP.InspectedRole(unitID)
	local guid = UnitGUID(unitID)
	if issecret(guid) or not guid then return nil end
	if roles[guid] == nil then
		if not myGUID then
			local mine = UnitGUID("player")
			if not issecret(mine) then myGUID = mine end
		end
		if guid == myGUID and W and W.OwnTalents then
			local _, class = UnitClass("player")
			-- (talents not loaded yet: nil, read again at the next call)
			if not issecret(class) and class then roles[guid] = RoleFromTalents(class, W.OwnTalents()) end
		end
	end
	return roles[guid] or nil
end

-- The player's own inspect (its window, a talent window on someone else, or a request not answered yet: Blizzard sets
-- InspectFrame.unit when the player asks and shows the window at INSPECT_READY): a request of ours in between would
-- drop the data it waits for. As RaidInspect.lua does.
local askedWho, askedAt
local function UserInspecting()
	if PlayerSpellsFrame and PlayerSpellsFrame.GetInspectUnit and PlayerSpellsFrame:GetInspectUnit() then return true end
	local frame = InspectFrame
	if not frame then return false end
	if frame:IsShown() then askedWho = nil; return true end
	local unit = frame.unit
	if unit == nil then askedWho = nil; return false end
	local who = UnitGUID(unit)
	if issecret(who) or not who then who = unit end
	if who ~= askedWho then askedWho, askedAt = who, GetTime() end
	return GetTime() - askedAt < WAIT_FOR
end

-- The ally frames are built again with the new roles, once for the answers of the same half second
local function AskRefresh()
	if refreshAsked then return end
	refreshAsked = true
	local function Refresh()
		if InCombatLockdown() then return C_Timer.After(2, Refresh) end -- (the answer came as the fight began)
		refreshAsked = false
		if Active() then WarLegendPvP:GROUP_ROSTER_UPDATE(true) end
	end
	C_Timer.After(0.5, Refresh)
end

local function Step()
	local now = GetTime()
	if pending then
		if now - pendingAt < WAIT_FOR then return end
		-- no answer: asked again later, MAX_TRIES times at most (never for the whole match)
		tries[pending] = (tries[pending] or 0) + 1
		farAt[pending] = now
		pending = nil
	end
	if not Active() or InCombatLockdown() or now - lastAsked < GAP or UserInspecting() then return end
	if not (CanInspect and NotifyInspect and CheckInteractDistance and GetNumGroupMembers) then return end
	if not myGUID then
		local mine = UnitGUID("player")
		if issecret(mine) or not mine then return end
		myGUID = mine
	end
	-- my own talents were not loaded at the first roster read: shown as soon as they are
	if roles[myGUID] == nil and WarLegendPvP.InspectedRole("player") then AskRefresh() end
	local prefix = IsInRaid() and "raid" or "party"
	for i = 1, GetNumGroupMembers() do
		local unit = prefix .. i
		local guid = UnitGUID(unit)
		-- (my own unit is never asked: InspectedRole reads my talents)
		if not issecret(guid) and guid and guid ~= myGUID and roles[guid] == nil and (tries[guid] or 0) < MAX_TRIES
			and not (farAt[guid] and now - farAt[guid] < RETRY) then
			local _, class = UnitClass(unit)
			if not issecret(class) and class then
				if not TREE_ROLE[class] then
					roles[guid] = false -- a class without a healing or a tank tree: never asked
				else
					local can = CanInspect(unit)
					local near = not issecret(can) and can and CheckInteractDistance(unit, INSPECT_DISTANCE)
					if not issecret(near) and near then
						pending, pendingUnit, pendingClass, pendingAt, lastAsked = guid, unit, class, now, now
						NotifyInspect(unit)
						return
					end
					farAt[guid] = now
				end
			end
		end
	end
end

local ticker = CreateFrame("Frame")
ticker:Hide()
local acc = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
	acc = acc + elapsed
	if acc < TICK then return end
	acc = 0
	Step()
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("INSPECT_READY")
events:SetScript("OnEvent", function(_, event, guid)
	if event == "PLAYER_ENTERING_WORLD" then
		-- another match (or none): its players are read again
		wipe(roles); wipe(tries); wipe(farAt)
		pending = nil
		local _, zone = IsInInstance()
		ticker:SetShown(zone == "pvp")
		return
	end
	if not pending or issecret(guid) or guid ~= pending then return end
	local unit, class = pendingUnit, pendingClass
	pending = nil
	local now = UnitGUID(unit)
	if not issecret(now) and now == guid then
		local role = RoleFromTalents(class, W and W.InspectTalents and W.InspectTalents())
		if role == nil then
			tries[guid] = (tries[guid] or 0) + 1
			farAt[guid] = GetTime()
		else
			roles[guid] = role
			if role then AskRefresh() end
		end
	end
	if not UserInspecting() and ClearInspectPlayer then ClearInspectPlayer() end
end)
