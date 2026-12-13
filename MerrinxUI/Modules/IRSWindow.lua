local addonName, ns = ...

local Theme = ns.Theme
local ReportLogic = ns.IRSReportLogic
local IRSPages = ns.IRSPages
local AceGUI = LibStub("AceGUI-3.0")

local W = {}
ns.IRSWindow = W

local GROUPS = ns.IRSLogic.GROUPS
local MONEY_DEF = { money = true }
local LEDGER_ROWS = 16
local PAD = 10
local GAP = 8
local SIZE = { small = -1, body = 0, label = 2, value = 5 }
local ACTIVE_BG = { 0.4, 0.749, 1, 0.22 }
local ACCENT_LINE = { 0.4, 0.749, 1, 0.5 }

local CARD_DEFS = {
	{ key = "acquired", label = "Recorded gold acquired", color = { 0.25, 0.8, 0.3, 1 } },
	{ key = "peak", label = "Most gold ever held", color = { 1, 0.82, 0, 1 } },
	{ key = "wallet", label = "Current wallet", color = Theme.color.accent },
}

local TAB_DEFS = {
	{ key = "ledger", label = "Ledger" },
	{ key = "history", label = "History" },
	{ key = "characters", label = "Characters" },
}

local module
local frame, header, title, subjectLeft, subjectRight
local refreshButton, copyButton, closeButton
local cards, cardFrames = {}, {}
local tabBar, tabButtons = nil, {}
local content, sourceLine
local copyFrame, copyEdit
local ctx

local fontTargets = {}
local editTargets = {}
local tabs = {}
local anchored = false
local currentTab = "ledger"
local subjectGUID
local captureIndex
local ledgerCategory = GROUPS[1].key
local statusText

local function metrics(base)
	return {
		base = base,
		row = base + 10,
		control = base + 10,
		header = base + 22,
		subject = base + 8,
		card = 2 * base + 30,
		tab = base + 16,
		footer = base + 14,
		width = 480 + 20 * base,
	}
end

local function fill(texture, color)
	texture:SetColorTexture(color[1], color[2], color[3], color[4])
end

local function applyFont(target)
	local p = module.db.profile
	ns.Media:SetFont(target.fs, p.font, p.fontSize + target.size, "")
end

local function applyEditFont(target)
	local p = module.db.profile
	target.edit:SetFont(ns.Media:FontPath(p.font), p.fontSize + target.size, "")
end

local function text(parent, size, color)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetJustifyH("LEFT")
	fs:SetWordWrap(false)
	if color then
		fs:SetTextColor(color[1], color[2], color[3], color[4])
	end
	local target = { fs = fs, size = size }
	table.insert(fontTargets, target)
	applyFont(target)
	return fs
end

local function edit(parent, size)
	local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
	box:SetAutoFocus(false)
	box:SetBackdrop({ bgFile = Theme.texture, edgeFile = Theme.texture, edgeSize = 1 })
	box:SetBackdropColor(unpack(Theme.color.field))
	box:SetBackdropBorderColor(unpack(Theme.color.fieldBorder))
	box:SetTextInsets(6, 6, 0, 0)
	local target = { edit = box, size = size }
	table.insert(editTargets, target)
	applyEditFont(target)
	box:SetTextColor(unpack(Theme.color.text))
	box:SetScript("OnEscapePressed", box.ClearFocus)
	box:SetScript("OnEnterPressed", box.ClearFocus)
	box:SetScript("OnEditFocusGained", function()
		box:SetBackdropBorderColor(unpack(Theme.color.accent))
	end)
	box:SetScript("OnEditFocusLost", function()
		box:SetBackdropBorderColor(unpack(Theme.color.fieldBorder))
	end)
	return box
end

local function paint(btn)
	local bg = (btn.active and ACTIVE_BG) or (btn.hover and Theme.color.buttonHover) or Theme.color.button
	fill(btn.bg, bg)
	local color = btn.active and Theme.color.accent or Theme.color.text
	if btn.text then
		btn.text:SetTextColor(color[1], color[2], color[3], color[4])
	end
	if btn.icon then
		btn.icon:SetVertexColor(color[1], color[2], color[3], color[4])
	end
