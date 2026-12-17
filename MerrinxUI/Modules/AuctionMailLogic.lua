local addonName, ns = ...

local AuctionMailLogic = {}
ns.AuctionMailLogic = AuctionMailLogic

local L = AuctionMailLogic

L.KIND = {
	WON = "won",
	OUTBID = "outbid",
	SOLD = "sold",
	EXPIRED = "expired",
	CANCELLED = "cancelled",
	AUCTION_ENDED = "auctionEnded",
	BID_ENDED = "bidEnded",
}
L.SOURCE = { LIVE = "live", SNAPSHOT = "snapshot", ESTIMATE = "estimate" }
L.LABEL = {
	won = "Won",
	outbid = "Outbid",
	sold = "Sold",
	expired = "Expired",
	cancelled = "Cancelled",
	auctionEnded = "Auction ended (sold or expired)",
	bidEnded = "Bid ended (won or outbid)",
}
L.MAX_OUTCOMES = 50
L.MAX_LINES = 10
L.MAX_DURATION = 172800
L.BAND_SECONDS = { [0] = 1800, [1] = 7200, [2] = 43200, [3] = 172800 }

function L.KindForNotification(notification, enum)
	if type(enum) ~= "table" or type(notification) ~= "number" then
		return nil
	end
	if notification == enum.AuctionWon then
		return L.KIND.WON
	elseif notification == enum.AuctionOutbid then
		return L.KIND.OUTBID
	elseif notification == enum.AuctionSold then
		return L.KIND.SOLD
	elseif notification == enum.AuctionExpired then
		return L.KIND.EXPIRED
	elseif notification == enum.AuctionRemoved then
		return L.KIND.CANCELLED
	end
	return nil
end

function L.ItemName(value)
	if type(value) ~= "string" then
		return nil
	end
	local bracket = value:match("%[(.-)%]")
	if bracket then
		return bracket
	end
	local trimmed = value:match("^%s*(.-)%s*$")
	if trimmed == "" then
		return nil
	end
	return trimmed
end

function L.EndsBy(now, timeLeftSeconds, band)
	if type(timeLeftSeconds) == "number" and timeLeftSeconds >= 0 then
		return now + timeLeftSeconds
	end
	local bandSeconds = L.BAND_SECONDS[band]
	if type(bandSeconds) == "number" then
		return now + bandSeconds
	end
	return now + L.MAX_DURATION
end

function L.OutcomeKey(entry)
	local suffix
	if type(entry.id) == "number" then
		suffix = "id:" .. entry.id
	elseif entry.item then
		suffix = "item:" .. entry.item
	else
		suffix = "?"
	end
	return entry.char .. "|" .. entry.kind .. "|" .. suffix
end

