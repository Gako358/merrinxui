local addonName, ns = ...

local T = {}
ns.TransportLogic = T

T.DOCK_RADIUS = 40
T.MOVE_RATE = 2
T.REST_RATE = 0.5
T.MOVE_SAMPLES = 3
T.REST_SAMPLES = 2
T.MAX_TRIP = 900
T.MIN_RTT = 120
T.MAX_RTT = 900
T.MAX_AGE = 86400

function T.Legs(route)
	local n = #route.stops
	local legs = {}
	for i = 1, n do
		legs[i] = { index = i, from = i, to = i % n + 1 }
	end
	return legs
end

function T.Distance(ax, ay, bx, by)
	local dx = ax - bx
	local dy = ay - by
	return math.sqrt(dx * dx + dy * dy)
end

function T.StopsWithin(routes, distanceOf, radius)
	local out = {}
	for ri, route in ipairs(routes) do
		for si in ipairs(route.stops) do
			local d = distanceOf(ri, si)
			if d ~= nil and d <= radius then
				out[#out + 1] = { route = ri, stop = si, distance = d }
			end
		end
	end
	table.sort(out, function(a, b)
		return a.distance < b.distance
	end)
	return out
end

local function snapshotLast(sample)
	return { t = sample.t, x = sample.x, y = sample.y, continent = sample.continent }
end

local function rate(last, sample)
	if last == nil or last.continent ~= sample.continent then
		return nil
	end
	if last.x == nil or last.y == nil or sample.x == nil or sample.y == nil then
		return nil
	end
	local dt = sample.t - last.t
	if dt <= 0 then
		return nil
	end
	return T.Distance(last.x, last.y, sample.x, sample.y) / dt
end

local function matchCandidates(legs, docks, routes)
	local candidates = {}
	for _, candidate in ipairs(legs) do
		local route = routes[candidate.route]
		local n = #route.stops
		local to = candidate.leg % n + 1
		for _, dock in ipairs(docks) do
			if dock.route == candidate.route and dock.stop == to then
				candidates[#candidates + 1] = { route = candidate.route, leg = candidate.leg, distance = dock.distance }
			end
		end
	end
	return candidates
end

local function nearestCandidate(candidates)
	local nearest = candidates[1]
	for _, candidate in ipairs(candidates) do
		if candidate.distance < nearest.distance then
			nearest = candidate
		end
	end
	return nearest
end

local function arriveEvent(nearest, at, departAt)
	return { type = "arrive", at = at, route = nearest.route, leg = nearest.leg, departAt = departAt }
end

local function finishArrival(state, sample)
	state.phase = "docked"
	state.docks = sample.docks
	state.legs = nil
	state.moving = 0
	state.rest = 0
	state.restAt = nil
	state.departAt = nil
end

local function resetToIdle(state)
	state.phase = "idle"
	state.docks = nil
	state.moving = 0
	state.departAt = nil
	state.legs = nil
	state.rest = 0
	state.restAt = nil
end

function T.Step(state, sample, routes)
	if sample.blocked then
		local event = nil
		if state.phase ~= "idle" then
			event = { type = "abort", reason = "blocked" }
		end
		resetToIdle(state)
		state.last = snapshotLast(sample)
		return event
	end

	if state.phase == "aboard" and sample.t - state.departAt > T.MAX_TRIP then
		resetToIdle(state)
		state.last = snapshotLast(sample)
		return { type = "abort", reason = "timeout" }
	end

	local moved = rate(state.last, sample)
	local isMoving = sample.still == true and moved ~= nil and moved >= T.MOVE_RATE
	local isResting = moved ~= nil and moved < T.REST_RATE
	local event = nil

	if state.phase == "idle" then
		if #sample.docks > 0 then
			state.phase = "docked"
			state.docks = sample.docks
			state.moving = 0
		end
	elseif state.phase == "docked" then
		if isMoving then
			if (state.moving or 0) == 0 then
				state.departAt = state.last and state.last.t or sample.t
			end
			state.moving = (state.moving or 0) + 1
			if state.moving >= T.MOVE_SAMPLES then
				local legs = {}
				for _, dock in ipairs(state.docks or {}) do
					legs[#legs + 1] = { route = dock.route, leg = dock.stop }
				end
				if #legs > 0 then
					event = { type = "depart", at = state.departAt, legs = legs }
					state.phase = "aboard"
					state.legs = legs
					state.moving = 0
					state.rest = 0
					state.restAt = nil
				else
					resetToIdle(state)
				end
			end
		elseif #sample.docks == 0 then
			resetToIdle(state)
		else
			state.moving = 0
			state.departAt = nil
			state.docks = sample.docks
		end
	elseif state.phase == "aboard" then
		local candidates = matchCandidates(state.legs or {}, sample.docks, routes)
		if #candidates > 0 and sample.still == false then
			local nearest = nearestCandidate(candidates)
			event = arriveEvent(nearest, sample.t, state.departAt)
			finishArrival(state, sample)
		elseif #candidates > 0 and isResting then
			if (state.rest or 0) == 0 then
				state.restAt = state.last and state.last.t or sample.t
			end
			state.rest = (state.rest or 0) + 1
			if state.rest >= T.REST_SAMPLES then
				local nearest = nearestCandidate(candidates)
				event = arriveEvent(nearest, state.restAt, state.departAt)
				finishArrival(state, sample)
			end
		else
			state.rest = 0
			state.restAt = nil
		end
	end

	state.last = snapshotLast(sample)
	return event
end

function T.RecordDeparture(learned, route, leg, at)
	local previous = learned.observed[leg]
	if previous == at then
		return
	end
	if previous ~= nil and route.rtt == nil then
		local gap = at - previous
		if gap >= T.MIN_RTT and gap <= T.MAX_RTT then
			learned.rtt = gap
		end
	end
	learned.observed[leg] = at
	learned.departures[leg] = at
end

function T.RecordArrival(learned, route, leg, departAt, arriveAt, dockWait)
	local trip = arriveAt - departAt
	if trip > 0 and trip <= T.MAX_TRIP then
		learned.trips[leg] = trip
	end
	local n = #route.stops
	learned.departures[leg % n + 1] = arriveAt + dockWait
end

function T.Apply(store, routes, event, dockWait)
	if event.type == "depart" then
		if #event.legs == 1 then
			local candidate = event.legs[1]
			local route = routes[candidate.route]
			store.routes[route.id] = store.routes[route.id] or { departures = {}, observed = {}, trips = {} }
			T.RecordDeparture(store.routes[route.id], route, candidate.leg, event.at)
		end
	elseif event.type == "arrive" then
		local route = routes[event.route]
		store.routes[route.id] = store.routes[route.id] or { departures = {}, observed = {}, trips = {} }
		local learned = store.routes[route.id]
		T.RecordDeparture(learned, route, event.leg, event.departAt)
		T.RecordArrival(learned, route, event.leg, event.departAt, event.at, dockWait)
	end
end

local function sanitizeNumberMap(map)
	if type(map) ~= "table" then
		return {}
	end
	local out = {}
	for key, value in pairs(map) do
		if type(key) == "number" and type(value) == "number" and value == value and math.abs(value) ~= math.huge then
			out[key] = value
		end
	end
	return out
end

function T.SanitizeStore(store)
	if type(store.routes) ~= "table" then
		store.routes = {}
	end
	for key, entry in pairs(store.routes) do
		if type(key) ~= "number" or type(entry) ~= "table" then
			store.routes[key] = nil
		else
			entry.departures = sanitizeNumberMap(entry.departures)
			entry.observed = sanitizeNumberMap(entry.observed)
			entry.trips = sanitizeNumberMap(entry.trips)
			if
				type(entry.rtt) ~= "number"
				or entry.rtt ~= entry.rtt
				or entry.rtt < T.MIN_RTT
				or entry.rtt > T.MAX_RTT
			then
				entry.rtt = nil
			end
		end
	end
	return store
end

function T.RoundTrip(route, learned, dockWait)
	if route.rtt ~= nil then
		return route.rtt
	end
	if learned == nil then
		return nil
	end
	if learned.rtt ~= nil then
		return learned.rtt
	end
	local trips = learned.trips
	if trips == nil then
		return nil
	end
	local total = 0
	for leg = 1, #route.stops do
		if trips[leg] == nil then
			return nil
		end
		total = total + trips[leg] + dockWait
	end
	if total < T.MIN_RTT or total > T.MAX_RTT then
		return nil
	end
	return total
end

function T.NextDepartureAt(route, learned, leg, now, dockWait)
	local t0 = learned and learned.departures and learned.departures[leg]
	if t0 == nil then
		return nil
	end
	if now - t0 > T.MAX_AGE then
		return nil
	end
	if now <= t0 then
		return t0
	end
	local rtt = T.RoundTrip(route, learned, dockWait)
	if rtt == nil then
		return nil
	end
	return t0 + math.ceil((now - t0) / rtt) * rtt
end

function T.Prune(store, now)
	for _, learned in pairs(store.routes) do
		for leg, t in pairs(learned.departures) do
			if now - t > T.MAX_AGE then
				learned.departures[leg] = nil
			end
		end
		for leg, t in pairs(learned.observed) do
			if now - t > T.MAX_AGE then
				learned.observed[leg] = nil
			end
		end
	end
end

function T.FormatClock(s)
	local secs = math.max(0, math.ceil(s))
	local m = math.floor(secs / 60)
	local sec = secs % 60
	return string.format("%d:%02d", m, sec)
end

local function clamp01(v)
	return math.max(0, math.min(1, v))
end

local function newRow(rows, seen, route, leg)
	local key = route.id .. ":" .. leg
	if seen[key] then
		return nil
	end
	seen[key] = true
	local n = #route.stops
	local row = { key = key, from = route.stops[leg].name, dest = route.stops[leg % n + 1].name }
	rows[#rows + 1] = row
	return row
end

function T.DockRows(routes, store, near, now, dockWait)
	local rows, seen = {}, {}
	for _, entry in ipairs(near) do
		local route = routes[entry.route]
		local row = newRow(rows, seen, route, entry.stop)
		if row ~= nil then
			local learned = store.routes[route.id]
			local nextAt = learned and T.NextDepartureAt(route, learned, entry.stop, now, dockWait)
			if nextAt then
				row.remaining = nextAt - now
				local rtt = T.RoundTrip(route, learned, dockWait)
				if rtt then
					row.progress = clamp01(1 - row.remaining / rtt)
				end
			end
		end
	end
	return rows
end

function T.AboardRows(routes, store, state, now)
	local rows, seen = {}, {}
	for _, candidate in ipairs(state.legs or {}) do
		local route = routes[candidate.route]
		local row = newRow(rows, seen, route, candidate.leg)
		if row ~= nil then
			row.elapsed = now - state.departAt
			local learned = store.routes[route.id]
			local trip = learned and learned.trips[candidate.leg]
			if trip then
				row.remaining = trip - row.elapsed
				row.progress = clamp01(row.elapsed / trip)
			end
		end
	end
	return rows
end

function T.ShouldAlert(remaining, lead, key, alerted)
	return remaining > 0 and remaining <= lead and not alerted[key]
end
