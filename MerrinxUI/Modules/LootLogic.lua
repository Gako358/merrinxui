local addonName, ns = ...

local LootLogic = {}
ns.LootLogic = LootLogic

local L = LootLogic

L.TOOLS = {
	[6218] = true,
	[6339] = true,
	[11130] = true,
	[11145] = true,
	[16207] = true,
	[6217] = true,
	[6338] = true,
	[11128] = true,
	[11144] = true,
	[16206] = true,
	[2901] = true,
	[7005] = true,
	[5956] = true,
	[6219] = true,
	[9149] = true,
	[10498] = true,
	[6256] = true,
	[6365] = true,
	[6366] = true,
	[6367] = true,
	[12225] = true,
	[19022] = true,
	[19970] = true,
	[5060] = true,
	[6948] = true,
}

function L.QuickLootGate(autoLootDefault, modifiedToggle)
	return (autoLootDefault and not modifiedToggle) or (modifiedToggle and not autoLootDefault)
end

function L.GuardActive(failedAt, now)
	if type(failedAt) ~= "number" or type(now) ~= "number" then
		return false
	end
	return now - failedAt < 10
end

local function isBookItem(itemID)
	if type(itemID) ~= "number" then
		return false
	end
	local libraryData = ns.LibraryData
	local libraryLogic = ns.LibraryLogic
	if type(libraryData) ~= "table" or type(libraryLogic) ~= "table" then
		return false
	end
	if type(libraryLogic.IsBookItem) ~= "function" then
		return false
	end
	return libraryLogic.IsBookItem(libraryData.BOOKS, itemID) == true
end

local function isTool(item)
	if type(item) ~= "table" then
		return false
	end
	if item.isTool == true then
		return true
	end
	if L.TOOLS[item.itemID] then
		return true
	end
	return item.classID == 2 and item.subClassID == 20
end

local function bagIndex(item)
	if type(item.bag) == "number" then
		return item.bag
	end
	return 999
end

local function slotIndex(item)
	if type(item.slot) == "number" then
		return item.slot
	end
	return 999
end

local function itemValue(item)
	local price = tonumber(item.sellPrice) or 0
	local count = tonumber(item.count) or 1
	if count < 1 then
		count = 1
	end
	return price * count
end

local function qualifies(item, opts)
	if type(item) ~= "table" then
		return false
	end
	local itemID = item.itemID
	if type(itemID) ~= "number" then
		return false
	end
	if item.isQuest == true or item.locked == true then
		return false
	end
	if isBookItem(itemID) or isTool(item) then
		return false
	end
	if item.isRecipe == true or item.classID == 9 then
		return false
	end
	if item.isSet == true or (tonumber(item.setID) or 0) > 0 then
		return false
	end
	local quality = tonumber(item.quality) or 1
	if quality >= 4 then
		return false
	end
	if opts.lowOnly and quality > 1 then
		return false
	end
	if type(opts.never) == "table" and opts.never[itemID] then
		return false
	end
	if (tonumber(item.sellPrice) or 0) <= 0 then
		return false
	end
	return true
end

function L.CheapestItem(items, opts)
	opts = type(opts) == "table" and opts or {}
	local list = {}
	if type(items) == "table" then
		for _, item in ipairs(items) do
			if qualifies(item, opts) then
				list[#list + 1] = item
			end
		end
	end

	table.sort(list, function(a, b)
		local av = itemValue(a)
		local bv = itemValue(b)
		if av ~= bv then
			return av < bv
		end
		local aq = tonumber(a.quality) or 1
		local bq = tonumber(b.quality) or 1
		if aq ~= bq then
			return aq < bq
		end
		if bagIndex(a) ~= bagIndex(b) then
			return bagIndex(a) < bagIndex(b)
		end
		if slotIndex(a) ~= slotIndex(b) then
			return slotIndex(a) < slotIndex(b)
		end
		return (a.itemID or 0) < (b.itemID or 0)
	end)

	return list[1]
end

local function escapeChar(ch)
	if ch:match("[%^%$%(%)%%%.%[%]%*%+%-%?]") then
		return "%" .. ch
	end
	return ch
end

function L.PatternFromFormat(fmt)
	if type(fmt) ~= "string" then
		return nil
	end
	local out = {}
	local i = 1
	while i <= #fmt do
		local ch = fmt:sub(i, i)
		if ch ~= "%" then
			out[#out + 1] = escapeChar(ch)
			i = i + 1
		else
			local nxt = fmt:sub(i + 1, i + 1)
			if nxt == "%" then
				out[#out + 1] = "%%"
				i = i + 2
			else
				local j = i + 1
				while fmt:sub(j, j):match("%d") do
					j = j + 1
				end
				if fmt:sub(j, j) == "$" then
					j = j + 1
				end
				local spec = fmt:sub(j, j)
				if spec == "s" then
					out[#out + 1] = "(.+)"
					i = j + 1
				elseif spec == "d" then
					out[#out + 1] = "(%d+)"
					i = j + 1
				else
					out[#out + 1] = "%%"
					i = i + 1
				end
			end
		end
	end
	return "^" .. table.concat(out) .. "$"
end

function L.ParseLoot(msg, patterns)
	if type(msg) ~= "string" or type(patterns) ~= "table" then
		return nil, nil
	end
	for _, pattern in ipairs(patterns) do
		if type(pattern) == "string" then
			local link, count = msg:match(pattern)
			if link then
				return link, tonumber(count) or 1
			end
		end
	end
	return nil, nil
end
