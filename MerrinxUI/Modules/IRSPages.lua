local addonName, ns = ...

local ReportLogic = ns.IRSReportLogic

local HISTORY_ROWS = 9
local CHARACTER_ROWS = 8
local ROW_HEIGHT = 24
local SEARCH_WIDTH = 180
local DELETE_WIDTH = 20
local PAGER_WIDTH = 64

local SIZE_DESC = 12
local COLOR_TEXT = { 1, 1, 1, 0.92 }
local COLOR_DIM = { 1, 1, 1, 0.55 }
local COLOR_ROW_A = { 0, 0, 0, 0.10 }
local COLOR_ROW_B = { 0, 0, 0, 0.20 }

local Pages = {}
ns.IRSPages = Pages

local function stripeColor(index)
	return (index % 2 == 1) and COLOR_ROW_A or COLOR_ROW_B
end

local function createPager(frame, ctx, onPage)
	local prev = ctx.button(frame, "< Prev", PAGER_WIDTH, 20, function()
		onPage(-1)
	end)
	prev:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 4, 4)

	local next_ = ctx.button(frame, "Next >", PAGER_WIDTH, 20, function()
		onPage(1)
	end)
	next_:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 4)

	local label = ctx.text(frame, SIZE_DESC, COLOR_DIM)
	label:SetPoint("BOTTOM", frame, "BOTTOM", 0, 4)

	return label
end

local HISTORY_COLUMNS = {
	{ x = 4, width = 150 },
	{ x = 158, width = 100 },
	{ x = 262, width = 120 },
	{ x = 386, width = 100 },
}

function Pages.CreateHistory(parent, ctx)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetAllPoints(parent)
	frame:Hide()

	local pageNum = 1
	local subject

	local header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT")
	header:SetPoint("TOPRIGHT")
	header:SetHeight(ROW_HEIGHT)
	do
		local labels = { "Observed", "Peak", "Total acquired", "Increase" }
		for i, col in ipairs(HISTORY_COLUMNS) do
			local fs = ctx.text(header, SIZE_DESC, COLOR_DIM)
			fs:SetText(labels[i])
			fs:SetPoint("LEFT", header, "LEFT", col.x, 0)
			fs:SetWidth(col.width)
		end
	end

	local rows = {}
	for i = 1, HISTORY_ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("LEFT")
		row:SetPoint("RIGHT")
		row:SetPoint("TOP", (i == 1) and header or rows[i - 1], "BOTTOM")
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.cols = {}
		for c, col in ipairs(HISTORY_COLUMNS) do
			local fs = ctx.text(row, SIZE_DESC, COLOR_TEXT)
			fs:SetPoint("LEFT", row, "LEFT", col.x, 0)
			fs:SetWidth(col.width)
			row.cols[c] = fs
		end
		row:SetScript("OnClick", function()
			if row.index then
				ctx.select(subject, row.index)
			end
		end)
		row:Hide()
		rows[i] = row
	end

	local empty = ctx.text(frame, SIZE_DESC, COLOR_DIM)
	empty:SetPoint("TOP", header, "BOTTOM", 0, -32)
	empty:SetText("No capture yet")
	empty:Hide()

	local page = { frame = frame }

	local pagerLabel = createPager(frame, ctx, function(delta)
		pageNum = pageNum + delta
		page:Render()
	end)

	function page.Render()
		local currentSubject = ctx.subject()
		if currentSubject ~= subject then
			subject = currentSubject
			pageNum = 1
		end

		local character = ctx.module:Character(subject)
		local history = character and ReportLogic.History(character) or {}

		if #history == 0 then
			for _, row in ipairs(rows) do
				row:Hide()
			end
			empty:Show()
			pagerLabel:SetText("")
			return
		end
		empty:Hide()

		local slice, actualPage, pages = ReportLogic.Page(history, pageNum, HISTORY_ROWS)
		pageNum = actualPage
		pagerLabel:SetText(string.format("Page %d/%d", actualPage, pages))

		for i, row in ipairs(rows) do
			local item = slice[i]
			if item then
				row.index = item.index
				row.cols[1]:SetText(date("%Y-%m-%d %H:%M", item.at))
				row.cols[2]:SetText(item.peak and ReportLogic.Money(item.peak) or "-")
				row.cols[3]:SetText(item.acquired and ReportLogic.Money(item.acquired) or "-")
				row.cols[4]:SetText(item.increase and ("+" .. ReportLogic.Money(item.increase)) or "-")
				ctx.fill(row.bg, stripeColor(i))
				row:Show()
			else
				row.index = nil
				row:Hide()
			end
		end
	end

	return page
end

local CHARACTER_COLUMNS = {
	{ key = "name", label = "Name", x = 4, width = 140 },
	{ key = "level", label = "Level", x = 148, width = 36 },
	{ key = "guild", label = nil, x = 188, width = 90 },
	{ key = "peak", label = "Peak", x = 282, width = 70 },
	{ key = "acquired", label = "Acquired", x = 356, width = 70 },
	{ key = "lastSeen", label = "Last seen", x = 430, width = 80 },
	{ key = "count", label = "Captures", x = 514, width = 50 },
}

