local addonName, ns = ...

local MerchantLogic = {}
ns.MerchantLogic = MerchantLogic

local JUNK_KEYS = {
	["alt-right"] = { button = "RightButton", alt = true, ctrl = false, shift = false },
	["ctrl-right"] = { button = "RightButton", alt = false, ctrl = true, shift = false },
	["alt-left"] = { button = "LeftButton", alt = true, ctrl = false, shift = false },
	["ctrl-alt-right"] = { button = "RightButton", alt = true, ctrl = true, shift = false },
	["shift-alt-right"] = { button = "RightButton", alt = true, ctrl = false, shift = true },
}

function MerchantLogic.IsJunk(item, junk)
	if type(item) ~= "table" then
		return false
	end

	if item.quality == 0 then
		return (item.sellPrice or 0) > 0
	end

	local itemID = item.itemID
	if itemID == nil or type(junk) ~= "table" then
		return false
	end
	return junk[itemID] == true
end

function MerchantLogic.ToggleJunk(junk, item)
	if type(junk) ~= "table" or type(item) ~= "table" or item.itemID == nil then
		return nil, "invalid"
	end

	if item.quality == 0 then
		return nil, "grey"
	end

	local itemID = item.itemID
	if junk[itemID] == true then
		junk[itemID] = nil
		return nil
	end

	junk[itemID] = true
	return true
end

function MerchantLogic.MatchesJunkKey(key, button, alt, ctrl, shift)
	local want = JUNK_KEYS[key]
	if want == nil then
		return false
	end

	return button == want.button
		and (alt == true) == want.alt
		and (ctrl == true) == want.ctrl
		and (shift == true) == want.shift
end

function MerchantLogic.RepairDecision(canRepair, cost, money)
	if canRepair ~= true or type(cost) ~= "number" or cost <= 0 then
		return "none"
	end
	if type(money) == "number" and money >= cost then
		return "repair"
	end
	return "poor"
end

function MerchantLogic.SellSummary(count, copper, fmt)
	if type(count) ~= "number" or count <= 0 then
		return nil
	end
	local amount = type(fmt) == "function" and fmt(copper or 0) or tostring(copper or 0)
	if count == 1 then
		return string.format("Sold 1 junk item for %s", amount)
	end
	return string.format("Sold %d junk items for %s", count, amount)
end

function MerchantLogic.DisenchantOutcomes(data, quality, itemLevel, isWeapon)
	if type(data) ~= "table" or type(itemLevel) ~= "number" then
		return nil
	end

	local tiers = data[quality]
	if type(tiers) ~= "table" then
		return nil
	end

	for _, tier in ipairs(tiers) do
		if itemLevel <= tier[1] then
			if isWeapon == true and type(tier.weapon) == "table" then
				return tier.weapon
			end
			return tier.armor
		end
	end

	return nil
end

function MerchantLogic.ExpectedValue(outcomes, priceOf)
	if type(outcomes) ~= "table" or type(priceOf) ~= "function" then
		return nil
	end

	local total, priced = 0, false
	for _, entry in ipairs(outcomes) do
		local itemID, chance, minCount, maxCount = entry[1], entry[2], entry[3], entry[4]
		local price = priceOf(itemID)
		if type(price) == "number" then
			total = total + chance * (minCount + maxCount) * 0.5 * price
			priced = true
		end
	end

	if not priced then
		return nil
	end

	return math.floor(total + 0.5)
end

function MerchantLogic.MarketPriceFn(api)
	if type(api) ~= "table" or type(api.version) ~= "number" or api.version < 1 then
		return nil
	end
	if type(api.GetMarketPrice) ~= "function" then
		return nil
	end
	return api.GetMarketPrice
end

function MerchantLogic.FirstPrice(sources, itemID)
	if type(sources) ~= "table" then
		return nil
	end

	for _, source in ipairs(sources) do
		if type(source) == "function" then
			local value = source(itemID)
			if type(value) == "number" then
				return value
			end
		end
	end

	return nil
end
