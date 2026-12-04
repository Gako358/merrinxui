describe("FlightLogic", function()
	local ns

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/FlightLogic.lua"))("MerrinxUI", ns)
	end)

	it("computes path seconds from path data", function()
		local P = {
			[2] = { [4] = 2329, [5] = { 3380, 1500 } },
			[4] = { [5] = 3890 },
		}

		assert.near(77.633, ns.FlightLogic.PathSeconds(P, 2, 4), 0.001)
		assert.near(114.167, ns.FlightLogic.PathSeconds(P, 2, 5), 0.001)
		assert.is_nil(ns.FlightLogic.PathSeconds(P, 9, 9))
	end)

	it("computes route seconds with overhead", function()
		local P = {
			[2] = { [4] = 2329, [5] = { 3380, 1500 } },
			[4] = { [5] = 3890 },
		}

		assert.near(210.30, ns.FlightLogic.RouteSeconds(P, { { 2, 4 }, { 4, 5 } }), 0.01)
	end)

	it("keeps learned times within estimate bounds", function()
		local state = { times = {} }
		local flight = { key = "2>4", est = 100, about = false, raw = 100, dist = 10 }

		ns.FlightLogic.Landed(state, flight, 170)
		assert.is_nil(state.times["2>4"])

		ns.FlightLogic.Landed(state, flight, 110)
		assert.are.equal(110, state.times["2>4"])

		ns.FlightLogic.Landed(state, flight, 90)
		assert.are.equal(100, state.times["2>4"])
	end)

	it("formats mm:ss", function()
		assert.are.equal("2:05", ns.FlightLogic.Format(125))
	end)
end)
