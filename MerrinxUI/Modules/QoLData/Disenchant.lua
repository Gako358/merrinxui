local addonName, ns = ...

local DUST = { 10940, 10940, 10940, 11083, 11083, 11137, 11137, 11176, 11176, 16204, 16204 }
local ESS = { 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203, 16203 }
local SHARD = { nil, 10978, 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 14344 }
local DMIN = { 1, 2, 4, 1, 2, 1, 2, 1, 2, 1, 2 }
local DMAX = { 2, 3, 6, 2, 5, 2, 5, 2, 5, 2, 5 }
local EMIN = { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2 }
local EMAX = { 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 3 }
local TOP = { 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 999 }

local green = {}
for i, top in ipairs(TOP) do
	local shard = SHARD[i]
	local dustArmor = shard and 0.75 or 0.8
	local essenceArmor = 0.2
	local dustWeapon = 0.2
	local essenceWeapon = shard and 0.75 or 0.8
	local armor = {
		{ DUST[i], dustArmor, DMIN[i], DMAX[i] },
		{ ESS[i], essenceArmor, EMIN[i], EMAX[i] },
	}
	local weapon = {
		{ DUST[i], dustWeapon, DMIN[i], DMAX[i] },
		{ ESS[i], essenceWeapon, EMIN[i], EMAX[i] },
	}
	if shard then
		armor[3] = { shard, 0.05, 1, 1 }
		weapon[3] = { shard, 0.05, 1, 1 }
	end
	green[i] = { top, armor = armor, weapon = weapon }
end

ns.DisenchantData = {
	[2] = green,
	[3] = {
		{ 25, armor = { { 10978, 1, 1, 1 } } },
		{ 30, armor = { { 11084, 1, 1, 1 } } },
		{ 35, armor = { { 11138, 1, 1, 1 } } },
		{ 40, armor = { { 11139, 1, 1, 1 } } },
		{ 45, armor = { { 11177, 1, 1, 1 } } },
		{ 50, armor = { { 11178, 1, 1, 1 } } },
		{ 55, armor = { { 14343, 1, 1, 1 } } },
		{ 999, armor = { { 14344, 0.995, 1, 1 }, { 20725, 0.005, 1, 1 } } },
	},
	[4] = {
		{ 45, armor = { { 11177, 1, 2, 4 } } },
		{ 50, armor = { { 11178, 1, 2, 4 } } },
		{ 55, armor = { { 14344, 1, 2, 4 } } },
		{ 60, armor = { { 20725, 1, 1, 1 } } },
		{ 999, armor = { { 20725, 1, 1, 2 } } },
	},
}
