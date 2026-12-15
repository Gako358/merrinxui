describe("BlessingsLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/BlessingsLogic.lua"))("MerrinxUI", ns)
		L = ns.BlessingsLogic
	end)

	it("Highest returns the rank and id of the highest known single, or nil when none are known", function()
		local known = function(id)
			return id == 19740 or id == 19834
		end
		assert.are.same({ 2, 19834 }, { L.Highest(L.BLESSINGS[2].single, known) })
		assert.are.same({ nil, nil }, { L.Highest(L.BLESSINGS[2].single, function()
			return false
		end) })
	end)

	it("Known lists only bids with a known single, in L.ORDER order", function()
		local known = function(id)
			return id == 19740 or id == 20217
		end
		assert.are.same({ 2, 3 }, L.Known(known))
	end)

	it("Ranks never contains key 4", function()
		local ranks = L.Ranks(function()
			return true
		end)
		assert.is_nil(ranks[4])
		assert.are.same({ rank = 7, talent = 0 }, ranks[2])
	end)

	it("Spells without greater usable has no greater field", function()
		local spells = L.Spells(function()
			return true
		end, false)
		for _, bid in ipairs(L.ORDER) do
			assert.is_nil(spells[bid].greater)
		end
	end)

	it("Spells with greater usable picks the highest known greater rank", function()
		local known = function(id)
			return id == 25782 or id == 25916
		end
		local spells = L.Spells(known, true)
		assert.are.equal(25916, spells[2].greater)
	end)

	it("Wanted follows assignments unless overridden, and 0 means never buff", function()
		local member = { key = "A", class = "WARRIOR" }
		assert.are.same({ 2, false }, { L.Wanted(member, { WARRIOR = 2 }, {}) })
		assert.are.same({ 2, false }, { L.Wanted(member, { WARRIOR = 2 }, { A = 2 }) })
		assert.are.same({ 3, true }, { L.Wanted(member, { WARRIOR = 2 }, { A = 3 }) })
		assert.are.same({ 0, true }, { L.Wanted(member, { WARRIOR = 2 }, { A = 0 }) })
	end)

	it("picks the solo player when nothing is in the way", function()
		local members = { { unit = "player", key = "player", class = "PALADIN", inRange = true, remaining = {} } }
		local spells = { [2] = { single = 25291 } }
		local opts = { assignments = { PALADIN = 2 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same(
			{ unit = "player", spellID = 25291, bid = 2, greater = false, count = 1 },
			L.Pick(members, opts)
		)
	end)

	it("threshold decides neediness", function()
		local spells = { [2] = { single = 25291 } }
		local function pick(remaining)
			local members = {
				{ unit = "player", key = "player", class = "PALADIN", inRange = true, remaining = { [2] = remaining } },
			}
			local opts = { assignments = { PALADIN = 2 }, overrides = {}, spells = spells, threshold = 300 }
			return L.Pick(members, opts)
		end
		assert.are.same({ unit = "player", spellID = 25291, bid = 2, greater = false, count = 1 }, pick(200))
		assert.is_nil(pick(400))
		assert.is_nil(pick(math.huge))
	end)

	it("Greater pass picks the neediest warrior in range", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = {} },
			{ unit = "raid2", key = "B", class = "WARRIOR", inRange = true, remaining = { [2] = 120 } },
			{ unit = "raid3", key = "C", class = "WARRIOR", inRange = false, remaining = {} },
		}
		local spells = { [2] = { single = 19838, greater = 25916 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 25916, bid = 2, greater = true, count = 3 }, L.Pick(members, opts))
	end)

	it("Greater pass reports out of range when nobody needy is reachable", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = false, remaining = {} },
			{ unit = "raid2", key = "B", class = "WARRIOR", inRange = false, remaining = { [2] = 120 } },
			{ unit = "raid3", key = "C", class = "WARRIOR", inRange = false, remaining = {} },
		}
		local spells = { [2] = { single = 19838, greater = 25916 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same({ outOfRange = true, count = 3 }, L.Pick(members, opts))
	end)

	it("an override reroutes to the single pass", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = { [2] = 3600 } },
			{ unit = "raid2", key = "B", class = "WARRIOR", inRange = true, remaining = { [3] = 10 } },
			{ unit = "raid3", key = "C", class = "WARRIOR", inRange = true, remaining = { [2] = 3600 } },
		}
		local spells = { [2] = { single = 19838, greater = 25916 }, [3] = { single = 20217 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = { B = 3 }, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 20217, bid = 3, greater = false, count = 1 }, L.Pick(members, opts))
	end)

	it("an override equal to the class bid is treated as no override", function()
		local members = { { unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = {} } }
		local spells = { [2] = { single = 19838, greater = 25916 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = { A = 2 }, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 25916, bid = 2, greater = true, count = 1 }, L.Pick(members, opts))
	end)

	it("an override of 0 is never picked", function()
		local members = { { unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = {} } }
		local spells = { [2] = { single = 19838, greater = 25916 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = { A = 0 }, spells = spells, threshold = 300 }
		assert.is_nil(L.Pick(members, opts))
	end)

	it("Greater pass honours L.CLASSES order over neediness", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = { [2] = 100 } },
			{ unit = "raid2", key = "B", class = "PRIEST", inRange = true, remaining = {} },
		}
		local spells = { [1] = { single = 19854, greater = 25918 }, [2] = { single = 19838, greater = 25916 } }
		local opts = { assignments = { WARRIOR = 2, PRIEST = 1 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 25916, bid = 2, greater = true, count = 2 }, L.Pick(members, opts))
	end)

	it("without Greater, a missing member beats one with time left", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = { [2] = 100 } },
			{ unit = "raid2", key = "B", class = "WARRIOR", inRange = true, remaining = {} },
		}
		local spells = { [2] = { single = 19838 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 19838, bid = 2, greater = false, count = 2 }, L.Pick(members, opts))
	end)

	it("without Greater, ties keep member array order", function()
		local members = {
			{ unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = {} },
			{ unit = "raid2", key = "B", class = "WARRIOR", inRange = true, remaining = {} },
		}
		local spells = { [2] = { single = 19838 } }
		local opts = { assignments = { WARRIOR = 2 }, overrides = {}, spells = spells, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 19838, bid = 2, greater = false, count = 2 }, L.Pick(members, opts))
	end)

	it("returns nil when every class assignment is 0", function()
		local members = { { unit = "raid1", key = "A", class = "WARRIOR", inRange = true, remaining = {} } }
		local spells = { [2] = { single = 19838 } }
		local opts = { assignments = { WARRIOR = 0 }, overrides = {}, spells = spells, threshold = 300 }
		assert.is_nil(L.Pick(members, opts))
	end)
