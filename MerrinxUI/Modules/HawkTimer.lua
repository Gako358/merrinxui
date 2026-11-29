local addonName, ns = ...

local L = ns.HawkTimerLogic
local FontLogic = ns.FontLogic

local HawkTimer = ns.addon:NewModule("HawkTimer", "AceEvent-3.0")

local COLORS = { { 1, 0.5, 0 }, { 0.2, 0.6, 1 } }
local GAP = 2
local TEXT_INTERVAL = 0.1
local FALLBACK_TEXTURE = 134400

local defaults = {
	profile = {
		enabled = true,
		width = 180,
		height = 16,
		barTexture = FontLogic.GLOBAL,
		font = FontLogic.GLOBAL,
		fontSize = 12,
		growUp = false,
		position = { point = "CENTER", x = 0, y = -120 },
	},
}

function HawkTimer:CreateBar()
	local bar = CreateFrame("Frame", nil, self.frame)
	bar:Hide()

	local icon = bar:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT")
	icon:SetPoint("BOTTOMLEFT")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	local status = CreateFrame("StatusBar", nil, bar)
	status:SetPoint("TOPLEFT", icon, "TOPRIGHT", GAP, 0)
	status:SetPoint("BOTTOMRIGHT")

	local bg = status:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.5)

	local left = status:CreateFontString(nil, "OVERLAY")
	left:SetPoint("LEFT", status, "LEFT", 4, 0)
	left:SetJustifyH("LEFT")

	local right = status:CreateFontString(nil, "OVERLAY")
	right:SetPoint("RIGHT", status, "RIGHT", -4, 0)

	return { frame = bar, icon = icon, status = status, left = left, right = right }
end

function HawkTimer:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("HawkTimer", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	local _, class = UnitClass("player")
	self.class = class
	self.hawks = {}

	if self.class ~= "HUNTER" then
		return
	end

	local frame = CreateFrame("Frame", addonName .. "HawkTimer", UIParent)
	frame:Hide()
	self.frame = frame

	self.bars = { self:CreateBar(), self:CreateBar() }

	local elapsed = 0
	frame:SetScript("OnUpdate", function(_, dt)
		elapsed = elapsed + dt
		if elapsed >= TEXT_INTERVAL then
			elapsed = 0
			self:Render()
		end
	end)

	self.events = CreateFrame("Frame")
	self.events:SetScript("OnEvent", function(_, _, _, _, spellID)
		self:OnSpellcast(spellID)
	end)

	ns.Mover:Register(frame, "Summon Hawk", function()
		return self.db.profile.position
	end)
end

function HawkTimer:OnEnable()
	if self.frame == nil then
		return
	end
	self.events:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
	self:RegisterEvent("PLAYER_DEAD", "Clear")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "Clear")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "Render")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "Layout")
	self:Layout()
end

function HawkTimer:OnDisable()
	if self.frame == nil then
		return
	end
	self.events:UnregisterAllEvents()
	self.hawks = {}
	self.frame:Hide()
end

