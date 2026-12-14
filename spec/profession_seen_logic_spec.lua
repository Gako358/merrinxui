describe("ProfessionSeenLogic", function()
	local L
	local Data

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionSeenLogic.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/ProfessionData/RecipeSeen.lua"))("MerrinxUI", ns)
		L = ns.ProfessionSeenLogic
		Data = ns
	end)

	it("ships recipe source and cost data", function()
		local seenCount, costCount = 0, 0
		for _ in pairs(Data.ProfessionRecipeSeenData) do
			seenCount = seenCount + 1
		end
		for _ in pairs(Data.ProfessionRecipeCostData) do
			costCount = costCount + 1
		end
		assert.is_true(seenCount > 0)
		assert.is_true(costCount > 0)
	end)

	it("Remember adds a row, updates the zone for the same name, and sets at", function()
		local store = {}
		assert.is_true(L.Remember(store, 100, "v", "Alice", "Zone A", 10))
		assert.are.same({ { "Alice", "Zone A" } }, store[100].v)
		assert.are.equal(10, store[100].at)

		assert.is_true(L.Remember(store, 100, "v", "Alice", "Zone B", 20))
		assert.are.equal(1, #store[100].v)
		assert.are.same({ { "Alice", "Zone B" } }, store[100].v)
		assert.are.equal(20, store[100].at)
	end)

	it("Remember ignores a 7th distinct name and rejects an empty/nil who", function()
		local store = {}
		for i = 1, 6 do
			L.Remember(store, 100, "v", "Name" .. i, "Zone", 1)
		end
		assert.are.equal(6, #store[100].v)

		assert.is_false(L.Remember(store, 100, "v", "Seventh", "Zone", 2))
		assert.are.equal(6, #store[100].v)

		assert.is_false(L.Remember(store, 100, "v", nil, "Zone", 3))
		assert.is_false(L.Remember(store, 100, "v", "", "Zone", 3))
	end)

	it("Merge orders Trainer, Vendor, Drop, own before shipped, and dedups by name", function()
		local own = {
			t = { { "Trainer A", "Zone" } },
			v = { { "Vendor A", "" } },
		}
		local shipped = {
			t = { { "Trainer A", "Other Zone" }, { "Trainer B", "Zone" } },
			d = { { "Drop A", "Zone D" } },
		}
		assert.are.same({
			{ "Trainer", { "Trainer A (Zone)", "Trainer B (Zone)" } },
			{ "Vendor", { "Vendor A" } },
			{ "Drop", { "Drop A (Zone D)" } },
		}, L.Merge(own, shipped))
	end)

	it("Merge returns nil when there is nothing known and caps each kind at 6", function()
		assert.is_nil(L.Merge(nil, nil))
		assert.is_nil(L.Merge({}, nil))

		local shipped = { t = {} }
		for i = 1, 8 do
			shipped.t[i] = { "Trainer" .. i, "Zone" }
		end
		local merged = L.Merge(nil, shipped)
		assert.are.equal(6, #merged[1][2])
	end)

	it("CostOf prefers the player's own cost over the shipped one", function()
		local own = { [42] = { name = "Merchant's Favor", icon = 1, amount = 10 } }
		local shipped = {
			[42] = { name = "Merchant's Favor", icon = 1, amount = 240 },
			[99] = { name = "X", icon = 2, amount = 5 },
		}
		assert.are.same({ name = "Merchant's Favor", icon = 1, amount = 10 }, L.CostOf(own, shipped, 42))
		assert.are.same({ name = "X", icon = 2, amount = 5 }, L.CostOf(own, shipped, 99))
		assert.is_nil(L.CostOf(own, shipped, 1))
	end)

	it("CostOf reads a real shipped spellID from the full shipped table, and own still wins", function()
		local spellID = 1213622
		local shippedEntry = Data.ProfessionRecipeCostData[spellID]
		assert.are.same(shippedEntry, L.CostOf(nil, Data.ProfessionRecipeCostData, spellID))

		local own = { [spellID] = { name = "Merchant's Favor", icon = 135725, amount = 10 } }
		assert.are.same(own[spellID], L.CostOf(own, Data.ProfessionRecipeCostData, spellID))
	end)

	it("NpcIDFromGUID reads the 6th field of Creature/Vehicle GUIDs only", function()
		assert.are.equal(4512, L.NpcIDFromGUID("Creature-0-1-2-3-4512-000"))
		assert.is_nil(L.NpcIDFromGUID("Player-1-2"))
		assert.is_nil(L.NpcIDFromGUID(nil))
	end)

	it("BuildIndexes reads item and name indexes from a library", function()
		local lib = {
			GetRecipeItems = function()
				return { [2329] = 5000 }
			end,
			GetProfessions = function()
				return { 171 }
			end,
			GetRecipes = function(_, profID)
				if profID == 171 then
					return { [2329] = { name = "Elixir of Minor Strength" } }
				end
			end,
		}
		local byItem, byName, isRecipe = L.BuildIndexes(lib)
		assert.are.equal(2329, byItem[5000])
		assert.are.equal(2329, byName["elixir of minor strength"])
		assert.is_true(isRecipe[2329])
	end)

	it("BuildIndexes tolerates a missing library", function()
		local byItem, byName, isRecipe = L.BuildIndexes(nil)
		assert.are.same({}, byItem)
		assert.are.same({}, byName)
		assert.are.same({}, isRecipe)
	end)

	it("NamesOf lists up to max names and counts the rest via list.total", function()
		local list = { { name = "A" }, { name = "B" }, { name = "C" }, total = 951 }
		assert.are.equal("A, B, C and 948 more", L.NamesOf(list, 3))
		assert.are.equal("unknown", L.NamesOf({}, 3))
	end)

	it("SourceLines returns only the auto-taught line", function()
		assert.are.same(
			{ { "Learned with the profession (free, nothing to find).", "text" } },
			L.SourceLines(nil, nil, { autoTaught = true })
		)
	end)

	it("SourceLines lists the player's own sightings first", function()
		local seen = { { "Vendor", { "Kulwia (Stonetalon Mountains)" } } }
		assert.are.same({
			{ "Seen in WoW Forever:", "good" },
			{ "Sold by: Kulwia (Stonetalon Mountains)", "text" },
		}, L.SourceLines(seen, nil, {}))
	end)

	it("SourceLines adds a Classic data heading before lib lines when borrowed", function()
		local seen = { { "Trainer", { "Rogvar" } } }
		local sources = { vendor = { { name = "A Vendor" } } }
		assert.are.same({
			{ "Seen in WoW Forever:", "good" },
			{ "Trainer: Rogvar", "text" },
			{ "Classic data (may differ):", "dim" },
			{ "Sold by a vendor: A Vendor", "dim" },
		}, L.SourceLines(seen, sources, { borrowed = true }))
	end)

	it("SourceLines colors lib-only sources text when not borrowed", function()
		local sources = { vendor = { { name = "A Vendor" } } }
		assert.are.same({ { "Sold by a vendor: A Vendor", "text" } }, L.SourceLines(nil, sources, {}))
	end)

	it("SourceLines collapses a trainer list of 8+ into 'any trainer'", function()
		local sources = { trainer = { { name = "A" }, { name = "B" }, { name = "C" }, total = 29 } }
		assert.are.same({ { "Trainer: any trainer of this profession", "text" } }, L.SourceLines(nil, sources, {}))
	end)

	it("SourceLines reports quest and container sources", function()
		assert.are.same({ { "Quest: A Quest", "text" } }, L.SourceLines(nil, { quest = { { name = "A Quest" } } }, {}))
		assert.are.same(
			{ { "Found in a container (chest or lockbox)", "text" } },
			L.SourceLines(nil, { container = true }, {})
		)
	end)

	it("SourceLines collapses world-wide drops and names fewer ones", function()
		assert.are.same(
			{ { "World drop: can drop from 951 kinds of mobs", "text" } },
			L.SourceLines(nil, { drop = { { name = "X" }, total = 951 } }, {})
		)
		assert.are.same(
			{ { "Dropped by: Young Fleshripper", "text" } },
			L.SourceLines(nil, { drop = { { name = "Young Fleshripper" } } }, {})
		)
	end)

	it("SourceLines adds a trailing Classic-data note when borrowed and unseen", function()
		local sources = { vendor = { { name = "A Vendor" } } }
		assert.are.same({
			{ "Sold by a vendor: A Vendor", "dim" },
			{ "From Classic data, not yet confirmed in WoW Forever.", "dim" },
		}, L.SourceLines(nil, sources, { borrowed = true }))
	end)

	it("SourceLines reports nothing recorded when there is no data at all", function()
		assert.are.same({
			{ "Not recorded yet. MerrinxUI notes it when you meet it", "dim" },
			{ "in WoW Forever (vendor, trainer or loot).", "dim" },
		}, L.SourceLines(nil, nil, {}))
	end)
end)
