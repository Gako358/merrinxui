local addonName, ns = ...

local L = ns.RaidFrameLogic
local UFL = ns.UnitFrameLogic
local NL = ns.NameplateLogic

local Buttons = {}
ns.RaidFrameButtons = Buttons

local GROUP_EVENTS = {
	"GROUP_ROSTER_UPDATE",
	"PARTY_LEADER_CHANGED",
	"PLAYER_ROLES_ASSIGNED",
	"RAID_TARGET_UPDATE",
	"READY_CHECK",
	"READY_CHECK_CONFIRM",
	"READY_CHECK_FINISHED",
	"PLAYER_ENTERING_WORLD",
}

local UNIT_EVENTS = {
	"UNIT_HEALTH",
	"UNIT_MAXHEALTH",
	"UNIT_POWER_UPDATE",
	"UNIT_MAXPOWER",
	"UNIT_DISPLAYPOWER",
	"UNIT_NAME_UPDATE",
	"UNIT_CONNECTION",
	"UNIT_FLAGS",
	"UNIT_HEAL_PREDICTION",
	"UNIT_ABSORB_AMOUNT_CHANGED",
	"UNIT_THREAT_SITUATION_UPDATE",
	"INCOMING_RESURRECT_CHANGED",
}

local POWER_EVENTS = {
	UNIT_POWER_UPDATE = true,
	UNIT_MAXPOWER = true,
	UNIT_DISPLAYPOWER = true,
}

local TEXTURE = "Interface\\Buttons\\WHITE8X8"
local HEAL_COLOR = { 0.2, 0.9, 0.3, 0.5 }
local ABSORB_COLOR = { 0.85, 0.95, 1, 0.5 }
local RANGE_TICKER_INTERVAL = 0.25
local READY_ICON_HOLD = 5

local tracked = setmetatable({}, { __mode = "k" })
local eventFrame, rangeTicker

local function isSecret(v)
	return issecretvalue(v) == true
end

local function Plain(v)
	if issecretvalue(v) then
		return nil
	end
	return v
end

local function profile()
	return ns.addon:GetModule("RaidFrames").db.profile
end

local function Content(button)
	return button and button.content or nil
end

local function ApplyBorderColor(content, r, g, b)
	if not content then
		return
	end
	for _, edge in ipairs(content.borderEdges) do
		edge:SetColorTexture(r, g, b)
	end
end

local function createEdges(parent, thickness, inset, layer)
	local top = parent:CreateTexture(nil, layer)
	top:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
	top:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
	top:SetHeight(thickness)

	local bottom = parent:CreateTexture(nil, layer)
	bottom:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
	bottom:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
	bottom:SetHeight(thickness)

	local left = parent:CreateTexture(nil, layer)
	left:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, -inset)
	left:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", inset, inset)
	left:SetWidth(thickness)

	local right = parent:CreateTexture(nil, layer)
	right:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, -inset)
	right:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -inset, inset)
	right:SetWidth(thickness)

	return { top, bottom, left, right }
end

local function paintAggro(content, status)
	local r, g, b
	if content.aggroEnabled then
		r, g, b = L.AggroColor(status, content.aggroMinLevel, profile().aggroColors)
	end
	local level = r and status or false
	if level == content.aggroLevel then
		return
	end
	content.aggroLevel = level
	local lit = level ~= false
	local showBorder, showTint, showGlow = L.AggroStyleFlags(content.aggroStyle)

	for _, edge in ipairs(content.aggroEdges) do
		if r then
			edge:SetColorTexture(r, g, b)
		end
		edge:SetShown(lit and showBorder)
	end

	if r then
		content.aggroTint:SetColorTexture(r, g, b, (content.aggroTintAlpha or 0) / 100)
	end
	content.aggroTint:SetShown(lit and showTint)

	for _, edge in ipairs(content.aggroGlow) do
		if r then
			edge:SetVertexColor(r, g, b, (content.aggroGlowAlpha or 0) / 100)
		end
		edge:SetShown(lit and showGlow)
	end
end

-- UnitThreatSituation(unit) with no second argument reports the unit's own
-- aggro state against its current target, matching Blizzard's raid frames.
local function updateAggro(button)
	local content = Content(button)
	if not content then
		return
	end
	local status
	if content.aggroEnabled and content.unit then
		status = Plain(UnitThreatSituation(content.unit))
	end
	paintAggro(content, status)
end

function Buttons.Content(button)
	return Content(button)