end

local function baseButton(parent, onClick)
	local btn = CreateFrame("Button", nil, parent)
	btn.bg = btn:CreateTexture(nil, "BACKGROUND")
	btn.bg:SetAllPoints()
	btn:SetScript("OnEnter", function()
		btn.hover = true
		paint(btn)
	end)
	btn:SetScript("OnLeave", function()
		btn.hover = false
		paint(btn)
	end)
	if onClick then
		btn:SetScript("OnClick", onClick)
	end
	return btn
end

local function button(parent, label, onClick)
	local btn = baseButton(parent, onClick)
	btn.text = text(btn, SIZE.body)
	btn.text:SetPoint("CENTER")
	btn.text:SetText(label)
	paint(btn)
	return btn
end

local function iconButton(parent, icon, onClick)
	local btn = baseButton(parent, onClick)
	btn.icon = btn:CreateTexture(nil, "ARTWORK")
	btn.icon:SetPoint("CENTER")
	btn.icon:SetTexture(ns.Media:Icon(icon))
	paint(btn)
	return btn
end

local function setActive(btn, active)
	btn.active = active
	paint(btn)
end

local function fit(btn, m, minWidth)
	btn:SetSize(math.max(minWidth or 0, math.ceil(btn.text:GetStringWidth()) + 2 * PAD), m.control)
end

local function fitSquare(btn, size)
	btn:SetSize(size, size)
	local glyph = math.floor(size * 0.6)
	btn.icon:SetSize(glyph, glyph)
end

local function setEnabled(btn, enabled)
	btn:SetEnabled(enabled)
	btn:SetAlpha(enabled and 1 or Theme.disabledAlpha)
end

local function character()
	return module and subjectGUID and module:Character(subjectGUID)
end

local function selectedIndex()
	local ch = character()
	local snaps = ch and ch.snapshots
	if not snaps or #snaps == 0 then
		return nil
	end
	return captureIndex or #snaps
end

local function selectedSnapshot()
	local index = selectedIndex()
	return index and character().snapshots[index]
end

local function valueFor(snap, key)
	local entry = snap and snap.values and snap.values[key]
	local reason = snap and snap.unavailable and snap.unavailable[key]
	return entry, reason
end

local function walletText(snap)
	local own = snap and snap.own
	local wallet = snap and snap.wallet
	if own and type(wallet) == "number" then
		return ReportLogic.Money(wallet)
	elseif own then
		return "Not recorded"
	end
	return "Not exposed for other players"
end

local function className(token)
	if type(token) ~= "string" or token == "" then
		return "?"
	end
	return token:sub(1, 1):upper() .. token:sub(2):lower()
end

local function subjectLabel(ch)
	if not ch then
		return "Unknown"
	end
	local name = ch.name or "Unknown"
	local color = type(RAID_CLASS_COLORS) == "table" and ch.class and RAID_CLASS_COLORS[ch.class]
	if color and type(color.colorStr) == "string" then
		name = "|c" .. color.colorStr .. name .. "|r"
	end
	local label = string.format("%s  |cff9a9a9aLevel %s %s|r", name, ch.level or "?", className(ch.class))
	if ch.guild and ch.guild ~= "" then
		label = label .. "  |cff9a9a9a<" .. ch.guild .. ">|r"
	end
	return label
end

local function updateTabButtons()
	for key, btn in pairs(tabButtons) do
		local active = key == currentTab
		btn.underline:SetShown(active)
		local color = (active and Theme.color.accent) or (btn.hover and Theme.color.text) or Theme.color.textDim
		btn.label:SetTextColor(color[1], color[2], color[3], color[4])
	end
end

