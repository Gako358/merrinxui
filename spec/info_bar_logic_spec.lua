describe("InfoBarLogic", function()
	local ns

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/InfoBarLogic.lua"))("MerrinxUI", ns)
	end)

	it("normalizes order by filtering unknown keys and deduping", function()
		assert.are.same(
			{ "gold", "clock" },
			ns.InfoBarLogic.NormalizeOrder({ "gold", "x", "gold" }, { "clock", "gold" })
		)
	end)

	it("moves an entry within the order", function()
		assert.are.same({ "b", "c", "a" }, ns.InfoBarLogic.Move({ "a", "b", "c" }, 1, 3))
	end)

	it("returns fold state from pin and hover timings", function()
		assert.are.equal("open", ns.InfoBarLogic.FoldState(true, false, 0, 100, 3))
		assert.are.equal("open", ns.InfoBarLogic.FoldState(false, false, 0, 2, 3))
		assert.are.equal("closed", ns.InfoBarLogic.FoldState(false, false, 0, 4, 3))
		assert.are.equal("open", ns.InfoBarLogic.FoldState(false, true, 0, 99, 3))
	end)
end)
