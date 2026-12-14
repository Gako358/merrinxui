local addonName, ns = ...

local CatalogLogic = ns.ProfessionCatalogLogic

local Professions = ns.addon:NewModule("Professions", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = false,
		recipeBook = true,
		training = true,
		prices = true,
		profitTags = true,
		disenchantClick = true,
		disenchantModifier = "SHIFT",
		disenchantTooltip = true,
	},
	char = { snapshots = {} },
	global = {
		recipeSeen = {},
		recipeCosts = {},
		trainingSeen = {},
		gatherSeen = {},
		vendorBuy = {},
	},
}

-- Enable/Disable order matters: Book depends on Detail/Training/Gathering/Economy
-- already being usable, so it is enabled last and disabled first.
local COMPONENTS = {
	"ProfessionSeen",
	"ProfessionTraining",
	"ProfessionGathering",
	"ProfessionDisenchant",
	"ProfessionEconomy",
	"ProfessionRecipeDetail",
	"ProfessionRecipeBook",
}

local function professionFrameVisible()
	for _, name in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
		local frame = _G[name]
		if type(frame) == "table" and frame.IsShown and frame:IsShown() then
			return true
		end
	end
	return false
end

local function isDataChanging(api)
	if type(api.IsDataSourceChanging) == "function" then
		local ok, changing = pcall(api.IsDataSourceChanging)
		if ok and changing then
			return true
		end
	end
	if type(api.IsTradeSkillReady) == "function" then
		local ok, ready = pcall(api.IsTradeSkillReady)
		if ok and ready == false then
			return true
		end
	end
	return false
end

