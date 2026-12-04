local addonName, ns = ...

local GuildLogic = {}
ns.GuildLogic = GuildLogic

GuildLogic.PREFIX = "OFAGuildPos"
GuildLogic.OPENMAP_PREFIX = "OpenMapLoc"
GuildLogic.VERSION_PREFIX = "MerrinxUIVer"

GuildLogic.SEND_EVERY = 5
GuildLogic.ALIVE_EVERY = 60
GuildLogic.FORGET = 180
GuildLogic.OPENMAP_FORGET = 150
GuildLogic.MOVE_EPSILON = 0.002

local MAX_MSG = 255

function GuildLogic.Token(n)
	return string.format("%06x", n)
end

function GuildLogic.EncodePosition(map, x, y, class, level, token)
	return string.format(
		"P\t%d\t%d\t%d\t%s\t%d\t%s",
		map,
		math.floor(x * 10000 + 0.5),
		math.floor(y * 10000 + 0.5),
		class or "",
		level or 0,
		token or ""
	)
end

local function tooLong(msg)
	return type(msg) ~= "string" or #msg > MAX_MSG
end

function GuildLogic.Decode(msg)
	if tooLong(msg) then
		return nil
	end

	if msg == "X" then
		return { kind = "X" }
	end
	if msg == "Q" then
		return { kind = "Q" }
	end

	local map, x, y, class, level, token = msg:match("^P\t(%d+)\t(%d+)\t(%d+)\t(%u*)\t(%d+)\t?(%x*)")
	if map ~= nil then
		map, x, y, level = tonumber(map), tonumber(x), tonumber(y), tonumber(level)
		if map == nil or map <= 0 or x == nil or y == nil or level == nil then
			return nil
		end
		x = x / 10000
		y = y / 10000
		if x < 0 or x > 1 or y < 0 or y > 1 then
			return nil
		end
		return {
			kind = "P",
			map = map,
			x = x,
			y = y,
			class = class,
			level = level,
			token = token or "",
		}
	end

	local key
	key, class, level, token = msg:match("^I\t([%w_]+)\t(%u*)\t(%d+)\t?(%x*)")
	if key ~= nil then
		level = tonumber(level)
		if level == nil then
			return nil
		end
		return {
			kind = "I",
			key = key,
			class = class,
			level = level,
			token = token or "",
		}
	end

	return nil
end

function GuildLogic.DecodeOpenMap(msg)
	if tooLong(msg) then
		return nil
	end
	if msg == "L0" then
		return { kind = "L0" }
	end

	local map, x, y, class, level = msg:match("^L1\t(%d+)\t(%d+%.?%d*)\t(%d+%.?%d*)\t(%u*)\t(%d+)$")
	if map == nil then
		return nil
	end

	map, x, y, level = tonumber(map), tonumber(x), tonumber(y), tonumber(level)
	if map == nil or map <= 0 or x == nil or y == nil or level == nil then
		return nil
	end
	if x < 0 or x > 1 or y < 0 or y > 1 then
		return nil
	end

	return { kind = "L1", map = map, x = x, y = y, class = class, level = level }
end

function GuildLogic.ShouldSend(last, now, map, x, y)
	if type(last) ~= "table" then
		return true
	end
	if last.map ~= map then
		return true
	end
	if math.abs((last.x or 0) - x) > GuildLogic.MOVE_EPSILON then
		return true
	end
	if math.abs((last.y or 0) - y) > GuildLogic.MOVE_EPSILON then
		return true
	end
	if (now - (last.t or 0)) >= GuildLogic.ALIVE_EVERY then
		return true
	end
	return false
end

function GuildLogic.Expired(t, now, forget)
	if type(t) ~= "number" or type(now) ~= "number" then
		return true
	end
	return (now - t) > forget
end

local function short(name)
	if type(name) ~= "string" then
		return nil
	end
	return name:match("^[^-]+")
end

function GuildLogic.IsSelf(sender, me)
	if type(sender) ~= "string" or type(me) ~= "string" then
		return false
	end
	if sender == me then
		return true
	end
	return short(sender) == short(me)
end

function GuildLogic.EncodeVersion(kind, ver)
	return tostring(kind) .. "\t" .. tostring(ver)
end

function GuildLogic.DecodeVersion(msg)
	if tooLong(msg) then
		return nil
	end
	local kind, ver = msg:match("^([QV])\t(.+)$")
	if kind == nil then
		return nil
	end
	return kind, ver
end

local function parseVersion(v)
	if type(v) ~= "string" then
		return { 0 }, ""
	end

	local main, suffix = v:match("^([%d%.]+)%-([^%s]+)$")
	if main == nil then
		main = v:match("^([%d%.]+)$")
		suffix = ""
	end
	if main == nil then
		return { 0 }, ""
	end

	local nums = {}
	for n in main:gmatch("%d+") do
		nums[#nums + 1] = tonumber(n)
	end
	if #nums == 0 then
		nums[1] = 0
	end

	return nums, suffix
end

local function cmpNums(a, b)
	for i = 1, math.max(#a, #b) do
		local x, y = a[i] or 0, b[i] or 0
		if x ~= y then
			return x < y and -1 or 1
		end
	end
	return 0
end

function GuildLogic.CompareVersions(a, b)
	local numsA, suffixA = parseVersion(a)
	local numsB, suffixB = parseVersion(b)

	local cmp = cmpNums(numsA, numsB)
	if cmp ~= 0 then
		return cmp
	end

	local hasSuffixA = suffixA ~= ""
	local hasSuffixB = suffixB ~= ""
	if hasSuffixA ~= hasSuffixB then
		return hasSuffixA and -1 or 1
	end
	if suffixA == suffixB then
		return 0
	end
	return suffixA < suffixB and -1 or 1
end