function L.AddOutcomes(outcomes, entries, cap)
	local changed = 0
	for _, entry in ipairs(entries) do
		if type(entry) == "table" and type(entry.char) == "string" and type(entry.kind) == "string" then
			local key = L.OutcomeKey(entry)
			local sameKey, sameCharId
			for _, existing in ipairs(outcomes) do
				if L.OutcomeKey(existing) == key then
					sameKey = existing
					break
				end
			end
			if not sameKey and type(entry.id) == "number" then
				for _, existing in ipairs(outcomes) do
					if existing.char == entry.char and existing.id == entry.id then
						sameCharId = existing
						break
					end
				end
			end

			if not sameKey then
				if sameCharId then
					local incomingLive = entry.source == L.SOURCE.LIVE
					local existingLive = sameCharId.source == L.SOURCE.LIVE
					if incomingLive and not existingLive then
						sameCharId.kind = entry.kind
						sameCharId.item = entry.item or sameCharId.item
						sameCharId.source = entry.source
						sameCharId.at = entry.at
						changed = changed + 1
					elseif incomingLive and existingLive then
						outcomes[#outcomes + 1] = entry
						changed = changed + 1
					end
				else
					outcomes[#outcomes + 1] = entry
					changed = changed + 1
				end
			end
		end
	end

	while #outcomes > cap do
		table.remove(outcomes, 1)
	end

	return changed
end

function L.Reconcile(prev, observations, now, list, char)
	prev = prev or {}
	local endedKind = list == "bids" and L.KIND.BID_ENDED or L.KIND.AUCTION_ENDED

	local prevById = {}
	for _, row in ipairs(prev) do
		prevById[row.id] = row
	end

	local activeIds = {}
	local soldIds = {}
	local soldItemById = {}
	local rows = {}
	for _, obs in ipairs(observations) do
		if type(obs.id) == "number" then
			if obs.sold then
				soldIds[obs.id] = true
				soldItemById[obs.id] = obs.item
			else
				activeIds[obs.id] = true
				local prevRow = prevById[obs.id]
				rows[#rows + 1] = {
					id = obs.id,
					item = obs.item or (prevRow and prevRow.item),
					endsBy = L.EndsBy(now, obs.timeLeftSeconds, obs.band),
				}
			end
		end
	end

	local outcomes = {}
	for _, row in ipairs(prev) do
		if not activeIds[row.id] then
			outcomes[#outcomes + 1] = {
				char = char,
				kind = soldIds[row.id] and L.KIND.SOLD or endedKind,
				item = row.item or soldItemById[row.id],
				id = row.id,
				at = now,
				source = L.SOURCE.SNAPSHOT,
			}
		end
	end

	return rows, outcomes
end

function L.Sweep(tracked, now)
	local names = {}
	for name in pairs(tracked) do
		names[#names + 1] = name
	end
	table.sort(names)

	local outcomes = {}
	for _, name in ipairs(names) do
		local entry = tracked[name]
		if type(entry) ~= "table" then
			tracked[name] = nil
		else
			local lists = {
				{ key = "auctions", kind = L.KIND.AUCTION_ENDED },
				{ key = "bids", kind = L.KIND.BID_ENDED },
			}
			for _, info in ipairs(lists) do
				local rows = entry[info.key]
				if type(rows) == "table" then
					local kept = {}
					for _, row in ipairs(rows) do
						if row.endsBy <= now then
							outcomes[#outcomes + 1] = {
								char = name,
								kind = info.kind,
								item = row.item,
								id = row.id,
								at = row.endsBy,
								source = L.SOURCE.ESTIMATE,
							}
						else
							kept[#kept + 1] = row
						end
					end
					entry[info.key] = kept
				end
			end

			local auctionsEmpty = type(entry.auctions) ~= "table" or #entry.auctions == 0
			local bidsEmpty = type(entry.bids) ~= "table" or #entry.bids == 0
			if auctionsEmpty and bidsEmpty then
				tracked[name] = nil
			end
		end
	end

	return outcomes
end

local function removeMatching(charTracked, listKey, predicate)
	local rows = charTracked[listKey]
	if type(rows) ~= "table" then
		return nil
	end
	for i, row in ipairs(rows) do
		if predicate(row) then
			table.remove(rows, i)
			return row
		end
	end
	return nil
end

function L.RemoveTracked(charTracked, id, item, kind)
	if type(charTracked) ~= "table" then
		return nil
	end

	if type(id) == "number" then
		local predicate = function(row)
			return row.id == id
		end
		return removeMatching(charTracked, "auctions", predicate) or removeMatching(charTracked, "bids", predicate)
	end

	if type(item) ~= "string" then
		return nil
	end

	local predicate = function(row)
		return row.item == item
	end

	local lists
	if kind == L.KIND.WON or kind == L.KIND.OUTBID then
		lists = { "bids" }
	elseif kind == L.KIND.SOLD or kind == L.KIND.EXPIRED then
		lists = { "auctions" }
	else
		lists = { "auctions", "bids" }
	end

	for _, listKey in ipairs(lists) do
		local row = removeMatching(charTracked, listKey, predicate)
		if row then
			return row
		end
	end
	return nil
end

function L.FormatPopup(outcomes, maxLines)
	if #outcomes == 0 then
		return ""
	end

	local order = {}
	local groups = {}
	for _, outcome in ipairs(outcomes) do
		local group = groups[outcome.char]
		if not group then
			group = {}
			groups[outcome.char] = group
			order[#order + 1] = outcome.char
		end
		group[#group + 1] = outcome
	end
	table.sort(order)

	local total = #outcomes
	local shown = 0
	local lines = {}
	for _, char in ipairs(order) do
		if shown >= maxLines then
			break
		end
		local headerAdded = false
		for _, outcome in ipairs(groups[char]) do
			if shown >= maxLines then
				break
			end
			if not headerAdded then
				lines[#lines + 1] = char
				headerAdded = true
			end
			local label = L.LABEL[outcome.kind] or outcome.kind
			lines[#lines + 1] = "  " .. label .. ": " .. (outcome.item or "an item")
			shown = shown + 1
		end
	end

	if shown < total then
		lines[#lines + 1] = "+" .. (total - shown) .. " more"
	end

	return table.concat(lines, "\n")
end
