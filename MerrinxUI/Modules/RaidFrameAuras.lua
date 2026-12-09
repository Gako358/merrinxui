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
local listSupport
local probeError
local probeContainer
local probeRunning = false
local lastProbeAttempt = 0
local auraEngineRunning = false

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

local function ensureLuaIcon(parent)
	local icon = CreateFrame("Frame", nil, parent)
	icon:EnableMouse(false)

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

local function setIconVisual(icon, texture, applications, start, duration)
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
end

local function applyIcon(icon, record, globalAuras, coloredBorder, isSample)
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
	setIconVisual(icon, record.icon, record.applications, start, duration)
	if coloredBorder then
		if globalAuras.dispelIconBorder then
			local r, g, b = L.DispelColor(record.dispelName)
			setEdgeColor(icon.edges, r, g, b)
		else
			setEdgeColor(icon.edges, 0, 0, 0)
		end
	end
	icon:Show()
end

local function renderIcons(state, la, globalAuras, debuffs, buffs, center, isSample)
	for i, icon in ipairs(state.luaIcons.debuffs) do
		applyIcon(icon, i <= la.debuffMax and debuffs[i] or nil, globalAuras, true, isSample)
	end
	for i, icon in ipairs(state.luaIcons.buffs) do
		applyIcon(icon, i <= la.buffMax and buffs[i] or nil, globalAuras, false, isSample)
	end
	applyIcon(state.luaIcons.center, center, globalAuras, true, isSample)
end

local function debuffIndex()
	if not listCache.debuffs then
		local p = profile()
		listCache.debuffs = L.Index(p and p.auras.debuffs or {}, families())
	end
	return listCache.debuffs
end

local function buffIndex()
	if not listCache.buffs then
		local p = profile()
		listCache.buffs = L.Index(p and p.auras.buffs or {}, families())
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

local function buffGroups(max)
	listCache.buffGroups = listCache.buffGroups or {}
	local cached = listCache.buffGroups[max]
	if not cached then
		local p = profile()
		cached = L.BuffGroups(p and p.auras.buffs or {}, families(), listSupport, max)
		listCache.buffGroups[max] = cached
	end
	return cached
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
	local mine = pcallAuras(unit, L.FILTERS.buffsMine)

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
	local mineIds = {}
	for _, a in ipairs(toPlain(mine)) do
		mineIds[a.auraInstanceID] = true
	end
	for _, a in ipairs(helpfulPlain) do
		a.category = mineIds[a.auraInstanceID] == true
	end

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
			listActive = #ga.buffs > 0,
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
	local r, g, b = L.DispelColor(dispelName)
	Buttons.SetDispelColor(button, r, g, b)

	state.lastDebuffs = debuffs
	renderIcons(state, la, ga, debuffs, buffs, center, false)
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
				local okAdd = pcall(button.AddDispelTypeTexture, button, edges[key], {
					visualStyle = L.DISPEL_STYLE_CUSTOM,
					showWhenHarmful = true,
					showWithoutDispelType = false,
				})
				if okAdd then
					dispelTextureCount = dispelTextureCount + 1
				end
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
			local edges = {}
			for _, key in ipairs({ "top", "bottom", "left", "right" }) do
				edges[key] = button:CreateTexture(nil, "OVERLAY")
				local okAdd = pcall(button.AddDispelTypeTexture, button, edges[key], {
					visualStyle = L.DISPEL_STYLE_CUSTOM,
					showWhenHarmful = true,
					showWithoutDispelType = false,
				})
				if okAdd then
					dispelTextureCount = dispelTextureCount + 1
				end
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
	containers.buffs:AddAuraGroup("category", L.FILTERS.buffsMine, {
		maxFrameCount = 1,
		initializeFrame = function(button)
			initAuraButton(state, button)
		end,
	})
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

	containers.dispel = newContainer(engine)
	containers.dispel:AddAuraGroup("dispel", L.FILTERS.dispelAny, {
		maxFrameCount = 1,
		initializeFrame = initDispelButton(state, content),
	})
	containers.dispel:SetPoint("CENTER", content, "CENTER")

	return containers
end

local function flowDirectionEnum(direction)
	if type(AnchorUtil) ~= "table" or type(AnchorUtil.FlowDirection) ~= "table" then
		return nil
	end
	if direction == "LEFT" then
		return AnchorUtil.FlowDirection.Left
	end
	return AnchorUtil.FlowDirection.Right
end

local function applyFlow(container, anchor)
	if type(container.SetFlowLayoutGrowthDirection) ~= "function" then
		return
	end
	local dir = flowDirectionEnum(L.AuraGrowth(anchor))
	if dir ~= nil then
		pcall(container.SetFlowLayoutGrowthDirection, container, dir, dir)
	end
end

