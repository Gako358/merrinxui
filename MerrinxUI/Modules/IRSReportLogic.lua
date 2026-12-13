local addonName, ns = ...

local Data = ns.IRSLogic

local ReportLogic = {}
ns.IRSReportLogic = ReportLogic

ReportLogic.BANDS = {
	{ key = "low", label = "Low", max = 0.05, color = { 0.25, 0.8, 0.3, 1 } },
	{ key = "moderate", label = "Moderate", max = 0.20, color = { 1, 0.82, 0, 1 } },
	{ key = "elevated", label = "Elevated", max = 0.50, color = { 1, 0.5, 0.1, 1 } },
	{ key = "high", label = "High", max = nil, color = { 0.9, 0.3, 0.25, 1 } },
}

local ACTIVITY_BANDS = {
	{ max = 2, label = "Low" },
	{ max = 5, label = "Moderate" },
	{ max = nil, label = "High" },
}

local DEFS_BY_KEY = {}
for _, def in ipairs(Data.DEFS) do
	DEFS_BY_KEY[def.key] = def
end

local function bandFor(pct)
	for _, band in ipairs(ReportLogic.BANDS) do
		if band.max == nil or pct < band.max then
			return band
		end
	end
end

local function activityLabel(nonZero)
	for _, band in ipairs(ACTIVITY_BANDS) do
		if band.max == nil or nonZero <= band.max then
			return band.label
		end
	end
end

local function withDefault(value, default)
	if value == nil then
		return default
	end
	return value
end

function ReportLogic.Count(n)
	local reversed = tostring(n):reverse():gsub("(%d%d%d)", "%1,")
	local grouped = reversed:reverse()
	if grouped:sub(1, 1) == "," then
		grouped = grouped:sub(2)
	end
	return grouped
end

