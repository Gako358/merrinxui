describe("CooldownManagerTimerLogic", function()
	local ns
	local TL

	local function keyOf(entry)
		if entry.id then
			return "id:" .. tostring(entry.id)
		end
		return "name:" .. tostring(entry.name)
	end

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/CooldownManagerLogic.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/CooldownManagerTimerLogic.lua"))("MerrinxUI", ns)
		TL = ns.CooldownManagerTimerLogic
	end)

	describe("Match", function()
		it("matches timer entries by id", function()
			local entries = { { type = "timer", id = 12345, duration = 30 } }
			local nameOf = function()
				return nil
			end
			assert.are.same({ 1 }, TL.Match(entries, 12345, nameOf))
		end)

		it("matches timer entries by lowercased resolved name", function()
			local entries = { { type = "timer", name = "Power Word: Shield", duration = 30 } }
			local nameOf = function(id)
				if id == 10901 then
					return "Power Word: Shield"
				end
				return nil
			end
			assert.are.same({ 1 }, TL.Match(entries, 10901, nameOf))
		end)

		it("resolves an id-only entry's name via nameOf before comparing", function()
			local entries = { { type = "timer", id = 999, duration = 30 } }
			local nameOf = function(id)
				if id == 999 then
					return "Renew"
				end
				if id == 10901 then
					return "renew"
				end
				return nil
			end
			assert.are.same({ 1 }, TL.Match(entries, 10901, nameOf))
		end)

		it("ignores spell and buff entries", function()
			local entries = {
				{ type = "spell", id = 12345 },
				{ type = "buff", name = "Power Word: Shield" },
			}
			local nameOf = function()
				return "Power Word: Shield"
			end
			assert.are.same({}, TL.Match(entries, 12345, nameOf))
		end)

		it("returns no matches for an unknown spell", function()
			local entries = { { type = "timer", name = "Power Word: Shield", duration = 30 } }
			local nameOf = function()
				return nil
			end
			assert.are.same({}, TL.Match(entries, 99999, nameOf))
		end)
	end)

	describe("Start", function()
		it("sets and returns the active timer", function()
			local active = {}
			local timer = TL.Start(active, "k1", 100, 30, "tex")
			assert.are.same({ start = 100, duration = 30, texture = "tex" }, timer)
			assert.are.same({ start = 100, duration = 30, texture = "tex" }, active.k1)
		end)

		it("restarting resets the start time", function()
			local active = {}
			TL.Start(active, "k1", 100, 30, "tex")
			TL.Start(active, "k1", 120, 30, "tex")
			assert.are.equal(120, active.k1.start)
		end)
	end)

	describe("Remaining", function()
		it("computes remaining time", function()
			assert.are.equal(20, TL.Remaining({ start = 100, duration = 30 }, 110))
		end)

		it("clamps to zero after expiry", function()
			assert.are.equal(0, TL.Remaining({ start = 100, duration = 30 }, 140))
		end)
	end)

	describe("Visible", function()
		it("returns one visible item while the timer is running", function()
			local active = {}
			local entries = { { type = "timer", id = 12345, duration = 30 } }
			TL.Start(active, keyOf(entries[1]), 100, 30, "tex")

			local visible = TL.Visible(active, entries, 110, keyOf)
			assert.are.equal(1, #visible)
			assert.are.equal("id:12345", visible[1].key)
			assert.are.same(entries[1], visible[1].entry)
			assert.are.equal(100, visible[1].start)
			assert.are.equal(30, visible[1].duration)
			assert.are.equal("tex", visible[1].texture)
			assert.are.equal(20, TL.Remaining(visible[1], 110))
		end)

		it("hides and clears the active timer after expiry", function()
			local active = {}
			local entries = { { type = "timer", id = 12345, duration = 30 } }
			TL.Start(active, keyOf(entries[1]), 100, 30, "tex")

			local visible = TL.Visible(active, entries, 131, keyOf)
			assert.are.same({}, visible)
			assert.is_nil(active["id:12345"])
		end)

		it("preserves list order across multiple entries", function()
			local active = {}
			local entries = {
				{ type = "timer", id = 2, duration = 10 },
				{ type = "timer", id = 1, duration = 10 },
			}
			TL.Start(active, keyOf(entries[1]), 100, 10, "tex2")
			TL.Start(active, keyOf(entries[2]), 100, 10, "tex1")

			local visible = TL.Visible(active, entries, 105, keyOf)
			assert.are.equal(2, #visible)
			assert.are.equal("id:2", visible[1].key)
			assert.are.equal("id:1", visible[2].key)
		end)

		it("prunes active keys with no matching entry", function()
			local active = { ["id:999"] = { start = 100, duration = 30, texture = "tex" } }
			local entries = { { type = "timer", id = 1, duration = 10 } }

			TL.Visible(active, entries, 105, keyOf)
			assert.is_nil(active["id:999"])
		end)
	end)

	describe("NextExpiry", function()
		it("returns the smallest positive remaining time", function()
			local active = {
				k1 = { start = 100, duration = 30 },
				k2 = { start = 100, duration = 10 },
			}
			assert.are.equal(5, TL.NextExpiry(active, 105))
		end)

		it("returns nil when nothing is pending", function()
			local active = { k1 = { start = 100, duration = 10 } }
			assert.is_nil(TL.NextExpiry(active, 120))
		end)
	end)
end)
