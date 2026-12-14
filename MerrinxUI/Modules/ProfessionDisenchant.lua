local addonName, ns = ...

local Logic = ns.ProfessionDisenchantLogic

local DISENCHANT_ID = 13262
local OVERLAY_NAME = "MerrinxUIDisenchantOverlay"

local DE = {}
ns.ProfessionDisenchant = DE

local owner
local events
local overlay
local hovered -- { bag, slot, frame }
local hooksInstalled = false

local function known()
	local ok, result = pcall(IsPlayerSpell, DISENCHANT_ID)
	return ok and result == true
end

local function spellName()
	local ok, info = pcall(C_Spell.GetSpellInfo, DISENCHANT_ID)
	if ok and type(info) == "table" and type(info.name) == "string" and not issecretvalue(info.name) then
		return info.name
	end
	return "Disenchant"
end

local function modifierDown()
	if type(owner) ~= "table" or type(owner.db) ~= "table" then
		return false
	end
	return Logic.ModifierMatches(
		owner.db.profile.disenchantModifier,
		IsShiftKeyDown and IsShiftKeyDown(),
		IsControlKeyDown and IsControlKeyDown(),
		IsAltKeyDown and IsAltKeyDown()
	)
end

local function readBagItem(bag, slot)
	if type(C_Container) ~= "table" or type(C_Container.GetContainerItemInfo) ~= "function" then
		return nil
	end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if type(info) ~= "table" or info.itemID == nil or issecretvalue(info.itemID) then
		return nil
	end
	local quality = info.quality
	if issecretvalue(quality) or type(quality) ~= "number" then
		return nil
	end
	local ok, _, _, _, _, _, _, _, _, equipLoc = pcall(C_Item.GetItemInfo, info.itemID)
	if not ok or issecretvalue(equipLoc) then
		return nil
	end
	return { itemID = info.itemID, quality = quality, equipLoc = equipLoc }
end

local function hideOverlay()
	if not overlay or InCombatLockdown() then
		return
	end
	overlay:ClearAllPoints()
	overlay:Hide()
	overlay:SetAttribute("target-bag", nil)
	overlay:SetAttribute("target-slot", nil)
end

-- hideOverlay() no-ops in combat; defer it the same way Disable() does so the
-- overlay still gets cleared once combat ends instead of staying stuck.
local function requestHideOverlay()
	ns.Combat:Run("ProfessionsDisenchant", hideOverlay)
end

local function ensureOverlay()
	if overlay or InCombatLockdown() then
		return overlay
	end
	overlay = CreateFrame("Button", OVERLAY_NAME, UIParent, "SecureActionButtonTemplate")
	overlay:RegisterForClicks("LeftButtonUp")
	overlay:SetAttribute("useOnKeyDown", false)
	overlay:SetAttribute("type", "spell")
	overlay:SetFrameStrata("TOOLTIP")
	overlay:Hide()
	overlay:SetScript("OnEnter", function(self)
		if not hovered then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if GameTooltip.SetBagItem then
			GameTooltip:SetBagItem(hovered.bag, hovered.slot)
		end
		GameTooltip:AddLine("Click: " .. spellName(), 0.7, 0.5, 1)
		GameTooltip:Show()
	end)
	overlay:SetScript("OnLeave", function()
		GameTooltip:Hide()
		requestHideOverlay()
	end)
	overlay:SetScript("PostClick", requestHideOverlay)
	return overlay
end

-- Evaluates the full precondition set and hides the overlay whenever any of
-- them fails, so a stale overlay from a previous slot never stays clickable.
local function syncOverlay()
	if type(owner) ~= "table" then
		return
	end
	if InCombatLockdown() then
		requestHideOverlay()
		return
	end
	if not hovered or type(hovered.frame) ~= "table" then
		requestHideOverlay()
		return
	end
	if GetCurrentKeyBoardFocus() ~= nil then
		requestHideOverlay()
		return
	end
	if owner:Feature("disenchantClick") ~= true then
		requestHideOverlay()
		return
	end
	if not modifierDown() or not known() then
		requestHideOverlay()
		return
	end
	local item = readBagItem(hovered.bag, hovered.slot)
	if not item or not Logic.Clickable(item.quality, item.equipLoc) then
		requestHideOverlay()
		return
	end
	local button = ensureOverlay()
	if not button then
		requestHideOverlay()
		return
	end
	button:SetAttribute("spell", spellName())
	button:SetAttribute("target-bag", hovered.bag)
	button:SetAttribute("target-slot", hovered.slot)
	button:ClearAllPoints()
	button:SetAllPoints(hovered.frame)
	button:Show()