local function renderSubjectAndCards()
	subjectLeft:SetText(subjectLabel(character()))
	subjectRight:SetText(statusText or "")

	local snap = selectedSnapshot()
	local acquiredEntry, acquiredReason = valueFor(snap, "acquired")
	cards.acquired:SetText(ReportLogic.ValueText(acquiredEntry, MONEY_DEF, acquiredReason))
	local peakEntry, peakReason = valueFor(snap, "peak")
	cards.peak:SetText(ReportLogic.ValueText(peakEntry, MONEY_DEF, peakReason))
	cards.wallet:SetText(walletText(snap))
end

local function renderSourceLine()
	if module and type(module.Apis) == "function" then
		sourceLine:SetText(ReportLogic.SourceText(module:Apis()))
	else
		sourceLine:SetText("")
	end
end

local function showCopyReport()
	local snap = selectedSnapshot()
	if not snap or not module then
		return
	end

	if not copyFrame then
		local f = AceGUI:Create("Frame")
		f:SetLayout("Fill")
		f:SetCallback("OnClose", function(widget)
			AceGUI:Release(widget)
			copyFrame = nil
			copyEdit = nil
		end)
		local box = AceGUI:Create("MultiLineEditBox")
		box:SetLabel("")
		box:DisableButton(true)
		f:AddChild(box)
		copyFrame, copyEdit = f, box
	end

	copyFrame:SetTitle("IRS report")
	copyFrame:SetStatusText("Ctrl+C to copy")
	copyEdit:SetText(ReportLogic.ReportText(snap, {
		observed = date("%Y-%m-%d %H:%M", snap.at),
		generated = date("%Y-%m-%d %H:%M"),
		source = ReportLogic.SourceText(module:Apis()),
	}))
	copyEdit:SetFocus()
	copyEdit:HighlightText()
	copyFrame.frame:Raise()
end

local function buildLedgerPage()
	local f = CreateFrame("Frame", nil, content)
	f:SetAllPoints()
	f:Hide()

	local empty = text(f, SIZE.label, Theme.color.textDim)
	empty:SetPoint("TOP", f, "TOP", 0, -40)
	empty:SetText("No capture yet")

	local riskRow = CreateFrame("Frame", nil, f)
	local riskText = text(riskRow, SIZE.body, Theme.color.text)
	riskText:SetPoint("LEFT", riskRow, "LEFT", 0, 0)

	local riskTrack = riskRow:CreateTexture(nil, "ARTWORK")
	riskTrack:SetPoint("RIGHT", riskRow, "RIGHT", 0, 0)
	fill(riskTrack, Theme.color.track)

	local riskFill = riskRow:CreateTexture(nil, "OVERLAY")
	riskFill:SetPoint("TOPLEFT", riskTrack, "TOPLEFT")
	riskFill:SetPoint("BOTTOMLEFT", riskTrack, "BOTTOMLEFT")

	local chips = {}
	for i, group in ipairs(GROUPS) do
		local chip = button(f, group.label, function()
			ledgerCategory = group.key
			W:Refresh()
		end)
		chip.key = group.key
		chips[i] = chip
	end

	local half = LEDGER_ROWS / 2
	local rows = {}
	for i = 1, LEDGER_ROWS do
		local rowFrame = CreateFrame("Frame", nil, f)

		local bg = rowFrame:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		fill(bg, ((i - 1) % half % 2 == 0) and Theme.color.rowA or Theme.color.rowB)

		local value = text(rowFrame, SIZE.body, Theme.color.text)
		value:SetJustifyH("RIGHT")
		value:SetPoint("RIGHT", rowFrame, "RIGHT", -6, 0)

		local label = text(rowFrame, SIZE.body, Theme.color.textDim)
		label:SetPoint("LEFT", rowFrame, "LEFT", 6, 0)
		label:SetPoint("RIGHT", value, "LEFT", -6, 0)

		rows[i] = { frame = rowFrame, label = label, value = value }
	end

	local trackWidth = 1

	local function layout(m, width)
		local inner = width - 2 * PAD

		riskRow:ClearAllPoints()
		riskRow:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, 0)
		riskRow:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, 0)
		riskRow:SetHeight(m.row)
		trackWidth = math.floor(inner * 0.4)
		riskTrack:SetSize(trackWidth, math.max(6, math.floor(m.base / 2)))

		local y = m.row + GAP / 2
		local x = PAD
		for _, chip in ipairs(chips) do
			fit(chip, m)
			chip:ClearAllPoints()
			chip:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
			x = x + chip:GetWidth() + 6
		end

		y = y + m.control + GAP
		local colW = (inner - GAP) / 2
		for i, row in ipairs(rows) do
			local col = (i <= half) and 0 or 1
			row.frame:ClearAllPoints()
			row.frame:SetSize(colW, m.row)
			row.frame:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + col * (colW + GAP), -(y + ((i - 1) % half) * m.row))
		end

		return y + half * m.row
	end

	local function render()
		local snap = selectedSnapshot()
		local hasSnap = snap ~= nil
		empty:SetShown(not hasSnap)
		riskRow:SetShown(hasSnap)
		for _, chip in ipairs(chips) do
			chip:SetShown(hasSnap)
			setActive(chip, chip.key == ledgerCategory)
		end
		if not hasSnap then
			for _, row in ipairs(rows) do
				row.frame:Hide()
			end
			return
		end

		local pct, band = ReportLogic.Risk(snap)
		riskText:SetText(ReportLogic.RiskText(pct, band))
		if pct and band then
			riskFill:SetWidth(math.max(1, math.min(1, pct) * trackWidth))
			fill(riskFill, band.color)
			riskFill:Show()
		else
			riskFill:Hide()
		end

		local entries = ReportLogic.Rows(snap, ledgerCategory)
		for i, row in ipairs(rows) do
			local data = entries[i]
			row.frame:SetShown(data ~= nil)
			if data then
				row.label:SetText(data.label)
				row.value:SetText(data.text)
			end
		end
	end

	return { frame = f, Render = render, Layout = layout }
