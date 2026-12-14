local addonName, ns = ...

local ROW_HEIGHT = 18
local MAX_ROWS = 30
local ICON_PREFIX = "Interface\\Icons\\"
local BOOK_ICON = "Interface\\Icons\\INV_Misc_Book_09"

local WHITE = { 1, 1, 1 }
local GRAY = { 0.6, 0.6, 0.6 }
local GREEN = { 0.25, 0.75, 0.25 }
local RED = { 1, 0.25, 0.25 }
local QUALITY = {
	[0] = { 0.62, 0.62, 0.62 },
	[1] = { 1, 1, 1 },
	[2] = { 0.12, 1, 0 },
	[3] = { 0, 0.44, 0.87 },
	[4] = { 0.64, 0.21, 0.93 },
	[5] = { 1, 0.5, 0 },
}
local GATHER_COLORS = {
	red = { 1, 0.25, 0.25 },
	orange = { 1, 0.5, 0.25 },
	yellow = { 1, 1, 0 },
	green = { 0.25, 0.75, 0.25 },
	gray = { 0.55, 0.55, 0.55 },
	white = { 1, 1, 1 },
}
local FILTER_RECIPES = { known = "Known", missing = "Not learned", all = "All" }
local FILTER_GATHER = { known = "Can gather", missing = "Not yet", all = "All" }

local CRAFTING_PART_NAMES = {
	"RecipeList",
	"SchematicForm",
	"CreateButton",
	"CreateAllButton",
	"CreateMultipleInputBox",
	"ViewGuildCraftersButton",
}

local Book = {}
ns.ProfessionRecipeBook = Book

local owner
local book, tab
local hiddenFrames = setmetatable({}, { __mode = "k" })
local wasShown = {}
local textCache = setmetatable({}, { __mode = "k" })
local qualityCache = setmetatable({}, { __mode = "k" })
local waitingItems = false

local state = {
	filter = "missing",
	search = "",
	sort = "skill",
	offset = 0,
	selected = nil,
	records = {},
	shown = {},
	key = nil,
	chosenKey = nil,
	mode = "detail",
	gather = false,
	hasProfession = false,
	skill = nil,
	openAtShow = nil,
}

local function itemIcon(itemID)
	if C_Item and type(C_Item.GetItemIconByID) == "function" then
		local ok, icon = pcall(C_Item.GetItemIconByID, itemID)
		if ok and icon then
			return icon
		end
	end
	return "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function nameOf(itemID)
	if owner == nil then
		return nil
	end
	local name, loaded = owner:ItemName(itemID)
	if loaded ~= true then
		waitingItems = true
		return nil
	end
	return name
end

local function specOf(recipeID)
	if type(ns.ProfessionRecipeDetail) ~= "table" then
		return nil
	end
	return ns.ProfessionRecipeDetail:Spec(recipeID)
end

local function searchTextOf(record)
	local cached = textCache[record]
	if cached then
		return cached
	end
	local text, complete = ns.ProfessionBookLogic.SearchText(record, nameOf, specOf)
	if complete then
		textCache[record] = text
	end
	return text
end

local function profitShown()
	return owner ~= nil
		and owner:Feature("profitTags")
		and type(ns.ProfessionEconomy) == "table"
		and ns.ProfessionEconomy:Available()
end

local function filtered()
	local showProfit = profitShown()
	local function profitOf(record)
		if showProfit and not record.gather then
			return ns.ProfessionEconomy:RecordProfit(record)
		end
		return nil
	end
	return ns.ProfessionBookLogic.Filter(state.records, state.filter, state.search, searchTextOf, state.sort, profitOf)
end

local function madeItem(record)
	if record.gather then
		return record.item
	end
	return type(record.output) == "table" and tonumber(record.output.itemID) or nil
end

local function recipeQuality(record)
	local itemID = madeItem(record)
	if not itemID or record.gather then
		return nil
	end
	local cached = qualityCache[record]
	if cached then
		return cached
	end
	local quality
	if C_Item and type(C_Item.GetItemQualityByID) == "function" then
		local ok, value = pcall(C_Item.GetItemQualityByID, itemID)
		if ok then
			quality = tonumber(value)
		end
	end
	if quality then
		qualityCache[record] = quality
	else
		waitingItems = true
	end
	return quality
