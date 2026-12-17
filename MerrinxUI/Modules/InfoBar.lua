local addonName, ns = ...

local L = ns.InfoBarLogic
local FontLogic = ns.FontLogic

local InfoBar = ns.addon:NewModule("InfoBar", "AceEvent-3.0")

local BAR_HEIGHT = 24
local HANDLE_HEIGHT = 8
local CELL_GAP = 12
local ICON_SIZE = 14

local defaults = {
	profile = {
		enabled = true,
		edge = "TOP",
		x = 0,
		pinned = true,
		delay = 3,
		scale = 100,
		alpha = 100,
		color = { r = 11 / 255, g = 10 / 255, b = 9 / 255 },
		font = FontLogic.GLOBAL,
		fontSize = 12,
		order = L.DEFAULT_ORDER,
		hidden = {
			["blz:character"] = true,
			["blz:spellbook"] = true,
			["blz:talents"] = true,
			["blz:quests"] = true,
			["blz:lfg"] = true,
			["blz:calendar"] = true,
		},
	},
	global = {
		gold = {},
	},
}

local function edgePoint(edge)
	if edge == "BOTTOM" then
		return "BOTTOM"
	end
	return "TOP"
end

local function normalizeColor(color)
	if type(color) ~= "table" then
		return 11 / 255, 10 / 255, 9 / 255
	end
	return ns.OptionsLogic.NormalizeColor(color.r, color.g, color.b, 1)
end

local function isMenuAvailable()
	return type(MenuUtil) == "table" and type(MenuUtil.CreateContextMenu) == "function"
end

local function onFoldUpdate()
	InfoBar:EvaluateFold(false)
end

function InfoBar:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("InfoBar", defaults)
	self.db.profile.order = L.NormalizeOrder(self.db.profile.order, L.DEFAULT_ORDER)
	self.db.profile.scale = L.ClampScale(self.db.profile.scale)
	self.db.profile.alpha = L.ClampAlpha(self.db.profile.alpha)
	self.db.profile.hidden = type(self.db.profile.hidden) == "table" and self.db.profile.hidden or {}
	self:SetEnabledState(self.db.profile.enabled)

	self.session = { startMoney = 0 }
	self.frame = nil
	self.handle = nil
	self.content = nil
	self.cells = {}
	self.secureButtons = {}
	self.securePending = false
	self.registeredElementEvents = {}
	self.visibleSpecs = {}
	self.visibleKeys = {}
	self.ticker = nil
	self.open = true
	self.hovering = false
	self.leftAt = 0
	self.dragKey = nil
	self.dragging = false
	self.elementMap = nil
	self.foldPolling = nil
end

function InfoBar:OnEnable()
	self:Build()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "Refresh")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")
	self:OnEnteringWorld()
	self:Refresh()
end

function InfoBar:OnDisable()
	self:UnregisterAllEvents()
	self:StopTicker()
	self:ClearElementEvents()
	if self.frame then
		self.frame:Hide()
	end
	if self.handle then
		self.handle:Hide()
	end
	self:QueueSecureOverlay()
end

function InfoBar:Refresh()
	if self.db.profile.enabled then
		if not self:IsEnabled() then
			self:Enable()
			return
		end
		self.db.profile.order = L.NormalizeOrder(self.db.profile.order, L.DEFAULT_ORDER)
		self.db.profile.scale = L.ClampScale(self.db.profile.scale)
		self.db.profile.alpha = L.ClampAlpha(self.db.profile.alpha)
		self:ApplyStyle()
		self:EvaluateFold(true)
		self:Render()
	else
		if self:IsEnabled() then
			self:Disable()
		end
	end
end

function InfoBar:OnMediaChanged(_, mediatype, key)
	if mediatype == "font" and (key == nil or key == ns.Media:Resolve("font", self.db.profile.font)) then
		self:ApplyStyle()
		self:Render()
	end
end

