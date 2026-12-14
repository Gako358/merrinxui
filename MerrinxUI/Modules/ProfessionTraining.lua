local addonName, ns = ...

local TrainingLogic = ns.ProfessionTrainingLogic

local Training = {}
ns.ProfessionTraining = Training

Training.ICON = "Interface\\Icons\\INV_Misc_Book_11"

local ROW = 16
local MAX_ROWS = 60

local COLORS = {
	text = { 1, 1, 1 },
	dim = { 0.6, 0.6, 0.6 },
	good = { 0.3, 0.85, 0.35 },
	head = { 1, 0.82, 0 },
	current = { 1, 0.72, 0.28 },
	done = { 0.55, 0.78, 0.55 },
	seen = { 0.55, 0.8, 1 },
}

local owner
local mapIds

local function faction()
	if type(UnitFactionGroup) ~= "function" then
		return "A"
	end
	local ok, group = pcall(UnitFactionGroup, "player")
	if not ok or issecretvalue(group) or group ~= "Horde" then
		return "A"
	end
	return "H"
end

local function round1(v)
	return math.floor(v * 1000 + 0.5) / 10
end

local function trainerPosition()
	local zone
	if type(GetRealZoneText) == "function" then
		local ok, z = pcall(GetRealZoneText)
		if ok and type(z) == "string" and not issecretvalue(z) and z ~= "" then
			zone = z
		end
	end
	if zone == nil and type(GetZoneText) == "function" then
		local ok, z = pcall(GetZoneText)
		if ok and type(z) == "string" and not issecretvalue(z) and z ~= "" then
			zone = z
		end
	end

	local x, y
	if type(C_Map) == "table" and type(C_Map.GetBestMapForUnit) == "function" then
		local okMap, mapID = pcall(C_Map.GetBestMapForUnit, "player")
		if okMap and type(mapID) == "number" then
			if type(C_Map.GetMapInfo) == "function" then
				local okInfo, info = pcall(C_Map.GetMapInfo, mapID)
				if
					okInfo
					and type(info) == "table"
					and type(info.name) == "string"
					and not issecretvalue(info.name)
				then
					zone = info.name
				end
			end
			if type(C_Map.GetPlayerMapPosition) == "function" then
				local okPos, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
				if okPos and type(pos) == "table" and type(pos.GetXY) == "function" then
					local okXY, px, py = pcall(pos.GetXY, pos)
					if
						okXY
						and type(px) == "number"
						and type(py) == "number"
						and not issecretvalue(px)
						and not issecretvalue(py)
						and px > 0
					then
						x, y = round1(px), round1(py)
					end
				end
			end
		end
	end

	return zone, x, y
end

local function scanTrainer()
	if owner == nil or type(owner.db) ~= "table" or type(GetNumTrainerServices) ~= "function" then
		return
	end

	local okName, who = pcall(UnitName, "npc")
	if not okName or type(who) ~= "string" or issecretvalue(who) then
		return
	end

	local okCount, count = pcall(GetNumTrainerServices)
	if not okCount or type(count) ~= "number" then
		return
	end

	local zone, x, y
	for i = 1, count do
		local id
		if type(C_TooltipInfo) == "table" and type(C_TooltipInfo.GetTrainerService) == "function" then
			local okData, data = pcall(C_TooltipInfo.GetTrainerService, i)
			if okData and type(data) == "table" and not issecretvalue(data.id) then
				id = tonumber(data.id)
			end
		end

		local okInfo, name, sub = pcall(GetTrainerServiceInfo, i)
		if okInfo and not issecretvalue(name) and not issecretvalue(sub) then
			local key, rank = TrainingLogic.RankOfService(id, name, sub)
			if key and rank and rank >= 2 then
				if zone == nil then
					zone, x, y = trainerPosition()
				end
				TrainingLogic.RememberTrainer(owner.db.global.trainingSeen, key, rank, who, zone, x, y)
			end
		end
	end
