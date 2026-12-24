
---@class WarLegendPvP
local WarLegendPvP = WarLegendPvP
---@type string
local AddonName = ...
---@class Data
local Data = select(2, ...)

-- WarLegend: on the ally frames, what I can do for each player with my class.
--  * a debuff I can dispel: the frame border takes the dispel type color, and the debuff icon is shown
--    (filter "HARMFUL|RAID" = debuffs the player can remove; checked again with my class when readable)
--  * the buffs of my class (Fortitude, Mark of the Wild, Arcane Intellect, Blessings...): the icon is shown
--    when the player has it, greyed when it is missing (only for the long buffs, and Intellect / Spirit
--    only on mana users)
-- WoW Forever can keep auras secret in a battleground: an aura the client refuses is never read nor shown,
-- and a missing buff is only shown when every buff of the player was readable.

local W = WLRT
W.AddFR({
	["Dispels and my buffs (allies)"] = "Dissipations et mes buffs (alliés)",
})

local CreateFrame = CreateFrame
local GetTime = GetTime

local defaultSettings = {
	Enabled = true,
	Parent = "Button",
	UseButtonHeightAsHeight = true,
	Width = 1,
	ActivePoints = 1,
	-- WarLegend: right of the class icon (on the right of the ally frames), also while this module is off: the ally
	-- cast bar of 6 players or more hangs after this frame (Defaults.lua). Anchor() puts it against the bar when the
	-- class icon is hidden.
	Points = {
		{
			Point = "LEFT",
			RelativeFrame = "SpecClassPriorityOne",
			RelativePoint = "RIGHT",
			OffsetX = 2
		}
	}
}

local dispel = WarLegendPvP:NewButtonModule({
	moduleName = "Dispel",
	localizedModuleName = W.L("Dispels and my buffs (allies)"),
	defaultSettings = defaultSettings,
	events = { "UnitIdUpdate", "PlayerButtonSizeChanged", "OnTestmodeEnabled", "OnTestmodeDisabled", "OnTestmodeTick" },
	enabledInThisExpansion = true,
	attachSettingsToButton = true
})

---------------------------------------------------------------------------
-- My class
---------------------------------------------------------------------------
-- dispel types each class removes (Classic spells; a warlock needs his Felhunter, the filter knows it)
local CLASS_DISPELS = {
	PRIEST = { Magic = true, Disease = true },
	PALADIN = { Magic = true, Poison = true, Disease = true },
	DRUID = { Curse = true, Poison = true },
	MAGE = { Curse = true },
	SHAMAN = { Poison = true, Disease = true },
	WARLOCK = { Magic = true },
}

-- buffs each class gives: spell IDs of one buff family (single and group versions), missing = show it greyed
-- when the player does not have it, mana = only on mana users
local CLASS_BUFFS = {
	PRIEST = {
		{ ids = { 1243, 21562 }, missing = true },               -- Power Word / Prayer of Fortitude
		{ ids = { 14752, 27681 }, missing = true, mana = true }, -- Divine Spirit / Prayer of Spirit
		{ ids = { 976, 27683 } },                                -- Shadow Protection / Prayer of Shadow Protection
		{ ids = { 6346 } },                                      -- Fear Ward
	},
	MAGE = {
		{ ids = { 1459, 23028 }, missing = true, mana = true },  -- Arcane Intellect / Arcane Brilliance
	},
	DRUID = {
		{ ids = { 1126, 21849 }, missing = true },               -- Mark / Gift of the Wild
		{ ids = { 467 } },                                       -- Thorns
	},
	PALADIN = {
		{ ids = { 19740, 25782 } }, -- Blessing of Might / Greater
		{ ids = { 19742, 25894 } }, -- Wisdom
		{ ids = { 20217, 25898 } }, -- Kings
		-- no Sanctuary: the talent is removed in WoW: Forever (Paladin class deep dive, Oct 2026);
		-- no Salvation nor Light: removed (development notes of 3 Nov 2026)
	},
}

