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
