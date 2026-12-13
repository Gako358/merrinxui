local addonName, ns = ...

local PL = ns.CooldownManagerProcLogic

local CooldownManagerProcs = {}
ns.CooldownManagerProcs = CooldownManagerProcs

local Procs = CooldownManagerProcs

local ENCHANT_SLOTS = { 16, 17, 18 }

local function playerClass()
	local _, class = UnitClass("player")
	return class
end

local function enchantLink(slot)
	local link = GetInventoryItemLink("player", slot)
	if link == nil or issecretvalue(link) then
		return nil
	end
	return link
end

function Procs.EnchantIds()
	local out = {}
	for _, slot in ipairs(ENCHANT_SLOTS) do
		local id = PL.EnchantId(enchantLink(slot))
		if id then
			out[id] = true
		end
	end
	return out
end

local function pcallKnown(fn, id)
	if type(fn) ~= "function" then
		return false
	end
	local ok, value = pcall(fn, id)
	if not ok or issecretvalue(value) or type(value) ~= "boolean" then
		return false
	end
	return value
end

function Procs.IsKnown(id)
	if type(id) ~= "number" then
		return false
	end
	local known = type(C_SpellBook) == "table" and pcallKnown(C_SpellBook.IsSpellKnown, id)
	known = known or pcallKnown(IsPlayerSpell, id)
	known = known or pcallKnown(_G.IsSpellKnown, id)
	return known == true
end

function Procs.Detect(class)
	local enchants = Procs.EnchantIds()
	local detected = PL.Detect(PL.PROCS, class, enchants, Procs.IsKnown)
	Procs.last = { enchants = enchants, detected = detected }
	return detected
end

local function enchantSummary()
	local parts = {}
	for _, slot in ipairs(ENCHANT_SLOTS) do
		local link = GetInventoryItemLink("player", slot)
		if link == nil then
			parts[#parts + 1] = slot .. "=none"
		elseif issecretvalue(link) then
			parts[#parts + 1] = slot .. "=secret"
		else
			parts[#parts + 1] = slot .. "=" .. tostring(PL.EnchantId(link) or "none")
		end
	end
	return table.concat(parts, ", ")
end

local function talentSummary()
	local parts = {}
	for _, proc in ipairs(PL.PROCS) do
		if proc.class and type(proc.talents) == "table" then
			local ids = {}
			for _, id in ipairs(proc.talents) do
				ids[#ids + 1] = id .. "=" .. tostring(Procs.IsKnown(id))
			end
			parts[#parts + 1] = proc.key .. "(" .. proc.class .. "):" .. table.concat(ids, ",")
		end
	end
	return table.concat(parts, "; ")
end

local function unresolvedBuffIds()
	local unresolved = {}
	local canResolve = type(C_Spell) == "table" and type(C_Spell.GetSpellName) == "function"
	for _, id in ipairs(PL.BuffIds(PL.PROCS)) do
		local name = canResolve and C_Spell.GetSpellName(id) or nil
		if type(name) ~= "string" or issecretvalue(name) then
			unresolved[#unresolved + 1] = id
		end
	end
	return unresolved
end

ns.Debug:RegisterChecks("CooldownManager", function()
	return {
		{
			name = "procs enchants",
			run = function()
				return "INFO", enchantSummary()
			end,
		},
		{
			name = "procs talents",
			run = function()
				return "INFO", playerClass(), talentSummary()
			end,
		},
		{
			name = "procs buff ids",
			run = function()
				local unresolved = unresolvedBuffIds()
				if #unresolved == 0 then
					return "PASS", #PL.BuffIds(PL.PROCS)
				end
				return "INFO", "unresolved", table.concat(unresolved, ",")
			end,
		},
		{
			name = "procs detected",
			run = function()
				local last = Procs.last
				if type(last) ~= "table" then
					return "INFO", "not run"
				end
				return "INFO", table.concat(last.detected or {}, ",")
			end,
		},
		{
			name = "procs dismissed",
			run = function()
				local module = ns.addon:GetModule("CooldownManager", true)
				if not module or type(module.ClassState) ~= "function" then
					return "INFO", "module unavailable"
				end
				local state = module:ClassState()
				local dismissed = type(state) == "table" and state.dismissedProcs or {}
				local keys = {}
				for key in pairs(dismissed) do
					keys[#keys + 1] = key
				end
				table.sort(keys)
				return "INFO", table.concat(keys, ",")
			end,
		},
	}
end)
