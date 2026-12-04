describe("LootLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/LootLogic.lua"))("MerrinxUI", ns)
		L = ns.LootLogic
	end)

	it("QuickLootGate XOR", function()
		assert.is_true(L.QuickLootGate(true, false))
		assert.is_true(L.QuickLootGate(false, true))
		assert.is_false(L.QuickLootGate(true, true))
		assert.is_false(L.QuickLootGate(false, false))
	end)

	it("GuardActive within 10 seconds", function()
		assert.is_true(L.GuardActive(100, 105))
		assert.is_false(L.GuardActive(100, 110))
		assert.is_false(L.GuardActive(nil, 5))
	end)

	it("CheapestItem filtering and ordering", function()
		local items = {
			{ itemID = 1, quality = 0, sellPrice = 5, count = 3 },
			{ itemID = 2, quality = 1, sellPrice = 10, count = 1 },
			{ itemID = 3, quality = 0, sellPrice = 0, count = 1 },
			{ itemID = 4, quality = 2, sellPrice = 1, count = 1, isQuest = true },
			{ itemID = 5, quality = 4, sellPrice = 1, count = 1 },
		}

		assert.are.equal(2, L.CheapestItem(items, { never = {} }).itemID)
		assert.are.equal(1, L.CheapestItem(items, { never = { [2] = true } }).itemID)
		assert.are.equal(2, L.CheapestItem(items, { never = {}, lowOnly = true }).itemID)
	end)

	it("PatternFromFormat builds escaped capture patterns", function()
		assert.are.equal("^You receive loot: (.+)%.$", L.PatternFromFormat("You receive loot: %s."))
	end)

	it("ParseLoot parses %sx%d loot formats", function()
		local pattern = L.PatternFromFormat("You receive loot: %sx%d.")
		local link, count = L.ParseLoot("You receive loot: [Linen Cloth]x3.", { pattern })
		assert.are.equal("[Linen Cloth]", link)
		assert.are.equal(3, count)
	end)
end)
