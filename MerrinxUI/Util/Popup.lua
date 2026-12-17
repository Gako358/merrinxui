local addonName, ns = ...

local Popup = ns.addon:NewModule("Popup")
ns.Popup = Popup

local defaults = {
	profile = {
		position = {
			point = "TOP",
			x = 0,
			y = -160,
		},
	},
}

local WIDTH = 320
local GAP = 8

local function buttonColor(button, hovered)
	local color = ns.Theme.color.button
	if hovered then
		color = ns.Theme.color.buttonHover
	end
	button.bg:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
end

local function styleButton(button)
	button:SetHeight(22)
	button:SetNormalFontObject("GameFontNormal")
	button:SetHighlightFontObject("GameFontHighlight")
	button.bg = button:CreateTexture(nil, "BACKGROUND")
	button.bg:SetAllPoints()
	buttonColor(button, false)
	button:SetScript("OnEnter", function(self)
		buttonColor(self, true)
	end)
	button:SetScript("OnLeave", function(self)
		buttonColor(self, false)
	end)
end

function Popup:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Popup", defaults)
	self.shown = {}
	self.order = {}
	self.groups = {}
	self.containers = {}

	self.container = self:CreateContainer(addonName .. "PopupContainer", "Popups", function()
		return self.db.profile.position
	end)
end

function Popup:OnEnable()
	ns.Mover:Apply(self.container)
end

function Popup:CreateContainer(name, label, getPosition)
	local container = CreateFrame("Frame", name, UIParent)
	container:SetSize(WIDTH, 1)
	container:Hide()
	self.containers[#self.containers + 1] = container

	ns.Mover:Register(container, label, getPosition, function()
		self:LayoutShown()
	end)
	return container
end

-- Popups shown with spec.group = group stack in their own container, which
-- can be dragged by any of its popups without unlocking frames.
function Popup:RegisterGroup(group, label, getPosition)
	local container = self.groups[group]
	if not container then
		container = self:CreateContainer(nil, label, getPosition)
		self.groups[group] = container
	end
	ns.Mover:Apply(container)
	return container
end

function Popup:LayoutShown()
	local previous = {}
	for _, key in ipairs(self.order) do
		local entry = self.shown[key]
		if entry and entry.visible then
			local container = entry.container
			entry.frame:ClearAllPoints()
			if previous[container] then
				entry.frame:SetPoint("TOP", previous[container], "BOTTOM", 0, -GAP)
			else
				entry.frame:SetPoint("TOP", container, "TOP", 0, 0)
			end
			previous[container] = entry.frame
		end
	end
	for _, container in ipairs(self.containers) do
		container:SetShown(previous[container] ~= nil)
	end
end

local function createPopupFrame(parent)
	local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	frame:SetWidth(WIDTH)
	frame:SetClampedToScreen(true)
	frame:SetFrameStrata("DIALOG")
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})

	frame.icon = frame:CreateTexture(nil, "ARTWORK")
	frame.icon:SetSize(28, 28)

	frame.title = frame:CreateFontString(nil, "OVERLAY")
	frame.title:SetJustifyH("LEFT")
	frame.title:SetJustifyV("TOP")
	frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -10)
	frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, -10)

	frame.body = frame:CreateFontString(nil, "OVERLAY")
	frame.body:SetJustifyH("LEFT")
	frame.body:SetJustifyV("TOP")
	frame.body:SetWordWrap(true)

	frame.close = CreateFrame("Button", nil, frame)
	frame.close:SetSize(16, 16)
	frame.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -10)
	frame.close.icon = frame.close:CreateTexture(nil, "ARTWORK")
	frame.close.icon:SetAllPoints()

	frame.buttons = {}
	for i = 1, 3 do
		local button = CreateFrame("Button", nil, frame)
		button:SetWidth(92)
		styleButton(button)
		button.text = button:CreateFontString(nil, "OVERLAY")
		button.text:SetPoint("CENTER")
		button:SetFontString(button.text)
		frame.buttons[i] = button
	end

	return frame
end

local function removeOrder(order, key)
	for i = #order, 1, -1 do
		if order[i] == key then
			table.remove(order, i)
		end
	end
end

local function setFonts(frame)
	ns.Media:SetFont(frame.title, "*", ns.Theme.size.label, "")
	ns.Media:SetFont(frame.body, "*", ns.Theme.size.value, "")
	for _, button in ipairs(frame.buttons) do
		ns.Media:SetFont(button.text, "*", ns.Theme.size.desc, "")
	end
end

