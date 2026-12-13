local addonName, ns = ...

local L = ns.RaidFrameLogic
local Buttons = ns.RaidFrameButtons
local Auras = ns.RaidFrameAuras
local Preview = ns.RaidFramePreview

local RaidFrames = ns.addon:NewModule("RaidFrames", "AceEvent-3.0")

local function auraDefaults(debuffSize, buffSize, centerSize, debuffMax, buffMax, defensiveSize, timerFontSize)
	return {
		debuffs = true,
		debuffSize = debuffSize,
		debuffMax = debuffMax,
		debuffAnchor = "BOTTOMLEFT",
		debuffX = 0,
		debuffY = 0,
		debuffGrowth = "AUTO",
		buffs = true,
		buffSize = buffSize,
		buffMax = buffMax,
		buffAnchor = "TOPRIGHT",
		buffX = 0,
		buffY = 0,
		buffGrowth = "AUTO",
		center = true,
		centerSize = centerSize,
		centerAnchor = "TOP",
		centerX = 0,
		centerY = 0,
		defensives = true,
		defensiveSize = defensiveSize,
		defensiveMax = 1,
		defensiveAnchor = "CENTER",
		defensiveX = 0,
		defensiveY = 0,
		defensiveGrowth = "AUTO",
		timerFontSize = timerFontSize,
		swipe = true,
		durationText = false,
	}
end

local function layoutDefaults(width, height, spacing, unitsPerColumn, power, x, y, auras)
	return {
		width = width,
		height = height,
		spacing = spacing,
		grow = "vertical",
		sort = "group",
		unitsPerColumn = unitsPerColumn,
		showPlayer = true,
		power = power,
		powerHeight = 4,
		position = { point = "CENTER", x = x, y = y },
		auras = auras,
	}
end

local defaults = {
	profile = {
		enabled = true,
		font = "Arial Narrow",
		fontSize = 11,
		barTexture = "Solid",
		bgOpacity = 80,
		classColor = true,
		rangeFade = true,
		rangeAlpha = 40,
		roleIcon = true,
		leaderIcon = true,
		raidMarker = true,
		readyCheck = true,
		resurrect = true,
		aggro = true,
		aggroStyle = "border",
		aggroMinLevel = 2,
		aggroThickness = 3,
		aggroTintAlpha = 35,
		aggroGlowSize = 6,
		aggroGlowAlpha = 80,
		aggroColors = {
			threat = { r = 1, g = 1, b = 0.47 },
			aggro = { r = 1, g = 0.5, b = 0 },
			tanking = { r = 1, g = 0, b = 0 },
		},
		incomingHeals = true,
		absorbs = true,
		soloPlayer = false,
		unitTooltip = true,
		auraTooltip = false,
		tooltipHideInCombat = false,
		layouts = {
			party = layoutDefaults(120, 48, 2, 5, true, -450, 0, auraDefaults(18, 16, 22, 3, 3, 18, 10)),
			raid20 = layoutDefaults(90, 40, 2, 5, false, -450, 0, auraDefaults(14, 12, 18, 3, 3, 14, 9)),
			raid40 = layoutDefaults(72, 34, 1, 5, false, -450, 0, auraDefaults(12, 10, 16, 2, 2, 12, 8)),
			mainTank = layoutDefaults(100, 32, 2, 8, false, -450, 260, auraDefaults(14, 12, 18, 2, 2, 16, 9)),
		},
		auras = {
			debuffScope = "all",
			dispelHighlight = true,
			dispelIconBorder = true,
			onlyDispellable = false,
			ownBuffsOnly = false,
			buffs = {},
			debuffs = {},
			defensives = {},
			blacklist = {},
			dispelStyle = "border",
			dispelThickness = 2,
			dispelTintAlpha = 30,
			dispelColors = {
				Magic = { r = 0.2, g = 0.6, b = 1 },
				Curse = { r = 0.6, g = 0, b = 1 },
				Disease = { r = 0.6, g = 0.4, b = 0 },
				Poison = { r = 0, g = 0.6, b = 0 },
			},
		},
	},
}

-- Runs on the secure header's child buttons. header:CallMethod only
-- reaches Lua methods set on the header itself (MuiInitChild below).
local INIT_SNIPPET = [[
	local header = self:GetParent()
	self:SetWidth(header:GetAttribute("mui-width"))
	self:SetHeight(header:GetAttribute("mui-height"))
	self:SetAttribute("*type1", "target")
	self:SetAttribute("*type2", "togglemenu")
	header:CallMethod("MuiInitChild", self:GetName())
]]