end

local function arrange(m)
	local width = m.width

	header:SetHeight(m.header)
	fitSquare(closeButton, m.control)
	fit(copyButton, m)
	fit(refreshButton, m)

	local y = m.header + GAP
	subjectLeft:SetHeight(m.subject)
	subjectRight:SetHeight(m.subject)
	subjectLeft:ClearAllPoints()
	subjectLeft:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -y)
	subjectRight:ClearAllPoints()
	subjectRight:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -PAD, -y)
	subjectLeft:SetPoint("RIGHT", subjectRight, "LEFT", -GAP, 0)

	y = y + m.subject + GAP
	local cardW = (width - 2 * PAD - 2 * GAP) / 3
	for i, card in ipairs(cardFrames) do
		card:ClearAllPoints()
		card:SetSize(cardW, m.card)
		card:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD + (i - 1) * (cardW + GAP), -y)
	end

	y = y + m.card + GAP
	tabBar:ClearAllPoints()
	tabBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
	tabBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -y)
	tabBar:SetHeight(m.tab)
	local x = PAD
	for _, def in ipairs(TAB_DEFS) do
		local btn = tabButtons[def.key]
		local w = math.ceil(btn.label:GetStringWidth()) + 2 * PAD
		btn:ClearAllPoints()
		btn:SetSize(w, m.tab)
		btn:SetPoint("TOPLEFT", tabBar, "TOPLEFT", x, 0)
		x = x + w + 4
	end

	y = y + m.tab + GAP
	local contentH = 0
	for _, tab in pairs(tabs) do
		contentH = math.max(contentH, tab.Layout(m, width))
	end
	content:ClearAllPoints()
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
	content:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -y)
	content:SetHeight(contentH)

	frame:SetSize(width, y + contentH + GAP + m.footer)
end

