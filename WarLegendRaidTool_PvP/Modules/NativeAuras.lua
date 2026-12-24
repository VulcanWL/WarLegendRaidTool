
---@class WarLegendPvP
local WarLegendPvP = WarLegendPvP

-- WarLegend: Blizzard's aura container (CreateFrame("AuraContainer"), WoW Forever / 12.1 aura system, as used by
-- BetterBlizzFrames and MiniAuras for Forever). The client itself finds, filters ("HARMFUL|RAID_PLAYER_DISPELLABLE",
-- "HARMFUL|CROWD_CONTROL"...), sorts and draws the auras, also those it keeps secret from addons: nothing is read
-- here. NA.Available() is false on a client without it, the modules then use their old way.

local NA = {}
WarLegendPvP.NativeAuras = NA

local available
function NA.Available()
	if available ~= nil then return available end
	available = false
	if AuraContainerSortMethod and AuraContainerSortDirection then
		local ok, test = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
		if ok and test and test.AddAuraGroup and test.SetUnit then
			available = true
			test:Hide()
		end
	end
	return available
end

local function Try(obj, method, ...)
	if obj and obj[method] then return pcall(obj[method], obj, ...) end
end

-- WarLegend: the size the client's aura buttons are made at (InitButton); NA.SetIconSize shows them at another one
local BASE = 20
NA.BASE = BASE