local function syncUnit(button, unit)
	Buttons.SetUnit(button, unit)
	Auras.SetUnit(button, unit)
end

function RaidFrames:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("RaidFrames", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.anchors = {}
	self.headers = {}
	self.children = {}
	self.solo = nil
	ns.addon:RegisterSlash("raid", function(arg)
		self:Slash(arg)
	end)
end

function RaidFrames:EnsureHideBlizzard()
	ns.Combat:Run("RaidFrames:Ensure", function()
		ns.addon:GetModule("HideBlizzard"):Ensure("raidFrames")
	end)
end

function RaidFrames:OnAddonLoaded(_, name)
	if name == "Blizzard_CompactRaidFrames" or name == "Blizzard_CUFProfiles" then
		self:EnsureHideBlizzard()
	end
end

function RaidFrames:OnCombatStart()
	Preview.Hide()
end

function RaidFrames:OnEnable()
	ns.Combat:Run("RaidFrames:Enable", function()
		ns.addon:GetModule("HideBlizzard"):Ensure("raidFrames")
		self:Build()
		self:Layout()
	end)
	Buttons.Start()
	Auras.Start()
	self:RegisterEvent("GROUP_ROSTER_UPDATE", "EnsureHideBlizzard")
	self:RegisterEvent("ADDON_LOADED", "OnAddonLoaded")
	self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnCombatStart")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "Refresh")
end

function RaidFrames:OnDisable()
	Buttons.Stop()
	Auras.Stop()
	Preview.Hide()
	ns.Combat:Run("RaidFrames:Disable", function()
		for _, key in ipairs(L.LAYOUTS) do
			local header = self.headers[key]
			if header then
				UnregisterStateDriver(header, "visibility")
				header:Hide()
			end
		end
		if self.solo then
			UnregisterStateDriver(self.solo, "visibility")
			self.solo:Hide()
		end
	end)
	ns.addon:Print("RaidFrames: /reload restores Blizzard's party and raid frames")
end

function RaidFrames:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			ns.Combat:Run("RaidFrames:Layout", function()
				self:Layout()
				for button in pairs(Buttons.Tracked()) do
					Buttons.Update(button)
				end
			end)
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function RaidFrames:InitChild(button, key)
	if not button or self.children[button] then
		return
	end
	self.children[button] = key

	Buttons.Init(button)
	button:HookScript("OnAttributeChanged", function(_, attr, value)
		if attr == "unit" then
			syncUnit(button, value)
		end
	end)
	syncUnit(button, button:GetAttribute("unit"))

	local buttonName = button:GetName()
	ns.Combat:Run("RaidFrames:Child:" .. buttonName, function()
		local cfg = self.db.profile.layouts[key]
		Auras.Attach(button)
		Auras.SetUnit(button, button:GetAttribute("unit"))
		button:RegisterForClicks("AnyUp")
		button:SetSize(cfg.width, cfg.height)
		Buttons.ApplyStyle(button, key)
		Auras.Configure(button, key)
	end)
end

function RaidFrames:Build()
	for _, key in ipairs(L.LAYOUTS) do
		if not self.anchors[key] then
			local anchor = CreateFrame("Frame", "MerrinxUIRaidFrames_" .. key .. "Anchor", UIParent)
			anchor:EnableMouse(false)
			self.anchors[key] = anchor
			ns.Mover:Register(anchor, "Raid Frames " .. L.LABELS[key], function()
				return self.db.profile.layouts[key].position
			end)
		end

		if not self.headers[key] then
			local header = CreateFrame("Frame", "MerrinxUIRaidFrames_" .. key, UIParent, "SecureGroupHeaderTemplate")
			header:SetAttribute("template", "SecureUnitButtonTemplate")
			header:SetAttribute("templateType", "Button")
			header:SetAttribute("initialConfigFunction", INIT_SNIPPET)
			header.MuiInitChild = function(_, childName)
				self:InitChild(_G[childName], key)
			end

			local cfg = self.db.profile.layouts[key]
			local attrs = L.HeaderAttributes(key, cfg)
			for _, attr in ipairs(L.ATTRIBUTE_ORDER) do
				local value = attrs[attr]
				if value == false then
					value = nil
				end
				header:SetAttribute(attr, value)
			end

			-- Force every child into existence out of combat, then hide
			-- again so the header can size itself down for the real roster.
			local max = L.MAX_UNITS[key]
			header:SetAttribute("startingIndex", -(max - 1))
			header:Show()
			header:SetAttribute("startingIndex", 1)
			header:Hide()

			for i = 1, max do
				local button = header:GetAttribute("child" .. i)
				if type(button) == "table" then
					self:InitChild(button, key)
				end
			end

			self.headers[key] = header
		end
	end

	if not self.solo then
		local solo = CreateFrame("Button", "MerrinxUIRaidFrames_solo", UIParent, "SecureUnitButtonTemplate")
		solo:SetAttribute("unit", "player")
		solo:SetAttribute("*type1", "target")
		solo:SetAttribute("*type2", "togglemenu")
		solo:RegisterForClicks("AnyUp")
		self.solo = solo
		self:InitChild(solo, "party")
	end
end

function RaidFrames:Layout()
	ns.Combat:Run("RaidFrames:Layout", function()
		Auras.InvalidateLists()
		local profile = self.db.profile

		for _, key in ipairs(L.LAYOUTS) do
			local cfg = profile.layouts[key]
			local anchor = self.anchors[key]
			local header = self.headers[key]

			local width, height = L.Bounds(key, cfg)
			anchor:SetSize(width, height)
			ns.Mover:Apply(anchor)

			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", anchor, "TOPLEFT")

			local max = L.MAX_UNITS[key]
			for i = 1, max do
				local button = header:GetAttribute("child" .. i)
				if type(button) == "table" then
					button:SetSize(cfg.width, cfg.height)
					Buttons.ApplyStyle(button, key)
					Auras.Configure(button, key)
				end
			end

			local attrs = L.HeaderAttributes(key, cfg)
			for _, attr in ipairs(L.ATTRIBUTE_ORDER) do
				local value = attrs[attr]
				if value == false then
					value = nil
				end
				header:SetAttribute(attr, value)
			end

			RegisterStateDriver(header, "visibility", L.VISIBILITY[key])
		end

		local solo = self.solo
		local partyCfg = profile.layouts.party
		solo:ClearAllPoints()
		solo:SetPoint("TOPLEFT", self.anchors.party, "TOPLEFT")
		solo:SetSize(partyCfg.width, partyCfg.height)
		Buttons.ApplyStyle(solo, "party")
		Auras.Configure(solo, "party")
		if profile.soloPlayer then
			RegisterStateDriver(solo, "visibility", L.VISIBILITY.solo)
		else
			UnregisterStateDriver(solo, "visibility")
			solo:Hide()
		end

		Preview.Refresh()
	end)
end

function RaidFrames:SetPreview(key)
	if InCombatLockdown() then
		ns.addon:Print("RaidFrames: preview is not available in combat")
		return
	end
	if not self.db.profile.enabled then
		ns.addon:Print("RaidFrames is disabled")
		return
	end
	if key == nil or key == Preview.Active() then
		Preview.Hide()
	else
		Preview.Show(key)
	end
end

function RaidFrames:PreviewKey()
	return Preview.Active()
end

function RaidFrames:Anchor(key)
	return self.anchors[key]
end

function RaidFrames:Slash(arg)
	local cmd = L.ParseSlash(arg)
	if cmd.action == "options" then
		ns.addon:OpenOptions()
	elseif cmd.action == "test" then
		local layout = cmd.layout or L.LayoutForCount(GetNumGroupMembers())
		if layout == "solo" then
			layout = "party"
		end
		self:SetPreview(layout)
	elseif cmd.action == "off" then
		self:SetPreview(nil)
	else
		ns.addon:Print("Usage: /mui raid test [party|20|40|off]")
	end
end

function RaidFrames:GetOptions()
	return ns.RaidFrameOptions.Build(self)
end

function RaidFrames:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local missing = {}
				local function check(path, value)
					if type(value) ~= "function" then
						missing[#missing + 1] = path
					end
				end
				check("RegisterStateDriver", RegisterStateDriver)
				check("UnregisterStateDriver", UnregisterStateDriver)
				check("GetNumGroupMembers", GetNumGroupMembers)
				check("IsInRaid", IsInRaid)
				check("IsInGroup", IsInGroup)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "headers",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local missing = {}
				for _, key in ipairs(L.LAYOUTS) do
					if not self.headers[key] then
						missing[#missing + 1] = key
					end
				end
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS", #L.LAYOUTS
			end,
		},
		{
			name = "buttons",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local recorded = 0
				for _ in pairs(self.children) do
					recorded = recorded + 1
				end
				local tracked = 0
				for _ in pairs(Buttons.Tracked()) do
					tracked = tracked + 1
				end
				return (tracked == recorded) and "PASS" or "FAIL", tracked, recorded
			end,
		},
		{
			name = "visibility",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local count = GetNumGroupMembers()
				if issecretvalue(count) then
					return "INFO", "secret"
				end
				local active = L.LayoutForCount(count)
				for _, key in ipairs(L.GROUP_LAYOUTS) do
					local header = self.headers[key]
					if not header then
						return "FAIL", key, "missing"
					end
					local expected = active == key
					if header:IsShown() ~= expected then
						return "FAIL", key, header:IsShown(), expected
					end
				end
				local inRaid = IsInRaid()
				if issecretvalue(inRaid) then
					return "INFO", "secret"
				end
				local mainTank = self.headers.mainTank
				if not mainTank then
					return "FAIL", "mainTank", "missing"
				end
				if mainTank:IsShown() ~= (inRaid == true) then
					return "FAIL", "mainTank", mainTank:IsShown(), inRaid
				end
				return "PASS", active, count
			end,
		},
		{
			name = "attributes",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local profile = self.db.profile
				for _, key in ipairs(L.LAYOUTS) do
					local header = self.headers[key]
					if not header then
						return "FAIL", key, "missing"
					end
					local attrs = L.HeaderAttributes(key, profile.layouts[key])
					for _, attr in ipairs(L.ATTRIBUTE_ORDER) do
						local expected = attrs[attr]
						if expected == false then
							expected = nil
						end
						local actual = header:GetAttribute(attr)
						if actual ~= expected then
							return "FAIL", key, attr, actual, expected
						end
					end
				end
				return "PASS", #L.LAYOUTS
			end,
		},
		{
			name = "anchors",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local profile = self.db.profile
				for _, key in ipairs(L.LAYOUTS) do
					local anchor = self.anchors[key]
					if not anchor then
						return "FAIL", key, "missing"
					end
					local width, height = L.Bounds(key, profile.layouts[key])
					local w, h = anchor:GetWidth(), anchor:GetHeight()
					if math.abs(w - width) > 0.5 or math.abs(h - height) > 0.5 then
						return "FAIL", key, w, h, width, height
					end
				end
				return "PASS", #L.LAYOUTS
			end,
		},
		{
			name = "solo",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local solo = self.solo
				if not solo then
					return "FAIL", "missing"
				end
				if solo:GetAttribute("unit") ~= "player" then
					return "FAIL", "unit", solo:GetAttribute("unit")
				end
				if not self.db.profile.soloPlayer then
					return (solo:IsShown() == false) and "PASS" or "FAIL", solo:IsShown()
				end
				local inGroup = IsInGroup()
				if issecretvalue(inGroup) then
					return "INFO", "secret"
				end
				local expected = not inGroup
				return (solo:IsShown() == expected) and "PASS" or "FAIL", solo:IsShown(), expected
			end,
		},
		{
			name = "blizzard frames",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local group
				for _, g in ipairs(ns.HideBlizzardLogic.GROUPS) do
					if g.key == "raidFrames" then
						group = g
						break
					end
				end
				if not group then
					return "FAIL", "group missing"
				end
				local visible = {}
				for _, name in ipairs(group.frames) do
					local frame = _G[name]
					if frame and frame:IsVisible() then
						table.insert(visible, name)
					end
				end
				return (#visible == 0) and "PASS" or "FAIL", unpack(visible, 1, #visible)
			end,
		},
		{
			name = "unit map",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local assigned, total = 0, 0
				for button in pairs(self.children) do
					total = total + 1
					local unit = button:GetAttribute("unit")
					if unit and not issecretvalue(unit) and UnitExists(unit) then
						assigned = assigned + 1
					end
				end
				return "INFO", assigned, total
			end,
		},
		{
			name = "preview",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return "INFO", self:PreviewKey() or "none"
			end,
		},
	}
end
