local addonName, ns = ...

local Theme = ns.Theme
local FontLogic = ns.FontLogic
local ReportLogic = ns.IRSReportLogic
local IRSPages = ns.IRSPages
local AceGUI = LibStub("AceGUI-3.0")

local W = {}
ns.IRSWindow = W

local GROUPS = ns.IRSLogic.GROUPS
local MONEY_DEF = { money = true }

local module
local frame, header, subjectLeft, subjectRight
local refreshButton, copyButton, closeButton
local cards = {}
local tabBar, tabButtons = nil, {}
local content, sourceLine
local copyFrame, copyEdit
local ctx

local fontTargets = {}
local tabs = {}
local anchored = false
local currentTab = "ledger"
local subjectGUID
local captureIndex
local ledgerCategory = GROUPS[1].key
local statusText

local function registerFont(fs, size)
	table.insert(fontTargets, { fs = fs, size = size })
	ns.Media:SetFont(fs, FontLogic.GLOBAL, size, "")
end

local function themedButton(parent, text, width, height, onClick)
	local btn = CreateFrame("Button", nil, parent)
	btn:SetSize(width, height)

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(unpack(Theme.color.button))

	local label = btn:CreateFontString(nil, "OVERLAY")
	label:SetAllPoints()
	label:SetJustifyH("CENTER")
	label:SetText(text)
	label:SetTextColor(unpack(Theme.color.text))
	registerFont(label, Theme.size.desc)
	btn.text = label

	btn:SetScript("OnEnter", function()
		bg:SetColorTexture(unpack(Theme.color.buttonHover))
	end)
	btn:SetScript("OnLeave", function()
		bg:SetColorTexture(unpack(Theme.color.button))
	end)
	if onClick then
		btn:SetScript("OnClick", onClick)
	end

	return btn
end

local function character()
	return module and subjectGUID and module:Character(subjectGUID)
end

local function selectedSnapshot()
	local ch = character()
	local snaps = ch and ch.snapshots
	if not snaps or #snaps == 0 then
		return nil
	end
	return snaps[captureIndex or #snaps]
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

local function subjectLabel(ch)
	if not ch then
		return "Unknown"
	end
	local text = string.format("%s - level %s %s", ch.name or "Unknown", ch.level or "?", ch.class or "?")
	if ch.guild and ch.guild ~= "" then
		text = text .. " - " .. ch.guild
	end
	return text
end

local function categoryLabel()
	for _, group in ipairs(GROUPS) do
		if group.key == ledgerCategory then
			return group.label
		end
	end
	return ""
end

local function updateTabButtons()
	for key, btn in pairs(tabButtons) do
		local active = key == currentTab
		btn.underline:SetShown(active)
		local color = active and Theme.color.accent or Theme.color.text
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

local function updateCopyButton()
	if selectedSnapshot() then
		copyButton:Enable()
		copyButton:SetAlpha(1)
	else
		copyButton:Disable()
		copyButton:SetAlpha(Theme.disabledAlpha)
	end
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
		local edit = AceGUI:Create("MultiLineEditBox")
		edit:SetLabel("")
		edit:DisableButton(true)
		f:AddChild(edit)
		copyFrame, copyEdit = f, edit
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

	local empty = ctx.text(f, Theme.size.label, Theme.color.textDim)
	empty:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
	empty:SetText("No capture yet")

	local riskRow = CreateFrame("Frame", nil, f)
	riskRow:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
	riskRow:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, 0)
	riskRow:SetHeight(20)

	local riskText = ctx.text(riskRow, Theme.size.label, Theme.color.text)
	riskText:SetPoint("LEFT", riskRow, "LEFT", 0, 0)

	local riskTrack = riskRow:CreateTexture(nil, "ARTWORK")
	riskTrack:SetSize(200, 10)
	riskTrack:SetPoint("RIGHT", riskRow, "RIGHT", 0, 0)
	ctx.fill(riskTrack, Theme.color.track)

	local riskFill = riskRow:CreateTexture(nil, "OVERLAY")
	riskFill:SetHeight(10)
	riskFill:SetWidth(1)
	riskFill:SetPoint("LEFT", riskTrack, "LEFT", 0, 0)

	local categoryBtn = ctx.button(f, "Category: " .. GROUPS[1].label, 160, 20, nil)
	categoryBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -24)
	categoryBtn:SetScript("OnClick", function()
		if type(MenuUtil) ~= "table" or type(MenuUtil.CreateContextMenu) ~= "function" then
			return
		end
		MenuUtil.CreateContextMenu(categoryBtn, function(_, root)
			for _, group in ipairs(GROUPS) do
				root:CreateButton(group.label, function()
					ledgerCategory = group.key
					W:Refresh()
				end)
			end
		end)
	end)

	local GRID_Y = -52
	local ROW_H = 20
	local GRID_PAD = 8
	local COL_GAP = 8
	local colW = (690 - 2 * GRID_PAD - COL_GAP) / 2

	local rows = {}
	for i = 1, 16 do
		local col = (i <= 8) and 1 or 2
		local row = (i <= 8) and i or (i - 8)

		local rowFrame = CreateFrame("Frame", nil, f)
		rowFrame:SetSize(colW, ROW_H)
		rowFrame:SetPoint("TOPLEFT", f, "TOPLEFT", GRID_PAD + (col - 1) * (colW + COL_GAP), GRID_Y - (row - 1) * ROW_H)

		local bg = rowFrame:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		ctx.fill(bg, (row % 2 == 1) and Theme.color.rowA or Theme.color.rowB)

		local label = ctx.text(rowFrame, Theme.size.desc, Theme.color.text)
		label:SetPoint("LEFT", rowFrame, "LEFT", 4, 0)

		local value = ctx.text(rowFrame, Theme.size.desc, Theme.color.textDim)
		value:SetJustifyH("RIGHT")
		value:SetPoint("RIGHT", rowFrame, "RIGHT", -4, 0)

		rows[i] = { frame = rowFrame, label = label, value = value }
	end

	local function render()
		local snap = selectedSnapshot()
		if not snap then
			empty:Show()
			riskRow:Hide()
			categoryBtn:Hide()
			for _, row in ipairs(rows) do
				row.frame:Hide()
			end
			return
		end

		empty:Hide()
		riskRow:Show()
		categoryBtn:Show()

		local pct, band = ReportLogic.Risk(snap)
		riskText:SetText(ReportLogic.RiskText(pct, band))
		if pct and band then
			riskFill:SetWidth(math.max(1, pct * 200))
			ctx.fill(riskFill, band.color)
			riskFill:Show()
		else
			riskFill:Hide()
		end

		categoryBtn.text:SetText("Category: " .. categoryLabel())

		local entries = ReportLogic.Rows(snap, ledgerCategory)
		for i = 1, 16 do
			local row = rows[i]
			local data = entries[i]
			row.frame:SetShown(data ~= nil)
			if data then
				row.label:SetText(data.label)
				row.value:SetText(data.text)
			end
		end
	end

	return { frame = f, Render = render }
