local addonName, ns = ...

local Logic = ns.FlightLogic
local FlightData = ns.FlightData
local FontLogic = ns.FontLogic

local Flights = ns.addon:NewModule("Flights", "AceEvent-3.0")

local TAXI_SPEED_THRESHOLD = 20

local defaults = {
	profile = {
		enabled = true,
		bar = true,
		tooltip = true,
		barPosition = { point = "TOP", x = 0, y = -120 },
	},
	global = {
		times = {},
		factor = nil,
		pace = nil,
	},
}

local function api(name)
	return type(name) == "function"
end

local function nodeName(slot)
	if not api(TaxiNodeName) then
		return nil
	end
	local name = TaxiNodeName(slot)
	return type(name) == "string" and name or nil
end

local function currentNodeSlot()
	if not (api(NumTaxiNodes) and api(TaxiNodeGetType)) then
		return nil
	end
	for slot = 1, NumTaxiNodes() do
		if TaxiNodeGetType(slot) == "CURRENT" then
			return slot
		end
	end
	return nil
end

local function distance(fromSlot, toSlot)
	if not api(TaxiNodePosition) then
		return nil
	end
	local ax, ay = TaxiNodePosition(fromSlot)
	local bx, by = TaxiNodePosition(toSlot)
	if not (ax and ay and bx and by) then
		return nil
	end
	return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
end

function Flights:NodeID(slot)
	if type(slot) ~= "number" then
		return nil
	end

	if api(GetTaxiMapID) then
		local mapID = GetTaxiMapID()
		if mapID ~= self.slotMapID then
			self.slotMapID = mapID
			wipe(self.slotIDs)
			if mapID and type(C_TaxiMap) == "table" and api(C_TaxiMap.GetAllTaxiNodes) then
				local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
				if ok and type(nodes) == "table" then
					for _, node in ipairs(nodes) do
						if type(node) == "table" and node.slotIndex and node.nodeID then
							self.slotIDs[node.slotIndex] = node.nodeID
						end
					end
				end
			end
		end
	end

	local id = self.slotIDs[slot]
	if id then
		return id
	end

	local name = nodeName(slot)
	if not name then
		return nil
	end

	local byName = FlightData and FlightData.NODES
	if type(byName) ~= "table" then
		return nil
	end
	return byName[name]
end

function Flights:NodeKey(fromNodeID, toNodeID, fromName, toName)
	if fromNodeID and toNodeID then
		return tostring(fromNodeID) .. ">" .. tostring(toNodeID)
	end
	if type(fromName) == "string" and fromName ~= "" and type(toName) == "string" and toName ~= "" then
		return fromName .. ">" .. toName
	end
	return nil
end

