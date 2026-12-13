local addonName, ns = ...

local Logic = ns.FlightLogic
local FontLogic = ns.FontLogic
local FlightData = ns.FlightData
local Bar = ns.FlightBar

local Flights = ns.addon:NewModule("Flights", "AceEvent-3.0")

local TAXI_SPEED_THRESHOLD = 20

local TAXI_ERRORS = {
	"ERR_TAXINOPATHS",
	"ERR_TAXINOSUCHPATH",
	"ERR_TAXINOTENOUGHMONEY",
	"ERR_TAXINOTSTANDING",
	"ERR_TAXINOTVISITED",
	"ERR_TAXINOVENDORNEARBY",
	"ERR_TAXIPLAYERALREADYMOUNTED",
	"ERR_TAXIPLAYERBUSY",
	"ERR_TAXIPLAYERMOVING",
	"ERR_TAXIPLAYERSHAPESHIFTED",
	"ERR_TAXISAMENODE",
	"ERR_TAXITOOFARAWAY",
	"ERR_TAXIUNSPECIFIEDSERVERERROR",
}

local defaults = {
	profile = {
		enabled = true,
		bar = true,
		tooltip = true,
		tooltipDetail = true,
		chat = true,
		arrival = true,
		arrivalPosition = "above",
		tenths = false,
		icon = true,
		width = 220,
		height = 14,
		padding = 3,
		font = FontLogic.GLOBAL,
		fontSize = 12,
		texture = FontLogic.GLOBAL,
		barColor = { r = 0.4, g = 0.75, b = 1 },
		backgroundColor = { r = 0, g = 0, b = 0 },
		textColor = { r = 1, g = 1, b = 1 },
		barPosition = { point = "TOP", x = 0, y = -120 },
	},
	global = {
		routes = {},
		legacy = {},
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

local function isOnTaxi()
	return api(UnitOnTaxi) and UnitOnTaxi("player") and true or false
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

function Flights:RouteNodes(slot, fromSlot)
	local function tok(nodeSlot)
		if type(nodeSlot) ~= "number" then
			return nil
		end
		return self:NodeID(nodeSlot) or nodeName(nodeSlot)
	end

	local nodes
	if api(GetNumRoutes) and api(TaxiGetNodeSlot) then
		local count = GetNumRoutes(slot)
		if type(count) == "number" and count > 0 then
			local candidate, complete = {}, true
			candidate[1] = tok(TaxiGetNodeSlot(slot, 1, true))
			if candidate[1] == nil then
				complete = false
			end
			for route = 1, count do
				candidate[route + 1] = tok(TaxiGetNodeSlot(slot, route, false))
				if candidate[route + 1] == nil then
					complete = false
				end
			end
			if complete then
				nodes = candidate
			end
		end
	end

	if not nodes then
		local from, to = tok(fromSlot), tok(slot)
		if from ~= nil and to ~= nil then
			nodes = { from, to }
		end
	end

	return nodes
end

function Flights:ChoiceForSlot(slot)
	local fromSlot = currentNodeSlot()
	if not fromSlot or fromSlot == slot then
		return nil
	end

	local nodes = self:RouteNodes(slot, fromSlot)
	if not nodes then
		return nil
	end

	local key = Logic.PathKey(nodes)
	local endpoint = Logic.EndpointKey(nodes)
	if not key then
		return nil
	end

	local seed = Logic.SeedSeconds(FlightData and FlightData.PATHS, nodes)
	local dist = distance(fromSlot, slot)
	local est, source = Logic.Estimate(self.db.global, key, endpoint, seed, dist)

	return {
		slot = slot,
		key = key,
		endpoint = endpoint,
		from = nodeName(fromSlot),
		to = nodeName(slot),
		hops = #nodes - 1,
		seed = seed,
		dist = dist,
		est = est,
		source = source,
	}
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

function Flights:AppendTooltip(slot)
	if not self:IsEnabled() or not self.db.profile.tooltip then
		return
	end

	local choice = self:ChoiceForSlot(slot)
	if not choice then
		return
	end

	local text = Logic.TooltipText(choice.est, choice.source, choice.hops, self.db.profile.tooltipDetail)
	if not text then
		return
	end

	GameTooltip:AddLine(text, 1, 0.82, 0)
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

function Flights:StopWaiting()
	if self.waitTicker then
		self.waitTicker:Cancel()
		self.waitTicker = nil
	end
end

function Flights:StopTicker()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function Flights:StartTicker()
	self:StopTicker()
	if not (type(C_Timer) == "table" and api(C_Timer.NewTicker)) then
		return
	end
	local interval = self.db.profile.tenths and 0.1 or 1
	self.ticker = C_Timer.NewTicker(interval, function()
		self:Tick()
	end)
end

function Flights:OnTakeTaxiNode(slot)
	if not self:IsEnabled() or self.flight then
		return
	end

	local choice = self:ChoiceForSlot(slot)
	if not choice then
		self.picked = nil
		self:StopWaiting()
		return
	end

	self.picked = Logic.Pick(self.picked, choice, GetTime())
	self:StopWaiting()
	if type(C_Timer) == "table" and api(C_Timer.NewTicker) then
		self.waitTicker = C_Timer.NewTicker(0.2, function()
			if isOnTaxi() then
				self:StartFlight()
			end
		end, 50)
	end
end

function Flights:StartFlight()
	if not self:IsEnabled() or not Logic.Fresh(self.picked, GetTime()) then
		return
	end

	self:StopWaiting()
	local flight = self.picked
	self.picked = nil
	flight.start = GetTime()
	flight.startedAt = time()
	flight.fast = false
	self.flight = flight
	self.db.char.flight = flight

	self:StartTicker()
	self:Render()
end

function Flights:Tick()
	local flight = self.flight
	if not flight then
		return
	end

	local speed = api(GetUnitSpeed) and GetUnitSpeed("player") or nil
	if type(speed) == "number" and speed >= TAXI_SPEED_THRESHOLD then
		flight.fast = true
	end

	local offTaxi = not isOnTaxi()
	local offBySpeed = flight.fast and type(speed) == "number" and speed < TAXI_SPEED_THRESHOLD
	if offTaxi or offBySpeed then
		self:Finish(false)
		return
	end

	self:Render()
end

function Flights:Finish(discard)
	self:StopTicker()
	local flight = self.flight
	self.flight = nil
	self.db.char.flight = nil
	self:Render()

	if flight and not discard then
		local elapsed = GetTime() - flight.start
		local reason = Logic.Land(self.db.global, flight, elapsed)
		if self.db.profile.chat then
			ns.addon:Print(Logic.LandingText(flight.to, elapsed, reason))
		end
	end
end

function Flights:Interrupt(code)
	if self.flight then
		Logic.Flag(self.flight, code)
	end
end

function Flights:PLAYER_CONTROL_LOST()
	if isOnTaxi() then
		self:StartFlight()
	end
end

function Flights:PLAYER_CONTROL_GAINED()
	if self.flight and not isOnTaxi() then
		self:Finish(false)
	end
end

function Flights:UI_ERROR_MESSAGE(_, errorType, message)
	if issecretvalue(errorType) or issecretvalue(message) then
		return
	end
	if not self.picked or self.flight then
		return
	end

	for _, name in ipairs(TAXI_ERRORS) do
		local text = _G[name]
		if type(text) == "string" and (message == text or (type(errorType) == "string" and errorType == text)) then
			self.picked = nil
			self:StopWaiting()
			return
		end
	end
end

function Flights:PLAYER_ENTERING_WORLD(_, isInitialLogin, isReloadingUi)
	self.picked = nil

	if self.flight then
		Logic.Flag(self.flight, "loading")
		if not isOnTaxi() then
			self:Finish(false)
		end
		return
	end

	local saved = self.db.char.flight
	if not saved then
		return
	end

	local resumed = Logic.Resume(saved, time(), GetTime(), isOnTaxi(), isInitialLogin, isReloadingUi)
	if resumed then
		self.flight = resumed
		self:StartTicker()
		self:Render()
	else
		self.db.char.flight = nil
	end
end

function Flights:Clock()
	local use24 = api(GetCVarBool) and GetCVarBool("timeMgrUseMilitaryTime") == true

	if api(GetCVarBool) and GetCVarBool("timeMgrUseLocalTime") then
		local t = date("*t")
		if type(t) ~= "table" then
			return nil
		end
		return { h = t.hour, m = t.min, s = t.sec, use24 = use24 }
	end

	if api(GetGameTime) then
		local h, m = GetGameTime()
		if type(h) ~= "number" or type(m) ~= "number" then
			return nil
		end
		return { h = h, m = m, s = 0, use24 = use24 }
	end

	return nil
end

function Flights:Render()
	local profile = self.db.profile
	if not self:IsEnabled() or not profile.bar then
		Bar:Hide()
		return
	end

	local flight = self.flight
	if flight then
		local elapsed = GetTime() - flight.start
		local view = Logic.View(flight, elapsed, {
			tenths = profile.tenths,
			clock = profile.arrival and self:Clock() or nil,
		})
		Bar:Render(view)
		return
	end

	if ns.Mover:IsUnlocked() then
		Bar:Render({
			title = "Flight timer, Preview",
			time = "1:23",
			arrival = profile.arrival and "2:32 PM" or nil,
			progress = 0.6,
		})
		return
	end

	Bar:Hide()
end

function Flights:ResetBarPosition()
	self.db.profile.barPosition = { point = "TOP", x = 0, y = -120 }
	Bar:Layout()
	self:Render()
end

function Flights:PrintStatus()
	if not self:IsEnabled() then
		ns.addon:Print("Flights: disabled")
		return
	end

	local flight = self.flight
	if not flight then
		local nRoutes, nLegacy = Logic.Counts(self.db.global)
		ns.addon:Print(string.format("Flights: idle, %d routes learned, %d legacy times", nRoutes, nLegacy))
		return
	end

	local elapsed = GetTime() - flight.start
	local view = Logic.View(flight, elapsed, { tenths = self.db.profile.tenths })

	local line
	if flight.est then
		line = string.format(
			"Flights: to %s, %s elapsed, %s left (%s)",
			view.title,
			Logic.Format(elapsed),
			view.time,
			flight.source
		)
	else
		line = string.format("Flights: to %s, %s elapsed, route not flown yet", view.title, Logic.Format(elapsed))
	end

	if flight.reason then
		line = line .. ", " .. Logic.REASONS[flight.reason]
	end

	ns.addon:Print(line)
end

function Flights:PrintRoutes()
	local lines = Logic.RouteLines(self.db.global)
	if #lines == 0 then
		ns.addon:Print("Flights: no routes learned")
		return
	end

	ns.addon:Print("Flights: " .. #lines .. " routes")
	for _, line in ipairs(lines) do
		ns.addon:Print(line)
	end
end

function Flights:Slash(arg)
	local input = (arg or ""):gsub("%s+", " ")

	if input == "status" then
		self:PrintStatus()
	elseif input == "routes" then
		self:PrintRoutes()
	elseif input == "forget all" then
		Logic.ForgetAll(self.db.global)
		ns.addon:Print("Flights: forgot all learned flight times")
	elseif input == "resetpos" then
		self:ResetBarPosition()
		ns.addon:Print("Flights: bar position reset")
	else
		ns.addon:Print("Usage: /mui flight status|routes|forget all|resetpos")
	end
end

function Flights:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Flights", defaults)
	Logic.Migrate(self.db.global)
	self:SetEnabledState(self.db.profile.enabled)

	self.slotIDs = {}
	self.hookedButtons = setmetatable({}, { __mode = "k" })
	self.hookedPins = setmetatable({}, { __mode = "k" })
	self.picked = nil
	self.flight = nil

	Bar:Init(self)

	if hooksecurefunc and api(TakeTaxiNode) then
		hooksecurefunc("TakeTaxiNode", function(slot)
			self:OnTakeTaxiNode(slot)
		end)
	end
	if hooksecurefunc and api(TaxiRequestEarlyLanding) then
		hooksecurefunc("TaxiRequestEarlyLanding", function()
			self:Interrupt("early")
		end)
	end
	if hooksecurefunc and type(C_SummonInfo) == "table" and api(C_SummonInfo.ConfirmSummon) then
		hooksecurefunc(C_SummonInfo, "ConfirmSummon", function()
			self:Interrupt("interrupted")
		end)
	end

	ns.addon:RegisterSlash("flight", function(arg)
		self:Slash(arg)
	end)
end

function Flights:OnEnable()
	self:RegisterEvent("PLAYER_CONTROL_LOST")
	self:RegisterEvent("PLAYER_CONTROL_GAINED")
	self:RegisterEvent("PLAYER_ENTERING_WORLD")
	self:RegisterEvent("TAXIMAP_OPENED", "HookTooltipSources")
	self:RegisterEvent("UI_ERROR_MESSAGE")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", function()
		self:Render()
	end)
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", function()
		Bar:Layout()
	end)
	self:HookTooltipSources()
	Bar:Layout()
end

function Flights:OnDisable()
	self:StopWaiting()
	self.picked = nil
	self:Finish(true)
	Bar:Hide()
end

function Flights:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			Bar:Layout()
			if self.flight then
				self:StartTicker()
			end
			self:Render()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Flights:GetTabOptions()
	return ns.FlightOptions.Build(self)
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
			name = "hooks",
			run = function()
				local hasEarlyLanding = api(TaxiRequestEarlyLanding)
				local hasConfirmSummon = type(C_SummonInfo) == "table" and api(C_SummonInfo.ConfirmSummon)
				return "INFO", hasEarlyLanding == true, hasConfirmSummon == true
			end,
		},
		{
			name = "flight",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if not self.flight then
					local nRoutes, nLegacy = Logic.Counts(self.db.global)
					return "INFO", "idle", nRoutes, nLegacy, self.db.global.factor, self.db.global.pace
				end
				local flight = self.flight
				return "INFO", flight.key, flight.est, flight.source, flight.reason or "recordable"
			end,
		},
	}
end
