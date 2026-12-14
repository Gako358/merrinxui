describe("ProfessionGatheringLogic", function()
	local ns, L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionGatheringLogic.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/ProfessionData/Gathering.lua"))("MerrinxUI", ns)
		L = ns.ProfessionGatheringLogic
	end)

	it("exposes SKILL_LINES for the four gathering professions", function()
		assert.are.same({ herbalism = 182, mining = 186, skinning = 393, fishing = 356 }, L.SKILL_LINES)
	end)

	describe("SkinningSkill", function()
		it("matches the Classic rule at the worked levels", function()
			assert.are.equal(50, L.SkinningSkill(15))
			assert.are.equal(105, L.SkinningSkill(21))
			assert.are.equal(300, L.SkinningSkill(60))
		end)

		it("returns 1 at or below level 10", function()
			assert.are.equal(1, L.SkinningSkill(10))
			assert.are.equal(1, L.SkinningSkill(1))
		end)

		it("returns nil for a non-number", function()
			assert.is_nil(L.SkinningSkill("15"))
		end)
	end)

	describe("MaxSkinLevel", function()
		it("matches the worked examples", function()
			assert.are.equal(20, L.MaxSkinLevel(100))
			assert.are.equal(60, L.MaxSkinLevel(300))
		end)

		it("returns nil for a non-number", function()
			assert.is_nil(L.MaxSkinLevel(nil))
		end)
	end)

	describe("LeatherFor", function()
		it("steps through the leather tiers at the boundaries", function()
			local id, name = L.LeatherFor(19)
			assert.are.equal(2318, id)
			assert.are.equal("Light Leather", name)

			id, name = L.LeatherFor(29)
			assert.are.equal(2319, id)
			assert.are.equal("Medium Leather", name)

			id, name = L.LeatherFor(63)
			assert.are.equal(8170, id)
			assert.are.equal("Rugged Leather", name)
		end)
	end)

	describe("GatherColor", function()
		it("colors a node by skill against its tiers", function()
			local record = { skillupLevels = { 50, 75, 100, 150 } }
			assert.are.equal("red", L.GatherColor(record, 49))
			assert.are.equal("orange", L.GatherColor(record, 50))
			assert.are.equal("yellow", L.GatherColor(record, 75))
			assert.are.equal("green", L.GatherColor(record, 100))
			assert.are.equal("gray", L.GatherColor(record, 150))
		end)

		it("colors a fishing record white when the skill suffices, red otherwise", function()
			local record = { fishing = true, requiredSkill = 150 }
			assert.are.equal("white", L.GatherColor(record, 150))
			assert.are.equal("red", L.GatherColor(record, 149))
			assert.are.equal("red", L.GatherColor(record, nil))
		end)

		it("falls back to white when there are no tiers to compare", function()
			assert.are.equal("white", L.GatherColor({}, 50))
			assert.are.equal("white", L.GatherColor(nil, 50))
		end)
	end)

	describe("ParseRequires", function()
		it("reads the plain form", function()
			assert.are.equal(85, L.ParseRequires("Requires Herbalism 85"))
		end)

		it("reads the parenthesised form", function()
			assert.are.equal(155, L.ParseRequires("Requires Mining (155)"))
		end)

		it("returns nil for unrelated text", function()
			assert.is_nil(L.ParseRequires("Binds when picked up"))
		end)

		it("returns nil for a non-string", function()
			assert.is_nil(L.ParseRequires(nil))
		end)
	end)

	describe("IsNode", function()
		it("recognises herb and ore names from the shipped data", function()
			assert.is_true(L.IsNode(ns.ProfessionGatheringData, "Peacebloom"))
			assert.is_true(L.IsNode(ns.ProfessionGatheringData, "Copper Vein"))
		end)

		it("rejects a name that is not a node", function()
			assert.is_false(L.IsNode(ns.ProfessionGatheringData, "Not a Node"))
		end)

		it("is false for bad input", function()
			assert.is_false(L.IsNode(nil, "Peacebloom"))
			assert.is_false(L.IsNode(ns.ProfessionGatheringData, nil))
		end)
	end)

	describe("RememberNode", function()
		it("records a new node's skill and zone", function()
			local store = {}
			assert.is_true(L.RememberNode(store, "Peacebloom", 1, "Durotar"))
			assert.are.same({ skill = 1, zones = { "Durotar" } }, store["Peacebloom"])
		end)

		it("keeps the known skill when a later sighting has none", function()
			local store = { Peacebloom = { skill = 1, zones = { "Durotar" } } }
			local changed = L.RememberNode(store, "Peacebloom", nil, "Mulgore")
			assert.is_true(changed)
			assert.are.equal(1, store["Peacebloom"].skill)
			assert.are.same({ "Durotar", "Mulgore" }, store["Peacebloom"].zones)
		end)

		it("does not duplicate a zone and reports no change", function()
			local store = { Peacebloom = { skill = 1, zones = { "Durotar" } } }
			assert.is_false(L.RememberNode(store, "Peacebloom", 1, "Durotar"))
		end)

		it("caps zones at 10", function()
			local zones = {}
			for i = 1, 10 do
				zones[i] = "Zone" .. i
			end
			local store = { Peacebloom = { skill = 1, zones = zones } }
			assert.is_false(L.RememberNode(store, "Peacebloom", nil, "Zone11"))
			assert.are.equal(10, #store["Peacebloom"].zones)
		end)

		it("returns false for bad input", function()
			assert.is_false(L.RememberNode(nil, "Peacebloom", 1, "Durotar"))
			assert.is_false(L.RememberNode({}, "", 1, "Durotar"))
		end)
	end)

	describe("Records", function()
		it("counts herbs 28, mining 28 and skinning 54, matching the ported SlappyUI tables", function()
			assert.are.equal(28, #L.Records(ns.ProfessionGatheringData, "herbalism", nil, {}))
			assert.are.equal(28, #L.Records(ns.ProfessionGatheringData, "mining", nil, {}))
			assert.are.equal(54, #L.Records(ns.ProfessionGatheringData, "skinning", nil, {}))
		end)

		it("learns Mageroyal at herbalism skill 60 but not Briarthorn", function()
			local records = L.Records(ns.ProfessionGatheringData, "herbalism", 60, {})
			local byName = {}
			for _, record in ipairs(records) do
				byName[record.name] = record
			end
			assert.is_true(byName["Mageroyal"].learned)
			assert.is_false(byName["Briarthorn"].learned)
		end)

		it("overrides Mageroyal's requiredSkill and skillupLevels from a seen sighting", function()
			local records = L.Records(ns.ProfessionGatheringData, "herbalism", 60, { Mageroyal = { skill = 55 } })
			local byName = {}
			for _, record in ipairs(records) do
				byName[record.name] = record
			end
			assert.are.equal(55, byName["Mageroyal"].requiredSkill)
			assert.are.same({ 55, 80, 105, 155 }, byName["Mageroyal"].skillupLevels)
		end)

		it("marks every record unlearned when skill is nil", function()
			local records = L.Records(ns.ProfessionGatheringData, "herbalism", nil, {})
			for _, record in ipairs(records) do
				assert.is_false(record.learned)
			end
		end)

		it("ports the smelting bars into the mining list with their own tiers", function()
			local records = L.Records(ns.ProfessionGatheringData, "mining", nil, {})
			local byName = {}
			for _, record in ipairs(records) do
				byName[record.name] = record
			end
			local bar = byName["Smelt Copper Bar"]
			assert.is_not_nil(bar)
			assert.is_true(bar.smelt)
			assert.are.equal(1, bar.requiredSkill)
			assert.are.same({ 1, 25, 47, 70 }, bar.skillupLevels)
			assert.are.same({ { 2770, 1 } }, bar.reagents)
			assert.are.equal("Known from the start.", bar.note)
		end)

		it("gives the low skinning band its combined zones and leather note", function()
			local records = L.Records(ns.ProfessionGatheringData, "skinning", nil, {})
			local low = records[1]
			assert.are.equal("Beasts level 1-10", low.name)
			assert.are.equal(1, low.requiredSkill)
			assert.are.equal(10, low.mobLevel)
			assert.are.equal(2318, low.item)
			assert.are.equal("Light Leather and Ruined Leather Scraps", low.leather)
		end)

		it("falls back to the elite/dungeon note for a skinning level with no mapped zone", function()
			local records = L.Records(ns.ProfessionGatheringData, "skinning", nil, {})
			local byName = {}
			for _, record in ipairs(records) do
				byName[record.name] = record
			end
			local top = byName["Beasts level 63"]
			assert.is_not_nil(top)
			assert.are.equal("Elite and dungeon beasts", top.zones)
			assert.are.equal(315, top.requiredSkill)
			assert.are.equal("Rugged Leather", top.leather)
		end)

		it("splits fishing rows into zone records and appends capital cities", function()
			local records = L.Records(ns.ProfessionGatheringData, "fishing", 75, {})
			local byName = {}
			for _, record in ipairs(records) do
				byName[record.name] = record
			end
			local capitals = byName["Capital cities"]
			assert.is_not_nil(capitals)
			assert.is_true(capitals.fishing)
			assert.are.equal(75, capitals.requiredSkill)
			assert.is_nil(capitals.skillupLevels)
			assert.is_true(capitals.learned)
		end)

		it("returns an empty list for an unknown key", function()
			assert.are.same({}, L.Records(ns.ProfessionGatheringData, "alchemy", nil, {}))
		end)
	end)
end)
