local addonName, ns = ...

local ReportLogic = ns.IRSReportLogic
local Theme = ns.Theme

local HISTORY_ROWS = 9
local CHARACTER_ROWS = 8
local SELECTED = { 0.4, 0.749, 1, 0.14 }
local INCREASE = "|cff40cc4d"

local Pages = {}
ns.IRSPages = Pages

local function createRow(parent, ctx, index)
	local row = CreateFrame("Button", nil, parent)

	local bg = row:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	ctx.fill(bg, (index % 2 == 1) and Theme.color.rowA or Theme.color.rowB)

	row.selected = row:CreateTexture(nil, "BORDER")
	row.selected:SetAllPoints()
	ctx.fill(row.selected, SELECTED)
	row.selected:Hide()

	local highlight = row:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	ctx.fill(highlight, Theme.color.hover)

	row.cols = {}
	row:Hide()
	return row
end

local function placeColumns(columns, x, width)
	for _, col in ipairs(columns) do
		local span = math.floor(width * col.w)
		col.x = x
		col.width = span - 6
		x = x + span
	end
end

local function layoutRows(frame, rows, columns, top, m, pad)
	for i, row in ipairs(rows) do
		local y = -(top + (i - 1) * m.row)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, y)
		row:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, y)
		row:SetHeight(m.row)
		for _, col in ipairs(columns) do
			local fs = row.cols[col.key]
			fs:ClearAllPoints()
			fs:SetPoint("LEFT", row, "LEFT", col.x, 0)
			fs:SetWidth(col.width)
		end
	end
end

local function createPager(frame, ctx, onPage)
	local prev = ctx.button(frame, "< Prev", function()
		onPage(-1)
	end)
	local next_ = ctx.button(frame, "Next >", function()
		onPage(1)
	end)
	local label = ctx.text(frame, ctx.size.body, Theme.color.textDim)
	label:SetJustifyH("CENTER")
	label:SetPoint("LEFT", prev, "RIGHT", ctx.gap, 0)
	label:SetPoint("RIGHT", next_, "LEFT", -ctx.gap, 0)

	local pager = {}

	function pager.Layout(m)
		ctx.fit(prev, m, 80)
		ctx.fit(next_, m, 80)
		prev:ClearAllPoints()
		prev:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", ctx.pad, 0)
		next_:ClearAllPoints()
		next_:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -ctx.pad, 0)
		return m.control
	end

	function pager.Set(page, pages)
		label:SetText(string.format("Page %d of %d", page, pages))
		ctx.setEnabled(prev, page > 1)
		ctx.setEnabled(next_, page < pages)
	end

	function pager.Clear()
		label:SetText("")
		ctx.setEnabled(prev, false)
		ctx.setEnabled(next_, false)
	end

	return pager
end

local HISTORY_COLUMNS = {
	{ key = "observed", label = "Observed", w = 0.31 },
	{ key = "peak", label = "Peak", w = 0.23 },
	{ key = "acquired", label = "Total acquired", w = 0.23 },
	{ key = "increase", label = "Increase", w = 0.23 },
}

