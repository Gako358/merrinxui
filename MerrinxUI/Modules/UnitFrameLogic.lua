local addonName, ns = ...

local UnitFrameLogic = {}
ns.UnitFrameLogic = UnitFrameLogic

local L = UnitFrameLogic

L.UNITS = { "player", "target", "targettarget", "focus", "focustarget", "pet" }

L.LABELS = {
	player = "Player",
	target = "Target",
	targettarget = "Target of Target",
	focus = "Focus",
	focustarget = "Focus Target",
	pet = "Pet",
}

-- Units the client sends no unit events for; they are polled.
L.POLLED = { targettarget = true, focustarget = true }

L.BUFF_UNITS = {
	target = true,
	targettarget = true,
	focus = true,
	focustarget = true,
}

-- Heights of the stacked bars inside a frame of fixed height: the health bar
-- takes what the power bar and the druid mana bar leave, each below a 1px gap.
function L.BarHeights(height, powerHeight, manaHeight, showMana)
	local power = math.max(0, math.min(powerHeight, height - 4))
	local slot = 0
	if showMana and manaHeight > 0 then
		slot = math.min(manaHeight, math.max(0, height - power - 6)) + 1
	end
	local gap = power > 0 and 1 or 0
	local health = height - power - gap - slot
	return health, power, slot
end

function L.ShowDruidMana(enabled, class, powerType, manaType)
	if not enabled or class ~= "DRUID" or powerType == nil then
		return false
	end
	return powerType ~= manaType
end

-- Units owning a unit event; "target" and "focus" also drive their target frames.
-- Lists are shared so the per-event hot path allocates nothing; callers must not mutate them.
local EVENT_UNITS = {
	target = { "target", "targettarget" },
	focus = { "focus", "focustarget" },
}

function L.EventUnits(unit)
	local units = EVENT_UNITS[unit]
	if not units then
		units = { unit }
		EVENT_UNITS[unit] = units
	end
	return units
end

function L.BuffFilter(mineOnly)
	return mineOnly and "HELPFUL|PLAYER" or "HELPFUL"
end

function L.BuffPoint(anchor, spacing)
	if anchor == "TOPRIGHT" then
		return "BOTTOMRIGHT", "TOPRIGHT", 0, spacing
	end
	if anchor == "BOTTOMLEFT" then
		return "TOPLEFT", "BOTTOMLEFT", 0, -spacing
	end
	if anchor == "BOTTOMRIGHT" then
		return "TOPRIGHT", "BOTTOMRIGHT", 0, -spacing
	end
	return "BOTTOMLEFT", "TOPLEFT", 0, spacing
end

function L.Watched(unit)
	return unit ~= "player"
end

-- Free-for-all PvP is checked first because it flags a player regardless of faction.
function L.PvPBadge(isPvP, isFFA, faction)
	if isFFA then
		return "FFA"
	end
	if isPvP and (faction == "Horde" or faction == "Alliance") then
		return faction
	end
	return nil
end

-- UnitGetIncomingHeals returns nil with no heals in flight; a secret value is
-- passed through untouched because only the status bar may read it.
function L.Amount(value, isSecret)
	if isSecret(value) or value ~= nil then
		return value
	end
	return 0
end

-- costs is C_Spell.GetSpellPowerCost's list, nil for a free spell; entries of
-- an unreadable power type cannot be matched and count as no cost.
function L.SpellCost(costs, powerType, isSecret)
	if costs == nil or isSecret(costs) or powerType == nil or isSecret(powerType) then
		return 0
	end
	for _, info in ipairs(costs) do
		if not isSecret(info.type) and info.type == powerType then
			return L.Amount(info.cost, isSecret)
		end
	end
	return 0
end
