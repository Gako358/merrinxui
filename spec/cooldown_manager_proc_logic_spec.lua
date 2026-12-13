describe("CooldownManagerProcLogic", function()
	local ns
	local PL

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/CooldownManagerLogic.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/CooldownManagerProcLogic.lua"))("MerrinxUI", ns)
		PL = ns.CooldownManagerProcLogic
	end)

	it("ships the PROCS catalogue verbatim", function()
		assert.are.same({
			{ key = "crusader", enchant = 1900, buffIds = { 20007 } },
			{ key = "revelation", enchant = 8217, buffIds = { 1248808, 1323377, 1323392, 1323400, 1323410, 1323419 } },
			{ key = "insight", enchant = 8216, buffIds = { 1248758 } },
			{ key = "omenOfClarity", class = "DRUID", talents = { 16864 }, buffIds = { 16870 } },
			{ key = "elementalFocus", class = "SHAMAN", talents = { 16164 }, buffIds = { 16246 } },
			{
				key = "arcaneConcentration",
				class = "MAGE",
				talents = { 11213, 12574, 12575, 12576, 12577 },
				buffIds = { 12536 },
			},
			{ key = "nightfall", class = "WARLOCK", talents = { 18094, 18095 }, buffIds = { 17941 } },
		}, PL.PROCS)
	end)

	describe("BuffIds", function()
		it("returns a sorted unique array of every buff id", function()
			assert.are.same({
				12536,
				16246,
				16870,
				17941,
				20007,
				1248758,
				1248808,
				1323377,
				1323392,
				1323400,
				1323410,
				1323419,
			}, PL.BuffIds(PL.PROCS))
		end)
	end)

	describe("EnchantId", function()
		it("parses the permanent enchant id from an item link", function()
			assert.are.equal(1900, PL.EnchantId("|cff1eff00|Hitem:12784:1900:0:0:0:0:0:0:60|h[Arcanite Reaper]|h|r"))
		end)

		it("returns nil for empty, zero, missing or malformed enchant fields", function()
			assert.is_nil(PL.EnchantId("item:12784::"))
			assert.is_nil(PL.EnchantId("item:12784:0:"))
			assert.is_nil(PL.EnchantId(nil))
			assert.is_nil(PL.EnchantId("x"))
		end)
	end)

	describe("Detect", function()
		it("matches an enchant-based proc from a set of known enchant ids", function()
			assert.are.same(
				{ "crusader" },
				PL.Detect(PL.PROCS, "WARRIOR", { [1900] = true }, function()
					return false
				end)
			)
		end)

		it("matches a talent-based proc only for the proc's own class", function()
			local isKnown = function(id)
				return id == 16864
			end
			assert.are.same({ "omenOfClarity" }, PL.Detect(PL.PROCS, "DRUID", {}, isKnown))
			assert.are.same({}, PL.Detect(PL.PROCS, "SHAMAN", {}, isKnown))
		end)

		it("matches mage and warlock talent procs by any known talent rank", function()
			assert.are.same(
				{ "arcaneConcentration" },
				PL.Detect(PL.PROCS, "MAGE", {}, function(id)
					return id == 12576
				end)
			)
			assert.are.same(
				{ "nightfall" },
				PL.Detect(PL.PROCS, "WARLOCK", {}, function(id)
					return id == 18095
				end)
			)
		end)
	end)

	describe("Match", function()
		local families

		before_each(function()
			families = { nameById = { [16870] = "clearcasting", [16246] = "clearcasting", [12536] = "clearcasting" } }
		end)

		it("returns every proc sharing a Clearcasting buff family", function()
			assert.are.same(
				{ "omenOfClarity", "elementalFocus", "arcaneConcentration" },
				PL.Match({ type = "buff", id = 16870 }, PL.PROCS, families)
			)
		end)

		it("returns an empty array for a non-proc entry", function()
			assert.are.same({}, PL.Match({ type = "buff", id = 999999, name = "Nothing" }, PL.PROCS, families))
		end)
	end)

	describe("Sync", function()
		local state, bars, families, nameOf

		before_each(function()
			state = {}
			bars = { buffs = { kind = "buff" } }
			families = { nameById = { [20007] = "holy strength" } }
			nameOf = function(id)
				if id == 20007 then
					return "Holy Strength"
				end
				return nil
			end
		end)

		it("adds a resolvable proc as a buff entry and returns it", function()
			local added = PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, nameOf)
			assert.are.same({ { type = "buff", id = 20007, name = "Holy Strength" } }, added)
			assert.are.same({ { type = "buff", id = 20007, name = "Holy Strength" } }, state.lists.buffs)
		end)

		it("does not duplicate an already-synced proc on a second call", function()
			PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, nameOf)
			local added = PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, nameOf)
			assert.are.same({}, added)
		end)

		it("skips a proc already present on any buff-kind bar", function()
			bars.custom1 = { kind = "buff" }
			state.lists = { custom1 = { { type = "buff", name = "Holy Strength" } } }
			local added = PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, nameOf)
			assert.are.same({}, added)
		end)

		it("skips a dismissed proc", function()
			state.dismissedProcs = { crusader = true }
			local added = PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, nameOf)
			assert.are.same({}, added)
		end)

		it("skips an unresolvable proc", function()
			local added = PL.Sync(state, bars, PL.PROCS, { "crusader" }, families, function()
				return nil
			end)
			assert.are.same({}, added)
		end)
	end)

	describe("Dismiss", function()
		it("dismisses every matching proc key and returns them", function()
			local families =
				{ nameById = { [16870] = "clearcasting", [16246] = "clearcasting", [12536] = "clearcasting" } }
			local state = {}
			local keys = PL.Dismiss(state, { type = "buff", id = 16870 }, PL.PROCS, families)
			assert.are.same({ "omenOfClarity", "elementalFocus", "arcaneConcentration" }, keys)
			assert.is_true(state.dismissedProcs.omenOfClarity)
			assert.is_true(state.dismissedProcs.elementalFocus)
			assert.is_true(state.dismissedProcs.arcaneConcentration)
		end)

		it("returns an empty array for a non-proc entry", function()
			local state = {}
			assert.are.same({}, PL.Dismiss(state, { type = "buff", id = 1, name = "Nothing" }, PL.PROCS, {}))
		end)
	end)

	describe("ClearDismissed", function()
		it("resets dismissedProcs to an empty table", function()
			local state = { dismissedProcs = { crusader = true } }
			PL.ClearDismissed(state)
			assert.are.same({}, state.dismissedProcs)
		end)
	end)
end)
