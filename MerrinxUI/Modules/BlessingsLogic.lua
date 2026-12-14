local addonName, ns = ...

local L = {}
ns.BlessingsLogic = L

L.BUTTON = "MerrinxUIBlessingsButton"
L.BINDING = "CLICK MerrinxUIBlessingsButton:LeftButton"
L.SYMBOL_OF_KINGS = 21177
L.CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" }
L.CLASS_ID =
	{ WARRIOR = 1, ROGUE = 2, PRIEST = 3, DRUID = 4, PALADIN = 5, HUNTER = 6, MAGE = 7, WARLOCK = 8, SHAMAN = 9 }
L.ORDER = { 1, 2, 3, 5, 6 }

-- keys are PLPWR wire ids; lines lowest rank first
L.BLESSINGS = {
	[1] = { key = "WISDOM", single = { 19742, 19850, 19852, 19853, 19854, 25290 }, greater = { 25894, 25918 } },
	[2] = { key = "MIGHT", single = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 }, greater = { 25782, 25916 } },
	[3] = { key = "KINGS", single = { 20217 }, greater = { 25898 } },
	[5] = { key = "LIGHT", single = { 19977, 19978, 19979 }, greater = { 25890 } },
	[6] = { key = "SANCTUARY", single = { 20911, 20912, 20913, 20914 }, greater = { 25899 } },
}

-- rank = 1-based index of the highest known id
function L.Highest(ids, isKnown)
	for rank = #ids, 1, -1 do
		local spellID = ids[rank]
		if isKnown(spellID) then
			return rank, spellID
		end
	end
	return nil, nil
end

function L.Known(isKnown)
	local out = {}
	for _, bid in ipairs(L.ORDER) do
		if L.Highest(L.BLESSINGS[bid].single, isKnown) then
			out[#out + 1] = bid
		end
	end
	return out
end

function L.Ranks(isKnown)
	local out = {}
	for _, bid in ipairs(L.ORDER) do
		local rank = L.Highest(L.BLESSINGS[bid].single, isKnown)
		if rank then
			out[bid] = { rank = rank, talent = 0 }
		end
	end
	return out
end

function L.Spells(isKnown, greaterUsable)
	local out = {}
	for _, bid in ipairs(L.ORDER) do
		local def = L.BLESSINGS[bid]
		local entry = {}
		local _, singleID = L.Highest(def.single, isKnown)
		entry.single = singleID
		if greaterUsable == true then
			local _, greaterID = L.Highest(def.greater, isKnown)
			if greaterID then
				entry.greater = greaterID
			end
		end
		out[bid] = entry
	end
	return out
end

function L.Wanted(member, assignments, overrides)
	local classBid = assignments[member.class] or 0
	local override = overrides[member.key]
	if override == nil or override == classBid then
		return classBid, false
	end
	return override, true
end

local function isNeedy(member, bid, threshold)
	local remaining = member.remaining and member.remaining[bid]
	if remaining == nil then
		return true
	end
	if remaining == math.huge then
		return false
	end
	return remaining < threshold
end

local function sortKey(member, bid)
	local remaining = member.remaining and member.remaining[bid]
	if remaining == nil then
		return -math.huge
	end
	return remaining
end

local function hasGreaterFor(spells, bid)
	return bid > 0 and spells[bid] ~= nil and spells[bid].greater ~= nil
end

function L.Pick(members, opts)
	local assignments, overrides, spells, threshold = opts.assignments, opts.overrides, opts.spells, opts.threshold
	local count = 0
	local result = nil

	for _, class in ipairs(L.CLASSES) do
		local classBid = assignments[class] or 0
		if hasGreaterFor(spells, classBid) then
			local best, bestKey = nil, nil
			for _, member in ipairs(members) do
				if member.class == class then
					local bid, isOverride = L.Wanted(member, assignments, overrides)
					if bid == classBid and isOverride == false and isNeedy(member, bid, threshold) then
						count = count + 1
						if member.inRange then
							local key = sortKey(member, bid)
							if best == nil or key < bestKey then
								best, bestKey = member, key
							end
						end
					end
				end
			end
			if result == nil and best then
				result = { unit = best.unit, spellID = spells[classBid].greater, bid = classBid, greater = true }
			end
		end
	end

	local bestSingle, bestSingleKey = nil, nil
	for _, member in ipairs(members) do
		local bid, isOverride = L.Wanted(member, assignments, overrides)
		if bid ~= 0 then
			local eligible = isOverride or not hasGreaterFor(spells, assignments[member.class] or 0)
			if eligible and spells[bid] and spells[bid].single and isNeedy(member, bid, threshold) then
				count = count + 1
				if member.inRange then
					local key = sortKey(member, bid)
					if bestSingle == nil or key < bestSingleKey then
						bestSingle, bestSingleKey = member, key
					end
				end
			end
		end
	end
	if result == nil and bestSingle then
		local bid = (L.Wanted(bestSingle, assignments, overrides))
		result = { unit = bestSingle.unit, spellID = spells[bid].single, bid = bid, greater = false }
	end

	if result then
		result.count = count
		return result
	end
	if count > 0 then
		return { outOfRange = true, count = count }
	end
	return nil
end
