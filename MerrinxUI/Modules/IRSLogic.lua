local addonName, ns = ...

local IRSLogic = {
	MAX_SNAPSHOTS = 20,
	MAX_CHARACTERS = 200,
	SPACING = 5,
	TIMEOUT = 15,
	FOREIGN_WAIT = 5,
	MAX_SAFE = 9007199254740991,
	MAX_DISPLAY = 400,
}
ns.IRSLogic = IRSLogic

local MAX_SAFE = IRSLogic.MAX_SAFE
local MAX_DISPLAY = IRSLogic.MAX_DISPLAY
local SPACING = IRSLogic.SPACING
local TIMEOUT = IRSLogic.TIMEOUT
local FOREIGN_WAIT = IRSLogic.FOREIGN_WAIT
local MAX_SNAPSHOTS = IRSLogic.MAX_SNAPSHOTS
local MAX_CHARACTERS = IRSLogic.MAX_CHARACTERS

IRSLogic.GROUPS = {
	{ key = "income", label = "Recorded income" },
	{ key = "spending", label = "Spending" },
	{ key = "auctions", label = "Auction activity" },
	{ key = "professions", label = "Professions" },
	{ key = "activity", label = "Activity" },
}

IRSLogic.DEFS = {
	{ key = "acquired", id = 328, label = "Total gold acquired", group = "income", money = true },
	{ key = "peak", id = 334, label = "Most gold ever owned", group = "income", money = true },
	{ key = "looted", id = 333, label = "Gold looted", group = "income", money = true },
	{ key = "questGold", id = 326, label = "Quest rewards", group = "income", money = true },
	{ key = "vendorGold", id = 921, label = "Vendor sales", group = "income", money = true },
	{ key = "auctionGold", id = 919, label = "Auction earnings", group = "income", money = true },
	{ key = "perDay", id = 753, label = "Average earned per day", group = "income", money = true },

	{ key = "travel", id = 1146, label = "Travel", group = "spending", money = true },
	{ key = "postage", id = 1148, label = "Postage", group = "spending", money = true },
	{ key = "barber", id = 1147, label = "Barber shops", group = "spending", money = true },
	{ key = "respec", id = 1150, label = "Talent respecs", group = "spending", money = true },

	{ key = "posted", id = 329, label = "Auctions posted", group = "auctions" },
	{ key = "purchased", id = 330, label = "Auction purchases", group = "auctions" },
	{ key = "largestSale", id = 332, label = "Largest auction sale", group = "auctions", money = true },
	{ key = "largestBid", id = 331, label = "Largest auction bid", group = "auctions", money = true },

	{ key = "quests", id = 98, label = "Quests completed", group = "activity" },
	{ key = "kills", id = 107, label = "Creatures killed", group = "activity" },
	{ key = "dungeons", id = 932, label = "Dungeons entered", group = "activity" },
	{ key = "deaths", id = 60, label = "Total deaths", group = "activity" },
	{ key = "flights", id = 349, label = "Flight paths taken", group = "activity" },
	{ key = "honorKills", id = 588, label = "Honorable kills", group = "activity" },
	{ key = "disenchanted", id = 181, label = "Items disenchanted", group = "activity" },
	{ key = "disenchantMats", id = 183, label = "Disenchant materials", group = "activity" },
	{ key = "fish", id = 1518, label = "Fish caught", group = "activity" },

	{ key = "firstAid", id = 281, label = "First Aid", group = "professions" },
	{ key = "cooking", id = 1524, label = "Cooking", group = "professions" },
	{ key = "fishing", id = 1519, label = "Fishing", group = "professions" },
	{ key = "alchemy", id = 1527, label = "Alchemy", group = "professions" },
	{ key = "blacksmithing", id = 1532, label = "Blacksmithing", group = "professions" },
	{ key = "enchanting", id = 1535, label = "Enchanting", group = "professions" },
	{ key = "leatherworking", id = 1536, label = "Leatherworking", group = "professions" },
	{ key = "mining", id = 1537, label = "Mining", group = "professions" },
	{ key = "herbalism", id = 1538, label = "Herbalism", group = "professions" },
	{ key = "skinning", id = 1541, label = "Skinning", group = "professions" },
	{ key = "tailoring", id = 1542, label = "Tailoring", group = "professions" },
	{ key = "engineering", id = 1544, label = "Engineering", group = "professions" },
}