function Flights:RouteRawSeconds(toSlot, fromNodeID, toNodeID)
	local paths = FlightData and FlightData.PATHS
	if type(paths) ~= "table" then
		return nil
	end

	if api(GetNumRoutes) and api(TaxiGetNodeSlot) then
		local routeCount = GetNumRoutes(toSlot)
		if type(routeCount) == "number" and routeCount > 0 then
			local hops = {}
			for route = 1, routeCount do
				local fromSlot = TaxiGetNodeSlot(toSlot, route, true)
				local nextSlot = TaxiGetNodeSlot(toSlot, route, false)
				local hopFrom = self:NodeID(fromSlot)
				local hopTo = self:NodeID(nextSlot)
				if not (hopFrom and hopTo) then
					hops = nil
					break
				end
				hops[#hops + 1] = { hopFrom, hopTo }
			end
			if hops then
				local routeSeconds = Logic.RouteSeconds(paths, hops)
				if routeSeconds then
					return routeSeconds
				end
			end
		end
	end

	local pathSeconds = Logic.PathSeconds(paths, fromNodeID, toNodeID)
	if not pathSeconds then
		return nil
	end
	return pathSeconds + Logic.OVERHEAD
end

function Flights:ChoiceForSlot(slot)
	local fromSlot = currentNodeSlot()
	if not fromSlot or fromSlot == slot then
		return nil
	end

	local fromName = nodeName(fromSlot)
	local toName = nodeName(slot)
	local fromNodeID = self:NodeID(fromSlot)
	local toNodeID = self:NodeID(slot)
	local key = self:NodeKey(fromNodeID, toNodeID, fromName, toName)
	if key == nil then
		return nil
	end

	local raw = self:RouteRawSeconds(slot, fromNodeID, toNodeID)
	local dist = distance(fromSlot, slot)
	local est, about = Logic.Estimate(self.db.global, key, raw, dist)

	return {
		key = key,
		from = fromName,
		to = toName,
		raw = raw,
		dist = dist,
		est = est,
		about = about,
	}
end

function Flights:CreateBar()
	if self.bar then
		return
	end

	local frame = CreateFrame("Frame", addonName .. "FlightTimer", UIParent, "BackdropTemplate")
	frame:SetSize(150, 20)
	frame:SetClampedToScreen(true)
	frame:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	frame:SetBackdropColor(0, 0, 0, 0.6)
	frame:SetBackdropBorderColor(0, 0, 0, 1)
	frame:Hide()

	local status = CreateFrame("StatusBar", nil, frame)
	status:SetPoint("TOPLEFT", 1, -1)
	status:SetPoint("BOTTOMRIGHT", -1, 1)
	status:SetMinMaxValues(0, 1)
	status:SetValue(1)
	status:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	status:SetStatusBarColor(1, 0.78, 0.25, 0.9)

	local text = frame:CreateFontString(nil, "OVERLAY")
	text:SetPoint("CENTER")

	frame:SetScript("OnEnter", function(owner)
		local flight = self.flight
		if not flight then
			return
		end
		GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
		if type(flight.to) == "string" and flight.to ~= "" then
			GameTooltip:AddLine(flight.to, 1, 0.82, 0)
		end
		if flight.est then
			local elapsed = (GetTime and GetTime() or 0) - flight.start
			local left = math.max(0, flight.est - elapsed)
			GameTooltip:AddLine((flight.about and "~" or "") .. Logic.Format(left), 1, 1, 1)
		end
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)

	self.bar = frame
	self.barStatus = status
	self.barText = text

	ns.Mover:Register(frame, "Flight timer", function()
		return self.db.profile.barPosition
	end)
end

function Flights:LayoutBar()
	if not self.bar then
		return
	end
	ns.Media:SetStatusBarTexture(self.barStatus, FontLogic.GLOBAL)
	ns.Media:SetFont(self.barText, FontLogic.GLOBAL, 12, "OUTLINE")
	ns.Mover:Apply(self.bar)
end

function Flights:RenderBar(elapsed)
	if not self.bar then
		return
	end
	if not self:IsEnabled() or not self.db.profile.bar then
		self.bar:Hide()
		return
	end

	local flight = self.flight
	if not (flight and flight.est) then
		self.bar:Hide()
		return
	end

	elapsed = elapsed or ((GetTime and GetTime() or 0) - flight.start)
	local left = math.max(0, flight.est - elapsed)
	self.barText:SetText((flight.about and "~" or "") .. Logic.Format(left))
	self.barStatus:SetMinMaxValues(0, math.max(flight.est, 1))
	self.barStatus:SetValue(left)
	self.bar:Show()
end

function Flights:StopTicker()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function Flights:FinishFlight(skipKeep)
	self:StopTicker()
	if self.bar then
		self.bar:Hide()
	end

	local flight = self.flight
	self.flight = nil
	if not flight or skipKeep then
		return
	end

	local elapsed = (GetTime and GetTime() or 0) - flight.start
	Logic.Landed(self.db.global, flight, elapsed)
end

function Flights:Tick()
	local flight = self.flight
	if not flight then
		return
	end

	local elapsed = (GetTime and GetTime() or 0) - flight.start
	local speed = api(GetUnitSpeed) and GetUnitSpeed("player") or nil
	if type(speed) == "number" and speed >= TAXI_SPEED_THRESHOLD then
		flight.fast = true
	end

	local offTaxi = api(UnitOnTaxi) and not UnitOnTaxi("player")
	local offBySpeed = flight.fast and type(speed) == "number" and speed < TAXI_SPEED_THRESHOLD
	if offTaxi or offBySpeed then
		self:FinishFlight(false)
		return
	end

	if flight.est and elapsed > flight.est + 15 then
		self:FinishFlight(true)
		return
	end

	self:RenderBar(elapsed)
end

function Flights:StopWaiting()
	if self.waitTicker then
		self.waitTicker:Cancel()
		self.waitTicker = nil
	end
end

function Flights:StartFlight()
	if not (self.picked and self:IsEnabled()) then
		return
	end

	self:StopWaiting()
	self.flight = self.picked
	self.picked = nil
	self.flight.start = GetTime and GetTime() or 0
	self.flight.fast = false
	self:RenderBar(0)

	self:StopTicker()
	if type(C_Timer) == "table" and api(C_Timer.NewTicker) then
		self.ticker = C_Timer.NewTicker(1, function()
			self:Tick()
		end)
	end
end

function Flights:OnTakeTaxiNode(slot)
	if not self:IsEnabled() then
		return
	end
	self.picked = self:ChoiceForSlot(slot)
	self:StopWaiting()
	-- UnitOnTaxi is usually still false when PLAYER_CONTROL_LOST fires, so poll until the taxi starts.
	if self.picked and type(C_Timer) == "table" and api(C_Timer.NewTicker) then
		self.waitTicker = C_Timer.NewTicker(0.2, function()
			if api(UnitOnTaxi) and UnitOnTaxi("player") then
				self:StartFlight()
			end
		end, 50)
	end
end

function Flights:AppendTooltip(slot)
	if not self:IsEnabled() or not self.db.profile.tooltip then
		return
	end
	local choice = self:ChoiceForSlot(slot)
	if not (choice and choice.est) then
		return
	end
	GameTooltip:AddLine("Flight time: " .. (choice.about and "about " or "") .. Logic.Format(choice.est), 1, 0.82, 0)
	GameTooltip:Show()
end

function Flights:HookTaxiButtons()
	if not TaxiFrame then
		return
	end
	for slot = 1, (api(NumTaxiNodes) and NumTaxiNodes() or 0) do
		local button = _G["TaxiButton" .. slot]
		if button and not self.hookedButtons[button] then
			self.hookedButtons[button] = true
			button:HookScript("OnEnter", function(btn)
				self:AppendTooltip(btn:GetID())
			end)
		end
	end
end

function Flights:PinSlot(pin)
	if type(pin) ~= "table" then
		return nil
	end
	local data
	if type(pin.GetTaxiNodeData) == "function" then
		data = pin:GetTaxiNodeData()
		if type(data) == "table" then
			return data.slotIndex or data.nodeIndex or data.nodeSlotIndex
		end
	end
	data = pin.taxiNodeData
	if type(data) == "table" then
		return data.slotIndex or data.nodeIndex or data.nodeSlotIndex
	end
	return pin.slotIndex or pin.nodeIndex
end

function Flights:HookFlightMapPins()
	if not (FlightMapFrame and FlightMapFrame.pinPools and type(FlightMapFrame.pinPools.GetPool) == "function") then
		return
	end
	local pool = FlightMapFrame.pinPools:GetPool("FlightMap_FlightPointPinTemplate")
	if not (pool and type(pool.EnumerateActive) == "function") then
		return
	end
	for pin in pool:EnumerateActive() do
		if not self.hookedPins[pin] then
			self.hookedPins[pin] = true
			pin:HookScript("OnEnter", function(owner)
				self:AppendTooltip(self:PinSlot(owner))
			end)
		end
	end
end

function Flights:HookTooltipSources()
	if TaxiFrame and not self.hookedTaxiFrame then
		self.hookedTaxiFrame = true
		TaxiFrame:HookScript("OnShow", function()
			self:HookTaxiButtons()
		end)
		self:HookTaxiButtons()
	end

	if FlightMapFrame and not self.hookedFlightMapFrame then
		self.hookedFlightMapFrame = true
		FlightMapFrame:HookScript("OnShow", function()
			self:HookFlightMapPins()
		end)
		self:HookFlightMapPins()
	end
end

function Flights:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Flights", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.slotIDs = {}
	self.hookedButtons = setmetatable({}, { __mode = "k" })
	self.hookedPins = setmetatable({}, { __mode = "k" })
	self.picked = nil
	self.flight = nil
	self:CreateBar()
	self:LayoutBar()
	if hooksecurefunc and api(TakeTaxiNode) then
		hooksecurefunc("TakeTaxiNode", function(slot)
			self:OnTakeTaxiNode(slot)
		end)
	end
end

function Flights:OnEnable()
	self:RegisterEvent("PLAYER_CONTROL_LOST")
	self:RegisterEvent("PLAYER_CONTROL_GAINED")
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:RegisterEvent("TAXIMAP_OPENED", "HookTooltipSources")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", function()
		self:RenderBar()
	end)
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "LayoutBar")
	self:HookTooltipSources()
	self:LayoutBar()
