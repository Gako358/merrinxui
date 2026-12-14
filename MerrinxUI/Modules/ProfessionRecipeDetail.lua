local addonName, ns = ...

local Detail = {}
ns.ProfessionRecipeDetail = Detail

local MAX_LINES = 34
local OUTPUT_BUTTON = "output"
local TEACH_BUTTON = "teach"

local WHITE = { 1, 1, 1 }
local GRAY = { 0.6, 0.6, 0.6 }
local GREEN = { 0.25, 0.75, 0.25 }
local RED = { 1, 0.25, 0.25 }
local GOLD = { 1, 0.82, 0 }
local ORANGE = { 1, 0.5, 0.25 }
local LINE_COLOR = { good = GREEN, text = WHITE, dim = GRAY }

local GATHER_COLORS = {
	red = RED,
	orange = ORANGE,
	yellow = { 1, 1, 0 },
	green = GREEN,
	gray = { 0.55, 0.55, 0.55 },
	white = WHITE,
}
local GATHER_SAY = {
	red = "Red: your skill is too low for this yet",
	orange = "Orange: a skill point every time",
	yellow = "Yellow: a skill point most times",
	green = "Green: a skill point now and then",
	gray = "Gray: no more skill points",
}

-- FAVOR_ICON is fixed rather than scanned from the live currency list,
-- since the two trade factions always use the Merchant's Favor icon.
local FAVOR_ICON = 135725
local TRADE_FACTIONS = { [2586] = true, [2587] = true }

local owner
local factionNameCache = {}

local function itemName(itemID)
	if owner and type(owner.ItemName) == "function" then
		local name = owner:ItemName(itemID)
		if type(name) == "string" then
			return name
		end
	end
	return "item " .. tostring(itemID)
end

local function money(copper)
	if owner and type(owner.Money) == "function" then
		return owner:Money(copper)
	end
	return tostring(copper or "--")
end

local function library()
	if owner and type(owner.Library) == "function" then
		return owner:Library()
	end
	return nil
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

local function factionName(id)
	local cached = factionNameCache[id]
	if cached ~= nil then
		return cached or nil
	end
	local name
	if type(C_Reputation) == "table" and type(C_Reputation.GetFactionDataByID) == "function" then
		local ok, data = pcall(C_Reputation.GetFactionDataByID, id)
		if ok and type(data) == "table" and type(data.name) == "string" and not issecretvalue(data.name) then
			name = data.name
		end
	end
	if not name and type(GetFactionInfoByID) == "function" then
		local ok, n = pcall(GetFactionInfoByID, id)
		if ok and type(n) == "string" and not issecretvalue(n) then
			name = n
		end
	end
	factionNameCache[id] = name or false
	return name
end

local function isTradeFaction(id)
	if TRADE_FACTIONS[id] then
		return true
	end
	local name = factionName(id)
	return name ~= nil
		and (name:find("Commerce Authority", 1, true) ~= nil or name:find("Supply and Logistics", 1, true) ~= nil)
end

local function reputationOf(recipeID)
	local entry = ns.ProfessionRecipeReputationData[recipeID]
	if type(entry) ~= "table" then
		return nil
	end
	local standing = _G["FACTION_STANDING_LABEL" .. (entry[2] + 1)] or ("standing " .. entry[2])
	return factionName(entry[1]) or "a faction", standing, isTradeFaction(entry[1])
end

local function favorCost(recipeID)
	if not ns.ProfessionSeen or type(ns.ProfessionSeen.CostOf) ~= "function" then
		return nil
	end
	local cost = ns.ProfessionSeen:CostOf(recipeID)
	if type(cost) == "table" and type(cost.name) == "string" and cost.name:find("Favor", 1, true) then
		return cost
	end
	return nil
end

local function recipeItem(recipeID)
	local lib = library()
	if not lib or type(lib.GetRecipeItem) ~= "function" then
		return nil
	end
	local ok, itemID = pcall(lib.GetRecipeItem, lib, recipeID)
	if ok and tonumber(itemID) then
		return tonumber(itemID)
	end
	return nil
end

