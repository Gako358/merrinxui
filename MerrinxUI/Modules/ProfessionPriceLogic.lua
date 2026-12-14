local addonName, ns = ...

local L = {}
ns.ProfessionPriceLogic = L

local MAX_DEPTH = 4

-- Classic vendor prices (copper per unit); real prices learned at merchants
-- (ProfessionEconomy) replace these in global.vendorBuy.
L.VENDOR_SEED = {
	[2320] = 10, -- Coarse Thread
	[2321] = 100, -- Fine Thread
	[4291] = 500, -- Silken Thread
	[8343] = 2000, -- Heavy Silken Thread
	[14341] = 5000, -- Rune Thread
	[6217] = 124, -- Copper Rod
	[4470] = 38, -- Simple Wood
	[3371] = 4, -- Empty Vial
	[3372] = 40, -- Leaded Vial
	[2880] = 100, -- Weak Flux
	[3466] = 2000, -- Strong Flux
	[2678] = 10, -- Mild Spices
	[159] = 25, -- Refreshing Spring Water
}

local CONVERSIONS = {}
for _, pair in ipairs({
	{ 10938, 10939 }, -- Magic
	{ 10998, 11082 }, -- Astral
	{ 11134, 11135 }, -- Mystic
	{ 11174, 11175 }, -- Nether
	{ 16202, 16203 }, -- Eternal
}) do
	local lesser, greater = pair[1], pair[2]
	CONVERSIONS[#CONVERSIONS + 1] =
		{ kind = "convert", verb = "Break", output = lesser, yield = 3, inputs = { { greater, 1 } } }
	CONVERSIONS[#CONVERSIONS + 1] =
		{ kind = "convert", verb = "Combine", output = greater, yield = 1, inputs = { { lesser, 3 } } }
end

function L.MarketPriceFn(api)
	if type(api) ~= "table" or type(api.version) ~= "number" or api.version < 1 then
		return nil
	end
	if type(api.GetMarketPrice) ~= "function" then
		return nil
	end
	return api.GetMarketPrice
end

function L.ValidPrice(value)
	value = tonumber(value)
	if not value or value <= 0 or value >= 1e12 then
		return nil
	end
	return math.floor(value + 0.5)
end

function L.BuyPrice(ah, vendor)
	if ah and (not vendor or ah <= vendor) then
		return ah, "AH"
	end
	if vendor then
		return vendor, "Vendor"
	end
	return nil
end

function L.SellValue(ah, vendorSell)
	if ah and vendorSell then
		return math.max(ah, vendorSell)
	end
	return ah or vendorSell
end

function L.VendorUnitPrice(price, qty, numAvailable, extended)
	price = tonumber(price)
	if not price or price <= 0 then
		return nil
	end
	if numAvailable ~= -1 or extended then
		return nil
	end
	return price / math.max(1, tonumber(qty) or 1)
end

function L.ConversionsFor(itemID)
	local list = {}
	for _, conversion in ipairs(CONVERSIONS) do
		if conversion.output == itemID then
			list[#list + 1] = conversion
		end
	end
	return list
end

local function reagentFields(reagent)
	return reagent.itemID or reagent[1], reagent.amount or reagent[2], reagent.alternatives
end

-- Index of {output -> {producer}} for every learned recipe whose reagents
-- are all single-choice (slots with alternatives can't be credited to one item).
function L.CraftProducers(records)
	local index = {}
	for _, record in ipairs(type(records) == "table" and records or {}) do
		local output = record.output
		local reagents = record.reagents
		if
			record.learned
			and type(output) == "table"
			and tonumber(output.itemID)
			and type(reagents) == "table"
			and #reagents > 0
		then
			local inputs, usable = {}, true
			for _, reagent in ipairs(reagents) do
				local itemID, amount, alternatives = reagentFields(reagent)
				if alternatives or not tonumber(itemID) then
					usable = false
					break
				end
				inputs[#inputs + 1] = { tonumber(itemID), tonumber(amount) or 1 }
			end
			if usable then
				local id = tonumber(output.itemID)
				index[id] = index[id] or {}
				table.insert(index[id], {
					kind = "craft",
					verb = "Craft",
					name = record.name,
					recipeID = record.id,
					output = id,
					yield = math.max(1, tonumber(output.min) or 1),
					inputs = inputs,
				})
			end
		end
	end
	return index
end

function L.MarketCost(ctx, itemID, qty)
	local unit, source = ctx.buy(itemID)
	if not unit then
		return nil
	end
	return {
		cost = unit * qty,
		steps = { { action = "buy", itemID = itemID, qty = qty, unit = unit, source = source } },
	}
end

local function appendSteps(target, source)
	for i = 1, #source do
		target[#target + 1] = source[i]
	end
end

local function producersFor(ctx, itemID)
	if type(ctx.producers) ~= "function" then
		return {}
	end
	return ctx.producers(itemID) or {}
end

local function produceOption(ctx, itemID, qty, producer, times, depth, visiting)
	local total, steps = 0, {}
	for _, input in ipairs(producer.inputs) do
		local sub = L.Cost(ctx, input[1], input[2] * times, depth + 1, visiting)
		if not sub then
			return nil
		end
		total = total + sub.cost
		appendSteps(steps, sub.steps)
	end

	local produced = producer.yield * times
	steps[#steps + 1] = { action = producer.kind, producer = producer, times = times, itemID = itemID, qty = produced }

	if produced < qty then
		local rest = L.MarketCost(ctx, itemID, qty - produced)
		if not rest then
			return nil
		end
		total = total + rest.cost
		appendSteps(steps, rest.steps)
	elseif produced > qty then
		local leftover = produced - qty
		local value = (type(ctx.sell) == "function" and ctx.sell(itemID)) or 0
		total = total - leftover * value
		steps[#steps + 1] = { action = "leftover", itemID = itemID, qty = leftover, unit = value }
	end

	-- Clamped at 0: a leftover credit can exceed the input cost, and a
	-- negative cost would make no sense.
	if total < 0 then
		total = 0
	end
	return { cost = total, steps = steps }
end

function L.Cost(ctx, itemID, qty, depth, visiting)
	itemID = tonumber(itemID)
	qty = tonumber(qty) or 1
	depth = depth or 0
	visiting = visiting or {}
	if not itemID then
		return nil
	end
	if qty <= 0 then
		return { cost = 0, steps = {} }
	end

	local best = L.MarketCost(ctx, itemID, qty)
	if depth >= MAX_DEPTH or visiting[itemID] then
		return best
	end

	visiting[itemID] = true
	for _, producer in ipairs(producersFor(ctx, itemID)) do
		local high = math.ceil(qty / producer.yield)
		local low = math.floor(qty / producer.yield)
		local tries = { high }
		if low > 0 and low ~= high then
			tries[2] = low
		end
		for _, times in ipairs(tries) do
			local option = produceOption(ctx, itemID, qty, producer, times, depth, visiting)
			if option and (not best or option.cost < best.cost) then
				best = option
			end
		end
	end
	visiting[itemID] = nil
	return best
end

function L.HowText(row)
	if not row.plan then
		return nil
	end
	for _, step in ipairs(row.plan.steps) do
		if step.itemID == row.itemID and step.action == "craft" then
			return "craft"
		end
		if step.itemID == row.itemID and step.action == "convert" then
			return step.producer.verb == "Break" and "split" or "combine"
		end
	end
	local first = row.plan.steps[1]
	if first and first.source == "Vendor" then
		return "vendor"
	end
	return nil
end

function L.RouteLabel(plan, nameOf)
	local produce, leftover
	for _, step in ipairs(plan.steps) do
		if step.action == "convert" or step.action == "craft" then
			produce = produce or step
		end
		if step.action == "leftover" then
			leftover = step
		end
	end
	if not produce then
		return nil
	end

	local text
	if produce.action == "convert" then
		local input = produce.producer.inputs[1]
		text = string.format("%d %s -> %d", input[2] * produce.times, nameOf(input[1]), produce.qty)
	else
		text = string.format("Craft %s x%d", produce.producer.name or nameOf(produce.itemID), produce.times)
	end
	if leftover then
		text = text .. string.format(", sell %d spare", leftover.qty)
	end
	return text
end

function L.Analyze(ctx, schematic, values)
	local result = {
		reagents = {},
		byItem = {},
		cost = 0,
		missing = 0,
		output = schematic.output,
		made = schematic.made,
	}

	for _, reagent in ipairs(schematic.reagents) do
		local bestID, bestPlan
		for _, itemID in ipairs(reagent.choices) do
			local plan = L.Cost(ctx, itemID, reagent.qty)
			if plan and (not bestPlan or plan.cost < bestPlan.cost) then
				bestID, bestPlan = itemID, plan
			end
		end
		bestID = bestID or reagent.choices[1]
		local direct = L.MarketCost(ctx, bestID, reagent.qty)
		local row = { itemID = bestID, qty = reagent.qty, plan = bestPlan, direct = direct }
		row.how = L.HowText(row)

		if bestPlan then
			result.cost = result.cost + bestPlan.cost
		else
			result.missing = result.missing + 1
		end
		result.reagents[#result.reagents + 1] = row
		for _, itemID in ipairs(reagent.choices) do
			result.byItem[itemID] = row
		end
	end
	if result.missing > 0 then
		result.cost = nil
	end

	if result.output then
		local ahEach = values.ah and values.ah(result.output)
		local vendorEach = values.vendorSell and values.vendorSell(result.output)
		local deEach = values.de and values.de(result.output)
		result.ahValue = ahEach and ahEach * result.made or nil
		result.vendorValue = vendorEach and vendorEach * result.made or nil
		result.deValue = deEach and deEach * result.made or nil

		for _, way in ipairs({ { "ah", result.ahValue }, { "vendor", result.vendorValue }, { "de", result.deValue } }) do
			if way[2] and (not result.bestValue or way[2] >= result.bestValue) then
				result.bestWay, result.bestValue = way[1], way[2]
			end
		end
		if result.cost and result.bestValue then
			result.profit = result.bestValue - result.cost
		end
	end

	return result
end

function L.RecordProfit(cost, made, ah, vendorSell)
	if type(cost) ~= "number" then
		return nil
	end
	local best = L.SellValue(ah, vendorSell)
	if not best then
		return nil
	end
	return best * (tonumber(made) or 1) - cost
end

function L.ShortTag(copper)
	local value = math.floor(copper + 0.5)
	local sign = value >= 0 and "+" or "-"
	value = math.abs(value)
	if value >= 10000 then
		return sign .. math.floor(value / 10000) .. "g"
	end
	if value >= 100 then
		return sign .. math.floor(value / 100) .. "s"
	end
	return sign .. value .. "c"
end
