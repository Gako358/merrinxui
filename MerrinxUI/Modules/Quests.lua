local addonName, ns = ...

local L = ns.QuestLogic

local Quests = ns.addon:NewModule("Quests", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		autoAccept = false,
		autoTurnIn = false,
		gossipVendor = false,
		gossipBank = false,
		gossipTrainer = false,
		gossipAuction = false,
		gossipStable = false,
		gossipGuildBank = false,
		gossipTabard = false,
		gossipBattle = false,
		flightMapNow = false,
		sellCoin = true,
	},
}

local function isPaused()
	return IsShiftKeyDown and IsShiftKeyDown()
end

local function now()
	return GetTime and GetTime() or 0
end

local function questChoices()
	return (GetNumQuestChoices and GetNumQuestChoices()) or 0
end

local function requiredItemIds()
	local ids = {}
	if not (GetNumQuestItems and GetQuestItemLink) then
		return ids
	end

	for i = 1, GetNumQuestItems() or 0 do
		local link = GetQuestItemLink("required", i)
		local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
		if id then
			ids[#ids + 1] = id
		end
	end

	return ids
end

function Quests:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Quests", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.recent = {}

	local icon = QuestInfoRewardsFrame and QuestInfoRewardsFrame:CreateTexture(nil, "OVERLAY")
	if icon then
		icon:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
		icon:SetSize(14, 14)
		icon:Hide()
	end
	self.sellCoin = icon
end

function Quests:OnEnable()
	self:RegisterEvent("QUEST_DETAIL")
	self:RegisterEvent("QUEST_PROGRESS")
	self:RegisterEvent("QUEST_COMPLETE")
	self:RegisterEvent("QUEST_GREETING")
	self:RegisterEvent("GOSSIP_SHOW")
	self:RegisterEvent("QUEST_FINISHED")
end

function Quests:OnDisable()
	if self.sellCoin then
		self.sellCoin:Hide()
	end
end

function Quests:Refresh()
	if self.db.profile.enabled then
		if not self:IsEnabled() then
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Quests:QUEST_DETAIL()
	if isPaused() or not self.db.profile.autoAccept or type(AcceptQuest) ~= "function" then
		return
	end

	if L.ShouldAutoAccept({}) then
		AcceptQuest()
	end
end

function Quests:QUEST_PROGRESS()
	if isPaused() or not self.db.profile.autoTurnIn then
		return
	end
	if type(IsQuestCompletable) ~= "function" or not IsQuestCompletable() then
		return
	end
	if type(CompleteQuest) ~= "function" then
		return
	end

	local info = {
		title = GetTitleText and GetTitleText() or nil,
		requiredItems = requiredItemIds(),
	}
	if L.SkipTurnIn(info, self.recent, now()) then
		return
	end

	CompleteQuest()
end

local function isSecret(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function choiceSellPrice(link)
	if link == nil or isSecret(link) then
		return 0
	end
	local getItemInfo = (type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" and C_Item.GetItemInfo)
		or (type(_G.GetItemInfo) == "function" and _G.GetItemInfo)
	if not getItemInfo then
		return 0
	end
	local sellPrice = select(11, getItemInfo(link))
	if isSecret(sellPrice) then
		return 0
	end
	return tonumber(sellPrice) or 0
end

function Quests:ShowSellCoin()
	if not (self.db.profile.sellCoin and self.sellCoin and QuestInfoRewardsFrame and QuestInfo_GetRewardButton) then
		return
	end

	local n = questChoices()
	if n < 2 then
		self.sellCoin:Hide()
		return
	end

	local choices = {}
	for i = 1, n do
		local _, _, count = GetQuestItemInfo("choice", i)
		local link = GetQuestItemLink and GetQuestItemLink("choice", i) or nil
		local sellPrice = choiceSellPrice(link)
		choices[#choices + 1] = { i, sellPrice, (not isSecret(count) and tonumber(count)) or 1 }
	end

	local best = L.BestSellChoice(choices)
	if not best then
		self.sellCoin:Hide()
		return
	end

	local button = QuestInfo_GetRewardButton(QuestInfoRewardsFrame, best)
	if not button then
		self.sellCoin:Hide()
		return
	end

	self.sellCoin:ClearAllPoints()
	self.sellCoin:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -2)
	self.sellCoin:Show()
end

function Quests:QUEST_COMPLETE()
	self:ShowSellCoin()

	if isPaused() or not self.db.profile.autoTurnIn or type(GetQuestReward) ~= "function" then
		return
	end

	local choices = questChoices()
	if choices > 1 then
		return
	end

	local title = GetTitleText and GetTitleText() or nil
	local questID = GetQuestID and GetQuestID() or 0

	local function turnIn()
		if isPaused() then
			return
		end
		if title ~= (GetTitleText and GetTitleText() or nil) then
			return
		end
		if questID ~= ((GetQuestID and GetQuestID()) or 0) then
			return
		end
		local currentChoices = questChoices()
		if currentChoices ~= choices then
			return
		end
		if currentChoices > 1 then
			return
		end

		GetQuestReward(currentChoices == 1 and 1 or 0)
		if title then
			self.recent[title] = now()
		end
	end

	if C_Timer and C_Timer.After then
		C_Timer.After(0.3, turnIn)
	else
		turnIn()
	end
end

function Quests:QUEST_GREETING()
	if isPaused() then
		return
	end

	local active = {}
	for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
		local title, complete = GetActiveTitle(i)
		active[#active + 1] = { title = title, isComplete = complete }
	end

	local available = {}
	for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
		local isTrivial, repeatable
		if GetAvailableQuestInfo then
			isTrivial = select(1, GetAvailableQuestInfo(i))
			repeatable = select(3, GetAvailableQuestInfo(i))
		end
		available[#available + 1] = { isTrivial = isTrivial, repeatable = repeatable }
	end

	if self.db.profile.autoTurnIn and type(SelectActiveQuest) == "function" then
		for i, quest in ipairs(active) do
			if quest.isComplete and not L.SkipTurnIn(quest, self.recent, now()) then
				SelectActiveQuest(i)
				return
			end
		end
	end

	if self.db.profile.autoAccept and type(SelectAvailableQuest) == "function" then
		for i, quest in ipairs(available) do
			if L.ShouldAutoAccept(quest) and not quest.repeatable then
				SelectAvailableQuest(i)
				return
			end
		end
	end
end

function Quests:GossipEnabled()
	local p = self.db.profile
	return {
		vendor = p.gossipVendor,
		bank = p.gossipBank,
		trainer = p.gossipTrainer,
		auction = p.gossipAuction,
		stable = p.gossipStable,
		guildBank = p.gossipGuildBank,
		tabard = p.gossipTabard,
		battle = p.gossipBattle,
	}
end

function Quests:GOSSIP_SHOW()
	if isPaused() or type(C_GossipInfo) ~= "table" then
		return
	end

	local options = C_GossipInfo.GetOptions and C_GossipInfo.GetOptions() or {}
	local active = C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}
	local available = C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}

	if self.db.profile.flightMapNow then
		local taxi = L.TaxiOnly(options)
		if taxi and taxi.gossipOptionID and C_GossipInfo.SelectOption then
			C_GossipInfo.SelectOption(taxi.gossipOptionID)
			return
		end
	end

	local service = L.GossipSkipTarget(options, #active, #available, self:GossipEnabled())
	if service and service.gossipOptionID and C_GossipInfo.SelectOption then
		C_GossipInfo.SelectOption(service.gossipOptionID)
		return
	end

	local kind, index = L.ChooseGossip(active, available)
	if kind == "active" and self.db.profile.autoTurnIn then
		local quest = active[index]
		if
			quest
			and quest.questID
			and C_GossipInfo.SelectActiveQuest
			and not L.SkipTurnIn(quest, self.recent, now())
		then
			C_GossipInfo.SelectActiveQuest(quest.questID)
		end
	elseif kind == "available" and self.db.profile.autoAccept then
		local quest = available[index]
		if quest and quest.questID and C_GossipInfo.SelectAvailableQuest and L.ShouldAutoAccept(quest) then
			C_GossipInfo.SelectAvailableQuest(quest.questID)
		end
	end
end

function Quests:QUEST_FINISHED()
	if self.sellCoin then
		self.sellCoin:Hide()
	end
end

function Quests:GetTabOptions()
	local function get(key)
		return function()
			return self.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
			self:Refresh()
		end
	end

	return {
		type = "group",
		name = "Quests",
		args = {
			enabled = { type = "toggle", name = "Enabled", order = 1, get = get("enabled"), set = set("enabled") },
			autoAccept = {
				type = "toggle",
				name = "Auto accept",
				order = 2,
				get = get("autoAccept"),
				set = set("autoAccept"),
			},
			autoTurnIn = {
				type = "toggle",
				name = "Auto turn in",
				order = 3,
				get = get("autoTurnIn"),
				set = set("autoTurnIn"),
			},
			gossipVendor = {
				type = "toggle",
				name = "Skip vendor gossip",
				order = 10,
				get = get("gossipVendor"),
				set = set("gossipVendor"),
			},
			gossipBank = {
				type = "toggle",
				name = "Skip bank gossip",
				order = 11,
				get = get("gossipBank"),
				set = set("gossipBank"),
			},
			gossipTrainer = {
				type = "toggle",
				name = "Skip trainer gossip",
				order = 12,
				get = get("gossipTrainer"),
				set = set("gossipTrainer"),
			},
			gossipAuction = {
				type = "toggle",
				name = "Skip auction gossip",
				order = 13,
				get = get("gossipAuction"),
				set = set("gossipAuction"),
			},
			gossipStable = {
				type = "toggle",
				name = "Skip stable gossip",
				order = 14,
				get = get("gossipStable"),
				set = set("gossipStable"),
			},
			gossipGuildBank = {
				type = "toggle",
				name = "Skip guild bank gossip",
				order = 15,
				get = get("gossipGuildBank"),
				set = set("gossipGuildBank"),
			},
			gossipTabard = {
				type = "toggle",
				name = "Skip tabard gossip",
				order = 16,
				get = get("gossipTabard"),
				set = set("gossipTabard"),
			},
			gossipBattle = {
				type = "toggle",
				name = "Skip battlemaster gossip",
				order = 17,
				get = get("gossipBattle"),
				set = set("gossipBattle"),
			},
			flightMapNow = {
				type = "toggle",
				name = "Open flight map immediately",
				order = 20,
				get = get("flightMapNow"),
				set = set("flightMapNow"),
			},
			sellCoin = {
				type = "toggle",
				name = "Mark best sell reward",
				order = 21,
				get = get("sellCoin"),
				set = set("sellCoin"),
			},
		},
	}
end

function Quests:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					AcceptQuest = AcceptQuest,
					CompleteQuest = CompleteQuest,
					GetQuestReward = GetQuestReward,
					IsQuestCompletable = IsQuestCompletable,
					GetNumQuestChoices = GetNumQuestChoices,
					GetQuestID = GetQuestID,
					GetTitleText = GetTitleText,
					GetNumActiveQuests = GetNumActiveQuests,
					GetNumAvailableQuests = GetNumAvailableQuests,
					GetActiveTitle = GetActiveTitle,
					GetAvailableQuestInfo = GetAvailableQuestInfo,
					SelectActiveQuest = SelectActiveQuest,
					SelectAvailableQuest = SelectAvailableQuest,
					GetNumQuestItems = GetNumQuestItems,
					GetQuestItemInfo = GetQuestItemInfo,
					GetQuestItemLink = GetQuestItemLink,
					QuestInfoRewardsFrame = QuestInfoRewardsFrame,
					QuestInfo_GetRewardButton = QuestInfo_GetRewardButton,
					QuestFrame = QuestFrame,
					["C_GossipInfo"] = C_GossipInfo,
				}) do
					if fn == nil then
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
			name = "recent",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local n = 0
				for _ in pairs(self.recent) do
					n = n + 1
				end
				return "INFO", n
			end,
		},
	}
end
