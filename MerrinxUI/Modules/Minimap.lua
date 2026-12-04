local addonName, ns = ...

local MinimapLogic = ns.MinimapLogic
local unpack = unpack

local Module = ns.addon:NewModule("Minimap", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		button = true,
		color = "teal",
		size = 100,
		angle = 225,
		collect = true,
		direction = "auto",
		barPosition = { point = "TOPRIGHT", x = -220, y = -20 },
	},
}

local noop = function() end
local probe = CreateFrame("Frame")
local realSetPoint = probe.SetPoint
local realClearAllPoints = probe.ClearAllPoints
local realSetParent = probe.SetParent
local realSetStrata = probe.SetFrameStrata
local realSetLevel = probe.SetFrameLevel

local function getAngle(y, x)
	if math.atan2 then
		return math.atan2(y, x)
	end
	if x == 0 then
		return y >= 0 and math.pi / 2 or -math.pi / 2
	end
	local angle = math.atan(y / x)
	if x < 0 then
		angle = angle + math.pi
	end
	return angle
end

local function clamp(v, minValue, maxValue)
	if v < minValue then
		return minValue
	end
	if v > maxValue then
		return maxValue
	end
	return v
end

local function shape()
	if type(GetMinimapShape) ~= "function" then
		return "ROUND"
	end
	return GetMinimapShape() or "ROUND"
end

function Module:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Minimap", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.collected = {}
	self.hooked = {}
	self.scanPending = false
	self.hookedMinimap = false
end

