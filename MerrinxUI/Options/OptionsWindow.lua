local addonName, ns = ...

local L = ns.OptionsLogic
local Theme = ns.Theme
local appName = "MerrinxUI"
local OPTIONS_UI_NAME = "MerrinxUI-1.0"

local CONTENT_W = Theme.geometry.width - Theme.geometry.sidebar
local CONTENT_H = Theme.geometry.height - Theme.geometry.header - Theme.geometry.footer
local INNER_W = CONTENT_W - 2 * Theme.geometry.pad
local CELL_W = math.floor((INNER_W - Theme.geometry.colGap) / Theme.geometry.columns)

local W = {}
ns.OptionsWindow = W

local frame, sidebarScroll, sidebarList, tabBar, contentScroll, contentChild, footerLabel, pageLabel
local dropdownOverlay, dropdownScroll, dropdownChild
local confirmOverlay, confirmDim, confirmMessage

local pools = {}

local root
local pages = {}
local currentPageIndex = 1
local selectedTab = {}
local currentTab
local contentViewH = CONTENT_H
local contentScrollOffset = 0
local sidebarScrollOffset = 0
local footerErrorText
local confirmState
local gridLines = 0
local gridCells = 0

local renderBlockers = {}
local focusedEdit
local pendingRenderAfterBlock = false
local renderScheduled = false

local escVariant = "none"
local fontUsed
local windowFont
local configCallbackRegistered = false
local previewFailed = {}

local function isRenderBlocked()
	return next(renderBlockers) ~= nil
end

local function setColor(tex, color)
	tex:SetColorTexture(color[1], color[2], color[3], color[4])
end

local function setTextColor(fs, color)
	fs:SetTextColor(color[1], color[2], color[3], color[4])
end

-- Forever (A-20) is assumed to ship Fonts\ARIALN.TTF; fall back to the
-- stock FRIZQT font when SetFont reports failure so text stays readable.
local function setFont(fs, size, flags)
	flags = flags or ""
	if windowFont and fs:SetFont(windowFont, size, flags) then
		fontUsed = windowFont
	elseif fs:SetFont(Theme.font, size, flags) then
		fontUsed = Theme.font
	else
		fs:SetFont("Fonts\\FRIZQT__.TTF", size, flags)
		fontUsed = "Fonts\\FRIZQT__.TTF"
	end
end

local function isFontSelect(path)
	return L.Member(root, path, "dialogControl") == "LSM30_Font"
end

local function isStatusbarSelect(path)
	return L.Member(root, path, "dialogControl") == "LSM30_Statusbar"
end

local function setPreviewFont(fs, key)
	local path = ns.Media:Fetch("font", key)
	if path and fs:SetFont(path, Theme.size.value, "") then
		return
	end
	previewFailed[key] = true
	setFont(fs, Theme.size.value)
end

-- RegisterGameMenuEscHandler from addon code taints the Esc chain.
local function installEsc(win)
	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, "MerrinxUIOptionsFrame")
		escVariant = "special"
		if win.SetDontSavePosition then
			win:SetDontSavePosition(true)
		end
	else
		escVariant = "none"
	end
end

