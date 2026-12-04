local addonName, ns = ...

local L = ns.GuildLogic

local Guild = ns.addon:NewModule("Guild", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		mapShow = true,
		mapShare = false,
		versionCheck = true,
	},
}

local SIZE = 14
local SIZE_CONTINENT = 10
local REDRAW_THROTTLE = 1
local CONTINENT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
local ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3

local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function now()
	return (type(GetTime) == "function" and GetTime()) or 0
end

local function classColor(class)
	local color = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[class]
	if color then
		return color.r, color.g, color.b
	end
	return 1, 1, 1
end

local function className(class)
	return class or ""
end

local function trimName(name)
	if type(name) ~= "string" then
		return "?"
	end
	return name:match("^[^-]+") or name
end

function Guild:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Guild", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	self.me = UnitName and UnitName("player") or ""
	self.token = L.Token(math.random(0, 0xFFFFFF))
	self.version = "0"
	if type(C_AddOns) == "table" and type(C_AddOns.GetAddOnMetadata) == "function" then
		self.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or self.version
	end

	self.members = {}
	self.openMapMembers = {}
	self.lastSend = { map = nil, x = 0, y = 0, t = -1000 }
	self.gone = true
	self.forceSend = false
	self.printedNewer = {}
	self.redrawPending = false
	self.pool = {}
	self.used = 0
	self.tooltipPins = {}
	self.hookedMap = false
end

function Guild:OnEnable()
	self:RegisterEvent("PLAYER_GUILD_UPDATE", "Apply")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "Apply")
	self:RegisterEvent("PLAYER_LOGIN", "OnLogin")
	self:RegisterEvent("CHAT_MSG_ADDON", "OnAddonMessage")

	if type(C_ChatInfo) == "table" and type(C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, L.PREFIX)
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, L.OPENMAP_PREFIX)
		pcall(C_ChatInfo.RegisterAddonMessagePrefix, L.VERSION_PREFIX)
	end

	if self.ticker == nil and type(C_Timer) == "table" and type(C_Timer.NewTicker) == "function" then
		self.ticker = C_Timer.NewTicker(L.SEND_EVERY, function()
			self:Tick()
		end)
	end

	self:EnsureMapHooks()
	self:Apply()
	self:OnLogin()
end

function Guild:OnDisable()
	if self.ticker ~= nil then
		self.ticker:Cancel()
		self.ticker = nil
	end
	self:SendGone()
	wipe(self.members)
	wipe(self.openMapMembers)
	self:HidePins()
end

function Guild:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:Apply()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Guild:Apply()
	if not self:IsEnabled() then
		return
	end

	if self.db.profile.mapShow then
		self:SendGuild(L.PREFIX, "Q")
	end
	if not self.db.profile.mapShare then
		self:SendGone()
	end
	self:RequestRedraw()
end

function Guild:OnLogin()
	if not self:IsEnabled() or not self.db.profile.versionCheck then
		return
	end
	self:SendGuild(L.VERSION_PREFIX, L.EncodeVersion("Q", self.version))
end

function Guild:SendGuild(prefix, msg)
	if type(prefix) ~= "string" or type(msg) ~= "string" then
		return
	end
	if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then
		return
	end
	if type(IsInGuild) == "function" and not IsInGuild() then
		return
	end
	pcall(C_ChatInfo.SendAddonMessage, prefix, msg, "GUILD")
end

function Guild:SendGone()
	if self.gone then
		return
	end
	self:SendGuild(L.PREFIX, "X")
	self.gone = true
	self.lastSend.map = nil
end

function Guild:ReadPosition()
	if type(IsInInstance) == "function" and IsInInstance() then
		return nil
	end
	if type(C_Map) ~= "table" then
		return nil
	end
	if type(C_Map.GetBestMapForUnit) ~= "function" or type(C_Map.GetPlayerMapPosition) ~= "function" then
		return nil
	end

	local map = C_Map.GetBestMapForUnit("player")
	if type(map) ~= "number" then
		return nil
	end

	local pos = C_Map.GetPlayerMapPosition(map, "player")
	if type(pos) ~= "table" then
		return nil
	end

	local x, y
	if type(pos.GetXY) == "function" then
		x, y = pos:GetXY()
	else
		x, y = pos.x, pos.y
	end
	if type(x) ~= "number" or type(y) ~= "number" then
		return nil
	end
	if x == 0 and y == 0 then
		return nil
	end
	if x < 0 or x > 1 or y < 0 or y > 1 then
		return nil
	end
	return map, x, y
end

