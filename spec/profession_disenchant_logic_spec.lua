describe("ProfessionDisenchantLogic", function()
	local L
	local D

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionData/Disenchant.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/ProfessionDisenchantLogic.lua"))("MerrinxUI", ns)
		L = ns.ProfessionDisenchantLogic
		D = ns.ProfessionDisenchantData
	end)

	local function priceOf(prices)
		return function(id)
			return prices[id]
		end
	end

	it("IsGear restricts quality, slot and class", function()
		assert.is_true(L.IsGear(2, "INVTYPE_CHEST", 4))
		assert.is_true(L.IsGear(3, "INVTYPE_WEAPON", 2))
		assert.is_true(L.IsGear(2, "INVTYPE_CHEST", nil))
		assert.is_false(L.IsGear(4, "INVTYPE_CHEST", 4))
		assert.is_false(L.IsGear(2, "INVTYPE_BAG", 4))
		assert.is_false(L.IsGear(2, "INVTYPE_CHEST", 1))
	end)

	it("Clickable allows quality 2-4 gear outside bag/ammo/body/tabard slots", function()
		assert.is_true(L.Clickable(2, "INVTYPE_CHEST"))
		assert.is_true(L.Clickable(4, "INVTYPE_WEAPON"))
		assert.is_true(L.Clickable(2, "INVTYPE_RELIC"))
		assert.is_false(L.Clickable(1, "INVTYPE_CHEST"))
		assert.is_false(L.Clickable(2, "INVTYPE_BAG"))
		assert.is_false(L.Clickable(2, ""))
	end)

	it("Outcomes reads green armor and weapon tiers, swapping chances only", function()
		assert.are.same({
			{ id = 10940, chance = 75, qty = 2, maxQty = 3 },
			{ id = 10939, chance = 20, qty = 1, maxQty = 2 },
			{ id = 10978, chance = 5, qty = 1, maxQty = 1 },
		}, L.Outcomes(D, 2, 20, false))
		assert.are.same({
			{ id = 10940, chance = 20, qty = 2, maxQty = 3 },
			{ id = 10939, chance = 75, qty = 1, maxQty = 2 },
			{ id = 10978, chance = 5, qty = 1, maxQty = 1 },
		}, L.Outcomes(D, 2, 20, true))
	end)

	it("Outcomes reads blue rare-shard tiers and rejects unsupported items", function()
		assert.are.same({ { id = 11084, chance = 100, qty = 1, maxQty = 1 } }, L.Outcomes(D, 3, 30, false))
		assert.are.same({ { id = 14344, chance = 100, qty = 1, maxQty = 1 } }, L.Outcomes(D, 3, 58, false))
		assert.is_nil(L.Outcomes(D, 4, 58, false))
		assert.is_nil(L.Outcomes(D, 2, 70, false))
	end)

	it("Gross computes the expected copper value from guaranteed counts (A5)", function()
		local prices = { [10940] = 100, [10939] = 1000, [10978] = 500 }
		assert.are.equal(375, L.Gross(L.Outcomes(D, 2, 20, false), priceOf(prices)))
		assert.are.equal(815, L.Gross(L.Outcomes(D, 2, 20, true), priceOf(prices)))
	end)

	it("Gross returns nil and the missing names when any material has no price", function()
		local prices = { [10940] = 100, [10939] = 1000 }
		local value, missing = L.Gross(L.Outcomes(D, 2, 20, false), priceOf(prices))
		assert.is_nil(value)
		assert.are.equal(1, #missing)
	end)

	it("ModifierMatches defaults to shift on an invalid modifier", function()
		assert.is_true(L.ModifierMatches("SHIFT", true, false, false))
		assert.is_true(L.ModifierMatches("CTRL", false, true, false))
		assert.is_true(L.ModifierMatches("ALT", false, false, true))
		assert.is_true(L.ModifierMatches("garbage", true, false, false))
		assert.is_false(L.ModifierMatches("CTRL", true, false, false))
	end)

	it("ported tables keep the expected tier and rare-shard counts (A5)", function()
		assert.are.equal(11, #D.tiers)
		assert.are.equal(8, #D.rareShards)
	end)
end)