end

function Flights:OnDisable()
	self:StopWaiting()
	self.picked = nil
	self:FinishFlight(true)
	if self.bar then
		self.bar:Hide()
	end
end

function Flights:PLAYER_CONTROL_LOST()
	if api(UnitOnTaxi) and UnitOnTaxi("player") then
		self:StartFlight()
	end
end

function Flights:PLAYER_CONTROL_GAINED()
	if self.flight and (not api(UnitOnTaxi) or not UnitOnTaxi("player")) then
		self:FinishFlight(false)
	end
end

function Flights:PLAYER_ENTERING_WORLD()
	if self.flight and (not api(UnitOnTaxi) or not UnitOnTaxi("player")) then
		self:FinishFlight(false)
	end
	self.picked = nil
end

function Flights:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:LayoutBar()
			self:RenderBar()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Flights:GetTabOptions()
	local f = self
	local function get(key)
		return function()
			return f.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			f.db.profile[key] = value
			f:Refresh()
		end
	end

	return {
		type = "group",
		name = "Flights",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				desc = "Tracks and learns flight times",
				get = get("enabled"),
				set = set("enabled"),
			},
			bar = {
				type = "toggle",
				name = "Countdown bar",
				order = 2,
				desc = "Shows time remaining while on a taxi",
				get = get("bar"),
				set = set("bar"),
			},
			tooltip = {
				type = "toggle",
				name = "Tooltip times",
				order = 3,
				desc = "Shows estimated flight time on flight-map nodes",
				get = get("tooltip"),
				set = set("tooltip"),
			},
		},
	}
