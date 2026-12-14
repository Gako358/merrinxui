local addonName, ns = ...

local L = {}
ns.ProfessionGatheringLogic = L

L.SKILL_LINES = { herbalism = 182, mining = 186, skinning = 393, fishing = 356 }

local function skillupLevels(need)
	return { need, need + 25, need + 50, need + 100 }
end

local function zonesForLevel(zoneLevels, level)
	local zones = {}
	if type(zoneLevels) == "table" then
		for _, row in ipairs(zoneLevels) do
			if level >= row[2] and level <= row[3] then
				zones[#zones + 1] = row[1]
			end
		end
	end
	return zones
end

-- Node tooltips carry the live-learned override (`seen[name].skill`); it wins
-- over the Classic number because Forever's skill requirements can differ.
local function nodeRecord(id, name, need, item, zones, seen, extra)
	local override = seen and seen[name]
	if type(override) == "table" and type(override.skill) == "number" then
		need = override.skill
	end
	local record = {
		id = id,
		name = name,
		requiredSkill = need,
		skillupLevels = skillupLevels(need),
		gather = true,
		item = item,
		zones = zones,
		seen = override,
	}
	if extra then
		for k, v in pairs(extra) do
			record[k] = v
		end
	end
	return record
end

function L.SkinningSkill(level)
	if type(level) ~= "number" then
		return nil
	end
	if level <= 10 then
		return 1
	end
	if level <= 20 then
		return (level - 10) * 10
	end
	return level * 5
end

function L.MaxSkinLevel(skill)
	if type(skill) ~= "number" then
		return nil
	end
	local best = 0
	for level = 1, 63 do
		if L.SkinningSkill(level) <= skill then
			best = level
		end
	end
	return best
end

function L.LeatherFor(level)
	if type(level) ~= "number" then
		return nil
	end
	if level < 20 then
		return 2318, "Light Leather"
	end
	if level < 30 then
		return 2319, "Medium Leather"
	end
	if level < 40 then
		return 4234, "Heavy Leather"
	end
	if level < 50 then
		return 4304, "Thick Leather"
	end
	return 8170, "Rugged Leather"
end

function L.GatherColor(record, skill)
	if type(record) ~= "table" then
		return "white"
	end
	if record.fishing then
		if type(skill) == "number" and type(record.requiredSkill) == "number" and skill >= record.requiredSkill then
			return "white"
		end
		return "red"
	end
	local tiers = record.skillupLevels
	if type(tiers) ~= "table" then
		return "white"
	end
	if type(skill) ~= "number" then
		return "red"
	end
	if skill < tiers[1] then
		return "red"
	elseif skill < tiers[2] then
		return "orange"
	elseif skill < tiers[3] then
		return "yellow"
	elseif skill < tiers[4] then
		return "green"
	end
	return "gray"
end

function L.ParseRequires(text)
	if type(text) ~= "string" then
		return nil
	end
	local n = text:match("Requires %a+%s*%(?(%d+)%)?")
	return tonumber(n)
end

function L.IsNode(data, name)
	if type(data) ~= "table" or type(name) ~= "string" then
		return false
	end
	for _, rows in ipairs({ data.herbs, data.ores }) do
		if type(rows) == "table" then
			for _, row in ipairs(rows) do
				if row[1] == name then
					return true
				end
			end
		end
	end
	return false
end

function L.RememberNode(store, name, skill, zone)
	if type(store) ~= "table" or type(name) ~= "string" or name == "" then
		return false
	end
	local entry = store[name]
	if type(entry) ~= "table" then
		entry = { zones = {} }
		store[name] = entry
	end
	entry.zones = type(entry.zones) == "table" and entry.zones or {}

	local changed = false
	if type(skill) == "number" and entry.skill ~= skill then
		entry.skill = skill
		changed = true
	end
	if type(zone) == "string" and zone ~= "" then
		local known = false
		for _, z in ipairs(entry.zones) do
			if z == zone then
				known = true
			end
		end
		if not known and #entry.zones < 10 then
			entry.zones[#entry.zones + 1] = zone
			changed = true
		end
	end
	return changed
end

function L.Records(data, key, skill, seen)
	data = data or {}
	seen = seen or {}
	local list = {}

	if key == "herbalism" then
		for i, row in ipairs(data.herbs or {}) do
			list[#list + 1] = nodeRecord(-1000 - i, row[1], row[3], row[2], row[4], seen)
		end
	elseif key == "mining" then
		for i, row in ipairs(data.ores or {}) do
			list[#list + 1] = nodeRecord(-2000 - i, row[1], row[3], row[2], row[4], seen)
		end
		for i, row in ipairs(data.smelt or {}) do
			local tiers = row[3]
			local record = nodeRecord(-2500 - i, "Smelt " .. row[1], tiers[1], row[2], nil, seen, {
				smelt = true,
				reagents = row[4],
				note = row[5],
			})
			-- Smelting skill-ups come from the bar's own tiers, never a node's seen override.
			record.skillupLevels = { tiers[1], tiers[2], tiers[3], tiers[4] }
			record.requiredSkill = tiers[1]
			list[#list + 1] = record
		end
	elseif key == "skinning" then
		local item = L.LeatherFor(1)
		local lowZones = zonesForLevel(data.zoneLevels, 1)
		list[#list + 1] = nodeRecord(-3001, "Beasts level 1-10", 1, item, table.concat(lowZones, ", "), seen, {
			mobLevel = 10,
			leather = "Light Leather and Ruined Leather Scraps",
		})
		for level = 11, 63 do
			local zones = zonesForLevel(data.zoneLevels, level)
			local itemId, leatherName = L.LeatherFor(level)
			local zonesText = #zones > 0 and table.concat(zones, ", ") or "Elite and dungeon beasts"
			list[#list + 1] = nodeRecord(
				-3000 - level,
				"Beasts level " .. level,
				L.SkinningSkill(level),
				itemId,
				zonesText,
				seen,
				{ mobLevel = level, leather = leatherName }
			)
		end
	elseif key == "fishing" then
		local zones = {}
		for _, row in ipairs(data.fishing or {}) do
			for zone in row[2]:gmatch("[^,]+") do
				zone = zone:match("^%s*(.-)%s*$")
				if not zone:find("capital") then
					zones[#zones + 1] = { zone, row[1] }
				end
			end
		end
		zones[#zones + 1] = { "Capital cities", 75 }
		for i, entry in ipairs(zones) do
			local record = nodeRecord(-4000 - i, entry[1], entry[2], nil, nil, seen, { fishing = true })
			record.skillupLevels = nil
			list[#list + 1] = record
		end
	end

	for _, record in ipairs(list) do
		record.learned = skill ~= nil and skill >= (record.requiredSkill or 1)
	end

	return list
end
