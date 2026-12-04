local addonName, ns = ...

local L = ns.WindowsLogic

local Windows = ns.addon:NewModule("Windows", "AceEvent-3.0")

local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"
local SCALE_PX_PER_STEP = 400

local LOD_ADDONS = {
	Blizzard_AuctionUI = { "AuctionFrame" },
	Blizzard_AuctionHouseUI = { "AuctionHouseFrame" },
	Blizzard_InspectUI = { "InspectFrame" },
	Blizzard_TalentUI = { "PlayerTalentFrame", "TalentFrame" },
	Blizzard_TrainerUI = { "ClassTrainerFrame" },
	Blizzard_TradeSkillUI = { "TradeSkillFrame", "CraftFrame" },
	Blizzard_StableUI = { "PetStableFrame" },
	Blizzard_GuildRegistrar = { "GuildRegistrarFrame" },
	Blizzard_PetitionUI = { "PetitionFrame" },
}

local defaults = {
	profile = {
		enabled = true,
		moveWindows = true,
		resizeWindows = true,
		classColors = true,
		ammoCount = true,
		positions = {},
		scales = {},
	},
}

local function rounded(v)
	if type(v) ~= "number" then
		return 0
	end
	if v >= 0 then
		return math.floor(v + 0.5)
	end
	return math.ceil(v - 0.5)
end

local function healthBar(frame)
	if type(frame) ~= "table" then
		return nil
	end
	return frame.healthbar or frame.HealthBar
end

function Windows:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("Windows", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.attachCallbacks = {}
	self.attached = setmetatable({}, { __mode = "k" })
	self.moving = setmetatable({}, { __mode = "k" })
	self.wasClamped = setmetatable({}, { __mode = "k" })
	self.barOrigTexture = setmetatable({}, { __mode = "k" })
	self.barOrigColor = setmetatable({}, { __mode = "k" })
	self.barColored = setmetatable({}, { __mode = "k" })
	self.sizerFrame = CreateFrame("Frame")
end

function Windows:OnEnable()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "RefreshState")
	self:RegisterEvent("BAG_UPDATE_DELAYED", "UpdateAmmo")
	self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "UpdateAmmo")
	self:RegisterEvent("UNIT_INVENTORY_CHANGED", "UpdateAmmo")
	self:EnsureHooks()
	self:AttachWindows()
	self:RefreshState()
end

function Windows:OnDisable()
	self:StopResize()
	self:HideAmmo()
	self:RefreshClassColors()
end

function Windows:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:RefreshState()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function Windows:EnsureHooks()
	if not self.panelHook and type(hooksecurefunc) == "function" and type(UpdateUIPanelPositions) == "function" then
		self.panelHook = true
		hooksecurefunc("UpdateUIPanelPositions", function()
			self:ReapplyPositions()
		end)
	end

	if not self.healthHook and type(hooksecurefunc) == "function" then
		if type(UnitFrameHealthBar_Update) == "function" then
			hooksecurefunc("UnitFrameHealthBar_Update", function(bar, unit)
				self:ApplyClassColor(bar, unit)
			end)
			self.healthHook = true
		end
		if type(HealthBar_OnValueChanged) == "function" then
			hooksecurefunc("HealthBar_OnValueChanged", function(bar)
				self:ApplyClassColor(bar)
			end)
			self.healthHook = true
		end
	end

	if not self.itemCountHook and type(hooksecurefunc) == "function" and type(SetItemButtonCount) == "function" then
		self.itemCountHook = true
		hooksecurefunc("SetItemButtonCount", function(btn)
			if btn == CharacterAmmoSlot then
				self:UpdateAmmo()
			end
		end)
	end
end

function Windows:RefreshState()
	if not self:IsEnabled() then
		return
	end
	self:AttachWindows()
	self:ReapplyPositions()
	self:ReapplyScales()
	self:RefreshClassColors()
	self:UpdateAmmo()
end

