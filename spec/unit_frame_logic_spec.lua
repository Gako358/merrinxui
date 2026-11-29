describe("UnitFrameLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/UnitFrameLogic.lua"))("MerrinxUI", ns)
		L = ns.UnitFrameLogic
	end)

	it("BarHeights keeps the frame height and gives the health bar the rest", function()
		assert.are.same({ 35, 8, 0 }, { L.BarHeights(44, 8, 4, false) })
		assert.are.same({ 30, 8, 5 }, { L.BarHeights(44, 8, 4, true) })
		assert.are.same({ 24, 0, 0 }, { L.BarHeights(24, 0, 4, false) })
		assert.are.same({ 19, 0, 5 }, { L.BarHeights(24, 0, 4, true) })
	end)

	it("BarHeights clamps oversized bars so the health bar keeps a few pixels", function()
		local health, power, slot = L.BarHeights(20, 40, 40, true)
		assert.are.equal(16, power)
		assert.is_true(health >= 0)
		assert.are.equal(20, health + power + slot + 1)
	end)

	it("ShowDruidMana shows only for an enabled druid off mana", function()
		assert.is_true(L.ShowDruidMana(true, "DRUID", 3, 0))
		assert.is_false(L.ShowDruidMana(true, "DRUID", 0, 0))
		assert.is_false(L.ShowDruidMana(false, "DRUID", 3, 0))
		assert.is_false(L.ShowDruidMana(true, "MAGE", 3, 0))
		assert.is_false(L.ShowDruidMana(true, "DRUID", nil, 0))
	end)

	it("EventUnits fans target and focus events out to target frames", function()
		assert.are.same({ "target", "targettarget" }, L.EventUnits("target"))
		assert.are.same({ "focus", "focustarget" }, L.EventUnits("focus"))
		assert.are.same({ "pet" }, L.EventUnits("pet"))
	end)

	it("UNITS order and labels include focus target", function()
		assert.are.same({ "player", "target", "targettarget", "focus", "focustarget", "pet" }, L.UNITS)
		for _, unit in ipairs(L.UNITS) do
			assert.is_true(type(L.LABELS[unit]) == "string" and #L.LABELS[unit] > 0)
		end
	end)

	it("POLLED only contains targettarget and focustarget", function()
		assert.is_true(L.POLLED.targettarget)
		assert.is_true(L.POLLED.focustarget)
		for unit in pairs(L.POLLED) do
			assert.is_true(unit == "targettarget" or unit == "focustarget")
		end
	end)

	it("BUFF_UNITS includes only target units", function()
		assert.is_true(L.BUFF_UNITS.target)
		assert.is_true(L.BUFF_UNITS.targettarget)
		assert.is_true(L.BUFF_UNITS.focus)
		assert.is_true(L.BUFF_UNITS.focustarget)
		assert.is_nil(L.BUFF_UNITS.player)
		assert.is_nil(L.BUFF_UNITS.pet)
	end)

	it("BuffFilter chooses helpful filter variants", function()
		assert.are.equal("HELPFUL|PLAYER", L.BuffFilter(true))
		assert.are.equal("HELPFUL", L.BuffFilter(false))
	end)

	it("BuffPoint maps anchors and falls back to TOPLEFT", function()
		assert.are.same({ "BOTTOMLEFT", "TOPLEFT", 0, 2 }, { L.BuffPoint("TOPLEFT", 2) })
		assert.are.same({ "BOTTOMRIGHT", "TOPRIGHT", 0, 2 }, { L.BuffPoint("TOPRIGHT", 2) })
		assert.are.same({ "TOPLEFT", "BOTTOMLEFT", 0, -2 }, { L.BuffPoint("BOTTOMLEFT", 2) })
		assert.are.same({ "TOPRIGHT", "BOTTOMRIGHT", 0, -2 }, { L.BuffPoint("BOTTOMRIGHT", 2) })
		assert.are.same({ "BOTTOMLEFT", "TOPLEFT", 0, 2 }, { L.BuffPoint("unknown", 2) })
		assert.are.same({ "BOTTOMLEFT", "TOPLEFT", 0, 2 }, { L.BuffPoint(nil, 2) })
	end)

	it("Watched is every unit but the player", function()
		assert.is_false(L.Watched("player"))
		assert.is_true(L.Watched("pet"))
	end)

	it("PvPBadge shows FFA first, then a flagged faction, else nothing", function()
		assert.are.equal("FFA", L.PvPBadge(true, true, "Horde"))
		assert.are.equal("FFA", L.PvPBadge(false, true, nil))
		assert.are.equal("Horde", L.PvPBadge(true, false, "Horde"))
		assert.are.equal("Alliance", L.PvPBadge(true, false, "Alliance"))
		assert.is_nil(L.PvPBadge(false, false, "Horde"))
		assert.is_nil(L.PvPBadge(true, false, "Neutral"))
		assert.is_nil(L.PvPBadge(true, false, nil))
		assert.is_nil(L.PvPBadge(nil, nil, nil))
	end)

	it("Amount turns nil into 0 and passes numbers and secrets through", function()
		local secret = {}
		local function isSecret(v)
			return v == secret
		end
		assert.are.equal(0, L.Amount(nil, isSecret))
		assert.are.equal(1200, L.Amount(1200, isSecret))
		assert.are.equal(secret, L.Amount(secret, isSecret))
	end)

	it("SpellCost picks the cost in the shown power type", function()
		local secret = {}
		local function isSecret(v)
			return v == secret
		end
		local costs = { { type = 3, cost = 40 }, { type = 0, cost = 250 } }
		assert.are.equal(250, L.SpellCost(costs, 0, isSecret))
		assert.are.equal(40, L.SpellCost(costs, 3, isSecret))
		assert.are.equal(0, L.SpellCost(costs, 1, isSecret))
		assert.are.equal(0, L.SpellCost(nil, 0, isSecret))
		assert.are.equal(0, L.SpellCost(costs, nil, isSecret))
		assert.are.equal(0, L.SpellCost(costs, secret, isSecret))
		assert.are.equal(0, L.SpellCost({ { type = secret, cost = 250 } }, 0, isSecret))
		assert.are.equal(secret, L.SpellCost({ { type = 0, cost = secret } }, 0, isSecret))
		assert.are.equal(0, L.SpellCost({ { type = 0 } }, 0, isSecret))
	end)
end)
