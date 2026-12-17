local addonName, ns = ...

local L = ns.SocialLogic

local Social = ns.addon:NewModule("Social", "AceEvent-3.0")

-- Dispatches through Social[method] at call time, not a captured
-- reference, so Performance:cover() wrapping/restoring the module table
-- keeps reaching the current handler.
local function OnAuraEvent(_, event, ...)
	Social:UNIT_AURA(event, ...)
end

local defaults = {
	profile = {
		enabled = true,
		inviteOn = false,
		inviteMode = "friendsguild",
		keywordOn = false,
		keywordMode = "friendsguild",
		keyword = "inv",
		duelOn = false,
		duelMode = "friendsguild",
		thanks = false,
	},
}

local modeValues = {
	friends = "Friends",
	guild = "Guild",
	friendsguild = "Friends & guild",
	all = "Everyone",
	off = "No one",
}

local function isSecret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function paused()
	return IsShiftKeyDown and IsShiftKeyDown()
end

local function cleanName(name)
	if type(name) ~= "string" or isSecret(name) then
		return nil
	end
	local ok, plain = pcall(Ambiguate, name, "none")
	if ok and type(plain) == "string" and plain ~= "" and not isSecret(plain) then
		return plain
	end
	return name
end

local function now()
	return GetTime and GetTime() or 0
end

local function short(name)
	return type(name) == "string" and (name:match("^([^%-]+)") or name) or nil
end

local function scanFriendList(name)
	if not (C_FriendList and C_FriendList.GetNumFriends and C_FriendList.GetFriendInfoByIndex) then
		return false
	end
	for i = 1, C_FriendList.GetNumFriends() or 0 do
		local info = C_FriendList.GetFriendInfoByIndex(i)
		if type(info) == "table" and short(info.name) == short(name) then
			return true
		end
	end
	return false
end

local function scanGuildRoster(name)
	if not (GetNumGuildMembers and GetGuildRosterInfo) then
		return false
	end
	for i = 1, GetNumGuildMembers() or 0 do
		if short(GetGuildRosterInfo(i)) == short(name) then
			return true
		end
	end
	return false
end

function Social:IsFriend(name, guid)
	if guid and C_FriendList and C_FriendList.IsFriend then
		local ok, value = pcall(C_FriendList.IsFriend, guid)
		if ok and value then
			return true
		end
	end
	if guid and C_BattleNet and C_BattleNet.GetGameAccountInfoByGUID then
		local ok, value = pcall(C_BattleNet.GetGameAccountInfoByGUID, guid)
		if ok and value then
			return true
		end
	end
	if name and C_FriendList and C_FriendList.IsFriend then
		local ok, value = pcall(C_FriendList.IsFriend, name)
		if ok and value then
			return true
		end
	end
	if name and scanFriendList(name) then
		return true
	end
	if name and C_BattleNet and C_BattleNet.GetFriendAccountInfoByID and BNGetNumFriends then
		for i = 1, BNGetNumFriends() or 0 do
			local info = C_BattleNet.GetFriendAccountInfoByID(i)
			if type(info) == "table" and type(info.gameAccountInfo) == "table" then
				local charName = info.gameAccountInfo.characterName
				if short(charName) == short(name) then
					return true
				end
			end
		end
	end
	return false
end

function Social:IsGuild(name, guid)
	if guid and C_GuildInfo and C_GuildInfo.IsGuildMember then
		local ok, value = pcall(C_GuildInfo.IsGuildMember, guid)
		if ok and value then
			return true
		end
	end
	if not (IsInGuild and IsInGuild()) then
		return false
	end
	return name and scanGuildRoster(name) or false
end

function Social:AllowedByMode(mode, name, guid)
	local isFriend = self:IsFriend(name, guid)
	local isGuild = self:IsGuild(name, guid)
	return L.Allowed(mode, isFriend, isGuild)
end

function Social:PushThanksLog(text)
	L.PushLog(self.thanksLog, text, 8)
end

function Social:PrintThanksLog()
	if #self.thanksLog == 0 then
		ns.addon:Print("Social thanks: no events yet")
		return
	end
	for i = #self.thanksLog, 1, -1 do
		ns.addon:Print(self.thanksLog[i])
	end
end

function Social:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Social", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.thanksLog = {}
	self.lastThanksAt = 0
	self.lastThanksByCaster = {}
	self.pendingThanks = {}
	self.loadingAt = now()
	self.auraEvents = CreateFrame("Frame")
	self.auraEvents:SetScript("OnEvent", OnAuraEvent)
	ns.addon:RegisterSlash("thanks", function()
		self:PrintThanksLog()
	end)
