local addonName, ns = ...
local L = ns.RaidFrameLogic
local Buttons = ns.RaidFrameButtons

local Auras = {}
ns.RaidFrameAuras = Auras

Auras.errors = {}

local states = setmetatable({}, { __mode = "k" })
local previewStates = setmetatable({}, { __mode = "k" })
local unitButtons = {}
local dirtyUnits = {}
local flushTimer
local ticker
local moduleFrame
local listCache = {}
local containerApi
local buttonApi = {}
local dispelTextureCount = 0
local auraEngineRunning = false
local flowMissing = {}

local CONTAINER_METHODS = {
	"AddAuraGroup",
	"SetAuraGroupFilterString",
	"SetAuraGroupMaxFrameCount",
	"SetAuraGroupLayout",
	"SetAuraGroupCandidateFilters",
	"SetAuraGroupEnabled",
	"SetUnit",
	"UpdateAllAuras",
}
local BUTTON_METHODS = { "SetIcon", "SetDurationCooldown", "SetApplicationCount", "AddDispelTypeTexture" }

local function profile()
	local m = ns.addon:GetModule("RaidFrames", true)
	return m and m.db and m.db.profile
end

local function families()
	local cm = ns.addon:GetModule("CooldownManager", true)
	return cm and cm:Families()
end

local function auraIsSecret()
	return type(C_Secrets) == "table"
		and type(C_Secrets.ShouldAurasBeSecret) == "function"
		and C_Secrets.ShouldAurasBeSecret() == true
end

local secret = auraIsSecret()

local function spellName(id)
	if type(id) ~= "number" then
		return nil
	end
	local name = C_Spell.GetSpellName(id)
	if type(name) ~= "string" or issecretvalue(name) then
		return nil
	end
	return name
end

local function toPlain(list)
	local out = {}
	if type(list) ~= "table" then
		return out
	end
	for _, aura in ipairs(list) do
		local plain = L.PlainAura(aura, issecretvalue)
		if plain then
			out[#out + 1] = plain
		end
	end
	return out
end

local function setEdgeColor(edges, r, g, b)
	if not edges then
		return
	end
	for _, tex in pairs(edges) do
		tex:SetColorTexture(r or 0, g or 0, b or 0, 1)
	end
end

local function createBorderEdges(frame, inset)
	local edges = {}
	for _, key in ipairs({ "top", "bottom", "left", "right" }) do
		edges[key] = frame:CreateTexture(nil, "OVERLAY")
	end
	edges.top:SetPoint("TOPLEFT", frame, "TOPLEFT")
	edges.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT")
	edges.top:SetHeight(inset)
	edges.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT")
	edges.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT")
	edges.bottom:SetHeight(inset)
	edges.left:SetPoint("TOPLEFT", frame, "TOPLEFT")
	edges.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT")
	edges.left:SetWidth(inset)
	edges.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT")
	edges.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT")
	edges.right:SetWidth(inset)
	setEdgeColor(edges, 0, 0, 0)
	return edges
end

-- The countdown font string is nil until the cooldown's first SetCooldown call,
-- so the font is re-applied from setIconVisual on every show too.
local function applyTimerFont(cooldown, count, p, fontSize)
	if not p or not fontSize then
		return
	end
	if cooldown then
		local fs = cooldown:GetCountdownFontString()
		if fs then
			ns.Media:SetFont(fs, p.font, fontSize, "OUTLINE")
		end
	end
	if count then
		ns.Media:SetFont(count, p.font, fontSize, "OUTLINE")
	end
end

local function iconOnEnter(icon)
	local p = profile()
	if not p or not icon.unit or not icon.auraInstanceID then
		return
	end
	if p.tooltipHideInCombat and InCombatLockdown() then
		return
	end
	GameTooltip_SetDefaultAnchor(GameTooltip, icon)
	local ok
	if icon.harmful then
		ok = pcall(GameTooltip.SetUnitDebuffByAuraInstanceID, GameTooltip, icon.unit, icon.auraInstanceID)
	else
		ok = pcall(GameTooltip.SetUnitBuffByAuraInstanceID, GameTooltip, icon.unit, icon.auraInstanceID)
	end
	if ok then
		GameTooltip:Show()
	end
end

local function iconOnLeave(icon)
	if GameTooltip:IsOwned(icon) then
		GameTooltip:Hide()
	end
end

local function applyIconMouse(icon, auraTooltip)
	if not icon then
		return
	end
	if auraTooltip then
		if type(icon.SetMouseClickEnabled) == "function" then
			icon:SetMouseClickEnabled(false)
		end
		if type(icon.SetMouseMotionEnabled) == "function" then
			icon:SetMouseMotionEnabled(true)
		end
	else
		icon:EnableMouse(false)
	end
end

local function ensureLuaIcon(parent)
	local icon = CreateFrame("Frame", nil, parent)
	icon:EnableMouse(false)
	icon:SetScript("OnEnter", iconOnEnter)
	icon:SetScript("OnLeave", iconOnLeave)

	local bg = icon:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(icon)
	bg:SetColorTexture(0, 0, 0, 1)

	local texture = icon:CreateTexture(nil, "ARTWORK")
	texture:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	texture:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
	icon.texture = texture

	local cooldown = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
	cooldown:SetAllPoints(icon)
	icon.cooldown = cooldown

	local overlay = CreateFrame("Frame", nil, icon)
	overlay:SetAllPoints(icon)
	overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)

	local count = overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", icon)
	count:SetWordWrap(false)
	icon.count = count

	icon.edges = createBorderEdges(icon, L.BORDER)
	icon:Hide()
	return icon
end

local function ensurePool(pool, parent, size)
	for i = #pool + 1, size do
		pool[i] = ensureLuaIcon(parent)
	end
end

local function setIconVisual(icon, texture, applications, start, duration, fontSize)
	icon.texture:SetTexture(texture)
	if type(applications) == "number" and applications > 1 then
		icon.count:SetText(applications)
	else
		icon.count:SetText("")
	end
	if type(duration) == "number" and duration > 0 then
		icon.cooldown:SetCooldown(start or 0, duration)
	else
		icon.cooldown:Clear()
	end
	applyTimerFont(icon.cooldown, icon.count, profile(), fontSize)
end

local function applyIcon(icon, record, globalAuras, coloredBorder, isSample, fontSize, unit, harmful)
	if not record then
		icon:Hide()
		return
	end
	local duration = record.duration
	local start
	if isSample then
		start = GetTime() - ((duration or 0) - (record.remaining or 0))
	else
		start = (record.expirationTime or 0) - (duration or 0)
	end
	setIconVisual(icon, record.icon, record.applications, start, duration, fontSize)
	if coloredBorder then
		if globalAuras.dispelIconBorder then
			local r, g, b = L.DispelColor(record.dispelName, globalAuras.dispelColors)
			setEdgeColor(icon.edges, r, g, b)
		else
			setEdgeColor(icon.edges, 0, 0, 0)
		end
	end
	icon.unit = unit
	icon.auraInstanceID = record.auraInstanceID
	icon.harmful = harmful
	icon:Show()