end

local function qualityColor(record, dim)
	local c = QUALITY[recipeQuality(record) or 1] or WHITE
	if dim then
		return c[1] * 0.55, c[2] * 0.55, c[3] * 0.55
	end
	return c[1], c[2], c[3]
end

local function listIcon(record)
	if record.fishing then
		return ICON_PREFIX .. "Trade_Fishing"
	end
	local itemID = madeItem(record)
	if itemID then
		return itemIcon(itemID)
	end
	if record.icon then
		return record.icon
	end
	local texture
	if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
		local ok, tex = pcall(C_Spell.GetSpellTexture, record.id)
		if ok then
			texture = tex
		end
	end
	return texture or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function profitTag(copper)
	local tag = ns.ProfessionPriceLogic.ShortTag(copper)
	if copper >= 0 then
		return "|cff4dd95a" .. tag .. "|r"
	end
	return "|cffff5050" .. tag .. "|r"
end

local function loadRecords(key)
	state.records, state.key, state.skill, state.hasProfession = {}, key, nil, false
	state.gather = type(ns.ProfessionGathering) == "table" and ns.ProfessionGathering:IsGathering(key) or false
	if state.gather then
		state.skill = ns.ProfessionGathering:Skill(key)
		state.hasProfession = state.skill ~= nil
		state.records = ns.ProfessionGathering:Records(key) or {}
		return
	end
	if key == nil or owner == nil then
		return
	end
	local view = owner:RecipeView(key)
	if type(view) ~= "table" or type(view.recipes) ~= "table" then
		return
	end
	state.records = view.recipes
	state.skill = view.skill
	state.hasProfession = view.hasProfession == true
end

