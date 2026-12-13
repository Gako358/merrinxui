local addonName, ns = ...

local CooldownManagerTimerLogic = {}
ns.CooldownManagerTimerLogic = CooldownManagerTimerLogic

local TL = CooldownManagerTimerLogic
local L = ns.CooldownManagerLogic

function TL.Match(entries, spellID, nameOf)
	local out = {}
	if type(entries) ~= "table" or type(spellID) ~= "number" then
		return out
	end

	local castName = type(nameOf) == "function" and nameOf(spellID) or nil
	local lowerCast = L.Lower(castName)

	for i, entry in ipairs(entries) do
		if type(entry) == "table" and entry.type == "timer" then
			if entry.id == spellID then
				out[#out + 1] = i
			else
				local name = entry.name
				if name == nil and entry.id ~= nil and type(nameOf) == "function" then
					name = nameOf(entry.id)
				end
				local lowerName = L.Lower(name)
				if lowerName ~= nil and lowerCast ~= nil and lowerName == lowerCast then
					out[#out + 1] = i
				end
			end
		end
	end

	return out
end

function TL.Start(active, key, now, duration, texture)
	if type(active) ~= "table" then
		return nil
	end
	local timer = { start = now, duration = duration, texture = texture }
	active[key] = timer
	return timer
end

function TL.Remaining(timer, now)
	if type(timer) ~= "table" then
		return 0
	end
	return math.max(0, (timer.start or 0) + (timer.duration or 0) - now)
end

function TL.Visible(active, entries, now, keyOf)
	local out = {}
	if type(active) ~= "table" then
		return out
	end

	local validKeys = {}
	if type(entries) == "table" and type(keyOf) == "function" then
		for _, entry in ipairs(entries) do
			if type(entry) == "table" and entry.type == "timer" then
				local key = keyOf(entry)
				if key ~= nil then
					validKeys[key] = true
					local timer = active[key]
					if timer ~= nil then
						local remaining = TL.Remaining(timer, now)
						if remaining > 0 then
							out[#out + 1] = {
								key = key,
								entry = entry,
								start = timer.start,
								duration = timer.duration,
								texture = timer.texture,
							}
						else
							active[key] = nil
						end
					end
				end
			end
		end
	end

	for key in pairs(active) do
		if not validKeys[key] then
			active[key] = nil
		end
	end

	return out
end

function TL.NextExpiry(active, now)
	if type(active) ~= "table" then
		return nil
	end
	local smallest = nil
	for _, timer in pairs(active) do
		local remaining = TL.Remaining(timer, now)
		if remaining > 0 and (smallest == nil or remaining < smallest) then
			smallest = remaining
		end
	end
	return smallest
end
