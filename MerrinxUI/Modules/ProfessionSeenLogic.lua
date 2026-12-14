local addonName, ns = ...

local L = {}
ns.ProfessionSeenLogic = L

L.MAX_PER_KIND = 6
L.WORLD_DROP = 25
L.ANY_TRAINER = 8

local MAX_PER_KIND = L.MAX_PER_KIND
local WORLD_DROP = L.WORLD_DROP
local ANY_TRAINER = L.ANY_TRAINER

function L.Remember(store, spellID, kind, who, where, now)
	if type(store) ~= "table" or spellID == nil or type(who) ~= "string" or who == "" then
		return false
	end

	local entry = store[spellID]
	if type(entry) ~= "table" then
		entry = {}
		store[spellID] = entry
	end

	local list = entry[kind]
	if type(list) ~= "table" then
		list = {}
		entry[kind] = list
	end

	for _, row in ipairs(list) do
		if row[1] == who then
			row[2] = where or row[2]
			entry.at = now
			return true
		end
	end

	if #list >= MAX_PER_KIND then
		return false
	end

	list[#list + 1] = { who, where or "" }
	entry.at = now
	return true
end

function L.Merge(own, shipped)
	if type(own) ~= "table" and type(shipped) ~= "table" then
		return nil
	end

	local out = {}
	for _, kind in ipairs({ { "t", "Trainer" }, { "v", "Vendor" }, { "d", "Drop" } }) do
		local names, dedup = {}, {}
		for i = 1, 2 do
			local source = i == 1 and own or shipped
			local list = type(source) == "table" and source[kind[1]]
			if type(list) == "table" then
				for _, row in ipairs(list) do
					if
						type(row) == "table"
						and type(row[1]) == "string"
						and not dedup[row[1]]
						and #names < MAX_PER_KIND
					then
						dedup[row[1]] = true
						names[#names + 1] = (row[2] and row[2] ~= "") and (row[1] .. " (" .. row[2] .. ")") or row[1]
					end
				end
			end
		end
		if #names > 0 then
			out[#out + 1] = { kind[2], names }
		end
	end

	return #out > 0 and out or nil
end

function L.CostOf(ownCosts, shippedCosts, spellID)
	local cost = type(ownCosts) == "table" and ownCosts[spellID]
	if type(cost) ~= "table" and type(shippedCosts) == "table" then
		cost = shippedCosts[spellID]
	end
	return type(cost) == "table" and cost or nil
end

function L.NpcIDFromGUID(guid)
	if type(guid) ~= "string" then
		return nil
	end

	local parts = {}
	for part in guid:gmatch("[^-]+") do
		parts[#parts + 1] = part
	end

	local kind, id = parts[1], parts[6]
	if kind == "Creature" or kind == "Vehicle" then
		return tonumber(id)
	end
	return nil
end

function L.BuildIndexes(lib)
	local byItem, byName, isRecipe = {}, {}, {}
	if type(lib) ~= "table" then
		return byItem, byName, isRecipe
	end

	if type(lib.GetRecipeItems) == "function" then
		for spellID, itemID in pairs(lib:GetRecipeItems() or {}) do
			local id = tonumber(itemID)
			if id then
				byItem[id] = spellID
			end
		end
	end

	if type(lib.GetProfessions) == "function" and type(lib.GetRecipes) == "function" then
		for _, profID in ipairs(lib:GetProfessions() or {}) do
			for spellID, record in pairs(lib:GetRecipes(profID) or {}) do
				local name = type(record) == "table" and record.name
				if type(name) == "string" then
					byName[name:lower()] = spellID
				end
				isRecipe[spellID] = true
			end
		end
	end

	return byItem, byName, isRecipe
end

function L.NamesOf(list, max)
	if type(list) ~= "table" then
		return "unknown"
	end

	local names, dedup = {}, {}
	for _, entry in ipairs(list) do
		if type(entry) == "table" and entry.name and not dedup[entry.name] and #names < max then
			names[#names + 1] = entry.name
			dedup[entry.name] = true
		end
	end

	local more = (tonumber(list.total) or #list) - #names
	local text = #names > 0 and table.concat(names, ", ") or "unknown"
	if more > 0 then
		text = text .. " and " .. more .. " more"
	end
	return text
end

function L.SourceLines(seenRows, libSources, opts)
	opts = type(opts) == "table" and opts or {}
	local lines = {}

	if opts.autoTaught then
		lines[1] = { "Learned with the profession (free, nothing to find).", "text" }
		return lines
	end

	if seenRows then
		lines[#lines + 1] = { "Seen in WoW Forever:", "good" }
		local label = { Trainer = "Trainer", Vendor = "Sold by", Drop = "Dropped by" }
		for _, row in ipairs(seenRows) do
			local names = row[2]
			local text = (label[row[1]] or row[1]) .. ": " .. table.concat(names, ", ", 1, math.min(#names, 3))
			if #names > 3 then
				text = text .. " and " .. (#names - 3) .. " more"
			end
			lines[#lines + 1] = { text, "text" }
		end
	end

	if type(libSources) ~= "table" then
		if not seenRows then
			lines[#lines + 1] = { "Not recorded yet. MerrinxUI notes it when you meet it", "dim" }
			lines[#lines + 1] = { "in WoW Forever (vendor, trainer or loot).", "dim" }
		end
		return lines
	end

	if seenRows and opts.borrowed then
		lines[#lines + 1] = { "Classic data (may differ):", "dim" }
	end

	local libColor = opts.borrowed and "dim" or "text"
	local function count(list)
		return tonumber(list.total) or #list
	end

	if libSources.trainer then
		if count(libSources.trainer) >= ANY_TRAINER then
			lines[#lines + 1] = { "Trainer: any trainer of this profession", libColor }
		else
			lines[#lines + 1] = { "Trainer: " .. L.NamesOf(libSources.trainer, 3), libColor }
		end
	end

	if libSources.vendor then
		lines[#lines + 1] = { "Sold by a vendor: " .. L.NamesOf(libSources.vendor, 3), libColor }
	end

	if libSources.quest then
		lines[#lines + 1] = { "Quest: " .. L.NamesOf(libSources.quest, 3), libColor }
	end

	if libSources.container then
		lines[#lines + 1] = { "Found in a container (chest or lockbox)", libColor }
	end

	if libSources.drop then
		local n = count(libSources.drop)
		if n >= WORLD_DROP then
			lines[#lines + 1] = { "World drop: can drop from " .. n .. " kinds of mobs", libColor }
		else
			lines[#lines + 1] = { "Dropped by: " .. L.NamesOf(libSources.drop, 3), libColor }
		end
	end

	if opts.borrowed and not seenRows then
		lines[#lines + 1] = { "From Classic data, not yet confirmed in WoW Forever.", "dim" }
	end

	return lines
end
