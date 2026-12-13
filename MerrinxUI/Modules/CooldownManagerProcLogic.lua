local addonName, ns = ...

local L = ns.CooldownManagerLogic

local CooldownManagerProcLogic = {}
ns.CooldownManagerProcLogic = CooldownManagerProcLogic

local PL = CooldownManagerProcLogic

PL.PROCS = {
	{ key = "crusader", enchant = 1900, buffIds = { 20007 } },
	{ key = "revelation", enchant = 8217, buffIds = { 1248808, 1323377, 1323392, 1323400, 1323410, 1323419 } },
	{ key = "insight", enchant = 8216, buffIds = { 1248758 } },
	{ key = "omenOfClarity", class = "DRUID", talents = { 16864 }, buffIds = { 16870 } },
	{ key = "elementalFocus", class = "SHAMAN", talents = { 16164 }, buffIds = { 16246 } },
	{
		key = "arcaneConcentration",
		class = "MAGE",
		talents = { 11213, 12574, 12575, 12576, 12577 },
		buffIds = { 12536 },
	},
	{ key = "nightfall", class = "WARLOCK", talents = { 18094, 18095 }, buffIds = { 17941 } },
}

function PL.BuffIds(procs)
	local set = {}
	if type(procs) == "table" then
		for _, proc in ipairs(procs) do
			if type(proc.buffIds) == "table" then
				for _, id in ipairs(proc.buffIds) do
					set[id] = true
				end
			end
		end
	end
	local out = {}
	for id in pairs(set) do
		out[#out + 1] = id
	end
	table.sort(out)
	return out
end

function PL.EnchantId(link)
	if type(link) ~= "string" then
		return nil
	end
	local enchant = link:match("item:%-?%d+:(%d*)")
	if enchant == nil or enchant == "" then
		return nil
	end
	local id = tonumber(enchant)
	if not id or id == 0 then
		return nil
	end
	return id
end

function PL.Detect(procs, class, enchantIds, isKnown)
	local out = {}
	if type(procs) ~= "table" then
		return out
	end
	enchantIds = type(enchantIds) == "table" and enchantIds or {}

	for _, proc in ipairs(procs) do
		local matched = false
		if proc.enchant and enchantIds[proc.enchant] == true then
			matched = true
		elseif proc.class and proc.class == class and type(proc.talents) == "table" then
			for _, talentId in ipairs(proc.talents) do
				if type(isKnown) == "function" and isKnown(talentId) == true then
					matched = true
					break
				end
			end
		end
		if matched then
			out[#out + 1] = proc.key
		end
	end

	return out
end

local function procFamilyNames(proc, families)
	local names = {}
	local nameById = type(families) == "table" and families.nameById or {}
	if type(proc.buffIds) == "table" then
		for _, id in ipairs(proc.buffIds) do
			local name = nameById[id]
			if name then
				names[name] = true
			end
		end
	end
	return names
end

function PL.Match(entry, procs, families)
	local out = {}
	if type(entry) ~= "table" or type(procs) ~= "table" then
		return out
	end

	local entryId = type(entry.id) == "number" and entry.id or nil
	local nameById = type(families) == "table" and families.nameById or {}
	local entryFamilyName = entryId and nameById[entryId] or nil
	local entryNameLower = L.Lower(entry.name)

	for _, proc in ipairs(procs) do
		local matched = false
		if entryId and type(proc.buffIds) == "table" then
			for _, buffId in ipairs(proc.buffIds) do
				if buffId == entryId then
					matched = true
					break
				end
			end
		end
		if not matched then
			local names = procFamilyNames(proc, families)
			if (entryFamilyName and names[entryFamilyName]) or (entryNameLower and names[entryNameLower]) then
				matched = true
			end
		end
		if matched then
			out[#out + 1] = proc.key
		end
	end

	return out
end

function PL.Sync(state, bars, procs, detected, families, nameOf)
	local added = {}
	if type(state) ~= "table" or type(procs) ~= "table" or type(detected) ~= "table" then
		return added
	end
	state.dismissedProcs = type(state.dismissedProcs) == "table" and state.dismissedProcs or {}

	local byKey = {}
	for _, proc in ipairs(procs) do
		byKey[proc.key] = proc
	end

	local buffLists = {}
	if type(bars) == "table" and type(state.lists) == "table" then
		for key, bar in pairs(bars) do
			if type(bar) == "table" and bar.kind == "buff" and type(state.lists[key]) == "table" then
				buffLists[#buffLists + 1] = state.lists[key]
			end
		end
	end

	local buffsList = L.List(state, "buffs")

	for _, key in ipairs(detected) do
		local proc = byKey[key]
		if proc and not state.dismissedProcs[key] then
			local id, name
			if type(proc.buffIds) == "table" and type(nameOf) == "function" then
				for _, buffId in ipairs(proc.buffIds) do
					local resolved = nameOf(buffId)
					if resolved then
						id, name = buffId, resolved
						break
					end
				end
			end

			if id and name then
				local duplicate = false
				for _, list in ipairs(buffLists) do
					for _, existing in ipairs(list) do
						if #PL.Match(existing, { proc }, families) > 0 then
							duplicate = true
							break
						end
					end
					if duplicate then
						break
					end
				end

				if not duplicate then
					local entry = { type = "buff", id = id, name = name }
					if L.AddEntry(buffsList, entry) then
						added[#added + 1] = entry
					end
				end
			end
		end
	end

	return added
end

function PL.Dismiss(state, entry, procs, families)
	local keys = PL.Match(entry, procs, families)
	if type(state) ~= "table" or #keys == 0 then
		return keys
	end
	state.dismissedProcs = type(state.dismissedProcs) == "table" and state.dismissedProcs or {}
	for _, key in ipairs(keys) do
		state.dismissedProcs[key] = true
	end
	return keys
end

function PL.ClearDismissed(state)
	if type(state) == "table" then
		state.dismissedProcs = {}
	end
end
