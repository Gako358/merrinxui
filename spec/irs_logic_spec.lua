describe("IRSLogic", function()
	local ns
	local Logic

	local G = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
	local S = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
	local C = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/IRSLogic.lua"))("MerrinxUI", ns)
		Logic = ns.IRSLogic
	end)

	it("defines 36 unique statistics across the known groups", function()
		assert.are.equal(36, #Logic.DEFS)

		local groupKeys = {}
		for _, g in ipairs(Logic.GROUPS) do
			groupKeys[g.key] = true
		end

		local keys, ids, moneyCount = {}, {}, 0
		for _, def in ipairs(Logic.DEFS) do
			assert.is_nil(keys[def.key])
			keys[def.key] = true
			assert.is_nil(ids[def.id])
			ids[def.id] = true
			assert.is_true(groupKeys[def.group])
			if def.money then
				moneyCount = moneyCount + 1
			end
		end

		assert.are.equal(13, moneyCount)
		assert.are.equal(328, Logic.BY_KEY.acquired.id)
	end)

	it("parses notReported from nil, empty and dash values", function()
		for _, raw in ipairs({ nil, "", "--", "-", "  --  " }) do
			local entry, reason = Logic.Parse(raw)
			assert.is_nil(entry)
			assert.are.equal("notReported", reason)
		end
	end)

	it("parses plain integers", function()
		assert.are.same({ number = 1234 }, Logic.Parse("1234"))
		assert.are.same({ number = 1234 }, Logic.Parse(1234))
		assert.are.same({ number = 0 }, Logic.Parse("0"))
	end)

	it("rejects out-of-range or non-integer numeric strings as unreadable", function()
		for _, raw in ipairs({ "-5", "12.5", "9007199254740992" }) do
			local entry, reason = Logic.Parse(raw)
			assert.is_nil(entry)
			assert.are.equal("unreadable", reason)
		end
	end)

	it("parses grouped integers using the dominant separator", function()
		assert.are.same({ number = 1234 }, Logic.Parse("1.234"))
		assert.are.same({ number = 1234567 }, Logic.Parse("1,234,567"))
		assert.are.same({ number = 1234567 }, Logic.Parse("1.234.567"))
	end)

	it("falls back to display text for malformed grouping", function()
		assert.are.same({ display = "1,23" }, Logic.Parse("1,23"))
		assert.are.same({ display = "1,234.567" }, Logic.Parse("1,234.567"))
	end)

	it("parses coin markup for money fields", function()
		assert.are.same({ number = 123456 }, Logic.Parse("12" .. G .. " 34" .. S .. " 56" .. C, true))
		assert.are.same({ number = 12340000 }, Logic.Parse("1,234" .. G, true))
		assert.are.same({ number = 5 }, Logic.Parse("|cffffffff5|r" .. C, true))
		assert.are.same({ number = 30000 }, Logic.Parse("3|A:coin-gold:0:0|a", true))
	end)

	it("falls back to display when coin markup has no known unit or money is off", function()
		assert.are.same({ display = "5" }, Logic.Parse("5|TInterface\\Icons\\INV_Misc_Coin_01:0|t", true))
		assert.are.same({ display = "7" }, Logic.Parse("7" .. S, false))
	end)

	it("falls back to display for arbitrary text containing a digit", function()
		assert.are.same({ display = "Rank 3" }, Logic.Parse("Rank 3"))
	end)

	it("rejects display text with no digit, over length, or the wrong type", function()
		local entry, reason = Logic.Parse("n/a")
		assert.is_nil(entry)
		assert.are.equal("unreadable", reason)

		local longDisplay = ("1"):rep(401)
		entry, reason = Logic.Parse(longDisplay)
		assert.is_nil(entry)
		assert.are.equal("unreadable", reason)

		entry, reason = Logic.Parse(true)
		assert.is_nil(entry)
		assert.are.equal("unreadable", reason)
	end)

	it("reads definitions through a getter, validator and pcall", function()
		local defs = { Logic.BY_KEY.acquired, Logic.BY_KEY.peak }
		local function getter(id)
			return ({ [328] = "100", [334] = "--" })[id]
		end

		local snap = Logic.Read(getter, defs, { meta = { own = true }, wallet = 50 })
		assert.are.same({ number = 100 }, snap.values.acquired)
		assert.are.equal("notReported", snap.unavailable.peak)
		assert.are.equal(1, snap.available)
		assert.are.equal(50, snap.wallet)

		local snapNotOwn = Logic.Read(getter, defs, { meta = { own = false }, wallet = 50 })
		assert.is_nil(snapNotOwn.wallet)

		local function throwingGetter(id)
			if id == 334 then
				error("boom")
			end
			return getter(id)
		end
		local snapThrow = Logic.Read(throwingGetter, defs, {})
		assert.are.equal("readError", snapThrow.unavailable.peak)

		local function isValid(id)
			return id ~= 334
		end
		local snapInvalid = Logic.Read(getter, defs, { isValid = isValid })
		assert.are.equal("unsupported", snapInvalid.unavailable.peak)

		local snapNoApi = Logic.Read(nil, defs, {})
		assert.are.equal("apiUnavailable", snapNoApi.unavailable.acquired)
		assert.are.equal("apiUnavailable", snapNoApi.unavailable.peak)
		assert.are.equal(0, snapNoApi.available)
		assert.is_false(Logic.Capturable(snapNoApi))
	end)

	it("saves snapshots with a 20-per-character cap", function()
		local store = {}
		for i = 1, 21 do
			Logic.Save(store, { guid = "G1", at = i, available = 1 }, i)
		end

		local ch = store.characters.G1
		assert.are.equal(20, #ch.snapshots)
		assert.are.equal(2, ch.snapshots[1].at)
		assert.are.equal(1, ch.firstSeen)
		assert.are.equal(21, ch.lastSeen)
	end)

	it("evicts the least-recently-seen character over the 200 cap", function()
		local store = { characters = {} }
		for i = 1, 200 do
			local guid = string.format("G%03d", i)
			store.characters[guid] = { lastSeen = i, snapshots = {} }
		end

		Logic.Save(store, { guid = "NEW", available = 1 }, 500)

		local count = 0
		for _ in pairs(store.characters) do
			count = count + 1
		end
		assert.are.equal(200, count)
		assert.is_nil(store.characters.G001)
		assert.is_not_nil(store.characters.NEW)
	end)

	it("breaks eviction ties on the lower GUID string", function()
		local store = {
			characters = {
				A = { lastSeen = 5, snapshots = {} },
				B = { lastSeen = 5, snapshots = {} },
			},
		}
		local evicted = Logic.Evict(store, 1, nil)
		assert.are.same({ "A" }, evicted)
	end)

	it("refuses to save non-capturable snapshots or a missing guid", function()
		local store = {}
		assert.is_false(Logic.Save(store, { available = 0 }, 1))
		assert.is_false(Logic.Save(store, { guid = nil, available = 1 }, 1))
	end)

	it("deletes a character once and forgets all characters", function()
		local store = { characters = { G1 = { lastSeen = 1, snapshots = {} } } }
		assert.is_true(Logic.Delete(store, "G1"))
		assert.is_false(Logic.Delete(store, "G1"))

		Logic.ForgetAll(store)
		assert.are.same({}, store.characters)
	end)

	it("computes the acquired-gold increase between same-build snapshots", function()
		local olderBuild1 = { build = "1", values = { acquired = { number = 100 } } }
		local newerBuild1 = { build = "1", values = { acquired = { number = 150 } } }
		assert.are.equal(50, Logic.Increase(olderBuild1, newerBuild1))

		local newerBuild2 = { build = "2", values = { acquired = { number = 150 } } }
		assert.is_nil(Logic.Increase(olderBuild1, newerBuild2))

		local droppedBuild1 = { build = "1", values = { acquired = { number = 90 } } }
		assert.is_nil(Logic.Increase(olderBuild1, droppedBuild1))

		assert.is_nil(Logic.Increase(nil, newerBuild1))

		local displayOnly = { build = "1", values = { acquired = { display = "lots" } } }
		assert.is_nil(Logic.Increase(displayOnly, newerBuild1))

		local noBuildOld = { build = nil, values = { acquired = { number = 10 } } }
		local noBuildNew = { build = nil, values = { acquired = { number = 20 } } }
		assert.is_nil(Logic.Increase(noBuildOld, noBuildNew))
	end)

	it("throttles requests, sends and times out in order", function()
		local t = Logic.NewThrottle()

		assert.are.equal("send", Logic.Request(t, "A", "target", 100))
		Logic.Sent(t, "A", "target", 100)

		assert.are.equal("pending", Logic.Request(t, "A", "target", 101))
		assert.are.equal("queued", Logic.Request(t, "B", "target", 102))

		assert.is_false(Logic.Ready(t, "B"))
		assert.is_true(Logic.Ready(t, "A"))

		assert.is_nil(Logic.Tick(t, 104))

		local action, guid, unit = Logic.Tick(t, 105)
		assert.are.equal("send", action)
		assert.are.equal("B", guid)
		assert.are.equal("target", unit)
		assert.is_not_nil(t.queued)

		Logic.Sent(t, "B", "target", 105)
		assert.is_nil(t.queued)

		assert.is_nil(Logic.Tick(t, 119))

		local timeoutAction, timeoutGuid, timeoutUnit = Logic.Tick(t, 120)
		assert.are.equal("timeout", timeoutAction)
		assert.are.equal("B", timeoutGuid)
		assert.are.equal("target", timeoutUnit)
	end)

	it("defers a pending send while another caller holds the comparison slot", function()
		local t = Logic.NewThrottle()
		Logic.Sent(t, "A", "target", 100)

		Logic.Foreign(t, 102)
		assert.is_nil(t.pending)
		assert.are.equal("A", t.queued.guid)

		assert.is_nil(Logic.Tick(t, 106))

		local action, guid = Logic.Tick(t, 107)
		assert.are.equal("send", action)
		assert.are.equal("A", guid)
	end)

	it("retargets pending and queued requests", function()
		local t = Logic.NewThrottle()
		Logic.Sent(t, "A", "target", 100)
		Logic.Request(t, "B", "target", 101)

		assert.is_false(Logic.Retarget(t, "A"))
		assert.is_nil(t.queued)

		assert.is_true(Logic.Retarget(t, "C"))
		assert.is_nil(t.pending)

		Logic.Retarget(t, nil)
		assert.is_nil(t.pending)
		assert.is_nil(t.queued)
	end)

	it("reports whether a request was pending when cancelled", function()
		local t = Logic.NewThrottle()
		assert.is_false(Logic.Cancel(t))

		Logic.Sent(t, "A", "target", 100)
		assert.is_true(Logic.Cancel(t))
	end)

	it("computes whole seconds to wait until the next send", function()
		local t = Logic.NewThrottle()
		Logic.Sent(t, "A", "target", 100)

		assert.are.equal(3, Logic.Wait(t, 102))
		assert.are.equal(0, Logic.Wait(t, 106))
	end)

	local function fakeFrame(registered)
		local frame = { registered = registered, calls = {} }
		function frame:IsEventRegistered()
			return frame.registered
		end
		function frame:UnregisterEvent(event)
			table.insert(frame.calls, { "UnregisterEvent", event })
			frame.registered = false
		end
		function frame:RegisterEvent(event)
			table.insert(frame.calls, { "RegisterEvent", event })
			frame.registered = true
		end
		return frame
	end

	it("exposes the comparison event name", function()
		assert.are.equal("INSPECT_ACHIEVEMENT_READY", Logic.COMPARISON_EVENT)
	end)

	it("mutes the comparison frame only when the event is registered", function()
		local registered = fakeFrame(true)
		assert.is_true(Logic.MuteComparison(registered))
		assert.are.same({ { "UnregisterEvent", "INSPECT_ACHIEVEMENT_READY" } }, registered.calls)

		local unregistered = fakeFrame(false)
		assert.is_false(Logic.MuteComparison(unregistered))
		assert.are.same({}, unregistered.calls)

		assert.is_false(Logic.MuteComparison(nil))
		assert.is_false(Logic.MuteComparison("not a frame"))
	end)

	it("restores the comparison frame only when it was muted, always returning false", function()
		local muted = fakeFrame(false)
		assert.is_false(Logic.RestoreComparison(muted, true))
		assert.are.same({ { "RegisterEvent", "INSPECT_ACHIEVEMENT_READY" } }, muted.calls)

		local notMuted = fakeFrame(false)
		assert.is_false(Logic.RestoreComparison(notMuted, false))
		assert.are.same({}, notMuted.calls)

		assert.is_false(Logic.RestoreComparison(nil, true))
	end)
end)