local BY_KEY = {}
for _, def in ipairs(IRSLogic.DEFS) do
	BY_KEY[def.key] = def
end
IRSLogic.BY_KEY = BY_KEY

IRSLogic.REASONS = {
	notReported = "Not reported",
	unreadable = "Unreadable value",
	readError = "Read error",
	unsupported = "Not supported by this client",
	apiUnavailable = "Statistics API unavailable",
}

local function trim(s)
	return s:match("^%s*(.-)%s*$")
end

local function stripColorCodes(s)
	local out = s:gsub("|c%x%x%x%x%x%x%x%x", "")
	out = out:gsub("|r", "")
	return out
end

local function splitBySeparator(s, sep)
	local groups = {}
	for g in s:gmatch("[^" .. sep .. "]+") do
		table.insert(groups, g)
	end
	if table.concat(groups, sep) ~= s then
		return nil
	end
	return groups
end

local function parseGroupedInteger(s)
	if type(s) ~= "string" then
		return nil
	end
	if s:match("^%d+$") then
		local n = tonumber(s)
		if n and n >= 0 and n <= MAX_SAFE then
			return n
		end
		return nil
	end
	for _, sep in ipairs({ ",", "." }) do
		local groups = splitBySeparator(s, sep)
		if groups and #groups >= 2 then
			local valid = true
			for i, g in ipairs(groups) do
				if not g:match("^%d+$") then
					valid = false
					break
				end
				if i == 1 then
					if #g < 1 or #g > 3 then
						valid = false
						break
					end
				elseif #g ~= 3 then
					valid = false
					break
				end
			end
			if valid then
				local n = tonumber(table.concat(groups))
				if n and n >= 0 and n <= MAX_SAFE then
					return n
				end
			end
		end
	end
	return nil
end

local function parseMoneyMarkup(s)
	local sum = 0
	local count = 0
	local ok = true
	local remainder = s:gsub("([%d,%.]+)%s*|([TA])([^|]*)|[ta]", function(digits, _, body)
		local lowerBody = body:lower()
		local unit
		if lowerBody:find("gold") then
			unit = 10000
		elseif lowerBody:find("silver") then
			unit = 100
		elseif lowerBody:find("copper") then
			unit = 1
		end
		if unit == nil then
			ok = false
			return nil
		end
		local n = parseGroupedInteger(digits)
		if n == nil then
			ok = false
			return nil
		end
		sum = sum + n * unit
		count = count + 1
		return ""
	end)
	if not ok or count == 0 then
		return nil
	end
	if not remainder:match("^%s*$") then
		return nil
	end
	if sum < 0 or sum > MAX_SAFE then
		return nil
	end
	return sum
end

local function parseDisplay(s)
	local text = s:gsub("|T[^|]*|t", "")
	text = text:gsub("|A[^|]*|a", "")
	text = text:gsub("%s+", " ")
	text = trim(text)
	if text:find("%d") and #text <= MAX_DISPLAY then
		return text
	end
	return nil
end