end

local function hovering(bag, slot, tip)
	if type(owner) ~= "table" then
		return
	end
	tip = tip or GameTooltip
	local tipOwner = tip.GetOwner and tip:GetOwner()
	if overlay and tipOwner == overlay then
		return
	end
	bag, slot = tonumber(bag), tonumber(slot)
	if not (bag and slot and bag >= 0 and bag <= 5) or type(tipOwner) ~= "table" or tipOwner == UIParent then
		hovered = nil
		return
	end
	hovered = { bag = bag, slot = slot, frame = tipOwner }
	syncOverlay()
end

local function itemIcon(itemID)
	if type(C_Item) == "table" and type(C_Item.GetItemIconByID) == "function" then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
		if ok and icon and not issecretvalue(icon) then
			return icon
		end
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function qualityColor(itemID)
	if type(C_Item) == "table" and type(C_Item.GetItemQualityByID) == "function" then
		local ok, quality = pcall(C_Item.GetItemQualityByID, itemID)
		if ok and not issecretvalue(quality) then
			local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
			if type(color) == "table" and type(color.r) == "number" then
				return color.r, color.g, color.b
			end
		end
	end
	return 1, 1, 1
end

local function addDisenchantTooltip(tooltip, data)
	if type(owner) ~= "table" then
		return
	end
	if tooltip ~= GameTooltip and tooltip ~= _G.ItemRefTooltip then
		return
	end
	if tooltip.IsForbidden and tooltip:IsForbidden() then
		return
	end
	if owner:Feature("disenchantTooltip") ~= true then
		return
	end
	if type(tooltip.GetItem) ~= "function" then
		return
	end

	local ok, _, link = pcall(tooltip.GetItem, tooltip)
	if not ok or issecretvalue(link) then
		return
	end
	if
		link == nil
		and type(data) == "table"
		and type(data.hyperlink) == "string"
		and not issecretvalue(data.hyperlink)
	then
		link = data.hyperlink
	end
	local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)"))
	if not itemID then
		return
	end

	local estimate = DE:Estimate(itemID, link)
	if type(estimate) ~= "table" or estimate.unsupported or type(estimate.outcomes) ~= "table" then
		return
	end

	tooltip:AddDoubleLine(
		"Disenchant results:",
		estimate.grossDE and C_CurrencyInfo.GetCoinTextureString(estimate.grossDE) or "",
		1,
		0.82,
		0,
		1,
		1,
		1
	)
	for _, outcome in ipairs(estimate.outcomes) do
		local r, g, b = qualityColor(outcome.id)
		local amount = (outcome.maxQty and outcome.maxQty > (outcome.qty or 1))
				and string.format("%d-%d", outcome.qty or 1, outcome.maxQty)
			or tostring(outcome.qty or 1)
		local right = string.format(
			"%d%% (%s x %s)",
			outcome.chance or 0,
			amount,
			outcome.price and C_CurrencyInfo.GetCoinTextureString(outcome.price) or "?"
		)
		tooltip:AddDoubleLine(
			string.format("  |T%s:14:14:0:0|t %s", tostring(itemIcon(outcome.id)), outcome.name or "?"),
			right,
			r,
			g,
			b,
			1,
			0.82,
			0
		)
	end
	tooltip:Show()
end

local function onTooltipItem(tooltip, data)
	if type(owner) ~= "table" or type(tooltip) ~= "table" or type(data) ~= "table" then
		return
	end
	local guid = data.guid
	if
		guid ~= nil
		and not issecretvalue(guid)
		and type(C_Item) == "table"
		and type(C_Item.GetItemLocation) == "function"
	then
		local ok, location = pcall(C_Item.GetItemLocation, guid)
		if ok and location and location.IsBagAndSlot and location:IsBagAndSlot() then
			local bag, slot = location:GetBagAndSlot()
			hovering(bag, slot, tooltip)
		end
	end
	addDisenchantTooltip(tooltip, data)
end

