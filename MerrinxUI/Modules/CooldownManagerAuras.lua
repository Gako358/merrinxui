local addonName, ns = ...
local L = ns.CooldownManagerLogic

local Auras = {}
ns.CooldownManagerAuras = Auras

Auras.errors = {}

local containers = {}
local containerState = {}
local initializedButtons = {}
local enchantLabels = {}
local flowSupport

local function isSecretValue(value)
	return type(issecretvalue) == "function" and issecretvalue(value)
end

local function aurasAreSecret()
	return type(C_Secrets) == "table"
		and type(C_Secrets.ShouldAurasBeSecret) == "function"
		and C_Secrets.ShouldAurasBeSecret() == true
end

local function enchantEnum(slotInfo)
	if type(AuraContainerItemEnchantmentSlot) ~= "table" then
		return nil
	end
	return AuraContainerItemEnchantmentSlot[slotInfo.enumName]
end

local function flowAxis(axis)
	if type(AnchorUtil) ~= "table" or type(AnchorUtil.FlowLayoutAxis) ~= "table" then
		return nil
	end
	if axis == "VERTICAL" then
		return AnchorUtil.FlowLayoutAxis.Vertical
	end
	return AnchorUtil.FlowLayoutAxis.Horizontal
end

local function flowDirection(direction)
	if type(AnchorUtil) ~= "table" or type(AnchorUtil.FlowDirection) ~= "table" then
		return nil
	end
	if direction == "LEFT" then
		return AnchorUtil.FlowDirection.Left
	end
	if direction == "UP" then
		return AnchorUtil.FlowDirection.Up
	end
	if direction == "DOWN" then
		return AnchorUtil.FlowDirection.Down
	end
	return AnchorUtil.FlowDirection.Right
end

local DEFAULT_FONT_SIZE = 12

local function setInitialFont(fs, barKey, sizeOffset)
	local style = containerState[barKey] and containerState[barKey].style or {}
	local size = math.max(8, (style.fontSize or DEFAULT_FONT_SIZE) - sizeOffset)
	ns.Media:SetFont(fs, style.font, size, "OUTLINE")
end

local function withCombatDeferral(key, fn)
	if InCombatLockdown() then
		ns.Combat:Run(key, fn)
		return
	end
	fn()
end

local function applyButtonStyle(button, style, iconSize)
	if not button or button:IsForbidden() then
		return
	end

	if iconSize then
		button:SetSize(iconSize, iconSize)
	end

	if type(style) ~= "table" then
		return
	end

	local cooldown = initializedButtons[button] and initializedButtons[button].cooldown
	if cooldown and type(style.showCountdown) == "boolean" then
		cooldown:SetHideCountdownNumbers(not style.showCountdown)
	end

	if style.font and style.fontSize then
		local countdown = cooldown and cooldown:GetCountdownFontString()
		if countdown then
			ns.Media:SetFont(countdown, style.font, math.max(8, style.fontSize - 2), "OUTLINE")
		end

		local count = initializedButtons[button] and initializedButtons[button].count
		if count then
			ns.Media:SetFont(count, style.font, style.fontSize, "OUTLINE")
		end
	end
end

local function applyContainerStyle(barKey)
	local container = containers[barKey]
	local state = containerState[barKey]
	if not container or not state then
		return
	end

	for i = 1, container:GetAuraGroupFrameCount(L.BUFF_GROUP) do
		applyButtonStyle(container:GetAuraGroupFrame(L.BUFF_GROUP, i), state.style, state.iconSize)
	end

	for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
		local slot = enchantEnum(slotInfo)
		if slot ~= nil then
			applyButtonStyle(container:GetItemEnchantmentFrame(slot), state.style, state.iconSize)
		end

		local label = enchantLabels[barKey] and enchantLabels[barKey][slotInfo.key]
		if label and not label:IsForbidden() and state.style and state.style.font and state.style.fontSize then
			ns.Media:SetFont(label, state.style.font, math.max(8, state.style.fontSize - 2), "OUTLINE")
		end
	end
end

