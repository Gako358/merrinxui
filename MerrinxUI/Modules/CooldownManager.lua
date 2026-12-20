local addonName, ns = ...

local L = ns.CooldownManagerLogic
local Icons = ns.CooldownManagerIcons
local Auras = ns.CooldownManagerAuras
local PL = ns.CooldownManagerProcLogic
local Procs = ns.CooldownManagerProcs
local Timers = ns.CooldownManagerTimers
local Sounds = ns.CooldownManagerSounds

local CooldownManager = ns.addon:NewModule("CooldownManager", "AceEvent-3.0")

local RANGE_INTERVAL = 0.2

local defaults = {
	profile = {
		enabled = false,
		font = ns.FontLogic.GLOBAL,
		fontSize = 12,
		tooltips = true,
		hideBlizzard = true,
		bars = L.DEFAULT_BARS,
		classes = {},
	},
}

local function spellName(id)
	if type(id) ~= "number" then
		return nil
	end
	local name = C_Spell.GetSpellName(id)
	if type(name) ~= "string" or issecretvalue(name) then
		return nil
	end
	return name
end

local function itemName(id)
	if type(id) ~= "number" or type(C_Item) ~= "table" or type(C_Item.GetItemNameByID) ~= "function" then
		return nil
	end
	local name = C_Item.GetItemNameByID(id)
	if type(name) ~= "string" or issecretvalue(name) then
		return nil
	end
	return name
end

local function resolvedSpellName(token)
	if type(C_Spell) ~= "table" or type(C_Spell.GetSpellInfo) ~= "function" then
		return nil, nil
	end
	local info = C_Spell.GetSpellInfo(token)
	if type(info) ~= "table" then
		return nil, nil
	end
	if issecretvalue(info.spellID) or issecretvalue(info.name) then
		return nil, nil
	end
	if type(info.spellID) ~= "number" or type(info.name) ~= "string" then
		return nil, nil
	end
	return info.spellID, info.name
end

function CooldownManager:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("CooldownManager", defaults)
	L.SanitizeProfile(self.db.profile)
	self:SetEnabledState(self.db.profile.enabled)
	local _, class = UnitClass("player")
	self.class = class
	self.families = nil
	self.roots = {}
	self.icons = {}
	self.missingIcons = {}
	self.resolved = {}
	self.buffSpellIds = {}
	self.buffSpellCounts = {}
	self.buffUnresolved = {}
	self.activeGlows = {}
	self.pendingUpdate = false
	self.pendingResolve = false
	self.pendingSync = false
	self.pendingMissing = false
	self.flushScheduled = false
	self.rangeStats = { off = 0, none = 0, ["in"] = 0, out = 0, secret = 0 }
	self.rangeDriver = CreateFrame("Frame")
	self.rangeDriver:Hide()
	local rangeElapsed = 0
	self.rangeDriver:SetScript("OnUpdate", function(_, dt)
		rangeElapsed = rangeElapsed + dt
		if rangeElapsed >= RANGE_INTERVAL then
			rangeElapsed = 0
			self:UpdateRanges()
		end
	end)
	self.unitEvents = CreateFrame("Frame")
	self.unitEvents:SetScript("OnEvent", function(_, event, unit, ...)
		if unit ~= "player" then
			return
		end
		if event == "UNIT_AURA" then
			self:RefreshAuras()
			self:RequestMissing()
			Sounds.OnAura((...))
		elseif event == "UNIT_INVENTORY_CHANGED" then
			self:RefreshEnchantBars()
			self.pendingSync = true
			self:ScheduleFlush()
		elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
			self:OnSpellcast(select(2, ...))
		end
	end)
end

function CooldownManager:OnEnable()
	L.SanitizeProfile(self.db.profile)
	local state = self:ClassState()
	local classSpells = ns.CooldownVoiceLogic
		and ns.CooldownVoiceLogic.CLASS_SPELLS
		and ns.CooldownVoiceLogic.CLASS_SPELLS[self.class]
	L.Seed(state, classSpells, spellName, GetSpellBaseCooldown, false)
	if self.db.profile.hideBlizzard then
		ns.Combat:Run("CooldownManager:Ensure", function()
			ns.addon:GetModule("HideBlizzard"):Ensure("cooldownViewer")
		end)
	end

	self:RegisterEvent("SPELL_UPDATE_COOLDOWN", "RequestUpdate")
	self:RegisterEvent("SPELL_UPDATE_CHARGES", "RequestUpdate")
	self:RegisterEvent("SPELL_UPDATE_USABLE", "RequestUpdate")
	self:RegisterEvent("BAG_UPDATE_COOLDOWN", "RequestUpdate")
	self:RegisterEvent("BAG_UPDATE_DELAYED", "RequestUpdate")
	self:RegisterEvent("SPELLS_CHANGED", "OnSpellsChanged")
	self:RegisterEvent("GET_ITEM_INFO_RECEIVED", "RequestResolve")
	self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "OnEquipmentChanged")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "Rebuild")
	self:RegisterEvent("PLAYER_REGEN_ENABLED", "RefreshEnchantBars")
	self:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", "OnGlowShow")
	self:RegisterEvent("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", "OnGlowHide")
	self:RegisterEvent("PLAYER_TARGET_CHANGED", "UpdateRanges")
	self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", "UpdateRanges")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "OnLockChanged")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")
	self.unitEvents:RegisterUnitEvent("UNIT_AURA", "player")
	self.unitEvents:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")
	self.unitEvents:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	self.rangeDriver:Show()

	self:Rebuild()