local function installHooks()
	if hooksInstalled then
		return
	end
	hooksInstalled = true

	if
		type(GameTooltip) == "table"
		and type(GameTooltip.SetBagItem) == "function"
		and type(hooksecurefunc) == "function"
	then
		hooksecurefunc(GameTooltip, "SetBagItem", function(_, bag, slot)
			pcall(hovering, bag, slot)
		end)
	end

	if
		type(TooltipDataProcessor) == "table"
		and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
		and type(Enum) == "table"
		and type(Enum.TooltipDataType) == "table"
		and Enum.TooltipDataType.Item ~= nil
	then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			pcall(onTooltipItem, tooltip, data)
		end)
	end

	if type(GameTooltip) == "table" and type(GameTooltip.HookScript) == "function" then
		GameTooltip:HookScript("OnHide", function()
			if not (overlay and overlay:IsShown() and overlay.IsMouseOver and overlay:IsMouseOver()) then
				hovered = nil
			end
			syncOverlay()
		end)
	end
end

local function ensureEvents()
	if events then
		return events
	end
	events = CreateFrame("Frame")
	events:SetScript("OnEvent", function(_, event)
		if type(owner) ~= "table" then
			return
		elseif event == "MODIFIER_STATE_CHANGED" then
			syncOverlay()
		elseif event == "PLAYER_REGEN_DISABLED" then
			hovered = nil
			requestHideOverlay()
		elseif event == "BAG_UPDATE_DELAYED" then
			syncOverlay()
		end
	end)
	return events
end

function DE:Enable(mod)
	owner = mod
	installHooks()
	local frame = ensureEvents()
	frame:RegisterEvent("PLAYER_REGEN_DISABLED")
	frame:RegisterEvent("MODIFIER_STATE_CHANGED")
	frame:RegisterEvent("BAG_UPDATE_DELAYED")
end

function DE:Disable()
	owner = nil
	hovered = nil
	if events then
		events:UnregisterAllEvents()
	end
	requestHideOverlay()
end

function DE:Update()
	if type(owner) ~= "table" then
		return
	end
	syncOverlay()
end

function DE:MaterialName(itemID)
	local data = ns.ProfessionDisenchantData
	if type(data) ~= "table" or type(data.materials) ~= "table" then
		return nil
	end
	return data.materials[tonumber(itemID)]
end

function DE:Estimate(itemID, link)
	if type(owner) ~= "table" then
		return nil
	end
	itemID = tonumber(itemID)
	if itemID == nil then
		return nil
	end

	local ok, name, _, quality, itemLevel, _, _, _, _, equipLoc, _, _, classID =
		pcall(C_Item.GetItemInfo, link or itemID)
	if not ok or name == nil or issecretvalue(name) then
		return nil
	end
	if issecretvalue(quality) or issecretvalue(itemLevel) or issecretvalue(equipLoc) or issecretvalue(classID) then
		return nil
	end
	if not Logic.IsGear(quality, equipLoc, classID) then
		return nil
	end
	if type(itemLevel) ~= "number" or itemLevel < 1 then
		return nil
	end

	local weapon = classID == 2
	local outcomes = Logic.Outcomes(ns.ProfessionDisenchantData, quality, itemLevel, weapon)
	if not outcomes then
		return { unsupported = true, level = itemLevel }
	end

	local priceByID = {}
	for _, outcome in ipairs(outcomes) do
		outcome.name = DE:MaterialName(outcome.id)
		outcome.price = owner:PriceOf(outcome.id)
		priceByID[outcome.id] = outcome.price
	end
	local gross = Logic.Gross(outcomes, function(id)
		return priceByID[id]
	end)

	return { outcomes = outcomes, grossDE = gross, level = itemLevel, weapon = weapon, quality = quality }
end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "disenchant: apis",
			run = function()
				local missing = {}
				if type(C_Container) ~= "table" or type(C_Container.GetContainerItemInfo) ~= "function" then
					table.insert(missing, "C_Container.GetContainerItemInfo")
				end
				if type(C_Item) ~= "table" or type(C_Item.GetItemLocation) ~= "function" then
					table.insert(missing, "C_Item.GetItemLocation")
				end
				if
					type(TooltipDataProcessor) ~= "table"
					or type(TooltipDataProcessor.AddTooltipPostCall) ~= "function"
				then
					table.insert(missing, "TooltipDataProcessor.AddTooltipPostCall")
				end
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "disenchant: known",
			run = function()
				return "INFO", known()
			end,
		},
		{
			name = "disenchant: data",
			run = function()
				local data = ns.ProfessionDisenchantData
				if type(data) ~= "table" or type(data.tiers) ~= "table" or type(data.rareShards) ~= "table" then
					return "FAIL", "missing data"
				end
				if #data.tiers == 11 and #data.rareShards == 8 then
					return "PASS"
				end
				return "FAIL", #data.tiers, #data.rareShards
			end,
		},
	}
end)
