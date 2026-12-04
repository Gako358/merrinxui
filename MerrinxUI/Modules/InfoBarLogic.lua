local addonName, ns = ...

local InfoBarLogic = {}
ns.InfoBarLogic = InfoBarLogic

InfoBarLogic.DEFAULT_ORDER = {
	"clock",
	"fps",
	"gold",
	"bags",
	"durability",
	"xp",
	"location",
	"trainer",
	"books",
	"hearth",
	"reagent",
	"guild",
	"friends",
	"mail",
	"blz:character",
	"blz:spellbook",
	"blz:talents",
	"blz:quests",
	"blz:lfg",
	"blz:calendar",
}

local function clamp(value, min, max)
	value = tonumber(value) or min
	if value < min then
		return min
	end
	if value > max then
		return max
	end
	return value
end

function InfoBarLogic.NormalizeOrder(order, keys)
	local normalized = {}
	local seen = {}
	local allowed = {}

	for _, key in ipairs(keys or {}) do
		if type(key) == "string" and key ~= "" then
			allowed[key] = true
		end
	end

	if type(order) == "table" then
		for _, key in ipairs(order) do
			if allowed[key] and not seen[key] then
				normalized[#normalized + 1] = key
				seen[key] = true
			end
		end
	end

	for _, key in ipairs(keys or {}) do
		if allowed[key] and not seen[key] then
			normalized[#normalized + 1] = key
			seen[key] = true
		end
	end

	return normalized
end

function InfoBarLogic.Move(order, from, to)
	local out = {}
	for i, key in ipairs(order or {}) do
		out[i] = key
	end

	local n = #out
	if n < 2 then
		return out
	end

	from = tonumber(from)
	to = tonumber(to)
	if not from or not to then
		return out
	end

	from = math.floor(from)
	to = math.floor(to)
	if from < 1 or from > n then
		return out
	end
	if to < 1 then
		to = 1
	elseif to > n then
		to = n
	end
	if from == to then
		return out
	end

	local value = table.remove(out, from)
	table.insert(out, to, value)
	return out
end

function InfoBarLogic.FoldState(pinned, hovering, leftAt, now, delay)
	if pinned or hovering then
		return "open"
	end

	now = tonumber(now) or 0
	leftAt = tonumber(leftAt) or now
	delay = tonumber(delay) or 0
	if now - leftAt >= delay then
		return "closed"
	end
	return "open"
end

function InfoBarLogic.ClampScale(value)
	return clamp(value, 50, 150)
end

function InfoBarLogic.ClampAlpha(value)
	return clamp(value, 10, 100)
end
