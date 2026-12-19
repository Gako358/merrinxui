local addonName, ns = ...

local L = ns.HealerManaLogic
local FontLogic = ns.FontLogic

local HealerMana = ns.addon:NewModule("HealerMana", "AceEvent-3.0")

local CLASS_TEXTURE = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local ICON_GAP = 2

local function RowWidth(size)
	return size * 10 + ICON_GAP
end

local function Plain(v)
	if issecretvalue(v) then
		return nil
	end
	return v
end

local defaults = {
	profile = {
		enabled = true,
		threshold = 40,
		warning = true,
		font = FontLogic.GLOBAL,
		fontSize = 14,
		position = { point = "CENTER", x = -300, y = 100 },
		warningPosition = { point = "CENTER", x = 0, y = 260 },
	},
}

local UNIT_EVENTS = {
	"UNIT_POWER_UPDATE",
	"UNIT_MAXPOWER",
	"UNIT_DISPLAYPOWER",
	"UNIT_CONNECTION",
	"UNIT_HEALTH",
	"UNIT_NAME_UPDATE",
}

local API_PATHS = {
	"UnitPowerPercent",
	"UnitPowerType",
	"UnitGroupRolesAssigned",
	"IsInGroup",
	"IsInRaid",
	"GetNumGroupMembers",
	"IsInInstance",
	"UnitIsDeadOrGhost",
	"UnitIsConnected",
	"UnitGUID",
	"CreateColor",
	"C_CurveUtil.CreateColorCurve",
	"CurveConstants.ScaleTo100",
	"Enum.LuaCurveType.Step",
	"Enum.PowerType.Mana",
	"CLASS_ICON_TCOORDS",
}

local function resolvePath(path)
	local obj = _G
	for part in path:gmatch("[^.]+") do
		if type(obj) ~= "table" then
			return nil
		end
		obj = obj[part]
	end
	return obj
end

function HealerMana:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("HealerMana", defaults)
	self:SetEnabledState(self.db.profile.enabled)

	self.last = {}
	self.flash = {}
	self.rows = {}
	self.pool = {}

	local p = self.db.profile

	local list = CreateFrame("Frame", addonName .. "HealerMana", UIParent)
	list:SetSize(RowWidth(p.fontSize), p.fontSize + 4)
	list:Hide()
	self.list = list

	ns.Mover:Register(
		list,
		"Healer Mana",
		function()
			return self.db.profile.position
		end,
		nil,
		function()
			return "TOPLEFT"
		end
	)

	local warningFrame = CreateFrame("Frame", addonName .. "HealerManaWarning", UIParent)
	warningFrame:SetSize(120, 24)
	warningFrame:Hide()
	self.warningFrame = warningFrame

	local text = warningFrame:CreateFontString(nil, "OVERLAY")
	text:SetPoint("CENTER")
	text:SetTextColor(unpack(L.WARNING_COLOR))
	warningFrame.text = text

	ns.Mover:Register(warningFrame, "Healer Mana Warning", function()
		return self.db.profile.warningPosition
	end)
end

function HealerMana:OnEnable()
	self:RegisterEvent("GROUP_ROSTER_UPDATE", "Rebuild")
	self:RegisterEvent("PLAYER_ROLES_ASSIGNED", "Rebuild")
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "Rebuild")
	self:RegisterMessage("MERRINXUI_LOCK_CHANGED", "Rebuild")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", "OnMediaChanged")

	ns.Mover:Apply(self.list)
	ns.Mover:Apply(self.warningFrame)
	self:BuildCurve()
	self:Layout()
	self:Rebuild()
end

function HealerMana:OnDisable()
	self.list:Hide()
	self.warningFrame:Hide()
	for _, row in pairs(self.pool) do
		row.events:UnregisterAllEvents()
	end
	wipe(self.flash)
end

