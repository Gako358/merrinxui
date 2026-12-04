describe("LowRankLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/LowRankLogic.lua"))("MerrinxUI", ns)
		L = ns.LowRankLogic
	end)

	it("parses spell ranks from localized-like subtext", function()
		assert.are.equal(3, L.RankOf("Rank 3"))
		assert.are.equal(2, L.RankOf("Rang 2"))
		assert.is_nil(L.RankOf(""))
		assert.is_nil(L.RankOf(nil))
	end)

	it("finds outdated action slots", function()
		local outdated = L.Outdated({
			{ slot = 1, id = 133, name = "Fireball", rank = 1 },
			{ slot = 2, id = 10148, name = "Fireball", rank = 8 },
			{ slot = 3, id = 168, name = "Frost Armor", rank = 1 },
		}, {
			Fireball = { id = 10148, rank = 8 },
			["Frost Armor"] = { id = 7301, rank = 3 },
		}, {})

		assert.are.same({ 1, 3 }, { outdated[1].slot, outdated[2].slot })
	end)

	it("respects kept spell ids", function()
		local outdated = L.Outdated({
			{ slot = 1, id = 133, name = "Fireball", rank = 1 },
			{ slot = 2, id = 10148, name = "Fireball", rank = 8 },
			{ slot = 3, id = 168, name = "Frost Armor", rank = 1 },
		}, {
			Fireball = { id = 10148, rank = 8 },
			["Frost Armor"] = { id = 7301, rank = 3 },
		}, {
			[168] = true,
		})

		assert.are.same({ 1 }, { outdated[1].slot })
	end)
end)