end

function Social:OnEnable()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "OnEnteringWorld")
	self:RegisterEvent("PARTY_INVITE_REQUEST")
	self:RegisterEvent("CHAT_MSG_WHISPER", "OnWhisper")
	self:RegisterEvent("CHAT_MSG_BN_WHISPER", "OnWhisper")
	self:RegisterEvent("DUEL_REQUESTED")
	self.auraEvents:RegisterUnitEvent("UNIT_AURA", "player")
end

function Social:OnDisable()
	self.auraEvents:UnregisterAllEvents()
end

function Social:Refresh()
	if self.db.profile.enabled then
		if not self:IsEnabled() then
			self:Enable()
		end
	else
		if self:IsEnabled() then
			self:Disable()
		end
	end
end

function Social:OnEnteringWorld()
	self.loadingAt = now()
end

function Social:PARTY_INVITE_REQUEST(_, name, ...)
	local p = self.db.profile
	if p.inviteOn ~= true or paused() then
		return
	end
	if type(name) ~= "string" or isSecret(name) then
		return
	end
	local guid = select(6, ...)
	if isSecret(guid) then
		guid = nil
	end
	local plainName = cleanName(name)
	if not self:AllowedByMode(p.inviteMode, plainName, guid) then
		return
	end
	if AcceptGroup then
		AcceptGroup()
		if StaticPopup_Hide then
			StaticPopup_Hide("PARTY_INVITE")
		end
	end
end

function Social:OnWhisper(_, msg, sender, ...)
	local p = self.db.profile
	if p.keywordOn ~= true or paused() then
		return
	end
	if isSecret(msg) or isSecret(sender) then
		return
	end
	if type(msg) ~= "string" or type(sender) ~= "string" then
		return
	end
	if not L.KeywordMatch(msg, p.keyword) then
		return
	end
	local guid = select(11, ...)
	if isSecret(guid) then
		guid = nil
	end
	local plainName = cleanName(sender)
	if not self:AllowedByMode(p.keywordMode, plainName, guid) then
		return
	end
	local inGroup = (UnitInParty and UnitInParty("player")) or (UnitInRaid and UnitInRaid("player"))
	if
		not L.CanInvite(
			inGroup == true,
			UnitIsGroupLeader and UnitIsGroupLeader("player"),
			UnitIsGroupAssistant and UnitIsGroupAssistant("player")
		)
	then
		return
	end
	if C_PartyInfo and C_PartyInfo.InviteUnit then
		C_PartyInfo.InviteUnit(sender)
	end
end

function Social:DUEL_REQUESTED(_, name)
	local p = self.db.profile
	if p.duelOn ~= true or paused() then
		return
	end
	if isSecret(name) then
		return
	end
	local plainName = cleanName(name)
	if self:AllowedByMode(p.duelMode, plainName, nil) then
		return
	end
	if CancelDuel then
		CancelDuel()
		if StaticPopup_Hide then
			StaticPopup_Hide("DUEL_REQUESTED")
		end
	end
end

function Social:Thank(name, guid, auraName)
	if type(name) ~= "string" or name == "" or self.pendingThanks[guid] then
		return
	end
	self.pendingThanks[guid] = true
	C_Timer.After(1, function()
		self.pendingThanks[guid] = nil
		if InCombatLockdown and InCombatLockdown() then
			self:PushThanksLog(string.format("%s from %s skipped in combat", auraName or "Buff", name))
			return
		end
		local ok = false
		if C_ChatInfo and C_ChatInfo.PerformEmote then
			local pass, restricted = pcall(C_ChatInfo.PerformEmote, "THANK", name)
			ok = pass and not (isSecret(restricted) or restricted)
		end
		if not ok and DoEmote then
			ok = pcall(DoEmote, "THANK", name)
		end
		if ok then
			self.lastThanksAt = now()
			self.lastThanksByCaster[guid] = self.lastThanksAt
			self:PushThanksLog(string.format("%s from %s: /thank", auraName or "Buff", name))
		else
			self:PushThanksLog(string.format("%s from %s: emote blocked", auraName or "Buff", name))
		end
	end)
end

