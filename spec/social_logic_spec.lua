describe("SocialLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/SocialLogic.lua"))("MerrinxUI", ns)
		L = ns.SocialLogic
	end)

	it("Allowed handles all modes", function()
		assert.is_true(L.Allowed("friends", true, false))
		assert.is_false(L.Allowed("friends", false, true))
		assert.is_true(L.Allowed("guild", false, true))
		assert.is_false(L.Allowed("friendsguild", false, false))
		assert.is_true(L.Allowed("all", false, false))
		assert.is_false(L.Allowed("off", true, true))
	end)

	it("KeywordMatch trims and matches full message", function()
		assert.is_true(L.KeywordMatch(" INV ", "inv"))
		assert.is_false(L.KeywordMatch("inv pls", "inv"))
		assert.is_false(L.KeywordMatch("inv", ""))
	end)

	it("CanInvite handles group role", function()
		assert.is_true(L.CanInvite(false, false, false))
		assert.is_false(L.CanInvite(true, false, false))
		assert.is_true(L.CanInvite(true, false, true))
	end)

	it("ThanksEligible checks each gate", function()
		local base = {
			duration = 120,
			appliedAgo = 3,
			casterIsPlayer = true,
			inGroup = false,
			isMe = false,
			inCombat = false,
			sinceLoading = 6,
			now = 1000,
			lastSent = 997,
			lastByCaster = nil,
		}

		local function copy(t)
			local out = {}
			for k, v in pairs(t) do
				out[k] = v
			end
			return out
		end

		assert.is_true(L.ThanksEligible(base))

		local e = copy(base)
		e.duration = 119
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.appliedAgo = 3.1
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.casterIsPlayer = false
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.inGroup = true
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.isMe = true
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.inCombat = true
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.sinceLoading = 5.9
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.lastSent = 998
		assert.is_false(L.ThanksEligible(e))

		e = copy(base)
		e.lastByCaster = base.now - 299
		assert.is_false(L.ThanksEligible(e))
	end)

	it("PushLog caps to 8 entries by default", function()
		local log = {}
		for i = 1, 10 do
			L.PushLog(log, i)
		end
		assert.are.equal(8, #log)
		assert.are.same(10, log[1])
		assert.are.same(3, log[8])
	end)
end)
