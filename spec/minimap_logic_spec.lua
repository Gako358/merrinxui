describe("MinimapLogic", function()
	local ns

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/MinimapLogic.lua"))("MerrinxUI", ns)
	end)

	it("defines expected color presets", function()
		assert.are.same({
			red = { 0.85, 0.2, 0.2 },
			blue = { 0.25, 0.45, 0.95 },
			green = { 0.3, 0.8, 0.3 },
			teal = { 0.2, 0.75, 0.75 },
			violet = { 0.6, 0.35, 0.9 },
			bronze = { 0.8, 0.55, 0.3 },
			black = { 0.15, 0.15, 0.15 },
		}, ns.MinimapLogic.COLORS)
	end)

	describe("Grid", function()
		it("maps indexes to row and column", function()
			assert.are.same({ 0, 0 }, { ns.MinimapLogic.Grid(1) })
			assert.are.same({ 7, 0 }, { ns.MinimapLogic.Grid(8) })
			assert.are.same({ 0, 1 }, { ns.MinimapLogic.Grid(9) })
		end)
	end)

	describe("IsCandidate", function()
		it("always accepts LibDBIcon buttons", function()
			assert.is_true(ns.MinimapLogic.IsCandidate({ name = "LibDBIcon10_Foo", width = 31, height = 31 }))
		end)

		it("rejects out-of-range dimensions", function()
			assert.is_false(ns.MinimapLogic.IsCandidate({ name = "WideButton", width = 60, height = 20 }))
		end)

		it("rejects skip-list names", function()
			assert.is_false(ns.MinimapLogic.IsCandidate({ name = "GatherMatePin1", width = 20, height = 20 }))
		end)
	end)

	describe("Direction", function()
		it("uses explicit directions", function()
			assert.are.equal("top", ns.MinimapLogic.Direction("top", 0, 0, 100, 100))
		end)

		it("auto-picks toward the screen center", function()
			assert.are.equal("left", ns.MinimapLogic.Direction("auto", 900, 500, 1000, 1000))
			assert.are.equal("top", ns.MinimapLogic.Direction("auto", 500, 100, 1000, 1000))
		end)
	end)

	describe("AngleToOffset", function()
		it("converts an angle and radius into coordinates", function()
			local x, y = ns.MinimapLogic.AngleToOffset(90, 10)
			assert.is_true(math.abs(x) < 0.001)
			assert.is_true(math.abs(y - 10) < 0.001)
		end)
	end)
end)