function Windows:AttachWindows()
	for _, name in ipairs(L.WINDOWS) do
		self:AttachFrame(name)
	end

	if type(EventUtil) == "table" and type(EventUtil.ContinueOnAddOnLoaded) == "function" then
		for addon, names in pairs(LOD_ADDONS) do
			if not self.attachCallbacks[addon] then
				self.attachCallbacks[addon] = true
				EventUtil.ContinueOnAddOnLoaded(addon, function()
					for _, name in ipairs(names) do
						self:AttachFrame(name)
					end
					self:RefreshState()
				end)
			end
		end
	end
end

function Windows:AttachFrame(name)
	local frame = _G[name]
	if type(frame) ~= "table" or self.attached[frame] then
		return
	end
	if frame.IsForbidden and frame:IsForbidden() then
		return
	end

	self.attached[frame] = true
	frame:SetMovable(true)
	if frame.EnableMouse then
		frame:EnableMouse(true)
	end

	local function down(_, button)
		if not self:IsEnabled() then
			return
		end
		if button == "RightButton" then
			if self.db.profile.resizeWindows and IsControlKeyDown and IsControlKeyDown() then
				self:StartResize(name, frame)
			end
			return
		end
		if button ~= "LeftButton" or not self.db.profile.moveWindows then
			return
		end
		if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
			return
		end
		if frame.SetClampedToScreen then
			self.wasClamped[frame] = frame.IsClampedToScreen and frame:IsClampedToScreen() or false
			frame:SetClampedToScreen(true)
		end
		self.moving[frame] = true
		frame:StartMoving()
	end

	local function up(_, button)
		if button == "RightButton" then
			self:StopResize()
			return
		end
		if not self.moving[frame] then
			return
		end
		self.moving[frame] = nil
		frame:StopMovingOrSizing()
		if frame.SetClampedToScreen then
			frame:SetClampedToScreen(self.wasClamped[frame] == true)
		end
		self.wasClamped[frame] = nil
		self:SavePosition(name, frame)
	end

	local handles = {
		frame,
		frame.TitleContainer,
		type(frame.BorderFrame) == "table" and frame.BorderFrame.TitleContainer or nil,
	}

	for _, handle in ipairs(handles) do
		if type(handle) == "table" and handle.HookScript then
			if handle ~= frame and handle.EnableMouse then
				handle:EnableMouse(true)
			end
			handle:HookScript("OnMouseDown", down)
			handle:HookScript("OnMouseUp", up)
		end
	end

	frame:HookScript("OnShow", function(owner)
		self:ApplyScale(name, owner)
		self:ApplyPosition(name, owner)
	end)

	self:ApplyScale(name, frame)
	self:ApplyPosition(name, frame)
end

function Windows:SavePosition(name, frame)
	local point, _, relPoint, x, y = frame:GetPoint(1)
	if type(point) ~= "string" or type(relPoint) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then
		return
	end
	self.db.profile.positions[name] = { point, relPoint, rounded(x), rounded(y) }
end

function Windows:ApplyPosition(name, frame)
	local p = self.db.profile.positions[name]
	if type(p) ~= "table" then
		return
	end

	ns.Combat:Run("Windows:" .. name, function()
		if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
			return
		end
		frame:ClearAllPoints()
		frame:SetPoint(p[1] or "CENTER", UIParent, p[2] or p[1] or "CENTER", p[3] or 0, p[4] or 0)
	end)
end

function Windows:ReapplyPositions()
	if not self:IsEnabled() or not self.db.profile.moveWindows then
		return
	end
	for name in pairs(self.db.profile.positions) do
		local frame = _G[name]
		if type(frame) == "table" and self.attached[frame] and not self.moving[frame] and frame:IsShown() then
			self:ApplyPosition(name, frame)
		end
	end
end

function Windows:ApplyScale(name, frame)
	if not self.db.profile.resizeWindows then
		return
	end
	local scale = self.db.profile.scales[name]
	if type(scale) ~= "number" then
		return
	end
	scale = L.ClampScale(scale)
	ns.Combat:Run("Windows:scale:" .. name, function()
		if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
			return
		end
		frame:SetScale(scale)
	end)
