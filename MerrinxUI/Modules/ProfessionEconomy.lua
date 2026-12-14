local addonName, ns = ...

local L = ns.ProfessionPriceLogic

local Economy = {}
ns.ProfessionEconomy = Economy

local MAX_PANEL_ROWS = 8
local ROW_HEIGHT = 14
local ANALYZE_CACHE_SECONDS = 20
local PROFIT_CACHE_SECONDS = 30
local PRODUCER_REBUILD_SECONDS = 2

local WHITE = { 1, 1, 1 }
local GOLD = { 1, 0.82, 0 }
local GRAY = { 0.6, 0.6, 0.6 }
local GREEN = { 0.25, 0.75, 0.25 }
local RED = { 1, 0.25, 0.25 }

local owner
local panel
local twoColumns = false
local lastShown
local hooksInstalled = false
local analyzeCache = {}
local profitCache = {}
local craftIndex, craftIndexAt = {}, -1

local function now()
	return type(GetTime) == "function" and GetTime() or 0
end

local function vendorBuyPrice(itemID)
	local global = owner ~= nil and owner.db and owner.db.global
	local vendorBuy = type(global) == "table" and global.vendorBuy
	local stored = type(vendorBuy) == "table" and vendorBuy[itemID]
	if type(stored) == "number" then
		return stored
	end
	return L.VENDOR_SEED[itemID]
end

local function vendorSellPrice(itemID)
	if type(C_Item) ~= "table" or type(C_Item.GetItemInfo) ~= "function" then
		return nil
	end
	local ok, sell = pcall(function()
		return select(11, C_Item.GetItemInfo(itemID))
	end)
	if not ok or issecretvalue(sell) or type(sell) ~= "number" or sell <= 0 then
		return nil
	end
	return sell
end

