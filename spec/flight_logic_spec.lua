describe("FlightLogic", function()
	local ns
	local P

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/FlightLogic.lua"))("MerrinxUI", ns)
		P = {
			[2] = { [4] = 2329, [5] = { 3380, 1500 } },
			[4] = { [5] = 3890 },
		}
	end)

	it("computes path seconds from path data", function()
		assert.near(77.633, ns.FlightLogic.PathSeconds(P, 2, 4), 0.001)
		assert.near(114.167, ns.FlightLogic.PathSeconds(P, 2, 5), 0.001)
		assert.is_nil(ns.FlightLogic.PathSeconds(P, 9, 9))
	end)

	it("computes route seconds with overhead", function()
		assert.near(210.30, ns.FlightLogic.RouteSeconds(P, { { 2, 4 }, { 4, 5 } }), 0.01)
	end)

	it("formats mm:ss", function()
		assert.are.equal("2:05", ns.FlightLogic.Format(125))
	end)

	it("builds path and endpoint keys", function()
		assert.are.equal("2>4>5", ns.FlightLogic.PathKey({ 2, 4, 5 }))
		assert.are.equal("2>5", ns.FlightLogic.EndpointKey({ 2, 4, 5 }))
		assert.are.equal("2>Ironforge", ns.FlightLogic.PathKey({ 2, "Ironforge" }))

		assert.is_nil(ns.FlightLogic.PathKey({ 2 }))
		assert.is_nil(ns.FlightLogic.PathKey({ 2, "" }))
		assert.is_nil(ns.FlightLogic.PathKey({ 2, true }))
		assert.is_nil(ns.FlightLogic.PathKey(nil))
	end)

	it("computes seed seconds from node arrays", function()
		assert.near(80.633, ns.FlightLogic.SeedSeconds(P, { 2, 4 }), 0.001)
		assert.near(210.30, ns.FlightLogic.SeedSeconds(P, { 2, 4, 5 }), 0.01)
		assert.is_nil(ns.FlightLogic.SeedSeconds(P, { 2, "X" }))
	end)

	it("computes the median of samples without mutating the input", function()
		local samples = { 130, 100, 110 }
		assert.are.equal(100, ns.FlightLogic.Median({ 100 }))
		assert.are.equal(105, ns.FlightLogic.Median({ 100, 110 }))
		assert.are.equal(110, ns.FlightLogic.Median(samples))
		assert.are.same({ 130, 100, 110 }, samples)

		assert.is_nil(ns.FlightLogic.Median({}))
		assert.is_nil(ns.FlightLogic.Median(nil))
	end)

	it("migrates legacy times idempotently", function()
		local s = { times = { ["2>4"] = 80, ["Stormwind>Ironforge"] = 120, bad = "x" }, factor = 1.1, pace = 0.03 }

		assert.are.equal(2, ns.FlightLogic.Migrate(s))
		assert.are.equal(80, s.legacy["2>4"])
		assert.are.equal(120, s.legacy["Stormwind>Ironforge"])
		assert.is_nil(s.times)
		assert.are.equal(1.1, s.factor)
		assert.are.equal(0.03, s.pace)
		assert.are.equal(2, s.schema)

		assert.are.equal(0, ns.FlightLogic.Migrate(s))
		assert.are.equal(80, s.legacy["2>4"])

		local s2 = { times = { ["2>4"] = 90 }, legacy = { ["2>4"] = 80 } }
		ns.FlightLogic.Migrate(s2)
		assert.are.equal(80, s2.legacy["2>4"])
	end)

	it("estimates with the fallback order path -> legacy -> seed -> distance -> none", function()
		local s = {
			routes = { ["2>4"] = { samples = { 100, 110, 130 } } },
			legacy = { ["2>5"] = 95 },
			factor = 1.1,
			pace = 0.05,
		}

		local est, source = ns.FlightLogic.Estimate(s, "2>4", "2>4", 80, 1000)
		assert.are.equal(110, est)
		assert.are.equal("path", source)

		est, source = ns.FlightLogic.Estimate(s, "2>4>5", "2>5", 210.3, 1000)
		assert.are.equal(95, est)
		assert.are.equal("legacy", source)

		est, source = ns.FlightLogic.Estimate(s, "9>8", "9>8", 100, 1000)
		assert.near(110, est, 0.001)
		assert.are.equal("seed", source)

		est, source = ns.FlightLogic.Estimate(s, "9>8", "9>8", nil, 1000)
		assert.are.equal(50, est)
		assert.are.equal("distance", source)

		est, source = ns.FlightLogic.Estimate(s, "9>8", "9>8", nil, nil)
		assert.is_nil(est)
		assert.is_nil(source)

		est, source = ns.FlightLogic.Estimate({ routes = {}, legacy = {} }, "9>8", "9>8", 100, nil)
		assert.are.equal(100, est)
		assert.are.equal("seed", source)

		local s3 = { routes = { ["2>4"] = { samples = {} } }, legacy = { ["2>4"] = 95 } }
		est, source = ns.FlightLogic.Estimate(s3, "2>4", "2>4", nil, nil)
		assert.are.equal(95, est)
		assert.are.equal("legacy", source)
	end)

	it("lands flights, recording samples and learning factor and pace", function()
		local s = { routes = {}, legacy = { ["2>4"] = 80 } }
		local f =
			{ key = "2>4", endpoint = "2>4", from = "Stormwind", to = "Ironforge", hops = 1, seed = 100, dist = 1000 }

		assert.are.equal("learned", ns.FlightLogic.Land(s, f, 110))
		assert.are.same({ 110 }, s.routes["2>4"].samples)
		assert.are.equal("Stormwind", s.routes["2>4"].from)
		assert.are.equal("Ironforge", s.routes["2>4"].to)
		assert.are.equal(1, s.routes["2>4"].hops)
		assert.near(1.1, s.factor, 0.001)
		assert.near(0.11, s.pace, 0.001)

		assert.are.equal("updated", ns.FlightLogic.Land(s, f, 90))
		assert.are.same({ 110, 90 }, s.routes["2>4"].samples)
		assert.near(1.06, s.factor, 0.001)
		assert.near(0.106, s.pace, 0.001)

		assert.are.equal("updated", ns.FlightLogic.Land(s, f, 300))
		assert.are.same({ 110, 90, 300 }, s.routes["2>4"].samples)
		assert.near(1.06, s.factor, 0.001)
		assert.near(0.1448, s.pace, 0.001)

		assert.are.equal("updated", ns.FlightLogic.Land(s, f, 100))
		assert.are.same({ 90, 300, 100 }, s.routes["2>4"].samples)
		assert.are.equal(100, ns.FlightLogic.Median(s.routes["2>4"].samples))

		assert.are.equal("short", ns.FlightLogic.Land(s, f, 4.9))
		assert.are.same({ 90, 300, 100 }, s.routes["2>4"].samples)

		assert.are.equal(80, s.legacy["2>4"])

		assert.are.equal("early", ns.FlightLogic.Land(s, { key = "2>4", reason = "early" }, 100))
		assert.are.same({ 90, 300, 100 }, s.routes["2>4"].samples)

		local fresh = { routes = {} }
		ns.FlightLogic.Land(fresh, { key = "2>4" }, 100.04)
		assert.are.same({ 100 }, fresh.routes["2>4"].samples)
	end)

	it("forgets everything and reports counts", function()
		local s = {
			routes = { ["2>4"] = { samples = { 100 } } },
			legacy = { ["2>4"] = 80 },
			factor = 1.1,
			pace = 0.05,
		}

		ns.FlightLogic.ForgetAll(s)
		assert.are.same({}, s.routes)
		assert.are.same({}, s.legacy)
		assert.is_nil(s.factor)
		assert.is_nil(s.pace)
		assert.are.equal(2, s.schema)

		s.routes["2>4"] = { samples = { 100 } }
		s.legacy["2>5"] = 90
		local nRoutes, nLegacy = ns.FlightLogic.Counts(s)
		assert.are.equal(1, nRoutes)
		assert.are.equal(1, nLegacy)
	end)

	it("flags, picks and checks freshness", function()
		local f = {}
		ns.FlightLogic.Flag(f, "early")
		ns.FlightLogic.Flag(f, "interrupted")
		assert.are.equal("early", f.reason)

		local choice = ns.FlightLogic.Pick(nil, { slot = 3 }, 100)
		assert.are.equal(100, choice.at)
		assert.is_nil(choice.reason)

		choice = ns.FlightLogic.Pick({ slot = 3, at = 100 }, { slot = 4 }, 105)
		assert.are.equal("double", choice.reason)

		choice = ns.FlightLogic.Pick({ slot = 3, at = 100 }, { slot = 4 }, 111)
		assert.is_nil(choice.reason)

		choice = ns.FlightLogic.Pick({ slot = 3, at = 100 }, { slot = 3 }, 105)
		assert.is_nil(choice.reason)

		choice = ns.FlightLogic.Pick({ slot = 3, at = 100, reason = "double" }, { slot = 3 }, 105)
		assert.are.equal("double", choice.reason)

		assert.is_true(ns.FlightLogic.Fresh({ at = 100 }, 105))
		assert.is_false(ns.FlightLogic.Fresh({ at = 100 }, 110))
		assert.is_false(ns.FlightLogic.Fresh(nil, 1))
	end)

	it("resumes a saved flight under the right conditions", function()
		local sv = { key = "2>4", startedAt = 1000, est = 100, source = "path" }

		local resumed = ns.FlightLogic.Resume(sv, 1030, 500, true, false, true)
		assert.are.equal(sv, resumed)
		assert.are.equal(470, resumed.start)
		assert.is_nil(resumed.reason)

		sv = { key = "2>4", startedAt = 1000, est = 100, source = "path" }
		resumed = ns.FlightLogic.Resume(sv, 1030, 500, true, true, false)
		assert.are.equal("relogged", resumed.reason)

		sv = { key = "2>4", startedAt = 1000, est = 100, source = "path" }
		assert.is_nil(ns.FlightLogic.Resume(sv, 1030, 500, false, false, true))
		assert.is_nil(ns.FlightLogic.Resume(sv, 1030, 500, true, false, false))
		assert.is_nil(ns.FlightLogic.Resume(sv, 4601, 500, true, false, true))
		assert.is_nil(ns.FlightLogic.Resume({ startedAt = 1000 }, 1030, 500, true, false, true))

		sv = { key = "2>4", startedAt = 1000, est = 100, source = "path" }
		resumed = ns.FlightLogic.Resume(sv, 990, 500, true, false, true)
		assert.are.equal(500, resumed.start)
	end)

	it("formats seconds with and without tenths", function()
		assert.are.equal("0:00", ns.FlightLogic.Format(nil))
		assert.are.equal("0:00", ns.FlightLogic.Format(-3))
		assert.are.equal("62:05", ns.FlightLogic.Format(3725))
		assert.are.equal("2:05.3", ns.FlightLogic.Format(125.34, true))
		assert.are.equal("1:00.0", ns.FlightLogic.Format(59.96, true))
	end)

	it("formats a clock and an arrival time", function()
		assert.are.equal("2:32 PM", ns.FlightLogic.ClockText(14, 32, false))
		assert.are.equal("12:05 AM", ns.FlightLogic.ClockText(0, 5, false))
		assert.are.equal("12:00 PM", ns.FlightLogic.ClockText(12, 0, false))
		assert.are.equal("09:07", ns.FlightLogic.ClockText(9, 7, true))

		assert.are.equal("2:32 PM", ns.FlightLogic.ArrivalText(14, 30, 0, 125, false))
		assert.are.equal("00:00", ns.FlightLogic.ArrivalText(23, 59, 30, 45, true))
		assert.are.equal("10:00", ns.FlightLogic.ArrivalText(10, 0, 0, -5, true))
	end)

	it("builds the view table", function()
		local view = ns.FlightLogic.View({ to = "Ironforge", est = 100, source = "path" }, 40, {
			clock = { h = 14, m = 30, s = 0, use24 = false },
		})
		assert.are.same({ title = "Ironforge", time = "1:00", arrival = "2:31 PM", progress = 0.6 }, view)

		view = ns.FlightLogic.View({ to = "X", est = 90, source = "distance" }, 30, { tenths = true })
		assert.are.equal("~1:00.0", view.time)
		assert.is_nil(view.arrival)
		assert.near(0.6667, view.progress, 0.001)

		view = ns.FlightLogic.View({ to = "X" }, 42.4, {})
		assert.are.equal("0:42", view.time)
		assert.are.equal(0, view.progress)
		assert.is_nil(view.arrival)
		assert.is_true(view.unknown)

		view = ns.FlightLogic.View({ est = 100, source = "path" }, 130, {})
		assert.are.equal("Flight", view.title)
		assert.are.equal("0:00", view.time)
		assert.are.equal(0, view.progress)
	end)

	it("formats tooltip and landing text", function()
		assert.are.equal("Flight time: 2:05", ns.FlightLogic.TooltipText(125, "path", 1, true))
		assert.are.equal("Flight time: 2:05 (3 hops)", ns.FlightLogic.TooltipText(125, "seed", 3, true))
		assert.are.equal("Flight time: ~2:05", ns.FlightLogic.TooltipText(125, "distance", 2, false))
		assert.are.equal("Flight time: not flown yet", ns.FlightLogic.TooltipText(nil, nil, 1, true))
		assert.is_nil(ns.FlightLogic.TooltipText(nil, nil, 1, false))

		assert.are.equal(
			"Flight to Ironforge: 2:05 (new route learned)",
			ns.FlightLogic.LandingText("Ironforge", 125, "learned")
		)
		assert.are.equal("Flight: 0:04 (not recorded: under 5 s)", ns.FlightLogic.LandingText(nil, 4, "short"))
	end)

	it("lists route lines sorted ascending", function()
		local store = {
			routes = {
				["2>4"] = { from = "Stormwind", to = "Ironforge", hops = 1, samples = { 100, 110, 130 } },
				["2>4>5"] = { from = "Stormwind", to = "Menethil", hops = 2, samples = { 200 } },
				["7>8"] = { samples = { 65 } },
				["9>9"] = { samples = {} },
			},
		}

		assert.are.same({
			"7>8: 1:05 (1/3)",
			"Stormwind > Ironforge: 1:50 (3/3)",
			"Stormwind > Menethil: 3:20 (1/3), 2 hops",
		}, ns.FlightLogic.RouteLines(store))
	end)
end)
