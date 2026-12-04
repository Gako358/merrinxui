local addonName, ns = ...

local Logic = ns.PetTrainingLogic

local PetTraining = ns.addon:NewModule("PetTraining", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		alertLower = false,
	},
	char = {
		alerted = {},
	},
}

local function isHunter()
	local _, class = UnitClass("player")
	return class == "HUNTER"
end

local function spellKnown(id)
	if type(C_SpellBook) == "table" and type(C_SpellBook.IsSpellKnown) == "function" then
		return C_SpellBook.IsSpellKnown(id, Enum.SpellBookSpellBank.Player) == true
	end
	if IsPlayerSpell then
		return IsPlayerSpell(id) == true
	end
	return false
end

function PetTraining:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("PetTraining", defaults)
	self:SetEnabledState(self.db.profile.enabled)
end

function PetTraining:OnEnable()
	self:RegisterEvent("PLAYER_LOGIN", "OnChanged")
	self:RegisterEvent("PLAYER_LEVEL_UP", "OnChanged")
	self:RegisterEvent("SPELLS_CHANGED", "OnChanged")
	self:RegisterEvent("CRAFT_UPDATE", "OnChanged")
end

function PetTraining:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:OnChanged()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function PetTraining:BuildKnownRanks(teach, ranks)
	local out = {}
	for _, row in ipairs(ranks) do
		if out[row[1]] == nil then
			out[row[1]] = Logic.KnownRank(teach, row[1], spellKnown)
		end
	end
	return out
end

function PetTraining:OnChanged()
	if not isHunter() then
		return
	end

	local data = ns.PetTrainingData
	if type(data) ~= "table" then
		return
	end

	local level = UnitLevel("player")
	local knownRanks = self:BuildKnownRanks(data.TEACH_SPELLS or {}, data.TRAINER_RANKS or {})
	local available = Logic.Available(data.TRAINER_RANKS or {}, level, knownRanks, self.db.profile.alertLower)
	if #available == 0 then
		return
	end

	local trainer = Logic.NearestTrainer(data.TRAINERS or {}, UnitFactionGroup("player"))
	for _, row in ipairs(available) do
		local key = row[1] .. ":" .. row[2]
		if not self.db.char.alerted[key] then
			self.db.char.alerted[key] = true
			self:ShowAlert(row, trainer)
		end
	end
end

function PetTraining:ShowAlert(row, trainer)
	if type(ns.Popup) ~= "table" or type(ns.Popup.Show) ~= "function" then
		return
	end

	local where = trainer
			and string.format("Trainer: %s (%s %.1f, %.1f)", trainer.name, trainer.city, trainer.x, trainer.y)
		or "No trainer known"

	ns.Popup:Show("PetTraining", {
		title = "Pet Training Available",
		text = string.format("%s rank %d (level %d)\n%s", row[1], row[2], row[3], where),
		buttons = {
			{ text = "Close" },
		},
	})
end

function PetTraining:GetTabOptions()
	return {
		type = "group",
		name = "Pet Training",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = function()
					return self.db.profile.enabled
				end,
				set = function(_, value)
					self.db.profile.enabled = value
					self:Refresh()
				end,
			},
			alertLower = {
				type = "toggle",
				name = "Alert lower missing ranks",
				order = 2,
				get = function()
					return self.db.profile.alertLower
				end,
				set = function(_, value)
					self.db.profile.alertLower = value
				end,
			},
		},
	}
end

function PetTraining:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					UnitClass = UnitClass,
					UnitLevel = UnitLevel,
					UnitFactionGroup = UnitFactionGroup,
					["C_SpellBook.IsSpellKnown"] = type(C_SpellBook) == "table" and C_SpellBook.IsSpellKnown,
				}) do
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end
				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
	}
end