function InfoBar:Build()
	if self.frame then
		return
	end

	local frame = CreateFrame("Frame", addonName .. "InfoBar", UIParent, "BackdropTemplate")
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	frame:SetBackdropBorderColor(0, 0, 0, 1)
	frame:SetHeight(BAR_HEIGHT)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetScript("OnEnter", function()
		self.hovering = true
		self:EvaluateFold(false)
	end)
	frame:SetScript("OnLeave", function()
		self.hovering = false
		self.leftAt = GetTime()
	end)
	frame:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then
			self:OpenMenu(frame)
		end
	end)
	self.frame = frame

	local content = CreateFrame("Frame", nil, frame)
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, 0)
	content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 0)
	self.content = content

	local handle = CreateFrame("Button", addonName .. "InfoBarHandle", UIParent, "BackdropTemplate")
	handle:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	handle:SetBackdropBorderColor(0, 0, 0, 1)
	handle:SetSize(64, HANDLE_HEIGHT)
	handle:EnableMouse(true)
	handle:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	handle:SetScript("OnEnter", function()
		self.hovering = true
		self:EvaluateFold(false)
	end)
	handle:SetScript("OnLeave", function()
		self.hovering = false
		self.leftAt = GetTime()
	end)
	handle:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then
			self:OpenMenu(handle)
		end
	end)
	self.handle = handle

	self:ApplyStyle()
end

function InfoBar:OnEnteringWorld()
	if type(GetMoney) == "function" then
		self.session.startMoney = GetMoney() or 0
	else
		self.session.startMoney = 0
	end
	self:Render()
end

function InfoBar:Context()
	return {
		db = self.db,
		now = GetTime(),
		session = self.session,
	}
end

function InfoBar:GetElementsMap()
	if self.elementMap then
		return self.elementMap
	end
	local source = ns.InfoBarElements or {}
	local map = {}
	for key, spec in pairs(source) do
		if type(spec) == "table" and type(spec.key) == "string" then
			map[spec.key] = spec
		elseif type(key) == "string" and type(spec) == "table" then
			spec.key = spec.key or key
			map[key] = spec
		end
	end
	for _, spec in ipairs(source) do
		if type(spec) == "table" and type(spec.key) == "string" then
			map[spec.key] = spec
		end
	end
	self.elementMap = map
	return map
end

