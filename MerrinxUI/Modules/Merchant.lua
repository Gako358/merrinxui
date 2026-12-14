local addonName, ns = ...

local L = ns.MerchantLogic

local GetCoinTextureString = _G.GetCoinTextureString
local GetItemInfo = C_Item.GetItemInfo
local CanMerchantRepair = _G.CanMerchantRepair
local GetRepairAllCost = _G.GetRepairAllCost
local RepairAllItems = _G.RepairAllItems
local IsAltKeyDown = _G.IsAltKeyDown
local IsControlKeyDown = _G.IsControlKeyDown
local NUM_BAG_SLOTS = _G.NUM_BAG_SLOTS
local NUM_TOTAL_EQUIPPED_BAG_SLOTS = _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS

local Merchant = ns.addon:NewModule("Merchant", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		autoRepair = false,
		sellJunk = false,
		junkKey = "alt-right",
		baganator = true,
		disenchantTooltip = true,
	},
	char = {
		junk = {},
	},
}

local tooltipHooked = false
local baganatorRegistered = false

local hookedFrames = setmetatable({}, { __mode = "k" })
local hookedButtons = setmetatable({}, { __mode = "k" })

local function keyDown(fn)
	return type(fn) == "function" and fn() == true
end

local function parseItemID(link)
	if issecretvalue(link) or type(link) ~= "string" then
		return nil
	end
	return tonumber(link:match("item:(%d+)"))
end

local function itemSellPrice(itemID, link)
	local _, _, _, _, _, _, _, _, _, _, price = GetItemInfo(itemID or link)
	if type(price) == "number" and price > 0 then
		return price
	end
	return 0
end

local function auctionatorGetter()
	local auctionator = _G.Auctionator
	local api = type(auctionator) == "table" and auctionator.API
	local v1 = type(api) == "table" and api.v1
	local getPrice = type(v1) == "table" and v1.GetAuctionPriceByItemID
	if type(getPrice) ~= "function" then
		return nil
	end
	return getPrice
end

local function auctionatorPrice(itemID)
	local auctionator = _G.Auctionator
	local api = type(auctionator) == "table" and auctionator.API
	local v1 = type(api) == "table" and api.v1
	local getPrice = type(v1) == "table" and v1.GetAuctionPriceByItemID
	if type(getPrice) ~= "function" then
		return nil
	end

	local ok, price = pcall(getPrice, addonName, itemID)
	if not ok then
		ok, price = pcall(getPrice, itemID)
	end
	if not ok then
		return nil
	end
	if issecretvalue(price) then
		return nil
	end
	if type(price) == "table" then
		if not issecretvalue(price.price) and type(price.price) == "number" then
			return price.price
		end
		if not issecretvalue(price.value) and type(price.value) == "number" then
			return price.value
		end
		return nil
	end
	if type(price) == "number" then
		return price
	end
	return nil
end

local function auctioneerPrice(itemID)
	local fn = L.MarketPriceFn(_G.MerrinxUI_AuctioneerAPI)
	if type(fn) ~= "function" then
		return nil
	end

	local ok, price = pcall(fn, itemID)
	if not ok or issecretvalue(price) or type(price) ~= "number" or price <= 0 then
		return nil
	end
	return price
end

local function readBagItem(bag, slot)
	if type(C_Container) ~= "table" or type(C_Container.GetContainerItemInfo) ~= "function" then
		return nil
	end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if type(info) ~= "table" then
		return nil
	end

	local link = info.hyperlink
	local itemID = info.itemID or parseItemID(link)
	if itemID == nil then
		return nil
	end

	return {
		bag = bag,
		slot = slot,
		link = link,
		itemID = itemID,
		quality = info.quality,
		sellPrice = itemSellPrice(itemID, link),
		count = info.stackCount or 1,
		locked = info.isLocked == true,
		hasNoValue = info.hasNoValue == true,
	}
end

function Merchant:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Merchant", defaults)
	self:SetEnabledState(self.db.profile.enabled)
end

function Merchant:OnEnable()
	self:RegisterEvent("MERCHANT_SHOW")
	self:RegisterEvent("MERCHANT_CLOSED")
	self:RegisterEvent("BAG_UPDATE_DELAYED", "HookBagButtons")
	self:HookBagButtons()
	self:EnsureTooltipHook()
	self:EnsureBaganator()