function HealerMana:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			ns.Mover:Apply(self.list)
			ns.Mover:Apply(self.warningFrame)
			self:Layout()
			self:Rebuild()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function HealerMana:OnMediaChanged(_, mediatype, key)
	if mediatype == "font" and (key == nil or key == ns.Media:Resolve("font", self.db.profile.font)) then
		self:Layout()
	end
end

function HealerMana:Layout()
	local p = self.db.profile
	local h = p.fontSize + 4
	for i, row in pairs(self.pool) do
		row.icon:SetSize(p.fontSize, p.fontSize)
		ns.Media:SetFont(row.name, p.font, p.fontSize, "OUTLINE")
		row.name:SetWidth(p.fontSize * 6)
		ns.Media:SetFont(row.value, p.font, p.fontSize, "OUTLINE")
		ns.Media:SetFont(row.warn, p.font, p.fontSize, "OUTLINE")
		row:SetSize(RowWidth(p.fontSize), h)
		row:ClearAllPoints()
		row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -(i - 1) * h)
	end
	self.list:SetWidth(RowWidth(p.fontSize))
	ns.Media:SetFont(self.warningFrame.text, p.font, p.fontSize, "OUTLINE")
	self:RenderWarnings()
end

function HealerMana:EnsureRow(i)
	local row = self.pool[i]
	if row then
		return row
	end
	if i > L.MAX_RAID then
		return nil
	end

	local p = self.db.profile
	local h = p.fontSize + 4

	row = CreateFrame("Frame", nil, self.list)
	row:SetSize(RowWidth(p.fontSize), h)
	row:SetPoint("TOPLEFT", self.list, "TOPLEFT", 0, -(i - 1) * h)

	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(p.fontSize, p.fontSize)
	row.icon:SetPoint("LEFT", row, "LEFT", 0, 0)

	row.name = row:CreateFontString(nil, "OVERLAY")
	row.name:SetPoint("LEFT", row.icon, "RIGHT", ICON_GAP, 0)
	row.name:SetWidth(p.fontSize * 6)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)

	row.value = row:CreateFontString(nil, "OVERLAY")
	row.value:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
	row.value:SetJustifyH("LEFT")
	row.value:SetWordWrap(false)

	row.warn = self.warningFrame:CreateFontString(nil, "OVERLAY")
	row.warn:SetJustifyH("CENTER")
	row.warn:SetWordWrap(false)
	row.warn:Hide()

	ns.Media:SetFont(row.name, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(row.value, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(row.warn, p.font, p.fontSize, "OUTLINE")

	row.events = CreateFrame("Frame")
	row.events:SetScript("OnEvent", function(_, event)
		if event == "UNIT_NAME_UPDATE" then
			self:Rebuild()
		else
			self:UpdateRow(row)
		end
	end)

	self.pool[i] = row
	return row
end

function HealerMana:HideAll()
	self.rows = {}
	self.list:Hide()
	self.warningFrame:Hide()
	wipe(self.flash)
	wipe(self.last)
	for _, row in pairs(self.pool) do
		row.events:UnregisterAllEvents()
		row:Hide()
		row.warn:Hide()
	end
end

function HealerMana:BindRows(rows)
	local n = #rows
	local h = math.max(1, n) * (self.db.profile.fontSize + 4)
	local changed = self.list:GetHeight() ~= h
	self.list:SetHeight(h)
	if changed then
		ns.Mover:Apply(self.list)
	end
	for i = 1, n do
		local entry = rows[i]
		local row = self:EnsureRow(i)
		if row then
			row.events:UnregisterAllEvents()
			row.unit = entry.unit
			row.order = entry.order
			row.classFile = entry.classFile
			row.key = entry.key
			if entry.unit then
				for _, event in ipairs(UNIT_EVENTS) do
					row.events:RegisterUnitEvent(event, entry.unit)
				end
			end
			self:RenderRow(row, entry)
			row:Show()
		end
	end

	for i, row in pairs(self.pool) do
		if i > n then
			row.events:UnregisterAllEvents()
			row:Hide()
			row.warn:Hide()
		end
	end
end

function HealerMana:Rebuild()
	local p = self.db.profile
	local th = L.Threshold(p.threshold)
	if self.curveThreshold ~= th then
		self:BuildCurve()
	end

	if ns.Mover:IsUnlocked() then
		local rows = L.Preview(th)
		self.rows = rows
		self:BindRows(rows)
		self.list:Show()
		self:RenderWarnings()
		return
	end

	local inGroup = Plain(IsInGroup())
	local instanceType = Plain(select(2, IsInInstance()))
	if not L.Visible(inGroup, instanceType) then
		self:HideAll()
		return
	end

	local members = {}
	local units = L.Units(Plain(IsInRaid()) == true, Plain(GetNumGroupMembers()))
	for i, u in ipairs(units) do
		if Plain(UnitExists(u)) == true then
			members[#members + 1] = {
				unit = u,
				order = i,
				role = Plain(UnitGroupRolesAssigned(u)),
				classFile = Plain(select(2, UnitClass(u))),
			}
		end
	end

	local healers, mode = L.SelectHealers(members)
	self.mode = mode

	local rows, keys = {}, {}
	local fired = false
	for _, member in ipairs(healers) do
		local reading = self:Read(member)
		local row = L.Row(reading, self.last[reading.key], th)
		row.raw = reading.raw
		rows[#rows + 1] = row
		if reading.key ~= nil then
			keys[reading.key] = true
		end
		if self:TrackWarning(reading, row, th) then
			fired = true
		end
	end
	L.Sort(rows)
	self.rows = rows

	L.Prune(self.last, keys)
	L.Prune(self.flash, keys)

	self:BindRows(rows)
	self.list:SetShown(#rows > 0)

	self:RenderWarnings()
	if fired then
		C_Timer.After(L.FLASH_SECONDS + 0.05, function()
			self:RenderWarnings()
		end)
	end
end

function HealerMana:Read(member)
	local u = member.unit
	local raw = UnitPowerPercent(u, Enum.PowerType.Mana, false, CurveConstants.ScaleTo100)

	return {
		unit = u,
		key = Plain(UnitGUID(u)),
		name = Plain(UnitName(u)),
		classFile = member.classFile,
		order = member.order,
		connected = Plain(UnitIsConnected(u)),
		dead = Plain(UnitIsDeadOrGhost(u)),
		token = Plain(select(2, UnitPowerType(u))),
		pct = Plain(raw),
		secret = issecretvalue(raw),
		isPlayer = Plain(UnitIsUnit(u, "player")) == true,
		raw = raw,
	}
end

function HealerMana:TrackWarning(reading, entry, th)
	if entry.status == "ok" and reading.key ~= nil then
		self.last[reading.key] = entry.pct
	end

	if not self.db.profile.warning then
		return false
	end
	local pct = (entry.status == "ok") and entry.pct or nil
	return L.Track(self.flash, reading.key, reading.name, pct, th, GetTime(), L.FLASH_SECONDS)
end

function HealerMana:UpdateRow(row)
	local th = L.Threshold(self.db.profile.threshold)
	local reading = self:Read({ unit = row.unit, order = row.order, classFile = row.classFile })
	local entry = L.Row(reading, self.last[reading.key], th)
	entry.raw = reading.raw

	local fired = self:TrackWarning(reading, entry, th)

	local warned = row.warn:IsShown()
	self:RenderRow(row, entry)

	if fired or warned ~= row.warn:IsShown() then
		self:RenderWarnings()
	end
	if fired then
		C_Timer.After(L.FLASH_SECONDS + 0.05, function()
			self:RenderWarnings()
		end)
	end
end

function HealerMana:SetClassIcon(texture, classFile)
	local coords = classFile and CLASS_ICON_TCOORDS[classFile]
	if coords then
		texture:SetTexture(CLASS_TEXTURE)
		texture:SetTexCoord(ns.DamageMeterLogic.IconCoords(coords, 0.06))
		texture:Show()
	else
		texture:Hide()
	end
end

function HealerMana:RenderRow(row, entry)
	local r, g, b = L.ClassColor(entry.classFile, RAID_CLASS_COLORS)
	self:SetClassIcon(row.icon, entry.classFile)
	local name = entry.name or (entry.unit and UnitName(entry.unit))
	row.name:SetText(name)
	row.name:SetTextColor(r, g, b)

	if entry.status == "secret" then
		row.value:SetText(string.format("%.0f%%", entry.raw))
		if self.curve then
			row.value:SetTextColor(UnitPowerPercent(entry.unit, Enum.PowerType.Mana, false, self.curve):GetRGB())
		else
			row.value:SetTextColor(1, 1, 1)
		end
		self:RenderSecretWarning(row, entry, name)
		return
	end

	row.warn:Hide()
	row.value:SetText(entry.text)
	row.value:SetTextColor(unpack(entry.color))
end

-- A secret percent cannot be compared, so the line stays laid out and the
-- warning curve's alpha makes it visible only while at or below the threshold.
function HealerMana:RenderSecretWarning(row, entry, name)
	if not (self.db.profile.warning and self.warningCurve and entry.unit) then
		row.warn:Hide()
		return
	end
	row.warn:SetText(string.format(L.WARNING_FORMAT, name or "Healer", entry.raw))
	row.warn:SetTextColor(UnitPowerPercent(entry.unit, Enum.PowerType.Mana, false, self.warningCurve):GetRGBA())
	row.warn:Show()
end

local function NewCurve(points)
	local curve = C_CurveUtil.CreateColorCurve()
	curve:SetType(Enum.LuaCurveType.Step)
	for _, point in ipairs(points) do
		local color = point.color
		curve:AddPoint(point.x, CreateColor(color[1], color[2], color[3], color[4] or 1))
	end
	return curve
end

function HealerMana:BuildCurve()
	local p = self.db.profile
	local th = L.Threshold(p.threshold)
	self.curve = nil
	self.warningCurve = nil
	self.curveThreshold = th

	if not (C_CurveUtil and C_CurveUtil.CreateColorCurve) then
		return
	end

	self.curve = NewCurve(L.CurvePoints(th))
	self.warningCurve = NewCurve(L.WarningCurvePoints(th))
end

function HealerMana:SecretWarnings()
	local out = {}
	for i = 1, #self.rows do
		local row = self.pool[i]
		if row and row.warn:IsShown() then
			out[#out + 1] = row.warn
		end
	end
	return out
end

function HealerMana:RenderWarnings()
	if not self:IsEnabled() then
		self.warningFrame:Hide()
		return
	end

	local p = self.db.profile
	local unlocked = ns.Mover:IsUnlocked()
	local lines
	if unlocked then
		lines = L.PreviewWarnings(L.Threshold(p.threshold))
	else
		lines = L.ActiveWarnings(self.flash, GetTime())
	end

	local secret = self:SecretWarnings()

	local visible = unlocked or self.list:IsShown()
	local shown = p.warning and visible and (#lines > 0 or #secret > 0)

	if not shown then
		self.warningFrame:Hide()
		return
	end

	local frame = self.warningFrame
	local w, h = 0, 0
	frame.text:ClearAllPoints()
	if #lines > 0 then
		frame.text:SetPoint("TOP", frame, "TOP", 0, -2)
		frame.text:SetText(table.concat(lines, "\n"))
		frame.text:Show()
		w = frame.text:GetStringWidth()
		h = frame.text:GetStringHeight() + 4
	else
		frame.text:Hide()
	end
	for _, warn in ipairs(secret) do
		warn:ClearAllPoints()
		warn:SetPoint("TOP", frame, "TOP", 0, -h)
		h = h + p.fontSize + 4
	end
	frame:SetSize(math.max(120, w + 8), math.max(24, h))
	frame:Show()
end

function HealerMana:GetTabOptions()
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
		name = "Healer Mana",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				desc = "Lists party and raid healers' mana",
				get = get("enabled"),
				set = set("enabled"),
			},
			threshold = {
				type = "range",
				name = "Low mana at or below",
				order = 2,
				min = 1,
				max = 100,
				step = 1,
				get = get("threshold"),
				set = set("threshold"),
			},
			warning = {
				type = "toggle",
				name = "On-screen warning",
				order = 3,
				get = get("warning"),
				set = set("warning"),
			},
			font = {
				type = "select",
				name = "Font",
				order = 4,
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", w.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			fontSize = {
				type = "range",
				name = "Font size",
				order = 5,
				min = 8,
				max = 32,
				step = 1,
				get = get("fontSize"),
				set = set("fontSize"),
			},
		},
	}
end

function HealerMana:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				for _, path in ipairs(API_PATHS) do
					if resolvePath(path) == nil then
						table.insert(missing, path)
					end
				end
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "curve",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				if not self.curve then
					return "FAIL", "no curve"
				end
				if self.curve:GetPointCount() ~= 2 then
					return "FAIL", "points", self.curve:GetPointCount()
				end

				local th = self.curveThreshold or L.Threshold(self.db.profile.threshold)
				local function close(a, b)
					return math.abs(a - b) <= 0.01
				end

				local lr, lg, lb = self.curve:EvaluateUnpacked(th / 100)
				local hr, hg, hb = self.curve:EvaluateUnpacked(math.min(1, (th + 1) / 100))
				local lowOk = close(lr, L.LOW[1]) and close(lg, L.LOW[2]) and close(lb, L.LOW[3])
				local okOk = th >= 100 or (close(hr, L.OK[1]) and close(hg, L.OK[2]) and close(hb, L.OK[3]))
				if not (lowOk and okOk) then
					return "FAIL", "low", lr, lg, lb, "ok", hr, hg, hb
				end

				local raw = UnitPowerPercent("player", Enum.PowerType.Mana, false, CurveConstants.ScaleTo100)
				if issecretvalue(raw) then
					return "PASS"
				end

				local expected = L.Row({ pct = raw }, nil, th)
				local cr, cg, cb = UnitPowerPercent("player", Enum.PowerType.Mana, false, self.curve):GetRGB()
				local matches = close(cr, expected.color[1])
					and close(cg, expected.color[2])
					and close(cb, expected.color[3])
				return matches and "PASS" or "FAIL", cr, cg, cb
			end,
		},
		{
			name = "visibility",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local unlocked = ns.Mover:IsUnlocked()
				local visible = L.Visible(Plain(IsInGroup()), Plain(select(2, IsInInstance())))
				local expected = unlocked or (visible and #self.rows > 0)
				local shown = self.list:IsShown()
				return (shown == expected) and "PASS" or "FAIL", shown, expected
			end,
		},
		{
			name = "rows",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local out = {}
				for _, row in ipairs(self.rows) do
					out[#out + 1] = tostring(row.name) .. "=" .. tostring(row.status) .. ":" .. tostring(row.pct)
				end
				return "INFO", self.mode, #self.rows, unpack(out, 1, #out)
			end,
		},
		{
			name = "warning",
			run = function(ctx)
				if ctx.enabled == false then
					return "SKIP", "module disabled"
				end
				local p = self.db.profile
				local unlocked = ns.Mover:IsUnlocked()
				local active = L.ActiveWarnings(self.flash, GetTime())
				local visible = self.list:IsShown()
				local expected = p.warning and (unlocked or #active > 0 or #self:SecretWarnings() > 0) and visible
				local shown = self.warningFrame:IsShown()
				return (shown == expected) and "PASS" or "FAIL", shown, expected
			end,
		},
	}
end
