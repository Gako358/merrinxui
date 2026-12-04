local addonName, ns = ...

local L = {}
ns.LibraryLogic = L

local function validCoords(x, y)
	return type(x) == "number" and type(y) == "number"
end

function L.Progress(books, isDone)
	if type(books) ~= "table" or type(isDone) ~= "function" then
		return 0, 0
	end

	local done = 0
	for _, book in ipairs(books) do
		if isDone(book.questId) == true then
			done = done + 1
		end
	end
	return done, #books
end

function L.IsBookItem(books, itemID)
	if type(books) ~= "table" or type(itemID) ~= "number" then
		return false
	end

	for _, book in ipairs(books) do
		if book.itemId == itemID then
			return true
		end
	end
	return false
end

function L.NextTier(tiers, done)
	if type(tiers) ~= "table" or type(done) ~= "number" then
		return nil
	end

	for _, tier in ipairs(tiers) do
		if done < tier.books then
			return tier
		end
	end
	return nil
end

function L.Candidates(books, mapID, isDone)
	if type(books) ~= "table" or type(mapID) ~= "number" or type(isDone) ~= "function" then
		return {}
	end

	local out = {}
	for _, book in ipairs(books) do
		if book.map == mapID and validCoords(book.x, book.y) and not isDone(book.questId) then
			out[#out + 1] = book
		end
	end
	return out
end

function L.MapDistance(px, py, bx, by)
	if not validCoords(px, py) or not validCoords(bx, by) then
		return nil
	end

	local dx = px - bx
	local dy = py - by
	return math.sqrt(dx * dx + dy * dy)
end
