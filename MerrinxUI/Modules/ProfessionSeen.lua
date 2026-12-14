local addonName, ns = ...

local SeenLogic = ns.ProfessionSeenLogic

local Seen = {}
ns.ProfessionSeen = Seen

local owner
local events
local byItem, byName, isRecipe

local function seenStore()
	if type(owner) ~= "table" or type(owner.db) ~= "table" then
		return nil
	end
	owner.db.global.recipeSeen = type(owner.db.global.recipeSeen) == "table" and owner.db.global.recipeSeen or {}
	return owner.db.global.recipeSeen
end

local function costStore()
	if type(owner) ~= "table" or type(owner.db) ~= "table" then
		return nil
	end
	owner.db.global.recipeCosts = type(owner.db.global.recipeCosts) == "table" and owner.db.global.recipeCosts or {}
	return owner.db.global.recipeCosts
end

-- Built lazily from owner:Library(); stays nil (and so retried) until the
-- library becomes available.
local function ensureIndexes()
	if byItem then
		return byItem, byName, isRecipe
	end
	local lib = type(owner) == "table" and owner:Library()
	if not lib then
		return nil
	end
	byItem, byName, isRecipe = SeenLogic.BuildIndexes(lib)
	return byItem, byName, isRecipe
end

local function zone()
	if type(GetRealZoneText) == "function" then
		local ok, z = pcall(GetRealZoneText)
		if ok and not issecretvalue(z) and type(z) == "string" and z ~= "" then
			return z
		end
	end
	if type(GetZoneText) == "function" then
		local ok, z = pcall(GetZoneText)
		if ok and not issecretvalue(z) and type(z) == "string" then
			return z
		end
	end
	return ""
end

local function npcName()
	if type(UnitName) ~= "function" then
		return nil
	end
	local name = UnitName("npc")
	if issecretvalue(name) then
		return nil
	end
	if type(name) ~= "string" or name == "" then
		name = UnitName("target")
	end
	if issecretvalue(name) or type(name) ~= "string" or name == "" then
		return nil
	end
	return name
end

local function itemIDFromLink(link)
	if issecretvalue(link) or type(link) ~= "string" then
		return nil
	end
	return tonumber(link:match("item:(%d+)"))
end

local function noteCost(spellID, index)
	if type(GetMerchantItemCostInfo) ~= "function" or type(GetMerchantItemCostItem) ~= "function" then
		return
	end
	local costs = costStore()
	if not costs then
		return
	end

	local count = tonumber((GetMerchantItemCostInfo(index))) or 0
	for j = 1, count do
		local icon, amount, link, currencyName = GetMerchantItemCostItem(index, j)
		if issecretvalue(icon) or issecretvalue(amount) or issecretvalue(link) or issecretvalue(currencyName) then
			return
		end

		local name = currencyName
		if (type(name) ~= "string" or name == "") and type(link) == "string" then
			name = link:match("%[(.-)%]")
		end
		if type(name) == "string" and name ~= "" then
			costs[spellID] = { name = name, icon = icon, amount = tonumber(amount) or 0 }
			return
		end
	end
end

local function scanVendor()
	if type(GetMerchantNumItems) ~= "function" then
		return
	end
	local items = ensureIndexes()
	if not items then
		return
	end
	local who, where = npcName(), zone()
	if not who then
		return
	end
	local seen = seenStore()
	if not seen then
		return
	end

	for i = 1, GetMerchantNumItems() or 0 do
		local itemID
		if type(GetMerchantItemID) == "function" then
			itemID = GetMerchantItemID(i)
		end
		if issecretvalue(itemID) then
			itemID = nil
		end
		if itemID == nil and type(GetMerchantItemLink) == "function" then
			itemID = itemIDFromLink(GetMerchantItemLink(i))
		end

		local spellID = itemID and items[itemID]
		if spellID then
			SeenLogic.Remember(seen, spellID, "v", who, where, time())
			noteCost(spellID, i)
		end
	end
end

local function trainerSpell(index)
	if type(C_TooltipInfo) == "table" and type(C_TooltipInfo.GetTrainerService) == "function" then
		local ok, data = pcall(C_TooltipInfo.GetTrainerService, index)
		if ok and type(data) == "table" and not issecretvalue(data.id) and tonumber(data.id) then
			return tonumber(data.id)
		end
	end
	if type(GetTrainerServiceInfo) == "function" then
		local name = GetTrainerServiceInfo(index)
		if issecretvalue(name) or type(name) ~= "string" then
			return nil
		end
		local _, names = ensureIndexes()
		if type(names) == "table" then
			return names[name:lower()]
		end
	end
	return nil
