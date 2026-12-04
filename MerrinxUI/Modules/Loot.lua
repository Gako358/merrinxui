local addonName, ns = ...

local L = ns.LootLogic
local FontLogic = ns.FontLogic

local Loot = ns.addon:NewModule("Loot", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		quickLoot = false,
		bagsFull = true,
		bagsLowOnly = false,
		lootFeed = true,
		lootFeedQuality = 1,
		lootFeedMoney = true,
		lootFeedSkills = true,
		font = FontLogic.GLOBAL,
		fontSize = 12,
		feedPosition = { point = "CENTER", x = 300, y = 0 },
	},
	global = {
		never = {},
	},
}

local FEED_MAX = 6
local FEED_LIFE = 4
local FEED_STEP = 18

local FEED_QUALITY = {
	[0] = { 0.62, 0.62, 0.62 },
	[1] = { 1, 1, 1 },
	[2] = { 0.12, 1, 0 },
	[3] = { 0, 0.44, 0.87 },
	[4] = { 0.64, 0.21, 0.93 },
	[5] = { 1, 0.5, 0 },
}

local LOOT_KEYS = {
	"LOOT_ITEM_SELF_MULTIPLE",
	"LOOT_ITEM_PUSHED_SELF_MULTIPLE",
	"LOOT_ITEM_SELF",
	"LOOT_ITEM_PUSHED_SELF",
}

local function secret(value)
	return type(issecretvalue) == "function" and issecretvalue(value)
end

local function secretArgs(...)
	for i = 1, select("#", ...) do
		if secret(select(i, ...)) then
			return true
		end
	end
	return false
end

local function itemIDFromLink(link)
	if type(link) ~= "string" then
		return nil
	end
	return tonumber(link:match("item:(%d+)"))
end