local function sourceLines(recipeID)
	local lib = library()
	local seenRows = ns.ProfessionSeen and type(ns.ProfessionSeen.Get) == "function" and ns.ProfessionSeen:Get(recipeID)
		or nil
	local libSources, autoTaught, borrowed
	if lib then
		if type(lib.GetRecipeSources) == "function" then
			local ok, sources = pcall(lib.GetRecipeSources, lib, recipeID)
			if ok then
				libSources = sources
			end
		end
		if type(lib.IsAutoTaughtRecipe) == "function" then
			local ok, auto = pcall(lib.IsAutoTaughtRecipe, lib, recipeID)
			autoTaught = ok and auto == true
		end
		if type(lib.IsBorrowed) == "function" then
			local ok, borrowedResult = pcall(lib.IsBorrowed, lib, recipeID, "sources")
			borrowed = ok and borrowedResult ~= nil
		end
	end
	if type(ns.ProfessionSeenLogic) ~= "table" or type(ns.ProfessionSeenLogic.SourceLines) ~= "function" then
		return {}
	end
	return ns.ProfessionSeenLogic.SourceLines(seenRows, libSources, { autoTaught = autoTaught, borrowed = borrowed })
end

local function setLine(frame, index, text, color, font, indent, height)
	local line = frame.lines[index]
	if not line then
		return index
	end
	line:SetFontObject(font or "GameFontHighlightSmall")
	line:SetText(text or "")
	color = color or WHITE
	line:SetTextColor(color[1], color[2], color[3])
	line:ClearAllPoints()
	if index == 1 then
		line:SetPoint("TOP", frame, "TOP", 0, 0)
	else
		line:SetPoint("TOP", frame.lines[index - 1], "BOTTOM", 0, -3)
	end
	line:SetPoint("LEFT", frame, "LEFT", indent or 0, 0)
	line:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
	line:SetHeight(height or 0)
	return index + 1
end