end

local function scanTrainer()
	if type(GetNumTrainerServices) ~= "function" then
		return
	end
	local _, _, recipes = ensureIndexes()
	if not recipes then
		return
	end
	local who, where = npcName(), zone()
	if not who then
		return
	end
	local seen = seenStore()
	if not seen then
		return
	end

	for i = 1, GetNumTrainerServices() or 0 do
		local spellID = trainerSpell(i)
		-- Only profession recipes the library knows, not class/talent spells.
		if spellID and recipes[spellID] then
			SeenLogic.Remember(seen, spellID, "t", who, where, time())
		end
	end
end

local function scanLoot()
	if type(GetNumLootItems) ~= "function" or type(GetLootSlotLink) ~= "function" then
		return
	end
	local items = ensureIndexes()
	if not items then
		return
	end
	local lib = type(owner) == "table" and owner:Library()
	local seen = seenStore()
	if not seen then
		return
	end

	for slot = 1, GetNumLootItems() or 0 do
		local itemID = itemIDFromLink(GetLootSlotLink(slot))
		local spellID = itemID and items[itemID]
		if spellID then
			local who
			if type(GetLootSourceInfo) == "function" then
				local guid = GetLootSourceInfo(slot)
				if issecretvalue(guid) then
					guid = nil
				end

				local npcID = SeenLogic.NpcIDFromGUID(guid)
				if npcID then
					if type(UnitGUID) == "function" then
						local targetGUID = UnitGUID("target")
						if not issecretvalue(targetGUID) and targetGUID == guid then
							local targetName = UnitName("target")
							if not issecretvalue(targetName) and type(targetName) == "string" then
								who = targetName
							end
						end
					end
					if not who and lib and type(lib.GetSourceName) == "function" then
						local ok, name = pcall(lib.GetSourceName, lib, npcID)
						if ok and type(name) == "string" and name ~= "" then
							who = name
						end
					end
					who = who or ("NPC " .. npcID)
				elseif type(guid) == "string" and guid:find("^Item") then
					who = "a container"
				end
			end

			if who then
				SeenLogic.Remember(seen, spellID, "d", who, zone(), time())
			end
		end
	end
end

local function ensureEvents()
	if events then
		return events
	end
	events = CreateFrame("Frame")
	events:SetScript("OnEvent", function(_, event)
		if owner == nil then
			return
		elseif event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
			pcall(scanVendor)
		elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
			pcall(scanTrainer)
		elseif event == "LOOT_OPENED" then
			pcall(scanLoot)
		end
	end)
	return events
end

function Seen:Enable(mod)
	owner = mod
	byItem, byName, isRecipe = nil, nil, nil
	local frame = ensureEvents()
	for _, event in ipairs({ "MERCHANT_SHOW", "MERCHANT_UPDATE", "TRAINER_SHOW", "TRAINER_UPDATE", "LOOT_OPENED" }) do
		frame:RegisterEvent(event)
	end
end

function Seen:Disable()
	if events then
		events:UnregisterAllEvents()
	end
	owner = nil
	byItem, byName, isRecipe = nil, nil, nil
end

function Seen:Update()
	byItem, byName, isRecipe = nil, nil, nil
end

function Seen:Get(spellID)
	local store = seenStore()
	local own = type(store) == "table" and store[spellID]
	local shipped = type(ns.ProfessionRecipeSeenData) == "table" and ns.ProfessionRecipeSeenData[spellID]
	return SeenLogic.Merge(own, shipped)
end

function Seen:CostOf(spellID)
	local costs = costStore()
	local shipped = type(ns.ProfessionRecipeCostData) == "table" and ns.ProfessionRecipeCostData
	return SeenLogic.CostOf(costs, shipped, spellID)
end

function Seen:Count()
	local store = seenStore()
	local n = 0
	if type(store) == "table" then
		for _ in pairs(store) do
			n = n + 1
		end
	end
	return n
end

local function shippedCount()
	local n = 0
	if type(ns.ProfessionRecipeSeenData) == "table" then
		for _ in pairs(ns.ProfessionRecipeSeenData) do
			n = n + 1
		end
	end
	return n
end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "seen: store",
			run = function()
				return "INFO", Seen:Count()
			end,
		},
		{
			name = "seen: shipped",
			run = function()
				local n = shippedCount()
				return n > 0 and "PASS" or "FAIL", n
			end,
		},
	}
end)