end)

describe("BlessingsLogic druid", function()
	local L
	local S, SG

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/BlessingsLogic.lua"))("MerrinxUI", ns)
		L = ns.BlessingsLogic
		S = { mark = 9885, thorns = 9910 }
		SG = { mark = 9885, thorns = 9910, gift = 21850 }
	end)

	it("case 1: DruidSpells picks the highest known of each when gift reagents are stocked", function()
		local isKnown = function()
			return true
		end
		local reagentCount = function(itemID)
			if itemID == 17026 then
				return 1
			end
			return 0
		end
		assert.are.same({ mark = 9885, gift = 21850, thorns = 9910 }, L.DruidSpells(isKnown, true, reagentCount))
	end)

	it("case 2: DruidSpells drops gift when only the lower rank's reagent is in bags", function()
		local isKnown = function()
			return true
		end
		local reagentCount = function(itemID)
			if itemID == 17021 then
				return 1
			end
			return 0
		end
		assert.are.same({ mark = 9885, thorns = 9910 }, L.DruidSpells(isKnown, true, reagentCount))
	end)

	it("case 3: DruidSpells picks the only known rank of each, with no fallback for gift", function()
		local isKnown = function(id)
			return id == 1126 or id == 21849 or id == 467
		end
		local reagentCount = function(itemID)
			if itemID == 17021 then
				return 5
			end
			return 0
		end
		assert.are.same({ mark = 1126, gift = 21849, thorns = 467 }, L.DruidSpells(isKnown, true, reagentCount))
	end)

	it("case 4: DruidSpells has no gift field when useGift is false", function()
		local isKnown = function()
			return true
		end
		local reagentCount = function()
			return 1
		end
		local spells = L.DruidSpells(isKnown, false, reagentCount)
		assert.is_nil(spells.gift)
		assert.are.same({ mark = 9885, thorns = 9910 }, spells)
	end)

	it("case 5: picks the solo player when mark is missing", function()
		local members = { { unit = "player", key = "player", inRange = true, mark = 0 } }
		local opts = { spells = S, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ unit = "player", spellID = 9885, kind = "mark", count = 1 }, L.DruidPick(members, opts))
	end)

	it("case 6: Mark targets the neediest in-range member, out of range ones still count", function()
		local members = {
			{ unit = "raid1", key = "A", inRange = true, mark = 200 },
			{ unit = "raid2", key = "B", inRange = true, mark = 0 },
			{ unit = "raid3", key = "C", inRange = false, mark = 0 },
		}
		local opts = { spells = S, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 9885, kind = "mark", count = 3 }, L.DruidPick(members, opts))
	end)

	it("case 7: never excludes a member from Mark entirely", function()
		local members = { { unit = "raid1", key = "A", inRange = true, mark = 0 } }
		local opts = { spells = S, never = { A = true }, thorns = {}, threshold = 300 }
		assert.is_nil(L.DruidPick(members, opts))
	end)

	it("case 8: Thorns targets an opted-in member when nobody needy is reachable for Mark", function()
		local members = {
			{ unit = "raid1", key = "A", inRange = false, mark = 0 },
			{ unit = "raid2", key = "B", inRange = true, mark = 1000, thorns = 0 },
		}
		local opts = { spells = S, never = {}, thorns = { B = true }, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 9910, kind = "thorns", count = 2 }, L.DruidPick(members, opts))
	end)

	it("case 9: Thorns threshold is capped below a higher Mark threshold", function()
		local members = { { unit = "raid2", key = "B", inRange = true, mark = 1000, thorns = 400 } }
		local opts = { spells = S, never = {}, thorns = { B = true }, threshold = 600 }
		assert.is_nil(L.DruidPick(members, opts))

		members[1].thorns = 250
		assert.are.same({ unit = "raid2", spellID = 9910, kind = "thorns", count = 1 }, L.DruidPick(members, opts))
	end)

	it("case 10: reports out of range when nobody needy is reachable", function()
		local members = { { unit = "raid1", key = "A", inRange = false, mark = 0 } }
		local opts = { spells = S, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ outOfRange = true, count = 1 }, L.DruidPick(members, opts))
	end)

	it("case 11: Gift targets the neediest in-range member of the busiest qualifying subgroup", function()
		local members = {
			{ unit = "raid1", key = "A", subgroup = 1, inRange = true, mark = 0 },
			{ unit = "raid2", key = "B", subgroup = 2, inRange = true, mark = 0 },
			{ unit = "raid3", key = "C", subgroup = 2, inRange = true, mark = 100 },
			{ unit = "raid4", key = "D", subgroup = 2, inRange = false, mark = 0 },
		}
		local opts = { spells = SG, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 21850, kind = "gift", count = 4 }, L.DruidPick(members, opts))
	end)

	it("case 12: Gift skips a subgroup with nobody reachable", function()
		local members = {
			{ unit = "raid1", key = "A", subgroup = 1, inRange = true, mark = 0 },
			{ unit = "raid2", key = "B", subgroup = 2, inRange = false, mark = 0 },
			{ unit = "raid3", key = "C", subgroup = 2, inRange = false, mark = 0 },
		}
		local opts = { spells = SG, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 21850, kind = "gift", count = 3 }, L.DruidPick(members, opts))
	end)

	it("case 13: Gift ties between qualifying subgroups go to the lowest subgroup number", function()
		local members = {
			{ unit = "raid1", key = "A", subgroup = 3, inRange = true, mark = 0 },
			{ unit = "raid2", key = "B", subgroup = 1, inRange = true, mark = 0 },
		}
		local opts = { spells = SG, never = {}, thorns = {}, threshold = 300 }
		assert.are.same({ unit = "raid2", spellID = 21850, kind = "gift", count = 2 }, L.DruidPick(members, opts))
	end)

	it("case 14: Mark wins over an opted-in Thorns member when there is no gift", function()
		local members = {
			{ unit = "raid1", key = "A", inRange = true, mark = 0 },
			{ unit = "raid2", key = "B", inRange = true, mark = 1000, thorns = 0 },
		}
		local opts = { spells = S, never = {}, thorns = { B = true }, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 9885, kind = "mark", count = 2 }, L.DruidPick(members, opts))
	end)

	it("case 15: an unreadable mark of math.huge is never needy", function()
		local members = { { unit = "raid1", key = "A", inRange = true, mark = math.huge } }
		local opts = { spells = S, never = {}, thorns = {}, threshold = 300 }
		assert.is_nil(L.DruidPick(members, opts))
	end)

	it("case 16: Thorns still targets a member that never excludes from Mark", function()
		local members = { { unit = "raid1", key = "A", inRange = true, mark = 0, thorns = 0 } }
		local opts = { spells = S, never = { A = true }, thorns = { A = true }, threshold = 300 }
		assert.are.same({ unit = "raid1", spellID = 9910, kind = "thorns", count = 1 }, L.DruidPick(members, opts))
	end)

	it("case 17: no known spells means nothing is ever needy", function()
		local members = { { unit = "raid1", key = "A", inRange = true, mark = 0, thorns = 0 } }
		local opts = { spells = {}, never = {}, thorns = { A = true }, threshold = 300 }
		assert.is_nil(L.DruidPick(members, opts))
	end)
end)
