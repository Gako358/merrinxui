local addonName, ns = ...

local L = {}
ns.ProfessionTrainingLogic = L

L.RANKS = { "Apprentice", "Journeyman", "Expert", "Artisan" }
L.CAP = { 75, 150, 225, 300 }
local DEFAULT_SKILL = { 0, 50, 125, 200 }
local MAX_TRAINERS = 5

local RANK_SPELLS = {
	[2021] = { "blacksmithing", 2 },
	[2154] = { "leatherworking", 2 },
	[2280] = { "alchemy", 2 },
	[2373] = { "herbalism", 2 },
	[2552] = { "cooking", 3 },
	[2582] = { "mining", 2 },
	[3280] = { "firstaid", 2 },
	[3412] = { "cooking", 2 },
	[3465] = { "alchemy", 3 },
	[3539] = { "blacksmithing", 3 },
	[3568] = { "mining", 3 },
	[3571] = { "herbalism", 3 },
	[3812] = { "leatherworking", 3 },
	[3912] = { "tailoring", 2 },
	[3913] = { "tailoring", 3 },
	[4040] = { "engineering", 2 },
	[4041] = { "engineering", 3 },
	[7415] = { "enchanting", 2 },
	[7416] = { "enchanting", 3 },
	[7734] = { "fishing", 2 },
	[7736] = { "fishing", 3 },
	[7925] = { "firstaid", 3 },
	[8619] = { "skinning", 2 },
	[8620] = { "skinning", 3 },
	[9786] = { "blacksmithing", 4 },
	[10249] = { "mining", 4 },
	[10663] = { "leatherworking", 4 },
	[10769] = { "skinning", 4 },
	[10847] = { "firstaid", 4 },
	[11612] = { "alchemy", 4 },
	[11994] = { "herbalism", 4 },
	[12181] = { "tailoring", 4 },
	[12657] = { "engineering", 4 },
	[13921] = { "enchanting", 4 },
	[18249] = { "fishing", 4 },
	[18261] = { "cooking", 4 },
	[19886] = { "cooking", 3 },
	[19887] = { "cooking", 4 },
	[19889] = { "fishing", 3 },
	[19890] = { "fishing", 4 },
	[19902] = { "firstaid", 4 },
	[19903] = { "firstaid", 3 },
}
L.RANK_SPELLS = RANK_SPELLS

local STEMS = {
	{ "alchem", "alchemy" },
	{ "blacksmith", "blacksmithing" },
	{ "enchant", "enchanting" },
	{ "engineer", "engineering" },
	{ "leatherwork", "leatherworking" },
	{ "tailor", "tailoring" },
	{ "cook", "cooking" },
	{ "first aid", "firstaid" },
	{ "herbalis", "herbalism" },
	{ "mining", "mining" },
	{ "miner", "mining" },
	{ "skinn", "skinning" },
	{ "fish", "fishing" },
}
L.STEMS = STEMS

local RANK_WORDS = { journeyman = 2, expert = 3, artisan = 4 }
L.RANK_WORDS = RANK_WORDS

function L.RankFromMaxSkill(cap)
	cap = tonumber(cap) or 0
	local rank = 0
	for i, c in ipairs(L.CAP) do
		if cap >= c then
			rank = i
		end
	end
	if rank == 0 and cap > 0 then
		rank = 1
	end
	return rank
end

local function forMe(entryFaction, faction)
	return entryFaction == nil or entryFaction == "AH" or entryFaction == "" or entryFaction == faction
end