function Module:BuildButton()
	if self.button then
		return
	end

	local button = CreateFrame("Button", addonName .. "MinimapButton", Minimap)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel((Minimap:GetFrameLevel() or 0) + 8)
	button:RegisterForClicks("LeftButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetClampedToScreen(true)

	button:SetScript("OnClick", function(_, mouse)
		if mouse == "LeftButton" then
			ns.addon:OpenOptions()
		end
	end)

	button:SetScript("OnDragStart", function(owner)
		owner.dragging = true
		owner:SetScript("OnUpdate", function()
			self:UpdateDragging()
		end)
	end)

	button:SetScript("OnDragStop", function(owner)
		owner.dragging = false
		owner:SetScript("OnUpdate", nil)
	end)

	button:SetScript("OnHide", function(owner)
		owner.dragging = false
		owner:SetScript("OnUpdate", nil)
	end)

	local ring = button:CreateTexture(nil, "ARTWORK")
	ring:SetAllPoints()
	ring:SetTexture(ns.Media:Icon("ringThick"))
	self.ring = ring

	local cog = button:CreateTexture(nil, "OVERLAY")
	cog:SetTexture(ns.Media:Icon("settings"))
	self.cog = cog

	self.button = button
end

function Module:BuildCollector()
	if self.bar then
		return
	end

	local bar = CreateFrame("Frame", addonName .. "MinimapCollector", UIParent, "BackdropTemplate")
	bar:SetFrameStrata("MEDIUM")
	bar:SetFrameLevel(2)
	bar:SetClampedToScreen(true)
	bar:EnableMouse(true)
	bar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	bar:SetBackdropColor(0.06, 0.06, 0.06, 0.95)
	bar:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
	bar:Hide()

	bar.empty = bar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	bar.empty:SetPoint("CENTER")
	bar.empty:SetText("No minimap buttons found")

	self.bar = bar

	ns.Mover:Register(bar, "Minimap buttons", function()
		return self.db.profile.barPosition
	end)
	if self:IsEnabled() then
		ns.Mover:Apply(bar)
	end
end

function Module:UpdateDragging()
	if not self.button or not self.button.dragging then
		return
	end

	local mx, my = Minimap:GetCenter()
	if not mx or not my then
		return
	end

	local scale = UIParent:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	cx, cy = cx / scale, cy / scale

	local angle = math.deg(getAngle(cy - my, cx - mx))
	if angle < 0 then
		angle = angle + 360
	end

	self.db.profile.angle = angle
	self:PlaceButton()
end

function Module:PlaceButton()
	if not self.button then
		return
	end

	local p = self.db.profile
	local size = clamp(tonumber(p.size) or 100, 60, 150)
	local scale = size / 100
	self.button:SetSize(31 * scale, 31 * scale)
	self.cog:SetSize(13 * scale, 13 * scale)
	self.cog:SetPoint("CENTER", self.button, "CENTER", 0, 0)

	local color = MinimapLogic.COLORS[p.color] or MinimapLogic.COLORS.teal
	self.ring:SetVertexColor(color[1], color[2], color[3])

	local half = (Minimap:GetWidth() or 140) / 2
	local radius = half + 5
	local ox, oy = MinimapLogic.AngleToOffset(p.angle, radius)

	if shape() == "SQUARE" then
		local m = math.max(math.abs(ox), math.abs(oy))
		if m > 0 then
			ox = ox / m * (half + 4)
			oy = oy / m * (half + 4)
		end
	end

	self.button:ClearAllPoints()
	self.button:SetPoint("CENTER", Minimap, "CENTER", ox, oy)
end

function Module:CandidateInfo(frame)
	if not frame or frame == self.button or frame == self.bar then
		return nil
	end
	if frame.IsForbidden and frame:IsForbidden() then
		return nil
	end
	local name = frame.GetName and frame:GetName()
	if type(name) ~= "string" or name == "" then
		return nil
	end
	local clickable = (frame.IsObjectType and frame:IsObjectType("Button"))
		or (frame.HasScript and frame:HasScript("OnMouseUp") and frame:GetScript("OnMouseUp"))
	if not clickable then
		return nil
	end
	return {
		name = name,
		width = frame:GetWidth() or 0,
		height = frame:GetHeight() or 0,
	}
end

function Module:IsFrameCandidate(frame)
	local info = self:CandidateInfo(frame)
	return info ~= nil and MinimapLogic.IsCandidate(info)
end

function Module:HookCollected(frame)
	if self.hooked[frame] or not frame.HookScript then
		return
	end
	self.hooked[frame] = true
	frame:HookScript("OnShow", function()
		if self.collected[frame] then
			self:LayoutCollected()
		end
	end)
	frame:HookScript("OnHide", function()
		if self.collected[frame] then
			self:LayoutCollected()
		end
	end)
end

function Module:Collect(frame)
	if self.collected[frame] or not self.bar then
		return
	end

	local state = {
		parent = frame:GetParent(),
		scale = frame:GetScale(),
		strata = frame:GetFrameStrata(),
		level = frame:GetFrameLevel(),
		points = {},
	}

	if frame.IsFrameStrataFixed and frame.SetFixedFrameStrata then
		state.fixedStrata = frame:IsFrameStrataFixed()
		frame:SetFixedFrameStrata(false)
	end
	if frame.IsFrameLevelFixed and frame.SetFixedFrameLevel then
		state.fixedLevel = frame:IsFrameLevelFixed()
		frame:SetFixedFrameLevel(false)
	end

	for i = 1, (frame:GetNumPoints() or 0) do
		state.points[i] = { frame:GetPoint(i) }
	end

	self.collected[frame] = state
	frame.SetPoint = noop
	frame.ClearAllPoints = noop
	frame.SetParent = noop
	frame.SetFrameStrata = noop
	frame.SetFrameLevel = noop
	realSetParent(frame, self.bar)
	realSetStrata(frame, "MEDIUM")
	realSetLevel(frame, math.max(self.bar:GetFrameLevel() + 5, frame:GetFrameLevel() or 0))
	if frame.SetAlpha then
		frame:SetAlpha(1)
	end
	local size = math.max(frame:GetWidth() or 31, frame:GetHeight() or 31)
	frame:SetScale(size > 0 and math.min(1, 31 / size) or 1)
	self:HookCollected(frame)
end

function Module:Release(frame)
	local state = self.collected[frame]
	if not state then
		return
	end

	self.collected[frame] = nil
	frame.SetPoint = nil
	frame.ClearAllPoints = nil
	frame.SetParent = nil
	frame.SetFrameStrata = nil
	frame.SetFrameLevel = nil

	frame:SetParent(state.parent or Minimap)
	frame:SetScale(state.scale or 1)
	if state.strata then
		frame:SetFrameStrata(state.strata)
	end
	if state.level then
		frame:SetFrameLevel(state.level)
	end
	if state.fixedStrata and frame.SetFixedFrameStrata then
		frame:SetFixedFrameStrata(true)
	end
	if state.fixedLevel and frame.SetFixedFrameLevel then
		frame:SetFixedFrameLevel(true)
	end

	frame:ClearAllPoints()
	for _, point in ipairs(state.points) do
		pcall(frame.SetPoint, frame, unpack(point))
	end
end

function Module:ReleaseAll()
	local frames = {}
	for frame in pairs(self.collected) do
		frames[#frames + 1] = frame
	end
	for _, frame in ipairs(frames) do
		self:Release(frame)
	end
end

function Module:ScanCollected()
	if not self.bar then
		return
	end
	for _, holder in ipairs({ Minimap, _G.MinimapBackdrop, _G.MinimapCluster }) do
		if type(holder) == "table" and holder.GetChildren then
			for _, frame in ipairs({ holder:GetChildren() }) do
				if self:IsFrameCandidate(frame) then
					self:Collect(frame)
				end
			end
		end
	end
	self:LayoutCollected()
end

function Module:LayoutCollected()
	if not self.bar or not self.db.profile.collect then
		return
	end

	local list = {}
	for frame in pairs(self.collected) do
		if frame:IsShown() then
			list[#list + 1] = frame
		end
	end
	table.sort(list, function(a, b)
		return (a:GetName() or "") < (b:GetName() or "")
	end)

	local count = #list
	local perRow = 8
	local slot = 34
	local pad = 6
	local padY = 4
	local rows = math.max(1, math.ceil(count / perRow))
	local cols = math.max(1, math.min(perRow, count))

	local cx, cy = self.bar:GetCenter()
	local direction =
		MinimapLogic.Direction(self.db.profile.direction, cx, cy, UIParent:GetWidth(), UIParent:GetHeight())
	local vertical = direction == "top" or direction == "bottom"
	if vertical then
		cols, rows = rows, cols
	end

	self.bar:SetSize(cols * slot + pad * 2, rows * slot + padY * 2)
	self.bar.empty:SetShown(count == 0)

	for i, frame in ipairs(list) do
		local col, row = MinimapLogic.Grid(i, perRow, slot)
		if vertical then
			col, row = row, col
		end
		if direction == "left" then
			col = cols - 1 - col
		elseif direction == "top" then
			row = rows - 1 - row
		end

		local scale = frame:GetScale() or 1
		realClearAllPoints(frame)
		realSetPoint(
			frame,
			"CENTER",
			self.bar,
			"TOPLEFT",
			(pad + col * slot + slot / 2) / scale,
			-(padY + row * slot + slot / 2) / scale
		)
	end

	ns.Mover:Apply(self.bar)
	self.bar:SetShown(count > 0 or ns.Mover:IsUnlocked())
end

function Module:QueueScan()
	if self.scanPending then
		return
	end
	self.scanPending = true
	C_Timer.After(0, function()
		self.scanPending = false
		if self:IsEnabled() and self.db.profile.collect then
			self:ScanCollected()
		end
	end)
end

function Module:OnEnable()
	self:BuildButton()
	self:BuildCollector()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "QueueScan")
	self:RegisterEvent("ADDON_LOADED", "QueueScan")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "LayoutCollected")

	if not self.hookedMinimap and Minimap and Minimap.HookScript then
		Minimap:HookScript("OnSizeChanged", function()
			if Module:IsEnabled() then
				Module:PlaceButton()
			end
		end)
		self.hookedMinimap = true
	end

	self:Apply()
	self:QueueScan()
end

function Module:OnDisable()
	if self.button then
		self.button:Hide()
		self.button.dragging = false
		self.button:SetScript("OnUpdate", nil)
	end
	if self.bar then
		self.bar:Hide()
	end
	self:ReleaseAll()
end

function Module:Apply()
	local p = self.db.profile
	if p.button then
		self:PlaceButton()
		self.button:Show()
	else
		self.button:Hide()
	end

	if p.collect then
		ns.Mover:Apply(self.bar)
		self:LayoutCollected()
		self:QueueScan()
	else
		if self.bar then
			self.bar:Hide()
		end
		self:ReleaseAll()
	end
end

function Module:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:Apply()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Module:GetOptions()
	local function get(key)
		return function()
			return self.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
			self:Refresh()
		end
	end

	local colorNames = {}
	for key in pairs(MinimapLogic.COLORS) do
		colorNames[key] = key:sub(1, 1):upper() .. key:sub(2)
	end

	return {
		type = "group",
		name = "Minimap",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = get("enabled"),
				set = set("enabled"),
			},
			button = {
				type = "toggle",
				name = "Ring options button",
				order = 2,
				get = get("button"),
				set = set("button"),
			},
			color = {
				type = "select",
				name = "Ring color",
				order = 3,
				values = colorNames,
				get = function()
					local color = self.db.profile.color
					return MinimapLogic.COLORS[color] and color or "teal"
				end,
				set = set("color"),
				disabled = function()
					return not self.db.profile.button
				end,
			},
			size = {
				type = "range",
				name = "Button size",
				order = 4,
				min = 60,
				max = 150,
				step = 1,
				get = get("size"),
				set = set("size"),
				disabled = function()
					return not self.db.profile.button
				end,
			},
			angle = {
				type = "range",
				name = "Button angle",
				order = 5,
				min = 0,
				max = 359,
				step = 1,
				get = get("angle"),
				set = set("angle"),
				disabled = function()
					return not self.db.profile.button
				end,
			},
			collect = {
				type = "toggle",
				name = "Collect minimap buttons",
				order = 6,
				get = get("collect"),
				set = set("collect"),
			},
			direction = {
				type = "select",
				name = "Collector direction",
				order = 7,
				values = {
					auto = "Auto",
					left = "Left",
					right = "Right",
					top = "Top",
					bottom = "Bottom",
				},
				get = get("direction"),
				set = set("direction"),
				disabled = function()
					return not self.db.profile.collect
				end,
			},
		},
	}
end

function Module:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					CreateFrame = CreateFrame,
					GetCursorPosition = GetCursorPosition,
					Minimap = Minimap,
					GetMinimapShape = GetMinimapShape,
				}) do
					if fn == nil then
						table.insert(missing, name)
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
			name = "button",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if not self.db.profile.button then
					return "INFO", "disabled"
				end
				return (self.button and self.button:IsShown()) and "PASS" or "FAIL",
					self.db.profile.angle,
					self.db.profile.size
			end,
		},
		{
			name = "collector",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local count = 0
				for _ in pairs(self.collected) do
					count = count + 1
				end
				if not self.db.profile.collect then
					return "INFO", "disabled", count
				end
				local ok = self.bar ~= nil and (self.bar:IsShown() or count == 0)
				return ok and "PASS" or "FAIL", count, self.db.profile.direction
			end,
		},
	}
end