-- click to dispel (like Decursive): mouse button 2 (right) = first list, 3 (middle) = second list; the first
-- spell I know of each list (highest version first)
local CLASS_DISPEL_SPELLS = {
	PRIEST = { [2] = { 527 }, [3] = { 552, 528 } },          -- Dispel Magic / Abolish, Cure Disease
	PALADIN = { [2] = { 4987, 1152 }, [3] = { 1152 } },      -- Cleanse (or Purify) / Purify
	DRUID = { [2] = { 2782 }, [3] = { 2893, 8946 } },        -- Remove Curse / Abolish, Cure Poison
	MAGE = { [2] = { 475 } },                                -- Remove Lesser Curse
	SHAMAN = { [2] = { 526 }, [3] = { 2870 } },              -- Cure Poison / Cure Disease
}

local DISPEL_COLOR = {
	Magic = { 0.2, 0.6, 1 },
	Curse = { 0.6, 0, 1 },
	Disease = { 0.6, 0.4, 0 },
	Poison = { 0, 0.6, 0 },
	Unknown = { 1, 0.5, 0 }, -- dispellable, but its type is kept secret
}

local function SpellIcon(id)
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
	return GetSpellTexture and GetSpellTexture(id)
end

-- WoW Forever: C_SpellBook only (IsPlayerSpell / IsSpellKnown are Blizzard deprecation shims, never loaded there: without
-- it every buff / dispel of the class counted as known)
local function Knows(id)
	if C_SpellBook and C_SpellBook.IsSpellKnown then return C_SpellBook.IsSpellKnown(id) end
	if IsPlayerSpell then return IsPlayerSpell(id) end
	if IsSpellKnown then return IsSpellKnown(id) end
	return true
end