local function styleGroupButtons(container, group, size, swipe, durationText, dispelIconBorder, registry)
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
			pcall(button.SetSize, button, size, size)
			local meta = registry[button]
			if meta and meta.cooldown then
				pcall(meta.cooldown.SetDrawSwipe, meta.cooldown, swipe)
				pcall(meta.cooldown.SetHideCountdownNumbers, meta.cooldown, not durationText)
			end
			if meta and meta.holder then
				pcall(meta.holder.SetShown, meta.holder, dispelIconBorder)
			end
		end
	end
end

local function configureContainers(state, la, ga)
	local c = state.containers
	local content = state.content

	local dpoint, drelPoint, dx, dy = L.AuraPoint(la.debuffAnchor, L.AURA_INSET)
	c.debuffs:ClearAllPoints()
	c.debuffs:SetPoint(dpoint, content, drelPoint, dx, dy)
	c.debuffs:SetAuraGroupFilterString("debuffs", L.DebuffFilter(ga.debuffScope))
	c.debuffs:SetAuraGroupMaxFrameCount("debuffs", la.debuffMax)
	c.debuffs:SetAuraGroupLayout("debuffs", {
		elementWidth = la.debuffSize,
		elementHeight = la.debuffSize,
		elementSpacing = L.AURA_SPACING,
	})
	c.debuffs:SetAuraGroupEnabled("debuffs", la.debuffs)
	applyFlow(c.debuffs, la.debuffAnchor)

	local bpoint, brelPoint, bx, by = L.AuraPoint(la.buffAnchor, L.AURA_INSET)
	c.buffs:ClearAllPoints()
	c.buffs:SetPoint(bpoint, content, brelPoint, bx, by)
	local groups = buffGroups(la.buffMax)

	c.buffs:SetAuraGroupFilterString("category", L.FILTERS.buffsMine)
	c.buffs:SetAuraGroupMaxFrameCount("category", groups.category.max)
	c.buffs:SetAuraGroupLayout("category", {
		elementWidth = la.buffSize,
		elementHeight = la.buffSize,
		elementSpacing = L.AURA_SPACING,
	})
	c.buffs:SetAuraGroupEnabled("category", la.buffs and groups.category.enabled)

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
	applyFlow(c.buffs, la.buffAnchor)

	local cpoint, crelPoint, cx, cy = L.AuraPoint("CENTER", L.AURA_INSET)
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
end

local function configureEngineButtons(state, la, ga)
	if not state.containers then
		return
	end
	if auraIsSecret() then
		state.pendingStyle = true
		return
	end
	state.pendingStyle = false
	local c = state.containers
	local border = ga.dispelIconBorder
	styleGroupButtons(c.debuffs, "debuffs", la.debuffSize, la.swipe, la.durationText, border, state.buttonMeta)
	styleGroupButtons(c.buffs, "category", la.buffSize, la.swipe, la.durationText, border, state.buttonMeta)
	styleGroupButtons(c.buffs, "listMine", la.buffSize, la.swipe, la.durationText, border, state.buttonMeta)
	styleGroupButtons(c.buffs, "listAny", la.buffSize, la.swipe, la.durationText, border, state.buttonMeta)
	styleGroupButtons(c.center, "center", la.centerSize, la.swipe, la.durationText, border, state.buttonMeta)
end

local function configureLuaPool(parent, anchor, luaIcons, la)
	ensurePool(luaIcons.debuffs, parent, la.debuffMax)
	ensurePool(luaIcons.buffs, parent, la.buffMax)

	local dpoint, drelPoint, dx, dy = L.AuraPoint(la.debuffAnchor, L.AURA_INSET)
	for i, icon in ipairs(luaIcons.debuffs) do
		local ox, oy = L.IconOffset(la.debuffAnchor, i, la.debuffSize, L.AURA_SPACING)
		icon:ClearAllPoints()
		icon:SetPoint(dpoint, anchor, drelPoint, dx + ox, dy + oy)
		icon:SetSize(la.debuffSize, la.debuffSize)
		icon.cooldown:SetDrawSwipe(la.swipe)
		icon.cooldown:SetHideCountdownNumbers(not la.durationText)
	end

	local bpoint, brelPoint, bx, by = L.AuraPoint(la.buffAnchor, L.AURA_INSET)
	for i, icon in ipairs(luaIcons.buffs) do
		local ox, oy = L.IconOffset(la.buffAnchor, i, la.buffSize, L.AURA_SPACING)
		icon:ClearAllPoints()
		icon:SetPoint(bpoint, anchor, brelPoint, bx + ox, by + oy)
		icon:SetSize(la.buffSize, la.buffSize)
		icon.cooldown:SetDrawSwipe(la.swipe)
		icon.cooldown:SetHideCountdownNumbers(not la.durationText)
	end

	local cpoint, crelPoint, cx, cy = L.AuraPoint("CENTER", L.AURA_INSET)
	luaIcons.center:ClearAllPoints()
	luaIcons.center:SetPoint(cpoint, anchor, crelPoint, cx, cy)
	luaIcons.center:SetSize(la.centerSize, la.centerSize)
	luaIcons.center.cooldown:SetDrawSwipe(la.swipe)
	luaIcons.center.cooldown:SetHideCountdownNumbers(not la.durationText)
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

	state.luaIcons = { debuffs = {}, buffs = {}, center = ensureLuaIcon(state.lua) }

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
		luaIcons = { debuffs = {}, buffs = {}, center = ensureLuaIcon(content) },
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
end