end

function Merchant:OnDisable()
	self:StopSelling()
end

function Merchant:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:HookBagButtons()
			self:EnsureTooltipHook()
			self:EnsureBaganator()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Merchant:PriceOf(itemID)
	return L.FirstPrice({ auctioneerPrice, auctionatorPrice }, itemID)
end

function Merchant:DisenchantValue(itemID)
	if issecretvalue(itemID) or type(itemID) ~= "number" then
		return nil
	end
	if self.db.profile.disenchantTooltip ~= true then
		return nil
	end
	if type(ns.DisenchantData) ~= "table" then
		return nil
	end

	local _, _, quality, itemLevel = GetItemInfo(itemID)
	if
		issecretvalue(quality)
		or issecretvalue(itemLevel)
		or type(quality) ~= "number"
		or quality < 2
		or quality > 4
		or type(itemLevel) ~= "number"
	then
		return nil
	end

	local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
	if issecretvalue(classID) or (classID ~= 2 and classID ~= 4) then
		return nil
	end

	local outcomes = L.DisenchantOutcomes(ns.DisenchantData, quality, itemLevel, classID == 2)
	if not outcomes then
		return nil
	end
	return L.ExpectedValue(outcomes, function(id)
		return self:PriceOf(id)
	end)
end

function Merchant:OnTooltip(tooltip, data)
	if issecretvalue(tooltip) or issecretvalue(data) then
		return
	end
	if self.db.profile.disenchantTooltip ~= true then
		return
	end
	if type(GetCoinTextureString) ~= "function" then
		return
	end
	if L.MarketPriceFn(_G.MerrinxUI_AuctioneerAPI) == nil and auctionatorGetter() == nil then
		return
	end

	local itemID = type(data) == "table" and data.id
	if issecretvalue(itemID) then
		return
	end
	if type(itemID) ~= "number" and tooltip and tooltip.GetItem then
		local ok, _, link = pcall(tooltip.GetItem, tooltip)
		if ok then
			if issecretvalue(link) then
				return
			end
			itemID = parseItemID(link)
		end
	end
	if issecretvalue(itemID) or type(itemID) ~= "number" then
		return
	end

	local value = self:DisenchantValue(itemID)
	if issecretvalue(value) or type(value) ~= "number" then
		return
	end

	tooltip:AddLine("Disenchant: ~" .. GetCoinTextureString(value), 1, 0.82, 0)
	tooltip:Show()
end

function Merchant:EnsureTooltipHook()
	if tooltipHooked then
		return
	end
	if
		type(TooltipDataProcessor) ~= "table"
		or type(TooltipDataProcessor.AddTooltipPostCall) ~= "function"
		or type(Enum) ~= "table"
		or type(Enum.TooltipDataType) ~= "table"
		or Enum.TooltipDataType.Item == nil
	then
		return
	end

	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
		self:OnTooltip(tooltip, data)
	end)
	tooltipHooked = true
end

function Merchant:EnsureBaganator()
	if self.db.profile.baganator ~= true or baganatorRegistered then
		return
	end
	local baganator = _G.Baganator
	local api = type(baganator) == "table" and baganator.API
	if type(api) ~= "table" or type(api.RegisterJunkPlugin) ~= "function" then
		return
	end

	local ok = pcall(api.RegisterJunkPlugin, "MerrinxUI", "merrinxui_junk", function(_, _, itemID, link)
		if self.db.profile.baganator ~= true then
			return false
		end
		local item = {
			itemID = itemID or parseItemID(link),
			quality = select(3, GetItemInfo(itemID or link)),
			sellPrice = itemSellPrice(itemID, link),
		}
		return L.IsJunk(item, self.db.char.junk)
	end)
	if ok then
		baganatorRegistered = true
	end
end

function Merchant:NotifyJunkChanged()
	local baganator = _G.Baganator
	local api = type(baganator) == "table" and baganator.API
	if
		self.db.profile.baganator == true
		and type(api) == "table"
		and type(api.RequestItemButtonsRefresh) == "function"
	then
		pcall(api.RequestItemButtonsRefresh)
	end
