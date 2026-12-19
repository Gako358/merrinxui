local addonName, ns = ...

local FontLogic = ns.FontLogic

local Transports = ns.addon:NewModule("Transports", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = false,
		nearRadius = 150,
		sound = "None",
		soundLead = 30,
		font = FontLogic.GLOBAL,
		fontSize = 12,
		width = 220,
		height = 14,
		texture = FontLogic.GLOBAL,
		barColor = { r = 0.3, g = 0.8, b = 0.65 },
		position = { point = "CENTER", x = 0, y = 250 },
	},
	global = {
		realms = {},
	},
}

local TICK_INTERVAL = 1
local PAD = 3
local GAP = 2
local ROW_GAP = 5
local UNKNOWN_ALPHA = 0.35
local URGENT = { r = 1, g = 0.55, b = 0.15 }
local TEXTURE = "Interface\\Buttons\\WHITE8X8"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local EDGE = { bgFile = TEXTURE, edgeFile = TEXTURE, edgeSize = 1 }
local PREVIEW = { key = "preview", from = "Ratchet", dest = "Booty Bay", remaining = 83, progress = 0.6 }

local function vecXY(v)
	if type(v) ~= "table" then
		return nil, nil
	end
	if type(v.GetXY) == "function" then
		return v:GetXY()
	end
	return v.x, v.y
end

function Transports:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Transports", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	self.state = { phase = "idle" }
	self.alerted = {}
	self.stopWorld = {}
	self.pool = {}
	self.sanitizedRealms = {}

	local frame = CreateFrame("Frame", addonName .. "Transports", UIParent, "BackdropTemplate")
	frame:SetClampedToScreen(true)
	frame:Hide()
	frame:SetBackdrop(EDGE)
	frame:SetBackdropColor(0, 0, 0, 0.7)
	frame:SetBackdropBorderColor(0, 0, 0, 1)
	self.frame = frame

	ns.Mover:Register(frame, "Transports", function()
		return self.db.profile.position
	end)
end

function Transports:OnEnable()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "RefreshServerOffset")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "Render")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")
	self:RefreshServerOffset()
	ns.Mover:Apply(self.frame)
	self:StartTicker()
	self:Render()
end

function Transports:OnDisable()
	self:StopTicker()
	self.frame:Hide()
end

function Transports:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			ns.Mover:Apply(self.frame)
			self:StartTicker()
			self:Render()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Transports:StopTicker()
	if self.ticker ~= nil then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function Transports:StartTicker()
	self:StopTicker()
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
		return
	end
	self.ticker = C_Timer.NewTicker(TICK_INTERVAL, function()
		self:Tick()
	end)
end

function Transports:RefreshServerOffset()
	if type(GetServerTime) == "function" and type(GetTime) == "function" then
		self.serverOffset = GetServerTime() - GetTime()
	end
end

function Transports:Now()
	return GetTime() + (self.serverOffset or 0)
end

function Transports:Store()
	local name = (type(GetRealmName) == "function" and GetRealmName()) or "Unknown"
	local realms = self.db.global.realms
	local realm = realms[name]
	if type(realm) ~= "table" then
		realm = { routes = {} }
		realms[name] = realm
	elseif type(realm.routes) ~= "table" then
		realm.routes = {}
	end
	if not self.sanitizedRealms[name] then
		ns.TransportLogic.SanitizeStore(realm)
		self.sanitizedRealms[name] = true
	end
	return realm
end

function Transports:Continent()
	if type(C_Map) ~= "table" or type(C_Map.GetBestMapForUnit) ~= "function" then
		return nil
	end
	local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
	if not ok or type(mapID) ~= "number" then
		return nil
	end
	return mapID
end

function Transports:WorldPos(mapID, vec)
	if type(C_Map) ~= "table" or type(C_Map.GetWorldPosFromMapPos) ~= "function" then
		return nil, nil, nil
	end
	local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, vec)
	if not ok or type(pos) ~= "table" then
		return nil, nil, nil
	end
	local x, y = vecXY(pos)
	if type(x) ~= "number" or type(y) ~= "number" or issecretvalue(x) or issecretvalue(y) then
		return nil, nil, nil
	end
	if type(continent) ~= "number" or issecretvalue(continent) then
		continent = nil
	end
	return continent, x, y
