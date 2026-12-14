describe("ProfessionBookLogic", function()
	local ns, L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionBookLogic.lua"))("MerrinxUI", ns)
		L = ns.ProfessionBookLogic
	end)

	describe("Filter", function()
		local records

		before_each(function()
			records = {
				{ name = "B", requiredSkill = 50, learned = true },
				{ name = "A", requiredSkill = nil, learned = false },
				{ name = "C", requiredSkill = 10, learned = false },
			}
		end)

		it("keeps only unlearned records, sorted by skill then name, for missing", function()
			local result = L.Filter(records, "missing", "", nil)
			assert.are.same({ "C", "A" }, { result[1].name, result[2].name })
			assert.are.equal(2, #result)
		end)

		it("keeps only learned records for known", function()
			local result = L.Filter(records, "known", "", nil)
			assert.are.equal(1, #result)
			assert.are.equal("B", result[1].name)
		end)

		it("keeps every record for all, sorted by skill (nil last) then name", function()
			local result = L.Filter(records, "all", "", nil)
			assert.are.same({ "C", "B", "A" }, { result[1].name, result[2].name, result[3].name })
		end)

		it("sorts by skill high to low (nil last) for skillDesc", function()
			local result = L.Filter(records, "all", "", nil, "skillDesc")
			assert.are.same({ "B", "C", "A" }, { result[1].name, result[2].name, result[3].name })
		end)

		it("sorts by profit most to least (nil last, then skill) for profit", function()
			records[#records + 1] = { name = "D", requiredSkill = 5, learned = false }
			local profits = { B = -100, C = 300 }
			local result = L.Filter(records, "all", "", nil, "profit", function(r)
				return profits[r.name]
			end)
			assert.are.same({ "C", "B", "D", "A" }, { result[1].name, result[2].name, result[3].name, result[4].name })
		end)

		it("does not error when the search text contains a pattern character", function()
			assert.has_no.errors(function()
				L.Filter(records, "all", "(", function(r)
					return (r.name or ""):lower()
				end)
			end)
		end)
	end)

	describe("SearchText", function()
		it("includes the name, output item name, reagent names and spec", function()
			local record = {
				id = 42,
				name = "Recipe",
				output = { itemID = 100 },
				reagents = { { itemID = 200 }, { itemID = 201 } },
			}
			local names = { [100] = "Output Item", [200] = "Linen Cloth", [201] = "Silk" }
			local specs = { [42] = "Tailor" }
			local text, complete = L.SearchText(record, function(id)
				return names[id]
			end, function(id)
				return specs[id]
			end)
			assert.is_true(complete)
			assert.is_not_nil(text:find("linen cloth", 1, true))
			assert.is_not_nil(text:find("tailor", 1, true))
		end)

		it("is incomplete while an item name has not loaded", function()
			local record = { name = "Recipe", reagents = { { itemID = 200 } } }
			local _, complete = L.SearchText(record, function()
				return nil
			end, nil)
			assert.is_false(complete)
		end)

		it("does not error for a name containing a pattern character", function()
			local record = { name = "(special)" }
			assert.has_no.errors(function()
				L.SearchText(record, nil, nil)
			end)
		end)
	end)

	describe("Filter and SearchText together", function()
		it("matches a record by its reagent name", function()
			local records = {
				{ id = 1, name = "Potion", reagents = { { itemID = 200 } }, learned = false },
				{ id = 2, name = "Other", reagents = {}, learned = false },
			}
			local names = { [200] = "Linen Cloth" }
			local textOf = function(record)
				return (L.SearchText(record, function(id)
					return names[id]
				end, nil))
			end
			local result = L.Filter(records, "all", "linen", textOf)
			assert.are.equal(1, #result)
			assert.are.equal("Potion", result[1].name)
		end)
	end)

	describe("DefaultKey", function()
		local professions = { { key = "alchemy" }, { key = "herbalism" } }

		it("returns the open key when present", function()
			assert.are.equal("herbalism", L.DefaultKey("herbalism", {}, professions))
		end)

		it("returns the first key with a snapshot when nothing is open", function()
			assert.are.equal("herbalism", L.DefaultKey(nil, { herbalism = {} }, professions))
		end)

		it("returns the first profession key otherwise", function()
			assert.are.equal("alchemy", L.DefaultKey(nil, {}, professions))
		end)
	end)
end)
