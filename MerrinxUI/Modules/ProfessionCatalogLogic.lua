local addonName, ns = ...

local CatalogLogic = {}
ns.ProfessionCatalogLogic = CatalogLogic

CatalogLogic.PROFESSIONS = {
	{
		key = "alchemy",
		skillLine = 171,
		name = "Alchemy",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_Alchemy",
		noun = "recipes",
	},
	{
		key = "blacksmithing",
		skillLine = 164,
		name = "Blacksmithing",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_BlackSmithing",
		noun = "recipes",
	},
	{
		key = "enchanting",
		skillLine = 333,
		name = "Enchanting",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_Engraving",
		noun = "recipes",
	},
	{
		key = "engineering",
		skillLine = 202,
		name = "Engineering",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_Engineering",
		noun = "recipes",
	},
	{
		key = "leatherworking",
		skillLine = 165,
		name = "Leatherworking",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_LeatherWorking",
		noun = "recipes",
	},
	{
		key = "tailoring",
		skillLine = 197,
		name = "Tailoring",
		kind = "craft",
		icon = "Interface\\Icons\\Trade_Tailoring",
		noun = "recipes",
	},
	{
		key = "cooking",
		skillLine = 185,
		name = "Cooking",
		kind = "craft",
		icon = "Interface\\Icons\\INV_Misc_Food_15",
		noun = "recipes",
	},
	{
		key = "firstaid",
		skillLine = 129,
		name = "First Aid",
		kind = "craft",
		icon = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
		noun = "recipes",
	},
	{
		key = "herbalism",
		skillLine = 182,
		name = "Herbalism",
		kind = "gather",
		icon = "Interface\\Icons\\Trade_Herbalism",
		noun = "herbs",
	},
	{
		key = "mining",
		skillLine = 186,
		name = "Mining",
		kind = "gather",
		icon = "Interface\\Icons\\Trade_Mining",
		noun = "veins",
	},
	{
		key = "skinning",
		skillLine = 393,
		name = "Skinning",
		kind = "gather",
		icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
		noun = "mob levels",
	},
	{
		key = "fishing",
		skillLine = 356,
		name = "Fishing",
		kind = "gather",
		icon = "Interface\\Icons\\Trade_Fishing",
		noun = "zones",
	},
}

local BY_KEY, BY_SKILL_LINE = {}, {}
for _, def in ipairs(CatalogLogic.PROFESSIONS) do
	BY_KEY[def.key] = def
	BY_SKILL_LINE[def.skillLine] = def.key
end

function CatalogLogic.ByKey(key)
	return BY_KEY[key]
end

function CatalogLogic.KeyForSkillLine(skillLine)
	return BY_SKILL_LINE[skillLine]
end

function CatalogLogic.KeyForName(name)
	if type(name) ~= "string" then
		return nil
	end
	local normalized = name:lower():gsub("[^%a]", "")
	for _, def in ipairs(CatalogLogic.PROFESSIONS) do
		if def.name:lower():gsub("[^%a]", "") == normalized then
			return def.key
		end
	end
	return nil
end