function L.Places(list, seenList, faction)
	local out, have = {}, {}
	for _, e in ipairs(seenList or {}) do
		if type(e) == "table" and e[1] and not have[e[1]] then
			have[e[1]] = true
			out[#out + 1] = { name = e[1], zone = e[2], x = e[3], y = e[4], seen = true }
		end
	end
	for _, e in ipairs(list or {}) do
		if type(e) == "table" and e[1] and forMe(e[5], faction) and not have[e[1]] then
			have[e[1]] = true
			out[#out + 1] = { name = e[1], zone = e[2], x = e[3], y = e[4] }
		end
	end
	return out
end

function L.Steps(shipped, seen, faction)
	shipped = type(shipped) == "table" and shipped or {}
	seen = type(seen) == "table" and seen or {}
	local steps = {}
	for rank = 2, 4 do
		local d = shipped[rank] or {}
		local step = { rank = rank, skill = d.skill or DEFAULT_SKILL[rank], level = d.level or 0 }
		step.trainers = L.Places(d.trainers, seen[rank], faction)
		if d.book then
			local sellers = L.Places(d.book.sellers, nil, faction)
			if #sellers > 0 then
				step.book = { id = d.book.id, name = d.book.name, sellers = sellers }
			end
		end
		if d.quest then
			local givers = L.Places(d.quest.givers, nil, faction)
			if #givers > 0 then
				step.quest = { id = d.quest.id, name = d.quest.name, givers = givers }
			end
		end
		steps[#steps + 1] = step
	end
	return steps
end

function L.RankOfService(spellID, name, sub)
	local r = spellID and RANK_SPELLS[spellID]
	if r then
		return r[1], r[2]
	end
	if type(name) ~= "string" then
		return nil
	end
	local text = (name .. " " .. (type(sub) == "string" and sub or "")):lower()
	local rank
	for word, n in pairs(RANK_WORDS) do
		if text:find(word, 1, true) then
			rank = n
		end
	end
	if not rank then
		return nil
	end
	for _, s in ipairs(STEMS) do
		if text:find(s[1], 1, true) then
			return s[2], rank
		end
	end
	return nil
end

function L.RememberTrainer(store, key, rank, who, zone, x, y)
	if type(store) ~= "table" or type(who) ~= "string" or who == "" then
		return false
	end

	store[key] = type(store[key]) == "table" and store[key] or {}
	store[key][rank] = type(store[key][rank]) == "table" and store[key][rank] or {}
	local list = store[key][rank]

	for _, e in ipairs(list) do
		if e[1] == who then
			local changed = e[2] ~= zone or e[3] ~= x or e[4] ~= y
			e[2], e[3], e[4] = zone, x, y
			return changed
		end
	end

	if #list >= 6 then
		return false
	end
	list[#list + 1] = { who, zone, x, y }
	return true
end

local function placeText(p)
	local s = p.name .. "  |cff999999" .. (p.zone or "?")
	if p.x then
		s = s .. string.format(" (%.0f, %.0f)", p.x, p.y)
	end
	s = s .. "|r"
	if p.seen then
		s = s .. "  |cff8cccffseen in Forever|r"
	end
	return s
end

function L.Lines(name, rank, skill, cap, steps)
	local lines = {}
	local function add(text, colorKey, indent, place, current)
		lines[#lines + 1] =
			{ text = text, colorKey = colorKey or "text", indent = indent or 0, place = place, current = current }
	end

	rank = rank or 0
	if rank == 0 then
		add("You have not learned " .. name .. ".", "dim")
		add("Apprentice (1 - 75): any " .. name .. " trainer.", "text")
	elseif rank >= 4 then
		add(string.format("Your skill: %d / %d - you have the highest rank.", skill or 0, cap or 300), "good")
	else
		add(string.format("Your skill: %d / %d", skill or 0, cap or 0), "text")
	end
	add(" ")

	local nextRank = math.max(rank, 1) + 1
	for _, step in ipairs(steps or {}) do
		local done = rank >= step.rank
		local current = step.rank == nextRank
		local head = string.format("%s  (%d - %d)", L.RANKS[step.rank], L.CAP[step.rank - 1], L.CAP[step.rank])
		if done then
			head = head .. "  - learned"
		elseif current then
			head = head .. "  - your next step"
		end
		add(head, done and "done" or (current and "current" or "head"), 0, nil, current)

		local need = "Needs skill " .. step.skill
		if step.level and step.level > 0 then
			need = need .. " and level " .. step.level
		end
		local ready = skill and skill >= step.skill
		add(need .. (current and ready and "  |cff4dd95aready|r" or "") .. ".", "dim", 10, nil, current)

		if #step.trainers > 0 then
			add(step.book and "Or a trainer:" or "Trainer:", "text", 10, nil, current)
			for i, p in ipairs(step.trainers) do
				if i > MAX_TRAINERS then
					local more = #step.trainers - MAX_TRAINERS
					add(
						string.format("+ %d more %s trainer%s", more, name, more == 1 and "" or "s"),
						"dim",
						20,
						nil,
						current
					)
					break
				end
				add(placeText(p), p.seen and "seen" or "text", 20, p, current)
			end
		end
		if step.book then
			add("Book: |cffffffff" .. step.book.name .. "|r, sold by:", "text", 10, nil, current)
			for _, p in ipairs(step.book.sellers) do
				add(placeText(p), p.seen and "seen" or "text", 20, p, current)
			end
		end
		if step.quest then
			add("Quest: |cffffffff" .. step.quest.name .. "|r, from:", "text", 10, nil, current)
			for _, p in ipairs(step.quest.givers) do
				add(placeText(p), p.seen and "seen" or "text", 20, p, current)
			end
		end
		if #step.trainers == 0 and not step.book and not step.quest then
			add("Not known yet for your faction.", "dim", 10, nil, current)
		end
		add(" ")
	end
	add("Click a place to put a pin on your map.", "dim")
	return lines
end
