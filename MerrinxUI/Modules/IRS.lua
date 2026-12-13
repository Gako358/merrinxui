local addonName, ns = ...

local Logic = ns.IRSLogic
local ReportLogic = ns.IRSReportLogic
local Window = ns.IRSWindow

local IRS = ns.addon:NewModule("IRS", "AceEvent-3.0")

local defaults = {
	profile = {
		enabled = false,
		autoOpen = true,
		scale = 1.2,
		font = ns.FontLogic.GLOBAL,
		fontSize = 12,
		position = { point = "CENTER", x = 0, y = 0 },
	},
	global = {
		characters = {},
	},
}

local function secret(value)
	return type(issecretvalue) == "function" and issecretvalue(value) == true
end

local function safe(value)
	if secret(value) then
		return nil
	end
	return value
end

local function nameOf(unit)
	return safe(UnitName(unit)) or "that player"
end

local function meta(unit)
	local _, class = UnitClass(unit)
	local _, build = GetBuildInfo()
	return {
		guid = safe(UnitGUID(unit)),
		name = safe(UnitName(unit)),
		class = safe(class),
		level = safe(UnitLevel(unit)),
		guild = safe(GetGuildInfo(unit)),
		at = time(),
		build = safe(build),
		own = UnitIsUnit(unit, "player") == true,
	}
end

local function achievementValidator()
	if type(C_AchievementInfo) == "table" and type(C_AchievementInfo.IsValidAchievement) == "function" then
		return C_AchievementInfo.IsValidAchievement
	end
	return nil
end

local function releaseComparisonSlot()
	pcall(ClearAchievementComparisonUnit)
end

local function comparisonFrame()
	return _G.AchievementFrameComparison
end

function IRS:Character(guid)
	if type(guid) ~= "string" then
		return nil
	end
	return self.db.global.characters[guid]
end

function IRS:Directory()
	return ReportLogic.Directory(self.db.global)
end

function IRS:Apis()
	return {
		own = type(GetStatistic) == "function",
		others = type(SetAchievementComparisonUnit) == "function" and type(GetComparisonStatistic) == "function",
		validation = type(C_AchievementInfo) == "table" and type(C_AchievementInfo.IsValidAchievement) == "function",
		inspect = type(CanInspect) == "function",
	}
end

function IRS:RefreshSubject(guid)
	if type(guid) ~= "string" then
		return
	end

	if guid == UnitGUID("player") then
		self:Capture("player")
		return
	end

	if UnitExists("target") and guid == UnitGUID("target") then
		self:Capture("target")
		return
	end

	if
		InspectFrame
		and InspectFrame:IsShown()
		and type(InspectFrame.unit) == "string"
		and UnitGUID(InspectFrame.unit) == guid
	then
		self:Capture(InspectFrame.unit)
		return
	end

	local record = self:Character(guid)
	local name = (record and record.name) or "that character"
	ns.addon:Print("IRS: target " .. name .. " to refresh")
	Window:SetStatus("Target " .. name .. " to refresh")
end

function IRS:DeleteCharacter(guid)
	Logic.Delete(self.db.global, guid)
	Window:Refresh()
end

function IRS:ForgetAll()
	Logic.ForgetAll(self.db.global)
	ns.addon:Print("IRS: forgot all characters")
	Window:Refresh()
end

function IRS:MuteComparison()
	if not self.comparisonMuted then
		self.comparisonMuted = Logic.MuteComparison(comparisonFrame())
	end
end

function IRS:RestoreComparison(deferred)
	if deferred then
		C_Timer.After(0, function()
			if not self.throttle.pending then
				self.comparisonMuted = Logic.RestoreComparison(comparisonFrame(), self.comparisonMuted)
			end
		end)
		return
	end
	self.comparisonMuted = Logic.RestoreComparison(comparisonFrame(), self.comparisonMuted)
end

