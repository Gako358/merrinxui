local addonName, ns = ...

local TEXTURE = "Interface\\Buttons\\WHITE8X8"
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local ICONS = {
	Alliance = "Interface\\Icons\\Ability_Mount_Gryphon_01",
	Horde = "Interface\\Icons\\Ability_Mount_Wyvern_01",
}
local EDGE = { bgFile = TEXTURE, edgeFile = TEXTURE, edgeSize = 1 }
local GAP = 2
local UNKNOWN_ALPHA = 0.35

local Bar = {}
ns.FlightBar = Bar

local module
local frame, iconHolder, icon, barHolder, status, track, spark, title, time, arrival
local lastView

local function profile()
	return module.db.profile
end

local function titleText(text)
	local name, zone = text:match("^(.-), (.+)$")
	if not name then
		return text
	end
	return name .. " |cff9a9a9a" .. zone .. "|r"
end

function Bar:Init(m)
	module = m
	if frame then
		return
	end

	frame = CreateFrame("Frame", addonName .. "FlightTimer", UIParent, "BackdropTemplate")
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:Hide()

	iconHolder = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	icon = iconHolder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	barHolder = CreateFrame("Frame", nil, frame, "BackdropTemplate")

	status = CreateFrame("StatusBar", nil, barHolder)
	status:SetPoint("TOPLEFT", 1, -1)
	status:SetPoint("BOTTOMRIGHT", -1, 1)
	status:SetMinMaxValues(0, 1)

	track = status:CreateTexture(nil, "BACKGROUND")
	track:SetAllPoints()

	spark = status:CreateTexture(nil, "OVERLAY")
	spark:SetTexture(SPARK)
	spark:SetBlendMode("ADD")

	title = status:CreateFontString(nil, "OVERLAY")
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)

	time = status:CreateFontString(nil, "OVERLAY")
	time:SetJustifyH("RIGHT")

	arrival = status:CreateFontString(nil, "OVERLAY")
	arrival:SetWordWrap(false)

	frame:SetScript("OnEnter", function(owner)
		if not lastView then
			return
		end
		GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
		GameTooltip:AddLine(lastView.title, 1, 0.82, 0)
		local line = lastView.time
		if lastView.arrival then
			line = line .. " (" .. lastView.arrival .. ")"
		end
		GameTooltip:AddLine(line, 1, 1, 1)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	frame:SetScript("OnMouseUp", function(_, button)
		if button ~= "RightButton" then
			return
		end
		if type(MenuUtil) ~= "table" or type(MenuUtil.CreateContextMenu) ~= "function" then
			return
		end
		MenuUtil.CreateContextMenu(frame, function(_, root)
			root:CreateButton("Options", function()
				ns.OptionsWindow:OpenPage("Enhance QoL", "Flights")
			end)
			root:CreateButton("Reset position", function()
				module:ResetBarPosition()
			end)
		end)
	end)

	ns.Mover:Register(frame, "Flight timer", function()
		return module.db.profile.barPosition
	end)
end

function Bar:Layout()
	if not frame then
		return
	end
	local p = profile()
	local pad = p.padding
	local headerH = p.fontSize + 4
	local innerH = headerH + GAP + p.height

	frame:SetSize(p.width, innerH + 2 * pad)
	frame:SetBackdrop(EDGE)
	frame:SetBackdropColor(p.backgroundColor.r, p.backgroundColor.g, p.backgroundColor.b, 0.7)
	frame:SetBackdropBorderColor(0, 0, 0, 1)

	local left = pad
	iconHolder:SetShown(p.icon)
	if p.icon then
		iconHolder:ClearAllPoints()
		iconHolder:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)
		iconHolder:SetSize(innerH, innerH)
		iconHolder:SetBackdrop(EDGE)
		iconHolder:SetBackdropColor(0, 0, 0, 1)
		iconHolder:SetBackdropBorderColor(0, 0, 0, 1)
		icon:SetTexture(ICONS[UnitFactionGroup("player")] or ICONS.Alliance)
		left = pad + innerH + GAP * 2
	end

	barHolder:ClearAllPoints()
	barHolder:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", left, pad)
	barHolder:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -pad, pad)
	barHolder:SetHeight(p.height)
	barHolder:SetBackdrop(EDGE)
	barHolder:SetBackdropColor(0, 0, 0, 0)
	barHolder:SetBackdropBorderColor(0, 0, 0, 1)

	local c = p.barColor
	ns.Media:SetStatusBarTexture(status, p.texture)
	status:SetStatusBarColor(c.r, c.g, c.b, 1)
	track:SetColorTexture(c.r * 0.2, c.g * 0.2, c.b * 0.2, 0.85)

	spark:ClearAllPoints()
	spark:SetSize(12, math.max(8, (p.height - 2) * 2.2))
	spark:SetPoint("CENTER", status:GetStatusBarTexture(), "RIGHT", 0, 0)

	local t = p.textColor
	ns.Media:SetFont(title, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(time, p.font, p.fontSize, "OUTLINE")
	ns.Media:SetFont(arrival, p.font, math.max(8, p.fontSize - 2), "OUTLINE")
	title:SetTextColor(t.r, t.g, t.b, 1)
	time:SetTextColor(t.r, t.g, t.b, 1)
	arrival:SetTextColor(t.r, t.g, t.b, 0.75)

	title:ClearAllPoints()
	title:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -pad)
	title:SetHeight(headerH)

	arrival:ClearAllPoints()
	if p.arrivalPosition == "above" then
		arrival:SetJustifyH("RIGHT")
		arrival:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, -pad)
		arrival:SetHeight(headerH)
		title:SetPoint("RIGHT", arrival, "LEFT", -6, 0)
	else
		title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, -pad)
		if p.arrivalPosition == "below" then
			arrival:SetJustifyH("CENTER")
			arrival:SetPoint("TOP", frame, "BOTTOM", 0, -2)
		else
			arrival:SetJustifyH("LEFT")
			arrival:SetPoint("LEFT", status, "LEFT", 4, 0)
		end
	end

	time:ClearAllPoints()
	time:SetPoint("RIGHT", status, "RIGHT", -4, 0)

	ns.Mover:Apply(frame)