end

function Flights:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					TakeTaxiNode = TakeTaxiNode,
					TaxiNodeName = TaxiNodeName,
					NumTaxiNodes = NumTaxiNodes,
					TaxiNodeGetType = TaxiNodeGetType,
					TaxiNodePosition = TaxiNodePosition,
					GetTaxiMapID = GetTaxiMapID,
					GetNumRoutes = GetNumRoutes,
					TaxiGetNodeSlot = TaxiGetNodeSlot,
					C_TaxiMap = type(C_TaxiMap) == "table" and C_TaxiMap.GetAllTaxiNodes,
					UnitOnTaxi = UnitOnTaxi,
					GetUnitSpeed = GetUnitSpeed,
					TaxiFrame = TaxiFrame and true,
					FlightMapFrame = FlightMapFrame and true,
				}) do
					local ok = (name == "TaxiFrame" or name == "FlightMapFrame") and fn or type(fn) == "function"
					if not ok then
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
			name = "flight",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if not self.flight then
					local learned = 0
					for _ in pairs(self.db.global.times) do
						learned = learned + 1
					end
					return "INFO", "idle", learned, self.db.global.factor, self.db.global.pace
				end
				return "INFO", self.flight.key, self.flight.est, self.flight.about == true
			end,
		},
	}
end
