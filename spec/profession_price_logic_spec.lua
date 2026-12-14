describe("ProfessionPriceLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionPriceLogic.lua"))("MerrinxUI", ns)
		L = ns.ProfessionPriceLogic
	end)

	local function essenceCtx()
		return {
			buy = function(id)
				if id == 10938 then
					return 400, "AH"
				end
				if id == 10939 then
					return 1000, "AH"
				end
			end,
			sell = function(id)
				if id == 10938 then
					return 400
				end
				if id == 10939 then
					return 1000
				end
			end,
			producers = function(id)
				return L.ConversionsFor(id)
			end,
		}
	end

	it("ShortTag formats copper with a sign and the biggest fitting unit", function()
		assert.are.equal("+38s", L.ShortTag(3800))
		assert.are.equal("-12c", L.ShortTag(-12))
		assert.are.equal("+2g", L.ShortTag(20000))
		assert.are.equal("+1s", L.ShortTag(99.6))
		assert.are.equal("+0c", L.ShortTag(-0.4))
		assert.are.equal("-1s", L.ShortTag(-150))
	end)

	it("ValidPrice rounds to copper and rejects out-of-range values", function()
		assert.are.equal(100, L.ValidPrice(99.6))
		assert.is_nil(L.ValidPrice(0))
		assert.is_nil(L.ValidPrice(-5))
		assert.is_nil(L.ValidPrice(1e12))
	end)

	it("BuyPrice prefers the AH on ties, else the cheaper vendor price", function()
		local unit, source = L.BuyPrice(400, 400)
		assert.are.equal(400, unit)
		assert.are.equal("AH", source)

		unit, source = L.BuyPrice(500, 400)
		assert.are.equal(400, unit)
		assert.are.equal("Vendor", source)

		unit, source = L.BuyPrice(nil, 400)
		assert.are.equal(400, unit)
		assert.are.equal("Vendor", source)

		assert.is_nil(L.BuyPrice(nil, nil))
	end)

	it("SellValue is the best of the AH and vendor sell prices", function()
		assert.are.equal(500, L.SellValue(400, 500))
		assert.are.equal(400, L.SellValue(400, nil))
		assert.are.equal(500, L.SellValue(nil, 500))
		assert.is_nil(L.SellValue(nil, nil))
	end)

	it("VendorUnitPrice only trusts plain, always-in-stock listings", function()
		assert.are.equal(20, L.VendorUnitPrice(100, 5, -1, false))
		assert.is_nil(L.VendorUnitPrice(100, 1, 3, false))
		assert.is_nil(L.VendorUnitPrice(100, 1, -1, true))
	end)

	it("ConversionsFor returns the Break/Combine producers for a pair", function()
		local breaks = L.ConversionsFor(10938)
		assert.are.equal(1, #breaks)
		assert.are.equal("Break", breaks[1].verb)

		local combines = L.ConversionsFor(10939)
		assert.are.equal(1, #combines)
		assert.are.equal("Combine", combines[1].verb)
	end)

	it("CraftProducers indexes learned recipes by output, skipping alternatives", function()
		local index = L.CraftProducers({
			{
				id = 100,
				name = "Craft Rod",
				learned = true,
				output = { itemID = 200, min = 2, max = 2 },
				reagents = { { 50, 3 } },
			},
			{ id = 101, name = "Unlearned", learned = false, output = { itemID = 201 }, reagents = { { 51, 1 } } },
			{
				id = 102,
				name = "Has choices",
				learned = true,
				output = { itemID = 202 },
				reagents = { { itemID = 52, amount = 1, alternatives = true } },
			},
		})
		assert.are.equal(1, #index[200])
		assert.are.equal("Craft Rod", index[200][1].name)
		assert.are.same({ { 50, 3 } }, index[200][1].inputs)
		assert.are.equal(2, index[200][1].yield)
		assert.is_nil(index[201])
		assert.is_nil(index[202])
	end)

	it("Cost finds the cheaper Break route over direct market buying", function()
		local plan = L.Cost(essenceCtx(), 10938, 3)
		assert.are.equal(1000, plan.cost)
	end)

	it("Cost credits a leftover from a Break at the AH sell price", function()
		local plan = L.Cost(essenceCtx(), 10938, 2)
		assert.are.equal(600, plan.cost)

		local hasLeftover = false
		for _, step in ipairs(plan.steps) do
			if step.action == "leftover" then
				hasLeftover = true
			end
		end
		assert.is_true(hasLeftover)
	end)

	it("Cost buys directly rather than looping Combine back into Break", function()
		local plan = L.Cost(essenceCtx(), 10939, 1)
		assert.are.equal(1000, plan.cost)
	end)

	it("HowText names the route a reagent takes", function()
		assert.is_nil(L.HowText({ itemID = 1, plan = nil }))
		assert.are.equal(
			"vendor",
			L.HowText({ itemID = 1, plan = { steps = { { action = "buy", itemID = 1, source = "Vendor" } } } })
		)
		assert.is_nil(L.HowText({ itemID = 1, plan = { steps = { { action = "buy", itemID = 1, source = "AH" } } } }))
		assert.are.equal(
			"split",
			L.HowText({
				itemID = 10938,
				plan = { steps = { { action = "convert", itemID = 10938, producer = { verb = "Break" } } } },
			})
		)
		assert.are.equal(
			"combine",
			L.HowText({
				itemID = 10939,
				plan = { steps = { { action = "convert", itemID = 10939, producer = { verb = "Combine" } } } },
			})
		)
		assert.are.equal(
			"craft",
			L.HowText({
				itemID = 200,
				plan = { steps = { { action = "craft", itemID = 200, producer = { name = "Craft Rod" } } } },
			})
		)
	end)

	it("RouteLabel summarizes the producing step, with leftovers noted", function()
		local nameOf = function(id)
			return id == 10939 and "Greater Magic Essence" or ("item " .. id)
		end
		local plan = {
			steps = {
				{ action = "buy", itemID = 10939, qty = 1, unit = 1000, source = "AH" },
				{
					action = "convert",
					producer = { verb = "Break", inputs = { { 10939, 1 } } },
					times = 1,
					itemID = 10938,
					qty = 3,
				},
				{ action = "leftover", itemID = 10938, qty = 1, unit = 400 },
			},
		}
		assert.are.equal("1 Greater Magic Essence -> 3, sell 1 spare", L.RouteLabel(plan, nameOf))
	end)

	it("Analyze prices a recipe and picks the best sale route", function()
		local ctx = {
			buy = function(id)
				if id == 2589 then
					return 50, "AH"
				end
			end,
			sell = function() end,
			producers = function()
				return {}
			end,
		}
		local values = {
			ah = function(id)
				if id == 2580 then
					return 200
				end
			end,
			vendorSell = function(id)
				if id == 2580 then
					return 30
				end
			end,
		}
		local result =
			L.Analyze(ctx, { reagents = { { choices = { 2589 }, qty = 2 } }, output = 2580, made = 1 }, values)
		assert.are.equal(100, result.cost)
		assert.are.equal(200, result.ahValue)
		assert.are.equal("ah", result.bestWay)
		assert.are.equal(100, result.profit)
	end)

	it("Analyze reports missing cost and no profit when a reagent is unpriced", function()
		local ctx = {
			buy = function() end,
			sell = function() end,
			producers = function()
				return {}
			end,
		}
		local values = {
			ah = function()
				return 200
			end,
			vendorSell = function()
				return 30
			end,
		}
		local result =
			L.Analyze(ctx, { reagents = { { choices = { 2589 }, qty = 2 } }, output = 2580, made = 1 }, values)
		assert.is_nil(result.cost)
		assert.are.equal(1, result.missing)
		assert.is_nil(result.profit)
	end)

	it("RecordProfit uses the better of AH or vendor sale value", function()
		assert.are.equal(500, L.RecordProfit(1000, 1, 1500, 200))
		assert.are.equal(2000, L.RecordProfit(1000, 2, 1500, 200))
	end)

	it("MarketPriceFn validates the api shape before returning the getter", function()
		local getter = function() end
		assert.is_nil(L.MarketPriceFn(nil))
		assert.is_nil(L.MarketPriceFn({}))
		assert.is_nil(L.MarketPriceFn({ version = 0, GetMarketPrice = getter }))
		assert.is_nil(L.MarketPriceFn({ version = 1, GetMarketPrice = 1 }))
		assert.are.equal(getter, L.MarketPriceFn({ version = 1, GetMarketPrice = getter }))
		assert.are.equal(getter, L.MarketPriceFn({ version = 2, GetMarketPrice = getter }))
	end)
end)
