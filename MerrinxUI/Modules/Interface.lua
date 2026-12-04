local addonName, ns = ...

local L = ns.InterfaceLogic

local Interface = ns.addon:NewModule("Interface", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = true,
		cameraZoom = true,
		hideErrors = true,
		shiftCompare = true,
		hideAppearance = true,
		tipMouse = "BOTTOMRIGHT",
		lootSparkles = true,
		nodeGlow = false,
	},
	global = {
		savedCVars = {},
	},
}

local SOFT_UNIT = "softinteract"
local GOLD = { 1, 0.76, 0.26 }
local NODE_FIND_SPELLS = {
	herb = { 2383, 8387 },
	ore = { 2580, 8388 },
}

local TIP_POINTS = {
	TOPLEFT = { "BOTTOMRIGHT", -4, 6 },
	TOPRIGHT = { "BOTTOMLEFT", 4, 6 },
	BOTTOMLEFT = { "TOPRIGHT", -4, -20 },
	BOTTOMRIGHT = { "TOPLEFT", 18, -20 },
}

local function secret(v)
	return type(issecretvalue) == "function" and issecretvalue(v) == true
end

local function call(fn, ...)
	if type(fn) ~= "function" then
		return nil
	end
	local ok, value = pcall(fn, ...)
	if ok then
		return value
	end
	return nil
end

local function knownSpellChecker()
	if type(C_SpellBook) == "table" and type(C_SpellBook.IsSpellKnown) == "function" then
		return C_SpellBook.IsSpellKnown
	end
	if type(IsPlayerSpell) == "function" then
		return IsPlayerSpell
	end
	local isSpellKnown = _G.IsSpellKnown
	if type(isSpellKnown) == "function" then
		return isSpellKnown
	end
	return nil
end

function Interface:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Interface", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.errorStrings = {}
	self.cursorIDs = {}
	self.tipMouseHooked = false
	self.hideAppearanceHooked = false
	self.probeTexture = nil
	self.nodeGlowFrame = nil
	self.nodeGlowAnchor = nil
	self.nodeGlowPulse = 0
	self:BuildKeptErrors()
	self:SetupTipMouseHook()
	self:SetupAppearanceHook()
end

function Interface:OnEnable()
	self:ApplyAll()
end

function Interface:OnDisable()
	self:ApplyHideErrors(false)
	self:ApplyNodeGlow(false)
	self:ApplyCameraZoom(false)
	self:ApplyShiftCompare(false)
	self:ApplyLootSparkles(false)
	self:HideNodeGlow()
end

function Interface:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:ApplyAll()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Interface:SavedCVars()
	if type(self.db.global.savedCVars) ~= "table" then
		self.db.global.savedCVars = {}
	end
	return self.db.global.savedCVars
end

function Interface:RememberCVar(name)
	if type(GetCVar) ~= "function" then
		return
	end
	local current = GetCVar(name)
	if current ~= nil and not secret(current) then
		L.Remember(self:SavedCVars(), name, current)
	end
end

function Interface:SetManagedCVar(name, value)
	if type(SetCVar) ~= "function" then
		return
	end
	self:RememberCVar(name)
	pcall(SetCVar, name, tostring(value))
end

function Interface:RestoreCVar(name)
	if type(SetCVar) ~= "function" then
		return
	end
	local current = L.Restore(self:SavedCVars(), name)
	if current ~= nil then
		pcall(SetCVar, name, tostring(current))
	end
end

function Interface:BuildKeptErrors()
	local kept = {}
	for _, key in ipairs(L.KEPT_ERRORS) do
		local value = _G[key]
		if type(value) == "string" and not secret(value) then
			kept[value] = true
		end
	end
	self.errorStrings = kept
end

function Interface:ApplyCameraZoom(on)
	if on then
		if type(SetCVar) ~= "function" then
			return
		end
		self:RememberCVar("cameraDistanceMaxZoomFactor")
		local ok = pcall(SetCVar, "cameraDistanceMaxZoomFactor", "4")
		if not ok then
			pcall(SetCVar, "cameraDistanceMaxZoomFactor", "2.6")
		end
		return
	end
	self:RestoreCVar("cameraDistanceMaxZoomFactor")
