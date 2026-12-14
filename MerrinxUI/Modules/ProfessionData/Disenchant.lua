local addonName, ns = ...

-- Vanilla-era Disenchant reference tables (SlappyUI 2.19.1, ported with permission).
-- Guaranteed (minimum) counts always drop and are counted; the random extra on top
-- is a bonus and is left out of the gross value estimate.
ns.ProfessionDisenchantData = {
	materials = {
		[10940] = "Strange Dust",
		[10938] = "Lesser Magic Essence",
		[10939] = "Greater Magic Essence",
		[10978] = "Small Glimmering Shard",
		[10998] = "Lesser Astral Essence",
		[11082] = "Greater Astral Essence",
		[11083] = "Soul Dust",
		[11084] = "Large Glimmering Shard",
		[11134] = "Lesser Mystic Essence",
		[11138] = "Small Glowing Shard",
		[11135] = "Greater Mystic Essence",
		[11137] = "Vision Dust",
		[11139] = "Large Glowing Shard",
		[11174] = "Lesser Nether Essence",
		[11177] = "Small Radiant Shard",
		[11175] = "Greater Nether Essence",
		[11176] = "Dream Dust",
		[11178] = "Large Radiant Shard",
		[16202] = "Lesser Eternal Essence",
		[14343] = "Small Brilliant Shard",
		[16203] = "Greater Eternal Essence",
		[16204] = "Illusion Dust",
		[14344] = "Large Brilliant Shard",
		[20725] = "Nexus Crystal",
	},
	-- lo, hi, dust, essence, shard, dust%, essence%, shard%, dust min, essence min, dust max, essence max.
	-- 21-25 has unusual 75/15/10 odds. 51-55 uses 75/22/3.
	tiers = {
		{ 5, 15, 10940, 10938, nil, 80, 20, 0, 1, 1, 2, 2 },
		{ 16, 20, 10940, 10939, 10978, 75, 20, 5, 2, 1, 3, 2 },
		{ 21, 25, 10940, 10998, 10978, 75, 15, 10, 4, 1, 6, 2 },
		{ 26, 30, 11083, 11082, 11084, 75, 20, 5, 1, 1, 2, 2 },
		{ 31, 35, 11083, 11134, 11138, 75, 20, 5, 2, 1, 5, 2 },
		{ 36, 40, 11137, 11135, 11139, 75, 20, 5, 1, 1, 2, 2 },
		{ 41, 45, 11137, 11174, 11177, 75, 20, 5, 2, 1, 5, 2 },
		{ 46, 50, 11176, 11175, 11178, 75, 20, 5, 1, 1, 2, 2 },
		{ 51, 55, 11176, 16202, 14343, 75, 22, 3, 2, 1, 5, 2 },
		{ 56, 60, 16204, 16203, 14344, 75, 20, 5, 1, 1, 2, 2 },
		{ 61, 65, 16204, 16203, 14344, 75, 20, 5, 2, 2, 5, 3 },
	},
	-- Blue items give one shard. 56+ gives a Large Brilliant Shard; the small
	-- Nexus Crystal bonus chance on top of it is not counted.
	rareShards = {
		{ 1, 25, 10978 },
		{ 26, 30, 11084 },
		{ 31, 35, 11138 },
		{ 36, 40, 11139 },
		{ 41, 45, 11177 },
		{ 46, 50, 11178 },
		{ 51, 55, 14343 },
		{ 56, 65, 14344 },
	},
}
