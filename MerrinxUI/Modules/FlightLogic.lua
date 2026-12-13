local addonName, ns = ...

local FlightLogic = {
	SPEED = 30,
	OVERHEAD = 3,
	MAX_SAMPLES = 3,
	MIN_SECONDS = 5,
	PICK_WINDOW = 10,
	RESUME_LIMIT = 3600,
	SCHEMA = 2,
	REASONS = {
		learned = "new route learned",
		updated = "updated",
		early = "not recorded: early landing",
		interrupted = "not recorded: flight interrupted",
		short = "not recorded: under 5 s",
		relogged = "not recorded: relogged during the flight",
		double = "not recorded: two destinations picked",
		loading = "not recorded: loading screen during the flight",
	},
}
ns.FlightLogic = FlightLogic

local function pathEntry(paths, fromNodeID, toNodeID)
	if type(paths) ~= "table" then
		return nil
	end
	local from = paths[fromNodeID]
	if type(from) ~= "table" then
		return nil
	end
	return from[toNodeID]
end

function FlightLogic.PathSeconds(paths, fromNodeID, toNodeID)
	local entry = pathEntry(paths, fromNodeID, toNodeID)
	if entry == nil then
		return nil
	end
	if type(entry) == "table" then
		return entry[1] / FlightLogic.SPEED + (entry[2] or 0) / 1000
	end
	return entry / FlightLogic.SPEED
end

function FlightLogic.RouteSeconds(paths, hops)
	if type(hops) ~= "table" or #hops == 0 then
		return nil
	end

	local total = 0
	for _, hop in ipairs(hops) do
		local fromNodeID, toNodeID = hop[1], hop[2]
		local segment = FlightLogic.PathSeconds(paths, fromNodeID, toNodeID)
		if segment == nil then
			return nil
		end
		total = total + segment
	end

	return total + FlightLogic.OVERHEAD
end

local function validTokenCount(nodes)
	if type(nodes) ~= "table" then
		return nil
	end
	local n = #nodes
	if n < 2 then
		return nil
	end
	for i = 1, n do
		local token = nodes[i]
		local ok = type(token) == "number" or (type(token) == "string" and token ~= "")
		if not ok then
			return nil
		end
	end
	return n
end

function FlightLogic.PathKey(nodes)
	local n = validTokenCount(nodes)
	if n == nil then
		return nil
	end
	local parts = {}
	for i = 1, n do
		parts[i] = tostring(nodes[i])
	end
	return table.concat(parts, ">")
end

function FlightLogic.EndpointKey(nodes)
	local n = validTokenCount(nodes)
	if n == nil then
		return nil
	end
	return tostring(nodes[1]) .. ">" .. tostring(nodes[n])
end

function FlightLogic.SeedSeconds(paths, nodes)
	if type(nodes) ~= "table" then
		return nil
	end
	local n = #nodes
	if n < 2 then
		return nil
	end
	for i = 1, n do
		if type(nodes[i]) ~= "number" then
			return nil
		end
	end
	local hops = {}
	for i = 1, n - 1 do
		hops[i] = { nodes[i], nodes[i + 1] }
	end
	return FlightLogic.RouteSeconds(paths, hops)
end

function FlightLogic.Median(samples)
	if type(samples) ~= "table" then
		return nil
	end
	local n = #samples
	if n == 0 then
		return nil
	end
	local copy = {}
	for i = 1, n do
		copy[i] = samples[i]
	end
	table.sort(copy)
	if n % 2 == 1 then
		return copy[(n + 1) / 2]
	end
	return (copy[n / 2] + copy[n / 2 + 1]) / 2
end

function FlightLogic.Migrate(store)
	store.routes = type(store.routes) == "table" and store.routes or {}
	store.legacy = type(store.legacy) == "table" and store.legacy or {}
	local moved = 0
	if type(store.times) == "table" then
		for k, v in pairs(store.times) do
			if type(k) == "string" and type(v) == "number" and v > 0 and store.legacy[k] == nil then
				store.legacy[k] = v
				moved = moved + 1
			end
		end
		store.times = nil
	end
	store.schema = FlightLogic.SCHEMA
	return moved
end

