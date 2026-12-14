local addonName, ns = ...

local Gathering = {}
ns.ProfessionGathering = Gathering

local EXPECTED_COUNTS = { herbalism = 28, mining = 28, skinning = 54 }

local owner
local hooked = false

local function gatherSeenStore()
	if type(owner) ~= "table" or type(owner.db) ~= "table" or type(owner.db.global) ~= "table" then
		return nil
	end
	local global = owner.db.global
	global.gatherSeen = type(global.gatherSeen) == "table" and global.gatherSeen or {}
	return global.gatherSeen
end

local function currentZone()
	local zone = type(GetRealZoneText) == "function" and GetRealZoneText() or nil
	return type(zone) == "string" and zone ~= "" and zone or nil
end

local function readTooltip(tooltip)
	if owner == nil then
		return
	end
	if type(tooltip) ~= "table" or type(tooltip.GetName) ~= "function" then
		return
	end
	if tooltip.IsForbidden and tooltip:IsForbidden() then
		return
	end

	local base = tooltip:GetName()
	if not base then
		return
	end
	local first = _G[base .. "TextLeft1"]
	local name = first and first.GetText and first:GetText()
	if type(name) ~= "string" or issecretvalue(name) then
		return
	end
	if not ns.ProfessionGatheringLogic.IsNode(ns.ProfessionGatheringData, name) then
		return
	end

	local skill
	local numLines = tooltip.NumLines and tooltip:NumLines() or 4
	for i = 2, math.min(6, numLines) do
		local line = _G[base .. "TextLeft" .. i]
		local text = line and line.GetText and line:GetText()
		if type(text) == "string" and not issecretvalue(text) then
			local parsed = ns.ProfessionGatheringLogic.ParseRequires(text)
			if parsed then
				skill = parsed
			end
		end
	end

	local store = gatherSeenStore()
	if store then
		ns.ProfessionGatheringLogic.RememberNode(store, name, skill, currentZone())
	end
end

local function hookTooltip()
	if hooked or type(_G.GameTooltip) ~= "table" or type(GameTooltip.HookScript) ~= "function" then
		return
	end
	hooked = true
	GameTooltip:HookScript("OnShow", function(self)
		pcall(readTooltip, self)
	end)
end

function Gathering:IsGathering(key)
	return ns.ProfessionGatheringLogic.SKILL_LINES[key] ~= nil
end

function Gathering:Skill(key)
	if owner == nil or type(owner.KnownSkills) ~= "function" then
		return nil
	end
	local ok, skills = pcall(owner.KnownSkills, owner)
	if not ok or type(skills) ~= "table" then
		return nil
	end
	local info = skills[key]
	return type(info) == "table" and info.skill or nil
end

function Gathering:Records(key)
	if owner == nil then
		return {}
	end
	local seen = gatherSeenStore() or {}
	return ns.ProfessionGatheringLogic.Records(ns.ProfessionGatheringData, key, self:Skill(key), seen)
end

function Gathering:Enable(newOwner)
	owner = newOwner
	hookTooltip()
end

function Gathering:Disable()
	owner = nil
end

function Gathering:Update() end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "gathering: data",
			run = function()
				local mismatches = {}
				for key, expected in pairs(EXPECTED_COUNTS) do
					local records = ns.ProfessionGatheringLogic.Records(ns.ProfessionGatheringData, key, nil, {})
					if #records ~= expected then
						table.insert(mismatches, key .. "=" .. #records .. " (expected " .. expected .. ")")
					end
				end
				if #mismatches > 0 then
					return "FAIL", table.concat(mismatches, ", ")
				end
				return "PASS", EXPECTED_COUNTS.herbalism, EXPECTED_COUNTS.mining, EXPECTED_COUNTS.skinning
			end,
		},
		{
			name = "gathering: hook",
			run = function()
				return "INFO", hooked
			end,
		},
	}
end)
