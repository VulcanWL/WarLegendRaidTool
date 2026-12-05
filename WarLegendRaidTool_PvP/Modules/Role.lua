---@type string
local AddonName = ...
---@class Data
local Data = select(2, ...)
---@class WarLegendPvP
local WarLegendPvP = WarLegendPvP
local L = Data.L
local GetTexCoordsForRoleSmallCircle = GetTexCoordsForRoleSmallCircle or function(role)
	if ( role == "TANK" ) then
		return 0, 19/64, 22/64, 41/64;
	elseif ( role == "HEALER" ) then
		return 20/64, 39/64, 1/64, 20/64;
	elseif ( role == "DAMAGER" ) then
		return 20/64, 39/64, 22/64, 41/64;
	else
		error("Unknown role: "..tostring(role));
	end
end

local defaultSettings = {
	Enabled = true,
	Parent = "healthBar",
	Width = 12,
	Height = 12,
	ActivePoints = 1,
	Points = {
		{
			Point = "TOPLEFT",
			RelativeFrame = "healthBar",
			RelativePoint = "TOPLEFT",
			OffsetX = 2,
			OffsetY = -2,
		},
	},
}

local role = WarLegendPvP:NewButtonModule({
	moduleName = "Role",
	localizedModuleName = ROLE,
	defaultSettings = defaultSettings,
	-- WarLegend: on WoW Forever too (no spec data there: the role is PlayerDetails.PlayerRole, read from the
	-- scoreboard and the group, see RoleOfScore / RoleOfUnit in Main.lua)
	enabledInThisExpansion = true,
	attachSettingsToButton = true
})

-- WarLegend: an icon for tanks and healers only (a damage dealer or an unknown role shows nothing). The small role
-- atlases Blizzard's own code uses (PVPMatchTable.lua, CommunitiesUtil.lua) when the client has them, else the old
-- texture file
local ROLE_ATLAS = { TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer" }
local function HasAtlas(atlas)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas) ~= nil
end

function role:AttachToPlayerButton(playerButton)
	playerButton.Role = CreateFrame("Frame", nil, playerButton)
	playerButton.Role.Icon = playerButton.Role:CreateTexture(nil, 'OVERLAY')
	playerButton.Role.Icon:SetAllPoints()

	playerButton.Role.ApplyAllSettings = function(self)
		if not self.config then return end
		local playerDetails = playerButton.PlayerDetails
		local playerRole = playerDetails and playerDetails.PlayerRole
		local atlas = ROLE_ATLAS[playerRole or ""]
		if not atlas then
			self.Icon:Hide() -- (also the icon of the player this button showed before)
			return
		end
		if self.Icon.SetAtlas and HasAtlas(atlas) then
			self.Icon:SetAtlas(atlas)
		else
			self.Icon:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-PORTRAITROLES")
			self.Icon:SetTexCoord(GetTexCoordsForRoleSmallCircle(playerRole))
		end
		self.Icon:Show()
	end

	playerButton.Role.Reset = function(self)
		self.Icon:Hide()
	end
	return playerButton.Role
end