end

function Buttons.Tracked()
	return tracked
end

function Buttons.Init(button, isPreview)
	if button.content then
		return
	end

	local content = CreateFrame("Frame", nil, button)
	content:SetFrameLevel(button:GetFrameLevel() + 1)
	content:SetAllPoints(button)
	button.content = content

	content.bg = content:CreateTexture(nil, "BACKGROUND")
	content.bg:SetAllPoints(content)

	content.borderEdges = createEdges(content, L.BORDER, 0, "BORDER")

	content.health = CreateFrame("StatusBar", nil, content)
	-- A StatusBar has no fill texture until one is set, so GetStatusBarTexture
	-- below would return nil and the heal bar would anchor off the bar's end.
	content.health:SetStatusBarTexture(TEXTURE)
	content.health:SetMinMaxValues(0, 1)
	content.health:SetClipsChildren(true)
	content.health.bg = content.health:CreateTexture(nil, "BACKGROUND")
	content.health.bg:SetAllPoints()

	-- The heal bar starts where the health fill ends; clipping cuts overheal
	-- without arithmetic on possibly secret health values (UnitFrames technique).
	local fill = content.health:GetStatusBarTexture()
	content.heal = CreateFrame("StatusBar", nil, content.health)
	content.heal:SetMinMaxValues(0, 1)
	content.heal:SetPoint("TOPLEFT", fill, "TOPRIGHT", 0, 0)
	content.heal:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT", 0, 0)
	content.heal:Hide()
	content.absorb = CreateFrame("StatusBar", nil, content.health)
	content.absorb:SetMinMaxValues(0, 1)
	content.absorb:SetReverseFill(true)
	content.absorb:SetAllPoints(content.health)
	content.absorb:Hide()

	content.power = CreateFrame("StatusBar", nil, content)
	content.power:SetMinMaxValues(0, 1)
	content.power.bg = content.power:CreateTexture(nil, "BACKGROUND")
	content.power.bg:SetAllPoints()
	content.power:Hide()

	local aggro = CreateFrame("Frame", nil, content)
	aggro:SetFrameLevel(content:GetFrameLevel() + 2)
	aggro:SetAllPoints(content)
	content.aggroEdges = createEdges(aggro, 1, 0, "OVERLAY")
	for _, edge in ipairs(content.aggroEdges) do
		edge:Hide()
	end
	content.aggroGlow = createEdges(aggro, 1, L.BORDER, "ARTWORK")
	for i, edge in ipairs(content.aggroGlow) do
		edge:SetTexture(ns.Media:Icon("glow"))
		edge:SetTexCoord(unpack(L.AGGRO_GLOW_COORDS[i]))
		edge:SetBlendMode("BLEND")
		edge:Hide()
	end
	content.aggroTint = content.health:CreateTexture(nil, "OVERLAY", nil, -1)
	content.aggroTint:SetAllPoints(content.health)
	content.aggroTint:Hide()

	content.role = content:CreateTexture(nil, "ARTWORK")
	content.role:SetTexture(L.ROLE_TEXTURE)
	content.role:SetPoint("TOPLEFT", content, "TOPLEFT", 2, -2)
	content.role:SetSize(12, 12)
	content.role:Hide()

	content.leader = content:CreateTexture(nil, "ARTWORK")
	content.leader:SetPoint("TOPLEFT", content, "TOPLEFT", 14, -2)
	content.leader:SetSize(10, 10)
	content.leader:Hide()

	content.marker = content:CreateTexture(nil, "ARTWORK")
	content.marker:SetPoint("TOP", content, "TOP", 0, -1)
	content.marker:SetSize(12, 12)
	content.marker:Hide()

	local dispel = CreateFrame("Frame", nil, content)
	dispel:SetFrameLevel(content:GetFrameLevel() + 4)
	dispel:SetAllPoints(content)
	content.dispelEdges = createEdges(dispel, L.DISPEL_THICKNESS, L.BORDER, "ARTWORK")
	for _, edge in ipairs(content.dispelEdges) do
		edge:Hide()
	end

	content.dispelTint = content.health:CreateTexture(nil, "OVERLAY")
	content.dispelTint:SetAllPoints(content.health)
	content.dispelTint:Hide()

	local text = CreateFrame("Frame", nil, content)
	text:SetFrameLevel(content:GetFrameLevel() + 5)
	text:SetAllPoints(content)

	content.name = text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	content.name:SetJustifyH("CENTER")
	content.name:SetWordWrap(false)
	content.name:SetShadowOffset(1, -1)
	content.name:SetPoint("CENTER", content.health, "CENTER", 0, 0)

	content.status = text:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	content.status:SetJustifyH("CENTER")
	content.status:SetWordWrap(false)
	content.status:SetShadowOffset(1, -1)
	content.status:SetPoint("TOP", content.name, "BOTTOM", 0, -8)
	content.status:Hide()

	local icons = CreateFrame("Frame", nil, content)
	icons:SetFrameLevel(content:GetFrameLevel() + 6)
	icons:SetAllPoints(content)

	content.ready = icons:CreateTexture(nil, "OVERLAY")
	content.ready:SetPoint("CENTER", content, "CENTER", 0, 0)
	content.ready:SetSize(16, 16)
	content.ready:Hide()

	content.rez = icons:CreateTexture(nil, "OVERLAY")
	content.rez:SetTexture(L.REZ_TEXTURE)
	content.rez:SetPoint("CENTER", content, "CENTER", 0, 0)
	content.rez:SetSize(20, 20)
	content.rez:Hide()

	ApplyBorderColor(content, 0, 0, 0)

	if not isPreview then
		local helper = CreateFrame("Frame", nil, content)
		content.helper = helper
		helper:SetScript("OnEvent", function(_, event)
			if not button:IsVisible() then
				return
			end
			if POWER_EVENTS[event] then
				Buttons.UpdatePower(button)
			else
				Buttons.Update(button)
			end
		end)
		button:HookScript("OnShow", function()
			Buttons.Update(button)
		end)
		tracked[button] = true

		button:HookScript("OnEnter", function()
			local p = profile()
			if not p.unitTooltip or not content.unit then
				return
			end
			if p.tooltipHideInCombat and InCombatLockdown() then
				return
			end
			GameTooltip_SetDefaultAnchor(GameTooltip, button)
			GameTooltip:SetUnit(content.unit)
			GameTooltip:Show()
		end)
		button:HookScript("OnLeave", function()
			if GameTooltip:IsOwned(button) then
				GameTooltip:Hide()
			end
		end)
	end
