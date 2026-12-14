local addonName, ns = ...

local SyncLogic = {
	PREFIX = "PLPWR",
	REQUEST = "REQ",
	CLASSES = { "WARRIOR", "ROGUE", "PRIEST", "DRUID", "PALADIN", "HUNTER", "MAGE", "WARLOCK", "SHAMAN" },
	MAX_BYTES = 255,
}
ns.BlessingsSyncLogic = SyncLogic

local L = SyncLogic

function L.Wire(name)
	return (name:gsub(" ", "_"))
end

function L.Unwire(name)
	return (name:gsub("_", " "))
end

function L.Channel(inInstanceGroup, inRaid)
	if inInstanceGroup then
		return "INSTANCE_CHAT"
	elseif inRaid then
		return "RAID"
	end
	return "PARTY"
end

function L.EncodeSelf(ranks, assignments)
	ranks = ranks or {}
	assignments = assignments or {}

	local rankParts = {}
	for bid = 1, 6 do
		local entry = bid ~= 4 and ranks[bid] or nil
		if type(entry) == "table" and type(entry.rank) == "number" and type(entry.talent) == "number" then
			rankParts[bid] = string.format("%x%x", entry.rank, entry.talent)
		else
			rankParts[bid] = "nn"
		end
	end

	local classParts = {}
	for i, class in ipairs(L.CLASSES) do
		local bid = assignments[class]
		if type(bid) == "number" and bid > 0 then
			classParts[i] = string.format("%x", bid)
		else
			classParts[i] = "n"
		end
	end

	return "SELF " .. table.concat(rankParts) .. "@" .. table.concat(classParts)
end

local function decodeSelfAssignments(assignStr)
	local assignments = {}
	for i, class in ipairs(L.CLASSES) do
		local ch = assignStr:sub(i, i)
		local bid = tonumber(ch)
		if ch == "n" or bid == nil or bid < 0 or bid > 8 then
			bid = 0
		end
		assignments[class] = bid
	end
	return assignments
end

local function decodeSelfRanks(ranksStr)
	local ranks = {}
	for i = 1, #ranksStr - 1, 2 do
		local bid = (i + 1) / 2
		if bid >= 1 and bid <= 6 and bid ~= 4 then
			local a, b = ranksStr:sub(i, i), ranksStr:sub(i + 1, i + 1)
			local rank, talent = tonumber(a, 16), tonumber(b, 16)
			if rank ~= nil and talent ~= nil then
				ranks[bid] = { rank = rank, talent = talent }
			end
		end
	end
	return ranks
end

local function decodeSelf(ranksStr, assignStr)
	return { kind = "SELF", ranks = decodeSelfRanks(ranksStr), assignments = decodeSelfAssignments(assignStr) }
end

local function decodeAssign(name, classIDStr, bidStr)
	local classID, bid = tonumber(classIDStr), tonumber(bidStr)
	if classID == nil or classID < 1 or classID > 9 or bid == nil or bid < 0 or bid > 8 then
		return nil
	end
	return { kind = "ASSIGN", name = L.Unwire(name), class = L.CLASSES[classID], bid = bid }
end

local function decodePAssign(name, assignStr)
	return { kind = "PASSIGN", name = L.Unwire(name), assignments = decodeSelfAssignments(assignStr) }
end

local function decodeMAssign(name, bidStr)
	local bid = tonumber(bidStr)
	if bid == nil or bid < 0 or bid > 8 then
		return nil
	end
	return { kind = "MASSIGN", name = L.Unwire(name), bid = bid }
end

local function decodeNAssign(recordsStr)
	local records = {}
	for recordStr in recordsStr:gmatch("[^@]+") do
		local pally, classIDStr, target, bidStr = recordStr:match("^(%S+) (%d+) (%S+) (%d+)$")
		if pally ~= nil then
			local classID, bid = tonumber(classIDStr), tonumber(bidStr)
			if classID ~= nil and classID >= 1 and classID <= 9 and bid ~= nil and bid >= 0 and bid <= 8 then
				table.insert(records, {
					pally = L.Unwire(pally),
					class = L.CLASSES[classID],
					target = L.Unwire(target),
					bid = bid,
				})
			end
		end
	end
	if #records == 0 then
		return nil
	end
	return { kind = "NASSIGN", records = records }
end