end

function Interface:ApplyShiftCompare(on)
	if on then
		self:SetManagedCVar("alwaysCompareItems", "0")
		return
	end
	self:RestoreCVar("alwaysCompareItems")
end

function Interface:ApplyLootSparkles(on)
	if on then
		self:SetManagedCVar("outlineModeShowLootEffectWhenDisabled", "1")
		return
	end
	self:RestoreCVar("outlineModeShowLootEffectWhenDisabled")
end

function Interface:ApplyHideErrors(on)
	if not (type(UIErrorsFrame) == "table" and type(UIErrorsFrame.UnregisterEvent) == "function") then
		return
	end
	if on then
		UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
		self:RegisterEvent("UI_ERROR_MESSAGE", "OnErrorMessage")
		return
	end
	self:UnregisterEvent("UI_ERROR_MESSAGE")
	if type(UIErrorsFrame.RegisterEvent) == "function" then
		UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
	end
end

function Interface:OnErrorMessage(_, a1, a2)
	local message = type(a1) == "string" and a1 or a2
	if secret(message) then
		return
	end
	if
		L.KeepError(message, self.errorStrings)
		and type(UIErrorsFrame) == "table"
		and type(UIErrorsFrame.AddMessage) == "function"
	then
		UIErrorsFrame:AddMessage(message, 1, 0.1, 0.1)
	end
end

function Interface:SetupAppearanceHook()
	if self.hideAppearanceHooked then
		return
	end
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		return
	end
	self.hideAppearanceHooked = true
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
		if not (self:IsEnabled() and self.db.profile.hideAppearance) then
			return
		end
		self:HideAppearanceLines(tt)
	end)
end

function Interface:HideAppearanceLines(tt)
	if type(tt) ~= "table" or type(tt.GetName) ~= "function" then
		return
	end
	local name = tt:GetName()
	if type(name) ~= "string" or secret(name) then
		return
	end
	local changed = false
	for i = 1, tt:NumLines() do
		local left = _G[name .. "TextLeft" .. i]
		if type(left) == "table" and type(left.GetText) == "function" then
			local text = left:GetText()
			if
				not secret(text)
				and L.IsAppearanceLine(
					text,
					TRANSMOGRIFY_TOOLTIP_APPEARANCE_UNKNOWN,
					TRANSMOGRIFY_TOOLTIP_ITEM_UNKNOWN_APPEARANCE_KNOWN
				)
			then
				left:SetText("")
				left:Hide()
				changed = true
			end
		end
	end
	if changed and type(tt.Show) == "function" then
		tt:Show()
	end
end

function Interface:SetupTipMouseHook()
	if self.tipMouseHooked then
		return
	end
	if not (hooksecurefunc and GetCursorPosition and GameTooltip_SetDefaultAnchor and UIParent) then
		return
	end
	self.tipMouseHooked = true
	hooksecurefunc("GameTooltip_SetDefaultAnchor", function(tt, parent)
		if not self:IsEnabled() then
			return
		end
		local anchor = self.db.profile.tipMouse
		if anchor == "off" then
			return
		end
		local point = TIP_POINTS[anchor]
		if tt ~= GameTooltip or point == nil then
			return
		end
		local rawX, rawY = GetCursorPosition()
		if secret(rawX) or secret(rawY) then
			return
		end
		local scale = UIParent:GetEffectiveScale()
		tt:SetOwner(parent or UIParent, "ANCHOR_NONE")
		tt:ClearAllPoints()
		tt:SetPoint(point[1], UIParent, "BOTTOMLEFT", rawX / scale + point[2], rawY / scale + point[3])
	end)
end

