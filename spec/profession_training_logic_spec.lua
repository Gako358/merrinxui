describe("ProfessionTrainingLogic", function()
	local L
	local Data

	before_each(function()
		local ns = {}
		assert(loadfile("MerrinxUI/Modules/ProfessionData/Training.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/ProfessionTrainingLogic.lua"))("MerrinxUI", ns)
		L = ns.ProfessionTrainingLogic
		Data = ns.ProfessionTrainingData
	end)

	it("RankFromMaxSkill maps skill caps to ranks", function()
		assert.are.equal(0, L.RankFromMaxSkill(0))
		assert.are.equal(1, L.RankFromMaxSkill(50))
		assert.are.equal(1, L.RankFromMaxSkill(75))
		assert.are.equal(2, L.RankFromMaxSkill(150))
		assert.are.equal(3, L.RankFromMaxSkill(225))
		assert.are.equal(4, L.RankFromMaxSkill(300))
	end)

	it("Places puts seen entries first, deduped, then faction-filtered shipped entries", function()
		local shipped = {
			{ "Alice", "Zone A", 10, 20, "A" },
			{ "Bob", "Zone H", 30, 40, "H" },
			{ "Carl", "Zone AH", 50, 60, "AH" },
		}
		local seen = { { "Bob", "Zone H Seen", 31, 41 } }

		local places = L.Places(shipped, seen, "H")
		assert.are.equal(2, #places)
		assert.are.equal("Bob", places[1].name)
		assert.is_true(places[1].seen)
		assert.are.equal("Zone H Seen", places[1].zone)
		assert.are.equal("Carl", places[2].name)
		assert.is_nil(places[2].seen)

		local placesA = L.Places(shipped, nil, "A")
		assert.are.equal(2, #placesA)
		assert.are.equal("Alice", placesA[1].name)
		assert.are.equal("Carl", placesA[2].name)
	end)

	it("Steps reads shipped Alchemy data filtered by faction", function()
		local stepsHorde = L.Steps(Data.alchemy, nil, "H")
		local rank4 = stepsHorde[3]
		assert.are.equal(4, rank4.rank)
		assert.are.equal(1, #rank4.trainers)
		assert.are.equal("Rogvar", rank4.trainers[1].name)

		local stepsAlliance = L.Steps(Data.alchemy, nil, "A")
		local rank4Alliance = stepsAlliance[3]
		assert.are.equal(1, #rank4Alliance.trainers)
		assert.are.equal("Kylanna Windwhisper", rank4Alliance.trainers[1].name)
	end)

	it("Steps keeps only the faction's book seller for Cooking rank 3", function()
		local stepsHorde = L.Steps(Data.cooking, nil, "H")
		local rank3 = stepsHorde[2]
		assert.are.equal(3, rank3.rank)
		assert.is_not_nil(rank3.book)
		assert.are.equal(1, #rank3.book.sellers)
		assert.are.equal("Wulan", rank3.book.sellers[1].name)
	end)

	it("Steps lists seen trainers first for the requested rank", function()
		local seen = { [2] = { { "X", "Tanaris", 50, 50 } } }
		local stepsHorde = L.Steps(Data.alchemy, seen, "H")
		local rank2 = stepsHorde[1]
		assert.are.equal(2, rank2.rank)
		assert.are.equal("X", rank2.trainers[1].name)
		assert.is_true(rank2.trainers[1].seen)
	end)

	it("RankOfService resolves by spell ID or by name/subtext", function()
		assert.are.equal("alchemy", L.RankOfService(3465))
		local key, rank = L.RankOfService(3465)
		assert.are.equal("alchemy", key)
		assert.are.equal(3, rank)

		local key2, rank2 = L.RankOfService(nil, "Artisan First Aid")
		assert.are.equal("firstaid", key2)
		assert.are.equal(4, rank2)

		assert.is_nil(L.RankOfService(nil, "Apprentice Alchemist"))
	end)

	it("RememberTrainer updates an existing name and caps the list at 6", function()
		local store = {}
		assert.is_true(L.RememberTrainer(store, "alchemy", 2, "Rogvar", "Swamp of Sorrows", 48.5, 55.8))
		assert.is_false(L.RememberTrainer(store, "alchemy", 2, "Rogvar", "Swamp of Sorrows", 48.5, 55.8))
		assert.is_true(L.RememberTrainer(store, "alchemy", 2, "Rogvar", "Elsewhere", 1, 2))
		assert.are.equal("Elsewhere", store.alchemy[2][1][2])

		for i = 1, 5 do
			L.RememberTrainer(store, "alchemy", 2, "Trainer" .. i, "Zone", 1, 2)
		end
		assert.are.equal(6, #store.alchemy[2])
		assert.is_false(L.RememberTrainer(store, "alchemy", 2, "Trainer7", "Zone", 1, 2))
		assert.are.equal(6, #store.alchemy[2])

		assert.is_false(L.RememberTrainer(store, "alchemy", 2, nil, "Zone", 1, 2))
	end)

	it("Lines reports the not-learned state and the next-step header", function()
		local steps = L.Steps(Data.alchemy, nil, "H")
		local lines = L.Lines("Alchemy", 0, nil, nil, steps)
		assert.are.equal("You have not learned Alchemy.", lines[1].text)
		assert.are.equal("dim", lines[1].colorKey)

		local lines2 = L.Lines("Alchemy", 1, 60, 75, steps)
		local found
		for _, line in ipairs(lines2) do
			if line.text:find("Journeyman", 1, true) then
				found = line
				break
			end
		end
		assert.is_not_nil(found)
		assert.are.equal("current", found.colorKey)
	end)
end)