-- the dispel type textures: our own flat art (white square / lines) that the client only colors with the
-- dispel type (PreserveAsset, as BetterBlizzFrames' pixel borders); the stretched Blizzard border atlas
-- when the client has no PreserveAsset
local WHITE = [[Interface\Buttons\WHITE8X8]]
local function AddDispelTexture(button, texture, asset)
	local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
	if not (styles and button.AddDispelTypeTexture) then return end
	local own = styles.PreserveAsset ~= nil
	if own then texture:SetTexture(asset or WHITE) end
	pcall(button.AddDispelTypeTexture, button, texture, {
		style = own and styles.PreserveAsset or styles.Border,
		showWhenHarmful = true,
		showWhenHelpful = false,
		showWithoutDispelType = false,
	})
end

-- a flat square behind an icon (1 px shows around it)
local function Square(parent, sublevel, r, g, b)
	local t = parent:CreateTexture(nil, "BACKGROUND", nil, sublevel)
	t:SetAllPoints(parent)
	t:SetTexture(WHITE)
	if r then t:SetVertexColor(r, g, b, 1) end
	return t
end

-- the health bar of the unit frame in the dispel color: a texture over the bar's fill (it follows the health,
-- same bar texture), under the health text. Hidden with the aura button.
-- the dispel type symbol of Blizzard's party / raid frames, inside the unit frame's health bar on its right
-- (one per dispellable debuff, the n-th aura button of the group draws the n-th symbol). The client picks
-- the image by the aura's dispel type (CustomAsset + customDispelAssetMap, as BetterBlizzFrames).
local TYPE_ICONS = {
	Magic = { asset = "RaidFrame-Icon-DebuffMagic" },
	Curse = { asset = "RaidFrame-Icon-DebuffCurse" },
	Disease = { asset = "RaidFrame-Icon-DebuffDisease" },
	Poison = { asset = "RaidFrame-Icon-DebuffPoison" },
}
-- Placement of the dispel type symbols of a unit frame (the container's and the fallback ones of Dispel.lua):
-- BEFORE the name when the name is shown (the name is pushed right by the width of the symbols), AFTER it
-- (the name is cut shorter on its right) when the name box is too narrow to stay readable beside them, and at the
-- right edge of the health bar when there is no name. Redone when the name, the frame or a symbol changes.
local TYPE_GAP, NAME_MIN = 1, 45 -- px between symbols; px of name that must stay readable beside them
-- WarLegend: this runs twice a second per unit frame: its list is reused, no shift table when there is none
local NO_SHIFT = { 0, 0 }
-- size of the symbols: most of the health bar's height, big enough to be seen at a glance. A name that keeps to the
-- top or bottom line of the bar (5 players or fewer: the health number fills the other line) keeps them on its line,
-- a little taller than its letters: they never run over the health number.
local function SymbolSize(pb)
	local bar, name = pb.healthBar, pb.Name
	local size = math.max(12, math.floor(((bar and bar:GetHeight()) or 20) * 0.85))
	local jv = name and name:GetJustifyV()
	if jv == "TOP" or jv == "BOTTOM" then
		local _, fontSize = name:GetFont()
		size = math.min(size, math.max(12, math.floor((fontSize or 13) + 4)))
	end
	return size
end
NA.SymbolSize = SymbolSize

local function LayoutTypeIcons(pb)
	local list, bar = pb.WLTypeIcons, pb.healthBar
	if not (list and bar) then return end
	-- a symbol made at another bar height (the layout follows the number of players) gets this one's size; one the
	-- client refuses keeps its own, it is read below
	local want = SymbolSize(pb)
	if pb.WLTypeWant ~= want or pb.WLTypeCount ~= #list then
		pb.WLTypeWant, pb.WLTypeCount = want, #list
		for _, it in ipairs(list) do pcall(it.SetSize, it, want, want) end
	end
	-- the symbols live inside the client's aura container: it may refuse some calls on them ("secret aspects"),
	-- so each one goes through pcall and a refusal just leaves that symbol where it is
	-- The container's frames may answer "hidden / shown" with a secret value (it cannot even be tested): then
	-- the symbol slots the container made are all reserved, shown or not, so the name never runs under one.
	local shown, size, hidden = pb.WLTypeShown or {}, 0, false
	pb.WLTypeShown = shown
	wipe(shown)
	for _, it in ipairs(list) do
		local ok, visible = pcall(it.IsVisible, it)
		local secret = ok and issecretvalue and issecretvalue(visible)
		if secret then hidden = true end
		if ok and (secret or visible) then
			shown[#shown + 1] = it
			local okw, w = pcall(it.GetWidth, it)
			if okw and not (issecretvalue and issecretvalue(w)) and type(w) == "number" and w > 0 then size = w end
		end
	end
	if hidden then -- the ones whose answer was a plain "hidden" are reserved too
		wipe(shown)
		for _, it in ipairs(list) do
			shown[#shown + 1] = it
			local okw, w = pcall(it.GetWidth, it)
			if okw and not (issecretvalue and issecretvalue(w)) and type(w) == "number" and w > 0 then size = w end
		end
	end
	local n = #shown
	local total = n * (size + TYPE_GAP)
	local name = pb.Name
	local cfg = name and name.config
	local hasName = name and name.Enabled ~= false and cfg and cfg.Points and name:IsShown() and true or false
	local old = pb.WLNameShift or NO_SHIFT
	local sl, sr, mode = 0, 0, "bar"
	if hasName and n > 0 then
		local w = name:GetWidth()
		local textW = name:GetStringWidth() or 0
		mode, sl, sr = "before", total, 0
		-- the box width without my own shift; unknown before the first layout: then the symbols stay first
		if w and w > 0 and (w + old[1] + old[2]) - total < math.min(textW, NAME_MIN) then mode, sl, sr = "after", 0, total end
	end
	-- nothing changed since the last pass: nothing to anchor again (compared value by value, no text made)
	if pb.WLTypeMode == mode and pb.WLTypeN == n and pb.WLTypeSize == size and pb.WLTypeSL == sl and pb.WLTypeSR == sr then
		return
	end
	pb.WLTypeMode, pb.WLTypeN, pb.WLTypeSize, pb.WLTypeSL, pb.WLTypeSR = mode, n, size, sl, sr
	-- the name box: its left anchor is pushed right, its right anchor left
	if hasName and (old[1] ~= sl or old[2] ~= sr) then
		pb.WLNameShift = { sl, sr }
		local es = name:GetEffectiveScale()
		for j = 1, cfg.ActivePoints do
			local pc = cfg.Points[j]
			local rel = pc and pc.RelativeFrame and pb:GetAnchor(pc.RelativeFrame)
			if rel and pc.Point then
				-- the set offsets are screen units (SetModulePositions); the shift is in the symbols' units, as the
				-- name's (divided by the scale too, it fell short above a scale of 1: symbols over the name)
				local dx = pc.Point:find("LEFT") and sl or (pc.Point:find("RIGHT") and -sr or 0)
				name:SetPoint(pc.Point, rel, pc.RelativePoint, (pc.OffsetX or 0) / es + dx, (pc.OffsetY or 0) / es)
			end
		end
	end
	-- on the name's line when it keeps to the top / bottom of the bar (centered on its letters), else in the middle
	local v, dy = "", 0
	local jv = hasName and name:GetJustifyV()
	if jv == "TOP" or jv == "BOTTOM" then
		local _, fontSize = name:GetFont()
		v, dy = jv, (size - (fontSize or 13)) / 2 * (jv == "TOP" and 1 or -1)
	end
	for k, it in ipairs(shown) do
		local step = (k - 1) * (size + TYPE_GAP)
		pcall(function()
			it:ClearAllPoints()
			if mode == "before" then it:SetPoint(v .. "LEFT", name, v .. "LEFT", -total + step, dy)
			elseif mode == "after" then it:SetPoint(v .. "LEFT", name, v .. "RIGHT", TYPE_GAP + step, dy)
			else it:SetPoint("RIGHT", bar, "RIGHT", -26 - step, 0) end -- left of the target counter
		end)
	end
end
NA.LayoutTypeIcons = LayoutTypeIcons

-- item: a frame or texture placed by LayoutTypeIcons. No script is set on it (the container's frames refuse
-- HookScript, and whether one is shown can be secret: no event says it): the unit frame is looked at again twice a
-- second while it is shown, by one OnUpdate per side for all its unit frames (WarLegendPvP.Spread)
local typeIconFrames = {} -- [parent of the unit frames] = { unit frame, ... }
local function LayoutAgain(pb) if pb:IsVisible() then LayoutTypeIcons(pb) end end
function NA.RegisterTypeIcon(pb, item)
	pb.WLTypeIcons = pb.WLTypeIcons or {}
	pb.WLTypeIcons[#pb.WLTypeIcons + 1] = item
	if pb.WLTypeHooked then return end
	pb.WLTypeHooked = true
	local function again() pb.WLTypeMode = nil; LayoutTypeIcons(pb) end
	if hooksecurefunc then
		-- SetModulePositions anchors the name again from its settings: my shift is gone, apply it anew
		pcall(hooksecurefunc, pb, "SetModulePositions", function() pb.WLNameShift = nil; again() end)
		if pb.Name and pb.Name.SetName then pcall(hooksecurefunc, pb.Name, "SetName", again) end
	end
	local parent = pb:GetParent() or UIParent
	local list = typeIconFrames[parent]
	if not list then
		list = {}
		typeIconFrames[parent] = list
		WarLegendPvP.Spread(parent, 0.5, function() return list end, LayoutAgain)
	end
	list[#list + 1] = pb
end

local function TypeIcon(button, unitFrame, slot, box, max)
	local styles = Enum and Enum.CustomAuraButtonDispelTypeTextureStyle
	local bar = unitFrame.healthBar
	if not (styles and styles.CustomAsset and button.AddDispelTypeTexture and bar) then return end
	-- WarLegend (audit M14): the client makes its buttons by batches (10) but shows at most the group's max: a symbol only
	-- for those, else the secret-visibility branch of LayoutTypeIcons reserved 10 places and pushed the name off the bar
	if max and slot > max then return end
	local size = SymbolSize(unitFrame)
	local holder = CreateFrame("Frame", nil, button) -- child of the aura button: hidden with it
	-- WarLegend: the button is scaled with its box (NA.SetIconSize); the symbol keeps the unit frame's scale, the name's
	-- (LayoutTypeIcons measures both alike)
	if box then
		holder:SetScale(1 / (box.WLScale or 1))
		box.WLHolders[#box.WLHolders + 1] = holder
	end
	holder:SetSize(size, size)
	holder:SetFrameLevel(bar:GetFrameLevel() + 5)
	NA.RegisterTypeIcon(unitFrame, holder) -- its place depends on the name
	local tex = holder:CreateTexture(nil, "OVERLAY")
	tex:SetAllPoints(holder)
	pcall(button.AddDispelTypeTexture, button, tex, {
		style = styles.CustomAsset,
		showWhenHarmful = true,
		showWhenHelpful = false,
		showWithoutDispelType = false,
		customDispelAssetMap = TYPE_ICONS,
	})
end

local function HealthBarColor(button, unitFrame)
	local bar = unitFrame.healthBar
	local fill = bar and bar.GetStatusBarTexture and bar:GetStatusBarTexture()
	if not fill then return end
	-- on a frame of the aura button, as the type symbol below it: AddDispelTypeTexture refuses a texture that is not a
	-- descendant of its button (a texture of the bar was refused inside the pcall: the tint never showed). The frame
	-- is hidden with the aura button and sits at the bar's level, over the fill
	local holder = CreateFrame("Frame", nil, button)
	holder:SetAllPoints(fill)
	holder:SetFrameLevel(bar:GetFrameLevel())
	local tint = holder:CreateTexture(nil, "ARTWORK", nil, 7)
	tint:SetAllPoints(holder)
	AddDispelTexture(button, tint, fill:GetTexture())
end

local function InitButton(button, group, glowParent)
	-- WarLegend: made once, at one size. The client keeps its frames for good and refuses addon calls on them while
	-- auras are secret: the size of the frame's layout comes from the box they hang in (NA.SetIconSize)
	button:SetSize(BASE, BASE)
	-- black square, then the dispel colored square, the icon 1 px inside: a clean 1 px border
	Square(button, -8, 0, 0, 0)
	if group.dispelBorder then AddDispelTexture(button, Square(button, -7)) end
	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	Try(button, "SetIcon", icon)
	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetPoint("TOPLEFT", 1, -1)
	cooldown:SetPoint("BOTTOMRIGHT", -1, 1)
	cooldown:SetReverse(true)
	cooldown:SetDrawEdge(false)
	cooldown:SetDrawBling(false)
	Try(cooldown, "SetSwipeColor", 0, 0, 0, 0.6)
	cooldown:SetHideCountdownNumbers(not group.timer)
	Try(cooldown, "SetMinimumCountdownDuration", 0)
	Try(cooldown, "SetUsingParentLevel", true)
	Try(button, "SetDurationCooldown", cooldown)
	local count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1, 0)
	Try(button, "SetApplicationCount", count)
	if group.frameGlow and glowParent then
		HealthBarColor(button, glowParent)
		group.made = (group.made or 0) + 1 -- the client makes the buttons of a group in their display order
		TypeIcon(button, glowParent, group.made, group.box, group.max or 4)
	end
	if Try(button, "SetMouseMotionEnabled", false) == nil then button:EnableMouse(false) end
end

-- groups: { { key, filter, max, timer, dispelBorder, frameGlow }, ... } shown left to right
-- (right to left with growLeft, the container then hangs on the right side of parent)
-- glowParent: the frame a "frameGlow" group colors (the unit frame)
-- returns the container and its box: a frame of ours between parent and the container, scaled to the icon size wanted
function NA.Create(parent, groups, glowParent, growLeft)
	if not NA.Available() then return nil end
	local side = growLeft and "RIGHT" or "LEFT"
	local box = CreateFrame("Frame", nil, parent)
	box:SetSize(1, 1)
	box:SetPoint(side, parent, side)
	box.WLHolders = {}
	local ok, container = pcall(CreateFrame, "AuraContainer", nil, box, "CustomAuraContainerTemplate")
	if not ok or not container then box:Hide(); return nil end
	Try(container, "SetSize", 1, 1)
	Try(container, "SetPoint", side, box, side)
	if AnchorUtil and AnchorUtil.FlowLayoutAxis and AnchorUtil.FlowDirection then
		local dir = growLeft and AnchorUtil.FlowDirection.Left or AnchorUtil.FlowDirection.Right
		Try(container, "SetFlowLayoutAxis", AnchorUtil.FlowLayoutAxis.Horizontal)
		Try(container, "SetFlowLayoutAnchorPoint", side)
		Try(container, "SetFlowLayoutGrowthDirection", dir or AnchorUtil.FlowDirection.Right, AnchorUtil.FlowDirection.Down)
		Try(container, "SetFlowLayoutPadding", 0, 0, 0, 0)
	end
	for _, g in ipairs(groups) do
		g.box = box
		local added = pcall(container.AddAuraGroup, container, g.key, g.filter, {
			maxFrameCount = 0,
			sortMethod = AuraContainerSortMethod.ExpirationOnly,
			sortDirection = AuraContainerSortDirection.Reverse,
			layout = { elementSpacing = 2, lineSpacing = 2 },
			initializeFrame = function(button) InitButton(button, g, glowParent) end,
		})
		if added then Try(container, "SetAuraGroupMaxFrameCount", g.key, g.max or 4) end
	end
	Try(container, "SetEnabled", false)
	Try(container, "Hide")
	return container, box
end

-- WarLegend: shows the icons of a box (NA.Create) size units high, in the units of the box's parent (the layout of the
-- unit frame changes with the number of players: 47, 28 or 22 high)
function NA.SetIconSize(box, size)
	if not (box and size and size > 0) then return end
	local s = size / BASE
	if box.WLScale == s then return end
	box.WLScale = s
	box:SetScale(s)
	for _, holder in ipairs(box.WLHolders) do pcall(holder.SetScale, holder, 1 / s) end
end

-- unit nil: hidden
function NA.SetUnit(container, unit)
	if not container then return end
	if unit and UnitExists(unit) then
		Try(container, "SetUnit", unit)
		-- Show / Hide under pcall too: showing the game's aura container runs its own update (it reads the aura
		-- list), whose error would otherwise come out of here, for up to 80 frames
		Try(container, "SetEnabled", true)
		Try(container, "Show")
		Try(container, "UpdateAllAuras")
	else
		Try(container, "SetEnabled", false)
		Try(container, "Hide")
	end
end