function FlightLogic.Estimate(store, key, endpoint, seed, dist)
	store = store or {}
	if type(store.routes) == "table" then
		local route = store.routes[key]
		if type(route) == "table" then
			local median = FlightLogic.Median(route.samples)
			if median ~= nil then
				return median, "path"
			end
		end
	end
	if type(store.legacy) == "table" then
		local legacy = store.legacy[endpoint]
		if type(legacy) == "number" and legacy > 0 then
			return legacy, "legacy"
		end
	end
	if type(seed) == "number" and seed > 0 then
		return seed * (store.factor or 1), "seed"
	end
	if type(store.pace) == "number" and store.pace > 0 and type(dist) == "number" and dist > 0 then
		return dist * store.pace, "distance"
	end
	return nil, nil
end

function FlightLogic.Record(store, key, seconds, meta)
	store.routes = type(store.routes) == "table" and store.routes or {}
	local route = store.routes[key]
	if type(route) ~= "table" then
		route = {}
		store.routes[key] = route
	end
	route.samples = type(route.samples) == "table" and route.samples or {}
	local isNew = #route.samples == 0
	table.insert(route.samples, seconds)
	while #route.samples > FlightLogic.MAX_SAMPLES do
		table.remove(route.samples, 1)
	end
	if type(meta) == "table" then
		if meta.from ~= nil then
			route.from = meta.from
		end
		if meta.to ~= nil then
			route.to = meta.to
		end
		if meta.hops ~= nil then
			route.hops = meta.hops
		end
	end
	return isNew
end

function FlightLogic.Land(store, flight, elapsed)
	flight = flight or {}
	if flight.reason ~= nil then
		return flight.reason
	end
	if type(elapsed) ~= "number" or elapsed < FlightLogic.MIN_SECONDS then
		return "short"
	end

	local seconds = math.floor(elapsed * 10 + 0.5) / 10
	local isNew =
		FlightLogic.Record(store, flight.key, seconds, { from = flight.from, to = flight.to, hops = flight.hops })

	if type(flight.seed) == "number" and flight.seed > 0 then
		local ratio = elapsed / flight.seed
		if ratio > 0.6 and ratio < 1.6 then
			store.factor = store.factor and (store.factor * 0.8 + ratio * 0.2) or ratio
		end
	end

	if type(flight.dist) == "number" and flight.dist > 0 then
		local pace = elapsed / flight.dist
		store.pace = store.pace and (store.pace * 0.8 + pace * 0.2) or pace
	end

	return isNew and "learned" or "updated"
end

function FlightLogic.ForgetAll(store)
	store.routes = {}
	store.legacy = {}
	store.factor = nil
	store.pace = nil
	store.schema = FlightLogic.SCHEMA
end

function FlightLogic.Counts(store)
	local nRoutes, nLegacy = 0, 0
	if type(store) == "table" then
		if type(store.routes) == "table" then
			for _ in pairs(store.routes) do
				nRoutes = nRoutes + 1
			end
		end
		if type(store.legacy) == "table" then
			for _ in pairs(store.legacy) do
				nLegacy = nLegacy + 1
			end
		end
	end
	return nRoutes, nLegacy
end

function FlightLogic.Flag(flight, code)
	if type(flight) == "table" and flight.reason == nil then
		flight.reason = code
	end
end

function FlightLogic.Fresh(pick, now)
	return type(pick) == "table"
		and type(pick.at) == "number"
		and type(now) == "number"
		and (now - pick.at) < FlightLogic.PICK_WINDOW
end

function FlightLogic.Pick(prev, choice, now)
	choice.at = now
	if FlightLogic.Fresh(prev, now) then
		if prev.slot ~= choice.slot then
			FlightLogic.Flag(choice, "double")
		elseif prev.reason ~= nil then
			FlightLogic.Flag(choice, prev.reason)
		end
	end
	return choice
end