local function newPool(create)
	local free, active = {}, {}
	local pool = {}

	function pool.acquire()
		local item = table.remove(free)
		if not item then
			item = create()
		end
		active[#active + 1] = item
		item:Show()
		return item
	end

	function pool.releaseAll()
		local released = active
		active = {}
		for i = 1, #released do
			local item = released[i]
			if GameTooltip:IsOwned(item) then
				GameTooltip:Hide()
			end
			item:Hide()
			item:ClearAllPoints()
			free[#free + 1] = item
		end
	end

	return pool
end

local function errorText(err)
	if type(err) == "string" then
		return err
	end
	return "error"
end

local function setFooterError(err)
	footerErrorText = errorText(err)
	if footerLabel then
		footerLabel:SetText(footerErrorText)
	end
end

local function clearFooterError()
	footerErrorText = nil
	if footerLabel then
		footerLabel:SetText("")
	end
end

local function commonInfo(path)
	local okName, name = pcall(L.Value, root, path, "name", appName)
	if not okName or type(name) ~= "string" then
		name = ""
	end
	local okDesc, desc = pcall(L.Value, root, path, "desc", appName)
	if not okDesc or type(desc) ~= "string" then
		desc = nil
	end
	return name, desc
end

local function isRowDisabled(path)
	local ok, disabled = pcall(L.IsDisabled, root, path, appName)
	if not ok then
		return true
	end
	return disabled == true
end

local function applyBase(row, name, desc, disabled)
	row.label:SetText(name)
	row.tipName = name
	row.tipDesc = desc
	if disabled then
		row:SetAlpha(Theme.disabledAlpha)
	else
		row:SetAlpha(1)
	end
end

local function showTooltip(row)
	if not row.tipName then
		return
	end
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:SetText(row.tipName)
	if row.tipDesc then
		GameTooltip:AddLine(row.tipDesc, nil, nil, nil, true)
	end
	GameTooltip:Show()
end

local function hideTooltip()
	GameTooltip:Hide()
end

local function displayLabel(v)
	if type(v) == "string" then
		return v
	end
	return ""
end

local requestRender, blockRender, unblockRender
local withConfirm, openConfirm, closeConfirm
local openDropdown, closeDropdown
local configureCell, renderSidebar, renderTabBar, renderContentRows, clearContentRows, renderNow
local switchToPage, switchToTab

function requestRender()
	if renderScheduled then
		return
	end
	renderScheduled = true
	C_Timer.After(0, function()
		renderScheduled = false
		if not frame or not frame:IsShown() then
			return
		end
		if isRenderBlocked() then
			pendingRenderAfterBlock = true
			return
		end
		renderNow()
	end)
end

function blockRender(widget)
	renderBlockers[widget] = true
end

function unblockRender(widget)
	renderBlockers[widget] = nil
	if not isRenderBlocked() and pendingRenderAfterBlock then
		pendingRenderAfterBlock = false
		requestRender()
	end
end

-- Holds the render until the mouse is released so a render doesn't hide the
-- clicked button or close a just-opened dropdown while the button is down.
-- Waits one extra frame past release so an already-scheduled C_Timer.After(0)
-- render (e.g. from a blur commit) fires while still held, queuing itself as
-- pendingRenderAfterBlock instead of running and closing a dropdown opened
-- by this same click's OnClick.
local renderHold = CreateFrame("Frame")
renderHold:Hide()
renderHold:SetScript("OnUpdate", function(self)
	if IsMouseButtonDown("LeftButton") then
		self.released = nil
		return
	end
	if not self.released then
		self.released = true
		return
	end
	self:Hide()
	self.released = nil
	if dropdownOverlay and dropdownOverlay:IsShown() then
		renderBlockers[self] = nil
	else
		unblockRender(self)
	end
end)

local function holdRenderWhileMouseDown()
	if IsMouseButtonDown("LeftButton") then
		blockRender(renderHold)
		renderHold.released = nil
		renderHold:Show()
	end
end

local function clearRenderBlocks()
	if focusedEdit then
		local edit = focusedEdit
		focusedEdit = nil
		edit:ClearFocus()
	end
	for widget in pairs(renderBlockers) do
		renderBlockers[widget] = nil
	end
	pendingRenderAfterBlock = false
end

local function closeCleanup()
	clearRenderBlocks()
	closeDropdown()
	closeConfirm()
	GameTooltip:Hide()
end

local function newRowBase()
	local row = CreateFrame("Frame", nil, contentChild)
	row:SetHeight(Theme.geometry.row)
	row:EnableMouse(true)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	row.bg = bg

	local label = row:CreateFontString(nil, "OVERLAY")
	setFont(label, Theme.size.label)
	label:SetPoint("LEFT", row, "LEFT", Theme.geometry.inset, 0)
	label:SetJustifyH("LEFT")
	label:SetWordWrap(false)
	setTextColor(label, Theme.color.text)
	row.label = label

	row:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	row:SetScript("OnLeave", hideTooltip)

	return row
end

local function createNavRow()
	local row = CreateFrame("Button", nil, sidebarList)
	row:SetSize(Theme.geometry.sidebar, Theme.geometry.navRow)

	local hoverBg = row:CreateTexture(nil, "BACKGROUND")
	hoverBg:SetAllPoints()
	setColor(hoverBg, Theme.color.hover)
	hoverBg:Hide()
	row.hoverBg = hoverBg

	local activeBar = row:CreateTexture(nil, "ARTWORK")
	activeBar:SetPoint("TOPLEFT")
	activeBar:SetPoint("BOTTOMLEFT")
	activeBar:SetWidth(Theme.geometry.activeBar)
	setColor(activeBar, Theme.color.accent)
	activeBar:Hide()
	row.activeBar = activeBar

	local label = row:CreateFontString(nil, "OVERLAY")
	setFont(label, Theme.size.nav)
	label:SetPoint("LEFT", row, "LEFT", Theme.geometry.pad, 0)
	setTextColor(label, Theme.color.text)
	row.label = label

	row:SetScript("OnEnter", function()
		hoverBg:Show()
	end)
	row:SetScript("OnLeave", function()
		if not row.isActive then
			hoverBg:Hide()
		end
	end)
	row:SetScript("OnClick", function()
		if row.onClick then
			row.onClick()
		end
	end)

	return row
end

local function createTabButton()
	local tab = CreateFrame("Button", nil, tabBar)
	tab:SetHeight(Theme.geometry.tabBar)

	local hoverBg = tab:CreateTexture(nil, "BACKGROUND")
	hoverBg:SetAllPoints()
	setColor(hoverBg, Theme.color.hover)
	hoverBg:Hide()
	tab.hoverBg = hoverBg

	local activeBar = tab:CreateTexture(nil, "ARTWORK")
	activeBar:SetPoint("BOTTOMLEFT")
	activeBar:SetPoint("BOTTOMRIGHT")
	activeBar:SetHeight(Theme.geometry.activeBar)
	setColor(activeBar, Theme.color.accent)
	activeBar:Hide()
	tab.activeBar = activeBar

	local label = tab:CreateFontString(nil, "OVERLAY")
	setFont(label, Theme.size.nav)
	label:SetPoint("CENTER")
	setTextColor(label, Theme.color.text)
	tab.label = label

	tab:SetScript("OnEnter", function()
		hoverBg:Show()
	end)
	tab:SetScript("OnLeave", function()
		if not tab.isActive then
			hoverBg:Hide()
		end
	end)
	tab:SetScript("OnClick", function()
		if tab.onClick then
			tab.onClick()
		end
	end)

	return tab
end

local function createToggleRow()
	local row = newRowBase()

	local switch = CreateFrame("Button", nil, row)
	switch:SetSize(Theme.geometry.switchW, Theme.geometry.switchH)
	switch:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)

	local track = switch:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()
	switch.track = track

	local knob = switch:CreateTexture(nil, "OVERLAY")
	knob:SetSize(Theme.geometry.knob, Theme.geometry.knob)
	setColor(knob, Theme.color.knob)
	switch.knob = knob

	switch:SetScript("OnClick", function()
		if row.onToggle then
			row.onToggle()
		end
	end)
	switch:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	switch:SetScript("OnLeave", hideTooltip)

	row.label:SetPoint("RIGHT", switch, "LEFT", -8, 0)

	row.switch = switch
	return row
end

local function createRangeRow()
	local row = newRowBase()

	local valueEdit = CreateFrame("EditBox", nil, row)
	valueEdit:SetAutoFocus(false)
	valueEdit:SetSize(50, Theme.geometry.field)
	valueEdit:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)
	setFont(valueEdit, Theme.size.value)
	valueEdit:SetJustifyH("RIGHT")
	valueEdit:SetTextInsets(4, 4, 0, 0)

	local valueEditBg = valueEdit:CreateTexture(nil, "BACKGROUND")
	valueEditBg:SetAllPoints()
	setColor(valueEditBg, Theme.color.field)

	valueEdit:SetScript("OnEnterPressed", function(self)
		if row.onSubmit then
			row.onSubmit(self:GetText())
		end
		self:ClearFocus()
	end)
	valueEdit:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	valueEdit:SetScript("OnEditFocusGained", function(self)
		focusedEdit = self
		blockRender(self)
	end)
	valueEdit:SetScript("OnEditFocusLost", function(self)
		self:SetText(L.FormatNumber(row.lastValue))
		if focusedEdit == self then
			focusedEdit = nil
		end
		unblockRender(self)
	end)
	valueEdit:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	valueEdit:SetScript("OnLeave", hideTooltip)

	row.valueEdit = valueEdit

	local slider = CreateFrame("Slider", nil, row)
	slider:SetOrientation("HORIZONTAL")
	slider:SetHeight(Theme.geometry.thumb)
	slider:SetWidth(Theme.geometry.cellControl - 58)
	slider:SetPoint("RIGHT", valueEdit, "LEFT", -8, 0)
	slider:SetObeyStepOnDrag(true)
	slider:EnableMouseWheel(false)

	local track = slider:CreateTexture(nil, "BACKGROUND")
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetHeight(Theme.geometry.trackH)
	setColor(track, Theme.color.track)

	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetSize(Theme.geometry.thumb, Theme.geometry.thumb)
	setColor(thumb, Theme.color.knob)
	slider:SetThumbTexture(thumb)

	slider:SetScript("OnValueChanged", function(_, v, userInput)
		if row.onValueChanged then
			row.onValueChanged(v, userInput)
		end
	end)
	slider:SetScript("OnMouseDown", function(self)
		blockRender(self)
	end)
	slider:SetScript("OnMouseUp", function(self)
		unblockRender(self)
		requestRender()
	end)
	slider:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	slider:SetScript("OnLeave", hideTooltip)

	row.label:SetPoint("RIGHT", slider, "LEFT", -8, 0)

	row.slider = slider
	return row