function Guild:SendPosition()
	if not self.db.profile.mapShare then
		return
	end

	local inInstance = type(IsInInstance) == "function" and IsInInstance()
	if inInstance then
		self:SendGone()
		return
	end

	local map, x, y = self:ReadPosition()
	if map == nil then
		self:SendGone()
		return
	end

	local t = now()
	if not self.forceSend and not L.ShouldSend(self.lastSend, t, map, x, y) then
		return
	end

	local _, class = UnitClass("player")
	local level = UnitLevel("player") or 0
	self:SendGuild(L.PREFIX, L.EncodePosition(map, x, y, class or "", level, self.token))

	self.lastSend.map = map
	self.lastSend.x = x
	self.lastSend.y = y
	self.lastSend.t = t
	self.gone = false
	self.forceSend = false
end

local function worldPos(map, x, y)
	if type(C_Map) ~= "table" then
		return nil, nil
	end
	if type(C_Map.GetWorldPosFromMapPos) ~= "function" or type(CreateVector2D) ~= "function" then
		return nil, nil
	end
	local ok, cont, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
	if not ok or cont == nil or world == nil then
		return nil, nil
	end
	return cont, world
end

function Guild:StoreNative(sender, data)
	local m = self.members[sender] or {}
	self.members[sender] = m
	m.kind = data.kind
	m.class = data.class
	m.level = data.level
	m.t = now()
	if data.kind == "P" then
		m.map = data.map
		m.x = data.x
		m.y = data.y
		m.key = nil
		m.cont, m.world = worldPos(data.map, data.x, data.y)
	else
		m.map = nil
		m.x = nil
		m.y = nil
		m.key = data.key
		m.cont = nil
		m.world = nil
	end
	self:RequestRedraw()
end

function Guild:StoreOpenMap(sender, data)
	local m = self.openMapMembers[sender] or {}
	self.openMapMembers[sender] = m
	m.kind = data.kind
	m.class = data.class
	m.level = data.level
	m.t = now()
	m.map = data.map
	m.x = data.x
	m.y = data.y
	m.cont, m.world = worldPos(data.map, data.x, data.y)
	self:RequestRedraw()
end

function Guild:OnGuildMessage(msg, sender)
	local data = L.Decode(msg)
	if data == nil then
		return
	end
	if data.kind == "Q" then
		self.forceSend = true
		return
	end
	if L.IsSelf(sender, self.me) then
		return
	end
	if data.token ~= nil and data.token ~= "" and data.token == self.token then
		return
	end

	if data.kind == "X" then
		if self.members[sender] ~= nil then
			self.members[sender] = nil
			self:RequestRedraw()
		end
	elseif data.kind == "P" or data.kind == "I" then
		self:StoreNative(sender, data)
	end
end

function Guild:OnOpenMapMessage(msg, sender)
	if L.IsSelf(sender, self.me) then
		return
	end

	local data = L.DecodeOpenMap(msg)
	if data == nil then
		return
	end
	if data.kind == "L0" then
		if self.openMapMembers[sender] ~= nil then
			self.openMapMembers[sender] = nil
			self:RequestRedraw()
		end
		return
	end

	self:StoreOpenMap(sender, data)
end

function Guild:MaybeReportNewer(ver)
	if type(ver) ~= "string" or ver == "" then
		return
	end
	if L.CompareVersions(ver, self.version) <= 0 then
		return
	end
	if self.printedNewer[ver] then
		return
	end
	self.printedNewer[ver] = true
	ns.addon:Print("Guild: newer MerrinxUI version " .. ver .. " is available (you have " .. self.version .. ").")
end

function Guild:OnVersionMessage(msg, sender)
	if L.IsSelf(sender, self.me) then
		return
	end

	local kind, ver = L.DecodeVersion(msg)
	if kind == nil then
		return
	end

	if kind == "V" then
		self:MaybeReportNewer(ver)
		return
	end

	self:MaybeReportNewer(ver)
	if not self.db.profile.versionCheck then
		return
	end
	if L.CompareVersions(self.version, ver) > 0 then
		self:SendGuild(L.VERSION_PREFIX, L.EncodeVersion("V", self.version))
	end
end

function Guild:OnAddonMessage(_, prefix, msg, channel, sender)
	if secret(prefix) or secret(msg) or secret(channel) or secret(sender) then
		return
	end
	if type(prefix) ~= "string" or type(msg) ~= "string" or type(channel) ~= "string" or type(sender) ~= "string" then
		return
	end
	if channel ~= "GUILD" then
		return
	end

	if prefix == L.PREFIX then
		if self.db.profile.mapShow then
			self:OnGuildMessage(msg, sender)
		end
	elseif prefix == L.OPENMAP_PREFIX then
		if self.db.profile.mapShow then
			self:OnOpenMapMessage(msg, sender)
		end
	elseif prefix == L.VERSION_PREFIX then
		self:OnVersionMessage(msg, sender)
	end