end

function CooldownManager:OnDisable()
	self:UnregisterAllEvents()
	self:UnregisterAllMessages()
	self.unitEvents:UnregisterAllEvents()
	self.rangeDriver:Hide()
	self.pendingUpdate = false
	self.pendingResolve = false
	self.pendingSync = false
	self.pendingMissing = false
	self.flushScheduled = false
	Timers.ClearAll()

	ns.Combat:Run("CooldownManager:Disable", function()
		for key, root in pairs(self.roots) do
			if root then
				UnregisterStateDriver(root, "visibility")
				root:Hide()
			end
			Auras.SetActive(key, false)
			ns.Mover:Unregister(root)
		end
	end)
end

function CooldownManager:Refresh()
	L.SanitizeProfile(self.db.profile)
	if self.db.profile.enabled then
		if self:IsEnabled() then
			if self.db.profile.hideBlizzard then
				ns.Combat:Run("CooldownManager:Ensure", function()
					ns.addon:GetModule("HideBlizzard"):Ensure("cooldownViewer")
				end)
			end
			local state = self:ClassState()
			local classSpells = ns.CooldownVoiceLogic
				and ns.CooldownVoiceLogic.CLASS_SPELLS
				and ns.CooldownVoiceLogic.CLASS_SPELLS[self.class]
			L.Seed(state, classSpells, spellName, GetSpellBaseCooldown, false)
			self:Rebuild()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function CooldownManager:ClassState()
	return L.EnsureClass(self.db.profile, self.class)
end

function CooldownManager:Families()
	if self.families then
		return self.families
	end
	local ids = L.CollectIds(
		ns.SpellTrainingData,
		ns.BuffReminderLogic.BUFFS,
		ns.CooldownVoiceLogic.CLASS_SPELLS,
		PL.BuffIds(PL.PROCS)
	)
	self.families = L.BuildFamilies(ids, spellName)
	return self.families
end

function CooldownManager:GetBar(key)
	if rawget(self.db.profile, "bars") == nil then
		L.SanitizeProfile(self.db.profile)
	end
	return self.db.profile.bars[key]
end

function CooldownManager:BarKeys()
	return L.BarKeys(self.db.profile.bars)
end

function CooldownManager:SetEnabled(value)
	self.db.profile.enabled = not not value
	self:Refresh()
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
end

function CooldownManager:SetGeneral(field, value)
	local profile = self.db.profile
	if field == "font" then
		profile.font = value
	elseif field == "fontSize" then
		profile.fontSize = value
		if type(profile.fontSize) ~= "number" then
			profile.fontSize = defaults.profile.fontSize
		end
		profile.fontSize = math.floor(profile.fontSize + 0.5)
		local range = L.RANGES.fontSize
		if profile.fontSize < range.min then
			profile.fontSize = range.min
		elseif profile.fontSize > range.max then
			profile.fontSize = range.max
		end
	elseif field == "tooltips" then
		profile.tooltips = value == true
	elseif field == "hideBlizzard" then
		profile.hideBlizzard = value == true
		if profile.hideBlizzard and self:IsEnabled() then
			ns.Combat:Run("CooldownManager:Ensure", function()
				ns.addon:GetModule("HideBlizzard"):Ensure("cooldownViewer")
			end)
		end
	else
		return
	end
	if self:IsEnabled() then
		self:Rebuild()
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
end

function CooldownManager:SetBarOption(key, field, value)
	if not L.BAR_FIELDS[field] then
		return
	end
	local bar = self:GetBar(key)
	if not bar then
		return
	end
	bar[field] = value
	local sanitized = L.SanitizeBar(key, bar)
	if sanitized == nil then
		return
	end
	self.db.profile.bars[key] = sanitized
	if self:IsEnabled() then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
		self:UpdateCooldownBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
end

function CooldownManager:AddBar(kind, name)
	local key, err = L.AddBar(self.db.profile, kind, name)
	if not key then
		ns.addon:Print("CooldownManager: " .. tostring(err))
		LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
		return nil, err
	end
	if self:IsEnabled() then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return key
end