end

function Buttons.ApplyStyle(button, layoutKey)
	local content = Content(button)
	if not content then
		return
	end
	local p = profile()
	local cfg = p.layouts[layoutKey]
	if not cfg then
		return
	end

	content.bg:SetColorTexture(0.06, 0.06, 0.06, p.bgOpacity / 100)

	local texture = ns.Media:Fetch("statusbar", p.barTexture)
	content.health:SetStatusBarTexture(texture)
	content.heal:SetStatusBarTexture(texture)
	content.absorb:SetStatusBarTexture(texture)
	content.power:SetStatusBarTexture(texture)
	content.health.bg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
	content.power.bg:SetColorTexture(0.1, 0.1, 0.1, 0.8)
	content.heal:SetStatusBarColor(unpack(HEAL_COLOR))
	content.absorb:SetStatusBarColor(unpack(ABSORB_COLOR))

	local healthHeight, powerHeight = L.BarHeights(cfg.height, cfg.power, cfg.powerHeight)

	content.health:ClearAllPoints()
	content.health:SetPoint("TOPLEFT", content, "TOPLEFT", L.BORDER, -L.BORDER)
	content.health:SetPoint("TOPRIGHT", content, "TOPRIGHT", -L.BORDER, -L.BORDER)
	content.health:SetHeight(math.max(1, healthHeight))
	content.heal:SetWidth(math.max(1, cfg.width - 2 * L.BORDER))

	content.power:ClearAllPoints()
	content.power:SetPoint("TOPLEFT", content.health, "BOTTOMLEFT", 0, -1)
	content.power:SetPoint("TOPRIGHT", content.health, "BOTTOMRIGHT", 0, -1)
	content.power:SetHeight(math.max(0, powerHeight))
	content.power:SetShown(cfg.power == true and powerHeight > 0)

	content.healEnabled = p.incomingHeals
	content.absorbEnabled = p.absorbs
	content.aggroEnabled = p.aggro
	content.aggroStyle = p.aggroStyle
	content.aggroMinLevel = p.aggroMinLevel
	content.aggroTintAlpha = p.aggroTintAlpha
	content.aggroGlowAlpha = p.aggroGlowAlpha
	content.roleEnabled = p.roleIcon
	content.leaderEnabled = p.leaderIcon
	content.markerEnabled = p.raidMarker
	content.readyEnabled = p.readyCheck
	content.rezEnabled = p.resurrect

	local thickness = p.auras.dispelThickness
	content.dispelEdges[1]:SetHeight(thickness)
	content.dispelEdges[2]:SetHeight(thickness)
	content.dispelEdges[3]:SetWidth(thickness)
	content.dispelEdges[4]:SetWidth(thickness)
	content.dispelStyle = p.auras.dispelStyle
	content.dispelTintAlpha = p.auras.dispelTintAlpha

	content.aggroEdges[1]:SetHeight(p.aggroThickness)
	content.aggroEdges[2]:SetHeight(p.aggroThickness)
	content.aggroEdges[3]:SetWidth(p.aggroThickness)
	content.aggroEdges[4]:SetWidth(p.aggroThickness)
	content.aggroGlow[1]:SetHeight(p.aggroGlowSize)
	content.aggroGlow[2]:SetHeight(p.aggroGlowSize)
	content.aggroGlow[3]:SetWidth(p.aggroGlowSize)
	content.aggroGlow[4]:SetWidth(p.aggroGlowSize)
	content.aggroLevel = nil

	ns.Media:SetFont(content.name, p.font, p.fontSize, "")
	content.name:SetShadowOffset(1, -1)
	ns.Media:SetFont(content.status, p.font, p.fontSize, "")
	content.status:SetShadowOffset(1, -1)
