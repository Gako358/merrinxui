local addonName, ns = ...

local BuffReminderLogic = {}
ns.BuffReminderLogic = BuffReminderLogic

local L = BuffReminderLogic

-- lines: every spell that satisfies the buff, one list of ranks (lowest first) per spell name.
-- Auras are matched by the name of each line's first rank, which covers every rank of that line.
-- off: starts disabled.
L.BUFFS = {
	DRUID = {
		{
			key = "mark",
			lines = { { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, { 21849, 21850 } },
			group = true,
			groupLine = 2,
		},
		{ key = "thorns", lines = { { 467, 782, 1075, 8914, 9756, 9910 } }, group = true, groupOff = true },
		{ key = "omen", lines = { { 16864 } }, off = true },
	},
	PRIEST = {
		{
			key = "fortitude",
			lines = { { 1243, 1244, 1245, 2791, 10937, 10938 }, { 21562, 21564 } },
			group = true,
			groupLine = 2,
		},
		{ key = "innerFire", lines = { { 588, 7128, 602, 1006, 10951, 10952 } } },
		{
			key = "divineSpirit",
			lines = { { 14752, 14818, 14819, 27841 }, { 27681 } },
			group = true,
			groupLine = 2,
			groupOff = true,
			manaOnly = true,
		},
	},
	MAGE = {
		{
			key = "intellect",
			lines = { { 1459, 1460, 1461, 10156, 10157 }, { 23028 } },
			group = true,
			groupLine = 2,
			manaOnly = true,
		},
		{
			key = "mageArmor",
			lines = { { 168, 7300, 7301 }, { 7302, 7320, 10219, 10220 }, { 6117, 22782, 22783 } },
		},
	},
	WARRIOR = {
		{ key = "battleShout", lines = { { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } } },
	},
	PALADIN = {
		{
			key = "blessing",
			lines = {
				{ 19740, 19834, 19835, 19836, 19837, 19838, 25291 },
				{ 19742, 19850, 19852, 19853, 19854, 25290 },
				{ 20217 },
				{ 1038 },
				{ 19977, 19978, 19979 },
				{ 25782, 25916 },
				{ 25894, 25918 },
				{ 25898 },
				{ 25895 },
				{ 25890 },
			},
			group = true,
			groupOff = true,
		},
	},
	WARLOCK = {
		{ key = "demonArmor", lines = { { 687, 696 }, { 706, 1086, 11733, 11734, 11735 } } },
	},
	SHAMAN = {
		{ key = "lightningShield", lines = { { 324, 325, 905, 945, 8134, 10431, 10432 } } },
	},
	HUNTER = {
		{
			key = "aspect",
			lines = {
				{ 13165, 14318, 14319, 14320, 14321, 14322, 25296 },
				{ 13163 },
				{ 5118 },
				{ 13159 },
				{ 20043, 20190 },
				{ 13161 },
			},
		},
		{ key = "trueshot", lines = { { 19506, 20905, 20906 } }, off = true },
	},
}

L.EXTRAS = {
	{ key = "tracking", kind = "tracking", lines = { { 2580 }, { 2383 }, { 2481 } } },
	{ key = "weaponEnchant", kind = "weaponEnchant", classes = { ROGUE = true, SHAMAN = true } },
}

function L.ForClass(class)
	return L.BUFFS[class] or {}
end

function L.Extras(class)
	local out = {}
	for _, extra in ipairs(L.EXTRAS) do
		if extra.classes == nil or extra.classes[class] == true then
			out[#out + 1] = extra
		end
	end
	return out
end

local function lineKnown(line, isKnown)
	for _, id in ipairs(line) do
		if isKnown(id) then
			return true
		end
	end
	return false
end

function L.Known(buff, isKnown)
	for _, line in ipairs(buff.lines) do
		if lineKnown(line, isKnown) then
			return true
		end
	end
	return false
end

function L.CastLine(buff, isKnown, preferred)
	if preferred and buff.lines[preferred] and lineKnown(buff.lines[preferred], isKnown) then
		return preferred
	end
	for i, line in ipairs(buff.lines) do
		if lineKnown(line, isKnown) then
			return i
		end
	end
	return nil
end

-- aura: the aura data of one line, or nil when that line is not on the player.
function L.Status(aura, now, lowSeconds)
	if aura == nil then
		return "missing", 0
	end
	local duration, expires = aura.duration, aura.expirationTime
	if type(duration) ~= "number" or type(expires) ~= "number" or duration <= 0 or expires <= 0 then
		return "ok", nil
	end
	local remaining = math.max(0, expires - now)
	if remaining <= lowSeconds then
		return "low", remaining
	end
	return "ok", remaining
end

function L.TrackingStatus(activeId, knownIds)
	if type(knownIds) ~= "table" or #knownIds == 0 then
		return nil
	end
	if type(activeId) == "number" then
		for _, id in ipairs(knownIds) do
			if id == activeId then
				return "ok"
			end
		end
	end
	return "missing"
end

function L.WeaponStatus(has, expirationMs, lowSeconds)
	if has ~= true then
		return "missing", 0
	end
	local remaining = math.max(0, (tonumber(expirationMs) or 0) / 1000)
	if remaining <= (tonumber(lowSeconds) or 0) then
		return "low", remaining
	end
	return "ok", remaining
end

function L.Snoozed(snoozes, key, now)
	if type(snoozes) ~= "table" then
		return false
	end
	local untilAt = snoozes[key]
	return type(untilAt) == "number" and type(now) == "number" and now < untilAt
end

local RANK = { ok = 3, low = 2, missing = 1 }

-- states: { { state, remaining } } of the lines of one buff.
function L.Best(states)
	local bestState, bestRemaining = "missing", 0
	for _, s in ipairs(states) do
		local state, remaining = s[1], s[2]
		if RANK[state] > RANK[bestState] then
			bestState, bestRemaining = state, remaining
		elseif state == bestState and state ~= "missing" then
			if remaining == nil or (bestRemaining ~= nil and remaining > bestRemaining) then
				bestRemaining = remaining
			end
		end
	end
	return bestState, bestRemaining
end

function L.FormatTime(seconds)
	if type(seconds) ~= "number" then
		return ""
	end
	seconds = math.floor(seconds + 0.5)
	if seconds >= 60 then
		return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
	end
	return seconds .. "s"
end

-- Keys whose state just became missing or low.
function L.Alerts(prev, cur)
	local out = {}
	for key, state in pairs(cur) do
		if state ~= "ok" and prev[key] ~= state and not (state == "low" and prev[key] == "missing") then
			out[#out + 1] = key
		end
	end
	return out
end

L.MANA_CLASSES =
	{ DRUID = true, HUNTER = true, MAGE = true, PALADIN = true, PRIEST = true, SHAMAN = true, WARLOCK = true }

function L.UsesMana(classFile)
	return L.MANA_CLASSES[classFile] == true
end

function L.Applies(buff, classFile)
	if buff.manaOnly and not L.UsesMana(classFile) then
		return false
	end
	return true
end

function L.GroupKey(kind, key)
	return kind .. ":" .. key
end

function L.GroupEnabled(groupBuffs, buff)
	local on = nil
	if type(groupBuffs) == "table" then
		on = groupBuffs[buff.key]
	end
	if on == nil then
		return not buff.groupOff
	end
	return on
end

function L.GroupBuffs(classSet)
	local classes = {}
	for class in pairs(classSet or {}) do
		classes[#classes + 1] = class
	end
	table.sort(classes)
	local out = {}
	for _, class in ipairs(classes) do
		for _, buff in ipairs(L.BUFFS[class] or {}) do
			if buff.group == true then
				out[#out + 1] = { class = class, buff = buff }
			end
		end
	end
	return out
end

function L.GroupCastLine(buff, isKnown)
	local index = buff.groupLine
	local line = index and buff.lines[index]
	if line and lineKnown(line, isKnown) then
		return index
	end
	return nil
end

function L.GroupUnits(inRaid, count)
	local out = {}
	if type(count) ~= "number" or count <= 0 then
		return out
	end
	if inRaid then
		for i = 1, count do
			out[#out + 1] = "raid" .. i
		end
	else
		for i = 1, count - 1 do
			out[#out + 1] = "party" .. i
		end
	end
	return out
end

local function firstTarget(members, subgroup)
	local firstInRange, firstMissing = nil, nil
	for _, m in ipairs(members) do
		if m.missing and (subgroup == nil or (m.subgroup or 1) == subgroup) then
			if firstMissing == nil then
				firstMissing = m.unit
			end
			if m.inRange and firstInRange == nil then
				firstInRange = m.unit
			end
		end
	end
	return firstInRange or firstMissing
end

function L.PickTarget(members, groupCast)
	local count, names = 0, {}
	for _, m in ipairs(members) do
		if m.missing then
			count = count + 1
			names[#names + 1] = m.name
		end
	end
	if count == 0 then
		return 0, nil, {}
	end
	if not groupCast then
		return count, firstTarget(members), names
	end
	local counts = {}
	for _, m in ipairs(members) do
		if m.missing then
			local sg = m.subgroup or 1
			counts[sg] = (counts[sg] or 0) + 1
		end
	end
	local subgroups = {}
	for sg in pairs(counts) do
		subgroups[#subgroups + 1] = sg
	end
	table.sort(subgroups)
	local bestSg, bestCount = 1, -1
	for _, sg in ipairs(subgroups) do
		if counts[sg] > bestCount then
			bestSg, bestCount = sg, counts[sg]
		end
	end
	return count, firstTarget(members, bestSg), names
end
