local addonName, ns = ...

local FontLogic = ns.FontLogic
local TEXTURE = "Interface\\Buttons\\WHITE8X8"

local Bar = {}
ns.FlightBar = Bar

local module
local frame, status, title, time, arrival
local lastView

local function profile()
	return module.db.profile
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

	status = CreateFrame("StatusBar", nil, frame)
	status:SetMinMaxValues(0, 1)

	title = frame:CreateFontString(nil, "OVERLAY")
	title:SetJustifyH("LEFT")
	title:SetWordWrap(false)

	time = frame:CreateFontString(nil, "OVERLAY")
	time:SetJustifyH("RIGHT")

	arrival = frame:CreateFontString(nil, "OVERLAY")

	title:SetPoint("RIGHT", time, "LEFT", -4, 0)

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

	frame:SetSize(p.width, p.height)
	frame:SetBackdrop({
		bgFile = TEXTURE,
		edgeFile = TEXTURE,
		edgeSize = 1,
	})
	frame:SetBackdropColor(p.backgroundColor.r, p.backgroundColor.g, p.backgroundColor.b, 0.6)
	frame:SetBackdropBorderColor(0, 0, 0, 1)

	status:ClearAllPoints()
	status:SetPoint("TOPLEFT", frame, "TOPLEFT", p.padding, -p.padding)
	status:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -p.padding, p.padding)
	status:SetStatusBarColor(p.barColor.r, p.barColor.g, p.barColor.b, 0.9)
	ns.Media:SetStatusBarTexture(status, FontLogic.GLOBAL)

	for _, fs in ipairs({ title, time, arrival }) do
		ns.Media:SetFont(fs, FontLogic.GLOBAL, p.fontSize, "OUTLINE")
		fs:SetTextColor(p.textColor.r, p.textColor.g, p.textColor.b, 1)
	end

	title:ClearAllPoints()
	title:SetPoint("LEFT", frame, "LEFT", p.padding + 4, 0)
	title:SetPoint("RIGHT", time, "LEFT", -4, 0)

	time:ClearAllPoints()
	time:SetPoint("RIGHT", frame, "RIGHT", -(p.padding + 4), 0)

	arrival:ClearAllPoints()
	if p.arrivalPosition == "above" then
		arrival:SetPoint("BOTTOM", frame, "TOP", 0, 2)
	elseif p.arrivalPosition == "below" then
		arrival:SetPoint("TOP", frame, "BOTTOM", 0, -2)
	else
		arrival:Hide()
	end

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

	title:SetText(view.title)
	status:SetValue(view.progress)

	if profile().arrivalPosition == "inline" then
		time:SetText(view.arrival and (view.time .. " (" .. view.arrival .. ")") or view.time)
	else
		time:SetText(view.time)
		if view.arrival then
			arrival:SetText(view.arrival)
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
				local w, h = frame:GetWidth(), frame:GetHeight()
				local ok = math.abs(w - p.width) < 0.5 and math.abs(h - p.height) < 0.5
				return ok and "PASS" or "FAIL", frame:IsShown(), w, h
			end,
		},
	}
end)
