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

L.MARK = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }
L.GIFT = { 21849, 21850 }
L.THORNS = { 467, 782, 1075, 8914, 9756, 9910 }
L.GIFT_REAGENT = { [21849] = 17021, [21850] = 17026 }
L.THORNS_CAP = 300

function L.DruidSpells(isKnown, useGift, reagentCount)
	local out = {}
	local _, markID = L.Highest(L.MARK, isKnown)
	if markID then
		out.mark = markID
	end
	local _, thornsID = L.Highest(L.THORNS, isKnown)
	if thornsID then
		out.thorns = thornsID
	end
	if useGift == true then
		local _, giftID = L.Highest(L.GIFT, isKnown)
		if giftID and reagentCount(L.GIFT_REAGENT[giftID]) > 0 then
			out.gift = giftID
		end
	end
	return out
end

function L.DruidPick(members, opts)
	local spells, never, thornsSet, threshold = opts.spells, opts.never, opts.thorns, opts.threshold
	local thornsThreshold = math.min(threshold, L.THORNS_CAP)

	local function isMarkNeedy(m)
		return (spells.gift ~= nil or spells.mark ~= nil) and not never[m.key] and m.mark < threshold
	end

	local function isThornsNeedy(m)
		return spells.thorns ~= nil and thornsSet[m.key] == true and m.thorns ~= nil and m.thorns < thornsThreshold
	end

	local count = 0
	local anyMarkNeedy = false
	for _, m in ipairs(members) do
		if isMarkNeedy(m) then
			count = count + 1
			anyMarkNeedy = true
		end
		if isThornsNeedy(m) then
			count = count + 1
		end
	end

	local result = nil

	if spells.gift ~= nil and anyMarkNeedy then
		local groups = {}
		for _, m in ipairs(members) do
			if isMarkNeedy(m) then
				local subgroup = m.subgroup or 1
				local group = groups[subgroup]
				if group == nil then
					group = { count = 0, hasInRange = false }
					groups[subgroup] = group
				end
				group.count = group.count + 1
				if m.inRange then
					group.hasInRange = true
				end
			end
		end
		local bestSubgroup, bestGroup = nil, nil
		for subgroup, group in pairs(groups) do
			if group.hasInRange then
				if
					bestGroup == nil
					or group.count > bestGroup.count
					or (group.count == bestGroup.count and subgroup < bestSubgroup)
				then
					bestSubgroup, bestGroup = subgroup, group
				end
			end
		end
		if bestSubgroup then
			local target, targetMark = nil, nil
			for _, m in ipairs(members) do
				if isMarkNeedy(m) and m.inRange and (m.subgroup or 1) == bestSubgroup then
					if target == nil or m.mark < targetMark then
						target, targetMark = m, m.mark
					end
				end
			end
			if target then
				result = { unit = target.unit, spellID = spells.gift, kind = "gift" }
			end
		end
	else
		local target, targetMark = nil, nil
		for _, m in ipairs(members) do
			if isMarkNeedy(m) and m.inRange then
				if target == nil or m.mark < targetMark then
					target, targetMark = m, m.mark
				end
			end
		end
		if target then
			result = { unit = target.unit, spellID = spells.mark, kind = "mark" }
		end
	end

	if result == nil then
		local target, targetThorns = nil, nil
		for _, m in ipairs(members) do
			if isThornsNeedy(m) and m.inRange then
				if target == nil or m.thorns < targetThorns then
					target, targetThorns = m, m.thorns
				end
			end
		end
		if target then
			result = { unit = target.unit, spellID = spells.thorns, kind = "thorns" }
		end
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
