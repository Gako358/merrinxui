local addonName, ns = ...

local QuestLogic = {}
ns.QuestLogic = QuestLogic

local L = QuestLogic

L.BG_MARKS = {
	[20558] = true,
	[20559] = true,
	[20560] = true,
}

L.GOSSIP_SERVICES = {
	{ key = "vendor", type = "vendor", icon = 132060 },
	{ key = "bank", type = "banker", icon = 132050 },
	{ key = "trainer", type = "trainer", icon = 132058 },
	{ key = "auction", type = "auction" },
	{ key = "stable", type = "stable" },
	{ key = "guildBank", type = "guildbank" },
	{ key = "tabard", type = "tabard", icon = 132056 },
	{ key = "battle", type = "battlemaster", icon = 132051 },
}

local TAXI_ICON = 132057

function L.ShouldAutoAccept(info)
	return not (info and info.isTrivial)
end

function L.SkipTurnIn(info, recent, now)
	if type(info) ~= "table" then
		return false
	end

	if info.repeatable then
		return true
	end

	if type(info.requiredItems) == "table" then
		for _, id in ipairs(info.requiredItems) do
			if L.BG_MARKS[id] then
				return true
			end
		end
	end

	local title = info.title
	local when = type(recent) == "table" and title and recent[title] or nil
	if type(when) == "number" and type(now) == "number" then
		return now - when < 60
	end

	return false
end

function L.ChooseGossip(active, available)
	for i, quest in ipairs(active or {}) do
		if quest.isComplete then
			return "active", i
		end
	end

	for i, quest in ipairs(available or {}) do
		if not quest.isTrivial and not quest.repeatable then
			return "available", i
		end
	end

	return nil
end

local function enabledFor(service, enabled)
	if type(enabled) ~= "table" then
		return false
	end
	return enabled[service.key] == true
end

function L.GossipSkipTarget(options, numActive, numAvailable, enabled)
	if numActive ~= 0 or numAvailable ~= 0 then
		return nil
	end

	if type(options) ~= "table" or #options ~= 1 then
		return nil
	end

	local option = options[1]
	local icon = option.iconFileID or option.icon
	local iconPath = type(option.icon) == "string" and option.icon:lower() or nil
	local optionType = type(option.type) == "string" and option.type:lower() or nil

	for _, service in ipairs(L.GOSSIP_SERVICES) do
		if
			enabledFor(service, enabled)
			and (
				(service.icon and icon == service.icon)
				or (iconPath and iconPath:find(service.type, 1, true))
				or optionType == service.type
			)
		then
			return option
		end
	end

	return nil
end

function L.TaxiOnly(options)
	if type(options) ~= "table" or #options ~= 1 then
		return nil
	end

	local option = options[1]
	local icon = option.iconFileID or option.icon
	local iconPath = type(option.icon) == "string" and option.icon:lower() or nil
	local optionType = type(option.type) == "string" and option.type:lower() or nil

	if optionType == "taxi" or icon == TAXI_ICON or (iconPath and iconPath:find("taxi", 1, true)) then
		return option
	end

	return nil
end

function L.BestSellChoice(choices)
	if type(choices) ~= "table" or #choices < 2 then
		return nil
	end

	local bestIndex, bestValue
	for i, choice in ipairs(choices) do
		local index = choice[1]
		local value = (tonumber(choice[2]) or 0) * (tonumber(choice[3]) or 0)
		if value > 0 and (bestValue == nil or value > bestValue) then
			bestValue = value
			bestIndex = index or i
		end
	end

	return bestIndex
end