local function craftingParts(page)
	local parts = {}
	for _, name in ipairs(CRAFTING_PART_NAMES) do
		local part = page[name]
		if type(part) == "table" and type(part.Hide) == "function" and type(part.HookScript) == "function" then
			parts[#parts + 1] = part
		end
	end
	return parts
end

local function keepHidden(frame)
	if hiddenFrames[frame] ~= nil then
		return
	end
	hiddenFrames[frame] = true
	frame:HookScript("OnShow", function(self)
		if book and book:IsShown() then
			self:Hide()
		end
	end)
end

local function hideCrafting()
	local frame = _G.ProfessionsFrame
	local page = type(frame) == "table" and frame.CraftingPage or nil
	if type(page) ~= "table" then
		return
	end
	for _, part in ipairs(craftingParts(page)) do
		keepHidden(part)
		if wasShown[part] == nil then
			wasShown[part] = part:IsShown() == true
		end
		part:Hide()
	end
end

local function restoreCrafting()
	for frame, shown in pairs(wasShown) do
		if shown then
			frame:Show()
		end
	end
	wasShown = {}
	if type(ns.ProfessionEconomy) == "table" and type(ns.ProfessionEconomy.Refresh) == "function" then
		pcall(ns.ProfessionEconomy.Refresh, ns.ProfessionEconomy)
	end
end

local function paintTab(selected)
	if not tab then
		return
	end
	tab:SetChecked(selected)
	tab.glow:SetShown(selected)
end

local function positionTab()
	if not tab then
		return
	end
	local frame = _G.ProfessionsFrame
	local page = type(frame) == "table" and frame.CraftingPage or nil
	local anchor = type(page) == "table" and page.SchematicForm or nil
	tab:ClearAllPoints()
	if type(anchor) == "table" then
		tab:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", -14, -12)
	end
end

local function createTab(parent)
	local button = CreateFrame("CheckButton", "MerrinxUIRecipeBookTab", parent)
	button:SetSize(36, 36)
	local icon = button:CreateTexture(nil, "ARTWORK")
	local iconID = C_Item and type(C_Item.GetItemIconByID) == "function" and C_Item.GetItemIconByID(249397) or nil
	icon:SetTexture(iconID or BOOK_ICON)
	icon:SetPoint("TOPLEFT", button, "TOPLEFT", 4, -4)
	icon:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -4, 4)
	button.icon = icon
	local glow = button:CreateTexture(nil, "OVERLAY")
	glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	glow:SetBlendMode("ADD")
	glow:SetAllPoints(icon)
	glow:Hide()
	button.glow = glow
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	local highlight = button:GetHighlightTexture()
	if highlight then
		highlight:SetAllPoints(icon)
	end
	button:SetScript("OnClick", function()
		Book:Toggle()
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Recipe Book")
		GameTooltip:AddLine("Every recipe, where to get it and what it costs.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	return button
end

local function attach()
	if owner == nil or tab ~= nil then
		return
	end
	local frame = _G.ProfessionsFrame
	if type(frame) ~= "table" then
		return
	end
	local page = type(frame.CraftingPage) == "table" and frame.CraftingPage or frame
	tab = createTab(page)
	frame:HookScript("OnShow", function()
		if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
			C_Timer.After(0, positionTab)
		else
			positionTab()
		end
	end)
	frame:HookScript("OnHide", function()
		Book:Hide()
	end)
	positionTab()
	Book:Update()
end

local function renderList()
	state.shown = filtered()
	local visible = math.max(1, math.min(MAX_ROWS, math.floor((book.rowArea:GetHeight() or 400) / ROW_HEIGHT)))
	local maxOffset = math.max(0, #state.shown - visible)
	if state.offset > maxOffset then
		state.offset = maxOffset
	end
	local mine = state.skill or 0
	local showProfit = profitShown()
	local anyProfit = false
	for index, row in ipairs(book.rows) do
		local record = index <= visible and state.shown[state.offset + index] or nil
		row.record = record
		if record then
			local need = tonumber(record.requiredSkill)
			local spec = not record.gather and specOf(record.id)
			row.name:SetText((record.name or "?") .. (spec and ("  |cff999999(" .. spec .. ")|r") or ""))
			row.skill:SetText(need and tostring(need) or "")
			if record.gather then
				local colorKey = ns.ProfessionGatheringLogic.GatherColor(record, mine)
				local c = GATHER_COLORS[colorKey] or WHITE
				row.name:SetTextColor(c[1], c[2], c[3])
				if need and need > mine then
					row.skill:SetTextColor(RED[1], RED[2], RED[3])
				else
					row.skill:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
				end
			elseif record.learned then
				row.name:SetTextColor(qualityColor(record))
				row.skill:SetTextColor(GRAY[1], GRAY[2], GRAY[3])
			elseif need and need > mine then
				row.name:SetTextColor(qualityColor(record, true))
				row.skill:SetTextColor(RED[1], RED[2], RED[3])
			else
				row.name:SetTextColor(qualityColor(record))
				row.skill:SetTextColor(GREEN[1], GREEN[2], GREEN[3])
			end
			row.icon:SetTexture(listIcon(record))
			local profit = (showProfit and not record.gather) and ns.ProfessionEconomy:RecordProfit(record) or nil
			row.profit:SetText(profit and profitTag(profit) or "")
			if profit then
				anyProfit = true
			end
			row.name:SetPoint("RIGHT", row, "RIGHT", profit and -100 or -58, 0)
			row.favor:ClearAllPoints()
			row.favor:SetPoint("RIGHT", row, "RIGHT", profit and -80 or -38, 0)
			local favorIcon = not record.gather
				and type(ns.ProfessionRecipeDetail) == "table"
				and ns.ProfessionRecipeDetail:FavorIcon(record.id)
			if favorIcon then
				row.favor:SetTexture(favorIcon)
				row.favor:Show()
			else
				row.favor:Hide()
			end
			row.icon:SetDesaturated(not record.gather and not record.learned and need ~= nil and need > mine)
			row.selected:SetShown(state.selected == record)
			row:Show()
		else
			row:Hide()
		end
	end
	if book.listHead then
		book.listHead.profit:SetShown(anyProfit)
		local skillSorted = state.sort ~= "profit"
		book.listHead.skill.label:SetTextColor(1, skillSorted and 1 or 0.82, skillSorted and 1 or 0)
		book.listHead.profit.label:SetTextColor(1, skillSorted and 0.82 or 1, skillSorted and 0 or 1)
	end
	local info = ns.ProfessionCatalogLogic.ByKey(state.key)
	book.count:SetText(#state.shown .. " " .. (info and info.noun or "recipes"))
	book.title:SetText(
		(info and info.name or state.key or "?") .. (state.gather and " - Gathering" or " - Recipe Book")
	)
	local labels = state.gather and FILTER_GATHER or FILTER_RECIPES
	for key, button in pairs(book.filterButtons) do
		button:SetText(labels[key])
		if key == state.filter then
			button:LockHighlight()
		else
			button:UnlockHighlight()
		end
	end
	for _, button in ipairs(book.professionButtons) do
		button:SetChecked(false)
		button.selectedBorder:SetShown(button.key == state.key)
	end
end

local function render()
	if not book or not book:IsShown() then
		return
	end
	renderList()
	local trainingAllowed = owner ~= nil and owner:Feature("training")
	if book.trainButton then
		book.trainButton:SetShown(trainingAllowed)
	end
	if state.mode == "training" and not trainingAllowed then
		state.mode = "detail"
	end
	local training = state.mode == "training"
	if book.trainButton then
		book.trainButton:SetChecked(false)
		book.trainButton.selectedBorder:SetShown(training)
	end
	if training then
		book.detailFrame:Hide()
		book.training:Show()
		local info = ns.ProfessionCatalogLogic.ByKey(state.key)
		book.title:SetText((info and info.name or state.key or "?") .. " - Where to train")
		if type(ns.ProfessionTraining) == "table" then
			ns.ProfessionTraining:Render(book.training, state.key)
		end
		return
	end
	book.training:Hide()
	book.detailFrame:Show()
	if type(ns.ProfessionRecipeDetail) ~= "table" then
		return
	end
	if state.selected then
		local info = ns.ProfessionCatalogLogic.ByKey(state.key)
		local view = {
			key = state.key,
			name = info and info.name or state.key,
			skill = state.skill,
			hasProfession = state.hasProfession,
			isOpen = owner ~= nil and state.key == owner:OpenKey(),
		}
		ns.ProfessionRecipeDetail:Show(book.detailFrame, state.selected, view)
	else
		local message = state.gather and "Select one on the left." or "Select a recipe on the left."
		ns.ProfessionRecipeDetail:Clear(book.detailFrame, message)
	end
end

local function selectProfession(key)
	state.chosenKey, state.offset, state.selected = key, 0, nil
	loadRecords(key)
	render()
end

local function createButton(parent, text, width)
	local ok, button = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
	if not ok or not button then
		button = CreateFrame("Button", nil, parent)
	end
	button:SetSize(width, 22)
	button:SetText(text)
	return button
end

local function inset(frame)
	if not frame.SetBackdrop then
		return
	end
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		edgeSize = 12,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	frame:SetBackdropColor(0, 0, 0, 0.35)
	frame:SetBackdropBorderColor(0.45, 0.37, 0.24)
end

local function newBackdropFrame(parent)
	local ok, frame = pcall(CreateFrame, "Frame", nil, parent, "BackdropTemplate")
	if not ok or not frame then
		frame = CreateFrame("Frame", nil, parent)
	end
	return frame
end

local function createBook(page)
	local panel = CreateFrame("Frame", "MerrinxUIRecipeBook", page)
	if type(page.RecipeList) == "table" and type(page.SchematicForm) == "table" then
		panel:SetPoint("TOPLEFT", page.RecipeList, "TOPLEFT", 0, 0)
		panel:SetPoint("BOTTOMRIGHT", page.SchematicForm, "BOTTOMRIGHT", 0, 0)
	else
		panel:SetPoint("TOPLEFT", page, "TOPLEFT", 12, -80)
		panel:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -12, 40)
	end
	panel:Hide()

	local left = newBackdropFrame(panel)
	if type(page.RecipeList) == "table" then
		left:SetAllPoints(page.RecipeList)
	else
		left:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
		left:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 0)
		left:SetWidth(370)
	end
	inset(left)

	panel.professionButtons = {}
	for index, profession in ipairs(ns.ProfessionCatalogLogic.PROFESSIONS) do
		local button = CreateFrame("CheckButton", nil, left)
		button:SetSize(26, 26)
		local gather = profession.kind == "gather"
		local col = gather and (index - 9) or (index - 1)
		button:SetPoint("TOPLEFT", left, "TOPLEFT", 8 + col * 30, gather and -38 or -8)
		button:SetNormalTexture(profession.icon)
		button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
		local selected = button:CreateTexture(nil, "OVERLAY")
		selected:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		selected:SetBlendMode("ADD")
		selected:SetSize(48, 48)
		selected:SetPoint("CENTER", button, "CENTER", 0, 0)
		selected:Hide()
		button.selectedBorder = selected
		button.key = profession.key
		button:SetScript("OnClick", function(self)
			selectProfession(self.key)
		end)
		button:SetScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(profession.name)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		panel.professionButtons[index] = button
	end

	local train = CreateFrame("CheckButton", nil, left)
	train:SetSize(26, 26)
	train:SetPoint("TOPLEFT", left, "TOPLEFT", 8 + 4 * 30 + 8, -38)
	train:SetNormalTexture((type(ns.ProfessionTraining) == "table" and ns.ProfessionTraining.ICON) or BOOK_ICON)
	train:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	local trainSelected = train:CreateTexture(nil, "OVERLAY")
	trainSelected:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
	trainSelected:SetBlendMode("ADD")
	trainSelected:SetSize(48, 48)
	trainSelected:SetPoint("CENTER", train, "CENTER", 0, 0)
	trainSelected:Hide()
	train.selectedBorder = trainSelected
	train:SetScript("OnClick", function()
		state.mode = state.mode == "training" and "detail" or "training"
		render()
	end)
	train:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText("Where to train")
		GameTooltip:AddLine(
			"Every rank up to Artisan (300) for the profession you picked: trainer, book or quest, and where they are.",
			1,
			1,
			1,
			true
		)
		GameTooltip:Show()
	end)
	train:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	panel.trainButton = train

	panel.filterButtons = {}
	local filters = { { "known", "Known" }, { "missing", "Not learned" }, { "all", "All" } }
	for index, entry in ipairs(filters) do
		local button = createButton(left, entry[2], 92)
		button:SetPoint("TOPLEFT", left, "TOPLEFT", 8 + (index - 1) * 96, -70)
		button:SetScript("OnClick", function()
			state.filter, state.offset = entry[1], 0
			render()
		end)
		panel.filterButtons[entry[1]] = button
	end

	local okSearch, search = pcall(CreateFrame, "EditBox", nil, left, "SearchBoxTemplate")
	if not okSearch or not search then
		search = CreateFrame("EditBox", nil, left, "InputBoxTemplate")
	end
	search:SetHeight(20)
	search:SetPoint("TOPLEFT", left, "TOPLEFT", 14, -96)
	search:SetPoint("RIGHT", left, "RIGHT", -10, 0)
	search:SetAutoFocus(false)
	panel.search = search
	search:HookScript("OnTextChanged", function(self)
		state.search, state.offset = self:GetText() or "", 0
		render()
	end)

	local head = CreateFrame("Frame", nil, left)
	head:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -121)
	head:SetPoint("RIGHT", left, "RIGHT", -6, 0)
	head:SetHeight(16)
	local function headText(text)
		local fs = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		fs:SetText(text)
		return fs
	end
	local function sortHead(text, nextSort, hint)
		local button = CreateFrame("Button", nil, head)
		button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		button.label:SetText(text)
		button.label:SetPoint("RIGHT", button, "RIGHT", 0, 0)
		button:SetSize(math.max(button.label:GetStringWidth() or 0, 24) + 2, 16)
		local function showHint(self)
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(hint())
			GameTooltip:Show()
		end
		button:SetScript("OnClick", function(self)
			state.sort, state.offset = nextSort(), 0
			renderList()
			showHint(self)
		end)
		button:SetScript("OnEnter", showHint)
		button:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		return button
	end
	head.name = headText("Name")
	head.name:SetPoint("LEFT", head, "LEFT", 4 + ROW_HEIGHT - 2 + 5, 0)
	head.profit = sortHead("Profit", function()
		return "profit"
	end, function()
		return "Sort by profit, most to least"
	end)
	head.profit:SetPoint("RIGHT", head, "RIGHT", -36, 0)
	head.skill = sortHead("Skill", function()
		return state.sort == "skillDesc" and "skill" or "skillDesc"
	end, function()
		return state.sort == "skillDesc" and "Sort by skill, low to high" or "Sort by skill, high to low"
	end)
	head.skill:SetPoint("RIGHT", head, "RIGHT", -6, 0)
	local headLine = head:CreateTexture(nil, "ARTWORK")
	headLine:SetHeight(1)
	headLine:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 2, -1)
	headLine:SetPoint("BOTTOMRIGHT", head, "BOTTOMRIGHT", -2, -1)
	headLine:SetColorTexture(1, 0.82, 0, 0.25)
	panel.listHead = head

	local rowArea = CreateFrame("Frame", nil, left)
	rowArea:SetPoint("TOPLEFT", left, "TOPLEFT", 6, -140)
	rowArea:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -6, 24)
	rowArea:EnableMouseWheel(true)
	rowArea:SetScript("OnMouseWheel", function(_, delta)
		state.offset = math.max(0, state.offset - delta * 3)
		renderList()
	end)
	panel.rowArea = rowArea

	panel.rows = {}
	for index = 1, MAX_ROWS do
		local row = CreateFrame("Button", nil, rowArea)
		row:SetHeight(ROW_HEIGHT)
		row:SetPoint("TOPLEFT", rowArea, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
		row:SetPoint("RIGHT", rowArea, "RIGHT", 0, 0)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		local selected = row:CreateTexture(nil, "BACKGROUND")
		selected:SetAllPoints(row)
		selected:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
		selected:SetVertexColor(1, 0.82, 0, 0.5)
		selected:Hide()
		row.selected = selected
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(ROW_HEIGHT - 2, ROW_HEIGHT - 2)
		row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
		row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
		row.name:SetPoint("RIGHT", row, "RIGHT", -100, 0)
		row.profit = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.profit:SetPoint("RIGHT", row, "RIGHT", -36, 0)
		row.profit:SetWidth(40)
		row.profit:SetJustifyH("RIGHT")
		row.favor = row:CreateTexture(nil, "ARTWORK")
		row.favor:SetSize(ROW_HEIGHT - 4, ROW_HEIGHT - 4)
		row.favor:SetPoint("RIGHT", row, "RIGHT", -38, 0)
		row.favor:Hide()
		row.name:SetJustifyH("LEFT")
		row.name:SetWordWrap(false)
		row.skill = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		row.skill:SetPoint("RIGHT", row, "RIGHT", -6, 0)
		row:SetScript("OnClick", function(self)
			state.selected = self.record
			state.mode = "detail"
			render()
		end)
		panel.rows[index] = row
	end

	panel.count = left:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	panel.count:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 10, 8)

	local right = newBackdropFrame(panel)
	if type(page.SchematicForm) == "table" then
		right:SetAllPoints(page.SchematicForm)
	else
		right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
		right:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", 0, 0)
	end
	inset(right)

	panel.title = right:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	panel.title:SetPoint("TOPLEFT", right, "TOPLEFT", 16, -14)
	panel.title:SetPoint("RIGHT", right, "TOPRIGHT", -68, -21)
	panel.title:SetJustifyH("LEFT")
	panel.title:SetWordWrap(false)

	local detailArea = CreateFrame("Frame", nil, right)
	detailArea:SetPoint("TOPLEFT", right, "TOPLEFT", 16, -40)
	detailArea:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -16, 12)
	panel.detailFrame = type(ns.ProfessionRecipeDetail) == "table" and ns.ProfessionRecipeDetail:Create(detailArea)
	if panel.detailFrame then
		panel.detailFrame:SetAllPoints(detailArea)
	else
		panel.detailFrame = detailArea
	end

	panel.training = type(ns.ProfessionTraining) == "table" and ns.ProfessionTraining:CreatePanel(right)
	if panel.training then
		panel.training:ClearAllPoints()
		panel.training:SetPoint("TOPLEFT", right, "TOPLEFT", 16, -40)
		panel.training:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -16, 12)
	else
		panel.training = CreateFrame("Frame", nil, right)
	end

	return panel
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function(_, event)
	if event == "TRADE_SKILL_SHOW" and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.2, positionTab)
	end
	if book and book:IsShown() then
		local key = owner and owner:OpenKey()
		if key and state.openAtShow and key ~= state.openAtShow then
			Book:Hide()
		else
			hideCrafting()
		end
	end