end

function Buttons.SetUnit(button, unit)
	local content = Content(button)
	if not content then
		return
	end
	content.unit = unit
	local helper = content.helper
	if helper then
		helper:UnregisterAllEvents()
		if unit then
			for _, event in ipairs(UNIT_EVENTS) do
				helper:RegisterUnitEvent(event, unit)
			end
		end
	end
	Buttons.Update(button)
end

function Buttons.Update(button)
	local content = Content(button)
	if not content then
		return
	end
	local unit = content.unit

	if not unit then
		content.name:Hide()
		content.status:Hide()
		content.health:SetMinMaxValues(0, 1)
		content.health:SetValue(0)
		content.health:SetStatusBarColor(L.DEFAULT_HEALTH[1], L.DEFAULT_HEALTH[2], L.DEFAULT_HEALTH[3])
		content.heal:Hide()
		content.absorb:Hide()
		content.power:SetValue(0)
		ApplyBorderColor(content, 0, 0, 0)
		paintAggro(content, nil)
		Buttons.UpdateGroup(button)
		Buttons.UpdateRange(button)
		return
	end

	local p = profile()
	content.name:Show()

	local connected = Plain(UnitIsConnected(unit))
	local dead = Plain(UnitIsDeadOrGhost(unit))
	local ghost = Plain(UnitIsGhost(unit))
	local status = L.StatusText(connected, dead, ghost)

	local classFile = Plain(select(2, UnitClass(unit)))
	local r, g, b = L.HealthColor(classFile, p.classColor, status, RAID_CLASS_COLORS)

	local maxHealth = UnitHealthMax(unit)
	content.health:SetMinMaxValues(0, maxHealth)
	content.health:SetValue(UnitHealth(unit))
	content.health:SetStatusBarColor(r, g, b)

	content.name:SetText(UnitName(unit))
	content.status:SetText(status or "")
	content.status:SetShown(status ~= nil)

	if content.healEnabled then
		content.heal:Show()
		content.heal:SetMinMaxValues(0, maxHealth)
		content.heal:SetValue(UFL.Amount(UnitGetIncomingHeals(unit), isSecret))
	else
		content.heal:Hide()
	end

	if content.absorbEnabled then
		content.absorb:Show()
		content.absorb:SetMinMaxValues(0, maxHealth)
		content.absorb:SetValue(UFL.Amount(UnitGetTotalAbsorbs(unit), isSecret))
	else
		content.absorb:Hide()
	end

	Buttons.UpdatePower(button)

	updateAggro(button)
	Buttons.UpdateGroup(button)
	Buttons.UpdateRange(button)
end

function Buttons.UpdatePower(button)
	local content = Content(button)
	if not content or not content.unit or not content.power:IsShown() then
		return
	end
	local unit = content.unit
	content.power:SetMinMaxValues(0, UnitPowerMax(unit))
	content.power:SetValue(UnitPower(unit))
	local token = Plain(select(2, UnitPowerType(unit)))
	content.power:SetStatusBarColor(NL.PowerColor(token))