end

local function renderIcons(state, la, globalAuras, unit, debuffs, buffs, defensives, center, isSample)
	for i, icon in ipairs(state.luaIcons.debuffs) do
		applyIcon(
			icon,
			i <= la.debuffMax and debuffs[i] or nil,
			globalAuras,
			true,
			isSample,
			la.timerFontSize,
			unit,
			true
		)
	end
	for i, icon in ipairs(state.luaIcons.buffs) do
		applyIcon(
			icon,
			i <= la.buffMax and buffs[i] or nil,
			globalAuras,
			false,
			isSample,
			la.timerFontSize,
			unit,
			false
		)
	end
	for i, icon in ipairs(state.luaIcons.defensives) do
		applyIcon(
			icon,
			i <= la.defensiveMax and defensives[i] or nil,
			globalAuras,
			false,
			isSample,
			la.timerFontSize,
			unit,
			false
		)
	end
	applyIcon(state.luaIcons.center, center, globalAuras, true, isSample, la.timerFontSize, unit, true)
end

local function debuffIndex()
	if not listCache.debuffs then
		local p = profile()
		listCache.debuffs = L.Index(p and p.auras.debuffs or {}, families())
	end
	return listCache.debuffs
end

local function buffList()
	if not listCache.buffList then
		local p = profile()
		listCache.buffList = L.BuffList(L.HEALER_BUFFS, p and p.auras.buffs or {}, spellName)
	end
	return listCache.buffList
end

local function buffIndex()
	if not listCache.buffs then
		listCache.buffs = L.Index(buffList(), families())
	end
	return listCache.buffs
end

local function blacklistIndex()
	if not listCache.blacklist then
		local p = profile()
		listCache.blacklist = L.Index(p and p.auras.blacklist or {}, families())
	end
	return listCache.blacklist
end

local function blacklistIds()
	if not listCache.blacklistIds then
		local p = profile()
		local mine, any = L.ListIds(p and p.auras.blacklist or {}, families())
		local ids = {}
		for id in pairs(mine) do
			ids[id] = true
		end
		for id in pairs(any) do
			ids[id] = true
		end
		listCache.blacklistIds = ids
	end
	return listCache.blacklistIds
end

