describe("MerchantLogic", function()
	local L
	local D

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/QoLData/Disenchant.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/MerchantLogic.lua"))("MerrinxUI", ns)
		L = ns.MerchantLogic
		D = ns.DisenchantData
	end)

	it("IsJunk handles grey items and custom junk list", function()
		assert.is_true(L.IsJunk({ itemID = 4865, quality = 0, sellPrice = 5 }, {}))
		assert.is_false(L.IsJunk({ itemID = 4865, quality = 0, sellPrice = 0 }, {}))
		assert.is_true(L.IsJunk({ itemID = 2589, quality = 1, sellPrice = 13 }, { [2589] = true }))
		assert.is_false(L.IsJunk({ itemID = 2589, quality = 1, sellPrice = 13 }, {}))
	end)

	it("ToggleJunk adds, removes, and rejects greys", function()
		local junk = {}
		local added = L.ToggleJunk(junk, { itemID = 2589, quality = 1, sellPrice = 13 })
		assert.is_true(added)
		assert.is_true(junk[2589])

		local removed = L.ToggleJunk(junk, { itemID = 2589, quality = 1, sellPrice = 13 })
		assert.is_nil(removed)
		assert.is_nil(junk[2589])

		local result, reason = L.ToggleJunk(junk, { itemID = 4865, quality = 0, sellPrice = 5 })
		assert.is_nil(result)
		assert.are.equal("grey", reason)
	end)

	it("MatchesJunkKey requires an exact modifier match", function()
		assert.is_true(L.MatchesJunkKey("alt-right", "RightButton", true, false, false))
		assert.is_false(L.MatchesJunkKey("alt-right", "RightButton", true, true, false))
		assert.is_true(L.MatchesJunkKey("ctrl-alt-right", "RightButton", true, true, false))
		assert.is_true(L.MatchesJunkKey("alt-left", "LeftButton", true, false, false))
		assert.is_false(L.MatchesJunkKey("unknown", "RightButton", true, false, false))
	end)

	it("RepairDecision handles no-op, repair and poor cases", function()
		assert.are.equal("none", L.RepairDecision(true, 0, 100))
		assert.are.equal("none", L.RepairDecision(false, 50, 100))
		assert.are.equal("repair", L.RepairDecision(true, 50, 100))
		assert.are.equal("poor", L.RepairDecision(true, 150, 100))
	end)

	it("DisenchantOutcomes reads the expected brackets", function()
		assert.are.same({
			{ 10940, 0.75, 2, 3 },
			{ 10939, 0.2, 1, 2 },
			{ 10978, 0.05, 1, 1 },
		}, L.DisenchantOutcomes(D, 2, 20, false))
		assert.are.same({
			{ 10940, 0.2, 2, 3 },
			{ 10939, 0.75, 1, 2 },
			{ 10978, 0.05, 1, 1 },
		}, L.DisenchantOutcomes(D, 2, 20, true))
		assert.are.same({
			{ 10940, 0.8, 1, 2 },
			{ 10938, 0.2, 1, 2 },
		}, L.DisenchantOutcomes(D, 2, 15, false))
		assert.are.same({ { 20725, 1, 1, 1 } }, L.DisenchantOutcomes(D, 4, 58, true))
		assert.is_nil(L.DisenchantOutcomes(D, 1, 20, false))
	end)

	it("ExpectedValue rounds to nearest copper and skips unpriced outcomes", function()
		assert.are.equal(
			188,
			L.ExpectedValue({ { 10940, 0.75, 2, 3 } }, function()
				return 100
			end)
		)
		assert.is_nil(L.ExpectedValue({ { 10940, 0.75, 2, 3 } }, function()
			return nil
		end))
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

	it("FirstPrice returns the first numeric result, 0 counts", function()
		assert.are.equal(
			120,
			L.FirstPrice({
				function()
					return nil
				end,
				function()
					return 120
				end,
			})
		)
		assert.are.equal(
			300,
			L.FirstPrice({
				function()
					return 300
				end,
				function()
					return 120
				end,
			})
		)
		assert.is_nil(L.FirstPrice({
			function()
				return nil
			end,
			function()
				return nil
			end,
		}))
		assert.are.equal(
			7,
			L.FirstPrice({
				function()
					return "12"
				end,
				function()
					return 7
				end,
			})
		)
		assert.are.equal(
			0,
			L.FirstPrice({
				function()
					return 0
				end,
			})
		)
	end)
end)