end

function Guild:Prune()
	local t = now()
	for name, entry in pairs(self.members) do
		if L.Expired(entry.t, t, L.FORGET) then
			self.members[name] = nil
		end
	end
	for name, entry in pairs(self.openMapMembers) do
		if L.Expired(entry.t, t, L.OPENMAP_FORGET) then
			self.openMapMembers[name] = nil
		end
	end
end

function Guild:Tick()
	self:Prune()
	self:SendPosition()
	if self.db.profile.mapShow then
		self:RequestRedraw()
	end
end

function Guild:EnsureMapHooks()
	if self.hookedMap then
		return
	end
	if type(WorldMapFrame) ~= "table" or type(WorldMapFrame.HookScript) ~= "function" then
		return
	end
	if type(WorldMapFrame.ScrollContainer) ~= "table" then
		return
	end
	self.hookedMap = true

	WorldMapFrame:HookScript("OnShow", function()
		self:RequestRedraw()
	end)
	WorldMapFrame:HookScript("OnHide", function()
		self:HidePins()
	end)

	if type(WorldMapFrame.OnMapChanged) == "function" then
		hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
			self:RequestRedraw()
		end)
	end
	if type(WorldMapFrame.OnCanvasScaleChanged) == "function" then
		hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function()
			self:RequestRedraw()
		end)
	end
end

function Guild:HidePins()
	for i = 1, self.used do
		local pin = self.pool[i]
		pin:Hide()
		pin.entry = nil
		pin.name = nil
	end
	self.used = 0
end

function Guild:AcquirePin(parent)
	self.used = self.used + 1
	local pin = self.pool[self.used]
	if pin == nil then
		pin = CreateFrame("Frame", nil, parent)
		pin.texture = pin:CreateTexture(nil, "OVERLAY")
		pin.texture:SetAllPoints()
		pin.texture:SetTexture(ns.Media:Icon("ringThick"))
		pin:EnableMouse(true)
		pin:SetScript("OnEnter", function(frame)
			self:ShowTooltip(frame)
		end)
		pin:SetScript("OnLeave", function()
			if type(GameTooltip) == "table" then
				GameTooltip:Hide()
			end
		end)
		self.pool[self.used] = pin
	end
	return pin
end

function Guild:MapPos(entry, shown)
	if entry.map == shown then
		return entry.x, entry.y
	end
	if entry.cont == nil or entry.world == nil then
		return nil
	end
	if type(C_Map) ~= "table" or type(C_Map.GetMapPosFromWorldPos) ~= "function" then
		return nil
	end

	local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, entry.cont, entry.world, shown)
	if not ok or type(pos) ~= "table" then
		return nil
	end

	local x, y
	if type(pos.GetXY) == "function" then
		x, y = pos:GetXY()
	else
		x, y = pos.x, pos.y
	end
	if type(x) ~= "number" or type(y) ~= "number" then
		return nil
	end
	if x < 0 or x > 1 or y < 0 or y > 1 then
		return nil
	end
	return x, y
end

function Guild:DrawEntry(name, entry, shown, child, width, height, size)
	local x, y = self:MapPos(entry, shown)
	if x == nil then
		return
	end

	local pin = self:AcquirePin(child)
	pin.entry = entry
	pin.name = name
	pin:SetSize(size, size)
	local r, g, b = classColor(entry.class)
	pin.texture:SetVertexColor(r, g, b, 0.95)
	pin:ClearAllPoints()
	pin:SetPoint("CENTER", child, "TOPLEFT", x * width, -y * height)
	pin.cx = x * width
	pin.cy = y * height
	pin.reach = size
	pin:Show()
end