local function build()
	frame = CreateFrame("Frame", "MerrinxUIIRS", UIParent, "BackdropTemplate")
	frame:SetFrameStrata("DIALOG")
	frame:SetClampedToScreen(true)
	frame:SetBackdrop({ bgFile = Theme.texture, edgeFile = Theme.texture, edgeSize = 1 })
	frame:SetBackdropColor(unpack(Theme.color.bg))
	frame:SetBackdropBorderColor(unpack(Theme.color.border))
	frame:Hide()

	if type(UISpecialFrames) == "table" then
		table.insert(UISpecialFrames, frame:GetName())
	end

	header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:EnableMouse(true)

	local headerBg = header:CreateTexture(nil, "BACKGROUND")
	headerBg:SetAllPoints()
	fill(headerBg, Theme.color.header)

	local headerLine = header:CreateTexture(nil, "ARTWORK")
	headerLine:SetPoint("BOTTOMLEFT")
	headerLine:SetPoint("BOTTOMRIGHT")
	headerLine:SetHeight(1)
	fill(headerLine, ACCENT_LINE)

	title = text(header, SIZE.label, Theme.color.accent)
	title:SetPoint("LEFT", header, "LEFT", PAD, 0)
	title:SetText("Ironforge Revenue Service")

	closeButton = iconButton(header, "close", function()
		W:Hide()
	end)
	closeButton:SetPoint("RIGHT", header, "RIGHT", -PAD, 0)

	copyButton = button(header, "Copy report", showCopyReport)
	copyButton:SetPoint("RIGHT", closeButton, "LEFT", -6, 0)

	refreshButton = button(header, "Refresh", function()
		if module then
			module:RefreshSubject(subjectGUID)
		end
	end)
	refreshButton:SetPoint("RIGHT", copyButton, "LEFT", -6, 0)

	subjectLeft = text(frame, SIZE.label, Theme.color.text)
	subjectRight = text(frame, SIZE.body, Theme.color.textDim)
	subjectRight:SetJustifyH("RIGHT")

	for i, def in ipairs(CARD_DEFS) do
		local card = CreateFrame("Frame", nil, frame)

		local bg = card:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		fill(bg, Theme.color.field)

		local strip = card:CreateTexture(nil, "ARTWORK")
		strip:SetPoint("TOPLEFT")
		strip:SetPoint("BOTTOMLEFT")
		strip:SetWidth(3)
		fill(strip, def.color)

		local label = text(card, SIZE.small, Theme.color.textDim)
		label:SetPoint("TOPLEFT", card, "TOPLEFT", PAD + 2, -PAD)
		label:SetPoint("TOPRIGHT", card, "TOPRIGHT", -PAD, -PAD)
		label:SetText(def.label)

		local value = text(card, SIZE.value, Theme.color.text)
		value:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", PAD + 2, PAD)
		value:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -PAD, PAD)

		cards[def.key] = value
		cardFrames[i] = card
	end

	tabBar = CreateFrame("Frame", nil, frame)

	local tabLine = tabBar:CreateTexture(nil, "BACKGROUND")
	tabLine:SetPoint("BOTTOMLEFT", tabBar, "BOTTOMLEFT", PAD, 0)
	tabLine:SetPoint("BOTTOMRIGHT", tabBar, "BOTTOMRIGHT", -PAD, 0)
	tabLine:SetHeight(1)
	fill(tabLine, Theme.color.fieldBorder)

	for _, def in ipairs(TAB_DEFS) do
		local btn = CreateFrame("Button", nil, tabBar)

		local label = text(btn, SIZE.label)
		label:SetPoint("CENTER", btn, "CENTER", 0, 1)
		label:SetText(def.label)

		local underline = btn:CreateTexture(nil, "ARTWORK")
		underline:SetPoint("BOTTOMLEFT")
		underline:SetPoint("BOTTOMRIGHT")
		underline:SetHeight(2)
		fill(underline, Theme.color.accent)
		underline:Hide()

		btn.label = label
		btn.underline = underline
		btn:SetScript("OnClick", function()
			W:SetTab(def.key)
		end)
		btn:SetScript("OnEnter", function()
			btn.hover = true
			updateTabButtons()
		end)
		btn:SetScript("OnLeave", function()
			btn.hover = false
			updateTabButtons()
		end)
		tabButtons[def.key] = btn
	end

	content = CreateFrame("Frame", nil, frame)

	sourceLine = text(frame, SIZE.small, Theme.color.section)
	sourceLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", PAD, PAD)
	sourceLine:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -PAD, PAD)

	ctx = {
		module = module,
		size = SIZE,
		pad = PAD,
		gap = GAP,
		subject = function()
			return subjectGUID
		end,
		capture = selectedIndex,
		select = function(guid, index)
			W:ShowSnapshot(guid, index)
		end,
		button = button,
		iconButton = iconButton,
		fit = fit,
		fitSquare = fitSquare,
		setEnabled = setEnabled,
		text = text,
		edit = edit,
		fill = fill,
	}

	tabs.ledger = buildLedgerPage()
	tabs.history = IRSPages.CreateHistory(content, ctx)
	tabs.characters = IRSPages.CreateCharacters(content, ctx)

	for key, tab in pairs(tabs) do
		tab.frame:SetShown(key == currentTab)
	end
	updateTabButtons()

	ns.Mover:Register(frame, "IRS", function()
		return module.db.profile.position
	end, function()
		anchored = false
	end)
	ns.Mover:EnableDrag(frame, header)
