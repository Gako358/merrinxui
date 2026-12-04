describe("PetTrainingLogic", function()
	local ns, L

	before_each(function()
		ns = {}
		assert(loadfile("MerrinxUI/Modules/QoLData/PetTraining.lua"))("MerrinxUI", ns)
		assert(loadfile("MerrinxUI/Modules/PetTrainingLogic.lua"))("MerrinxUI", ns)
		L = ns.PetTrainingLogic
	end)

	it("computes the known rank for an ability", function()
		local teach = {
			[100] = { "Great Stamina", 1 },
			[101] = { "Great Stamina", 2 },
			[102] = { "Great Stamina", 3 },
		}
		local known = { [100] = true, [101] = false, [102] = true }
		assert.are.equal(
			3,
			L.KnownRank(teach, "Great Stamina", function(id)
				return known[id]
			end)
		)
	end)

	it("lists available ranks", function()
		local ranks = {
			{ "Great Stamina", 1, 10 },
			{ "Great Stamina", 2, 12 },
			{ "Great Stamina", 3, 18 },
		}

		local onlyTop = L.Available(ranks, 18, { ["Great Stamina"] = 1 }, false)
		assert.are.same({ { "Great Stamina", 3, 18 } }, onlyTop)

		local withLower = L.Available(ranks, 18, { ["Great Stamina"] = 1 }, true)
		assert.are.same({ { "Great Stamina", 2, 12 }, { "Great Stamina", 3, 18 } }, withLower)
	end)

	it("finds the nearest trainer by faction availability", function()
		local trainers = {
			{ name = "A", side = "A" },
			{ name = "AH", side = "AH" },
			{ name = "H", side = "H" },
		}
		assert.are.equal("A", L.NearestTrainer(trainers, "Alliance").name)
		assert.are.equal("AH", L.NearestTrainer({ { name = "AH", side = "AH" } }, "Horde").name)
	end)

	it("ports sane pet training data", function()
		local data = ns.PetTrainingData
		assert.are.equal(17, #data.TRAINERS)
		assert.is_true(next(data.TEACH_SPELLS) ~= nil)
		assert.is_true(#data.TRAINER_RANKS > 0)
		assert.is_true(#data.TRAINER_RANKS <= 80)
		for _, row in ipairs(data.TRAINER_RANKS) do
			assert.are.equal("string", type(row[1]))
			assert.are.equal("number", type(row[2]))
			assert.are.equal("number", type(row[3]))
			assert.is_true(row[3] > 0)
		end
	end)
end)