function Social:UNIT_AURA(_, unit, updateInfo)
	if unit ~= "player" then
		return
	end
	local p = self.db.profile
	if p.thanks ~= true or paused() then
		return
	end
	if isSecret(updateInfo) or type(updateInfo) ~= "table" then
		return
	end
	if isSecret(updateInfo.addedAuras) or type(updateInfo.addedAuras) ~= "table" then
		return
	end
	for _, aura in ipairs(updateInfo.addedAuras) do
		if type(aura) == "table" and not isSecret(aura) then
			local sourceUnit = aura.sourceUnit
			if type(sourceUnit) == "string" and not isSecret(sourceUnit) then
				local guid = UnitGUID and UnitGUID(sourceUnit)
				if guid and not isSecret(guid) then
					local nowTs = now()
					local duration = aura.duration
					local expiration = aura.expirationTime
					local appliedAgo = math.huge
					if type(duration) == "number" and type(expiration) == "number" then
						appliedAgo = math.abs((expiration - duration) - nowTs)
					end
					local name = UnitName and UnitName(sourceUnit)
					if type(name) == "string" and not isSecret(name) then
						name = cleanName(name)
					end
					local inGroup = false
					if type(name) == "string" and name ~= "" then
						inGroup = (UnitInParty and UnitInParty(name) == true)
							or (UnitInRaid and UnitInRaid(name) == true)
					end
					local me = UnitGUID and UnitGUID("player")
					local event = {
						duration = duration,
						appliedAgo = appliedAgo,
						casterIsPlayer = type(guid) == "string" and guid:match("^Player%-") ~= nil,
						inGroup = inGroup,
						isMe = me ~= nil and guid == me,
						inCombat = InCombatLockdown and InCombatLockdown() == true,
						sinceLoading = nowTs - (self.loadingAt or nowTs),
						now = nowTs,
						lastSent = self.lastThanksAt,
						lastByCaster = self.lastThanksByCaster[guid],
					}
					if L.ThanksEligible(event) and type(name) == "string" and name ~= "" then
						self:Thank(name, guid, aura.name)
					end
				end
			end
		end
	end
end

function Social:GetTabOptions()
	local s = self
	local function get(key)
		return function()
			return s.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			s.db.profile[key] = value
			s:Refresh()
		end
	end

	return {
		type = "group",
		name = "Social",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = get("enabled"),
				set = set("enabled"),
			},
			inviteOn = {
				type = "toggle",
				name = "Auto accept invites",
				order = 2,
				get = get("inviteOn"),
				set = set("inviteOn"),
			},
			inviteMode = {
				type = "select",
				name = "Invite from",
				order = 3,
				values = modeValues,
				get = get("inviteMode"),
				set = set("inviteMode"),
				disabled = function()
					return not s.db.profile.inviteOn
				end,
			},
			keywordOn = {
				type = "toggle",
				name = "Keyword invite",
				order = 4,
				get = get("keywordOn"),
				set = set("keywordOn"),
			},
			keywordMode = {
				type = "select",
				name = "Keyword from",
				order = 5,
				values = modeValues,
				get = get("keywordMode"),
				set = set("keywordMode"),
				disabled = function()
					return not s.db.profile.keywordOn
				end,
			},
			keyword = {
				type = "input",
				name = "Keyword",
				order = 6,
				get = get("keyword"),
				set = set("keyword"),
				disabled = function()
					return not s.db.profile.keywordOn
				end,
			},
			duelOn = {
				type = "toggle",
				name = "Auto decline duels",
				order = 7,
				get = get("duelOn"),
				set = set("duelOn"),
			},
			duelMode = {
				type = "select",
				name = "Allow duels from",
				order = 8,
				values = modeValues,
				get = get("duelMode"),
				set = set("duelMode"),
				disabled = function()
					return not s.db.profile.duelOn
				end,
			},
			thanks = {
				type = "toggle",
				name = "Thank for buffs",
				order = 9,
				get = get("thanks"),
				set = set("thanks"),
			},
		},
	}
end

function Social:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					AcceptGroup = AcceptGroup,
					CancelDuel = CancelDuel,
					StaticPopup_Hide = StaticPopup_Hide,
					IsShiftKeyDown = IsShiftKeyDown,
					InCombatLockdown = InCombatLockdown,
					Ambiguate = Ambiguate,
					DoEmote = DoEmote,
					BNGetNumFriends = BNGetNumFriends,
					GetNumGuildMembers = GetNumGuildMembers,
					GetGuildRosterInfo = GetGuildRosterInfo,
					["C_FriendList.IsFriend"] = C_FriendList and C_FriendList.IsFriend,
					["C_PartyInfo.InviteUnit"] = C_PartyInfo and C_PartyInfo.InviteUnit,
					["C_ChatInfo.PerformEmote"] = C_ChatInfo and C_ChatInfo.PerformEmote,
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
			name = "thanks-log",
			run = function()
				return "INFO", #self.thanksLog
			end,
		},
	}
end