end

function Transports:PlayerPosition(mapID)
	if mapID == nil or type(C_Map) ~= "table" or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil, nil, nil
	end
	local ok, p = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
	if not ok or type(p) ~= "table" then
		return nil, nil, nil
	end
	return self:WorldPos(mapID, p)
end

function Transports:StopWorldPos(ri, si, stop)
	local key = ri .. ":" .. si
	local cached = self.stopWorld[key]
	if cached ~= nil then
		return cached.x, cached.y
	end
	if type(CreateVector2D) ~= "function" then
		return nil, nil
	end
	local _, x, y = self:WorldPos(stop.map, CreateVector2D(stop.x / 100, stop.y / 100))
	if x ~= nil then
		self.stopWorld[key] = { x = x, y = y }
	end
	return x, y
end

function Transports:StopDistance(ri, si, positions)
	local route = ns.TransportData.ROUTES[ri]
	local stop = route and route.stops[si]
	if stop == nil then
		return nil
	end
	if type(C_Map) ~= "table" or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil
	end

	local wx, wy
	local cached = positions and positions[stop.map]
	if cached ~= nil then
		if cached == false then
			return nil
		end
		wx, wy = cached.x, cached.y
	else
		local ok, p = pcall(C_Map.GetPlayerMapPosition, stop.map, "player")
		if ok and type(p) == "table" then
			local _, sx, sy = self:WorldPos(stop.map, p)
			wx, wy = sx, sy
		end
		if positions ~= nil then
			positions[stop.map] = (wx ~= nil) and { x = wx, y = wy } or false
		end
		if wx == nil then
			return nil
		end
	end

	local bx, by = self:StopWorldPos(ri, si, stop)
	if bx == nil then
		return nil
	end
	return ns.TransportLogic.Distance(wx, wy, bx, by)
end

function Transports:Near(radius, positions)
	return ns.TransportLogic.StopsWithin(ns.TransportData.ROUTES, function(ri, si)
		return self:StopDistance(ri, si, positions)
	end, radius)
end

function Transports:Tick()
	if type(IsInInstance) == "function" and IsInInstance() == true then
		self.frame:Hide()
		return
	end

	local routes = ns.TransportData.ROUTES
	local now = self:Now()
	local mapID = self:Continent()
	local continent, x, y = self:PlayerPosition(mapID)

	local speed = type(GetUnitSpeed) == "function" and GetUnitSpeed("player") or nil
	self.lastSpeed = speed
	local still = false
	if type(speed) == "number" and not issecretvalue(speed) then
		still = speed == 0
	end

	local blocked = (type(UnitOnTaxi) == "function" and UnitOnTaxi("player") == true)
		or (type(IsSwimming) == "function" and IsSwimming() == true)
		or (type(IsFlying) == "function" and IsFlying() == true)

	local positions = {}
	local docks = self:Near(ns.TransportLogic.DOCK_RADIUS, positions)
	self.lastSample = { t = now, continent = continent, x = x, y = y, still = still, blocked = blocked, docks = docks }

	local event = ns.TransportLogic.Step(self.state, self.lastSample, routes)
	local store = self:Store()
	if event ~= nil then
		self.lastEvent = event.type
		ns.TransportLogic.Apply(store, routes, event, ns.TransportData.DOCK_WAIT)
		ns.Debug:Log("Transports", event.type, event.route, event.leg, event.reason)
	end
	ns.TransportLogic.Prune(store, now)

	self:Render(positions)
	self:CheckAlerts(now, positions)
end

