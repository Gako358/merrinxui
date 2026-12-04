local addonName, ns = ...

local MinimapLogic = {}
ns.MinimapLogic = MinimapLogic

MinimapLogic.COLORS = {
	red = { 0.85, 0.2, 0.2 },
	blue = { 0.25, 0.45, 0.95 },
	green = { 0.3, 0.8, 0.3 },
	teal = { 0.2, 0.75, 0.75 },
	violet = { 0.6, 0.35, 0.9 },
	bronze = { 0.8, 0.55, 0.3 },
	black = { 0.15, 0.15, 0.15 },
}

local SKIP_PREFIX = {
	"MiniMap",
	"Minimap",
	"GameTimeFrame",
	"TimeManager",
	"QueueStatus",
	"GarrisonLandingPage",
	"ExpansionLandingPage",
	"LFGMinimap",
	"BattlefieldMinimap",
	"AddonCompartment",
	"HelpOpenWeb",
	"FeedbackUIButton",
	"OneForAll",
}

local SKIP_WORD = {
	"Pin",
	"Questie",
	"HandyNotes",
	"GatherMate",
	"TomTom",
	"^TTMinimapButton",
	"Arrow",
	"Ping",
	"Blip",
	"Node",
	"Icon%d+$",
}

function MinimapLogic.IsCandidate(info)
	if type(info) ~= "table" then
		return false
	end

	local name = info.name
	if type(name) == "string" and name:find("^LibDBIcon10_") then
		return true
	end

	if type(name) ~= "string" or name == "" then
		return false
	end

	if name:find("^MinimapButton_") and name:find("LibDBIcon", 1, true) then
		return true
	end

	for _, prefix in ipairs(SKIP_PREFIX) do
		if name:sub(1, #prefix) == prefix then
			return false
		end
	end

	for _, pattern in ipairs(SKIP_WORD) do
		if name:find(pattern) then
			return false
		end
	end

	local width = tonumber(info.width) or 0
	local height = tonumber(info.height) or 0
	if width < 18 or width > 48 or height < 18 or height > 48 then
		return false
	end

	local short = math.min(width, height)
	local long = math.max(width, height)
	if short <= 0 then
		return false
	end

	return (long / short) <= 1.3
end

function MinimapLogic.Grid(index, perRow, slot)
	local rowSize = tonumber(perRow) or 8
	if rowSize < 1 then
		rowSize = 8
	end
	local _ = tonumber(slot) or 34

	local i = math.max(1, math.floor(tonumber(index) or 1)) - 1
	local col = i % rowSize
	local row = math.floor(i / rowSize)
	return col, row
end

function MinimapLogic.Direction(mode, x, y, screenW, screenH)
	if mode == "left" or mode == "right" or mode == "top" or mode == "bottom" then
		return mode
	end

	local px = tonumber(x) or 0
	local py = tonumber(y) or 0
	local halfW = (tonumber(screenW) or 0) / 2
	local halfH = (tonumber(screenH) or 0) / 2
	local dx = px - halfW
	local dy = py - halfH

	if math.abs(dx) >= math.abs(dy) then
		return dx >= 0 and "left" or "right"
	end

	return dy >= 0 and "bottom" or "top"
end

function MinimapLogic.AngleToOffset(angle, radius)
	local r = math.rad(tonumber(angle) or 225)
	local distance = tonumber(radius) or 0
	return math.cos(r) * distance, math.sin(r) * distance
end