function Pages.CreateHistory(parent, ctx)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetAllPoints(parent)
	frame:Hide()

	local pageNum = 1
	local subject

	local header = CreateFrame("Frame", nil, frame)
	local headerLabels = {}
	for _, col in ipairs(HISTORY_COLUMNS) do
		local fs = ctx.text(header, ctx.size.small, Theme.color.textDim)
		fs:SetText(col.label)
		headerLabels[col.key] = fs
	end

	local rows = {}
	for i = 1, HISTORY_ROWS do
		local row = createRow(frame, ctx, i)
		for _, col in ipairs(HISTORY_COLUMNS) do
			row.cols[col.key] = ctx.text(row, ctx.size.body, Theme.color.text)
		end
		row:SetScript("OnClick", function()
			if row.index then
				ctx.select(subject, row.index)
			end
		end)
		rows[i] = row
	end

	local empty = ctx.text(frame, ctx.size.label, Theme.color.textDim)
	empty:SetPoint("TOP", header, "BOTTOM", 0, -32)
	empty:SetText("No capture yet")
	empty:Hide()

	local page = { frame = frame }

	local pager = createPager(frame, ctx, function(delta)
		pageNum = pageNum + delta
		page:Render()
	end)

	function page.Layout(m, width)
		local inner = width - 2 * ctx.pad
		placeColumns(HISTORY_COLUMNS, 6, inner - 6)

		header:ClearAllPoints()
		header:SetPoint("TOPLEFT", frame, "TOPLEFT", ctx.pad, 0)
		header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -ctx.pad, 0)
		header:SetHeight(m.row)
		for _, col in ipairs(HISTORY_COLUMNS) do
			local fs = headerLabels[col.key]
			fs:ClearAllPoints()
			fs:SetPoint("LEFT", header, "LEFT", col.x, 0)
			fs:SetWidth(col.width)
		end

		layoutRows(frame, rows, HISTORY_COLUMNS, m.row, m, ctx.pad)
		return (HISTORY_ROWS + 1) * m.row + ctx.gap + pager.Layout(m)
	end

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
			pager.Clear()
			return
		end
		empty:Hide()

		local slice, actualPage, pages = ReportLogic.Page(history, pageNum, HISTORY_ROWS)
		pageNum = actualPage
		pager.Set(actualPage, pages)

		local selected = ctx.capture()
		for i, row in ipairs(rows) do
			local item = slice[i]
			if item then
				row.index = item.index
				row.cols.observed:SetText(date("%Y-%m-%d %H:%M", item.at))
				row.cols.peak:SetText(item.peak and ReportLogic.Money(item.peak) or "-")
				row.cols.acquired:SetText(item.acquired and ReportLogic.Money(item.acquired) or "-")
				row.cols.increase:SetText(
					item.increase and (INCREASE .. "+" .. ReportLogic.Money(item.increase) .. "|r") or "-"
				)
				row.selected:SetShown(item.index == selected)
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
	{ key = "name", label = "Name", w = 0.22 },
	{ key = "level", label = "Level", w = 0.08 },
	{ key = "guild", label = "Guild", w = 0.18 },
	{ key = "peak", label = "Peak", w = 0.14 },
	{ key = "acquired", label = "Acquired", w = 0.14 },
	{ key = "lastSeen", label = "Last seen", w = 0.14 },
	{ key = "count", label = "Captures", w = 0.10 },
}