function Transports:CheckAlerts(now, positions)
	local routes = ns.TransportData.ROUTES
	local store = self:Store()
	local near = self:Near(self.db.profile.nearRadius, positions)
	local lead = self.db.profile.soundLead

	local seen = {}
	for _, hit in ipairs(near) do
		local route = routes[hit.route]
		local learned = store.routes[route.id]
		if learned ~= nil then
			for _, leg in ipairs(ns.TransportLogic.Legs(route)) do
				if leg.from == hit.stop then
					local departAt =
						ns.TransportLogic.NextDepartureAt(route, learned, leg.index, now, ns.TransportData.DOCK_WAIT)
					if departAt ~= nil then
						local remaining = departAt - now
						local key = route.id .. ":" .. leg.index
						seen[key] = true
						if remaining <= 0 or remaining > lead then
							self.alerted[key] = nil
						elseif ns.TransportLogic.ShouldAlert(remaining, lead, key, self.alerted) then
							self.alerted[key] = true
							ns.Media:PlaySound(self.db.profile.sound)
						end
					end
				end
			end
		end
	end

	for key in pairs(self.alerted) do
		if not seen[key] then
			self.alerted[key] = nil
		end
	end
end

function Transports:OnMediaChanged()
	self:Layout()
end

local function createRow(parent)
	local row = {}

	row.title = parent:CreateFontString(nil, "OVERLAY")
	row.title:SetJustifyH("LEFT")
	row.title:SetWordWrap(false)

	row.holder = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	row.holder:SetBackdrop(EDGE)
	row.holder:SetBackdropColor(0, 0, 0, 0)
	row.holder:SetBackdropBorderColor(0, 0, 0, 1)

	row.status = CreateFrame("StatusBar", nil, row.holder)
	row.status:SetPoint("TOPLEFT", 1, -1)
	row.status:SetPoint("BOTTOMRIGHT", -1, 1)
	row.status:SetMinMaxValues(0, 1)

	row.track = row.status:CreateTexture(nil, "BACKGROUND")
	row.track:SetAllPoints()

	row.spark = row.status:CreateTexture(nil, "OVERLAY")
	row.spark:SetTexture(SPARK)
	row.spark:SetBlendMode("ADD")

	row.label = row.status:CreateFontString(nil, "OVERLAY")
	row.label:SetJustifyH("LEFT")
	row.label:SetWordWrap(false)
	row.label:SetPoint("LEFT", row.status, "LEFT", 4, 0)

	row.time = row.status:CreateFontString(nil, "OVERLAY")
	row.time:SetJustifyH("RIGHT")
	row.time:SetPoint("RIGHT", row.status, "RIGHT", -4, 0)

	return row
end