function IRSLogic.Parse(raw, money)
	if raw == nil then
		return nil, "notReported"
	end
	if type(raw) == "number" then
		if raw == math.floor(raw) and raw >= 0 and raw <= MAX_SAFE then
			return { number = raw }
		end
		return nil, "unreadable"
	end
	if type(raw) ~= "string" then
		return nil, "unreadable"
	end

	local trimmed = trim(raw)
	if trimmed == "" or trimmed == "-" or trimmed == "--" then
		return nil, "notReported"
	end

	local tn = tonumber(trimmed)
	if tn ~= nil then
		if tn == math.floor(tn) and tn >= 0 and tn <= MAX_SAFE then
			return { number = tn }
		end
		local grouped = parseGroupedInteger(trimmed)
		if grouped ~= nil then
			return { number = grouped }
		end
		return nil, "unreadable"
	end

	local stripped = stripColorCodes(trimmed)

	if money then
		local coinSum = parseMoneyMarkup(stripped)
		if coinSum ~= nil then
			return { number = coinSum }
		end
	end

	local grouped = parseGroupedInteger(stripped)
	if grouped ~= nil then
		return { number = grouped }
	end

	local display = parseDisplay(stripped)
	if display ~= nil then
		return { display = display }
	end

	return nil, "unreadable"
end

function IRSLogic.Read(getter, defs, opts)
	opts = opts or {}
	local meta = opts.meta or {}
	local own = meta.own == true
	local snap = {
		guid = meta.guid,
		name = meta.name,
		class = meta.class,
		level = meta.level,
		guild = meta.guild,
		at = meta.at,
		build = meta.build,
		own = own,
		values = {},
		unavailable = {},
		available = 0,
		wallet = own and opts.wallet or nil,
	}

	for _, def in ipairs(defs or {}) do
		local reason
		if type(getter) ~= "function" then
			reason = "apiUnavailable"
		elseif type(opts.isValid) == "function" and opts.isValid(def.id) == false then
			reason = "unsupported"
		else
			local ok, raw = pcall(getter, def.id)
			if not ok then
				reason = "readError"
			else
				local entry, parseReason = IRSLogic.Parse(raw, def.money)
				if entry ~= nil then
					snap.values[def.key] = entry
					snap.available = snap.available + 1
				else
					reason = parseReason
				end
			end
		end
		if reason ~= nil then
			snap.unavailable[def.key] = reason
		end
	end

	return snap
end

function IRSLogic.Capturable(snap)
	return (snap.available or 0) > 0 or type(snap.wallet) == "number"
end

function IRSLogic.Save(store, snap, now)
	if not IRSLogic.Capturable(snap) or type(snap.guid) ~= "string" then
		return false
	end

	store.characters = type(store.characters) == "table" and store.characters or {}
	local guid = snap.guid
	local ch = store.characters[guid]
	if type(ch) ~= "table" then
		ch = { firstSeen = now, snapshots = {} }
		store.characters[guid] = ch
	end

	ch.lastSeen = now
	if snap.name ~= nil then
		ch.name = snap.name
	end
	if snap.class ~= nil then
		ch.class = snap.class
	end
	if snap.level ~= nil then
		ch.level = snap.level
	end
	if snap.guild ~= nil then
		ch.guild = snap.guild
	end

	ch.snapshots = type(ch.snapshots) == "table" and ch.snapshots or {}
	table.insert(ch.snapshots, snap)
	while #ch.snapshots > MAX_SNAPSHOTS do
		table.remove(ch.snapshots, 1)
	end

	IRSLogic.Evict(store, MAX_CHARACTERS, guid)
	return true
end

function IRSLogic.Evict(store, limit, keep)
	store.characters = type(store.characters) == "table" and store.characters or {}
	local evicted = {}

	while true do
		local count = 0
		for _ in pairs(store.characters) do
			count = count + 1
		end
		if count <= limit then
			break
		end

		local victim
		for guid, ch in pairs(store.characters) do
			if guid ~= keep then
				if victim == nil then
					victim = guid
				else
					local vLast = store.characters[victim].lastSeen or 0
					local cLast = ch.lastSeen or 0
					if cLast < vLast or (cLast == vLast and guid < victim) then
						victim = guid
					end
				end
			end
		end
		if victim == nil then
			break
		end

		store.characters[victim] = nil
		table.insert(evicted, victim)
	end

	return evicted
end

function IRSLogic.Delete(store, guid)
	if type(store.characters) ~= "table" or store.characters[guid] == nil then
		return false
	end
	store.characters[guid] = nil
	return true