function HawkTimer:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			self:Layout()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function HawkTimer:OnSpellcast(spellID)
	if issecretvalue(spellID) or not L.IsHawkSpell(spellID) then
		return
	end
	self.hawks = L.Add(self.hawks, spellID, GetTime())
	ns.Debug:Log("HawkTimer", "summon", spellID, #self.hawks)
	self:Render()
end

function HawkTimer:Clear()
	self.hawks = {}
	self:Render()
end

function HawkTimer:Layout()
	if self.frame == nil or not self:IsEnabled() then
		return
	end
	local p = self.db.profile
	self.frame:SetSize(p.width, 2 * p.height + GAP)
	ns.Mover:Apply(self.frame)
	local edge = p.growUp and "BOTTOM" or "TOP"
	for slot, bar in ipairs(self.bars) do
		bar.frame:ClearAllPoints()
		bar.frame:SetSize(p.width, p.height)
		local y = L.BarOffset(slot, p.height, GAP, p.growUp)
		bar.frame:SetPoint(edge .. "LEFT", self.frame, edge .. "LEFT", 0, y)
		bar.frame:SetPoint(edge .. "RIGHT", self.frame, edge .. "RIGHT", 0, y)
		bar.icon:SetSize(p.height, p.height)
		bar.status:SetMinMaxValues(0, L.DURATION)
		ns.Media:SetStatusBarTexture(bar.status, p.barTexture)
		ns.Media:SetFont(bar.left, p.font, p.fontSize, "OUTLINE")
		ns.Media:SetFont(bar.right, p.font, p.fontSize, "OUTLINE")
	end
	self:Render()
end

function HawkTimer:Shown()
	if ns.Mover:IsUnlocked() then
		return L.Preview(GetTime()), true
	end
	self.hawks = L.Prune(self.hawks, GetTime())
	return self.hawks, false
end

function HawkTimer:Render()
	if self.frame == nil or not self:IsEnabled() then
		return
	end
	local list = self:Shown()
	if #list == 0 then
		self.frame:Hide()
		return
	end

	local now = GetTime()
	local byslot = {}
	for _, hawk in ipairs(list) do
		byslot[hawk.slot] = hawk
	end

	for slot, bar in ipairs(self.bars) do
		local hawk = byslot[slot]
		if hawk then
			local remaining = L.Remaining(hawk, now)
			local c = COLORS[slot]
			bar.status:SetValue(remaining)
			bar.status:SetStatusBarColor(c[1], c[2], c[3])
			bar.icon:SetTexture(C_Spell.GetSpellTexture(hawk.spellID) or FALLBACK_TEXTURE)
			bar.left:SetText("Hawk " .. slot)
			bar.right:SetText(L.Format(remaining))
			bar.frame:Show()
		else
			bar.frame:Hide()
		end
	end
	self.frame:Show()
end

function HawkTimer:GetSectionOptions()
	if self.frame == nil then
		return nil
	end

	local ht = self
	local function get(key)
		return function()
			return ht.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			ht.db.profile[key] = value
			ht:Refresh()
		end
	end

	local args = {
		enabled = {
			type = "toggle",
			name = "Enabled",
			order = 1,
			desc = "Shows a timer bar for each active Summon Hawk",
			get = get("enabled"),
			set = set("enabled"),
		},
		width = {
			type = "range",
			name = "Width",
			order = 2,
			min = 80,
			max = 400,
			step = 1,
			get = get("width"),
			set = set("width"),
		},
		height = {
			type = "range",
			name = "Height",
			order = 3,
			min = 8,
			max = 40,
			step = 1,
			get = get("height"),
			set = set("height"),
		},
		barTexture = {
			type = "select",
			name = "Bar texture",
			order = 4,
			dialogControl = "LSM30_Statusbar",
			values = function()
				return ns.Media:Values("statusbar", ht.db.profile.barTexture)
			end,
			get = get("barTexture"),
			set = set("barTexture"),
		},
		font = {
			type = "select",
			name = "Font",
			order = 5,
			dialogControl = "LSM30_Font",
			values = function()
				return ns.Media:Values("font", ht.db.profile.font)
			end,
			get = get("font"),
			set = set("font"),
		},
		fontSize = {
			type = "range",
			name = "Font size",
			order = 6,
			min = 8,
			max = 24,
			step = 1,
			get = get("fontSize"),
			set = set("fontSize"),
		},
		growUp = {
			type = "toggle",
			name = "Grow upwards",
			order = 7,
			desc = "Stacks the second hawk bar above the first instead of below",
			get = get("growUp"),
			set = set("growUp"),
		},
	}

	return { type = "group", inline = true, name = "Summon Hawk", args = args }
end

function HawkTimer:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for name, fn in pairs({
					["C_Spell.GetSpellTexture"] = C_Spell and C_Spell.GetSpellTexture,
					GetTime = GetTime,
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
			name = "hawks",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if self.frame == nil then
					return "SKIP", "not a hunter"
				end
				local now = GetTime()
				local out = {}
				for _, hawk in ipairs(self.hawks) do
					out[#out + 1] = hawk.slot .. ":" .. hawk.spellID .. ":" .. L.Format(L.Remaining(hawk, now))
				end
				if #out == 0 then
					return "INFO", "none"
				end
				return "INFO", unpack(out, 1, #out)
			end,
		},
		{
			name = "frame",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if self.frame == nil then
					return "SKIP", "not a hunter"
				end
				local list = self:Shown()
				local shown = self.frame:IsShown()
				local expected = #list > 0
				return (shown == expected) and "PASS" or "FAIL", shown, #list
			end,
		},
	}
end
