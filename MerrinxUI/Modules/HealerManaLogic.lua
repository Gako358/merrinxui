local addonName, ns = ...

local HealerManaLogic = {}
ns.HealerManaLogic = HealerManaLogic

local L = HealerManaLogic

L.HEALER_CLASSES = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }
L.DEFAULT_THRESHOLD = 40
L.REARM_MARGIN = 5
L.FLASH_SECONDS = 5
L.MAX_RAID = 40
L.MAX_PARTY = 4
L.LOW = { 1, 0.2, 0.2 }
L.OK = { 1, 1, 1 }
L.GREY = { 0.5, 0.5, 0.5 }
L.WARNING_COLOR = { 1, 0.3, 0.25 }

function L.Threshold(v)
	if type(v) ~= "number" or v ~= v then
		return L.DEFAULT_THRESHOLD
	end
	local t = math.floor(v + 0.5)
	if t < 1 then
		return 1
	elseif t > 100 then
		return 100
	end
	return t
end

function L.Units(inRaid, count)
	if type(count) ~= "number" or count <= 0 then
		return {}
	end
	local units = {}
	if inRaid == true then
		local n = math.min(count, L.MAX_RAID)
		for i = 1, n do
			units[i] = "raid" .. i
		end
	else
		units[1] = "player"
		local m = math.min(count - 1, L.MAX_PARTY)
		for i = 1, m do
			units[i + 1] = "party" .. i
		end
	end
	return units
end

function L.Visible(inGroup, instanceType)
	return inGroup == true and instanceType ~= "pvp" and instanceType ~= "arena"
end