end

function IRSLogic.ForgetAll(store)
	store.characters = {}
end

function IRSLogic.Increase(prev, snap)
	if type(prev) ~= "table" or type(snap) ~= "table" then
		return nil
	end
	if prev.build == nil or prev.build ~= snap.build then
		return nil
	end

	local prevVal = prev.values and prev.values.acquired and prev.values.acquired.number
	local newVal = snap.values and snap.values.acquired and snap.values.acquired.number
	if type(prevVal) ~= "number" or type(newVal) ~= "number" then
		return nil
	end
	if newVal < prevVal then
		return nil
	end

	return newVal - prevVal
end

function IRSLogic.NewThrottle()
	return { pending = nil, queued = nil, lastSentAt = nil, foreignAt = nil }
end

local function isBlocked(t, now)
	if t.lastSentAt and now - t.lastSentAt < SPACING then
		return true
	end
	if t.foreignAt and now - t.foreignAt < FOREIGN_WAIT then
		return true
	end
	return false
end

function IRSLogic.Request(t, guid, unit, now)
	if t.pending and t.pending.guid == guid then
		return "pending"
	end
	if t.pending ~= nil or isBlocked(t, now) then
		t.queued = { guid = guid, unit = unit }
		return "queued"
	end
	return "send"
end

function IRSLogic.Sent(t, guid, unit, now)
	t.pending = { guid = guid, unit = unit, sentAt = now }
	t.lastSentAt = now
	if t.queued and t.queued.guid == guid then
		t.queued = nil
	end
end

function IRSLogic.Ready(t, guid)
	if guid ~= nil and t.pending and t.pending.guid == guid then
		t.pending = nil
		return true
	end
	return false
end

function IRSLogic.Tick(t, now)
	if t.pending and now - t.pending.sentAt >= TIMEOUT then
		local guid, unit = t.pending.guid, t.pending.unit
		t.pending = nil
		return "timeout", guid, unit
	end
	if t.pending == nil and t.queued and not isBlocked(t, now) then
		return "send", t.queued.guid, t.queued.unit
	end
	return nil
end

function IRSLogic.Drop(t)
	t.queued = nil
end

function IRSLogic.Cancel(t)
	local had = t.pending ~= nil
	t.pending = nil
	t.queued = nil
	return had
end

function IRSLogic.Retarget(t, guid)
	if t.queued and t.queued.guid ~= guid then
		t.queued = nil
	end
	if t.pending and t.pending.guid ~= guid then
		t.pending = nil
		return true
	end
	return false
end

function IRSLogic.Foreign(t, now)
	t.foreignAt = now
	if t.pending then
		t.queued = { guid = t.pending.guid, unit = t.pending.unit }
		t.pending = nil
	end
end

function IRSLogic.Wait(t, now)
	local remaining = 0
	if t.lastSentAt then
		local r = SPACING - (now - t.lastSentAt)
		if r > remaining then
			remaining = r
		end
	end
	if t.foreignAt then
		local r = FOREIGN_WAIT - (now - t.foreignAt)
		if r > remaining then
			remaining = r
		end
	end
	return math.ceil(remaining)
end

IRSLogic.COMPARISON_EVENT = "INSPECT_ACHIEVEMENT_READY"

function IRSLogic.MuteComparison(frame)
	if
		type(frame) ~= "table"
		or type(frame.IsEventRegistered) ~= "function"
		or type(frame.UnregisterEvent) ~= "function"
	then
		return false
	end
	if not frame:IsEventRegistered(IRSLogic.COMPARISON_EVENT) then
		return false
	end
	frame:UnregisterEvent(IRSLogic.COMPARISON_EVENT)
	return true
end

function IRSLogic.RestoreComparison(frame, muted)
	if muted and type(frame) == "table" and type(frame.RegisterEvent) == "function" then
		frame:RegisterEvent(IRSLogic.COMPARISON_EVENT)
	end
	return false
end