local function queueContainerStyle(barKey)
	if aurasAreSecret() then
		ns.Combat:Run("CooldownManager:AuraSize:" .. barKey, function()
			if aurasAreSecret() then
				return
			end
			applyContainerStyle(barKey)
		end)
	else
		applyContainerStyle(barKey)
	end
end

local function initializeButton(barKey, button)
	if initializedButtons[button] then
		return
	end

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetAllPoints(button)
	background:SetColorTexture(0, 0, 0, 1)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	button:SetIcon(icon)

	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetAllPoints(button)
	button:SetDurationCooldown(cooldown)

	local overlay = CreateFrame("Frame", nil, button)
	overlay:SetAllPoints(button)
	overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)

	local count = overlay:CreateFontString(nil, "OVERLAY")
	count:SetPoint("BOTTOMRIGHT", button)
	count:SetWordWrap(false)
	setInitialFont(count, barKey, 0)
	button:SetApplicationCount(count)

	initializedButtons[button] = {
		cooldown = cooldown,
		count = count,
	}

	queueContainerStyle(barKey)
end

function Auras.Get(barKey)
	return containers[barKey]
end

function Auras.SupportsEnchants()
	return type(C_PaperDollInfo) == "table"
		and type(C_PaperDollInfo.GetTemporaryEnchantmentInfo) == "function"
		and type(AuraContainerItemEnchantmentSlot) == "table"
		and type(CustomAuraContainerItemEnchantmentPlacement) == "table"
end

function Auras.SupportsFlow()
	if flowSupport ~= nil then
		return flowSupport
	end

	local hasAnchorEnums = type(AnchorUtil) == "table"
		and type(AnchorUtil.FlowDirection) == "table"
		and type(AnchorUtil.FlowLayoutAxis) == "table"

	if not hasAnchorEnums then
		flowSupport = false
		return false
	end

	local _, container = next(containers)
	if container then
		flowSupport = type(container.SetFlowLayoutGrowthDirection) == "function"
		return flowSupport
	end

	return true
end

function Auras.Create(barKey, parent)
	if containers[barKey] then
		Auras.errors[barKey] = nil
		return containers[barKey]
	end

	local ok, containerOrError = pcall(function()
		local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
		container:SetPoint("CENTER", parent, "CENTER")
		container:SetSize(1, 1)

		local defaultBar = L.DEFAULT_BARS and L.DEFAULT_BARS.buffs or {}
		local iconSize = defaultBar.iconSize or 32
		local spacing = defaultBar.spacing or 2
		container:AddAuraGroup(L.BUFF_GROUP, "HELPFUL", {
			maxFrameCount = defaultBar.maxIcons or 8,
			initializeFrame = function(button)
				initializeButton(barKey, button)
			end,
			candidateFilters = { includeSpellIDs = {} },
			layout = {
				elementWidth = iconSize,
				elementHeight = iconSize,
				elementSpacing = spacing,
			},
		})

		enchantLabels[barKey] = {}
		if Auras.SupportsEnchants() then
			for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
				local slot = enchantEnum(slotInfo)
				if slot ~= nil then
					local frame = container:AddItemEnchantment(slot, {
						initializeFrame = function(button)
							initializeButton(barKey, button)
						end,
						hidePermanent = true,
					})
					local label = frame:CreateFontString(nil, "OVERLAY")
					label:SetPoint("TOP", frame, "BOTTOM", 0, -1)
					label:SetWordWrap(false)
					setInitialFont(label, barKey, 2)
					enchantLabels[barKey][slotInfo.key] = label
				end
			end

			container:SetItemEnchantmentLayout({
				placement = CustomAuraContainerItemEnchantmentPlacement.BeforeAuraGroups,
				elementWidth = iconSize,
				elementHeight = iconSize,
				elementSpacing = spacing,
			})
		end

		containerState[barKey] = {
			parent = parent,
			iconSize = iconSize,
			style = nil,
		}
		containers[barKey] = container
		Auras.errors[barKey] = nil

		if flowSupport == nil then
			flowSupport = type(container.SetFlowLayoutGrowthDirection) == "function"
		end

		return container
	end)

	if not ok then
		local message = tostring(containerOrError)
		Auras.errors[barKey] = message
		return nil, message
	end

	return containerOrError
end