function CatalogLogic.CopyReagents(raw)
	if type(raw) ~= "table" then
		return nil
	end

	local results = {}
	for key, row in pairs(raw) do
		local id, amount
		if type(row) == "table" then
			id = tonumber(row.itemID or row.itemId or row.id or row[1])
			amount = tonumber(row.amount or row.quantity or row.count or row[2])
		elseif type(key) == "number" and type(row) == "number" then
			id, amount = key, row
		end
		if id and id > 0 and amount and amount > 0 then
			results[#results + 1] = { itemID = id, amount = amount }
		end
	end

	if #results == 0 then
		return nil
	end
	table.sort(results, function(a, b)
		return a.itemID < b.itemID
	end)
	return results
end

local function makeRecord(lib, id, entry)
	if type(entry) ~= "table" or type(entry.name) ~= "string" or entry.name == "" then
		if type(lib.GetRecipe) ~= "function" then
			return nil
		end
		local ok, fetched = pcall(lib.GetRecipe, lib, id)
		if not ok or type(fetched) ~= "table" then
			return nil
		end
		entry = fetched
	end
	if type(entry.name) ~= "string" or entry.name == "" then
		return nil
	end

	local craftedItemId = tonumber(entry.craftedItemId or entry.craftedItemID)
	local record = {
		id = id,
		name = entry.name,
		learned = false,
		requiredSkill = tonumber(entry.requiredSkill),
		skillupLevels = type(entry.difficulty) == "table" and entry.difficulty or nil,
		skillBorrowed = (type(lib.IsBorrowed) == "function" and lib:IsBorrowed(id, "requiredSkill") ~= nil) or false,
		reagents = CatalogLogic.CopyReagents(entry.reagents),
		offline = true,
		effect = type(entry.effect) == "string" and entry.effect or nil,
	}
	if craftedItemId and craftedItemId > 0 then
		record.output = { itemID = craftedItemId, min = 1, max = 1 }
	end
	return record
end

function CatalogLogic.FromLibrary(lib, skillLine)
	if type(lib) ~= "table" or type(lib.GetRecipes) ~= "function" then
		return nil
	end
	local ok, source = pcall(lib.GetRecipes, lib, skillLine)
	if not ok or type(source) ~= "table" then
		return nil
	end

	local records = {}
	for id, entry in pairs(source) do
		local recipeId = tonumber(id)
		if recipeId and recipeId > 0 then
			local record = makeRecord(lib, recipeId, entry)
			if record then
				records[#records + 1] = record
			end
		end
	end

	if #records == 0 then
		return nil
	end
	table.sort(records, function(a, b)
		if a.name ~= b.name then
			return a.name < b.name
		end
		return a.id < b.id
	end)
	return records
end

function CatalogLogic.Merge(snapshotRecipes, catalog, liveLearned)
	local records, byId = {}, {}

	if type(snapshotRecipes) == "table" then
		for _, source in ipairs(snapshotRecipes) do
			if type(source) == "table" and source.id then
				local copy = {}
				for k, v in pairs(source) do
					copy[k] = v
				end
				records[#records + 1] = copy
				byId[copy.id] = copy
			end
		end
	end

	if type(catalog) == "table" then
		for _, entry in ipairs(catalog) do
			local existing = byId[entry.id]
			if existing then
				if existing.requiredSkill == nil then
					existing.requiredSkill = entry.requiredSkill
				end
				if existing.skillupLevels == nil then
					existing.skillupLevels = entry.skillupLevels
				end
				if existing.reagents == nil then
					existing.reagents = entry.reagents
				end
				if existing.output == nil then
					existing.output = entry.output
				end
				if existing.icon == nil then
					existing.icon = entry.icon
				end
				if existing.skillBorrowed == nil then
					existing.skillBorrowed = entry.skillBorrowed
				end
			else
				local copy = {}
				for k, v in pairs(entry) do
					copy[k] = v
				end
				copy.learned = false
				records[#records + 1] = copy
				byId[copy.id] = copy
			end
		end
	end

	local learned, missing = 0, 0
	for _, record in ipairs(records) do
		if type(liveLearned) == "function" then
			local live = liveLearned(record.id)
			if live ~= nil then
				record.learned = live == true
			end
		end
		if record.learned then
			learned = learned + 1
		else
			missing = missing + 1
		end
	end

	return { recipes = records, learned = learned, missing = missing }
end

function CatalogLogic.BuildSnapshot(key, records, info, previous, now)
	records = type(records) == "table" and records or {}
	info = type(info) == "table" and info or {}

	local oldById = {}
	if type(previous) == "table" and type(previous.recipes) == "table" then
		for _, old in ipairs(previous.recipes) do
			oldById[old.id] = old
		end
	end

	local learned, missing, checksum = 0, 0, 0
	local kept = {}
	for _, record in ipairs(records) do
		if record.learned then
			learned = learned + 1
		else
			missing = missing + 1
		end
		checksum = (checksum + (tonumber(record.id) or 0) * (record.learned and 7 or 3)) % 2147483647

		if record.learned then
			local older = oldById[record.id]
			if record.reagents == nil and older and older.reagents ~= nil then
				record.reagents = older.reagents
			end
			if record.output == nil and older and older.output ~= nil then
				record.output = older.output
			end
			kept[#kept + 1] = record
		end
	end

	local signature = table.concat({ key, #records, learned, missing, checksum, tostring(info.skillLevel) }, ":")
	if type(previous) == "table" and previous.signature == signature then
		return previous, false
	end

	local snapshot = {
		recipes = kept,
		signature = signature,
		learned = learned,
		missing = missing,
		skill = info.skillLevel,
		maxSkill = info.maxSkillLevel,
		capturedAt = now,
	}
	return snapshot, true
end
