describe("QuestLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/QuestLogic.lua"))("MerrinxUI", ns)
		L = ns.QuestLogic
	end)

	it("chooses first complete active quest", function()
		assert.are.same(
			{ "active", 2 },
			{ L.ChooseGossip({ { title = "A", isComplete = false }, { title = "B", isComplete = true } }, {}) }
		)
	end)

	it("chooses first non-trivial, non-repeatable available quest", function()
		assert.are.same({ "available", 3 }, { L.ChooseGossip({}, { { isTrivial = true }, { repeatable = true }, {} }) })
	end)

	it("picks service gossip target only when constraints hold", function()
		local option = { gossipOptionID = 7, icon = 132060 }
		assert.are.equal(option, L.GossipSkipTarget({ option }, 0, 0, { vendor = true }))
		assert.is_nil(L.GossipSkipTarget({ option }, 0, 0, { vendor = false }))
		assert.is_nil(L.GossipSkipTarget({ option, { gossipOptionID = 8, icon = 132050 } }, 0, 0, { vendor = true }))
		assert.is_nil(L.GossipSkipTarget({ option }, 0, 1, { vendor = true }))
	end)

	it("skips turn-in for marks and recent turn-ins", function()
		assert.is_true(L.SkipTurnIn({ requiredItems = { 20558 } }, {}, 0))
		assert.is_true(L.SkipTurnIn({ title = "X" }, { X = 100 }, 150))
		assert.is_false(L.SkipTurnIn({ title = "X" }, { X = 100 }, 161))
	end)

	it("chooses best sell choice by total value", function()
		assert.are.equal(2, L.BestSellChoice({ { 1, 50, 1 }, { 2, 30, 2 }, { 3, 60, 1 } }))
	end)

	it("keeps lowest index on ties", function()
		assert.are.equal(1, L.BestSellChoice({ { 1, 10, 2 }, { 2, 20, 1 }, { 3, 5, 1 } }))
	end)

	it("returns nil when choices are less than two or all zero", function()
		assert.is_nil(L.BestSellChoice({ { 1, 50, 1 } }))
		assert.is_nil(L.BestSellChoice({ { 1, 0, 5 }, { 2, 0, 1 } }))
	end)
end)
