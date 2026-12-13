local addonName, ns = ...
local L = ns.CooldownManagerLogic

local Sounds = {
	stats = { events = 0, played = 0, skippedSecret = 0, deduped = 0 },
	map = {},
}
ns.CooldownManagerSounds = Sounds

local function isSecretValue(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function aurasAreSecret()
	return type(C_Secrets) == "table"
		and type(C_Secrets.ShouldAurasBeSecret) == "function"
		and C_Secrets.ShouldAurasBeSecret() == true
end

local function mappedSound(map, aura)
	if type(map) ~= "table" then
		return nil
	end
	local info = type(aura.spellId) == "number" and type(map.bySpell) == "table" and map.bySpell[aura.spellId]
	if not info and type(aura.name) == "string" then
		info = type(map.byName) == "table" and map.byName[string.lower(aura.name)]
	end
	if type(info) ~= "table" then
		return nil
	end
	if info.onlyMine == true and aura.fromPlayer ~= true then
		return nil
	end
	return info.sound
end

function Sounds.SetMap(map)
	Sounds.map = type(map) == "table" and map or {}
end

function Sounds.OnAura(updateInfo)
	Sounds.stats.events = Sounds.stats.events + 1

	if aurasAreSecret() or isSecretValue(updateInfo) or type(updateInfo) ~= "table" then
		Sounds.stats.skippedSecret = Sounds.stats.skippedSecret + 1
		return
	end

	local addedAuras = updateInfo.addedAuras
	if isSecretValue(addedAuras) or type(addedAuras) ~= "table" then
		return
	end

	local auras = {}
	for _, aura in ipairs(addedAuras) do
		if isSecretValue(aura) or type(aura) ~= "table" then
			Sounds.stats.skippedSecret = Sounds.stats.skippedSecret + 1
		elseif not isSecretValue(aura.isHelpful) and aura.isHelpful == true then
			local spellId = aura.spellId
			if isSecretValue(spellId) then
				Sounds.stats.skippedSecret = Sounds.stats.skippedSecret + 1
			elseif type(spellId) == "number" then
				local name = aura.name
				if isSecretValue(name) or type(name) ~= "string" then
					name = nil
				end
				local fromPlayer = aura.isFromPlayerOrPlayerPet
				if isSecretValue(fromPlayer) then
					fromPlayer = nil
				else
					fromPlayer = fromPlayer == true
				end
				auras[#auras + 1] = { spellId = spellId, name = name, fromPlayer = fromPlayer }
			end
		end
	end

	if #auras == 0 then
		return
	end

	local matched = 0
	for _, aura in ipairs(auras) do
		if mappedSound(Sounds.map, aura) then
			matched = matched + 1
		end
	end

	local sounds = L.AddedSounds(auras, Sounds.map)
	Sounds.stats.deduped = Sounds.stats.deduped + math.max(0, matched - #sounds)

	for _, sound in ipairs(sounds) do
		if ns.Media:PlaySound(sound) then
			Sounds.stats.played = Sounds.stats.played + 1
		end
	end
end

ns.Debug:RegisterChecks("CooldownManager", function()
	return {
		{
			name = "sounds",
			run = function()
				local mappedCount = 0
				if type(Sounds.map) == "table" and type(Sounds.map.bySpell) == "table" then
					for _ in pairs(Sounds.map.bySpell) do
						mappedCount = mappedCount + 1
					end
				end
				return "INFO", Sounds.stats.played, Sounds.stats.skippedSecret, Sounds.stats.deduped, mappedCount
			end,
		},
	}
end)