end

function Buttons.UpdateGroup(button)
	local content = Content(button)
	if not content then
		return
	end
	local unit = content.unit

	if not unit then
		content.role:Hide()
		content.leader:Hide()
		content.marker:Hide()
		content.ready:Hide()
		content.rez:Hide()
		return
	end

	if content.roleEnabled then
		local role = Plain(UnitGroupRolesAssigned(unit))
		local l, rr, t, bb = L.RoleCoords(role)
		if l then
			content.role:SetTexCoord(l, rr, t, bb)
			content.role:Show()
		else
			content.role:Hide()
		end
	else
		content.role:Hide()
	end

	if content.leaderEnabled then
		local isLeader = Plain(UnitIsGroupLeader(unit)) == true
		local isAssist = Plain(UnitIsGroupAssistant(unit)) == true
		local inRaid = Plain(IsInRaid()) == true
		local texture = L.LeaderTexture(isLeader, isAssist, inRaid)
		if texture then
			content.leader:SetTexture(texture)
			content.leader:Show()
		else
			content.leader:Hide()
		end
	else
		content.leader:Hide()
	end

	if content.markerEnabled then
		-- GetRaidTargetIndex is always secret; type() still tells marker from none.
		local index = GetRaidTargetIndex(unit)
		if type(index) ~= "nil" then
			SetRaidTargetIconTexture(content.marker, index)
			content.marker:Show()
		else
			content.marker:Hide()
		end
	else
		content.marker:Hide()
	end

	if content.readyEnabled then
		local status = Plain(GetReadyCheckStatus(unit))
		local texture = status and L.ReadyCheckTexture(status)
		if texture then
			content.ready:SetTexture(texture)
			content.ready:Show()
		else
			content.ready:Hide()
		end
	else
		content.ready:Hide()
	end

	if content.rezEnabled then
		content.rez:SetShown(Plain(UnitHasIncomingResurrection(unit)) == true)
	else
		content.rez:Hide()
	end
end

function Buttons.UpdateRange(button)
	local content = Content(button)
	if not content or not content.unit then
		return
	end
	local p = profile()
	if not p.rangeFade then
		content:SetAlpha(1)
		return
	end
	local alpha = p.rangeAlpha / 100
	local inRange, checked = UnitInRange(content.unit)
	if issecretvalue(inRange) then
		content:SetAlphaFromBoolean(inRange, 1, alpha)
	else
		content:SetAlpha(L.RangeAlpha(inRange, checked, true, alpha))
	end
end

function Buttons.SetDispelColor(button, r, g, b)
	local content = Content(button)
	if not content then
		return
	end
	if r == nil then
		for _, edge in ipairs(content.dispelEdges) do
			edge:Hide()
		end
		content.dispelTint:Hide()
		return
	end

	local style = content.dispelStyle
	local showBorder = style == "border" or style == "both"
	local showTint = style == "tint" or style == "both"

	for _, edge in ipairs(content.dispelEdges) do
		edge:SetColorTexture(r, g, b)
		edge:SetShown(showBorder)
	end

	if showTint then
		content.dispelTint:SetColorTexture(r, g, b, (content.dispelTintAlpha or 0) / 100)
		content.dispelTint:Show()
	else
		content.dispelTint:Hide()
	end
end

function Buttons.ShowSample(frame, sample)
	local content = Content(frame)
	if not content or not sample then
		return
	end
	local p = profile()

	content.name:Show()
	content.name:SetText(sample.name or "")
	content.status:SetText(sample.status or "")
	content.status:SetShown(sample.status ~= nil)

	local r, g, b = L.HealthColor(sample.class, p.classColor, sample.status, RAID_CLASS_COLORS)
	content.health:SetMinMaxValues(0, 1)
	content.health:SetValue(sample.health or 0)
	content.health:SetStatusBarColor(r, g, b)
	content.heal:Hide()
	content.absorb:Hide()

	if content.power:IsShown() then
		content.power:SetMinMaxValues(0, 1)
		content.power:SetValue(sample.power or 0)
		content.power:SetStatusBarColor(NL.PowerColor(nil))
	end

	if content.roleEnabled then
		local l, rr, t, bb = L.RoleCoords(sample.role)
		if l then
			content.role:SetTexCoord(l, rr, t, bb)
			content.role:Show()
		else
			content.role:Hide()
		end
	else
		content.role:Hide()
	end

	if content.leaderEnabled then
		local texture = L.LeaderTexture(sample.leader == true, sample.assist == true, true)
		if texture then
			content.leader:SetTexture(texture)
			content.leader:Show()
		else
			content.leader:Hide()
		end
	else
		content.leader:Hide()
	end

	if content.markerEnabled and sample.marker then
		SetRaidTargetIconTexture(content.marker, sample.marker)
		content.marker:Show()
	else
		content.marker:Hide()
	end

	content.ready:Hide()
	content.rez:Hide()

	paintAggro(content, sample.threat)

	content:SetAlpha(1)
