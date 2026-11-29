local addonName, ns = ...

local HawkTimerLogic = {}
ns.HawkTimerLogic = HawkTimerLogic

local L = HawkTimerLogic

L.SPELLS = { [1293241] = true, [1293525] = true, [1293526] = true, [1293527] = true, [1312639] = true }
L.DURATION = 18
L.MAX = 2
L.DEDUPE = 1

function L.IsHawkSpell(id)
	return type(id) == "number" and L.SPELLS[id] == true
end

function L.Prune(hawks, now)
	local out = {}
	for _, hawk in ipairs(hawks) do
		if hawk.expires > now then
			out[#out + 1] = { slot = hawk.slot, spellID = hawk.spellID, start = hawk.start, expires = hawk.expires }
		end
	end
	return out
end

function L.Add(hawks, spellID, now)
	local pruned = L.Prune(hawks, now)

	-- Multiple spell IDs can fire for one cast; treat casts within DEDUPE as one.
	local duplicate = false
	for _, hawk in ipairs(pruned) do
		if now - hawk.start < L.DEDUPE then
			duplicate = true
			break
		end
	end

	if not duplicate then
		local used = {}
		for _, hawk in ipairs(pruned) do
			used[hawk.slot] = true
		end

		local slot = nil
		for s = 1, L.MAX do
			if not used[s] then
				slot = s
				break
			end
		end

		if slot then
			pruned[#pruned + 1] = { slot = slot, spellID = spellID, start = now, expires = now + L.DURATION }
		else
			local smallest = pruned[1]
			for _, hawk in ipairs(pruned) do
				if
					hawk.expires < smallest.expires
					or (hawk.expires == smallest.expires and hawk.slot < smallest.slot)
				then
					smallest = hawk
				end
			end
			for i, hawk in ipairs(pruned) do
				if hawk == smallest then
					pruned[i] = { slot = smallest.slot, spellID = spellID, start = now, expires = now + L.DURATION }
					break
				end
			end
		end
	end

	table.sort(pruned, function(a, b)
		return a.slot < b.slot
	end)
	return pruned
end

function L.Remaining(hawk, now)
	return math.max(0, hawk.expires - now)
end

function L.Format(seconds)
	return string.format("%.1f", seconds)
end

function L.BarOffset(slot, height, gap, growUp)
	local d = (slot - 1) * (height + gap)
	if growUp then
		return d
	end
	return -d
end

function L.Preview(now)
	return {
		{ slot = 1, spellID = 1293241, start = now - 6, expires = now + 12 },
		{ slot = 2, spellID = 1293241, start = now - 12, expires = now + 6 },
	}
end
