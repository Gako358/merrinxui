local addonName, ns = ...

local L = ns.InfoBarElementLogic
local XP = ns.XPBarLogic

local DURABILITY_SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
local HEARTH_ITEM = 6948

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, a, b, c, d = pcall(fn, ...)
	if ok then
		return a, b, c, d
	end
	return nil
end

local function moneyText(copper)
	if type(GetCoinTextureString) == "function" then
		return GetCoinTextureString(copper)
	end
	return tostring(copper)
end

local function questEntries()
	local entries = {}
	for i = 1, C_QuestLog.GetNumQuestLogEntries() do
		local questID = C_QuestLog.GetQuestIDForLogIndex(i)
		if type(questID) == "number" and questID > 0 and C_QuestLog.IsComplete(questID) then
			entries[#entries + 1] = { complete = true, xp = GetQuestLogRewardXP(questID) }
		end
	end
	return entries
end

local function openMicroButton(name)
	local button = type(_G) == "table" and _G[name] or nil
	if type(button) == "table" and type(button.Click) == "function" then
		button:Click()
		return true
	end
	return false
end

local function openMicroButtons(names)
	for _, name in ipairs(names) do
		if openMicroButton(name) then
			return true
		end
	end
	return false
end

local function maxLevel()
	local value = call(GetMaxPlayerLevel)
	if type(value) ~= "number" or value <= 0 then
		return 60
	end
	return value
end

local function freeBagSlots()
	if type(C_Container) ~= "table" or type(C_Container.GetContainerNumFreeSlots) ~= "function" then
		return nil
	end
	local free = 0
	for bag = 0, 4 do
		local slots = C_Container.GetContainerNumFreeSlots(bag)
		if type(slots) == "number" then
			free = free + slots
		end
	end
	return free
end

local function hearthCooldownLeft()
	if type(C_Container) == "table" and type(C_Container.GetItemCooldown) == "function" then
		local startTime, duration = C_Container.GetItemCooldown(HEARTH_ITEM)
		if type(startTime) == "number" and type(duration) == "number" and duration > 1.5 and startTime > 0 then
			return startTime + duration - GetTime()
		end
	end
	return nil
end

local function reagentCount(reagentID)
	if type(reagentID) ~= "number" then
		return nil
	end
	if type(C_Item) == "table" and type(C_Item.GetItemCount) == "function" then
		return C_Item.GetItemCount(reagentID)
	end
	if type(_G.GetItemCount) == "function" then
		return _G.GetItemCount(reagentID)
	end
	return nil
end

local function classToken()
	return select(2, call(UnitClass, "player"))
end

local function percentColor(percent)
	if percent <= 20 then
		return "|cffff4040"
	end
	if percent <= 50 then
		return "|cffffd040"
	end
	return nil
end

local function questXP()
	if type(XP) ~= "table" or type(XP.QuestXP) ~= "function" then
		return 0, 0
	end
	return XP.QuestXP(questEntries())
end

ns.InfoBarElements = {
	{
		key = "clock",
		tick = true,
		text = function()
			local hour, minute = call(GetGameTime)
			return L.ClockText(hour or 0, minute or 0, true)
		end,
	},
	{
		key = "fps",
		events = { "UPDATE_FLOATING_CHAT_WINDOWS" },
		text = function()
			local _, _, home, world = call(GetNetStats)
			return L.FpsText(GetFramerate(), home, world)
		end,
	},
	{
		key = "gold",
		events = { "PLAYER_MONEY" },
		text = function(ctx)
			local copper = GetMoney()
			if type(ctx) == "table" and type(ctx.session) == "table" then
				ctx.session.startMoney = ctx.session.startMoney or copper
			end
			local realm = call(GetRealmName)
			local name = call(UnitName, "player")
			local class = classToken()
			if
				type(ctx) == "table"
				and type(ctx.db) == "table"
				and type(ctx.db.global) == "table"
				and type(realm) == "string"
				and type(name) == "string"
			then
				ctx.db.global.gold = ctx.db.global.gold or {}
				ctx.db.global.gold[realm] = ctx.db.global.gold[realm] or {}
				ctx.db.global.gold[realm][name] = { copper = copper, class = class }
			end
			return moneyText(copper)
		end,
		tooltip = function(tooltip, ctx)
			local current = GetMoney()
			local start = type(ctx) == "table" and type(ctx.session) == "table" and ctx.session.startMoney or current
			local delta, sign, abs = L.GoldDelta(current, start)
			local color = delta < 0 and "|cffff4040" or "|cff40ff40"
			tooltip:AddDoubleLine("This session", color .. sign .. moneyText(abs) .. "|r", 1, 0.82, 0, 1, 1, 1)

			local realm = call(GetRealmName)
			local goldByRealm = type(ctx) == "table"
					and type(ctx.db) == "table"
					and type(ctx.db.global) == "table"
					and ctx.db.global.gold
				or nil
			local list, total = L.SortCharacters(goldByRealm, realm)
			for _, entry in ipairs(list) do
				tooltip:AddDoubleLine(entry.name, moneyText(entry.copper), 1, 1, 1, 1, 1, 1)
			end
			if #list > 1 then
				tooltip:AddDoubleLine("Total", moneyText(total), 1, 0.82, 0, 1, 1, 1)
			end
		end,
	},
	{
		key = "bags",
		events = { "BAG_UPDATE_DELAYED" },
		text = function()
			local text, low = L.BagText(freeBagSlots())
			if low then
				return "|cffff4040" .. text .. "|r"
			end
			return text
		end,
	},
	{
		key = "durability",
		events = { "UPDATE_INVENTORY_DURABILITY" },
		text = function()
			local low = L.DurabilityList(DURABILITY_SLOTS)
			if low == nil then
				return "100%"
			end
			local percent = math.floor(low * 100 + 0.5)
			local color = percentColor(percent)
			if color then
				return color .. percent .. "%|r"
			end
			return tostring(percent) .. "%"
		end,
		tooltip = function(tooltip)
			local _, list = L.DurabilityList(DURABILITY_SLOTS)
			for _, row in ipairs(list) do
				tooltip:AddDoubleLine("Slot " .. row.slot, row.percent .. "%", 1, 1, 1, 1, 1, 1)
			end
		end,
	},
	{
		key = "xp",
		events = { "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "QUEST_LOG_UPDATE" },
		text = function()
			local level = UnitLevel("player")
			if level >= maxLevel() then
				return "Level " .. level
			end
			local current, maximum = UnitXP("player"), math.max(1, UnitXPMax("player"))
			local text = string.format("%.0f%%", XP.Percent(current, maximum))
			local rested = GetXPExhaustion() or 0
			if rested > 0 then
				text = text .. string.format("  +%.0f%%", XP.Percent(rested, maximum))
			end
			return text
		end,
		tooltip = function(tooltip)
			local current, maximum = UnitXP("player"), math.max(1, UnitXPMax("player"))
			tooltip:AddDoubleLine("Experience", string.format("%d / %d", current, maximum), 1, 0.82, 0, 1, 1, 1)
			local count, total = questXP()
			if total > 0 then
				tooltip:AddDoubleLine(
					"Finished quests (" .. count .. ")",
					"+" .. total .. string.format(" (%.1f%%)", XP.Percent(total, maximum)),
					0.3,
					1,
					0.3,
					1,
					1,
					1
				)
			end
		end,
	},
	{
		key = "location",
		events = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA" },
		text = function()
			local sub = call(GetSubZoneText)
			if type(sub) == "string" and sub ~= "" then
				return sub
			end
			return call(GetZoneText) or ""
		end,
	},
	{
		key = "trainer",
		events = { "PLAYER_LEVEL_UP", "SPELLS_CHANGED" },
		text = function()
			local count = type(ns.SpellTraining) == "table"
					and type(ns.SpellTraining.AvailableCount) == "function"
					and ns.SpellTraining.AvailableCount()
				or nil
			if count == nil then
				return "-"
			end
			if count > 0 then
				return "|cff40ff40" .. count .. "|r"
			end
			return "0"
		end,
	},
	{
		key = "books",
		events = { "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED" },
		text = function()
			local data = ns.LibraryData
			local logic = ns.LibraryLogic
			if type(data) ~= "table" or type(logic) ~= "table" or type(logic.Progress) ~= "function" then
				return "?"
			end
			local books = data.BOOKS
			if type(books) ~= "table" then
				return "?"
			end
			local done = logic.Progress(books, C_QuestLog.IsQuestFlaggedCompleted)
			return string.format("%d/%d", done or 0, #books)
		end,
	},
	{
		key = "hearth",
		events = { "HEARTHSTONE_BOUND", "BAG_UPDATE_COOLDOWN" },
		secure = function()
			return { type = "item", item = "item:6948" }
		end,
		text = function()
			local where = call(GetBindLocation) or "?"
			local left = hearthCooldownLeft()
			if type(left) == "number" and left > 0 then
				local minutes = math.floor(left / 60)
				local seconds = math.floor(left % 60)
				return string.format("%s %d:%02d", where, minutes, seconds)
			end
			return where
		end,
		tooltip = function(tooltip)
			local where = call(GetBindLocation) or "?"
			tooltip:AddDoubleLine("Bound", where, 1, 0.82, 0, 1, 1, 1)
			local left = hearthCooldownLeft()
			if type(left) == "number" and left > 0 then
				tooltip:AddDoubleLine(
					"Cooldown",
					string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)),
					1,
					1,
					1,
					1,
					1,
					1
				)
			else
				tooltip:AddDoubleLine("Cooldown", "Ready", 1, 1, 1, 1, 1, 1)
			end
		end,
	},
	{
		key = "reagent",
		events = { "BAG_UPDATE_DELAYED", "UNIT_INVENTORY_CHANGED" },
		text = function()
			local reagentID = L.Reagent(classToken(), nil)
			local count = reagentCount(reagentID)
			if count == nil then
				return "-"
			end
			if count < 10 then
				return "|cffff4040" .. count .. "|r"
			end
			return tostring(count)
		end,
	},
	{
		key = "guild",
		events = { "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE" },
		text = function()
			if type(IsInGuild) ~= "function" or IsInGuild() ~= true then
				return "-"
			end
			local _, online = call(GetNumGuildMembers)
			return tostring(online or 0)
		end,
	},
	{
		key = "friends",
		events = {
			"FRIENDLIST_UPDATE",
			"BN_FRIEND_ACCOUNT_ONLINE",
			"BN_FRIEND_ACCOUNT_OFFLINE",
			"BN_FRIEND_INFO_CHANGED",
			"BN_CONNECTED",
		},
		text = function()
			local wow = type(C_FriendList) == "table" and call(C_FriendList.GetNumOnlineFriends) or 0
			local _, bn = call(BNGetNumFriends)
			return tostring((wow or 0) + (bn or 0))
		end,
	},
	{
		key = "mail",
		events = { "UPDATE_PENDING_MAIL", "MAIL_CLOSED" },
		text = function()
			if call(HasNewMail) then
				return "|cff40ff40New|r"
			end
			return "-"
		end,
	},
	{
		key = "blz:character",
		text = function()
			return "Character"
		end,
		click = function()
			openMicroButton("CharacterMicroButton")
		end,
	},
	{
		key = "blz:spellbook",
		text = function()
			return "Spellbook"
		end,
		click = function()
			openMicroButton("SpellbookMicroButton")
		end,
	},
	{
		key = "blz:talents",
		text = function()
			return "Talents"
		end,
		click = function()
			openMicroButton("TalentMicroButton")
		end,
	},
	{
		key = "blz:quests",
		text = function()
			return "Map / Quests"
		end,
		click = function()
			openMicroButton("QuestLogMicroButton")
		end,
	},
	{
		key = "blz:lfg",
		text = function()
			return "Looking for Group"
		end,
		click = function()
			openMicroButtons({ "LFDMicroButton", "LFGMicroButton" })
		end,
	},
	{
		key = "blz:calendar",
		text = function()
			return "Calendar"
		end,
		click = function()
			if type(ToggleCalendar) == "function" then
				ToggleCalendar()
			end
		end,
	},
}

ns.Debug:RegisterChecks("InfoBarElements", function()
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
				check("GetGameTime", GetGameTime)
				check("GetFramerate", GetFramerate)
				check("GetNetStats", GetNetStats)
				check("GetMoney", GetMoney)
				check("GetZoneText", GetZoneText)
				check("GetSubZoneText", GetSubZoneText)
				check("GetBindLocation", GetBindLocation)
				check("HasNewMail", HasNewMail)
				check("ToggleCalendar", ToggleCalendar)
				check("C_Item.GetItemCount", type(C_Item) == "table" and C_Item.GetItemCount)
				check(
					"C_QuestLog.GetNumQuestLogEntries",
					type(C_QuestLog) == "table" and C_QuestLog.GetNumQuestLogEntries
				)
				check(
					"C_QuestLog.GetQuestIDForLogIndex",
					type(C_QuestLog) == "table" and C_QuestLog.GetQuestIDForLogIndex
				)
				check("C_QuestLog.IsComplete", type(C_QuestLog) == "table" and C_QuestLog.IsComplete)
				check(
					"C_Container.GetContainerNumFreeSlots",
					type(C_Container) == "table" and C_Container.GetContainerNumFreeSlots
				)
				check("C_Container.GetItemCooldown", type(C_Container) == "table" and C_Container.GetItemCooldown)
				if #missing > 0 then
					table.sort(missing)
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "elements",
			run = function()
				return (#ns.InfoBarElements == 20) and "PASS" or "FAIL", #ns.InfoBarElements
			end,
		},
	}
end)
