describe("ProfessionCatalogLogic", function()
	local ns, L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionCatalogLogic.lua"))("MerrinxUI", ns)
		L = ns.ProfessionCatalogLogic
	end)

	describe("PROFESSIONS", function()
		it("lists the 12 professions in order", function()
			local keys = {}
			for _, def in ipairs(L.PROFESSIONS) do
				keys[#keys + 1] = def.key
			end
			assert.are.same({
				"alchemy",
				"blacksmithing",
				"enchanting",
				"engineering",
				"leatherworking",
				"tailoring",
				"cooking",
				"firstaid",
				"herbalism",
				"mining",
				"skinning",
				"fishing",
			}, keys)
		end)

		it("gives each entry its skillLine, name, kind, icon and noun", function()
			assert.are.same({
				key = "alchemy",
				skillLine = 171,
				name = "Alchemy",
				kind = "craft",
				icon = "Interface\\Icons\\Trade_Alchemy",
				noun = "recipes",
			}, L.PROFESSIONS[1])
			assert.are.same({
				key = "fishing",
				skillLine = 356,
				name = "Fishing",
				kind = "gather",
				icon = "Interface\\Icons\\Trade_Fishing",
				noun = "zones",
			}, L.PROFESSIONS[12])
		end)
	end)

	describe("ByKey / KeyForSkillLine / KeyForName", function()
		it("looks up by key", function()
			assert.are.equal(171, L.ByKey("alchemy").skillLine)
			assert.is_nil(L.ByKey("nope"))
		end)

		it("looks up the key from a skill line id", function()
			assert.are.equal("firstaid", L.KeyForSkillLine(129))
			assert.is_nil(L.KeyForSkillLine(1))
		end)

		it("looks up the key from a display name, stripping non-letters", function()
			assert.are.equal("firstaid", L.KeyForName("First Aid"))
			assert.are.equal("alchemy", L.KeyForName("alchemy"))
			assert.is_nil(L.KeyForName("Not A Profession"))
			assert.is_nil(L.KeyForName(nil))
		end)
	end)

	describe("CopyReagents", function()
		it("accepts a map form sorted by itemID", function()
			assert.are.same(
				{ { itemID = 765, amount = 1 }, { itemID = 2449, amount = 1 } },
				L.CopyReagents({ [2449] = 1, [765] = 1 })
			)
		end)

		it("accepts row tables with varied field names and positional fallbacks", function()
			assert.are.same(
				{
					{ itemID = 10, amount = 3 },
					{ itemID = 20, amount = 4 },
					{ itemID = 30, amount = 5 },
				},
				L.CopyReagents({
					{ itemId = 10, quantity = 3 },
					{ id = 20, count = 4 },
					{ 30, 5 },
				})
			)
		end)

		it("returns nil for a non-table, empty table or all-invalid rows", function()
			assert.is_nil(L.CopyReagents(nil))
			assert.is_nil(L.CopyReagents({}))
			assert.is_nil(L.CopyReagents({ { itemID = 0, amount = 1 } }))
		end)
	end)

	describe("FromLibrary", function()
		it("builds a record from a GetRecipes entry (borrowed check returns nil)", function()
			local lib = {
				GetRecipes = function(_, skillLine)
					assert.are.equal(171, skillLine)
					return {
						[2329] = {
							name = "Elixir of Minor Strength",
							requiredSkill = 1,
							difficulty = { 1, 28, 55, 95 },
							reagents = { [2449] = 1, [765] = 1 },
							craftedItemId = 2454,
						},
					}
				end,
				IsBorrowed = function()
					return nil
				end,
			}

			local records = L.FromLibrary(lib, 171)
			assert.are.equal(1, #records)
			local record = records[1]
			assert.are.equal(2329, record.id)
			assert.are.equal("Elixir of Minor Strength", record.name)
			assert.is_false(record.learned)
			assert.are.equal(1, record.requiredSkill)
			assert.are.same({ 1, 28, 55, 95 }, record.skillupLevels)
			assert.is_false(record.skillBorrowed)
			assert.are.same({ { itemID = 765, amount = 1 }, { itemID = 2449, amount = 1 } }, record.reagents)
			assert.are.same({ itemID = 2454, min = 1, max = 1 }, record.output)
			assert.is_true(record.offline)
		end)

		it("falls back to GetRecipe when the GetRecipes entry has no name, and skips nameless entries", function()
			local lib = {
				GetRecipes = function()
					return { [100] = true, [200] = {} }
				end,
				GetRecipe = function(_, id)
					if id == 100 then
						return { name = "Fetched" }
					end
					return nil
				end,
			}

			local records = L.FromLibrary(lib, 171)
			assert.are.equal(1, #records)
			assert.are.equal("Fetched", records[1].name)
		end)

		it("returns nil when the library or GetRecipes is missing, or nothing was found", function()
			assert.is_nil(L.FromLibrary(nil, 171))
			assert.is_nil(L.FromLibrary({}, 171))
			assert.is_nil(L.FromLibrary({
				GetRecipes = function()
					return {}
				end,
			}, 171))
		end)

		it("sorts results by name then id", function()
			local lib = {
				GetRecipes = function()
					return {
						[2] = { name = "B" },
						[1] = { name = "B" },
						[3] = { name = "A" },
					}
				end,
			}
			local records = L.FromLibrary(lib, 171)
			assert.are.same({ 3, 1, 2 }, { records[1].id, records[2].id, records[3].id })
		end)
	end)

	describe("Merge", function()
		it("fills gaps from the catalog, marks catalog-only entries missing, and applies liveLearned", function()
			local snapshot = {
				{
					id = 2329,
					name = "Elixir of Minor Strength",
					learned = true,
					output = { itemID = 2454, min = 1, max = 1 },
				},
			}
			local catalog = {
				{
					id = 2329,
					name = "Elixir of Minor Strength",
					learned = false,
					requiredSkill = 1,
					reagents = { { itemID = 765, amount = 1 }, { itemID = 2449, amount = 1 } },
					output = { itemID = 2454, min = 1, max = 1 },
				},
				{ id = 2330, name = "Elixir of Minor Toughness", learned = false, requiredSkill = 15 },
			}

			local merged = L.Merge(snapshot, catalog)
			assert.are.equal(1, merged.learned)
			assert.are.equal(1, merged.missing)

			local byId = {}
			for _, record in ipairs(merged.recipes) do
				byId[record.id] = record
			end
			assert.is_true(byId[2329].learned)
			assert.are.same({ { itemID = 765, amount = 1 }, { itemID = 2449, amount = 1 } }, byId[2329].reagents)
			assert.is_false(byId[2330].learned)

			local merged2 = L.Merge(snapshot, catalog, function(id)
				if id == 2330 then
					return true
				end
				return nil
			end)
			assert.are.equal(2, merged2.learned)

			assert.is_nil(snapshot[1].reagents)
			assert.are.equal(2454, snapshot[1].output.itemID)
		end)

		it("handles nil snapshot and nil catalog", function()
			assert.are.same({ recipes = {}, learned = 0, missing = 0 }, L.Merge(nil, nil))
		end)
	end)

	describe("BuildSnapshot", function()
		it("keeps only learned records, computes counts and skill fields", function()
			local records = {
				{
					id = 1,
					learned = true,
					reagents = { { itemID = 10, amount = 1 } },
					output = { itemID = 99, min = 1, max = 1 },
				},
				{ id = 2, learned = false },
			}
			local info = { skillLevel = 50, maxSkillLevel = 300 }

			local snapshot, changed = L.BuildSnapshot("alchemy", records, info, nil, 1000)
			assert.is_true(changed)
			assert.are.equal(1, #snapshot.recipes)
			assert.are.equal(1, snapshot.learned)
			assert.are.equal(1, snapshot.missing)
			assert.are.equal(50, snapshot.skill)
			assert.are.equal(300, snapshot.maxSkill)
			assert.are.equal(1000, snapshot.capturedAt)
		end)

		it("reports changed=false and returns the same snapshot for an identical rescan", function()
			local records = {
				{
					id = 1,
					learned = true,
					reagents = { { itemID = 10, amount = 1 } },
					output = { itemID = 99, min = 1, max = 1 },
				},
				{ id = 2, learned = false },
			}
			local info = { skillLevel = 50, maxSkillLevel = 300 }

			local snapshot1 = L.BuildSnapshot("alchemy", records, info, nil, 1000)
			local snapshot2, changed2 = L.BuildSnapshot("alchemy", records, info, snapshot1, 2000)
			assert.is_false(changed2)
			assert.are.equal(snapshot1, snapshot2)
		end)

		it("keeps the previous reagents and output when a changed rescan has none", function()
			local records = {
				{
					id = 1,
					learned = true,
					reagents = { { itemID = 10, amount = 1 } },
					output = { itemID = 99, min = 1, max = 1 },
				},
				{ id = 2, learned = false },
			}
			local info = { skillLevel = 50, maxSkillLevel = 300 }
			local previous = L.BuildSnapshot("alchemy", records, info, nil, 1000)

			local rescan = {
				{ id = 1, learned = true },
				{ id = 2, learned = false },
			}
			local changedInfo = { skillLevel = 55, maxSkillLevel = 300 }
			local snapshot, changed = L.BuildSnapshot("alchemy", rescan, changedInfo, previous, 3000)
			assert.is_true(changed)
			assert.are.same({ { itemID = 10, amount = 1 } }, snapshot.recipes[1].reagents)
			assert.are.same({ itemID = 99, min = 1, max = 1 }, snapshot.recipes[1].output)
		end)
	end)
end)