local function withoutBlacklisted(list)
	local blacklisted = blacklistIds()
	local byName = blacklistIndex().names
	local out = {}
	for _, e in ipairs(list) do
		local hiddenByName = type(e.name) == "string" and byName[e.name:lower()]
		if not (e.id and blacklisted[e.id]) and not hiddenByName then
			out[#out + 1] = e
		end
	end
	return out
end

local function buffGroups(max)
	listCache.buffGroups = listCache.buffGroups or {}
	local cached = listCache.buffGroups[max]
	if not cached then
		local p = profile()
		cached =
			L.BuffGroups(withoutBlacklisted(buffList()), families(), max, p and p.auras.ownBuffsOnly, blacklistIds())
		listCache.buffGroups[max] = cached
	end
	return cached
end

local function defensiveList()
	if not listCache.defensiveList then
		local p = profile()
		listCache.defensiveList = L.BuffList(L.DEFENSIVE_BUFFS, p and p.auras.defensives or {}, spellName)
	end
	return listCache.defensiveList
end

local function defensiveIndex()
	if not listCache.defensives then
		listCache.defensives = L.Index(defensiveList(), families())
	end
	return listCache.defensives
end

local function defensiveIds()
	if not listCache.defensiveIds then
		local mine, any = L.ListIds(withoutBlacklisted(defensiveList()), families())
		local ids = {}
		for id in pairs(mine) do
			ids[id] = true
		end
		for id in pairs(any) do
			ids[id] = true
		end
		for id in pairs(blacklistIds()) do
			ids[id] = nil
		end
		listCache.defensiveIds = ids
	end
	return listCache.defensiveIds
end

local function pcallAuras(unit, filter)
	local ok, result = pcall(C_UnitAuras.GetUnitAuras, unit, filter)
	if ok and type(result) == "table" then
		return result
	end
	return {}
end

local function renderReadable(button, unit)
	local state = states[button]
	if not state or secret or not unit then
		return
	end
	local p = profile()
	local cfg = state.layoutKey and p and p.layouts[state.layoutKey]
	if not cfg then
		return
	end
	local la = cfg.auras
	local ga = p.auras

	local harmful = pcallAuras(unit, "HARMFUL")
	local scoped = pcallAuras(unit, L.DebuffFilter(ga.debuffScope))
	local important = pcallAuras(unit, L.FILTERS.important)
	local helpful = pcallAuras(unit, "HELPFUL")

	local harmfulPlain = toPlain(harmful)
	local scopedIds, importantIds = {}, {}
	for _, a in ipairs(toPlain(scoped)) do
		scopedIds[a.auraInstanceID] = true
	end
	for _, a in ipairs(toPlain(important)) do
		importantIds[a.auraInstanceID] = true
	end
	for _, a in ipairs(harmfulPlain) do
		a.category = scopedIds[a.auraInstanceID] == true
		a.important = importantIds[a.auraInstanceID] == true
	end

	local helpfulPlain = toPlain(helpful)

	local center
	if la.center then
		center = L.PickCenter(harmfulPlain, { blacklist = blacklistIndex() })
	end

	local debuffs = {}
	if la.debuffs then
		debuffs = L.SelectDebuffs(harmfulPlain, {
			list = debuffIndex(),
			blacklist = blacklistIndex(),
			max = la.debuffMax,
			exclude = center and center.auraInstanceID,
		})
	end

	local buffs = {}
	if la.buffs then
		buffs = L.SelectBuffs(helpfulPlain, {
			list = buffIndex(),
			blacklist = blacklistIndex(),
			max = la.buffMax,
			ownOnly = ga.ownBuffsOnly,
		})
	end

	local defensives = {}
	if la.defensives then
		defensives = L.SelectBuffs(helpfulPlain, {
			list = defensiveIndex(),
			blacklist = blacklistIndex(),
			max = la.defensiveMax,
		})
	end

	local dispelName
	if ga.dispelHighlight then
		local onlyIds
		if ga.onlyDispellable then
			local dispel = pcallAuras(unit, L.DispelFilter(true))
			onlyIds = {}
			for _, a in ipairs(toPlain(dispel)) do
				onlyIds[a.auraInstanceID] = true
			end
		end
		dispelName = L.DispelAura(harmfulPlain, onlyIds)
	end
	local r, g, b = L.DispelColor(dispelName, ga.dispelColors)
	Buttons.SetDispelColor(button, r, g, b)

	state.lastDebuffs = debuffs
	state.lastBuffs = buffs
	renderIcons(state, la, ga, unit, debuffs, buffs, defensives, center, false)
end

local function flushDirty()
	if secret then
		dirtyUnits = {}
		return
	end
	local units = dirtyUnits
	dirtyUnits = {}
	for unit in pairs(units) do
		local buttons = unitButtons[unit]
		if buttons then
			for button in pairs(buttons) do
				if button:IsVisible() then
					renderReadable(button, unit)
				end
			end
		end
	end
end

local function scheduleFlush()
	if flushTimer then
		return
	end
	flushTimer = C_Timer.NewTimer(0.1, function()
		flushTimer = nil
		flushDirty()
	end)
end

local function markDirty(unit)
	if not auraEngineRunning or not unit then
		return
	end
	dirtyUnits[unit] = true
	scheduleFlush()
end

local function recordButtonApi(button)
	if buttonApi.SetIcon ~= nil then
		return
	end
	buttonApi.SetIcon = type(button.SetIcon) == "function"
	buttonApi.SetDurationCooldown = type(button.SetDurationCooldown) == "function"
	buttonApi.SetApplicationCount = type(button.SetApplicationCount) == "function"
	buttonApi.AddDispelTypeTexture = type(button.AddDispelTypeTexture) == "function"
end

local function buildDispelColorMap(custom)
	if type(CreateColor) ~= "function" then
		return nil
	end
	local ok, map = pcall(function()
		local raw = L.DispelColorMap(custom)
		local out = {}
		for name, c in pairs(raw) do
			out[name] = CreateColor(c.r, c.g, c.b)
		end
		return out
	end)
	if ok then
		return map
	end
	return nil
end

local function registerDispelTextures(button, textures, colorMap)
	local opts = {
		visualStyle = L.DISPEL_STYLE_CUSTOM,
		showWhenHarmful = true,
		showWithoutDispelType = false,
	}
	if colorMap then
		opts.customDispelColorMap = colorMap
	end
	local count = 0
	for _, tex in ipairs(textures) do
		button:AddDispelTypeTexture(tex, opts)
		count = count + 1
	end
	return count
end

local function initAuraButton(state, button)
	if state.buttonMeta[button] then
		return
	end
	recordButtonApi(button)

	local bg = button:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(button)
	bg:SetColorTexture(0, 0, 0, 1)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)
	if type(button.SetIcon) == "function" then
		button:SetIcon(icon)
	end

	local cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
	cooldown:SetAllPoints(button)
	if type(button.SetDurationCooldown) == "function" then
		button:SetDurationCooldown(cooldown)
	end

	local overlay = CreateFrame("Frame", nil, button)
	overlay:SetAllPoints(button)
	overlay:SetFrameLevel(cooldown:GetFrameLevel() + 1)
	local count = overlay:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
	count:SetPoint("BOTTOMRIGHT", button)
	count:SetWordWrap(false)
	if type(button.SetApplicationCount) == "function" then
		button:SetApplicationCount(count)
	end

	-- Edges live on a plain holder so hiding it (dispelIconBorder = false) is not
	-- undone by the engine's own showWhenHarmful texture redraws.
	local holder
	if type(button.AddDispelTypeTexture) == "function" then
		local okHolder, result = pcall(CreateFrame, "Frame", nil, button)
		if okHolder then
			holder = result
			holder:SetAllPoints(button)
			local edges = {}
			for _, key in ipairs({ "top", "bottom", "left", "right" }) do
				edges[key] = holder:CreateTexture(nil, "OVERLAY")
			end
			edges.top:SetPoint("TOPLEFT", button, "TOPLEFT")
			edges.top:SetPoint("TOPRIGHT", button, "TOPRIGHT")
			edges.top:SetHeight(L.BORDER)
			edges.bottom:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
			edges.bottom:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
			edges.bottom:SetHeight(L.BORDER)
			edges.left:SetPoint("TOPLEFT", button, "TOPLEFT")
			edges.left:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT")
			edges.left:SetWidth(L.BORDER)
			edges.right:SetPoint("TOPRIGHT", button, "TOPRIGHT")
			edges.right:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT")
			edges.right:SetWidth(L.BORDER)
			local p = profile()
			local colorMap = buildDispelColorMap(p and p.auras.dispelColors)
			local textures = { edges.top, edges.bottom, edges.left, edges.right }
			local ok, countOrErr = pcall(registerDispelTextures, button, textures, colorMap)
			if not ok then
				ok, countOrErr = pcall(registerDispelTextures, button, textures, nil)
			end
			if ok then
				dispelTextureCount = dispelTextureCount + countOrErr
			end
			pcall(holder.SetShown, holder, (p and p.auras.dispelIconBorder) == true)
		end
	end

	if type(button.SetMouseClickEnabled) == "function" then
		pcall(button.SetMouseClickEnabled, button, false)
	end

	state.buttonMeta[button] = { cooldown = cooldown, count = count, holder = holder }
end

local function initDispelButton(state, content)
	return function(button)
		if state.dispelButton then
			return
		end
		recordButtonApi(button)

		local icon = button:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints(button)
		icon:SetAlpha(0)
		if type(button.SetIcon) == "function" then
			button:SetIcon(icon)
		end

		if type(button.AddDispelTypeTexture) == "function" then
			local okEdgeHolder, edgeHolder = pcall(CreateFrame, "Frame", nil, button)
			local okTintHolder, tintHolder = pcall(CreateFrame, "Frame", nil, button)
			if okEdgeHolder and okTintHolder then
				edgeHolder:SetAllPoints(button)
				tintHolder:SetAllPoints(content.health)

				local edges = {}
				for _, key in ipairs({ "top", "bottom", "left", "right" }) do
					edges[key] = edgeHolder:CreateTexture(nil, "OVERLAY")
				end
				edges.top:SetPoint("TOPLEFT", content, "TOPLEFT", L.BORDER, -L.BORDER)
				edges.top:SetPoint("TOPRIGHT", content, "TOPRIGHT", -L.BORDER, -L.BORDER)
				edges.top:SetHeight(L.DISPEL_THICKNESS)
				edges.bottom:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", L.BORDER, L.BORDER)
				edges.bottom:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -L.BORDER, L.BORDER)
				edges.bottom:SetHeight(L.DISPEL_THICKNESS)
				edges.left:SetPoint("TOPLEFT", content, "TOPLEFT", L.BORDER, -L.BORDER)
				edges.left:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", L.BORDER, L.BORDER)
				edges.left:SetWidth(L.DISPEL_THICKNESS)
				edges.right:SetPoint("TOPRIGHT", content, "TOPRIGHT", -L.BORDER, -L.BORDER)
				edges.right:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -L.BORDER, L.BORDER)
				edges.right:SetWidth(L.DISPEL_THICKNESS)

				local tint = tintHolder:CreateTexture(nil, "OVERLAY")
				tint:SetAllPoints(tintHolder)
				tint:SetColorTexture(1, 1, 1, 1)

				local textures = { edges.top, edges.bottom, edges.left, edges.right, tint }
				local p = profile()
				local colorMap = buildDispelColorMap(p and p.auras.dispelColors)
				local ok, countOrErr = pcall(registerDispelTextures, button, textures, colorMap)
				if not ok then
					ok, countOrErr = pcall(registerDispelTextures, button, textures, nil)
				end
				if ok then
					dispelTextureCount = dispelTextureCount + countOrErr
				end

				state.dispelEdges = edges
				state.dispelEdgeHolder = edgeHolder
				state.dispelTintHolder = tintHolder
			end
		end

		state.dispelButton = button
	end
