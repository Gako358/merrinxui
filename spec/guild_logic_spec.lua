describe("GuildLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/GuildLogic.lua"))("MerrinxUI", ns)
		L = ns.GuildLogic
	end)

	it("GL1: encodes positions with rounded 1e4 coordinates", function()
		assert.are.equal(
			"P\t1429\t6543\t7012\tMAGE\t25\ta1b2c3",
			L.EncodePosition(1429, 0.65432, 0.70119, "MAGE", 25, "a1b2c3")
		)
	end)

	it("GL2: decodes P messages and handles missing token", function()
		local data = L.Decode("P\t1429\t6543\t7012\tMAGE\t25\ta1b2c3")
		assert.are.same("P", data.kind)
		assert.are.equal(1429, data.map)
		assert.are.equal(0.6543, data.x)
		assert.are.equal(0.7012, data.y)
		assert.are.equal("a1b2c3", data.token)

		local noToken = L.Decode("P\t1429\t6543\t7012\tMAGE\t25")
		assert.are.same("", noToken.token)
	end)

	it("GL3: decodes I, X, Q and rejects bad messages", function()
		local i = L.Decode("I\tdeadmines\tROGUE\t20\tffffff")
		assert.are.same("I", i.kind)
		assert.are.equal("deadmines", i.key)

		assert.are.same({ kind = "X" }, L.Decode("X"))
		assert.are.same({ kind = "Q" }, L.Decode("Q"))
		assert.is_nil(L.Decode("Z"))
		assert.is_nil(L.Decode("P\tabc"))
	end)

	it("GL4: decodes OpenMap payloads with coordinate bounds", function()
		local l1 = L.DecodeOpenMap("L1\t1429\t0.5\t0.25\tMAGE\t30")
		assert.are.same("L1", l1.kind)
		assert.are.equal(1429, l1.map)
		assert.are.equal(0.5, l1.x)
		assert.are.equal(0.25, l1.y)

		assert.is_nil(L.DecodeOpenMap("L1\t1429\t1.5\t0.25\tMAGE\t30"))
		assert.are.same({ kind = "L0" }, L.DecodeOpenMap("L0"))
	end)

	it("GL5: decides whether sharing should send", function()
		local last = { map = 1429, x = 0.5, y = 0.5, t = 100 }
		assert.is_false(L.ShouldSend(last, 103, 1429, 0.5015, 0.5))
		assert.is_true(L.ShouldSend(last, 103, 1429, 0.503, 0.5))
		assert.is_true(L.ShouldSend(last, 161, 1429, 0.5, 0.5))
		assert.is_true(L.ShouldSend(last, 103, 1453, 0.5, 0.5))
	end)

	it("GL6: compares dotted versions with suffix precedence", function()
		assert.are.equal(-1, L.CompareVersions("1.0.30", "1.0.31"))
		assert.are.equal(1, L.CompareVersions("1.1.0", "1.0.99"))
		assert.are.equal(-1, L.CompareVersions("1.0.31-rc.1", "1.0.31"))
	end)
end)