function Interface:BuildCursorIDs()
	if next(self.cursorIDs) ~= nil then
		return
	end
	if type(GetFileIDFromPath) ~= "function" then
		return
	end
	for _, entry in ipairs({ { "GatherHerbs", "herb" }, { "Mine", "ore" } }) do
		for _, prefix in ipairs({ "", "Unable" }) do
			local id = call(GetFileIDFromPath, "Interface\\Cursor\\" .. prefix .. entry[1])
			if type(id) == "number" and not secret(id) then
				self.cursorIDs[id] = entry[2]
			end
		end
	end
end

function Interface:NodeKnown(kind)
	local checker = knownSpellChecker()
	if checker == nil then
		return true
	end
	for _, spellID in ipairs(NODE_FIND_SPELLS[kind] or {}) do
		if call(checker, spellID) then
			return true
		end
	end
	return false
end

function Interface:ProbeNodeKind(unit)
	if call(UnitIsGameObject, unit) ~= true then
		return nil
	end
	if self.probeTexture == nil then
		self.probeTexture = UIParent:CreateTexture(nil, "BACKGROUND")
		self.probeTexture:Hide()
	end
	if type(SetUnitCursorTexture) ~= "function" then
		return nil
	end
	if not pcall(SetUnitCursorTexture, self.probeTexture, unit, nil, true) then
		return nil
	end
	local texture = self.probeTexture:GetTexture()
	if secret(texture) then
		return nil
	end
	return L.NodeKind(texture, self.cursorIDs)
end

function Interface:BuildNodeGlowFrame()
	if self.nodeGlowFrame ~= nil then
		return
	end
	local frame = CreateFrame("Frame")
	frame:SetSize(120, 120)
	frame:Hide()
	local glow = frame:CreateTexture(nil, "BACKGROUND")
	glow:SetAllPoints()
	glow:SetTexture(ns.Media:Icon("glow"))
	glow:SetBlendMode("ADD")
	glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.5)
	local spark = frame:CreateTexture(nil, "ARTWORK")
	spark:SetAllPoints()
	spark:SetTexture(ns.Media:Icon("dispel"))
	spark:SetBlendMode("ADD")
	spark:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 0.75)
	frame.glow = glow
	frame.spark = spark
	self.nodeGlowFrame = frame
end

function Interface:ShowNodeGlow(plate)
	self:BuildNodeGlowFrame()
	if self.nodeGlowAnchor == plate and self.nodeGlowFrame:IsShown() then
		return
	end
	self.nodeGlowAnchor = plate
	self.nodeGlowPulse = 0
	self.nodeGlowFrame:ClearAllPoints()
	self.nodeGlowFrame:SetParent(plate)
	self.nodeGlowFrame:SetPoint("CENTER", plate, "CENTER", 0, -45)
	self.nodeGlowFrame:SetScript("OnUpdate", function(frame, elapsed)
		self.nodeGlowPulse = self.nodeGlowPulse + elapsed * 2
		local alpha = 0.45 + 0.25 * math.sin(self.nodeGlowPulse)
		frame.glow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], alpha)
		if frame.spark.SetRotation then
			frame.spark:SetRotation(self.nodeGlowPulse)
		end
	end)
	self.nodeGlowFrame:Show()
end

function Interface:HideNodeGlow()
	if self.nodeGlowFrame == nil then
		return
	end
	self.nodeGlowAnchor = nil
	self.nodeGlowFrame:SetScript("OnUpdate", nil)
	self.nodeGlowFrame:Hide()
	self.nodeGlowFrame:SetParent(UIParent)
end

function Interface:RefreshNodeGlow()
	if not (self:IsEnabled() and self.db.profile.nodeGlow) then
		self:HideNodeGlow()
		return
	end
	local kind = self:ProbeNodeKind(SOFT_UNIT)
	if kind == nil or not self:NodeKnown(kind) then
		self:HideNodeGlow()
		return
	end
	local plate = C_NamePlate and call(C_NamePlate.GetNamePlateForUnit, SOFT_UNIT)
	if plate then
		self:ShowNodeGlow(plate)
	else
		self:HideNodeGlow()
	end
end

