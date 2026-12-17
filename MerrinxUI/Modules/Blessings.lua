local addonName, ns = ...

local L = ns.BlessingsLogic
local S = ns.BlessingsSyncLogic
local GL = ns.BuffReminderLogic

local Blessings = ns.addon:NewModule("Blessings", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = false,
		useGreater = true,
		rebuffMinutes = 5,
		sync = true,
		acceptLeader = true,
	},
	char = {
		assignments = {},
		overrides = {},
		druidNever = {},
		thorns = {},
	},
}
for _, class in ipairs(L.CLASSES) do
	defaults.char.assignments[class] = 0
end

_G["BINDING_NAME_" .. L.BINDING] = "Cast next group buff"

local function isKnown(id)
	if type(C_SpellBook) ~= "table" then
		return false
	end
	if type(C_SpellBook.IsSpellKnown) == "function" and C_SpellBook.IsSpellKnown(id) == true then
		return true
	end
	return type(C_SpellBook.IsSpellInSpellBook) == "function"
		and type(Enum.SpellBookSpellBank) == "table"
		and C_SpellBook.IsSpellInSpellBook(id, Enum.SpellBookSpellBank.Player, false) == true
end

local function classOf(unit)
	local _, classFile = UnitClass(unit)
	if type(classFile) == "string" and not issecretvalue(classFile) then
		return classFile
	end
	return nil
end

local function canonicalKey(unit)
	local full = GetUnitName(unit, true)
	if type(full) == "string" and not issecretvalue(full) then
		return full
	end
	local name = UnitName(unit)
	if type(name) == "string" and not issecretvalue(name) then
		return name
	end
	return nil
end

local function groupMemberUsable(unit)
	local connected = UnitIsConnected(unit)
	local dead = UnitIsDeadOrGhost(unit)
	local visible = UnitIsVisible(unit)
	if issecretvalue(connected) or connected ~= true then
		return false
	end
	if issecretvalue(dead) or dead == true then
		return false
	end
	if issecretvalue(visible) or visible ~= true then
		return false
	end
	return true
end

-- Unreadable or secret reads are treated as math.huge: not needy rather than wrongly urgent.
local function auraRemaining(unit, spellID, now, filter)
	local name = C_Spell.GetSpellName(spellID)
	if issecretvalue(name) then
		return math.huge
	end
	if type(name) ~= "string" then
		return 0
	end
	local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, name, filter)
	if not ok or issecretvalue(aura) then
		return math.huge
	end
	if aura == nil then
		return 0
	end
	if issecretvalue(aura.expirationTime) then
		return math.huge
	end
	if aura.expirationTime == 0 then
		return math.huge
	end
	return math.max(aura.expirationTime - now, 0)
end

-- Index 1 resolves the aura name for any rank, since the name is the same for every rank.
local function remainingFor(unit, bid, now)
	local def = L.BLESSINGS[bid]
	return math.max(
		auraRemaining(unit, def.single[1], now, "HELPFUL|PLAYER"),
		auraRemaining(unit, def.greater[1], now, "HELPFUL|PLAYER")
	)
end

local function inRangeFor(unit, singleID)
	if unit == "player" then
		return true
	end
	if type(singleID) ~= "number" then
		return false
	end
	local name = C_Spell.GetSpellName(singleID)
	if type(name) ~= "string" or issecretvalue(name) then
		return false
	end
	local ok, result = pcall(C_Spell.IsSpellInRange, name, unit)
	if not ok or issecretvalue(result) then
		return false
	end
	return result == true
end

local button = CreateFrame("Button", L.BUTTON, UIParent, "SecureActionButtonTemplate")
button:Hide()
button:RegisterForClicks("AnyUp", "AnyDown")

function Blessings:KnownBlessings()
	return L.Known(isKnown)
end

function Blessings:AllowedSet()
	local allowed = {}
	for _, bid in ipairs(self:KnownBlessings()) do
		allowed[bid] = true
	end
	return allowed
end