end)

local itemEvents = CreateFrame("Frame")
local itemsPending = false
itemEvents:SetScript("OnEvent", function(_, event)
	if event ~= "GET_ITEM_INFO_RECEIVED" then
		return
	end
	if not waitingItems or itemsPending then
		return
	end
	itemsPending = true
	local function run()
		itemsPending = false
		waitingItems = false
		render()
	end
	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(0.3, run)
	else
		run()
	end
end)

function Book:Show()
	if owner == nil or owner:Feature("recipeBook") ~= true then
		return
	end
	local frame = _G.ProfessionsFrame
	if type(frame) ~= "table" then
		return
	end
	local page = frame.CraftingPage
	if type(page) ~= "table" or type(page.IsShown) ~= "function" or page:IsShown() ~= true then
		return
	end
	if book == nil then
		book = createBook(page)
	end
	if book == nil then
		return
	end
	local key = state.chosenKey
		or ns.ProfessionBookLogic.DefaultKey(owner:OpenKey(), owner:Snapshots(), ns.ProfessionCatalogLogic.PROFESSIONS)
	loadRecords(key)
	if state.selected ~= nil then
		local found = false
		for _, record in ipairs(state.records) do
			if record == state.selected then
				found = true
				break
			end
		end
		if not found then
			state.selected = nil
		end
	end
	state.openAtShow = owner:OpenKey()
	local level = 10
	if type(page.GetFrameLevel) == "function" then
		level = (page:GetFrameLevel() or 0) + 10
	end
	book:SetFrameLevel(level)
	book:Show()
	hideCrafting()
	paintTab(true)
	itemEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
	render()
