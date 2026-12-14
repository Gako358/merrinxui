describe("BlessingsSyncLogic", function()
	local ns
	local L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/BlessingsSyncLogic.lua"))("MerrinxUI", ns)
		L = ns.BlessingsSyncLogic
	end)

	local function allAssignments(bid)
		local assignments = {}
		for _, class in ipairs(L.CLASSES) do
			assignments[class] = bid
		end
		return assignments
	end

	local function zeroAssignments(overrides)
		local assignments = allAssignments(0)
		for class, bid in pairs(overrides or {}) do
			assignments[class] = bid
		end
		return assignments
	end

	it("encodes and decodes SELF, round-tripping the rank table", function()
		local ranks = {
			[1] = { rank = 5, talent = 0 },
			[2] = { rank = 7, talent = 0 },
			[3] = { rank = 1, talent = 0 },
			[4] = { rank = 1, talent = 0 },
		}
		local encoded = L.EncodeSelf(ranks, { WARRIOR = 2, ROGUE = 2, PRIEST = 1 })
		assert.are.equal("SELF 507010nnnnnn@221nnnnnn", encoded)

		local decoded = L.Decode(encoded)
		assert.are.equal("SELF", decoded.kind)
		assert.are.same({
			[1] = { rank = 5, talent = 0 },
			[2] = { rank = 7, talent = 0 },
			[3] = { rank = 1, talent = 0 },
		}, decoded.ranks)
		assert.are.same(zeroAssignments({ WARRIOR = 2, ROGUE = 2, PRIEST = 1 }), decoded.assignments)
	end)

	it("decodes an all-n SELF as empty ranks and all-zero assignments", function()
		local decoded = L.Decode("SELF nnnnnnnnnnnn@nnnnnnnnn")
		assert.are.equal("SELF", decoded.kind)
		assert.are.same({}, decoded.ranks)
		assert.are.same(zeroAssignments(), decoded.assignments)
	end)

	it("decodes REQ but not bare SELF or REQX", function()
		assert.is_nil(L.Decode("SELF"))
		assert.are.same({ kind = "REQ" }, L.Decode("REQ"))
		assert.is_nil(L.Decode("REQX"))
	end)

	it("decodes ASSIGN with a wired name and rejects out-of-range ids", function()
		assert.are.same(
			{ kind = "ASSIGN", name = "Pallyblaze Forever", class = "WARRIOR", bid = 2 },
			L.Decode("ASSIGN Pallyblaze_Forever 1 2")
		)
		assert.is_nil(L.Decode("ASSIGN Pallyblaze_Forever 10 2"))
		assert.is_nil(L.Decode("ASSIGN Pallyblaze_Forever 1 9"))
	end)

	it("decodes PASSIGN", function()
		local decoded = L.Decode("PASSIGN Bob@21nnnnnn3")
		assert.are.equal("PASSIGN", decoded.kind)
		assert.are.equal("Bob", decoded.name)
		assert.are.same(zeroAssignments({ WARRIOR = 2, ROGUE = 1, SHAMAN = 3 }), decoded.assignments)
	end)

	it("decodes MASSIGN", function()
		assert.are.same({ kind = "MASSIGN", name = "Bob", bid = 3 }, L.Decode("MASSIGN Bob 3"))
	end)

	it("decodes NASSIGN with unwired targets", function()
		local decoded = L.Decode("NASSIGN Bob 1 Tank_Guy 3@Bob 3 Healz 0")
		assert.are.equal("NASSIGN", decoded.kind)
		assert.are.same({
			{ pally = "Bob", class = "WARRIOR", target = "Tank Guy", bid = 3 },
			{ pally = "Bob", class = "PRIEST", target = "Healz", bid = 0 },
		}, decoded.records)
	end)

	it("decodes CLEAR and CLEAR SKIP", function()
		assert.are.same({ kind = "CLEAR", skip = false }, L.Decode("CLEAR"))
		assert.are.same({ kind = "CLEAR", skip = true }, L.Decode("CLEAR SKIP"))
	end)

	it("rejects unknown kinds, empty and oversized messages", function()
		assert.is_nil(L.Decode("FREEASSIGN NO | SYMCOUNT 3"))
		assert.is_nil(L.Decode("PPLEADER x"))
		assert.is_nil(L.Decode(""))
		assert.is_nil(L.Decode(string.rep("a", 256)))
	end)

	it("packs EncodeNormal into 5-record batches, wiring names", function()
		local records = {}
		for i = 1, 7 do
			records[i] = { pally = "Tank Guy", class = "WARRIOR", target = "Target " .. i, bid = 1 }
		end

		local messages = L.EncodeNormal(records)
		assert.are.equal(2, #messages)

		for _, msg in ipairs(messages) do
			assert.is_true(#msg <= L.MAX_BYTES)
			assert.are.equal("NASSIGN ", msg:sub(1, 8))
			assert.is_not_nil(msg:find("Tank_Guy", 1, true))
		end

		local firstRecords = {}
		for r in messages[1]:sub(9):gmatch("[^@]+") do
			table.insert(firstRecords, r)
		end
		local secondRecords = {}
		for r in messages[2]:sub(9):gmatch("[^@]+") do
			table.insert(secondRecords, r)
		end
		assert.are.equal(5, #firstRecords)
		assert.are.equal(2, #secondRecords)
	end)

	it("chooses the send channel", function()
		assert.are.equal("INSTANCE_CHAT", L.Channel(true, true))
		assert.are.equal("RAID", L.Channel(false, true))
		assert.are.equal("PARTY", L.Channel(false, false))
	end)

	it("authorizes by sender rank or self-targeting", function()
		assert.is_true(L.Authorized("ASSIGN", "Bob", "Carl", "leader"))
		assert.is_false(L.Authorized("ASSIGN", "Bob", "Carl", nil))
		assert.is_true(L.Authorized("ASSIGN", "Bob", "Bob", nil))
		assert.is_false(L.Authorized("CLEAR", "Bob", "Bob", "assistant"))
		assert.is_true(L.Authorized("CLEAR", "Bob", "Bob", "leader"))
	end)

	it("applies assignment messages while respecting the allowed set", function()
		local assignments = { WARRIOR = 0, ROGUE = 0 }
		local allowed = { [2] = true }

		assert.is_false(L.ApplyAssign(assignments, { kind = "MASSIGN", bid = 6 }, allowed))
		assert.are.same({ WARRIOR = 0, ROGUE = 0 }, assignments)

		assert.is_true(L.ApplyAssign(assignments, { kind = "MASSIGN", bid = 2 }, allowed))
		assert.are.same(allAssignments(2), assignments)

		assert.is_false(L.ApplyAssign(assignments, { kind = "MASSIGN", bid = 2 }, allowed))

		assert.is_true(L.ApplyAssign(assignments, { kind = "CLEAR" }, allowed))
		assert.are.same(allAssignments(0), assignments)
	end)

	it("applies normal overrides, skipping foreign pallies, unknown targets and disallowed bids", function()
		local overrides = {}
		local isMe = function(name)
			return name == "Bob"
		end
		local keyFor = function(name)
			if name == "Unknown" then
				return nil
			end
			return name
		end
		local allowed = { [2] = true }

		assert.is_true(L.ApplyNormal(overrides, { { pally = "Bob", target = "Tank", bid = 2 } }, isMe, keyFor, allowed))
		assert.are.same({ Tank = 2 }, overrides)

		assert.is_false(
			L.ApplyNormal(overrides, { { pally = "Carl", target = "Heal", bid = 3 } }, isMe, keyFor, allowed)
		)
		assert.is_false(
			L.ApplyNormal(overrides, { { pally = "Bob", target = "Unknown", bid = 2 } }, isMe, keyFor, allowed)
		)
		assert.is_false(
			L.ApplyNormal(overrides, { { pally = "Bob", target = "Tank", bid = 6 } }, isMe, keyFor, allowed)
		)
		assert.are.same({ Tank = 2 }, overrides)

		assert.is_true(L.ApplyNormal(overrides, { { pally = "Bob", target = "Tank", bid = 0 } }, isMe, keyFor, allowed))
		assert.are.same({}, overrides)
	end)

	it("reports class conflicts against peers, ignoring bid 0", function()
		local mine = { WARRIOR = 2, ROGUE = 2, PRIEST = 0 }
		local peers = {
			A = { assignments = { WARRIOR = 2, ROGUE = 1, PRIEST = 0 } },
		}

		assert.are.same({ { class = "WARRIOR", bid = 2, peer = "A" } }, L.Conflicts(mine, peers))
	end)

	it("wires and unwires names round-trip", function()
		assert.are.equal("Pallyblaze_Forever", L.Wire("Pallyblaze Forever"))
		assert.are.equal("Pallyblaze Forever", L.Unwire("Pallyblaze_Forever"))
		assert.are.equal("Pallyblaze Forever", L.Unwire(L.Wire("Pallyblaze Forever")))
	end)
end)