end

function Windows:ReapplyScales()
	if not self:IsEnabled() or not self.db.profile.resizeWindows then
		return
	end
	for name in pairs(self.db.profile.scales) do
		local frame = _G[name]
		if type(frame) == "table" and self.attached[frame] then
			self:ApplyScale(name, frame)
		end
	end
end

function Windows:StartResize(name, frame)
	if InCombatLockdown() and frame.IsProtected and frame:IsProtected() then
		return
	end

	local _, y = GetCursorPosition()
	self.sizer = {
		name = name,
		frame = frame,
		startY = y,
		startScale = frame:GetScale() or 1,
		currentScale = frame:GetScale() or 1,
	}
	self.sizerFrame:SetScript("OnUpdate", function()
		self:ResizeUpdate()
	end)
end

function Windows:ResizeUpdate()
	local z = self.sizer
	if z == nil then
		return
	end
	if IsMouseButtonDown and not IsMouseButtonDown("RightButton") then
		self:StopResize()
		return
	end
	local _, y = GetCursorPosition()
	local scale = L.DragScale(z.startScale, z.startY, y, SCALE_PX_PER_STEP)
	if math.abs(scale - z.currentScale) < 0.001 then
		return
	end
	z.currentScale = scale
	z.dragged = true
	if not (InCombatLockdown() and z.frame.IsProtected and z.frame:IsProtected()) then
		z.frame:SetScale(scale)
	end
end

function Windows:StopResize()
	local z = self.sizer
	if z == nil then
		return
	end

	self.sizer = nil
	self.sizerFrame:SetScript("OnUpdate", nil)
	if not z.dragged then
		return
	end

	ns.Combat:Run("Windows:scale:" .. z.name, function()
		if InCombatLockdown() and z.frame.IsProtected and z.frame:IsProtected() then
			return
		end
		local scale = L.ClampScale(z.currentScale)
		z.frame:SetScale(scale)
		self.db.profile.scales[z.name] = (math.abs(scale - 1) > 0.001) and scale or nil
		if self.db.profile.moveWindows then
			self:SavePosition(z.name, z.frame)
		end
	end)
end

function Windows:RestoreBar(bar)
	if type(bar) ~= "table" then
		return
	end
	local tex = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
	local origTexture = self.barOrigTexture[bar]
	if tex and origTexture then
		tex:SetTexture(origTexture)
	end
	local origColor = self.barOrigColor[bar]
	if origColor then
		bar:SetStatusBarColor(origColor[1], origColor[2], origColor[3])
	end
	self.barColored[bar] = nil
end

function Windows:ApplyClassColor(bar, unit)
	if type(bar) ~= "table" or type(bar.SetStatusBarColor) ~= "function" then
		return
	end
	if not self:IsEnabled() or not self.db.profile.classColors then
		self:RestoreBar(bar)
		return
	end

	unit = unit or bar.unit
	if type(unit) ~= "string" or issecretvalue(unit) or not UnitIsPlayer then
		self:RestoreBar(bar)
		return
	end
	local isPlayer = UnitIsPlayer(unit)
	if issecretvalue(isPlayer) or not isPlayer then
		self:RestoreBar(bar)
		return
	end

	local _, class = UnitClass(unit)
	if type(class) ~= "string" or issecretvalue(class) then
		self:RestoreBar(bar)
		return
	end
	local colors = RAID_CLASS_COLORS
	local color = type(colors) == "table" and colors[class] or nil
	if type(color) ~= "table" then
		self:RestoreBar(bar)
		return
	end

	if not self.barOrigColor[bar] and bar.GetStatusBarColor then
		local r, g, b = bar:GetStatusBarColor()
		self.barOrigColor[bar] = { r or 1, g or 1, b or 1 }
	end

	local tex = bar.GetStatusBarTexture and bar:GetStatusBarTexture()
	if tex then
		if not self.barOrigTexture[bar] and tex.GetTexture then
			self.barOrigTexture[bar] = tex:GetTexture()
		end
		tex:SetTexture(BAR_TEXTURE)
	end

	bar:SetStatusBarColor(color.r, color.g, color.b)
	self.barColored[bar] = true