end

function Merchant:ToggleJunkItem(item)
	local added, reason = L.ToggleJunk(self.db.char.junk, item)
	if reason == "grey" then
		ns.addon:Print("Grey items are always sold as junk.")
		return
	end

	if added then
		ns.addon:Print(string.format("Added item %d to junk list", item.itemID))
	else
		ns.addon:Print(string.format("Removed item %d from junk list", item.itemID))
	end
	self:NotifyJunkChanged()
end

function Merchant:OnBagButtonClick(button, mouseButton)
	if self.db.profile.sellJunk ~= true then
		return
	end
	if
		not L.MatchesJunkKey(
			self.db.profile.junkKey,
			mouseButton,
			keyDown(IsAltKeyDown),
			keyDown(IsControlKeyDown),
			keyDown(IsShiftKeyDown)
		)
	then
		return
	end

	local bag = button.GetBagID and button:GetBagID()
	local slot = button:GetID()
	if type(bag) ~= "number" or type(slot) ~= "number" then
		return
	end

	local item = readBagItem(bag, slot)
	if item == nil then
		return
	end

	self:ToggleJunkItem(item)
end

function Merchant:HookBagButton(button)
	if type(button) ~= "table" or hookedButtons[button] then
		return
	end
	if button.IsProtected and button:IsProtected() then
		return
	end
	if type(button.HookScript) ~= "function" then
		return
	end

	hookedButtons[button] = true
	button:HookScript("OnClick", function(btn, mouseButton)
		self:OnBagButtonClick(btn, mouseButton)
	end)
end

function Merchant:HookFrame(frame)
	if type(frame) ~= "table" then
		return
	end
	for _, button in frame:EnumerateValidItems() do
		self:HookBagButton(button)
	end
	if hookedFrames[frame] then
		return
	end
	hookedFrames[frame] = true
	hooksecurefunc(frame, "UpdateItems", function(updated)
		self:HookFrame(updated)
	end)
end

function Merchant:HookBagButtons()
	if type(ContainerFrameUtil_EnumerateContainerFrames) == "function" then
		for _, frame in ContainerFrameUtil_EnumerateContainerFrames() do
			self:HookFrame(frame)
		end
	end
	if type(ContainerFrameCombinedBags) == "table" then
		self:HookFrame(ContainerFrameCombinedBags)
	end
end

function Merchant:StopSelling()
	if self.sellTicker then
		self.sellTicker:Cancel()
		self.sellTicker = nil
	end
	self.sellQueue = nil
end