local function captureReagents(api, recipeID)
	if type(api.GetRecipeSchematic) ~= "function" then
		return nil
	end
	local ok, schematic = pcall(api.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" or type(schematic.reagentSlotSchematics) ~= "table" then
		return nil
	end

	local reagents = {}
	for _, slot in ipairs(schematic.reagentSlotSchematics) do
		local quantity = tonumber(slot.quantityRequired)
		if quantity and quantity > 0 then
			local choice = type(slot.reagents) == "table" and slot.reagents[1] or nil
			local itemID = choice and tonumber(choice.itemID)
			if itemID then
				reagents[#reagents + 1] = {
					itemID = itemID,
					amount = quantity,
					alternatives = (type(slot.reagents) == "table" and #slot.reagents > 1) or nil,
				}
			end
		end
		if #reagents >= 12 then
			break
		end
	end
	return #reagents > 0 and reagents or nil
end

local function captureOutput(api, recipeID)
	if type(api.GetRecipeSchematic) ~= "function" then
		return nil
	end
	local ok, schematic = pcall(api.GetRecipeSchematic, recipeID, false)
	if not ok or type(schematic) ~= "table" then
		return nil
	end

	local itemID = tonumber(schematic.outputItemID)
	if not itemID or itemID <= 0 then
		return nil
	end

	local minimum = tonumber(schematic.quantityMin)
	minimum = (minimum and minimum > 0) and minimum or 1
	local maximum = tonumber(schematic.quantityMax)
	maximum = (maximum and maximum >= minimum) and maximum or minimum
	return { itemID = itemID, min = minimum, max = maximum }
end

local function liveLearned(id)
	if type(C_TradeSkillUI) ~= "table" or type(C_TradeSkillUI.GetRecipeInfo) ~= "function" then
		return nil
	end
	local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
	if not ok or type(info) ~= "table" then
		return nil
	end
	return info.learned == true
end

local function liveSkillLevel()
	if type(C_TradeSkillUI) ~= "table" or type(C_TradeSkillUI.GetBaseProfessionInfo) ~= "function" then
		return nil
	end
	local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
	if not ok or type(info) ~= "table" then
		return nil
	end
	return tonumber(info.skillLevel)
end

function Professions:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Professions", defaults)
	self:SetEnabledState(self.db.profile.enabled)
end

function Professions:OnEnable()
	self:RegisterEvent("TRADE_SKILL_SHOW", "OnTradeSkillShow")
	self:RegisterEvent("TRADE_SKILL_LIST_UPDATE", "OnTradeSkillListUpdate")
	self:RegisterEvent("TRADE_SKILL_CLOSE", "OnTradeSkillClose")
	self:RegisterEvent("SKILL_LINES_CHANGED", "OnSkillLinesChanged")

	for _, name in ipairs(COMPONENTS) do
		local component = ns[name]
		if component then
			component:Enable(self)
		end
	end
end

function Professions:OnDisable()
	for i = #COMPONENTS, 1, -1 do
		local component = ns[COMPONENTS[i]]
		if component then
			component:Disable()
		end
	end
end

function Professions:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			for _, name in ipairs(COMPONENTS) do
				local component = ns[name]
				if component then
					component:Update()
				end
			end
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Professions:OnTradeSkillShow()
	self:ScheduleScan(0.7)
end

function Professions:OnTradeSkillListUpdate()
	self:ScheduleScan(0.35)
end

function Professions:OnTradeSkillClose()
	-- Cancels any scan already scheduled for the window that just closed.
	self.scanToken = (self.scanToken or 0) + 1
end

function Professions:OnSkillLinesChanged()
	self.knownSkillsCache = nil
end

function Professions:ScheduleScan(delay)
	self.scanToken = (self.scanToken or 0) + 1
	local token = self.scanToken
	C_Timer.After(delay, function()
		if token == self.scanToken then
			self:Scan()
		end
	end)
end

function Professions:Scan()
	if not professionFrameVisible() then
		return
	end

	local api = C_TradeSkillUI
	if type(api) ~= "table" or type(api.GetAllRecipeIDs) ~= "function" or type(api.GetRecipeInfo) ~= "function" then
		return
	end
	if
		(type(api.IsTradeSkillLinked) == "function" and api.IsTradeSkillLinked())
		or (type(api.IsTradeSkillGuild) == "function" and api.IsTradeSkillGuild())
		or (type(api.IsNPCCrafting) == "function" and api.IsNPCCrafting())
	then
		return
	end
	if isDataChanging(api) then
		return
	end

	local key = self:OpenKey()
	if not key then
		return
	end

	local baseOk, baseInfo = pcall(api.GetBaseProfessionInfo)
	local baseID = baseOk and type(baseInfo) == "table" and tonumber(baseInfo.professionID) or nil

	local idsOk, ids = pcall(api.GetAllRecipeIDs)
	if not idsOk or type(ids) ~= "table" or #ids == 0 then
		-- The previous snapshot (if any) is kept; never overwrite it with an empty scan.
		return
	end

	local records = {}
	for _, id in ipairs(ids) do
		local belongs = true
		if baseID and type(api.GetTradeSkillLineForRecipe) == "function" then
			local lineOk, _, _, parentID = pcall(api.GetTradeSkillLineForRecipe, id)
			if lineOk and parentID and tonumber(parentID) ~= baseID then
				belongs = false
			end
		end
		if belongs then
			local infoOk, recipe = pcall(api.GetRecipeInfo, id)
			if infoOk and type(recipe) == "table" and type(recipe.name) == "string" then
				local learned = recipe.learned == true
				records[#records + 1] = {
					id = id,
					name = recipe.name,
					learned = learned,
					icon = recipe.icon,
					reagents = learned and captureReagents(api, id) or nil,
					output = captureOutput(api, id),
				}
			end
		end
	end

	if #records == 0 then
		return
	end

	local previous = self:Snapshot(key)
	local snapshot, changed = CatalogLogic.BuildSnapshot(
		key,
		records,
		baseOk and baseInfo or {},
		previous,
		(type(time) == "function" and time()) or 0
	)
	if changed then
		self.db.char.snapshots[key] = snapshot
		if ns.ProfessionEconomy then
			ns.ProfessionEconomy:Invalidate()
		end
		if ns.ProfessionRecipeBook then
			ns.ProfessionRecipeBook:Update()
		end
	end
end

function Professions:Feature(name)
	return self:IsEnabled() and self.db.profile[name] == true
end

function Professions:Library()
	if self.libraryCache then
		return self.libraryCache
	end

	local stub = _G.LibStub
	if type(stub) ~= "function" and type(stub) ~= "table" then
		return nil
	end
	local stubOk, lib = pcall(stub, "LibProfessionDB-1.0", true)
	if not stubOk or type(lib) ~= "table" or type(lib.IsReady) ~= "function" then
		return nil
	end
	local readyOk, ready = pcall(lib.IsReady, lib)
	if not readyOk or ready ~= true then
		return nil
	end
	if type(lib.GetGameVersion) == "function" then
		local versionOk, version = pcall(lib.GetGameVersion, lib)
		if not versionOk or version ~= "Forever" then
			return nil
		end
	end

	self.libraryCache = lib
	return lib
end

function Professions:Catalog(key)
	self.catalogCache = self.catalogCache or {}
	local lib = self:Library()
	local cached = self.catalogCache[key]
	if cached and cached.lib == lib then
		return cached.records
	end

	local def = CatalogLogic.ByKey(key)
	local records = (lib and def) and CatalogLogic.FromLibrary(lib, def.skillLine) or nil
	self.catalogCache[key] = { lib = lib, records = records }
	return records
end

function Professions:PriceOf(itemID)
	local priceLogic = ns.ProfessionPriceLogic
	if type(priceLogic) ~= "table" or type(priceLogic.MarketPriceFn) ~= "function" then
		return nil
	end
	local fn = priceLogic.MarketPriceFn(_G.MerrinxUI_AuctioneerAPI)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, price = pcall(fn, itemID)
	if not ok or issecretvalue(price) or type(price) ~= "number" or price <= 0 then
		return nil
	end
	return price
end

function Professions:HasPrices()
	local priceLogic = ns.ProfessionPriceLogic
	if type(priceLogic) ~= "table" or type(priceLogic.MarketPriceFn) ~= "function" then
		return false
	end
	return priceLogic.MarketPriceFn(_G.MerrinxUI_AuctioneerAPI) ~= nil
end

function Professions:KnownSkills()
	if self.knownSkillsCache then
		return self.knownSkillsCache
	end

	local result = {}
	if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
		self.knownSkillsCache = result
		return result
	end

	local ok, p1, p2, arch, fish, cook, firstaid = pcall(GetProfessions)
	if not ok then
		self.knownSkillsCache = result
		return result
	end

	-- Explicit sentinels avoid ipairs stopping early on a nil slot.
	local slots = { p1 or false, p2 or false, arch or false, fish or false, cook or false, firstaid or false }
	for _, slot in ipairs(slots) do
		if slot then
			local infoOk, name, icon, skill, maxSkill, _, _, skillLine = pcall(GetProfessionInfo, slot)
			if infoOk then
				if
					not issecretvalue(name)
					and not issecretvalue(skill)
					and not issecretvalue(maxSkill)
					and not issecretvalue(skillLine)
				then
					local key = CatalogLogic.KeyForSkillLine(tonumber(skillLine)) or CatalogLogic.KeyForName(name)
					if key then
						result[key] = {
							skill = tonumber(skill),
							maxSkill = tonumber(maxSkill),
							skillLine = tonumber(skillLine),
							name = name,
							icon = icon,
						}
					end
				end
			end
		end
	end

	self.knownSkillsCache = result
	return result
end

function Professions:OpenKey()
	local api = C_TradeSkillUI
	if type(api) ~= "table" or type(api.GetBaseProfessionInfo) ~= "function" then
		return nil
	end
	if
		(type(api.IsTradeSkillLinked) == "function" and api.IsTradeSkillLinked())
		or (type(api.IsTradeSkillGuild) == "function" and api.IsTradeSkillGuild())
		or (type(api.IsNPCCrafting) == "function" and api.IsNPCCrafting())
	then
		return nil
	end

	local ok, info = pcall(api.GetBaseProfessionInfo)
	if not ok or type(info) ~= "table" then
		return nil
	end

	return CatalogLogic.KeyForSkillLine(tonumber(info.professionID)) or CatalogLogic.KeyForName(info.professionName)
end

function Professions:Snapshot(key)
	return self.db.char.snapshots[key]
end

function Professions:Snapshots()
	return self.db.char.snapshots
end

function Professions:RecipeView(key)
	local def = CatalogLogic.ByKey(key)
	if not def or def.kind ~= "craft" then
		return nil
	end

	local snapshot = self:Snapshot(key)
	local lib = self:Library()
	if not lib and not snapshot then
		return nil
	end

	local isOpen = self:OpenKey() == key
	local merged = CatalogLogic.Merge(snapshot and snapshot.recipes, self:Catalog(key), isOpen and liveLearned or nil)

	local known = self:KnownSkills()[key]
	local skill = known and known.skill
	if skill == nil and isOpen then
		skill = liveSkillLevel()
	end
	if skill == nil and snapshot then
		skill = snapshot.skill
	end

	return {
		recipes = merged.recipes,
		learned = merged.learned,
		missing = merged.missing,
		skill = skill,
		hasProfession = known ~= nil,
	}
end

function Professions:ItemName(itemID)
	local name

	if type(C_Item) == "table" and type(C_Item.GetItemNameByID) == "function" then
		local ok, result = pcall(C_Item.GetItemNameByID, itemID)
		if ok and not issecretvalue(result) and type(result) == "string" and result ~= "" then
			name = result
		end
	end

	if not name and type(C_Item) == "table" and type(C_Item.GetItemInfo) == "function" then
		local ok, result = pcall(C_Item.GetItemInfo, itemID)
		if ok and not issecretvalue(result) and type(result) == "string" and result ~= "" then
			name = result
		end
	end

	if
		not name
		and type(ns.ProfessionDisenchant) == "table"
		and type(ns.ProfessionDisenchant.MaterialName) == "function"
	then
		local ok, result = pcall(ns.ProfessionDisenchant.MaterialName, ns.ProfessionDisenchant, itemID)
		if ok and type(result) == "string" and result ~= "" then
			name = result
		end
	end

	if name then
		return name, true
	end

	if type(C_Item) == "table" and type(C_Item.RequestLoadItemDataByID) == "function" then
		pcall(C_Item.RequestLoadItemDataByID, itemID)
	end
	return "item " .. tostring(itemID), false
end

function Professions:Money(copper)
	if copper == nil then
		return "--"
	end
	if copper < 0 then
		return "-" .. C_CurrencyInfo.GetCoinTextureString(-copper)
	end
	return C_CurrencyInfo.GetCoinTextureString(math.floor(copper + 0.5))
end

function Professions:GetTabOptions()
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
	local function disabledWhenOff()
		return function()
			return not module.db.profile.enabled
		end
	end

	return {
		type = "group",
		name = "Professions",
		args = {
			enabled = { type = "toggle", name = "Enabled", order = 1, get = get("enabled"), set = set("enabled") },
			recipeBookHeader = { type = "header", name = "Recipe Book", order = 10 },
			recipeBook = {
				type = "toggle",
				name = "Recipe Book",
				order = 11,
				get = get("recipeBook"),
				set = set("recipeBook"),
				disabled = disabledWhenOff(),
			},
			training = {
				type = "toggle",
				name = "Where to train",
				order = 12,
				get = get("training"),
				set = set("training"),
				disabled = disabledWhenOff(),
			},
			pricesHeader = { type = "header", name = "Prices", order = 20 },
			prices = {
				type = "toggle",
				name = "Prices",
				order = 21,
				desc = "Needs the MerrinxUI Auctioneer.",
				get = get("prices"),
				set = set("prices"),
				disabled = disabledWhenOff(),
			},
			profitTags = {
				type = "toggle",
				name = "Profit tags",
				order = 22,
				get = get("profitTags"),
				set = set("profitTags"),
				disabled = disabledWhenOff(),
			},
			disenchantHeader = { type = "header", name = "Disenchant", order = 30 },
			disenchantClick = {
				type = "toggle",
				name = "Modifier-click to disenchant",
				order = 31,
				get = get("disenchantClick"),
				set = set("disenchantClick"),
				disabled = disabledWhenOff(),
			},
			disenchantModifier = {
				type = "select",
				name = "Modifier key",
				order = 32,
				values = { SHIFT = "Shift", CTRL = "Ctrl", ALT = "Alt" },
				get = get("disenchantModifier"),
				set = set("disenchantModifier"),
				disabled = disabledWhenOff(),
			},
			disenchantTooltip = {
				type = "toggle",
				name = "Disenchant results tooltip",
				order = 33,
				get = get("disenchantTooltip"),
				set = set("disenchantTooltip"),
				disabled = disabledWhenOff(),
			},
		},
	}
end

function Professions:GetDebugChecks()
	local module = self
	return {
		{
			name = "apis",
			run = function()
				local api = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or {}
				local eventUtil = type(EventUtil) == "table" and EventUtil or {}
				local checks = {
					["C_TradeSkillUI.GetAllRecipeIDs"] = api.GetAllRecipeIDs,
					["C_TradeSkillUI.GetRecipeInfo"] = api.GetRecipeInfo,
					["C_TradeSkillUI.GetRecipeSchematic"] = api.GetRecipeSchematic,
					["C_TradeSkillUI.GetBaseProfessionInfo"] = api.GetBaseProfessionInfo,
					GetProfessions = GetProfessions,
					GetProfessionInfo = GetProfessionInfo,
					["EventUtil.ContinueOnAddOnLoaded"] = eventUtil.ContinueOnAddOnLoaded,
				}
				local missing = {}
				for name, fn in pairs(checks) do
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
			name = "library",
			run = function()
				local lib = module:Library()
				if not lib then
					return "FAIL"
				end
				local _, minor = LibStub("LibProfessionDB-1.0", true)
				local count
				if type(lib.Count) == "function" then
					local ok, result = pcall(lib.Count, lib)
					if ok then
						count = result
					end
				end
				return "PASS", minor, count
			end,
		},
		{
			name = "components",
			run = function()
				local missing = {}
				for _, name in ipairs(COMPONENTS) do
					local component = ns[name]
					if
						type(component) ~= "table"
						or type(component.Enable) ~= "function"
						or type(component.Disable) ~= "function"
						or type(component.Update) ~= "function"
					then
						table.insert(missing, name)
					end
				end
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "skills",
			run = function()
				local parts = {}
				for key, info in pairs(module:KnownSkills()) do
					table.insert(parts, key .. " " .. tostring(info.skill) .. "/" .. tostring(info.maxSkill))
				end
				table.sort(parts)
				return "INFO", table.concat(parts, ", ")
			end,
		},
		{
			name = "snapshots",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local count = 0
				for _ in pairs(module:Snapshots()) do
					count = count + 1
				end
				return "INFO", count
			end,
		},
		{
			name = "prices",
			run = function()
				return "INFO", module:HasPrices()
			end,
		},
	}
end