local function itemButton(frame, key)
	local button = frame.itemButtons[key]
	if button then
		return button
	end
	button = CreateFrame("Button", nil, frame)
	button:SetSize(30, 30)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints(button)
	button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Common\\WhiteIconFrame")
	border:SetAllPoints(button)
	border:SetVertexColor(0.55, 0.45, 0.25)
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:SetScript("OnEnter", function(self)
		if not self.itemID then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if type(GameTooltip.SetItemByID) == "function" then
			GameTooltip:SetItemByID(self.itemID)
		end
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	frame.itemButtons[key] = button
	return button
end

local function itemLine(frame, i, itemID, buttonKey, qty, overrideName, forceQty)
	local text = overrideName or itemName(itemID)
	if qty and (forceQty or qty > 1) then
		text = qty .. "x " .. text
	end
	local line = frame.lines[i]
	i = setLine(frame, i, text, WHITE, nil, 38, 32)
	if line then
		local button = itemButton(frame, buttonKey)
		button.itemID = itemID
		button.icon:SetTexture(itemIcon(itemID))
		button:ClearAllPoints()
		button:SetPoint("LEFT", line, "LEFT", -38, 0)
		button:Show()
	end
	return i
end

local function clearAll(frame)
	for _, line in ipairs(frame.lines) do
		line:SetText("")
		line:SetHeight(0)
	end
	for _, button in pairs(frame.itemButtons) do
		button:Hide()
	end
end

function Detail:Create(parent)
	local frame = CreateFrame("Frame", nil, parent)
	frame.lines = {}
	for i = 1, MAX_LINES do
		local line = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		line:SetJustifyH("LEFT")
		line:SetWordWrap(true)
		frame.lines[i] = line
	end
	frame.itemButtons = {}
	return frame
end

local function renderRecipeDetail(frame, record, view)
	local mine, need = view.skill, tonumber(record.requiredSkill)
	local name = view.name or "?"
	local i = 1
	i = setLine(frame, i, record.name, WHITE, "GameFontHighlightLarge")
	local spec = Detail:Spec(record.id)
	if spec then
		i = setLine(frame, i, "Specialisation: " .. spec, GOLD)
	end
	if record.learned then
		i = setLine(frame, i, "Learned", GREEN)
	else
		local requireText = ""
		if need then
			requireText = " - Requires "
				.. name
				.. " ("
				.. need
				.. ")"
				.. (record.skillBorrowed and " (unconfirmed)" or "")
		end
		i = setLine(frame, i, "Not learned" .. requireText, RED)
		if mine and need then
			if mine >= need then
				i = setLine(frame, i, "Your skill: " .. mine .. " - you can learn it now", GREEN)
			else
				i = setLine(
					frame,
					i,
					"Your skill: " .. mine .. " - " .. (need - mine) .. " more points to learn it",
					GRAY
				)
			end
		elseif not view.hasProfession then
			i = setLine(frame, i, "You do not have " .. name .. ".", GRAY)
		end
	end
	i = setLine(frame, i, " ")
	i = setLine(frame, i, "Where to get it:", GOLD, "GameFontNormalSmall")
	local repName, repStanding, trade = reputationOf(record.id)
	if repName then
		local icon = trade and ("|T" .. FAVOR_ICON .. ":14:14|t ") or ""
		i = setLine(frame, i, icon .. "Requires " .. repName .. " - " .. repStanding, GOLD)
	end
	local favor = favorCost(record.id)
	if favor then
		local amountText = (favor.amount and favor.amount > 0) and (favor.amount .. " ") or ""
		i = setLine(frame, i, "|T" .. (favor.icon or FAVOR_ICON) .. ":14:14|t Costs " .. amountText .. favor.name, GOLD)
	end
	for _, line in ipairs(sourceLines(record.id)) do
		i = setLine(frame, i, line[1], LINE_COLOR[line[2]] or WHITE)
	end
	local teach = not record.learned and recipeItem(record.id)
	if teach then
		i = itemLine(frame, i, teach, TEACH_BUTTON, nil, nil, false)
	end
	i = setLine(frame, i, " ")
	local product = type(record.output) == "table" and tonumber(record.output.itemID) or nil
	if product and product > 0 then
		local made = tonumber(record.output.min) or 1
		i = setLine(frame, i, "Makes:", GOLD, "GameFontNormalSmall")
		i = itemLine(frame, i, product, OUTPUT_BUTTON, made, nil, false)
		i = setLine(frame, i, " ")
	end
	if type(record.reagents) == "table" and #record.reagents > 0 then
		i = setLine(frame, i, "Reagents:", GOLD, "GameFontNormalSmall")
		for index, reagent in ipairs(record.reagents) do
			i = itemLine(frame, i, reagent.itemID, index, reagent.amount or 1, nil, true)
		end
	end
	if
		ns.ProfessionEconomy
		and type(ns.ProfessionEconomy.Available) == "function"
		and ns.ProfessionEconomy:Available()
	then
		i = setLine(frame, i, " ")
		if record.learned and view.isOpen and type(ns.ProfessionEconomy.AnalyzeRecipe) == "function" then
			local analysis = ns.ProfessionEconomy:AnalyzeRecipe(record.id)
			if type(analysis) == "table" then
				if analysis.cost then
					i = setLine(frame, i, "Cost: " .. money(analysis.cost), WHITE)
				end
				if analysis.profit then
					local color = analysis.profit >= 0 and GREEN or RED
					setLine(
						frame,
						i,
						"Profit: " .. (analysis.profit >= 0 and "+" or "") .. money(analysis.profit),
						color
					)
				end
			end
		else
			if type(record.reagents) == "table" and #record.reagents > 0 then
				local cost = type(ns.ProfessionEconomy.RecordCost) == "function"
						and ns.ProfessionEconomy:RecordCost(record)
					or nil
				i = setLine(
					frame,
					i,
					"Cost today: " .. (cost and money(cost) or "some prices missing"),
					cost and WHITE or GRAY
				)
			end
			local profit = type(ns.ProfessionEconomy.RecordProfit) == "function"
					and ns.ProfessionEconomy:RecordProfit(record)
				or nil
			if profit then
				local color = profit >= 0 and GREEN or RED
				setLine(frame, i, "Profit: " .. (profit >= 0 and "+" or "") .. money(profit), color)
			end
		end
	end
end

local function renderGatherDetail(frame, record, view)
	local name = view.name or "?"
	local mine = view.skill or 0
	local need = record.requiredSkill or 1
	local i = 1
	i = setLine(frame, i, record.name, WHITE, "GameFontHighlightLarge")
	if not view.hasProfession then
		i = setLine(frame, i, "You do not have " .. name .. ". Needs skill " .. need .. ".", GRAY)
	elseif mine >= need then
		local text = record.fishing and "You can fish here without junk."
			or record.smelt and "You can smelt this."
			or "You can gather this."
		i = setLine(frame, i, text, GREEN)
	else
		i = setLine(frame, i, "Requires " .. name .. " (" .. need .. ") - " .. (need - mine) .. " more points", RED)
	end
	if record.mobLevel and view.hasProfession and type(ns.ProfessionGatheringLogic) == "table" then
		local max = ns.ProfessionGatheringLogic.MaxSkinLevel(mine)
		i = setLine(frame, i, "With skill " .. mine .. " you can skin beasts up to level " .. max .. ".", WHITE)
	end
	local lv = record.skillupLevels
	if lv and view.hasProfession and type(ns.ProfessionGatheringLogic) == "table" then
		local colour = ns.ProfessionGatheringLogic.GatherColor(record, mine)
		i = setLine(frame, i, GATHER_SAY[colour] or "", GATHER_COLORS[colour])
	end
	if lv then
		i = setLine(
			frame,
			i,
			string.format(
				"|cffff8040Orange|r %d   |cffffff00Yellow|r %d   |cff40c040Green|r %d   |cff999999Gray|r %d",
				lv[1],
				lv[2],
				lv[3],
				lv[4]
			),
			WHITE
		)
	end
	if record.fishing and need > 300 then
		i = setLine(frame, i, "Above 300: use a lure (it adds to your skill) to fish here.", ORANGE)
	end
	local seen = record.seen
	if record.fishing then
		i = setLine(frame, i, " ")
		i = setLine(frame, i, "From skill " .. need .. " every cast here catches fish (no junk).", WHITE)
		i = setLine(frame, i, "Every catch can give a skill point, wherever you fish.", GRAY)
	elseif record.smelt then
		i = setLine(frame, i, " ")
		i = setLine(frame, i, "Smelt at any forge. It uses:", GOLD, "GameFontNormalSmall")
		for _, reagent in ipairs(record.reagents or {}) do
			i = setLine(frame, i, (reagent.amount or 1) .. "x " .. itemName(reagent.itemID), WHITE, nil, 10)
		end
		i = setLine(frame, i, record.note or "Learned from a mining trainer.", GRAY)
		i = setLine(frame, i, "Smelting gives Mining skill while it is not gray.", GRAY)
	else
		i = setLine(frame, i, " ")
		i = setLine(frame, i, "Where:", GOLD, "GameFontNormalSmall")
		if type(seen) == "table" and type(seen.zones) == "table" and #seen.zones > 0 then
			i = setLine(frame, i, "Seen in WoW Forever: " .. table.concat(seen.zones, ", "), GREEN)
		end
		if record.zones then
			i = setLine(frame, i, record.zones, WHITE)
		end
	end
	if record.item then
		i = setLine(frame, i, " ")
		i = setLine(frame, i, "You get:", GOLD, "GameFontNormalSmall")
		i = itemLine(frame, i, record.item, TEACH_BUTTON, nil, record.leather, false)
	end
	i = setLine(frame, i, " ")
	if type(seen) == "table" and seen.skill then
		setLine(frame, i, "Skill needed seen in WoW Forever: " .. seen.skill, GREEN)
	else
		i = setLine(frame, i, "Classic data. WoW Forever may differ.", GRAY)
		if view.key == "herbalism" or view.key == "mining" then
			setLine(frame, i, "Hover a herb or vein in the world and MerrinxUI notes it.", GRAY)
		end
	end
end

function Detail:Show(frame, record, view)
	if type(frame) ~= "table" or type(record) ~= "table" then
		return
	end
	clearAll(frame)
	view = view or {}
	if record.gather then
		renderGatherDetail(frame, record, view)
	else
		renderRecipeDetail(frame, record, view)
	end
end

function Detail:Clear(frame, message)
	if type(frame) ~= "table" then
		return
	end
	clearAll(frame)
	setLine(frame, 1, message or "Select a recipe on the left.", GRAY)
end

function Detail:Spec(recipeID)
	return ns.ProfessionRecipeSpecData[recipeID]
end

function Detail:FavorIcon(recipeID)
	local cost = favorCost(recipeID)
	if cost then
		return cost.icon
	end
	local entry = ns.ProfessionRecipeReputationData[recipeID]
	if type(entry) == "table" and isTradeFaction(entry[1]) then
		return FAVOR_ICON
	end
	return nil
end

function Detail:Enable(moduleOwner)
	owner = moduleOwner
end

function Detail:Disable()
	owner = nil
end

function Detail:Update() end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "detail: data",
			run = function()
				local repCount, specCount = 0, 0
				for _ in pairs(ns.ProfessionRecipeReputationData) do
					repCount = repCount + 1
				end
				for _ in pairs(ns.ProfessionRecipeSpecData) do
					specCount = specCount + 1
				end
				if repCount > 0 and specCount > 0 then
					return "PASS", repCount, specCount
				end
				return "FAIL", repCount, specCount
			end,
		},
	}
end)