function InfoBar:OrderedSpecs()
	local source = self:GetElementsMap()
	local order = L.NormalizeOrder(self.db.profile.order, L.DEFAULT_ORDER)
	local ctx = self:Context()
	local hidden = self.db.profile.hidden
	local specs = {}
	local keys = {}
	for _, key in ipairs(order) do
		local spec = source[key]
		if type(spec) == "table" and hidden[key] ~= true then
			local shown = true
			if type(spec.available) == "function" then
				local ok, value = pcall(spec.available, ctx)
				shown = ok and value ~= false
			end
			if shown then
				specs[#specs + 1] = spec
				keys[#keys + 1] = key
			end
		end
	end
	self.visibleSpecs = specs
	self.visibleKeys = keys
	return specs, keys
end

function InfoBar:ApplyStyle()
	if not self.frame then
		return
	end
	local profile = self.db.profile
	local r, g, b = normalizeColor(profile.color)
	local alpha = L.ClampAlpha(profile.alpha) / 100

	self.frame:SetScale(L.ClampScale(profile.scale) / 100)
	self.handle:SetScale(L.ClampScale(profile.scale) / 100)
	self.frame:SetBackdropColor(r, g, b, alpha)
	self.handle:SetBackdropColor(r, g, b, alpha)
	self.frame:SetAlpha(alpha)
	self.handle:SetAlpha(alpha)

	self:ApplyPosition()
	for _, cell in ipairs(self.cells) do
		ns.Media:SetFont(cell.text, profile.font, profile.fontSize, "OUTLINE")
	end
end

function InfoBar:ApplyPosition()
	if not self.frame then
		return
	end
	local point = edgePoint(self.db.profile.edge)
	local x = tonumber(self.db.profile.x) or 0

	self.frame:ClearAllPoints()
	self.handle:ClearAllPoints()
	if point == "TOP" then
		self.frame:SetPoint("TOP", UIParent, "TOP", x, -2)
		self.handle:SetPoint("TOP", UIParent, "TOP", x, -2)
	else
		self.frame:SetPoint("BOTTOM", UIParent, "BOTTOM", x, 2)
		self.handle:SetPoint("BOTTOM", UIParent, "BOTTOM", x, 2)
	end
end

function InfoBar:Cell(i)
	local cell = self.cells[i]
	if cell then
		return cell
	end

	cell = CreateFrame("Button", nil, self.content)
	cell:SetHeight(BAR_HEIGHT)
	cell:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	cell:RegisterForDrag("LeftButton")
	cell:SetScript("OnClick", function(owner, button)
		if button == "RightButton" then
			self:OpenMenu(owner)
			return
		end
		local spec = owner.spec
		local clickFn = type(spec) == "table" and (type(spec.click) == "function" and spec.click or spec.onClick)
		if type(clickFn) == "function" then
			pcall(clickFn, button, self:Context())
		end
	end)
	cell:SetScript("OnEnter", function(owner)
		self.hovering = true
		self:EvaluateFold(false)
		self:ShowTooltip(owner)
	end)
	cell:SetScript("OnLeave", function()
		GameTooltip:Hide()
		self.hovering = false
		self.leftAt = GetTime()
	end)
	cell:SetScript("OnDragStart", function(owner)
		self:StartReorder(owner)
	end)
	cell:SetScript("OnDragStop", function(owner)
		self:StopReorder(owner)
	end)

	cell.icon = cell:CreateTexture(nil, "ARTWORK")
	cell.icon:SetSize(ICON_SIZE, ICON_SIZE)
	cell.icon:SetPoint("LEFT", 0, 0)
	cell.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	cell.text = cell:CreateFontString(nil, "OVERLAY")
	cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 4, 0)
	cell.text:SetJustifyH("LEFT")

	self.cells[i] = cell
	return cell
end

function InfoBar:ShowTooltip(cell)
	local spec = cell and cell.spec
	if type(spec) ~= "table" then
		return
	end
	local point = edgePoint(self.db.profile.edge) == "TOP" and "ANCHOR_TOP" or "ANCHOR_BOTTOM"
	GameTooltip:SetOwner(cell, point)
	GameTooltip:SetText(spec.label or spec.key or "InfoBar", 1, 0.82, 0)
	if type(spec.tooltip) == "function" then
		pcall(spec.tooltip, GameTooltip, self:Context())
	end
	GameTooltip:Show()
end

function InfoBar:Render()
	if not self:IsEnabled() or not self.frame then
		return
	end

	local specs = self:OrderedSpecs()
	local profile = self.db.profile
	local width = 16
	for i, spec in ipairs(specs) do
		local cell = self:Cell(i)
		cell.spec = spec
		cell.key = spec.key
		ns.Media:SetFont(cell.text, profile.font, profile.fontSize, "OUTLINE")

		local text, r, g, b = "", 1, 1, 1
		local textFn = type(spec.text) == "function" and spec.text or spec.update
		if type(textFn) == "function" then
			local ok, value, rr, gg, bb = pcall(textFn, self:Context())
			if ok and value ~= nil then
				text = tostring(value)
				r = tonumber(rr) or r
				g = tonumber(gg) or g
				b = tonumber(bb) or b
			elseif not ok then
				text = "?"
			end
		end
		cell.text:SetText(text)
		cell.text:SetTextColor(r, g, b)

		if spec.icon then
			cell.icon:SetTexture(spec.icon)
			cell.icon:Show()
			cell.text:ClearAllPoints()
			cell.text:SetPoint("LEFT", cell.icon, "RIGHT", 4, 0)
		else
			cell.icon:Hide()
			cell.text:ClearAllPoints()
			cell.text:SetPoint("LEFT", cell, "LEFT", 0, 0)
		end

		local iconWidth = spec.icon and (ICON_SIZE + 4) or 0
		local textWidth = math.ceil(cell.text:GetStringWidth() or 0)
		local cellWidth = math.max(20, iconWidth + textWidth)
		cell:SetWidth(cellWidth)
		cell:ClearAllPoints()
		if i == 1 then
			cell:SetPoint("LEFT", self.content, "LEFT", 0, 0)
		else
			cell:SetPoint("LEFT", self.cells[i - 1], "RIGHT", CELL_GAP, 0)
		end
		cell:Show()
		width = width + cellWidth + CELL_GAP
	end

	for i = #specs + 1, #self.cells do
		self.cells[i]:Hide()
	end

	self.frame:SetWidth(math.max(80, width))
	self:SyncElementEvents()
	self:UpdateTicker()
	self:QueueSecureOverlay()
end

function InfoBar:StartReorder(cell)
	if not IsShiftKeyDown() then
		return
	end
	self.dragging = true
	self.dragKey = cell.key
	cell:SetAlpha(0.4)
end

function InfoBar:DropIndex()
	local cx = select(1, GetCursorPosition())
	if type(cx) ~= "number" then
		return #self.visibleSpecs
	end
	for i = 1, #self.visibleSpecs do
		local cell = self.cells[i]
		local left = cell and cell:GetLeft()
		local width = cell and cell:GetWidth()
		if left and width and cx / cell:GetEffectiveScale() < left + width / 2 then
			return i
		end
	end
	return #self.visibleSpecs
end

function InfoBar:StopReorder(cell)
	if not self.dragging then
		return
	end
	self.dragging = false
	cell:SetAlpha(1)
	if type(self.dragKey) ~= "string" then
		return
	end
	local from, to
	for i, key in ipairs(self.db.profile.order) do
		if key == self.dragKey then
			from = i
		end
	end
	local targetKey = self.visibleKeys[self:DropIndex()]
	if targetKey then
		for i, key in ipairs(self.db.profile.order) do
			if key == targetKey then
				to = i
				break
			end
		end
	else
		to = #self.db.profile.order
	end
	if from and to then
		self.db.profile.order = L.Move(self.db.profile.order, from, to)
	end
	self.dragKey = nil
	self:Render()
end

function InfoBar:OpenMenu(owner)
	if not isMenuAvailable() then
		return
	end
	MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateButton(self.db.profile.pinned and "Unpin" or "Pin", function()
			self.db.profile.pinned = not self.db.profile.pinned
			if self.db.profile.pinned then
				self.open = true
			end
			self:EvaluateFold(true)
			self:Render()
		end)
		for _, key in ipairs(L.DEFAULT_ORDER) do
			local spec = self:GetElementsMap()[key]
			local label = (spec and spec.label) or key
			local shown = self.db.profile.hidden[key] ~= true
			root:CreateButton((shown and "[x] " or "[ ] ") .. label, function()
				self.db.profile.hidden[key] = shown and true or nil
				self:Render()
			end)
		end
	end)