end

local function createSelectRow()
	local row = newRowBase()

	local button = CreateFrame("Button", nil, row)
	button:SetSize(Theme.geometry.cellControl, Theme.geometry.field)
	button:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)

	local buttonBg = button:CreateTexture(nil, "BACKGROUND")
	buttonBg:SetAllPoints()
	setColor(buttonBg, Theme.color.field)

	local text = button:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.value)
	text:SetPoint("LEFT", button, "LEFT", 6, 0)
	text:SetJustifyH("LEFT")
	setTextColor(text, Theme.color.text)
	button.text = text

	button:SetScript("OnClick", function()
		if row.onOpen then
			row.onOpen()
		end
	end)
	button:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	button:SetScript("OnLeave", hideTooltip)

	row.label:SetPoint("RIGHT", button, "LEFT", -8, 0)

	row.button = button
	return row
end

local function createInputRow()
	local row = newRowBase()

	local edit = CreateFrame("EditBox", nil, row)
	edit:SetAutoFocus(false)
	edit:SetSize(Theme.geometry.cellControl, Theme.geometry.field)
	edit:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)
	setFont(edit, Theme.size.value)
	edit:SetTextInsets(6, 6, 0, 0)

	local editBg = edit:CreateTexture(nil, "BACKGROUND")
	editBg:SetAllPoints()
	setColor(editBg, Theme.color.field)

	edit:SetScript("OnEnterPressed", function(self)
		row.committing = true
		if row.onSubmit then
			row.onSubmit(self:GetText())
		end
		self:ClearFocus()
	end)
	edit:SetScript("OnEscapePressed", function(self)
		self:SetText(row.originalText or "")
		self:ClearFocus()
	end)
	edit:SetScript("OnEditFocusGained", function(self)
		focusedEdit = self
		blockRender(self)
	end)
	edit:SetScript("OnEditFocusLost", function(self)
		if not row.committing then
			local text = self:GetText()
			if row.onSubmit and text ~= (row.originalText or "") then
				holdRenderWhileMouseDown()
				row.onSubmit(text)
			end
			self:SetText(row.originalText or "")
		end
		row.committing = false
		if focusedEdit == self then
			focusedEdit = nil
		end
		unblockRender(self)
	end)
	edit:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	edit:SetScript("OnLeave", hideTooltip)

	row.label:SetPoint("RIGHT", edit, "LEFT", -8, 0)

	row.edit = edit
	return row
end

local function createExecuteRow()
	local row = newRowBase()

	local button = CreateFrame("Button", nil, row)
	button:SetSize(Theme.geometry.cellControl, Theme.geometry.field)
	button:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)

	local buttonBg = button:CreateTexture(nil, "BACKGROUND")
	buttonBg:SetAllPoints()
	setColor(buttonBg, Theme.color.button)

	local text = button:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.value)
	text:SetAllPoints()
	text:SetJustifyH("CENTER")
	setTextColor(text, Theme.color.text)
	button.text = text

	button:SetScript("OnEnter", function()
		setColor(buttonBg, Theme.color.buttonHover)
		showTooltip(row)
	end)
	button:SetScript("OnLeave", function()
		setColor(buttonBg, Theme.color.button)
		hideTooltip()
	end)
	button:SetScript("OnClick", function()
		if row.onExecute then
			row.onExecute()
		end
	end)

	row.label:SetPoint("RIGHT", button, "LEFT", -8, 0)

	row.button = button
	return row
end

local function createColorRow()
	local row = newRowBase()

	local button = CreateFrame("Button", nil, row)
	button:SetSize(40, Theme.geometry.field)
	button:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)

	local border = button:CreateTexture(nil, "BACKGROUND")
	border:SetAllPoints()
	setColor(border, Theme.color.fieldBorder)

	local swatch = button:CreateTexture(nil, "ARTWORK")
	swatch:SetPoint("TOPLEFT", button, "TOPLEFT", 1, -1)
	swatch:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -1, 1)

	button:SetScript("OnClick", function()
		if row.onPick then
			row.onPick()
		end
	end)
	button:SetScript("OnEnter", function()
		showTooltip(row)
	end)
	button:SetScript("OnLeave", hideTooltip)

	row.label:SetPoint("RIGHT", button, "LEFT", -8, 0)

	row.button = button
	row.swatch = swatch
	return row
end

local function createDescriptionRow()
	local row = CreateFrame("Frame", nil, contentChild)
	row:SetHeight(Theme.geometry.row)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	row.bg = bg

	local text = row:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.desc)
	text:SetPoint("TOPLEFT", row, "TOPLEFT", Theme.geometry.inset, -Theme.geometry.descPad)
	text:SetWidth(INNER_W - 2 * Theme.geometry.inset)
	text:SetJustifyH("LEFT")
	setTextColor(text, Theme.color.textDim)
	row.text = text

	return row
end

local function createSectionRow()
	local row = CreateFrame("Frame", nil, contentChild)
	row:SetHeight(Theme.geometry.section)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	row.bg = bg

	local text = row:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.section)
	text:SetPoint("LEFT", row, "LEFT", Theme.geometry.inset, 0)
	text:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)
	text:SetJustifyH("LEFT")
	setTextColor(text, Theme.color.section)
	row.text = text

	return row
end

local function createUnsupportedRow()
	local row = CreateFrame("Frame", nil, contentChild)
	row:SetHeight(Theme.geometry.row)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	row.bg = bg

	local text = row:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.label)
	text:SetPoint("LEFT", row, "LEFT", Theme.geometry.inset, 0)
	text:SetPoint("RIGHT", row, "RIGHT", -Theme.geometry.inset, 0)
	text:SetJustifyH("LEFT")
	setTextColor(text, Theme.color.textDim)
	row.text = text

	return row
end

local function createDropItem()
	local item = CreateFrame("Button", nil, dropdownChild)

	local bg = item:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	setColor(bg, Theme.color.button)
	item.bg = bg

	local preview = item:CreateTexture(nil, "ARTWORK")
	preview:SetPoint("TOPLEFT", item, "TOPLEFT", 1, -1)
	preview:SetPoint("BOTTOMRIGHT", item, "BOTTOMRIGHT", -1, 1)
	preview:SetVertexColor(0.5, 0.5, 0.5)
	preview:Hide()
	item.preview = preview

	local text = item:CreateFontString(nil, "OVERLAY")
	setFont(text, Theme.size.value)
	text:SetPoint("LEFT", item, "LEFT", 6, 0)
	text:SetJustifyH("LEFT")
	setTextColor(text, Theme.color.text)
	item.text = text

	item:SetScript("OnEnter", function()
		setColor(bg, Theme.color.buttonHover)
		preview:SetVertexColor(0.8, 0.8, 0.8)
	end)
	item:SetScript("OnLeave", function()
		setColor(bg, Theme.color.button)
		preview:SetVertexColor(0.5, 0.5, 0.5)
	end)
	item:SetScript("OnClick", function()
		if item.onClick then
			item.onClick()
		end
	end)

	return item