end

local function mapIDByName(zone)
	if type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" or type(zone) ~= "string" then
		return nil
	end
	if mapIds == nil then
		mapIds = {}
		local function scan(from, to)
			for id = from, to do
				local ok, info = pcall(C_Map.GetMapInfo, id)
				if
					ok
					and type(info) == "table"
					and type(info.name) == "string"
					and not issecretvalue(info.name)
					and mapIds[info.name] == nil
					and (info.mapType == nil or info.mapType == 3)
				then
					mapIds[info.name] = id
				end
			end
		end
		scan(1400, 1460)
		scan(1, 1399)
	end
	return mapIds[zone] or (zone == "Stormwind" and mapIds["Stormwind City"]) or nil
end

function Training:Pin(place)
	if type(place) ~= "table" or type(place.x) ~= "number" then
		return false
	end

	local text = string.format("%s, %s (%.1f, %.1f)", place.name, place.zone or "?", place.x, place.y)
	local map = mapIDByName(place.zone)
	local ok = false

	if
		map ~= nil
		and type(UiMapPoint) == "table"
		and type(UiMapPoint.CreateFromCoordinates) == "function"
		and type(C_Map) == "table"
		and type(C_Map.SetUserWaypoint) == "function"
	then
		local can = true
		if type(C_Map.CanSetUserWaypointOnMap) == "function" then
			local okCan, allowed = pcall(C_Map.CanSetUserWaypointOnMap, map)
			can = okCan and allowed ~= false
		end
		if can then
			local okPoint, point = pcall(UiMapPoint.CreateFromCoordinates, map, place.x / 100, place.y / 100)
			if okPoint and point ~= nil and pcall(C_Map.SetUserWaypoint, point) then
				ok = true
				if type(C_SuperTrack) == "table" and type(C_SuperTrack.SetSuperTrackedUserWaypoint) == "function" then
					pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
				end
			end
		end
	end

	ns.addon:Print((ok and "Map pin set: " or "") .. text)
	return ok
end

local function createRow(panel, index)
	local row = panel.rows[index]
	if row then
		return row
	end

	row = CreateFrame("Button", nil, panel.content)
	row:SetHeight(ROW)

	row.bg = row:CreateTexture(nil, "BACKGROUND")
	row.bg:SetAllPoints(row)
	row.bg:SetColorTexture(1, 0.72, 0.28, 0.12)
	row.bg:Hide()

	row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
	row.text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
	row.text:SetJustifyH("LEFT")
	row.text:SetWordWrap(false)

	row.hl = row:CreateTexture(nil, "HIGHLIGHT")
	row.hl:SetAllPoints(row)
	row.hl:SetColorTexture(1, 1, 1, 0.08)

	row:SetScript("OnClick", function(self)
		if self.place then
			Training:Pin(self.place)
		end
	end)
	row:SetScript("OnEnter", function(self)
		if not self.place or self.place.x == nil then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(self.place.name)
		GameTooltip:AddLine(
			string.format("%s (%.1f, %.1f)", self.place.zone or "?", self.place.x, self.place.y),
			1,
			1,
			1
		)
		if self.place.seen then
			GameTooltip:AddLine("You have been at this trainer in Forever.", 0.55, 0.8, 1)
		end
		GameTooltip:AddLine("Click: put a pin on your map.", 1, 0.72, 0.28)
		GameTooltip:Show()
	end)
	row:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	panel.rows[index] = row
	return row
end

