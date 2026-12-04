local addonName, ns = ...

local LowRankLogic = {}
ns.LowRankLogic = LowRankLogic

local L = LowRankLogic

L.SLOT_RANGES = {
	{ 1, 120 },
	{ 145, 180 },
}

function L.RankOf(subtext)
	if type(subtext) ~= "string" or subtext == "" then
		return nil
	end
	return tonumber(subtext:match("(%d+)"))
end

function L.BestRanks(spells)
	local best = {}
	for _, spell in ipairs(spells or {}) do
		local name = spell.name
		local id = tonumber(spell.id)
		local rank = tonumber(spell.rank)
		if type(name) == "string" and name ~= "" and id and rank then
			local current = best[name]
			if current == nil or rank > current.rank then
				best[name] = { id = id, rank = rank }
			end
		end
	end
	return best
end

function L.Outdated(actions, best, keep)
	local out = {}
	best = type(best) == "table" and best or {}
	keep = type(keep) == "table" and keep or {}

	for _, action in ipairs(actions or {}) do
		local slot = tonumber(action.slot)
		local id = tonumber(action.id)
		local name = action.name
		local rank = tonumber(action.rank)
		local top = type(name) == "string" and best[name] or nil
		if
			slot
			and id
			and type(name) == "string"
			and rank
			and not keep[id]
			and type(top) == "table"
			and tonumber(top.rank)
			and tonumber(top.id)
			and top.rank > rank
			and top.id ~= id
		then
			out[#out + 1] = {
				slot = slot,
				id = id,
				name = name,
				rank = rank,
				newID = top.id,
				newRank = top.rank,
			}
		end
	end

	table.sort(out, function(a, b)
		return a.slot < b.slot
	end)

	return out
end