function CooldownManager:RemoveBar(key)
	local ok = L.RemoveBar(self.db.profile, key)
	if not ok then
		return false
	end
	local root = self.roots[key]
	if root then
		ns.Combat:Run("CooldownManager:Layout:" .. key, function()
			ns.Mover:Unregister(root)
			UnregisterStateDriver(root, "visibility")
			root:Hide()
		end)
	end
	Auras.SetActive(key, false)
	Timers.Clear(key)
	self:HideMissing(key)
	self.missingIcons[key] = nil
	self.icons[key] = nil
	self.resolved[key] = nil
	self.buffSpellIds[key] = nil
	self.buffSpellCounts[key] = nil
	self.buffUnresolved[key] = nil
	if self:IsEnabled() then
		self:Rebuild()
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:RenameBar(key, name)
	local bar = self:GetBar(key)
	if not bar then
		return false
	end
	bar.name = name
	bar = L.SanitizeBar(key, bar)
	if not bar then
		return false
	end
	self.db.profile.bars[key] = bar
	if self:IsEnabled() then
		local root = self.roots[key]
		if root then
			ns.Combat:Run("CooldownManager:Layout:" .. key, function()
				ns.Mover:Unregister(root)
				if bar.enabled then
					self:RegisterBarMover(key, root, bar)
					ns.Mover:Apply(root)
				end
			end)
		end
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:Entries(key)
	return L.List(self:ClassState(), key)
end

function CooldownManager:ResolvedEntry(key, entry)
	local bar = self:GetBar(key)
	if bar == nil then
		return nil, "missing bar"
	end

	if bar.kind == "cooldown" then
		if entry.type == "spell" then
			if entry.id then
				local name = spellName(entry.id)
				if name == nil then
					return nil, "unknown spell ID"
				end
				return { type = "spell", id = entry.id, name = name }
			end
			if entry.name then
				local id, name = resolvedSpellName(entry.name)
				if id and name then
					return { type = "spell", id = id, name = name }
				end
				return { type = "spell", name = entry.name }
			end
		elseif entry.type == "item" then
			if type(C_Item) ~= "table" or type(C_Item.GetItemInfoInstant) ~= "function" then
				if entry.id then
					return { type = "item", id = entry.id }
				end
				return nil, "item not found; use the item ID"
			end
			local itemToken = entry.id or entry.name
			local itemID = C_Item.GetItemInfoInstant(itemToken)
			if itemID == nil or issecretvalue(itemID) then
				if entry.id then
					return nil, "unknown item ID"
				end
				return nil, "item not found; use the item ID"
			end
			return { type = "item", id = itemID }
		elseif entry.type == "slot" then
			return { type = "slot", slot = entry.slot }
		end
	elseif bar.kind == "buff" then
		if entry.id then
			local name = spellName(entry.id)
			if name == nil then
				return nil, "unknown spell ID"
			end
			return { type = "buff", id = entry.id, name = name }
		end
		if entry.name then
			local lower = L.Lower(entry.name)
			local families = self:Families()
			if lower and families.byName[lower] then
				return { type = "buff", name = entry.name }
			end
			local id, name = resolvedSpellName(entry.name)
			if id and name then
				return { type = "buff", id = id, name = name }
			end
			return nil, "unknown buff name; use the spell ID"
		end
	elseif bar.kind == "timer" then
		if entry.id then
			local name = spellName(entry.id)
			if name == nil then
				return nil, "unknown spell ID"
			end
			return { type = "timer", id = entry.id, name = name, duration = entry.duration, sound = entry.sound }
		end
		if entry.name then
			local id, name = resolvedSpellName(entry.name)
			if id and name then
				return { type = "timer", id = id, name = name, duration = entry.duration, sound = entry.sound }
			end
			local lower = L.Lower(entry.name)
			local families = self:Families()
			if lower and families.byName[lower] then
				return { type = "timer", name = entry.name, duration = entry.duration, sound = entry.sound }
			end
			return nil, "unknown spell name; use the spell ID"
		end
	end

	return nil, "invalid"
end