function IRS:Send(guid, unit)
	self:MuteComparison()
	self.ownCall = true
	local ok = pcall(SetAchievementComparisonUnit, unit)
	self.ownCall = false

	if not ok then
		self:RestoreComparison()
		Logic.Cancel(self.throttle)
		ns.addon:Print("IRS: comparison request failed")
		Window:SetStatus(nil)
		return
	end

	Logic.Sent(self.throttle, guid, unit, GetTime())
	self.sendMeta = meta(unit)
	self:StartTicker()
	Window:SetStatus("Requesting statistics for " .. (self.sendMeta.name or "that player") .. "...")
end

function IRS:Capture(unit)
	if not self:IsEnabled() then
		ns.addon:Print("IRS module is off")
		return
	end

	if unit == "player" or UnitIsUnit(unit, "player") then
		if type(GetStatistic) ~= "function" then
			ns.addon:Print("IRS: statistics API is not available on this client")
			return
		end
		local m = meta("player")
		local snap =
			Logic.Read(GetStatistic, Logic.DEFS, { isValid = achievementValidator(), meta = m, wallet = GetMoney() })
		if Logic.Save(self.db.global, snap, time()) then
			Window:Open(snap.guid)
			Window:SetStatus(nil)
		else
			ns.addon:Print("IRS: no statistics were returned for " .. (m.name or "you"))
		end
		return
	end

	if not (UnitExists(unit) and UnitIsPlayer(unit)) then
		ns.addon:Print("IRS: target a player first")
		return
	end

	if InCombatLockdown() then
		ns.addon:Print("IRS: not available in combat")
		return
	end

	if type(CanInspect) == "function" and not CanInspect(unit, false) then
		ns.addon:Print("IRS: " .. nameOf(unit) .. " is out of inspect range")
		return
	end

	if type(SetAchievementComparisonUnit) ~= "function" or type(GetComparisonStatistic) ~= "function" then
		ns.addon:Print("IRS: comparison statistics are not available on this client")
		return
	end

	local guid = UnitGUID(unit)
	local action = Logic.Request(self.throttle, guid, unit, GetTime())
	if action == "send" then
		self:Send(guid, unit)
	elseif action == "queued" then
		local wait = Logic.Wait(self.throttle, GetTime())
		ns.addon:Print(string.format("IRS: request for %s queued, sending in %ds", nameOf(unit), wait))
		Window:SetStatus(string.format("Queued, sending in %ds", wait))
		self:StartTicker()
	elseif action == "pending" then
		ns.addon:Print("IRS: already waiting for " .. nameOf(unit))
	end
end

function IRS:OpenDefault()
	if UnitExists("target") and UnitIsPlayer("target") and not UnitIsUnit("target", "player") then
		Window:Open(UnitGUID("target"))
		self:Capture("target")
	else
		Window:Open(nil)
		self:Capture("player")
	end
end

function IRS:ResetPosition()
	self.db.profile.position = { point = "CENTER", x = 0, y = 0 }
	Window:Hide()
	Window:Layout()
end

function IRS:Status()
	local t = self.throttle

	if t.pending then
		local left = math.ceil(Logic.TIMEOUT - (GetTime() - t.pending.sentAt))
		local name = (self.sendMeta and self.sendMeta.name) or "that player"
		return string.format("IRS: waiting for %s, %ds left", name, left)
	end

	if t.queued then
		return string.format("IRS: queued %s, sending in %ds", nameOf(t.queued.unit), Logic.Wait(t, GetTime()))
	end

	local count = 0
	for _ in pairs(self.db.global.characters) do
		count = count + 1
	end
	return string.format("IRS: idle, %d characters stored", count)
end

function IRS:StartTicker()
	if self.ticker then
		return
	end
	if type(C_Timer) ~= "table" or type(C_Timer.NewTicker) ~= "function" then
		return
	end
	self.ticker = C_Timer.NewTicker(1, function()
		self:Tick()
	end)
end

function IRS:StopTicker()
	if self.ticker then
		self.ticker:Cancel()
		self.ticker = nil
	end
end

