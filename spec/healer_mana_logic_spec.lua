describe("HealerManaLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/HealerManaLogic.lua"))("MerrinxUI", ns)
		L = ns.HealerManaLogic
	end)

	it("1: Threshold clamps and defaults to 40", function()
		assert.are.equal(40, L.Threshold(nil))
		assert.are.equal(40, L.Threshold("x"))
		assert.are.equal(40, L.Threshold(0 / 0))
		assert.are.equal(1, L.Threshold(0))
		assert.are.equal(100, L.Threshold(150))
		assert.are.equal(40, L.Threshold(39.6))
		assert.are.equal(40, L.Threshold(40))
	end)

	it("2: Units builds raid or party unit lists, capped and guarded", function()
		assert.are.same({ "raid1", "raid2", "raid3" }, L.Units(true, 3))
		local raid45 = L.Units(true, 45)
		assert.are.equal(40, #raid45)
		assert.are.equal("raid40", raid45[40])
		assert.are.same({ "player", "party1", "party2" }, L.Units(false, 3))
		assert.are.same({ "player", "party1", "party2", "party3", "party4" }, L.Units(false, 9))
		assert.are.same({}, L.Units(false, 0))
		assert.are.same({}, L.Units(false, nil))
		assert.are.same({}, L.Units(true, nil))
	end)

	it("3: Visible requires a group and excludes pvp and arena", function()
		assert.is_true(L.Visible(true, "none"))
		assert.is_true(L.Visible(true, "party"))
		assert.is_true(L.Visible(true, "raid"))
		assert.is_false(L.Visible(true, "pvp"))
		assert.is_false(L.Visible(true, "arena"))
		assert.is_false(L.Visible(false, "none"))
		assert.is_false(L.Visible(nil, "none"))
	end)

	it("4: SelectHealers returns the HEALER-role members in input order when any role is present", function()
		local members = {
			{ unit = "raid1", order = 1, role = "TANK", classFile = "WARRIOR" },
			{ unit = "raid2", order = 2, role = "DAMAGER", classFile = "PRIEST" },
			{ unit = "raid3", order = 3, role = "HEALER", classFile = "SHAMAN" },
			{ unit = "raid4", order = 4, role = "HEALER", classFile = "DRUID" },
		}
		local healers, mode = L.SelectHealers(members)
		assert.are.equal("role", mode)
		assert.are.same({ members[3], members[4] }, healers)
		assert.are.equal(members[3], healers[1])
	end)

	it("5: SelectHealers falls back to healing classes when no role is assigned", function()
		local members = {
			{ unit = "u1", order = 1, role = "NONE", classFile = "WARRIOR" },
			{ unit = "u2", order = 2, role = "NONE", classFile = "PRIEST" },
			{ unit = "u3", order = 3, role = nil, classFile = "MAGE" },
			{ unit = "u4", order = 4, role = "NONE", classFile = "PALADIN" },
			{ unit = "u5", order = 5, role = nil, classFile = nil },
		}
		local healers, mode = L.SelectHealers(members)
		assert.are.equal("class", mode)
		assert.are.same({ members[2], members[4] }, healers)
	end)

	it("6: SelectHealers returns an empty list and mode class for no members", function()
		local healers, mode = L.SelectHealers({})
		assert.are.same({}, healers)
		assert.are.equal("class", mode)
	end)

	it("7: Row gives offline precedence over dead", function()
		local row = L.Row({ connected = false, dead = true, name = "Anna" }, nil, 40)
		assert.are.equal("offline", row.status)
		assert.are.equal("Offline", row.text)
	end)

	it("8: Row gives grey Dead text", function()
		local row = L.Row({ connected = true, dead = true }, nil, 40)
		assert.are.equal("dead", row.status)
		assert.are.equal("Dead", row.text)
		assert.are.same(L.GREY, row.color)
		assert.is_false(row.low)
	end)

	it("9: Row gives a grey last-known percent for another unit's shapeshift form", function()
		local row = L.Row({ connected = true, dead = false, token = "RAGE", isPlayer = false }, 55.4, 40)
		assert.are.equal("form", row.status)
		assert.are.equal("55%", row.text)
		assert.are.same(L.GREY, row.color)
		assert.is_false(row.low)
	end)

	it("10: Row shows -- for a form with no last known value", function()
		local row = L.Row({ connected = true, dead = false, token = "RAGE", isPlayer = false }, nil, 40)
		assert.are.equal("--", row.text)
	end)

	it("11: Row reads the player's own druid live even while shapeshifted", function()
		local row = L.Row({ connected = true, dead = false, token = "BEAR", isPlayer = true, pct = 30 }, nil, 40)
		assert.are.equal("ok", row.status)
		assert.is_true(row.low)
		assert.are.same(L.LOW, row.color)
		assert.are.equal("30%", row.text)
	end)

	it("12: Row renders a secret percent with no text or colour", function()
		local row = L.Row({ connected = true, dead = false, secret = true }, nil, 40)
		assert.are.equal("secret", row.status)
		assert.is_nil(row.text)
		assert.is_nil(row.color)
		assert.is_false(row.low)
	end)

	it("13: Row rounds a plain percent and colours it white when not low", function()
		local row = L.Row({ connected = true, dead = false, pct = 73.2 }, nil, 40)
		assert.are.equal("73%", row.text)
		assert.are.same(L.OK, row.color)
	end)

	it("14: Row at 39.6 rounds to 40, equal to the threshold, so it is low", function()
		local row = L.Row({ connected = true, dead = false, pct = 39.6 }, nil, 40)
		assert.are.equal("40%", row.text)
		assert.is_true(row.low)
		assert.are.same(L.LOW, row.color)
	end)

	it("14b: Row at 40.6 rounds to 41, above the threshold, so it is not low", function()
		local row = L.Row({ connected = true, dead = false, pct = 40.6 }, nil, 40)
		assert.are.equal("41%", row.text)
		assert.is_false(row.low)
	end)

	it("15: Row at 39.4 rounds to 39, below the threshold, so it is low and red", function()
		local row = L.Row({ connected = true, dead = false, pct = 39.4 }, nil, 40)
		assert.are.equal("39%", row.text)
		assert.is_true(row.low)
		assert.are.same(L.LOW, row.color)
	end)

	it("16: Row gives unknown -- for a nil percent that is not secret", function()
		local row = L.Row({ connected = true, dead = false }, nil, 40)
		assert.are.equal("unknown", row.status)
		assert.are.equal("--", row.text)
		assert.are.same(L.GREY, row.color)
	end)

	it("17: Row treats a nil token as mana, not a form", function()
		local row = L.Row({ connected = true, dead = false, token = nil, pct = 50 }, nil, 40)
		assert.are.equal("ok", row.status)
	end)

	it("18: Sort orders by lower-cased name, then exact name, then nil names last by order", function()
		local rows = {
			{ name = "bob", order = 10 },
			{ name = "Anna", order = 20 },
			{ name = nil, order = 2 },
			{ name = "anna", order = 30 },
			{ name = nil, order = 1 },
		}
		L.Sort(rows)
		local orders = {}
		for _, r in ipairs(rows) do
			orders[#orders + 1] = r.order
		end
		assert.are.same({ 20, 30, 10, 1, 2 }, orders)
	end)

	it("19: Sort is idempotent", function()
		local rows = {
			{ name = "bob", order = 10 },
			{ name = "Anna", order = 20 },
			{ name = nil, order = 2 },
			{ name = "anna", order = 30 },
			{ name = nil, order = 1 },
		}
		L.Sort(rows)
		local first = {}
		for _, r in ipairs(rows) do
			first[#first + 1] = r.order
		end
		L.Sort(rows)
		local second = {}
		for _, r in ipairs(rows) do
			second[#second + 1] = r.order
		end
		assert.are.same(first, second)
	end)

	it("20: Check fires once per crossing and re-arms with hysteresis", function()
		assert.are.same({ true, false }, { L.Check(38, 40, true) })
		assert.are.same({ false, false }, { L.Check(38, 40, false) })
		assert.are.same({ false, false }, { L.Check(42, 40, false) })
		assert.are.same({ false, false }, { L.Check(45, 40, false) })
		assert.are.same({ false, true }, { L.Check(45.5, 40, false) })
		assert.are.same({ false, true }, { L.Check(nil, 40, true) })
		assert.are.same({ true, false }, { L.Check(40, 40, true) })
		assert.are.same({ false, true }, { L.Check(41, 40, true) })
	end)

	it("20b: Track fires when a healer drops exactly to the threshold", function()
		local flash = {}
		assert.is_false(L.Track(flash, "g0", "Anna", 40, 40, 100, 5))
		assert.is_false(flash.g0.armed)
		assert.is_false(L.Track(flash, "g0", "Anna", 41, 40, 101, 5))
		assert.is_false(flash.g0.armed)
		assert.is_false(L.Track(flash, "g0", "Anna", 46, 40, 102, 5))
		assert.is_true(L.Track(flash, "g0", "Anna", 40, 40, 103, 5))
		assert.are.equal("Anna low mana 40%", flash.g0.text)
	end)

	it("21: Track does not fire on first sighting below the threshold, then fires once re-armed", function()
		local flash = {}
		assert.is_false(L.Track(flash, "g1", "Anna", 38, 40, 100, 5))
		assert.is_false(flash.g1.armed)
		assert.is_false(L.Track(flash, "g1", "Anna", 44, 40, 101, 5))
		assert.is_false(flash.g1.armed)
		assert.is_false(L.Track(flash, "g1", "Anna", 46, 40, 102, 5))
		assert.is_true(flash.g1.armed)
		assert.is_true(L.Track(flash, "g1", "Anna", 35, 40, 103, 5))
		assert.are.equal(108, flash.g1.expires)
		assert.are.equal("Anna low mana 35%", flash.g1.text)
	end)

	it("22: Track does not fire on first sighting above the threshold, then fires on the next crossing", function()
		local flash = {}
		assert.is_false(L.Track(flash, "g2", "Bram", 50, 40, 100, 5))
		assert.is_true(flash.g2.armed)
		assert.is_true(L.Track(flash, "g2", "Bram", 38, 40, 101, 5))
		assert.is_false(flash.g2.armed)
		assert.is_false(L.Track(flash, "g2", "Bram", 30, 40, 102, 5))
	end)

	it("23: Track is a no-op for a nil key or a nil percent", function()
		local flash = {}
		assert.is_false(L.Track(flash, nil, "Anna", 38, 40, 100, 5))
		assert.are.same({}, flash)
		assert.is_false(L.Track(flash, "g3", "Anna", nil, 40, 100, 5))
		assert.are.same({}, flash)
	end)

	it("24: ActiveWarnings returns unexpired texts ordered by expiry", function()
		local flash = {}
		L.Track(flash, "a", "Anna", 50, 40, 90, 5)
		L.Track(flash, "a", "Anna", 38, 40, 100, 5)
		L.Track(flash, "b", "Bram", 50, 40, 92, 5)
		L.Track(flash, "b", "Bram", 30, 40, 102, 5)

		assert.are.same({ "Anna low mana 38%", "Bram low mana 30%" }, L.ActiveWarnings(flash, 104))
		assert.are.same({ "Bram low mana 30%" }, L.ActiveWarnings(flash, 106))
		assert.are.same({}, L.ActiveWarnings(flash, 108))
	end)

	it("25: Tracking is unit-independent, so a reshuffle of the same GUID key does not re-fire it", function()
		local flash = {}
		assert.is_false(L.Track(flash, "guid-1", "Anna", 38, 40, 100, 5))
		assert.is_false(flash["guid-1"].armed)
		local fired = L.Track(flash, "guid-1", "Anna", 35, 40, 105, 5)
		assert.is_false(fired)
		assert.is_false(flash["guid-1"].armed)
	end)

	it("26: Prune removes every key not in the keep set", function()
		local map = { a = 1, b = 2 }
		L.Prune(map, { a = true })
		assert.are.same({ a = 1 }, map)
	end)

	it("27: WarningText falls back to Healer for a nil name", function()
		assert.are.equal("Anna low mana 38%", L.WarningText("Anna", 38))
		assert.are.equal("Healer low mana 38%", L.WarningText(nil, 38))
	end)

	it("28: CurvePoints steps from low to ok half a percent above the threshold", function()
		local pts40 = L.CurvePoints(40)
		assert.are.equal(0, pts40[1].x)
		assert.are.same(L.LOW, pts40[1].color)
		assert.is_true(math.abs(pts40[2].x - 0.405) < 1e-9)
		assert.are.same(L.OK, pts40[2].color)
		assert.is_true(L.CurvePoints(100)[2].x > 1)
	end)

	it("28b: WarningCurvePoints is opaque warning colour up to the threshold and transparent above", function()
		local pts = L.WarningCurvePoints(40)
		local c = L.WARNING_COLOR
		assert.are.equal(0, pts[1].x)
		assert.are.same({ c[1], c[2], c[3], 1 }, pts[1].color)
		assert.are.equal(L.CurvePoints(40)[2].x, pts[2].x)
		assert.are.same({ c[1], c[2], c[3], 0 }, pts[2].color)
	end)

	it("29: ClassColor returns the class colour, or white when unknown or nil", function()
		local colors = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
		local r, g, b = L.ClassColor("WARRIOR", colors)
		assert.are.same({ 0.78, 0.61, 0.43 }, { r, g, b })
		assert.are.same({ 1, 1, 1 }, { L.ClassColor("MAGE", colors) })
		assert.are.same({ 1, 1, 1 }, { L.ClassColor(nil, colors) })
	end)

	it("30: Preview renders five sorted sample healers, and PreviewWarnings tracks Cora's threshold", function()
		local rows = L.Preview(40)
		assert.are.equal(5, #rows)
		local names, byName = {}, {}
		for _, row in ipairs(rows) do
			names[#names + 1] = row.name
			byName[row.name] = row
		end
		assert.are.same({ "Anna", "Bram", "Cora", "Dain", "Elin" }, names)
		assert.is_true(byName.Cora.low)
		assert.are.equal("32%", byName.Cora.text)
		assert.are.equal("55%", byName.Bram.text)
		assert.are.equal("Dead", byName.Dain.text)
		assert.are.equal("Offline", byName.Elin.text)

		assert.are.same({ "Cora low mana 32%" }, L.PreviewWarnings(40))
		assert.are.same({ "Cora low mana 0%" }, L.PreviewWarnings(5))
	end)
end)
