local function increase(prev, snap)
	if type(prev) ~= "table" or type(snap) ~= "table" then
		return nil
	end
	if prev.build == nil or prev.build ~= snap.build then
		return nil
	end
	if type(prev.values) ~= "table" or type(snap.values) ~= "table" then
		return nil
	end
	local prevAcquired = prev.values.acquired
	local snapAcquired = snap.values.acquired
	if type(prevAcquired) ~= "table" or type(snapAcquired) ~= "table" then
		return nil
	end
	if type(prevAcquired.number) ~= "number" or type(snapAcquired.number) ~= "number" then
		return nil
	end
	if snapAcquired.number < prevAcquired.number then
		return nil
	end
	return snapAcquired.number - prevAcquired.number
end

local function makeRows()
	return {
		{
			name = "Bob",
			guild = "Iron Bank",
			class = "WARRIOR",
			level = 60,
			peak = 500,
			acquired = 900,
			lastSeen = 30,
			count = 3,
		},
		{
			name = "alice",
			guild = nil,
			class = "MAGE",
			level = 40,
			peak = nil,
			acquired = 100,
			lastSeen = 50,
			count = 1,
		},
		{
			name = "Carl",
			guild = "Bobcats",
			class = "ROGUE",
			level = 60,
			peak = 700,
			acquired = 800,
			lastSeen = 10,
			count = 2,
		},
	}
end

local function names(rows)
	local list = {}
	for i, row in ipairs(rows) do
		list[i] = row.name
	end
	return list
end