-- my buff families, built once: { names = { [name] = true }, icon, missing, mana }
-- WarLegend: myMissing = one of them is shown greyed when missing; myNothing = no buff and no dispel to show
local myBuffs, myDispels, myMissing, myNothing
local function MyClass()
	if myBuffs then return myBuffs, myDispels end
	local class = W.UnitClassToken("player")
	myDispels = CLASS_DISPELS[class] or {}
	myBuffs, myMissing = {}, false
	for _, fam in ipairs(CLASS_BUFFS[class] or {}) do
		local names, known = {}, false
		for _, id in ipairs(fam.ids) do
			local n = W.SpellName(id)
			if n then names[n] = true end
			if Knows(id) then known = true end
		end
		local icon = SpellIcon(fam.ids[1])
		if known and icon and next(names) then
			myBuffs[#myBuffs + 1] = { names = names, icon = icon, missing = fam.missing, mana = fam.mana }
			if fam.missing then myMissing = true end
		end
	end
	myNothing = #myBuffs == 0 and next(myDispels) == nil
	return myBuffs, myDispels
end

-- name of the dispel spell for a mouse button (2 right, 3 middle), nil when I have none
function WarLegendPvP.GetDispelSpell(mouseButton)
	local list = (CLASS_DISPEL_SPELLS[W.UnitClassToken("player")] or {})[mouseButton]
	for _, id in ipairs(list or {}) do
		if Knows(id) then
			local name = W.SpellName(id)
			if name then return name end
		end
	end
end

-- a spell learned (low level battleground brackets) or a respec: my buffs / dispels are read again, and the
-- dispel clicks of the ally buttons follow (SetBindings waits for the end of a fight by itself)
local spellsChanged, rebindPending = CreateFrame("Frame"), false
spellsChanged:RegisterEvent("SPELLS_CHANGED")
spellsChanged:SetScript("OnEvent", function()
	myBuffs, myDispels = nil, nil
	if rebindPending or not (C_Timer and C_Timer.After) then return end
	rebindPending = true
	C_Timer.After(1, function() -- SPELLS_CHANGED comes in bursts: once is enough
		rebindPending = false
		local allies = WarLegendPvP.Allies and WarLegendPvP.Allies.Players
		for _, playerButton in pairs(allies or {}) do
			if playerButton.SetBindings then playerButton:SetBindings() end
		end
	end)
end)

---------------------------------------------------------------------------
-- Reading one unit (secret-safe: W.AuraByIndex gives false for an aura the client refuses)
---------------------------------------------------------------------------
local MAX_DEBUFFS = 4
local NONE = {} -- WarLegend: the empty list given to Draw (only read, never filled)
-- WarLegend: what a read fills, the same tables for every read (every 0.2 s per ally in a fight); f:Draw keeps a copy,
-- made only when what it shows changes
local readDebuffs, readShown, readHave = {}, {}, {}
local function ListEntry(list, n)
	local e = list[n]
	if not e then e = {}; list[n] = e end
	return e
end
local function TrimList(list, n)
	for i = #list, n + 1, -1 do list[i] = nil end
end
local function CopyList(list)
	if #list == 0 then return NONE end
	local copy = {}
	for i, e in ipairs(list) do copy[i] = { icon = e.icon, color = e.color, dtype = e.dtype, grey = e.grey } end
	return copy
end

-- missingOnly: the client's aura container already shows the debuffs and my buffs, only the missing ones
local function ReadUnit(unit, missingOnly)
	local buffs, dispels = MyClass()
	-- an aura the client keeps secret is skipped (never shown as "?"); a run of secret ones stops the scan
	local border, secretRun, count = nil, 0, 0
	for i = 1, missingOnly and 0 or 40 do
		local a = W.AuraByIndex(unit, i, "HARMFUL|RAID")
		if a == nil then break end
		if a == false then
			secretRun = secretRun + 1
			if secretRun >= 8 then break end
		else
			secretRun = 0
			local icon, dtype = W.Safe(a.icon), W.Safe(a.dispelName)
			if icon and (not dtype or dispels[dtype]) then -- type unreadable: the filter said I can remove it
				local color = DISPEL_COLOR[dtype or "Unknown"] or DISPEL_COLOR.Unknown
				border = border or color
				count = count + 1
				local e = ListEntry(readDebuffs, count)
				e.icon, e.color, e.dtype = icon, color, dtype
				if count >= MAX_DEBUFFS then break end -- the border is set and no more would be shown
			end
		end
	end
	TrimList(readDebuffs, count)
	wipe(readHave)
	local allReadable, found = true, 0
	if #buffs > 0 then
		secretRun = 0
		for i = 1, 40 do
			local a = W.AuraByIndex(unit, i, "HELPFUL")
			if a == nil then break end
			local name = a and W.Safe(a.name)
			if not name then
				allReadable = false
				secretRun = secretRun + 1
				if secretRun >= 8 then break end
			else
				secretRun = 0
				for f, fam in ipairs(buffs) do
					if not readHave[f] and fam.names[name] then
						readHave[f] = true
						found = found + 1
					end
				end
				if found == #buffs then break end -- all of them there: nothing left to look for
			end
		end
	end
	local power, powerRead
	count = 0
	for f, fam in ipairs(buffs) do
		local grey
		if not readHave[f] and fam.missing and allReadable then
			if fam.mana and not powerRead then power, powerRead = W.Safe(UnitPowerType(unit)), true end
			grey = not (fam.mana and power ~= 0)
		end
		if grey or (readHave[f] and not missingOnly) then
			count = count + 1
			local e = ListEntry(readShown, count)
			e.icon, e.grey = fam.icon, grey or nil
		end
	end
	TrimList(readShown, count)
	return readDebuffs, readShown, border
end

---------------------------------------------------------------------------
-- Frames on each ally button
---------------------------------------------------------------------------
function dispel:AttachToPlayerButton(playerButton)
	local f = CreateFrame("Frame", nil, playerButton)
	f.icons = {}
	playerButton.Dispel = f

	-- the health bar in the dispel color (when the client's aura container is missing, and in test mode):
	-- a texture over the bar's fill, made when first needed (the health bar module may come after this one)
	local tint
	local function Tint()
		if tint then return tint end
		local bar = playerButton.healthBar
		local fill = bar and bar.GetStatusBarTexture and bar:GetStatusBarTexture()
		if not fill then return nil end
		tint = bar:CreateTexture(nil, "ARTWORK", nil, 7)
		tint:SetAllPoints(fill)
		tint:SetTexture(fill:GetTexture())
		tint:Hide()
		return tint
	end

	-- the client's aura containers (secret-safe):
	--  right of the frame: the debuffs I can dispel (icon border + frame border in the dispel type color),
	--  then the other debuffs
	--  left of the frame: the missing buffs of my class (greyed, read by us), then my buffs on the player
	local NA = WarLegendPvP.NativeAuras
	-- icons as high as the bar (a bit less)
	local function IconSize() return math.max(14, math.floor((playerButton:GetHeight() or 22) - 4)) end
	-- WarLegend: the room of the debuffs of both containers (4 each, 2 apart, scaled by their box): the ally cast bar of
	-- 6 players or more comes after it
	local function Reserved() return (MAX_DEBUFFS + 4) * (NA.BASE + 2) * IconSize() / NA.BASE end
	if not playerButton.PlayerIsEnemy and NA and NA.Available() then
		f.native, f.nativeBox = NA.Create(f, {
			{ key = "dispel", filter = "HARMFUL|RAID_PLAYER_DISPELLABLE", max = MAX_DEBUFFS, dispelBorder = true, frameGlow = true },
			{ key = "other", filter = "HARMFUL|!RAID_PLAYER_DISPELLABLE", max = 4, dispelBorder = true },
		}, playerButton)
		if f.native then
			f.left = CreateFrame("Frame", nil, playerButton)
			f.left:SetPoint("RIGHT", playerButton, "LEFT", -2, 0)
			f.left:SetSize(1, 18)
			f.leftNative, f.leftBox = NA.Create(f.left, {
				{ key = "mine", filter = "HELPFUL|PLAYER", max = 4 },
			}, nil, true)
			if f.leftBox then
				-- hangs left of the greyed icons (f.left grows with them)
				f.leftBox:ClearAllPoints()
				f.leftBox:SetPoint("RIGHT", f.left, "LEFT", -2, 0)
			end
		end
	end

	-- WarLegend: the client's icons are made once, at one size (NativeAuras.lua): shown at this layout's size (47, 28
	-- or 22 high frames: the side's number of players), and the room kept on the right follows
	function f:FitNative()
		if not f.native then return end
		local size = IconSize()
		NA.SetIconSize(f.nativeBox, size)
		NA.SetIconSize(f.leftBox, size)
		self:SetWidth(Reserved())
	end

	local function Icon(i)
		local b = f.icons[i]
		if b then return b end
		b = CreateFrame("Frame", nil, f.left or f, BackdropTemplateMixin and "BackdropTemplate")
		b:SetBackdrop({ edgeFile = "Interface/Buttons/WHITE8X8", edgeSize = 1 })
		b.tex = b:CreateTexture(nil, "ARTWORK")
		b.tex:SetPoint("TOPLEFT", 1, -1)
		b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
		b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		f.icons[i] = b
		return b
	end

	-- the dispel type symbols inside the health bar, as Blizzard's party frames (when the client's aura
	-- container is missing, and in test mode; the container draws its own, NativeAuras.lua)
	local typeIcons = {}
	local function TypeIcons(debuffs)
		local bar = playerButton.healthBar
		if not bar then return end
		local size = NA.SymbolSize(playerButton) -- the container's size (NativeAuras.lua)
		local n = 0
		for _, d in ipairs(debuffs) do
			if d.dtype and n < MAX_DEBUFFS then
				n = n + 1
				local t = typeIcons[n]
				if not t then
					t = bar:CreateTexture(nil, "OVERLAY", nil, 7)
					typeIcons[n] = t
					NA.RegisterTypeIcon(playerButton, t) -- placed before / after the name (NativeAuras.lua)
				end
				t:SetSize(size, size)
				t:SetAtlas("RaidFrame-Icon-Debuff" .. d.dtype)
				t:Show()
			end
		end
		for i = n + 1, #typeIcons do typeIcons[i]:Hide() end
		NA.LayoutTypeIcons(playerButton)
	end

	-- debuffs on the right of the frame; buffs on the left when f.left exists (aura containers), else after the debuffs
	function f:Show_(debuffs, buffs, border)
		local size = math.max(10, (playerButton:GetHeight() or 20) - 4)
		local n, nl, nr = 0, 0, 0
		local function put(e, r, g, b, grey, left)
			n = n + 1
			local ic = Icon(n)
			local s = grey and math.floor(size * 0.75) or size -- missing buffs: smaller
			ic:SetSize(s, s)
			ic:ClearAllPoints()
			if left then -- grows to the left of the frame
				ic:SetParent(f.left)
				ic:SetPoint("RIGHT", f.left, "RIGHT", -nl * (size + 2), 0)
				nl = nl + 1
			else
				ic:SetParent(f)
				ic:SetPoint("LEFT", f, "LEFT", nr * (size + 2), 0)
				nr = nr + 1
			end
			ic.tex:SetTexture(e.icon)
			ic.tex:SetDesaturated(grey and true or false)
			ic:SetAlpha(grey and 0.4 or 1)
			ic:SetBackdropBorderColor(r, g, b, 1)
			ic:Show()
		end
		for _, d in ipairs(debuffs) do put(d, d.color[1], d.color[2], d.color[3]) end
		for _, b in ipairs(buffs) do put(b, 0, 0, 0, b.grey, f.left ~= nil) end
		for i = n + 1, #f.icons do f.icons[i]:Hide() end
		self:SetWidth(f.native and Reserved() or math.max(1, nr * (size + 2)))
		if f.left then f.left:SetWidth(math.max(1, nl * (size + 2))) end
		TypeIcons(debuffs)
		local t = border and Tint() or tint
		if t then
			if border then
				t:SetVertexColor(border[1], border[2], border[3], 1)
				t:Show()
			else
				t:Hide()
			end
		end
	end

	function f:Clear()
		f.lastDebuffs = nil
		for i = 1, #f.icons do f.icons[i]:Hide() end
		if tint then tint:Hide() end
		for i = 1, #typeIcons do typeIcons[i]:Hide() end
		if f.native then NA.SetUnit(f.native, nil) end
		if f.leftNative then NA.SetUnit(f.leftNative, nil) end
	end

	-- right of the class icon when it sits on the right of the frame (ally default), else against the bar
	function f:Anchor()
		local icon = playerButton.SpecClassPriorityOne
		local target, x = playerButton, 2
		if icon and icon.Enabled ~= false and icon:IsShown() and (icon:GetWidth() or 0) > 1 then
			local iconLeft, barRight = icon:GetLeft(), playerButton:GetRight()
			if iconLeft and barRight and iconLeft >= barRight - 2 then target = icon end
		end
		if self.anchorTarget == target then return end -- WarLegend: re-anchor only when it changes
		self.anchorTarget = target
		self:ClearAllPoints()
		self:SetPoint("LEFT", target, "RIGHT", x, 0)
	end

	-- WarLegend: Update redraws only when what Show_ would draw changes (it runs every 0.2 s per ally in combat):
	-- the lists drawn last are kept and compared item by item (no text built at each read)
	local function SameList(a, b, key)
		if #a ~= #b then return false end
		for i = 1, #a do
			if a[i].icon ~= b[i].icon or a[i][key] ~= b[i][key] then return false end
		end
		return true
	end
	function f:Draw(debuffs, buffs, border)
		local h = playerButton:GetHeight() or 0
		if self.lastDebuffs and h == self.lastH and border == self.lastBorder
			and SameList(debuffs, self.lastDebuffs, "dtype") and SameList(buffs, self.lastBuffs, "grey") then return end
		self.lastDebuffs, self.lastBuffs, self.lastBorder, self.lastH = CopyList(debuffs), CopyList(buffs), border, h
		self:Show_(self.lastDebuffs, self.lastBuffs, border)
	end

	function f:Update()
		self.pending = false
		if not self.Enabled or playerButton.PlayerIsEnemy then return end
		-- WarLegend: the class icon moves with the settings (they clear anchorTarget): looked at again every 10th read
		self.anchorReads = (self.anchorReads or 0) + 1
		if not self.anchorTarget or self.anchorReads >= 10 then
			self.anchorReads = 0
			self:Anchor()
		end
		if self.testmode then return end
		local unit = playerButton:GetUnitID()
		if not unit or not UnitExists(unit) then return self:Clear() end
		if f.native then
			if f.nativeUnit ~= unit or not W.Safe(f.native:IsShown()) then -- a secret answer: set again
				f.nativeUnit = unit
				NA.SetUnit(f.native, unit)
				if f.leftNative then NA.SetUnit(f.leftNative, unit) end
			end
			-- WarLegend: only the missing buffs of my class are drawn here; a class without one has nothing to read
			MyClass()
			if not myMissing then return self:Draw(NONE, NONE, nil) end
			local ok, _, missing = pcall(ReadUnit, unit, true)
			self:Draw(NONE, ok and missing or NONE, nil)
			return
		end
		MyClass()
		if myNothing then return self:Draw(NONE, NONE, nil) end -- WarLegend: no buff and no dispel of my class
		local ok, debuffs, buffs, border = pcall(ReadUnit, unit)
		if not ok then return self:Clear() end
		self:Draw(debuffs, buffs, border)
	end

	-- UNIT_AURA can fire many times in a row: one read per button every 0.2 s at most
	function f:Schedule()
		if self.pending or playerButton.PlayerIsEnemy then return end -- an enemy button reads nothing here
		self.pending = true
		-- the client's containers show the debuffs at once: here only a missing buff, which can wait a second
		C_Timer.After(f.native and 1 or 0.2, self.runUpdate)
	end
	f.runUpdate = function() f:Update() end -- made once per button, not on every schedule

	function f:UnitIdUpdate() self:Schedule() end
	function f:PlayerButtonSizeChanged() self.anchorTarget = nil; self:FitNative(); self:Schedule() end

	function f:OnTestmodeEnabled()
		self.testmode = true
		if f.native then NA.SetUnit(f.native, nil); f.nativeUnit = nil end
		if f.leftNative then NA.SetUnit(f.leftNative, nil) end
	end
	function f:OnTestmodeDisabled() self.testmode = false; self:Clear(); f.nativeUnit = nil end
	function f:OnTestmodeTick()
		self.testmode = true
		self.lastDebuffs = nil
		if playerButton.PlayerIsEnemy then return end
		self:Anchor()
		local buffs = MyClass()
		local shown = {}
		for _, fam in ipairs(buffs) do shown[#shown + 1] = { icon = fam.icon, grey = math.random(1, 2) == 1 } end
		if math.random(1, 3) == 1 then
			local types = { "Magic", "Curse", "Disease", "Poison" }
			local dtype = types[math.random(1, 4)]
			local c = DISPEL_COLOR[dtype]
			self:Show_({ { icon = 136118, color = c, dtype = dtype } }, shown, c)
		else
			self:Show_({}, shown, nil)
		end
	end

	function f:Disable() self:Clear() end

	-- a button taken again for another player: one removed during the test mode never got OnTestmodeDisabled and
	-- kept its flag and its test icons (nothing read in a real battleground until /reload)
	function f:Reset()
		self.testmode = false -- in test mode the next tick sets it again
		self:Clear()
		f.nativeUnit = nil
	end

	function f:ApplyAllSettings()
		if not self.config then return end
		if playerButton.PlayerIsEnemy then self:Clear(); return end
		self.lastDebuffs, self.anchorTarget = nil, nil
		self:FitNative() -- icon size and the cast bar's place at once (positions just set the width to 1)
		self:Schedule()
	end

	return f
end

-- one listener for every ally button, registered only while the frames are enabled (in a battleground):
-- UNIT_AURA fires for every unit, hundreds of times a second in a raid, and once this addon has been loaded
-- (a battleground, the PvP tab, a profile export) it stays in memory for the rest of the session
local GROUP_UNITS = { player = true } -- the units the patterns matched, as one table lookup
for i = 1, 40 do GROUP_UNITS["raid" .. i] = true end
for i = 1, 4 do GROUP_UNITS["party" .. i] = true end
local auraFrame = CreateFrame("Frame")
auraFrame:SetScript("OnEvent", function(_, _, unit)
	-- cheapest tests first: a class with nothing to read stops here, and outside a battleground nothing else runs
	-- (the event's payload cannot tell a new aura from a refreshed one in a fight: it is secret there)
	if myBuffs and myNothing then return end
	if not WarLegendPvP.states or not WarLegendPvP.states.real or not WarLegendPvP.states.real.isInBattleground then return end
	if type(unit) ~= "string" or (issecretvalue and issecretvalue(unit)) then return end -- a secret unit cannot be a table key
	if not GROUP_UNITS[unit] then return end
	local ok, btn = pcall(WarLegendPvP.GetPlayerbuttonByUnitID, WarLegendPvP, unit) -- a table lookup for group units
	local d = ok and btn and not btn.PlayerIsEnemy and btn.Dispel
	if not (d and d.Enabled) or d.pending then return end
	-- WarLegend: nothing of my class to read on an aura change (the client's containers draw the rest by themselves)
	if myBuffs and (myNothing or (d.native and not myMissing)) then return end
	d:Schedule()
end)
if hooksecurefunc and WarLegendPvP.Enable and WarLegendPvP.Disable then
	hooksecurefunc(WarLegendPvP, "Enable", function() auraFrame:RegisterEvent("UNIT_AURA") end)
	hooksecurefunc(WarLegendPvP, "Disable", function() auraFrame:UnregisterEvent("UNIT_AURA") end)
else
	auraFrame:RegisterEvent("UNIT_AURA")
end