function Pages.CreateCharacters(parent, ctx)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetAllPoints(parent)
	frame:Hide()

	local pageNum = 1
	local query = ""
	local sortKey, sortAscending = "lastSeen", false

	local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	search:SetSize(SEARCH_WIDTH, 20)
	search:SetAutoFocus(false)
	search:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -4)
	search:SetText("")

	local page = { frame = frame }

	local forgetAll = ctx.button(frame, "Forget all", 100, 20, function()
		ns.Popup:Show("IRS:forget", {
			title = "IRS",
			text = "Delete all stored IRS captures?",
			buttons = {
				{
					text = "Forget all",
					onClick = function()
						ctx.module:ForgetAll()
					end,
				},
				{ text = "Cancel" },
			},
		})
	end)
	forgetAll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -4)

	search:SetScript("OnTextChanged", function(self)
		query = self:GetText() or ""
		pageNum = 1
		page:Render()
	end)

	local header = CreateFrame("Frame", nil, frame)
	header:SetPoint("TOPLEFT", search, "BOTTOMLEFT", -4, -4)
	header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, 0)
	header:SetHeight(20)

	for _, col in ipairs(CHARACTER_COLUMNS) do
		if col.label then
			local button = ctx.button(header, col.label, col.width, 20, function()
				if sortKey == col.key then
					sortAscending = not sortAscending
				else
					sortKey = col.key
					sortAscending = col.key == "name"
				end
				page:Render()
			end)
			button:SetPoint("LEFT", header, "LEFT", col.x, 0)
		end
	end

	local rows = {}
	for i = 1, CHARACTER_ROWS do
		local row = CreateFrame("Button", nil, frame)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("LEFT")
		row:SetPoint("RIGHT")
		row:SetPoint("TOP", (i == 1) and header or rows[i - 1], "BOTTOM")
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.cols = {}
		for _, col in ipairs(CHARACTER_COLUMNS) do
			local fs = ctx.text(row, SIZE_DESC, COLOR_TEXT)
			fs:SetPoint("LEFT", row, "LEFT", col.x, 0)
			fs:SetWidth(col.width)
			row.cols[col.key] = fs
		end
		row.deleteButton = ctx.button(row, "x", DELETE_WIDTH, DELETE_WIDTH, function()
			local guid, name = row.guid, row.name
			ns.Popup:Show("IRS:delete", {
				title = "IRS",
				text = "Delete stored captures for " .. (name or "?") .. "?",
				buttons = {
					{
						text = "Delete",
						onClick = function()
							ctx.module:DeleteCharacter(guid)
							page:Render()
						end,
					},
					{ text = "Cancel" },
				},
			})
		end)
		row.deleteButton:SetPoint("RIGHT", row, "RIGHT", -2, 0)
		row:SetScript("OnClick", function()
			if row.guid then
				ctx.select(row.guid, nil)
			end
		end)
		row:Hide()
		rows[i] = row
	end

	local pagerLabel = createPager(frame, ctx, function(delta)
		pageNum = pageNum + delta
		page:Render()
	end)

	function page.Render()
		local rowsData = ReportLogic.Sort(ReportLogic.Filter(ctx.module:Directory(), query), sortKey, sortAscending)
		local slice, actualPage, pages = ReportLogic.Page(rowsData, pageNum, CHARACTER_ROWS)
		pageNum = actualPage
		pagerLabel:SetText(string.format("Page %d/%d", actualPage, pages))

		for i, row in ipairs(rows) do
			local item = slice[i]
			if item then
				row.guid = item.guid
				row.name = item.name
				local color = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[item.class]
				local nameCol = row.cols.name
				nameCol:SetText(item.name or "?")
				if color then
					nameCol:SetTextColor(color.r, color.g, color.b, 1)
				else
					nameCol:SetTextColor(COLOR_TEXT[1], COLOR_TEXT[2], COLOR_TEXT[3], COLOR_TEXT[4])
				end
				row.cols.level:SetText(item.level and tostring(item.level) or "?")
				row.cols.guild:SetText(item.guild or "")
				row.cols.peak:SetText(item.peak and ReportLogic.Money(item.peak) or "-")
				row.cols.acquired:SetText(item.acquired and ReportLogic.Money(item.acquired) or "-")
				row.cols.lastSeen:SetText(date("%Y-%m-%d", item.lastSeen))
				row.cols.count:SetText(tostring(item.count or 0))
				ctx.fill(row.bg, stripeColor(i))
				row:Show()
			else
				row.guid = nil
				row:Hide()
			end
		end
	end

	return page
end

ns.Debug:RegisterChecks("IRS", function()
	return {
		{
			name = "pages",
			run = function()
				local ok = type(Pages.CreateHistory) == "function" and type(Pages.CreateCharacters) == "function"
				return ok and "PASS" or "FAIL"
			end,
		},
	}
end)