end

local function build()
	frame = CreateFrame("Frame", "MerrinxUIIRS", UIParent, "BackdropTemplate")
	frame:SetSize(690, 432)
	frame:SetFrameStrata("DIALOG")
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
	header:SetHeight(32)
	header:EnableMouse(true)

	local headerBg = header:CreateTexture(nil, "BACKGROUND")
	headerBg:SetAllPoints()
	headerBg:SetColorTexture(unpack(Theme.color.header))

	local title = header:CreateFontString(nil, "OVERLAY")
	title:SetPoint("LEFT", header, "LEFT", 8, 0)
	title:SetText("Ironforge Revenue Service")
	title:SetTextColor(unpack(Theme.color.accent))
	registerFont(title, Theme.size.label)

	closeButton = themedButton(header, "X", 24, 20, function()
		W:Hide()
	end)
	closeButton:SetPoint("RIGHT", header, "RIGHT", -8, 0)

	copyButton = themedButton(header, "Copy report", 96, 20, showCopyReport)
	copyButton:SetPoint("RIGHT", closeButton, "LEFT", -6, 0)

	refreshButton = themedButton(header, "Refresh", 72, 20, function()
		if module then
			module:RefreshSubject(subjectGUID)
		end
	end)
	refreshButton:SetPoint("RIGHT", copyButton, "LEFT", -6, 0)

	subjectLeft = frame:CreateFontString(nil, "OVERLAY")
	subjectLeft:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -36)
	subjectLeft:SetJustifyH("LEFT")
	subjectLeft:SetTextColor(unpack(Theme.color.text))
	registerFont(subjectLeft, Theme.size.label)

	subjectRight = frame:CreateFontString(nil, "OVERLAY")
	subjectRight:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -36)
	subjectRight:SetJustifyH("RIGHT")
	subjectRight:SetTextColor(unpack(Theme.color.textDim))
	registerFont(subjectRight, Theme.size.desc)

	local CARD_PAD, CARD_GAP, CARD_H = 8, 8, 56
	local cardW = (690 - 2 * CARD_PAD - 2 * CARD_GAP) / 3
	local CARD_DEFS = {
		{ key = "acquired", label = "Recorded gold acquired" },
		{ key = "peak", label = "Most gold ever held" },
		{ key = "wallet", label = "Current wallet" },
	}
	for i, def in ipairs(CARD_DEFS) do
		local card = CreateFrame("Frame", nil, frame)
		card:SetSize(cardW, CARD_H)
		card:SetPoint("TOPLEFT", frame, "TOPLEFT", CARD_PAD + (i - 1) * (cardW + CARD_GAP), -56)

		local bg = card:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(unpack(Theme.color.field))

		local label = card:CreateFontString(nil, "OVERLAY")
		label:SetPoint("TOPLEFT", card, "TOPLEFT", 8, -8)
		label:SetJustifyH("LEFT")
		label:SetText(def.label)
		label:SetTextColor(unpack(Theme.color.textDim))
		registerFont(label, Theme.size.desc)

		local value = card:CreateFontString(nil, "OVERLAY")
		value:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 8, 8)
		value:SetJustifyH("LEFT")
		value:SetTextColor(unpack(Theme.color.text))
		registerFont(value, Theme.size.value)

		cards[def.key] = value
	end

	tabBar = CreateFrame("Frame", nil, frame)
	tabBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -120)
	tabBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -120)
	tabBar:SetHeight(24)

	local TAB_DEFS = {
		{ key = "ledger", label = "Ledger" },
		{ key = "history", label = "History" },
		{ key = "characters", label = "Characters" },
	}
	local x = 0
	for _, def in ipairs(TAB_DEFS) do
		local btn = CreateFrame("Button", nil, tabBar)
		btn:SetHeight(24)

		local label = btn:CreateFontString(nil, "OVERLAY")
		label:SetPoint("LEFT", btn, "LEFT", 0, 0)
		label:SetJustifyH("LEFT")
		label:SetText(def.label)
		registerFont(label, Theme.size.nav)

		local width = math.ceil(label:GetStringWidth()) + 16
		btn:SetWidth(width)
		btn:SetPoint("TOPLEFT", tabBar, "TOPLEFT", x, 0)
		x = x + width + 16

		local underline = btn:CreateTexture(nil, "ARTWORK")
		underline:SetPoint("BOTTOMLEFT")
		underline:SetPoint("BOTTOMRIGHT")
		underline:SetHeight(2)
		underline:SetColorTexture(unpack(Theme.color.accent))
		underline:Hide()

		btn.label = label
		btn.underline = underline
		btn:SetScript("OnClick", function()
			W:SetTab(def.key)
		end)
		tabButtons[def.key] = btn
	end

	content = CreateFrame("Frame", nil, frame)
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -148)
	content:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -148)
	content:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 24)
	content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 24)

	sourceLine = frame:CreateFontString(nil, "OVERLAY")
	sourceLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 8, 6)
	sourceLine:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 6)
	sourceLine:SetJustifyH("LEFT")
	sourceLine:SetTextColor(unpack(Theme.color.textDim))
	registerFont(sourceLine, Theme.size.desc)

	ctx = {
		module = module,
		subject = function()
			return subjectGUID
		end,
		select = function(guid, index)
			W:ShowSnapshot(guid, index)
		end,
		button = themedButton,
		text = function(parent, size, color)
			local fs = parent:CreateFontString(nil, "OVERLAY")
			fs:SetJustifyH("LEFT")
			if color then
				fs:SetTextColor(color[1], color[2], color[3], color[4])
			end
			registerFont(fs, size)
			return fs
		end,
		fill = function(texture, color)
			texture:SetColorTexture(color[1], color[2], color[3], color[4])
		end,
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

function W:SetStatus(text)
	statusText = text
	if subjectRight then
		subjectRight:SetText(text or "")
	end
end

function W:Refresh()
	if not frame then
		return
	end
	renderSubjectAndCards()
	updateCopyButton()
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
	frame:SetScale(module.db.profile.scale)
	for _, t in ipairs(fontTargets) do
		ns.Media:SetFont(t.fs, FontLogic.GLOBAL, t.size, "")
	end
	if not anchored then
		ns.Mover:Apply(frame)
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
				local ok = math.abs(frame:GetScale() - module.db.profile.scale) < 0.01
				return ok and "PASS" or "FAIL", frame:IsShown(), anchored, currentTab
			end,
		},
	}
end)