end

function InfoBar:EvaluateFold(force)
	if not self:IsEnabled() or not self.frame then
		return
	end
	local poll = not self.db.profile.pinned
	if poll ~= self.foldPolling then
		self.foldPolling = poll
		self.frame:SetScript("OnUpdate", poll and onFoldUpdate or nil)
	end
	local hovering = self.hovering or ns.Mover:IsUnlocked()
	local state = L.FoldState(self.db.profile.pinned, hovering, self.leftAt, GetTime(), self.db.profile.delay)
	local wantOpen = state == "open"
	if force or wantOpen ~= self.open then
		self.open = wantOpen
		if wantOpen then
			self.frame:Show()
			self.content:Show()
			self.handle:Hide()
			self:Render()
		else
			self.content:Hide()
			self.frame:Hide()
			self.handle:Show()
			self:QueueSecureOverlay()
		end
		self:UpdateTicker()
	end
end

function InfoBar:OnElementEvent()
	self:Render()
end

function InfoBar:ClearElementEvents()
	for eventName in pairs(self.registeredElementEvents) do
		self:UnregisterEvent(eventName)
		self.registeredElementEvents[eventName] = nil
	end
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
end

function InfoBar:SyncElementEvents()
	local wanted = {}
	for _, spec in ipairs(self.visibleSpecs) do
		for _, eventName in ipairs(spec.events or {}) do
			wanted[eventName] = true
		end
	end

	for eventName in pairs(self.registeredElementEvents) do
		if not wanted[eventName] then
			self:UnregisterEvent(eventName)
			self.registeredElementEvents[eventName] = nil
		end
	end

	for eventName in pairs(wanted) do
		if eventName ~= "PLAYER_ENTERING_WORLD" and not self.registeredElementEvents[eventName] then
			self:RegisterEvent(eventName, "OnElementEvent")
			self.registeredElementEvents[eventName] = true
		end
	end
end

function InfoBar:NeedsTick()
	if not self.open or not self.frame:IsShown() then
		return false
	end
	for _, spec in ipairs(self.visibleSpecs) do
		if spec.tick then
			return true
		end
	end
	return false
end

function InfoBar:StopTicker()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function InfoBar:UpdateTicker()
	if self:NeedsTick() then
		if not self.ticker then
			self.ticker = C_Timer.NewTicker(1, function()
				self:Render()
			end)
		end
	else
		self:StopTicker()
	end
end

function InfoBar:SecureButton(i)
	local button = self.secureButtons[i]
	if button then
		return button
	end
	button = CreateFrame("Button", addonName .. "InfoBarSecure" .. i, UIParent, "SecureActionButtonTemplate")
	button:RegisterForClicks("AnyUp", "AnyDown")
	button:SetFrameStrata("HIGH")
	button:SetFrameLevel(self.frame:GetFrameLevel() + 8)
	button:SetScript("OnClick", function(_, buttonName)
		if buttonName == "RightButton" then
			self:OpenMenu(self.frame)
		end
	end)
	button:Hide()
	self.secureButtons[i] = button
	return button
end