describe("IRSReportLogic", function()
	local ns

	before_each(function()
		ns = {
			IRSLogic = {
				GROUPS = {
					{ key = "income", label = "Recorded income" },
					{ key = "spending", label = "Spending" },
					{ key = "auctions", label = "Auction activity" },
					{ key = "professions", label = "Professions" },
					{ key = "activity", label = "Activity" },
				},
				DEFS = {
					{ key = "acquired", id = 328, group = "income", money = true, label = "Total gold acquired" },
					{ key = "peak", id = 334, group = "income", money = true, label = "Most gold ever owned" },
					{ key = "travel", id = 1146, group = "spending", money = true, label = "Travel" },
					{ key = "posted", id = 329, group = "auctions", label = "Auctions posted" },
					{ key = "cooking", id = 1524, group = "professions", label = "Cooking" },
					{ key = "mining", id = 1537, group = "professions", label = "Mining" },
					{ key = "tailoring", id = 1542, group = "professions", label = "Tailoring" },
					{ key = "kills", id = 107, group = "activity", label = "Creatures killed" },
				},
				REASONS = {
					notReported = "Not reported",
					unreadable = "Unreadable value",
					readError = "Read error",
					unsupported = "Not supported by this client",
					apiUnavailable = "Statistics API unavailable",
				},
				Increase = increase,
			},
		}
		assert(loadfile("MerrinxUI/Modules/IRSReportLogic.lua"))("MerrinxUI", ns)
	end)

	it("formats money", function()
		assert.are.equal("0c", ns.IRSReportLogic.Money(0))
		assert.are.equal("2s 5c", ns.IRSReportLogic.Money(205))
		assert.are.equal("1g", ns.IRSReportLogic.Money(10000))
		assert.are.equal("123g 45s 67c", ns.IRSReportLogic.Money(1234567))
		assert.are.equal("1,234,567g 89s 1c", ns.IRSReportLogic.Money(12345678901))
	end)

	it("formats comma-grouped counts", function()
		assert.are.equal("999", ns.IRSReportLogic.Count(999))
		assert.are.equal("1,234,567", ns.IRSReportLogic.Count(1234567))
	end)

	it("renders value text", function()
		local moneyDef = { money = true }
		assert.are.equal("1g", ns.IRSReportLogic.ValueText({ number = 10000 }, moneyDef))
		assert.are.equal("Rank 3", ns.IRSReportLogic.ValueText({ display = "Rank 3" }))
		assert.are.equal("Not supported by this client", ns.IRSReportLogic.ValueText(nil, moneyDef, "unsupported"))
		assert.are.equal("Not reported", ns.IRSReportLogic.ValueText(nil, moneyDef, nil))
	end)

	it("computes risk bands", function()
		local cases = {
			{ acquired = 1000, pct = 0, band = "low" },
			{ acquired = 960, pct = 0.04, band = "low" },
			{ acquired = 950, pct = 0.05, band = "moderate" },
			{ acquired = 800, pct = 0.2, band = "elevated" },
			{ acquired = 500, pct = 0.5, band = "high" },
			{ acquired = 2000, pct = 0, band = "low" },
		}
		for _, case in ipairs(cases) do
			local snap = { values = { peak = { number = 1000 }, acquired = { number = case.acquired } } }
			local pct, band = ns.IRSReportLogic.Risk(snap)
			assert.near(case.pct, pct, 0.001)
			assert.are.equal(case.band, band.key)
		end
	end)

	it("has no risk with a zero or missing peak", function()
		local pct, band = ns.IRSReportLogic.Risk({ values = { peak = { number = 0 }, acquired = { number = 10 } } })
		assert.is_nil(pct)
		assert.is_nil(band)

		local pct2, band2 = ns.IRSReportLogic.Risk({ values = { acquired = { number = 10 } } })
		assert.is_nil(pct2)
		assert.is_nil(band2)
	end)

	it("formats risk text", function()
		assert.are.equal("Risk factor: 12% (Moderate)", ns.IRSReportLogic.RiskText(0.123, { label = "Moderate" }))
		assert.are.equal("Risk factor: not enough data", ns.IRSReportLogic.RiskText(nil))
	end)

	it("computes activity", function()
		local a = ns.IRSReportLogic.Activity({ values = { kills = { number = 0 } } })
		assert.are.equal(0, a.nonZero)
		assert.are.equal(1, a.readable)
		assert.are.equal(1, a.total)
		assert.are.equal("Low", a.label)
		assert.are.equal("Activity: 0 of 1 counters non-zero (Low); 1/1 readable", ns.IRSReportLogic.ActivityText(a))
	end)

	it("ranks professions and marks the top", function()
		local snap = {
			values = { mining = { number = 300 }, tailoring = { number = 300 } },
			unavailable = { cooking = "notReported" },
		}
		local rows = ns.IRSReportLogic.Rows(snap, "professions")
		assert.are.equal(3, #rows)
		assert.are.equal("Mining*", rows[1].label)
		assert.are.equal("300", rows[1].text)
		assert.are.equal("Tailoring*", rows[2].label)
		assert.are.equal("300", rows[2].text)
		assert.are.equal("Cooking", rows[3].label)
		assert.are.equal("Not reported", rows[3].text)
	end)

	it("builds history newest first with increases", function()
		local character = {
			snapshots = {
				{ at = 1, build = "1", values = { acquired = { number = 100 } } },
				{ at = 2, build = "1", values = { acquired = { number = 150 } } },
				{ at = 3, build = "2", values = { acquired = { number = 200 } } },
			},
		}
		local history = ns.IRSReportLogic.History(character)
		assert.are.equal(3, #history)
		assert.are.equal(3, history[1].index)
		assert.is_nil(history[1].increase)
		assert.are.equal(2, history[2].index)
		assert.are.equal(50, history[2].increase)
		assert.are.equal(1, history[3].index)
		assert.is_nil(history[3].increase)
	end)

	it("builds a directory row from the latest capture", function()
		local store = {
			characters = {
				ABC = {
					name = "Dave",
					class = "PRIEST",
					level = 55,
					guild = "Test",
					lastSeen = 99,
					snapshots = {
						{ at = 1, values = { peak = { number = 100 }, acquired = { number = 50 } } },
						{ at = 2, values = { peak = { number = 200 }, acquired = { number = 150 } } },
					},
				},
			},
		}
		local directory = ns.IRSReportLogic.Directory(store)
		assert.are.equal(1, #directory)
		assert.are.equal("ABC", directory[1].guid)
		assert.are.equal(2, directory[1].count)
		assert.are.equal(200, directory[1].peak)
		assert.are.equal(150, directory[1].acquired)
	end)

	it("filters rows by a literal, case-insensitive substring", function()
		assert.are.same({ "Bob", "Carl" }, names(ns.IRSReportLogic.Filter(makeRows(), "bob")))
		assert.are.same({ "alice" }, names(ns.IRSReportLogic.Filter(makeRows(), "MAGE")))
		assert.are.same({ "Bob", "alice", "Carl" }, names(ns.IRSReportLogic.Filter(makeRows(), "")))
		assert.are.same({}, names(ns.IRSReportLogic.Filter(makeRows(), "b.b")))
	end)

	it("sorts rows with nils last and stable tie-breaks", function()
		assert.are.same({ "alice", "Bob", "Carl" }, names(ns.IRSReportLogic.Sort(makeRows(), "name", true)))
		assert.are.same({ "Carl", "Bob", "alice" }, names(ns.IRSReportLogic.Sort(makeRows(), "peak", false)))
		assert.are.same({ "Bob", "Carl", "alice" }, names(ns.IRSReportLogic.Sort(makeRows(), "peak", true)))
		assert.are.same({ "Bob", "Carl", "alice" }, names(ns.IRSReportLogic.Sort(makeRows(), "level", false)))
	end)

	it("pages items with clamped page numbers", function()
		local items = {}
		for i = 1, 20 do
			items[i] = i
		end

		local slice, page, pages = ns.IRSReportLogic.Page(items, 3, 8)
		assert.are.same({ 17, 18, 19, 20 }, slice)
		assert.are.equal(3, page)
		assert.are.equal(3, pages)

		local _, clampedPage = ns.IRSReportLogic.Page(items, 9, 8)
		assert.are.equal(3, clampedPage)

		local emptySlice, emptyPage, emptyPages = ns.IRSReportLogic.Page({}, 1, 8)
		assert.are.same({}, emptySlice)
		assert.are.equal(1, emptyPage)
		assert.are.equal(1, emptyPages)
	end)

	it("formats the source line", function()
		assert.are.equal(
			"Source: Blizzard statistics; own: available, others: available, ID check: unavailable, inspect: available",
			ns.IRSReportLogic.SourceText({ own = true, others = true, validation = false, inspect = true })
		)
	end)

	it("renders the exact report skeleton", function()
		local snap = {
			name = "Bob",
			level = 60,
			class = "WARRIOR",
			guild = "Iron Bank",
			build = "12345",
			own = false,
			values = {
				acquired = { number = 1234567 },
				peak = { number = 10000 },
				mining = { number = 300 },
				kills = { number = 0 },
			},
			unavailable = { travel = "notReported", posted = "unsupported" },
		}
		local opts = { observed = "2026-12-13 14:30", generated = "2026-12-13 15:00", source = "Source: S" }

		local expected = [[
Ironforge Revenue Service report
Character: Bob, level 60 WARRIOR, Iron Bank
Observed: 2026-12-13 14:30
Generated: 2026-12-13 15:00
Build: 12345
Source: S
Figures are Blizzard statistics as reported by the game client; they can be incomplete and prove nothing on their own.

Recorded gold acquired: 123g 45s 67c
Most gold ever held: 1g
Current wallet: Not exposed for other players

[Recorded income]
Total gold acquired: 123g 45s 67c
Most gold ever owned: 1g

[Spending]
Travel: Not reported

[Auction activity]
Auctions posted: Not supported by this client

[Professions]
Mining*: 300
Cooking: Not reported
Tailoring: Not reported

[Activity]
Creatures killed: 0

Activity: 0 of 1 counters non-zero (Low); 1/1 readable
Risk factor: 0% (Low)

Notes:
* marks the highest profession.
Risk factor is the share of peak gold not covered by recorded gold acquired.
This report was not sent anywhere.]]

		assert.are.equal(expected, ns.IRSReportLogic.ReportText(snap, opts))
	end)

	it("does not error when the snapshot has no name", function()
		local snap = { values = {} }
		local opts = { observed = "2026-12-13 14:30", generated = "2026-12-13 15:00", source = "Source: S" }

		local text = ns.IRSReportLogic.ReportText(snap, opts)
		local line = text:match("\nCharacter:[^\n]*\n")
		assert.are.equal("\nCharacter: ?, level ? ?\n", line)
	end)
end)