function Auras.Configure(barKey, config)
	local container = containers[barKey]
	if not container or type(config) ~= "table" then
		return
	end

	local function runConfig()
		local bar = config.bar or {}
		local flow = L.FlowConfig(bar)
		local spellIds = type(config.spellIds) == "table" and config.spellIds or {}
		local count = tonumber(config.count) or 0
		local iconSize = bar.iconSize or flow.size
		local spacing = bar.spacing or flow.spacing
		containerState[barKey] = {
			parent = container:GetParent(),
			iconSize = iconSize,
			style = config.style,
		}

		container:SetAuraGroupFilterString(L.BUFF_GROUP, L.BuffFilter(bar))
		container:SetAuraGroupMaxFrameCount(L.BUFF_GROUP, bar.maxIcons)
		container:SetAuraGroupCandidateFilters(L.BUFF_GROUP, { includeSpellIDs = spellIds })
		local enabled = count > 0
		if enabled and next(spellIds) == nil then
			enabled = false
		end
		container:SetAuraGroupEnabled(L.BUFF_GROUP, enabled)
		container:SetAuraGroupLayout(L.BUFF_GROUP, {
			elementWidth = iconSize,
			elementHeight = iconSize,
			elementSpacing = spacing,
		})

		if Auras.SupportsEnchants() then
			container:SetItemEnchantmentLayout({
				placement = CustomAuraContainerItemEnchantmentPlacement.BeforeAuraGroups,
				elementWidth = iconSize,
				elementHeight = iconSize,
				elementSpacing = spacing,
			})
		end

		if Auras.SupportsFlow() and flow then
			local axis = flowAxis(flow.axis)
			if axis ~= nil then
				container:SetFlowLayoutAxis(axis)
			end
			container:SetFlowLayoutAnchorPoint(flow.anchorPoint)
			container:SetFlowLayoutGrowthDirection(flowDirection(bar.growX), flowDirection(bar.growY))
			container:SetFlowLayoutMaximumLineSize(flow.lineSize)
			container:ClearAllPoints()
			container:SetPoint(flow.anchorPoint, container:GetParent(), flow.anchorPoint, 0, 0)
		end

		queueContainerStyle(barKey)
		Auras.UpdateEnchants(barKey, config.enchants)
	end

	withCombatDeferral("CooldownManager:AuraConfig:" .. barKey, runConfig)
end

function Auras.UpdateEnchants(barKey, enchants)
	local container = containers[barKey]
	if not container or not Auras.SupportsEnchants() then
		return
	end

	local function runUpdate()
		local secret = aurasAreSecret()
		for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
			local slot = enchantEnum(slotInfo)
			if slot ~= nil then
				local cfg = (type(enchants) == "table" and enchants[slotInfo.key]) or { enabled = false, filters = {} }
				local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slotInfo.invSlot)
				local shown = L.EnchantSlotShown(cfg, info, issecretvalue)
				if shown ~= nil then
					container:SetItemEnchantmentEnabled(slot, shown)
				end

				local enchantID = type(info) == "table" and info.enchantID or nil
				local label = enchantLabels[barKey] and enchantLabels[barKey][slotInfo.key]
				if label and not secret and not label:IsForbidden() then
					label:SetText(L.EnchantLabel(cfg, enchantID, issecretvalue))
				end
			end
		end
	end

	withCombatDeferral("CooldownManager:Enchants:" .. barKey, runUpdate)
end

function Auras.SetActive(barKey, active)
	local container = containers[barKey]
	if not container then
		return
	end

	withCombatDeferral("CooldownManager:AuraShow:" .. barKey, function()
		if active then
			container:SetUnit("player")
			container:Show()
			container:UpdateAllAuras()
		else
			container:Hide()
		end
	end)
end

function Auras.Refresh(barKey)
	local container = containers[barKey]
	if container and container:IsShown() then
		container:UpdateAllAuras()
	end
end

