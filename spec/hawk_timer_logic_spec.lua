describe("HawkTimerLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/HawkTimerLogic.lua"))("MerrinxUI", ns)
		L = ns.HawkTimerLogic
	end)

	local function anyRawEqual(hawk, hawks)
		for _, other in ipairs(hawks) do
			if rawequal(hawk, other) then
				return true
			end
		end
		return false
	end

	it("HT1: constants match the contract", function()
		assert.are.equal(18, L.DURATION)
		assert.are.equal(2, L.MAX)
		assert.are.equal(1, L.DEDUPE)

		local keys = {}
		for id in pairs(L.SPELLS) do
			keys[#keys + 1] = id
		end
		table.sort(keys)
		assert.are.same({ 1293241, 1293525, 1293526, 1293527, 1312639 }, keys)
	end)

	it("HT2: IsHawkSpell is true for the 5 spell ids and false otherwise", function()
		assert.is_true(L.IsHawkSpell(1293241))
		assert.is_true(L.IsHawkSpell(1293525))
		assert.is_true(L.IsHawkSpell(1293526))
		assert.is_true(L.IsHawkSpell(1293527))
		assert.is_true(L.IsHawkSpell(1312639))

		assert.is_false(L.IsHawkSpell(75))
		assert.is_false(L.IsHawkSpell(nil))
		assert.is_false(L.IsHawkSpell("1293241"))
		assert.is_false(L.IsHawkSpell({}))
	end)

	it("HT3: Add on an empty list fills slot 1", function()
		local hawks = L.Add({}, 1293241, 100)
		assert.are.same({ { slot = 1, spellID = 1293241, start = 100, expires = 118 } }, hawks)
	end)

	it("HT4: Add with slot 1 taken fills slot 2", function()
		local hawks = L.Add({}, 1293241, 100)
		hawks = L.Add(hawks, 1293525, 106)

		assert.are.equal(2, #hawks)
		assert.are.same({ 1, 2 }, { hawks[1].slot, hawks[2].slot })
		assert.are.same({ slot = 2, spellID = 1293525, start = 106, expires = 124 }, hawks[2])
	end)

	it("HT5: Add with both slots full replaces the smallest-expires hawk", function()
		local hawks = L.Add({}, 1293241, 100)
		hawks = L.Add(hawks, 1293525, 106)
		hawks = L.Add(hawks, 1293525, 112)

		assert.are.equal(2, #hawks)
		assert.are.same({ slot = 1, spellID = 1293525, start = 112, expires = 130 }, hawks[1])
		assert.are.equal(124, hawks[2].expires)
	end)

	it("HT6: Add with both slots full and a tied expires replaces the lower slot", function()
		local hawks = L.Add({
			{ slot = 2, spellID = 1293241, start = 95, expires = 120 },
			{ slot = 1, spellID = 1293241, start = 95, expires = 120 },
		}, 1293241, 110)

		assert.are.same({ 1, 2 }, { hawks[1].slot, hawks[2].slot })
		assert.are.same({ slot = 1, spellID = 1293241, start = 110, expires = 128 }, hawks[1])
	end)

	it("HT7: Add fills a free slot 1 ahead of an occupied slot 2", function()
		local hawks = L.Add({ { slot = 2, spellID = 1293241, start = 100, expires = 118 } }, 1293241, 105)

		assert.are.same({ 1, 2 }, { hawks[1].slot, hawks[2].slot })
		assert.are.equal(123, hawks[1].expires)
	end)

	it("HT8: Add prunes an expired hawk before filling its slot", function()
		local hawks = L.Add({
			{ slot = 1, spellID = 1293241, start = 100, expires = 118 },
			{ slot = 2, spellID = 1293241, start = 106, expires = 124 },
		}, 1293241, 118)

		assert.are.equal(2, #hawks)
		assert.are.same({ slot = 1, spellID = 1293241, start = 118, expires = 136 }, hawks[1])
	end)

	it("HT9: Add de-duplicates strictly within DEDUPE seconds", function()
		local hawks = L.Add({}, 1293241, 100)

		local deduped = L.Add(hawks, 1293241, 100.5)
		assert.are.equal(1, #deduped)

		local notDeduped = L.Add(hawks, 1293241, 101)
		assert.are.equal(2, #notDeduped)
	end)

	it("HT10: Add and Prune never mutate their inputs", function()
		local hawks = {
			{ slot = 1, spellID = 1293241, start = 100, expires = 118 },
			{ slot = 2, spellID = 1293525, start = 106, expires = 124 },
		}
		local copy = {
			{ slot = 1, spellID = 1293241, start = 100, expires = 118 },
			{ slot = 2, spellID = 1293525, start = 106, expires = 124 },
		}

		local added = L.Add(hawks, 1293241, 112)
		assert.are.same(copy, hawks)
		assert.is_false(rawequal(added, hawks))
		for _, hawk in ipairs(added) do
			assert.is_false(anyRawEqual(hawk, hawks))
		end

		local pruned = L.Prune(hawks, 112)
		assert.are.same(copy, hawks)
		assert.is_false(rawequal(pruned, hawks))
		for _, hawk in ipairs(pruned) do
			assert.is_false(anyRawEqual(hawk, hawks))
		end
	end)

	it("HT11: Prune keeps only unexpired hawks in input order", function()
		local pruned = L.Prune({
			{ slot = 1, spellID = 1293241, start = 92, expires = 110 },
			{ slot = 2, spellID = 1293241, start = 93, expires = 111 },
		}, 110)
		assert.are.same({ { slot = 2, spellID = 1293241, start = 93, expires = 111 } }, pruned)

		assert.are.same({}, L.Prune({}, 0))
	end)

	it("HT12: Remaining is clamped at zero", function()
		assert.are.equal(8, L.Remaining({ expires = 118 }, 110))
		assert.are.equal(0, L.Remaining({ expires = 118 }, 120))
	end)

	it("HT13: Format renders one decimal place", function()
		assert.are.equal("12.0", L.Format(12))
		assert.are.equal("5.0", L.Format(5.04))
		assert.are.equal("0.0", L.Format(0))
	end)

	it("HT14: Preview returns two fixed hawks for the mover overlay", function()
		local preview = L.Preview(100)

		assert.are.same({ 1, 2 }, { preview[1].slot, preview[2].slot })
		assert.are.equal(12, L.Remaining(preview[1], 100))
		assert.are.equal(6, L.Remaining(preview[2], 100))
		for _, hawk in ipairs(preview) do
			assert.are.equal(hawk.expires - L.DURATION, hawk.start)
			assert.is_true(L.IsHawkSpell(hawk.spellID))
		end
	end)

	it("HT15: BarOffset stacks downward by default and upward when growUp", function()
		assert.are.equal(0, L.BarOffset(1, 16, 2, false))
		assert.are.equal(-18, L.BarOffset(2, 16, 2, false))
		assert.are.equal(0, L.BarOffset(1, 16, 2, true))
		assert.are.equal(18, L.BarOffset(2, 16, 2, true))
	end)
end)
