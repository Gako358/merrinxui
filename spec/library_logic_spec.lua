describe("LibraryLogic", function()
	local ns, L, books, tiers

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/QoLData/LibraryBooks.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/LibraryLogic.lua"))("MerrinxUI", ns)
		L = ns.LibraryLogic
		books = ns.LibraryData.BOOKS
		tiers = ns.LibraryData.REWARD_TIERS
	end)

	it("ports the expected number of books", function()
		assert.are.equal(40, #books)
	end)

	it("keeps questId and itemId unique positive integers", function()
		local questIds, itemIds = {}, {}
		for _, book in ipairs(books) do
			assert.are.equal("number", type(book.questId))
			assert.is_true(book.questId > 0)
			assert.are.equal(math.floor(book.questId), book.questId)
			assert.is_nil(questIds[book.questId])
			questIds[book.questId] = true

			assert.are.equal("number", type(book.itemId))
			assert.is_true(book.itemId > 0)
			assert.are.equal(math.floor(book.itemId), book.itemId)
			assert.is_nil(itemIds[book.itemId])
			itemIds[book.itemId] = true
		end
	end)

	it("requires a positive map id whenever x is set", function()
		for _, book in ipairs(books) do
			if type(book.x) == "number" then
				assert.are.equal("number", type(book.map))
				assert.are.equal(math.floor(book.map), book.map)
				assert.is_true(book.map > 0)
			end
		end
	end)

	it("computes progress and next tier", function()
		local done, total = L.Progress(books, function(q)
			return q == 79092 or q == 79091
		end)
		assert.are.same({ 2, #books }, { done, total })
		assert.are.equal(20, L.NextTier(tiers, 12).books)
		assert.is_nil(L.NextTier(tiers, 25))
	end)

	it("checks book items", function()
		assert.is_true(L.IsBookItem(books, 203755))
		assert.is_false(L.IsBookItem(books, 1))
	end)

	it("filters candidates by map and completion", function()
		local candidates = L.Candidates(books, 1429, function(questId)
			return questId == 79092
		end)
		assert.are.equal(0, #candidates)

		local missing = L.Candidates(books, 1455, function()
			return false
		end)
		assert.are.equal(1, #missing)
		assert.are.equal(203754, missing[1].itemId)
	end)

	it("calculates map distance", function()
		assert.near(0.5, L.MapDistance(0, 0, 0.3, 0.4), 0.0001)
		assert.is_nil(L.MapDistance(nil, 0, 0, 0))
	end)
end)