function FlightLogic.Resume(saved, nowEpoch, nowGT, onTaxi, isInitialLogin, isReloadingUi)
	if type(saved) ~= "table" then
		return nil
	end
	if type(saved.key) ~= "string" then
		return nil
	end
	if type(saved.startedAt) ~= "number" then
		return nil
	end
	if not onTaxi then
		return nil
	end
	if not (isInitialLogin or isReloadingUi) then
		return nil
	end
	if (nowEpoch - saved.startedAt) > FlightLogic.RESUME_LIMIT then
		return nil
	end
	saved.start = nowGT - math.max(0, nowEpoch - saved.startedAt)
	if isInitialLogin then
		FlightLogic.Flag(saved, "relogged")
	end
	return saved
end

function FlightLogic.Format(seconds, tenths)
	local s = seconds
	if type(s) ~= "number" or s < 0 then
		s = 0
	end
	if tenths then
		local t = math.floor(s * 10 + 0.5)
		local totalSeconds = math.floor(t / 10)
		local tenth = t % 10
		return string.format("%d:%02d.%d", math.floor(totalSeconds / 60), totalSeconds % 60, tenth)
	end
	local total = math.floor(s + 0.5)
	return string.format("%d:%02d", math.floor(total / 60), total % 60)
end

function FlightLogic.ClockText(h, m, use24)
	h = type(h) == "number" and h or 0
	m = type(m) == "number" and m or 0
	if use24 then
		return string.format("%02d:%02d", h, m)
	end
	local suffix = h >= 12 and "PM" or "AM"
	local hour = h % 12
	if hour == 0 then
		hour = 12
	end
	return string.format("%d:%02d %s", hour, m, suffix)
end

function FlightLogic.ArrivalText(h, m, s, remaining, use24)
	local rem = type(remaining) == "number" and remaining or 0
	local t = math.floor((h or 0) * 3600 + (m or 0) * 60 + (s or 0) + math.max(0, rem)) % 86400
	local hour = math.floor(t / 3600)
	local minute = math.floor((t % 3600) / 60)
	return FlightLogic.ClockText(hour, minute, use24)
end

function FlightLogic.View(flight, elapsed, opts)
	flight = flight or {}
	opts = opts or {}
	local view = { title = flight.to or "Flight" }
	local est = flight.est
	if type(est) == "number" and est > 0 then
		local remaining = math.max(0, est - (elapsed or 0))
		local prefix = flight.source == "distance" and "~" or ""
		view.time = prefix .. FlightLogic.Format(remaining, opts.tenths)
		view.progress = remaining / est
		if type(opts.clock) == "table" then
			local clock = opts.clock
			view.arrival = FlightLogic.ArrivalText(clock.h, clock.m, clock.s, remaining, clock.use24)
		else
			view.arrival = nil
		end
	else
		view.time = FlightLogic.Format(elapsed, opts.tenths)
		view.progress = 0
		view.arrival = nil
		view.unknown = true
	end
	return view
end

function FlightLogic.TooltipText(est, source, hops, detail)
	if est == nil then
		if detail then
			return "Flight time: not flown yet"
		end
		return nil
	end
	local prefix = source == "distance" and "~" or ""
	local suffix = ""
	if detail and type(hops) == "number" and hops >= 2 then
		suffix = " (" .. hops .. " hops)"
	end
	return "Flight time: " .. prefix .. FlightLogic.Format(est) .. suffix
end

function FlightLogic.LandingText(to, elapsed, reason)
	local text = FlightLogic.REASONS[reason] or reason
	local time = FlightLogic.Format(elapsed)
	if to == nil or to == "" then
		return "Flight: " .. time .. " (" .. text .. ")"
	end
	return "Flight to " .. to .. ": " .. time .. " (" .. text .. ")"
end

function FlightLogic.RouteLines(store)
	local lines = {}
	if type(store) ~= "table" or type(store.routes) ~= "table" then
		return lines
	end
	for key, route in pairs(store.routes) do
		if type(route) == "table" then
			local median = FlightLogic.Median(route.samples)
			if median ~= nil then
				local n = #route.samples
				local label = key
				if route.from ~= nil and route.to ~= nil then
					label = route.from .. " > " .. route.to
				end
				local line = label .. ": " .. FlightLogic.Format(median) .. " (" .. n .. "/3)"
				if type(route.hops) == "number" and route.hops >= 2 then
					line = line .. ", " .. route.hops .. " hops"
				end
				table.insert(lines, line)
			end
		end
	end
	table.sort(lines)
	return lines
end