end

function Bar:Render(view)
	if not frame then
		return
	end
	if view == nil then
		frame:Hide()
		return
	end

	local c = profile().barColor
	title:SetText(titleText(view.title))

	if view.unknown then
		status:SetValue(1)
		status:SetStatusBarColor(c.r, c.g, c.b, UNKNOWN_ALPHA)
		spark:Hide()
		time:SetText("+" .. view.time)
		arrival:SetText("Learning route")
		arrival:Show()
	else
		status:SetValue(view.progress)
		status:SetStatusBarColor(c.r, c.g, c.b, 1)
		spark:SetShown(view.progress > 0 and view.progress < 1)
		time:SetText(view.time)
		if view.arrival then
			arrival:SetText("ETA " .. view.arrival)
			arrival:Show()
		else
			arrival:Hide()
		end
	end

	lastView = view
	frame:Show()
end

function Bar:Hide()
	if frame then
		frame:Hide()
	end
end

function Bar:Frame()
	return frame
end

ns.Debug:RegisterChecks("Flights", function()
	return {
		{
			name = "bar",
			run = function()
				if not module then
					return "SKIP", "not initialised"
				end
				if not frame then
					return "FAIL", "no frame"
				end
				local p = module.db.profile
				local w, h = frame:GetWidth(), barHolder:GetHeight()
				local ok = math.abs(w - p.width) < 0.5 and math.abs(h - p.height) < 0.5
				return ok and "PASS" or "FAIL", frame:IsShown(), w, h
			end,
		},
	}
end)