function L.SelectHealers(members)
	local hasHealerRole = false
	for _, m in ipairs(members) do
		if m.role == "HEALER" then
			hasHealerRole = true
			break
		end
	end
	local out = {}
	if hasHealerRole then
		for _, m in ipairs(members) do
			if m.role == "HEALER" then
				out[#out + 1] = m
			end
		end
		return out, "role"
	end
	for _, m in ipairs(members) do
		if m.classFile ~= nil and L.HEALER_CLASSES[m.classFile] then
			out[#out + 1] = m
		end
	end
	return out, "class"
end

function L.Percent(v)
	if type(v) ~= "number" or v ~= v then
		return nil
	end
	local p = math.floor(v + 0.5)
	if p < 0 then
		return 0
	elseif p > 100 then
		return 100
	end
	return p
end

function L.FormatPercent(p)
	return string.format("%d%%", p)
end

function L.Row(reading, last, threshold)
	local row = {
		unit = reading.unit,
		key = reading.key,
		name = reading.name,
		classFile = reading.classFile,
		order = reading.order,
	}
	if reading.connected == false then
		row.status = "offline"
		row.text = "Offline"
		row.color = L.GREY
		row.low = false
	elseif reading.dead == true then
		row.status = "dead"
		row.text = "Dead"
		row.color = L.GREY
		row.low = false
	elseif reading.token ~= nil and reading.token ~= "MANA" and reading.isPlayer ~= true then
		row.status = "form"
		row.pct = L.Percent(last)
		row.text = row.pct and L.FormatPercent(row.pct) or "--"
		row.color = L.GREY
		row.low = false
	elseif reading.secret == true then
		row.status = "secret"
		row.text = nil
		row.color = nil
		row.low = false
	elseif type(reading.pct) == "number" and reading.pct == reading.pct then
		row.status = "ok"
		row.pct = L.Percent(reading.pct)
		row.low = row.pct <= threshold
		row.text = L.FormatPercent(row.pct)
		row.color = row.low and L.LOW or L.OK
	else
		row.status = "unknown"
		row.text = "--"
		row.color = L.GREY
		row.low = false
	end
	return row
end

function L.Sort(rows)
	table.sort(rows, function(a, b)
		local an, bn = type(a.name) == "string", type(b.name) == "string"
		if an and bn then
			local al, bl = a.name:lower(), b.name:lower()
			if al ~= bl then
				return al < bl
			end
			if a.name ~= b.name then
				return a.name < b.name
			end
			return a.order < b.order
		elseif an ~= bn then
			return an
		end
		return a.order < b.order
	end)
	return rows
end

function L.ClassColor(classFile, colors)
	local c = type(colors) == "table" and colors[classFile]
	if type(c) ~= "table" then
		return 1, 1, 1
	end
	return c.r, c.g, c.b
end

-- Secret percents are displayed with %.0f, so the step sits half a percent
-- above the threshold to make a displayed value equal to it count as low.
local function StepX(threshold)
	return (threshold + 0.5) / 100
end

function L.CurvePoints(threshold)
	return {
		{ x = 0, color = L.LOW },
		{ x = StepX(threshold), color = L.OK },
	}
end

function L.WarningCurvePoints(threshold)
	local c = L.WARNING_COLOR
	return {
		{ x = 0, color = { c[1], c[2], c[3], 1 } },
		{ x = StepX(threshold), color = { c[1], c[2], c[3], 0 } },
	}
end

function L.Check(pct, threshold, armed)
	if type(pct) ~= "number" then
		return false, armed
	end
	if pct <= threshold and armed then
		return true, false
	end
	if pct > threshold + L.REARM_MARGIN then
		return false, true
	end
	return false, armed
end

function L.Track(flash, key, name, pct, threshold, now, duration)
	if key == nil or type(pct) ~= "number" then
		return false
	end
	local entry = flash[key]
	if entry == nil then
		flash[key] = { armed = pct > threshold }
		return false
	end
	local fired, armed = L.Check(pct, threshold, entry.armed)
	entry.armed = armed
	if fired then
		entry.expires = now + duration
		entry.text = L.WarningText(name, pct)
	end
	return fired
end

function L.ActiveWarnings(flash, now)
	local active = {}
	for _, entry in pairs(flash) do
		if type(entry) == "table" and type(entry.expires) == "number" and entry.expires > now then
			active[#active + 1] = entry
		end
	end
	table.sort(active, function(a, b)
		if a.expires ~= b.expires then
			return a.expires < b.expires
		end
		return a.text < b.text
	end)
	local texts = {}
	for i, entry in ipairs(active) do
		texts[i] = entry.text
	end
	return texts
end

function L.Prune(map, keep)
	for k in pairs(map) do
		if not keep[k] then
			map[k] = nil
		end
	end
	return map
end

L.WARNING_FORMAT = "%s low mana %.0f%%"

function L.WarningText(name, pct)
	return string.format(L.WARNING_FORMAT, name or "Healer", pct)
end

L.PREVIEW = {
	{ key = "preview-Anna", name = "Anna", classFile = "PRIEST", order = 1, connected = true, dead = false, pct = 73 },
	{
		key = "preview-Bram",
		name = "Bram",
		classFile = "DRUID",
		order = 2,
		connected = true,
		dead = false,
		token = "CAT",
	},
	{ key = "preview-Cora", name = "Cora", classFile = "PALADIN", order = 3, connected = true, dead = false },
	{ key = "preview-Dain", name = "Dain", classFile = "SHAMAN", order = 4, connected = true, dead = true },
	{ key = "preview-Elin", name = "Elin", classFile = "PRIEST", order = 5, connected = false },
}

local PREVIEW_LAST = { Bram = 55 }

function L.Preview(threshold)
	local rows = {}
	for i, sample in ipairs(L.PREVIEW) do
		local pct = sample.pct
		if sample.name == "Cora" then
			pct = math.max(0, threshold - 8)
		end
		rows[i] = L.Row({
			unit = sample.unit,
			key = sample.key,
			name = sample.name,
			classFile = sample.classFile,
			order = sample.order,
			connected = sample.connected,
			dead = sample.dead,
			token = sample.token,
			pct = pct,
			secret = sample.secret,
			isPlayer = sample.isPlayer,
		}, PREVIEW_LAST[sample.name], threshold)
	end
	return L.Sort(rows)
end

function L.PreviewWarnings(threshold)
	return { L.WarningText("Cora", math.max(0, threshold - 8)) }
end