end

local function configureToggle(row, path)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.switch:SetSize(Theme.geometry.switchW, Theme.geometry.switchH)

	if disabled then
		row.switch:Disable()
	else
		row.switch:Enable()
	end

	local ok, value = pcall(L.Value, root, path, "get", appName)
	local on = ok and value == true
	setColor(row.switch.track, on and Theme.color.switchOn or Theme.color.switchOff)

	row.switch.knob:ClearAllPoints()
	if on then
		row.switch.knob:SetPoint("RIGHT", row.switch, "RIGHT", -2, 0)
	else
		row.switch.knob:SetPoint("LEFT", row.switch, "LEFT", 2, 0)
	end

	row.onToggle = function()
		local okGet, current = pcall(L.Value, root, path, "get", appName)
		if not okGet then
			setFooterError(current)
			return
		end
		local okSet, err = pcall(L.Value, root, path, "set", appName, not current)
		if okSet then
			clearFooterError()
			requestRender()
		else
			setFooterError(err)
		end
	end
end

local function configureRange(row, path, controlWidth)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.slider:SetWidth(controlWidth - 58)

	local okMin, min = pcall(L.Value, root, path, "min", appName)
	if not okMin or type(min) ~= "number" then
		min = 0
	end
	local okMax, max = pcall(L.Value, root, path, "max", appName)
	if not okMax or type(max) ~= "number" then
		max = 100
	end
	local okStep, step = pcall(L.Value, root, path, "step", appName)
	if not okStep or type(step) ~= "number" or step <= 0 then
		step = nil
	end

	row.slider:SetMinMaxValues(min, max)
	row.slider:SetValueStep(step or 1)

	if disabled then
		row.slider:Disable()
		row.valueEdit:Disable()
	else
		row.slider:Enable()
		row.valueEdit:Enable()
	end

	local ok, value = pcall(L.Value, root, path, "get", appName)
	if not ok or type(value) ~= "number" then
		value = min
	end
	value = L.SnapRange(value, min, max, step)

	row.slider:SetValue(value)
	row.valueEdit:SetText(L.FormatNumber(value))
	row.path = path
	row.min = min
	row.max = max
	row.step = step
	row.lastValue = value

	row.onValueChanged = function(v, userInput)
		if not userInput then
			return
		end
		local snapped = L.SnapRange(v, row.min, row.max, row.step)
		row.valueEdit:SetText(L.FormatNumber(snapped))
		if snapped ~= row.lastValue then
			row.lastValue = snapped
			local okSet, err = pcall(L.Value, root, row.path, "set", appName, snapped)
			if okSet then
				clearFooterError()
			else
				setFooterError(err)
			end
		end
	end

	row.onSubmit = function(text)
		local v = L.ParseNumber(text)
		if v == nil then
			local _, msg = L.CheckValidate(nil, name)
			setFooterError(msg)
			return
		end
		local snapped = L.SnapRange(v, row.min, row.max, row.step)
		if snapped == row.lastValue then
			clearFooterError()
			return
		end
		local okSet, err = pcall(L.Value, root, row.path, "set", appName, snapped)
		if okSet then
			row.lastValue = snapped
			row.slider:SetValue(snapped)
			clearFooterError()
			requestRender()
		else
			setFooterError(err)
		end
	end
end

local function configureSelect(row, path, controlWidth)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.button:SetSize(controlWidth, Theme.geometry.field)

	if disabled then
		row.button:Disable()
	else
		row.button:Enable()
	end

	local okValues, values = pcall(L.Value, root, path, "values", appName)
	if not okValues or type(values) ~= "table" then
		values = {}
	end

	local okGet, current = pcall(L.Value, root, path, "get", appName)
	if okGet and current ~= false then
		row.button.text:SetText(displayLabel(values[current]))
	else
		row.button.text:SetText("")
	end

	if okGet and type(current) == "string" and isFontSelect(path) then
		setPreviewFont(row.button.text, current)
	else
		setFont(row.button.text, Theme.size.value)
	end

	row.onOpen = function()
		openDropdown(row.button, path, values)
	end
end

local function configureInput(row, path, controlWidth)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.edit:SetSize(controlWidth, Theme.geometry.field)

	if disabled then
		row.edit:Disable()
	else
		row.edit:Enable()
	end

	local okGet, value = pcall(L.Value, root, path, "get", appName)
	local text = (okGet and type(value) == "string") and value or ""
	row.originalText = text
	row.committing = false
	row.edit:SetText(text)

	row.onSubmit = function(inputText)
		local usage = L.Member(root, path, "usage")
		local validate = L.Member(root, path, "validate")
		local hasValidate = type(validate) == "function" or type(validate) == "string"
		local valid, msg = true, nil

		if hasValidate then
			local okValidate, resolved = pcall(L.Value, root, path, "validate", appName, inputText)
			if not okValidate then
				setFooterError(resolved)
				return
			end
			valid, msg = L.CheckValidate(resolved, name, usage)
		end

		if not valid then
			setFooterError(msg)
			return
		end

		local okSet, err = pcall(L.Value, root, path, "set", appName, inputText)
		if okSet then
			clearFooterError()
			row.originalText = inputText
			requestRender()
		else
			setFooterError(err)
		end
	end
end

local function configureExecute(row, path, controlWidth)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.button:SetSize(controlWidth, Theme.geometry.field)
	row.button.text:SetText(name)

	if disabled then
		row.button:Disable()
	else
		row.button:Enable()
	end

	row.onExecute = function()
		if focusedEdit then
			focusedEdit:ClearFocus()
		end
		withConfirm(path, nil, function()
			local okFunc, err = pcall(L.Value, root, path, "func", appName)
			if okFunc then
				clearFooterError()
				requestRender()
			else
				setFooterError(err)
			end
		end)
	end
end