function IRS:Tick()
	local t = self.throttle
	local action, guid, unit = Logic.Tick(t, GetTime())

	if action == "timeout" then
		releaseComparisonSlot()
		self:RestoreComparison(true)
		ns.addon:Print("IRS: no reply after 15s")
		Window:SetStatus("No reply after 15s")
	elseif action == "send" then
		if not InCombatLockdown() then
			if UnitGUID(unit) ~= guid then
				Logic.Drop(t)
				ns.addon:Print("IRS: queued request dropped (target changed)")
				Window:SetStatus(nil)
			elseif type(CanInspect) == "function" and not CanInspect(unit, false) then
				Logic.Drop(t)
				ns.addon:Print("IRS: queued request dropped (out of range)")
				Window:SetStatus(nil)
			else
				self:Send(guid, unit)
			end
		end
	end

	if not (t.pending or t.queued) then
		self:StopTicker()
	end
end

function IRS:INSPECT_ACHIEVEMENT_READY(_, guid)
	if not Logic.Ready(self.throttle, guid) then
		return
	end

	local snap =
		Logic.Read(GetComparisonStatistic, Logic.DEFS, { isValid = achievementValidator(), meta = self.sendMeta })
	releaseComparisonSlot()

	if Logic.Save(self.db.global, snap, time()) then
		Window:Open(guid)
		Window:SetStatus(nil)
	else
		local name = (self.sendMeta and self.sendMeta.name) or "that player"
		ns.addon:Print("IRS: no statistics were returned for " .. name)
		Window:SetStatus("No statistics returned")
	end

	self:RestoreComparison(true)
end

function IRS:PLAYER_TARGET_CHANGED()
	local t = self.throttle
	local targetGuid = UnitGUID("target")
	local queuedCleared = t.queued ~= nil and t.queued.guid ~= targetGuid
	local pendingCleared = Logic.Retarget(t, targetGuid)

	if pendingCleared then
		releaseComparisonSlot()
		self:RestoreComparison(true)
	end

	if pendingCleared or queuedCleared then
		ns.addon:Print("IRS: request cancelled (target changed)")
		Window:SetStatus(nil)
	end
end

function IRS:PLAYER_LOGOUT()
	if Logic.Cancel(self.throttle) then
		releaseComparisonSlot()
	end
	self:RestoreComparison()
end

function IRS:ShowInspectButton()
	if self.inspectButton then
		self.inspectButton:Show()
	end
end

function IRS:HideInspectButton()
	if self.inspectButton then
		self.inspectButton:Hide()
	end
end

function IRS:CreateInspectButton()
	if self.inspectButton or type(InspectFrame) ~= "table" then
		return
	end

	local button = CreateFrame("Button", "MerrinxUIIRSInspectButton", InspectFrame, "UIPanelButtonTemplate")
	button:SetSize(48, 22)
	button:SetPoint("BOTTOMRIGHT", -8, 8)
	button:SetText("IRS")
	button:SetScript("OnClick", function()
		if not self:IsEnabled() then
			return
		end
		local u = InspectFrame.unit or "target"
		self:Capture(u)
		Window:Open(UnitGUID(u), true)
	end)
	self.inspectButton = button

	InspectFrame:HookScript("OnShow", function()
		if not self:IsEnabled() or not self.db.profile.autoOpen then
			return
		end
		local u = InspectFrame.unit
		if type(u) ~= "string" or not UnitIsPlayer(u) or UnitIsUnit(u, "player") then
			return
		end
		Window:Open(UnitGUID(u), true)
		self:Capture(u)
	end)

	InspectFrame:HookScript("OnHide", function()
		if not self:IsEnabled() then
			return
		end
		if Window:IsAnchored() then
			Window:Hide()
		end
	end)

	if self:IsEnabled() then
		button:Show()
	else
		button:Hide()
	end
end

function IRS:AttachInspect()
	if self.attached then
		return
	end
	if type(EventUtil) ~= "table" or type(EventUtil.ContinueOnAddOnLoaded) ~= "function" then
		return
	end
	self.attached = true
	EventUtil.ContinueOnAddOnLoaded("Blizzard_InspectUI", function()
		self:CreateInspectButton()
	end)
