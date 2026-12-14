local addonName, ns = ...

local L = {}
ns.ProfessionDisenchantLogic = L

local NOT_GEAR_SLOTS = {
	INVTYPE_BAG = true,
	INVTYPE_BODY = true,
	INVTYPE_TABARD = true,
	INVTYPE_AMMO = true,
	INVTYPE_RELIC = true,
}

local NOT_CLICKABLE_SLOTS = {
	INVTYPE_BAG = true,
	INVTYPE_AMMO = true,
	INVTYPE_BODY = true,
	INVTYPE_TABARD = true,
}

function L.IsGear(quality, equipLoc, classID)
	if quality ~= 2 and quality ~= 3 then
		return false
	end
	if type(equipLoc) ~= "string" or equipLoc == "" or NOT_GEAR_SLOTS[equipLoc] then
		return false
	end
	if classID ~= nil and classID ~= 2 and classID ~= 4 then
		return false
	end
	return true
end

function L.Clickable(quality, equipLoc)
	if type(quality) ~= "number" or quality < 2 or quality > 4 then
		return false
	end
	if type(equipLoc) ~= "string" or equipLoc == "" or NOT_CLICKABLE_SLOTS[equipLoc] then
		return false
	end
	return true
end

function L.Outcomes(data, quality, ilvl, weapon)
	if type(data) ~= "table" or type(ilvl) ~= "number" then
		return nil
	end

	if quality == 3 then
		for _, row in ipairs(data.rareShards or {}) do
			if ilvl >= row[1] and ilvl <= row[2] then
				return { { id = row[3], chance = 100, qty = 1, maxQty = 1 } }
			end
		end
		return nil
	end

	if quality ~= 2 then
		return nil
	end

	for _, tier in ipairs(data.tiers or {}) do
		local lo, hi, dust, ess, shard = tier[1], tier[2], tier[3], tier[4], tier[5]
		if ilvl >= lo and ilvl <= hi then
			local dustChance, essChance = tier[6], tier[7]
			if weapon then
				dustChance, essChance = essChance, dustChance
			end
			local outcomes = {
				{ id = dust, chance = dustChance, qty = tier[9], maxQty = tier[11] },
				{ id = ess, chance = essChance, qty = tier[10], maxQty = tier[12] },
			}
			if shard then
				outcomes[3] = { id = shard, chance = tier[8], qty = 1, maxQty = 1 }
			end
			return outcomes
		end
	end
	return nil
end

-- Each outcome is valued at its guaranteed (minimum) count; the random extra
-- above that minimum is a bonus and is left out.
function L.Gross(outcomes, priceOf)
	if type(outcomes) ~= "table" or type(priceOf) ~= "function" then
		return nil
	end

	local total, missing = 0, {}
	for _, outcome in ipairs(outcomes) do
		local price = priceOf(outcome.id)
		if type(price) == "number" then
			total = total + price * (outcome.qty or 1) * ((outcome.chance or 0) / 100)
		else
			missing[#missing + 1] = outcome.name or ("item " .. tostring(outcome.id))
		end
	end

	if #missing > 0 then
		return nil, missing
	end
	return math.floor(total + 0.5), missing
end

function L.ModifierMatches(mod, shift, ctrl, alt)
	if mod ~= "SHIFT" and mod ~= "CTRL" and mod ~= "ALT" then
		mod = "SHIFT"
	end
	if mod == "CTRL" then
		return ctrl == true
	end
	if mod == "ALT" then
		return alt == true
	end
	return shift == true
end