end

function W:Init(mod)
	if frame then
		return
	end
	module = mod
	build()
	arrange(metrics(module.db.profile.fontSize))
end

function W:Open(guid, anchor)
	if not frame then
		return
	end
	if guid == nil then
		guid = UnitGUID("player")
	end
	subjectGUID = guid
	captureIndex = nil

	local wasHidden = not frame:IsShown()

	if anchor == true and InspectFrame and InspectFrame:IsShown() then
		frame:ClearAllPoints()
		frame:SetPoint("TOPLEFT", InspectFrame, "TOPRIGHT", 12, 0)
		anchored = true
	elseif wasHidden then
		anchored = false
		ns.Mover:Apply(frame)
	end

	frame:Show()
	if wasHidden then
		self:SetTab("ledger")
	else
		self:Refresh()
	end
end

function W:Hide()
	if not frame then
		return
	end
	frame:Hide()
	anchored = false
end

function W:IsShown()
	return frame ~= nil and frame:IsShown() == true
end

function W:IsAnchored()
	return anchored == true
end

function W:Subject()
	return subjectGUID
end

function W:Frame()
	return frame
end

function W:SetTab(key)
	if not frame or not tabs[key] then
		return
	end
	currentTab = key
	for tabKey, tab in pairs(tabs) do
		tab.frame:SetShown(tabKey == key)
	end
	updateTabButtons()
	self:Refresh()
end

function W:SetStatus(value)
	statusText = value
	if subjectRight then
		subjectRight:SetText(value or "")
	end
end

function W:Refresh()
	if not frame then
		return
	end
	renderSubjectAndCards()
	setEnabled(copyButton, selectedSnapshot() ~= nil)
	renderSourceLine()
	local tab = tabs[currentTab]
	if tab then
		tab:Render()
	end
end

function W:Layout()
	if not frame then
		return
	end
	local p = module.db.profile
	frame:SetScale(p.scale)
	for _, target in ipairs(fontTargets) do
		applyFont(target)
	end
	for _, target in ipairs(editTargets) do
		applyEditFont(target)
	end
	arrange(metrics(p.fontSize))
	if not anchored then
		ns.Mover:Apply(frame)
	end
	if frame:IsShown() then
		self:Refresh()
	end
end

function W:ShowSnapshot(guid, index)
	if not frame then
		return
	end
	subjectGUID = guid
	captureIndex = index
	self:SetTab("ledger")
end

ns.Debug:RegisterChecks("IRS", function()
	return {
		{
			name = "window",
			run = function()
				if not frame then
					return "SKIP", "not initialised"
				end
				local p = module.db.profile
				local scaleOk = math.abs(frame:GetScale() - p.scale) < 0.01
				local widthOk = math.abs(frame:GetWidth() - metrics(p.fontSize).width) < 0.5
				return (scaleOk and widthOk) and "PASS" or "FAIL", frame:IsShown(), anchored, currentTab, p.fontSize
			end,
		},
	}
end)
