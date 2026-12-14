describe("MerchantLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/MerchantLogic.lua"))("MerrinxUI", ns)
		L = ns.MerchantLogic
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
end)