function Guild:ShowTooltip(pin)
	if type(GameTooltip) ~= "table" then
		return
	end

	GameTooltip:SetOwner(pin, "ANCHOR_RIGHT")
	wipe(self.tooltipPins)

	for i = 1, self.used do
		local other = self.pool[i]
		if other.entry and other.cx and pin.cx then
			if math.abs(other.cx - pin.cx) <= pin.reach and math.abs(other.cy - pin.cy) <= pin.reach then
				self.tooltipPins[#self.tooltipPins + 1] = other
			end
		end
	end
	if #self.tooltipPins == 0 then
		self.tooltipPins[1] = pin
	end

	table.sort(self.tooltipPins, function(a, b)
		return trimName(a.name) < trimName(b.name)
	end)

	for _, other in ipairs(self.tooltipPins) do
		local entry = other.entry
		local who = trimName(other.name)
		local cls = className(entry.class)
		local line = "Level " .. tostring(entry.level or "?") .. " " .. cls
		local r, g, b = classColor(entry.class)
		if #self.tooltipPins == 1 then
			GameTooltip:AddLine(who, r, g, b)
			GameTooltip:AddLine(line, 1, 1, 1)
		else
			GameTooltip:AddDoubleLine(who, line, r, g, b, 1, 1, 1)
		end
	end

	if type(C_Map) == "table" and type(C_Map.GetMapInfo) == "function" and pin.entry then
		local info = C_Map.GetMapInfo(pin.entry.map)
		if type(info) == "table" and type(info.name) == "string" then
			GameTooltip:AddLine(info.name, 0.8, 0.8, 0.8)
		end
	end

	GameTooltip:AddLine("Guild member", 0.4, 0.8, 1)
	GameTooltip:Show()
end

function Guild:RefreshMap()
	self:HidePins()

	if not self.db.profile.mapShow then
		return
	end
	if type(WorldMapFrame) ~= "table" or not WorldMapFrame:IsShown() then
		return
	end
	if type(C_Map) ~= "table" or type(C_Map.GetMapInfo) ~= "function" then
		return
	end

	local shown = type(WorldMapFrame.GetMapID) == "function" and WorldMapFrame:GetMapID() or nil
	if type(shown) ~= "number" then
		return
	end

	local info = C_Map.GetMapInfo(shown)
	if type(info) ~= "table" then
		return
	end
	if info.mapType ~= CONTINENT and info.mapType ~= ZONE then
		return
	end

	local scroll = WorldMapFrame.ScrollContainer
	local child = scroll and scroll.Child
	if type(child) ~= "table" then
		return
	end

	local width, height = child:GetSize()
	if type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then
		return
	end

	local size = (info.mapType == CONTINENT) and SIZE_CONTINENT or SIZE
	local t = now()

	for name, entry in pairs(self.members) do
		if entry.kind == "P" and not L.Expired(entry.t, t, L.FORGET) then
			self:DrawEntry(name, entry, shown, child, width, height, size)
		end
	end
	for name, entry in pairs(self.openMapMembers) do
		if not L.Expired(entry.t, t, L.OPENMAP_FORGET) then
			local native = self.members[name]
			if native == nil or L.Expired(native.t, t, L.FORGET) then
				self:DrawEntry(name, entry, shown, child, width, height, size)
			end
		end
	end
end

function Guild:RequestRedraw()
	if self.redrawPending then
		return
	end
	self.redrawPending = true

	if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
		C_Timer.After(REDRAW_THROTTLE, function()
			self.redrawPending = false
			self:RefreshMap()
		end)
	else
		self.redrawPending = false
		self:RefreshMap()
	end
end

function Guild:GetOptions()
	local function get(key)
		return function()
			return self.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			self.db.profile[key] = value
			self:Refresh()
		end
	end

	local args = {
		enabled = {
			type = "toggle",
			name = "Enabled",
			order = 1,
			get = get("enabled"),
			set = set("enabled"),
		},
		mapShow = {
			type = "toggle",
			name = "Show guild map dots",
			order = 2,
			get = get("mapShow"),
			set = set("mapShow"),
		},
		mapShare = {
			type = "toggle",
			name = "Share my map position",
			order = 3,
			get = get("mapShare"),
			set = set("mapShare"),
		},
		versionCheck = {
			type = "toggle",
			name = "Version check",
			order = 4,
			get = get("versionCheck"),
			set = set("versionCheck"),
		},
	}

	local gg = ns.addon:GetModule("GuildGames", true)
	local section = gg and gg.GetSectionOptions and gg:GetSectionOptions()
	if section ~= nil then
		section.order = 100
		args.guildGames = section
	end

	return { type = "group", name = "Guild", args = args }
end

function Guild:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					["C_ChatInfo.RegisterAddonMessagePrefix"] = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix,
					["C_ChatInfo.SendAddonMessage"] = C_ChatInfo and C_ChatInfo.SendAddonMessage,
					["C_Map.GetBestMapForUnit"] = C_Map and C_Map.GetBestMapForUnit,
					["C_Map.GetPlayerMapPosition"] = C_Map and C_Map.GetPlayerMapPosition,
					["WorldMapFrame.GetMapID"] = WorldMapFrame and WorldMapFrame.GetMapID,
					IsInGuild = IsInGuild,
					IsInInstance = IsInInstance,
				}) do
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
			name = "members",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local native, open = 0, 0
				for _ in pairs(self.members) do
					native = native + 1
				end
				for _ in pairs(self.openMapMembers) do
					open = open + 1
				end
				return "INFO", native, open
			end,
		},
	}
end
