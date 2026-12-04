describe("InfoBarElementLogic", function()
	local ns, L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/InfoBarElementLogic.lua"))("MerrinxUI", ns)
		L = ns.InfoBarElementLogic
	end)

	it("formats clock text", function()
		assert.are.equal("14:05", L.ClockText(14, 5, true))
		assert.are.equal("2:05 PM", L.ClockText(14, 5, false))
		assert.are.equal("12:07 AM", L.ClockText(0, 7, false))
	end)

	it("formats fps and latency", function()
		assert.are.equal("60 fps  85 ms", L.FpsText(59.6, 40, 85))
	end)

	it("marks low bag slots", function()
		assert.are.same({ "2", true }, { L.BagText(2) })
		assert.are.same({ "3", false }, { L.BagText(3) })
	end)

	it("resolves reagents", function()
		assert.are.equal(17020, L.Reagent("MAGE"))
		assert.is_nil(L.Reagent("WARRIOR"))
		assert.are.equal(2512, L.Reagent("HUNTER", 2512))
	end)

	it("computes gold delta", function()
		assert.are.same({ 150, "+", 150 }, { L.GoldDelta(200, 50) })
		assert.are.same({ -80, "-", 80 }, { L.GoldDelta(20, 100) })
	end)

	it("sorts characters by copper", function()
		local list, total = L.SortCharacters({
			Azeroth = {
				Mer = { copper = 110, class = "MAGE" },
				Xin = { copper = 700, class = "WARRIOR" },
				Ann = { copper = 700, class = "DRUID" },
			},
		}, "Azeroth")
		assert.are.equal(1510, total)
		assert.are.equal("Ann", list[1].name)
		assert.are.equal("Xin", list[2].name)
		assert.are.equal("Mer", list[3].name)
	end)

	it("builds durability list", function()
		local old = rawget(_G, "GetInventoryItemDurability")
		rawset(_G, "GetInventoryItemDurability", function(slot)
			if slot == 1 then
				return 50, 100
			end
			if slot == 2 then
				return 4, 20
			end
			if slot == 3 then
				return 8, 8
			end
			return nil, nil
		end)

		local low, list = L.DurabilityList({ 1, 2, 3, 4 })
		assert.are.equal(0.2, low)
		assert.are.same({ slot = 2, current = 4, maximum = 20, percent = 20 }, list[1])
		assert.are.same({ slot = 1, current = 50, maximum = 100, percent = 50 }, list[2])

		rawset(_G, "GetInventoryItemDurability", old)
	end)
end)