end

local function recordContainerApi(container)
	if containerApi ~= nil then
		return
	end
	containerApi = {
		AddAuraGroup = type(container.AddAuraGroup) == "function",
		SetAuraGroupFilterString = type(container.SetAuraGroupFilterString) == "function",
		SetAuraGroupMaxFrameCount = type(container.SetAuraGroupMaxFrameCount) == "function",
		SetAuraGroupLayout = type(container.SetAuraGroupLayout) == "function",
		SetAuraGroupCandidateFilters = type(container.SetAuraGroupCandidateFilters) == "function",
		SetAuraGroupEnabled = type(container.SetAuraGroupEnabled) == "function",
		SetUnit = type(container.SetUnit) == "function",
		UpdateAllAuras = type(container.UpdateAllAuras) == "function",
	}
end

local function newContainer(parent)
	local container = CreateFrame("AuraContainer", nil, parent, "CustomAuraContainerTemplate")
	container:SetSize(1, 1)
	recordContainerApi(container)
	return container
end

local function buildContainers(state, content)
	local engine = state.engine
	local containers = {}

	containers.debuffs = newContainer(engine)
	containers.debuffs:AddAuraGroup("debuffs", "HARMFUL", {
		maxFrameCount = 1,
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
	containers.debuffs:SetPoint("CENTER", content, "CENTER")

	containers.buffs = newContainer(engine)
	containers.buffs:AddAuraGroup("listMine", L.FILTERS.buffsMine, {
		maxFrameCount = 1,
		candidateFilters = { includeSpellIDs = {} },
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
	containers.buffs:SetAuraGroupEnabled("listMine", false)
	containers.buffs:AddAuraGroup("listAny", L.FILTERS.buffsAny, {
		maxFrameCount = 1,
		candidateFilters = { includeSpellIDs = {} },
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
	containers.buffs:SetAuraGroupEnabled("listAny", false)
	containers.buffs:SetPoint("CENTER", content, "CENTER")

	containers.center = newContainer(engine)
	containers.center:AddAuraGroup("center", L.FILTERS.center, {
		maxFrameCount = 1,
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
	containers.center:SetPoint("CENTER", content, "CENTER")

	containers.defensives = newContainer(engine)
	containers.defensives:AddAuraGroup("defensives", L.FILTERS.allBuffs, {
		maxFrameCount = 1,
		candidateFilters = { includeSpellIDs = {} },
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
	containers.defensives:SetAuraGroupEnabled("defensives", false)
	containers.defensives:SetPoint("CENTER", content, "CENTER")

	containers.dispel = newContainer(engine)
	containers.dispel:AddAuraGroup("dispel", L.FILTERS.dispelAny, {
		maxFrameCount = 1,
		initializeFrame = initDispelButton(state, content),
	})
	containers.dispel:SetPoint("CENTER", content, "CENTER")

	return containers
end

local function flowDirectionKey(direction)
	return direction:sub(1, 1) .. direction:sub(2):lower()
end

local function flowDirectionEnum(direction)
	if type(AnchorUtil) ~= "table" or type(AnchorUtil.FlowDirection) ~= "table" then
		flowMissing[direction] = true
		return nil
	end
	local value = AnchorUtil.FlowDirection[flowDirectionKey(direction)]
	if value == nil then
		flowMissing[direction] = true
	end
	return value
end

local function flowAxisEnum(axis)
	if type(AnchorUtil) ~= "table" or type(AnchorUtil.FlowLayoutAxis) ~= "table" then
		flowMissing[axis] = true
		return nil
	end
	local value = AnchorUtil.FlowLayoutAxis[flowDirectionKey(axis)]
	if value == nil then
		flowMissing[axis] = true
	end
	return value
end

local function applyFlow(container, anchor, growth, flow)
	local hasAxis = type(container.SetFlowLayoutAxis) == "function"
	local hasAnchorPoint = type(container.SetFlowLayoutAnchorPoint) == "function"
	local hasGrowth = type(container.SetFlowLayoutGrowthDirection) == "function"

	if flow then
		if hasAxis then
			local axis = flowAxisEnum(flow.axis)
			if axis ~= nil then
				pcall(container.SetFlowLayoutAxis, container, axis)
			end
		end
		if hasAnchorPoint then
			pcall(container.SetFlowLayoutAnchorPoint, container, flow.point)
		end
		if hasGrowth then
			local gx = flowDirectionEnum(flow.growX)
			local gy = flowDirectionEnum(flow.growY)
			if gx ~= nil and gy ~= nil then
				pcall(container.SetFlowLayoutGrowthDirection, container, gx, gy)
			end
		end
		container.mxuiFlowPinned = true
		return
	end

	if container.mxuiFlowPinned then
		if hasAxis then
			local horizontal = flowAxisEnum("HORIZONTAL")
			if horizontal ~= nil then
				pcall(container.SetFlowLayoutAxis, container, horizontal)
			end
		end
		if hasAnchorPoint then
			pcall(container.SetFlowLayoutAnchorPoint, container, "TOPLEFT")
		end
		container.mxuiFlowPinned = nil
	end

	if hasGrowth then
		local resolved = L.ResolveGrowth(anchor, growth)
		local dir = flowDirectionEnum(resolved)
		if dir ~= nil then
			pcall(container.SetFlowLayoutGrowthDirection, container, dir, dir)
		end
	end
end

local function styleGroupButtons(
	container,
	group,
	size,
	swipe,
	durationText,
	dispelIconBorder,
	registry,
	p,
	fontSize,
	auraTooltip
)
	if not container or type(container.GetAuraGroupFrameCount) ~= "function" then
		return
	end
	local okCount, count = pcall(container.GetAuraGroupFrameCount, container, group)
	if not okCount or type(count) ~= "number" then
		return
	end
	for i = 1, count do
		local okButton, button = pcall(container.GetAuraGroupFrame, container, group, i)
		if okButton and button and not (button.IsForbidden and button:IsForbidden()) then
			if type(button.SetMouseClickEnabled) == "function" then
				pcall(button.SetMouseClickEnabled, button, false)
			end
			if type(button.SetMouseMotionEnabled) == "function" then
				pcall(button.SetMouseMotionEnabled, button, auraTooltip)
			end
			if type(button.SetTooltipAnchorPoint) == "function" then
				pcall(button.SetTooltipAnchorPoint, button, "ANCHOR_TOP")
			end
			pcall(button.SetSize, button, size, size)
			local meta = registry[button]
			if meta and meta.cooldown then
				pcall(meta.cooldown.SetDrawSwipe, meta.cooldown, swipe)
				pcall(meta.cooldown.SetHideCountdownNumbers, meta.cooldown, not durationText)
			end
			if meta then
				applyTimerFont(meta.cooldown, meta.count, p, fontSize)
			end
			if meta and meta.holder then
				pcall(meta.holder.SetShown, meta.holder, dispelIconBorder)
			end
		end
	end
end

local function orderContainers(state)
	local c = state.containers
	if not c or not c.dispel or not state.engine then
		return
	end
	local base = state.engine:GetFrameLevel()
	pcall(c.dispel.SetFrameLevel, c.dispel, base)
	for _, key in ipairs({ "debuffs", "buffs", "center", "defensives" }) do
		if c[key] then
			pcall(c[key].SetFrameLevel, c[key], base + 2)
		end
	end
end

local function configureDispelStyle(state, ga)
	local thickness = tonumber(ga.dispelThickness) or L.DISPEL_THICKNESS
	if state.dispelEdges then
		state.dispelEdges.top:SetHeight(thickness)
		state.dispelEdges.bottom:SetHeight(thickness)
		state.dispelEdges.left:SetWidth(thickness)
		state.dispelEdges.right:SetWidth(thickness)
	end
	local style = ga.dispelStyle
	if state.dispelEdgeHolder then
		state.dispelEdgeHolder:SetShown(style == "border" or style == "both")
	end
	if state.dispelTintHolder then
		state.dispelTintHolder:SetShown(style == "tint" or style == "both")
		state.dispelTintHolder:SetAlpha((tonumber(ga.dispelTintAlpha) or 0) / 100)
	end
end

local function configureContainers(state, la, ga)
	orderContainers(state)
	local c = state.containers
	local content = state.content

	local debuffFlow = L.AuraFlow(la.debuffAnchor, la.debuffGrowth, L.AURA_INSET, la.debuffX, la.debuffY, la.debuffSize)
	c.debuffs:ClearAllPoints()
	if debuffFlow then
		c.debuffs:SetPoint(debuffFlow.point, content, debuffFlow.relPoint, debuffFlow.x, debuffFlow.y)
	else
		local dpoint, drelPoint, dx, dy = L.AuraPoint(la.debuffAnchor, L.AURA_INSET, la.debuffX, la.debuffY)
		c.debuffs:SetPoint(dpoint, content, drelPoint, dx, dy)
	end
	c.debuffs:SetAuraGroupFilterString("debuffs", L.DebuffFilter(ga.debuffScope))
	c.debuffs:SetAuraGroupMaxFrameCount("debuffs", la.debuffMax)
	c.debuffs:SetAuraGroupLayout("debuffs", {
		elementWidth = la.debuffSize,
		elementHeight = la.debuffSize,
		elementSpacing = L.AURA_SPACING,
	})
	c.debuffs:SetAuraGroupEnabled("debuffs", la.debuffs)
	applyFlow(c.debuffs, la.debuffAnchor, la.debuffGrowth, debuffFlow)

	local buffFlow = L.AuraFlow(la.buffAnchor, la.buffGrowth, L.AURA_INSET, la.buffX, la.buffY, la.buffSize)
	c.buffs:ClearAllPoints()
	if buffFlow then
		c.buffs:SetPoint(buffFlow.point, content, buffFlow.relPoint, buffFlow.x, buffFlow.y)
	else
		local bpoint, brelPoint, bx, by = L.AuraPoint(la.buffAnchor, L.AURA_INSET, la.buffX, la.buffY)
		c.buffs:SetPoint(bpoint, content, brelPoint, bx, by)
	end
	local groups = buffGroups(la.buffMax)

	c.buffs:SetAuraGroupFilterString("listMine", L.FILTERS.buffsMine)
	c.buffs:SetAuraGroupMaxFrameCount("listMine", groups.listMine.max)
	c.buffs:SetAuraGroupLayout("listMine", {
		elementWidth = la.buffSize,
		elementHeight = la.buffSize,
		elementSpacing = L.AURA_SPACING,
	})
	c.buffs:SetAuraGroupCandidateFilters("listMine", { includeSpellIDs = groups.listMine.ids })
	c.buffs:SetAuraGroupEnabled("listMine", la.buffs and groups.listMine.enabled)

	c.buffs:SetAuraGroupFilterString("listAny", L.FILTERS.buffsAny)
	c.buffs:SetAuraGroupMaxFrameCount("listAny", groups.listAny.max)
	c.buffs:SetAuraGroupLayout("listAny", {
		elementWidth = la.buffSize,
		elementHeight = la.buffSize,
		elementSpacing = L.AURA_SPACING,
	})
	c.buffs:SetAuraGroupCandidateFilters("listAny", { includeSpellIDs = groups.listAny.ids })
	c.buffs:SetAuraGroupEnabled("listAny", la.buffs and groups.listAny.enabled)
	applyFlow(c.buffs, la.buffAnchor, la.buffGrowth, buffFlow)

	local defensiveFlow =
		L.AuraFlow(la.defensiveAnchor, la.defensiveGrowth, L.AURA_INSET, la.defensiveX, la.defensiveY, la.defensiveSize)
	c.defensives:ClearAllPoints()
	if defensiveFlow then
		c.defensives:SetPoint(defensiveFlow.point, content, defensiveFlow.relPoint, defensiveFlow.x, defensiveFlow.y)
	else
		local fpoint, frelPoint, fx, fy = L.AuraPoint(la.defensiveAnchor, L.AURA_INSET, la.defensiveX, la.defensiveY)
		c.defensives:SetPoint(fpoint, content, frelPoint, fx, fy)
	end
	c.defensives:SetAuraGroupFilterString("defensives", L.FILTERS.allBuffs)
	c.defensives:SetAuraGroupMaxFrameCount("defensives", la.defensiveMax)
	c.defensives:SetAuraGroupLayout("defensives", {
		elementWidth = la.defensiveSize,
		elementHeight = la.defensiveSize,
		elementSpacing = L.AURA_SPACING,
	})
	local fIds = defensiveIds()
	c.defensives:SetAuraGroupCandidateFilters("defensives", { includeSpellIDs = fIds })
	c.defensives:SetAuraGroupEnabled("defensives", la.defensives and next(fIds) ~= nil)
	applyFlow(c.defensives, la.defensiveAnchor, la.defensiveGrowth, defensiveFlow)

	local cpoint, crelPoint, cx, cy = L.AuraPoint(la.centerAnchor, L.AURA_INSET, la.centerX, la.centerY)
	c.center:ClearAllPoints()
	c.center:SetPoint(cpoint, content, crelPoint, cx, cy)
	c.center:SetAuraGroupFilterString("center", L.FILTERS.center)
	c.center:SetAuraGroupMaxFrameCount("center", 1)
	c.center:SetAuraGroupLayout("center", {
		elementWidth = la.centerSize,
		elementHeight = la.centerSize,
		elementSpacing = 0,
	})
	c.center:SetAuraGroupEnabled("center", la.center)

	c.dispel:SetAuraGroupFilterString("dispel", L.DispelFilter(ga.onlyDispellable))
	c.dispel:SetAuraGroupMaxFrameCount("dispel", 1)
	c.dispel:SetAuraGroupLayout("dispel", { elementWidth = 1, elementHeight = 1, elementSpacing = 0 })
	c.dispel:SetAuraGroupEnabled("dispel", ga.dispelHighlight)

	configureDispelStyle(state, ga)
end

local function configureEngineButtons(state, la, ga)
	if not state.containers then
		return
	end
	if auraIsSecret() or InCombatLockdown() then
		state.pendingStyle = true
		return
	end
	state.pendingStyle = false
	local p = profile()
	local c = state.containers
	local border = ga.dispelIconBorder
	local fontSize = la.timerFontSize
	local auraTooltip = p and p.auraTooltip and not p.tooltipHideInCombat
	styleGroupButtons(
		c.debuffs,
		"debuffs",
		la.debuffSize,
		la.swipe,
		la.durationText,
		border,
		state.buttonMeta,
		p,
		fontSize,
		auraTooltip
	)
	styleGroupButtons(
		c.buffs,
		"listMine",
		la.buffSize,
		la.swipe,
		la.durationText,
		border,
		state.buttonMeta,
		p,
		fontSize,
		auraTooltip
	)
	styleGroupButtons(
		c.buffs,
		"listAny",
		la.buffSize,
		la.swipe,
		la.durationText,
		border,
		state.buttonMeta,
		p,
		fontSize,
		auraTooltip
	)
	styleGroupButtons(
		c.center,
		"center",
		la.centerSize,
		la.swipe,
		la.durationText,
		border,
		state.buttonMeta,
		p,
		fontSize,
		auraTooltip
	)
	styleGroupButtons(
		c.defensives,
		"defensives",
		la.defensiveSize,
		la.swipe,
		la.durationText,
		border,
		state.buttonMeta,
		p,
		fontSize,
		auraTooltip
	)
end

local function configureLuaPool(parent, anchor, luaIcons, la)
	ensurePool(luaIcons.debuffs, parent, la.debuffMax)
	ensurePool(luaIcons.buffs, parent, la.buffMax)
	ensurePool(luaIcons.defensives, parent, la.defensiveMax)

	local p = profile()
	local fontSize = la.timerFontSize

	local dpoint, drelPoint, dx, dy = L.AuraPoint(la.debuffAnchor, L.AURA_INSET, la.debuffX, la.debuffY)
	local dgrowth = L.ResolveGrowth(la.debuffAnchor, la.debuffGrowth)
	for i, icon in ipairs(luaIcons.debuffs) do
		local ox, oy = L.GrowthOffset(dgrowth, i, la.debuffSize, L.AURA_SPACING)
		icon:ClearAllPoints()
		icon:SetPoint(dpoint, anchor, drelPoint, dx + ox, dy + oy)
		icon:SetSize(la.debuffSize, la.debuffSize)
		icon.cooldown:SetDrawSwipe(la.swipe)
		icon.cooldown:SetHideCountdownNumbers(not la.durationText)
		applyTimerFont(icon.cooldown, icon.count, p, fontSize)
	end

	local bpoint, brelPoint, bx, by = L.AuraPoint(la.buffAnchor, L.AURA_INSET, la.buffX, la.buffY)
	local bgrowth = L.ResolveGrowth(la.buffAnchor, la.buffGrowth)
	for i, icon in ipairs(luaIcons.buffs) do
		local ox, oy = L.GrowthOffset(bgrowth, i, la.buffSize, L.AURA_SPACING)
		icon:ClearAllPoints()
		icon:SetPoint(bpoint, anchor, brelPoint, bx + ox, by + oy)
		icon:SetSize(la.buffSize, la.buffSize)
		icon.cooldown:SetDrawSwipe(la.swipe)
		icon.cooldown:SetHideCountdownNumbers(not la.durationText)
		applyTimerFont(icon.cooldown, icon.count, p, fontSize)
	end

	local fpoint, frelPoint, fx, fy = L.AuraPoint(la.defensiveAnchor, L.AURA_INSET, la.defensiveX, la.defensiveY)
	local fgrowth = L.ResolveGrowth(la.defensiveAnchor, la.defensiveGrowth)
	for i, icon in ipairs(luaIcons.defensives) do
		local ox, oy = L.GrowthOffset(fgrowth, i, la.defensiveSize, L.AURA_SPACING)
		icon:ClearAllPoints()
		icon:SetPoint(fpoint, anchor, frelPoint, fx + ox, fy + oy)
		icon:SetSize(la.defensiveSize, la.defensiveSize)
		icon.cooldown:SetDrawSwipe(la.swipe)
		icon.cooldown:SetHideCountdownNumbers(not la.durationText)
		applyTimerFont(icon.cooldown, icon.count, p, fontSize)
	end

	local cpoint, crelPoint, cx, cy = L.AuraPoint(la.centerAnchor, L.AURA_INSET, la.centerX, la.centerY)
	luaIcons.center:ClearAllPoints()
	luaIcons.center:SetPoint(cpoint, anchor, crelPoint, cx, cy)
	luaIcons.center:SetSize(la.centerSize, la.centerSize)
	luaIcons.center.cooldown:SetDrawSwipe(la.swipe)
	luaIcons.center.cooldown:SetHideCountdownNumbers(not la.durationText)
	applyTimerFont(luaIcons.center.cooldown, luaIcons.center.count, p, fontSize)
end

function Auras.Attach(button)
	if states[button] then
		return
	end
	if InCombatLockdown() then
		ns.Combat:Run("RaidFrames:Attach:" .. button:GetName(), function()
			Auras.Attach(button)
		end)
		return
	end

	local content = Buttons.Content(button)
	if not content then
		return
	end

	local state = {
		content = content,
		buttonMeta = setmetatable({}, { __mode = "k" }),
		pendingStyle = false,
	}

	local level = content:GetFrameLevel() + 3
	state.engine = CreateFrame("Frame", nil, content)
	state.engine:SetAllPoints(content)
	state.engine:SetFrameLevel(level)
	state.lua = CreateFrame("Frame", nil, content)
	state.lua:SetAllPoints(content)
	state.lua:SetFrameLevel(level)

	state.luaIcons = { debuffs = {}, buffs = {}, defensives = {}, center = ensureLuaIcon(state.lua) }

	local key = button:GetName() or tostring(button)
	local ok, result = pcall(buildContainers, state, content)
	if ok then
		state.containers = result
		Auras.errors[key] = nil
	else
		Auras.errors[key] = tostring(result)
	end

	state.engine:SetShown(secret)
	state.lua:SetShown(not secret)

	state.events = CreateFrame("Frame", nil, button)
	state.events:SetScript("OnEvent", function(_, _, unit)
		markDirty(unit)
	end)

	button:HookScript("OnShow", function()
		markDirty(state.unit)
	end)

	states[button] = state
end

function Auras.AttachPreview(frame)
	if previewStates[frame] then
		return
	end
	local content = Buttons.Content(frame)
	if not content then
		return
	end
	previewStates[frame] = {
		content = content,
		luaIcons = { debuffs = {}, buffs = {}, defensives = {}, center = ensureLuaIcon(content) },
	}
end

function Auras.SetUnit(button, unit)
	local state = states[button]
	if not state then
		return
	end
	if state.unit and unitButtons[state.unit] then
		unitButtons[state.unit][button] = nil
	end
	state.unit = unit
	if unit then
		unitButtons[unit] = unitButtons[unit] or {}
		unitButtons[unit][button] = true
	end
	if state.containers then
		for _, container in pairs(state.containers) do
			pcall(container.SetUnit, container, unit)
		end
	end
	if state.events then
		state.events:UnregisterEvent("UNIT_AURA")
		if unit then
			state.events:RegisterUnitEvent("UNIT_AURA", unit)
		end
	end
	markDirty(unit)
end

function Auras.Configure(button, layoutKey)
	local state = states[button]
	local p = profile()
	local cfg = p and p.layouts[layoutKey]
	if not state or not cfg then
		return
	end
	state.layoutKey = layoutKey
	local la = cfg.auras
	local ga = p.auras

	if state.containers then
		configureContainers(state, la, ga)
	end
	configureEngineButtons(state, la, ga)
	configureLuaPool(state.lua, state.content, state.luaIcons, la)

	local auraTooltip = p.auraTooltip == true
	applyIconMouse(state.luaIcons.center, auraTooltip)
	for _, icon in ipairs(state.luaIcons.debuffs) do
		applyIconMouse(icon, auraTooltip)
	end
	for _, icon in ipairs(state.luaIcons.buffs) do
		applyIconMouse(icon, auraTooltip)
	end
	for _, icon in ipairs(state.luaIcons.defensives) do
		applyIconMouse(icon, auraTooltip)
	end
end

function Auras.InvalidateLists()
	listCache = {}
end

function Auras.IsSecret()
	return secret
end

local function applyPendingStyles()
	local p = profile()
	if not p then
		return
	end
	for _, state in pairs(states) do
		if state.pendingStyle and state.layoutKey then
			local cfg = p.layouts[state.layoutKey]
			if cfg then
				configureEngineButtons(state, cfg.auras, p.auras)
			end
		end
	end
end

local function syncMode()
	local isSecret = auraIsSecret()
	if isSecret ~= secret then
		secret = isSecret
		for button, state in pairs(states) do
			state.engine:SetShown(secret)
			state.lua:SetShown(not secret)
			if secret and state.containers then
				for _, container in pairs(state.containers) do
					pcall(container.UpdateAllAuras, container)
				end
				Buttons.SetDispelColor(button, nil)
			end
		end
		if not secret then
			for unit in pairs(unitButtons) do
				markDirty(unit)
			end
		end
	end
	-- Combat lockdown can end without a secret-mode transition; retry here so a
	-- style deferred by configureEngineButtons is not stranded.
	if not secret and not InCombatLockdown() then
		applyPendingStyles()
	end
end

function Auras.Start()
	auraEngineRunning = true
	secret = auraIsSecret()
	for _, state in pairs(states) do
		state.engine:SetShown(secret)
		state.lua:SetShown(not secret)
		if state.events and state.unit then
			state.events:UnregisterEvent("UNIT_AURA")
			state.events:RegisterUnitEvent("UNIT_AURA", state.unit)
		end
	end

	-- Units set before Start were not marked dirty while stopped; catch up now.
	for unit in pairs(unitButtons) do
		markDirty(unit)
	end

	if not moduleFrame then
		moduleFrame = CreateFrame("Frame", nil, UIParent)
	end
	moduleFrame:SetScript("OnEvent", function()
		syncMode()
	end)
	moduleFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
	moduleFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	moduleFrame:RegisterEvent("ENCOUNTER_START")
	moduleFrame:RegisterEvent("ENCOUNTER_END")

	ticker = C_Timer.NewTicker(0.5, syncMode)
end

function Auras.Stop()
	auraEngineRunning = false
	if moduleFrame then
		moduleFrame:UnregisterAllEvents()
		moduleFrame:SetScript("OnEvent", nil)
	end
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	if flushTimer then
		flushTimer:Cancel()
		flushTimer = nil
	end
	dirtyUnits = {}
	for _, state in pairs(states) do
		if state.events then
			state.events:UnregisterAllEvents()
		end
	end
end

function Auras.ShowSample(frame, layoutKey, sample)
	local state = previewStates[frame]
	local p = profile()
	local cfg = p and p.layouts[layoutKey]
	if not state or not cfg then
		return
	end
	state.layoutKey = layoutKey
	configureLuaPool(state.content, state.content, state.luaIcons, cfg.auras)
	local debuffs = (sample and sample.debuffs) or {}
	local buffs = (sample and sample.buffs) or {}
	local defensives = (sample and sample.defensives) or {}
	local center = sample and sample.center or nil
	renderIcons(state, cfg.auras, p.auras, nil, debuffs, buffs, defensives, center, true)
end

function Auras.ClearSample(frame)
	local state = previewStates[frame]
	if not state then
		return
	end
	for _, icon in ipairs(state.luaIcons.debuffs) do
		icon:Hide()
	end
	for _, icon in ipairs(state.luaIcons.buffs) do
		icon:Hide()
	end
	for _, icon in ipairs(state.luaIcons.defensives) do
		icon:Hide()
	end
	state.luaIcons.center:Hide()
end

local function idSetCount(ids)
	local n = 0
	for _ in pairs(ids) do
		n = n + 1
	end
	return n
end

local function sortedIdList(ids)
	local arr = {}
	for id in pairs(ids) do
		arr[#arr + 1] = id
	end
	table.sort(arr)
	local out = {}
	for i = 1, math.min(10, #arr) do
		out[i] = tostring(arr[i])
	end
	if #out == 0 then
		return "none"
	end
	return table.concat(out, ",")
end

local function sourceIdList(unit, filter)
	local ok, result = pcall(C_UnitAuras.GetUnitAuras, unit, filter)
	if not ok or type(result) ~= "table" then
		return "rejected"
	end
	local ids = {}
	for _, aura in ipairs(toPlain(result)) do
		if aura.spellId then
			ids[aura.spellId] = true
		end
	end
	return sortedIdList(ids)
end

ns.Debug:RegisterChecks("RaidFrames", function()
	return {
		{
			name = "auras apis",
			run = function()
				local missing = {}
				if type(CreateFrame) ~= "function" then
					missing[#missing + 1] = "CreateFrame"
				end
				if containerApi then
					for _, name in ipairs(CONTAINER_METHODS) do
						if not containerApi[name] then
							missing[#missing + 1] = name
						end
					end
				end
				if next(buttonApi) ~= nil then
					for _, name in ipairs(BUTTON_METHODS) do
						if buttonApi[name] == false then
							missing[#missing + 1] = name
						end
					end
				end
				if #missing == 0 then
					return "PASS"
				end
				return "INFO", unpack(missing)
			end,
		},
		{
			name = "auras containers",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				local firstError
				for _, err in pairs(Auras.errors) do
					firstError = firstError or err
				end
				if firstError then
					return "FAIL", firstError
				end
				local count = 0
				for _, state in pairs(states) do
					if state.containers then
						count = count + 1
					end
				end
				return "PASS", count
			end,
		},
		{
			name = "auras mode",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				for button, state in pairs(states) do
					if state.engine:IsShown() ~= secret or state.lua:IsShown() == secret then
						return "FAIL", button:GetName()
					end
				end
				return "PASS", secret
			end,
		},
		{
			name = "auras buff groups",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				local layoutKey
				for _, state in pairs(states) do
					if state.layoutKey then
						layoutKey = state.layoutKey
						break
					end
				end
				if not layoutKey then
					return "SKIP", "no configured button"
				end
				local p = profile()
				local la = p.layouts[layoutKey].auras
				local ga = p.auras
				local groups = buffGroups(la.buffMax)
				local fIds = defensiveIds()
				local defOn = la.defensives and next(fIds) ~= nil
				local userList = ga.buffs or {}
				local keys = {}
				for i, e in ipairs(userList) do
					if i > 8 then
						break
					end
					local key = L.EntryKey(e)
					if key then
						if e.mineOnly then
							key = key .. " (mine)"
						end
						keys[#keys + 1] = key
					end
				end
				local userStr = "none"
				if #userList > 0 then
					userStr = table.concat(keys, ",")
					if #userList > 8 then
						userStr = userStr .. ",+" .. (#userList - 8)
					end
				end
				return "INFO",
					"secret=" .. tostring(secret),
					"layout=" .. layoutKey,
					"buffs=" .. tostring(la.buffs),
					"ownOnly=" .. tostring(ga.ownBuffsOnly == true),
					"mine=" .. (groups.listMine.enabled and tostring(idSetCount(groups.listMine.ids)) or "off"),
					"any=" .. (groups.listAny.enabled and tostring(idSetCount(groups.listAny.ids)) or "off"),
					"def=" .. (defOn and tostring(idSetCount(fIds)) or "off"),
					"user=" .. userStr
			end,
		},
		{
			name = "auras buff sources",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				if secret then
					return "INFO", "secret"
				end
				local shownIds = {}
				for _, state in pairs(states) do
					if state.lua and state.lua:IsShown() and state.lastBuffs then
						for _, aura in ipairs(state.lastBuffs) do
							if aura.spellId then
								shownIds[aura.spellId] = true
							end
						end
					end
				end
				return "INFO",
					"shown=" .. sortedIdList(shownIds),
					"all=" .. sourceIdList("player", "HELPFUL"),
					"ric=" .. sourceIdList("player", L.FILTERS.buffsRaid)
			end,
		},
		{
			name = "auras filter tokens",
			run = function()
				if secret then
					return "INFO", "secret"
				end
				local rejected = {}
				for _, token in ipairs(L.FILTER_TOKENS) do
					local ok = pcall(C_UnitAuras.GetUnitAuras, "player", token)
					if not ok then
						rejected[#rejected + 1] = token
					end
				end
				if #rejected == 0 then
					return "INFO", "all accepted"
				end
				return "INFO", unpack(rejected)
			end,
		},
		{
			name = "auras readable",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				if secret then
					return "INFO", "secret"
				end
				for _, state in pairs(states) do
					if state.lua:IsShown() and state.lastDebuffs then
						local shown = 0
						for _, icon in ipairs(state.luaIcons.debuffs) do
							if icon:IsShown() then
								shown = shown + 1
							end
						end
						local expected = #state.lastDebuffs
						return (shown == expected) and "PASS" or "FAIL", shown, expected
					end
				end
				return "SKIP", "no shown button"
			end,
		},
		{
			name = "auras dispel textures",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				return "INFO", dispelTextureCount
			end,
		},
		{
			name = "auras curated spells",
			run = function()
				local total, failed = 0, {}
				for _, list in ipairs({ L.HEALER_BUFFS, L.DEFENSIVE_BUFFS }) do
					for _, id in ipairs(list) do
						total = total + 1
						local ok, name = pcall(C_Spell.GetSpellName, id)
						if not ok or type(name) ~= "string" or name == "" then
							failed[#failed + 1] = id
						end
					end
				end
				if #failed == 0 then
					return "PASS", total
				end
				return "FAIL", unpack(failed)
			end,
		},
		{
			name = "auras flow",
			run = function()
				local missing = {}
				for key in pairs(flowMissing) do
					missing[#missing + 1] = key
				end
				table.sort(missing)
				if #missing == 0 then
					return "INFO", "none"
				end
				return "INFO", unpack(missing)
			end,
		},
	}
end)