end

function Windows:RefreshClassColors()
	for _, name in ipairs(L.UNIT_FRAMES) do
		local frame = _G[name]
		local bar = healthBar(frame)
		if bar then
			self:ApplyClassColor(bar, bar.unit or frame.unit)
		end
	end
end

function Windows:EnsureAmmo()
	if type(CharacterAmmoSlot) ~= "table" then
		return nil
	end
	if self.ammoText then
		return self.ammoText
	end

	local text = CharacterAmmoSlot:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
	text:SetPoint("BOTTOMRIGHT", CharacterAmmoSlot, "BOTTOMRIGHT", -2, 2)
	text:SetJustifyH("RIGHT")
	self.ammoText = text
	return text
end

function Windows:HideAmmo()
	if self.ammoText then
		self.ammoText:SetText("")
		self.ammoText:Hide()
	end
end

function Windows:UpdateAmmo()
	local text = self:EnsureAmmo()
	if not text then
		return
	end

	local _, class = UnitClass("player")
	if not self:IsEnabled() or not self.db.profile.ammoCount or class ~= "HUNTER" then
		self:HideAmmo()
		return
	end

	local count = GetInventoryItemCount("player", 0)
	text:SetText(L.AmmoText(count))
	text:Show()
end

function Windows:GetTabOptions()
	local w = self
	local function get(key)
		return function()
			return w.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			w.db.profile[key] = value
			w:Refresh()
		end
	end

	return {
		type = "group",
		name = "Windows",
		args = {
			enabled = { type = "toggle", name = "Enabled", order = 1, get = get("enabled"), set = set("enabled") },
			moveWindows = {
				type = "toggle",
				name = "Move windows",
				order = 2,
				desc = "Drag frame titles with the left mouse button",
				get = get("moveWindows"),
				set = set("moveWindows"),
			},
			resizeWindows = {
				type = "toggle",
				name = "Resize windows",
				order = 3,
				desc = "Ctrl + right-drag to set scale",
				get = get("resizeWindows"),
				set = set("resizeWindows"),
			},
			classColors = {
				type = "toggle",
				name = "Class colours on unit frames",
				order = 4,
				get = get("classColors"),
				set = set("classColors"),
			},
			ammoCount = {
				type = "toggle",
				name = "Hunter ammo count",
				order = 5,
				get = get("ammoCount"),
				set = set("ammoCount"),
			},
		},
	}
end

function Windows:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				local function check(name, value)
					if type(value) ~= "function" then
						table.insert(missing, name)
					end
				end

				check("UpdateUIPanelPositions", UpdateUIPanelPositions)
				check("GetInventoryItemCount", GetInventoryItemCount)
				check("GetCursorPosition", GetCursorPosition)
				check("UnitFrameHealthBar_Update", UnitFrameHealthBar_Update)
				check("HealthBar_OnValueChanged", HealthBar_OnValueChanged)
				check("EventUtil.ContinueOnAddOnLoaded", type(EventUtil) == "table" and EventUtil.ContinueOnAddOnLoaded)

				if #missing > 0 then
					table.sort(missing)
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "windows",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local attached = 0
				for _, name in ipairs(L.WINDOWS) do
					local frame = _G[name]
					if type(frame) == "table" and self.attached[frame] then
						attached = attached + 1
					end
				end
				return "INFO", attached, #L.WINDOWS
			end,
		},
		{
			name = "ammo",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local text = self:EnsureAmmo()
				if not text then
					return "INFO", "no CharacterAmmoSlot"
				end
				return "INFO", text:IsShown(), text:GetText()
			end,
		},
	}
end