function Auras.InvalidateLists()
	listCache = {}
end

function Auras.ListSupport()
	return listSupport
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

local function ensureProbeContainer()
	if probeContainer then
		return probeContainer
	end
	local ok, result = pcall(function()
		local holder = CreateFrame("Frame", nil, UIParent)
		holder:SetSize(1, 1)
		holder:SetPoint("CENTER", UIParent, "CENTER", -10000, -10000)
		holder:SetAlpha(0)
		local container = CreateFrame("AuraContainer", nil, holder, "CustomAuraContainerTemplate")
		container:SetSize(1, 1)
		container:AddAuraGroup("probe", "HELPFUL", {
			maxFrameCount = 1,
			candidateFilters = { includeSpellIDs = {} },
		})
		container:SetAuraGroupEnabled("probe", false)
		container:SetUnit("player")
		return container
	end)
	if not ok then
		probeError = tostring(result)
		return nil
	end
	probeContainer = result
	return probeContainer
end

local function firstPlayerBuffId()
	local ok, auras = pcall(C_UnitAuras.GetUnitAuras, "player", "HELPFUL")
	if not ok or type(auras) ~= "table" then
		return nil
	end
	for _, aura in ipairs(toPlain(auras)) do
		if aura.spellId then
			return aura.spellId
		end
	end
	return nil
end

local function probeStep(container, ids, expected, onDone)
	local ok = pcall(function()
		container:SetAuraGroupCandidateFilters("probe", { includeSpellIDs = ids })
		container:SetAuraGroupEnabled("probe", true)
		container:UpdateAllAuras()
	end)
	if not ok then
		onDone(nil, "probe configure failed")
		return
	end
	C_Timer.NewTimer(0.1, function()
		local okCount, count = pcall(container.GetAuraGroupFrameCount, container, "probe")
		pcall(container.SetAuraGroupEnabled, container, "probe", false)
		if not okCount or type(count) ~= "number" then
			onDone(nil, "probe read failed")
			return
		end
		onDone(count == expected, nil)
	end)
end

local function finishProbe(hit, missOrErr, isError)
	probeRunning = false
	if isError then
		listSupport = false
		probeError = missOrErr
		return
	end
	probeError = nil
	local wasSupported = listSupport == true
	listSupport = hit and missOrErr
	if listSupport == true and not wasSupported then
		local m = ns.addon:GetModule("RaidFrames", true)
		if m then
			m:Refresh()
		end
	end
end

local function runProbe()
	if probeRunning then
		return
	end
	local spellId = firstPlayerBuffId()
	if not spellId then
		listSupport = nil
		return
	end
	local container = ensureProbeContainer()
	if not container then
		listSupport = false
		return
	end
	probeRunning = true
	probeStep(container, { [spellId] = true }, 1, function(hit, err)
		if err then
			finishProbe(nil, err, true)
			return
		end
		probeStep(container, { [L.PROBE_ABSENT_SPELL] = true }, 0, function(miss, err2)
			if err2 then
				finishProbe(nil, err2, true)
				return
			end
			finishProbe(hit, miss, false)
		end)
	end)
end

local function maybeRunProbe()
	if secret or listSupport == true then
		return
	end
	if InCombatLockdown() then
		return
	end
	local now = GetTime()
	if now - lastProbeAttempt < 30 then
		return
	end
	lastProbeAttempt = now
	runProbe()
end

local function syncMode()
	local isSecret = auraIsSecret()
	if isSecret == secret then
		return
	end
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
		applyPendingStyles()
		maybeRunProbe()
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
	moduleFrame:SetScript("OnEvent", function(_, event)
		if event == "UNIT_AURA" then
			maybeRunProbe()
		else
			syncMode()
		end
	end)
	moduleFrame:RegisterEvent("PLAYER_REGEN_DISABLED")
	moduleFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
	moduleFrame:RegisterEvent("ENCOUNTER_START")
	moduleFrame:RegisterEvent("ENCOUNTER_END")
	moduleFrame:RegisterUnitEvent("UNIT_AURA", "player")

	if not secret then
		maybeRunProbe()
	end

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
	local center = sample and sample.center or nil
	renderIcons(state, cfg.auras, p.auras, debuffs, buffs, center, true)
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
	state.luaIcons.center:Hide()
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
			name = "auras list support",
			run = function()
				local m = ns.addon:GetModule("RaidFrames", true)
				if not (m and m:IsEnabled()) then
					return "SKIP", "module disabled"
				end
				return "INFO", tostring(listSupport), probeError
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
	}
end)