function Auras.ShownCount(barKey)
	local container = containers[barKey]
	if not container or aurasAreSecret() then
		return nil
	end

	local count = 0
	for i = 1, container:GetAuraGroupFrameCount(L.BUFF_GROUP) do
		local frame = container:GetAuraGroupFrame(L.BUFF_GROUP, i)
		if frame then
			if frame:IsForbidden() then
				return nil
			end
			if frame:IsShown() then
				count = count + 1
			end
		end
	end

	if Auras.SupportsEnchants() then
		for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
			local slot = enchantEnum(slotInfo)
			if slot ~= nil then
				local frame = container:GetItemEnchantmentFrame(slot)
				if frame then
					if frame:IsForbidden() then
						return nil
					end
					if frame:IsShown() then
						count = count + 1
					end
				end
			end
		end
	end

	return count
end

function Auras.PlayerHasAny(spellIds, onlyMine)
	if aurasAreSecret() then
		return nil
	end

	for _, id in ipairs(spellIds) do
		local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, id)
		if not ok or isSecretValue(aura) then
			return nil
		end

		if type(aura) == "table" then
			if not onlyMine then
				return true
			end

			local mine = aura.isFromPlayerOrPlayerPet
			if isSecretValue(mine) then
				return nil
			end
			if mine == true then
				return true
			end
		end
	end

	return false
end

function Auras.CurrentEnchants()
	local result = {}
	for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
		if not Auras.SupportsEnchants() then
			result[slotInfo.key] = false
		else
			local info = C_PaperDollInfo.GetTemporaryEnchantmentInfo(slotInfo.invSlot)
			if type(info) ~= "table" then
				result[slotInfo.key] = false
			else
				local secret = false
				local entry = { secret = false }

				if isSecretValue(info.enchantID) then
					secret = true
				elseif type(info.enchantID) == "number" then
					entry.enchantID = info.enchantID
				end

				if isSecretValue(info.remainingTimeMs) then
					secret = true
				elseif type(info.remainingTimeMs) == "number" then
					entry.remainingSeconds = info.remainingTimeMs / 1000
				end

				if isSecretValue(info.chargesRemaining) then
					secret = true
				elseif type(info.chargesRemaining) == "number" then
					entry.charges = info.chargesRemaining
				end

				entry.secret = secret
				result[slotInfo.key] = entry
			end
		end
	end
	return result
end

local function apiSupport()
	local missing = {}
	if type(CreateFrame) ~= "function" then
		missing[#missing + 1] = "CreateFrame"
	end
	if flowSupport == false then
		missing[#missing + 1] = "flow methods"
	end
	if not Auras.SupportsEnchants() then
		missing[#missing + 1] = "enchant APIs"
	end
	return missing
end

local function enchantSummary()
	local values = Auras.CurrentEnchants()
	local parts = {}
	for _, slotInfo in ipairs(L.ENCHANT_SLOTS) do
		local info = values[slotInfo.key]
		if info == false then
			parts[#parts + 1] = slotInfo.key .. "=none"
		elseif info.secret then
			parts[#parts + 1] = slotInfo.key .. "=hidden"
		else
			parts[#parts + 1] = slotInfo.key .. "=" .. tostring(info.enchantID or "none")
		end
	end
	return table.concat(parts, ", ")
end

ns.Debug:RegisterChecks("CooldownManager", function()
	local checks = {
		{
			name = "auras apis",
			run = function()
				local missing = apiSupport()
				if #missing == 0 then
					return "PASS", "AuraContainer", "enchants"
				end
				return "INFO", unpack(missing)
			end,
		},
		{
			name = "auras enchants",
			run = function()
				return "INFO", enchantSummary()
			end,
		},
		{
			name = "auras flow",
			run = function()
				return "INFO", Auras.SupportsFlow()
			end,
		},
	}

	local keys = {}
	for key in pairs(containers) do
		keys[#keys + 1] = key
	end
	for key in pairs(Auras.errors) do
		if containers[key] == nil then
			keys[#keys + 1] = key
		end
	end
	table.sort(keys)

	for _, key in ipairs(keys) do
		checks[#checks + 1] = {
			name = "auras container " .. key,
			run = function()
				local err = Auras.errors[key]
				local container = containers[key]
				if err then
					return "FAIL", err
				end
				if not container then
					return "INFO", "not created"
				end
				return "PASS", container:IsShown() and "shown" or "hidden"
			end,
		}
	end

	return checks
end)