end

function IRS:AttachAchievementUI()
	if self.attachedAchievementUI then
		return
	end
	if type(EventUtil) ~= "table" or type(EventUtil.ContinueOnAddOnLoaded) ~= "function" then
		return
	end
	self.attachedAchievementUI = true
	EventUtil.ContinueOnAddOnLoaded("Blizzard_AchievementUI", function()
		if self:IsEnabled() and self.throttle.pending then
			self:MuteComparison()
		end
	end)
end

function IRS:Slash(arg)
	local verb = (arg or ""):match("^%s*(.-)%s*$"):lower()

	if not self:IsEnabled() then
		ns.addon:Print("IRS module is off")
		return
	end

	if verb == "" then
		self:OpenDefault()
	elseif verb == "me" then
		Window:Open(nil)
		self:Capture("player")
	elseif verb == "target" then
		self:Capture("target")
		if UnitExists("target") and UnitIsPlayer("target") and not UnitIsUnit("target", "player") then
			Window:Open(UnitGUID("target"))
		end
	elseif verb == "refresh" then
		self:RefreshSubject(Window:Subject() or UnitGUID("player"))
	elseif verb == "history" then
		Window:Open(Window:Subject())
		Window:SetTab("history")
	elseif verb == "status" then
		ns.addon:Print(self:Status())
	elseif verb == "close" then
		Window:Hide()
	else
		ns.addon:Print("Usage: /mui irs [me|target|refresh|history|status|close]")
	end
end

function IRS:OnInitialize()
	self.db = ns.addon.db:RegisterNamespace("IRS", defaults)
	self:SetEnabledState(self.db.profile.enabled)
	self.throttle = Logic.NewThrottle()
	self.ownCall = false
	self.attached = false
	self.attachedAchievementUI = false
	self.comparisonMuted = false

	Window:Init(self)

	if hooksecurefunc and type(SetAchievementComparisonUnit) == "function" then
		hooksecurefunc("SetAchievementComparisonUnit", function()
			if not self.ownCall then
				Logic.Foreign(self.throttle, GetTime())
				self:RestoreComparison()
				self:StartTicker()
			end
		end)
	end

	ns.addon:RegisterSlash("irs", function(arg)
		self:Slash(arg)
	end)
end

function IRS:OnEnable()
	self:RegisterEvent("INSPECT_ACHIEVEMENT_READY")
	self:RegisterEvent("PLAYER_TARGET_CHANGED")
	self:RegisterEvent("PLAYER_LOGOUT")
	self:RegisterMessage("MERRINXUI_MEDIA_CHANGED", function()
		Window:Layout()
	end)

	self:AttachInspect()
	self:AttachAchievementUI()
	Window:Layout()
	self:ShowInspectButton()
end

function IRS:OnDisable()
	if Logic.Cancel(self.throttle) then
		releaseComparisonSlot()
	end
	self:RestoreComparison()
	self:StopTicker()
	Window:Hide()
	self:HideInspectButton()
end

function IRS:Refresh()
	if self.db.profile.enabled then
		if self:IsEnabled() then
			Window:Layout()
			self:ShowInspectButton()
		else
			self:Enable()
		end
	else
		self:Disable()
	end
end

