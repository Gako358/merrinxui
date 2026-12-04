local addonName, ns = ...

local L = ns.LowRankLogic

local LowRank = ns.addon:NewModule("LowRank", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
	},
	char = {
		keep = {},
	},
}

local CHECK_DELAY = 1
local MAX_LINES = 8

local function spellName(id)
	if type(C_Spell) == "table" and type(C_Spell.GetSpellName) == "function" then
		return C_Spell.GetSpellName(id)
	end
	return nil
end

local function spellSubtext(id)
	if type(C_Spell) == "table" and type(C_Spell.GetSpellSubtext) == "function" then
		return C_Spell.GetSpellSubtext(id)
	end
	return nil
end

local function keepTable(self)
	if type(self.db.char.keep) ~= "table" then
		self.db.char.keep = {}
	end
	return self.db.char.keep
end

local function spellbookSpells()
	local out = {}
	if type(C_SpellBook) ~= "table" then
		return out
	end
	if type(C_SpellBook.GetNumSpellBookSkillLines) ~= "function" then
		return out
	end
	if type(C_SpellBook.GetSpellBookSkillLineInfo) ~= "function" then
		return out
	end
	if type(C_SpellBook.GetSpellBookItemInfo) ~= "function" then
		return out
	end

	local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
	for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
		local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
		if type(info) == "table" then
			local start = (info.itemIndexOffset or 0) + 1
			local finish = (info.itemIndexOffset or 0) + (info.numSpellBookItems or 0)
			for i = start, finish do
				local item = C_SpellBook.GetSpellBookItemInfo(i, bank)
				if type(item) == "table" then
					local id = item.spellID or item.actionID
					local name = item.name or (id and spellName(id) or nil)
					local rank = L.RankOf(item.subName or (id and spellSubtext(id) or nil))
					if type(name) == "string" and name ~= "" and type(id) == "number" and type(rank) == "number" then
						out[#out + 1] = { id = id, name = name, rank = rank }
					end
				end
			end
		end
	end

	return out
end

local function actionSpells()
	local out = {}
	if type(GetActionInfo) ~= "function" then
		return out
	end

	for _, range in ipairs(L.SLOT_RANGES) do
		for slot = range[1], range[2] do
			local kind, id = GetActionInfo(slot)
			if kind == "spell" and type(id) == "number" then
				local name = spellName(id)
				local rank = L.RankOf(spellSubtext(id))
				if type(name) == "string" and name ~= "" and type(rank) == "number" then
					out[#out + 1] = { slot = slot, id = id, name = name, rank = rank }
				end
			end
		end
	end

	return out
end

local function groupBySpell(list)
	local grouped = {}
	for _, entry in ipairs(list) do
		local group = grouped[entry.id]
		if group == nil then
			group = {
				id = entry.id,
				name = entry.name,
				rank = entry.rank,
				newID = entry.newID,
				newRank = entry.newRank,
				slots = {},
			}
			grouped[entry.id] = group
		end
		group.slots[#group.slots + 1] = entry.slot
	end
	return grouped
end

local function summaryLines(outdated)
	local lines = {}
	local shown = math.min(MAX_LINES, #outdated)
	for i = 1, shown do
		local entry = outdated[i]
		lines[#lines + 1] =
			string.format("Slot %d: %s Rank %d -> Rank %d", entry.slot, entry.name, entry.rank, entry.newRank)
	end
	if #outdated > shown then
		lines[#lines + 1] = string.format("+%d more", #outdated - shown)
	end
	return lines
end

function LowRank:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("LowRank", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.current = {}
	self.grouped = {}
	self.scanToken = 0
	self.pendingCombat = false

	ns.addon:RegisterSlash("ranks", function()
		self:Scan(true)
	end)
end

function LowRank:OnEnable()
	self:RegisterEvent("PLAYER_LOGIN", "ScheduleScan")
	self:RegisterEvent("SPELLS_CHANGED", "ScheduleScan")
	self:RegisterEvent("ACTIONBAR_SLOT_CHANGED", "ScheduleScan")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnRegenEnabled")
	self:ScheduleScan()
end

function LowRank:OnDisable()
	if ns.Popup then
		ns.Popup:Hide("LowRank")
	end
end

function LowRank:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:ScheduleScan()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function LowRank:OnRegenEnabled()
	if self.pendingCombat then
		self.pendingCombat = false
		self:ScheduleScan()
	end
end

function LowRank:ScheduleScan()
	if not self:IsEnabled() then
		return
	end
	self.scanToken = self.scanToken + 1
	local token = self.scanToken
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(CHECK_DELAY, function()
			if token == self.scanToken then
				self:Scan(false)
			end
		end)
	else
		self:Scan(false)
	end
end

function LowRank:ShowPopup()
	if not ns.Popup then
		return
	end
	if #self.current == 0 then
		ns.Popup:Hide("LowRank")
		return
	end

	local text = table.concat(summaryLines(self.current), "\n")
	ns.Popup:Show("LowRank", {
		title = "Spell ranks",
		text = text,
		buttons = {
			{
				text = "Update all",
				onClick = function()
					self:UpdateAll()
				end,
				keepOpen = true,
			},
			{
				text = "Keep",
				onClick = function()
					local keep = keepTable(self)
					for id in pairs(self.grouped) do
						keep[id] = true
					end
					self:Scan(true)
				end,
				keepOpen = true,
			},
			{ text = "Later" },
		},
	})
end

function LowRank:Scan(force)
	if not self:IsEnabled() then
		return
	end
	if InCombatLockdown() then
		self.pendingCombat = true
		return
	end

	local best = L.BestRanks(spellbookSpells())
	self.current = L.Outdated(actionSpells(), best, keepTable(self))
	self.grouped = groupBySpell(self.current)

	if #self.current == 0 then
		if ns.Popup then
			ns.Popup:Hide("LowRank")
		end
		if force then
			ns.addon:Print("No outdated spell ranks found")
		end
		return
	end

	self:ShowPopup()
end

function LowRank:UpdateAll()
	if not self:IsEnabled() then
		return
	end

	local function run()
		if InCombatLockdown() then
			self.pendingCombat = true
			return
		end

		for _, entry in pairs(self.grouped) do
			for _, slot in ipairs(entry.slots) do
				if type(ClearCursor) == "function" then
					ClearCursor()
				end
				C_Spell.PickupSpell(entry.newID)
				PlaceAction(slot)
				if type(ClearCursor) == "function" then
					ClearCursor()
				end
			end
		end

		if type(ClearCursor) == "function" then
			ClearCursor()
		end
		self:UpdateClickBindings()
		self:Scan(false)
	end

	if type(ns.Combat) == "table" and type(ns.Combat.Run) == "function" then
		ns.Combat:Run("LowRank:UpdateAll", run)
	else
		run()
	end
end

function LowRank:UpdateClickBindings()
	if type(C_ClickBindings) ~= "table" then
		return
	end
	if type(C_ClickBindings.GetProfileInfo) ~= "function" or type(C_ClickBindings.SetProfileByInfo) ~= "function" then
		return
	end
	local spellType = Enum and Enum.ClickBindingType and Enum.ClickBindingType.Spell
	if spellType == nil then
		return
	end

	local ok, profile = pcall(C_ClickBindings.GetProfileInfo)
	if not ok or type(profile) ~= "table" then
		return
	end

	local changed = false
	for _, binding in ipairs(profile) do
		if type(binding) == "table" and binding.type == spellType then
			local replacement = self.grouped[binding.actionID]
			if replacement then
				binding.actionID = replacement.newID
				changed = true
			end
		end
	end

	if changed then
		pcall(C_ClickBindings.SetProfileByInfo, profile)
	end
end

function LowRank:GetTabOptions()
	local module = self
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
		end
	end

	return {
		type = "group",
		name = "Spell Ranks",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = get("enabled"),
				set = set("enabled"),
			},
			scanNow = {
				type = "execute",
				name = "Scan now",
				order = 2,
				func = function()
					module:Scan(true)
				end,
				disabled = function()
					return not module.db.profile.enabled
				end,
			},
			clearKeep = {
				type = "execute",
				name = "Clear kept list",
				order = 3,
				func = function()
					module.db.char.keep = {}
					module:Scan(false)
				end,
				disabled = function()
					return not module.db.profile.enabled
				end,
			},
		},
	}
end

function LowRank:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				local function check(name, fn)
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end
				check("GetActionInfo", GetActionInfo)
				check("C_Spell.PickupSpell", type(C_Spell) == "table" and C_Spell.PickupSpell)
				check("PlaceAction", PlaceAction)
				check("InCombatLockdown", InCombatLockdown)
				check(
					"C_SpellBook.GetNumSpellBookSkillLines",
					type(C_SpellBook) == "table" and C_SpellBook.GetNumSpellBookSkillLines
				)
				check(
					"C_SpellBook.GetSpellBookSkillLineInfo",
					type(C_SpellBook) == "table" and C_SpellBook.GetSpellBookSkillLineInfo
				)
				check(
					"C_SpellBook.GetSpellBookItemInfo",
					type(C_SpellBook) == "table" and C_SpellBook.GetSpellBookItemInfo
				)
				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "scan",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local best = L.BestRanks(spellbookSpells())
				local outdated = L.Outdated(actionSpells(), best, keepTable(self))
				return "INFO", #outdated
			end,
		},
	}
end