function CooldownManager:AddEntries(key, text)
	local bar = self:GetBar(key)
	if not bar then
		return 0, {}
	end
	local list = self:Entries(key)
	local parsed, errors = L.ParseTokens(text, bar.kind)
	local added = 0
	local outErrors = {}
	for _, err in ipairs(errors) do
		ns.addon:Print(string.format("CooldownManager: %s: %s", err.token, err.message))
		outErrors[#outErrors + 1] = err
	end

	for _, parsedEntry in ipairs(parsed) do
		local token = parsedEntry.name or tostring(parsedEntry.id or parsedEntry.slot)
		local entry, err = self:ResolvedEntry(key, parsedEntry)
		if not entry then
			ns.addon:Print(string.format("CooldownManager: %s: %s", token, err))
			outErrors[#outErrors + 1] = { token = token, message = err }
		else
			local index, addErr = L.AddEntry(list, entry)
			if index then
				added = added + 1
			else
				ns.addon:Print(string.format("CooldownManager: %s: %s", token, addErr))
				outErrors[#outErrors + 1] = { token = token, message = addErr }
			end
		end
	end

	if self:IsEnabled() and (added > 0 or #outErrors > 0) then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
		self:UpdateCooldownBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return added, outErrors
end

function CooldownManager:RemoveEntry(key, entryKey)
	local list = self:Entries(key)
	local _, entry = L.FindEntry(list, entryKey)
	local ok = L.RemoveEntry(list, entryKey)
	if not ok then
		return false
	end
	local bar = self:GetBar(key)
	if entry and bar and bar.kind == "buff" then
		PL.Dismiss(self:ClassState(), entry, PL.PROCS, self:Families())
	end
	if self:IsEnabled() then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
		self:UpdateCooldownBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:MoveEntry(key, entryKey, delta)
	local moved = L.MoveEntry(self:Entries(key), entryKey, delta)
	if not moved then
		return false
	end
	if self:IsEnabled() then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
		self:UpdateCooldownBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:EntryLabel(entry)
	local name
	if entry.type == "spell" or entry.type == "buff" or entry.type == "timer" then
		name = spellName(entry.id)
	elseif entry.type == "item" then
		name = itemName(entry.id)
	elseif entry.type == "slot" then
		local itemID = type(GetInventoryItemID) == "function" and GetInventoryItemID("player", entry.slot) or nil
		if type(itemID) == "number" and not issecretvalue(itemID) then
			name = itemName(itemID)
		end
	end
	return L.EntryLabel(entry, name)
end

function CooldownManager:Unresolved(key)
	local bar = self:GetBar(key)
	if not bar then
		return {}
	end
	local unresolved = {}
	if bar.kind == "buff" then
		local list = self:Entries(key)
		local _, missing = L.BuffSpellIds(list, self:Families())
		for _, entryKey in ipairs(missing) do
			local _, entry = L.FindEntry(list, entryKey)
			if entry then
				unresolved[#unresolved + 1] = self:EntryLabel(entry)
			end
		end
		return unresolved
	end

	for i, resolved in ipairs(self.resolved[key] or {}) do
		if resolved and resolved.known == false then
			local entry = self:Entries(key)[i]
			if entry then
				unresolved[#unresolved + 1] = self:EntryLabel(entry)
			end
		end
	end
	return unresolved
end

function CooldownManager:Reseed()
	local state = self:ClassState()
	PL.ClearDismissed(state)
	local classSpells = ns.CooldownVoiceLogic
		and ns.CooldownVoiceLogic.CLASS_SPELLS
		and ns.CooldownVoiceLogic.CLASS_SPELLS[self.class]
	local added = L.Seed(state, classSpells, spellName, GetSpellBaseCooldown, true)
	added = added + self:SyncProcs()
	ns.addon:Print("CooldownManager: reseeded " .. tostring(added) .. " entries")
	if self:IsEnabled() then
		self:Rebuild()
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return added
end

function CooldownManager:EnchantSlot(key, slotKey)
	local state = self:ClassState()
	local enchants = L.EnchantConfig(state, key)
	return enchants[slotKey]
end

function CooldownManager:SetEnchantEnabled(key, slotKey, value)
	local slot = self:EnchantSlot(key, slotKey)
	if not slot then
		return
	end
	slot.enabled = value == true
	if self:IsEnabled() then
		self:ResolveBar(key)
		self:LayoutBar(key)
		self:ApplyVisibility()
		self:RefreshEnchantBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
end

function CooldownManager:AddEnchantFilter(key, slotKey, text)
	local slot = self:EnchantSlot(key, slotKey)
	if not slot then
		return false, "invalid"
	end
	local filter, err = L.ParseEnchantFilter(text)
	if not filter then
		return false, err
	end
	local idx, addErr = L.AddEnchantFilter(slot.filters, filter)
	if not idx then
		return false, addErr
	end
	if self:IsEnabled() then
		self:RefreshEnchantBar(key)
	end
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:RemoveEnchantFilter(key, slotKey, id)
	local slot = self:EnchantSlot(key, slotKey)
	if not slot then
		return false
	end
	local ok = L.RemoveEnchantFilter(slot.filters, id)
	if ok and self:IsEnabled() then
		self:RefreshEnchantBar(key)
	end
	if ok then
		LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	end
	return ok
end

function CooldownManager:GetOptions()
	return ns.CooldownManagerOptions.Build(self)
end

function CooldownManager:Root(key)
	local root = self.roots[key]
	if root then
		return root
	end
	root = CreateFrame("Frame", addonName .. "CooldownManager_" .. key, UIParent)
	root:SetSize(1, 1)
	root:Hide()
	self.roots[key] = root
	return root
end

function CooldownManager:Icon(key, i)
	self.icons[key] = self.icons[key] or {}
	local icon = self.icons[key][i]
	if icon then
		return icon
	end
	icon = Icons.Create(self:Root(key))
	self.icons[key][i] = icon
	return icon
end

function CooldownManager:MissingIcon(key, j)
	self.missingIcons[key] = self.missingIcons[key] or {}
	local icon = self.missingIcons[key][j]
	if icon then
		return icon
	end
	icon = Icons.Create(self:Root(key))
	self.missingIcons[key][j] = icon
	return icon
end

function CooldownManager:HideMissing(key, from)
	local icons = self.missingIcons[key]
	if not icons then
		return
	end
	for i = from or 1, #icons do
		icons[i]:Hide()
	end
end

function CooldownManager:RefreshSoundMap()
	local lists = {}
	for _, key in ipairs(self:BarKeys()) do
		local bar = self:GetBar(key)
		if bar and bar.kind == "buff" and bar.enabled then
			lists[#lists + 1] = { entries = self:Entries(key), onlyMine = bar.onlyMine }
		end
	end
	Sounds.SetMap(L.SoundMap(lists, self:Families()))
end

function CooldownManager:ResolveBar(key)
	local bar = self:GetBar(key)
	if not bar then
		self.resolved[key] = {}
		self.buffSpellIds[key] = {}
		self.buffSpellCounts[key] = 0
		self.buffUnresolved[key] = {}
		self:RefreshSoundMap()
		return
	end

	self.resolved[key] = self.resolved[key] or {}
	self.icons[key] = self.icons[key] or {}

	if bar.kind == "cooldown" then
		local entries = self:Entries(key)
		local resolved = self.resolved[key]
		for i, entry in ipairs(entries) do
			resolved[i] = Icons.Resolve(entry)
		end
		for i = #entries + 1, #resolved do
			resolved[i] = nil
		end
		self.buffSpellIds[key] = {}
		self.buffSpellCounts[key] = 0
		self.buffUnresolved[key] = {}
		self:RefreshSoundMap()
		return
	end

	if bar.kind == "timer" then
		self.buffSpellIds[key] = {}
		self.buffUnresolved[key] = {}
		self.buffSpellCounts[key] = 0
		self.resolved[key] = {}
		self:RefreshSoundMap()
		return
	end

	local spellIds, unresolved, count = L.BuffSpellIds(self:Entries(key), self:Families())
	self.buffSpellIds[key] = spellIds
	self.buffUnresolved[key] = unresolved
	self.buffSpellCounts[key] = count
	self.resolved[key] = {}
	self:RefreshSoundMap()
end

function CooldownManager:ResolveAll()
	for _, key in ipairs(self:BarKeys()) do
		self:ResolveBar(key)
	end
end

function CooldownManager:EnabledEnchantSlots(key)
	local count = 0
	local cfg = L.EnchantConfig(self:ClassState(), key)
	for _, slot in ipairs(L.ENCHANT_SLOTS) do
		if cfg[slot.key] and cfg[slot.key].enabled then
			count = count + 1
		end
	end
	return count
end

function CooldownManager:RegisterBarMover(key, root, bar)
	ns.Mover:Register(
		root,
		bar.name,
		function()
			return self.db.profile.bars[key].position
		end,
		nil,
		function()
			local b = self:GetBar(key)
			return b and L.AnchorPoint(b.growX, b.growY) or nil
		end
	)
end

function CooldownManager:ApplyBarMover(key, bar, root)
	if bar.enabled then
		self:RegisterBarMover(key, root, bar)
		ns.Mover:Apply(root)
	else
		ns.Mover:Unregister(root)
	end
end

function CooldownManager:LayoutCooldownBar(key, bar)
	local root = self:Root(key)
	local entries = self:Entries(key)
	local resolved = self.resolved[key] or {}
	local visible = 0
	local style = {
		font = self.db.profile.font,
		fontSize = self.db.profile.fontSize,
		showCountdown = bar.showCountdown,
		tooltips = self.db.profile.tooltips,
	}

	for i, entry in ipairs(entries) do
		local icon = self:Icon(key, i)
		local info = resolved[i]
		Icons.Style(icon, bar.iconSize, style)
		if info and info.known then
			visible = visible + 1
			local x, y = L.IconOffset(visible, bar)
			icon:ClearAllPoints()
			icon:SetPoint(L.AnchorPoint(bar.growX, bar.growY), root, L.AnchorPoint(bar.growX, bar.growY), x, y)
			Icons.Bind(icon, entry, info)
			Icons.ApplyCooldownAlpha(icon, bar, ns.Mover:IsUnlocked())
			Icons.SetGlow(icon, bar.procGlow and (Icons.IsOverlayed(info) or self:MatchesActiveGlow(info)))
			icon:Show()
		else
			icon:Hide()
		end
	end

	for i = #entries + 1, #self.icons[key] do
		self.icons[key][i]:Hide()
	end

	local w, h = L.BarSize(visible, bar)
	root:SetSize(w, h)
end

function CooldownManager:EnsureAuraContainer(key)
	local root = self:Root(key)
	ns.Combat:Run("CooldownManager:Container:" .. key, function()
		Auras.Create(key, root)
	end)
end

function CooldownManager:LayoutBuffBar(key, bar)
	local root = self:Root(key)
	self:EnsureAuraContainer(key)
	local enabledEnchants = self:EnabledEnchantSlots(key)
	local w, h = L.BarSize(bar.maxIcons + enabledEnchants, bar)
	root:SetSize(w, h)

	Auras.Configure(key, {
		bar = bar,
		spellIds = self.buffSpellIds[key] or {},
		count = self.buffSpellCounts[key] or 0,
		enchants = L.EnchantConfig(self:ClassState(), key),
		style = {
			font = self.db.profile.font,
			fontSize = self.db.profile.fontSize,
			showCountdown = bar.showCountdown,
		},
	})
	Auras.SetActive(key, bar.enabled)
	self:RequestMissing()
end

function CooldownManager:LayoutTimerBar(key, bar)
	local root = self:Root(key)
	local w, h = L.BarSize(bar.maxIcons, bar)
	root:SetSize(w, h)
	local style = {
		font = self.db.profile.font,
		fontSize = self.db.profile.fontSize,
		showCountdown = bar.showCountdown,
		tooltips = self.db.profile.tooltips,
	}
	Timers.Configure(key, root, bar, function()
		return self:Entries(key)
	end, style)
	Auras.SetActive(key, false)
	for _, icon in ipairs(self.icons[key]) do
		icon:Hide()
	end
	self:ApplyBarMover(key, bar, root)
end

function CooldownManager:LayoutBar(key)
	local bar = self:GetBar(key)
	if not bar then
		return
	end
	self.icons[key] = self.icons[key] or {}
	self.resolved[key] = self.resolved[key] or {}

	if bar.kind == "timer" then
		self:LayoutTimerBar(key, bar)
		return
	end

	ns.Combat:Run("CooldownManager:Layout:" .. key, function()
		local root = self:Root(key)
		if bar.kind == "cooldown" then
			self:LayoutCooldownBar(key, bar)
			Auras.SetActive(key, false)
		else
			self:LayoutBuffBar(key, bar)
			for _, icon in ipairs(self.icons[key]) do
				icon:Hide()
			end
		end
		self:ApplyBarMover(key, bar, root)
	end)
end

function CooldownManager:LayoutAll()
	local known = {}
	for _, key in ipairs(self:BarKeys()) do
		known[key] = true
		self:LayoutBar(key)
	end
	for key, root in pairs(self.roots) do
		if not known[key] and root then
			ns.Combat:Run("CooldownManager:Layout:" .. key, function()
				ns.Mover:Unregister(root)
				UnregisterStateDriver(root, "visibility")
				root:Hide()
				Auras.SetActive(key, false)
				self:HideMissing(key)
				self.missingIcons[key] = nil
			end)
		end
	end
end

function CooldownManager:ApplyVisibility()
	ns.Combat:Run("CooldownManager:Visibility", function()
		local inCombat = InCombatLockdown()
		for _, key in ipairs(self:BarKeys()) do
			local bar = self:GetBar(key)
			local root = self.roots[key]
			if bar and root then
				local driver = L.VisibilityDriver(bar, ns.Mover:IsUnlocked())
				RegisterStateDriver(root, "visibility", driver)
				root:SetShown(L.ShouldShow(bar, inCombat, ns.Mover:IsUnlocked()))
			end
		end
	end)
end

function CooldownManager:MatchesActiveGlow(resolved)
	if not resolved or resolved.type ~= "spell" then
		return false
	end
	for spellID in pairs(self.activeGlows) do
		if Icons.MatchesSpell(resolved, spellID) then
			return true
		end
	end
	return false
end

function CooldownManager:UpdateCooldownBar(key)
	local bar = self:GetBar(key)
	if not bar or bar.kind ~= "cooldown" or not bar.enabled then
		return
	end
	local unlocked = ns.Mover:IsUnlocked()
	for i, icon in ipairs(self.icons[key] or {}) do
		if icon:IsShown() then
			Icons.Update(icon, bar)
			Icons.UpdateRange(icon, bar)
			local resolved = self.resolved[key] and self.resolved[key][i]
			Icons.SetGlow(icon, bar.procGlow and (Icons.IsOverlayed(resolved) or self:MatchesActiveGlow(resolved)))
			Icons.ApplyCooldownAlpha(icon, bar, unlocked)
		end
	end
end

function CooldownManager:UpdateCooldownIcons()
	for _, key in ipairs(self:BarKeys()) do
		self:UpdateCooldownBar(key)
	end
end

function CooldownManager:UpdateMissing(key)
	ns.Combat:Run("CooldownManager:Missing:" .. key, function()
		local bar = self:GetBar(key)
		if not bar or bar.kind ~= "buff" or not bar.enabled then
			self:HideMissing(key)
			return
		end
		local missing = L.MissingEntries(self:Entries(key), self:Families(), function(ids)
			return Auras.PlayerHasAny(ids, bar.onlyMine)
		end)
		if missing == nil then
			return
		end
		if #missing == 0 then
			self:HideMissing(key)
			return
		end
		local shown = Auras.ShownCount(key)
		if shown == nil then
			return
		end
		local root = self:Root(key)
		local style = {
			font = self.db.profile.font,
			fontSize = self.db.profile.fontSize,
			showCountdown = bar.showCountdown,
			tooltips = self.db.profile.tooltips,
		}
		local anchor = L.AnchorPoint(bar.growX, bar.growY)
		for j, item in ipairs(missing) do
			local icon = self:MissingIcon(key, j)
			Icons.Style(icon, bar.iconSize, style)
			Icons.BindMissing(icon, item.spellID)
			local x, y = L.IconOffset(shown + j, bar)
			icon:ClearAllPoints()
			icon:SetPoint(anchor, root, anchor, x, y)
			icon:Show()
		end
		self:HideMissing(key, #missing + 1)
	end)
end

function CooldownManager:UpdateMissingAll()
	for _, key in ipairs(self:BarKeys()) do
		self:UpdateMissing(key)
	end
end

function CooldownManager:UpdateRanges()
	if not self:IsEnabled() then
		return
	end
	local stats = self.rangeStats
	stats.off = 0
	stats.none = 0
	stats["in"] = 0
	stats.out = 0
	stats.secret = 0

	for key, icons in pairs(self.icons) do
		local bar = self:GetBar(key)
		local root = self.roots[key]
		if bar and bar.kind == "cooldown" and bar.enabled and bar.rangeTint and root and root:IsVisible() then
			for _, icon in ipairs(icons) do
				if icon:IsShown() then
					local state = Icons.UpdateRange(icon, bar)
					stats[state] = (stats[state] or 0) + 1
				end
			end
		end
	end
end

function CooldownManager:RefreshAuras()
	for _, key in ipairs(self:BarKeys()) do
		local bar = self:GetBar(key)
		if bar and bar.kind == "buff" and bar.enabled then
			Auras.Refresh(key)
		end
	end
end

function CooldownManager:RefreshEnchantBar(key)
	local bar = self:GetBar(key)
	if not bar or bar.kind ~= "buff" then
		return
	end
	Auras.UpdateEnchants(key, L.EnchantConfig(self:ClassState(), key))
	self:RequestMissing()
end

function CooldownManager:RefreshEnchantBars()
	for _, key in ipairs(self:BarKeys()) do
		local bar = self:GetBar(key)
		if bar and bar.kind == "buff" and bar.enabled then
			self:RefreshEnchantBar(key)
		end
	end
end

function CooldownManager:Rebuild()
	if not self:IsEnabled() then
		return
	end
	L.SanitizeProfile(self.db.profile)
	self:ClassState()
	self:SyncProcs()
	self:ResolveAll()
	self:LayoutAll()
	self:ApplyVisibility()
	self:UpdateCooldownIcons()
end

function CooldownManager:ScheduleFlush()
	if self.flushScheduled then
		return
	end
	self.flushScheduled = true
	C_Timer.After(0, function()
		self:FlushPending()
	end)
end

function CooldownManager:RequestUpdate()
	if not self:IsEnabled() then
		return
	end
	self.pendingUpdate = true
	self:ScheduleFlush()
end

function CooldownManager:RequestResolve()
	if not self:IsEnabled() then
		return
	end
	self.pendingResolve = true
	self.pendingUpdate = true
	self:ScheduleFlush()
end

function CooldownManager:RequestMissing()
	if not self:IsEnabled() then
		return
	end
	self.pendingMissing = true
	self:ScheduleFlush()
end

function CooldownManager:FlushPending()
	self.flushScheduled = false
	if not self:IsEnabled() then
		self.pendingResolve = false
		self.pendingUpdate = false
		self.pendingSync = false
		self.pendingMissing = false
		return
	end
	local doResolve = self.pendingResolve
	local doUpdate = self.pendingUpdate
	local doSync = self.pendingSync
	local doMissing = self.pendingMissing
	self.pendingResolve = false
	self.pendingUpdate = false
	self.pendingSync = false
	self.pendingMissing = false
	if doSync and self:SyncProcs() > 0 then
		doResolve = true
	end
	if doResolve then
		self:ResolveAll()
		self:LayoutAll()
		self:ApplyVisibility()
	end
	if doUpdate then
		self:UpdateCooldownIcons()
	end
	if doMissing then
		self:UpdateMissingAll()
	end
end

function CooldownManager:SyncProcs()
	if not self:IsEnabled() then
		return 0
	end
	local added =
		PL.Sync(self:ClassState(), self.db.profile.bars, PL.PROCS, Procs.Detect(self.class), self:Families(), spellName)
	for _, entry in ipairs(added) do
		ns.addon:Print("CooldownManager: tracking proc " .. tostring(entry.name))
	end
	return #added
end

function CooldownManager:OnSpellsChanged()
	if not self:IsEnabled() then
		return
	end
	self.pendingSync = true
	self:RequestResolve()
end

function CooldownManager:OnSpellcast(spellID)
	if issecretvalue(spellID) or type(spellID) ~= "number" then
		return
	end
	for _, key in ipairs(self:BarKeys()) do
		local bar = self:GetBar(key)
		if bar and bar.kind == "timer" and bar.enabled then
			Timers.OnCast(key, spellID)
		end
	end
end

function CooldownManager:SetEntrySound(key, entryKey, sound)
	local ok = L.SetEntrySound(self:Entries(key), entryKey, sound)
	if not ok then
		return false
	end
	self:RefreshSoundMap()
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:SetEntryWarnMissing(key, entryKey, value)
	local ok = L.SetEntryWarnMissing(self:Entries(key), entryKey, value)
	if not ok then
		return false
	end
	self:RequestMissing()
	LibStub("AceConfigRegistry-3.0"):NotifyChange("MerrinxUI")
	return true
end

function CooldownManager:OnEquipmentChanged()
	if not self:IsEnabled() then
		return
	end
	self.pendingSync = true
	self:RequestResolve()
	self:RefreshEnchantBars()
end

function CooldownManager:OnLockChanged()
	if not self:IsEnabled() then
		return
	end
	self:ApplyVisibility()
	for key, root in pairs(self.roots) do
		if root and self:GetBar(key) and self:GetBar(key).enabled then
			ns.Mover:Apply(root)
		end
	end
	self:UpdateCooldownIcons()
end

function CooldownManager:OnMediaChanged(_, mediatype, key)
	if mediatype ~= "font" then
		return
	end
	if key == nil or key == ns.Media:Resolve("font", self.db.profile.font) then
		self:Rebuild()
	end
end

function CooldownManager:OnGlowShow(_, spellID)
	if issecretvalue(spellID) then
		return
	end
	self.activeGlows[spellID] = true
	for barKey, icons in pairs(self.icons) do
		local bar = self:GetBar(barKey)
		if bar and bar.kind == "cooldown" and bar.procGlow then
			for i, icon in ipairs(icons) do
				local resolved = self.resolved[barKey] and self.resolved[barKey][i]
				if icon:IsShown() and resolved and Icons.MatchesSpell(resolved, spellID) then
					Icons.SetGlow(icon, true)
				end
			end
		end
	end
end

function CooldownManager:OnGlowHide(_, spellID)
	if issecretvalue(spellID) then
		return
	end
	self.activeGlows[spellID] = nil
	for barKey, icons in pairs(self.icons) do
		local bar = self:GetBar(barKey)
		if bar and bar.kind == "cooldown" and bar.procGlow then
			for i, icon in ipairs(icons) do
				local resolved = self.resolved[barKey] and self.resolved[barKey][i]
				if icon:IsShown() and resolved and Icons.MatchesSpell(resolved, spellID) then
					Icons.SetGlow(icon, Icons.IsOverlayed(resolved) or self:MatchesActiveGlow(resolved))
				end
			end
		end
	end
end

function CooldownManager:GetDebugChecks()
	local checks = {
		{
			name = "apis",
			run = function()
				local missing = {}
				local function check(path, value)
					if type(value) ~= "function" then
						missing[#missing + 1] = path
					end
				end
				check("RegisterStateDriver", RegisterStateDriver)
				check("UnregisterStateDriver", UnregisterStateDriver)
				check("C_Timer.After", C_Timer and C_Timer.After)
				check("C_Spell.GetSpellName", C_Spell and C_Spell.GetSpellName)
				check("C_Spell.IsSpellInRange", C_Spell and C_Spell.IsSpellInRange)
				check("Icons.Resolve", Icons and Icons.Resolve)
				check("Icons.UpdateRange", Icons and Icons.UpdateRange)
				check("Auras.Configure", Auras and Auras.Configure)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "range tint",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local shown = self.rangeDriver:IsShown()
				local expected = self:IsEnabled()
				local stats = self.rangeStats
				return (shown == expected) and "PASS" or "FAIL",
					stats["in"],
					stats.out,
					stats.none,
					stats.secret,
					stats.off
			end,
		},
		{
			name = "blizzard viewer",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if not self.db.profile.hideBlizzard then
					return "INFO", "not requested"
				end
				local value = C_CVar.GetCVar("cooldownViewerEnabled")
				if value == nil then
					return "INFO", "missing"
				end
				return (value == "0") and "PASS" or "FAIL", value
			end,
		},
		{
			name = "class state",
			run = function()
				local state = self:ClassState()
				local seeded = state and state.seeded
				return (type(state) == "table" and type(state.lists) == "table" and type(state.enchants) == "table")
						and "PASS"
					or "FAIL",
					self.class,
					seeded
			end,
		},
		{
			name = "rank index",
			run = function()
				local families = self:Families()
				if type(families) ~= "table" or type(families.byName) ~= "table" then
					return "FAIL"
				end
				return "PASS", families.count or 0
			end,
		},
		{
			name = "glows",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local tracked = 0
				for _ in pairs(self.activeGlows) do
					tracked = tracked + 1
				end
				return "INFO", tracked
			end,
		},
	}

	for _, key in ipairs(self:BarKeys()) do
		local barKey = key
		checks[#checks + 1] = {
			name = "bar " .. barKey,
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local bar = self:GetBar(barKey)
				local root = self.roots[barKey]
				if not bar or not root then
					return "FAIL", "missing"
				end
				local shown = root:IsShown()
				local expected = L.ShouldShow(bar, InCombatLockdown(), ns.Mover:IsUnlocked())
				return (shown == expected) and "PASS" or "FAIL", shown, expected
			end,
		}
		checks[#checks + 1] = {
			name = "entries " .. barKey,
			run = function()
				local list = self:Entries(barKey)
				if self:GetBar(barKey).kind == "buff" then
					local unresolved = self:Unresolved(barKey)
					return "INFO", #list, #unresolved, self.buffSpellCounts[barKey] or 0
				end
				local unresolved = 0
				for _, resolved in ipairs(self.resolved[barKey] or {}) do
					if resolved and resolved.known == false then
						unresolved = unresolved + 1
					end
				end
				return "INFO", #list, unresolved
			end,
		}
	end

	return checks
end