function Interface:ApplyNodeGlow(on)
	if on then
		self:BuildCursorIDs()
		for name, value in pairs(L.NODE_CVARS) do
			self:SetManagedCVar(name, value)
		end
		self:RegisterEvent("PLAYER_SOFT_INTERACT_CHANGED", "RefreshNodeGlow")
		self:RegisterEvent("NAME_PLATE_UNIT_ADDED", "RefreshNodeGlow")
		self:RegisterEvent("PLAYER_REGEN_DISABLED", "OnRegenDisabled")
		self:RefreshNodeGlow()
		return
	end
	self:UnregisterEvent("PLAYER_SOFT_INTERACT_CHANGED")
	self:UnregisterEvent("NAME_PLATE_UNIT_ADDED")
	self:UnregisterEvent("PLAYER_REGEN_DISABLED")
	self:HideNodeGlow()
	for name in pairs(L.NODE_CVARS) do
		self:RestoreCVar(name)
	end
end

function Interface:OnRegenDisabled()
	self:HideNodeGlow()
end

function Interface:ApplyAll()
	local p = self.db.profile
	self:ApplyCameraZoom(p.cameraZoom)
	self:ApplyShiftCompare(p.shiftCompare)
	self:ApplyLootSparkles(p.lootSparkles)
	self:ApplyHideErrors(p.hideErrors)
	self:ApplyNodeGlow(p.nodeGlow)
end

function Interface:GetTabOptions()
	local m = self
	local function get(key)
		return function()
			return m.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			m.db.profile[key] = value
			m:Refresh()
		end
	end

	return {
		type = "group",
		name = "Interface",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				get = get("enabled"),
				set = set("enabled"),
			},
			cameraZoom = {
				type = "toggle",
				name = "Max camera zoom",
				order = 2,
				get = get("cameraZoom"),
				set = set("cameraZoom"),
			},
			hideErrors = {
				type = "toggle",
				name = "Hide most red errors",
				order = 3,
				get = get("hideErrors"),
				set = set("hideErrors"),
			},
			shiftCompare = {
				type = "toggle",
				name = "Compare items only with Shift",
				order = 4,
				get = get("shiftCompare"),
				set = set("shiftCompare"),
			},
			hideAppearance = {
				type = "toggle",
				name = "Hide appearance hint lines",
				order = 5,
				get = get("hideAppearance"),
				set = set("hideAppearance"),
			},
			tipMouse = {
				type = "select",
				name = "Tooltip at mouse",
				order = 6,
				values = {
					off = "Off",
					TOPLEFT = "Top left",
					TOPRIGHT = "Top right",
					BOTTOMLEFT = "Bottom left",
					BOTTOMRIGHT = "Bottom right",
				},
				get = get("tipMouse"),
				set = set("tipMouse"),
			},
			lootSparkles = {
				type = "toggle",
				name = "Quest loot sparkles",
				order = 7,
				get = get("lootSparkles"),
				set = set("lootSparkles"),
			},
			nodeGlow = {
				type = "toggle",
				name = "Node glow",
				order = 8,
				get = get("nodeGlow"),
				set = set("nodeGlow"),
			},
		},
	}
end

function Interface:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					GetCVar = GetCVar,
					SetCVar = SetCVar,
					hooksecurefunc = hooksecurefunc,
					TooltipDataProcessor = TooltipDataProcessor,
					GameTooltip_SetDefaultAnchor = GameTooltip_SetDefaultAnchor,
					UnitIsGameObject = UnitIsGameObject,
					SetUnitCursorTexture = SetUnitCursorTexture,
					GetFileIDFromPath = GetFileIDFromPath,
				}) do
					if fn == nil then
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
			name = "saved cvars",
			run = function()
				local count = 0
				for _ in pairs(self:SavedCVars()) do
					count = count + 1
				end
				return "INFO", count
			end,
		},
		{
			name = "node glow",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				return "INFO", self.db.profile.nodeGlow, self.nodeGlowFrame and self.nodeGlowFrame:IsShown() or false
			end,
		},
	}
end