function Pages.CreateCharacters(parent, ctx)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetAllPoints(parent)
	frame:Hide()

	local pageNum = 1
	local query = ""
	local sortKey, sortAscending = "lastSeen", false

	local page = { frame = frame }

	local search = ctx.edit(frame, ctx.size.body)
	local placeholder = ctx.text(search, ctx.size.body, Theme.color.section)
	placeholder:SetPoint("LEFT", search, "LEFT", 6, 0)
	placeholder:SetText("Search name, guild or class")

	local function updatePlaceholder()
		placeholder:SetShown(query == "" and not search:HasFocus())
	end
	search:HookScript("OnEditFocusGained", updatePlaceholder)
	search:HookScript("OnEditFocusLost", updatePlaceholder)
	search:SetScript("OnTextChanged", function(self)
		query = self:GetText() or ""
		pageNum = 1
		updatePlaceholder()
		page:Render()
	end)

	local forgetAll = ctx.button(frame, "Forget all", function()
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

	local header = CreateFrame("Frame", nil, frame)
	local headerButtons = {}

	local function paintHeader()
		for _, col in ipairs(CHARACTER_COLUMNS) do
			local btn = headerButtons[col.key]
			local active = col.key == sortKey
			btn.text:SetText(active and (col.label .. (sortAscending and " ^" or " v")) or col.label)
			local color = (active and Theme.color.accent) or (btn.hover and Theme.color.text) or Theme.color.textDim
			btn.text:SetTextColor(color[1], color[2], color[3], color[4])
		end
	end

	for _, col in ipairs(CHARACTER_COLUMNS) do
		local btn = CreateFrame("Button", nil, header)
		btn.text = ctx.text(btn, ctx.size.small)
		btn.text:SetPoint("LEFT", btn, "LEFT", 0, 0)
		btn.text:SetPoint("RIGHT", btn, "RIGHT", 0, 0)
		btn:SetScript("OnClick", function()
			if sortKey == col.key then
				sortAscending = not sortAscending
			else
				sortKey = col.key
				sortAscending = col.key == "name" or col.key == "guild"
			end
			page:Render()
		end)
		btn:SetScript("OnEnter", function()
			btn.hover = true
			paintHeader()
		end)
		btn:SetScript("OnLeave", function()
			btn.hover = false
			paintHeader()
		end)
		headerButtons[col.key] = btn
	end

	local rows = {}
	for i = 1, CHARACTER_ROWS do
		local row = createRow(frame, ctx, i)
		for _, col in ipairs(CHARACTER_COLUMNS) do
			row.cols[col.key] = ctx.text(row, ctx.size.body, Theme.color.text)
		end
		row.deleteButton = ctx.iconButton(row, "close", function()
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
		row.deleteButton:SetPoint("RIGHT", row, "RIGHT", -4, 0)
		row:SetScript("OnClick", function()
			if row.guid then
				ctx.select(row.guid, nil)
			end
		end)
		rows[i] = row
	end

	local pager = createPager(frame, ctx, function(delta)
		pageNum = pageNum + delta
		page:Render()
	end)

	function page.Layout(m, width)
		local inner = width - 2 * ctx.pad
		local deleteSize = m.row - 6

		search:ClearAllPoints()
		search:SetPoint("TOPLEFT", frame, "TOPLEFT", ctx.pad, 0)
		search:SetSize(math.floor(inner * 0.35), m.control)

		ctx.fit(forgetAll, m)
		forgetAll:ClearAllPoints()
		forgetAll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -ctx.pad, 0)

		local top = m.control + ctx.gap
		placeColumns(CHARACTER_COLUMNS, 6, inner - 6 - deleteSize - 8)

		header:ClearAllPoints()
		header:SetPoint("TOPLEFT", frame, "TOPLEFT", ctx.pad, -top)
		header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -ctx.pad, -top)
		header:SetHeight(m.row)
		for _, col in ipairs(CHARACTER_COLUMNS) do
			local btn = headerButtons[col.key]
			btn:ClearAllPoints()
			btn:SetPoint("LEFT", header, "LEFT", col.x, 0)
			btn:SetSize(col.width, m.row)
		end

		top = top + m.row
		layoutRows(frame, rows, CHARACTER_COLUMNS, top, m, ctx.pad)
		for _, row in ipairs(rows) do
			ctx.fitSquare(row.deleteButton, deleteSize)
		end

		return top + CHARACTER_ROWS * m.row + ctx.gap + pager.Layout(m)
	end

	function page.Render()
		paintHeader()
		updatePlaceholder()

		local rowsData = ReportLogic.Sort(ReportLogic.Filter(ctx.module:Directory(), query), sortKey, sortAscending)
		local slice, actualPage, pages = ReportLogic.Page(rowsData, pageNum, CHARACTER_ROWS)
		pageNum = actualPage
		pager.Set(actualPage, pages)

		local current = ctx.subject()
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
					local c = Theme.color.text
					nameCol:SetTextColor(c[1], c[2], c[3], c[4])
				end
				row.cols.level:SetText(item.level and tostring(item.level) or "?")
				row.cols.guild:SetText(item.guild or "")
				row.cols.peak:SetText(item.peak and ReportLogic.Money(item.peak) or "-")
				row.cols.acquired:SetText(item.acquired and ReportLogic.Money(item.acquired) or "-")
				row.cols.lastSeen:SetText(date("%Y-%m-%d", item.lastSeen))
				row.cols.count:SetText(tostring(item.count or 0))
				row.selected:SetShown(item.guid == current)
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