function IRS:GetTabOptions()
	local module = self
	local function get(key)
		return function()
			return module.db.profile[key]
		end
	end
	local function set(key)
		return function(_, value)
			module.db.profile[key] = value
			module:Refresh()
		end
	end

	return {
		type = "group",
		name = "IRS",
		args = {
			enabled = {
				type = "toggle",
				name = "Enabled",
				order = 1,
				desc = "Reads gold and activity statistics for you and inspected players",
				get = get("enabled"),
				set = set("enabled"),
			},
			open = {
				type = "execute",
				name = "Open",
				order = 2,
				func = function()
					module:OpenDefault()
				end,
				disabled = function()
					return not module.db.profile.enabled
				end,
			},
			autoOpen = {
				type = "toggle",
				name = "Open beside Inspect",
				order = 3,
				desc = "Opens IRS next to the Inspect window and captures the inspected player",
				get = get("autoOpen"),
				set = set("autoOpen"),
			},
			scale = {
				type = "range",
				name = "Scale",
				order = 4,
				min = 0.6,
				max = 1.6,
				step = 0.05,
				get = get("scale"),
				set = set("scale"),
			},
			font = {
				type = "select",
				name = "Font",
				order = 5,
				dialogControl = "LSM30_Font",
				values = function()
					return ns.Media:Values("font", module.db.profile.font)
				end,
				get = get("font"),
				set = set("font"),
			},
			fontSize = {
				type = "range",
				name = "Font size",
				order = 6,
				desc = "Rows and the window grow with the text",
				min = 9,
				max = 18,
				step = 1,
				get = get("fontSize"),
				set = set("fontSize"),
			},
			resetPosition = {
				type = "execute",
				name = "Reset position",
				order = 7,
				func = function()
					module:ResetPosition()
				end,
			},
			forgetAll = {
				type = "execute",
				name = "Forget all characters",
				order = 8,
				confirm = true,
				func = function()
					module:ForgetAll()
				end,
			},
		},
	}
end

function IRS:GetDebugChecks()
	return {
		{
			name = "apis",
			run = function()
				local missing = {}
				local function check(name, fn)
					if type(fn) ~= "function" then
						missing[#missing + 1] = name
					end
				end
				check("GetStatistic", GetStatistic)
				check("GetComparisonStatistic", GetComparisonStatistic)
				check("SetAchievementComparisonUnit", SetAchievementComparisonUnit)
				check("ClearAchievementComparisonUnit", ClearAchievementComparisonUnit)
				check(
					"C_AchievementInfo.IsValidAchievement",
					type(C_AchievementInfo) == "table" and C_AchievementInfo.IsValidAchievement
				)
				check("CanInspect", CanInspect)
				check("GetMoney", GetMoney)
				check("EventUtil.ContinueOnAddOnLoaded", type(EventUtil) == "table" and EventUtil.ContinueOnAddOnLoaded)
				table.sort(missing)
				if #missing > 0 then
					return "FAIL", unpack(missing, 1, #missing)
				end
				return "PASS"
			end,
		},
		{
			name = "statistic ids",
			run = function()
				local validator = achievementValidator()
				if not validator then
					return "SKIP", "no IsValidAchievement"
				end
				local invalid = {}
				for _, def in ipairs(Logic.DEFS) do
					local ok, valid = pcall(validator, def.id)
					if not ok or valid == false then
						invalid[#invalid + 1] = def.key
					end
				end
				if #invalid > 0 then
					return "FAIL", unpack(invalid, 1, #invalid)
				end
				return "PASS", #Logic.DEFS
			end,
		},
		{
			name = "request",
			run = function()
				local t = self.throttle
				local pendingGuid = t.pending and t.pending.guid
				local age = t.pending and (GetTime() - t.pending.sentAt)
				local queuedGuid = t.queued and t.queued.guid
				return "INFO", pendingGuid, age, queuedGuid, Logic.Wait(t, GetTime())
			end,
		},
		{
			name = "storage",
			run = function()
				local count = 0
				local snapshots = 0
				for _, record in pairs(self.db.global.characters) do
					count = count + 1
					if type(record.snapshots) == "table" then
						snapshots = snapshots + #record.snapshots
					end
				end
				return "INFO", count, snapshots
			end,
		},
		{
			name = "comparison",
			run = function()
				local frame = comparisonFrame()
				local present = type(frame) == "table"
				local registered = present
					and type(frame.IsEventRegistered) == "function"
					and frame:IsEventRegistered(Logic.COMPARISON_EVENT) == true
				return "INFO", present, registered, self.comparisonMuted == true
			end,
		},
	}
end
