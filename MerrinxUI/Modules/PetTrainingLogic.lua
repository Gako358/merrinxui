local addonName, ns = ...

local L = {}
ns.PetTrainingLogic = L

function L.KnownRank(teach, ability, isKnown)
	if type(teach) ~= "table" or type(ability) ~= "string" or type(isKnown) ~= "function" then
		return 0
	end

	local known = 0
	for spellId, data in pairs(teach) do
		if data[1] == ability and isKnown(spellId) == true and data[2] > known then
			known = data[2]
		end
	end
	return known
end

function L.Available(ranks, level, knownRanks, lower)
	if type(ranks) ~= "table" or type(level) ~= "number" or type(knownRanks) ~= "table" then
		return {}
	end

	local out = {}
	local best = {}
	for _, row in ipairs(ranks) do
		local ability = row[1]
		local rank = row[2]
		local reqLevel = row[3]
		local known = knownRanks[ability] or 0
		if reqLevel <= level and rank > known then
			if lower then
				out[#out + 1] = row
			else
				local current = best[ability]
				if current == nil or rank > current[2] then
					best[ability] = row
				end
			end
		end
	end

	if not lower then
		for _, row in pairs(best) do
			out[#out + 1] = row
		end
	end

	table.sort(out, function(a, b)
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	return out
end

function L.NearestTrainer(trainers, faction)
	if type(trainers) ~= "table" then
		return nil
	end

	local side = faction == "Alliance" and "A" or (faction == "Horde" and "H" or nil)
	for _, trainer in ipairs(trainers) do
		if side == nil or trainer.side == side or trainer.side == "AH" then
			return trainer
		end
	end
	return nil
end
