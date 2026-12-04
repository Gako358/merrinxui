local addonName, ns = ...

local InfoBarElementLogic = {}
ns.InfoBarElementLogic = InfoBarElementLogic

local L = InfoBarElementLogic

local function rounded(value)
	if type(value) ~= "number" then
		return 0
	end
	return math.floor(value + 0.5)
end

function L.ClockText(h, m, use24)
	h = type(h) == "number" and h or 0
	m = type(m) == "number" and m or 0
	if use24 then
		return string.format("%02d:%02d", h, m)
	end
	local suffix = h >= 12 and "PM" or "AM"
	local hour = h % 12
	if hour == 0 then
		hour = 12
	end
	return string.format("%d:%02d %s", hour, m, suffix)
end

function L.FpsText(fps, home, world)
	local ping = math.max(type(home) == "number" and home or 0, type(world) == "number" and world or 0)
	return string.format("%d fps  %d ms", rounded(fps), rounded(ping))
end

function L.BagText(free)
	if type(free) ~= "number" then
		return "?", false
	end
	return tostring(free), free <= 2
end

L.REAGENT = {
	WARLOCK = 6265,
	MAGE = 17020,
	PRIEST = 17029,
	DRUID = 17026,
	SHAMAN = 17030,
	ROGUE = 5140,
	PALADIN = 21177,
}

function L.Reagent(class, ammoItemID)
	if class == "HUNTER" then
		return ammoItemID
	end
	return L.REAGENT[class]
end

function L.GoldDelta(current, start)
	if type(current) ~= "number" then
		current = 0
	end
	if type(start) ~= "number" then
		start = current
	end
	local delta = current - start
	local sign = delta < 0 and "-" or "+"
	return delta, sign, math.abs(delta)
end

function L.SortCharacters(gold, realm)
	local list = {}
	local total = 0
	if type(gold) ~= "table" or type(realm) ~= "string" then
		return list, total
	end

	local byRealm = gold[realm]
	if type(byRealm) ~= "table" then
		return list, total
	end

	for name, record in pairs(byRealm) do
		if type(record) == "table" and type(record.copper) == "number" then
			list[#list + 1] = { name = name, copper = record.copper, class = record.class }
			total = total + record.copper
		end
	end

	table.sort(list, function(a, b)
		if a.copper ~= b.copper then
			return a.copper > b.copper
		end
		return a.name < b.name
	end)

	return list, total
end

function L.DurabilityList(slots)
	local low = nil
	local list = {}
	if type(slots) ~= "table" then
		return low, list
	end

	for _, slot in ipairs(slots) do
		local current, maximum = GetInventoryItemDurability(slot)
		if type(current) == "number" and type(maximum) == "number" and maximum > 0 then
			local ratio = current / maximum
			if low == nil or ratio < low then
				low = ratio
			end
			if ratio < 1 then
				list[#list + 1] = {
					slot = slot,
					current = current,
					maximum = maximum,
					percent = math.floor(ratio * 100 + 0.5),
				}
			end
		end
	end

	table.sort(list, function(a, b)
		if a.percent ~= b.percent then
			return a.percent < b.percent
		end
		return a.slot < b.slot
	end)

	return low, list
end
