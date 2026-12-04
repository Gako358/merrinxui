local addonName, ns = ...

local FlightLogic = {
	SPEED = 30,
	OVERHEAD = 3,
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

local function ensureState(state)
	state.times = type(state.times) == "table" and state.times or {}
	return state
end

function FlightLogic.Estimate(state, key, raw, dist)
	state = ensureState(state or {})
	local known = state.times[key]
	if type(known) == "number" and known > 0 then
		return known, false
	end
	if type(raw) == "number" and raw > 0 then
		return raw * (state.factor or 1), false
	end
	if type(state.pace) == "number" and state.pace > 0 and type(dist) == "number" and dist > 0 then
		return dist * state.pace, true
	end
	return nil
end

function FlightLogic.Landed(state, flight, elapsed)
	if type(state) ~= "table" or type(flight) ~= "table" or type(elapsed) ~= "number" then
		return
	end
	if elapsed < 5 then
		return
	end

	local est = flight.est
	if flight.about ~= true and type(est) == "number" and est > 0 then
		if elapsed < est * 0.6 or elapsed > est * 1.6 then
			return
		end
	end

	state = ensureState(state)
	local key = flight.key
	if type(key) == "string" and key ~= "" then
		local old = state.times[key]
		state.times[key] = (type(old) == "number") and (old * 0.5 + elapsed * 0.5) or elapsed
	end

	local raw = flight.raw
	if type(raw) == "number" and raw > 0 then
		local ratio = elapsed / raw
		if ratio > 0.6 and ratio < 1.6 then
			state.factor = (type(state.factor) == "number") and (state.factor * 0.8 + ratio * 0.2) or ratio
		end
	end

	local dist = flight.dist
	if type(dist) == "number" and dist > 0 then
		local pace = elapsed / dist
		state.pace = (type(state.pace) == "number") and (state.pace * 0.8 + pace * 0.2) or pace
	end
end

function FlightLogic.Format(seconds)
	local total = math.floor((seconds or 0) + 0.5)
	return string.format("%d:%02d", math.floor(total / 60), total % 60)
end