function ReportLogic.Money(copper)
	copper = copper or 0
	local gold = math.floor(copper / 10000)
	local remainder = copper % 10000
	local silver = math.floor(remainder / 100)
	local coppers = remainder % 100

	local parts = {}
	if gold > 0 then
		parts[#parts + 1] = ReportLogic.Count(gold) .. "g"
	end
	if silver > 0 then
		parts[#parts + 1] = silver .. "s"
	end
	if coppers > 0 then
		parts[#parts + 1] = coppers .. "c"
	end
	if #parts == 0 then
		return "0c"
	end
	return table.concat(parts, " ")
end

function ReportLogic.ValueText(entry, def, reason)
	if type(entry) == "table" then
		if type(entry.number) == "number" then
			if type(def) == "table" and def.money then
				return ReportLogic.Money(entry.number)
			end
			return ReportLogic.Count(entry.number)
		end
		if type(entry.display) == "string" then
			return entry.display
		end
	end
	return Data.REASONS[reason or "notReported"]
end

function ReportLogic.Risk(snap)
	if type(snap) ~= "table" or type(snap.values) ~= "table" then
		return nil, nil
	end
	local peakEntry = snap.values.peak
	local acquiredEntry = snap.values.acquired
	local peak = type(peakEntry) == "table" and peakEntry.number or nil
	local acquired = type(acquiredEntry) == "table" and acquiredEntry.number or nil
	if type(peak) ~= "number" or peak <= 0 or type(acquired) ~= "number" then
		return nil, nil
	end
	local pct = math.max(0, peak - acquired) / peak
	return pct, bandFor(pct)
end

function ReportLogic.RiskText(pct, band)
	if type(pct) ~= "number" or type(band) ~= "table" then
		return "Risk factor: not enough data"
	end
	return string.format("Risk factor: %d%% (%s)", math.floor(pct * 100 + 0.5), band.label)
end

function ReportLogic.Activity(snap)
	local values = (type(snap) == "table" and type(snap.values) == "table") and snap.values or {}
	local nonZero, readable, total = 0, 0, 0
	for _, def in ipairs(Data.DEFS) do
		if def.group == "activity" then
			total = total + 1
			local entry = values[def.key]
			if entry ~= nil then
				readable = readable + 1
				if type(entry.number) == "number" and entry.number ~= 0 then
					nonZero = nonZero + 1
				end
			end
		end
	end
	return { nonZero = nonZero, readable = readable, total = total, label = activityLabel(nonZero) }
end

function ReportLogic.ActivityText(a)
	return string.format(
		"Activity: %d of %d counters non-zero (%s); %d/%d readable",
		a.nonZero,
		a.total,
		a.label,
		a.readable,
		a.total
	)
end

function ReportLogic.Professions(snap)
	local values = (type(snap) == "table" and type(snap.values) == "table") and snap.values or {}
	local unavailable = (type(snap) == "table" and type(snap.unavailable) == "table") and snap.unavailable or {}

	local numeric, other = {}, {}
	for _, def in ipairs(Data.DEFS) do
		if def.group == "professions" then
			local entry = values[def.key]
			if type(entry) == "table" and type(entry.number) == "number" then
				numeric[#numeric + 1] = { def = def, entry = entry }
			else
				other[#other + 1] = { def = def, entry = entry, reason = unavailable[def.key] }
			end
		end
	end

	table.sort(numeric, function(a, b)
		if a.entry.number ~= b.entry.number then
			return a.entry.number > b.entry.number
		end
		return a.def.label < b.def.label
	end)

	local max = 0
	for _, row in ipairs(numeric) do
		if row.entry.number > max then
			max = row.entry.number
		end
	end

	local rows = {}
	for _, row in ipairs(numeric) do
		rows[#rows + 1] = { def = row.def, entry = row.entry, reason = nil, top = max > 0 and row.entry.number == max }
	end
	for _, row in ipairs(other) do
		rows[#rows + 1] = { def = row.def, entry = row.entry, reason = row.reason, top = false }
	end
	return rows
end

function ReportLogic.Rows(snap, groupKey)
	local rows = {}
	if groupKey == "professions" then
		for _, row in ipairs(ReportLogic.Professions(snap)) do
			local label = row.def.label
			if row.top then
				label = label .. "*"
			end
			rows[#rows + 1] = { label = label, text = ReportLogic.ValueText(row.entry, row.def, row.reason) }
		end
		return rows
	end

	local values = (type(snap) == "table" and type(snap.values) == "table") and snap.values or {}
	local unavailable = (type(snap) == "table" and type(snap.unavailable) == "table") and snap.unavailable or {}
	for _, def in ipairs(Data.DEFS) do
		if def.group == groupKey then
			rows[#rows + 1] =
				{ label = def.label, text = ReportLogic.ValueText(values[def.key], def, unavailable[def.key]) }
		end
	end
	return rows
end

function ReportLogic.History(character)
	local rows = {}
	if type(character) ~= "table" or type(character.snapshots) ~= "table" then
		return rows
	end
	local snaps = character.snapshots
	for i = #snaps, 1, -1 do
		local snap = snaps[i]
		local values = (type(snap) == "table" and type(snap.values) == "table") and snap.values or nil
		local peak = values and type(values.peak) == "table" and values.peak.number or nil
		local acquired = values and type(values.acquired) == "table" and values.acquired.number or nil
		rows[#rows + 1] = {
			index = i,
			at = type(snap) == "table" and snap.at or nil,
			peak = peak,
			acquired = acquired,
			increase = Data.Increase(snaps[i - 1], snap),
		}
	end
	return rows
end

function ReportLogic.Directory(store)
	local rows = {}
	if type(store) ~= "table" or type(store.characters) ~= "table" then
		return rows
	end
	for guid, character in pairs(store.characters) do
		if type(character) == "table" and type(character.snapshots) == "table" then
			local count = #character.snapshots
			local latest = character.snapshots[count]
			local values = (type(latest) == "table" and type(latest.values) == "table") and latest.values or nil
			local peak = values and type(values.peak) == "table" and values.peak.number or nil
			local acquired = values and type(values.acquired) == "table" and values.acquired.number or nil
			rows[#rows + 1] = {
				guid = guid,
				name = character.name,
				class = character.class,
				level = character.level,
				guild = character.guild,
				lastSeen = character.lastSeen,
				count = count,
				peak = peak,
				acquired = acquired,
			}
		end
	end
	return rows
end

function ReportLogic.Filter(rows, query)
	local trimmed = (query or ""):match("^%s*(.-)%s*$"):lower()
	local result = {}
	for _, row in ipairs(rows) do
		if trimmed == "" then
			result[#result + 1] = row
		else
			local name = type(row.name) == "string" and row.name:lower() or ""
			local guild = type(row.guild) == "string" and row.guild:lower() or ""
			local class = type(row.class) == "string" and row.class:lower() or ""
			if name:find(trimmed, 1, true) or guild:find(trimmed, 1, true) or class:find(trimmed, 1, true) then
				result[#result + 1] = row
			end
		end
	end
	return result
end

function ReportLogic.Sort(rows, key, ascending)
	table.sort(rows, function(a, b)
		local av, bv = a[key], b[key]
		if type(av) == "string" then
			av = av:lower()
		end
		if type(bv) == "string" then
			bv = bv:lower()
		end

		if av == nil or bv == nil then
			if av == nil and bv ~= nil then
				return false
			elseif bv == nil and av ~= nil then
				return true
			end
		elseif av ~= bv then
			if ascending then
				return av < bv
			end
			return av > bv
		end

		local an = type(a.name) == "string" and a.name:lower() or ""
		local bn = type(b.name) == "string" and b.name:lower() or ""
		if an ~= bn then
			return an < bn
		end
		return (a.guid or "") < (b.guid or "")
	end)
	return rows
end

function ReportLogic.Page(items, page, per)
	local total = #items
	local pages = math.max(1, math.ceil(total / per))
	if page < 1 then
		page = 1
	elseif page > pages then
		page = pages
	end
	local first = (page - 1) * per + 1
	local last = math.min(total, page * per)
	local slice = {}
	for i = first, last do
		slice[#slice + 1] = items[i]
	end
	return slice, page, pages
end

local function availability(v)
	if v then
		return "available"
	end
	return "unavailable"
end

function ReportLogic.SourceText(apis)
	apis = apis or {}
	return string.format(
		"Source: Blizzard statistics; own: %s, others: %s, ID check: %s, inspect: %s",
		availability(apis.own),
		availability(apis.others),
		availability(apis.validation),
		availability(apis.inspect)
	)
end

local function walletText(snap)
	if snap.own then
		if type(snap.wallet) == "number" then
			return ReportLogic.Money(snap.wallet)
		end
		return "Not recorded"
	end
	return "Not exposed for other players"
end

local function rowValueText(snap, key)
	local values = type(snap) == "table" and snap.values or nil
	local unavailable = type(snap) == "table" and snap.unavailable or nil
	local entry = values and values[key]
	local reason = unavailable and unavailable[key]
	return ReportLogic.ValueText(entry, DEFS_BY_KEY[key], reason)
end

function ReportLogic.ReportText(snap, opts)
	opts = opts or {}
	local guildPart = ""
	if type(snap.guild) == "string" and snap.guild ~= "" then
		guildPart = ", " .. snap.guild
	end

	local lines = {
		"Ironforge Revenue Service report",
		string.format(
			"Character: %s, level %s %s%s",
			withDefault(snap.name, "?"),
			withDefault(snap.level, "?"),
			withDefault(snap.class, "?"),
			guildPart
		),
		string.format("Observed: %s", opts.observed),
		string.format("Generated: %s", opts.generated),
		string.format("Build: %s", withDefault(snap.build, "unknown")),
		opts.source,
		"Figures are Blizzard statistics as reported by the game client; they can be incomplete and prove "
			.. "nothing on their own.",
		"",
		string.format("Recorded gold acquired: %s", rowValueText(snap, "acquired")),
		string.format("Most gold ever held: %s", rowValueText(snap, "peak")),
		string.format("Current wallet: %s", walletText(snap)),
		"",
	}

	for _, group in ipairs(Data.GROUPS) do
		local rows = ReportLogic.Rows(snap, group.key)
		if #rows > 0 then
			lines[#lines + 1] = "[" .. group.label .. "]"
			for _, row in ipairs(rows) do
				lines[#lines + 1] = string.format("%s: %s", row.label, row.text)
			end
			lines[#lines + 1] = ""
		end
	end

	lines[#lines + 1] = ReportLogic.ActivityText(ReportLogic.Activity(snap))
	lines[#lines + 1] = ReportLogic.RiskText(ReportLogic.Risk(snap))
	lines[#lines + 1] = ""
	lines[#lines + 1] = "Notes:"
	lines[#lines + 1] = "* marks the highest profession."
	lines[#lines + 1] = "Risk factor is the share of peak gold not covered by recorded gold acquired."
	lines[#lines + 1] = "This report was not sent anywhere."

	return table.concat(lines, "\n")
end