function InfoBar:QueueSecureOverlay()
	self.securePending = not ns.Combat:Run("InfoBar:SecureOverlay", function()
		self.securePending = false
		self:ApplySecureOverlay()
	end)
end

function InfoBar:ApplySecureOverlay()
	local ctx = self:Context()
	local shown = 0
	for i, spec in ipairs(self.visibleSpecs) do
		local attrs
		if self.open and type(spec.secure) == "function" then
			local ok, value = pcall(spec.secure, ctx)
			if ok and type(value) == "table" then
				attrs = value
			end
		end
		local cell = self.cells[i]
		local x, y
		if cell then
			x, y = cell:GetCenter()
		end
		if attrs and type(x) == "number" and type(y) == "number" and not issecretvalue(x) and not issecretvalue(y) then
			shown = shown + 1
			local button = self:SecureButton(shown)
			button:SetAttribute("type", nil)
			for key, value in pairs(attrs) do
				button:SetAttribute(key, value)
			end
			local ratio = cell:GetEffectiveScale() / button:GetEffectiveScale()
			button:ClearAllPoints()
			button:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * ratio, y * ratio)
			button:SetSize(cell:GetWidth() * ratio, cell:GetHeight() * ratio)
			button:Show()
		end
	end
	for i = shown + 1, #self.secureButtons do
		self.secureButtons[i]:Hide()
	end
end

function InfoBar:GetTabOptions()
	local ib = self
	local function get(key)
		return function()
			return ib.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			ib.db.profile[key] = value
			ib:Refresh()
		end
	end

	local args = {
		enabled = {
			type = "toggle",
			name = "Enabled",
			order = 1,
			get = get("enabled"),
			set = set("enabled"),
		},
		edge = {
			type = "select",
			name = "Edge",
			order = 2,
			values = { TOP = "Top", BOTTOM = "Bottom" },
			get = get("edge"),
			set = set("edge"),
		},
		x = {
			type = "range",
			name = "Horizontal offset",
			order = 3,
			min = -1200,
			max = 1200,
			step = 1,
			get = function()
				return tonumber(ib.db.profile.x) or 0
			end,
			set = set("x"),
		},
		pinned = {
			type = "toggle",
			name = "Pinned",
			order = 4,
			get = get("pinned"),
			set = set("pinned"),
		},
		delay = {
			type = "range",
			name = "Fold delay",
			order = 5,
			min = 1,
			max = 10,
			step = 0.5,
			get = get("delay"),
			set = set("delay"),
		},
		scale = {
			type = "range",
			name = "Scale",
			order = 6,
			min = 50,
			max = 150,
			step = 1,
			get = function()
				return L.ClampScale(ib.db.profile.scale)
			end,
			set = function(_, value)
				ib.db.profile.scale = L.ClampScale(value)
				ib:Refresh()
			end,
		},
		alpha = {
			type = "range",
			name = "Alpha",
			order = 7,
			min = 10,
			max = 100,
			step = 1,
			get = function()
				return L.ClampAlpha(ib.db.profile.alpha)
			end,
			set = function(_, value)
				ib.db.profile.alpha = L.ClampAlpha(value)
				ib:Refresh()
			end,
		},
		color = {
			type = "color",
			name = "Color",
			order = 8,
			get = function()
				local c = ib.db.profile.color
				return c.r, c.g, c.b
			end,
			set = function(_, r, g, b)
				ib.db.profile.color = { r = r, g = g, b = b }
				ib:Refresh()
			end,
		},
		font = {
			type = "select",
			name = "Font",
			order = 9,
			dialogControl = "LSM30_Font",
			values = function()
				return ns.Media:Values("font", ib.db.profile.font)
			end,
			get = get("font"),
			set = set("font"),
		},
		fontSize = {
			type = "range",
			name = "Font size",
			order = 10,
			min = 8,
			max = 24,
			step = 1,
			get = get("fontSize"),
			set = set("fontSize"),
		},
	}

	return { type = "group", name = "InfoBar", args = args }
end

function InfoBar:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local checks = {
					CreateFrame = CreateFrame,
					GetTime = GetTime,
					InCombatLockdown = InCombatLockdown,
					GetMoney = GetMoney,
					["C_Timer.NewTicker"] = C_Timer and C_Timer.NewTicker,
					["MenuUtil.CreateContextMenu"] = MenuUtil and MenuUtil.CreateContextMenu,
				}
				local missing = {}
				for name, fn in pairs(checks) do
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end
				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "frame",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return "INFO", self.open, #self.visibleSpecs, self.securePending
			end,
		},
	}
end
