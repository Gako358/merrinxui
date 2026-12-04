local addonName, ns = ...

local GuildGamesLogic = {}
ns.GuildGamesLogic = GuildGamesLogic

local L = GuildGamesLogic

L.PREFIX = "OFAGG"
L.VERSION = "1"
L.TURN_TIME = 90
L.INVITE_TIME = 30
L.UNIT = { g = 10000, s = 100 }
L.GAMES = {
	{ key = "deathroll", name = "Death Roll", max = 10 },
	{ key = "highlow", name = "High / Low", max = 10 },
	{ key = "ttt", name = "Tic Tac Toe", max = 2 },
}

local GAME = {}
for _, game in ipairs(L.GAMES) do
	GAME[game.key] = game
end

local function gameMax(game)
	return (GAME[game] and GAME[game].max) or 0
end

function L.Pack(...)
	local fields = { ... }
	for i = 1, select("#", ...) do
		fields[i] = tostring(fields[i] == nil and "" or fields[i])
	end
	return table.concat(fields, "\t")
end

function L.Split(msg)
	msg = tostring(msg or "")
	local out = {}
	for field in (msg .. "\t"):gmatch("([^\t]*)\t") do
		out[#out + 1] = field
	end
	return out
end

function L.Full(name)
	if not name or name == "" then
		return nil
	end
	local base = (name:match("^(.-)%-[^%-]+$") or name):gsub("^%s+", ""):gsub("%s+$", "")
	return base ~= "" and base or nil
end

function L.Short(name)
	return name and name:match("^([^%s%-]+)") or "?"
end

function L.Serialize(room)
	local players = {}
	for i, player in ipairs(room.players or {}) do
		players[i] = L.Short(player)
	end
	local rolls = {}
	for i = 1, #(room.players or {}) do
		rolls[i] = room.rolls and room.rolls[i] or ""
	end
	local waiting = {}
	for i, player in ipairs(room.waiting or {}) do
		waiting[i] = L.Short(player)
	end

	return table.concat({
		"g=" .. tostring(room.game or ""),
		"s=" .. tostring(room.stake or 0),
		"u=" .. tostring(room.unit or "g"),
		"h=" .. tostring(room.host or ""),
		"p=" .. table.concat(players, ","),
		"ph=" .. tostring(room.phase or ""),
		"t=" .. tostring(room.turn or 0),
		"c=" .. tostring(room.cur or 0),
		"r=" .. table.concat(rolls, ","),
		"b=" .. tostring(room.board or ""),
		"w=" .. tostring(room.win or 0),
		"l=" .. tostring(room.lose or 0),
		"pay=" .. tostring(room.pay or 0),
		"ev=" .. tostring(room.ev or ""),
		"wt=" .. table.concat(waiting, ","),
	}, ";")
end

function L.Deserialize(id, serialized)
	local fields = { id = id }
	for kv in tostring(serialized or ""):gmatch("[^;]+") do
		local key, value = kv:match("^(%w+)=(.*)$")
		if key then
			fields[key] = value
		end
	end

	local room = {
		id = id,
		game = fields.g,
		stake = tonumber(fields.s) or 0,
		unit = fields.u == "s" and "s" or "g",
		host = fields.h,
		players = {},
		phase = fields.ph,
		turn = tonumber(fields.t) or 0,
		cur = tonumber(fields.c) or 0,
		rolls = {},
		board = fields.b or "",
		win = tonumber(fields.w) or 0,
		lose = tonumber(fields.l) or 0,
		pay = tonumber(fields.pay) or 0,
		ev = fields.ev,
		waiting = {},
	}

	for name in (fields.p or ""):gmatch("[^,]+") do
		room.players[#room.players + 1] = name
	end
	for name in (fields.wt or ""):gmatch("[^,]+") do
		room.waiting[#room.waiting + 1] = name
	end
	local i = 0
	for value in ((fields.r or "") .. ","):gmatch("([^,]*),") do
		i = i + 1
		room.rolls[i] = tonumber(value)
	end

	return room
end

function L.MakeRollPattern(fmt)
	local source = fmt or "%s rolls %d (%d-%d)"
	local function esc(text)
		return (text:gsub("[%(%)%.%%%+%-%*%?%[%]%^%$]", "%%%0"))
	end
	local parts, order, last = {}, {}, 1
	for st, pos, kind, en in source:gmatch("()%%(%d*)%$?([sd])()") do
		parts[#parts + 1] = esc(source:sub(last, st - 1))
		order[#order + 1] = tonumber(pos) or (#order + 1)
		parts[#parts + 1] = kind == "s" and "(.+)" or "(%d+)"
		last = en
	end
	parts[#parts + 1] = esc(source:sub(last))
	return "^" .. table.concat(parts) .. "$", order
end

function L.ParseRoll(text, pattern, order)
	if type(text) ~= "string" then
		return nil
	end
	local captures = { text:match(pattern) }
	if not captures[1] then
		return nil
	end
	local mapped = {}
	for i, value in ipairs(captures) do
		mapped[(order and order[i]) or i] = value
	end
	local who = mapped[1]
	local value = tonumber(mapped[2])
	local low = tonumber(mapped[3])
	local high = tonumber(mapped[4])
	if not who or not value or not low or not high then
		return nil
	end
	return who, value, low, high
end

function L.NewRoom(id, game, stake, unit, host)
	return {
		id = id,
		game = game,
		stake = math.max(0, math.floor(tonumber(stake) or 0)),
		unit = unit == "s" and "s" or "g",
		host = host,
		players = { host },
		phase = "lobby",
		turn = 0,
		cur = 0,
		rolls = {},
		board = "",
		win = 0,
		lose = 0,
		pay = 0,
		ev = nil,
		waiting = {},
	}
end

function L.Playing(room)
	if type(room) ~= "table" then
		return {}
	end
	local out = {}
	local max = math.min(#(room.players or {}), gameMax(room.game))
	for i = 1, max do
		out[i] = room.players[i]
	end
	return out
end

function L.RollMax(room)
	if type(room) ~= "table" then
		return nil
	end
	if room.game == "deathroll" then
		return room.cur
	end
	if room.game == "highlow" then
		return (room.stake or 0) > 0 and room.stake or 100
	end
	return nil
end

function L.Start(room)
	if type(room) ~= "table" or room.phase == "play" then
		return false
	end
	for _, player in ipairs(room.waiting or {}) do
		room.players[#room.players + 1] = player
	end
	room.waiting = {}
	if #room.players < 2 then
		return false
	end
	room.phase = "play"
	room.turn = 1
	room.rolls = {}
	room.win = 0
	room.lose = 0
	room.pay = 0
	room.cur = room.game == "deathroll" and 1000 or 0
	room.board = room.game == "ttt" and "---------" or ""
	room.ev = "start"
	return true
end

local function valueFor(room, i)
	return room.rolls[i] or 0
end

function L.Finish(room, winner, loser)
	if room.game == "highlow" and winner and loser then
		room.pay = room.stake or 0
	elseif room.game == "highlow" then
		local players = L.Playing(room)
		local hi, lo
		for i = 1, #players do
			if not hi or valueFor(room, i) > valueFor(room, hi) then
				hi = i
			end
			if not lo or valueFor(room, i) < valueFor(room, lo) then
				lo = i
			end
		end
		local tie = false
		for i = 1, #players do
			if i ~= hi and valueFor(room, i) == valueFor(room, hi) then
				tie = true
			end
			if i ~= lo and valueFor(room, i) == valueFor(room, lo) then
				tie = true
			end
		end
		if tie and #players > 1 then
			local top = valueFor(room, hi)
			local bottom = valueFor(room, lo)
			for i = 1, #players do
				if valueFor(room, i) == top or valueFor(room, i) == bottom then
					room.rolls[i] = nil
				end
			end
			room.ev = "tie"
			return "tie"
		end
		winner, loser = hi, lo
		room.pay = (room.stake or 0) > 0 and (valueFor(room, hi) - valueFor(room, lo)) or 0
	else
		room.pay = room.stake or 0
	end
	room.win = winner or 0
	room.lose = loser or 0
	room.phase = "done"
	return "done"
end

function L.ApplyAction(room, from, action, a, b, c)
	if type(room) ~= "table" or room.phase ~= "play" then
		return nil
	end
	local players = L.Playing(room)
	local idx
	for i, player in ipairs(players) do
		if player == from then
			idx = i
			break
		end
	end
	if not idx then
		return nil
	end

	if room.game == "deathroll" and action == "roll" then
		local value, low, high = tonumber(a), tonumber(b), tonumber(c)
		if idx ~= room.turn or low ~= 1 or high ~= room.cur or not value or value < 1 or value > high then
			return nil
		end
		room.ev = "r:" .. L.Short(from) .. ":" .. value .. ":" .. high
		room.rolls[idx] = value
		if value == 1 then
			local prev = (idx - 2) % #players + 1
			return L.Finish(room, #players == 2 and (idx % 2 + 1) or prev, idx)
		end
		room.cur = value
		room.turn = idx % #players + 1
		return "continue"
	end

	if room.game == "highlow" and action == "roll" then
		local value, low, high = tonumber(a), tonumber(b), tonumber(c)
		local max = (room.stake or 0) > 0 and room.stake or 100
		if room.rolls[idx] or low ~= 1 or high ~= max or not value or value < 1 or value > high then
			return nil
		end
		room.rolls[idx] = value
		room.ev = "r:" .. L.Short(from) .. ":" .. value .. ":" .. high
		for i = 1, #players do
			if not room.rolls[i] then
				return "continue"
			end
		end
		return L.Finish(room)
	end

	if room.game == "ttt" and action == "move" then
		local field = tonumber(a)
		if idx ~= room.turn or not field or field < 1 or field > 9 or room.board:sub(field, field) ~= "-" then
			return nil
		end
		local mark = idx == 1 and "X" or "O"
		room.board = room.board:sub(1, field - 1) .. mark .. room.board:sub(field + 1)
		room.ev = "m:" .. L.Short(from) .. ":" .. field
		for _, line in ipairs({
			{ 1, 2, 3 },
			{ 4, 5, 6 },
			{ 7, 8, 9 },
			{ 1, 4, 7 },
			{ 2, 5, 8 },
			{ 3, 6, 9 },
			{ 1, 5, 9 },
			{ 3, 5, 7 },
		}) do
			if
				room.board:sub(line[1], line[1]) == mark
				and room.board:sub(line[2], line[2]) == mark
				and room.board:sub(line[3], line[3]) == mark
			then
				return L.Finish(room, idx, idx % 2 + 1)
			end
		end
		if not room.board:find("-", 1, true) then
			return L.Finish(room, 0, 0)
		end
		room.turn = idx % 2 + 1
		return "continue"
	end

	return nil
end

function L.Timeout(room, who)
	if type(room) ~= "table" or room.phase ~= "play" then
		return nil
	end
	if room.game == "highlow" then
		for i, player in ipairs(L.Playing(room)) do
			if not room.rolls[i] then
				room.ev = "out:" .. L.Short(player)
				room.rolls[i] = 0
			end
		end
		return L.Finish(room)
	end

	local players = L.Playing(room)
	local idx
	for i, player in ipairs(players) do
		if player == who then
			idx = i
			break
		end
	end
	if not idx or idx ~= room.turn then
		return nil
	end
	room.ev = "out:" .. L.Short(players[idx])
	if #players == 2 then
		return L.Finish(room, idx % 2 + 1, idx)
	end
	return L.Finish(room, (idx - 2) % #players + 1, idx)
end

function L.Successor(room, isBot)
	if type(room) ~= "table" then
		return nil
	end
	local host = L.Short(room.host)
	for _, player in ipairs(room.players or {}) do
		if L.Short(player) ~= host and not (isBot and isBot(player)) then
			return player
		end
	end
	for _, player in ipairs(room.waiting or {}) do
		if not (isBot and isBot(player)) then
			return player
		end
	end
	return nil
end

function L.EventText(ev)
	if not ev or ev == "" then
		return nil
	end
	local key, a, b, c = ev:match("^([^:]*):?([^:]*):?([^:]*):?([^:]*)$")
	if key == "r" then
		return string.format("%s rolls %s (1-%s)", a, b, c)
	elseif key == "m" then
		return string.format("%s takes field %s", a, b)
	elseif key == "tie" then
		return "A tie - the tied players roll again."
	elseif key == "out" then
		return string.format("%s gave up (no answer in time).", a)
	elseif key == "left" then
		return string.format("%s left the table.", a)
	elseif key == "join" then
		return string.format("%s joined.", a)
	elseif key == "host" then
		return string.format("%s is the new host.", a)
	elseif key == "stake" then
		return string.format("The host changed the stake to %s%s.", tostring(a or 0), b == "s" and "s" or "g")
	elseif key == "start" then
		return "The game starts."
	end
	return nil
end

function L.Payment(room)
	if type(room) ~= "table" then
		return nil, nil, 0
	end
	local winner = room.players and room.players[room.win]
	local loser = room.players and room.players[room.lose]
	local pay = tonumber(room.pay) or 0
	if not winner or not loser or pay <= 0 then
		return nil, nil, 0
	end
	return winner, loser, pay * (L.UNIT[room.unit] or L.UNIT.g)
end

function L.CountGame(stats, room, meShort)
	stats = stats or {}
	if type(room) ~= "table" then
		return stats
	end
	local game = GAME[room.game]
	if not game then
		return stats
	end
	local idx
	for i, player in ipairs(room.players or {}) do
		if i <= game.max and L.Short(player) == meShort then
			idx = i
			break
		end
	end
	if not idx then
		return stats
	end
	stats[room.game] = stats[room.game] or { w = 0, l = 0, d = 0, gw = 0, gl = 0 }
	local entry = stats[room.game]
	local _, _, copper = L.Payment(room)
	if room.win == idx then
		entry.w = entry.w + 1
		entry.gw = entry.gw + copper
	elseif room.lose == idx then
		entry.l = entry.l + 1
		entry.gl = entry.gl + copper
	elseif (room.win or 0) == 0 and (room.lose or 0) == 0 then
		entry.d = entry.d + 1
	end
	return stats
end