function L.Decode(msg)
	if type(msg) ~= "string" or #msg == 0 or #msg > L.MAX_BYTES then
		return nil
	end

	if msg == L.REQUEST then
		return { kind = "REQ" }
	end
	if msg == "CLEAR" then
		return { kind = "CLEAR", skip = false }
	end
	if msg == "CLEAR SKIP" then
		return { kind = "CLEAR", skip = true }
	end

	local ranksStr, assignStr = msg:match("^SELF ([0-9a-fn]*)@([0-9n]*)$")
	if ranksStr ~= nil then
		return decodeSelf(ranksStr, assignStr)
	end

	local name, classIDStr, bidStr = msg:match("^ASSIGN (%S+) (%d+) (%d+)$")
	if name ~= nil then
		return decodeAssign(name, classIDStr, bidStr)
	end

	local pname, passignStr = msg:match("^PASSIGN (%S+)@([0-9n]+)$")
	if pname ~= nil then
		return decodePAssign(pname, passignStr)
	end

	local mname, mbidStr = msg:match("^MASSIGN (%S+) (%d+)$")
	if mname ~= nil then
		return decodeMAssign(mname, mbidStr)
	end

	local recordsStr = msg:match("^NASSIGN (.+)$")
	if recordsStr ~= nil then
		return decodeNAssign(recordsStr)
	end

	return nil
end

local function classID(class)
	for i, name in ipairs(L.CLASSES) do
		if name == class then
			return i
		end
	end
	return nil
end

local function wireRecord(record)
	local id = classID(record.class)
	if id == nil then
		return nil
	end
	return table.concat({ L.Wire(record.pally), tostring(id), L.Wire(record.target), tostring(record.bid) }, " ")
end

function L.EncodeNormal(records)
	local messages = {}
	local parts = {}
	local length = 0

	local function flush()
		if #parts > 0 then
			table.insert(messages, "NASSIGN " .. table.concat(parts, "@"))
			parts = {}
			length = 0
		end
	end

	for _, record in ipairs(records) do
		local entry = wireRecord(record)
		if entry ~= nil then
			local added = #parts == 0 and (8 + #entry) or (1 + #entry)
			if #parts >= 5 or length + added > L.MAX_BYTES then
				flush()
				added = 8 + #entry
			end
			table.insert(parts, entry)
			length = length + added
		end
	end
	flush()

	return messages
end

function L.Authorized(kind, sender, subject, senderRank)
	if kind == "CLEAR" then
		return senderRank == "leader"
	end
	return sender == subject or senderRank ~= nil
end

local function allowedBid(bid, allowed)
	return bid == 0 or (type(allowed) == "table" and allowed[bid] == true)
end

function L.ApplyAssign(assignments, decoded, allowed)
	if type(assignments) ~= "table" or type(decoded) ~= "table" then
		return false
	end

	local changed = false

	if decoded.kind == "ASSIGN" then
		if allowedBid(decoded.bid, allowed) and assignments[decoded.class] ~= decoded.bid then
			assignments[decoded.class] = decoded.bid
			changed = true
		end
	elseif decoded.kind == "PASSIGN" then
		for class, bid in pairs(decoded.assignments or {}) do
			if allowedBid(bid, allowed) and assignments[class] ~= bid then
				assignments[class] = bid
				changed = true
			end
		end
	elseif decoded.kind == "MASSIGN" then
		if allowedBid(decoded.bid, allowed) then
			for _, class in ipairs(L.CLASSES) do
				if assignments[class] ~= decoded.bid then
					assignments[class] = decoded.bid
					changed = true
				end
			end
		end
	elseif decoded.kind == "CLEAR" then
		for _, class in ipairs(L.CLASSES) do
			if assignments[class] ~= 0 then
				assignments[class] = 0
				changed = true
			end
		end
	end

	return changed
end

function L.ApplyNormal(overrides, records, isMe, keyFor, allowed)
	if type(overrides) ~= "table" or type(records) ~= "table" then
		return false
	end

	local changed = false

	for _, record in ipairs(records) do
		if type(isMe) == "function" and isMe(record.pally) then
			local key = type(keyFor) == "function" and keyFor(record.target) or nil
			if key ~= nil then
				if record.bid == 0 then
					if overrides[key] ~= nil then
						overrides[key] = nil
						changed = true
					end
				elseif allowedBid(record.bid, allowed) and overrides[key] ~= record.bid then
					overrides[key] = record.bid
					changed = true
				end
			end
		end
	end

	return changed
end

function L.Conflicts(myAssignments, peers)
	local conflicts = {}
	if type(myAssignments) ~= "table" or type(peers) ~= "table" then
		return conflicts
	end

	local keys = {}
	for key in pairs(peers) do
		table.insert(keys, key)
	end
	table.sort(keys)

	for _, class in ipairs(L.CLASSES) do
		local myBid = myAssignments[class]
		if type(myBid) == "number" and myBid > 0 then
			for _, key in ipairs(keys) do
				local peer = peers[key]
				if type(peer) == "table" and type(peer.assignments) == "table" and peer.assignments[class] == myBid then
					table.insert(conflicts, { class = class, bid = myBid, peer = key })
				end
			end
		end
	end

	return conflicts
end
