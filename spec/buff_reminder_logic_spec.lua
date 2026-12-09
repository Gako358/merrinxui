describe("BuffReminderLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/BuffReminderLogic.lua"))("MerrinxUI", ns)
		L = ns.BuffReminderLogic
	end)

	it("lists Mark of the Wild and Thorns for druids", function()
		local keys = {}
		for _, buff in ipairs(L.ForClass("DRUID")) do
			keys[buff.key] = true
		end
		assert.is_true(keys.mark)
		assert.is_true(keys.thorns)
		assert.are.same({}, L.ForClass("NOPE"))
	end)

	it("gives every buff a unique key and at least one spell", function()
		local seen = {}
		for class, list in pairs(L.BUFFS) do
			for _, buff in ipairs(list) do
				assert.is_nil(seen[buff.key], buff.key)
				seen[buff.key] = class
				assert.is_true(#buff.lines > 0 and #buff.lines[1] > 0, buff.key)
			end
		end
	end)

	it("Known accepts any rank of any line", function()
		local buff = { lines = { { 1, 2 }, { 9 } } }
		assert.is_true(L.Known(buff, function(id)
			return id == 2
		end))
		assert.is_true(L.Known(buff, function(id)
			return id == 9
		end))
		assert.is_false(L.Known(buff, function()
			return false
		end))
	end)

	it("Status reads missing, low and ok", function()
		assert.are.same({ "missing", 0 }, { L.Status(nil, 100, 60) })
		assert.are.same({ "ok", nil }, { L.Status({ duration = 0, expirationTime = 0 }, 100, 60) })
		assert.are.same({ "low", 30 }, { L.Status({ duration = 600, expirationTime = 130 }, 100, 60) })
		assert.are.same({ "ok", 500 }, { L.Status({ duration = 600, expirationTime = 600 }, 100, 60) })
	end)

	it("TrackingStatus returns missing, ok or nil", function()
		assert.are.equal("missing", L.TrackingStatus(nil, { 2580 }))
		assert.are.equal("ok", L.TrackingStatus(2580, { 2580 }))
		assert.are.equal(nil, L.TrackingStatus(nil, {}))
	end)

	it("WeaponStatus returns missing, low and ok", function()
		assert.are.same({ "missing", 0 }, { L.WeaponStatus(false) })
		assert.are.same({ "low", 60 }, { L.WeaponStatus(true, 60000, 180) })
		assert.are.same({ "ok", 600 }, { L.WeaponStatus(true, 600000, 180) })
	end)

	it("Best prefers ok, then the longest remaining time", function()
		assert.are.same({ "ok", nil }, { L.Best({ { "missing", 0 }, { "ok", nil } }) })
		assert.are.same({ "low", 40 }, { L.Best({ { "low", 10 }, { "low", 40 }, { "missing", 0 } }) })
		assert.are.same({ "ok", 900 }, { L.Best({ { "ok", 300 }, { "ok", 900 } }) })
		assert.are.same({ "missing", 0 }, { L.Best({}) })
	end)

	it("FormatTime shows minutes and seconds", function()
		assert.are.equal("2:05", L.FormatTime(125))
		assert.are.equal("45s", L.FormatTime(45.4))
		assert.are.equal("", L.FormatTime(nil))
	end)

	it("Alerts returns keys that just turned missing or low", function()
		local prev = { mark = "ok", thorns = "low", omen = "missing" }
		local cur = { mark = "low", thorns = "missing", omen = "missing", new = "missing", fine = "ok" }
		local alerts = L.Alerts(prev, cur)
		table.sort(alerts)
		assert.are.same({ "mark", "new", "thorns" }, alerts)
	end)

	it("CastLine prefers the preferred line when it is known", function()
		local buff = { lines = { { 1, 2 }, { 5 }, { 9 } } }
		local isKnown = function(id)
			return id == 5 or id == 9
		end
		assert.are.equal(3, L.CastLine(buff, isKnown, 3))
	end)

	it("CastLine falls back to the first known line when the preferred one is unknown", function()
		local buff = { lines = { { 1, 2 }, { 5 }, { 9 } } }
		local isKnown = function(id)
			return id == 5 or id == 9
		end
		assert.are.equal(2, L.CastLine(buff, isKnown, 1))
	end)

	it("CastLine falls back to the first known line when there is no preferred line", function()
		local buff = { lines = { { 1, 2 }, { 5 }, { 9 } } }
		local isKnown = function(id)
			return id == 5 or id == 9
		end
		assert.are.equal(2, L.CastLine(buff, isKnown, nil))
	end)

	it("CastLine falls back to the first known line when the preferred line does not exist", function()
		local buff = { lines = { { 1, 2 }, { 5 }, { 9 } } }
		local isKnown = function(id)
			return id == 5 or id == 9
		end
		assert.are.equal(2, L.CastLine(buff, isKnown, 7))
	end)

	it("CastLine returns nil when nothing is known", function()
		local buff = { lines = { { 1, 2 }, { 5 }, { 9 } } }
		assert.is_nil(L.CastLine(buff, function()
			return false
		end, nil))
	end)

	it("CastLine resolves the druid mark data to its first line", function()
		local buff
		for _, b in ipairs(L.ForClass("DRUID")) do
			if b.key == "mark" then
				buff = b
			end
		end
		assert.is_not_nil(buff)
		local isKnown = function(id)
			return id == 1126 or id == 21849
		end
		assert.are.equal(1, L.CastLine(buff, isKnown, nil))
	end)

	it("UsesMana lists the mana classes", function()
		assert.is_true(L.UsesMana("MAGE"))
		assert.is_true(L.UsesMana("DRUID"))
		assert.is_false(L.UsesMana("WARRIOR"))
		assert.is_false(L.UsesMana("ROGUE"))
	end)

	it("Applies is false only when the buff is manaOnly and the class has no mana", function()
		local manaOnly = { manaOnly = true }
		local any = {}
		assert.is_true(L.Applies(manaOnly, "PRIEST"))
		assert.is_false(L.Applies(manaOnly, "WARRIOR"))
		assert.is_true(L.Applies(any, "WARRIOR"))
	end)

	it("GroupKey joins the kind and key", function()
		assert.are.equal("need:fortitude", L.GroupKey("need", "fortitude"))
		assert.are.equal("give:intellect", L.GroupKey("give", "intellect"))
	end)

	it("GroupEnabled defaults to not groupOff and respects overrides", function()
		local onBuff = { key = "fortitude" }
		local offBuff = { key = "thorns", groupOff = true }
		assert.is_true(L.GroupEnabled({}, onBuff))
		assert.is_false(L.GroupEnabled({}, offBuff))
		assert.is_false(L.GroupEnabled({ fortitude = false }, onBuff))
		assert.is_true(L.GroupEnabled({ thorns = true }, offBuff))

		local divineSpirit
		for _, b in ipairs(L.ForClass("PRIEST")) do
			if b.key == "divineSpirit" then
				divineSpirit = b
			end
		end
		assert.is_not_nil(divineSpirit)
		assert.is_false(L.GroupEnabled({}, divineSpirit))
	end)

	it("GroupBuffs only returns group-flagged buffs, classes sorted, BUFFS order kept", function()
		local result = L.GroupBuffs({ PRIEST = true, DRUID = true })
		local keys = {}
		for _, entry in ipairs(result) do
			keys[#keys + 1] = entry.class .. ":" .. entry.buff.key
		end
		assert.are.same({ "DRUID:mark", "DRUID:thorns", "PRIEST:fortitude", "PRIEST:divineSpirit" }, keys)
	end)

	it("GroupCastLine returns the group line only when any of its ranks is known", function()
		local buff
		for _, b in ipairs(L.ForClass("PRIEST")) do
			if b.key == "fortitude" then
				buff = b
			end
		end
		assert.is_not_nil(buff)
		local knowsGroupLine = function(id)
			return id == 21562
		end
		assert.are.equal(2, L.GroupCastLine(buff, knowsGroupLine))
		assert.is_nil(L.GroupCastLine(buff, function()
			return false
		end))
		assert.is_nil(L.GroupCastLine({ lines = { { 1 } } }, function()
			return true
		end))
	end)

	it("GroupUnits lists raid or party tokens, and none for zero or negative counts", function()
		assert.are.same({ "raid1", "raid2", "raid3" }, L.GroupUnits(true, 3))
		assert.are.same({ "party1", "party2" }, L.GroupUnits(false, 3))
		assert.are.same({}, L.GroupUnits(false, 0))
		assert.are.same({}, L.GroupUnits(true, nil))
	end)

	it("PickTarget returns zero, nil and no names when nobody is missing", function()
		local members = { { unit = "raid1", name = "A", missing = false } }
		assert.are.same({ 0, nil, {} }, { L.PickTarget(members, false) })
	end)

	it("PickTarget without a group cast prefers an in-range missing member", function()
		local members = {
			{ unit = "raid1", name = "A", missing = true, inRange = false },
			{ unit = "raid2", name = "B", missing = true, inRange = true },
		}
		assert.are.same({ 2, "raid2", { "A", "B" } }, { L.PickTarget(members, false) })
	end)

	it("PickTarget with a group cast targets the subgroup with the most missing members", function()
		local members = {
			{ unit = "raid2", name = "A", missing = true, inRange = false, subgroup = 2 },
			{ unit = "raid7", name = "B", missing = true, inRange = true, subgroup = 2 },
			{ unit = "raid1", name = "C", missing = true, inRange = true, subgroup = 1 },
		}
		assert.are.same({ 3, "raid7", { "A", "B", "C" } }, { L.PickTarget(members, true) })
	end)

	it("PickTarget breaks a subgroup tie by the lowest subgroup number", function()
		local members = {
			{ unit = "raid4", name = "A", missing = true, inRange = true, subgroup = 2 },
			{ unit = "raid1", name = "B", missing = true, inRange = true, subgroup = 1 },
		}
		assert.are.same({ 2, "raid1", { "A", "B" } }, { L.PickTarget(members, true) })
	end)
end)