function Merchant:CollectSellQueue()
	local queue = {}
	local maxBag = math.max(tonumber(NUM_BAG_SLOTS) or 4, tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or 0)
	for bag = 0, maxBag do
		local slots = C_Container.GetContainerNumSlots(bag)
		for slot = 1, slots do
			local item = readBagItem(bag, slot)
			if item and not item.locked and not item.hasNoValue and item.link and L.IsJunk(item, self.db.char.junk) then
				queue[#queue + 1] = { bag = bag, slot = slot, link = item.link, sellPrice = item.sellPrice }
			end
		end
	end
	return queue
end

function Merchant:StartSelling()
	self:StopSelling()
	if self.db.profile.sellJunk ~= true or keyDown(IsShiftKeyDown) then
		return
	end
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
		return
	end
	if type(C_Container) ~= "table" or type(C_Container.UseContainerItem) ~= "function" then
		return
	end

	local queue = self:CollectSellQueue()
	if #queue == 0 then
		return
	end

	self.sellQueue = queue
	self.sellCount = 0
	self.sellCopper = 0
	self.sellIndex = 0

	local function finish()
		local summary = L.SellSummary(self.sellCount, self.sellCopper, GetCoinTextureString)
		self:StopSelling()
		if summary then
			ns.addon:Print(summary)
		end
	end

	self.sellTicker = C_Timer.NewTicker(0.15, function()
		local merchantFrame = _G.MerchantFrame
		if
			not (type(merchantFrame) == "table" and merchantFrame:IsShown())
			or self.db.profile.sellJunk ~= true
			or keyDown(IsShiftKeyDown)
		then
			finish()
			return
		end

		self.sellIndex = self.sellIndex + 1
		local entry = self.sellQueue[self.sellIndex]
		if entry == nil then
			finish()
			return
		end

		local item = readBagItem(entry.bag, entry.slot)
		if
			item
			and item.link == entry.link
			and not item.locked
			and not item.hasNoValue
			and L.IsJunk(item, self.db.char.junk)
		then
			C_Container.UseContainerItem(entry.bag, entry.slot)
			self.sellCount = self.sellCount + 1
			self.sellCopper = self.sellCopper + (entry.sellPrice or 0) * (item.count or 1)
		end

		if self.sellIndex >= #self.sellQueue then
			finish()
		end
	end)
end

function Merchant:RunRepair()
	if self.db.profile.autoRepair ~= true then
		return
	end
	if
		type(CanMerchantRepair) ~= "function"
		or type(GetRepairAllCost) ~= "function"
		or type(RepairAllItems) ~= "function"
	then
		return
	end

	local canRepair = CanMerchantRepair() == true
	local cost, canUse = GetRepairAllCost()
	local decision = L.RepairDecision(canRepair and canUse == true, cost or 0, GetMoney and GetMoney() or 0)
	if decision == "repair" then
		RepairAllItems()
		ns.addon:Print("Repaired for " .. GetCoinTextureString(cost or 0))
	elseif decision == "poor" then
		ns.addon:Print("Not enough money to repair (" .. GetCoinTextureString(cost or 0) .. ")")
	end
end

function Merchant:MERCHANT_SHOW()
	if keyDown(IsShiftKeyDown) then
		return
	end
	self:RunRepair()
	self:StartSelling()
end

function Merchant:MERCHANT_CLOSED()
	self:StopSelling()
end

function Merchant:GetTabOptions()
	local m = self
	local function get(key)
		return function()
			return m.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			m.db.profile[key] = value
			m:Refresh()
		end
	end

	return {
		type = "group",
		name = "Merchant",
		args = {
			enabled = { type = "toggle", name = "Enabled", order = 1, get = get("enabled"), set = set("enabled") },
			autoRepair = {
				type = "toggle",
				name = "Auto repair",
				order = 2,
				get = get("autoRepair"),
				set = set("autoRepair"),
			},
			sellJunk = {
				type = "toggle",
				name = "Sell junk",
				order = 3,
				get = get("sellJunk"),
				set = set("sellJunk"),
			},
			junkKey = {
				type = "select",
				name = "Junk key",
				order = 4,
				values = {
					["alt-right"] = "Alt + right-click",
					["ctrl-right"] = "Ctrl + right-click",
					["alt-left"] = "Alt + left-click",
					["ctrl-alt-right"] = "Ctrl + Alt + right-click",
					["shift-alt-right"] = "Shift + Alt + right-click",
				},
				get = get("junkKey"),
				set = set("junkKey"),
			},
			baganator = {
				type = "toggle",
				name = "Baganator plugin",
				order = 5,
				get = get("baganator"),
				set = set("baganator"),
			},
			disenchantTooltip = {
				type = "toggle",
				name = "Disenchant tooltip",
				order = 6,
				get = get("disenchantTooltip"),
				set = set("disenchantTooltip"),
			},
		},
	}
end

function Merchant:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					CanMerchantRepair = CanMerchantRepair,
					GetRepairAllCost = GetRepairAllCost,
					RepairAllItems = RepairAllItems,
					GetCoinTextureString = GetCoinTextureString,
					["C_Container.GetContainerItemInfo"] = C_Container and C_Container.GetContainerItemInfo,
					["C_Container.UseContainerItem"] = C_Container and C_Container.UseContainerItem,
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
			name = "junk-count",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local n = 0
				for _ in pairs(self.db.char.junk) do
					n = n + 1
				end
				return "INFO", n, self.db.profile.sellJunk == true
			end,
		},
		{
			name = "price-sources",
			run = function()
				return "INFO", L.MarketPriceFn(_G.MerrinxUI_AuctioneerAPI) ~= nil, auctionatorGetter() ~= nil
			end,
		},
	}
end
