describe("GuildGamesLogic", function()
	local L

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/GuildGamesLogic.lua"))("MerrinxUI", ns)
		L = ns.GuildGamesLogic
	end)

	it("GG1: Pack and Split preserve empty fields", function()
		assert.are.equal("ST\tr1\t\t5", L.Pack("ST", "r1", nil, 5))
		assert.are.same({ "A", "", "B" }, L.Split("A\t\tB"))
	end)

	it("GG2: Serialize exactly matches OFA format and round-trips", function()
		local room = {
			game = "deathroll",
			stake = 5,
			unit = "g",
			host = "Knikin Granitfaust",
			players = { "Knikin Granitfaust", "Bob" },
			phase = "play",
			turn = 2,
			cur = 500,
			rolls = { 500 },
			board = "",
			win = 0,
			lose = 0,
			pay = 0,
			ev = "r:Knikin:500:1000",
			waiting = {},
		}

		assert.are.equal(
			"g=deathroll;s=5;u=g;h=Knikin Granitfaust;"
				.. "p=Knikin,Bob;ph=play;t=2;c=500;r=500,;b=;w=0;l=0;"
				.. "pay=0;ev=r:Knikin:500:1000;wt=",
			L.Serialize(room)
		)

		local out = L.Deserialize("r1", L.Serialize(room))
		assert.are.same({ "Knikin", "Bob" }, out.players)
		assert.are.equal(500, out.rolls[1])
		assert.is_nil(out.rolls[2])
	end)

	it("GG3: Full and Short normalize names", function()
		assert.are.equal("Knikin Granitfaust", L.Full(" Knikin Granitfaust-CAMWOW "))
		assert.is_nil(L.Full("   "))
		assert.are.equal("Knikin", L.Short("Knikin Granitfaust"))
		assert.are.equal("?", L.Short(nil))
	end)

	it("GG4: MakeRollPattern supports positional placeholders", function()
		local pattern, order = L.MakeRollPattern("%s rolls %d (%d-%d)")
		assert.are.same({ "Bob", 37, 1, 100 }, { L.ParseRoll("Bob rolls 37 (1-100)", pattern, order) })

		local pattern2, order2 = L.MakeRollPattern("%1$s würfelt. Ergebnis: %2$d (%3$d-%4$d)")
		assert.are.same({ "Bob", 37, 1, 100 }, { L.ParseRoll("Bob würfelt. Ergebnis: 37 (1-100)", pattern2, order2) })
	end)

	it("GG5: Death roll action flow and validation", function()
		local room = L.NewRoom("r1", "deathroll", 5, "g", "A")
		room.players = { "A", "B" }
		assert.is_true(L.Start(room))

		assert.are.equal("continue", L.ApplyAction(room, "A", "roll", 400, 1, 1000))
		assert.are.equal(400, room.cur)
		assert.are.equal(2, room.turn)
		assert.is_nil(L.ApplyAction(room, "A", "roll", 300, 1, 400))
		assert.is_nil(L.ApplyAction(room, "B", "roll", 300, 1, 1000))
		assert.are.equal("done", L.ApplyAction(room, "B", "roll", 1, 1, 400))
		assert.are.equal(1, room.win)
		assert.are.equal(2, room.lose)
		assert.are.equal(5, room.pay)
	end)

	it("GG6: High/Low tie handling and stake payment", function()
		local tieRoom = L.NewRoom("r2", "highlow", 0, "g", "A")
		tieRoom.players = { "A", "B" }
		L.Start(tieRoom)
		assert.are.equal("continue", L.ApplyAction(tieRoom, "A", "roll", 50, 1, 100))
		assert.are.equal("tie", L.ApplyAction(tieRoom, "B", "roll", 50, 1, 100))
		assert.is_nil(tieRoom.rolls[1])
		assert.is_nil(tieRoom.rolls[2])

		local room = L.NewRoom("r3", "highlow", 100, "s", "A")
		room.players = { "A", "B" }
		L.Start(room)
		assert.are.equal("continue", L.ApplyAction(room, "A", "roll", 60, 1, 100))
		assert.are.equal("done", L.ApplyAction(room, "B", "roll", 20, 1, 100))
		assert.are.equal(40, room.pay)
		assert.are.same({ "A", "B", 4000 }, { L.Payment(room) })
	end)

	it("GG7: Tic Tac Toe moves, wins and draw", function()
		local room = L.NewRoom("r4", "ttt", 2, "g", "A")
		room.players = { "A", "B" }
		L.Start(room)
		assert.are.equal("continue", L.ApplyAction(room, "A", "move", 1))
		assert.are.equal("X--------", room.board)
		assert.are.equal("continue", L.ApplyAction(room, "B", "move", 4))
		assert.are.equal("continue", L.ApplyAction(room, "A", "move", 2))
		assert.are.equal("continue", L.ApplyAction(room, "B", "move", 5))
		assert.are.equal("done", L.ApplyAction(room, "A", "move", 3))
		assert.are.equal(1, room.win)
		assert.are.equal(2, room.lose)

		local draw = L.NewRoom("r5", "ttt", 0, "g", "A")
		draw.players = { "A", "B" }
		L.Start(draw)
		L.ApplyAction(draw, "A", "move", 1)
		L.ApplyAction(draw, "B", "move", 2)
		L.ApplyAction(draw, "A", "move", 3)
		L.ApplyAction(draw, "B", "move", 5)
		L.ApplyAction(draw, "A", "move", 4)
		L.ApplyAction(draw, "B", "move", 6)
		L.ApplyAction(draw, "A", "move", 8)
		L.ApplyAction(draw, "B", "move", 7)
		assert.are.equal("done", L.ApplyAction(draw, "A", "move", 9))
		assert.are.equal(0, draw.win)
		assert.are.equal(0, draw.lose)
	end)

	it("GG8: Timeout, Successor, EventText and CountGame", function()
		local room = L.NewRoom("r6", "deathroll", 10, "g", "A")
		room.players = { "A", "B", "C" }
		L.Start(room)
		assert.are.equal("done", L.Timeout(room, "A"))
		assert.are.equal(3, room.win)
		assert.are.equal(1, room.lose)

		local hostRoom = {
			host = "A",
			players = { "A", "Bot", "B" },
			waiting = { "C" },
		}
		assert.are.equal(
			"B",
			L.Successor(hostRoom, function(name)
				return name == "Bot"
			end)
		)

		assert.are.equal("Knikin rolls 500 (1-1000)", L.EventText("r:Knikin:500:1000"))
		assert.are.equal("A tie - the tied players roll again.", L.EventText("tie"))
		assert.is_nil(L.EventText(nil))

		local stats = L.CountGame({}, {
			game = "highlow",
			players = { "Me", "You" },
			win = 1,
			lose = 2,
			pay = 40,
			unit = "s",
		}, "Me")
		assert.are.same({ w = 1, l = 0, d = 0, gw = 4000, gl = 0 }, stats.highlow)
	end)
end)