local function renderLines(panel, lines)
	for i, line in ipairs(lines) do
		if i > MAX_ROWS then
			break
		end
		local row = createRow(panel, i)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", panel.content, "TOPLEFT", line.indent, -(i - 1) * ROW)
		row:SetPoint("RIGHT", panel.content, "RIGHT", 0, 0)
		row.text:SetText(line.text)
		local color = COLORS[line.colorKey] or COLORS.text
		row.text:SetTextColor(color[1], color[2], color[3])
		row.place = (line.place and line.place.x ~= nil) and line.place or nil
		row.bg:SetShown(line.current == true)
		row:EnableMouse(row.place ~= nil)
		row:Show()
	end
	for i = #lines + 1, #panel.rows do
		panel.rows[i]:Hide()
	end
	panel.contentHeight = math.min(#lines, MAX_ROWS) * ROW
	panel.content:SetHeight(math.max(10, panel.contentHeight))
	panel.scroll = 0
	if panel.SetVerticalScroll then
		panel:SetVerticalScroll(0)
	end
end

function Training:CreatePanel(parent)
	local panel = CreateFrame("ScrollFrame", nil, parent)
	panel.content = CreateFrame("Frame", nil, panel)
	panel.content:SetSize(10, 10)
	panel:SetScrollChild(panel.content)
	panel.rows = {}
	panel.scroll = 0
	panel:EnableMouseWheel(true)
	panel:SetScript("OnMouseWheel", function(frame, delta)
		local height = frame.GetHeight and frame:GetHeight() or 0
		local max = math.max(0, (frame.contentHeight or 0) - height)
		frame.scroll = math.min(max, math.max(0, (frame.scroll or 0) - delta * ROW * 3))
		if frame.SetVerticalScroll then
			frame:SetVerticalScroll(frame.scroll)
		end
	end)
	panel:Hide()
	return panel
end

function Training:Render(panel, key)
	if panel == nil or type(panel.content) ~= "table" then
		return
	end

	local width = panel.GetWidth and panel:GetWidth() or 300
	if type(width) ~= "number" or width < 50 then
		width = 300
	end
	panel.content:SetWidth(width)

	local def = ns.ProfessionCatalogLogic and ns.ProfessionCatalogLogic.ByKey(key)
	local name = (def and def.name) or key

	local rank, skill, cap = 0, nil, nil
	if owner ~= nil and type(owner.KnownSkills) == "function" then
		local ok, known = pcall(owner.KnownSkills, owner)
		if ok and type(known) == "table" then
			local info = known[key]
			if type(info) == "table" then
				skill, cap = info.skill, info.maxSkill
				rank = TrainingLogic.RankFromMaxSkill(cap)
			end
		end
	end

	local shipped = ns.ProfessionTrainingData and ns.ProfessionTrainingData[key]
	local seen
	if owner ~= nil and type(owner.db) == "table" and type(owner.db.global) == "table" then
		seen = owner.db.global.trainingSeen[key]
	end
	local steps = TrainingLogic.Steps(shipped, seen, faction())

	renderLines(panel, TrainingLogic.Lines(name, rank, skill, cap, steps))
end

local events = CreateFrame("Frame")
events:SetScript("OnEvent", function()
	pcall(scanTrainer)
end)

function Training:Enable(mod)
	owner = mod
	events:RegisterEvent("TRAINER_SHOW")
end

function Training:Disable()
	events:UnregisterEvent("TRAINER_SHOW")
	owner = nil
end

function Training:Update() end

ns.Debug:RegisterChecks("Professions", function()
	return {
		{
			name = "training: data",
			run = function()
				local data = ns.ProfessionTrainingData
				if type(data) ~= "table" then
					return "FAIL", "no data"
				end
				local count = 0
				for _, ranks in pairs(data) do
					if type(ranks) == "table" and ranks[2] and ranks[3] and ranks[4] then
						count = count + 1
					end
				end
				if count == 12 then
					return "PASS", count
				end
				return "FAIL", count
			end,
		},
		{
			name = "training: seen",
			run = function()
				if owner == nil or type(owner.db) ~= "table" then
					return "SKIP", "not enabled"
				end
				local total = 0
				for _, ranks in pairs(owner.db.global.trainingSeen or {}) do
					for _, list in pairs(ranks) do
						total = total + #list
					end
				end
				return "INFO", total
			end,
		},
	}
end)