end

function Book:Hide()
	itemEvents:UnregisterAllEvents()
	-- book:IsShown() reflects book's own explicit shown flag, not actual
	-- visibility, so this is still true when a parent (CraftingPage or
	-- ProfessionsFrame) hid it first without book:Hide() ever running; OnHide
	-- then would not fire again here since the frame is already invisible.
	local was = book ~= nil and book:IsShown() == true
	if book then
		book:Hide()
	end
	if was then
		paintTab(false)
		state.chosenKey = nil
		restoreCrafting()
	end
end

function Book:Toggle()
	if self:IsShown() then
		self:Hide()
	else
		self:Show()
	end
end

function Book:IsShown()
	return book ~= nil and book:IsShown() == true
end

function Book:Enable(newOwner)
	owner = newOwner
	events:RegisterEvent("TRADE_SKILL_SHOW")
	events:RegisterEvent("TRADE_SKILL_LIST_UPDATE")
	attach()
	self:Update()
end

function Book:Disable()
	events:UnregisterAllEvents()
	self:Hide()
	if tab then
		tab:Hide()
	end
	owner = nil
end

function Book:Update()
	if not tab then
		return
	end
	local shown = owner ~= nil and owner:Feature("recipeBook") == true
	tab:SetShown(shown)
	if not shown then
		self:Hide()
	end
	if book and book:IsShown() then
		render()
	end
end

if type(EventUtil) == "table" and type(EventUtil.ContinueOnAddOnLoaded) == "function" then
	EventUtil.ContinueOnAddOnLoaded("Blizzard_Professions", attach)
end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "book: attach",
			run = function()
				local loaded = type(C_AddOns) == "table"
					and type(C_AddOns.IsAddOnLoaded) == "function"
					and C_AddOns.IsAddOnLoaded("Blizzard_Professions") == true
				if not loaded then
					return "INFO", "Blizzard_Professions not loaded"
				end
				local frame = _G.ProfessionsFrame
				local page = type(frame) == "table" and frame.CraftingPage or nil
				if type(page) ~= "table" or type(page.SchematicForm) ~= "table" or type(page.RecipeList) ~= "table" then
					return "FAIL", "CraftingPage.SchematicForm/RecipeList missing"
				end
				return "INFO", tab ~= nil, book ~= nil
			end,
		},
		{
			name = "book: tab",
			run = function()
				return "INFO", tab ~= nil and tab:IsShown() == true
			end,
		},
	}
end)