local function pathsEqual(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

local function configureColor(row, path)
	local name, desc = commonInfo(path)
	local disabled = isRowDisabled(path)
	applyBase(row, name, desc, disabled)
	row.path = path

	if disabled then
		row.button:Disable()
	else
		row.button:Enable()
	end

	local okGet, r1, g1, b1, a1 = pcall(L.Value, root, path, "get", appName)
	local r, g, b
	if okGet then
		r, g, b = L.NormalizeColor(r1, g1, b1, a1)
	else
		r, g, b = L.NormalizeColor()
	end
	row.swatch:SetColorTexture(r, g, b, 1)

	row.onPick = function()
		if type(ColorPickerFrame) ~= "table" or type(ColorPickerFrame.SetupColorPickerAndShow) ~= "function" then
			setFooterError("Colour picker unavailable")
			return
		end

		local okGet0, r0a, g0a, b0a, a0a = pcall(L.Value, root, path, "get", appName)
		local r0, g0, b0, a0
		if okGet0 then
			r0, g0, b0, a0 = L.NormalizeColor(r0a, g0a, b0a, a0a)
		else
			r0, g0, b0, a0 = L.NormalizeColor()
		end

		ColorPickerFrame:Hide()
		ColorPickerFrame:SetFrameStrata("FULLSCREEN_DIALOG")
		ColorPickerFrame:SetFrameLevel(frame:GetFrameLevel() + 40)
		ColorPickerFrame:SetClampedToScreen(true)

		ColorPickerFrame:SetupColorPickerAndShow({
			r = r0,
			g = g0,
			b = b0,
			hasOpacity = false,
			swatchFunc = function()
				local nr, ng, nb = ColorPickerFrame:GetColorRGB()
				local okSet, err = pcall(L.Value, root, path, "set", appName, nr, ng, nb, a0)
				if okSet then
					clearFooterError()
					if pathsEqual(row.path, path) then
						row.swatch:SetColorTexture(nr, ng, nb, 1)
					end
				else
					setFooterError(err)
				end
			end,
			cancelFunc = function()
				local okSet, err = pcall(L.Value, root, path, "set", appName, r0, g0, b0, a0)
				if okSet then
					clearFooterError()
				else
					setFooterError(err)
				end
				requestRender()
			end,
		})
	end
end

local function configureDescription(row, path)
	local name = commonInfo(path)
	row.text:SetText(name)
	row:SetWidth(INNER_W)
	local height = math.ceil(row.text:GetStringHeight()) + 2 * Theme.geometry.descPad
	row.measuredHeight = math.max(Theme.geometry.row, height)
end

local function configureSection(row, path)
	local name = commonInfo(path)
	row.text:SetText(name)
end

local function configureUnsupported(row, path, kind)
	local name = commonInfo(path)
	local node = L.Node(root, path)
	local optionType = node and node.type or kind
	if type(optionType) ~= "string" then
		optionType = "?"
	end
	row.text:SetText("Unsupported option: " .. name .. " (" .. optionType .. ")")
end

function withConfirm(path, value, action)
	local okConfirm, confirmRaw
	if value == nil then
		okConfirm, confirmRaw = pcall(L.Value, root, path, "confirm", appName)
	else
		okConfirm, confirmRaw = pcall(L.Value, root, path, "confirm", appName, value)
	end
	if not okConfirm then
		setFooterError(confirmRaw)
		return
	end

	local confirmTextRaw = L.Member(root, path, "confirmText")
	if type(confirmTextRaw) ~= "string" then
		confirmTextRaw = nil
	end

	local name, desc = commonInfo(path)
	local needed, text = L.ConfirmText(confirmRaw, confirmTextRaw, name, desc)
	if needed then
		openConfirm(text, action)
	else
		action()
	end
end

function openConfirm(text, action)
	closeDropdown()
	confirmState = { onConfirm = action }
	confirmMessage:SetText(text or "")
	confirmDim:Show()
	confirmOverlay:Show()
end

function closeConfirm()
	confirmState = nil
	if confirmOverlay then
		confirmOverlay:Hide()
	end
	if confirmDim then
		confirmDim:Hide()
	end
end

function openDropdown(anchor, path, values)
	closeDropdown()

	local okKeys, keys = pcall(L.SortedValues, values)
	if not okKeys or type(keys) ~= "table" then
		keys = {}
	end

	local count = #keys
	local visible = math.min(count, Theme.geometry.dropMax)
	if visible < 1 then
		visible = 1
	end
	local listHeight = visible * Theme.geometry.dropItem
	local width = anchor:GetWidth()

	dropdownOverlay:ClearAllPoints()
	dropdownOverlay:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	dropdownOverlay:SetSize(width, listHeight)
	dropdownChild:SetSize(width, math.max(count, 1) * Theme.geometry.dropItem)
	dropdownScroll:SetVerticalScroll(0)

	local fontList = isFontSelect(path)
	local statusbarList = isStatusbarSelect(path)

	for i, key in ipairs(keys) do
		local item = pools.dropItem.acquire()
		item:SetSize(width, Theme.geometry.dropItem)
		item:ClearAllPoints()
		item:SetPoint("TOPLEFT", dropdownChild, "TOPLEFT", 0, -(i - 1) * Theme.geometry.dropItem)
		if fontList then
			setPreviewFont(item.text, key)
		else
			setFont(item.text, Theme.size.value)
		end
		item.preview:SetVertexColor(0.5, 0.5, 0.5)
		if statusbarList then
			item.preview:SetTexture(ns.Media:Fetch("statusbar", key))
			item.preview:Show()
		else
			item.preview:Hide()
		end
		item.text:SetText(displayLabel(values[key]))
		item.onClick = function()
			closeDropdown()
			withConfirm(path, key, function()
				local okSet, err = pcall(L.Value, root, path, "set", appName, key)
				if okSet then
					clearFooterError()
				else
					setFooterError(err)
				end
				requestRender()
			end)
		end
	end

	dropdownOverlay:Show()
end

function closeDropdown()
	if dropdownOverlay then
		dropdownOverlay:Hide()
	end
	if pools.dropItem then
		pools.dropItem.releaseAll()
	end
end

function configureCell(rowSpec, controlWidth)
	local kind = rowSpec.kind
	local path = rowSpec.path
	local row

	if kind == "toggle" then
		row = pools.toggle.acquire()
		configureToggle(row, path)
	elseif kind == "range" then
		row = pools.range.acquire()
		configureRange(row, path, controlWidth)
	elseif kind == "select" then
		row = pools.select.acquire()
		configureSelect(row, path, controlWidth)
	elseif kind == "input" then
		row = pools.input.acquire()
		configureInput(row, path, controlWidth)
	elseif kind == "execute" then
		row = pools.execute.acquire()
		configureExecute(row, path, controlWidth)
	elseif kind == "color" then
		row = pools.color.acquire()
		configureColor(row, path)
	elseif kind == "description" then
		row = pools.description.acquire()
		configureDescription(row, path)
	elseif kind == "section" or kind == "header" then
		row = pools.section.acquire()
		configureSection(row, path)
	else
		row = pools.unsupported.acquire()
		configureUnsupported(row, path, kind)
	end

	return row
end

function renderSidebar()
	pools.nav.releaseAll()

	local heights = {}
	for i = 1, #pages do
		heights[i] = Theme.geometry.navRow
	end
	local offsets, total = L.Stack(heights, Theme.geometry.gap)
	sidebarList:SetHeight(math.max(total, CONTENT_H))

	local maxOffset = math.max(0, total - CONTENT_H)
	if sidebarScrollOffset > maxOffset then
		sidebarScrollOffset = maxOffset
	end
	sidebarScroll:SetVerticalScroll(sidebarScrollOffset)

	for i, page in ipairs(pages) do
		local row = pools.nav.acquire()
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", sidebarList, "TOPLEFT", 0, -offsets[i])
		row:SetPoint("TOPRIGHT", sidebarList, "TOPRIGHT", 0, -offsets[i])
		row.label:SetText(page.label or "")

		local active = i == currentPageIndex
		row.isActive = active
		row.activeBar:SetShown(active)
		row.hoverBg:SetShown(active)
		row.onClick = function()
			switchToPage(i)
		end
	end
end

local function layoutContent(rows)
	local barH = rows * Theme.geometry.tabBar
	tabBar:SetShown(rows > 0)
	tabBar:SetHeight(math.max(barH, Theme.geometry.tabBar))
	contentViewH = CONTENT_H - barH
	contentScroll:ClearAllPoints()
	contentScroll:SetPoint("TOPLEFT", sidebarScroll, "TOPRIGHT", 0, -barH)
	contentScroll:SetSize(CONTENT_W, contentViewH)
end

function renderTabBar(tabs, activeIndex)
	pools.tab.releaseAll()
	if not tabs then
		return 0
	end
	local widths = {}
	local buttons = {}
	for i, tab in ipairs(tabs) do
		local button = pools.tab.acquire()
		button.label:SetText(displayLabel(tab.label))
		widths[i] = math.ceil(button.label:GetStringWidth()) + 2 * Theme.geometry.tabPad
		buttons[i] = button
	end

	local placements, rowCount = L.TabRows(widths, CONTENT_W - 2 * Theme.geometry.pad, Theme.geometry.gap)

	for i, tab in ipairs(tabs) do
		local button = buttons[i]
		local p = placements[i]
		button:SetWidth(widths[i])
		button:SetPoint("TOPLEFT", tabBar, "TOPLEFT", Theme.geometry.pad + p.x, -(p.row - 1) * Theme.geometry.tabBar)

		local active = i == activeIndex
		button.isActive = active
		button.activeBar:SetShown(active)
		button.hoverBg:SetShown(active)
		button.onClick = function()
			switchToTab(tab.key)
		end
	end

	return rowCount
end

local function pageTabs(page)
	local ok, tabs = pcall(L.Tabs, root, page.path, appName)
	if not ok then
		setFooterError(tabs)
		return nil
	end
	if not tabs then
		return nil
	end
	local wanted = selectedTab[page.label]
	for i, tab in ipairs(tabs) do
		if tab.key == wanted then
			return tabs, i
		end
	end
	return tabs, 1
end

local function releaseContentRows()
	clearRenderBlocks()
	pools.toggle.releaseAll()
	pools.range.releaseAll()
	pools.select.releaseAll()
	pools.input.releaseAll()
	pools.execute.releaseAll()
	pools.color.releaseAll()
	pools.description.releaseAll()
	pools.section.releaseAll()
	pools.unsupported.releaseAll()
	closeDropdown()
end

function renderContentRows(page, tab)
	local okRows, rowList = pcall(L.PageRows, root, page, tab, appName)
	if not okRows or type(rowList) ~= "table" then
		setFooterError(rowList)
		rowList = {}
	end

	local spans = {}
	for i = 1, #rowList do
		spans[i] = L.Span(root, rowList[i], appName)
	end
	local placements, lineCount = L.Grid(spans, Theme.geometry.columns)

	releaseContentRows()

	local rows = {}
	for i, rowSpec in ipairs(rowList) do
		local controlWidth = (spans[i] == 2) and Theme.geometry.control or Theme.geometry.cellControl
		local ok, cell = pcall(configureCell, rowSpec, controlWidth)
		if ok then
			rows[i] = cell
		else
			setFooterError(cell)
		end
	end

	local lineHeights = {}
	for i, rowSpec in ipairs(rowList) do
		local placement = placements[i]
		if placement and rows[i] then
			local height
			if rowSpec.kind == "section" or rowSpec.kind == "header" then
				height = Theme.geometry.section
			elseif rowSpec.kind == "description" then
				height = rows[i].measuredHeight or Theme.geometry.row
			else
				height = Theme.geometry.row
			end
			local line = placement.row
			if not lineHeights[line] or height > lineHeights[line] then
				lineHeights[line] = height
			end
		end
	end
	for line = 1, lineCount do
		lineHeights[line] = lineHeights[line] or Theme.geometry.row
	end

	local offsets, total = L.Stack(lineHeights, Theme.geometry.gap)
	contentChild:SetHeight(math.max(total, contentViewH))

	for i, rowSpec in ipairs(rowList) do
		local placement = placements[i]
		local row = rows[i]
		if placement and row then
			local line, col = placement.row, placement.col
			local width
			local x
			if spans[i] == 2 then
				width = INNER_W
				x = Theme.geometry.pad
			else
				width = CELL_W
				x = Theme.geometry.pad + (col - 1) * (CELL_W + Theme.geometry.colGap)
			end

			row:ClearAllPoints()
			row:SetSize(width, lineHeights[line])
			row:SetPoint("TOPLEFT", contentChild, "TOPLEFT", x, -offsets[line])

			if rowSpec.kind == "section" or rowSpec.kind == "header" then
				row.bg:Hide()
			else
				row.bg:Show()
				if line % 2 == 1 then
					setColor(row.bg, Theme.color.rowA)
				else
					setColor(row.bg, Theme.color.rowB)
				end
			end
		end
	end

	gridLines = lineCount
	gridCells = #rowList

	local maxOffset = math.max(0, total - contentViewH)
	if contentScrollOffset > maxOffset then
		contentScrollOffset = maxOffset
	end
	contentScroll:SetVerticalScroll(contentScrollOffset)
end

function clearContentRows()
	releaseContentRows()

	contentChild:SetHeight(contentViewH)
	contentScrollOffset = 0
	contentScroll:SetVerticalScroll(0)
	gridLines = 0
	gridCells = 0
end

function renderNow()
	if not frame then
		return
	end

	local okRoot, result = pcall(function()
		return LibStub("AceConfigRegistry-3.0"):GetOptionsTable(appName, "dialog", OPTIONS_UI_NAME)
	end)
	if not okRoot or type(result) ~= "table" then
		setFooterError(result)
		return
	end
	root = result

	local okPages, newPages = pcall(L.Pages, root, appName)
	if not okPages or type(newPages) ~= "table" then
		setFooterError(newPages)
		newPages = {}
	end
	pages = newPages

	if currentPageIndex > #pages or currentPageIndex < 1 then
		currentPageIndex = 1
	end

	renderSidebar()

	local page = pages[currentPageIndex]
	if page then
		local tabs, tabIndex = pageTabs(page)
		currentTab = tabs and tabs[tabIndex] or nil
		tabBar:SetShown(tabs ~= nil)
		local rows = renderTabBar(tabs, tabIndex)
		layoutContent(rows)
		pageLabel:SetText(page.label or "")
		renderContentRows(page, currentTab)
	else
		currentTab = nil
		renderTabBar(nil)
		layoutContent(0)
		pageLabel:SetText("")
		clearContentRows()
	end
end

function switchToPage(index)
	if index == currentPageIndex then
		return
	end
	currentPageIndex = index
	contentScrollOffset = 0
	closeDropdown()
	closeConfirm()
	clearFooterError()
	renderNow()
end

function switchToTab(key)
	local page = pages[currentPageIndex]
	if not page or selectedTab[page.label] == key then
		return
	end
	selectedTab[page.label] = key
	contentScrollOffset = 0
	closeDropdown()
	closeConfirm()
	clearFooterError()
	renderNow()
end

local function buildHeader(win)
	local header = CreateFrame("Frame", nil, win)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(Theme.geometry.header)
	header:EnableMouse(true)

	local headerBg = header:CreateTexture(nil, "BACKGROUND")
	headerBg:SetAllPoints()
	setColor(headerBg, Theme.color.header)

	header:SetScript("OnMouseDown", function(_, button)
		if button == "LeftButton" then
			win:StartMoving()
		end
	end)
	header:SetScript("OnMouseUp", function()
		win:StopMovingOrSizing()
	end)

	local titleLabel = header:CreateFontString(nil, "OVERLAY")
	setFont(titleLabel, Theme.size.title)
	titleLabel:SetPoint("LEFT", header, "LEFT", Theme.geometry.pad, 0)
	titleLabel:SetText("MerrinxUI")
	setTextColor(titleLabel, Theme.color.accent)

	pageLabel = header:CreateFontString(nil, "OVERLAY")
	setFont(pageLabel, Theme.size.label)
	pageLabel:SetPoint("LEFT", titleLabel, "RIGHT", 10, 0)
	setTextColor(pageLabel, Theme.color.textDim)

	local closeButton = CreateFrame("Button", nil, header)
	closeButton:SetSize(28, 28)
	closeButton:SetPoint("RIGHT", header, "RIGHT", -Theme.geometry.pad, 0)

	local closeLabel = closeButton:CreateFontString(nil, "OVERLAY")
	setFont(closeLabel, Theme.size.title)
	closeLabel:SetAllPoints()
	closeLabel:SetJustifyH("CENTER")
	closeLabel:SetText("x")
	setTextColor(closeLabel, Theme.color.text)

	closeButton:SetScript("OnClick", function()
		W:Close()
	end)
end

local function buildSidebar(win)
	sidebarScroll = CreateFrame("ScrollFrame", nil, win)
	sidebarScroll:SetPoint("TOPLEFT", win, "TOPLEFT", 0, -Theme.geometry.header)
	sidebarScroll:SetSize(Theme.geometry.sidebar, CONTENT_H)
	sidebarScroll:EnableMouseWheel(true)

	local sidebarBg = sidebarScroll:CreateTexture(nil, "BACKGROUND")
	sidebarBg:SetAllPoints()
	setColor(sidebarBg, Theme.color.sidebar)

	sidebarList = CreateFrame("Frame", nil, sidebarScroll)
	sidebarList:SetSize(Theme.geometry.sidebar, CONTENT_H)
	sidebarScroll:SetScrollChild(sidebarList)

	sidebarScroll:SetScript("OnMouseWheel", function(_, delta)
		local offset = L.Scroll(sidebarScrollOffset, delta, Theme.geometry.navRow, sidebarList:GetHeight(), CONTENT_H)
		sidebarScrollOffset = offset
		sidebarScroll:SetVerticalScroll(offset)
	end)

	pools.nav = newPool(createNavRow)
end

local function buildContent(win)
	tabBar = CreateFrame("Frame", nil, win)
	tabBar:SetPoint("TOPLEFT", sidebarScroll, "TOPRIGHT", 0, 0)
	tabBar:SetSize(CONTENT_W, Theme.geometry.tabBar)
	tabBar:Hide()

	local tabBarBg = tabBar:CreateTexture(nil, "BACKGROUND")
	tabBarBg:SetAllPoints()
	setColor(tabBarBg, Theme.color.sidebar)

	pools.tab = newPool(createTabButton)

	contentScroll = CreateFrame("ScrollFrame", nil, win)
	contentScroll:SetPoint("TOPLEFT", sidebarScroll, "TOPRIGHT", 0, 0)
	contentScroll:SetSize(CONTENT_W, CONTENT_H)
	contentScroll:EnableMouseWheel(true)

	contentChild = CreateFrame("Frame", nil, contentScroll)
	contentChild:SetSize(CONTENT_W, CONTENT_H)
	contentScroll:SetScrollChild(contentChild)

	contentScroll:SetScript("OnMouseWheel", function(_, delta)
		local offset =
			L.Scroll(contentScrollOffset, delta, Theme.geometry.scrollStep, contentChild:GetHeight(), contentViewH)
		contentScrollOffset = offset
		contentScroll:SetVerticalScroll(offset)
	end)

	pools.toggle = newPool(createToggleRow)
	pools.range = newPool(createRangeRow)
	pools.select = newPool(createSelectRow)
	pools.input = newPool(createInputRow)
	pools.execute = newPool(createExecuteRow)
	pools.color = newPool(createColorRow)
	pools.description = newPool(createDescriptionRow)
	pools.section = newPool(createSectionRow)
	pools.unsupported = newPool(createUnsupportedRow)
end

local function buildFooter(win)
	local footerFrame = CreateFrame("Frame", nil, win)
	footerFrame:SetPoint("BOTTOMLEFT")
	footerFrame:SetPoint("BOTTOMRIGHT")
	footerFrame:SetHeight(Theme.geometry.footer)

	local footerBg = footerFrame:CreateTexture(nil, "BACKGROUND")
	footerBg:SetAllPoints()
	setColor(footerBg, Theme.color.header)

	footerLabel = footerFrame:CreateFontString(nil, "OVERLAY")
	setFont(footerLabel, Theme.size.desc)
	footerLabel:SetPoint("LEFT", footerFrame, "LEFT", Theme.geometry.pad, 0)
	setTextColor(footerLabel, Theme.color.error)
end

local function buildDropdown(win)
	dropdownOverlay = CreateFrame("Frame", nil, win)
	dropdownOverlay:SetFrameLevel(win:GetFrameLevel() + 20)
	dropdownOverlay:Hide()

	local dropdownBg = dropdownOverlay:CreateTexture(nil, "BACKGROUND")
	dropdownBg:SetAllPoints()
	setColor(dropdownBg, Theme.color.field)

	dropdownScroll = CreateFrame("ScrollFrame", nil, dropdownOverlay)
	dropdownScroll:SetAllPoints()
	dropdownScroll:EnableMouseWheel(true)
	dropdownScroll:SetScript("OnMouseWheel", function(_, delta)
		local offset = dropdownScroll:GetVerticalScroll()
		local newOffset =
			L.Scroll(offset, delta, Theme.geometry.dropItem, dropdownChild:GetHeight(), dropdownScroll:GetHeight())
		dropdownScroll:SetVerticalScroll(newOffset)
	end)

	dropdownChild = CreateFrame("Frame", nil, dropdownScroll)
	dropdownScroll:SetScrollChild(dropdownChild)

	pools.dropItem = newPool(createDropItem)
end

local function createDialogButton(parent, xOffset, text, onClick)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(100, 28)
	button:SetPoint("BOTTOM", parent, "BOTTOM", xOffset, 16)

	local buttonBg = button:CreateTexture(nil, "BACKGROUND")
	buttonBg:SetAllPoints()
	setColor(buttonBg, Theme.color.button)

	local label = button:CreateFontString(nil, "OVERLAY")
	setFont(label, Theme.size.value)
	label:SetAllPoints()
	label:SetJustifyH("CENTER")
	label:SetText(text)
	setTextColor(label, Theme.color.text)

	button:SetScript("OnEnter", function()
		setColor(buttonBg, Theme.color.buttonHover)
	end)
	button:SetScript("OnLeave", function()
		setColor(buttonBg, Theme.color.button)
	end)
	button:SetScript("OnClick", onClick)

	return button
end

local function buildConfirm(win)
	confirmDim = CreateFrame("Frame", nil, win)
	confirmDim:SetAllPoints()
	confirmDim:SetFrameLevel(win:GetFrameLevel() + 29)
	confirmDim:EnableMouse(true)
	confirmDim:EnableMouseWheel(true)
	confirmDim:SetScript("OnMouseWheel", function() end)
	confirmDim:Hide()

	local dimTex = confirmDim:CreateTexture(nil, "BACKGROUND")
	dimTex:SetAllPoints()
	setColor(dimTex, Theme.color.overlay)

	confirmOverlay = CreateFrame("Frame", nil, win)
	confirmOverlay:SetSize(Theme.geometry.confirmW, Theme.geometry.confirmH)
	confirmOverlay:SetPoint("CENTER")
	confirmOverlay:SetFrameLevel(win:GetFrameLevel() + 30)
	confirmOverlay:Hide()

	local confirmBg = confirmOverlay:CreateTexture(nil, "BACKGROUND")
	confirmBg:SetAllPoints()
	setColor(confirmBg, Theme.color.header)

	confirmMessage = confirmOverlay:CreateFontString(nil, "OVERLAY")
	setFont(confirmMessage, Theme.size.desc)
	confirmMessage:SetPoint("TOP", confirmOverlay, "TOP", 0, -16)
	confirmMessage:SetWidth(Theme.geometry.confirmW - 32)
	confirmMessage:SetJustifyH("CENTER")
	setTextColor(confirmMessage, Theme.color.textDim)

	createDialogButton(confirmOverlay, 60, "Confirm", function()
		local action = confirmState and confirmState.onConfirm
		closeConfirm()
		if action then
			action()
		end
	end)

	createDialogButton(confirmOverlay, -60, "Cancel", function()
		closeConfirm()
	end)
end

local function build()
	windowFont = ns.Media:FontPath(ns.Media.db.profile.optionsFont)

	frame = CreateFrame("Frame", "MerrinxUIOptionsFrame", UIParent)
	frame:SetSize(Theme.geometry.width, Theme.geometry.height)
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	frame:SetFrameStrata("FULLSCREEN_DIALOG")
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:SetScript("OnHide", closeCleanup)
	frame:Hide()

	local bg = frame:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	setColor(bg, Theme.color.bg)

	buildHeader(frame)
	buildSidebar(frame)
	buildContent(frame)
	buildFooter(frame)
	buildDropdown(frame)
	buildConfirm(frame)

	installEsc(frame)

	LibStub("AceConfigRegistry-3.0").RegisterCallback(W, "ConfigTableChange", "OnConfigTableChange")
	configCallbackRegistered = true
end

function W:Open()
	if not frame then
		build()
	end
	frame:Show()
	frame:Raise()
	closeDropdown()
	closeConfirm()
	renderNow()
end

function W:OpenPage(label, tabKey)
	self:Open()
	for i, page in ipairs(pages) do
		if page.label == label then
			local tabValid = false
			if tabKey ~= nil then
				local tabs = pageTabs(page)
				if tabs then
					for _, tab in ipairs(tabs) do
						if tab.key == tabKey then
							tabValid = true
							break
						end
					end
				end
			end
			if i == currentPageIndex then
				if tabValid then
					switchToTab(tabKey)
				end
			else
				if tabValid then
					selectedTab[label] = tabKey
				end
				switchToPage(i)
			end
			return
		end
	end
end

function W:Close()
	if frame then
		frame:Hide()
	end
end

function W:IsShown()
	return frame ~= nil and frame:IsShown() == true
end

function W:CurrentPage()
	local page = self:IsShown() and pages[currentPageIndex]
	return page and page.label or nil
end

function W:CurrentTab()
	return self:IsShown() and currentTab and currentTab.label or nil
end

function W:OnConfigTableChange(_, changedAppName)
	if changedAppName == appName and frame and frame:IsShown() then
		requestRender()
	end
end

ns.Debug:RegisterChecks("OptionsWindow", function()
	return {
		{
			name = "built",
			run = function()
				return "INFO", frame ~= nil
			end,
		},
		{
			name = "esc",
			run = function()
				if not frame then
					return "SKIP", "not built"
				end
				if escVariant == "special" then
					return "PASS"
				end
				return "FAIL", "esc unavailable"
			end,
		},
		{
			name = "font",
			run = function()
				if not frame then
					return "SKIP", "not built"
				end
				if fontUsed == windowFont then
					return "PASS", fontUsed, windowFont
				end
				return "INFO", "fallback", fontUsed, windowFont
			end,
		},
		{
			name = "font preview",
			run = function()
				local failed = {}
				for key in pairs(previewFailed) do
					failed[#failed + 1] = key
				end
				table.sort(failed)
				return "INFO", #failed, unpack(failed, 1, #failed)
			end,
		},
		{
			name = "config callback",
			run = function()
				if not frame then
					return "SKIP", "not built"
				end
				return configCallbackRegistered and "PASS" or "FAIL"
			end,
		},
		{
			name = "pages",
			run = function()
				local label
				if pages[currentPageIndex] then
					label = pages[currentPageIndex].label
				end
				return "INFO", #pages, label, currentTab and currentTab.label
			end,
		},
		{
			name = "shown",
			run = function()
				return "INFO", frame ~= nil and frame:IsShown() == true
			end,
		},
		{
			name = "grid",
			run = function()
				if not frame then
					return "SKIP", "not built"
				end
				return "INFO", Theme.geometry.columns, gridLines, gridCells
			end,
		},
		{
			name = "color picker",
			run = function()
				if
					type(ColorPickerFrame) == "table"
					and type(ColorPickerFrame.SetupColorPickerAndShow) == "function"
					and type(ColorPickerFrame.GetColorRGB) == "function"
				then
					return "PASS"
				end
				return "FAIL"
			end,
		},
	}
end)
