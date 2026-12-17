describe("AuctionMailLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/AuctionMailLogic.lua"))("MerrinxUI", ns)
		L = ns.AuctionMailLogic
	end)

	it("maps auction house notifications to outcome kinds", function()
		local E = {
			BidPlaced = 0,
			AuctionRemoved = 1,
			AuctionWon = 2,
			AuctionOutbid = 3,
			AuctionSold = 4,
			AuctionExpired = 5,
		}
		assert.are.equal("won", L.KindForNotification(2, E))
		assert.are.equal("outbid", L.KindForNotification(3, E))
		assert.are.equal("sold", L.KindForNotification(4, E))
		assert.are.equal("expired", L.KindForNotification(5, E))
		assert.are.equal("cancelled", L.KindForNotification(1, E))
		assert.is_nil(L.KindForNotification(0, E))
		assert.is_nil(L.KindForNotification(99, E))
		assert.is_nil(L.KindForNotification(2, nil))
	end)

	it("extracts item names from links or plain text", function()
		assert.are.equal("Linen Cloth", L.ItemName("|cffffffff|Hitem:2589::::::::10:::::|h[Linen Cloth]|h|r"))
		assert.are.equal("Copper Ore", L.ItemName(" Copper Ore "))
		assert.is_nil(L.ItemName(""))
		assert.is_nil(L.ItemName(nil))
		assert.is_nil(L.ItemName(5))
	end)

	it("prefers seconds, then the time band, then the max duration", function()
		assert.are.equal(1600, L.EndsBy(1000, 600, 3))
		assert.are.equal(2800, L.EndsBy(1000, nil, 0))
		assert.are.equal(173800, L.EndsBy(1000, nil, nil))
	end)

	it("builds outcome keys from id, item or a wildcard", function()
		assert.are.equal("A|won|id:5", L.OutcomeKey({ char = "A", kind = "won", id = 5, item = "Ore" }))
		assert.are.equal("A|won|item:Ore", L.OutcomeKey({ char = "A", kind = "won", item = "Ore" }))
		assert.are.equal("A|won|?", L.OutcomeKey({ char = "A", kind = "won" }))
	end)

	it("skips duplicates, upgrades stale estimates, appends and caps", function()
		local outcomes = {}
		assert.are.equal(
			1,
			L.AddOutcomes(outcomes, { { char = "A", kind = "won", item = "Ore", id = 1, source = "live" } }, 50)
		)
		assert.are.equal(
			0,
			L.AddOutcomes(outcomes, { { char = "A", kind = "won", item = "Ore", id = 1, source = "live" } }, 50)
		)
		assert.are.equal(1, L.AddOutcomes(outcomes, { { char = "A", kind = "outbid", id = 1, source = "live" } }, 50))
		assert.are.equal(2, #outcomes)

		local upgradeList =
			{ { char = "B", kind = "auctionEnded", item = "Silk", id = 7, at = 5, source = "estimate" } }
		assert.are.equal(
			1,
			L.AddOutcomes(upgradeList, { { char = "B", kind = "expired", id = 7, at = 9, source = "live" } }, 50)
		)
		assert.are.same(
			{ { char = "B", kind = "expired", item = "Silk", id = 7, at = 9, source = "live" } },
			upgradeList
		)

		local staleList = { { char = "B", kind = "expired", id = 7, source = "live" } }
		assert.are.equal(
			0,
			L.AddOutcomes(staleList, { { char = "B", kind = "auctionEnded", id = 7, source = "estimate" } }, 50)
		)

		local capped = {}
		for i = 1, 50 do
			capped[i] = { char = "C", kind = "won", id = i, source = "snapshot" }
		end
		assert.are.equal(1, L.AddOutcomes(capped, { { char = "C", kind = "won", id = 51, source = "snapshot" } }, 50))
		assert.are.equal(50, #capped)
		assert.are.equal(2, capped[1].id)

		assert.are.equal(0, L.AddOutcomes({}, { "x", { kind = "won" } }, 50))
	end)

	it("produces rows for still-active entries and outcomes for the rest", function()
		local prev = {
			{ id = 1, item = "Ore", endsBy = 500 },
			{ id = 2, item = "Silk", endsBy = 900 },
			{ id = 3, item = "Wool", endsBy = 900 },
		}
		local obs = {
			{ id = 2, item = "Silk", sold = false, timeLeftSeconds = 100 },
			{ id = 3, sold = true },
			{ id = 4, item = "Iron", sold = false, band = 1 },
		}
		local rows, outcomes = L.Reconcile(prev, obs, 1000, "auctions", "A")
		assert.are.same({
			{ id = 2, item = "Silk", endsBy = 1100 },
			{ id = 4, item = "Iron", endsBy = 8200 },
		}, rows)
		assert.are.same({
			{ char = "A", kind = "auctionEnded", item = "Ore", id = 1, at = 1000, source = "snapshot" },
			{ char = "A", kind = "sold", item = "Wool", id = 3, at = 1000, source = "snapshot" },
		}, outcomes)

		rows, outcomes = L.Reconcile({ { id = 9, item = "Axe", endsBy = 5000 } }, {}, 1000, "bids", "A")
		assert.are.same({}, rows)
		assert.are.same(
			{ { char = "A", kind = "bidEnded", item = "Axe", id = 9, at = 1000, source = "snapshot" } },
			outcomes
		)

		rows, outcomes = L.Reconcile(nil, { { id = 5, item = "X", timeLeftSeconds = 60 } }, 1000, "auctions", "A")
		assert.are.same({ { id = 5, item = "X", endsBy = 1060 } }, rows)
		assert.are.same({}, outcomes)
	end)

	it("ends tracked rows whose deadline has passed and prunes empty characters", function()
		local tracked = {
			Bob = {
				auctions = { { id = 1, item = "Ore", endsBy = 100 }, { id = 2, item = "Silk", endsBy = 300 } },
				bids = {},
			},
			Al = { auctions = {}, bids = { { id = 3, item = "Axe", endsBy = 200 } } },
			Cid = {
				auctions = { { id = 4, item = "Gem", endsBy = 180 } },
				bids = { { id = 5, item = "Cloth", endsBy = 150 } },
			},
		}
		local outcomes = L.Sweep(tracked, 200)
		assert.are.same({
			{ char = "Al", kind = "bidEnded", item = "Axe", id = 3, at = 200, source = "estimate" },
			{ char = "Bob", kind = "auctionEnded", item = "Ore", id = 1, at = 100, source = "estimate" },
			{ char = "Cid", kind = "auctionEnded", item = "Gem", id = 4, at = 180, source = "estimate" },
			{ char = "Cid", kind = "bidEnded", item = "Cloth", id = 5, at = 150, source = "estimate" },
		}, outcomes)
		assert.is_nil(tracked.Al)
		assert.is_nil(tracked.Cid)
		assert.are.same({ { id = 2, item = "Silk", endsBy = 300 } }, tracked.Bob.auctions)
	end)

	it("removes a tracked row by id, or by item with a kind-dependent list order", function()
		local function fresh()
			return { auctions = { { id = 1, item = "Ore" } }, bids = { { id = 2, item = "Ore" } } }
		end

		local ct = fresh()
		assert.are.same({ id = 2, item = "Ore" }, L.RemoveTracked(ct, 2, nil, "won"))
		assert.are.same({}, ct.bids)
		assert.are.equal(1, #ct.auctions)

		ct = fresh()
		assert.are.same({ id = 2, item = "Ore" }, L.RemoveTracked(ct, nil, "Ore", "won"))
		assert.are.same({}, ct.bids)
		assert.are.same({ { id = 1, item = "Ore" } }, ct.auctions)

		ct = fresh()
		assert.are.same({ id = 1, item = "Ore" }, L.RemoveTracked(ct, nil, "Ore", "sold"))
		assert.are.same({}, ct.auctions)
		assert.are.same({ { id = 2, item = "Ore" } }, ct.bids)

		ct = fresh()
		assert.are.same({ id = 1, item = "Ore" }, L.RemoveTracked(ct, nil, "Ore", "cancelled"))
		assert.are.same({}, ct.auctions)
		assert.are.same({ { id = 2, item = "Ore" } }, ct.bids)

		ct = fresh()
		assert.is_nil(L.RemoveTracked(ct, 99, "Ore", "won"))
		assert.are.same({ { id = 1, item = "Ore" } }, ct.auctions)
		assert.are.same({ { id = 2, item = "Ore" } }, ct.bids)

		assert.is_nil(L.RemoveTracked(nil, nil, "Ore", "won"))
	end)

	it("formats grouped popup text, capping lines and noting the remainder", function()
		local outcomes = {
			{ char = "Merrinx", kind = "won", item = "Copper Ore" },
			{ char = "Altbank", kind = "auctionEnded", item = "Silk Cloth" },
			{ char = "Merrinx", kind = "sold" },
		}
		assert.are.equal(
			"Altbank\n  Auction ended (sold or expired): Silk Cloth\nMerrinx\n  Won: Copper Ore\n  Sold: an item",
			L.FormatPopup(outcomes, 10)
		)
		assert.are.equal(
			"Altbank\n  Auction ended (sold or expired): Silk Cloth\nMerrinx\n  Won: Copper Ore\n+1 more",
			L.FormatPopup(outcomes, 2)
		)
		assert.are.equal("", L.FormatPopup({}, 10))
	end)
end)
