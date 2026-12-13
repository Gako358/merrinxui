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
		position = { point = "CENTER", x = 0, y = 250 },
	},
	global = {
		realms = {},
	},
}

local TICK_INTERVAL = 1
local PAD = 4
local LINE_GAP = 2
local TEXTURE = "Interface\\Buttons\\WHITE8X8"
local EDGE = { bgFile = TEXTURE, edgeFile = TEXTURE, edgeSize = 1 }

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
	frame:SetBackdropColor(0, 0, 0, 0.6)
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

function Transports:StopDistance(ri, si)
	local route = ns.TransportData.ROUTES[ri]
	local stop = route and route.stops[si]
	if stop == nil then
		return nil
	end
	if type(C_Map) ~= "table" or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil
	end
	local ok, p = pcall(C_Map.GetPlayerMapPosition, stop.map, "player")
	if not ok or type(p) ~= "table" then
		return nil
	end
	local _, wx, wy = self:WorldPos(stop.map, p)
	if wx == nil then
		return nil
	end
	local bx, by = self:StopWorldPos(ri, si, stop)
	if bx == nil then
		return nil
	end
	return ns.TransportLogic.Distance(wx, wy, bx, by)
end

function Transports:Near(radius)
	return ns.TransportLogic.StopsWithin(ns.TransportData.ROUTES, function(ri, si)
		return self:StopDistance(ri, si)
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

	local docks = self:Near(ns.TransportLogic.DOCK_RADIUS)
	self.lastSample = { t = now, continent = continent, x = x, y = y, still = still, blocked = blocked, docks = docks }

	local event = ns.TransportLogic.Step(self.state, self.lastSample, routes)
	local store = self:Store()
	if event ~= nil then
		self.lastEvent = event.type
		ns.TransportLogic.Apply(store, routes, event, ns.TransportData.DOCK_WAIT)
		ns.Debug:Log("Transports", event.type, event.route, event.leg, event.reason)
	end
	ns.TransportLogic.Prune(store, now)

	self:Render()
	self:CheckAlerts(now)
end

function Transports:CheckAlerts(now)
	local routes = ns.TransportData.ROUTES
	local store = self:Store()
	local near = self:Near(self.db.profile.nearRadius)
	local lead = self.db.profile.soundLead

	local seen = {}
	for _, hit in ipairs(near) do
		local route = routes[hit.route]
		local learned = store.routes[route.id]
		if learned ~= nil then
			for _, leg in ipairs(ns.TransportLogic.Legs(route)) do
				if leg.from == hit.stop then
					local departAt = ns.TransportLogic.NextDepartureAt(route, learned, leg.index, now)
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

function Transports:OnMediaChanged(_, mediatype, key)
	if mediatype == "font" and (key == nil or key == ns.Media:Resolve("font", self.db.profile.font)) then
		self:Layout()
	end
end

function Transports:Layout()
	local p = self.db.profile
	for _, fs in ipairs(self.pool) do
		ns.Media:SetFont(fs, p.font, p.fontSize, "OUTLINE")
	end
	self:Render()
end

function Transports:SetLines(lines)
	local p = self.db.profile
	local width, height, previous = 0, 0, nil

	for i, text in ipairs(lines) do
		local fs = self.pool[i]
		if fs == nil then
			fs = self.frame:CreateFontString(nil, "OVERLAY")
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(false)
			self.pool[i] = fs
		end
		ns.Media:SetFont(fs, p.font, p.fontSize, "OUTLINE")
		fs:SetTextColor(1, 1, 1, 1)
		fs:SetText(text)
		fs:ClearAllPoints()
		if previous == nil then
			fs:SetPoint("TOPLEFT", self.frame, "TOPLEFT", PAD, -PAD)
		else
			fs:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -LINE_GAP)
			height = height + LINE_GAP
		end
		fs:Show()
		width = math.max(width, fs:GetStringWidth())
		height = height + fs:GetStringHeight()
		previous = fs
	end

	for i = #lines + 1, #self.pool do
		self.pool[i]:Hide()
	end

	self.frame:SetSize(width + 2 * PAD, height + 2 * PAD)
end

function Transports:Lines()
	local routes = ns.TransportData.ROUTES
	local store = self:Store()
	local now = self:Now()

	if self.state.phase == "aboard" then
		return ns.TransportLogic.AboardLines(routes, store, self.state, now)
	end

	local near = self:Near(self.db.profile.nearRadius)
	return ns.TransportLogic.DockLines(routes, store, near, now)
end

function Transports:Render()
	if not self:IsEnabled() then
		self.frame:Hide()
		return
	end

	if ns.Mover:IsUnlocked() then
		self:SetLines({ "Transports" })
		self.frame:Show()
		return
	end

	local lines = self:Lines()
	if #lines == 0 then
		self.frame:Hide()
		return
	end

	self:SetLines(lines)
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
			resetPosition = {
				type = "execute",
				name = "Reset position",
				order = 7,
				func = function()
					self:ResetPosition()
				end,
			},
			forget = {
				type = "execute",
				name = "Forget this realm",
				order = 8,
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