function Blessings:Roster()
	local roster = {}
	local playerKey, playerClass = canonicalKey("player"), classOf("player")
	local playerEntry
	if playerKey and playerClass then
		playerEntry = { key = playerKey, name = UnitName("player"), class = playerClass, unit = "player", subgroup = 1 }
		roster[#roster + 1] = playerEntry
	end
	local inRaid = IsInRaid()
	local units = GL.GroupUnits(inRaid, GetNumGroupMembers())
	for i, unit in ipairs(units) do
		local isPlayerUnit = UnitIsUnit(unit, "player")
		local subgroup = 1
		if inRaid then
			local ok, _, _, sg = pcall(GetRaidRosterInfo, i)
			if ok and type(sg) == "number" then
				subgroup = sg
			end
		end
		if not issecretvalue(isPlayerUnit) and isPlayerUnit == true then
			if playerEntry and inRaid then
				playerEntry.subgroup = subgroup
			end
		elseif isPlayerUnit ~= true and not issecretvalue(isPlayerUnit) then
			local key, class = canonicalKey(unit), classOf(unit)
			local name = UnitName(unit)
			if key and class and type(name) == "string" and not issecretvalue(name) then
				roster[#roster + 1] = { key = key, name = name, class = class, unit = unit, subgroup = subgroup }
			end
		end
	end
	return roster
end

function Blessings:RebuildRoster()
	local roster = self:Roster()
	local index, aliases = {}, {}
	for _, entry in ipairs(roster) do
		index[entry.key] = entry
		aliases[entry.name] = entry.key
		local full = GetUnitName(entry.unit, true)
		if type(full) == "string" and not issecretvalue(full) then
			aliases[full] = entry.key
			local short = Ambiguate(full, "none")
			if type(short) == "string" and not issecretvalue(short) then
				aliases[short] = entry.key
			end
		end
	end
	self.rosterIndex = index
	self.aliases = aliases
end

function Blessings:Peers()
	return self.peers
end

function Blessings:BuildMembers(spells)
	local now = GetTime()
	local members = {}
	for _, entry in ipairs(self:Roster()) do
		if entry.unit == "player" or groupMemberUsable(entry.unit) then
			local member = { unit = entry.unit, key = entry.key, class = entry.class }
			local bid = L.Wanted(member, self.db.char.assignments, self.db.char.overrides)
			local spec = bid ~= 0 and spells[bid]
			if spec then
				member.inRange = inRangeFor(entry.unit, spec.single)
				member.remaining = { [bid] = remainingFor(entry.unit, bid, now) }
			else
				member.inRange = inRangeFor(entry.unit, nil)
				member.remaining = {}
			end
			members[#members + 1] = member
		end
	end
	return members
end

function Blessings:BuildDruidMembers(spells)
	local now = GetTime()
	local members = {}
	for _, entry in ipairs(self:Roster()) do
		if entry.unit == "player" or groupMemberUsable(entry.unit) then
			local mark = math.max(
				auraRemaining(entry.unit, L.MARK[1], now, "HELPFUL"),
				auraRemaining(entry.unit, L.GIFT[1], now, "HELPFUL")
			)
			local thorns = nil
			if self.db.char.thorns[entry.key] then
				thorns = auraRemaining(entry.unit, L.THORNS[1], now, "HELPFUL")
			end
			members[#members + 1] = {
				unit = entry.unit,
				key = entry.key,
				subgroup = entry.subgroup or 1,
				inRange = inRangeFor(entry.unit, spells.mark or spells.thorns),
				mark = mark,
				thorns = thorns,
			}
		end
	end
	return members
end

function Blessings:ChooseDruidTarget()
	local spells = L.DruidSpells(isKnown, self.db.profile.useGreater, C_Item.GetItemCount)
	local result = L.DruidPick(self:BuildDruidMembers(spells), {
		spells = spells,
		never = self.db.char.druidNever,
		thorns = self.db.char.thorns,
		threshold = self.db.profile.rebuffMinutes * 60,
	})
	if result == nil then
		button:SetAttribute("type", nil)
		UIErrorsFrame:AddMessage("Blessings: all buffs up")
		return
	end
	if result.outOfRange then
		button:SetAttribute("type", nil)
		UIErrorsFrame:AddMessage("Blessings: " .. result.count .. " need a buff, out of range")
		return
	end
	local spellName = C_Spell.GetSpellName(result.spellID)
	if type(spellName) ~= "string" or issecretvalue(spellName) then
		button:SetAttribute("type", nil)
		return
	end
	button:SetAttribute("type", "spell")
	button:SetAttribute("spell", spellName)
	button:SetAttribute("unit", result.unit)
end

function Blessings:ChooseTarget()
	if self.isDruid then
		self:ChooseDruidTarget()
		return
	end
	local spells = L.Spells(isKnown, self.db.profile.useGreater and C_Item.GetItemCount(L.SYMBOL_OF_KINGS) > 0)
	local result = L.Pick(self:BuildMembers(spells), {
		assignments = self.db.char.assignments,
		overrides = self.db.char.overrides,
		spells = spells,
		threshold = self.db.profile.rebuffMinutes * 60,
	})
	if result == nil then
		button:SetAttribute("type", nil)
		UIErrorsFrame:AddMessage("Blessings: all blessings up")
		return
	end
	if result.outOfRange then
		button:SetAttribute("type", nil)
		UIErrorsFrame:AddMessage("Blessings: " .. result.count .. " need a blessing, out of range")
		return
	end
	local spellName = C_Spell.GetSpellName(result.spellID)
	if type(spellName) ~= "string" or issecretvalue(spellName) then
		button:SetAttribute("type", nil)
		return
	end
	button:SetAttribute("type", "spell")
	button:SetAttribute("spell", spellName)
	button:SetAttribute("unit", result.unit)
end

button:SetScript("PreClick", function(_, _, down)
	local wantDown = GetCVarBool("ActionButtonUseKeyDown") == true
	if InCombatLockdown() then
		if down == wantDown then
			UIErrorsFrame:AddMessage("Blessings: not in combat")
		end
		return
	end
	if down ~= wantDown then
		button:SetAttribute("type", nil)
		return
	end
	if not Blessings:IsEnabled() then
		button:SetAttribute("type", nil)
		return
	end
	Blessings:ChooseTarget()
end)

function Blessings:SendMessage(msg)
	if not self.isPaladin then
		return
	end
	if not self.db.profile.sync then
		return
	end
	local channel = S.Channel(IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and IsInInstance(), IsInRaid())
	pcall(C_ChatInfo.SendAddonMessage, S.PREFIX, msg, channel)
end

function Blessings:EncodedSelf()
	return S.EncodeSelf(L.Ranks(isKnown), self.db.char.assignments)
end

function Blessings:SendSelf()
	local msg = self:EncodedSelf()
	self.lastSelfSent = msg
	self:SendMessage(msg)
end

function Blessings:SendOwnOverrides()
	local myKey, myClass = canonicalKey("player"), classOf("player")
	if not myKey or not myClass then
		return
	end
	local records = {}
	for target, bid in pairs(self.db.char.overrides) do
		records[#records + 1] = { pally = myKey, class = myClass, target = target, bid = bid }
	end
	if #records == 0 then
		return
	end
	for _, msg in ipairs(S.EncodeNormal(records)) do
		self:SendMessage(msg)
	end
end

function Blessings:ScheduleJoinSync()
	if not self.isPaladin then
		return
	end
	if self.joinTimer then
		self.joinTimer:Cancel()
	end
	self.joinTimer = C_Timer.NewTimer(2, function()
		self.joinTimer = nil
		self:SendSelf()
		self:SendMessage(S.REQUEST)
	end)
end

function Blessings:ScheduleSelfSend(withOverrides)
	if not self.isPaladin then
		return
	end
	if withOverrides then
		self.sendOverridesPending = true
	end
	if self.selfTimer then
		return
	end
	self.selfTimer = C_Timer.NewTimer(1, function()
		self.selfTimer = nil
		self:SendSelf()
		if self.sendOverridesPending then
			self.sendOverridesPending = false
			self:SendOwnOverrides()
		end
	end)
end

function Blessings:SetAssignment(class, bid)
	self.db.char.assignments[class] = bid
	self:ScheduleSelfSend()
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:SetOverride(key, bid)
	self.db.char.overrides[key] = bid
	local myKey, myClass = canonicalKey("player"), classOf("player")
	if not myKey or not myClass then
		return
	end
	for _, msg in ipairs(S.EncodeNormal({ { pally = myKey, class = myClass, target = key, bid = bid or 0 } })) do
		self:SendMessage(msg)
	end
end

function Blessings:SetMarkNever(key, never)
	self.db.char.druidNever[key] = never and true or nil
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:SetThorns(key, enabled)
	self.db.char.thorns[key] = enabled and true or nil
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:RankOf(unit)
	local leader = UnitIsGroupLeader(unit)
	if leader == true and not issecretvalue(leader) then
		return "leader"
	end
	local assistant = UnitIsGroupAssistant(unit)
	if assistant == true and not issecretvalue(assistant) then
		return "assistant"
	end
	return nil
end

function Blessings:ResolveSender(raw)
	if type(raw) ~= "string" or issecretvalue(raw) then
		return nil
	end
	local ambiguated = Ambiguate(raw, "none")
	if type(ambiguated) == "string" and not issecretvalue(ambiguated) then
		local key = self.aliases[S.Unwire(ambiguated)]
		if key then
			return key
		end
	end
	return self.aliases[S.Unwire(raw)]
end

function Blessings:HandleDecoded(decoded, senderKey)
	if decoded.kind == "SELF" then
		self.peers[senderKey] = { assignments = decoded.assignments, ranks = decoded.ranks }
		ns.BlessingsOptions.Refresh(self)
		return
	end
	if decoded.kind == "REQ" then
		self:ScheduleSelfSend(true)
		return
	end
	if not self.db.profile.acceptLeader then
		return
	end
	local entry = self.rosterIndex[senderKey]
	local senderRank = entry and self:RankOf(entry.unit) or nil
	local myKey = canonicalKey("player")
	local allowed = self:AllowedSet()
	if decoded.kind == "CLEAR" then
		if S.Authorized("CLEAR", senderKey, myKey, senderRank) then
			S.ApplyAssign(self.db.char.assignments, decoded, allowed)
			self.db.char.overrides = {}
			ns.BlessingsOptions.Refresh(self)
		end
		return
	end
	if decoded.kind == "NASSIGN" then
		if S.Authorized("NASSIGN", senderKey, myKey, senderRank) then
			local isMe = function(name)
				return self:ResolveSender(name) == myKey
			end
			local keyFor = function(name)
				return self:ResolveSender(name)
			end
			if S.ApplyNormal(self.db.char.overrides, decoded.records, isMe, keyFor, allowed) then
				ns.BlessingsOptions.Refresh(self)
			end
		end
		return
	end
	local subjectKey = decoded.name and self:ResolveSender(decoded.name)
	if subjectKey ~= myKey then
		return
	end
	if S.Authorized(decoded.kind, senderKey, subjectKey, senderRank) then
		if S.ApplyAssign(self.db.char.assignments, decoded, allowed) then
			ns.BlessingsOptions.Refresh(self)
		end
	end
end

function Blessings:OnChatMsgAddon(_, prefix, message, distribution, sender)
	if issecretvalue(prefix) or issecretvalue(message) or issecretvalue(distribution) or issecretvalue(sender) then
		return
	end
	if prefix ~= S.PREFIX then
		return
	end
	if distribution ~= "PARTY" and distribution ~= "RAID" and distribution ~= "INSTANCE_CHAT" then
		return
	end
	local senderKey = self:ResolveSender(sender)
	if not senderKey or senderKey == canonicalKey("player") then
		return
	end
	local decoded = S.Decode(message)
	if decoded then
		self:HandleDecoded(decoded, senderKey)
	end
end

function Blessings:OnGroupRosterChanged()
	local inGroup = IsInGroup()
	self:RebuildRoster()
	if inGroup and not self.wasInGroup then
		self:ScheduleJoinSync()
	end
	if not inGroup and self.wasInGroup then
		self.peers = {}
	end
	self.wasInGroup = inGroup
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:OnPlayerEnteringWorld()
	self:RebuildRoster()
	self.wasInGroup = IsInGroup()
	if self.wasInGroup then
		self:ScheduleJoinSync()
	end
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:OnSpellsChanged()
	if self:EncodedSelf() ~= self.lastSelfSent then
		self:SendSelf()
	end
end

function Blessings:OnCombatStart()
	ns.Combat:Run("Blessings:ClearAttribute", function()
		button:SetAttribute("type", nil)
	end)
end

function Blessings:ApplySyncState()
	if not self.isPaladin then
		return
	end
	if self.db.profile.sync then
		if not self.syncRegistered then
			pcall(C_ChatInfo.RegisterAddonMessagePrefix, S.PREFIX)
			self:RegisterEvent("CHAT_MSG_ADDON", "OnChatMsgAddon")
			self.syncRegistered = true
		end
	elseif self.syncRegistered then
		self:UnregisterEvent("CHAT_MSG_ADDON")
		self.syncRegistered = false
		self.peers = {}
		ns.BlessingsOptions.Refresh(self)
	end
end

function Blessings:OnInitialize()
	self.isPaladin = select(2, UnitClass("player")) == "PALADIN"
	self.isDruid = select(2, UnitClass("player")) == "DRUID"
	self.supported = self.isPaladin or self.isDruid
	self.db = ns.addon.db:RegisterNamespace("Blessings", defaults)
	self.peers = {}
	self.rosterIndex = {}
	self.aliases = {}
	self.wasInGroup = false
	self.lastSelfSent = nil
	self.syncRegistered = false
	self:SetEnabledState(self.db.profile.enabled and self.supported)
end

function Blessings:OnEnable()
	self.wasInGroup = IsInGroup()
	self:RebuildRoster()
	self:RegisterEvent("GROUP_ROSTER_UPDATE", "OnGroupRosterChanged")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnPlayerEnteringWorld")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatStart")
	if self.isPaladin then
		self:RegisterEvent("SPELLS_CHANGED", "OnSpellsChanged")
	end
	self:ApplySyncState()
	if self.wasInGroup then
		self:ScheduleJoinSync()
	end
	ns.BlessingsOptions.Refresh(self)
end

function Blessings:OnDisable()
	self:UnregisterAllEvents()
	self.syncRegistered = false
	if self.joinTimer then
		self.joinTimer:Cancel()
		self.joinTimer = nil
	end
	if self.selfTimer then
		self.selfTimer:Cancel()
		self.selfTimer = nil
	end
	ns.Combat:Run("Blessings:ClearAttribute", function()
		button:SetAttribute("type", nil)
	end)
end

function Blessings:Refresh()
	if self.db.profile.enabled and self.supported then
		if self:IsEnabled() then
			self:ApplySyncState()
			ns.BlessingsOptions.Refresh(self)
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Blessings:GetTabOptions()
	if type(self.options) == "table" then
		return self.options
	end
	self.options = ns.BlessingsOptions.Build(self)
	return self.options
end

function Blessings:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					["C_ChatInfo.SendAddonMessage"] = C_ChatInfo and C_ChatInfo.SendAddonMessage,
					["C_ChatInfo.RegisterAddonMessagePrefix"] = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix,
					["C_UnitAuras.GetAuraDataBySpellName"] = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName,
					["C_Spell.IsSpellInRange"] = C_Spell and C_Spell.IsSpellInRange,
					["C_Item.GetItemCount"] = C_Item and C_Item.GetItemCount,
					GetUnitName = GetUnitName,
					GetCVarBool = GetCVarBool,
				}) do
					if type(fn) ~= "function" then
						table.insert(missing, name)
					end
				end
				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "state",
			run = function()
				if not self.supported then
					return "SKIP", "unsupported class"
				end
				if self.isDruid then
					return "INFO",
						button ~= nil,
						GetBindingKey(L.BINDING) or "unbound",
						tostring(GetCVarBool("ActionButtonUseKeyDown")),
						"druid"
				end
				local peerCount = 0
				for _ in pairs(self.peers) do
					peerCount = peerCount + 1
				end
				return "INFO",
					button ~= nil,
					GetBindingKey(L.BINDING) or "unbound",
					tostring(GetCVarBool("ActionButtonUseKeyDown")),
					peerCount
			end,
		},
	}
end