local function moneyText(copper)
	copper = tonumber(copper) or 0
	if copper <= 0 then
		return "0c"
	end
	local gold = math.floor(copper / 10000)
	local silver = math.floor((copper % 10000) / 100)
	local coin = copper % 100
	local out = {}
	if gold > 0 then
		out[#out + 1] = gold .. "g"
	end
	if silver > 0 then
		out[#out + 1] = silver .. "s"
	end
	if coin > 0 or #out == 0 then
		out[#out + 1] = coin .. "c"
	end
	return table.concat(out, " ")
end

local function feedColor(q)
	return FEED_QUALITY[q or 1] or FEED_QUALITY[1]
end

local function cursorCleared()
	local kind = GetCursorInfo and GetCursorInfo()
	if kind ~= nil and ClearCursor then
		ClearCursor()
	end
end

function Loot:BuildPatterns(keys)
	local list = {}
	for _, key in ipairs(keys) do
		local pattern = L.PatternFromFormat(_G[key])
		if pattern then
			list[#list + 1] = pattern
		end
	end
	return list
end

function Loot:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Loot", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	self.failedAt = nil
	self.lootPatterns = self:BuildPatterns(LOOT_KEYS)
	self.moneyPatterns = self:BuildPatterns({ "YOU_LOOT_MONEY", "LOOT_MONEY_SPLIT" })
	self.skillPatterns = self:BuildPatterns({ "SKILL_RANK_UP" })
	self.feedEntries = {}

	self:CreateFeed()

	ns.addon:RegisterSlash("cheapest", function()
		self:SlashCheapest()
	end)
end

function Loot:OnEnable()
	self:RegisterEvent("LOOT_READY")
	self:RegisterEvent("LOOT_OPENED")
	self:RegisterEvent("LOOT_CLOSED")
	self:RegisterEvent("UI_ERROR_MESSAGE")
	self:RegisterEvent("CHAT_MSG_LOOT")
	self:RegisterEvent("CHAT_MSG_MONEY")
	self:RegisterEvent("CHAT_MSG_SKILL")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")

	ns.Mover:Apply(self.feed)
	self:LayoutFeed()
	self:UpdateFeedVisibility()
end

function Loot:OnDisable()
	self.feed:Hide()
end

function Loot:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:LayoutFeed()
			self:UpdateFeedVisibility()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Loot:OnMediaChanged(_, mediatype, key)
	if mediatype == "font" and (key == nil or key == ns.Media:Resolve("font", self.db.profile.font)) then
		self:LayoutFeed()
	end
end

function Loot:CreateFeed()
	local frame = CreateFrame("Frame", addonName .. "LootFeed", UIParent)
	frame:SetSize(280, FEED_MAX * FEED_STEP + 8)
	frame:Hide()
	self.feed = frame

	self.feedLines = {}
	for i = 1, FEED_MAX do
		local line = frame:CreateFontString(nil, "OVERLAY")
		line:SetPoint("TOPLEFT", frame, "TOPLEFT", 4, -(i - 1) * FEED_STEP - 4)
		line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -(i - 1) * FEED_STEP - 4)
		line:SetJustifyH("LEFT")
		line:SetWordWrap(false)
		line:Hide()
		self.feedLines[i] = line
	end

	ns.Mover:Register(frame, "Loot feed", function()
		return self.db.profile.feedPosition
	end)
end

function Loot:LayoutFeed()
	for _, line in ipairs(self.feedLines) do
		ns.Media:SetFont(line, self.db.profile.font, self.db.profile.fontSize, "OUTLINE")
	end
	self:RenderFeed()
end

function Loot:UpdateFeedVisibility()
	if self.db.profile.lootFeed and #self.feedEntries > 0 then
		self.feed:Show()
		self.feed:SetScript("OnUpdate", function(_, elapsed)
			self:TickFeed(elapsed)
		end)
	else
		self.feed:SetScript("OnUpdate", nil)
		self.feed:Hide()
	end
end

function Loot:TickFeed()
	if #self.feedEntries == 0 then
		self:UpdateFeedVisibility()
		self:RenderFeed()
		return
	end
	local now = GetTime()
	for i = #self.feedEntries, 1, -1 do
		if now - self.feedEntries[i].at >= FEED_LIFE then
			table.remove(self.feedEntries, i)
		end
	end
	self:RenderFeed()
	if #self.feedEntries == 0 then
		self:UpdateFeedVisibility()
	end
end

function Loot:RenderFeed()
	local now = GetTime()
	for i, line in ipairs(self.feedLines) do
		local entry = self.feedEntries[i]
		if entry then
			local age = now - entry.at
			local alpha = math.max(0, 1 - age / FEED_LIFE)
			line:SetText(entry.text)
			line:SetTextColor(entry.color[1], entry.color[2], entry.color[3], alpha)
			line:Show()
		else
			line:Hide()
		end
	end
end

function Loot:FeedAdd(text, color)
	if not self.db.profile.lootFeed or type(text) ~= "string" or text == "" then
		return
	end
	table.insert(self.feedEntries, 1, { text = text, color = color or FEED_QUALITY[1], at = GetTime() })
	while #self.feedEntries > FEED_MAX do
		table.remove(self.feedEntries)
	end
	self:RenderFeed()
	self:UpdateFeedVisibility()
end

function Loot:BagsAreFull()
	if type(C_Container) ~= "table" or type(C_Container.GetContainerNumFreeSlots) ~= "function" then
		return false
	end
	for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
		local free, family = C_Container.GetContainerNumFreeSlots(bag)
		if (family == nil or family == 0) and type(free) == "number" and free > 0 then
			return false
		end
	end
	return true
end

function Loot:ReadBagItems()
	local out = {}
	if type(C_Container) ~= "table" or type(C_Container.GetContainerNumSlots) ~= "function" then
		return out
	end
	for bag = BACKPACK_CONTAINER, NUM_BAG_SLOTS do
		local _, family = C_Container.GetContainerNumFreeSlots(bag)
		if family == nil or family == 0 then
			local slots = C_Container.GetContainerNumSlots(bag) or 0
			for slot = 1, slots do
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if type(info) == "table" then
					local link = C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)
					local itemID = info.itemID or itemIDFromLink(link)
					local quality, sellPrice, classID, setID
					if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
						local itemInfo = { C_Item.GetItemInfo(info.hyperlink or link or itemID) }
						quality = itemInfo[3]
						sellPrice = itemInfo[11]
						classID = itemInfo[12]
						setID = itemInfo[16]
					end
					local instantClassID, subClassID
					if type(C_Item) == "table" and type(C_Item.GetItemInfoInstant) == "function" then
						instantClassID, subClassID = select(6, C_Item.GetItemInfoInstant(itemID or link))
					end
					out[#out + 1] = {
						bag = bag,
						slot = slot,
						itemID = itemID,
						link = info.hyperlink or link,
						count = info.stackCount or 1,
						locked = info.isLocked == true,
						sellPrice = sellPrice or 0,
						quality = quality or 1,
						classID = classID or instantClassID,
						subClassID = subClassID,
						setID = setID,
						isQuest = info.isQuestItem == true,
						isRecipe = classID == 9,
					}
				end
			end
		end
	end
	return out
end

function Loot:CheapestSuggestion()
	local profile = self.db.profile
	local item = L.CheapestItem(self:ReadBagItems(), {
		never = self.db.global.never,
		lowOnly = profile.bagsLowOnly == true,
	})
	if not item then
		return nil
	end
	item.value = (item.sellPrice or 0) * (item.count or 1)
	return item
end

function Loot:DestroyItem(item)
	if type(item) ~= "table" then
		return false, "missing item"
	end
	if InCombatLockdown() then
		return false, "in combat"
	end
	if type(C_Container) ~= "table" or type(C_Container.PickupContainerItem) ~= "function" then
		return false, "PickupContainerItem missing"
	end
	if type(DeleteCursorItem) ~= "function" then
		return false, "DeleteCursorItem missing"
	end
	local link = C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(item.bag, item.slot)
	if link ~= item.link then
		return false, "item changed"
	end
	cursorCleared()
	C_Container.PickupContainerItem(item.bag, item.slot)
	DeleteCursorItem()
	cursorCleared()
	return true
end

function Loot:ShowBagsFullPopup(trigger)
	if type(ns.Popup) ~= "table" or type(ns.Popup.Show) ~= "function" then
		return
	end
	local candidate = self:CheapestSuggestion()
	local message
	if candidate then
		message = string.format("Destroy %s (%s) to make room?", candidate.link or "item", moneyText(candidate.value))
	else
		message = "No suitable item found to destroy."
	end

	ns.Popup:Show("Loot:bagsFull", {
		title = "Bags full",
		text = message,
		trigger = trigger,
		item = candidate,
		buttons = {
			{
				text = "Destroy",
				enabled = candidate ~= nil,
				onClick = function()
					if candidate then
						local ok = self:DestroyItem(candidate)
						if ok and self.db.profile.quickLoot and type(LootSlot) == "function" then
							local n = GetNumLootItems and (GetNumLootItems() or 0) or 0
							for i = n, 1, -1 do
								LootSlot(i)
							end
						end
					end
				end,
			},
			{
				text = "Later",
				onClick = function() end,
			},
			{
				text = "Never",
				enabled = candidate ~= nil,
				onClick = function()
					if candidate and type(candidate.itemID) == "number" then
						self.db.global.never[candidate.itemID] = true
					end
				end,
			},
		},
	})
end

function Loot:SlashCheapest()
	local candidate = self:CheapestSuggestion()
	if candidate then
		ns.addon:Print(
			string.format("cheapest: %s (%s)", candidate.link or candidate.itemID, moneyText(candidate.value))
		)
	else
		ns.addon:Print("nothing to suggest")
	end
	self:ShowBagsFullPopup("slash")
end

function Loot:LOOT_OPENED()
	if not self.db.profile.quickLoot then
		return
	end
	if type(GetCVarBool) ~= "function" or type(IsModifiedClick) ~= "function" then
		return
	end
	local auto = GetCVarBool("autoLootDefault") == true
	local modified = IsModifiedClick("AUTOLOOTTOGGLE") == true
	if not L.QuickLootGate(auto, modified) then
		return
	end
	local now = GetTime()
	if L.GuardActive(self.failedAt, now) then
		return
	end
	local n = GetNumLootItems and (GetNumLootItems() or 0) or 0
	for i = n, 1, -1 do
		LootSlot(i)
	end
end

function Loot:LOOT_READY()
	if not self.db.profile.bagsFull then
		return
	end
	if self:BagsAreFull() then
		self:ShowBagsFullPopup("loot")
	end
end

function Loot:LOOT_CLOSED()
	self.failedAt = nil
end

function Loot:UI_ERROR_MESSAGE(_, a1, a2)
	if secret(a1) or secret(a2) then
		return
	end
	local message = type(a1) == "string" and a1 or a2
	if message == ERR_INV_FULL or message == ERR_LOOT_NO_SPACE then
		self.failedAt = GetTime()
	end
end

function Loot:CHAT_MSG_LOOT(_, message, ...)
	if secretArgs(message, ...) or type(message) ~= "string" then
		return
	end
	local link, count = L.ParseLoot(message, self.lootPatterns)
	if not link then
		return
	end
	local quality = 1
	if type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
		quality = select(3, C_Item.GetItemInfo(link)) or 1
	end
	if quality < (tonumber(self.db.profile.lootFeedQuality) or 1) then
		return
	end
	local c = feedColor(quality)
	local name = link:match("%[(.-)%]") or link
	local prefix = (count and count > 1) and ("+" .. count .. " ") or "+"
	self:FeedAdd(prefix .. name, c)
end

function Loot:CHAT_MSG_MONEY(_, message, ...)
	if not self.db.profile.lootFeedMoney then
		return
	end
	if secretArgs(message, ...) or type(message) ~= "string" then
		return
	end
	local amount
	for _, pattern in ipairs(self.moneyPatterns) do
		local value = message:match(pattern)
		if value then
			amount = value
			break
		end
	end
	if amount then
		self:FeedAdd("+" .. amount, { 1, 0.85, 0.3 })
	end
end

function Loot:CHAT_MSG_SKILL(_, message, ...)
	if not self.db.profile.lootFeedSkills then
		return
	end
	if secretArgs(message, ...) or type(message) ~= "string" then
		return
	end
	for _, pattern in ipairs(self.skillPatterns) do
		if message:match(pattern) then
			self:FeedAdd(message, { 0.6, 0.8, 1 })
			return
		end
	end
end

function Loot:GetTabOptions()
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
		name = "Loot",
		args = {
			enabled = { type = "toggle", order = 1, name = "Enabled", get = get("enabled"), set = set("enabled") },
			quickLoot = {
				type = "toggle",
				order = 2,
				name = "Quick loot",
				desc = "Take all loot immediately when auto-loot is active",
				get = get("quickLoot"),
				set = set("quickLoot"),
			},
			bagsFull = {
				type = "toggle",
				order = 3,
				name = "Bags full helper",
				get = get("bagsFull"),
				set = set("bagsFull"),
			},
			bagsLowOnly = {
				type = "toggle",
				order = 4,
				name = "Only suggest low quality",
				get = get("bagsLowOnly"),
				set = set("bagsLowOnly"),
			},
			cheapest = {
				type = "execute",
				order = 5,
				name = "Suggest cheapest now",
				func = function()
					module:SlashCheapest()
				end,
			},
			lootFeedHeader = { type = "header", order = 10, name = "Loot feed" },
			lootFeed = {
				type = "toggle",
				order = 11,
				name = "Show loot feed",
				get = get("lootFeed"),
				set = set("lootFeed"),
			},
			lootFeedQuality = {
				type = "range",
				order = 12,
				name = "Minimum quality",
				min = 0,
				max = 5,
				step = 1,
				get = get("lootFeedQuality"),
				set = set("lootFeedQuality"),
			},
			lootFeedMoney = {
				type = "toggle",
				order = 13,
				name = "Show money",
				get = get("lootFeedMoney"),
				set = set("lootFeedMoney"),
			},
			lootFeedSkills = {
				type = "toggle",
				order = 14,
				name = "Show skill gains",
				get = get("lootFeedSkills"),
				set = set("lootFeedSkills"),
			},
			font = {
				type = "select",
				order = 15,
				name = "Font",
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", module.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			fontSize = {
				type = "range",
				order = 16,
				name = "Font size",
				min = 8,
				max = 28,
				step = 1,
				get = get("fontSize"),
				set = set("fontSize"),
			},
		},
	}
end

function Loot:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					GetNumLootItems = GetNumLootItems,
					LootSlot = LootSlot,
					GetCVarBool = GetCVarBool,
					IsModifiedClick = IsModifiedClick,
					GetTime = GetTime,
					DeleteCursorItem = DeleteCursorItem,
					ClearCursor = ClearCursor,
					["C_Container.GetContainerNumFreeSlots"] = C_Container and C_Container.GetContainerNumFreeSlots,
					["C_Container.PickupContainerItem"] = C_Container and C_Container.PickupContainerItem,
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
		{
			name = "feed",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return "INFO", #self.feedEntries, self.db.profile.lootFeed, self.db.profile.lootFeedQuality
			end,
		},
	}
end