function Popup:Hide(key)
	local entry = self.shown[key]
	if not entry or not entry.visible then
		return
	end

	entry.visible = false
	if entry.timer then
		entry.timer:Cancel()
		entry.timer = nil
	end
	entry.frame:Hide()
	removeOrder(self.order, key)
	self:LayoutShown()

	local onHide = entry.onHide
	entry.onHide = nil
	if type(onHide) == "function" then
		onHide()
	end
end

function Popup:IsShown(key)
	local entry = self.shown[key]
	return entry ~= nil and entry.visible == true
end

local function buttonCount(spec)
	local buttons = type(spec.buttons) == "table" and spec.buttons or {}
	local count = #buttons
	if count < 1 then
		count = 1
		buttons[1] = { text = "OK" }
	elseif count > 3 then
		count = 3
	end
	return buttons, count
end

function Popup:Show(key, spec)
	if type(key) ~= "string" or key == "" or type(spec) ~= "table" then
		return nil
	end

	local entry = self.shown[key]
	if not entry then
		local container = self.groups[spec.group] or self.container
		entry = { frame = createPopupFrame(container), container = container, visible = false }
		self.shown[key] = entry
		entry.frame.close:SetScript("OnClick", function()
			self:Hide(key)
		end)
		if container ~= self.container then
			ns.Mover:EnableDrag(container, entry.frame)
		end
	end

	if entry.timer then
		entry.timer:Cancel()
		entry.timer = nil
	end

	entry.onHide = spec.onHide
	local frame = entry.frame
	setFonts(frame)

	frame:SetBackdropColor(unpack(ns.Theme.color.bg))
	frame:SetBackdropBorderColor(unpack(ns.Theme.color.border))
	frame.title:SetTextColor(unpack(ns.Theme.color.accent))
	frame.body:SetTextColor(unpack(ns.Theme.color.text))

	frame.title:SetText(spec.title or "")
	frame.body:SetText(spec.text or "")

	if spec.icon == nil then
		frame.icon:Hide()
		frame.body:ClearAllPoints()
		frame.body:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -8)
		frame.body:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -40)
	else
		frame.icon:Show()
		frame.icon:SetTexture(spec.icon)
		frame.icon:SetPoint("TOPLEFT", frame.title, "BOTTOMLEFT", 0, -8)
		frame.body:ClearAllPoints()
		frame.body:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 8, 0)
		frame.body:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -40)
	end

	local closeIcon = ns.Media:Icon("close")
	if closeIcon then
		frame.close.icon:SetTexture(closeIcon)
	else
		frame.close.icon:SetTexture(nil)
	end

	local buttons, count = buttonCount(spec)
	for i, button in ipairs(frame.buttons) do
		if i <= count then
			local item = buttons[i]
			button:SetText(item.text or "OK")
			button:Show()
			button:SetScript("OnClick", function()
				if type(item.onClick) == "function" then
					item.onClick()
				end
				if item.keepOpen ~= true then
					self:Hide(key)
				end
			end)
		else
			button:Hide()
			button:SetScript("OnClick", nil)
		end
	end

	for i = 1, count do
		local button = frame.buttons[i]
		button:ClearAllPoints()
		if i == count then
			button:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -12, 10)
		else
			button:SetPoint("RIGHT", frame.buttons[i + 1], "LEFT", -6, 0)
		end
	end

	local bodyHeight = frame.body:GetStringHeight()
	local iconHeight = frame.icon:IsShown() and 28 or 0
	local contentHeight = math.max(bodyHeight, iconHeight)
	frame:SetHeight(18 + frame.title:GetStringHeight() + 8 + contentHeight + 40)

	if not entry.visible then
		table.insert(self.order, key)
	end
	entry.visible = true
	frame:Show()
	self:LayoutShown()

	if type(spec.timeout) == "number" and spec.timeout > 0 then
		entry.timer = C_Timer.NewTimer(spec.timeout, function()
			if not self:IsShown(key) then
				return
			end
			if type(spec.onTimeout) == "function" then
				spec.onTimeout()
			end
			self:Hide(key)
		end)
	end

	return frame
end

function Popup:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					Show = self.Show,
					Hide = self.Hide,
					IsShown = self.IsShown,
					RegisterGroup = self.RegisterGroup,
					MoverRegister = ns.Mover and ns.Mover.Register,
					MoverEnableDrag = ns.Mover and ns.Mover.EnableDrag,
					MediaSetFont = ns.Media and ns.Media.SetFont,
				}) do
					if type(fn) ~= "function" then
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
			name = "shown",
			run = function()
				local count = 0
				for _, entry in pairs(self.shown) do
					if entry.visible then
						count = count + 1
					end
				end
				return "INFO", count
			end,
		},
	}
end
