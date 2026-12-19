describe("TransportLogic", function()
	local T
	local TD

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/TransportLogic.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/QoLData/Transports.lua"))("MerrinxUI", ns)
		T = ns.TransportLogic
		TD = ns.TransportData
	end)

	it("TR1: constants match the contract", function()
		assert.are.equal(40, T.DOCK_RADIUS)
		assert.are.equal(2, T.MOVE_RATE)
		assert.are.equal(0.5, T.REST_RATE)
		assert.are.equal(3, T.MOVE_SAMPLES)
		assert.are.equal(2, T.REST_SAMPLES)
		assert.are.equal(900, T.MAX_TRIP)
		assert.are.equal(120, T.MIN_RTT)
		assert.are.equal(900, T.MAX_RTT)
		assert.are.equal(86400, T.MAX_AGE)
	end)

	it("TR2: FormatClock ceils, clamps at zero and renders m:ss", function()
		assert.are.equal("0:00", T.FormatClock(0))
		assert.are.equal("0:05", T.FormatClock(5))
		assert.are.equal("1:05", T.FormatClock(64.2))
		assert.are.equal("0:00", T.FormatClock(-3))
		assert.are.equal("12:05", T.FormatClock(725))
	end)

	it("TR3: Legs builds the cyclic from/to pairs for a 2-stop route", function()
		local route = { stops = { { name = "A" }, { name = "B" } } }
		assert.are.same({
			{ index = 1, from = 1, to = 2 },
			{ index = 2, from = 2, to = 1 },
		}, T.Legs(route))
	end)

	it("TR4: Legs builds the cyclic from/to pairs for a 3-stop route", function()
		local route = { stops = { { name = "A" }, { name = "B" }, { name = "C" } } }
		assert.are.same({
			{ index = 1, from = 1, to = 2 },
			{ index = 2, from = 2, to = 3 },
			{ index = 3, from = 3, to = 1 },
		}, T.Legs(route))
	end)

	it("TR5: NextDepartureAt rolls the known departure forward by rtt", function()
		local route = { rtt = 300 }
		local learned = { departures = { [1] = 1000 }, rtt = nil }

		assert.are.equal(1000, T.NextDepartureAt(route, learned, 1, 900))
		assert.are.equal(1000, T.NextDepartureAt(route, learned, 1, 1000))
		assert.are.equal(1300, T.NextDepartureAt(route, learned, 1, 1001))
		assert.is_nil(T.NextDepartureAt(route, learned, 1, 1000 + 86401))
	end)

	it("TR6: NextDepartureAt is nil without any known rtt", function()
		local route = { rtt = nil }
		local learned = { departures = { [1] = 1000 }, rtt = nil }
		assert.is_nil(T.NextDepartureAt(route, learned, 1, 1500))
	end)

	it("TR7: NextDepartureAt uses the learned rtt when the route ships none", function()
		local route = { rtt = nil }
		local learned = { departures = { [1] = 1000 }, rtt = 250 }
		assert.are.equal(1250, T.NextDepartureAt(route, learned, 1, 1001))
	end)

	it("TR7b: RoundTrip estimates from every leg's trip plus the dock wait when no rtt is known", function()
		local route = { stops = { { name = "A" }, { name = "B" } } }

		assert.are.equal(330, T.RoundTrip(route, { trips = { [1] = 105, [2] = 105 } }, 60))
		assert.is_nil(T.RoundTrip(route, { trips = { [1] = 105 } }, 60))
		assert.is_nil(T.RoundTrip(route, { trips = { [1] = 1, [2] = 1 } }, 30))
		assert.are.equal(250, T.RoundTrip(route, { trips = { [1] = 105, [2] = 105 }, rtt = 250 }, 60))
		assert.are.equal(300, T.RoundTrip({ rtt = 300, stops = route.stops }, { rtt = 250 }, 60))
	end)

	it("TR7c: NextDepartureAt rolls forward with the trip-based rtt so a passed departure stays known", function()
		local route = { stops = { { name = "A" }, { name = "B" } } }
		local learned = { departures = { [1] = 1000 }, trips = { [1] = 105, [2] = 105 } }

		assert.are.equal(1330, T.NextDepartureAt(route, learned, 1, 1001, 60))
		assert.are.equal(1000 + 330 * 10, T.NextDepartureAt(route, learned, 1, 1000 + 330 * 9 + 1, 60))
	end)

	it("TR8: Step accumulates MOVE_SAMPLES consecutive moving samples into a depart", function()
		local state = { phase = "docked", docks = { { route = 1, stop = 1, distance = 5 } } }
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		assert.is_nil(
			T.Step(
				state,
				{ t = 0, continent = 1, x = 0, y = 0, still = true, blocked = false, docks = state.docks },
				routes
			)
		)
		assert.is_nil(
			T.Step(
				state,
				{ t = 1, continent = 1, x = 0, y = 0, still = true, blocked = false, docks = state.docks },
				routes
			)
		)
		assert.is_nil(
			T.Step(state, { t = 2, continent = 1, x = 5, y = 0, still = true, blocked = false, docks = {} }, routes)
		)
		assert.is_nil(
			T.Step(state, { t = 3, continent = 1, x = 10, y = 0, still = true, blocked = false, docks = {} }, routes)
		)

		local event =
			T.Step(state, { t = 4, continent = 1, x = 15, y = 0, still = true, blocked = false, docks = {} }, routes)
		assert.are.same({ type = "depart", at = 1, legs = { { route = 1, leg = 1 } } }, event)
		assert.are.equal("aboard", state.phase)
	end)

	it("TR9: Step resets the moving streak when still turns false", function()
		local state = { phase = "docked", docks = { { route = 1, stop = 1, distance = 5 } } }
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		T.Step(
			state,
			{ t = 0, continent = 1, x = 0, y = 0, still = true, blocked = false, docks = state.docks },
			routes
		)
		T.Step(state, { t = 1, continent = 1, x = 5, y = 0, still = true, blocked = false, docks = {} }, routes)
		assert.are.equal(1, state.moving)

		T.Step(state, {
			t = 2,
			continent = 1,
			x = 10,
			y = 0,
			still = false,
			blocked = false,
			docks = { { route = 1, stop = 1, distance = 5 } },
		}, routes)
		assert.are.equal(0, state.moving)

		T.Step(state, { t = 3, continent = 1, x = 15, y = 0, still = true, blocked = false, docks = {} }, routes)
		assert.are.equal(1, state.moving)
		assert.are.equal("docked", state.phase)
	end)

	it("TR10: Step aborts to idle when blocked", function()
		local state = {
			phase = "docked",
			docks = { { route = 1, stop = 1, distance = 5 } },
			moving = 2,
			last = { t = 5, x = 20, y = 0, continent = 1 },
		}
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local event =
			T.Step(state, { t = 6, continent = 1, x = 25, y = 0, still = true, blocked = true, docks = {} }, routes)
		assert.are.same({ type = "abort", reason = "blocked" }, event)
		assert.are.equal("idle", state.phase)
		assert.are.equal(0, state.moving)
		assert.is_nil(state.legs)
	end)

	it("TR11: Step stays idle and emits nothing when blocked while already idle", function()
		local state = { phase = "idle" }
		local routes = {}
		local event =
			T.Step(state, { t = 1, continent = 1, x = 0, y = 0, still = false, blocked = true, docks = {} }, routes)
		assert.is_nil(event)
		assert.are.equal("idle", state.phase)
	end)

	it("TR12: Step resolves an arrival after REST_SAMPLES resting samples at the destination dock", function()
		local state = {
			phase = "aboard",
			legs = { { route = 1, leg = 1 } },
			departAt = 0,
			last = { t = 49, x = 490, y = 0, continent = 1 },
		}
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local e50 =
			T.Step(state, { t = 50, continent = 1, x = 500, y = 0, still = true, blocked = false, docks = {} }, routes)
		assert.is_nil(e50)

		local e51 = T.Step(state, {
			t = 51,
			continent = 1,
			x = 500,
			y = 0,
			still = true,
			blocked = false,
			docks = { { route = 1, stop = 2, distance = 3 } },
		}, routes)
		assert.is_nil(e51)

		local e52 = T.Step(state, {
			t = 52,
			continent = 1,
			x = 500,
			y = 0,
			still = true,
			blocked = false,
			docks = { { route = 1, stop = 2, distance = 2 } },
		}, routes)
		assert.are.same({ type = "arrive", at = 50, route = 1, leg = 1, departAt = 0 }, e52)
		assert.are.equal("docked", state.phase)
	end)

	it("TR13: Step resolves an immediate arrival when walking off at the destination dock", function()
		local state = {
			phase = "aboard",
			legs = { { route = 1, leg = 1 } },
			departAt = 0,
			last = { t = 59, x = 500, y = 0, continent = 1 },
		}
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local event = T.Step(state, {
			t = 60,
			continent = 1,
			x = 500,
			y = 0,
			still = false,
			blocked = false,
			docks = { { route = 1, stop = 2, distance = 1 } },
		}, routes)
		assert.are.same({ type = "arrive", at = 60, route = 1, leg = 1, departAt = 0 }, event)
		assert.are.equal("docked", state.phase)
	end)

	it("TR14: Step keeps phase across a continent change without a false rate", function()
		local state = {
			phase = "aboard",
			legs = { { route = 1, leg = 1 } },
			departAt = 0,
			last = { t = 70, x = 100, y = 0, continent = 1 },
		}
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local event = T.Step(
			state,
			{ t = 71, continent = 2, x = 99999, y = 99999, still = true, blocked = false, docks = {} },
			routes
		)
		assert.is_nil(event)
		assert.are.equal("aboard", state.phase)
		assert.are.equal(2, state.last.continent)
	end)

	it("TR15: Step aborts aboard with a timeout after MAX_TRIP seconds", function()
		local state = { phase = "aboard", legs = { { route = 1, leg = 1 } }, departAt = 0 }
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local event = T.Step(
			state,
			{ t = 901, continent = 1, x = nil, y = nil, still = true, blocked = false, docks = {} },
			routes
		)
		assert.are.same({ type = "abort", reason = "timeout" }, event)
		assert.are.equal("idle", state.phase)
	end)

	it("TR16: RecordDeparture learns rtt from a gap inside the valid window", function()
		local route = { rtt = nil }
		local learned = { departures = {}, observed = {}, trips = {} }

		T.RecordDeparture(learned, route, 1, 1000)
		assert.is_nil(learned.rtt)

		T.RecordDeparture(learned, route, 1, 1400)
		assert.are.equal(400, learned.rtt)
		assert.are.equal(1400, learned.departures[1])
		assert.are.equal(1400, learned.observed[1])
	end)

	it("TR17: RecordDeparture ignores gaps outside the rtt window and routes with a shipped rtt", function()
		local tooLong = { departures = {}, observed = {}, trips = {} }
		T.RecordDeparture(tooLong, { rtt = nil }, 1, 1000)
		T.RecordDeparture(tooLong, { rtt = nil }, 1, 1000 + 1000)
		assert.is_nil(tooLong.rtt)

		local tooShort = { departures = {}, observed = {}, trips = {} }
		T.RecordDeparture(tooShort, { rtt = nil }, 1, 1000)
		T.RecordDeparture(tooShort, { rtt = nil }, 1, 1060)
		assert.is_nil(tooShort.rtt)

		local hasData = { departures = {}, observed = {}, trips = {} }
		T.RecordDeparture(hasData, { rtt = 300 }, 1, 1000)
		T.RecordDeparture(hasData, { rtt = 300 }, 1, 1400)
		assert.is_nil(hasData.rtt)
	end)

	it("TR18: RecordDeparture is idempotent for a repeated same departure time", function()
		local route = { rtt = nil }
		local learned = { departures = {}, observed = {}, trips = {} }

		T.RecordDeparture(learned, route, 1, 1000)
		T.RecordDeparture(learned, route, 1, 1000)
		assert.is_nil(learned.rtt)
		assert.are.equal(1000, learned.departures[1])
	end)

	it("TR19: RecordArrival records the trip and the next leg's predicted departure", function()
		local route = { stops = { { name = "A" }, { name = "B" } } }
		local learned = { departures = {}, observed = {}, trips = {} }

		T.RecordArrival(learned, route, 1, 1000, 1300, 60)
		assert.are.equal(300, learned.trips[1])
		assert.are.equal(1360, learned.departures[2])
	end)

	it("TR20: RecordArrival ignores trips longer than MAX_TRIP but still predicts the next departure", function()
		local route = { stops = { { name = "A" }, { name = "B" } } }
		local learned = { departures = {}, observed = {}, trips = {} }

		T.RecordArrival(learned, route, 1, 0, 1000, 60)
		assert.is_nil(learned.trips[1])
		assert.are.equal(1060, learned.departures[2])
	end)

	it("TR21: Apply records a single-candidate departure immediately", function()
		local routes = { { id = 7, stops = { { name = "A" }, { name = "B" } } } }
		local store = { routes = {} }

		T.Apply(store, routes, { type = "depart", at = 1000, legs = { { route = 1, leg = 1 } } }, 60)

		assert.are.equal(1000, store.routes[7].departures[1])
		assert.are.equal(1000, store.routes[7].observed[1])
	end)

	it("TR22: Apply waits for an arrive to resolve a multi-candidate departure", function()
		local routes = { { id = 7, stops = { { name = "A" }, { name = "B" } } } }
		local store = { routes = {} }

		T.Apply(
			store,
			routes,
			{ type = "depart", at = 1000, legs = { { route = 1, leg = 1 }, { route = 1, leg = 2 } } },
			60
		)
		assert.is_nil(store.routes[7])

		T.Apply(store, routes, { type = "arrive", at = 1300, route = 1, leg = 1, departAt = 1000 }, 60)
		assert.are.equal(1000, store.routes[7].departures[1])
		assert.are.equal(300, store.routes[7].trips[1])
		assert.are.equal(1360, store.routes[7].departures[2])
	end)

	it("TR23: StopsWithin sorts ascending by distance and excludes nil distances", function()
		local routes = {
			{ stops = { { name = "A" }, { name = "B" } } },
			{ stops = { { name = "C" }, { name = "D" } } },
		}
		local distances = { [1] = { [1] = 50, [2] = nil }, [2] = { [1] = 10, [2] = 30 } }
		local distanceOf = function(ri, si)
			return distances[ri][si]
		end

		local result = T.StopsWithin(routes, distanceOf, 100)
		assert.are.same({
			{ route = 2, stop = 1, distance = 10 },
			{ route = 2, stop = 2, distance = 30 },
			{ route = 1, stop = 1, distance = 50 },
		}, result)
	end)

	it("TR24: StopsWithin excludes stops beyond the radius", function()
		local routes = { { stops = { { name = "A" } } } }
		local distanceOf = function()
			return 500
		end
		assert.are.same({}, T.StopsWithin(routes, distanceOf, 40))
	end)

	it("TR25: Prune deletes departures and observed entries older than MAX_AGE", function()
		local now = 100000
		local store = {
			routes = {
				[1] = {
					departures = { [1] = now - 86000, [2] = now - 95000 },
					observed = { [1] = now - 1 },
					trips = { [1] = 50 },
				},
			},
		}

		T.Prune(store, now)

		assert.are.equal(now - 86000, store.routes[1].departures[1])
		assert.is_nil(store.routes[1].departures[2])
		assert.are.equal(now - 1, store.routes[1].observed[1])
		assert.are.equal(50, store.routes[1].trips[1])
	end)

	it("TR26: DockRows reports a departure countdown with progress, a learning row, and dedupes", function()
		local routes = { { id = 1, stops = { { name = "Ratchet" }, { name = "Booty Bay" } } } }
		local store = { routes = { [1] = { departures = { [1] = 1000 }, observed = {}, trips = {}, rtt = 300 } } }

		local rows = T.DockRows(routes, store, {
			{ route = 1, stop = 1, distance = 10 },
			{ route = 1, stop = 1, distance = 20 },
		}, 900)
		assert.are.same({
			{ key = "1:1", from = "Ratchet", dest = "Booty Bay", remaining = 100, progress = 1 - 100 / 300 },
		}, rows)

		local learningStore = { routes = {} }
		local learningRows = T.DockRows(routes, learningStore, { { route = 1, stop = 1, distance = 10 } }, 900)
		assert.are.same({ { key = "1:1", from = "Ratchet", dest = "Booty Bay" } }, learningRows)
	end)

	it("TR26b: DockRows clamps progress and omits it without any known rtt", function()
		local routes = { { id = 1, stops = { { name = "Ratchet" }, { name = "Booty Bay" } } } }
		local far = { routes = { [1] = { departures = { [1] = 2000 }, observed = {}, trips = {}, rtt = 300 } } }
		assert.are.equal(0, T.DockRows(routes, far, { { route = 1, stop = 1, distance = 10 } }, 900)[1].progress)

		local noRtt = { routes = { [1] = { departures = { [1] = 1000 }, observed = {}, trips = {} } } }
		local row = T.DockRows(routes, noRtt, { { route = 1, stop = 1, distance = 10 } }, 900)[1]
		assert.are.equal(100, row.remaining)
		assert.is_nil(row.progress)
	end)

	it("TR27: AboardRows reports an arrival countdown with progress and a learning row", function()
		local routes = { { id = 1, stops = { { name = "Ratchet" }, { name = "Booty Bay" } } } }
		local store = { routes = { [1] = { departures = {}, observed = {}, trips = { [1] = 500 } } } }
		local state = { legs = { { route = 1, leg = 1 } }, departAt = 1000 }

		local rows = T.AboardRows(routes, store, state, 1400)
		assert.are.same({
			{ key = "1:1", from = "Ratchet", dest = "Booty Bay", elapsed = 400, remaining = 100, progress = 0.8 },
		}, rows)

		local learningStore = { routes = { [1] = { departures = {}, observed = {}, trips = {} } } }
		local learningRows = T.AboardRows(routes, learningStore, state, 1400)
		assert.are.same({ { key = "1:1", from = "Ratchet", dest = "Booty Bay", elapsed = 400 } }, learningRows)
	end)

	it("TR28: ShouldAlert fires only once inside the lead window", function()
		assert.is_true(T.ShouldAlert(10, 30, "x", {}))
		assert.is_false(T.ShouldAlert(0, 30, "x", {}))
		assert.is_false(T.ShouldAlert(40, 30, "x", {}))
		assert.is_false(T.ShouldAlert(10, 30, "x", { x = true }))
	end)

	it("TR30: Step returns docked phase to idle when walking away from an empty dock", function()
		local state = { phase = "docked", docks = { { route = 1, stop = 1, distance = 5 } }, moving = 0 }
		local routes = { { id = 1, stops = { { name = "A" }, { name = "B" } } } }

		local event =
			T.Step(state, { t = 0, continent = 1, x = 0, y = 0, still = false, blocked = false, docks = {} }, routes)
		assert.is_nil(event)
		assert.are.equal("idle", state.phase)
	end)

	it("TR31: Step never emits depart when the frozen docked docks hold no candidate legs", function()
		local state = { phase = "docked", docks = {} }
		local routes = {}

		T.Step(state, { t = 0, continent = 1, x = 0, y = 0, still = true, blocked = false, docks = {} }, routes)
		T.Step(state, { t = 1, continent = 1, x = 5, y = 0, still = true, blocked = false, docks = {} }, routes)
		local event =
			T.Step(state, { t = 2, continent = 1, x = 10, y = 0, still = true, blocked = false, docks = {} }, routes)

		assert.is_nil(event)
		assert.are_not.equal("aboard", state.phase)
	end)

	it("TR32: SanitizeStore replaces a non-table routes field with an empty table", function()
		local store = { routes = "not a table" }
		assert.are.same({ routes = {} }, T.SanitizeStore(store))
	end)

	it("TR33: SanitizeStore drops route entries with non-number keys or non-table values", function()
		local store = {
			routes = {
				["abc"] = { departures = {}, observed = {}, trips = {} },
				[2] = "not a table",
				[3] = { departures = {}, observed = {}, trips = {} },
			},
		}
		T.SanitizeStore(store)
		assert.is_nil(store.routes["abc"])
		assert.is_nil(store.routes[2])
		assert.is_not_nil(store.routes[3])
	end)

	it("TR34: SanitizeStore rebuilds missing or malformed subtables and drops bad keys/values", function()
		local store = {
			routes = {
				[1] = {
					departures = "not a table",
					observed = { [1] = 10, ["x"] = 20, [2] = 0 / 0, [3] = "nope" },
				},
			},
		}
		T.SanitizeStore(store)

		assert.are.same({}, store.routes[1].departures)
		assert.are.same({ [1] = 10 }, store.routes[1].observed)
		assert.are.same({}, store.routes[1].trips)
	end)

	it("TR35: SanitizeStore keeps rtt only inside [MIN_RTT, MAX_RTT]", function()
		local tooLow = { routes = { [1] = { departures = {}, observed = {}, trips = {}, rtt = 10 } } }
		T.SanitizeStore(tooLow)
		assert.is_nil(tooLow.routes[1].rtt)

		local tooHigh = { routes = { [1] = { departures = {}, observed = {}, trips = {}, rtt = 1000 } } }
		T.SanitizeStore(tooHigh)
		assert.is_nil(tooHigh.routes[1].rtt)

		local notNumber = { routes = { [1] = { departures = {}, observed = {}, trips = {}, rtt = "300" } } }
		T.SanitizeStore(notNumber)
		assert.is_nil(notNumber.routes[1].rtt)

		local nanRtt = { routes = { [1] = { departures = {}, observed = {}, trips = {}, rtt = 0 / 0 } } }
		T.SanitizeStore(nanRtt)
		assert.is_nil(nanRtt.routes[1].rtt)

		local valid = { routes = { [1] = { departures = {}, observed = {}, trips = {}, rtt = 300 } } }
		T.SanitizeStore(valid)
		assert.are.equal(300, valid.routes[1].rtt)
	end)

	it("TR36: SanitizeStore leaves an already-valid store unchanged", function()
		local store = {
			routes = {
				[7] = { departures = { [1] = 1000 }, observed = { [1] = 1000 }, trips = { [1] = 300 }, rtt = 350 },
			},
		}
		local expected = {
			routes = {
				[7] = { departures = { [1] = 1000 }, observed = { [1] = 1000 }, trips = { [1] = 300 }, rtt = 350 },
			},
		}
		assert.are.same(expected, T.SanitizeStore(store))
	end)

	it("TR29: TransportData ships the frozen routes with a 60s dock wait", function()
		assert.are.equal(60, TD.DOCK_WAIT)

		local ids = {}
		local seen = {}
		for _, route in ipairs(TD.ROUTES) do
			assert.is_nil(seen[route.id], "duplicate route id " .. tostring(route.id))
			seen[route.id] = true
			ids[#ids + 1] = route.id

			assert.is_true(#route.stops >= 2)
			assert.is_true(route.rtt == nil or route.rtt > 0)

			for _, stop in ipairs(route.stops) do
				assert.are.equal("string", type(stop.name))
				assert.are.equal("number", type(stop.map))
				assert.is_true(stop.x > 0 and stop.x < 100)
				assert.is_true(stop.y > 0 and stop.y < 100)
			end
		end
		table.sort(ids)
		assert.are.same({ 1, 2, 3, 4, 5, 6, 7, 8, 11 }, ids)
	end)
end)