local function collectLearnedRecords()
	local records = {}
	if owner == nil then
		return records
	end
	local snapshots = owner:Snapshots()
	if type(snapshots) ~= "table" then
		return records
	end
	for _, snapshot in pairs(snapshots) do
		local list = type(snapshot) == "table" and snapshot.recipes
		if type(list) == "table" then
			for _, record in ipairs(list) do
				records[#records + 1] = record
			end
		end
	end
	return records
end

local function rebuildCraftIndex()
	local t = now()
	if craftIndexAt >= 0 and t - craftIndexAt < PRODUCER_REBUILD_SECONDS then
		return
	end
	craftIndexAt = t
	craftIndex = L.CraftProducers(collectLearnedRecords())
end

local function producersFor(itemID)
	rebuildCraftIndex()
	local list = {}
	for _, producer in ipairs(L.ConversionsFor(itemID) or {}) do
		list[#list + 1] = producer
	end
	for _, producer in ipairs(craftIndex[itemID] or {}) do
		list[#list + 1] = producer
	end
	return list
end

local function buildCtx()
	return {
		buy = function(itemID)
			local ah = owner ~= nil and owner:PriceOf(itemID) or nil
			return L.BuyPrice(ah, vendorBuyPrice(itemID))
		end,
		sell = function(itemID)
			local ah = owner ~= nil and owner:PriceOf(itemID) or nil
			return L.SellValue(ah, vendorSellPrice(itemID))
		end,
		producers = producersFor,
	}
end

local function readMerchantItem(index)
	if type(C_MerchantFrame) == "table" and type(C_MerchantFrame.GetItemInfo) == "function" then
		local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
		if ok and type(info) == "table" then
			local price, stackCount, numAvailable, hasExtendedCost =
				info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
			if
				not issecretvalue(price)
				and not issecretvalue(stackCount)
				and not issecretvalue(numAvailable)
				and not issecretvalue(hasExtendedCost)
			then
				return price, stackCount, numAvailable, hasExtendedCost
			end
			return nil
		end
	end
	if type(GetMerchantItemInfo) == "function" then
		local ok, _, _, price, quantity, numAvailable, _, _, extendedCost = pcall(GetMerchantItemInfo, index)
		if
			ok
			and not issecretvalue(price)
			and not issecretvalue(quantity)
			and not issecretvalue(numAvailable)
			and not issecretvalue(extendedCost)
		then
			return price, quantity, numAvailable, extendedCost
		end
	end
	return nil
end

local function scanMerchant()
	if owner == nil then
		return
	end
	local global = owner.db and owner.db.global
	if type(global) ~= "table" or type(global.vendorBuy) ~= "table" then
		return
	end
	if type(GetMerchantNumItems) ~= "function" or type(GetMerchantItemLink) ~= "function" then
		return
	end
	local n = GetMerchantNumItems()
	if issecretvalue(n) or type(n) ~= "number" then
		return
	end
	for i = 1, n do
		local link = GetMerchantItemLink(i)
		if not issecretvalue(link) and type(link) == "string" then
			local itemID = tonumber(link:match("item:(%d+)"))
			local price, quantity, numAvailable, extended = readMerchantItem(i)
			local unit = itemID ~= nil and L.VendorUnitPrice(price, quantity, numAvailable, extended) or nil
			if unit ~= nil then
				global.vendorBuy[itemID] = unit
			end
		end
	end
end

local function basicReagentSlot(slot)
	if type(slot) ~= "table" then
		return false
	end
	local quantity = slot.quantityRequired
	if issecretvalue(quantity) or type(quantity) ~= "number" or quantity <= 0 then
		return false
	end
	local basic = type(Enum) == "table" and type(Enum.CraftingReagentType) == "table" and Enum.CraftingReagentType.Basic
	local reagentType = slot.reagentType
	if basic ~= nil and reagentType ~= nil then
		return reagentType == basic
	end
	return slot.required ~= false
end

local function slotChoices(slot)
	local choices = {}
	local reagents = type(slot) == "table" and slot.reagents or nil
	if type(reagents) ~= "table" then
		return choices
	end
	for _, reagent in ipairs(reagents) do
		local itemID = type(reagent) == "table" and reagent.itemID or nil
		if not issecretvalue(itemID) and tonumber(itemID) then
			choices[#choices + 1] = tonumber(itemID)
		end
	end
	return choices
end

local function slotSchematic(slot)
	if type(slot) ~= "table" or type(slot.GetReagentSlotSchematic) ~= "function" then
		return nil
	end
	local ok, schematic = pcall(slot.GetReagentSlotSchematic, slot)
	if ok and type(schematic) == "table" then
		return schematic
	end
	return nil
end

local function forEachReagentSlot(form, fn)
	local groups = type(form) == "table" and form.reagentSlots or nil
	if type(groups) ~= "table" then
		return 0
	end
	local count = 0
	for _, list in pairs(groups) do
		if type(list) == "table" then
			for _, slot in ipairs(list) do
				local schematic = slotSchematic(slot)
				if schematic ~= nil and basicReagentSlot(schematic) then
					count = count + 1
					fn(slot, schematic)
				end
			end
		end
	end
	return count
end

local function readSchematic(recipeID)
	if type(C_TradeSkillUI) ~= "table" or type(C_TradeSkillUI.GetRecipeSchematic) ~= "function" then
		return nil
	end
	local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" then
		return nil
	end
	local reagents = {}
	local slots = schematic.reagentSlotSchematics
	if type(slots) == "table" then
		for _, slot in ipairs(slots) do
			if basicReagentSlot(slot) then
				local choices = slotChoices(slot)
				if #choices > 0 then
					reagents[#reagents + 1] = { choices = choices, qty = tonumber(slot.quantityRequired) }
				end
			end
		end
	end
	local output = tonumber(schematic.outputItemID)
	if output ~= nil and output <= 0 then
		output = nil
	end
	local made = tonumber(schematic.quantityMin)
	if made == nil or made < 1 then
		made = 1
	end
	return { reagents = reagents, output = output, made = made }
end

local function deValueOf(itemID)
	local de = ns.ProfessionDisenchant
	if type(de) ~= "table" or type(de.Estimate) ~= "function" then
		return nil
	end
	local ok, estimate = pcall(de.Estimate, de, itemID)
	if not ok or type(estimate) ~= "table" then
		return nil
	end
	local gross = estimate.grossDE
	if issecretvalue(gross) or type(gross) ~= "number" then
		return nil
	end
	return gross
end

local function slotPriceLabel(slot)
	if slot.MerrinxUIPrice == nil then
		local label = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		label:SetJustifyH("LEFT")
		slot.MerrinxUIPrice = label

		local compare = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		compare:SetJustifyH("LEFT")
		compare:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
		slot.MerrinxUICompare = compare
	end
	return slot.MerrinxUIPrice, slot.MerrinxUICompare
end

local function placePriceLabel(slot, twoLines)
	local label, compare = slot.MerrinxUIPrice, slot.MerrinxUICompare
	label:ClearAllPoints()
	label:SetPoint("LEFT", slot.Button or slot, "LEFT", 190, twoLines and 7 or 0)
	if compare ~= nil then
		compare:ClearAllPoints()
		compare:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -2)
	end
end

local function detectColumns(form)
	local low, high
	forEachReagentSlot(form, function(slot)
		local button = slot.Button or slot
		local x = type(button.GetLeft) == "function" and tonumber(button:GetLeft()) or nil
		if x ~= nil then
			low = (low == nil or x < low) and x or low
			high = (high == nil or x > high) and x or high
		end
	end)
	return low ~= nil and high ~= nil and high - low > 80
end

-- detectColumns can measure the layout before Blizzard finishes positioning
-- the slots; re-check once more shortly after and redo the placement if the
-- column count it found a moment ago turns out to have been wrong.
local function replaceLater(form)
	if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
		return
	end
	local was = twoColumns
	local recipeID = lastShown ~= nil and lastShown[2] or nil
	C_Timer.After(0.05, function()
		if detectColumns(form) == was then
			return
		end
		if lastShown ~= nil and lastShown[1] == form and lastShown[2] == recipeID and Economy:Available() then
			Economy:ShowRecipe(form, recipeID)
		end
	end)
end

-- When the game lays reagents out in two columns there is no room beside
-- (or under) each one for a price; they move into the panel instead.
local function showSlotPrices(form, info)
	twoColumns = detectColumns(form)
	replaceLater(form)
	if twoColumns then
		forEachReagentSlot(form, function(slot)
			if slot.MerrinxUIPrice ~= nil then
				slot.MerrinxUIPrice:SetText("")
			end
			if slot.MerrinxUICompare ~= nil then
				slot.MerrinxUICompare:SetText("")
			end
		end)
		return 0
	end
	return forEachReagentSlot(form, function(slot, schematic)
		local label, compare = slotPriceLabel(slot)
		local row
		for _, itemID in ipairs(slotChoices(schematic)) do
			row = row or info.byItem[itemID]
		end
		compare:SetText("")
		if row == nil then
			placePriceLabel(slot, false)
			label:SetText("")
			return
		end
		if row.plan ~= nil then
			local how = row.how
			label:SetText(owner:Money(row.plan.cost) .. (how ~= nil and ("  |cff999999" .. how .. "|r") or ""))
			label:SetTextColor(WHITE[1], WHITE[2], WHITE[3])
			local direct = row.direct
			local showCompare = how ~= nil and how ~= "vendor" and direct ~= nil and direct.cost > row.plan.cost
			if showCompare then
				local source = direct.steps[1] ~= nil and direct.steps[1].source == "Vendor" and "vendor" or "AH"
				compare:SetText(owner:Money(direct.cost) .. "  " .. source)
			end
			placePriceLabel(slot, showCompare)
		else
			placePriceLabel(slot, false)
			label:SetText("No price")
			label:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
		end
	end)
end

local function clearSlotPrices(form)
	forEachReagentSlot(form, function(slot)
		if slot.MerrinxUIPrice ~= nil then
			slot.MerrinxUIPrice:SetText("")
		end
		if slot.MerrinxUICompare ~= nil then
			slot.MerrinxUICompare:SetText("")
		end
	end)
end

local function newText(parent, font)
	local text = parent:CreateFontString(nil, "OVERLAY", font)
	text:SetJustifyH("LEFT")
	return text
end

local function createPanel(form)
	local frame = CreateFrame("Frame", nil, form)
	frame:SetSize(260, 10)
	frame.rows = {}
	for i = 1, MAX_PANEL_ROWS do
		local label = newText(frame, "GameFontNormalSmall")
		local value = newText(frame, "GameFontHighlightSmall")
		value:SetJustifyH("RIGHT")
		frame.rows[i] = { label = label, value = value }
	end
	return frame
end

local function setRows(list)
	local y = 0
	for i, row in ipairs(panel.rows) do
		local entry = list[i]
		row.label:ClearAllPoints()
		row.value:ClearAllPoints()
		if entry ~= nil then
			y = y + (entry.gap or 0)
			row.label:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -y)
			row.value:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, -y)
			row.label:SetText(entry.label)
			row.value:SetText(entry.value or "")
			local labelColor = entry.labelColor or GOLD
			local valueColor = entry.color or WHITE
			row.label:SetTextColor(labelColor[1], labelColor[2], labelColor[3])
			row.value:SetTextColor(valueColor[1], valueColor[2], valueColor[3])
			y = y + ROW_HEIGHT
		else
			row.label:SetText("")
			row.value:SetText("")
		end
	end
	panel:SetHeight(math.max(10, y))
end

local function placePanel(form)
	panel:ClearAllPoints()
	local anchor = type(form) == "table" and form.Reagents or nil
	if anchor ~= nil then
		panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	else
		panel:SetPoint("TOPLEFT", form, "TOPLEFT", 24, -230)
	end
	local left = anchor ~= nil and type(anchor.GetLeft) == "function" and anchor:GetLeft() or nil
	local right = type(form.GetRight) == "function" and form:GetRight() or nil
	local width = (left ~= nil and right ~= nil) and (right - left - 20) or 360
	panel:SetWidth(math.max(220, math.min(width, 260)))
end

local function recipeFromElement(elementData)
	if type(elementData) ~= "table" then
		return nil
	end
	local data = elementData
	if type(elementData.GetData) == "function" then
		local ok, value = pcall(elementData.GetData, elementData)
		if ok then
			data = value
		end
	end
	local info = type(data) == "table" and data.recipeInfo or nil
	local recipeID = type(info) == "table" and info.recipeID or nil
	if issecretvalue(recipeID) or type(recipeID) ~= "number" then
		return nil
	end
	return recipeID
end

local function tagFrame(frame, elementData)
	if type(frame) ~= "table" or type(frame.CreateFontString) ~= "function" then
		return
	end
	if frame.MerrinxUIProfit == nil then
		local tag = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		tag:SetPoint("RIGHT", frame, "RIGHT", -6, 0)
		tag:SetJustifyH("RIGHT")
		frame.MerrinxUIProfit = tag
	end
	local tag = frame.MerrinxUIProfit
	tag:SetText("")
	if not Economy:Available() or owner:Feature("profitTags") ~= true then
		return
	end
	local data = elementData
	if data == nil and type(frame.GetElementData) == "function" then
		local ok, value = pcall(frame.GetElementData, frame)
		if ok then
			data = value
		end
	end
	local recipeID = recipeFromElement(data)
	if recipeID == nil then
		return
	end
	local info = Economy:AnalyzeRecipe(recipeID)
	if info == nil or info.profit == nil then
		return
	end
	tag:SetText(L.ShortTag(info.profit))
	local color = info.profit >= 0 and GREEN or RED
	tag:SetTextColor(color[1], color[2], color[3])
end

local function onListFrame(...)
	if owner == nil then
		return
	end
	local frame, data
	for i = 1, select("#", ...) do
		local value = select(i, ...)
		if type(value) == "table" then
			if
				frame == nil
				and type(value.CreateFontString) == "function"
				and type(value.GetObjectType) == "function"
			then
				frame = value
			elseif frame ~= nil and data == nil then
				data = value
			end
		end
	end
	if frame ~= nil then
		pcall(tagFrame, frame, data)
	end
end

local function refreshVisibleTags(scrollBox)
	if type(scrollBox) ~= "table" or type(scrollBox.ForEachFrame) ~= "function" then
		return
	end
	scrollBox:ForEachFrame(function(frame, elementData)
		pcall(tagFrame, frame, elementData)
	end)
end

local function currentForm()
	local frame = _G.ProfessionsFrame
	local page = type(frame) == "table" and frame.CraftingPage or nil
	local form = type(page) == "table" and page.SchematicForm or nil
	if type(form) ~= "table" then
		return nil, nil
	end
	return form, page
end

local function currentRecipeID(form)
	if type(form) ~= "table" or type(form.GetRecipeInfo) ~= "function" then
		return nil
	end
	local ok, info = pcall(form.GetRecipeInfo, form)
	if ok and type(info) == "table" then
		return info.recipeID
	end
	return nil
end

function Economy:Available()
	return owner ~= nil and owner:Feature("prices") == true and owner:HasPrices() == true
end

function Economy:ItemPrice(itemID)
	if not self:Available() then
		return nil
	end
	return owner:PriceOf(itemID)
end

function Economy:ReagentPlan(itemID, amount)
	itemID = tonumber(itemID)
	amount = tonumber(amount) or 1
	if itemID == nil or not self:Available() then
		return nil
	end
	return L.Cost(buildCtx(), itemID, amount)
end

function Economy:RecordCost(record)
	if not self:Available() then
		return nil
	end
	if type(record) ~= "table" or type(record.reagents) ~= "table" or #record.reagents == 0 then
		return nil
	end
	local ctx = buildCtx()
	local total = 0
	for _, reagent in ipairs(record.reagents) do
		local plan = L.Cost(ctx, reagent.itemID, reagent.amount)
		if plan == nil then
			return nil
		end
		total = total + plan.cost
	end
	return total
end

function Economy:RecordProfit(record)
	if not self:Available() then
		return nil
	end
	if type(record) ~= "table" or type(record.output) ~= "table" then
		return nil
	end
	local id = record.id
	local t = now()
	if id ~= nil then
		local cached = profitCache[id]
		if cached ~= nil and t - cached.at < PROFIT_CACHE_SECONDS then
			return cached.value
		end
	end
	local cost = self:RecordCost(record)
	local made = tonumber(record.output.min) or 1
	local ah = owner:PriceOf(record.output.itemID)
	local vendorSell = vendorSellPrice(record.output.itemID)
	local value = L.RecordProfit(cost, made, ah, vendorSell)
	if id ~= nil then
		profitCache[id] = { at = t, value = value }
	end
	return value
end

function Economy:AnalyzeRecipe(recipeID)
	recipeID = tonumber(recipeID)
	if recipeID == nil or not self:Available() then
		return nil
	end
	local cached = analyzeCache[recipeID]
	if cached ~= nil and now() - cached.at < ANALYZE_CACHE_SECONDS then
		return cached.result
	end
	local schematic = readSchematic(recipeID)
	if schematic == nil then
		return nil
	end
	local values = {
		ah = function(itemID)
			return owner:PriceOf(itemID)
		end,
		vendorSell = vendorSellPrice,
		de = deValueOf,
	}
	local result = L.Analyze(buildCtx(), schematic, values)
	analyzeCache[recipeID] = { at = now(), result = result }
	return result
end

function Economy:RouteLabel(plan)
	if type(plan) ~= "table" or owner == nil then
		return nil
	end
	return L.RouteLabel(plan, function(itemID)
		return owner:ItemName(itemID)
	end)
end

function Economy:Invalidate()
	analyzeCache = {}
	profitCache = {}
	craftIndexAt = -1
end

function Economy:ShowRecipe(form, recipeID)
	if type(form) ~= "table" then
		return
	end
	if panel == nil then
		panel = createPanel(form)
	end
	if not self:Available() then
		panel:Hide()
		clearSlotPrices(form)
		return
	end
	local info = self:AnalyzeRecipe(recipeID)
	if info == nil then
		panel:Hide()
		clearSlotPrices(form)
		return
	end

	lastShown = { form, recipeID }
	local isEnchant = info.output == nil
	local shownOnSlots = showSlotPrices(form, info) > 0
	if isEnchant and shownOnSlots then
		panel:Hide()
		return
	end
	placePanel(form)

	local list = {}
	if not shownOnSlots then
		for _, row in ipairs(info.reagents) do
			local how = row.plan ~= nil and row.how or nil
			local name = owner:ItemName(row.itemID)
			list[#list + 1] = {
				label = string.format("%dx %s", row.qty, name),
				value = row.plan ~= nil
						and (owner:Money(row.plan.cost) .. (how ~= nil and ("  |cff999999" .. how .. "|r") or ""))
					or "No price",
				labelColor = WHITE,
			}
		end
	end
	if info.missing > 0 then
		list[#list + 1] = { label = "Cost", value = info.missing .. " price(s) missing", color = GRAY }
	else
		list[#list + 1] = { label = "Cost", value = owner:Money(info.cost) }
	end
	if info.output ~= nil then
		local function way(key, label, value)
			if value == nil then
				return
			end
			local color = info.bestWay == key and GREEN or WHITE
			list[#list + 1] = { label = label, value = owner:Money(value), color = color }
		end
		way("ah", "Sell on AH", info.ahValue)
		way("vendor", "Sell to vendor", info.vendorValue)
		way("de", "Disenchant", info.deValue)
		if info.profit ~= nil then
			list[#list + 1] = {
				label = "Profit",
				value = (info.profit >= 0 and "+" or "") .. owner:Money(info.profit),
				color = info.profit >= 0 and GREEN or RED,
				gap = 4,
			}
		end
	end
	setRows(list)
	panel:Show()
end

function Economy:Refresh()
	local form, page = currentForm()
	if form == nil or not form:IsShown() then
		return
	end
	self:Invalidate()
	self:ShowRecipe(form, currentRecipeID(form))
	local list = type(page) == "table" and page.RecipeList and page.RecipeList.ScrollBox or nil
	refreshVisibleTags(list)
end

local function installHooks()
	local form, page = currentForm()
	if form == nil then
		return
	end
	if type(form.Init) == "function" then
		hooksecurefunc(form, "Init", function(self, recipeInfo)
			if owner == nil then
				return
			end
			local id = type(recipeInfo) == "table" and recipeInfo.recipeID or currentRecipeID(self)
			pcall(function()
				Economy:ShowRecipe(self, id)
			end)
		end)
	end
	local list = type(page) == "table" and page.RecipeList and page.RecipeList.ScrollBox or nil
	if list ~= nil and type(ScrollUtil) == "table" and type(ScrollUtil.AddInitializedFrameCallback) == "function" then
		ScrollUtil.AddInitializedFrameCallback(list, onListFrame, Economy, true)
	end
	hooksInstalled = true
end

if type(EventUtil) == "table" and type(EventUtil.ContinueOnAddOnLoaded) == "function" then
	EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", installHooks)
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if owner == nil then
		return
	end
	if event == "TRADE_SKILL_SHOW" then
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0.3, function()
				if owner ~= nil then
					Economy:Refresh()
				end
			end)
		else
			Economy:Refresh()
		end
	elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
		scanMerchant()
	elseif event == "MERCHANT_CLOSED" or event == "AUCTION_HOUSE_CLOSED" then
		Economy:Invalidate()
	end
end)

function Economy:Enable(mod)
	owner = mod
	events:RegisterEvent("TRADE_SKILL_SHOW")
	events:RegisterEvent("MERCHANT_SHOW")
	events:RegisterEvent("MERCHANT_UPDATE")
	events:RegisterEvent("MERCHANT_CLOSED")
	events:RegisterEvent("AUCTION_HOUSE_CLOSED")
	self:Update()
end

function Economy:Disable()
	owner = nil
	events:UnregisterAllEvents()
	analyzeCache = {}
	profitCache = {}
	craftIndexAt = -1
	if panel ~= nil then
		panel:Hide()
	end
	local form = currentForm()
	if form ~= nil then
		clearSlotPrices(form)
	end
	local frame = _G.ProfessionsFrame
	local page = type(frame) == "table" and frame.CraftingPage or nil
	local list = type(page) == "table" and page.RecipeList and page.RecipeList.ScrollBox or nil
	refreshVisibleTags(list)
end

function Economy:Update()
	self:Refresh()
end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "economy: hooks",
			run = function()
				local loaded = type(C_AddOns) == "table"
					and type(C_AddOns.IsAddOnLoaded) == "function"
					and C_AddOns.IsAddOnLoaded("Blizzard_Professions") == true
				if not loaded then
					return "SKIP", "Blizzard_Professions not loaded"
				end
				return "INFO", hooksInstalled
			end,
		},
		{
			name = "economy: vendor",
			run = function()
				local global = owner ~= nil and owner.db and owner.db.global
				local vendorBuy = type(global) == "table" and global.vendorBuy
				local count = 0
				if type(vendorBuy) == "table" then
					for _ in pairs(vendorBuy) do
						count = count + 1
					end
				end
				return "INFO", count
			end,
		},
		{
			name = "economy: available",
			run = function()
				return "INFO", Economy:Available()
			end,
		},
	}
end)