local function styleRow(row, p)
	ns.Media:SetStatusBarTexture(row.status, p.texture)
	ns.Media:SetFont(row.title, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(row.time, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(row.label, p.font, math.max(8, p.fontSize - 2), "OUTLINE")
	row.title:SetTextColor(1, 1, 1, 1)
	row.time:SetTextColor(1, 1, 1, 1)
	row.label:SetTextColor(1, 1, 1, 0.75)
	row.holder:SetHeight(p.height)
	row.spark:ClearAllPoints()
	row.spark:SetSize(12, math.max(8, (p.height - 2) * 2.2))
	row.spark:SetPoint("CENTER", row.status:GetStatusBarTexture(), "RIGHT", 0, 0)
end

function Transports:Layout()
	local p = self.db.profile
	for _, row in ipairs(self.pool) do
		styleRow(row, p)
	end
	self:Render()
end

function Transports:FillRow(row, data, aboard)
	local p = self.db.profile
	row.title:SetText(data.dest .. " |cff9a9a9afrom " .. data.from .. "|r")

	local c = p.barColor
	if data.remaining ~= nil then
		if not aboard and data.remaining <= p.soundLead then
			c = URGENT
		end
		local progress = data.progress or 1
		row.status:SetValue(progress)
		row.status:SetStatusBarColor(c.r, c.g, c.b, 1)
		row.spark:SetShown(progress > 0 and progress < 1)
		row.label:SetText(aboard and "Arrives in" or "Departs in")
		row.time:SetText(ns.TransportLogic.FormatClock(data.remaining))
	else
		row.status:SetValue(1)
		row.status:SetStatusBarColor(c.r, c.g, c.b, UNKNOWN_ALPHA)
		row.spark:Hide()
		row.label:SetText("Learning route")
		row.time:SetText(aboard and "+" .. ns.TransportLogic.FormatClock(data.elapsed) or "")
	end
	row.track:SetColorTexture(c.r * 0.2, c.g * 0.2, c.b * 0.2, 0.85)
end

function Transports:SetRows(rows, aboard)
	local p = self.db.profile
	local headerH = p.fontSize + 4
	local rowH = headerH + GAP + p.height
	local top = PAD

	for i, data in ipairs(rows) do
		local row = self.pool[i]
		if row == nil then
			row = createRow(self.frame)
			styleRow(row, p)
			self.pool[i] = row
		end

		row.title:ClearAllPoints()
		row.title:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, -top)
		row.title:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -top)
		row.title:SetHeight(headerH)

		row.holder:ClearAllPoints()
		row.holder:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, -(top + headerH + GAP))
		row.holder:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -PAD, -(top + headerH + GAP))

		self:FillRow(row, data, aboard)
		row.title:Show()
		row.holder:Show()
		top = top + rowH + ROW_GAP
	end

	for i = #rows + 1, #self.pool do
		self.pool[i].title:Hide()
		self.pool[i].holder:Hide()
	end

	self.frame:SetSize(p.width, top - ROW_GAP + PAD)
end

function Transports:Rows(positions)
	local routes = ns.TransportData.ROUTES
	local store = self:Store()
	local now = self:Now()

	if self.state.phase == "aboard" then
		return ns.TransportLogic.AboardRows(routes, store, self.state, now), true
	end

	local near = self:Near(self.db.profile.nearRadius, positions)
	return ns.TransportLogic.DockRows(routes, store, near, now, ns.TransportData.DOCK_WAIT), false
end

function Transports:Render(positions)
	if type(positions) ~= "table" then
		positions = nil
	end

	if not self:IsEnabled() then
		self.frame:Hide()
		return
	end

	if ns.Mover:IsUnlocked() then
		self:SetRows({ PREVIEW }, false)
		self.frame:Show()
		return
	end

	local rows, aboard = self:Rows(positions)
	if #rows == 0 then
		self.frame:Hide()
		return
	end

	self:SetRows(rows, aboard)
	self.frame:Show()
end

function Transports:ResetPosition()
	self.db.profile.position = { point = "CENTER", x = 0, y = 250 }
	ns.Mover:Apply(self.frame)
	self:Render()
end

function Transports:Forget()
	local name = (type(GetRealmName) == "function" and GetRealmName()) or nil
	if name ~= nil then
		self.db.global.realms[name] = nil
	end
	self.state = { phase = "idle" }
	self.alerted = {}
	self:Render()
end