end

local function onGroupEvent(_, event)
	for button in pairs(tracked) do
		Buttons.UpdateGroup(button)
	end
	if event == "READY_CHECK_FINISHED" then
		C_Timer.After(READY_ICON_HOLD, function()
			for button in pairs(tracked) do
				local content = Content(button)
				if content then
					content.ready:Hide()
				end
			end
		end)
	end
end

function Buttons.Start()
	if not eventFrame then
		eventFrame = CreateFrame("Frame")
	end
	eventFrame:SetScript("OnEvent", onGroupEvent)
	for _, event in ipairs(GROUP_EVENTS) do
		eventFrame:RegisterEvent(event)
	end
	if not rangeTicker then
		rangeTicker = C_Timer.NewTicker(RANGE_TICKER_INTERVAL, function()
			for button in pairs(tracked) do
				local content = Content(button)
				if content and content:IsVisible() then
					Buttons.UpdateRange(button)
					updateAggro(button)
				end
			end
		end)
	end
	for button in pairs(tracked) do
		local content = Content(button)
		if content and content.unit then
			Buttons.SetUnit(button, content.unit)
		end
	end
end

function Buttons.Stop()
	if eventFrame then
		eventFrame:UnregisterAllEvents()
	end
	if rangeTicker then
		rangeTicker:Cancel()
		rangeTicker = nil
	end
	for button in pairs(tracked) do
		local content = Content(button)
		if content and content.helper then
			content.helper:UnregisterAllEvents()
		end
	end
end

local function moduleEnabled()
	local m = ns.addon:GetModule("RaidFrames", true)
	return m and m:IsEnabled()
end

ns.Debug:RegisterChecks("RaidFrames", function()
	return {
		{
			name = "buttons decorated",
			run = function()
				if not moduleEnabled() then
					return "SKIP", "module disabled"
				end
				for button in pairs(tracked) do
					if not Content(button) then
						return "FAIL", button:GetName()
					end
				end
				return "PASS"
			end,
		},
		{
			name = "buttons unit events",
			run = function()
				if not moduleEnabled() then
					return "SKIP", "module disabled"
				end
				for button in pairs(tracked) do
					local content = Content(button)
					if content and content.unit and content.helper then
						if not content.helper:IsEventRegistered("UNIT_HEALTH") then
							return "FAIL", button:GetName()
						end
					end
				end
				return "PASS"
			end,
		},
		{
			name = "buttons range",
			run = function()
				if not moduleEnabled() then
					return "SKIP", "module disabled"
				end
				for button in pairs(tracked) do
					local content = Content(button)
					if content and content.unit then
						local inRange = UnitInRange(content.unit)
						if issecretvalue(inRange) then
							return "INFO", "secret"
						end
						return "INFO", type(inRange)
					end
				end
				return "INFO", "nil"
			end,
		},
		{
			name = "buttons threat",
			run = function()
				if not moduleEnabled() then
					return "SKIP", "module disabled"
				end
				for button in pairs(tracked) do
					local content = Content(button)
					if content and content.unit then
						local threat = UnitThreatSituation(content.unit)
						if issecretvalue(threat) then
							return "INFO", "secret"
						end
						return "INFO", type(threat)
					end
				end
				return "INFO", "nil"
			end,
		},
		{
			name = "buttons aggro",
			run = function()
				if not moduleEnabled() then
					return "SKIP", "module disabled"
				end
				local p = profile()
				local lit = 0
				for button in pairs(tracked) do
					local content = Content(button)
					if content and content.aggroLevel then
						lit = lit + 1
					end
				end
				return "INFO",
					"enabled=" .. tostring(p.aggro),
					"style=" .. tostring(p.aggroStyle),
					"min=" .. tostring(p.aggroMinLevel),
					"lit=" .. lit
			end,
		},
	}
end)
