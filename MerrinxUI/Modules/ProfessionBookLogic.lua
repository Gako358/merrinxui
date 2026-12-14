local addonName, ns = ...

local L = {}
ns.ProfessionBookLogic = L

local function bySkill(a, b, descending)
	local sa, sb = tonumber(a.requiredSkill), tonumber(b.requiredSkill)
	if (sa == nil) ~= (sb == nil) then
		return sb == nil
	end
	if sa ~= sb then
		if descending then
			return sa > sb
		end
		return sa < sb
	end
	return (a.name or "") < (b.name or "")
end

-- filter: "known" | "missing" | "all". search is matched with a plain
-- substring (no pattern characters), against text returned by textOf.
-- sort: "skill" (default) | "skillDesc" | "profit"; unknown skill and
-- unknown profit (profitOf returning nil) always sort last.
function L.Filter(records, filter, search, textOf, sort, profitOf)
	local list = {}
	local lowerSearch = (search or ""):lower()
	for _, record in ipairs(records) do
		local keep = filter == "all"
			or (filter == "known" and record.learned)
			or (filter == "missing" and not record.learned)
		if keep and lowerSearch ~= "" then
			local text = textOf and textOf(record) or ""
			keep = text:find(lowerSearch, 1, true) ~= nil
		end
		if keep then
			list[#list + 1] = record
		end
	end
	if sort == "profit" then
		local profits = {}
		for _, record in ipairs(list) do
			profits[record] = profitOf and tonumber(profitOf(record)) or nil
		end
		table.sort(list, function(a, b)
			local pa, pb = profits[a], profits[b]
			if (pa == nil) ~= (pb == nil) then
				return pb == nil
			end
			if pa ~= pb then
				return pa > pb
			end
			return bySkill(a, b, false)
		end)
	else
		local descending = sort == "skillDesc"
		table.sort(list, function(a, b)
			return bySkill(a, b, descending)
		end)
	end
	return list
end

-- nameOf(itemID) returns the item's plain name, or nil while it has not
-- loaded yet; specOf(recipeID) returns a specialisation name, or nil.
function L.SearchText(record, nameOf, specOf)
	local parts, complete = { record.name or "" }, true
	if type(record.output) == "table" and record.output.itemID then
		local name = nameOf and nameOf(record.output.itemID)
		if name then
			parts[#parts + 1] = name
		else
			complete = false
		end
	end
	for _, reagent in ipairs(type(record.reagents) == "table" and record.reagents or {}) do
		local name = nameOf and nameOf(reagent.itemID)
		if name then
			parts[#parts + 1] = name
		else
			complete = false
		end
	end
	local spec = specOf and specOf(record.id)
	if spec then
		parts[#parts + 1] = spec
	end
	return table.concat(parts, "\n"):lower(), complete
end

function L.DefaultKey(openKey, snapshots, professions)
	if openKey then
		return openKey
	end
	for _, profession in ipairs(professions) do
		if snapshots and snapshots[profession.key] then
			return profession.key
		end
	end
	return professions[1] and professions[1].key
end