function Transports:GetTabOptions()
	local function get(key)
		return function()
			return self.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
		end
	end

	return {
		type = "group",
		name = "Transports",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				desc = "Learns boat and zeppelin departure times from your own rides",
				get = get("enabled"),
				set = function(_, value)
					self.db.profile.enabled = value
					self:Refresh()
				end,
			},
			nearRadius = {
				type = "range",
				name = "Near dock radius",
				order = 2,
				min = 50,
				max = 400,
				step = 10,
				get = get("nearRadius"),
				set = set("nearRadius"),
			},
			sound = {
				type = "select",
				name = "Departure alert sound",
				order = 3,
				values = function()
					return ns.Media:SoundValues()
				end,
				get = get("sound"),
				set = function(_, value)
					self.db.profile.sound = value
					ns.Media:PlaySound(value)
				end,
			},
			soundLead = {
				type = "range",
				name = "Alert lead time (sec)",
				desc = "Departure bars also turn orange inside this window",
				order = 4,
				min = 5,
				max = 120,
				step = 5,
				get = get("soundLead"),
				set = set("soundLead"),
			},
			font = {
				type = "select",
				name = "Font",
				order = 5,
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", self.db.profile.font)
				end,
				get = get("font"),
				set = function(_, value)
					self.db.profile.font = value
					self:Layout()
				end,
			},
			fontSize = {
				type = "range",
				name = "Font size",
				order = 6,
				min = 8,
				max = 20,
				step = 1,
				get = get("fontSize"),
				set = function(_, value)
					self.db.profile.fontSize = value
					self:Layout()
				end,
			},
			width = {
				type = "range",
				name = "Width",
				order = 7,
				min = 120,
				max = 400,
				step = 1,
				get = get("width"),
				set = function(_, value)
					self.db.profile.width = value
					self:Layout()
				end,
			},
			height = {
				type = "range",
				name = "Bar height",
				order = 8,
				min = 6,
				max = 40,
				step = 1,
				get = get("height"),
				set = function(_, value)
					self.db.profile.height = value
					self:Layout()
				end,
			},
			texture = {
				type = "select",
				name = "Bar texture",
				order = 9,
				dialogControl = "LSM30_Statusbar",
				values = function()
					return ns.Media:Values("statusbar", self.db.profile.texture)
				end,
				get = get("texture"),
				set = function(_, value)
					self.db.profile.texture = value
					self:Layout()
				end,
			},
			barColor = {
				type = "color",
				name = "Bar colour",
				order = 10,
				hasAlpha = false,
				get = function()
					local c = self.db.profile.barColor
					return c.r, c.g, c.b, 1
				end,
				set = function(_, r, g, b)
					local c = self.db.profile.barColor
					c.r, c.g, c.b = r, g, b
					self:Render()
				end,
			},
			resetPosition = {
				type = "execute",
				name = "Reset position",
				order = 11,
				func = function()
					self:ResetPosition()
				end,
			},
			forget = {
				type = "execute",
				name = "Forget this realm",
				order = 12,
				confirm = true,
				func = function()
					self:Forget()
				end,
			},
		},
	}
end

function Transports:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					["C_Map.GetBestMapForUnit"] = type(C_Map) == "table" and C_Map.GetBestMapForUnit,
					["C_Map.GetPlayerMapPosition"] = type(C_Map) == "table" and C_Map.GetPlayerMapPosition,
					["C_Map.GetWorldPosFromMapPos"] = type(C_Map) == "table" and C_Map.GetWorldPosFromMapPos,
					CreateVector2D = CreateVector2D,
					GetServerTime = GetServerTime,
					GetUnitSpeed = GetUnitSpeed,
					["C_Timer.NewTicker"] = type(C_Timer) == "table" and C_Timer.NewTicker,
					IsSwimming = IsSwimming,
				}) do
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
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
			name = "position",
			run = function()
				local sample = self.lastSample
				if sample == nil then
					return "INFO", "no sample yet"
				end
				local nearestName, distance
				local first = sample.docks and sample.docks[1]
				if first ~= nil then
					local route = ns.TransportData.ROUTES[first.route]
					local stop = route and route.stops[first.stop]
					nearestName = stop and stop.name
					distance = first.distance
				end
				return "INFO",
					sample.continent,
					sample.x,
					sample.y,
					self.lastSpeed,
					sample.still,
					sample.blocked,
					nearestName,
					distance
			end,
		},
		{
			name = "state",
			run = function()
				local legs = self.state.legs
				return "INFO", self.state.phase, (type(legs) == "table" and #legs or 0), self.lastEvent
			end,
		},
		{
			name = "schedules",
			run = function()
				local store = self:Store()
				local routeCount, rttCount = 0, 0
				for _, learned in pairs(store.routes) do
					if learned.departures ~= nil and next(learned.departures) ~= nil then
						routeCount = routeCount + 1
					end
					if learned.rtt ~= nil then
						rttCount = rttCount + 1
					end
				end
				return "INFO", routeCount, rttCount
			end,
		},
	}
end
